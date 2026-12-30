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
            module.moveToEnd(r)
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
            if module.stage == .Raw, let n = ctx.demangled[g.name] { r.nsilDemangledName = string(n) }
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
        let path = t.className.isEmpty ? t.classType.type : className(t)
        var decl: NominalTypeDecl?
        if t.className.isEmpty { decl = try nominalDecl(table.canonical(path)) } else {
            let i = ctx[path].kind == .name ? table.index(t.className) : -1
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
        r.attributes = texts(t.attributes)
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

    /// `sil_vtable Conn` leaves out what the class is nested in; its deinit's entry has it.
    private func className(_ t: StxVTable) -> StxType {
        let simple = ctx.internType(.name, name: t.className)
        for e in t.entries {
            let p = ctx.path(e.method)
            guard p.count > 2, p[p.count - 2] == t.className, ctx.string(p[p.count - 1]) == "deinit" else { continue }
            var u = ctx.internType(.name, name: p[0])
            for n in p[1 ..< p.count - 1] { u = ctx.internType(.member, name: n, [StxTypeElem(u)]) }
            if table.index(table.path(table.canonical(u))) >= 0 { return u }
        }
        return simple
    }

    /// `s`: the scope of the types in `specialize <T.A> (...)`.
    private func conformance(_ c: StxConformance, _ s: SldScope? = nil) throws(SldError) -> BridgedConformance {
        guard c.builtinType.isNone else { throw unsupported("builtin conformances") }
        var r = try normalConformance(c)
        for step in c.steps.reversed() {
            let s = s ?? root
            if let args = step.arguments {
                var types: [BridgedASTType] = []
                for a in args { types.append(try type(a, s, lowered: false)) }
                let sig = r.node.signature.isNull ? (r.node.type.node.decl.decl as? NominalTypeDecl)?.nsilSignature ?? BridgedGenericSignature() : r.node.signature
                guard !sig.isNull && sig.node.params.count == types.count else { throw SldError("wrong number of arguments for a conformance") }
                r = ast.specializedConformance(r, ast.substitutionMap(sig, types))
            } else { r = ast.inheritedConformance(try type(step.type, s, lowered: false), r) }
        }
        return r
    }

    /// A type's own conformance: with its parameters, not with arguments.
    private func normalConformance(_ c: StxConformance) throws(SldError) -> BridgedConformance {
        let p = try nominalDecl(ctx.internType(.name, name: c.protocol), expectProtocol: true)
        guard let p = p as? ProtocolDecl else { throw SldError("not a conformance") }
        let r: BridgedConformance
        if ctx[c.type].kind == .prefixed {
            // `any Error: Error`
            r = ast.selfConformance(p)
            guard try type(c.type, root, lowered: false).type == r.getType().type else { throw SldError("not a conformance") }
        } else {
            guard let d = try nominalDecl(table.canonical(c.type)), !(d is ProtocolDecl) else { throw SldError("not a conformance") }
            r = ast.declareConformance(d, p)
        }
        if !c.signature.isNone { r.node.signature = try scope(c.signature).signature }
        r.node.moduleName = identifier(c.module)
        return r
    }

    func witnessTable(_ t: StxWitnessTable) throws(SldError) {
        var c = BridgedConformance(), s = root, proto: ProtocolDecl
        if t.isDefault {
            guard let p = try nominalDecl(ctx.internType(.name, name: t.protocol), expectProtocol: true) as? ProtocolDecl else { throw SldError("not a protocol") }
            proto = p
        } else {
            c = try conformance(t.conformance)
            // A specialized table is about the arguments, not about parameters.
            if t.conformance.steps.isEmpty { s = try scope(t.conformance.signature) }
            proto = c.node.proto
        }
        var entries: [BridgedWitnessTableEntry] = [], conditional: [(type: BridgedASTType, conformance: BridgedConformance)] = []
        func theProtocol(_ n: StxName) throws(SldError) -> ProtocolDecl {
            guard let p = try nominalDecl(ctx.internType(.name, name: n), expectProtocol: true) as? ProtocolDecl else { throw SldError("not a protocol") }
            return p
        }
        for e in t.entries {
            switch e {
            case .method(let d, let u, let f):
                let m = try member(d, u)
                entries.append(BridgedWitnessTableEntry.createMethod(m, OptionalBridgedFunction(obj: f.isEmpty ? nil : try function(named: f).bridged.obj)))
            case .baseProtocol(let p, let base): entries.append(BridgedWitnessTableEntry.createBaseProtocol(try theProtocol(p).bridged, try conformance(base, s)))
            case .associatedConformance(let path, let p, let witness, let dependent):
                // `Self.A.B` in terms of the protocol.
                let me = StxTypeElem(ctx.internType(.name, name: words.selfWord)), own = StxTypeElem(ctx.internType(.name, name: name(of: proto)))
                let inner = try scope(ctx.internType(.genericSignature, [me, StxTypeElem(ctx.internType(.conforms, [me, own]))]))
                var u = me.type
                for n in path { u = ctx.internType(.member, name: n, [StxTypeElem(u)]) }
                let w: BridgedConformance
                if let witness { w = try conformance(witness, s) } else { w = ast.abstractConformance(try type(dependent, s, lowered: false), try theProtocol(p)) }
                entries.append(BridgedWitnessTableEntry.createAssociatedConformance(try type(u, inner, lowered: false).canonical, w))
            case .conditionalConformance(let u, let p, let witness, let dependent):
                let w: BridgedConformance
                if let witness { w = try conformance(witness, s) } else { w = ast.abstractConformance(try type(dependent, s, lowered: false), try theProtocol(p)) }
                conditional.append((try type(u, s, lowered: false), w))
            case .noDefault: entries.append(BridgedWitnessTableEntry.createInvalid())
            case .associatedType(let n, let u):
                let w = try type(u, s, lowered: false)
                if c.isValid() { c.node.typeWitnesses.append((identifier(n), w)) }
                guard let p = associatedTypeProtocol(n, [proto]) else { throw SldError("no associated type " + ctx.string(n)) }
                entries.append(BridgedWitnessTableEntry.createAssociatedType(associatedType(n, p).bridged, w.canonical))
            }
        }
        if t.isDefault {
            module.makeDefaultWitnessTable(proto, linkage: try linkage(t.linkage, isDeclaration: false), entries: entries).attributes = texts(t.attributes)
            return
        }
        let r = module.makeWitnessTable(c, linkage: try linkage(t.linkage, isDeclaration: t.isDeclaration), isDeclaration: t.isDeclaration,
                                         isSpecialized: !t.conformance.steps.isEmpty, entries: entries)
        r.conditionalConformances = conditional
        r.attributes = texts(t.attributes)
    }

    private func texts(_ attributes: [StxType]) -> [BridgedStringRef] { attributes.map { interned(Array(ctx.text($0).utf8)) } }
    private func name(of p: ProtocolDecl) -> StxName {
        let b = p.nsilName
        return ctx.intern(UnsafeBufferPointer(start: b.data, count: b.count))
    }

    func property(_ p: StxProperty) throws(SldError) {
        let s = try scope(p.signature)
        var component: NsilKeyPathComponent? = nil
        if !p.body.args.isEmpty {
            var at = 0
            component = try keyPathComponent(p.body.args[...], &at, s)
        }
        let r = NsilProperty(try member(p.property).decl, p.signature.isNone ? BridgedGenericSignature() : s.signature, component)
        r.attributes = texts(p.attributes)
        module.properties.append(r)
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
        for a in d.attributes where ctx.text(a) != "[serialized]" { throw unsupported("deinit attribute " + ctx.text(a)) }
        let f = try function(named: d.function)
        if d.typeName.isEmpty, ctx[d.type.type].count > 0 {
            // `$S<Int>`: only for this instance of the type.
            module.addSpecializedDeinit(BridgedType(try type(d.type.type, root, lowered: true)), f)
            n.nsilSetDestructor()
        } else { module.setDeinit(n, f, isSerialized: !d.attributes.isEmpty) }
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
        if let all = unplaced.removeValue(forKey: s.id) { for (f, l) in all { f.bridged.nsilSetLocation(try location(l)) } }
    }

    // MARK: a file

    /// Loads a module. Every function is declared before anything refers to it, and the
    /// bodies come last. Returns what could not be loaded; the rest is there.
    func load(_ items: [StxItem], bodies: Bool = true) -> [SldError] {
        var errors: [SldError] = [], functions: [(StxFunction, Function)] = []
        func attempt(_ what: () throws(SldError) -> Void) { do throws(SldError) { try what() } catch { errors.append(error) } }
        for phase in 0 ..< Self.phases {
            for i in items where Self.phase(i) == phase {
                if case .function(let f) = i { attempt { () throws(SldError) in functions.append((f, try declare(f))) } }
                else { attempt { () throws(SldError) in try load(i) } }
            }
        }
        for id in unplaced.keys.sorted() { errors.append(SldError("unknown scope \(id)")) }
        unplaced = [:]
        if bodies { for (f, r) in functions { attempt { () throws(SldError) in try loadBody(f, r) } } }
        return errors
    }

    /// When an item is loaded. Functions are declared before anything that refers to them
    /// (globals do too), so that the module has them in the order of the text.
    static var phases: Int { 4 }
    static func phase(_ i: StxItem) -> Int {
        switch i {
        case .stage, .imports: return 0
        case .function: return 1
        case .vtable, .witnessTable, .moveOnlyDeinit: return 3
        default: return 2
        }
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
        case .property(let p): try property(p)
        case .differentiabilityWitness: throw unsupported("differentiability witnesses")
        case .coverageMap: throw unsupported("coverage maps")
        }
    }
}
