// lib/sillower: SIL to machine code, upper half of SELF_HOST_ROADMAP.md SH6. NativeSIL in,
// lib/codegen's IR out.
//
//   slw_bits.swift     bit patterns: spare bits, extra inhabitants
//   slw_layout.swift   SlwLayouts: size, alignment, spare bits and extra inhabitants of
//                      every type, and the scalars it falls into
//   slw_enum.swift     how enums are stored: tags, payloads, patterns of the empty cases
//   slw_signature.swift, slw_module.swift, slw_data.swift   functions, what is wanted, static data
//   slw_function.swift, slw_values.swift, slw_cases.swift, slw_insts.swift   code
//   slw_refs.swift     reference counts
//   slw_classes.swift  metadata, instances, methods, casts
//   slw_closures.swift boxes, closures, coroutines
//   slw_shims.swift, slw_machine.swift   what C headers define inline: EmbeddedShims.h, bridge.h
//
// Layouts are those of upstream's IRGen for x86_64-unknown-none-elf in Embedded Swift, to
// the bit: tools/swallow/silroute compares them with what swiftc says.

struct SlwError: Error {
    var message: String
    init(_ message: String) { self.message = message }
}

/// What of a declaration matters to layout and NativeSIL doesn't model.
struct SlwDeclInfo {
    /// `@_alignment(n)`; 0: none.
    var alignment = 0
    /// Imported from C: size includes tail padding; enums are their raw type.
    var isC = false
}

/// How copies and destroys treat a scalar.
enum SlwRef: UInt8 {
    case none
    case strong       // class, box, Builtin.NativeObject, closure context, error box
    case unowned
    case bridge       // Builtin.BridgeObject: tag bits may be set
}

/// One scalar of a value that is taken apart.
struct SlwLeaf {
    var offset: Int
    var type: CgType
    var ref = SlwRef.none
}

struct SlwField {
    var offset: Int
    var layout: SlwLayout
}

final class SlwLayout {
    enum Shape {
        /// Scalars at fixed offsets: builtin types, references, functions.
        case scalars([SlwLeaf])
        case record([SlwField])
        case array(SlwLayout, Int)
        case enumeration(SlwEnum)
        /// Only its size is known: raw layouts, vectors that no register holds.
        case opaque
        /// Depends on generic parameters; never in code, only met while enums decide
        /// how to store a generic payload.
        case dynamic
    }
    /// Where extra inhabitants come from.
    enum Inhabitants {
        case none
        /// Small addresses in the word at this offset: index + bias.
        case pointer(offset: Int, bias: Int)
        /// Values of the spare bits other than 0.
        case spareBits
        case field(SlwField)
        case enumeration
    }

    let shape: Shape
    let size: Int, align: Int
    let spare: SlwBits
    /// Of `spare`, those that aren't clear in values: SlwLayouts.metadataIsHigh.
    var high = SlwBits()
    let xiCount: Int
    let inhabitants: Inhabitants
    var isTrivial = true
    /// SIL has values of it, not only addresses.
    var isLoadable = true
    /// The noncopyable type whose `deinit` destroys values.
    var deinitOf: BridgedASTType? = nil
    enum Special { case none, weak, existential }
    /// What an opaque layout is.
    var special = Special.none
    private var cachedLeaves: [SlwLeaf]?? = .none

    /// swift::ValueWitnessFlags::MaxNumExtraInhabitants
    static let maxInhabitants = 0x7FFF_FFFF
    /// More scalars than this, and a value lives in memory.
    static let maxLeaves = 16

    init(_ shape: Shape, size: Int, align: Int, spare: SlwBits, xiCount: Int = 0, _ inhabitants: Inhabitants = .none) {
        self.shape = shape; self.size = size; self.align = align; self.spare = spare
        self.xiCount = xiCount; self.inhabitants = xiCount == 0 ? .none : inhabitants
    }

    var stride: Int { max(1, slwAlign(size, align)) }
    var isDynamic: Bool { if case .dynamic = shape { return true }; return false }
    var isEmpty: Bool { size == 0 && !isDynamic }

    static func dynamic() -> SlwLayout {
        let l = SlwLayout(.dynamic, size: 0, align: 1, spare: SlwBits())
        l.isTrivial = false; l.isLoadable = false
        return l
    }

    // MARK: Extra inhabitants

    /// FixedTypeInfo::getFixedExtraInhabitantCount, for a type of which nothing more is known.
    static func spareInhabitants(_ size: Int, _ spare: SlwBits) -> Int {
        let n = spare.ones
        if n == 0 { return 0 }
        if size >= 4 { return maxInhabitants }
        return min(((1 << n) - 1) << (size * 8 - n), maxInhabitants)
    }

    /// Extra inhabitant `index`, which is below `xiCount`, as a pattern of all the storage.
    func inhabitant(_ index: Int) -> SlwBits {
        let bits = size * 8
        switch inhabitants {
        case .none: return SlwBits(count: bits)
        case .pointer(let offset, let bias):
            var r = SlwBits(count: offset * 8)
            r.append(SlwBits(count: 64, UInt64(index + bias)))
            r.pad(to: bits)
            return r
        case .spareBits:
            let occupied = bits - spare.ones
            var low = UInt64(index), high: UInt64 = 1
            if occupied < 31 {
                low = UInt64(index) & ((1 << UInt64(occupied)) - 1)
                high = UInt64(index) >> UInt64(occupied) + 1
            }
            var r = spare.scatter(high)
            r.formUnion(spare.scatter(low, into: false))
            return r
        case .field(let f):
            var r = SlwBits(count: f.offset * 8)
            r.append(f.layout.inhabitant(index))
            r.pad(to: bits)
            return r
        case .enumeration:
            guard case .enumeration(let e) = shape else { return SlwBits(count: bits) }
            return e.inhabitant(index)
        }
    }

    /// The bits that tell an extra inhabitant from a value.
    var inhabitantMask: SlwBits {
        let bits = size * 8
        switch inhabitants {
        case .none: return SlwBits(count: bits)
        case .pointer(let offset, _):
            var r = SlwBits(count: offset * 8)
            r.append(64, set: true)
            r.pad(to: bits)
            return r
        case .spareBits: return .ones(bits)
        case .field(let f):
            var r = SlwBits(count: f.offset * 8)
            r.append(f.layout.inhabitantMask)
            r.pad(to: bits)
            return r
        case .enumeration:
            guard case .enumeration(let e) = shape else { return SlwBits(count: bits) }
            return e.inhabitantMask
        }
    }

    // MARK: Scalars

    /// The scalars of a value in order of their offsets, or nil if it stays in memory.
    var leaves: [SlwLeaf]? {
        if let c = cachedLeaves { return c }
        var r: [SlwLeaf] = []
        let ok = addLeaves(&r, 0, SlwLayout.maxLeaves)
        let v: [SlwLeaf]? = ok ? r : nil
        cachedLeaves = .some(v)
        return v
    }

    /// Records nest at most as deep as SlwLayouts.maxDepth.
    private func addLeaves(_ out: inout [SlwLeaf], _ at: Int, _ limit: Int) -> Bool {
        switch shape {
        case .scalars(let s):
            if out.count + s.count > limit { return false }
            for var l in s { l.offset += at; out.append(l) }
            return true
        case .record(let fields):
            for f in fields where f.layout.size > 0 { if !f.layout.addLeaves(&out, at + f.offset, limit) { return false } }
            return true
        case .array(let e, let n):
            if e.size == 0 { return true }
            if n > limit { return false }
            for i in 0 ..< n { if !e.addLeaves(&out, at + i * e.stride, limit) { return false } }
            return true
        case .enumeration(let e):
            guard let l = e.leaves, out.count + l.count <= limit else { return false }
            for var x in l { x.offset += at; out.append(x) }
            return true
        case .opaque, .dynamic: return false
        }
    }
}

@inline(__always) func slwAlign(_ n: Int, _ a: Int) -> Int { (n + a - 1) & ~(a - 1) }

/// Puts fields one after the other, as upstream's StructLayoutBuilder.
struct SlwRecordBuilder {
    var fields: [SlwField] = []
    var size = 0, align = 1
    var spare = SlwBits(), high = SlwBits()
    var isDynamic = false

    init() {}
    /// After the two words every heap object starts with.
    init(heapObject: Void) { size = 16; align = 8; spare = SlwBits(count: 128) }

    mutating func add(_ l: SlwLayout) throws(SlwError) {
        if l.isDynamic { isDynamic = true }
        if l.size == 0 { fields.append(SlwField(offset: size, layout: l)); return }
        let at = slwAlign(size, l.align)
        if at > size { spare.append((at - size) * 8, set: true) }
        spare.append(l.spare)
        if !l.high.isZero { high.pad(to: at * 8); high.append(l.high) }
        align = max(align, l.align)
        fields.append(SlwField(offset: at, layout: l))
        size = at + l.size
        if size > SlwLayouts.maxSize { throw SlwError("a type is too large") }
    }

    /// The field with the most extra inhabitants, the first of them if there are several.
    func finish() -> SlwLayout {
        if isDynamic { return .dynamic() }
        var best: SlwField? = nil
        for f in fields where f.layout.xiCount > best?.layout.xiCount ?? 0 { best = f }
        let l = SlwLayout(.record(fields), size: size, align: align, spare: spare, xiCount: best?.layout.xiCount ?? 0,
                          best.map { .field($0) } ?? .none)
        l.high = high
        return l
    }
}

/// The layouts of one AST context's types.
final class SlwLayouts {
    static let maxDepth = 200
    /// Upstream keeps the size in bits in 32 bits.
    static let maxSize = Int(UInt32.max) / 8
    /// Addresses below this are never valid: LeastValidPointerValue.
    static let leastValidPointer = 4096
    /// Bits that are always 0 in the address of a heap object.
    static let pointerSpare: UInt64 = 0xFF00_0000_0000_0007
    /// Those of them that are set in an address of the high half.
    static let highBits: UInt64 = 0xFF00_0000_0000_0000

    unowned(unsafe) let ast: NsilASTContext
    var declInfo: (NominalTypeDecl) -> SlwDeclInfo = { _ in SlwDeclInfo() }

    private var cache: [UnsafeMutableRawPointer: SlwLayout] = [:]
    private var classCache: [UnsafeMutableRawPointer: SlwLayout] = [:]
    var contexts: [[ObjectIdentifier]: SlwLayout] = [:]
    private var inProgress: Set<UnsafeMutableRawPointer> = []
    private var depth = 0

    let empty = SlwLayout(.record([]), size: 0, align: 1, spare: SlwBits())
    let word: SlwLayout, rawPointer: SlwLayout, heapPointer: SlwLayout, metatype: SlwLayout
    /// The address of an existential's witness table.
    let witnessTable: SlwLayout
    /// Metadata and witness tables lie in the high half, as in the kernel: bits that are spare
    /// in their addresses are set. No enum may keep its tag there, which would come out wrong.
    var metadataIsHigh = false {
        didSet {
            if metadataIsHigh == oldValue { return }
            cache.removeAll(); classCache.removeAll(); contexts.removeAll()
            for l in [metatype, witnessTable] { l.high = SlwBits(count: 64, metadataIsHigh ? SlwLayouts.highBits : 0) }
        }
    }

    init(_ ast: NsilASTContext) {
        self.ast = ast
        func pointer(_ spare: UInt64, _ n: Int, _ ref: SlwRef) -> SlwLayout {
            let l = SlwLayout(.scalars([SlwLeaf(offset: 0, type: .i64, ref: ref)]), size: 8, align: 8, spare: SlwBits(count: 64, spare),
                              xiCount: n, .pointer(offset: 0, bias: 0))
            l.isTrivial = ref == .none
            return l
        }
        word = pointer(0, 0, .none)
        rawPointer = pointer(0, 1, .none)
        // Metadata is taken to lie where objects do.
        metatype = pointer(SlwLayouts.pointerSpare, SlwLayouts.leastValidPointer, .none)
        heapPointer = pointer(SlwLayouts.pointerSpare, SlwLayouts.leastValidPointer, .strong)
        witnessTable = pointer(SlwLayouts.pointerSpare, 0, .none)
    }

    // MARK: Types

    func layout(_ t: BridgedType) throws(SlwError) -> SlwLayout { try layout(t.ast) }

    /// Of a lowered type.
    func layout(_ t: BridgedASTType) throws(SlwError) -> SlwLayout {
        guard let key = t.type else { throw SlwError("no type") }
        if let l = cache[key] { return l }
        if depth >= SlwLayouts.maxDepth { throw SlwError("types nest too deeply") }
        if !inProgress.insert(key).inserted { throw SlwError("type " + slwName(t) + " contains itself") }
        depth += 1
        defer { depth -= 1; inProgress.remove(key) }
        let l = try compute(t)
        cache[key] = l
        return l
    }

    private func compute(_ t: BridgedASTType) throws(SlwError) -> SlwLayout {
        let n = t.node
        switch n.kind {
        case .builtinInteger: return try integer(n.a)
        case .builtinWord, .builtinPackIndex: return word
        case .builtinIntegerLiteral:
            // A pointer to the words, and flags.
            var spare = SlwBits(count: 64, SlwLayouts.pointerSpare)
            spare.pad(to: 128)
            return SlwLayout(.scalars([SlwLeaf(offset: 0, type: .i64), SlwLeaf(offset: 8, type: .i64)]), size: 16, align: 8,
                             spare: spare, xiCount: SlwLayouts.leastValidPointer, .pointer(offset: 0, bias: 0))
        case .builtinFloat:
            switch n.a {
            case 16: return scalar(.i16)
            case 32: return scalar(.f32)
            case 64: return scalar(.f64)
            case 80, 128: return SlwLayout(.opaque, size: 16, align: 16, spare: SlwBits(count: 128))
            default: throw SlwError("no layout for a float of \(n.a) bits")
            }
        case .builtinRawPointer: return rawPointer
        case .builtinNativeObject, .box: return heapPointer
        case .builtinBridgeObject:
            let l = SlwLayout(.scalars([SlwLeaf(offset: 0, type: .i64, ref: .bridge)]), size: 8, align: 8, spare: SlwBits(count: 64),
                              xiCount: SlwLayouts.leastValidPointer, .pointer(offset: 0, bias: 0))
            l.isTrivial = false
            return l
        case .builtinUnsafeValueBuffer:
            let l = SlwLayout(.opaque, size: 24, align: 8, spare: SlwBits(count: 192))
            l.isTrivial = false; l.isLoadable = false
            return l
        case .builtinVector: return try vector(n)
        case .builtinFixedArray: return try array(t, n)
        case .tuple:
            var b = SlwRecordBuilder()
            for c in n.children { try b.add(try layout(c)) }
            return finish(b, t)
        case .function, .silFunction: return function(t, n)
        case .metatype:
            // Not lowered yet: as if stored where its own type is known.
            if n.a == 0 { return try layout(ast.lower(t, opaquePattern: false)) }
            if t.getRepresentationOfMetatype() == .Thin { return empty }
            return metatype
        case .existentialMetatype:
            var b = SlwRecordBuilder()
            try b.add(metatype)
            for _ in 0 ..< (try witnessTableCount(n.children[0])) { try b.add(witnessTable) }
            return b.finish()
        case .existential: return try existential(t)
        case .dynamicSelf: return heapPointer
        case .archetype: return t.archetypeRequiresClass() ? heapPointer : .dynamic()
        case .genericParam, .dependentMember: return .dynamic()
        case .weakStorage:
            let l = SlwLayout(.opaque, size: 8, align: 8, spare: SlwBits(count: 64))
            l.isTrivial = false; l.isLoadable = false; l.special = .weak
            return l
        case .unownedStorage, .unmanagedStorage: return try referenceStorage(n)
        case .moveOnlyWrapped: return try layout(n.children[0])
        case .nominal:
            guard let d = n.decl.decl as? NominalTypeDecl else { throw SlwError("no declaration for " + slwName(t)) }
            if d is ClassDecl { return heapPointer }
            if d is ProtocolDecl { return try existential(t) }
            return try nominal(t, d)
        default: throw SlwError("no layout for the type " + slwName(t))
        }
    }

    private func scalar(_ c: CgType) -> SlwLayout {
        SlwLayout(.scalars([SlwLeaf(offset: 0, type: c)]), size: c.size, align: c.size, spare: SlwBits(count: c.size * 8))
    }

    private func integer(_ width: Int) throws(SlwError) -> SlwLayout {
        if width <= 0 || width > 1024 { throw SlwError("no layout for an integer of \(width) bits") }
        var size = 1
        while size * 8 < width { size *= 2 }
        var spare = SlwBits(count: width)
        spare.append(size * 8 - width, set: true)
        let shape: SlwLayout.Shape
        switch size {
        case 1: shape = .scalars([SlwLeaf(offset: 0, type: width == 1 ? .i1 : .i8)])
        case 2: shape = .scalars([SlwLeaf(offset: 0, type: .i16)])
        case 4: shape = .scalars([SlwLeaf(offset: 0, type: .i32)])
        case 8: shape = .scalars([SlwLeaf(offset: 0, type: .i64)])
        case 16: shape = .scalars([SlwLeaf(offset: 0, type: .i64), SlwLeaf(offset: 8, type: .i64)])
        default: shape = .opaque
        }
        return SlwLayout(shape, size: size, align: size, spare: spare, xiCount: SlwLayout.spareInhabitants(size, spare), .spareBits)
    }

    private func vector(_ n: NsilTypeNode) throws(SlwError) -> SlwLayout {
        let e = try layout(n.children[0])
        // LLVM's type of a vector of pointers or of odd integers is another matter.
        guard n.a > 0, n.a <= 1024, e.size > 0, e.size <= 16 else { throw SlwError("no layout for a vector of \(n.a)") }
        var size = 1
        while size < e.size * n.a { size *= 2 }
        return SlwLayout(size == 16 ? .scalars([SlwLeaf(offset: 0, type: .v128)]) : .opaque, size: size, align: e.align, spare: SlwBits(count: size * 8))
    }

    private func array(_ t: BridgedASTType, _ n: NsilTypeNode) throws(SlwError) -> SlwLayout {
        // The element is stored as abstractly as can be.
        let e = try layout(ast.lower(n.children[1], opaquePattern: true)), count = n.children[0].node
        if count.kind != .integer || e.isDynamic { return .dynamic() }
        if count.a <= 0 { return empty }
        let (size, over) = e.stride.multipliedReportingOverflow(by: count.a)
        if over || size > SlwLayouts.maxSize { throw SlwError("type " + slwName(t) + " is too large") }
        var spare = e.spare
        spare.append((e.stride - e.size) * 8, set: true)
        spare.append((size - e.stride) * 8, set: false)
        let l = SlwLayout(.array(e, count.a), size: size, align: e.align, spare: spare, xiCount: e.xiCount, .field(SlwField(offset: 0, layout: e)))
        l.high = e.high
        l.isTrivial = e.isTrivial
        l.isLoadable = e.isLoadable && count.a <= 4096
        return l
    }

    private func function(_ t: BridgedASTType, _ n: NsilTypeNode) -> SlwLayout {
        guard let f = n.function else { return word }
        if f.representation == .Block { return heapPointer }
        if f.representation != .Thick {
            return SlwLayout(.scalars([SlwLeaf(offset: 0, type: .i64)]), size: 8, align: 8, spare: SlwBits(count: 64),
                             xiCount: SlwLayouts.leastValidPointer, .pointer(offset: 0, bias: 0))
        }
        let l = SlwLayout(.scalars([SlwLeaf(offset: 0, type: .i64), SlwLeaf(offset: 8, type: .i64, ref: f.isNoEscape ? .none : .strong)]),
                          size: 16, align: 8, spare: SlwBits(count: 128), xiCount: SlwLayouts.leastValidPointer, .pointer(offset: 0, bias: 0))
        l.isTrivial = f.isNoEscape
        return l
    }

    /// The protocols that need a witness table.
    func witnessTableCount(_ t: BridgedASTType) throws(SlwError) -> Int {
        var t = t
        while t.node.kind == .existentialMetatype { t = t.node.children[0] }
        return t.node.protocols.reduce(0) { $0 + ($1.bridged.ProtocolDecl_isMarkerProtocol() ? 0 : 1) }
    }

    private func existential(_ t: BridgedASTType) throws(SlwError) -> SlwLayout {
        let p = t.node.protocols
        if p.count == 1 && ast.isStdlibDecl(p[0], "Error") { return heapPointer }
        let tables = try witnessTableCount(t)
        var b = SlwRecordBuilder()
        if t.isClassExistential() {
            try b.add(heapPointer)
            for _ in 0 ..< tables { try b.add(witnessTable) }
            let l = b.finish()
            l.isTrivial = false
            return l
        }
        let size = 32 + 8 * tables
        let l = SlwLayout(.opaque, size: size, align: 8, spare: SlwBits(count: size * 8), xiCount: SlwLayouts.leastValidPointer, .pointer(offset: 24, bias: 0))
        l.isTrivial = false; l.isLoadable = false; l.special = .existential
        return l
    }

    /// `unowned` and `unowned(unsafe)`: of a class, of a class existential, or optional.
    private func referenceStorage(_ n: NsilTypeNode) throws(SlwError) -> SlwLayout {
        var referent = n.children[0], isOptional = false
        if referent.isOptional() { referent = referent.node.children[0]; isOptional = true }
        let ref: SlwRef = n.kind == .unownedStorage ? .unowned : .none
        let l = try layout(referent)
        guard l.size >= 8, case .pointer? = l.scalarInhabitants else { throw SlwError("no layout for a reference to " + slwName(referent)) }
        var scalars = [SlwLeaf(offset: 0, type: .i64, ref: ref)], at = 8
        while at < l.size { scalars.append(SlwLeaf(offset: at, type: .i64)); at += 8 }
        let r = SlwLayout(.scalars(scalars), size: l.size, align: 8, spare: l.spare, xiCount: SlwLayouts.leastValidPointer - (isOptional ? 1 : 0),
                          .pointer(offset: 0, bias: isOptional ? 1 : 0))
        r.isTrivial = ref == .none
        r.high = l.high
        return r
    }

    // MARK: Nominal types

    private func finish(_ b: SlwRecordBuilder, _ t: BridgedASTType) -> SlwLayout {
        let l = b.finish()
        l.isTrivial = !b.fields.contains { !$0.layout.isTrivial }
        l.isLoadable = !b.fields.contains { !$0.layout.isLoadable }
        return l
    }

    /// The type of a field or payload in `t`, lowered as it is stored: a metatype whose
    /// own type is a parameter in the declaration has a word, others none.
    func memberType(_ declared: BridgedASTType, in t: BridgedASTType) -> BridgedASTType {
        if !declared.hasTypeParameter() { return ast.lower(declared, opaquePattern: false) }
        let sig = (t.node.decl.decl as? NominalTypeDecl)?.nsilSignature ?? BridgedGenericSignature()
        return ast.lower(declared.subst(t.getContextSubstitutionMap()), pattern: declared, in: sig)
    }

    /// The declared type with the declaration's parameters as archetypes, which carry
    /// what the signature requires.
    private func inEnvironment(_ declared: BridgedASTType, _ d: NominalTypeDecl) -> BridgedASTType {
        if !declared.hasTypeParameter() || d.nsilSignature.isNull { return declared }
        let s = d.nsilSignature
        return declared.subst(ast.substitutionMap(s, s.node.params.map { ast.archetype(.primary, $0, s) }))
    }

    private func nominal(_ t: BridgedASTType, _ d: NominalTypeDecl) throws(SlwError) -> SlwLayout {
        let info = declInfo(d), traits = d.nsilTraits
        if traits.contains(.unreferenceableStorage) {
            func unknown() -> SlwError { SlwError("the raw layout of " + slwName(t) + " is not known") }
            guard let raw = d.nsilRawLayout else { throw unknown() }
            var size = raw.size, align = raw.alignment
            if raw.like.type != nil {
                let subs = t.getContextSubstitutionMap()
                let like = try layout(ast.lower(raw.like.subst(subs), opaquePattern: false))
                if like.isDynamic { throw unknown() }
                size = like.size; align = like.align
                if raw.count.type != nil {
                    let n = raw.count.subst(subs).node
                    guard n.kind == .integer, n.a >= 0, n.a <= SlwLayouts.maxSize / max(1, like.stride) else { throw unknown() }
                    size = like.stride * n.a
                }
            }
            guard size >= 0, size <= SlwLayouts.maxSize, align > 0, align <= 1 << 16, align & (align - 1) == 0 else { throw unknown() }
            let l = SlwLayout(.opaque, size: size, align: align, spare: SlwBits(count: size * 8))
            l.isTrivial = false; l.isLoadable = false
            if d.nsilResolve().destructor != nil { l.deinitOf = t }
            return l
        }
        guard d.nsilLayoutIsKnown else { throw SlwError("the layout of " + slwName(t) + " is not known") }
        let l: SlwLayout
        if d is EnumDecl { l = try enumeration(t, d, info) } else {
            var b = SlwRecordBuilder()
            for f in d.nsilFields { try b.add(try layout(memberType(f.nsilInterfaceType, in: t))) }
            if info.alignment > b.align {
                if info.alignment & (info.alignment - 1) != 0 { throw SlwError("bad alignment of " + slwName(t)) }
                b.align = info.alignment
            }
            if info.isC && b.size > 0 {
                let end = slwAlign(b.size, b.align)
                b.spare.append((end - b.size) * 8, set: true)
                b.size = end
            }
            l = finish(b, t)
        }
        if d.nsilResolve().destructor != nil { l.isTrivial = false; l.deinitOf = t }
        return l
    }

    private func enumeration(_ t: BridgedASTType, _ d: NominalTypeDecl, _ info: SlwDeclInfo) throws(SlwError) -> SlwLayout {
        var cases: [SlwLayout?] = []
        var genericPayload = false, trivial = true, loadable = true
        for c in d.nsilCases {
            guard c.nsilInterfaceType.type != nil else { cases.append(nil); continue }
            // Whether a case has a payload is decided once for all instances of the type.
            let declared = c.nsilInterfaceType
            if declared.node.kind == .box { cases.append(heapPointer); trivial = false; continue }
            let p = try layout(memberType(declared, in: t))
            let o = declared.hasTypeParameter() ? try layout(ast.lower(inEnvironment(declared, d), opaquePattern: false)) : p
            if o.isDynamic { genericPayload = true }
            if !p.isTrivial { trivial = false }
            if !p.isLoadable { loadable = false }
            cases.append(o.isEmpty && o.isTrivial ? nil : p)
            if p.isDynamic { return .dynamic() }
        }
        let l: SlwLayout
        if info.isC {
            guard d.nsilResolve().rawType.type != nil else { throw SlwError("the raw type of " + slwName(t) + " is not known") }
            l = try layout(d.nsilResolve().rawType)
        } else {
            let e = try SlwEnum(cases, optimize: !genericPayload)
            if e.usesHighBits { throw SlwError("the enum " + slwName(t) + " keeps its tag in a metatype's or witness table's bits, which are set in the kernel") }
            l = try e.layout()
        }
        l.isTrivial = trivial; l.isLoadable = loadable
        return l
    }

    // MARK: Heap objects

    /// The fields of a class instance, those of its superclasses first. `size` is not
    /// rounded up to the alignment.
    func classInstance(_ t: BridgedASTType) throws(SlwError) -> SlwLayout {
        guard let key = t.type, t.node.decl.decl is ClassDecl else { throw SlwError(slwName(t) + " is not a class") }
        if let l = classCache[key] { return l }
        var chain: [BridgedASTType] = [], at = t
        while at.type != nil, at.node.decl.decl is ClassDecl {
            if chain.count > 1000 { throw SlwError("too many superclasses of " + slwName(t)) }
            chain.append(at)
            at = at.getSuperClassType()
        }
        var b = SlwRecordBuilder(heapObject: ())
        for c in chain.reversed() {
            guard let d = c.node.decl.decl as? ClassDecl, d.nsilLayoutIsKnown else { throw SlwError("the layout of " + slwName(c) + " is not known") }
            for f in d.nsilFields { try b.add(try layout(memberType(f.nsilInterfaceType, in: c))) }
        }
        let l = b.finish()
        if l.isDynamic { throw SlwError("the layout of " + slwName(t) + " depends on type parameters") }
        classCache[key] = l
        return l
    }
}

extension SlwLayout {
    /// `inhabitants` if it is about a pointer, looking into records.
    var scalarInhabitants: Inhabitants? {
        var l = self
        for _ in 0 ..< SlwLayouts.maxDepth {
            switch l.inhabitants {
            case .pointer: return l.inhabitants
            case .field(let f): l = f.layout
            default: return nil
            }
        }
        return nil
    }
}

/// For messages.
func slwName(_ t: BridgedASTType) -> String {
    if t.type == nil { return "(none)" }
    let s = nsilDescribe(t)
    return s.utf8.count <= 300 ? s : String(decoding: Array(s.utf8.prefix(300)), as: UTF8.self) + "..."
}
