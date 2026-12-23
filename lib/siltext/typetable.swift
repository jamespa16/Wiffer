// StxTypeTable: from a type as SIL names it to its fields or cases, with the
// generic arguments put in, and whether it is trivial. Layout is not here.

final class StxTypeTable {
    let ctx: StxContext
    var decls: [StxTypeDecl] = []
    /// Lines of the header that declare something and couldn't be read.
    var unread = 0
    /// Decls with the path of an earlier one of the same module.
    var duplicates = 0
    /// Paths of the library that the program declares too. Its own type is what
    /// the name finds. SIL doesn't qualify the other, so if inlined library code
    /// uses that one as well, the text alone can't tell them apart.
    private(set) var shadowed: [StxName] = []
    private(set) var libraryCount = 0
    /// What extensions add; a declaration's own are in its `inherited`.
    var conformances: [StxDeclConformance] = []
    var indirectEnums: Set<Int> = []
    /// The types with `@propertyWrapper`.
    var propertyWrappers: [StxName] = []
    private var byPath: [StxName: Int] = [:]
    private var aliases: [StxName: (parameters: [StxName], type: StxType, isLibrary: Bool)] = [:]
    private var trivial: [StxType: StxTriviality] = [:]
    private let optional, array, dictionary, inlineArray, anyObject, anyType: StxName

    init(_ ctx: StxContext) {
        self.ctx = ctx
        optional = ctx.intern("Optional"); array = ctx.intern("Array"); dictionary = ctx.intern("Dictionary")
        inlineArray = ctx.intern("InlineArray"); anyObject = ctx.intern("AnyObject"); anyType = ctx.intern("Any")
    }

    /// A copy, so that one reading of the library serves several programs.
    init(copying t: StxTypeTable) {
        ctx = t.ctx
        optional = t.optional; array = t.array; dictionary = t.dictionary
        inlineArray = t.inlineArray; anyObject = t.anyObject; anyType = t.anyType
        decls = t.decls; unread = t.unread; duplicates = t.duplicates; shadowed = t.shadowed; libraryCount = t.libraryCount
        conformances = t.conformances; indirectEnums = t.indirectEnums; propertyWrappers = t.propertyWrappers; byPath = t.byPath; aliases = t.aliases; trivial = t.trivial
    }

    // MARK: declarations

    func index(_ path: StxName) -> Int { byPath[path] ?? -1 }

    func qualified(_ outer: StxName, _ name: StxName) -> StxName {
        outer.isEmpty ? name : ctx.intern(Array(ctx.bytes(outer)) + [0x2e] + Array(ctx.bytes(name)))
    }

    func declare(_ d: StxTypeDecl) -> Int {
        var d = d
        if let i = byPath[d.path], i >= libraryCount { d.isDuplicate = true; duplicates += 1 } else {
            if byPath[d.path] != nil { shadowed.append(d.path) }
            byPath[d.path] = decls.count
        }
        decls.append(d)
        return decls.count - 1
    }

    /// The C structs of the runtime (SwiftShims' GlobalObjects.h) that the
    /// stdlib stores. No header declares what comes from C; a program that
    /// imports structs of its own (the kernel) must add them the same way.
    func addShims() {
        let text: StaticString = """
        struct _SwiftArrayBodyStorage {
          @_hasStorage var count: Int
          @_hasStorage var _capacityAndFlags: UInt
        }
        struct HeapObject {
          @_hasStorage var metadata: UnsafeRawPointer
          @_hasStorage var refCounts: UInt
        }
        struct _SwiftEmptyArrayStorage {
          @_hasStorage var header: HeapObject
          @_hasStorage var body: _SwiftArrayBodyStorage
        }
        struct _SwiftHashingParameters {
          @_hasStorage var seed0: UInt64
          @_hasStorage var seed1: UInt64
          @_hasStorage var deterministic: Bool
        }
        struct _SwiftStdlibVersion {
          @_hasStorage var _value: UInt32
        }

        """
        add(Array(UnsafeBufferPointer(start: text.utf8Start, count: text.utf8CodeUnitCount)))
    }

    /// What was added so far is the library; the program's declarations follow.
    func endLibrary() { libraryCount = decls.count; trivial = [:] }

    func addAlias(_ path: StxName, _ parameters: [StxName], _ type: StxType) {
        let isLibrary = libraryCount == 0
        if let a = aliases[path], a.isLibrary == isLibrary { return }
        // A program's alias hides a type or alias of the library.
        if !isLibrary, let i = byPath[path] {
            if i >= libraryCount { return }
            byPath[path] = nil
            shadowed.append(path)
        }
        aliases[path] = (parameters, type, isLibrary)
    }

    /// `Dictionary<Key, Value>._Variant` -> `Dictionary._Variant`; none if it
    /// isn't a chain of names.
    func path(_ t: StxType) -> StxName {
        var names: [StxName] = [], t = t
        while true {
            let n = ctx[t]
            if n.kind == .name { names.append(n.name); break }
            guard n.kind == .member else { return .none }
            names.append(n.name)
            t = ctx.elem(t, 0).type
        }
        var out = names.removeLast()
        while let n = names.popLast() { out = qualified(out, n) }
        return out
    }

    /// `extension Shorthand` for `typealias Shorthand<T> = Generic<T> where ...` is one of
    /// Generic, in terms of Generic's own parameters.
    func extended(_ t: StxType) -> StxType {
        var t = t
        for _ in 0 ..< 8 {
            let p = path(t)
            guard !p.isEmpty, byPath[p] == nil, let a = aliases[p], !path(a.type).isEmpty else { break }
            t = ctx[a.type].kind == .name ? ctx.internType(.name, name: ctx[a.type].name, []) : a.type
        }
        return t
    }

    // MARK: types

    /// Replaces parameter names. No recursion: a type can nest deeply.
    func substitute(_ t: StxType, _ map: [StxName: StxType]) -> StxType {
        if map.isEmpty { return t }
        var done: [StxType: StxType] = [.none: .none]
        var work = [t]
        while let u = work.last {
            if done[u] != nil { work.removeLast(); continue }
            let n = ctx[u]
            if n.kind == .name && n.count == 0, let r = map[n.name] { done[u] = r; work.removeLast(); continue }
            var ready = true
            for e in ctx.elems(u) where done[e.type] == nil { work.append(e.type); ready = false }
            if !ready { continue }
            work.removeLast()
            var es = Array(ctx.elems(u)), changed = false
            for i in es.indices { if let r = done[es[i].type], r != es[i].type { es[i].type = r; changed = true } }
            done[u] = changed ? ctx.internType(n.kind, flags: n.flags, name: n.name, es[...]) : u
        }
        return done[t] ?? t
    }

    /// The arguments of every generic type in the chain, by parameter name, and
    /// by position (`τ_1_0`: depth 1, index 0), as upstream names them in types
    /// it has canonicalised.
    private func arguments(_ t: StxType) -> [StxName: StxType] {
        var map: [StxName: StxType] = [:], t = t
        var levels: [ArraySlice<StxTypeElem>] = []
        while true {
            let n = ctx[t]
            guard n.kind == .name || n.kind == .member else { break }
            let es = ctx.elems(t).dropFirst(n.kind == .member ? 1 : 0)
            if let i = byPath[path(t)] {
                for (p, a) in zip(decls[i].parameters, es) where map[p] == nil { map[p] = a.type }
            }
            if !es.isEmpty { levels.append(es) }
            guard n.kind == .member else { break }
            t = ctx.elem(t, 0).type
        }
        for (depth, es) in levels.reversed().enumerated() {
            for (i, a) in es.enumerated() { map[ctx.intern("τ_\(depth)_\(i)")] = a.type }
        }
        return map
    }

    private func named(_ n: StxName, _ args: ArraySlice<StxTypeElem>) -> StxType {
        ctx.internType(.name, name: n, args)
    }

    /// Without sugar at the top: `T?` is `Optional<T>`, typealiases (and the
    /// associated types they give) are what they stand for.
    func canonical(_ t: StxType) -> StxType {
        var t = t, steps = 0
        while steps < 100 {
            steps += 1
            let n = ctx[t]
            switch n.kind {
            case .optional, .implicitlyUnwrapped: return named(optional, ctx.elems(t))
            case .array: return named(array, ctx.elems(t))
            case .dictionary: return named(dictionary, ctx.elems(t))
            case .inlineArray: return named(inlineArray, ctx.elems(t))
            case .tuple where n.count == 1 && ctx.elem(t, 0).label.isEmpty: t = ctx.elem(t, 0).type
            case .prefixed where n.name != ctx.words.any && n.name != ctx.words.some: t = ctx.elem(t, 0).type
            case .name, .member:
                let p = path(t)
                if p.isEmpty {
                    // `[Int].Index`: the base has sugar of its own.
                    guard n.kind == .member else { return t }
                    let base = canonical(oneLevel: ctx.elem(t, 0).type)
                    if base == ctx.elem(t, 0).type { return t }
                    var es = Array(ctx.elems(t))
                    es[0].type = base
                    t = ctx.internType(.member, flags: n.flags, name: n.name, es[...])
                    continue
                }
                if byPath[p] != nil { return t }
                if let a = aliases[p] {
                    var map = arguments(t)
                    let own = ctx.elems(t).dropFirst(n.kind == .member ? 1 : 0)
                    for (q, e) in zip(a.parameters, own) { map[q] = e.type }
                    t = substitute(a.type, map)
                    continue
                }
                // `Base.Index` where the base is an alias: resolve it first.
                if n.kind == .member {
                    let base = canonical(oneLevel: ctx.elem(t, 0).type)
                    if base == ctx.elem(t, 0).type { return t }
                    var es = Array(ctx.elems(t))
                    es[0].type = base
                    t = ctx.internType(.member, flags: n.flags, name: n.name, es[...])
                    continue
                }
                return t
            default: return t
            }
        }
        return t
    }

    /// `canonical` for the base of a member: only sugar and direct aliases, so
    /// the two don't recurse into each other.
    private func canonical(oneLevel t: StxType) -> StxType {
        let n = ctx[t]
        switch n.kind {
        case .optional: return named(optional, ctx.elems(t))
        case .array: return named(array, ctx.elems(t))
        case .dictionary: return named(dictionary, ctx.elems(t))
        case .inlineArray: return named(inlineArray, ctx.elems(t))
        case .name, .member:
            let p = path(t)
            guard !p.isEmpty, byPath[p] == nil, let a = aliases[p] else { return t }
            return substitute(a.type, arguments(t))
        default: return t
        }
    }

    /// The declaration of a (canonical) nominal type.
    func decl(_ t: StxType) -> StxTypeDecl? {
        let p = path(t)
        guard !p.isEmpty, let i = byPath[p] else { return nil }
        return decls[i]
    }

    /// The stored properties of a struct or class, or the cases of an enum,
    /// with `t`'s generic arguments put in and canonical.
    func members(_ t: StxType) -> (fields: [StxField], cases: [StxCase])? {
        guard let d = decl(t) else { return nil }
        let map = arguments(t)
        var fields: [StxField] = [], cases: [StxCase] = []
        for var f in d.fields where !f.isStatic { f.type = canonical(substitute(f.type, map)); fields.append(f) }
        for var c in d.cases { c.payload = canonical(substitute(c.payload, map)); cases.append(c) }
        return (fields, cases)
    }

    /// `AnyObject` and `Any`, which are written without `any`.
    func isExistential(_ t: StxType) -> Bool {
        let n = ctx[t]
        return n.kind == .prefixed && n.name == ctx.words.any || n.kind == .name && (n.name == anyObject || n.name == anyType)
    }

    // MARK: triviality

    /// Whether copying a value is copying bits, and destroying it nothing.
    func triviality(_ type: StxType) -> StxTriviality {
        let root = canonical(type)
        if let t = trivial[root] { return t }
        var seen: Set<StxType> = [root], work = [root], unknown = false
        func visit(_ t: StxType) { let c = canonical(t); if seen.insert(c).inserted { work.append(c) } }
        search: while let t = work.popLast() {
            if work.count > 100_000 { unknown = true; break }
            switch trivial[t] ?? step(t, visit) {
            case .trivial: break
            case .nontrivial: trivial[root] = .nontrivial; return .nontrivial
            case .unknown: unknown = true
            }
        }
        let r: StxTriviality = unknown ? .unknown : .trivial
        trivial[root] = r
        return r
    }

    /// One type: `.trivial` means "if what was visited is".
    private func step(_ t: StxType, _ visit: (StxType) -> Void) -> StxTriviality {
        let n = ctx[t]
        switch n.kind {
        case .tuple: for e in ctx.elems(t) { visit(e.type) }; return .trivial
        case .metatype, .protocolMetatype, .integer: return .trivial
        case .function: return .nontrivial      // thick: it holds its context
        case .attributed:
            if let f = ctx.functionType(t) {
                for a in f.attributes where ctx.bytes(a).elementsEqual([0x6e, 0x6f, 0x65, 0x73, 0x63, 0x61, 0x70, 0x65]) { return .trivial }
                let c = ctx.bytes(f.convention)
                // block is an object; no convention is thick.
                return c.isEmpty || c.elementsEqual([0x62, 0x6c, 0x6f, 0x63, 0x6b]) || c.elementsEqual([0x74, 0x68, 0x69, 0x63, 0x6b])
                    ? .nontrivial : .trivial
            }
            let a = ctx.bytes(n.name)
            // sil_unmanaged; sil_unowned and sil_weak count references.
            if a.count == 13 && a.starts(with: [0x73, 0x69, 0x6c, 0x5f, 0x75, 0x6e, 0x6d]) { return .trivial }
            if a.starts(with: [0x73, 0x69, 0x6c, 0x5f]) { return .nontrivial }
            visit(ctx.elem(t, 0).type)
            return .trivial
        case .prefixed, .composition, .box, .boxArguments: return .nontrivial   // existentials, boxes
        case .generic: visit(ctx.elem(t, 1).type); return .trivial
        case .member where ctx[ctx.elem(t, 0).type].kind == .name && ctx[ctx.elem(t, 0).type].name == ctx.words.Builtin:
            let b = ctx.bytes(n.name)
            let counted: [StaticString] = ["NativeObject", "BridgeObject", "UnknownObject", "DefaultActorStorage", "NonDefaultDistributedActorStorage"]
            for s in counted where b.elementsEqual(UnsafeBufferPointer(start: s.utf8Start, count: s.utf8CodeUnitCount)) { return .nontrivial }
            // FixedArray<N, T>
            for e in ctx.elems(t).dropFirst() { visit(e.type) }
            return .trivial
        case .name where isExistential(t): return .nontrivial
        case .name, .member:
            guard let d = decl(t), let m = members(t) else { return .unknown }
            if d.kind == .class || d.kind == .protocol || d.isNoncopyable || d.hasRawLayout { return .nontrivial }
            for f in m.fields {
                if f.ownership == .unmanaged { continue }
                if f.ownership != .strong { return .nontrivial }
                visit(f.type)
            }
            for c in m.cases {
                if c.isIndirect && !c.payload.isNone { return .nontrivial }
                if !c.payload.isNone { visit(c.payload) }
            }
            return .trivial
        default: return .unknown
        }
    }
}

enum StxTriviality: UInt8 { case trivial, nontrivial, unknown }
