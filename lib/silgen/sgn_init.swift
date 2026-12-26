// The functions that aren't written as one: initialisers, deinitialisers, accessors of
// stored properties, initial values, globals. SELF_HOST_ROADMAP.md SH9.
//
// After Swift's lib/SILGen/SILGenConstructor.cpp, SILGenDestructor.cpp and
// SILGenGlobalVariable.cpp (Apache License 2.0 with Runtime Library Exception; swift.org).

extension SgnFunction {
    // MARK: Functions, methods, accessors, closures

    /// The parameters as the body names them; one without a name gets a declaration here.
    private func bindParameters(_ list: [SwlParam], _ names: [SwlName]) throws(SgnError) {
        var next = body.params.makeIterator(), nameless = 0
        for (i, p) in list.enumerated() {
            var name = i < names.count ? names[i] : .empty
            if name.isEmpty, owner.kind == .initializer, owner.modifiers.contains(.implicit), owner.overridden != nil {
                nameless += 1
                name = types.name("__argument\(nameless)")
            }
            if !name.isEmpty, let d = next.next() { try bind(d, p); boundParameters.append(d); continue }
            let d = sema.makeDecl(.variable, name, in: owner)
            d.type = p.type; d.typeState = .done
            d.modifiers.insert(.let)
            try bind(d, p)
            boundParameters.append(d)
        }
    }

    /// emitFunction and emitClosure
    func emitBody() throws(SgnError) {
        let s = info.shape, c = info.constant
        try makeEntry()
        try emitResultParameters()
        if c.kind == .closure {
            let own = e.closures[Int(c.decl)]
            // Its type may be more general than its parameters'.
            for (i, (d, p)) in zip(own.params, s.params).enumerated() {
                // `borrowing` in the type of the function alone doesn't make the parameter one.
                var p = p
                if i >= own.paramFlags.count || !own.paramFlags[i].contains(.noImplicitCopy) { p.flags.remove(.noImplicitCopy) }
                try bind(d, p)
            }
        } else {
            let d = e.decl(c)
            var names: [SwlName] = sema.params(of: d).map { $0.name }
            if d.kind == .accessor {
                names = d.storage?.kind == .subscript ? sema.params(of: d.storage!).map { $0.name } : []
                switch d.accessorKind {
                case .set, .willSet, .didSet: names.insert(body.params.last(where: { $0.modifiers.contains(.implicit) })?.name ?? types.name("newValue"), at: 0)
                default: break
                }
                // The body lists the new value after the indices.
                if names.count > 1, let v = body.params.last, v.modifiers.contains(.implicit) {
                    try bind(v, s.params[0])
                    for (x, p) in zip(body.params, s.params.dropFirst()) { try bind(x, p) }
                    names = []
                }
            }
            if !names.isEmpty || !s.params.isEmpty && variables.isEmpty { try bindParameters(s.params, names) }
        }
        if let me = s.me {
            if let d = body.selfDecl { selfDecl = d; try bind(d, selfFlags(d, me)) } else { _ = try nextParameter() }
        }
        try describeError()
        try bindCaptures(s.captures)
        try prepareEpilog()
        if s.params.contains(where: { isUninhabited($0.type, 0) }) {
            // Nobody can call it.
            try unreachable()
            return try emitEpilog()
        }
        if c.kind == .closure, body.children(root).count < 2, !isStatement(body.child(root, 0)) || body[root].kind == .autoclosure || isIgnoredReturn(body.child(root, 0)) {
            try result(of: root)
        } else if body[root].kind == .closure {
            let depth = cleanups.count, access = accesses.count
            for x in body.children(root) { try emitStatement(x) }
            try endAccesses(to: access)
            try popCleanups(to: depth)
        } else if body[root].kind == .deferStmt { try emitStatement(body.child(root, 0)) } else if ownStorage >= 0 { try emitImplicitAccessor() } else { try emitStatement(root) }
        try emitEpilog()
    }
    /// isStructurallyUninhabited: an enum without cases, or a tuple with one.
    private func isUninhabited(_ t: SwlType, _ depth: Int) -> Bool {
        guard depth < 50, !t.isNone else { return false }
        if isTuple(t) { return types.tupleElements(t).contains { isUninhabited($0.type, depth + 1) } }
        guard types.kind(t) == .nominal else { return false }
        let d = sema.decls[Int(types.payload(t))]
        return d.kind == .enum && sema.enumElements(of: d).isEmpty
    }
    private func isStatement(_ id: Int32) -> Bool { id >= 0 && body[id].kind.isStatement }
    /// The closure's node, or the body's.
    private var root: Int32 { info.constant.kind == .closure ? e.closures[Int(info.constant.decl)].node : body.root }
    /// `{ a?.f() }` where nothing is wanted: some of the checker's trees return it.
    private func isIgnoredReturn(_ id: Int32) -> Bool {
        body[id].kind == .returnStmt && body[id].first >= 0 && info.shape.result == .void && type(body[id].first) != .void && !isNever(type(body[id].first))
    }
    /// `{ 1 }` or an autoclosure.
    private func result(of id: Int32) throws(SgnError) {
        let children = body.children(id)
        guard let first = children.first else { return }
        let only = isIgnoredReturn(first) ? body.child(first, 0) : first
        if info.type.node.function!.results.isEmpty { try scope { () throws(SgnError) in try self.ignored(only) } } else if isNever(type(only)) { try ignored(only) } else if info.shape.result == .void, type(only) != .void { try scope { () throws(SgnError) in try self.ignored(only) } } else { try emitReturn(expression: only) }
    }
    private func selfFlags(_ d: SwlDecl, _ me: SwlParam) -> SwlParam { var p = me; if !p.flags.contains(.inout) { p.type = d.type }; return p }

    // MARK: Initialisers

    /// Whether the body calls `self.init`, and whether it calls `super.init`.
    private func delegation() -> (own: Bool, up: Bool) {
        var own = false, up = false
        for n in body.nodes where n.kind == .dotSyntaxCall && n.first >= 0 && body[stripped(n.first)].kind == .otherConstructorRef {
            let base = stripped(body[n.first].next)
            if isSuper(base) { up = true } else { own = true }
        }
        return (own, up)
    }
    func isSuper(_ base: Int32) -> Bool {
        var at = stripped(base)
        while body[at].kind == .derivedToBase || body[at].kind == .load || body[at].kind == .inoutRef { at = stripped(body[at].first) }
        return body[at].kind == .superRef
    }

    /// Where `return nil` goes, and where both ways out meet.
    private func prepareFailure(_ d: SwlDecl) throws(SgnError) -> BasicBlock? {
        guard d.modifiers.contains(.failable) else { return nil }
        let failure = makeBlock(postmatter: true), exit = makeBlock(postmatter: true)
        let depth = cleanups.count
        try at(failure, postmatter: true) { () throws(SgnError) in
            try self.emitCleanups(to: 0, isUnwind: true)
            if let a = self.returnAddresses.first {
                try self.injectEnum(a, self.noneIndex)
                try self.branch(exit)
                self.block = exit
                try self.emitReturn([])
            } else {
                let t = self.directResultTypes()[0], v = self.argument(exit, t)
                try self.branch(exit, [try self.none(t)])
                self.block = exit
                try self.emitReturn([v])
            }
        }
        failDest = SgnJumpDest(block: failure, depth: depth)
        return exit
    }
    private func leave(_ value: Value?, _ exit: BasicBlock?) throws(SgnError) {
        try emitCleanups(to: 0)
        if let exit { try branch(exit, value.map { [$0] } ?? []) } else { try emitReturn(value.map { [$0] } ?? []) }
        try emitOtherWaysOut()
    }

    /// emitValueConstructor
    func emitValueInitializer(_ d: SwlDecl) throws(SgnError) {
        guard let nominal = d.parent?.selfNominal else { throw error("internal error: an initialiser of nothing") }
        if d.modifiers.contains(.implicit), d.derivedFor == nil, !info.shape.params.isEmpty { return try emitMemberwise(d, nominal) }
        try makeEntry()
        try emitResultParameters()
        let me: SwlDecl
        if let s = body.selfDecl { me = s } else {
            me = sema.makeDecl(.variable, types.name("self"), in: d)
            me.type = sema.signature(of: d)?.reduce(sema.selfType(of: nominal)) ?? sema.selfType(of: nominal)
            me.typeState = .done
        }
        selfDecl = me
        // Another module's struct is only made by its own initialisers (getDelegatingOrChainedInitKind).
        let isDelegating = delegation().own || nominal.kind == .enum || nominal.kind == .protocol || d.module !== nominal.module
        moveToInit()
        let box = try SgnBoxInit(self, me, isDelegating ? .delegatingSelf : .rootSelf)
        try box.finish(self)
        try bindParameters(info.shape.params, sema.params(of: d).map { $0.name })
        allocatorMetatype = try nextParameter()
        try describeError()
        try prepareEpilog(hasResult: false)
        let exit = try prepareFailure(d)
        if !isDelegating {
            let t = box.to.bridged.getType()
            if t.isMoveOnly(), nominal.kind == .struct, sema.storedProperties(of: nominal).isEmpty {
                try store(try single(builder().createStruct(t.getObjectType(), BridgedValueArray(base: nil, count: 0))), box.to)
            } else { try emitMemberInitializers(nominal) { () throws(SgnError) in SgnValue(box.to, isLValue: true) } }
        }
        if body.root >= 0 { try emitStatement(body.root) }
        guard try finishEpilog() != nil else { return try emitOtherWaysOut() }
        moveToInitEnd()
        var from = box.to
        if from.bridged.getType().isMoveOnly() { from = try markUnresolved(from, 3) }
        guard let result = returnAddresses.first else {
            var v = try load(from)
            if exit != nil { v = try enumValue(directResultTypes()[0], someIndex, v) }
            return try leave(v, exit)
        }
        let to = exit == nil ? result : try enumPayload(.initEnumDataAddrInst, result, someIndex)
        try copyAddr(from, to, take: false, initialize: true)
        if exit != nil { try injectEnum(result, someIndex) }
        try leave(nil, exit)
    }

    /// emitImplicitValueConstructor
    private func emitMemberwise(_ d: SwlDecl, _ nominal: SwlDecl) throws(SgnError) {
        try makeEntry()
        try emitResultParameters()
        let params = sema.params(of: d)
        var given: [SgnRValue] = []
        for p in params { given.append(try parameterValue(e.full(p.type, p.flags), isInOut: false)) }
        allocatorMetatype = try nextParameter()
        let to = returnAddresses.first, st = to?.bridged.getType().getObjectType() ?? directResultTypes()[0]
        var values: [Value] = []
        for (i, f) in sema.storedProperties(of: nominal).enumerated() {
            let ft = st.getFieldType(i, fb, false)
            try scope { () throws(SgnError) in
                let k = params.firstIndex { $0.name == f.decl.name }
                if let to {
                    let a = try self.structElementAddr(to, i)
                    if let k, ft.ast.node.kind.isReference { try self.storeReference(try self.plusOne(try self.single(given[k])), a, isInit: true) }
                    else if let k { try self.into(given[k], SgnAddressInit(a)) } else { try self.initialValue(of: f.decl, SgnAddressInit(a), isCalled: false) }
                    return
                }
                var v: SgnValue
                if let k { v = try self.single(given[k]) } else {
                    let r = try self.initialValue(of: f.decl, nil, isCalled: false)
                    v = r
                }
                v = try self.plusOne(v)
                if ft.ast.node.kind.isReference { v = self.managed(try self.reference(v, ft)) }
                values.append(try self.forward(try self.converted(v, ft)))
            }
        }
        if to != nil { return try emitReturn([]) }
        var s = NsilInstSpec(.structInst)
        s.operands = values; s.types = [st]
        try emitReturn([try value(s)])
    }
    /// As it is stored: `weak`, `unowned`.
    private func reference(_ v: SgnValue, _ t: BridgedType) throws(SgnError) -> Value {
        let strong = v.value!
        if t.ast.node.kind == .weakStorage { throw unsupported("a weak property in a value without an address") }
        let u = try copy(try simple(t.ast.node.kind == .unownedStorage ? .refToUnownedInst : .refToUnmanagedInst, [strong], t))
        try destroy(try forward(v))
        return u
    }

    /// The initial value of a stored property. `isCalled`: by the function made for it.
    @discardableResult
    /// The type's own parameters, without those of the initialiser that `d` is made in.
    private func argumentsOfType(_ d: SwlDecl) -> [SwlType] { Array(e.identity(owner).prefix(sema.contextParams(of: d).count)) }
    private func initialValue(of d: SwlDecl, _ to: SgnInit?, isCalled: Bool) throws(SgnError) -> SgnValue {
        var t = sgnObject(sema.valueType(of: d), types)
        if d.modifiers.contains(.lazy) { t = sema.optional(t) }
        if isCalled {
            let k = e.constant(.initialValue, d)
            let v = try call(callee(.constant(k), k, argumentsOfType(d)), nil, [], mapped(t), SgnWant(to), functionFirst: true)
            if let to { try into(v, to); return .inContext }
            return try single(v)
        }
        guard !d.modifiers.contains(.lazy), let own = sema.checkInitializer(of: d) else {
            // `var a: Int?`
            let v = managed(try none(lowered(t)))
            if let to { try into(SgnRValue(t, v), to); return .inContext }
            return v
        }
        if own.hasErrors || own.root < 0 { throw error("the initial value of '\(types.text(d.name))' has errors") }
        let saved = (body, bodyNames)
        body = own
        bodyNames = names(own, .initialValue(d))
        defer { (body, bodyNames) = saved }
        let value = own.child(own.root, 1)
        if let to { try emit(value, into: to); return .inContext }
        return try single(try emit(value, .none))
    }
    private func names(_ b: SwlBody, _ c: SgnContext) -> SgnBodyNames { e.names.number(b, c) }

    /// emitMemberInitializers
    private func emitMemberInitializers(_ nominal: SwlDecl, _ me: () throws(SgnError) -> SgnValue) throws(SgnError) {
        var done: Set<Int32> = []
        let start = location
        defer { location = start }
        for d in nominal.members where d.kind == .variable && !d.isStatic && (sema.isStored(d) || d.modifiers.contains(.lazy)) {
            let isLazy = d.modifiers.contains(.lazy)
            if !isLazy, !sema.hasInitialValue(d) || !done.insert(d.id).inserted { continue }
            let all = sema.siblings(of: d)
            if all.count > 1 || !d.patternPath.isEmpty {
                guard let whole = e.patternType(of: d), !isLazy else { throw unsupported("properties that share a pattern") }
                for x in all { done.insert(x.id) }
                func place(_ t: SwlType, _ path: [Int]) throws(SgnError) -> SgnInit {
                    if let x = all.first(where: { $0.patternPath == path }) {
                        let v = try me()
                        let a = nominal.kind == .class ? try refElementAddr(v.value!, x) : try structElementAddr(v.value!, e.fieldIndex(x)!)
                        if a.bridged.getType().ast.node.kind.isReference { throw unsupported("`weak` or `unowned` in a pattern of properties") }
                        return SgnAddressInit(a)
                    }
                    guard types.kind(t) == .tuple, path.count < 100, all.contains(where: { $0.patternPath.starts(with: path) }) else { return SgnIgnored() }
                    var parts: [SgnInit] = []
                    for (i, p) in types.tupleElements(t).enumerated() { parts.append(try place(p.type, path + [i])) }
                    return SgnTupleInit(parts)
                }
                try scope { () throws(SgnError) in
                    let to = try place(whole, []), k = self.e.constant(.initialValue, all[0])
                    try self.into(try self.call(self.callee(.constant(k), k, self.argumentsOfType(all[0])), nil, [], self.mapped(whole), SgnWant(to), functionFirst: true), to)
                }
                continue
            }
            try scope { () throws(SgnError) in
                self.move(toProperty: d, isValue: false)
                let v = try me()
                let a = nominal.kind == .class ? try self.refElementAddr(v.value!, d) : try self.structElementAddr(v.value!, self.e.fieldIndex(d)!)
                let to = SgnAddressInit(a), t = a.bridged.getType()
                self.move(toProperty: d, isValue: true)
                if t.ast.node.kind.isReference {
                    let r = try self.initialValue(of: d, nil, isCalled: true)
                    return try self.storeReference(try self.plusOne(r), a, isInit: true)
                }
                try self.initialValue(of: d, to, isCalled: true)
            }
        }
    }

    /// emitClassConstructorAllocator, of one that isn't `convenience`.
    func emitAllocator(_ d: SwlDecl) throws(SgnError) {
        try makeEntry()
        if let r = info.type.node.function!.errorResult, r.convention == .Indirect { indirectError = try nextParameter() }
        var args: [Value] = []
        while parameterNext < parameterTypes.count - 1 { args.append(try nextParameter()) }
        allocatorMetatype = try nextParameter()
        let t = lowered(sgnObject(selfType(d), types))
        var s = NsilInstSpec(.allocRefInst)
        s.types = [t]
        args.append(try value(s))
        let k = e.constant(.initializer, d)
        let c = callee(.constant(k), k, e.identity(d)), f = try functionRef(e.function(k))
        if info.type.node.function!.errorResult != nil { try prepareEpilog() }
        let made = try applied(f, c, (indirectError.map { [$0] } ?? []) + args)
        if let d = returnDest { erase(d.block); returnDest = nil }
        try emitReturn(made)
        try emitOtherWaysOut()
    }
    private func selfType(_ d: SwlDecl) -> SwlType {
        let t = sema.selfType(of: d.parent!.selfNominal!)
        return sema.signature(of: d)?.reduce(t) ?? t
    }
    /// A call whose arguments are ready; a thrown error goes on to the caller.
    func applied(_ f: Value, _ c: SgnCallee, _ args: [Value]) throws(SgnError) -> [Value] {
        let t = c.type.nsilSubstGenericArgs(c.substitutions), i = t.node.function!
        var s = NsilInstSpec(.applyInst)
        s.operands = [f] + args; s.substitutions = c.substitutions
        let r = nsilResultType(t, module.hasLoweredAddresses)
        guard let er = i.errorResult else {
            s.types = [r]
            return [try value(s)]
        }
        s.kind = .tryApplyInst
        let normal = makeBlock(), failure = makeBlock(postmatter: true)
        s.successors = [normal, failure]
        try add(s)
        block = normal
        let v = argument(normal, r)
        try at(failure, postmatter: true) { () throws(SgnError) in
            let x = er.convention == .Indirect ? nil : self.argument(failure, BridgedType(er.type.getRawType().substLowered(i.patternSubstitutions)))
            try self.branchThroughCleanups(self.throwDest!, x.map { [$0] } ?? [], isUnwind: true)
        }
        return [v]
    }

    /// emitClassConstructorInitializer, and `convenience` ones, which make a new object.
    func emitClassInitializer(_ d: SwlDecl) throws(SgnError) {
        guard let nominal = d.parent?.selfNominal else { throw error("internal error: an initialiser of nothing") }
        let up = sema.superclass(of: nominal), hasSuper = !up.isNone
        let isConvenience = info.constant.kind == .allocator
        let calls = delegation(), needsBox = isConvenience || hasSuper && !d.isStub
        try makeEntry()
        try emitResultParameters()
        let me: SwlDecl
        if let s = body.selfDecl { me = s } else {
            me = sema.makeDecl(.variable, types.name("self"), in: d)
            me.modifiers.insert(.let)
            me.type = selfType(d); me.typeState = .done
        }
        selfDecl = me
        var box: SgnBoxInit?
        moveToInit()
        if needsBox {
            box = try SgnBoxInit(self, me, isConvenience ? .delegatingSelf : .derivedSelf)
            try box!.finish(self)
        }
        try bindParameters(info.shape.params, sema.params(of: d).map { $0.name })
        var object: SgnValue?
        if isConvenience {
            allocatorMetatype = try nextParameter()
            try describeError()
        } else {
            try describeError()
            let a = try nextParameter()
            if !needsBox {
                argumentCount += 1
                object = SgnValue(a, push(.destroy(a)))
                try debugValue(a, "self", isLet: true, argument: argumentCount)
                push(.endFormalScope(a))
            }
            if let box { try store(a, box.to) } else if d.isStub {} else {
                let m = try markUninitialized(try forward(object!), .rootSelf)
                object = SgnValue(m, push(.destroy(m)))
                variables[me.id] = SgnVarLoc(value: m, box: nil, enforcement: -1)
            }
        }
        if d.isStub {
            try emitStub(nominal, d)
            try leave(try copy(object!.value!), nil)
            return
        }
        try prepareEpilog(hasResult: false)
        let exit = try prepareFailure(d)
        if !isConvenience {
            try emitMemberInitializers(nominal) { () throws(SgnError) in
                if let box {
                    let b = try self.loadBorrow(box.to)
                    self.push(.endBorrow(b))
                    return SgnValue(b)
                }
                return try self.scopeBorrowed(object!)
            }
        }
        if body.root >= 0 { try emitStatement(body.root) }
        let isImplied = hasSuper && !isConvenience && !calls.up
        if isImplied, body.root < 0 { try emitImplicitSuperInit(d, nominal, up, box!.to) }
        if isImplied, body.root >= 0 {
            // It goes into the block where all returns meet, whether they do or not.
            guard let end = returnDest else { throw error("internal error: no epilogue") }
            returnDest = nil
            if block != nil { try branchThroughCleanups(end) }
            block = end.block
            try emitImplicitSuperInit(d, nominal, up, box!.to)
        } else {
            guard try finishEpilog() != nil else { return try emitOtherWaysOut() }
        }
        var v: Value
        moveToInitEnd()
        if let box { v = try load(box.to) } else { v = try copy(object!.value!) }
        if exit != nil { v = try enumValue(directResultTypes()[0], someIndex, v) }
        try leave(v, exit)
    }
    /// emitUnimplementedInitializer: the program stops with its name and place.
    private func emitStub(_ nominal: SwlDecl, _ d: SwlDecl) throws(SgnError) {
        guard let text = sema.known("StaticString"), let int = sema.known("UInt"), let file = e.file(nominal.file) else { throw unsupported("an initialiser that a subclass doesn't have") }
        let at = file.location(nominal.syntax?.as(ClassDeclSyntax.self).map { file.offset(of: $0.name.positionAfterSkippingLeadingTrivia) } ?? Int(nominal.offset)), st = types.nominal(text), it = types.nominal(int)
        var values: [SgnValue] = []
        for s in [(nominal.module.map { types.text($0.name) + "." } ?? "") + sema.fullName(nominal), sema.fullName(d), fileID(file)] { values.append(try literal(.stringLiteral, st, s)) }
        for i in [at.line, at.column] { values.append(try literal(.integerLiteral, it, String(i))) }
        let r = try callLibrary("_unimplementedInitializer", [], values, [st, st, st, it, it], types.never)
        for v in r.values { try ends(.ignoredUseInst, [v.value!]) }
    }
    /// What an initialiser that doesn't mention `super.init` ends with; an inherited one
    /// hands its parameters on.
    private func emitImplicitSuperInit(_ d: SwlDecl, _ nominal: SwlDecl, _ up: SwlType, _ a: Value) throws(SgnError) {
        let base = sema.decls[Int(types.payload(up))]
        sema.synthesizeInitializers(of: base)
        let isInherited = d.modifiers.contains(.implicit) && d.overridden != nil
        guard let to = isInherited ? d.overridden : sema.members(named: sema.names.`init`, of: base).first(where: { sema.params(of: $0).allSatisfy { $0.hasDefault } && !$0.modifiers.contains(.convenience) }) else {
            // Only right in one that never ends, as those of the standard library's storage;
            // definite initialization finds the others.
            return
        }
        let k = e.constant(.initializer, to), place = location
        defer { location = place }
        // Nobody wrote it: definite initialisation has a message of its own for that.
        if e.hasLocations, let s = e.file(body.file) { location = module.fileLocation(s.path, line: 0, column: 0, scope: scopeOfFunction) }
        try scope { () throws(SgnError) in
            var args: [SgnArg] = []
            let v = try self.simple(.upcastInst, [try self.load(a, take: true)], self.lowered(up))
            if isInherited {
                for (x, p) in zip(self.boundParameters, self.info.shape.params) {
                    // One without a name isn't known by it.
                    guard let at = self.variables[x.id] else { throw self.unsupported("an inherited initialiser with a parameter that has no name") }
                    let t = self.mapped(p.type)
                    if self.isTuple(t) {
                        // Its elements may go to different places, so it's read like one that somebody wrote.
                        let n = self.body.add(.declRef, SwlRange(0, 0), [], .implicit)
                        self.body.nodes[Int(n)].decl = x.id; self.body.nodes[Int(n)].type = p.type
                        args.append(.node(n))
                    } else { args.append(.value(SgnRValue(t, SgnValue(at.value)))) }
                }
            } else {
                let subs = self.e.contextArguments(of: to, for: up), names = sema.contextParams(of: to)
                let at = self.body.root >= 0 ? Int(self.body[self.body.root].start) : 0
                for (i, p) in sema.params(of: to).enumerated() {
                    let n = self.body.add(.defaultArgument, SwlRange(at, at), [], .implicit)
                    self.body.nodes[Int(n)].decl = to.id; self.body.nodes[Int(n)].value = Int32(i)
                    self.body.nodes[Int(n)].type = sema.substitute(p.type, names, subs)
                    if !subs.isEmpty { self.body.nodes[Int(n)].subs = sema.types.make(.pack, 0, subs.map { $0.id }) }
                    args.append(.node(n))
                }
            }
            let t = self.object(sema.resultType(of: to)) != nil ? sema.optional(up) : up
            var r = try self.single(try self.call(self.callee(.constant(k), k, self.e.contextArguments(of: to, for: up)), .value(SgnRValue(up, SgnValue(v, self.push(.destroy(v))))), args, self.mapped(t), .none))
            if t != up { r = try self.orFail(r) }
            try self.store(try self.simple(.uncheckedRefCastInst, [try self.forward(r)], a.bridged.getType().getObjectType()), a)
        }
    }

    /// `super.init(…)`, and `self.init(…)` in a class.
    func delegate(_ d: SwlDecl, _ subs: [SwlType], _ base: Int32, _ args: [SgnArg], _ t: SwlType, _ want: SgnWant, isNoThrow: Bool) throws(SgnError) -> SgnRValue {
        if !isSuper(base) {
            guard let m = allocatorMetatype else { throw error("internal error: `self.init` without a type", base) }
            let k = e.constant(.allocator, d)
            let me = SgnRValue(types.metatype(type(base)), SgnValue(m))
            return try call(callee(d.parent?.kind == .class ? .classMethod(k) : .constant(k), k, subs), .value(me), args, t, want, isNoThrow: isNoThrow)
        }
        guard let me = selfDecl, let at = variables[me.id], at.value.bridged.getType().isAddress() else { throw error("internal error: `super.init` without `self`", base) }
        let k = e.constant(.initializer, d), a = at.value, up = type(base)
        initSelfState = 3
        let own = try load(a, take: true)
        let v = try simple(.upcastInst, [own], lowered(up))
        // If an argument throws, `self` goes back.
        let back = push(.custom { (s, _) throws(SgnError) in
            try s.store(try s.simple(.uncheckedRefCastInst, [v], a.bridged.getType().getObjectType()), a)
        })
        delegatedSelf = SgnValue(v)
        return try call(callee(.constant(k), k, subs), .value(SgnRValue(up, SgnValue(v, back))), args, t, want, isNoThrow: isNoThrow)
    }

    // MARK: Deinitialisers

    /// `self` for a function made here.
    private func bindSelf(_ name: String = "self") throws(SgnError) -> Value {
        argumentCount += 1
        let a = try nextParameter()
        try debugValue(a, name, isLet: true, argument: argumentCount)
        return a
    }
    private func fields(_ nominal: SwlDecl) -> [SwlDecl] { sema.storedProperties(of: nominal).map { $0.decl } }
    private func destroyMembers(_ nominal: SwlDecl, _ v: Value) throws(SgnError) {
        // `var next: Node?` of a Node: a long list must not need a long stack.
        let own = sema.selfType(of: nominal), links = fields(nominal).filter { sema.object(sema.valueType(of: $0), types) == own && sema.referenceType(of: $0) == sema.valueType(of: $0) }
        let link = links.count == 1 ? links[0] : nil
        for d in fields(nominal) where d !== link {
            let t = v.bridged.getType().getFieldType(e.fieldIndex(d)! + inheritedFields(d), fb, false)
            if isTrivial(t) { continue }
            let a = try beginAccess(try refElementAddr(v, d), 3, 1)
            _ = try builder().createDestroyAddr(a.bridged)
            try ends(.endAccessInst, [a])
        }
        if let link { try destroyChain(link, v) }
    }
    /// emitRecursiveChainDestruction
    private func destroyChain(_ link: SwlDecl, _ v: Value) throws(SgnError) {
        let t = v.bridged.getType().getFieldType(e.fieldIndex(link)! + inheritedFields(link), fb, false).getObjectType()
        func begin(_ a: Value, _ kind: Int) throws(SgnError) -> Value { try simple(.beginAccessInst, [a], a.bridged.getType(), UInt32(kind) << 8 | 1 << 10 | 1 << UInt32(NsilBit.noNestedConflict)) }
        let clean = makeBlock(), none = makeBlock(), shared = makeBlock(), unique = makeBlock(), some = makeBlock(), loop = makeBlock()
        let empty = try self.none(t), place = try refElementAddr(v, link), at = try allocStack(t)
        var a = try begin(place, 2)
        var x = try load(a, take: true)
        _ = try builder().createStore(empty.bridged, a.bridged, 1)
        try ends(.endAccessInst, [a])
        try store(x, at)
        try branch(loop)
        block = loop
        let copy = try load(at)
        try switchEnum(copy, [(someIndex, some), (noneIndex, none)])
        block = some
        try destroy(forwardingArgument(some, t.getEnumCasePayload(someIndex, fb), .owned))
        try condBranch(try simple(.isUniqueInst, [at], BridgedType(ast.builtinInteger(width: 1))), unique, shared)
        block = none
        try branch(clean)
        block = unique
        let lent = try loadBorrow(at), object = try enumPayload(.uncheckedEnumDataInst, lent, someIndex)
        a = try begin(try refElementAddr(object, link), 1)
        x = try load(a)
        try ends(.endAccessInst, [a])
        try ends(.endBorrowInst, [lent])
        _ = try builder().createStore(x.bridged, at.bridged, 2)
        try branch(loop)
        block = shared
        try branch(clean)
        block = clean
        try destroy(at)
        try ends(.deallocStackInst, [at])
    }

    /// emitDestroyingDestructor
    func emitDestroyer(_ nominal: SwlDecl) throws(SgnError) {
        try makeEntry()
        let me = try bindSelf()
        if let d = body.selfDecl { selfDecl = d; variables[d.id] = SgnVarLoc(value: me, box: nil, enforcement: -1) }
        push(.endFormalScope(me))
        try prepareEpilog(hasResult: false)
        if body.root >= 0 { try emitStatement(body.root) }
        guard try finishEpilog() != nil else { return }
        try emitCleanups(to: 0)
        cleanups = []
        let up = sema.superclass(of: nominal), native = BridgedType(ast.builtinType(.builtinNativeObject))
        var out = me
        if !up.isNone {
            let base = sema.decls[Int(types.payload(up))]
            let v = try simple(.upcastInst, [me], lowered(up))
            let k = e.destructor(.destroyer, base)
            let c = callee(.constant(k), k, sema.contextSubstitution(of: base, for: up).args)
            out = try applied(try functionRef(e.function(k)), c, [v])[0]
        }
        try scope { () throws(SgnError) in
            var v = SgnValue(out)
            if out.bridged.getOwnership() == .Owned { v = try self.scopeBorrowed(SgnValue(out, self.push(.nothing))) }
            if v.type != me.bridged.getType() { v = SgnValue(try self.simple(.uncheckedRefCastInst, [v.value!], me.bridged.getType())) }
            try self.destroyMembers(nominal, v.value!)
        }
        if out.bridged.getType() != native { out = try simple(.uncheckedRefCastInst, [out], native) }
        if out.bridged.getOwnership() != .Owned {
            var s = NsilInstSpec(.uncheckedOwnershipConversionInst)
            s.operands = [out]; s.types = [native]; s.resultOwnership = [.owned]; s.forwardingOwnership = .owned
            out = try value(s)
        }
        try emitReturn([out])
    }

    /// emitDeallocatingDestructor
    func emitDeallocator(_ nominal: SwlDecl) throws(SgnError) {
        try makeEntry()
        if nominal.kind != .class { return try emitValueDeinit(nominal) }
        let me = try bindSelf(), k = e.destructor(.destroyer, nominal)
        let c = callee(.constant(k), k, e.identity(nominal))
        let f = try functionRef(e.function(k)), b = try beginBorrow(me)
        let left = try applied(f, c, [b])[0]
        try ends(.endBorrowInst, [b])
        try ends(.endLifetimeInst, [me])
        try ends(.deallocRefInst, [try simple(.uncheckedRefCastInst, [left], me.bridged.getType())])
        try emitReturn([])
    }

    func emitIvarDestroyer(_ nominal: SwlDecl) throws(SgnError) {
        try makeEntry()
        try destroyMembers(nominal, try bindSelf())
        try emitReturn([])
    }

    /// emitDeallocatingMoveOnlyDestructor
    private func emitValueDeinit(_ nominal: SwlDecl) throws(SgnError) {
        let a = try nextParameter(), t = a.bridged.getType()
        let room = try allocStack(t.getObjectType(), debugVariable("self", isLet: true, argument: 1), isFromVarDecl: false)
        var at = try markUnresolved(room, 1)
        if t.isAddress() { try copyAddr(a, at, take: true, initialize: true) } else { try store(a, at) }
        at = try single(builder().createDropDeinit(at.bridged))
        if let d = body.selfDecl { selfDecl = d; variables[d.id] = SgnVarLoc(value: at, box: nil) }
        push(.endFormalScope(at))
        try debugValue(at, "self", isLet: true, argument: 1)
        try prepareEpilog(hasResult: false)
        if body.root >= 0 { try emitStatement(body.root) }
        guard try finishEpilog() != nil else { return }
        try emitCleanups(to: 0)
        cleanups = []
        try destroyParts(nominal, at)
        try ends(.deallocStackInst, [room])
        try emitReturn([])
    }
    /// `discard self`: what is in it goes, but its deinit doesn't run.
    func emitDiscard(_ id: Int32) throws(SgnError) {
        let v = try forward(try single(try emit(body.child(id, 0), .none)))
        guard let nominal = body.selfDecl.flatMap({ $0.type }).flatMap({ types.kind($0) == .nominal ? sema.decls[Int(types.payload($0))] : nil }) ?? owner.parent?.selfNominal else { throw error("internal error: `discard self` outside of a type", id) }
        let at = try single(builder().createDropDeinit(v.bridged))
        if at.bridged.getType().isAddress() { try destroyParts(nominal, at) } else { try destroy(at) }
    }
    /// emitMoveOnlyMemberDestruction
    private func destroyParts(_ nominal: SwlDecl, _ at: Value) throws(SgnError) {
        if nominal.kind == .struct {
            for (i, _) in fields(nominal).enumerated() where !isTrivial(at.bridged.getType().getFieldType(i, fb, false)) {
                let x = try beginAccess(try structElementAddr(at, i), 3, 1)
                _ = try builder().createDestroyAddr(x.bridged)
                try ends(.endAccessInst, [x])
            }
        } else {
            let next = makeBlock()
            var cases: [(Int, BasicBlock)] = []
            var last = block!
            for (i, x) in sema.enumElements(of: nominal).enumerated() {
                let b = makeBlock(after: last)
                last = b
                try self.at(b) { () throws(SgnError) in
                    if self.sema.hasPayload(x.decl) { _ = try self.builder().createDestroyAddr(try self.enumPayload(.uncheckedTakeEnumDataAddrInst, at, i).bridged) }
                    try self.branch(next)
                }
                cases.append((i, b))
            }
            try switchEnum(at, cases)
            block = next
        }
    }

    // MARK: Values

    /// An initial value's or a default argument's function.
    func emitValue(_ id: Int32) throws(SgnError) {
        try makeEntry()
        try emitResultParameters()
        try prepareEpilog()
        move(to: place(id))
        try emitReturn(expression: id)
        try emitEpilog()
    }
    /// The default argument of a memberwise initialiser: the property's initial value.
    func emitStoredDefault(_ d: SwlDecl) throws(SgnError) {
        try makeEntry()
        try emitResultParameters()
        if let a = returnAddresses.first, returnAddresses.count == 1 { try initialValue(of: d, SgnAddressInit(a), isCalled: true); try emitReturn([]) } else {
            guard returnAddresses.isEmpty else { throw unsupported("a stored tuple as a default argument") }
            let v = try plusOne(try initialValue(of: d, nil, isCalled: true))
            try emitReturn(directResultTypes().count == 1 ? [try forward(v)] : try elements(v).map { (x) throws(SgnError) in try forward(x) })
        }
    }
    /// `lazy var a: Int`, `var a: Int?`: nil.
    func emitNoValue() throws(SgnError) {
        try makeEntry()
        try emitResultParameters()
        if let a = returnAddresses.first { try injectEnum(a, noneIndex); return try emitReturn([]) }
        try emitReturn([try none(directResultTypes()[0])])
    }

    /// emitEnumConstructor
    func emitCase(_ d: SwlDecl) throws(SgnError) {
        try makeEntry()
        try emitResultParameters()
        var given: [SgnArg] = []
        for p in sema.params(of: d) { given.append(.value(try parameterValue(e.full(p.type, p.flags), isInOut: false))) }
        allocatorMetatype = try nextParameter()
        let v = try scope { () throws(SgnError) -> Value? in
            let r = try self.inject(d, given, self.info.shape.result, self.returnAddresses.first.map { SgnWant(SgnAddressInit($0)) } ?? .none)
            if r.isInContext { return nil }
            let one = try self.plusOne(try self.single(r))
            if let a = self.returnAddresses.first { try self.initialize(a, one, isInit: true); return nil }
            return try self.forward(one)
        }
        try emitReturn(v.map { [$0] } ?? [])
    }

    // MARK: Globals

    /// emitLazyGlobalInitializer: `list` are all the variables of the binding.
    func emitOnce(_ list: [SwlDecl]) throws(SgnError) {
        try makeEntry()
        _ = try nextParameter()
        try prepareEpilog(hasResult: false)
        let binding = body.root
        guard binding >= 0 else {
            throw unsupported("a global without a value")
        }
        isTopLevel = false
        try scope { () throws(SgnError) in
            let to = try self.initialization(pattern: self.body.child(binding, 0), nil)
            try self.emit(self.body.child(binding, 1), into: to)
            self.moveToEnd(of: self.body.child(binding, 1))
        }
        try emitEpilog()
    }
    /// emitGlobalAccessor
    func emitGlobalAccessor(_ d: SwlDecl) throws(SgnError) {
        try makeEntry()
        let pointer = BridgedType(ast.builtinType(.builtinRawPointer))
        func address(_ a: Value) throws(SgnError) -> Value { try simple(.addressToPointerInst, [a], pointer) }
        guard let token = e.onceToken(d), let g = e.global(d) else { throw error("internal error: a global without a place") }
        let t = try address(try single(builder().createGlobalAddr(token.bridged, OptionalBridgedValue(obj: nil))))
        let once = try functionRef(e.function(e.constant(.onceFunction, sema.siblings(of: d)[0])))
        let made = try builtin("once", BridgedType(ast.builtinType(.builtinSILToken)), [t, once])
        try emitReturn([try address(try single(builder().createGlobalAddr(g.bridged, OptionalBridgedValue(obj: made.bridged.obj))))])
    }

    /// The statements of the main file, and its variables between them as if they were some.
    private func mainParts() throws(SgnError) -> [(offset: Int32, body: SwlBody?, node: Int32, variable: SwlDecl?, names: SgnBodyNames)] {
        var parts: [(offset: Int32, body: SwlBody?, node: Int32, variable: SwlDecl?, names: SgnBodyNames)] = []
        if body.root >= 0 { for c in body.children(body.root) { parts.append((body[c].start, body, c, nil, SgnBodyNames())) } }
        var seen: Set<Int32> = []
        for d in e.mainModule.members where d.kind == .variable && d.file == e.mainFile && sema.isStored(d) && !e.isLazyGlobal(d) && e.externName(d) == nil && !seen.contains(d.id) {
            let all = sema.siblings(of: d)
            for x in all { seen.insert(x.id) }
            if let own = sema.checkInitializer(of: all.first ?? d), own.root >= 0 {
                if own.hasErrors { throw SgnError("the source has errors") }
                parts.append((d.offset, own, own.root, nil, SgnBodyNames()))
            } else { for x in all { parts.append((x.offset, nil, -1, x, SgnBodyNames())) } }
        }
        // Functions that use such variables, where they are written.
        if !seen.isEmpty {
            var work = e.mainModule.members.filter { $0.file == e.mainFile }
            while let d = work.popLast() {
                switch d.kind {
                case .function, .initializer, .deinitializer, .accessor: parts.append((d.offset, nil, -2, d, SgnBodyNames()))
                case .variable, .subscript:
                    work += d.accessors.filter { $0.syntax != nil }
                    // The getter and the setter that come with observers use it, too.
                    if e.isGlobal(d), !e.isLazyGlobal(d), sema.storage(of: d).write == .storedWithObservers { for _ in 0..<2 { parts.append((d.offset, nil, -3, d, SgnBodyNames())) } }
                case .struct, .enum, .class, .extension, .protocol: work += d.members
                default: break
                }
            }
        }
        parts.sort { $0.offset < $1.offset }
        // The checker numbers what has closures. The rest gets its numbers when a name is
        // needed: a `defer` when it is first called, for the file's own at the end, the last first.
        var next = 0
        for pass in 0..<3 {
            for k in parts.indices {
                let i = pass == 2 ? parts.count - 1 - k : k
                guard let b = parts[i].body else { continue }
                let has = e.names.numbered(b, parts[i].node)
                guard has.closures ? pass == 0 : has.functions && pass == (b[parts[i].node].kind == .deferStmt ? 2 : 1) else { continue }
                e.names.number(b, .decl(owner), parts[i].node, &next, &parts[i].names)
            }
        }
        findUsesOfMain(parts.compactMap { p in p.body.map { ($0, p.node) } })
        for p in parts { if let b = p.body { (body, bodyNames) = (b, p.names); declareLocalFunctions(for: p.node) } }
        return parts
    }

    func emitMain() throws(SgnError) {
        try makeEntry()
        _ = try nextParameter()
        _ = try nextParameter()
        isTopLevel = true
        for p in try mainParts() {
            guard block != nil else { break }
            if p.node == -3 { try markGlobals([p.variable!]); continue }
            if p.node == -2 {
                if let own = sema.checkBody(of: p.variable!) { try markGlobals(e.ownUses(in: own, own.root)) }
                continue
            }
            guard let own = p.body else {
                let i = try SgnGlobalInit(self, p.variable!, isUninitialized: true)
                try i.finish(self)
                continue
            }
            (body, bodyNames) = (own, p.names)
            scopeOfFunction.map { _ in locate(p.node) }
            try emitStatement(p.node)
            opaqueValues = [:]
        }
        for d in e.usesOfMain.keys.sorted() { resolveCaptures(of: sema.decls[Int(d)]) }
        if block != nil {
            try endAccesses(to: 0)
            try popCleanups(to: 0)
            let zero = try integerLiteral(ast.builtinInteger(width: 32), 0)
            var s = NsilInstSpec(.structInst)
            s.operands = [zero]; s.types = directResultTypes()
            try emitReturn([try value(s)])
        }
    }
}
