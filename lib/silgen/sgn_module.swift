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
        beginStack()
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
        // Nothing that was refused uses it, so that nothing has said it.
        if errors.isEmpty, let e = refusedType { errors.append(e) }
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
    func make(_ c: SgnConstant, _ body: SwlBody? = nil) {
        emit(c, body)
        while !inner.isEmpty { emit(inner.removeFirst(), nil) }
        let local = localTypes
        localTypes = []
        // The library's are found when something asks for them.
        for d in local where !isOnDemand { visit(d); drain() }
        for i in closures.indices { closures[i].body = none }
        localBodies = [:]; localUses = [:]; localCaptures = [:]; captureListItems = []
        openedNumbers = [:]; openedTypes = [:]; openedBody = nil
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
            if !e.isRepeated { errors.append(e) }
            // Its callers stay right: somebody else has to have it.
            module.eraseBody(f)
            f.nsilLinkage = .PublicExternal
        }
    }

    /// Makes a function's body, or leaves it to somebody else. `make` has the SgnFunction to
    /// itself: that refers to the body, so it has to be gone before the body is.
    func fill(_ f: Function, _ make: () throws(SgnError) -> Void) throws(SgnError) {
        do throws(SgnError) { try make() } catch {
            module.eraseBody(f)
            f.nsilLinkage = .PublicExternal
            throw error
        }
    }

    private func write(_ c: SgnConstant, _ f: Function, _ given: SwlBody?) throws(SgnError) {
        var last: SgnFunction?
        try write(c, f, given, &last)
        if let s = last { for d in s.declared { if let k = try s.localFunction(d) { _ = function(k) } } }
        // finalizeEmission: swiftc does it for these only.
        switch c.kind {
        case .function, .defaultArgument, .initialValue: if !isConventionThunk(c) { last?.mergeCleanupBlocks() }
        case .closure where closures[Int(c.decl)].isDefer: last?.mergeCleanupBlocks()
        default: break
        }
    }
    private func write(_ c: SgnConstant, _ f: Function, _ given: SwlBody?, _ last: inout SgnFunction?) throws(SgnError) {
        let i = info(c), d = decl(c)
        // In a call the checker refuses packs.
        if let e = refusal(d) { throw e }
        if types.flags(sema.interfaceType(of: d)).contains(.hasPack) { throw SgnError("not supported yet: parameter packs") }
        func make(_ body: SwlBody, _ names: SgnBodyNames) throws(SgnError) -> SgnFunction {
            if body.hasErrors { throw SgnError("the source has errors") }
            let s = SgnFunction(self, f, i, body, owner: d)
            last = s
            s.bodyNames = names
            s.locate(body.root >= 0 ? body.root : -1)
            s.placeAtOwner()
            if c.kind == .closure { let own = closures[Int(c.decl)]; if own.body === body, own.node >= 0, body[own.node].kind == .autoclosure { s.move(to: body[own.node].start) } }
            s.findEnd()
            s.declareLocalFunctions()
            return s
        }
        func named(_ body: SwlBody, _ context: SgnContext) throws(SgnError) -> SgnFunction { try make(body, names.number(body, context)) }
        if isConventionThunk(c) { return try make(none, SgnBodyNames()).emitConventionThunk() }
        switch c.kind {
        case .closure:
            let e = closures[Int(c.decl)]
            try make(e.body, e.names).emitBody()
        case .entryPoint: try named(given ?? none, .decl(d)).emitMain()
        case .function:
            if let b = localBodies[d.id] {
                let s = try named(b, .decl(d))
                if d.modifiers.contains(.implicit), let v = d.storage, hasLocalAccessors(v) { s.ownStorage = v.id }
                return try s.emitBody()
            }
            if let b = sema.checkBody(of: d) { return try named(b, .decl(d)).emitBody() }
            if d.derivedFor != nil || d.storage?.derivedFor != nil { return try named(derivedBody(d), .decl(d)).emitBody() }
            guard d.kind == .accessor else { throw SgnError("internal error: a function without a body") }
            let isLazy = d.storage!.modifiers.contains(.lazy) && d.accessorKind == .get, b = try accessorBody(d)
            let s = isLazy ? try named(b, .decl(d)) : try make(b, SgnBodyNames())
            // A lazy one's first value isn't part of the accessor: it may read another object's.
            if !(d.accessorKind == .get && d.storage!.modifiers.contains(.lazy)) { s.ownStorage = d.storage!.id }
            if sema.storage(of: d.storage!).read == .inherited, let up = sema.overridden(by: d.storage!) { s.superStorage = up.id }
            try s.emitBody()
        case .allocator, .initializer:
            let isClass = d.parent?.selfNominal?.kind == .class
            if c.kind == .allocator, isClass, !d.modifiers.contains(.convenience) { return try make(none, SgnBodyNames()).emitAllocator(d) }
            let s = try named(d.derivedFor != nil ? derivedBody(d) : localBodies[d.id] ?? sema.checkBody(of: d) ?? none, .decl(d))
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
            if let v = property(d, Int(c.index)) { return try make(none, SgnBodyNames()).emitStoredDefault(v) }
            guard let b = sema.checkDefaultArgument(of: d, Int(c.index)) else { throw SgnError("internal error: no default argument") }
            if b.root < 0 { throw SgnError("the source has errors") }
            try named(b, .defaultArgument(d, Int(c.index))).emitValue(b.root)
        case .initialValue:
            guard !d.modifiers.contains(.lazy), let b = sema.checkInitializer(of: d) else { return try make(none, SgnBodyNames()).emitNoValue() }
            if b.root < 0 { throw SgnError("the source has errors") }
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
        if has(d, "_unavailableInEmbedded") { return }
        guard visited.insert(d.id).inserted else { return }
        place = (d.file, d.offset)
        // The main file's variables are refused where they get their values.
        if d.kind == .variable, sema.isStored(d), !isGlobal(d) || isLazyGlobal(d), var e = refusal(d) {
            e.message += " [\(types.text(d.name))]"
            if !e.isRepeated { errors.append(e) }
            return
        }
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
                } else if d.modifiers.contains(.lazy) ? d.parent?.selfNominal?.kind == .class : sema.siblings(of: d)[0] === d && (d.binding?.initializer != nil || sema.hasInitialValue(d)) { force(constant(.initialValue, d)) }
            }
            for a in d.accessors where a.syntax != nil { force(constant(.function, a)) }
            if d.isInTypeContext, d.parent?.selfNominal?.kind != .protocol {
                // Those that nobody wrote, for other modules.
                for k in opaqueAccessors(d) {
                    let c = constant(.function, accessor(d, k)), l = linkage(c, isDefinition: true)
                    if l == .Public || l == .PublicNonABI || l == .Package { force(c) }
                }
            }
            if d.kind == .variable, d.modifiers.contains(.lazy), !d.isStatic { force(constant(.function, accessor(d, .get))) }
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
            attempt(sema.fullName(d), at: d) { () throws(SgnError) in try vtable(d) }
            drain()
        } else if let x = d.members.first(where: { $0.kind == .deinitializer }) {
            let c = constant(.deallocator, x)
            force(c)
            module.setDeinit(nominal(d), function(c), isSerialized: effectiveAccess(d) >= .public)
        }
        tables(d, d)
    }

    private func tables(_ nominal: SwlDecl, _ context: SwlDecl) {
        for c in sema.conformances(of: nominal).list where c.context === context && c.source != .inherited && hasTable(c.proto) {
            attempt("\(sema.fullName(nominal)): \(types.text(c.proto.name))", at: context) { () throws(SgnError) in try witnessTable(c) }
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

    /// The requirement that has the table's entry, if this one only repeats it
    /// (getOverriddenWitnessTableEntry).
    func firstRequirement(_ k: SgnConstant) -> SgnConstant? {
        let d = decl(k)
        if d.kind == .accessor {
            guard let s = d.storage, let kind = d.accessorKind, let b = sema.overriddenRequirements(by: s).first(where: { opaqueAccessors($0).contains(kind) }) else { return nil }
            return constant(k.kind, accessor(b, kind))
        }
        return sema.overriddenRequirements(by: d).first.map { constant(k.kind, $0) }
    }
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
        switch s.read {
        case .yieldingBorrow: return .yieldingBorrow
        case .borrow where d.parent?.kind == .protocol: return .borrow
        case .read where d.parent?.kind == .protocol: return .read
        default: break
        }
        if has(d, "_borrowed") { return .read }
        // What can't be copied is lent, whatever it is made with (OpaqueReadOwnershipRequest).
        guard let c = sema.known("Copyable"), !sema.satisfies(sema.valueType(of: d), c, sema.signature(of: d)) else { return .get }
        return s.read == .borrow ? .borrow : .read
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
        // One made for others changes `self` only if they do.
        func changes(_ kinds: [SwlAccessorKind]) -> Bool? {
            guard let g = d.accessors.first(where: { kinds.contains($0.accessorKind) }) else { return nil }
            sema.resolveInterface(g)
            return g.selfFlags.contains(.inout)
        }
        if !d.isStatic, d.isInTypeContext, kind == .read || kind == .modify {
            let get = changes([.get, .read, .yieldingBorrow, .borrow, .unsafeAddress]) ?? false
            if kind == .read { if get { a.modifiers.insert(.mutating) } } else if let set = changes([.set, .modify, .yieldingMutate, .mutate, .unsafeMutableAddress]) {
                a.modifiers.insert(get || set ? .mutating : .nonmutating)
            }
        }
        accessorTable[key] = a
        sema.resolveInterface(a)
        if kind == .get, d.modifiers.contains(.lazy), !d.isStatic, d.parent?.selfNominal?.kind != .class { a.selfFlags = .inout }
        return a
    }

    func usesOldValue(_ a: SwlDecl) -> Bool {
        if let known = oldValueTable[a.id] { return known }
        var uses = !sema.params(of: a).isEmpty
        if !uses, let b = localBodies[a.id] ?? sema.checkBody(of: a) {
            uses = b.nodes.contains { n in n.kind == .declRef && n.decl >= 0 && b.params.contains { $0.id == n.decl } }
        }
        oldValueTable[a.id] = uses
        return uses
    }

    // MARK: Globals

    /// Not inside of a function: a file's variable or a static one.
    func isGlobal(_ d: SwlDecl) -> Bool { d.kind == .variable && !d.isLocal && !d.isParameter && (d.parent?.kind == .module || d.isStatic) }
    /// Whether it gets its value when it is first used, not from the statements of the
    /// main file.
    func isLazyGlobal(_ d: SwlDecl) -> Bool { isGlobal(d) && externName(d) == nil && (d.isStatic || d.file != mainFile || d.module !== mainModule || has(d, "section") || has(d, "_section")) }
    func global(_ d: SwlDecl) -> GlobalVariable? {
        if let g = globals[d.id] { return g }
        guard isGlobal(d) else { return nil }
        let name = givenName(d) ?? names.mangle(d) { $0.entity(d) }
        let external = externName(d), isOurs = d.module === mainModule && external == nil
        let made = module.makeGlobal(name, BridgedType(lowered(sema.referenceType(of: d), BridgedGenericSignature())),
                                     linkage: isOurs ? .Public : .PublicExternal, isLet: d.modifiers.contains(.let))
        globals[d.id] = made
        if let made {
            let g = SwiftObject(made).getAs(NsilGlobalNode.self)
            g.nsilMarkedAsUsed = has(d, "used") || has(d, "_used")
            let v = ast.makeVar(types.text(d.name), in: ast.makeModule(types.text(d.module?.name ?? mainModule.name)), type: type(sema.valueType(of: d)), isLet: d.modifiers.contains(.let))
            describe(v, d)
            made.bridged.nsilSetDecl(v)
            if let external { g.nsilOtherAttributes.append(ast.string("[asmname \"" + external + "\"]")) }
            if givenName(d) != nil { g.nsilMustBeStatic = true }
            for a in d.attributes where ["section", "_section"].contains(types.text(a.name)) {
                if let q = quoted(a) { g.nsilMustBeStatic = true; g.nsilOtherAttributes.append(ast.string("[section \"" + q + "\"]")) }
            }
            if g.nsilMustBeStatic, d.module !== programModule { staticGlobals[SwiftObject(made)] = d }
        }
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
    /// The main file's variables that a function mentions and what it captures itself, not
    /// only by way of a local function that it calls.
    func ownUses(of c: SgnConstant) -> [SwlDecl] {
        let captured = Set(info(c).shape.captures.map(\.decl.id))
        return uses(of: c) { captured.contains($0.id) || self.isOfMain($0) }
    }
    func ownUses(in b: SwlBody, _ root: Int32) -> [SwlDecl] { uses(in: b, root) { self.isOfMain($0) } }
    private func isOfMain(_ d: SwlDecl) -> Bool { isGlobal(d) && !isLazyGlobal(d) && externName(d) == nil || localsOfMain.contains(d.id) }
    private func uses(of c: SgnConstant, _ isWanted: (SwlDecl) -> Bool) -> [SwlDecl] {
        if let b = localBodies[c.decl], c.kind == .function { return uses(in: b, b.root, isWanted) }
        guard c.kind == .closure else { return [] }
        let s = closures[Int(c.decl)]
        return uses(in: s.body, s.node, isWanted)
    }
    private func uses(in b: SwlBody, _ root: Int32, _ isWanted: (SwlDecl) -> Bool) -> [SwlDecl] {
        var out: [SwlDecl] = [], seen: Set<Int32> = [], work = [root]
        while let id = work.popLast() {
            if id < 0 { continue }
            let n = b[id]
            if n.kind == .localDecl, let inner = b.nested.first(where: { $0.owner.id == n.decl && $0.parameter < 0 }) {
                // A function inside; the recursion goes with the source's nesting.
                for d in uses(in: inner, inner.root, isWanted) where seen.insert(d.id).inserted { out.append(d) }
                continue
            }
            if n.kind == .declRef, n.decl >= 0, seen.insert(n.decl).inserted {
                let d = sema.decls[Int(n.decl)]
                if isWanted(d) { out.append(d) }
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
    /// The library's own tables are only for looking things up.
    private var tableLinkage: BridgedLinkage { isOnDemand && mainModule !== programModule ? .PublicExternal : .Shared }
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
            guard let v = property(d, i), v.binding?.initializer == nil || v.modifiers.contains(.lazy) else { return nil }
            let b = SwlBody(owner: d, file: d.file)
            b.root = b.add(.nilLiteral, SwlRange(Int(d.offset), Int(d.offset)), [], .implicit)
            b.nodes[Int(b.root)].type = p.type
            defaultTable[c] = b
            return b
        }
        guard let value = s.as(FunctionParameterSyntax.self)?.defaultValue?.value ?? s.as(EnumCaseParameterSyntax.self)?.defaultValue?.value else { return nil }
        guard value.is(NilLiteralExprSyntax.self) || value.is(MacroExpansionExprSyntax.self), let b = sema.checkDefaultArgument(of: d, i) else { return nil }
        defaultTable[c] = b
        return b
    }
    private func property(_ d: SwlDecl, _ i: Int) -> SwlDecl? {
        guard d.kind == .initializer, d.modifiers.contains(.implicit), let nominal = d.parent?.selfNominal else { return nil }
        let name = sema.params(of: d)[i].name
        return nominal.members.first { $0.kind == .variable && !$0.isStatic && $0.name == name }
    }
    func defaultArgument(_ d: SwlDecl, _ i: Int) -> SgnConstant {
        constant(.defaultArgument, d, i)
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

    /// Where a declaration is, as the diagnostics give it back: the file's index and the
    /// place in it, both from 1.
    func sourceLoc(_ file: Int32, _ offset: Int32) -> swift.SourceLoc {
        file < 0 || offset < 0 ? swift.SourceLoc() : swift.SourceLoc(position: UInt64(file + 1) << 32 | UInt64(offset + 1))
    }
    /// What passes report about a variable: where it is, and the `let` that can become a `var`.
    func describe(_ v: Decl, _ d: SwlDecl) {
        v.nsilLoc = sourceLoc(d.file, d.offset)
        if sema.hasInitialValue(d) { v.nsilFlags.insert(.hasInitialValue) }
        guard d.modifiers.contains(.let), !d.isParameter, let b = d.binding, b.pattern.is(IdentifierPatternSyntax.self),
              let all = b.parent?.parent?.as(VariableDeclSyntax.self), all.bindings.count == 1 else { return }
        v.nsilLetLoc = sourceLoc(d.file, Int32(clamping: all.bindingSpecifier.positionAfterSkippingLeadingTrivia.utf8Offset))
    }

    func location(_ file: Int32, _ offset: Int, _ scope: inout NsilDebugScope?, _ f: Function) -> BridgedLocation {
        guard let s = self.file(file) else { return BridgedLocation() }
        let p = s.location(offset)
        if scope == nil { scope = module.makeScope(loc: module.fileLocation(s.path, line: p.line, column: p.column), parent: nil, function: f) }
        return module.fileLocation(s.path, line: p.line, column: p.column, scope: scope)
    }

    /// A class type as the class above it (or the same one) that is `up`.
    func superclass(of t: SwlType, _ up: SwlDecl) -> SwlType? {
        var over = t
        while types.kind(over) == .nominal, types.payload(over) != up.id {
            let cl = sema.decls[Int(types.payload(over))], (params, args) = sema.contextSubstitution(of: cl, for: over)
            over = sema.substitute(sema.superclass(of: cl), params, args)
        }
        return types.kind(over) == .nominal ? over : nil
    }

    // MARK: Declarations in tables and method instructions

    func member(_ c: SgnConstant) -> BridgedDeclRef {
        let d = decl(c), kind: BridgedDeclRef.Kind
        func around() -> Decl {
            if d.kind.isNominal { return nominal(d) }
            return d.parent?.selfNominal.map { nominal($0) } ?? ast.makeModule(types.text(d.module?.name ?? mainModule.name))
        }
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
        let owner = d.kind.isNominal ? d : d.parent?.selfNominal ?? d, made: Decl, place = around()
        switch c.kind {
        case .destroyer, .deallocator, .ivarDestroyer: made = nominal(owner).nsilSetDestructor()
        case .allocator, .initializer: made = ast.makeConstructor(in: nominal(owner), isFailable: d.modifiers.contains(.failable))
        case .function where d.kind == .accessor:
            let a = ast.makeAccessor(d.storage?.kind == .subscript ? "subscript" : types.text(d.name), in: place)
            a.nsilAccessorKind = ast.string(accessorName(d.accessorKind))
            made = a
        default: made = ast.makeFunc(types.text(d.name), in: place)
        }
        if c.kind == .function || c.kind == .allocator || c.kind == .initializer {
            made.nsilInterfaceType = interfaceType(c, d)
            made.nsilAccess = access(sema.access(of: d))
            made.nsilLoc = sourceLoc(d.file, d.offset)
            if d.kind != .accessor { made.nsilFullName = ast.identifier(fixity(d) + sema.fullName(d)) }
            else if let s = d.storage, s.kind == .subscript { made.nsilFullName = ast.identifier(sema.fullName(s)) }
            made.nsilParameterNames = made.nsilInterfaceType.node.function?.invocationSignature.isNull ?? true ? [] : sema.contextParams(of: d.kind == .accessor ? d.storage ?? d : d).map { identifier($0.name) }
        }
        memberTable[c] = made
        return BridgedDeclRef(made, kind)
    }
    private func fixity(_ d: SwlDecl) -> String { d.modifiers.contains(.prefix) ? "prefix " : d.modifiers.contains(.postfix) ? "postfix " : "" }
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
            if params.contains(where: { written($0.flags) != .Direct_Unowned || $0.flags.contains(.noImplicitCopy) }) { i.parameters = zip(params, list).map { writtenParameter($1, $0.flags) } }
            change(i)
            return ast.functionType(parameters: list, result: result, i)
        }
        var params = s.params
        // `borrowing` isn't `__shared` here.
        let declared = d.kind == .function || d.kind == .initializer ? sema.params(of: d) : []
        if declared.count == params.count { for i in params.indices { params[i].flags = declared[i].flags } }
        let own = made(params, type(s.result)) { i in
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

    struct Entry {
        var method: SgnConstant
        var implementation: SgnConstant
        var kind: BridgedVTableEntry.Kind
    }

    private func isFinal(_ d: SwlDecl) -> Bool {
        let s = d.kind == .accessor ? d.storage ?? d : d
        return s.modifiers.contains(.final) || s.parent?.selfNominal?.modifiers.contains(.final) == true || s.modifiers.contains(.static) && !s.modifiers.contains(.class)
            || s.kind == .variable && s.modifiers.contains(.let)
    }

    /// From the top class down, or on from the one that was asked for last: a long chain is
    /// neither a deep recursion nor done again for each of its classes.
    private func entries(_ d: SwlDecl) -> [Entry] {
        var chain = [d], out: [Entry] = []
        while let up = sema.superclassDecl(of: chain[chain.count - 1]), chain.count < sema.decls.count {
            if lastEntries.of === up { out = lastEntries.entries; break }
            chain.append(up)
        }
        for c in chain.reversed() { add(entriesOf: c, to: &out) }
        lastEntries = (d, out)
        return out
    }
    private func add(entriesOf d: SwlDecl, to out: inout [Entry]) {
        for i in out.indices { out[i].kind = .Inherited }
        sema.synthesizeInitializers(of: d)
        func add(_ c: SgnConstant, _ over: SgnConstant?) {
            if let over, let i = out.firstIndex(where: { $0.method == over || $0.implementation == over }) {
                for k in out.indices where out[k].method == out[i].method || out[k].implementation == over { out[k].implementation = c; out[k].kind = .Override }
                // Callers that know the class see its own type.
                if needsNewEntry(decl(c), over: decl(over)) { out.append(Entry(method: c, implementation: c, kind: .Normal)) }
                return
            }
            // A method with generic parameters of its own can only be called directly.
            let x = decl(c), isInit = c.kind == .allocator
            if !isInit, isFinal(x) || !(x.kind == .accessor ? x.storage! : x).genericParams.isEmpty { return }
            out.append(Entry(method: c, implementation: c, kind: .Normal))
        }
        // Not what an extension's conformance made there.
        for m in d.members + d.synthesized.filter({ $0.parent?.kind != .extension }) {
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
    }

    /// Whether an override has another type than the method (NeedsNewVTableEntryRequest).
    /// Classes are pointers either way.
    private func needsNewEntry(_ d: SwlDecl, over b: SwlDecl) -> Bool {
        guard let owner = d.parent?.selfNominal, let up = b.parent?.selfNominal else { return false }
        var over = sema.selfType(of: owner), steps = 0
        while types.kind(over) == .nominal, types.payload(over) != up.id, steps < sema.decls.count {
            let cl = sema.decls[Int(types.payload(over))], (params, args) = sema.contextSubstitution(of: cl, for: over)
            over = sema.substitute(sema.superclass(of: cl), params, args)
            steps += 1
        }
        let (names, args) = sema.contextSubstitution(of: up, for: over)
        // `throws(Never)` is no error.
        func thrown(_ t: SwlType) -> SwlType { t == types.never ? .none : t }
        if thrown(sema.thrownType(of: d)) != thrown(sema.substitute(sema.thrownType(of: b), names, args)) { return true }
        // Those of other classes are pointers like these.
        if d.kind == .initializer || d.kind == .accessor { return false }
        func isReference(_ t: SwlType) -> Bool { type(sema.object(t, types) ?? t).sgnIsReference }
        func same(_ x: SwlType, _ y: SwlType) -> Bool { x == y || isReference(x) && isReference(y) }
        let mine = sema.params(of: d), theirs = sema.params(of: b)
        guard mine.count == theirs.count else { return true }
        for (x, y) in zip(mine, theirs) where !same(x.type, sema.substitute(y.type, names, args)) { return true }
        return !same(sema.resultType(of: d), sema.substitute(sema.resultType(of: b), names, args))
    }
    func vtable(_ d: SwlDecl) throws(SgnError) {
        guard let cl = nominal(d) as? ClassDecl else { return }
        var list: [BridgedVTableEntry] = []
        for e in entries(d) {
            // The method's own class may not be allowed to see it.
            let f = e.method != e.implementation && !fits(e.implementation, e.method) ? try overrideThunk(e.method, e.implementation) : function(e.implementation)
            list.append(BridgedVTableEntry.create(e.kind, false, member(e.method), f.bridged))
        }
        let end = destructor(.deallocator, d)
        list.append(BridgedVTableEntry.create(.Normal, false, member(end), function(end).bridged))
        if needsIvarDestroyer(d) {
            let i = destructor(.ivarDestroyer, d)
            list.append(BridgedVTableEntry.create(.Normal, false, member(i), function(i).bridged))
        }
        let t = module.makeVTable(cl, entries: list)
        if effectiveAccess(d) >= .public { t.attributes = [ast.string("[serialized]")] }
    }
    /// Whether the implementation can be called as the method, `self` aside.
    private func fits(_ a: SgnConstant, _ b: SgnConstant) -> Bool {
        let f = info(a).type.node.function!, abstract = info(b).type.node.function!
        // As the class above the overriding one has it: `T` may be a type that is in memory anyway.
        var g = abstract
        if let owner = decl(a).parent?.selfNominal, let up = decl(b).parent?.selfNominal, owner !== up, let t = overrideType(b, a, owner, up) { g = t.node.function! }
        guard f.parameters.count == g.parameters.count, f.results.count == g.results.count, f.errorResult == nil || f.errorResult?.convention == g.errorResult?.convention, f.errorResult != nil || g.errorResult?.convention != .Indirect else { return false }
        func isReference(_ t: BridgedASTType) -> Bool { t.sgnIsReference || t.isOptional() && t.node.children[0].sgnIsReference }
        func same(_ x: BridgedCanType, _ y: BridgedCanType) -> Bool { x.getRawType().type == y.getRawType().type || isReference(x.getRawType()) && isReference(y.getRawType()) }
        func full(_ x: BridgedCanType, _ i: NsilFunctionInfo) -> BridgedCanType { x.getRawType().substLowered(i.patternSubstitutions).canonical }
        if let x = f.errorResult, let y = g.errorResult, !same(full(x.type, f), full(y.type, g)) { return false }
        for (x, y) in zip(f.parameters.dropLast(), g.parameters.dropLast()) where x.convention != y.convention || !same(full(x.type, f), full(y.type, g)) { return false }
        guard f.yields.count == g.yields.count else { return false }
        for (x, y) in zip(f.yields, abstract.yields) where x.convention != y.convention || !same(x.type, y.type) { return false }
        for (x, y) in zip(f.results, g.results) {
            if x.convention != y.convention { return false }
            // `Self?` and so on: references either way.
            if !same(full(x.type, f), full(y.type, g)), a.kind != .allocator { return false }
        }
        return true
    }

    /// The method's type for the overriding class: its parameters are as abstract as before.
    private func overrideType(_ base: SgnConstant, _ derived: SgnConstant, _ owner: SwlDecl, _ up: SwlDecl) -> BridgedASTType? {
        guard let over = superclass(of: sema.selfType(of: owner), up) else { return nil }
        let own = info(derived).type.node.function!, abstract = info(base).type, theirs = abstract.node.function!.invocationSignature
        let args = sema.contextSubstitution(of: up, for: over).args
        let map = theirs.isNull ? BridgedSubstitutionMap() : ast.substitutionMap(theirs, args.map { type($0) })
        let t = (theirs.isNull ? abstract : abstract.nsilSubstGenericArgs(map)).node.function!.copy()
        t.invocationSignature = own.invocationSignature
        if let me = own.parameters.last, !t.parameters.isEmpty {
            t.parameters[t.parameters.count - 1] = me
            if t.coroutineKind != 0, !theirs.isNull {
                let others = abstract.node.function!.copy()
                others.parameters.removeLast()
                abstractPattern(t, others, map, me: me)
            }
        }
        if derived.kind == .allocator, let r = own.results.last, let there = t.results.last {
            // `init` for an `init?`: callers expect an optional.
            let isWrapped = there.type.getRawType().isOptional() && !r.type.getRawType().isOptional()
            t.results[t.results.count - 1] = isWrapped ? BridgedResultInfo(type(sema.optional(sema.selfType(of: owner))).canonical, r.convention, r.options) : r
        }
        return ast.silFunctionType(t)
    }
    /// The type for a call through the class's table (getConstantOverrideType): what shares
    /// the entry of an overridden initialiser or accessor is as abstract as that one.
    func tableType(_ c: SgnConstant) -> (type: BridgedASTType, base: SgnConstant) {
        if let t = tableTypes[c] { return t }
        let own = info(c).type
        var base = c, steps = 0
        while steps < sema.decls.count, let up = overriddenEntry(base) {
            base = up; steps += 1
            if let known = tableTypes[up] { base = known.base; break }
        }
        var t = own
        // What a coroutine yields is as abstract as there, whether that needs a thunk or not.
        if base != c, own.node.function!.coroutineKind != 0 || !fits(c, base), let owner = decl(c).parent?.selfNominal, let up = decl(base).parent?.selfNominal { t = overrideType(base, c, owner, up) ?? own } else { base = c }
        tableTypes[c] = (t, base)
        return (t, base)
    }
    /// The method of the class above whose entry this one uses.
    private func overriddenEntry(_ c: SgnConstant) -> SgnConstant? {
        let d = decl(c), s = d.kind == .accessor ? d.storage ?? d : d
        guard s.parent?.selfNominal?.kind == .class, let over = sema.overridden(by: s) else { return nil }
        if s.kind == .initializer {
            if over.modifiers.contains(.convenience), !over.modifiers.contains(.required), sema.overridden(by: over) == nil { return nil }
            return needsNewEntry(s, over: over) ? nil : constant(c.kind, over)
        }
        if d.kind == .accessor {
            guard let k = d.accessorKind, opaqueAccessors(over).contains(k) else { return nil }
            let b = accessor(over, k)
            return needsNewEntry(d, over: b) ? nil : constant(c.kind, b)
        }
        return needsNewEntry(s, over: over) ? nil : constant(c.kind, over)
    }

    /// The function that callers of the overridden method call (emitVTableMethod).
    private func overrideThunk(_ base: SgnConstant, _ derived: SgnConstant) throws(SgnError) -> Function {
        let b = decl(base), d = decl(derived)
        let name = names.vtableThunk(b, d)
        if let f = module.function(named: name) { return f }
        guard let owner = d.parent?.selfNominal, let up = b.parent?.selfNominal, (b.kind == .accessor ? b.storage! : b).genericParams.isEmpty else { throw SgnError("not supported yet: an override with another type: \(info(derived).name)") }
        guard let lowered = overrideType(base, derived, owner, up) else { throw SgnError("internal error: an override of nothing: \(name)") }
        let own = info(derived), t = lowered.node.function!
        guard let f = module.makeFunction(name, lowered, linkage: .Private) else { throw SgnError("internal error: not a function type: \(name)") }
        f.nsilThunkKind = .IsThunk
        let i = SgnConstantInfo(base, name, own.shape, lowered, t.invocationSignature)
        try fill(f) { () throws(SgnError) in try SgnFunction(self, f, i, SwlBody(owner: d, file: -1), owner: d).emitOverride(derived) }
        return f
    }

    // MARK: Conformances

    func witnessTable(_ c: SwlConformance) throws(SgnError) {
        guard let p = nominal(c.proto) as? ProtocolDecl else { return }
        let own = nominal(c.nominal)
        guard let made = own.nsilConformances.first(where: { $0.node.proto === p }) else { throw SgnError("internal error: a conformance that isn't declared") }
        let sig = sema.signature(of: c.context) ?? sema.signature(of: c.nominal)
        made.node.signature = signature(sig)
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
            var bases = sema.overriddenRequirements(by: w.requirement)
            if w.requirement.overriddenState == .done, let b = w.requirement.overridden { bases.append(b) }
            if w.requirement.kind.isStorage {
                // Only what the other one doesn't have, like a setter.
                let known = bases.flatMap { opaqueAccessors($0) }
                for k in opaqueAccessors(w.requirement) where !known.contains(k) { entries.append(try entry(accessor(w.requirement, k), k, w, c, made)) }
            } else if bases.isEmpty { entries.append(try entry(w.requirement, nil, w, c, made)) }
        }
        let isPublic = effectiveAccess(c.nominal) >= .public && effectiveAccess(c.proto) >= .public
        let t = module.makeWitnessTable(made, linkage: tableLinkage, entries: entries)
        if isPublic { t.attributes = [ast.string("[serialized]")] }
        t.conditionalConformances = made.node.conditionalRequirements.compactMap {
            if case .conformance(let s, let q) = $0 { return (s, ast.abstractConformance(s, q)) }
            return nil
        }
    }

    /// The table by which `any Error` conforms to Error, if a call needs it
    /// (emitSelfConformanceWitnessTable).
    func useConformances(_ map: BridgedSubstitutionMap) throws(SgnError) {
        guard !hasErrorTable, let proto = sema.known("Error") else { return }
        guard map.conformances.contains(where: { $0.isValid() && $0.node.kind == .normal && $0.node.type.isExistential() }), let p = nominal(proto) as? ProtocolDecl else { return }
        hasErrorTable = true
        let made = ast.selfConformance(p)
        made.node.moduleName = ast.identifier("Swift")
        var entries: [BridgedWitnessTableEntry] = []
        sema.ensureRules(for: proto)
        for r in proto.members where r.kind == .variable {
            let k = constant(.function, accessor(r, opaqueRead(r)))
            let d = decl(k)
            let name = names.selfConformanceWitness(d), abstract = info(k).type, error = type(types.anyError)
            let t = abstract.nsilSubstGenericArgs(ast.substitutionMap(abstract.node.function!.invocationSignature, [error])).node.function!.copy()
            t.representation = .WitnessMethod
            t.witnessConformance = made
            t.invocationSubstitutions = BridgedSubstitutionMap()
            t.invocationSignature = BridgedGenericSignature()
            let lowered = ast.silFunctionType(t)
            guard let f = module.makeFunction(name, lowered, linkage: .Shared) else { throw SgnError("internal error: not a function type: \(name)") }
            f.nsilSerialized = .IsSerialized
            f.nsilFlags.insert(.isTransparent)
            f.nsilThunkKind = .IsThunk
            try fill(f) { () throws(SgnError) in try SgnFunction(self, f, SgnConstantInfo(k, name, shape(k), lowered, BridgedGenericSignature()), SwlBody(owner: d, file: -1), owner: d).emitSelfConformance(p, k) }
            entries.append(BridgedWitnessTableEntry.createMethod(member(k), OptionalBridgedFunction(obj: f.bridged.obj)))
        }
        let table = module.makeWitnessTable(made, linkage: tableLinkage, entries: entries)
        table.attributes = [ast.string("[serialized]")]
    }

    /// A coroutine that stands for another one has its types as abstract as they are there:
    /// `@substituted <τ_0_0, τ_0_1> (@inout τ_0_0) -> @yields @inout τ_0_1 for <S, Int>`.
    /// `me`: what follows the parameters and is said in `t`'s own type parameters already.
    func abstractPattern(_ t: NsilFunctionInfo, _ abstract: NsilFunctionInfo, _ map: BridgedSubstitutionMap, me: BridgedParameterInfo? = nil) {
        var params: [BridgedASTType] = [], args: [BridgedASTType] = [], requirements: [NsilRequirement] = [], isGood = true, isOwn = false
        func opened(_ u: BridgedASTType, _ depth: Int) -> BridgedASTType {
            let n = u.node
            if !u.contains(.typeParameter) { return u }
            guard depth < 100 else { isGood = false; return u }
            switch n.kind {
            case .genericParam, .dependentMember:
                let p = ast.genericParam(depth: 0, index: params.count)
                params.append(p)
                args.append(isOwn ? u : u.subst(map))
                let sig = isOwn ? t.invocationSignature : abstract.invocationSignature
                if sig.requiresClass(u) { requirements.append(ast.classLayout(p, isNative: sig.requiresNativeClass(u))) }
                return p
            case .nominal:
                let decl = n.decl.decl as! NominalTypeDecl, made = n.children.map { opened($0, depth + 1) }
                // What the type asks of its arguments.
                let sig = decl.nsilGenericSignature(argumentCount: made.count)
                if made.contains(where: { $0.isKind(.genericParam) }) {
                    let subs = ast.substitutionMap(sig, made)
                    for r in sig.node.requirements {
                        // What needn't be copyable isn't said here.
                        if case .layout(_, let name, _) = r, ["~Copyable", "~Escapable"].contains(where: { name.str().isSame(BridgedStringRef($0)) }) { continue }
                        if let r = r.subst(subs, ast) { requirements.append(r) }
                    }
                }
                return ast.nominalType(decl, made)
            case .tuple: return ast.tupleType(n.children.map { opened($0, depth + 1) }, labels: n.labels, keepsOne: true)
            default: isGood = false; return u
            }
        }
        var parameters = abstract.parameters.map { BridgedParameterInfo(opened($0.type.getRawType(), 0).canonical, $0.convention, $0.options) }
        if let me {
            isOwn = true
            parameters.append(BridgedParameterInfo(opened(me.type.getRawType(), 0).canonical, me.convention, me.options))
            isOwn = false
        }
        let yields = abstract.yields.map { BridgedParameterInfo(opened($0.type.getRawType(), 0).canonical, $0.convention, $0.options) }
        guard isGood, !params.isEmpty else { return }
        t.parameters = parameters
        t.yields = yields
        t.patternSignature = ast.genericSignature(params, requirements)
        t.patternSubstitutions = ast.substitutionMap(t.patternSignature, args)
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

    /// Whether a requirement's type has an associated type in it: only then its thunk is for the class itself.
    private func namesAssociatedType(_ r: SwlDecl) -> Bool {
        let d = r.storage ?? r
        let list = sema.params(of: d).map(\.type) + (d.kind.isStorage ? [sema.valueType(of: d)] : [sema.resultType(of: d), sema.thrownType(of: d)])
        return list.contains { !$0.isNone && types.contains($0) { self.types.kind($0) == .member } }
    }

    /// The function that a protocol's callers call: arguments as the requirement has
    /// them, the type's own function inside (emitProtocolWitness).
    private func witnessThunk(_ k: SgnConstant, _ r: SwlDecl, _ target: SgnConstant, _ w: SwlWitness, _ c: SwlConformance, _ made: BridgedConformance) throws(SgnError) -> Function {
        let name = names.witness(r, c)
        if let f = module.function(named: name) { return f }
        // The requirement's type for this conformance; its own parameters come after the type's.
        let own = sema.genericParams(of: w.requirement)
        var levels = sema.genericLevels(of: c.nominal), self_ = sema.selfType(of: c.nominal), arguments = w.substitutions
        var theirs = own.isEmpty ? sema.signature(of: c.context) ?? sema.signature(of: c.nominal) : sema.environment(w.requirement, c).signature
        var sig = own.isEmpty ? made.node.signature : signature(theirs)
        if arguments.isEmpty { arguments = contextArguments(of: decl(target), for: self_) }
        if c.nominal.kind == .class, !c.nominal.modifiers.contains(.final), decl(target).parent?.selfNominal?.kind == .protocol, !namesAssociatedType(r) {
            // A protocol extension's member sees the subclass: `Self` is a parameter, before the class's own.
            let first = types.param(0, 0), object = self_
            func shifted(_ t: SwlType) -> SwlType {
                sema.substitute(t) { p in
                    guard self.types.kind(p) == .param else { return nil }
                    let payload = self.types.payload(p)
                    return self.types.make(.param, payload + 1 << 16, [])
                }
            }
            var requirements = [SwlRequirement.superclass(first, shifted(object))]
            for x in [names.copyable, names.escapable] { if let x { requirements.append(.conforms(first, x)) } }
            for r in theirs?.requirements ?? [] { requirements.append(r.with(shifted(r.subject), r.type.isNone ? r.type : shifted(r.type))) }
            arguments = arguments.map { $0 == object ? first : shifted($0) }
            theirs = sema.signature([first] + (theirs?.params ?? []).map(shifted), requirements)
            sig = signature(theirs)
            self_ = first
            levels += 1
        }
        let abstract = info(k).type, me = type(self_)
        let map = ast.substitutionMap(abstract.node.function!.invocationSignature, [me] + own.indices.map { type(types.param(levels, $0, own[$0].modifiers)) })
        let t = abstract.nsilSubstGenericArgs(map).node.function!.copy()
        t.representation = .WitnessMethod
        t.witnessConformance = made
        if t.coroutineKind != 0 { abstractPattern(t, abstract.node.function!, map) }
        t.invocationSubstitutions = BridgedSubstitutionMap()
        t.invocationSignature = sig.isNull || sig.areAllParamsConcrete() ? BridgedGenericSignature() : sig
        let lowered = ast.silFunctionType(t)
        let isPublic = effectiveAccess(c.nominal) >= .public && effectiveAccess(c.proto) >= .public
        // Others can't inline a call of what they can't see (fixmeWitnessHasLinkageThatNeedsToBePublic).
        let seen = linkage(target, isDefinition: true)
        let isOwnBody = isPublic && seen != .Public && seen != .PublicNonABI && !(seen == .Shared && isSerialized(target))
        guard let f = module.makeFunction(name, lowered, linkage: isOwnBody ? .Public : .Shared) else { throw SgnError("internal error: not a function type: \(name)") }
        if isPublic, !isOwnBody { f.nsilSerialized = .IsSerialized }
        f.nsilFlags.insert(.isTransparent)
        f.nsilThunkKind = .IsThunk
        inlining([decl(target), decl(target).storage ?? decl(target)], f)
        var shape = self.shape(k)
        shape.signature = theirs
        let i = SgnConstantInfo(k, name, shape, lowered, sig)
        let args = arguments
        func body() throws(SgnError) {
            try fill(f) { () throws(SgnError) in try SgnFunction(self, f, i, SwlBody(owner: decl(target), file: -1), owner: c.context).emitWitness(target, args) }
        }
        if isOnDemand {
            later[name] = SgnLater(module: mainModule) { [unowned(unsafe) self] in attempt(name, at: c.context, body) }
        } else { try body() }
        return f
    }
}

extension SgnFunction {
    /// The requirement of what is inside of an `any Error`.
    func emitSelfConformance(_ proto: ProtocolDecl, _ k: SgnConstant) throws(SgnError) {
        try makeEntry()
        let box = managed(try load(try nextParameter(), take: false))
        let b = try beginBorrow(box.value!)
        push(.endBorrow(b))
        e.openedCount += 1
        let me = ast.genericParam(depth: 0, index: 0, name: ast.identifier("Self"))
        let inside = ast.archetype(.opened, me, ast.genericSignature([me], [.conformance(me, proto)]), id: e.openedCount)
        var o = NsilInstSpec(.openExistentialBoxInst)
        o.operands = [b]; o.types = [BridgedType(inside).getAddressType()]
        o.environment = BridgedGenericEnvironment(signature: inside.node.signature, id: e.openedCount)
        let a = try value(o)
        let t = e.info(k).type
        var s = NsilInstSpec(.witnessMethodInst)
        s.member = e.member(k); s.formalTypes = [inside]; s.types = [BridgedType(t)]
        s.conformances = [ast.lookupConformance(inside, proto)]
        let f = try value(s)
        var c = NsilInstSpec(.applyInst)
        c.operands = [f, a]
        c.substitutions = ast.substitutionMap(t.node.function!.invocationSignature, [inside])
        c.types = [nsilResultType(t.nsilSubstGenericArgs(c.substitutions), module.hasLoweredAddresses)]
        let r = try value(c)
        try emitCleanups(to: 0)
        cleanups = []
        try emitReturn(value: r)
    }

    /// emitNativeToForeignThunk and emitForeignToNativeThunk, for types that C and Swift pass alike.
    func emitConventionThunk() throws(SgnError) {
        try makeEntry()
        var k = info.constant
        k.isForeign = k.isNative
        k.isNative = false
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
        let d = e.decl(k)
        var given = try givenArguments()
        try prepareEpilog(hasResult: false)
        let isDynamic = d.parent?.kind == .class && !isFinal(d) && !e.isOnlyForProtocol(d) && !(k.kind == .allocator && !d.modifiers.contains(.required))
        let c = callee(isDynamic ? .classMethod(k) : .constant(k), k, arguments)
        // A function that isn't a member doesn't get the type.
        if !d.isInTypeContext { given.removeLast() }
        try emitThrough(c, given)
    }
}
