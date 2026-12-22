// Globals, tables and debug scopes; and a whole file.

extension SldLoader {
    // MARK: globals

    func globalReference(_ name: StxName, _ type: BridgedType) throws(SldError) -> GlobalVariable {
        let n = ctx.string(name)
        if let g = module.global(named: n) {
            guard g.bridged.getType().ast.type == type.ast.type else { throw SldError("@" + n + " has type " + nsilDescribe(g.bridged.getType()) + ", not " + nsilDescribe(type)) }
            return g
        }
        guard let g = module.makeGlobal(n, type, linkage: .HiddenExternal) else { throw SldError("can't make @" + n) }
        return g
    }

    func global(_ g: StxGlobal) throws(SldError) {
        do throws(SldError) {
            let r = try globalReference(g.name, BridgedType(try type(g.type.type, root, lowered: true)))
            guard defined.insert(SwiftObject(r)).inserted else { throw SldError("two globals with this name") }
            r.nsilLinkage = try linkage(g.linkage, isDeclaration: false)
            for a in g.attributes {
                switch ctx.string(ctx[a].name) {
                case "let": r.nsilIsLet = true
                case "used": r.nsilMarkedAsUsed = true
                case "serialized", "serialized_for_package": r.nsilOtherAttributes.append(interned(Array(ctx.text(a).utf8)))
                default:
                    otherAttributes[ctx[a].name, default: 0] += 1
                    r.nsilOtherAttributes.append(interned(Array(ctx.text(a).utf8)))
                }
            }
            r.nsilClangName = string(g.clangName)
            if let b = g.initializer { try initializer(b, r) }
        } catch {
            var e = error
            if e.item.isEmpty { e.item = g.name }
            throw e
        }
    }

    private func initializer(_ body: StxBody, _ g: GlobalVariable) throws(SldError) {
        let none = [SwiftObject?](repeating: nil, count: Int(body.numberCount))
        // Types are asked about in the module's stand-in for a function.
        let f = module.typeInGlobal { $0.obj.getAs(Function.self) }
        var b = SldBody(function: f, scope: root, body: body, values: none, users: none)
        b.blocks = [module.initializerBlock(SwiftObject(g)).getAs(BasicBlock.self)]
        guard body.blocks.count == 1 else { throw SldError("expected one block") }
        try loadBlock(0, &b)
    }

    // MARK: tables

    private func function(named n: StxName) throws(SldError) -> Function {
        guard let p = module.function(named: string(n)) else { throw SldError("unknown function @" + ctx.string(n)) }
        return p.getAs(Function.self)
    }

    /// The functions must have been declared.
    func vtable(_ t: StxVTable) throws(SldError) {
        let path = t.className.isEmpty ? t.classType.type : ctx.internType(.name, name: t.className)
        var decl: NominalTypeDecl?
        if t.className.isEmpty { decl = try nominalDecl(table.canonical(path)) } else {
            let i = table.index(t.className)
            decl = i >= 0 ? try nominal(i) : try nominalDecl(path)
        }
        guard let c = decl as? ClassDecl else { throw SldError("not a class: " + ctx.text(path)) }
        var entries: [BridgedVTableEntry] = []
        for e in t.entries {
            let kind: BridgedVTableEntry.Kind = e.kind == .normal ? .Normal : e.kind == .inherited ? .Inherited : .Override
            let m = try member(e.method, e.type)
            entries.append(BridgedVTableEntry.create(kind, e.isNonOverridden, m, try function(named: e.function).bridged))
        }
        let special = t.className.isEmpty ? BridgedType(try type(t.classType.type, root, lowered: true)) : nil
        let r = module.makeVTable(c, specialized: special, entries: entries)
        for k in t.conformances {
            guard let n = k.conformance else {
                guard let p = try nominalDecl(ctx.internType(.name, name: k.protocol), expectProtocol: true) as? ProtocolDecl else { throw SldError("not a protocol") }
                r.conformances.append((p, nil))
                continue
            }
            let x = try conformance(n)
            r.conformances.append((x.node.proto, x))
        }
    }

    /// A type's own conformance: with its parameters, not with arguments.
    private func conformance(_ c: StxConformance) throws(SldError) -> BridgedConformance {
        guard c.steps.isEmpty && c.builtinType.isNone else { throw unsupported("reader for this conformance yet") }
        let p = try nominalDecl(ctx.internType(.name, name: c.protocol), expectProtocol: true)
        guard let p = p as? ProtocolDecl, let d = try nominalDecl(table.canonical(c.type)), !(d is ProtocolDecl) else { throw SldError("not a conformance") }
        let r = ast.declareConformance(d, p)
        if !c.signature.isNone { r.node.signature = try scope(c.signature).signature }
        r.node.moduleName = identifier(c.module)
        return r
    }

    func witnessTable(_ t: StxWitnessTable) throws(SldError) {
        guard !t.isDefault else { throw unsupported("reader for default witness tables yet") }
        let c = try conformance(t.conformance), s = try scope(t.conformance.signature)
        var entries: [BridgedWitnessTableEntry] = []
        for e in t.entries {
            switch e {
            case .method(let d, let u, let f):
                let m = try member(d, u)
                entries.append(BridgedWitnessTableEntry.createMethod(m, OptionalBridgedFunction(obj: f.isEmpty ? nil : try function(named: f).bridged.obj)))
            case .baseProtocol(let p, _):
                guard let p = try nominalDecl(ctx.internType(.name, name: p), expectProtocol: true) as? ProtocolDecl else { throw SldError("not a protocol") }
                entries.append(BridgedWitnessTableEntry.createBaseProtocol(p.bridged, ast.declareConformance(c.node.type.node.decl.decl as! NominalTypeDecl, p)))
            case .associatedType(let n, let u):
                let w = try type(u, s, lowered: false)
                c.node.typeWitnesses.append((identifier(n), w))
                guard let p = associatedTypeProtocol(n, [c.node.proto]) else { throw SldError("no associated type " + ctx.string(n)) }
                entries.append(BridgedWitnessTableEntry.createAssociatedType(associatedType(n, p).bridged, w.canonical))
            default: throw unsupported("reader for this witness table entry yet")
            }
        }
        _ = module.makeWitnessTable(c, linkage: try linkage(t.linkage, isDeclaration: t.isDeclaration), isDeclaration: t.isDeclaration, entries: entries)
    }

    private func associatedType(_ n: StxName, _ p: ProtocolDecl) -> Decl {
        let key = SldMemberKey(owner: SwiftObject(p), name: n, accessor: words.selfWord, type: 0)
        if let d = members[key] { return d }
        let d = ast.makeAssociatedType(ctx.string(n), in: p)
        members[key] = d
        return d
    }

    func moveOnlyDeinit(_ d: StxMoveOnlyDeinit) throws(SldError) {
        let t = d.typeName.isEmpty ? table.canonical(d.type.type) : ctx.internType(.name, name: d.typeName)
        guard let n = try nominalDecl(t) else { throw SldError("unknown type " + ctx.text(t)) }
        module.setDeinit(n, try function(named: d.function))
    }

    // MARK: scopes

    func debugScope(_ s: StxScope) throws(SldError) {
        guard debugScopes[s.id] == nil else { throw SldError("two scopes with the number \(s.id)") }
        func known(_ i: UInt32) throws(SldError) -> NsilDebugScope {
            guard let p = debugScopes[i] else { throw SldError("unknown scope \(i)") }
            return p
        }
        var parent: NsilDebugScope? = nil, function: Function? = nil
        if s.parentFunction.isEmpty { parent = try known(s.parentScope) } else {
            function = try functionReference(s.parentFunction, try type(s.parentType, root, lowered: true))
        }
        let inlined = s.inlinedAt == 0 ? nil : try known(s.inlinedAt - 1)
        debugScopes[s.id] = module.makeScope(loc: try location(s.loc), parent: parent, function: function, inlinedAt: inlined)
    }

    // MARK: a file

    /// Loads a module. Every function is declared before anything refers to it, and the
    /// bodies come last. Returns what could not be loaded; the rest is there.
    func load(_ items: [StxItem], bodies: Bool = true) -> [SldError] {
        var errors: [SldError] = [], functions: [(StxFunction, Function)] = []
        func attempt(_ what: () throws(SldError) -> Void) { do throws(SldError) { try what() } catch { errors.append(error) } }
        for i in items {
            switch i {
            case .function(let f): attempt { () throws(SldError) in functions.append((f, try declare(f))) }
            case .vtable, .witnessTable, .moveOnlyDeinit: break
            default: attempt { () throws(SldError) in try load(i) }
            }
        }
        for i in items {
            switch i {
            case .vtable, .witnessTable, .moveOnlyDeinit: attempt { () throws(SldError) in try load(i) }
            default: break
            }
        }
        if bodies { for (f, r) in functions { attempt { () throws(SldError) in try loadBody(f, r) } } }
        return errors
    }

    /// Loads one item. Tables refer to functions, so they come after all of these.
    func load(_ item: StxItem, bodies: Bool = true) throws(SldError) {
        switch item {
        case .stage(let n):
            let s = ctx.string(n)
            module.stage = s == "raw" ? .Raw : s == "canonical" ? .Canonical : .Lowered
        case .function(let f):
            let r = try declare(f)
            if bodies { try loadBody(f, r) }
        case .global(let g): try global(g)
        case .vtable(let t): try vtable(t)
        case .witnessTable(let t): try witnessTable(t)
        case .moveOnlyDeinit(let d): try moveOnlyDeinit(d)
        case .scope(let s): try debugScope(s)
        case .imports(let names): for n in names { moduleNames.insert(n) }
        case .declaration, .visibleDecls, .fileMap, .end: break
        case .defaultOverrideTable: throw unsupported("default override tables")
        case .property: throw unsupported("property descriptors")
        case .differentiabilityWitness: throw unsupported("differentiability witnesses")
        case .coverageMap: throw unsupported("coverage maps")
        }
    }
}
