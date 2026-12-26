// Key paths: `\A.b[0]?.c`, as a KeyPath or as a function, and `x[keyPath: k]`. After
// visitKeyPathExpr and simplifyKeyPathConstraint in lib/Sema (swl_expr.swift).
//
// A `keyPath` node has a child for each component, whose type is what the path gives up
// to there. Of a function there is an autoclosure `{ $0[keyPath: $kp$] }`, with the key
// path as the value of `$kp$` in its capture list.

extension SwlExprChecker {
    /// 0: AnyKeyPath, 1: PartialKeyPath, 2: KeyPath, 3: WritableKeyPath, 4: ReferenceWritableKeyPath.
    func keyPathKind(_ t: SwlType) -> Int? {
        guard let d = nominal(t), d.kind == .class else { return nil }
        return keyPathDecls.firstIndex { $0 === d }
    }
    private func keyPathType(_ kind: Int, _ root: SwlType, _ value: SwlType) -> SwlType {
        keyPathDecls[kind].map { types.nominal($0, [root, value]) } ?? .error
    }

    // MARK: Nodes

    /// `\[()].x`: swiftc reads a key path's root as an expression first, and there `()` is a
    /// value. As a function's parameters or result, or in `<...>`, it is a type.
    private func hasEmptyTuple(_ root: TypeSyntax) -> Bool {
        var stack = [root]
        while let t = stack.popLast() {
            if let array = t.as(ArrayTypeSyntax.self) { stack.append(array.element) }
            else if let dictionary = t.as(DictionaryTypeSyntax.self) { stack.append(dictionary.key); stack.append(dictionary.value) }
            else if let optional = t.as(OptionalTypeSyntax.self) { stack.append(optional.wrappedType) }
            else if let tuple = t.as(TupleTypeSyntax.self) {
                if tuple.elements.isEmpty { return true }
                for element in tuple.elements { stack.append(element.type) }
            } else if let function = t.as(FunctionTypeSyntax.self) {
                for parameter in function.parameters { stack.append(parameter.type) }
                let result = function.returnClause.type
                if result.as(TupleTypeSyntax.self)?.elements.isEmpty != true { stack.append(result) }
            }
        }
        return false
    }

    func make(keyPath e: KeyPathExprSyntax) -> Int32 {
        let id = body.add(.keyPath, span(e))
        if let root = e.root, hasEmptyTuple(root) { return error(e, "invalid component of Swift key path") }
        var written = e.root.map { sema.resolve($0, typeScope) }
        if written?.isError == true { hasErrors = true; return error(e, "the key path's root has no valid type") }
        var list: [Int32] = []
        for item in e.components {
            switch item.component {
            case .property(let p):
                if p.genericArgumentClause == nil, p.declName.argumentNames == nil {
                    let name = p.declName.baseName
                    // `\Outer.Inner.x`
                    if list.isEmpty, let root = written, types.kind(root) == .nominal, case .identifier = name.tokenKind,
                       let inner = sema.memberType(named: sema.name(name), of: root, from: context), !inner.isError { written = inner; continue }
                    let isSelf = name.tokenKind == .keyword(.self)
                    let one = body.add(isSelf ? .keyPathSelf : .keyPathMember, span(p))
                    if !isSelf { body[one].value = sema.name(name).id }
                    list.append(one)
                } else { return error(p, "key path cannot refer to a function") }
            case .subscript(let s):
                let (args, _) = arguments(s.arguments, nil, MultipleTrailingClosureElementListSyntax([]))
                // As a subscript has its base.
                list.append(body.add(.keyPathSubscript, span(s), [body.add(.keyPathSelf, SwlRange(span(s).start, span(s).start))] + args))
            case .optional(let o): list.append(body.add(o.questionOrExclamationMark.tokenKind == .exclamationMark ? .keyPathForce : .keyPathChain, span(o)))
            default: return error(item, "key path cannot refer to a method")
            }
        }
        if list.isEmpty { return error(e, "expected a component in the key path") }
        body.setChildren(id, list)
        body[id].subs = written ?? .none
        // Two that only have a type, until there is a solution: the root and the value.
        body[id].value = body.add(.keyPathSelf, at: id)
        _ = body.add(.keyPathSelf, at: id)
        return id
    }

    // MARK: Constraints

    func generated(keyPath id: Int32) -> SwlType {
        let loc = SwlLoc(node: id)
        guard keyPathDecls.allSatisfy({ $0 != nil }) else { fail(id, "key paths need the standard library"); failed = true; isReported = true; return .error }
        let root = fresh(loc.with(.keyPathRoot), .noescape)
        if !body[id].subs.isNone { require(.subtype, openUnbounds(in: body[id].subs, loc), root, loc.with(.keyPathRoot)) }
        // As a place until something says otherwise.
        var base = lvalue(root), known: [SwlType] = [], isChain = false
        for one in body.children(id) {
            if failed { return .error }
            let at = SwlLoc(node: one)
            switch body[one].kind {
            case .keyPathMember:
                let v = fresh(at.with(.member), [.lvalue, .noescape])
                add(SwlConstraint(kind: .member, a: base, b: v, loc: at.with(.member), name: SwlName(id: body[one].value)), active: true)
                simplifyAll()
                base = v
            case .keyPathSubscript: base = subscripted(one, of: base)
            case .keyPathChain, .keyPathForce:
                if body[one].kind == .keyPathChain {
                    isChain = true
                    let v = fresh(at.with(.result), .noescape)
                    known.append(v)
                    require(.equal, base, v, at)
                    base = v
                }
                let v = fresh(at.with(.optionalPayload), [.lvalue, .noescape])
                add(SwlConstraint(kind: .optionalObject, a: base, b: v, loc: at), active: true)
                base = v
            default: break
            }
            known.append(base)
            set(one, base)
        }
        if failed { return .error }
        if isChain {
            let v = fresh(loc, .noescape)
            known.append(v)
            require(.conversion, base, optional(v), loc.with(.keyPathValue))
            base = optional(v)
        }
        let value = fresh(loc.with(.keyPathValue), .noescape)
        require(.equal, base, value, loc.with(.keyPathValue))
        _ = set(body[id].value, root)
        _ = set(body[id].value + 1, value)
        let out = fresh(loc.with(.keyPathType), .noescape)
        add(SwlConstraint(kind: .keyPath, a: out, b: types.tuple(([root, value] + known).map { ($0, .empty) }), loc: loc), active: true)
        add(SwlConstraint(kind: .fallback, a: out, b: keyPathType(2, root, value), loc: loc))
        simplifyAll()
        return failed ? .error : out
    }

    /// The type of the path and what is known of its ends.
    func simplifyKeyPath(_ c: SwlConstraint) -> SwlMatchResult {
        let whole = resolvedValue(c.a)
        if isVariableOrMember(whole) { return .unsolved }
        let root = types.typeOperand(c.b, 0), value = types.typeOperand(c.b, 2)
        if types.kind(whole) == .function {
            score.add(.functionConversion)
            let thrown = throwsOperand(whole)
            if !thrown.isNone, isVariableOrMember(resolved(thrown)) { require(.equal, thrown, types.never, c.loc) }
            let params = types.functionParams(whole)
            guard params.count == 1, !failed else { return .failed }
            var given = params[0].type
            if params[0].flags.contains(.variadic) { given = arrayDecl.map { types.nominal($0, [given]) } ?? .error }
            func function(_ from: SwlType, _ to: SwlType) -> SwlType { types.function([SwlParam(type: from)], to, throwing: thrown, functionFlags(whole)) }
            return later(.conversion, function(root, value), function(given, result(whole)), c.loc)
        }
        guard let kind = keyPathKind(whole) else { return .failed }
        if kind < 2 { return .solved }
        require(.bind, root, argument(whole, 0), c.loc.with(.keyPathRoot))
        return later(.bind, value, argument(whole, 1), c.loc.with(.keyPathValue))
    }

    /// `a[keyPath: k]`: what it gives can be changed if `k` and, for a value, `a` can.
    func simplifyKeyPathApplication(_ c: SwlConstraint) -> SwlMatchResult {
        var path = resolvedValue(c.a)
        if isVariableOrMember(path) { return .unsolved }
        if types.isTypeParameter(path) || types.kind(path) == .existential { path = superclass(path) }
        guard !path.isNone, let kind = keyPathKind(path) else { return .failed }
        let root = resolved(types.typeOperand(c.b, 0)), value = resolved(types.typeOperand(c.b, 2))
        let any = types.existential([])
        if kind == 0 { return later(.bind, optional(any), value, c.loc) }
        let start = argument(path, 0)
        if kind == 1 {
            require(.conversion, root, start, c.loc.with(.keyPathRoot))
            return later(.bind, any, value, c.loc)
        }
        let end = argument(path, 1), isPlace = isLValue(value) || isVariableOrMember(value)
        var isReadOnly = kind == 2
        if kind == 3, !isVariableOrMember(resolved(start)), isLikelyExact(rvalue(root), resolved(start)) == false { isReadOnly = true }
        require(kind == 3 && !isReadOnly ? .equal : .conversion, root, start, c.loc.with(.keyPathRoot))
        if failed { return .failed }
        if isReadOnly || !isPlace { return later(.bind, end, value, c.loc) }
        if kind == 4 || isLValue(root) { return later(.bind, lvalue(end), value, c.loc) }
        if isVariableOrMember(root) {
            require(.equal, end, value, c.loc)
            return failed ? .failed : .unsolved
        }
        return later(.bind, end, value, c.loc)
    }
    /// The overload that every type has beside its subscripts.
    func isKeyPathSubscript(_ node: Int32) -> Bool {
        guard body[node].kind == .subscriptRef else { return false }
        let children = body.children(node)
        return children.count == 2 && types.text(body[children[1]].label) == "keyPath"
    }
    func keyPathSubscript(_ base: SwlType, _ loc: SwlLoc) -> SwlType {
        let index = fresh(loc.with(.keyPathIndex), []), element = fresh(loc.with(.keyPathValue), [.lvalue, .noescape])
        // The root of a path that is written there.
        let path = body.child(loc.node, 1)
        if body[path].kind == .keyPath, let c = constraints.last(where: { $0.kind == .keyPath && $0.loc.node == path }) {
            require(.subtype, rvalue(base), types.typeOperand(c.b, 0), loc)
        }
        add(SwlConstraint(kind: .keyPathApplication, a: index, b: types.tuple([(base, .empty), (element, .empty)]), loc: loc), active: true)
        return types.function([SwlParam(type: index, label: types.name("keyPath"))], element, .escaping)
    }

    // MARK: Bindings

    func isKeyPath(_ s: SwlBindingSet) -> Bool { vars[s.variable].loc.part == .keyPathType }

    /// How much a path lets change, as `keyPathKind`; nil while a component isn't chosen.
    private func capability(_ id: Int32) -> Int? {
        var out = 3, isChain = false
        for one in body.children(id) {
            switch body[one].kind {
            case .keyPathMember, .keyPathSubscript:
                guard let o = overload(at: one) else { return nil }
                guard let d = overloadDecl(o.choice), d.kind.isStorage else { continue }
                if !isSettable(d, .none, one) { out = 2 } else if !hasMutatingSetter(d) { out = 4 }
            case .keyPathChain: isChain = true
            default: break
            }
        }
        return isChain ? 2 : out
    }
    /// What a path's type can be, once it is known what is in the path. False before.
    func finalize(keyPath s: inout SwlBindingSet) -> Bool {
        let id = vars[s.variable].loc.node
        guard var kind = capability(id), let c = constraints.last(where: { $0.kind == .keyPath && $0.loc.node == id }) else { return false }
        var new: [SwlBinding] = []
        for var b in s.bindings {
            b.type = withoutOptionals(b.type)
            if types.kind(b.type) == .function { new.append(b); kind = 2 } else if let known = keyPathKind(b.type), known < 3 { kind = 2 }
        }
        if new.isEmpty {
            new = [SwlBinding(type: keyPathType(kind, types.typeOperand(c.b, 0), types.typeOperand(c.b, 2)), kind: .fallback, source: -1)]
        }
        s.bindings = new
        s.defaults = []
        return true
    }
    /// The root of a path from the type that is wanted of the path.
    func inferRoot(_ s: inout SwlBindingSet, _ sets: [SwlBindingSet], _ place: SwlPlaces) {
        let id = vars[s.variable].loc.node
        guard let c = constraints.last(where: { $0.kind == .keyPath && $0.loc.node == id }) else { return }
        let path = resolved(c.a)
        guard isVariable(path), let i = place[index(path)] else { return }
        var list = sets[i].bindings
        if list.isEmpty, sets[i].subtypeOf.count == 1, let up = place[sets[i].subtypeOf[0].variable] {
            list = sets[up].bindings.filter { $0.kind == .exact || $0.kind == .supertypes }
        }
        for b in list {
            let type = withoutOptionals(b.type)
            var root = SwlType.none, kind = SwlBinding.Kind.exact
            if let known = keyPathKind(type) { if known == 0 { continue }; root = argument(type, 0) }
            else if types.kind(type) == .function, types.functionParams(type).count == 1 {
                root = types.functionParams(type)[0].type
                kind = b.kind == .subtypes ? .supertypes : b.kind == .supertypes ? .subtypes : b.kind
            } else { continue }
            // `S.Element` of an `S` that isn't known yet is no type to try.
            if isVariableOrMember(root), !isVariable(root) { continue }
            guard isVariable(root) else { add(SwlBinding(type: root, kind: kind, source: b.source), to: &s); continue }
            guard let j = place[index(resolved(root))], !sets[j].isDelayed else { continue }
            for other in sets[j].bindings {
                if other.kind == .exact { add(SwlBinding(type: other.type, kind: kind, source: other.source), to: &s) }
                else if kind == .exact || kind == other.kind { add(other, to: &s) }
            }
            s.hasAdjacent = true
        }
    }

    // MARK: What is wrong with one

    /// Goes through the components from a root that is written or wanted.
    func explain(keyPath id: Int32, _ written: SwlType, _ wanted: SwlType) -> Bool {
        var root = written, end = SwlType.none
        let isFunction = !wanted.isNone && types.kind(wanted) == .function
        if isFunction {
            let params = types.functionParams(wanted)
            guard params.count == 1 else { fail(id, "cannot convert key path literal to '\(shown(wanted))', expected single-parameter function type '(_) -> _'"); return true }
            if root.isNone { root = params[0].type }
            end = result(wanted)
        } else if !wanted.isNone, let kind = keyPathKind(wanted), kind > 0 {
            if root.isNone { root = argument(wanted, 0) }
            if kind > 1 { end = argument(wanted, 1) }
        }
        if root.isNone || root.isError || isVariableOrMember(root) {
            fail(id, "cannot infer key path type from context; consider explicitly specifying a root type")
            return true
        }
        root = rvalue(root)
        var type = root, mutability = 3
        for one in body.children(id) {
            switch body[one].kind {
            case .keyPathMember:
                let name = SwlName(id: body[one].value)
                if types.kind(type) == .tuple {
                    let elements = types.tupleElements(type)
                    guard let i = elements.firstIndex(where: { $0.label == name && !name.isEmpty }) ?? Int(types.text(name)), i >= 0, i < elements.count else { fail(one, "value of type '\(shown(type))' has no member '\(types.text(name))'"); return true }
                    type = elements[i].type
                    continue
                }
                let found = members(name, of: type)
                guard let d = found.first(where: { $0.kind.isStorage && !$0.isStatic }) ?? found.first else { fail(one, "value of type '\(shown(type))' has no member '\(types.text(name))'"); return true }
                if d.isStatic || d.kind == .enumElement || d.kind.isType { fail(one, "static member '\(types.text(name))' cannot be used on instance of type '\(shown(type))'"); return true }
                guard d.kind.isStorage else { fail(one, "key path cannot refer to instance method '\(sema.fullName(d))'"); return true }
                if hasMutatingGetter(d) { fail(one, "key path cannot refer to '\(types.text(name))', which has a mutating getter"); return true }
                if !isSettable(d, .none, one) { mutability = 2 } else if !hasMutatingSetter(d) { mutability = 4 }
                guard types.kind(type) == .nominal, let parent = d.parent else { return false }
                let (params, args) = sema.contextSubstitution(of: parent, for: type)
                type = reduce(sema.substitute(sema.variableType(of: d), params, args))
            case .keyPathForce, .keyPathChain:
                guard let inner = object(type) else { fail(one, "cannot use optional chaining on non-optional value of type '\(shown(type))'"); return true }
                if body[one].kind == .keyPathChain { return false }
                type = inner
            case .keyPathSelf: break
            default: return false
            }
        }
        if types.kind(type) == .error || wanted.isNone || hasVariables(wanted) { return false }
        if !isFunction, keyPathKind(wanted) == nil { fail(id, "cannot convert key path type '\(shown(keyPathType(mutability, root, type)))' to contextual type '\(shown(wanted))'"); return true }
        if end.isNone || end.isError { return false }
        if isFunction { fail(id, "key path value type '\(shown(type))' cannot be converted to contextual type '\(shown(end))'"); return true }
        if type == end, let kind = keyPathKind(wanted), mutability < kind { fail(id, "cannot convert key path type '\(shown(keyPathType(mutability, root, type)))' to contextual type '\(shown(wanted))'"); return true }
        fail(id, "cannot convert value of type '\(shown(keyPathType(mutability, root, type)))' to expected type '\(shown(wanted))'")
        return true
    }

    // MARK: The tree

    func applied(keyPath id: Int32) -> Int32 {
        let type = body[id].type
        let root = rvalue(self.type(body[id].value)), leaf = rvalue(self.type(body[id].value + 1))
        body[id].subs = .none
        body[id].value = -1
        var list = body.children(id), isChain = false, end = SwlType.none
        for one in list {
            switch body[one].kind {
            case .keyPathMember, .keyPathSubscript:
                guard let o = overload(at: one) else { return fail(internal: one, "no component was chosen") }
                if o.choice.kind == .tupleElement {
                    body[one].kind = .keyPathTuple
                    body[one].value = o.choice.decl
                } else {
                    let d = sema.decls[Int(o.choice.decl)]
                    guard d.kind.isStorage else { fail(one, "key path cannot refer to instance method '\(sema.fullName(d))'"); return id }
                    if d.accessors.contains(where: { $0.accessorKind == .get && $0.modifiers.contains(.throwing) }) { fail(one, "cannot form key path to '\(types.text(d.name))', which can throw") }
                    if hasMutatingGetter(d) { fail(one, "key path cannot refer to '\(types.text(d.name))', which has a mutating getter") }
                    body[one].value = -1
                    if d.kind == .subscript {
                        let list = arguments(one, Array(body.children(one).dropFirst()), o.type, o)
                        body.setChildren(one, list)
                        if let hashable = sema.known("Hashable") {
                            for index in list {
                                let t = rvalue(self.type(index))
                                if !t.isError, !conforms(t, hashable) { fail(index, "subscript index of type '\(sema.shown(t))' in a key path must be Hashable") }
                            }
                        }
                    }
                    body[one].decl = d.id
                    // Nothing is opened here: `Self` is `any P` itself.
                    body[one].subs = types.closed(substitutions(o, d))
                }
            case .keyPathChain: isChain = true
            default: break
            }
            end = rvalue(self.type(one))
            body[one].type = end
            if !isCopyable(end) { fail(one, "key path cannot refer to noncopyable type '\(sema.shown(end))'") }
        }
        if !isCopyable(root) { fail(id, "key path cannot refer to noncopyable type '\(sema.shown(root))'") }
        let kind = types.kind(type)
        if isChain, end != leaf {
            end = leaf
            let wrap = make(.keyPathWrap, [], end, at: id)
            list.append(wrap)
            body.setChildren(id, list)
        }
        guard kind == .function else { return id }
        // `{ [$kp$ = \A.b] in $0[keyPath: $kp$] }`
        let params = types.functionParams(type)
        guard params.count == 1 else { return fail(internal: id, "the function has more than one parameter") }
        let path = body.add(.none, at: id)
        body[path] = body[id]
        body[path].type = keyPathType(2, root, end)
        let holder = makeLocal(types.name("$kp$"), Int(body[id].start), isLet: true, isWritten: false)
        holder.type = body[path].type
        let param = makeLocal(types.name("$0"), Int(body[id].start), isLet: true, isWritten: false)
        param.type = root
        let made = thunk([param], types.function([SwlParam(type: root)], end, .escaping), at: id) { refs in
            let use = make(.declRef, [], holder.type, at: id)
            body[use].decl = holder.id
            for ref in [use, refs[0]] where ref >= 0 { body[ref].start = body[id].start; body[ref].end = body[id].start }
            return make(.keyPathApplication, [refs[0], use], end, at: id)
        }
        body.closures[Int(body[made].value)].captureList = [(holder, path)]
        body.closures[Int(body[made].value)].captures.append(holder)
        return coerce(made, type)
    }

    func applied(keyPathSubscript id: Int32, _ o: SwlOverload, _ parts: [Int32]) -> Int32 {
        var path = rvalue(node: parts[1]), base = parts[0]
        var type = types.functionParams(o.type).first?.type ?? .error
        if types.isTypeParameter(type) || types.kind(type) == .existential { type = superclass(type) }
        guard let kind = keyPathKind(type) else { return fail(internal: id, "'\(sema.shown(type))' is no key path") }
        // That any path is an AnyKeyPath doesn't make every path one for this value.
        let written = self.type(path)
        if kind == 0, written != type, !written.isError { fail(base, "key path of type '\(sema.shown(written))' cannot be applied to a base of type '\(sema.shown(rvalue(self.type(base))))'") }
        path = coerce(path, type)
        var out = types.existential([])
        if kind == 0 { out = optional(out); base = rvalue(node: base) } else {
            if argument(type, 0) != rvalue(self.type(base)) { base = coerce(base, argument(type, 0)) }
            if kind != 3 { base = rvalue(node: base) }
            if kind > 1 { out = argument(type, 1) }
            if kind == 4 || kind == 3 && isLValue(self.type(base)) { out = lvalue(out) }
        }
        body[path].label = .empty
        body[id].kind = .keyPathApplication
        body[id].value = -1
        body[id].type = out
        body.setChildren(id, [base, path])
        return id
    }
}
