// Members of types whose variables may not all be known, references to declarations,
// and opening generic ones. After performMemberLookup in lib/Sema's CSSimplify.cpp and
// TypeOfReference.cpp (swl_expr.swift).

extension SwlExprChecker {
    /// Whether a function's labels are part of its type: only where it is called. `S.f(s)`
    /// calls it with its `self`, and what that gives has labels only if it is called too.
    private func needsLabels(_ d: SwlDecl, _ isMeta: Bool, _ loc: SwlLoc) -> Bool {
        if loc.part == .constructor { return true }
        guard body[loc.node].flags.contains(.applied) || calling(loc.node) >= 0, !body[loc.node].flags.contains(.compound) else { return false }
        guard isMeta, d.kind == .function, !d.isStatic else { return true }
        let first = calling(loc.node)
        return first >= 0 && calling(first) >= 0
    }
    /// The call of this expression, also as `(f)(x)`, `f.self(x)` or `f!(x)`; -1 if it isn't called.
    private func calling(_ id: Int32) -> Int32 {
        var at = id, up = parent(id)
        while up >= 0, [.paren, .dotSelf, .forceValue].contains(body[up].kind) { at = up; up = parent(up) }
        return up >= 0 && body[up].kind == .call && body[up].first == at ? up : -1
    }

    // MARK: Lookup

    /// Everything of a name that a type has, whether or not it can be used there.
    func members(_ name: SwlName, of type: SwlType) -> [SwlDecl] {
        var key = type
        switch types.kind(type) {
        case .nominal: key = types.nominal(decl(type))
        case .dynamicSelf: return members(name, of: types.typeOperand(type, 0))
        default: break
        }
        if let known = memberCache[SwlMemberKey(type: key, name: name)] { return known }
        var out: [SwlDecl] = []
        func add(_ list: [SwlDecl]) { for d in list where !out.contains(where: { $0 === d }) { out.append(d) } }
        func addProtocols(_ list: [SwlDecl], _ up: SwlType) {
            for p in inSearchOrder(list) { add((p.memberTable[name] ?? []).filter { sema.isVisible($0, from: context) }) }
            if !up.isNone { add(members(name, of: up)) }
            // A requirement that another one overrides is only listed once.
            let hidden = out.compactMap { sema.overridden(by: $0)?.id }
            let all = out
            out.removeAll { d in hidden.contains(d.id) || all.contains { sema.overriddenRequirements(by: $0).contains { $0 === d } } }
        }
        switch types.kind(type) {
        case .nominal:
            let owner = decl(type), all = sema.lookupMembers(name, of: owner, from: context)
            if owner.kind == .protocol { out = all; break }
            // A requirement is what the type meets it with.
            var me = SwlType.none
            for d in all {
                guard let proto = d.parent, proto.kind == .protocol else { add([d]); continue }
                if me.isNone { me = sema.selfType(of: owner) }
                if let ref = sema.conformance(of: me, to: proto), let found = sema.witness(for: d, in: ref) {
                    // swiftc's derived `==` has another name.
                    add([found.modifiers.contains(.implicit) && isOperator(found) ? d : found])
                }
            }
            // A superclass's witness that a subclass overrides is not a second one.
            if !me.isNone, owner.kind == .class, out.count > 1 {
                var hidden: Set<Int32> = []
                for d in out { var at = d; while let over = sema.overridden(by: at), hidden.insert(over.id).inserted { at = over } }
                out.removeAll { hidden.contains($0.id) }
            }
        case .param, .member, .opaque:
            if let signature, types.isTypeParameter(type) {
                addProtocols(signature.protocols(of: type), signature.superclass(of: type))
            } else if let o = sema.opaqueSignature(type) {
                // `some P`, or an associated type of it.
                addProtocols(o.signature.protocols(of: o.type), sema.superclass(ofOpaque: type))
            }
        case .opened: return members(name, of: types.typeOperand(type, 0))
        case .existential:
            addProtocols(types.existentialProtocols(type).map { sema.decls[Int($0)] }, sema.superclass(ofExistential: type))
        default: break
        }
        out.removeAll { $0.kind == .macro || $0.kind == .extension || $0.kind == .deinitializer || $0.kind.isOperator || !sema.isUsable($0, from: context) }
        removeShadowed(&out)
        memberCache[SwlMemberKey(type: key, name: name)] = out
        return out
    }
    /// A module's own member hides the standard library's of the same type (not a
    /// protocol's requirement), as removeShadowedDecls does.
    func removeShadowed(_ list: inout [SwlDecl]) {
        guard list.count > 1, list.contains(where: { $0.module !== sema.swift }), list.contains(where: { $0.module === sema.swift }) else { return }
        let own = list.filter { $0.module !== sema.swift && $0.parent?.kind != .protocol }
        list.removeAll { d in
            guard d.module === sema.swift, d.parent?.kind != .protocol else { return false }
            return own.contains { o in
                o.kind == d.kind && o.isStatic == d.isStatic && o.nominalParent === d.nominalParent && o.labels.elementsEqual(d.labels) && signatureType(o) == signatureType(d) && sameRequirements(o, d)
            }
        }
    }
    private func signatureType(_ d: SwlDecl) -> SwlType { d.kind == .variable ? sema.variableType(of: d) : sema.interfaceType(of: d) }
    private func sameRequirements(_ a: SwlDecl, _ b: SwlDecl) -> Bool {
        let x = sema.signature(of: a.kind == .variable ? a.parent! : a)?.requirements ?? [], y = sema.signature(of: b.kind == .variable ? b.parent! : b)?.requirements ?? []
        return x.count == y.count && Set(x) == Set(y)
    }

    /// Protocols of a type parameter or an existential in the order that upstream looks through them: a
    /// stack, so the last first and what one inherits before the others, unless it is listed
    /// next to it. Of overloads
    /// that nothing tells apart the first is taken.
    private func inSearchOrder(_ all: [SwlDecl]) -> [SwlDecl] {
        var stack = all.filter { p in !all.contains { $0 !== p && sema.allInheritedProtocols(of: $0).contains { $0 === p } } }
        var out: [SwlDecl] = [], seen = Set(stack.map(\.id))
        while let p = stack.popLast() {
            out.append(p)
            stack += sema.inheritedProtocols(of: p).filter { seen.insert($0.id).inserted }
        }
        // What only a cycle of protocols has left out.
        return out + all.filter { !seen.contains($0.id) }
    }

    /// Whether calling or changing it changes the value it is a member of.
    func isMutating(_ d: SwlDecl) -> Bool {
        d.kind == .function && d.modifiers.contains(.mutating)
    }
    func hasMutatingGetter(_ d: SwlDecl) -> Bool {
        if d.nominalParent?.kind == .class { return false }
        return d.modifiers.contains(.lazy) || d.accessors.contains { [.get, .read, .yieldingBorrow, .unsafeAddress, .borrow].contains($0.accessorKind) && $0.modifiers.contains(.mutating) }
    }
    func hasMutatingSetter(_ d: SwlDecl) -> Bool { sema.hasMutatingSetter(d) }

    /// Whether a variable or subscript can be changed, reached like this from here.
    func isSettable(_ d: SwlDecl, _ base: SwlType, _ node: Int32) -> Bool {
        if d.kind == .variable, d.modifiers.contains(.let) {
            // In an initialiser, once.
            guard d.isInTypeContext, isAssigned(node) else { return !d.isInTypeContext && isAssigned(node) && d.binding?.initializer == nil && d.binding != nil }
            var at = Optional(context)
            while let f = at, !f.kind.isFunction { at = f.parent }
            guard let f = at, f.kind == .initializer, f.nominalParent === d.nominalParent || d.isStatic, d.isStatic || !delegates else { return false }
            let object = body[node].first
            return object >= 0 && body[object].kind == .declRef && body[object].decl == selfDecl?.id
        }
        guard sema.storage(of: d).write != .immutable else { return false }
        if let written = d.writtenSetterAccess, !sema.isInScope(d, written, from: context) { return false }
        if d.file != context.file, sema.setterAccess(of: d) < sema.access(of: d) || sema.setterAccess(of: d) < .internal {
            let access = sema.setterAccess(of: d)
            if access < .internal { return false }
            if access < .public, d.module !== (context.kind == .module ? context : context.module), !(sema.has(d, sema.names.usableFromInline)) { return false }
        }
        if base.isNone { return true }
        // What is erased when it is read can't be written.
        let whole = rvalue(base)
        if types.kind(whole) == .existential || types.kind(whole) == .opened, d.nominalParent?.kind == .protocol {
            let type = known(of: types.kind(whole) == .opened ? types.typeOperand(whole, 0) : whole, d.kind == .variable ? sema.variableType(of: d) : sema.resultType(of: d))
            if types.contains(type, { $0 == self.types.param(0, 0) }) { return false }
        }
        return isLValue(base) || !hasMutatingGetter(d) && !hasMutatingSetter(d)
    }
    /// Whether a node is what an assignment assigns to.
    private func isAssigned(_ node: Int32) -> Bool { body[node].flags.contains(.assigned) }

    // MARK: Which of them can be used

    /// The overloads of a member of `base`, which may be an lvalue or a metatype.
    func viableMembers(_ name: SwlName, of base: SwlType, node: Int32, isImplicit: Bool) -> [SwlChoice] {
        let value = rvalue(base)
        let isMeta = types.kind(value) == .metatype || types.kind(value) == .existentialMetatype
        let instance = isMeta ? resolved(types.typeOperand(value, 0)) : value
        var out: [SwlChoice] = []
        if name == sema.names.`subscript`, !isImplicit, isKeyPathSubscript(node) { out.append(SwlChoice(kind: .keyPath, base: base)) }
        if types.kind(instance) == .tuple, !isMeta {
            let elements = types.tupleElements(instance)
            if let i = elements.firstIndex(where: { $0.label == name && !name.isEmpty }) ?? Int(types.text(name)), i >= 0, i < elements.count {
                return [SwlChoice(kind: .tupleElement, decl: Int32(i), base: base)]
            }
            return out
        }
        let isInit = name == sema.names.`init`
        var labels: [SwlName]?
        if body[node].flags.contains(.compound), !body[node].subs.isNone { labels = types.tupleElements(body[node].subs).map(\.label) }
        let isSelfInit = isInit && !isMeta && isDelegation(node)
        let found = members(name, of: instance)
        for d in found {
            // One whose type comes from this very expression, if there is another.
            if found.count > 1, d.kind == .variable, d.typeState == .running { continue }
            // `a.subscript(1)` isn't `a[1]`.
            if d.kind == .subscript, !isImplicit, body[node].kind == .unresolvedDot { continue }
            if let labels, d.labels != labels { continue }
            if d.kind.isType || d.kind == .associatedType {
                // `let s: S = .Nested()`; otherwise a type is known by its name before.
                guard isImplicit, isMeta, types.kind(instance) == .nominal, d.kind != .associatedType, d.kind != .protocol, sema.genericParams(of: d).isEmpty else { continue }
            }
            if isMeta || isSelfInit {
                if isInit != (d.kind == .initializer) { continue }
                // A variable of an instance; a method is a function of the instance, but not
                // of what a value of an `any P.Type` says.
                if d.kind.isStorage, !d.isStatic { continue }
                if types.kind(value) == .existentialMetatype, d.kind == .function, !d.isStatic { continue }
                if types.kind(instance) == .existential, d.kind == .initializer, types.kind(value) == .metatype { continue }
                // `.a` for an `any P`: only from an `extension P where Self == S`.
                if types.kind(instance) == .existential, isImplicit, types.kind(value) == .metatype, let parent = d.parent, d.nominalParent?.kind == .protocol,
                   sema.signature(of: parent).map({ types.isTypeParameter($0.reduce(types.param(0, 0))) }) != false { continue }
                if types.kind(instance) == .existential, !isImplicit, d.kind == .initializer || d.isStatic, types.kind(value) == .metatype || !isUsable(d, onExistential: instance) { continue }
                if isInit, !d.modifiers.contains(.required), d.nominalParent?.kind == .class, isDynamicInit(instance, node, isImplicit: isImplicit) { continue }
                if types.kind(value) == .metatype, types.isTypeParameter(instance) == false, d.parent?.kind == .protocol, sema.conformance(of: instance, to: d.parent!) == nil, types.kind(instance) != .existential { continue }
            } else {
                if d.isStatic || d.kind == .enumElement || d.kind == .initializer { continue }
                // (Of a class only what an extension of a protocol gives it is mutating.)
                if !isLValue(base), !sema.isClassType(instance) || d.nominalParent?.kind == .protocol {
                    if d.kind == .function, d.modifiers.contains(.mutating) { continue }
                    if d.kind.isStorage, hasMutatingGetter(d) { continue }
                }
                if types.kind(instance) == .existential, !isUsable(d, onExistential: instance) { continue }
            }
            var c = SwlChoice(decl: d.id, base: base)
            c.isUnavailable = sema.isUnavailable(d, from: context)
            c.isDisfavored = sema.usability(of: d).contains(.disfavored)
            out.append(c)
        }
        // `S<3>.n` of `struct S<let n: Int>`.
        if out.isEmpty, isMeta, !isImplicit, types.kind(instance) == .nominal {
            let params = sema.contextParams(of: decl(instance))
            if let i = params.firstIndex(where: { $0.name == name && $0.modifiers.contains(.value) }) { return [SwlChoice(kind: .typeValue, decl: Int32(i), base: base)] }
        }
        // `.some` member of what an optional holds.
        if isImplicit, isMeta, let inner = object(instance) {
            let inner = resolved(inner)
            if isVariableOrMember(inner) { return out }
            let isFallback = !out.isEmpty
            for var c in viableMembers(name, of: types.metatype(inner), node: node, isImplicit: true) {
                c.isUnwrapped = true
                if isFallback { c.isFallback = true }
                out.append(c)
            }
        }
        return out
    }
    /// `self.init` or `super.init` in an initialiser.
    func isDelegation(_ node: Int32) -> Bool {
        let base = body[node].first
        guard base >= 0, body[node].value == sema.names.`init`.id else { return false }
        return body[base].kind == .superRef || body[base].kind == .declRef && selfDecl != nil && body[base].decl == selfDecl!.id && context.kind == .initializer
    }
    /// Whether an initialiser is called on a class that is only known when the program runs:
    /// every subclass has to have it then. (Port of validateInitializerRef.)
    private func isDynamicInit(_ instance: SwlType, _ node: Int32, isImplicit: Bool) -> Bool {
        let isParameter = types.isTypeParameter(instance) || types.kind(instance) == .dynamicSelf || types.kind(instance) == .opened || types.kind(instance) == .opaque
        if isDelegation(node) { return false }
        if types.kind(instance) == .dynamicSelf, decl(types.typeOperand(instance, 0)).modifiers.contains(.final) { return false }
        if !isParameter {
            guard types.kind(instance) == .existential || types.kind(instance) == .nominal && decl(instance).kind == .class && !decl(instance).modifiers.contains(.final) else { return false }
        }
        if isParameter || isImplicit { return isParameter }
        var base = body[node].kind == .typeRef ? node : body[node].first
        while base >= 0, body[base].kind == .paren || body[base].kind == .dotSelf { base = body[base].first }
        return base < 0 || body[base].kind != .typeRef
    }
    /// Not with `Self` where a value of it would have to be passed.
    private func isUsable(_ d: SwlDecl, onExistential type: SwlType) -> Bool {
        guard d.nominalParent?.kind == .protocol else { return true }
        return sema.places(of: types.param(0, 0), in: d, { self.known(of: type, $0) }).isDisjoint(with: .notCovariant)
    }
    /// A requirement's type without what `any P<Int>`, or P's own `where Element == Int`, says
    /// of it: that isn't made of `Self`.
    private func known(of existential: SwlType, _ t: SwlType) -> SwlType {
        guard types.kind(existential) == .existential, types.flags(t).contains(.hasMember) else { return t }
        let members = types.existentialMembers(existential), me = types.param(0, 0)
        let signature = sema.opaqueSignature(types.opened(existential, 0))?.signature
        return types.transform(t) { x in
            guard self.types.kind(x) == .member else { return nil }
            var root = x
            while self.types.kind(root) == .member { root = self.types.typeOperand(root, 0) }
            guard root == me else { return nil }
            var short = signature?.reduce(x) ?? x
            if short.isError { short = x }
            // Whatever it is, it isn't made of `Self`.
            return members.contains { $0.member == x || $0.member == short } ? .void : short
        }
    }

    func simplifyMember(_ c: SwlConstraint) -> SwlMatchResult {
        let base = resolved(c.a)
        let value = rvalue(base)
        var instance = resolved(value)
        if types.kind(instance) == .metatype { instance = resolved(types.typeOperand(instance, 0)) }
        if isVariableOrMember(instance) { return .unsolved }
        if types.isTypeParameter(instance) { instance = reduce(instance) }
        let node = c.loc.node
        var list = viableMembers(c.name, of: simplify(base), node: node, isImplicit: c.kind == .implicitMember)
        // A deprecated one last: once there is a better solution it takes no work.
        if list.count > 1 {
            func isOld(_ c: SwlChoice) -> Bool { c.kind == .decl && sema.usability(of: sema.decls[Int(c.decl)]).contains(.deprecated) }
            let old = list.filter(isOld)
            if !old.isEmpty { list = list.filter { !isOld($0) } + old }
        }
        // Functions of the module that a member of the same name would otherwise hide.
        if c.extra >= 0, list.allSatisfy({ isConditional($0, instance) }) { for d in body.alternatives[Int(c.extra)] { list.append(choice(d)) } }
        if list.isEmpty {
            // What the optional holds can still have it.
            if c.kind == .implicitMember, let inner = object(instance), isVariable(resolved(inner)) { return .unsolved }
            return .failed
        }
        return chooseAmong(list, c.b, c.loc)
    }

    /// A member that not every instance of its type has.
    private func isConditional(_ c: SwlChoice, _ type: SwlType) -> Bool {
        guard c.kind == .decl, types.kind(type) == .nominal else { return false }
        let d = sema.decls[Int(c.decl)]
        guard let parent = d.parent, let nominal = d.nominalParent else { return false }
        if parent.kind == .extension, let mine = sema.signature(of: parent), mine !== sema.signature(of: nominal) { return true }
        guard nominal.kind == .protocol, let ref = sema.conformance(of: type, to: nominal) else { return false }
        return !sema.conditionalRequirements(of: ref).isEmpty
    }

    /// One of these is meant: at once if there is only one.
    func chooseAmong(_ list: [SwlChoice], _ type: SwlType, _ loc: SwlLoc) -> SwlMatchResult {
        if list.count == 1 {
            resolve(list[0], type, loc)
            return failed ? .failed : .solved
        }
        choices.append(list)
        add(SwlConstraint(kind: .disjunction, a: type, b: .none, loc: loc, extra: Int32(choices.count - 1)), active: true)
        return .solved
    }

    // MARK: References

    /// How a method of a struct or an enum takes `self`, as its curried type says.
    func selfFlags(_ d: SwlDecl) -> SwlParamFlags {
        if d.isStatic { return [] }
        if d.modifiers.contains(.mutating) { return .inout }
        if d.modifiers.contains(.consuming) || d.modifiers.contains(.legacyConsuming) { return .owned }
        return d.modifiers.contains(.borrowing) ? .noImplicitCopy : []
    }

    /// Requirements of a declaration that its type's own don't include.
    private func ownRequirements(_ d: SwlDecl) -> [SwlRequirement] {
        if let known = requirementCache[d.id] { return known }
        var out: [SwlRequirement] = []
        if let mine = sema.signature(of: d) {
            var outer: SwlSignature?
            if let nominal = d.nominalParent { outer = sema.signature(of: nominal) } else if let parent = d.parent, parent.kind != .module { outer = sema.signature(of: parent) }
            if let outer { out = mine === outer ? [] : mine.requirements.filter { !sema.implies(outer.rules, $0) } } else { out = mine.requirements }
        }
        requirementCache[d.id] = out
        return out
    }

    /// Functions of the standard library whose types Swift has no words for.
    enum Special { case none, openExistential, withoutEscaping }
    func special(_ d: SwlDecl) -> Special {
        guard d.kind == .function, d.module === sema.swift, d.parent === sema.swift else { return .none }
        switch types.text(d.name) {
        case "_openExistential": return .openExistential
        case "withoutActuallyEscaping": return .withoutEscaping
        default: return .none
        }
    }
    /// `(existential, do: (what is in it) throws(E) -> R) throws(E) -> R`, and the same for a
    /// function and itself as an escaping one.
    private func specialType(_ which: Special, _ loc: SwlLoc) -> SwlType {
        let inner = fresh(loc.with(.argument, 0), .noescape), given = fresh(loc.with(.argument, 1), .noescape)
        add(SwlConstraint(kind: which == .openExistential ? .openedOf : .escaping, a: inner, b: given, loc: loc), active: true)
        let result = fresh(loc.with(.result), .noescape), thrown = fresh(loc.with(.thrownError), [])
        let closure = types.function([SwlParam(type: inner)], result, throwing: thrown, .throwing)
        return types.function([SwlParam(type: given), SwlParam(type: closure, label: types.name("do"))], result, throwing: thrown, [.throwing, .escaping])
    }

    /// Chooses an overload: the variable `type` is a reference to it. It is the one at `at` of
    /// a disjunction's, if there are more.
    func resolve(_ choice: SwlChoice, _ type: SwlType, _ loc: SwlLoc, set: Int32 = -1, _ at: Int = 0) {
        var overload = SwlOverload(loc: loc, choice: choice, type: .error)
        switch choice.kind {
        case .tupleElement:
            let elements = types.tupleElements(resolved(rvalue(choice.base)))
            // The base can have become too large since.
            guard Int(choice.decl) < elements.count else { failed = true; return }
            // Of a tuple made in place the element is its value, even where it is a place.
            var t = rvalues(elements[Int(choice.decl)].type)
            if isLValue(choice.base) { t = lvalue(t) }
            overload.type = t
            add(overload)
            require(.bind, type, t, loc)
            return
        case .typeValue:
            overload.type = intType
            add(overload)
            require(.bind, type, intType, loc)
            return
        case .keyPath:
            overload.type = keyPathSubscript(choice.base, loc)
            add(overload)
            require(.bind, type, overload.type, loc)
            return
        case .decl: break
        default: failed = true; return
        }
        let d = sema.decls[Int(choice.decl)]
        if choice.base.isNone, special(d) != .none {
            overload.type = specialType(special(d), loc)
            add(overload)
            require(.bind, type, overload.type, loc)
            return
        }
        let serial = serials, first = set >= 0 ? choices[Int(set)][at].firstSerial : 0
        if first > 0 { serials = first - 1 }
        defer { serials = max(serials, serial) }
        // The base's instance type with what the declaration's context calls its parameters.
        var params: [SwlDecl] = [], args: [SwlType] = []
        var instance = SwlType.none
        var isMeta = false
        if !choice.base.isNone {
            let value = resolved(rvalue(choice.base))
            isMeta = types.kind(value) == .metatype || types.kind(value) == .existentialMetatype
            instance = isMeta ? resolved(types.typeOperand(value, 0)) : value
            var base = instance
            if types.kind(base) == .existential, let me = d.parent.flatMap({ $0.kind == .extension && d.isStatic ? sema.signature(of: $0) : nil }) {
                // `.member` declared in `extension P where Self == S`.
                let concrete = me.reduce(types.param(0, 0))
                if !types.isTypeParameter(concrete) { base = concrete }
            }
            // The value in it is what has the member.
            if types.kind(base) == .existential, types.kind(value) != .metatype, d.isInTypeContext { base = types.opened(base, opening(loc.node)) }
            if d.isInTypeContext {
                if d.nominalParent?.kind != .protocol, types.isTypeParameter(base) || types.kind(base) == .opaque || types.kind(base) == .member || types.kind(base) == .existential || types.kind(base) == .opened && d.nominalParent?.kind == .class { overload.opened = types.kind(base) == .opened ? base : .none; base = superclass(base) }
                if base.isNone { failed = true; return }
                (params, args) = sema.contextSubstitution(of: d.parent!, for: base)
                instance = base
                // Each reference to a member counts these on its own when solutions are ranked.
                if args.contains(where: { hasVariables($0) }) { overload.baseSerial = serials + 1 }
                serials += Int32(args.count)
                // A type can conform only with some arguments: `[T]: P where T: P`.
                if types.kind(base) == .nominal, let proto = d.nominalParent, proto.kind == .protocol, nominal(base)?.kind != .protocol {
                    requireConformance(base, proto, loc)
                    if failed { return }
                }
            }
            overload.base = instance
            if types.kind(instance) == .opened { overload.opened = instance }
        } else if d.parent?.kind != .module, !d.isInTypeContext {
            // Local: the parameters of the functions around it are themselves.
            if let parent = d.parent, !d.kind.isStorage { params = sema.contextParams(of: parent); args = params.map { sema.type(of: $0) } }
        } else if d.isInTypeContext {
            // An operator in a type: any type that is like that.
            params = sema.contextParams(of: d.parent!)
            for (i, p) in params.enumerated() {
                let v = fresh(loc.with(.parameter, -1 - i), .subtype)
                vars[index(v)].param = p.id
                args.append(v)
            }
            instance = d.nominalParent!.kind == .protocol ? args[0] : types.nominal(d.nominalParent!, args)
            overload.base = instance
            if let nominal = d.nominalParent {
                if nominal.kind == .protocol { requireConformance(args[0], nominal, loc) }
                else if let s = sema.signature(of: nominal) { for r in s.requirements { require(r, params, args, loc) } }
            }
        }
        if !d.kind.isStorage || d.kind == .subscript {
            let own = sema.genericParams(of: d)
            for (i, p) in own.enumerated() {
                let v = fresh(loc.with(.parameter, i), .noescape)
                vars[index(v)].param = p.id
                vars[index(v)].options = p.modifiers.contains(.pack) ? [.subtype, .pack] : .subtype
                overload.args.append(v)
            }
            params += own
            args += overload.args
        }
        if first > 0 { serials = max(serials, serial) } else if set >= 0 { choices[Int(set)][at].firstSerial = serial + 1 }
        var t: SwlType
        var isUnwrapped = false
        switch d.kind {
        case _ where d.kind.isType:
            t = sema.memberType(named: d.name, of: instance, from: context) ?? .error
            if !t.isError { t = types.metatype(t) }
        case .variable:
            if let local = localTypes[d.id] {
                t = local
                if isInout(t) { t = lvalue(types.typeOperand(t, 0)) }
                else if !d.modifiers.contains(.let) || isSettable(d, .none, loc.node) { t = lvalue(t) }
            } else {
                t = sema.variableType(of: d)
                if d.modifiers.contains(.weak), object(t) == nil { t = optional(t) }
                if !d.isInTypeContext {
                    if isSettable(d, .none, loc.node) { t = lvalue(t) }
                } else {
                    t = sema.substitute(t, params, args)
                    if isSettable(d, isMeta ? .none : choice.base, loc.node) { t = lvalue(t) }
                }
            }
            isUnwrapped = d.isUnwrapped
        default:
            t = sema.interfaceType(of: d)
            if t.isError { failed = true; return }
            // A memberwise initialiser owns what it is given, but doesn't say so.
            if d.kind == .initializer, d.modifiers.contains(.implicit), types.kind(t) == .function {
                var list = types.functionParams(t)
                for i in list.indices { list[i].flags.remove(.owned) }
                t = types.function(list, result(t), throwing: throwsOperand(t), functionFlags(t))
            }
            if d.kind == .function || d.kind == .initializer || d.kind == .enumElement, types.kind(t) == .function, needsLabels(d, isMeta, loc) {
                // With the labels a call has to have.
                var list = types.functionParams(t)
                for i in list.indices where i < d.labels.count { list[i].label = d.labels[i] }
                t = types.function(list, result(t), throwing: throwsOperand(t), functionFlags(t))
            }
            t = sema.substitute(t, params, args)
            if d.kind == .subscript, isSettable(d, isMeta ? .none : choice.base, loc.node) {
                t = types.function(types.functionParams(t), lvalue(result(t)), throwing: throwsOperand(t), functionFlags(t))
            }
            if d.isImplicitlyUnwrapped { isUnwrapped = true }
            if d.nominalParent?.kind == .protocol, d.kind == .initializer, !instance.isNone, types.kind(t) == .function, result(t) != instance, object(result(t)) == nil, !types.isTypeParameter(instance), types.kind(instance) != .existential, sema.isClassType(instance) {
                t = types.function(types.functionParams(t), instance, throwing: throwsOperand(t), functionFlags(t))
            }
        }
        // `Self` in a class: what the member was asked of. One in the arguments, as in `[Self]`, stays.
        if types.flags(t).contains(.hasDynamicSelf), types.flags(d.kind == .variable ? localTypes[d.id] ?? sema.variableType(of: d) : sema.interfaceType(of: d)).contains(.hasDynamicSelf) {
            let from = body[loc.node].first
            let object = choice.base.isNone ? instance : from >= 0 && body[from].kind == .superRef && selfDecl != nil ? { () -> SwlType in
                let me = selfDecl!.type
                return types.kind(me) == .metatype ? types.typeOperand(me, 0) : me
            }() : { () -> SwlType in
                let v = resolved(rvalue(choice.base))
                return isMeta ? resolved(types.typeOperand(v, 0)) : v
            }()
            if !object.isNone { t = types.transform(t, only: .hasDynamicSelf) { types.kind($0) == .dynamicSelf ? object : nil } }
        }
        if d.kind == .initializer, let nominal = d.nominalParent, nominal.kind == .class, !instance.isNone, types.kind(t) == .function {
            let value = resolved(rvalue(choice.base))
            let made = isMeta ? resolved(types.typeOperand(value, 0)) : value
            t = types.function(types.functionParams(t), object(result(t)) != nil ? optional(made) : made, throwing: throwsOperand(t), functionFlags(t))
        }
        // Outside of the member's use it is closed again.
        if !overload.opened.isNone { t = sema.closed(t); instance = types.closed(instance) }
        if t.isError || types.flags(t).contains(.hasError) { failed = true; return }
        // `S.Index` where that is known to be `Int`.
        if types.flags(t).contains(.hasMember) { t = reduce(t) }
        // A method of an instance, asked of the type: a function of the instance first.
        if isMeta, !d.isStatic, d.kind == .function {
            // `T.method` with a superclass's method takes a T.
            var asked = instance
            if d.nominalParent?.kind == .class, !choice.base.isNone, overload.opened.isNone { asked = resolved(types.typeOperand(resolved(rvalue(choice.base)), 0)) }
            t = types.function([SwlParam(type: asked, flags: selfFlags(d))], t, .escaping)
        }
        for r in ownRequirements(d) {
            if r.kind == .conformance, sema.isSendable(r.proto!) { continue }
            require(r, params, args, loc)
            if failed { return }
        }
        overload.type = t
        if choice.isUnavailable { score.add(.unavailable) }
        if choice.isDisfavored { score.add(.disfavored) }
        if choice.isFallback { score.add(.viaOptional) }
        if !d.kind.isStorage, d.kind != .enumElement, body[loc.node].flags.isDisjoint(with: [.applied, .compound]), loc.part != .constructor, calling(loc.node) < 0 { score.add(.unapplied) }
        add(overload)
        // `T!`: a `T?`, or the value in it. What a function gives is that only where it is called.
        if isUnwrapped, d.kind != .function && d.kind != .initializer || loc.part == .constructor || body[loc.node].flags.contains(.applied) || calling(loc.node) >= 0 {
            if d.kind == .variable {
                let whole = rvalue(t)
                if let inner = object(resolved(whole)) {
                    choices.append([SwlChoice(kind: .type, base: t, isFavored: true), SwlChoice(kind: .type, base: isLValue(t) ? lvalue(inner) : inner)])
                    add(SwlConstraint(kind: .disjunction, a: type, b: .none, loc: loc.with(.optionalPayload), extra: Int32(choices.count - 1)))
                    return
                }
            } else if types.kind(t) == .function {
                let v = fresh(loc.with(.optionalPayload), [.lvalue, .noescape])
                let whole = result(t)
                let bare = isLValue(whole) ? types.typeOperand(whole, 0) : whole
                if let inner = object(resolved(bare)) {
                    choices.append([SwlChoice(kind: .type, base: whole, isFavored: true), SwlChoice(kind: .type, base: isLValue(whole) ? lvalue(inner) : inner)])
                    add(SwlConstraint(kind: .disjunction, a: v, b: .none, loc: loc.with(.optionalPayload), extra: Int32(choices.count - 1)))
                    t = types.function(types.functionParams(t), v, throwing: throwsOperand(t), functionFlags(t))
                }
            }
        }
        require(.bind, type, t, loc)
    }
    func throwsOperand(_ f: SwlType) -> SwlType { SwlType(id: types.operand(f, 1)) }

    /// `f<Int>`: the arguments are those of the overload chosen for `f`.
    func simplifyArguments(_ c: SwlConstraint) -> SwlMatchResult {
        guard let chosen = overload(at: c.loc.node) else {
            return isVariableOrMember(resolved(c.a)) ? .unsolved : .failed
        }
        let count = types.operandCount(c.b)
        guard count <= chosen.args.count else { return .failed }
        for i in 0..<count { require(.bind, chosen.args[i], types.typeOperand(c.b, i), c.loc) }
        return failed ? .failed : .solved
    }
}

extension SwlSema {
    /// A type with nothing in it that was in an existential: `any P` for what is in one, and
    /// for `c` of `associatedtype C: Q; var c: C` in a `P`, `any Q`.
    func closed(_ t: SwlType) -> SwlType {
        if !types.hasOpened(t) { return t }
        return types.closed(types.transform(t) { v in
            switch self.types.kind(v) {
            case .metatype:
                let inner = self.types.typeOperand(v, 0)
                guard self.types.kind(inner) == .member, self.types.hasOpened(inner) else { return nil }
                let known = self.asKnown(inner)
                return self.types.hasOpened(known) ? self.types.make(.existentialMetatype, 0, [self.bound(known).id]) : self.types.metatype(known)
            case .member, .opaque:
                if !self.types.hasOpened(v) { return nil }
                let known = self.asKnown(v)
                return self.types.hasOpened(known) ? self.bound(known) : known
            default: return nil
            }
        })
    }
    /// `T.E` for what was in an `any P<Int>`: Int, if E is what P's `<...>` names.
    private func asKnown(_ t: SwlType) -> SwlType {
        guard types.kind(t) == .member else { return t }
        let out = memberType(decls[Int(types.payload(t))], of: asKnown(types.typeOperand(t, 0)))
        return out.isError ? t : out
    }
    private func bound(_ t: SwlType) -> SwlType {
        guard let (signature, type) = opaqueSignature(t) else { return .error }
        let all = signature.protocols(of: type), list = canonical(all.filter { !isInvertible($0) })
        // Without `Self`: a `C<Self>` is only the superclass of that that doesn't name it.
        var up = superclass(ofOpaque: t)
        while !up.isNone, types.hasOpened(up) { up = superclassType(of: up) }
        if !up.isNone, list.isEmpty { return up }
        var flags: SwlExistentialFlags = []
        if up.isNone, signature.isClass(type), !list.contains(where: { isClassType(types.existential([$0])) }) { flags.insert(.anyObject) }
        if let p = known(names.Copyable), !all.contains(where: { $0 === p }) { flags.insert(.noncopyable) }
        if let p = known(names.Escapable), !all.contains(where: { $0 === p }) { flags.insert(.nonescapable) }
        var members: [(member: SwlType, type: SwlType)] = []
        for p in list {
            for assoc in primaryAssociatedTypes(of: p) {
                // Known by what the existential says (`any P<Int>`), or by the protocols.
                let known = asKnown(member(t, assoc))
                if !known.isError, !types.hasOpened(known) { members.append((member(types.param(0, 0), assoc), known)) }
            }
        }
        return types.existential(list, superclass: up, flags, members: canonical(members))
    }
}
