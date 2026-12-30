// Generic parameters. In NativeSIL a parameter is its depth and index; the names that a
// signature gives are only a way to find it, so `T` and `τ_0_0` are the same type.

final class SldScope {
    let id: Int
    /// By name and by position (`τ_0_0`).
    fileprivate(set) var names: [StxName: BridgedASTType] = [:]
    fileprivate(set) var params: [BridgedASTType] = []
    fileprivate(set) var paramNames: [StxName] = []
    fileprivate(set) var requirements: [NsilRequirement] = []
    fileprivate(set) var signature = BridgedGenericSignature()
    fileprivate var depth = 0
    /// Of what is inside `any P<T>`: the scope that its arguments are written in.
    fileprivate(set) var outside: SldScope? = nil
    /// Lowered types: StxType << 1 | lowered.
    var memo: [UInt64: BridgedASTType] = [:]
    init(id: Int) { self.id = id }
}

struct SldScopeKey: Hashable {
    var outer: Int, outside: Int
    var signature: StxType
    var requirements: StxType
}

extension SldLoader {
    /// The scope of `<A, B where ...>`, or of several of them, one per depth. `outer`: the
    /// one of the type around a declaration. `requirements`: a `where` clause of its own.
    /// `outside`: of a signature with other parameters, which says something about its own types.
    func scope(_ sig: StxType, _ requirements: StxType = .none, in outer: SldScope? = nil, outside: SldScope? = nil) throws(SldError) -> SldScope {
        if sig.isNone && requirements.isNone { return outer ?? root }
        let key = SldScopeKey(outer: outer?.id ?? 0, outside: outside?.id ?? 0, signature: sig, requirements: requirements)
        if let s = scopes[key] { return s }
        let s = SldScope(id: scopeCount)
        scopeCount += 1
        s.outside = outside
        if let outer {
            s.names = outer.names; s.params = outer.params; s.paramNames = outer.paramNames
            s.requirements = outer.requirements; s.depth = outer.depth
        }
        var levels: [StxType] = [], t = sig
        while ctx[t].kind == .generic {   // siltext nests the levels: outer, then inner
            levels.append(ctx.elem(t, 1).type)
            t = ctx.elem(t, 0).type
        }
        if !t.isNone { levels.append(t) }
        var written: [StxType] = []
        for level in levels.reversed() {
            guard ctx[level].kind == .genericSignature else { throw SldError("expected a generic signature") }
            var index = 0
            for e in ctx.elems(level) {
                let n = ctx[e.type]
                switch n.kind {
                case .conforms, .sameType: written.append(e.type); continue
                default: break
                }
                try addParameter(e.type, n, index, s)
                index += 1
            }
            s.depth += 1
        }
        written += ctx.elems(requirements).map { $0.type }
        try addRequirements(written, s)
        s.signature = ast.genericSignature(s.params, s.requirements)
        s.memo = [:]      // what was made while requirements were missing
        scopes[key] = s
        return s
    }

    private func addParameter(_ t: StxType, _ n: StxTypeNode, _ index: Int, _ s: SldScope) throws(SldError) {
        var name = n.name, kind = swift.GenericTypeParamKind.type
        switch n.kind {
        case .name where n.count == 0: break
        case .valueParameter: kind = .value
        case .prefixed where n.name == ctx.words.each:
            kind = .pack
            name = ctx[ctx.elem(t, 0).type].name
        default: throw SldError("expected a generic parameter")
        }
        let p = ast.genericParam(depth: s.depth, index: index, kind: kind)
        s.names[name] = p
        s.names[ctx.intern("τ_\(s.depth)_\(index)")] = p
        s.params.append(p)
        s.paramNames.append(name)
    }

    private func addRequirements(_ list: [StxType], _ s: SldScope) throws(SldError) {
        // What a member type belongs to depends on the conformances of its base, so those of
        // the parameters themselves come first; then everything in the order of the text.
        let before = s.requirements
        for t in list where ctx[t].kind == .conforms && ctx[ctx.elem(t, 0).type].kind == .name {
            try addConstraint(try type(ctx.elem(t, 0).type, s, lowered: false), ctx.elem(t, 1).type, s)
        }
        for t in list where ctx[t].kind == .conforms && ctx[ctx.elem(t, 0).type].kind != .name {
            try addConstraint(try type(ctx.elem(t, 0).type, s, lowered: false), ctx.elem(t, 1).type, s)
        }
        let known = s.requirements
        s.memo = [:]
        var all = before
        for t in list {
            // Requirements in terms of a parameter see all conformances.
            let left = try type(ctx.elem(t, 0).type, s, lowered: false)
            if ctx[t].kind == .sameType {
                all.append(.sameType(left, try type(ctx.elem(t, 1).type, s, lowered: false)))
            } else {
                s.requirements = all
                try addConstraint(left, ctx.elem(t, 1).type, s)
                all = s.requirements
                s.requirements = known
            }
        }
        s.requirements = all
    }

    /// `subject : constraint`.
    func addConstraint(_ subject: BridgedASTType, _ constraint: StxType, _ s: SldScope) throws(SldError) {
        let n = ctx[constraint]
        switch n.kind {
        case .composition:
            for e in ctx.elems(constraint) { try addConstraint(subject, e.type, s) }
        case .tuple where n.count == 1: try addConstraint(subject, ctx.elem(constraint, 0).type, s)
        case .prefixed where n.name == ctx.words.any: try addConstraint(subject, ctx.elem(constraint, 0).type, s)
        case .inverse:
            s.requirements.append(.layout(subject, name: identifier(ctx.intern("~" + ctx.string(ctx[ctx.elem(constraint, 0).type].name))), isClass: false))
        case .layout:
            s.requirements.append(.layout(subject, name: ast.identifier(ctx.text(constraint)), isClass: false))
        case .name, .member:
            if n.kind == .name && n.name == words.anyObject {
                s.requirements.append(.layout(subject, name: swift.Identifier(), isClass: true))
                return
            }
            if n.kind == .name && n.count == 0, let isClass = layoutConstraint(n.name) {
                s.requirements.append(.layout(subject, name: identifier(n.name), isClass: isClass))
                return
            }
            let c = table.canonical(constraint)
            if c != constraint { try addConstraint(subject, c, s); return }
            guard let d = try nominalDecl(constraint, expectProtocol: true) else { throw SldError("unknown constraint " + ctx.text(constraint)) }
            if let p = d as? ProtocolDecl {
                s.requirements.append(.conformance(subject, p))
                // `T : Sequence<Int>`
                for r in try primaryRequirements(constraint, p, subject, s) { s.requirements.append(r) }
            } else { s.requirements.append(.superclass(subject, try argument(constraint, s))) }
        default: throw SldError("can't constrain a type to " + ctx.text(constraint))
        }
    }

    /// `P<A>`: the associated types that are named in P's declaration are the arguments.
    private func primaryRequirements(_ t: StxType, _ p: ProtocolDecl, _ subject: BridgedASTType, _ s: SldScope) throws(SldError) -> [NsilRequirement] {
        let args = ctx.elems(t)
        guard ctx[t].kind == .name, !args.isEmpty else { return [] }
        guard let i = declIndex[SwiftObject(p)], table.decls[i].parameters.count == args.count else {
            throw SldError("wrong number of arguments for " + ctx.text(t))
        }
        var out: [NsilRequirement] = []
        for (name, a) in zip(table.decls[i].parameters, args) {
            let member = ast.dependentMember(subject, identifier(name), in: associatedTypeProtocol(name, [p]))
            out.append(.sameType(member, try argument(a.type, s)))
        }
        return out
    }

    /// An argument of a constraint. That of an `any P<T>` in a function is the function's
    /// archetype: its parameters have the same positions as those of the signature here.
    private func argument(_ t: StxType, _ s: SldScope) throws(SldError) -> BridgedASTType {
        guard let o = s.outside else { return try type(t, s, lowered: false) }
        return o.signature.mapTypeIntoEnvironment(try type(t, o, lowered: false))
    }

    /// Whether the name is a layout constraint, and if so, whether of classes.
    private func layoutConstraint(_ n: StxName) -> Bool? {
        switch ctx.string(n) {
        case "_Trivial", "_UnknownLayout": return false
        case "_Class", "_NativeClass", "_RefCountedObject", "_NativeRefCountedObject", "_BridgeObject": return true
        default: return nil
        }
    }

    // MARK: associated types

    /// What a protocol says about its associated types.
    func protocolRequirements(_ p: ProtocolDecl) -> [NsilRequirement] {
        guard let i = declIndex[SwiftObject(p)] else { return [] }
        let d = table.decls[i]
        do throws(SldError) {
            let own = try declScope(i), s = SldScope(id: 0)
            s.names = own.names; s.params = own.params; s.requirements = own.requirements
            let known = s.requirements.count
            for a in d.associatedTypes {
                let t = memberType(own.params[0], a.name, own)
                for q in a.inherited { try addConstraint(t, q, s) }
            }
            var written = ctx.elems(d.requirements).map { $0.type }
            for a in d.associatedTypes { written += ctx.elems(a.requirements).map { $0.type } }
            try addRequirements(written, s)
            return Array(s.requirements[known...])
        } catch {
            var e = error
            e.item = d.path
            problems.append(e)
            return []
        }
    }

    /// `base.name`: the associated type of one of the protocols that `base` conforms to.
    func memberType(_ base: BridgedASTType, _ name: StxName, _ s: SldScope) -> BridgedASTType {
        ast.dependentMember(base, identifier(name), in: associatedTypeProtocol(name, protocols(of: base, s)) ?? anyProtocol(declaring: name))
    }

    /// The same of an opened type; what its protocols are is in its signature.
    func memberType(ofArchetype base: BridgedASTType, _ name: StxName) throws(SldError) -> BridgedASTType {
        guard base.node.kind == .archetype else { throw SldError("expected an opened type, not " + nsilDescribe(base)) }
        let n = base.node, own = SldScope(id: 0)
        own.requirements = n.signature.isNull ? [] : n.signature.requirements
        return ast.memberType(base, identifier(name), associatedTypeProtocol(name, protocols(of: n.children[0], own)) ?? anyProtocol(declaring: name), BridgedSubstitutionMap())
    }

    /// For a member of something whose protocol is only known in an extension (`Bound.Stride`
    /// in one of Range).
    private func anyProtocol(declaring name: StxName) -> ProtocolDecl? {
        if associatedTypeOwners == nil {
            var all: [StxName: [Int]] = [:]
            for (i, d) in table.decls.enumerated() { for a in d.associatedTypes { all[a.name, default: []].append(i) } }
            associatedTypeOwners = all
        }
        var list: [ProtocolDecl] = []
        for i in associatedTypeOwners![name] ?? [] { if let p = try? nominal(i) as? ProtocolDecl { list.append(p) } }
        return associatedTypeProtocol(name, list)
    }

    /// The protocols that the scope or an associated type's declaration gives a type.
    private func protocols(of t: BridgedASTType, _ s: SldScope) -> [ProtocolDecl] {
        var out: [ProtocolDecl] = []
        for r in s.requirements { if case .conformance(let u, let p) = r, u.type == t.type { out.append(p) } }
        let n = t.node
        // The type of `Self.Element.Index`: what the protocol says about Element.
        guard n.kind == .dependentMember, let p = n.decl.decl as? ProtocolDecl, let i = declIndex[SwiftObject(p)] else { return out }
        let d = table.decls[i]
        for a in d.associatedTypes where identifier(a.name) == n.name {
            for q in a.inherited { if let x = try? nominalDecl(q, expectProtocol: true) as? ProtocolDecl { out.append(x) } }
        }
        return out
    }

    /// Among the protocols and those they inherit from, the most basic one that declares
    /// `name` (upstream's anchor of a reduced type).
    func associatedTypeProtocol(_ name: StxName, _ list: [ProtocolDecl]) -> ProtocolDecl? {
        func declares(_ p: ProtocolDecl) -> Bool {
            guard let i = declIndex[SwiftObject(p)] else { return false }
            return table.decls[i].associatedTypes.contains { $0.name == name }
        }
        var best: ProtocolDecl? = nil, bestName = ""
        for p in list {
            for q in [p] + p.nsilInheritedProtocols where declares(q) && !q.nsilInheritedProtocols.contains(where: declares) {
                let n = String(q.nsilName)
                if best == nil || n.utf8.count < bestName.utf8.count || (n.utf8.count == bestName.utf8.count && n < bestName) { best = q; bestName = n }
            }
        }
        return best
    }
}
