// The accessors that nobody wrote: of stored, observed and lazy properties, and the ones
// that the others stand in for. SELF_HOST_ROADMAP.md SH9.
//
// What lib/Sema/TypeCheckStorage.cpp of Swift builds (Apache License 2.0 with Runtime
// Library Exception; swift.org), as trees of the checker's.

extension SgnEmitter {
    /// `lazy` in a function: its storage has a type and a name of its own.
    func isLocalLazy(_ d: SwlDecl) -> Bool { d.kind == .variable && d.isLocal && !d.isInTypeContext && d.modifiers.contains(.lazy) }
    /// A variable of a function with accessors that nobody wrote: `lazy`, or with observers.
    func hasLocalAccessors(_ d: SwlDecl) -> Bool {
        d.kind == .variable && d.isLocal && !d.isInTypeContext && !d.isParameter
            && (d.modifiers.contains(.lazy) || d.accessors.contains { $0.accessorKind == .willSet || $0.accessorKind == .didSet })
    }

    func variableName(_ d: SwlDecl) -> String { (isLocalLazy(d) ? "$__lazy_storage_$_" : "") + types.text(d.name) }

    /// `first`: of a local lazy variable, a body whose root is its declaration with the value.
    func accessorBody(_ a: SwlDecl, first: SwlBody? = nil) throws(SgnError) -> SwlBody {
        guard let d = a.storage else { throw SgnError("internal error: an accessor of nothing") }
        let kind = a.accessorKind, t = sema.valueType(of: d), storage = sema.storage(of: d)
        let isLazy = d.modifiers.contains(.lazy), isInheriting = storage.read == .inherited
        // A lazy one's getter has its first value in it, whose tree this goes on with.
        let b: SwlBody, at = SwlRange(Int(a.offset), Int(a.offset))
        if isLazy, kind == .get {
            guard let own = first ?? sema.checkInitializer(of: d) else { throw SgnError("internal error: a lazy property without a value") }
            b = own
        } else { b = SwlBody(owner: a, file: a.file) }
        func lvalue(_ t: SwlType) -> SwlType { types.make(.lvalue, 0, [t.id]) }
        func variable(_ name: String, _ t: SwlType, _ modifiers: SwlModifiers) -> SwlDecl {
            let v = sema.makeDecl(.variable, name.isEmpty ? .empty : types.name(name), in: a)
            v.type = t; v.typeState = .done; v.modifiers = modifiers
            return v
        }
        func ref(_ v: SwlDecl, _ t: SwlType) -> Int32 {
            let n = b.add(.declRef, at, [], .implicit)
            b.nodes[Int(n)].decl = v.id; b.nodes[Int(n)].type = t
            return n
        }
        func statement(_ kind: SwlNodeKind, _ children: [Int32]) -> Int32 { b.add(kind, at, children, .implicit) }
        let nominal = d.isInTypeContext ? d.parent?.selfNominal : nil
        let isPlace = nominal != nil && nominal!.kind != .class && a.selfFlags.contains(.inout)
        if let v = b.selfDecl {
            v.selfFlags = a.selfFlags
            if isPlace { v.modifiers.remove(.let) }
        } else if let nominal {
            var own = sema.selfType(of: nominal)
            if let s = sema.signature(of: d) { own = s.reduce(own) }
            if d.isStatic { own = types.metatype(own) }
            let v = variable("self", own, isPlace ? [] : .let)
            v.selfFlags = a.selfFlags
            b.selfDecl = v
        }
        let isObserved = storage.write == .storedWithObservers || storage.write == .inheritedWithObservers
        // Observers that need the old value come with this one's own getter and setter.
        let isInherited = isInheriting && !(kind == .modify || kind == .yieldingMutate) || isInheriting && (!isObserved || hasSimpleDidSet(d))
        /// The property itself (`isDirect`), or what its own accessors say; an overridden one's.
        func place(_ value: SwlType, isDirect: Bool, asValue: Bool = false) throws(SgnError) -> Int32 {
            func itself() -> Int32 {
                let n = ref(d, value)
                if isDirect { b.nodes[Int(n)].flags.insert(.direct) }
                return n
            }
            guard nominal != nil else { return itself() }
            var target = d, args = identity(d)
            let n: Int32
            if d.isStatic { n = itself() } else {
                guard let v = b.selfDecl, let own = v.type else { throw SgnError("internal error: an accessor without self") }
                var me = ref(v, isPlace ? lvalue(own) : own)
                if isPlace, asValue { b.nodes[Int(me)].flags.insert(.direct); me = b.add(.load, at: me, [me], type: own) }
                if isInherited {
                    guard let up = sema.overridden(by: d), let owner = up.parent?.selfNominal else { throw SgnError("internal error: an override of nothing") }
                    var over = own
                    while types.kind(over) == .nominal, types.payload(over) != owner.id {
                        let cl = sema.decls[Int(types.payload(over))], (params, args) = sema.contextSubstitution(of: cl, for: over)
                        let next = sema.substitute(sema.superclass(of: cl), params, args)
                        if next.isNone || next.isError { throw SgnError("internal error: an override of nothing") }
                        over = next
                    }
                    me = b.add(.derivedToBase, at: me, [me], type: over)
                    target = up
                    args = sema.contextSubstitution(of: owner, for: over).args
                }
                n = b.add(d.kind == .subscript ? .subscriptRef : .memberRef, at, [me] + b.params.filter { !$0.modifiers.contains(.implicit) }.map { ref($0, $0.type) }, isDirect ? [.implicit, .direct] : .implicit)
                b.nodes[Int(n)].decl = target.id; b.nodes[Int(n)].type = value
            }
            if !args.isEmpty { b.nodes[Int(n)].subs = types.make(.pack, 0, args.map { $0.id }) }
            return n
        }
        if d.kind == .subscript {
            for p in sema.params(of: d) {
                let v = variable(types.text(p.name), full(p.type, p.flags), .let)
                v.isParameter = true
                b.params.append(v)
            }
        }
        if t.isError || t.isNone { throw SgnError("no type for \(types.text(d.name))") }
        let stored = isLazy ? sema.optional(t) : t
        switch kind {
        case .get where isLazy:
            /// `let name = value`
            func binding(_ kind: SwlNodeKind, _ v: SwlDecl, _ value: Int32) -> Int32 {
                let p = b.add(.namedPattern, at: value, [], type: v.type)
                b.nodes[Int(p)].decl = v.id
                var pattern = p
                if kind == .bindingCondition { pattern = b.add(.somePattern, at: value, [p], type: stored) }
                return statement(kind, [pattern, value])
            }
            guard b.root >= 0, b[b.root].kind == .bindingDecl, b.child(b.root, 1) >= 0 else { throw SgnError("not supported yet: this lazy property") }
            let value = b.child(b.root, 1), old = variable("", t, [.let, .implicit]), new = variable("", t, [.let, .implicit])
            let isClass = nominal?.kind == .class
            var have = try place(isClass ? lvalue(stored) : stored, isDirect: true, asValue: true)
            if isClass { have = b.add(.load, at: have, [have], type: stored) }
            let test = statement(.ifStmt, [binding(.bindingCondition, old, have), statement(.brace, [statement(.returnStmt, [ref(old, t)])])])
            b.nodes[Int(test)].value = 1
            let keep = b.add(.injectIntoOptional, at, [ref(new, t)], .implicit)
            b.nodes[Int(keep)].type = stored
            let to = try place(lvalue(stored), isDirect: true)
            let assign = b.add(.assign, at: to, [to, keep], type: .void)
            let list = [test, binding(.bindingDecl, new, value), assign, statement(.returnStmt, [ref(new, t)])]
            b.root = statement(.brace, list)
        case .get, .read, .yieldingBorrow:
            // What can be assigned to is read by a load.
            let isMutable = !d.modifiers.contains(.let) && (nominal?.kind == .class || d.isStatic || !d.isInTypeContext || a.selfFlags.contains(.inout))
            // One for a protocol alone calls a computed property's getter as others do.
            let isOutside = kind == .read && isOnlyForProtocol(a) && !sema.isStored(d)
            var v = try place(isMutable ? lvalue(t) : t, isDirect: !isInherited && !isOutside)
            if isMutable { v = b.add(.load, at: v, [v], type: t) }
            b.root = statement(.brace, [statement(kind == .get ? .returnStmt : .yieldStmt, [v])])
        case .set:
            let v = variable("value", t, [.let, .implicit])
            v.isParameter = true
            // Through another accessor than itself: `modify`, an addressor.
            let isDirect = !isInherited && (isLazy || storage.write == .stored || storage.write == .storedWithObservers)
            if !isDirect, !isInherited, storage.write == .setter { throw SgnError("internal error: a setter without a body") }
            let to = try place(lvalue(stored), isDirect: isDirect)
            b.params.append(v)
            var value = ref(v, t)
            if isLazy {
                value = b.add(.injectIntoOptional, at, [value], .implicit)
                b.nodes[Int(value)].type = stored
            }
            let assign = b.add(.assign, at: to, [to, value], type: .void)
            var list = [assign]
            if isObserved, let after = d.accessors.first(where: { $0.accessorKind == .didSet }), usesOldValue(after) {
                let from = try place(lvalue(t), isDirect: isDirect)
                list.append(b.add(.load, at: from, [from], type: t))
            }
            b.root = statement(.brace, list)
        case .modify, .yieldingMutate:
            let isSimple = isObserved && hasSimpleDidSet(d)
            let p = try place(lvalue(t), isDirect: !isInherited && (storage.write == .stored || isSimple))
            b.root = statement(.brace, [statement(.yieldStmt, [b.add(.inoutRef, at: p, [p], type: types.make(.lvalue, 1, [t.id]))])])
        default: throw SgnError("not supported yet: this accessor for this property")
        }
        return b
    }

    /// `didSet` that doesn't ask for the old value, and no `willSet`.
    func hasSimpleDidSet(_ d: SwlDecl) -> Bool {
        guard d.accessors.count == 1, let a = d.accessors.first, a.accessorKind == .didSet else { return false }
        return sema.params(of: a).isEmpty && !usesOldValue(a)
    }
}

extension SgnFunction {
    /// Its statements with the property's observers around them.
    func emitImplicitAccessor() throws(SgnError) {
        guard let a = e.decl(info.constant).storage.map({ _ in e.decl(info.constant) }), let d = a.storage else { return try emitStatement(body.root) }
        let list = body.children(body.root)
        let before = d.accessors.first { $0.accessorKind == .willSet }, after = d.accessors.first { $0.accessorKind == .didSet }
        guard before != nil || after != nil, a.accessorKind == .set || a.accessorKind == .modify && e.hasSimpleDidSet(d) else { return try emitStatement(body.root) }
        let value = body.params.last
        try scope { () throws(SgnError) in
            var old: SwlDecl?
            if list.count > 1 {
                let v = self.sema.makeDecl(.variable, .empty, in: a)
                v.type = self.type(list[1]); v.typeState = .done; v.modifiers = [.let, .implicit]
                old = v
                let i = try SgnLetInit(self, v, isUninitialized: false, hasDebugValue: false)
                try self.scope { () throws(SgnError) in try self.emit(list[1], into: i) }
            }
            if let before { try self.observe(before, [value]) }
            try self.emitStatement(list[0])
            if let after, self.block != nil { try self.observe(after, old == nil ? [] : [old]) }
        }
    }

    private func observe(_ a: SwlDecl, _ values: [SwlDecl?]) throws(SgnError) {
        func ref(_ d: SwlDecl, _ t: SwlType) -> Int32 {
            let n = body.add(.declRef, SwlRange(Int(a.offset), Int(a.offset)), [], .implicit)
            body.nodes[Int(n)].decl = d.id; body.nodes[Int(n)].type = t
            return n
        }
        var me: SgnArg?
        if let d = selfDecl {
            if a.selfFlags.contains(.inout) {
                let p = ref(d, types.make(.lvalue, 0, [d.type.id]))
                me = .node(body.add(.inoutRef, at: p, [p], type: types.make(.lvalue, 1, [d.type.id])))
            } else { me = .node(ref(d, d.type)) }
        }
        let k = try localFunction(a) ?? e.constant(.function, a)
        _ = try call(callee(.constant(k), k, e.identity(owner)), me, values.compactMap { $0 }.map { .node(ref($0, $0.type)) }, .void, .none)
    }
}
