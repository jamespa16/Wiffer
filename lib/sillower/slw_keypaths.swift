// Key paths: `keypath` makes an object that nobody allocates, as swiftc does for Embedded
// Swift (GenKeyPath.cpp's emitStaticKeyPathInstance). KeyPath.swift walks it:
//
//    0   the class: KeyPath, WritableKeyPath or ReferenceWritableKeyPath of <Root, Value>
//    8   the count of an object that is never freed
//   16   -offset - 1 if the value is a part of the root at a fixed offset, or 0
//   24   how many bytes the components take (from 32 on), and flags
//   32   the components, each a header and what belongs to it; between two of them the
//        metadata of the type in the middle, at a multiple of 8
//
// With captured subscript arguments that object is a template: each `keypath` allocates a
// copy of it and puts its arguments there.

/// The bits of swift/shims/KeyPath.h.
private enum SlwKeyPathBits {
    static let trivial: UInt32 = 0x8000_0000, referencePrefix: UInt32 = 0x4000_0000, isSingle: UInt32 = 0x2000_0000
    static let maxSize = 0x00FF_FFFF
    static let structure: UInt32 = 1 << 24, computed: UInt32 = 2 << 24, class_: UInt32 = 3 << 24, optional: UInt32 = 4 << 24
    static let endOfReferencePrefix: UInt32 = 0x8000_0000
    static let isMutable: UInt32 = 0x0080_0000, maxOffset = 0x007F_FFFC, offsetFollows: UInt32 = 0x007F_FFFF
    static let isMutating: UInt32 = 0x0080_0000, isSettable: UInt32 = 0x0040_0000, hasArguments: UInt32 = 0x0008_0000
}

struct SlwKeyPath {
    var symbol: Int32
    var type: BridgedASTType
    var size = 0, align = 16
    /// What is captured: the operand, its layout, and where it goes.
    var captured: [(operand: Int, layout: SlwLayout, at: Int)] = []
}

private struct SlwKeyPathWriter {
    var c = SlwConstant(size: SlwKeyPathWriter.start)
    static let start = 32
    var size: Int { c.bytes.count }

    mutating func add(_ v: UInt64, _ n: Int) { let at = size; c.bytes += [UInt8](repeating: 0, count: n); c.put(v, at: at, size: n) }
    mutating func align(_ n: Int) { while size % n != 0 { c.bytes.append(0) } }
    mutating func add(symbol s: Int32, _ addend: Int64 = 0) { c.relocs.append(CgDataReloc(offset: size, symbol: s, addend: addend)); add(0, 8) }
}

extension SlwModule {
    func keyPath(_ i: KeyPathInst) throws(SlwError) -> SlwKeyPath {
        guard let p = i.bridged.nsilKeyPath else { throw SlwError("no pattern") }
        let declared = try keyPathClass(i.type.bridged.ast)
        let map = i.bridged.KeyPathInst_getSubstitutionMap()
        func concrete(_ t: BridgedASTType) throws(SlwError) -> BridgedASTType {
            let u = map.isEmpty() ? t : t.subst(map)
            if u.hasTypeParameter() || u.hasArchetype() { throw SlwError("a key path of the generic type " + slwName(u)) }
            return u
        }

        /// What the whole path can do so far. Its object says that, whatever the instruction's
        /// type is: `as? WritableKeyPath` and `==` look at it.
        var ability: StaticString = "WritableKeyPath"
        var out = SlwKeyPath(symbol: -1, type: declared), w = SlwKeyPathWriter()
        var root = try concrete(p.root), flat: Int? = 0, headers: [Int] = [], endOfPrefix: Int? = nil
        for (n, c) in p.components.enumerated() {
            if n > 0 { w.align(8); w.add(symbol: try fullMetadata(root), 8) }
            headers.append(w.size)
            if c.external != nil { throw SlwError("a component of another module") }
            var writesThroughReference = false
            switch c.kind {
            case .storedProperty, .tupleElement:
                let (offset, isClass, isLet) = try place(c, in: root)
                w.add(UInt64((isClass ? SlwKeyPathBits.class_ : SlwKeyPathBits.structure) | (isLet ? 0 : SlwKeyPathBits.isMutable)
                             | (offset <= SlwKeyPathBits.maxOffset ? UInt32(offset) : SlwKeyPathBits.offsetFollows)), 4)
                if offset > SlwKeyPathBits.maxOffset { w.add(UInt64(offset), 4) }
                writesThroughReference = isClass && !isLet
                if isLet { ability = "KeyPath" }
                flat = isClass ? nil : flat.map { $0 + offset }
            case .optionalChain, .optionalWrap, .optionalForce:
                w.add(UInt64(SlwKeyPathBits.optional | (c.kind == .optionalChain ? 0 : c.kind == .optionalWrap ? 1 : 2)), 4)
                let next = try concrete(c.type), (whole, part) = c.kind == .optionalWrap ? (next, root) : (root, next)
                guard whole.isOptional(), let w = whole.node.children.first, w.type == part.type else { throw SlwError("not an optional: " + slwName(whole)) }
                if c.kind != .optionalForce { ability = "KeyPath" }
                flat = nil
            case .gettableProperty, .settableProperty:
                guard let getter = c.getter, !getter.isGeneric else { throw SlwError("a generic getter") }
                let isSettable = c.kind == .settableProperty
                guard isSettable == (c.setter != nil), c.setter?.isGeneric != true else { throw SlwError("a generic setter") }
                let isMutating = try c.setter.map { f throws(SlwError) in try changesItsBase(f) } ?? false
                w.add(UInt64(SlwKeyPathBits.computed | (isSettable ? SlwKeyPathBits.isSettable : 0) | (isMutating ? SlwKeyPathBits.isMutating : 0)
                             | (c.indices.isEmpty ? 0 : SlwKeyPathBits.hasArguments)), 4)
                w.add(0, 4)
                // What `==` compares. A generic function has no address, and nothing
                // describes a class's methods here: the getter stands for them.
                var id = getter
                switch c.id {
                case .function(let f): if !f.isGeneric { id = f }
                case .method: break
                case .none, .property: throw SlwError("a computed property that nothing identifies")
                }
                w.add(symbol: try symbol(id)); w.add(symbol: try symbol(getter))
                if let s = c.setter { w.add(symbol: try symbol(s)) }
                writesThroughReference = isSettable && !isMutating
                if !isSettable { ability = "KeyPath" }
                flat = nil
                if !c.indices.isEmpty { try addArguments(c, i, &w, &out) }
            }
            if writesThroughReference {
                // Whatever is before it is only read.
                ability = "ReferenceWritableKeyPath"
                if n > 0 { endOfPrefix = n - 1 }
            }
            root = try concrete(c.type)
        }
        let bytes = w.size - SlwKeyPathWriter.start
        // At -Onone KeyPath.swift reads a word after the components that only other platforms
        // have, and ignores it.
        w.align(8); w.add(0, 8)
        guard bytes <= SlwKeyPathBits.maxSize else { throw SlwError("too many components") }
        guard let d = layouts.ast.stdlibDecl(ability) else { throw SlwError("the standard library's key paths are not known") }
        out.type = layouts.ast.nominalType(d, declared.node.children)
        w.c.relocs.append(CgDataReloc(offset: 0, symbol: try metadata(out.type), addend: 8))
        w.c.put(~0, at: 8, size: 8)
        if let flat { w.c.put(UInt64(bitPattern: -Int64(flat) - 1), at: 16, size: 8) }
        w.c.put(UInt64(UInt32(bytes) | SlwKeyPathBits.trivial | (p.components.count == 1 ? SlwKeyPathBits.isSingle : 0)
                       | (endOfPrefix == nil ? 0 : SlwKeyPathBits.referencePrefix)), at: 24, size: 4)
        if let n = endOfPrefix { w.c.put(w.c.word(headers[n]) & 0xFFFF_FFFF | UInt64(SlwKeyPathBits.endOfReferencePrefix), at: headers[n], size: 4) }
        out.size = w.size
        out.symbol = try constant(w.c, align: 16)
        return out
    }

    /// `any WritableKeyPath<Root, Value> & Sendable` is one, too.
    private func keyPathClass(_ t: BridgedASTType) throws(SlwError) -> BridgedASTType {
        for c in t.node.kind == .existential ? t.node.children : [t] where c.node.decl.decl is ClassDecl && c.node.children.count == 2 { return c }
        throw SlwError("the class of " + slwName(t))
    }

    /// Where a stored property or an element is in `root`.
    private func place(_ c: NsilKeyPathComponent, in root: BridgedASTType) throws(SlwError) -> (offset: Int, isClass: Bool, isLet: Bool) {
        func field(_ l: SlwLayout, _ k: Int) throws(SlwError) -> Int {
            guard !l.isDynamic, case .record(let fields) = l.shape, k >= 0, k < fields.count else { throw SlwError("no such field in " + slwName(root)) }
            return fields[k].offset
        }
        func own() throws(SlwError) -> SlwLayout { try layouts.layout(layouts.ast.lower(root, opaquePattern: false)) }
        if c.kind == .tupleElement {
            guard root.node.kind == .tuple else { throw SlwError(slwName(root) + " is not a tuple") }
            return (try field(try own(), c.element), false, false)
        }
        guard let v = c.property as? VarDecl else { throw SlwError("not a stored property of " + slwName(root)) }
        let isLet = v.nsilFlags.contains(.isLet)
        func index(_ d: NominalTypeDecl) -> Int? { d.nsilFields.firstIndex { $0 === v } }
        if let d = root.node.decl.decl as? ClassDecl {
            // The fields of superclasses come first.
            var chain: [ClassDecl] = [d], at = root.getSuperClassType()
            while at.type != nil, let s = at.node.decl.decl as? ClassDecl {
                if chain.count > 1000 { throw SlwError("too many superclasses of " + slwName(root)) }
                chain.append(s)
                at = at.getSuperClassType()
            }
            var before = 0
            for s in chain.reversed() {
                if let k = index(s) { return (try field(try layouts.classInstance(root), before + k), true, isLet) }
                before += s.nsilFields.count
            }
        } else if let d = root.node.decl.decl as? NominalTypeDecl, let k = index(d) { return (try field(try own(), k), false, isLet) }
        throw SlwError("no such field in " + slwName(root))
    }

    /// A setter takes the new value and then the base, which is `inout` if the setter is mutating.
    private func changesItsBase(_ setter: Function) throws(SlwError) -> Bool {
        guard let f = setter.loweredFunctionType.rawType.bridged.node.function, f.parameters.count >= 2 else { throw SlwError("a setter of another type") }
        let c = f.parameters[1].convention
        return c == .Indirect_Inout || c == .Indirect_InoutAliasable
    }

    /// The size of what is captured, the functions for it, and place for it.
    private func addArguments(_ c: NsilKeyPathComponent, _ i: KeyPathInst, _ w: inout SlwKeyPathWriter, _ out: inout SlwKeyPath) throws(SlwError) {
        guard let equals = c.equals, let hash = c.hash, !equals.isGeneric, !hash.isGeneric else { throw SlwError("captured arguments that can't be compared") }
        var b = SlwRecordBuilder(), list: [(Int, SlwLayout)] = []
        for x in c.indices {
            guard x.operand >= 0, x.operand < i.operands.count else { throw SlwError("too few operands") }
            let l = try layouts.layout(i.operands[x.operand].value.type.objectType.bridged)
            if l.isDynamic { throw SlwError("a captured argument of a generic type") }
            try b.add(l)
            list.append((x.operand, l))
        }
        let l = b.finish()
        guard l.align <= 16, case .record(let fields) = l.shape, fields.count == list.count else { throw SlwError("captured arguments with this alignment") }
        // Its padding is written for the place 8 bytes after a multiple of 16.
        let padding = l.align > 8 ? 8 : 0
        w.add(UInt64(l.size) | (padding == 0 ? 0 : 1 << 62 | 1 << 63), 8)
        w.add(symbol: try argumentWitnesses(l, equals, hash))
        w.add(0, padding)
        guard w.size % max(l.align, 1) == 0 else { throw SlwError("captured arguments with this alignment") }
        for (k, x) in list.enumerated() { out.captured.append((x.0, x.1, w.size + fields[k].offset)) }
        w.add(0, l.size)
        out.align = max(out.align, l.align)
    }

    /// Destroy (0: nothing to do), copy, compare and hash captured arguments.
    private func argumentWitnesses(_ l: SlwLayout, _ equals: Function, _ hash: Function) throws(SlwError) -> Int32 {
        var c = SlwConstant(size: 32)
        func helper(_ op: SlwCount) -> Int32 {
            let s = module.symbol(".Lslw.arguments.\(argumentHelpers)", .internal)
            argumentHelpers += 1
            helpers.append((s, .keyPathArguments(op, l)))
            return s
        }
        if !l.isTrivial { c.relocs.append(CgDataReloc(offset: 0, symbol: helper(.destroy))) }
        c.relocs.append(CgDataReloc(offset: 8, symbol: helper(.copy)))
        c.relocs.append(CgDataReloc(offset: 16, symbol: try symbol(equals)))
        c.relocs.append(CgDataReloc(offset: 24, symbol: try symbol(hash)))
        return try constant(c, align: 8)
    }

    private func constant(_ c: SlwConstant, align: Int) throws(SlwError) -> Int32 {
        let s = module.symbol(".Lslw.keypath.\(keyPathCount)", .internal)
        keyPathCount += 1
        try cg { () throws(CgError) in try self.module.define(CgData(symbol: s, bytes: c.bytes, size: c.bytes.count, align: align, relocs: c.relocs, writable: false)) }
        return s
    }
}

extension SlwFunctionLowering {
    func keyPath(_ i: KeyPathInst) throws(SlwError) {
        let k = try m.keyPath(i)
        if k.captured.isEmpty { try define(i, f.symaddr(k.symbol)); return }
        // The fields and everything after them are the template's.
        let o = try runtimeCall("swift_allocObject", [try metadataAddress(k.type), f.iconst(.i64, Int64(k.size)), f.iconst(.i64, Int64(k.align - 1))], returns: [.i64])
        try cg { () throws(CgError) in try f.copyMemory(f.ptradd(o, 16), f.symaddr(k.symbol, 16), size: k.size - 16) }
        for c in k.captured {
            let v = try operand(i, c.operand), to = f.ptradd(o, Int64(c.at))
            if v.type.isAddress { try copy(c.layout, from: try scalar(i, c.operand), to: to) } else { try store(try value(of: v), c.layout, to) }
        }
        try define(i, o)
    }

    /// (arguments, size), or (from, to, size).
    func runKeyPathArguments(_ op: SlwCount, _ l: SlwLayout, _ symbol: Int32) throws(SlwError) {
        f.begin(symbol: symbol, sig: try m.swallow(op == .destroy ? 2 : 3, []))
        f.clearsCarry = true
        if op == .destroy { try count(.destroy, l, at: f.arg(0)) } else { try copyAddress(l, from: f.arg(0), to: f.arg(1), take: false, initialize: true) }
        f.ret()
    }
}
