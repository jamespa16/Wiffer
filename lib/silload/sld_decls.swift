// Nominal types. A declaration is made when something first names it, its layout when a
// pass or the loader first asks (NsilASTContext.declProvider): a program names a few
// hundred of the standard library's types.

extension SldLoader {
    // MARK: finding declarations

    private func updateIndex() {
        while indexed < table.decls.count {
            let p = table.decls[indexed].path
            if indexed < table.libraryCount { libraryIndex[p] = indexed } else { mainIndex[p] = indexed }
            indexed += 1
        }
    }

    /// The path without its last name.
    private func parentPath(_ p: StxName) -> StxName {
        let b = ctx.bytes(p)
        guard let dot = b.lastIndex(of: 0x2e) else { return .none }
        return ctx.intern(Array(b[b.startIndex..<dot]))
    }
    private func lastName(_ p: StxName) -> BridgedStringRef {
        let b = ctx.bytes(p)
        guard let dot = b.lastIndex(of: 0x2e) else { return string(p) }
        return interned(Array(b[(dot + 1)...]))
    }

    /// `Swift.Int` -> `Int`, if the first name is a module and not a type.
    func withoutModule(_ t: StxType) -> StxType {
        var chain: [StxType] = [], t = t
        let whole = t
        while ctx[t].kind == .member { chain.append(t); t = ctx.elem(t, 0).type }
        guard let first = chain.popLast(), ctx[t].kind == .name, ctx[t].count == 0, moduleNames.contains(ctx[t].name), table.index(ctx[t].name) < 0
        else { return whole }
        var out = ctx.internType(.name, flags: ctx[first].flags, name: ctx[first].name, ctx.elems(first).dropFirst())
        while let c = chain.popLast() {
            var es = Array(ctx.elems(c))
            es[0].type = out
            out = ctx.internType(.member, flags: ctx[c].flags, name: ctx[c].name, es[...])
        }
        return out
    }

    /// The declaration that a (canonical) name or member type refers to; made up if none is
    /// known. Nil if it is not a chain of names.
    func nominalDecl(_ t: StxType, expectProtocol: Bool = false) throws(SldError) -> NominalTypeDecl? {
        let p = table.path(t)
        if p.isEmpty { return nil }
        let i = table.index(p)
        if i >= 0 { return try nominal(i) }
        let u = withoutModule(t)
        if u != t { return try nominalDecl(table.canonical(u), expectProtocol: expectProtocol) }
        return unknown(p, expectProtocol)
    }

    /// Whether the text says `any P` or `any P & Q` anywhere.
    private func isUsedAsProtocol(_ p: StxName) -> Bool {
        let types = ctx.types
        while scannedTypes < types.count {
            let t = types[scannedTypes]
            scannedTypes += 1
            guard t.kind == .prefixed && t.name == ctx.words.any else { continue }
            let c = ctx.elem(StxType(id: UInt32(scannedTypes - 1)), 0).type
            for e in ctx[c].kind == .composition ? ctx.elems(c).map({ $0.type }) : [c] where ctx[e].kind == .name { protocolNames.insert(ctx[e].name) }
        }
        return protocolNames.contains(p)
    }

    private func unknown(_ p: StxName, _ isProtocol: Bool, isClass: Bool = false) -> NominalTypeDecl {
        if let d = unknownDecls[p] { return d }
        let name = String(string(p)), d: NominalTypeDecl
        if p == words.copyable || p == words.escapable { d = ast.makeProtocol(name, in: library, isMarker: true) }
        else {
            noteUnknown(p)
            if isClass { d = ast.makeClass(name, in: main) } else if isProtocol || isUsedAsProtocol(p) { d = ast.makeProtocol(name, in: main) } else { d = ast.makeStruct(name, in: main) }
        }
        unknownDecls[p] = d
        return d
    }

    /// A pass makes an `Optional` of its own, or an `Int`, although the text names none.
    func libraryDecl(_ name: swift.Identifier) -> NominalTypeDecl? {
        updateIndex()
        guard let i = libraryIndex[ctx.intern(Array(String(name.str()).utf8))], !inProgress.contains(i) else { return nil }
        do throws(SldError) { return try nominal(i) } catch { problems.append(error); return nil }
    }

    // MARK: making them

    /// Generic parameters, those of the types around it included.
    func declScope(_ i: Int) throws(SldError) -> SldScope {
        if let s = declScopes[i] { return s }
        let d = table.decls[i]
        if d.kind == .protocol {
            // <Self where Self : P>
            let own = d.path, name = StxTypeElem(ctx.internType(.name, name: own))
            let me = StxTypeElem(ctx.internType(.name, name: words.selfWord))
            let s = try scope(ctx.internType(.genericSignature, [me, StxTypeElem(ctx.internType(.conforms, [me, name]))]))
            declScopes[i] = s
            return s
        }
        var outer: SldScope? = nil
        if let o = outerDecl(i) { outer = try declScope(o) }
        let s = try scope(d.signature, d.requirements, in: outer)
        declScopes[i] = s
        return s
    }

    private func declScopeNames(_ i: Int) throws(SldError) -> [swift.Identifier] {
        table.decls[i].kind == .protocol ? [] : try declScope(i).paramNames.map { identifier($0) }
    }

    /// The declaration around it, or nil for one of a module.
    private func outerDecl(_ i: Int) -> Int? {
        updateIndex()
        let p = parentPath(table.decls[i].path)
        if p.isEmpty { return nil }
        // A program extends types of the library, not the other way round.
        return i < table.libraryCount ? libraryIndex[p] : mainIndex[p] ?? libraryIndex[p]
    }

    /// Declaration `i` of the table.
    func nominal(_ i: Int) throws(SldError) -> NominalTypeDecl {
        if let d = nominals[i] { return d }
        if inProgress.count > 200 { throw SldError("declarations refer to each other too deeply") }
        guard inProgress.insert(i).inserted else { throw SldError("a declaration depends on itself: " + ctx.string(table.decls[i].path)) }
        defer { inProgress.remove(i) }
        let d = table.decls[i]
        var parent: Decl = i < table.libraryCount ? library : main
        if let o = outerDecl(i) { parent = try nominal(o) }
        let name = String(lastName(d.path)), out: NominalTypeDecl
        switch d.kind {
        case .protocol:
            var inherits: [ProtocolDecl] = [], isClass = d.isObjC
            for t in d.inherited {
                // `protocol P: class` is how it was once written.
                if ctx[t].kind == .name && (ctx[t].name == words.anyObject || ctx.string(ctx[t].name) == "class") { isClass = true; continue }
                guard ctx[t].kind == .name || ctx[t].kind == .member else { continue }
                // `protocol P: C`: a superclass. Its declaration may need this one.
                if case let j = table.index(table.path(table.canonical(t))), j >= 0, table.decls[j].kind == .class { isClass = true; continue }
                if let p = try nominalDecl(table.canonical(t), expectProtocol: true) as? ProtocolDecl { inherits.append(p) }
            }
            out = ast.makeProtocol(name, in: parent, inherits: inherits, requiresClass: isClass, isMarker: isMarker(d.path))
        case .struct, .enum, .class:
            // The signature may mention protocols, but no protocol a struct or class.
            let sig = try declScope(i).signature
            if d.kind == .struct { out = ast.makeStruct(name, in: parent, sig) }
            else if d.kind == .enum { out = ast.makeEnum(name, in: parent, sig) }
            else {
                out = ast.makeClass(name, in: parent, sig)
                if d.isFinal { out.nsilFlags.insert(.isFinal) }
                if d.isActor { out.nsilFlags.insert(.isActor) }
            }
        }
        // Private to a type is private to its file for all that asks.
        let access: [swift.AccessLevel] = [.FilePrivate, .FilePrivate, .Internal, .Package, .Public, .Open]
        out.nsilAccess = access[Int(d.access.rawValue)]
        if parent is NominalTypeDecl, parent.nsilAccess.rawValue < out.nsilAccess.rawValue { out.nsilAccess = parent.nsilAccess }
        out.nsilParameterNames = try declScopeNames(i)
        nominals[i] = out
        declIndex[SwiftObject(out)] = i
        if d.kind == .protocol {
            for t in d.inherited where ctx[t].kind == .name || ctx[t].kind == .member || ctx[t].kind == .generic {
                if case let j = table.index(table.path(table.canonical(t))), j >= 0, table.decls[j].kind == .class {
                    out.nsilSetSuperclass(try type(t, declScope(i), lowered: false))
                    break
                }
            }
        } else {
            if let first = d.inherited.first, d.kind == .class, try !isProtocol(first) {
                out.nsilSetSuperclass(try type(first, declScope(i), lowered: false))
            }
            try addConformances(i, out)
        }
        return out
    }

    private func isMarker(_ p: StxName) -> Bool {
        let markers: [StaticString] = ["Copyable", "Escapable", "BitwiseCopyable", "Sendable", "SendableMetatype"]
        for m in markers where ctx.bytes(p).elementsEqual(UnsafeBufferPointer(start: m.utf8Start, count: m.utf8CodeUnitCount)) { return true }
        return false
    }

    private func isProtocol(_ t: StxType) throws(SldError) -> Bool {
        switch ctx[t].kind {
        case .name where table.index(table.path(table.canonical(t))) < 0 && ctx[t].name != words.anyObject && !isUsedAsProtocol(ctx[t].name):
            // `class C : NSObject`: the first is the superclass, if nothing else is known.
            return unknown(ctx[t].name, false, isClass: true) is ProtocolDecl
        case .name, .member: return try nominalDecl(table.canonical(t), expectProtocol: true) is ProtocolDecl || ctx[t].name == words.anyObject
        default: return true      // ~Copyable
        }
    }

    // MARK: conformances

    private func addConformances(_ i: Int, _ d: NominalTypeDecl) throws(SldError) {
        if conformancesByDecl == nil {
            var all: [Int: [StxDeclConformance]] = [:]
            for c in table.conformances {
                // One of a type that is declared further down.
                let j = c.decl >= 0 ? c.decl : table.index(table.path(c.type))
                if j >= 0 { all[j, default: []].append(c) }
            }
            conformancesByDecl = all
        }
        // What a type states itself comes before what follows from another conformance: `X :
        // Sequence` is not conditional because `X : LazySequenceProtocol` is.
        var stated: [(p: ProtocolDecl, conditions: [NsilRequirement])] = []
        for t in table.decls[i].inherited where ctx[t].kind != .inverse { if let p = try stateable(t) { stated.append((p, [])) } }
        for c in conformancesByDecl![i] ?? [] where ctx[c.protocol].kind != .inverse {
            var conditions: [NsilRequirement] = []
            if !c.requirements.isNone {
                let s = try scope(.none, c.requirements, in: declScope(i))
                for r in ctx.elems(c.requirements) where ctx[r.type].kind == .conforms {
                    // `Element : ~Copyable` takes a condition away.
                    if ctx[ctx.elem(r.type, 1).type].kind == .inverse { continue }
                    guard let p = try nominalDecl(table.canonical(ctx.elem(r.type, 1).type), expectProtocol: true) as? ProtocolDecl else { continue }
                    conditions.append(.conformance(try type(ctx.elem(r.type, 0).type, s, lowered: false), p))
                }
            }
            if let p = try stateable(c.protocol) { stated.append((p, conditions)) }
        }
        for (p, conditions) in stated { declare(d, p, conditions) }
        for wantsConditions in [false, true] {
            for (p, conditions) in stated where conditions.isEmpty != wantsConditions {
                for q in p.nsilInheritedProtocols { declare(d, q, conditions) }
            }
        }
    }

    private func stateable(_ t: StxType) throws(SldError) -> ProtocolDecl? {
        guard ctx[t].kind == .name || ctx[t].kind == .member, ctx[t].name != words.anyObject else { return nil }
        return try nominalDecl(table.canonical(t), expectProtocol: true) as? ProtocolDecl
    }

    private func declare(_ d: NominalTypeDecl, _ p: ProtocolDecl, _ conditions: [NsilRequirement]) {
        if d.nsilConformances.contains(where: { $0.node.proto === p }) { return }
        ast.declareConformance(d, p).node.conditionalRequirements = conditions
    }

    /// A type's own `typealias Element = Int`, nested type or parameter of that name.
    func typeWitness(_ c: BridgedConformance, _ name: swift.Identifier) -> BridgedASTType? {
        guard let d = c.node.type.node.decl.decl as? NominalTypeDecl, let i = declIndex[SwiftObject(d)], let s = try? declScope(i) else { return nil }
        let n = ctx.intern(String(name.str()))
        if let p = s.names[n] { return p }
        let member = ctx.internType(.member, name: n, [StxTypeElem(declaredType(i))])
        let t = table.canonical(member)
        if t == member && table.index(table.path(t)) < 0 { return nil }
        return try? type(t, s, lowered: false)
    }

    /// `Outer<A>.Inner<B>` with its own parameters as arguments.
    private func declaredType(_ i: Int) -> StxType {
        let args = table.decls[i].parameters.map { StxTypeElem(ctx.internType(.name, name: $0)) }
        let b = ctx.bytes(table.decls[i].path)
        let name = ctx.intern(Array(b[(b.lastIndex(of: 0x2e).map { $0 + 1 } ?? b.startIndex)...]))
        guard let o = outerDecl(i) else { return ctx.internType(.name, name: name, args[...]) }
        return ctx.internType(.member, name: name, ([StxTypeElem(declaredType(o))] + args)[...])
    }

    // MARK: layouts

    /// NsilASTContext.declProvider.
    func provideLayout(_ d: NominalTypeDecl) {
        guard let i = declIndex[SwiftObject(d)] else { return }
        do throws(SldError) { try setLayout(d, i) } catch {
            var e = error
            e.item = table.decls[i].path
            problems.append(e)
        }
    }

    private func setLayout(_ d: NominalTypeDecl, _ i: Int) throws(SldError) {
        let t = table.decls[i]
        var traits = NsilDeclTraits()
        func conditionally(_ p: StxName) -> Bool {
            (conformancesByDecl?[i] ?? []).contains { ctx[$0.protocol].kind == .name && ctx[$0.protocol].name == p }
        }
        for x in t.inherited where ctx[x].kind == .inverse {
            // `extension Optional : Copyable where Wrapped : Copyable`
            let p = ctx[ctx.elem(x, 0).type].name
            if conditionally(p) { traits.insert(p == words.copyable ? .copyableIfArguments : .escapableIfArguments); continue }
            if p == words.copyable { traits.insert(.moveOnly) }
            if p == words.escapable { traits.insert(.nonEscapable) }
        }
        if t.alignment != 0 { d.nsilSetAlignment(t.alignment) }
        if t.hasRawLayout { traits.insert(.unreferenceableStorage) }
        if t.isEagerMove { traits.insert(.eagerMove) }
        if t.isLexical { traits.insert(.lexical) }
        if t.isAddressableForDeps { traits.insert(.addressableForDeps) }
        if traits != [] || t.hasRawLayout { d.nsilSetTraits(traits) }
        if t.hasDeinit && t.kind != .class { d.nsilSetDestructor() }
        if t.kind == .protocol { return }
        let s = try declScope(i)
        if let r = t.rawLayout {
            var l = NsilRawLayout()
            l.size = r.size
            l.alignment = r.alignment
            l.movesAsLike = r.movesAsLike
            if !r.like.isNone { l.like = try type(r.like, s, lowered: false) }
            if !r.count.isNone { l.count = try type(r.count, s, lowered: false) }
            d.nsilSetRawLayout(l)
            return
        }
        if let e = d as? EnumDecl {
            var cases: [(name: String, payload: BridgedASTType?)] = []
            for c in t.cases { cases.append((ctx.string(c.name), c.payload.isNone ? nil : try payload(c, s))) }
            // `enum E : String`: what is no protocol is the raw type.
            var raw: BridgedASTType? = nil
            if let x = t.inherited.first, ctx[x].kind == .name || ctx[x].kind == .member, try !isProtocol(x) { raw = try type(x, s, lowered: false) }
            e.nsilSetCases(cases, rawType: raw)
        } else {
            var fields: [(name: String, type: BridgedASTType, isLet: Bool)] = []
            for f in t.fields where !f.isStatic {
                var type = try type(f.type, s, lowered: false)
                // Swift source doesn't say `@sil_weak`.
                let kind: NsilTypeKind = f.ownership == .weak ? .weakStorage : f.ownership == .unowned ? .unownedStorage : .unmanagedStorage
                if f.ownership != .strong && type.node.kind != kind { type = ast.referenceStorage(kind, type) }
                fields.append((ctx.string(f.name), type, f.isLet))
            }
            d.nsilSetFields(fields)
            for (v, f) in zip(d.nsilFields, t.fields.filter { !$0.isStatic }) {
                if f.hasInitialValue { v.nsilFlags.insert(.hasInitialValue) }
                if f.line == 0 { continue }
                v.nsilLoc = swift.SourceLoc(position: UInt64(f.line))
                if f.isLet { v.nsilLetLoc = v.nsilLoc }
            }
            var accessors: [(name: String, type: BridgedASTType, initializes: [String], accesses: [String], hasSetter: Bool)] = []
            for a in t.initAccessors {
                accessors.append((ctx.string(a.name), try type(a.type, s, lowered: false), a.initializes.map { ctx.string($0) },
                                  a.accesses.map { ctx.string($0) }, a.hasSetter))
            }
            if !accessors.isEmpty { d.nsilSetInitAccessors(accessors) }
            for (v, a) in zip(d.nsilInitAccessorProperties, t.initAccessors) where a.isWrapper {
                for f in v.nsilInitAccessor!.initializes { f.nsilWrappedName = v.nsilNameIdentifier }
            }
        }
    }

    private func payload(_ c: StxCase, _ s: SldScope) throws(SldError) -> BridgedASTType {
        // `(offset: Int)` is a tuple of one element, `(Int)` isn't.
        let t = try type(c.payload, s, lowered: false)
        if !c.isIndirect { return t }
        return ast.boxType(fields: [(ast.lower(t, opaquePattern: false), true)], arguments: s.params, signature: s.signature)
    }
}
