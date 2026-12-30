// Existentials, witness tables, and the metadata that says how to copy and destroy a value
// of a type that isn't known. The runtime (EmbeddedRuntime.swift, EmbeddedCasting.swift)
// reads these, so all have upstream's layout:
//
//   any P             the value in three words or, if it is larger, a box; the metadata; a
//                     witness table per protocol
//   any P, a class    the reference, a witness table per protocol
//   any Error         a box: header, metadata, witness table, value
//   metadata          at -8 the value witnesses; the kind, or a class's superclass
//   witness table     a word that is null, then an entry for each requirement

/// Of a type's value witness table, what is used of it.
enum SlwValueWitness: Hashable {
    static let destroyAt = 8, copyAt = 16, takeAt = 32, getTagAt = 48, storeTagAt = 56, sizeAt = 64, strideAt = 72, flagsAt = 80
    static let nonTrivial = 0x10000, nonInline = 0x20000
    case destroy, copy, take
    /// Which case an Optional of the type is, and making it one. Only key paths ask.
    case getTag, storeTag
}

/// What works on existentials of all types.
enum SlwExistentialHelper: String {
    /// (existential) -> where the value goes. The metadata is in place.
    case allocate
    /// (existential, metadata) -> where the value is
    case project
    /// The same for a value that is going to change: its box must have no other user.
    case projectUnique
    /// (existential)
    case destroy
    /// (to, from, metadata): the three words
    case copy
    /// (box) -> where the error is
    case projectError
    /// A box's metadata has it: the object is `self`.
    case destroyError
}

/// How a witness table is found from one that is at hand: through the entries of others.
struct SlwTablePath {
    var proto: ProtocolDecl
    var table: Int32
    var steps: [(proto: ProtocolDecl, entry: Int)] = []
}

/// The value in an existential that was opened.
struct SlwOpened {
    /// A class instance; its metadata is in it.
    var reference: Int32 = -1
    var metadata: Int32 = -1
    var tables: [SlwTablePath] = []
}

/// A type parameter in a function's body: what was opened, by number, or one of the function's own.
struct SlwArchetype: Hashable {
    var opened = -1
    var parameter: UInt = 0
    /// `t`: an archetype whose interface type is `root` or a member of it.
    init?(_ t: BridgedASTType, root: BridgedASTType) {
        switch t.node.a {
        case NsilArchetypeKind.primary.rawValue: parameter = UInt(bitPattern: root.type)
        case NsilArchetypeKind.pack.rawValue: return nil
        default: opened = t.node.b
        }
    }
}

struct SlwWitnessTable {
    var symbol: Int32
    var table: NsilWitnessTable
    /// Entry to symbol and addend.
    var entries: [Int: (symbol: Int32, addend: Int64)] = [:]
}

struct SlwTypeMetadata {
    var symbol: Int32
    var type: BridgedASTType
    /// -1: nobody asked how to copy it.
    var witnesses: Int32 = -1
}

private func slwKey(_ p: ProtocolDecl) -> UInt { UInt(bitPattern: SwiftObject(p)) }
func slwIsMarker(_ p: ProtocolDecl) -> Bool { p.bridged.ProtocolDecl_isMarkerProtocol() }

extension SlwLayout {
    /// Fits the three words of an existential.
    var isInline: Bool { size <= 24 && align <= 8 }

    /// It can't be copied: there is a value with a `deinit` in it.
    var hasDeinit: Bool {
        if isTrivial { return false }
        if deinitOf != nil { return true }
        switch shape {
        case .scalars, .dynamic, .opaque: return false
        case .record(let fields): return fields.contains { $0.layout.hasDeinit }
        case .array(let e, _): return e.hasDeinit
        case .enumeration(let e): return e.payloads.contains { $0?.hasDeinit ?? false }
        }
    }

    /// A copy isn't the same bytes: there are weak references or existentials in it.
    var isCopiedInPlace: Bool {
        if isTrivial { return false }
        switch shape {
        case .scalars, .dynamic: return false
        case .opaque: return special != .none
        case .record(let fields): return fields.contains { $0.layout.isCopiedInPlace }
        case .array(let e, _): return e.isCopiedInPlace
        case .enumeration(let e): return e.payloads.contains { $0?.isCopiedInPlace ?? false }
        }
    }
}

// MARK: Tables

extension SlwModule {
    /// The entries of every witness table of the protocol: they are all the same ones.
    func requirements(_ p: ProtocolDecl) throws(SlwError) -> [BridgedWitnessTableEntry] {
        if requirementLists.isEmpty {
            for t in sil.witnessTables where !t.isDeclaration && t.conformance.isValid() {
                let k = slwKey(t.conformance.node.proto)
                if requirementLists[k] == nil { requirementLists[k] = t.entries }
            }
        }
        guard let r = requirementLists[slwKey(p)] else { throw SlwError("no witness table of the protocol " + slwDeclName(p)) }
        return r
    }

    /// The address of the table.
    func witnessTable(_ c: BridgedConformance) throws(SlwError) -> Int32 {
        guard c.isConcrete(), let key = c.opaqueValue else { throw SlwError("a conformance that isn't known") }
        if let s = witnessSymbols[key] { return s }
        // With `separate` every object names it the same; Wld finds one that isn't here.
        let shared = "slw.witnesses." + slwName(c.getType()) + ": " + slwDeclName(c.node.proto)
        guard let t = concreteTable(c) else {
            if separate {
                let s = module.symbol(shared, .external)
                witnessSymbols[key] = s
                return s
            }
            throw SlwError("no witness table for " + slwName(c.getType()) + ": " + slwDeclName(c.node.proto))
        }
        guard t.entries.count == (try requirements(c.node.proto)).count else { throw SlwError("witness tables of one protocol with different entries") }
        let s = separate ? module.symbol(shared, .weakHidden) : module.symbol(".Lslw.witnesses.\(witnessSymbols.count)", .internal)
        witnessSymbols[key] = s
        // Several conformances can lead to one table.
        if witnessTables.contains(where: { $0.symbol == s }) { return s }
        witnessTables.append(SlwWitnessTable(symbol: s, table: t))
        return s
    }

    /// The table with which the class or the one that it inherits from conforms.
    func witnessTable(_ t: BridgedASTType, _ p: ProtocolDecl) throws(SlwError) -> Int32? {
        guard let x = classTable(t, p) else { return nil }
        return try witnessTable(x.conformance)
    }
    /// A class has its superclass's table if it has none of its own.
    private func concreteTable(_ c: BridgedConformance) -> NsilWitnessTable? {
        if let t = sil.witnessTable(of: c), !t.isDeclaration { return t }
        return classTable(c.getType(), c.node.proto)
    }
    private func classTable(_ t: BridgedASTType, _ p: ProtocolDecl) -> NsilWitnessTable? {
        var u = t
        if u.type != nil && u.node.kind == .archetype { u = u.getSuperClassType() }
        for _ in 0 ..< 1000 {
            guard u.type != nil else { return nil }
            for t in sil.witnessTables where !t.isDeclaration && t.conformance.isValid() && t.conformance.node.proto === p && t.conformance.getType().type == u.type { return t }
            guard u.node.decl.decl is ClassDecl else { return nil }
            u = u.getSuperClassType()
        }
        return nil
    }

    /// Some code reads this entry.
    func want(_ p: ProtocolDecl, _ entry: Int) { wantedEntries[slwKey(p), default: []].insert(entry) }

    /// Asks for what is behind the entries that are read by now. False: nothing new.
    func requestWitnesses() throws(SlwError) -> Bool {
        var isNew = false, k = 0
        while k < witnessTables.count {
            let t = witnessTables[k].table, all = t.entries
            // Another object's code can get hold of the table.
            let wanted = separate ? Array(all.indices) : (wantedEntries[slwKey(t.conformance.node.proto)] ?? []).sorted()
            for n in wanted where n < all.count && witnessTables[k].entries[n] == nil {
                isNew = true
                var to: (symbol: Int32, addend: Int64) = (-1, 0)
                switch all[n].storage {
                case .invalid: break
                case .method(_, let f): if let f = f.obj?.getAs(Function.self) { to.symbol = try symbol(f) }
                case .associatedType(_, let u): to = (try fullMetadata(u.getRawType()), 8)
                case .associatedConformance(_, let c), .baseProtocol(_, let c): to.symbol = try witnessTable(c)
                }
                witnessTables[k].entries[n] = to
            }
            k += 1
        }
        return isNew
    }

    func writeWitnessTables() throws(SlwError) {
        for t in witnessTables {
            var d = CgData(symbol: t.symbol, size: 8 + 8 * t.table.entries.count, writable: false)
            for (n, to) in t.entries.sorted(by: { $0.key < $1.key }) where to.symbol >= 0 {
                d.relocs.append(CgDataReloc(offset: 8 + 8 * n, symbol: to.symbol, addend: to.addend))
            }
            let data = d
            try cg { () throws(CgError) in try self.module.define(data) }
        }
    }

    // MARK: Metadata

    /// Eight bytes before an address that stands for the type.
    func typeSymbol(_ t: BridgedASTType) throws(SlwError) -> Int32 {
        let k = UInt(bitPattern: t.type)
        if let n = typeMetadata[k] { return typeList[n].symbol }
        let l = try? layouts.layout(layouts.ast.lower(t, opaquePattern: true))
        // Casts compare addresses: all objects must have the same. Two modules' types with
        // the same name and size would be taken for one.
        let s = separate ? module.symbol("slw.type.\(slwName(t)).\(l?.size ?? 0)", .weakHidden) : module.symbol(".Lslw.type.\(typeList.count)", .internal)
        typeMetadata[k] = typeList.count
        typeList.append(SlwTypeMetadata(symbol: s, type: t))
        if separate || walksKeyPaths { _ = try fullMetadata(t) }
        return s
    }

    /// The same for code that copies or destroys values by it. Not for archetypes.
    func fullMetadata(_ t: BridgedASTType) throws(SlwError) -> Int32 {
        if t.node.decl.decl is ClassDecl {
            try wantReferenceWitnesses()
            return try metadata(t)
        }
        let s = try typeSymbol(t)
        guard let n = typeMetadata[UInt(bitPattern: t.type)], typeList[n].witnesses < 0 else { return s }
        // Values of unknown types are stored as abstractly as can be.
        let l = try layouts.layout(layouts.ast.lower(t, opaquePattern: true))
        if l.isDynamic { throw SlwError("the metadata of " + slwName(t)) }
        typeList[n].witnesses = try valueWitnesses(l)
        return s
    }

    /// From now on every class's metadata says how to copy a reference.
    func wantReferenceWitnesses() throws(SlwError) {
        if referenceWitnesses < 0 { referenceWitnesses = try valueWitnesses(layouts.heapPointer) }
    }

    private func valueWitnesses(_ l: SlwLayout) throws(SlwError) -> Int32 {
        // Types of one size can have different ways to be an Optional's nil.
        let key: SlwBoxKey = l.isTrivial && (!walksKeyPaths || l.xiCount == 0) ? .plain(l.size, l.align) : .layout(ObjectIdentifier(l))
        if let s = witnessesByLayout[key] { return s }
        let n = witnessesByLayout.count, s = module.symbol(".Lslw.values.\(n)", .internal)
        witnessesByLayout[key] = s; keyLayouts.append(l)
        func helper(_ w: SlwValueWitness, _ name: String) -> Int32 {
            let h = module.symbol(".Lslw.\(name).value.\(n)", .internal)
            helpers.append((h, .valueWitness(w, l)))
            return h
        }
        let copy = l.hasDeinit ? -1 : helper(.copy, "copy")
        var bytes = [UInt8](repeating: 0, count: 88)
        func put(_ v: Int, _ at: Int, _ size: Int) { for k in 0 ..< size { bytes[at + k] = UInt8(truncatingIfNeeded: v >> (8 * k)) } }
        put(l.size, SlwValueWitness.sizeAt, 8)
        put(l.stride, SlwValueWitness.strideAt, 8)
        put(l.align - 1 | (l.isTrivial ? 0 : SlwValueWitness.nonTrivial) | (l.isInline ? 0 : SlwValueWitness.nonInline), SlwValueWitness.flagsAt, 4)
        var relocs = [CgDataReloc(offset: SlwValueWitness.destroyAt, symbol: helper(.destroy, "destroy")),
                      CgDataReloc(offset: SlwValueWitness.takeAt, symbol: l.isTrivial ? copy : helper(.take, "take"))]
        if copy >= 0 { relocs.append(CgDataReloc(offset: SlwValueWitness.copyAt, symbol: copy)) }
        if walksKeyPaths {
            relocs.append(CgDataReloc(offset: SlwValueWitness.getTagAt, symbol: helper(.getTag, "getTag")))
            relocs.append(CgDataReloc(offset: SlwValueWitness.storeTagAt, symbol: helper(.storeTag, "storeTag")))
        }
        try cg { () throws(CgError) in try self.module.define(CgData(symbol: s, bytes: bytes, size: 88, relocs: relocs, writable: false)) }
        return s
    }

    /// What EmbeddedCasting.swift tells types apart by, and what an existential is stored as.
    private func kind(_ t: BridgedASTType) -> (kind: Int, more: Int?) {
        switch t.node.kind {
        case .tuple: return (0x301, nil)
        case .function, .silFunction: return (0x302, nil)
        case .metatype: return (0x304, nil)
        case .existentialMetatype: return (0x306, nil)
        case _ where t.node.kind == .existential || t.node.decl.decl is ProtocolDecl:
            let p = t.node.protocols
            return (0x303, p.count == 1 && layouts.ast.isStdlibDecl(p[0], "Error") ? 2 : t.isClassExistential() ? 1 : 0)
        default: return (t.isOptional() ? 0x202 : t.node.decl.decl is EnumDecl ? 0x201 : 0x200, nil)
        }
    }

    func writeTypeMetadata() throws(SlwError) {
        for t in typeList {
            let k = kind(t.type)
            var bytes = [UInt8](repeating: 0, count: k.more == nil ? 16 : 24)
            bytes[8] = UInt8(k.kind & 0xFF); bytes[9] = UInt8(k.kind >> 8)
            if let m = k.more { bytes[16] = UInt8(m) }
            let d = CgData(symbol: t.symbol, bytes: bytes, size: bytes.count, relocs: t.witnesses < 0 ? [] : [CgDataReloc(offset: 0, symbol: t.witnesses)], writable: false)
            try cg { () throws(CgError) in try self.module.define(d) }
        }
    }

    // MARK: Helpers

    func helper(_ h: SlwExistentialHelper) -> Int32 {
        let s = module.symbol(".Lslw.existential." + h.rawValue, .internal)
        if existentialHelpers.insert(s).inserted { helpers.append((s, .existential(h))) }
        return s
    }
    func signature(_ h: SlwExistentialHelper) throws(SlwError) -> Int32 {
        switch h {
        case .allocate, .projectError: return try swallow(1, [.i64])
        case .project, .projectUnique: return try swallow(2, [.i64])
        case .destroy: return try swallow(1, [])
        case .copy: return try swallow(3, [])
        case .destroyError: return try cg { () throws(CgError) in try self.module.signature(CgSignature(.swallow, [CgParam(.i64, .selfContext)], [])) }
        }
    }
    /// The signature of a Swift function with these words.
    func swallow(_ words: Int, _ results: [CgType], flag: Bool = false) throws(SlwError) -> Int32 {
        let p = [CgParam](repeating: CgParam(.i64), count: words) + (flag ? [CgParam(.i1)] : [])
        return try cg { () throws(CgError) in try self.module.signature(CgSignature(.swallow, p, results)) }
    }
}

func slwDeclName(_ d: Decl) -> String { String(decoding: UnsafeBufferPointer(start: d.nsilName.data, count: d.nsilName.count), as: UTF8.self) }

extension SlwFunctionLowering {
    func run(_ w: SlwValueWitness, _ l: SlwLayout, _ symbol: Int32) throws(SlwError) {
        if w == .getTag || w == .storeTag { try runTag(w, l, symbol); return }
        f.begin(symbol: symbol, sig: try cg { () throws(CgError) in
            w == .destroy ? try m.module.libcallSignature([.i64, .i64], []) : try m.module.libcallSignature([.i64, .i64, .i64], [.i64])
        })
        switch w {
        case .destroy: try count(.destroy, l, at: f.arg(0)); f.ret()
        case .copy: try copyAddress(l, from: f.arg(1), to: f.arg(0), take: false, initialize: true); f.ret([f.arg(0)])
        case .take: try copy(l, from: f.arg(1), to: f.arg(0)); f.ret([f.arg(0)])
        case .getTag, .storeTag: break
        }
    }
    /// (value, empty cases, metadata) -> case, or (value, case, empty cases, metadata): 0 is the
    /// payload. Upstream allows any number of empty cases; an Optional has one.
    private func runTag(_ w: SlwValueWitness, _ l: SlwLayout, _ symbol: Int32) throws(SlwError) {
        let sig = try cg { () throws(CgError) in
            w == .getTag ? try m.module.libcallSignature([.i64, .i32, .i64], [.i32]) : try m.module.libcallSignature([.i64, .i32, .i32, .i64], [])
        }
        f.begin(symbol: symbol, sig: sig)
        let o = try SlwEnum([nil, l], optimize: false).layout()
        f.trapif(f.icmp(.ne, f.arg(w == .getTag ? 1 : 2), f.iconst(.i32, 1)))
        if w == .getTag {
            var s = source(at: f.arg(0), o)
            f.ret([resize(try caseIndex(o, &s), to: .i32)])
            return
        }
        let some = f.block(), none = f.block()
        f.br(f.icmp(.eq, f.arg(1), f.iconst(.i32, 0)), some, [], none)
        f.start(some); try writeCase(o, 1, f.arg(0)); f.ret()
        f.start(none); try writeCase(o, 0, f.arg(0)); f.ret()
    }

    private func valueWitness(_ metadata: Int32, _ at: Int, _ type: CgType = .i64) -> Int32 { f.load(type, f.load(.i64, metadata, -8), Int64(at)) }
    private func destroyValue(_ metadata: Int32, _ address: Int32) throws(SlwError) {
        f.call(indirect: valueWitness(metadata, SlwValueWitness.destroyAt), try cg { () throws(CgError) in try m.module.libcallSignature([.i64, .i64], []) }, [address, metadata])
    }
    private func copyValue(_ metadata: Int32, from: Int32, to: Int32, take: Bool) throws(SlwError) {
        f.call(indirect: valueWitness(metadata, take ? SlwValueWitness.takeAt : SlwValueWitness.copyAt),
               try cg { () throws(CgError) in try m.module.libcallSignature([.i64, .i64, .i64], [.i64]) }, [to, from, metadata])
    }
    private func alignMask(_ metadata: Int32) -> Int32 {
        f.bin(.and, f.conv(.zext, valueWitness(metadata, SlwValueWitness.flagsAt, .i32), to: .i64), f.iconst(.i64, 0xFF))
    }
    /// `at` rounded up for the type.
    private func aligned(_ at: Int, _ mask: Int32) -> Int32 {
        f.bin(.and, f.bin(.add, mask, f.iconst(.i64, Int64(at))), f.bin(.xor, mask, f.iconst(.i64, -1)))
    }

    func run(_ h: SlwExistentialHelper, _ symbol: Int32) throws(SlwError) {
        f.begin(symbol: symbol, sig: try m.signature(h))
        f.clearsCarry = true
        /// Leaves the function's code at the place where the value is in a box.
        func boxed(_ metadata: Int32, _ inline: () throws(SlwError) -> Void) throws(SlwError) {
            let here = f.block(), box = f.block()
            f.br(f.icmp(.eq, f.bin(.and, valueWitness(metadata, SlwValueWitness.flagsAt, .i32), f.iconst(.i32, Int64(SlwValueWitness.nonInline))), f.iconst(.i32, 0)), here, [], box)
            f.start(here)
            try inline()
            f.start(box)
        }
        switch h {
        case .allocate:
            let metadata = f.load(.i64, f.arg(0), 24)
            try boxed(metadata) { () throws(SlwError) in f.ret([f.arg(0)]) }
            let b = f.call(try m.runtime("swift_allocBox"), try m.swallow(1, [.i64, .i64]), [metadata])
            f.store(b, f.arg(0))
            f.ret([b + 1])
        case .project:
            try boxed(f.arg(1)) { () throws(SlwError) in f.ret([f.arg(0)]) }
            f.ret([f.ptradd(f.load(.i64, f.arg(0)), aligned(16, alignMask(f.arg(1))))])
        case .projectUnique:
            try boxed(f.arg(1)) { () throws(SlwError) in f.ret([f.arg(0)]) }
            let b = f.call(try m.runtime("swift_makeBoxUnique"), try m.swallow(3, [.i64, .i64]), [f.arg(0), f.arg(1), alignMask(f.arg(1))])
            f.ret([b + 1])
        case .destroy:
            let metadata = f.load(.i64, f.arg(0), 24)
            try boxed(metadata) { () throws(SlwError) in try destroyValue(metadata, f.arg(0)); f.ret() }
            _ = try runtimeCall("swift_releaseBox", [f.load(.i64, f.arg(0))])
            f.ret()
        case .copy:
            try boxed(f.arg(2)) { () throws(SlwError) in try copyValue(f.arg(2), from: f.arg(1), to: f.arg(0), take: false); f.ret() }
            let b = f.load(.i64, f.arg(1))
            try count(.copy, .strong, b)
            f.store(b, f.arg(0))
            f.ret()
        case .projectError:
            f.ret([f.ptradd(f.arg(0), aligned(32, alignMask(f.load(.i64, f.arg(0), 16))))])
        case .destroyError:
            f.call(try m.runtime("_swift_embedded_error_destroy_impl"), try m.swallow(1, []), [f.arg(0)])
            f.ret()
        }
    }

    // MARK: Values that contain weak references or existentials

    func destroySpecial(_ l: SlwLayout, at address: Int32) throws(SlwError) {
        switch l.special {
        case .none: throw SlwError("copying or destroying this type")
        case .weak: _ = try runtimeCall("swift_weakDestroy", [address])
        case .existential: f.call(m.helper(.destroy), try m.signature(.destroy), [address])
        }
    }

    /// Makes a copy of the value at another address, where there is none.
    func copyInPlace(_ l: SlwLayout, from: Int32, to: Int32, _ offset: Int = 0) throws(SlwError) {
        let a = f.ptradd(from, Int64(offset)), b = f.ptradd(to, Int64(offset))
        if !l.isCopiedInPlace {
            try copy(l, from: a, to: b)
            try count(.copy, l, at: a)
            return
        }
        if l.deinitOf != nil { throw SlwError("a copy of a value that has a deinit") }
        switch l.shape {
        case .record(let fields): for x in fields where x.layout.size > 0 { try copyInPlace(x.layout, from: from, to: to, offset + x.offset) }
        case .array(let e, let n):
            try loop(f.iconst(.i64, Int64(n))) { (i) throws(SlwError) in
                try copyInPlace(e, from: f.ptradd(a, i, scale: Int64(e.stride)), to: f.ptradd(b, i, scale: Int64(e.stride)))
            }
        case .enumeration: f.call(m.placeCopier(l), try m.swallow(2, []), [b, a])
        case .opaque where l.special == .weak: _ = try runtimeCall("swift_weakCopyInit", [b, a], returns: [.i64])
        case .opaque:
            var at = 24
            while at < l.size { f.store(f.load(.i64, a, Int64(at)), b, Int64(at)); at += 8 }
            f.call(m.helper(.copy), try m.signature(.copy), [b, a, f.load(.i64, a, 24)])
        default: throw SlwError("copying this type")
        }
    }

    /// The code of `placeCopier`: (to, from).
    func runPlaceCopier(_ l: SlwLayout, _ symbol: Int32) throws(SlwError) {
        f.begin(symbol: symbol, sig: try m.swallow(2, []))
        f.clearsCarry = true
        guard case .enumeration(let e) = l.shape else { throw SlwError("not an enum") }
        try copy(l, from: f.arg(1), to: f.arg(0))
        var s = source(at: f.arg(1), l), targets: [(Int, CgBlockID)] = []
        let end = f.block()
        for (k, p) in e.payloads.enumerated() { if let p, !p.isTrivial { targets.append((k, f.block())) } }
        if targets.isEmpty { f.jump(end) } else { try dispatch(l, &s, targets, other: end) }
        for (k, b) in targets {
            guard let p = e.payloads[k] else { continue }
            f.start(b)
            if p.isCopiedInPlace {
                if e.isShared(with: p) && !e.pattern(k).isZero {
                    // It shares bits with the tag: the copy is made of what it is without.
                    let bare = try storage(p)
                    try copy(p, from: f.arg(1), to: bare)
                    try clearTag(e, p, bare)
                    try copyInPlace(p, from: bare, to: f.arg(0))
                    try writeCase(l, k, f.arg(0))
                } else { try copyInPlace(p, from: f.arg(1), to: f.arg(0)) }
            } else { try count(.copy, p, try payload(.memory(f.arg(1)), l, k, p)) }
            f.jump(end)
        }
        f.start(end)
        f.ret()
    }

    // MARK: Opened types

    private func load(_ p: SlwTablePath) -> Int32 {
        var t = p.table
        for s in p.steps { m.want(s.proto, s.entry); t = f.load(.i64, t, Int64(8 + 8 * s.entry)) }
        return t
    }
    /// With the tables of the protocols that theirs inherit from.
    private func closure(_ list: [SlwTablePath]) throws(SlwError) -> [SlwTablePath] {
        var all = list, k = 0
        while k < all.count {
            for (n, e) in try m.requirements(all[k].proto).enumerated() {
                guard case .baseProtocol(let p, _) = e.storage, let p = p.obj.getAs(Decl.self) as? ProtocolDecl, !all.contains(where: { $0.proto === p }) else { continue }
                all.append(SlwTablePath(proto: p, table: all[k].table, steps: all[k].steps + [(all[k].proto, n)]))
            }
            k += 1
        }
        return all
    }

    /// What the type parameters of this function are, from the arguments behind those SIL has.
    func typeParameters(_ entry: BasicBlock, _ next: () -> Int32) throws(SlwError) {
        guard let function, let info = function.loweredFunctionType.rawType.bridged.node.function, !info.invocationSignature.isNull else { return }
        let g = info.invocationSignature
        func key(_ p: BridgedASTType) throws(SlwError) -> SlwArchetype {
            guard let k = SlwArchetype(g.mapTypeIntoEnvironment(p), root: p) else { throw SlwError("a type parameter pack") }
            return k
        }
        for h in signature.hidden {
            switch h {
            case .type(let k): opened[try key(g.node.params[k]), default: SlwOpened()].metadata = next()
            case .table(_, let u, let p):
                let path = SlwTablePath(proto: p, table: next())
                if u.node.kind == .genericParam { opened[try key(u), default: SlwOpened()].tables.append(path) } else { memberTables[UInt(bitPattern: u.type), default: []].append(path) }
            }
        }
        // `Self` of a witness: what the object is.
        guard try m.hiddenArguments(function.loweredFunctionType.rawType.bridged) != nil, let own = m.witnessSelf(info), let me = entry.arguments.last else { return }
        let x = try scalar(try value(of: me))
        opened[try key(own)] = me.type.objectType.isMetatype ? SlwOpened(metadata: me.type.isAddress ? f.load(.i64, x) : x) : SlwOpened(reference: me.type.isAddress ? f.load(.i64, x) : x)
    }
    /// What the callee is told about one of its type parameters.
    func hiddenArgument(_ h: SlwHidden, _ s: BridgedSubstitutionMap) throws(SlwError) -> Int32 {
        switch h {
        case .type(let k):
            guard k < s.replacements.count else { throw SlwError("a call without the types of its generic callee") }
            let t = s.replacements[k]
            // An existential that is a class instance has witness tables, too.
            guard try layouts.layout(t).plainReferences()?.count == 1, try layouts.layout(t).size == 8 else { throw SlwError("a call of a generic function with " + slwName(t)) }
            return try fullMetadata(t)
        case .table(let k, _, let p):
            guard k < s.conformances.count, s.conformances[k].isValid(), s.conformances[k].node.proto === p else { throw SlwError("a call without the conformances of its generic callee") }
            return try table(s.conformances[k])
        }
    }

    /// `Self` of an opened existential, a type parameter of the function, or an associated type of
    /// one, of one of those...
    private func openedType(_ t: BridgedASTType) throws(SlwError) -> SlwOpened {
        guard t.node.kind == .archetype else { throw SlwError("the generic type " + slwName(t)) }
        var members: [BridgedASTType] = [], at = t.node.children[0]
        while at.node.kind == .dependentMember {
            if members.count > 100 { throw SlwError("types nest too deeply") }
            members.append(at)
            at = at.node.children[0]
        }
        guard at.node.kind == .genericParam, let key = SlwArchetype(t, root: at), var x = opened[key] else { throw SlwError("the generic type " + slwName(t)) }
        while let member = members.popLast() {
            let name = member.node.name
            var next = SlwOpened()
            for p in try closure(x.tables) {
                for (n, e) in try m.requirements(p.proto).enumerated() {
                    let steps = p.steps + [(p.proto, n)]
                    switch e.storage {
                    case .associatedType(let d, _):
                        guard next.metadata < 0, d.obj.getAs(Decl.self).nsilNameIdentifier == name else { continue }
                        next.metadata = load(SlwTablePath(proto: p.proto, table: p.table, steps: steps))
                    case .associatedConformance(let u, let c):
                        let u = u.getRawType().node
                        guard u.kind == .dependentMember, u.name == name, u.children[0].node.kind == .genericParam, !next.tables.contains(where: { $0.proto === c.node.proto }) else { continue }
                        next.tables.append(SlwTablePath(proto: c.node.proto, table: p.table, steps: steps))
                    default: break
                    }
                }
            }
            if next.metadata < 0 { throw SlwError("no witness table has the associated type of " + slwName(t)) }
            // What the function itself requires of it.
            if key.opened < 0 { next.tables += memberTables[UInt(bitPattern: member.type)] ?? [] }
            x = next
        }
        return x
    }

    /// A metatype of the type is about to be used as its full metadata.
    private func wantWitnesses(_ t: BridgedASTType) throws(SlwError) {
        // One that isn't known here is a class, or came out of an existential.
        if t.node.kind == .archetype || t.node.kind == .dynamicSelf { try m.wantReferenceWitnesses() } else { _ = try m.fullMetadata(t) }
    }
    /// The address of the metadata by which values of the type can be copied.
    func fullMetadata(_ t: BridgedASTType) throws(SlwError) -> Int32 {
        if t.node.kind == .dynamicSelf { try m.wantReferenceWitnesses(); return try metatype(t) }
        if t.node.kind != .archetype { return f.symaddr(try m.fullMetadata(t), 8) }
        let x = try openedType(t)
        if x.metadata >= 0 {
            // It may come from a class's metatype, which nobody needed more of so far.
            if t.archetypeRequiresClass() { try m.wantReferenceWitnesses() }
            return x.metadata
        }
        // A class's own metadata has to have value witnesses then.
        try m.wantReferenceWitnesses()
        return f.load(.i64, x.reference)
    }

    private func table(_ c: BridgedConformance) throws(SlwError) -> Int32 {
        if c.isConcrete() { return f.symaddr(try m.witnessTable(c)) }
        guard c.isValid(), c.node.kind == .abstract else { throw SlwError("a conformance that isn't known") }
        return try table(c.getType(), c.node.proto)
    }
    private func table(_ t: BridgedASTType, _ p: ProtocolDecl) throws(SlwError) -> Int32 {
        guard let x = try closure(try openedType(t).tables).first(where: { $0.proto === p }) else {
            // A subclass conforms as its class does.
            let above = t.getSuperClassType()
            if above.type != nil, let s = try m.witnessTable(above, p) { return f.symaddr(s) }
            throw SlwError("no witness table for " + slwName(t) + ": " + slwDeclName(p))
        }
        return load(x)
    }

    /// The witness tables of an existential that is made. A marker protocol has none, and nobody
    /// minds if the type doesn't conform to it: `\S.x as AnyKeyPath & Sendable`.
    private func tables(_ i: Instruction, _ existential: BridgedASTType) throws(SlwError) -> [Int32] {
        var out: [Int32] = [], t = existential
        while t.node.kind == .existentialMetatype { t = t.node.children[0] }
        let count = try layouts.witnessTableCount(t), all = i.detail?.conformances ?? [], protocols = t.node.protocols
        for (k, c) in all.enumerated() {
            if all.count == protocols.count && slwIsMarker(protocols[k]) { continue }
            guard c.isValid() else { throw SlwError("a conformance that isn't known") }
            if !slwIsMarker(c.node.proto) { out.append(try table(c)) }
        }
        guard out.count == count else { throw SlwError("another number of conformances than the existential has") }
        return out
    }
    private func content(_ i: Instruction) throws(SlwError) -> BridgedASTType {
        guard let t = i.detail?.types.first else { throw SlwError("no type of the content") }
        return t
    }
    private func open(_ t: Type, _ existential: BridgedASTType, _ x: SlwOpened, _ tables: [Int32]) throws(SlwError) {
        var a = t.bridged.ast
        while a.node.kind == .metatype { a = a.node.children[0] }
        let p = existential.node.kind == .existentialMetatype ? existential.node.children[0].node.protocols : existential.node.protocols
        let named = p.filter { !slwIsMarker($0) }
        guard a.node.kind == .archetype, named.count == tables.count, let key = SlwArchetype(a, root: a.node.children[0]) else { throw SlwError("not the type in " + slwName(existential)) }
        var x = x
        for (k, p) in named.enumerated() { x.tables.append(SlwTablePath(proto: p, table: tables[k])) }
        opened[key] = x
    }

    // MARK: Instructions

    func existential(_ i: Instruction) throws(SlwError) -> Bool {
        let v = i as? SingleValueInstruction
        func type() throws(SlwError) -> Type { if let v { return v.type }; throw SlwError("no type") }
        switch i.nsilKind {
        case .initExistentialRefInst:
            try define(i, value([try scalar(i, 0)] + (try tables(i, try type().bridged.ast))))
        case .openExistentialRefInst:
            let t = try operand(i, 0).type.bridged.ast, x = scalars(try value(i, 0))
            guard let first = x.first else { throw SlwError("not a reference") }
            try open(try type(), t, SlwOpened(reference: first), Array(x.dropFirst()))
            try define(i, first)

        case .initExistentialAddrInst:
            let a = try address(i, 0), t = try content(i), e = try operand(i, 0).type.objectType.bridged.ast
            f.store(try fullMetadata(t), a, 24)
            for (k, x) in try tables(i, e).enumerated() { f.store(x, a, Int64(32 + 8 * k)) }
            let l = try layouts.layout(try type().objectType.bridged)
            if !l.isDynamic && l.isInline { try define(i, a) } else { try define(i, f.call(m.helper(.allocate), try m.signature(.allocate), [a])) }
        case .openExistentialAddrInst:
            let a = try address(i, 0), e = try operand(i, 0).type.objectType.bridged.ast, metadata = f.load(.i64, a, 24)
            var list: [Int32] = []
            for k in 0 ..< (try layouts.witnessTableCount(e)) { list.append(f.load(.i64, a, Int64(32 + 8 * k))) }
            try open(try type(), e, SlwOpened(metadata: metadata), list)
            let h: SlwExistentialHelper = i.bridged.OpenExistentialAddr_isImmutable() ? .project : .projectUnique
            try define(i, f.call(m.helper(h), try m.signature(h), [a, metadata]))
        case .deinitExistentialAddrInst:
            // The value is gone; its box isn't.
            let a = try address(i, 0), box = f.block(), end = f.block()
            let flags = valueWitness(f.load(.i64, a, 24), SlwValueWitness.flagsAt, .i32)
            f.br(f.icmp(.ne, f.bin(.and, flags, f.iconst(.i32, Int64(SlwValueWitness.nonInline))), f.iconst(.i32, 0)), box, [], end)
            f.start(box)
            _ = try runtimeCall("swift_deallocBox", [f.load(.i64, a)])
            f.jump(end)
            f.start(end)

        case .allocExistentialBoxInst:
            let t = try content(i), list = try tables(i, try type().bridged.ast)
            guard list.count == 1 else { throw SlwError("a box for something else than an Error") }
            let box = f.call(try m.runtime("swift_allocError"), try m.swallow(3, [.i64, .i64], flag: true), [try fullMetadata(t), list[0], f.iconst(.i64, 0), f.iconst(.i1, 0)])
            try define(i, box)
        case .projectExistentialBoxInst:
            let l = try layout(try type().objectType)
            try define(i, f.ptradd(try scalar(i, 0), Int64(slwAlign(32, l.align))))
        case .openExistentialBoxInst:
            let box = try scalar(i, 0)
            try open(try type(), try operand(i, 0).type.bridged.ast, SlwOpened(metadata: f.load(.i64, box, 16)), [f.load(.i64, box, 24)])
            try define(i, f.call(m.helper(.projectError), try m.signature(.projectError), [box]))

        case .initExistentialMetatypeInst:
            // Who opens it can make values of the type, and copy them.
            try wantWitnesses(try operand(i, 0).type.bridged.ast.getInstanceTypeOfMetatype())
            try define(i, value([try scalar(i, 0)] + (try tables(i, try type().bridged.ast))))
        case .openExistentialMetatypeInst:
            let t = try operand(i, 0).type.bridged.ast, x = scalars(try value(i, 0))
            guard let first = x.first else { throw SlwError("not a metatype") }
            try open(try type(), t, SlwOpened(metadata: first), Array(x.dropFirst()))
            try define(i, first)
        case .existentialMetatypeInst:
            let e = try operand(i, 0).type
            if e.isAddress {
                let a = try address(i, 0)
                var out = [f.load(.i64, a, 24)]
                for k in 0 ..< (try layouts.witnessTableCount(e.bridged.ast)) { out.append(f.load(.i64, a, Int64(32 + 8 * k))) }
                try define(i, value(out))
            } else {
                var out = scalars(try value(i, 0))
                guard !out.isEmpty, e.bridged.ast.isClassExistential() else { return false }
                out[0] = f.load(.i64, out[0])
                try define(i, value(out))
            }

        case .witnessMethodInst:
            guard let w = i as? WitnessMethodInst, let c = i.detail?.conformances.first, c.isValid() else { throw SlwError("no method") }
            let p = c.node.proto, all = try m.requirements(p)
            guard let n = all.firstIndex(where: { if case .method(let r, _) = $0.storage { return r.isEqualTo(w.member.bridged) }; return false }) else {
                throw SlwError("a requirement that no witness table of " + slwDeclName(p) + " has")
            }
            m.want(p, n)
            try define(i, f.load(.i64, try table(c), Int64(8 + 8 * n)))
        default: return false
        }
        return true
    }

    // MARK: Casts

    func castAddress(_ i: Instruction, _ flags: Int64, testOnly: Bool = false) throws(SlwError) -> Int32 {
        guard let t = i.detail?.types, t.count == 2 else { throw SlwError("no types") }
        let from = try address(i, 0), a = try fullMetadata(t[0]), b = try fullMetadata(t[1]), options = f.iconst(.i64, flags)
        let r = testOnly ? try runtimeCall("swift_dynamicCastTest", [from, a, b, options], returns: [.i8])
            : try runtimeCall("swift_dynamicCast", [try address(i, 1), from, a, b, options], returns: [.i8])
        return f.conv(.trunc, r, to: .i1)
    }

    // MARK: Storage of opened types

    /// alloc_stack of a type whose size only its metadata knows.
    func dynamicStorage(_ i: Instruction, _ t: BridgedASTType) throws(SlwError) {
        let metadata = try fullMetadata(t), old = f.stacksave()
        let size = f.bin(.and, f.ptradd(valueWitness(metadata, SlwValueWitness.sizeAt), 15), f.iconst(.i64, -16)), p = f.alloca(size, align: 16)
        stackAllocs.append((p, old))
        open.append(SwiftObject(i))
        try define(i, p)
    }
    /// Its end; true if it was one.
    func endDynamicStorage(_ i: Instruction) throws(SlwError) -> Bool {
        guard let a = i.operands[0].value as? AllocStackInst, try layouts.layout(a.type.objectType.bridged).isDynamic else { return false }
        let p = try address(i, 0)
        guard let k = stackAllocs.lastIndex(where: { $0.address == p }), open.last == SwiftObject(a) else { throw SlwError("storage of a generic type that isn't the last") }
        f.stackrestore(stackAllocs[k].old)
        open.removeLast()
        return true
    }
    func copyDynamic(_ t: BridgedASTType, from: Int32, to: Int32, take: Bool, initialize: Bool) throws(SlwError) {
        let metadata = try fullMetadata(t)
        if initialize { try copyValue(metadata, from: from, to: to, take: take); return }
        // The new value may be a part of the old one.
        let old = f.stacksave(), t = f.alloca(f.bin(.and, f.ptradd(valueWitness(metadata, SlwValueWitness.sizeAt), 15), f.iconst(.i64, -16)), align: 16)
        try copyValue(metadata, from: from, to: t, take: take)
        try destroyValue(metadata, to)
        try copyValue(metadata, from: t, to: to, take: true)
        f.stackrestore(old)
    }
    func destroyDynamic(_ t: BridgedASTType, _ address: Int32) throws(SlwError) { try destroyValue(try fullMetadata(t), address) }
}
