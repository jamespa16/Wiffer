// Patterns against the type of what they are matched with: which case each names, what
// type each variable gets. After coercePatternToType in lib/Sema's TypeCheckPattern.cpp
// (swl_expr.swift). Swift's solver does this with constraints when the pattern is inside
// a closure; the type of what is matched is known by then, so the answer is the same.

extension SwlExprChecker {
    /// Inside a closure that is still being solved only the variables' types are set,
    /// since that may be undone; the nodes are changed at the end.
    private var isOpen: Bool { isNested && !isFinishing }

    private func failPattern(_ id: Int32, _ message: String) {
        if isOpen { failed = true; if failure == nil { failure = (id, message) } } else { fail(id, message); poison(id); body[id].kind = .anyPattern; body[id].type = .error }
    }

    /// The rewriting at the end, once the type has no variables.
    func finish(pattern id: Int32, _ type: SwlType) {
        let outer = isFinishing
        isFinishing = true
        bind(pattern: id, type)
        isFinishing = outer
    }

    /// The pattern of a `case` that was solved with its `switch` keeps the type that it
    /// says itself: that of `(a, b)` has no labels, whatever the value's are.
    func unlabel(pattern id: Int32) {
        switch body[id].kind {
        case .somePattern:
            unlabel(pattern: body[id].first)
            if !type(id).isError { body[id].type = optional(type(body[id].first)) }
        case .tuplePattern:
            let children = body.children(id)
            for c in children { unlabel(pattern: c) }
            if !type(id).isError { body[id].type = types.tuple(children.map { (type($0), body[$0].label) }) }
        default: break
        }
    }

    /// Checks a pattern against a type and gives its variables theirs.
    func bind(pattern id: Int32, _ given: SwlType) {
        if failed, isOpen { return }
        var type = given
        if !isOpen { body[id].type = type }
        let node = body[id]
        switch node.kind {
        case .namedPattern:
            let d = sema.decls[Int(node.decl)]
            if d.modifiers.contains(.weak), object(type) == nil { type = optional(type); if !isOpen { body[id].type = type } }
            if isOpen {
                if let known = localTypes[d.id], known != type { require(.equal, type, known, SwlLoc(node: id, part: .pattern)) }
                setLocal(d, type)
            } else {
                if d.typeState == .done, !d.type.isNone, d.type != type, !d.type.isError, bound.contains(d.id) {
                    failPattern(id, "pattern variable bound to type '\(sema.shown(type))', expected type '\(sema.shown(d.type))'")
                    return
                }
                bound.insert(d.id)
                settle(d, type)
            }
        case .anyPattern, .error: break
        case .typedPattern:
            var written = node.thrown
            if written.isError || hasUnbound(written) { written = type }
            if !isOpen {
                body[id].type = written
                if !written.isError, object(written) == nil, body[node.first].kind == .namedPattern, sema.decls[Int(body[node.first].decl)].modifiers.contains(.weak) {
                    failPattern(id, "'weak' variable should have optional type '\(sema.shown(written))?'")
                }
            }
            bind(pattern: node.first, written)
        case .tuplePattern:
            let children = body.children(id)
            let elements = types.kind(type) == .tuple ? types.tupleElements(type) : []
            guard types.kind(type) == .tuple, elements.count == children.count else {
                if children.count == 1 {
                    if !body[children[0]].label.isEmpty, !type.isError { failPattern(id, "tuple pattern cannot match values of the non-tuple type '\(sema.shown(type))'"); return }
                    // Sometimes a bracket is just a bracket.
                    if !isOpen { body.replace(id, with: children[0]) }
                    bind(pattern: isOpen ? children[0] : id, type)
                    return
                }
                if type.isError { for c in children { bind(pattern: c, .error) }; return }
                failPattern(id, "tuple pattern has the wrong length for tuple type '\(sema.shown(type))'")
                return
            }
            for (c, e) in zip(children, elements) {
                let label = body[c].label
                if !label.isEmpty, label != e.label { failPattern(c, "tuple pattern element label '\(types.text(label))' must be '\(types.text(e.label))'"); return }
                bind(pattern: c, e.type)
            }
        case .somePattern:
            guard let inner = object(type) else {
                if type.isError { return bind(pattern: node.first, .error) }
                failPattern(id, "'?' pattern cannot match values of type '\(sema.shown(type))'")
                return
            }
            bind(pattern: node.first, inner)
        case .enumPattern: bind(element: id, type)
        case .isPattern:
            let to = node.thrown
            if !isOpen, !to.isError, !type.isError {
                // `?` around it, as many as the value has more than the type.
                var levels: [SwlType] = [], at = type, wanted = 0, bare = to
                while let next = object(at) { levels.append(at); at = next }
                while let next = object(bare) { bare = next; wanted += 1 }
                let isWhole = castsWhole(type, to) && (node.first < 0 || castKind(at, to) == .value) && castKind(type, to) == .value
                if levels.count > wanted, !isWhole {
                    var place = id
                    let inner = object(levels[levels.count - wanted - 1])!
                    for level in levels.prefix(levels.count - wanted) { place = body.wrap(place, .somePattern, level) }
                    body[place].type = inner
                    body[place].value = castKind(inner, to).rawValue
                    if body[place].first >= 0 { bind(pattern: body[place].first, to) }
                    return
                }
            }
            if !isOpen {
                body[id].value = castKind(type, to).rawValue
                if to.isError { return }
            }
            if node.first >= 0 { bind(pattern: node.first, to) }
        case .exprPattern:
            let match = comparison(in: id)
            var value = body.child(match, 1)
            // `nil` has to be there itself, `true` can be behind a `try` or an `unsafe`.
            let isNil = body[value].kind == .nilLiteral && match == node.first
            while [.paren, .tryExpr, .unsafeExpr, .dotSelf].contains(body[value].kind) { value = body[value].first }
            if !isOpen, body[match].kind == .binary || body[match].kind == .call {
                if isNil, object(type) != nil, let none = optionalDecl?.memberTable[types.name("none")]?.first(where: { $0.kind == .enumElement }) {
                    body[id].kind = .enumPattern
                    body[id].decl = none.id
                    body[id].first = -1
                    body[id].subs = types.make(.pack, 0, [object(type)!.id])
                    return
                }
                if body[value].kind == .booleanLiteral, withoutOptionals(type) == boolType {
                    body[id].kind = .boolPattern
                    body[id].value = body.texts[Int(body[value].value)] == "true" ? 1 : 0
                    body[id].first = -1
                    var at = type, place = id
                    var levels: [SwlType] = []
                    while let next = object(at) { levels.append(at); at = next }
                    body[id].type = boolType
                    for level in levels { place = body.wrap(place, .somePattern, level) }
                    return
                }
            } else if isOpen, isNil && object(type) != nil || body[value].kind == .booleanLiteral && withoutOptionals(type) == boolType { return }
            let subject = body.child(match, 2)
            // `case nil` for what isn't optional was converted when it was solved.
            if body[subject].kind == .matchVariable { body[subject].type = type }
            let target = SwlGoal(node: node.first, wanted: boolType, purpose: .condition)
            // Done already where the pattern said what the value is.
            if isNestedTarget(node.first) { return }
            if isOpen { solveNested(target) } else { pendingMatches.append(target) }
        default: break
        }
    }
    /// The `value ~= $match` of an expression pattern.
    func comparison(in pattern: Int32) -> Int32 {
        let id = body[pattern].first
        return body[id].kind == .unsafeExpr ? body[id].first : id
    }
    private func isNestedTarget(_ node: Int32) -> Bool { targets.contains { $0.node == node } }
    func hasUnbound(_ t: SwlType) -> Bool { types.contains(t) { self.isUnbound($0) } }

    private func bind(element id: Int32, _ type: SwlType) {
        let node = body[id]
        if type.isError { if node.first >= 0 { bind(pattern: node.first, .error) }; return }
        let name = SwlName(id: node.value)
        func find(_ t: SwlType) -> SwlDecl? {
            guard let d = nominal(t), d.kind == .enum else { return nil }
            return (d.memberTable[name] ?? []).first { $0.kind == .enumElement }
        }
        var element: SwlDecl?
        var whole = type
        var wraps: [SwlType] = []
        if node.decl >= 0 {
            let d = sema.decls[Int(node.decl)]
            // `E.a` is only a case of an E, not of an `E?` (unlike `.a`), or of an existential
            // that can hold one.
            let isUnbound = hasUnbound(node.thrown)
            func ambiguous() { failPattern(id, "generic enum type '\(sema.shown(node.thrown))' is ambiguous without explicit generic parameters when matching value of type '\(sema.shown(type))'") }
            if nominal(whole) === d.nominalParent {
                // `E.a` for an `E<Int>`, but not `Outer.E.a` for an `Outer<Int>.E`, nor `E<E>.a`.
                if isUnbound, types.operandCount(node.thrown) > 0 || d.nominalParent.map({ sema.genericParams(of: $0).count != sema.contextParams(of: $0).count }) != false { ambiguous(); return }
                if writtenParents.contains(id), !isUnbound, node.thrown != whole { failPattern(id, "pattern of type '\(sema.shown(node.thrown))' cannot match '\(sema.shown(type))'"); return }
                element = d
            } else if types.kind(type) == .existential {
                if isUnbound { ambiguous(); return }
                let isOther = types.existentialMembers(type).contains { m in
                    let mine = sema.memberType(sema.decls[Int(types.payload(m.member))], of: node.thrown)
                    return !mine.isError && mine != m.type
                }
                if isOther || !fits(node.thrown, existential: type), type != types.existential([], .anyObject) { failPattern(id, "pattern of type '\(sema.shown(node.thrown))' cannot match '\(sema.shown(type))'"); return }
                // Matched after a cast.
                if isOpen { bind(element: id, node.thrown); return }
                let inner = body.wrap(id, .isPattern, type)
                body[id].thrown = node.thrown
                body[id].value = castKind(type, node.thrown).rawValue
                body[inner].type = node.thrown
                bind(element: inner, node.thrown)
                return
            } else { failPattern(id, "pattern of type '\(sema.shown(node.thrown))' cannot match '\(sema.shown(type))'"); return }
        } else {
            element = find(whole)
            while element == nil, let next = object(whole) {
                wraps.append(whole)
                whole = next
                element = find(whole)
            }
        }
        guard let element else {
            // Not a case: a value to compare with.
            guard let source = patternSources[id], node.first < 0 || !containsVariable(node.first) else {
                failPattern(id, "type '\(sema.shown(type))' has no member '\(types.text(name))'")
                return
            }
            let made: Int32
            if let known = remade[id] { made = known } else {
                let savedScopes = scopes, savedClosure = closure
                scopes = source.scopes
                closure = source.closure
                made = make(matching: source.expr)
                scopes = savedScopes
                closure = savedClosure
                remade[id] = made
            }
            if isOpen { bind(pattern: made, type); return }
            body.replace(id, with: made)
            bind(pattern: id, type)
            return
        }
        let context = sema.contextSubstitution(of: element.parent!, for: whole)
        let payload = sema.params(of: element).map { (type: sema.substitute($0.type, context.params, context.args), label: $0.label) }
        var sub = node.first
        if sub >= 0, !sema.hasPayload(element) { failPattern(id, "enum element '\(types.text(name))' has no associated values"); return }
        if !isOpen {
            var place = id
            for level in wraps { place = body.wrap(place, .somePattern, level) }
            body[place].type = whole
            body[place].decl = element.id
            body[place].subs = context.args.isEmpty ? .none : types.make(.pack, 0, context.args.map(\.id))
            if sub < 0, sema.hasPayload(element) {
                let any = payload.map { p -> Int32 in let c = body.add(.anyPattern, at: place, [], type: p.type); return c }
                if any.count == 1, !payload[0].label.isEmpty { body[any[0]].label = payload[0].label }
                sub = any.count == 1 && payload[0].label.isEmpty ? any[0] : any.count == 1 ? body.add(.tuplePattern, at: place, any, type: payload[0].type) : body.add(.tuplePattern, at: place, any, type: types.tuple(payload.map { ($0.type, $0.label) }))
                body.setChildren(place, [sub])
                return
            }
        }
        guard sub >= 0 else { return }
        if payload.count == 1 {
            if body[sub].kind == .tuplePattern, types.kind(payload[0].type) != .tuple || body.children(sub).count == 1 || !payload[0].label.isEmpty {
                // `.a(x: let y)`
                let only = body.children(sub)
                guard only.count == 1 else { failPattern(sub, "tuple pattern has the wrong length for enum element '\(types.text(name))'"); return }
                if payload[0].label.isEmpty, !isOpen {
                    // Only a bracket.
                    body.replace(sub, with: only[0])
                    bind(pattern: sub, payload[0].type)
                    return
                }
                if !payload[0].label.isEmpty, !body[only[0]].label.isEmpty, body[only[0]].label != payload[0].label { failPattern(sub, "tuple pattern element label '\(types.text(body[only[0]].label))' must be '\(types.text(payload[0].label))'"); return }
                if !isOpen { body[sub].type = payload[0].type }
                bind(pattern: only[0], payload[0].type)
                return
            }
            if !isOpen, !payload[0].label.isEmpty {
                // `.a(let y)` of a `case a(x: Int)`: a tuple of one element, which has the label.
                sub = body.wrap(sub, .tuplePattern, payload[0].type)
                body[sub].label = payload[0].label
            }
            bind(pattern: sub, payload[0].type)
            return
        }
        bind(pattern: sub, types.tuple(payload.map { ($0.type, $0.label) }))
    }
    private func containsVariable(_ id: Int32) -> Bool {
        body[id].kind == .namedPattern || body.children(id).contains { containsVariable($0) }
    }
}
