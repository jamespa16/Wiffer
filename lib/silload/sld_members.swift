// Declaration references: `#Array.append!modify`, `#C.init!allocator`, `#Optional.some!enumelt`.

/// Two methods with one name are told apart by their type, if the text gives it.
struct SldMemberKey: Hashable {
    var owner: SwiftObject
    var name: StxName
    var accessor: StxName
    /// The interface type's address, or 0.
    var type: Int
    /// `init(truncatingIfNeeded:)`, if the text says so.
    var fullName = StxName.none
}

extension SldLoader {
    /// `#A.B.c`: the type A.B and the name c.
    private func split(_ d: StxDeclRef, isWholeType: Bool) throws(SldError) -> (owner: Decl, name: StxName) {
        var path = ctx.path(d)
        // `#<abstract function>S.x`: S is declared in a function.
        if path.count > 1, ctx.bytes(path[0]).first == 0x3c, case let es = ctx.elems(d), es[es.startIndex + 1].flags & StxElemFlags.joined != 0 {
            path.removeFirst()
            var t = ctx.internType(.name, name: path[0]), outer = table.index(table.path(table.canonical(t)))
            guard outer >= 0, table.decls[outer].kind != .protocol else { throw SldError("the layout of the local type in " + ctx.text(d) + " is not known") }
            try nominal(outer).nsilFlags.insert(.isLocal)
            let name = isWholeType ? StxName.none : path.removeLast()
            for p in path.dropFirst() { t = ctx.internType(.member, name: p, [StxTypeElem(t)]) }
            outer = table.index(table.path(table.canonical(t)))
            guard outer >= 0 else { throw SldError("unknown type in " + ctx.text(d)) }
            return (try nominal(outer), name)
        }
        guard !path.isEmpty else { throw SldError("empty declaration reference") }
        let name = isWholeType ? StxName.none : path.removeLast()
        if path.isEmpty { return (main, name) }
        var bytes: [UInt8] = []
        for (i, p) in path.enumerated() {
            if i > 0 && ctx.elems(d)[ctx.elems(d).startIndex + i].flags & StxElemFlags.joined == 0 { bytes.append(0x2e) }
            bytes += ctx.bytes(p)
        }
        let whole = ctx.intern(bytes)
        if table.index(whole) >= 0 { return (try nominal(table.index(whole)), name) }
        var t = ctx.internType(.name, name: path[0])
        for p in path.dropFirst() { t = ctx.internType(.member, name: p, [StxTypeElem(t)]) }
        if path.count == 1 && moduleNames.contains(path[0]) { return (path[0] == words.swift ? library : main, name) }
        guard let o = try nominalDecl(table.canonical(t)) else { throw SldError("unknown type in " + ctx.text(d)) }
        return (o, name)
    }

    /// The field's index in `type` (for a class, its superclasses' fields come first).
    func fieldIndex(_ d: StxDeclRef, _ type: BridgedType) throws(SldError) -> Int {
        let (owner, name) = try split(d, isWholeType: false)
        let t = type.ast.node.kind == .moveOnlyWrapped ? type.ast.node.children[0] : type.ast
        guard let o = owner as? NominalTypeDecl, var at = t.node.decl.decl as? NominalTypeDecl else { throw SldError("not a field: " + ctx.text(d)) }
        // The declaration may be of a superclass.
        for _ in 0..<1000 where at !== o {
            guard let s = at.nsilSuperclass?.node.decl.decl as? NominalTypeDecl else { break }
            at = s
        }
        let id = identifier(name)
        guard at === o, let i = o.nsilFields.firstIndex(where: { $0.nsilNameIdentifier == id }) else { throw SldError("no field " + ctx.text(d) + " in " + nsilDescribe(type)) }
        var before = 0, s = o.nsilSuperclass
        for _ in 0..<1000 {
            guard let c = s?.node.decl.decl as? NominalTypeDecl else { break }
            before += c.nsilFields.count
            s = c.nsilSuperclass
        }
        return before + i
    }

    func caseIndex(_ d: StxDeclRef, _ type: BridgedType) throws(SldError) -> Int {
        let (owner, name) = try split(d, isWholeType: false)
        let t = type.ast.node.kind == .moveOnlyWrapped ? type.ast.node.children[0] : type.ast
        guard let o = owner as? EnumDecl, t.node.decl.obj == SwiftObject(o) else { throw SldError("not a case of " + nsilDescribe(type) + ": " + ctx.text(d)) }
        let id = identifier(name)
        guard let i = o.nsilCases.firstIndex(where: { $0.nsilNameIdentifier == id }) else { throw SldError("no case " + ctx.text(d)) }
        return i
    }

    /// `written`: the interface type after the colon, `<T> (C<T>) -> () -> ()`, or none.
    func member(_ d: StxDeclRef, _ written: StxType = .none) throws(SldError) -> BridgedDeclRef {
        let type = written.isNone ? BridgedASTType(type: nil) : try type(written, root, lowered: false)
        var kind = BridgedDeclRef.Kind.function, accessor = StxName.none, isForeign = false, isType = false, suffix: [UInt8] = []
        var argument = 0, last = "", labels: [UInt8]? = nil
        for e in ctx.elems(d) where e.flags & (StxElemFlags.bang | StxElemFlags.dot) != 0 {
            let w = e.type.isNone ? ctx.string(e.label) : ctx.text(e.type)
            if labels != nil { labels! += Array(w.utf8) + [0x3a]; continue }
            switch w {
            // Not Swift's: `#BinaryInteger.init!allocator!labels.truncatingIfNeeded`, where another
            // declaration has the same name and type (tools/swallow/silcorpus/label_requirements.py).
            case "labels": labels = []
            case "function": break
            case "getter", "setter", "read", "modify", "read2", "modify2", "borrow", "mutate", "addressor", "mutableAddressor", "init",
                 "yielding_borrow", "yielding_mutate", "unsafeAddressor", "unsafeMutableAddressor", "didSet", "willSet", "distributed":
                accessor = e.label
            case "allocator": kind = .allocator
            case "initializer": kind = .initializer
            case "enumelt": kind = .enumElement
            case "destroyer": kind = .destroyer; isType = true
            case "deallocator": kind = .deallocator; isType = true
            case "isolateddeallocator", "isolated_deallocator": kind = .isolatedDeallocator; isType = true
            case "globalaccessor": kind = .globalAccessor
            case "propertyinit": kind = .storedPropertyInitializer
            case "backinginit": kind = .propertyWrapperBackingInitializer
            case "projectedvalueinit": kind = .propertyWrapperInitFromProjectedValue
            case "ivarinitializer": kind = .ivarInitializer; isType = true
            case "ivardestroyer": kind = .ivarDestroyer; isType = true
            case "defaultarg": kind = .defaultArgGenerator
            case "foreign": isForeign = true
            default:
                if last == "defaultarg" || last.isEmpty == false && e.flags & StxElemFlags.dot != 0, w.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }), w.utf8.count < 9 {
                    argument = 0
                    for c in w.utf8 { argument = argument * 10 + Int(c) - 0x30 }
                } else {
                    // `!jvp.SSU:<T>`; the old `!1`.
                    suffix += e.flags & StxElemFlags.bang != 0 ? [0x21] : [0x2e]
                    suffix += Array(w.utf8)
                }
            }
            last = w
        }
        let deinitName = ctx.intern("deinit")
        if isType && ctx.path(d).last == deinitName { isType = false }
        let (owner, name) = try split(d, isWholeType: isType)
        var r: BridgedDeclRef
        if kind == .enumElement, let e = owner as? EnumDecl {
            let id = identifier(name)
            guard let c = e.nsilCases.first(where: { $0.nsilNameIdentifier == id }) else { throw SldError("no case " + ctx.text(d)) }
            r = BridgedDeclRef(c, kind)
        } else if isType || name == deinitName, let o = owner as? NominalTypeDecl {
            r = BridgedDeclRef(o.nsilSetDestructor(), kind)
            if type.type != nil { r.decl.nsilInterfaceType = type }
        } else {
            r = BridgedDeclRef(method(d, owner, name, accessor, kind, type, labels), kind)
        }
        if r.decl.nsilParameterNames.isEmpty, let sig = ctx.functionType(written)?.signature, !sig.isNone {
            r.decl.nsilParameterNames = try scope(sig).paramNames.map { identifier($0) }
        }
        r.isForeign = isForeign
        r.defaultArgIndex = argument
        r.suffix = interned(suffix)
        return r
    }

    private func method(_ d: StxDeclRef, _ owner: Decl, _ name: StxName, _ accessor: StxName, _ kind: BridgedDeclRef.Kind, _ type: BridgedASTType,
                        _ labels: [UInt8]?) -> Decl {
        let fullName = labels.map { ctx.intern(Array(ctx.bytes(name)) + [0x28] as [UInt8] + $0 + [0x29] as [UInt8]) } ?? .none
        let key = SldMemberKey(owner: SwiftObject(owner), name: name, accessor: accessor, type: Int(bitPattern: type.type), fullName: fullName)
        if let m = members[key] { return m }
        // Without a type, the only one there is so far.
        let known = membersByPath[d] ?? []
        if type.type == nil, let m = known.first { return m }
        if let m = known.first(where: { $0.nsilInterfaceType.type == nil }) {
            m.nsilInterfaceType = type
            members[key] = m
            return m
        }
        let m: Decl
        let isStatic = accessor.isEmpty && kind == .function && (owner as? NominalTypeDecl).map { o in o.nsilFields.contains { $0.nsilNameIdentifier == identifier(name) } } ?? false
        if isStatic, let o = owner as? NominalTypeDecl { m = o.nsilFields.first { $0.nsilNameIdentifier == identifier(name) }! }
        else if !accessor.isEmpty { m = ast.makeAccessor(ctx.string(name), in: owner); m.nsilAccessorKind = string(accessor) }
        else if kind == .allocator || kind == .initializer { m = ast.makeConstructor(in: owner) }
        else { m = ast.makeFunc(ctx.string(name), in: owner) }
        if !fullName.isEmpty { m.nsilFullName = identifier(fullName) }
        if !isStatic {
            m.nsilInterfaceType = type
            // The declarations don't tell of functions. No member is more visible than its type.
            m.nsilAccess = owner.nsilAccess
        }
        members[key] = m
        membersByPath[d, default: []].append(m)
        return m
    }
}
