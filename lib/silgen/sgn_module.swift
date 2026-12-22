// A module's functions, globals and tables, in the order of the source.
// SELF_HOST_ROADMAP.md SH9.
//
// After Swift's lib/SILGen/SILGen.cpp and SILGenType.cpp, and
// include/swift/SIL/SILVTableVisitor.h and SILWitnessVisitor.h (Apache License 2.0 with
// Runtime Library Exception; swift.org). As there, a function that nobody wrote is only
// made when something refers to it.

extension SgnEmitter {
    // MARK: The program

    /// Everything that a module declares. `main`: the file whose statements run, or -1.
    func emitModule(main: Int32 = -1) {
        mainFile = main
        let files = sema.front.modules.first { $0.name == types.text(mainModule.name) }?.files ?? []
        if let file = files.first(where: { Int32($0.index) == main }) {
            let c = SgnConstant(kind: .entryPoint, decl: mainModule.id)
            _ = function(c)
            queue.removeAll { $0 == c }
            if let body = sema.checkTopLevel(file, in: mainModule) { make(c, body) } else { make(c, SwlBody(owner: mainModule, file: main)) }
            drain()
        }
        for d in mainModule.members { visit(d) }
        drain()
    }

    /// Makes what is waiting.
    func drain() {
        while !queue.isEmpty {
            // In the order in which it was asked for.
            let next = queue
            queue = []
            for c in next { make(c) }
        }
    }

    /// Makes a function and what is inside of it, then forgets their trees.
    private func make(_ c: SgnConstant, _ body: SwlBody? = nil) {
        emit(c, body)
        while !inner.isEmpty { emit(inner.removeFirst(), nil) }
        let local = localTypes
        localTypes = []
        for d in local { visit(d); drain() }
        for i in closures.indices { closures[i].body = none }
        localBodies = [:]; localNames = [:]; localUses = [:]; localCaptures = [:]; captureListItems = []
    }
    private var none: SwlBody { SwlBody(owner: mainModule, file: -1) }

    func isInner(_ c: SgnConstant) -> Bool { c.kind == .closure || localBodies[c.decl] != nil }

    private func emit(_ c: SgnConstant, _ given: SwlBody?) {
        guard let f = functions[c], f.blocks.first == nil else { return }
        do throws(SgnError) { try write(c, f, given) } catch {
            var e = error
            let d = decl(c)
            if e.file < 0 { e.file = d.file; e.offset = d.offset }
            e.message += " [\(info(c).name)]"
            errors.append(e)
            // Its callers stay right: somebody else has to have it.
            module.eraseBody(f)
            f.nsilLinkage = .PublicExternal
        }
    }

    private func write(_ c: SgnConstant, _ f: Function, _ given: SwlBody?) throws(SgnError) {
        let i = info(c), d = decl(c)
        func make(_ body: SwlBody, _ names: SgnBodyNames) throws(SgnError) -> SgnFunction {
            if body.hasErrors { throw SgnError("the source has errors") }
            let s = SgnFunction(self, f, i, body, owner: d)
            s.bodyNames = names
            s.locate(body.root >= 0 ? body.root : -1)
            s.declareLocalFunctions()
            return s
        }
        func named(_ body: SwlBody, _ context: SgnContext) throws(SgnError) -> SgnFunction { try make(body, names.number(body, context)) }
        switch c.kind {
        case .closure:
            let e = closures[Int(c.decl)]
            try make(e.body, e.names).emitBody()
        case .entryPoint: try named(given ?? none, .decl(d)).emitMain()
        case .function:
            if c.isForeign { return try make(none, SgnBodyNames()).emitForeignThunk() }
            if let b = localBodies[d.id] { return try (b.owner.isInTypeContext ? named(b, .decl(d)) : make(b, localNames[d.id] ?? SgnBodyNames())).emitBody() }
            if let b = sema.checkBody(of: d) { return try named(b, .decl(d)).emitBody() }
            if d.derivedFor != nil || d.storage?.derivedFor != nil { return try derived(d, make(none, SgnBodyNames())) }
            guard d.kind == .accessor else { throw SgnError("internal error: a function without a body") }
            if d.storage!.modifiers.contains(.lazy), d.accessorKind == .get { throw SgnError("not supported yet: a lazy property") }
            try make(accessorBody(d), SgnBodyNames()).emitBody()
        case .allocator, .initializer:
            let isClass = d.parent?.selfNominal?.kind == .class
            if c.kind == .allocator, isClass, !d.modifiers.contains(.convenience) { return try make(none, SgnBodyNames()).emitAllocator(d) }
            if d.derivedFor != nil { return try derived(d, make(none, SgnBodyNames())) }
            let s = try named(localBodies[d.id] ?? sema.checkBody(of: d) ?? none, .decl(d))
            if isClass { try s.emitClassInitializer(d) } else { try s.emitValueInitializer(d) }
        case .enumElement: try make(none, SgnBodyNames()).emitCase(d)
        case .destroyer, .deallocator, .ivarDestroyer:
            let nominal = d.kind == .deinitializer ? d.parent!.selfNominal! : d
            let isWritten = d.kind == .deinitializer && c.kind == (nominal.kind == .class ? .destroyer : .deallocator)
            let s = try named(isWritten ? localBodies[d.id] ?? sema.checkBody(of: d) ?? none : none, .decl(d))
            switch c.kind {
            case .destroyer: try s.emitDestroyer(nominal)
            case .deallocator: try s.emitDeallocator(nominal)
            default: try s.emitIvarDestroyer(nominal)
            }
        case .globalAccessor: try make(none, SgnBodyNames()).emitGlobalAccessor(d)
        case .onceFunction:
            guard let b = sema.checkInitializer(of: d) else { throw SgnError("internal error: a global without a value") }
            try named(b, .initialValue(d)).emitOnce(sema.siblings(of: d))
        case .defaultArgument:
            guard let b = sema.checkDefaultArgument(of: d, Int(c.index)) else { throw SgnError("internal error: no default argument") }
            try named(b, .defaultArgument(d, Int(c.index))).emitValue(b.root)
        case .initialValue:
            guard let b = sema.checkInitializer(of: d) else { return try make(none, SgnBodyNames()).emitNoValue() }
            try named(b, .initialValue(d)).emitValue(b.child(b.root, 1))
        }
    }

    // MARK: Declarations

    private func force(_ c: SgnConstant) { if isDefined(c) { _ = function(c); drain() } }
    /// The default arguments that have a function.
    private func defaultArguments(_ d: SwlDecl) {
        for i in sema.params(of: d).indices where sema.params(of: d)[i].hasDefault && sema.params(of: d)[i].syntax != nil && callSideDefault(d, i) == nil { force(constant(.defaultArgument, d, i)) }
    }

    func visit(_ d: SwlDecl) {
        guard visited.insert(d.id).inserted else { return }
        switch d.kind {
        case .function:
            if let c = cName(d) {
                var foreign = constant(.function, d)
                foreign.isForeign = true
                if c.isDefined { force(foreign) }
            }
            force(constant(.function, d))
            defaultArguments(d)
        case .initializer:
            if d.modifiers.contains(.implicit) { return }
            defaultArguments(d)
            force(constant(.allocator, d))
            if d.parent?.selfNominal?.kind == .class, !d.modifiers.contains(.convenience) { force(constant(.initializer, d)) }
        case .variable, .subscript:
            defaultArguments(d)
            if d.kind == .variable, sema.isStored(d) || d.modifiers.contains(.lazy) {
                if isGlobal(d) {
                    if isLazyGlobal(d) {
                        if sema.siblings(of: d)[0] === d { force(constant(.onceFunction, d)) }
                        force(constant(.globalAccessor, d))
                    } else { _ = global(d) }
                } else if d.binding?.initializer != nil, !d.modifiers.contains(.lazy) { force(constant(.initialValue, d)) }
            }
            for a in d.accessors where a.syntax != nil { force(constant(.function, a)) }
        case .struct, .enum, .class: visit(type: d)
        case .extension:
            for m in d.members { visit(m) }
            if let n = d.selfNominal, n.kind != .protocol { tables(n, d) }
        case .protocol: for m in d.members where m.kind.isNominal { visit(m) }
        default: break
        }
    }

    private func visit(type d: SwlDecl) {
        if d.kind == .class || d.kind == .struct { sema.synthesizeInitializers(of: d) }
        for m in d.members { visit(m) }
        if d.kind == .class {
            if needsIvarDestroyer(d) { force(destructor(.ivarDestroyer, d)) }
            force(destructor(.destroyer, d))
            force(destructor(.deallocator, d))
            do throws(SgnError) { try vtable(d) } catch { errors.append(error) }
            drain()
        } else if let x = d.members.first(where: { $0.kind == .deinitializer }) {
            let c = constant(.deallocator, x)
            force(c)
            module.setDeinit(nominal(d), function(c))
        }
        tables(d, d)
    }

    private func tables(_ nominal: SwlDecl, _ context: SwlDecl) {
        for c in sema.conformances(of: nominal).list where c.context === context && c.source != .inherited && hasTable(c.proto) {
            do throws(SgnError) { try witnessTable(c) } catch {
                var e = error
                if e.file < 0 { e.file = context.file; e.offset = context.offset }
                e.message += " [\(sema.fullName(nominal)): \(types.text(c.proto.name))]"
                errors.append(e)
            }
            drain()
        }
    }
    func hasTable(_ proto: SwlDecl) -> Bool { !sema.isInvertible(proto) && !names.isMarker(proto) }

    func destructor(_ kind: SgnConstant.Kind, _ nominal: SwlDecl) -> SgnConstant {
        constant(kind, nominal.members.first { $0.kind == .deinitializer } ?? nominal)
    }
    private func needsIvarDestroyer(_ d: SwlDecl) -> Bool {
        if sema.superclass(of: d).isNone { return false }
        let sig = signature(of: d)
        return sema.storedProperties(of: d).contains { !properties(lowered($0.type, sig), sig).contains(.trivial) }
    }

    // MARK: Accessors

    /// The accessors by which a property or subscript is used from outside, in order.
    func opaqueAccessors(_ d: SwlDecl) -> [SwlAccessorKind] {
        var out = [opaqueRead(d)]
        let s = sema.storage(of: d)
        if s.write == .immutable { return out }
        if d.parent?.kind != .protocol || d.accessors.contains(where: { $0.accessorKind == .set }) { out.append(.set) }
        if requiresModify(d) { out.append(d.accessors.contains { $0.accessorKind == .yieldingMutate } ? .yieldingMutate : .modify) }
        return out
    }
    func opaqueRead(_ d: SwlDecl) -> SwlAccessorKind {
        let s = sema.storage(of: d)
        if d.parent?.kind == .protocol {
            switch s.read {
            case .read: return .read
            case .yieldingBorrow: return .yieldingBorrow
            case .borrow: return .borrow
            default: return .get
            }
        }
        if has(d, "_borrowed") { return .read }
        let t = sema.valueType(of: d)
        if let c = sema.known("Copyable"), !sema.satisfies(t, c, sema.signature(of: d)) {
            if s.read == .borrow { return .borrow }
            return s.read == .getter ? .get : s.read == .yieldingBorrow ? .yieldingBorrow : .read
        }
        return .get
    }
    func requiresModify(_ d: SwlDecl) -> Bool { d.isInTypeContext && sema.storage(of: d).write != .immutable }

    /// A property's accessor, made up if the source doesn't have it.
    func accessor(_ d: SwlDecl, _ kind: SwlAccessorKind) -> SwlDecl {
        if let a = d.accessors.first(where: { $0.accessorKind == kind }) { return a }
        let key = Int64(d.id) << 8 | Int64(kind.rawValue)
        if let a = accessorTable[key] { return a }
        let a = sema.makeDecl(.accessor, d.name, in: d.parent, file: d.file, offset: d.offset)
        a.accessorKind = kind
        a.storage = d
        a.modifiers = d.modifiers.intersection([.static, .class, .final]).union(.implicit)
        accessorTable[key] = a
        sema.resolveInterface(a)
        return a
    }

    func usesOldValue(_ a: SwlDecl) -> Bool {
        if let known = oldValueTable[a.id] { return known }
        var uses = !sema.params(of: a).isEmpty
        if !uses, let b = sema.checkBody(of: a) {
            uses = b.nodes.contains { n in n.kind == .declRef && n.decl >= 0 && b.params.contains { $0.id == n.decl } }
        }
        oldValueTable[a.id] = uses
        return uses
    }

    /// The body of an accessor that nobody wrote.
    private func accessorBody(_ a: SwlDecl) throws(SgnError) -> SwlBody {
        guard let d = a.storage else { throw SgnError("internal error: an accessor of nothing") }
        let b = SwlBody(owner: a, file: a.file), t = sema.valueType(of: d), at = SwlRange(Int(a.offset), Int(a.offset))
        func lvalue(_ t: SwlType) -> SwlType { types.make(.lvalue, 0, [t.id]) }
        func variable(_ name: String, _ t: SwlType, _ modifiers: SwlModifiers) -> SwlDecl {
            let v = sema.makeDecl(.variable, types.name(name), in: a)
            v.type = t; v.typeState = .done; v.modifiers = modifiers
            return v
        }
        func ref(_ v: SwlDecl, _ t: SwlType) -> Int32 {
            let n = b.add(.declRef, at, [], .implicit)
            b.nodes[Int(n)].decl = v.id; b.nodes[Int(n)].type = t
            return n
        }
        var isPlace = false
        let isStored = sema.isStored(d), kind = a.accessorKind
        /// The property itself, or what its own accessors say.
        func place(_ value: SwlType) throws(SgnError) -> Int32 {
            guard d.isInTypeContext, let nominal = d.parent?.selfNominal else { return ref(d, value) }
            let n: Int32
            if d.isStatic { n = ref(d, value) } else {
                var own = sema.selfType(of: nominal)
                if let s = sema.signature(of: d) { own = s.reduce(own) }
                if b.selfDecl == nil {
                    let v = variable("self", own, nominal.kind == .class || !a.selfFlags.contains(.inout) ? .let : [])
                    v.selfFlags = a.selfFlags
                    b.selfDecl = v
                }
                isPlace = nominal.kind != .class && a.selfFlags.contains(.inout)
                let me = ref(b.selfDecl!, isPlace ? lvalue(own) : own)
                n = b.add(d.kind == .subscript ? .subscriptRef : .memberRef, at, [me] + b.params.filter { !$0.modifiers.contains(.implicit) }.map { ref($0, $0.type) }, [.implicit, .direct])
                b.nodes[Int(n)].decl = d.id; b.nodes[Int(n)].type = value
            }
            let args = identity(d)
            if !args.isEmpty { b.nodes[Int(n)].subs = types.make(.pack, 0, args.map { $0.id }) }
            return n
        }
        func statement(_ kind: SwlNodeKind, _ children: [Int32]) -> Int32 { b.add(kind, at, children, .implicit) }
        if d.kind == .subscript {
            for p in sema.params(of: d) {
                let v = variable(types.text(p.name), full(p.type, p.flags), .let)
                v.isParameter = true
                b.params.append(v)
            }
        }
        switch kind {
        case .get, .read, .yieldingBorrow:
            // What can be assigned to is read by a load.
            let isMutable = !d.modifiers.contains(.let) && (d.parent?.selfNominal?.kind == .class || d.isStatic || !d.isInTypeContext || a.selfFlags.contains(.inout))
            var v = try place(isMutable ? lvalue(t) : t)
            if isMutable { v = b.add(.load, at: v, [v], type: t) }
            b.root = statement(.brace, [statement(kind == .get ? .returnStmt : .yieldStmt, [v])])
        case .set:
            if d.accessors.contains(where: { $0.accessorKind == .willSet || $0.accessorKind == .didSet }) || !isStored && !d.modifiers.contains(.lazy) && !d.accessors.contains(where: { $0.accessorKind == .modify || $0.accessorKind == .yieldingMutate || $0.accessorKind == .unsafeMutableAddress || $0.accessorKind == .mutate }) {
                if !isStored { throw SgnError("not supported yet: the setter of an overridden property") }
            }
            let v = variable("value", t, [.let, .implicit])
            v.isParameter = true
            let to = try place(lvalue(t))
            b.params.append(v)
            let assign = b.add(.assign, at: to, [to, ref(v, t)], type: .void)
            b.root = statement(.brace, [assign])
        case .modify, .yieldingMutate:
            let p = try place(lvalue(t))
            b.root = statement(.brace, [statement(.yieldStmt, [b.add(.inoutRef, at: p, [p], type: types.make(.lvalue, 1, [t.id]))])])
        default: throw SgnError("not supported yet: this accessor for this property")
        }
        return b
    }

    // MARK: Globals

    /// Not inside of a function: a file's variable or a static one.
    func isGlobal(_ d: SwlDecl) -> Bool { d.kind == .variable && !d.isLocal && !d.isParameter && (d.parent?.kind == .module || d.isStatic) }
    /// Whether it gets its value when it is first used, not from the statements of the
    /// main file.
    func isLazyGlobal(_ d: SwlDecl) -> Bool { isGlobal(d) && (d.isStatic || d.file != mainFile || d.module !== mainModule) }
    func global(_ d: SwlDecl) -> GlobalVariable? {
        if let g = globals[d.id] { return g }
        guard isGlobal(d) else { return nil }
        let name = names.mangle(d) { $0.entity(d) }
        let isOurs = d.module === mainModule, isPrivate = sema.access(of: d) <= .fileprivate
        let made = module.makeGlobal(name, BridgedType(lowered(sema.referenceType(of: d), BridgedGenericSignature())),
                                     linkage: isOurs ? isPrivate ? .Private : .Public : .PublicExternal, isLet: d.modifiers.contains(.let))
        globals[d.id] = made
        return made
    }
    /// Whether a global's initial value has been made.
    func onceToken(_ d: SwlDecl) -> GlobalVariable? {
        let all = sema.siblings(of: d)
        if let g = tokens[all[0].id] { return g }
        let name = names.mangle(nil) { $0.globalInitializer(all, isFunction: false) }
        let made = module.makeGlobal(name, BridgedType(ast.builtinType(.builtinWord)), linkage: .Private)
        tokens[all[0].id] = made
        return made
    }
    /// The variables of the main file that a closure uses.
    func globalUses(of c: SgnConstant) -> [SwlDecl] {
        guard c.kind == .closure else { return [] }
        let s = closures[Int(c.decl)], b = s.body
        var out: [SwlDecl] = [], seen: Set<Int32> = [], work = [s.node]
        while let id = work.popLast() {
            let n = b[id]
            if n.kind == .declRef, n.decl >= 0, seen.insert(n.decl).inserted {
                let d = sema.decls[Int(n.decl)]
                if isGlobal(d), !isLazyGlobal(d) { out.append(d) }
            }
            work += b.children(id).reversed()
        }
        return out
    }
    func isCaptureListItem(_ d: SwlDecl) -> Bool { captureListItems.contains(d.id) }

    // MARK: What the library has

    func libraryFunction(_ name: String) -> SwlDecl? {
        if let d = libraryTable[name] { return d }
        let found = sema.lookupInModules(types.name(name), from: mainModule, all: true).first { $0.kind == .function }
        libraryTable[name] = found
        return found
    }
    func file(_ i: Int32) -> SwlFile? { i >= 0 && Int(i) < sema.front.files.count ? sema.front.files[Int(i)] : nil }

    func contextArguments(of d: SwlDecl, for t: SwlType) -> [SwlType] { d.parent.map { sema.contextSubstitution(of: $0, for: t).args } ?? [] }
    /// A declaration's generic parameters as arguments for themselves.
    func identity(_ d: SwlDecl) -> [SwlType] {
        let sig = sema.signature(of: d)
        return sema.contextParams(of: d.kind == .accessor ? d.storage ?? d : d).map { let t = sema.type(of: $0); return sig?.reduce(t) ?? t }
    }

    /// A default argument that is made where the call is: `nil`, `[]`, `[:]`, `#line`.
    func callSideDefault(_ d: SwlDecl, _ i: Int) -> SwlBody? {
        let c = constant(.defaultArgument, d, i)
        if let known = defaultTable[c] { return known }
        let params = sema.params(of: d)
        guard i < params.count else { return nil }
        let p = params[i]
        guard let s = p.syntax else {
            // Of a memberwise initialiser: a property that starts as nil without saying so.
            guard let v = property(d, i), v.binding?.initializer == nil else { return nil }
            let b = SwlBody(owner: d, file: d.file)
            b.root = b.add(.nilLiteral, SwlRange(Int(d.offset), Int(d.offset)), [], .implicit)
            b.nodes[Int(b.root)].type = p.type
            defaultTable[c] = b
            return b
        }
        guard let value = s.as(FunctionParameterSyntax.self)?.defaultValue?.value ?? s.as(EnumCaseParameterSyntax.self)?.defaultValue?.value else { return nil }
        let isHere = value.is(NilLiteralExprSyntax.self) || value.as(ArrayExprSyntax.self)?.elements.isEmpty == true
            || value.is(MacroExpansionExprSyntax.self) || value.as(DictionaryExprSyntax.self).map { if case .colon = $0.content { return true }; return false } == true
        guard isHere, let b = sema.checkDefaultArgument(of: d, i) else { return nil }
        defaultTable[c] = b
        return b
    }
    private func property(_ d: SwlDecl, _ i: Int) -> SwlDecl? {
        guard d.kind == .initializer, d.modifiers.contains(.implicit), let nominal = d.parent?.selfNominal else { return nil }
        let name = sema.params(of: d)[i].name
        return nominal.members.first { $0.kind == .variable && !$0.isStatic && $0.name == name }
    }
    func defaultArgument(_ d: SwlDecl, _ i: Int) -> SgnConstant {
        if let v = property(d, i) { return constant(.initialValue, v) }
        return constant(.defaultArgument, d, i)
    }

    /// SwlExprChecker.literalInitializers, for a tree that is done.
    func literalInitializers(_ node: SwlNode, _ t: SwlType, _ sig: SwlSignature?) -> SwlExprChecker.LiteralInitializers {
        typealias Out = SwlExprChecker.LiteralInitializers
        func conforms(_ t: SwlType, _ p: SwlDecl) -> Bool { sema.satisfies(t, p, sig) }
        func requirement(_ proto: SwlDecl, _ labels: [String]) -> SwlDecl? {
            proto.members.first { $0.kind == .initializer && $0.labels.map { types.text($0) } == labels }
        }
        func witness(_ type: SwlType, _ proto: SwlDecl?, _ labels: [String]) -> SwlDecl? {
            guard let proto, let r = requirement(proto, labels) else { return nil }
            guard let ref = sema.conformance(of: type, to: proto) else { return types.isTypeParameter(type) ? r : nil }
            return sema.witness(for: r, in: ref)
        }
        func inner(_ name: String) -> (proto: SwlDecl?, builtin: SwlDecl?) { (sema.known("ExpressibleBy" + name), sema.known("_ExpressibleByBuiltin" + name)) }
        let name: String, label: String, builtinLabels: [String]
        let text = ["utf8CodeUnitCount", "isASCII"]
        switch node.kind {
        case .integerLiteral: (name, label, builtinLabels) = ("IntegerLiteral", "integerLiteral", ["_builtinIntegerLiteral"])
        case .magicLiteral where node.decl == 1: (name, label, builtinLabels) = ("IntegerLiteral", "integerLiteral", ["_builtinIntegerLiteral"])
        case .floatLiteral: (name, label, builtinLabels) = ("FloatLiteral", "floatLiteral", ["_builtinFloatLiteral"])
        case .booleanLiteral: (name, label, builtinLabels) = ("BooleanLiteral", "booleanLiteral", ["_builtinBooleanLiteral"])
        case .stringLiteral, .magicLiteral:
            if let p = sema.known("ExpressibleByStringLiteral"), conforms(t, p) { (name, label, builtinLabels) = ("StringLiteral", "stringLiteral", ["_builtinStringLiteral"] + text) }
            else if let p = sema.known("ExpressibleByExtendedGraphemeClusterLiteral"), conforms(t, p) {
                (name, label, builtinLabels) = ("ExtendedGraphemeClusterLiteral", "extendedGraphemeClusterLiteral", ["_builtinExtendedGraphemeClusterLiteral"] + text)
            } else { (name, label, builtinLabels) = ("UnicodeScalarLiteral", "unicodeScalarLiteral", ["_builtinUnicodeScalarLiteral"]) }
        case .nilLiteral: return Out(initializer: sema.object(t, types) != nil ? nil : witness(t, sema.known("ExpressibleByNilLiteral"), ["nilLiteral"]))
        case .array: return Out(initializer: witness(t, sema.known("ExpressibleByArrayLiteral"), ["arrayLiteral"]))
        case .dictionary: return Out(initializer: witness(t, sema.known("ExpressibleByDictionaryLiteral"), ["dictionaryLiteral"]))
        case .interpolatedString: return Out(initializer: witness(t, sema.known("ExpressibleByStringInterpolation"), ["stringInterpolation"]))
        default: return Out()
        }
        let (proto, builtin) = inner(name)
        guard let builtin, let proto else { return Out() }
        if conforms(t, builtin) { return Out(builtin: witness(t, builtin, builtinLabels), builtinType: t) }
        guard let a = sema.associatedType(types.name(name + "Type"), in: proto) else { return Out() }
        let member = sema.memberType(a, of: t), own = sig?.reduce(member) ?? member
        return Out(builtin: witness(own, builtin, builtinLabels), builtinType: own, initializer: witness(t, proto, [label]))
    }

    // MARK: Where

    func location(_ file: Int32, _ offset: Int, _ scope: inout NsilDebugScope?, _ f: Function) -> BridgedLocation {
        guard let s = self.file(file) else { return BridgedLocation() }
        let p = s.location(offset)
        if scope == nil { scope = module.makeScope(loc: module.fileLocation(s.path, line: p.line, column: p.column), parent: nil, function: f) }
        return module.fileLocation(s.path, line: p.line, column: p.column, scope: scope)
    }

    // MARK: Declarations in tables and method instructions

    func member(_ c: SgnConstant) -> BridgedDeclRef {
        let d = decl(c), kind: BridgedDeclRef.Kind
        switch c.kind {
        case .allocator: kind = .allocator
        case .initializer: kind = .initializer
        case .destroyer: kind = .destroyer
        case .deallocator: kind = .deallocator
        case .ivarDestroyer: kind = .ivarDestroyer
        case .enumElement: kind = .enumElement
        default: kind = .function
        }
        if let m = memberTable[c] { return BridgedDeclRef(m, kind) }
        let owner = d.kind.isNominal ? d : d.parent?.selfNominal ?? d, made: Decl
        switch c.kind {
        case .destroyer, .deallocator, .ivarDestroyer: made = nominal(owner).nsilSetDestructor()
        case .allocator, .initializer: made = ast.makeConstructor(in: nominal(owner), isFailable: d.modifiers.contains(.failable))
        case .function where d.kind == .accessor:
            let a = ast.makeAccessor(d.storage?.kind == .subscript ? "subscript" : types.text(d.name), in: nominal(owner))
            a.nsilAccessorKind = ast.string(accessorName(d.accessorKind))
            made = a
        default: made = ast.makeFunc(types.text(d.name), in: nominal(owner))
        }
        if c.kind == .function || c.kind == .allocator || c.kind == .initializer {
            made.nsilInterfaceType = interfaceType(c, d)
            made.nsilAccess = access(sema.access(of: d))
            made.nsilParameterNames = made.nsilInterfaceType.node.function?.invocationSignature.isNull ?? true ? [] : sema.contextParams(of: d.kind == .accessor ? d.storage ?? d : d).map { identifier($0.name) }
        }
        memberTable[c] = made
        return BridgedDeclRef(made, kind)
    }
    private func accessorName(_ k: SwlAccessorKind) -> String {
        switch k {
        case .get: return "getter"
        case .set: return "setter"
        case .read: return "read"
        case .modify: return "modify"
        case .yieldingBorrow: return "yielding_borrow"
        case .yieldingMutate: return "yielding_mutate"
        case .borrow: return "borrow"
        case .mutate: return "mutate"
        case .unsafeAddress: return "addressor"
        case .unsafeMutableAddress: return "mutableAddressor"
        case .willSet: return "willSet"
        case .didSet: return "didSet"
        case .`init`: return "init"
        }
    }
    /// `<Self where Self : P> (Self) -> (Int) -> Bool`
    private func interfaceType(_ c: SgnConstant, _ d: SwlDecl) -> BridgedASTType {
        let s = shape(c)
        func made(_ params: [SwlParam], _ result: BridgedASTType, _ change: (NsilFunctionInfo) -> Void) -> BridgedASTType {
            let i = NsilFunctionInfo()
            i.representation = .Thick
            let list = params.map { type(full($0.type, $0.flags)) }
            if params.contains(where: { written($0.flags) != .Direct_Unowned }) { i.parameters = zip(params, list).map { BridgedParameterInfo($1.canonical, written($0.flags)) } }
            change(i)
            return ast.functionType(parameters: list, result: result, i)
        }
        let own = made(s.params, type(s.result)) { i in
            i.isThrowing = !s.thrown.isNone
            if !s.thrown.isNone, s.thrown != self.types.anyError { i.errorResult = BridgedResultInfo(self.type(s.thrown).canonical, .Owned) }
            i.coroutineKind = s.coroutine
            i.yields = s.yields.map { BridgedParameterInfo(self.type($0.type).canonical, $0.flags.contains(.inout) ? .Indirect_Inout : .Direct_Unowned) }
        }
        guard let me = s.me else { return own }
        return made([SwlParam(type: me.type, flags: d.kind == .initializer ? [] : me.flags)], own) { i in
            let sig = self.signature(s.signature)
            if !sig.isNull { i.invocationSignature = sig }
        }
    }

    // MARK: Classes

    private struct Entry {
        var method: SgnConstant
        var implementation: SgnConstant
        var kind: BridgedVTableEntry.Kind
    }

    private func isFinal(_ d: SwlDecl) -> Bool {
        let s = d.kind == .accessor ? d.storage ?? d : d
        return s.modifiers.contains(.final) || s.parent?.modifiers.contains(.final) == true || s.modifiers.contains(.static) && !s.modifiers.contains(.class)
            || s.kind == .variable && s.modifiers.contains(.let)
    }

    private func entries(_ d: SwlDecl, _ depth: Int = 0) -> [Entry] {
        if depth > 100 { return [] }
        var out: [Entry] = []
        if let up = sema.superclassDecl(of: d) {
            out = entries(up, depth + 1)
            for i in out.indices { out[i].kind = .Inherited }
        }
        sema.synthesizeInitializers(of: d)
        func add(_ c: SgnConstant, _ over: SgnConstant?) {
            if let over, let i = out.firstIndex(where: { $0.method == over || $0.implementation == over }) {
                for k in out.indices where out[k].method == out[i].method || out[k].implementation == over { out[k].implementation = c; out[k].kind = .Override }
                return
            }
            // One with generic parameters of its own can only be called directly.
            let x = decl(c), isInit = c.kind == .allocator
            if !isInit && isFinal(x) || !(x.kind == .accessor ? x.storage! : x).genericParams.isEmpty { return }
            out.append(Entry(method: c, implementation: c, kind: .Normal))
        }
        for m in d.members {
            switch m.kind {
            case .function: add(constant(.function, m), sema.overridden(by: m).map { constant(.function, $0) })
            case .initializer:
                let over = sema.overridden(by: m)
                if m.modifiers.contains(.convenience), !m.modifiers.contains(.required), over == nil { continue }
                add(constant(.allocator, m), over.map { constant(.allocator, $0) })
            case .variable, .subscript:
                let over = sema.overridden(by: m)
                for k in opaqueAccessors(m) {
                    add(constant(.function, accessor(m, k)), over.flatMap { o in opaqueAccessors(o).contains(k) ? constant(.function, accessor(o, k)) : nil })
                }
            default: break
            }
        }
        return out
    }

    private func vtable(_ d: SwlDecl) throws(SgnError) {
        guard let cl = nominal(d) as? ClassDecl else { return }
        var list: [BridgedVTableEntry] = []
        for e in entries(d) {
            // The method's own class may not be allowed to see it.
            let f = function(e.implementation)
            if e.method != e.implementation, !fits(e.implementation, e.method) { throw SgnError("not supported yet: an override with another type: \(info(e.implementation).name)") }
            list.append(BridgedVTableEntry.create(e.kind, false, member(e.method), f.bridged))
        }
        let end = destructor(.deallocator, d)
        list.append(BridgedVTableEntry.create(.Normal, false, member(end), function(end).bridged))
        if needsIvarDestroyer(d) {
            let i = destructor(.ivarDestroyer, d)
            list.append(BridgedVTableEntry.create(.Normal, false, member(i), function(i).bridged))
        }
        _ = module.makeVTable(cl, entries: list)
    }
    /// Whether the implementation can be called as the method, `self` aside.
    private func fits(_ a: SgnConstant, _ b: SgnConstant) -> Bool {
        let f = info(a).type.node.function!, g = info(b).type.node.function!
        guard f.parameters.count == g.parameters.count, f.results.count == g.results.count, (f.errorResult == nil) == (g.errorResult == nil) else { return false }
        func same(_ x: BridgedCanType, _ y: BridgedCanType) -> Bool { x.getRawType().type == y.getRawType().type || x.getRawType().sgnIsReference && y.getRawType().sgnIsReference }
        for (x, y) in zip(f.parameters.dropLast(), g.parameters.dropLast()) where x.convention != y.convention || !same(x.type, y.type) { return false }
        for (x, y) in zip(f.results, g.results) {
            if x.convention != y.convention { return false }
            // `Self?` and so on: references either way.
            if !same(x.type, y.type), a.kind != .allocator { return false }
        }
        return true
    }

    // MARK: Conformances

    private func witnessTable(_ c: SwlConformance) throws(SgnError) {
        guard let p = nominal(c.proto) as? ProtocolDecl else { return }
        let own = nominal(c.nominal)
        guard let made = own.nsilConformances.first(where: { $0.node.proto === p }) else { throw SgnError("internal error: a conformance that isn't declared") }
        let sig = sema.signature(of: c.context) ?? sema.signature(of: c.nominal)
        made.node.signature = signature(sig)
        made.node.moduleName = ast.identifier(types.text(mainModule.name))
        var entries: [BridgedWitnessTableEntry] = []
        let me = types.param(0, 0), type = sema.selfType(of: c.nominal)
        sema.ensureRules(for: c.proto)
        for r in c.proto.requirementSignature where r.kind == .conformance && hasTable(r.proto!) {
            guard let q = nominal(r.proto!) as? ProtocolDecl else { continue }
            if r.subject == me {
                entries.append(BridgedWitnessTableEntry.createBaseProtocol(q.bridged, conformance(self.type(type), r.proto!)))
                continue
            }
            let t = sema.substitute(r.subject) { $0 == me ? type : nil }, u = sig?.reduce(t) ?? t
            entries.append(BridgedWitnessTableEntry.createAssociatedConformance(self.type(r.subject).canonical, conformance(self.type(u), r.proto!)))
        }
        for a in c.proto.members where a.kind == .associatedType {
            // One that an inherited protocol has isn't repeated.
            if sema.allInheritedProtocols(of: c.proto).contains(where: { p in p.members.contains { $0.kind == .associatedType && $0.name == a.name } }) { continue }
            let t = sema.typeWitness(a.name, c)
            if t.isError || t.isNone { throw SgnError("no type for \(types.text(a.name))") }
            entries.append(BridgedWitnessTableEntry.createAssociatedType(ast.makeAssociatedType(types.text(a.name), in: p).bridged, self.type(t).canonical))
        }
        sema.checkWitnesses(c)
        for w in c.witnesses {
            if w.requirement.overriddenState == .done && w.requirement.overridden != nil || !sema.overriddenRequirements(by: w.requirement).isEmpty { continue }
            if w.requirement.kind.isStorage {
                for k in opaqueAccessors(w.requirement) { entries.append(try entry(accessor(w.requirement, k), k, w, c, made)) }
            } else { entries.append(try entry(w.requirement, nil, w, c, made)) }
        }
        let isPublic = effectiveAccess(c.nominal) >= .public && effectiveAccess(c.proto) >= .public
        let t = module.makeWitnessTable(made, linkage: isPublic ? .Public : .Shared, entries: entries)
        t.conditionalConformances = made.node.conditionalRequirements.compactMap {
            if case .conformance(let s, let q) = $0 { return (s, ast.abstractConformance(s, q)) }
            return nil
        }
    }

    private func entry(_ r: SwlDecl, _ kind: SwlAccessorKind?, _ w: SwlWitness, _ c: SwlConformance, _ made: BridgedConformance) throws(SgnError) -> BridgedWitnessTableEntry {
        let k = constant(r.kind == .initializer ? .allocator : .function, r)
        guard let d = w.decl else { throw SgnError("nothing witnesses \(sema.fullName(w.requirement))") }
        let target: SgnConstant
        if d.kind == .enumElement { target = constant(.enumElement, d) } else if d.kind == .initializer { target = constant(.allocator, d) } else {
            target = constant(.function, kind.map { accessor(d, $0) } ?? d)
        }
        let f = try witnessThunk(k, r, target, w, c, made)
        return BridgedWitnessTableEntry.createMethod(member(k), OptionalBridgedFunction(obj: f.bridged.obj))
    }

    /// The function that a protocol's callers call: arguments as the requirement has
    /// them, the type's own function inside (emitProtocolWitness).
    private func witnessThunk(_ k: SgnConstant, _ r: SwlDecl, _ target: SgnConstant, _ w: SwlWitness, _ c: SwlConformance, _ made: BridgedConformance) throws(SgnError) -> Function {
        let name = names.witness(r, c)
        if let f = module.function(named: name) { return f }
        guard (r.kind == .accessor ? r.storage! : r).genericParams.isEmpty else { throw SgnError("not supported yet: a witness for a generic requirement: \(name)") }
        // The requirement's type for this conformance.
        let abstract = info(k).type, sig = made.node.signature, me = type(sema.selfType(of: c.nominal))
        let map = ast.substitutionMap(abstract.node.function!.invocationSignature, [me])
        let t = abstract.nsilSubstGenericArgs(map).node.function!.copy()
        t.representation = .WitnessMethod
        t.witnessConformance = made
        t.invocationSubstitutions = BridgedSubstitutionMap()
        t.invocationSignature = sig.isNull || sig.areAllParamsConcrete() ? BridgedGenericSignature() : sig
        let lowered = ast.silFunctionType(t)
        let isPublic = effectiveAccess(c.nominal) >= .public && effectiveAccess(c.proto) >= .public
        guard let f = module.makeFunction(name, lowered, linkage: isPublic ? .Public : .Shared) else { throw SgnError("internal error: not a function type: \(name)") }
        f.nsilFlags.insert(.isTransparent)
        f.nsilThunkKind = .IsThunk
        inlining([decl(target), decl(target).storage ?? decl(target)], f)
        var shape = self.shape(k)
        shape.signature = sema.signature(of: c.context) ?? sema.signature(of: c.nominal)
        let i = SgnConstantInfo(k, name, shape, lowered, sig)
        let s = SgnFunction(self, f, i, SwlBody(owner: decl(target), file: -1), owner: c.context)
        var arguments = w.substitutions
        if arguments.isEmpty { arguments = contextArguments(of: decl(target), for: sema.selfType(of: c.nominal)) }
        do throws(SgnError) { try s.emitWitness(target, arguments) } catch {
            module.eraseBody(f)
            f.nsilLinkage = .PublicExternal
            throw error
        }
        return f
    }

    // MARK: What the compiler writes itself

    private func derived(_ d: SwlDecl, _ s: SgnFunction) throws(SgnError) {
        throw s.unsupported("the compiler's own \(sema.fullName(d))")
    }

    func reabstractionThunk(_ from: BridgedASTType, _ to: BridgedASTType, _ sig: BridgedGenericSignature) throws(SgnError) -> Function {
        throw SgnError("not supported yet: \(nsilDescribe(from)) as \(nsilDescribe(to))")
    }
}

extension SgnFunction {
    /// emitNativeToForeignThunk, for types that C and Swift pass alike.
    func emitForeignThunk() throws(SgnError) {
        try makeEntry()
        var k = info.constant
        k.isForeign = false
        var args: [Value] = []
        while parameterNext < parameterTypes.count { args.append(try nextParameter()) }
        let own = e.info(k).type.node.function!
        for (a, p) in zip(args, own.parameters) where p.convention != .Direct_Unowned || a.bridged.getType().isAddress() { throw unsupported("this parameter for C") }
        let r = try applied(try functionRef(e.function(k)), callee(.constant(k), k, []), args)
        try emitReturn(r)
    }

    /// Calls `k` with the arguments that a requirement's callers give.
    func emitWitness(_ k: SgnConstant, _ arguments: [SwlType]) throws(SgnError) {
        try makeEntry()
        try emitResultParameters()
        let mine = info.type.node.function!, d = e.decl(k)
        var given: [SgnValue] = []
        for p in mine.parameters {
            let a = try nextParameter(), isOwned = p.convention == .Direct_Owned || p.convention == .Indirect_In
            given.append(SgnValue(a, isOwned && !isTrivial(a) ? push(.destroy(a)) : .none, isLValue: p.convention == .Indirect_Inout))
        }
        try prepareEpilog(hasResult: false)
        let isDynamic = d.parent?.kind == .class && !isFinal(d) && !(k.kind == .allocator && !d.modifiers.contains(.required))
        let c = callee(isDynamic ? .classMethod(k) : .constant(k), k, arguments)
        let target = c.type.nsilSubstGenericArgs(c.substitutions), theirs = target.node.function!
        if theirs.parameters.count + 1 == given.count { given.removeLast() }
        guard theirs.parameters.count == given.count else { throw unsupported("a witness whose arguments come in another number") }
        let wanted = nsilArgumentTypes(target, module.hasLoweredAddresses).suffix(given.count)
        var args: [SgnValue] = []
        for (v, (t, p)) in zip(given, zip(wanted, theirs.parameters)) {
            if v.isLValue { args.append(v); continue }
            args.append(try adjusted(v, t, p.convention))
        }
        // The results: at least as many in memory as the function has there.
        var rooms: [Value] = [], direct: [(Int, BridgedType)] = [], next = 0
        let isWhole = mine.results.count == 1 && theirs.results.count > 1 && !returnAddresses.isEmpty
        for (i, r) in theirs.results.enumerated() {
            let t = environment(BridgedType(r.type.getRawType().substLowered(theirs.patternSubstitutions)))
            if r.convention == .Indirect {
                if isWhole { rooms.append(try tupleElementAddr(returnAddresses[0], i)) } else {
                    guard next < returnAddresses.count else { throw unsupported("a witness that returns in memory what is wanted as a value") }
                    rooms.append(returnAddresses[next])
                    next += 1
                }
            } else {
                if !isWhole, i < mine.results.count, mine.results[i].convention == .Indirect { direct.append((next, t)); next += 1 } else { direct.append((isWhole ? i : -1, t)) }
            }
        }
        if theirs.coroutineKind != 0 { return try yielding(c, args) }
        let made = try apply(c, args, rooms)
        var parts = made
        if direct.count > 1, made.count == 1 { parts = Array(try add(destructuring(made[0])).results) }
        var out: [Value] = []
        for (v, (at, _)) in zip(parts, direct) {
            if at < 0 { out.append(v); continue }
            let to = isWhole ? try tupleElementAddr(returnAddresses[0], at) : returnAddresses[at]
            try store(v, to)
        }
        try emitCleanups(to: 0)
        cleanups = []
        try emitReturn(out)
        returnDest.map { erase($0.block) }
        returnDest = nil
        try emitOtherWaysOut()
    }
    private func environment(_ t: BridgedType) -> BridgedType { sig.isNull ? t : BridgedType(sig.mapTypeIntoEnvironment(t.ast)) }
    private func destructuring(_ v: Value) -> NsilInstSpec {
        var s = NsilInstSpec(.destructureTupleInst)
        s.operands = [v]
        s.types = (0..<v.bridged.getType().getNumTupleElements()).map { v.bridged.getType().getTupleElementType($0) }
        return s
    }
    private func yielding(_ c: SgnCallee, _ args: [SgnValue]) throws(SgnError) {
        let (values, token) = try beginApply(c, args)
        guard let u = unwindDest else { throw error("internal error: not a coroutine") }
        let y = info.type.node.function!.yields
        guard y.count == values.count else { throw unsupported("a witness that yields in another number") }
        for (v, p) in zip(values, y) where nsilIsIndirect(p.convention, true) != v.isAddress { throw unsupported("a witness that yields in another form") }
        try yield(values.map { $0.value! }, u)
        _ = token
        try emitCleanups(to: 0)
        try emitReturn([])
        returnDest.map { erase($0.block) }
        returnDest = nil
        try emitOtherWaysOut()
    }
}
