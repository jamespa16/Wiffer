// What several types have in common: the least type that all convert to, and the greatest
// that converts to all. Port of subtypeJoin and subtypeMeet in upstream's Subtyping.cpp and
// of BindingSet::computeJoinsAndMeets, with what they leave out or do in an odd order: which
// `T` there is for `f(1, x)` and `[a, b]` depends on it.

struct SwlJoin: Hashable {
    let op: SwlExprChecker.Operation
    let a: SwlType, b: SwlType
}

extension SwlExprChecker {
    enum Operation { case join, meet }

    /// `any Any` for a join and `Never` for a meet, with `failed`, if there is nothing better;
    /// nil if it can't be said.
    ///
    /// How deep it calls itself is bounded by `SwlTypes.maxDepth` (120): `SwlTypes.make` makes
    /// no type that is deeper, whether written or put together by the solver, and gives an
    /// error for it. How often is bounded by `maxWork`, since a type can have `maxSize` parts
    /// and there can be many of them.
    func combine(_ op: Operation, _ a: SwlType, _ b: SwlType, _ failed: inout Bool) -> SwlType? {
        if a == b { return a }
        work += 1
        if work > sema.workLimit { return nil }
        var a = a, b = b, ka = behavior(a), kb = behavior(b)
        if ka == .unknown || kb == .unknown { return nil }
        func fail() -> SwlType { failed = true; return op == .join ? types.existential([]) : types.never }
        func either(_ kind: SwlBehavior) -> Bool {
            if ka == kind { return true }
            guard kb == kind else { return false }
            swap(&a, &b)
            swap(&ka, &kb)
            return true
        }
        if ka == kb {
            switch ka {
            case .none, .string, .anyHashable, .double, .unknown:
                return isLikelyExact(a, b) == false ? fail() : hasVariables(a) ? b : a
            case .lvalue, .inout:
                return isLikelyExact(argument(a, 0), argument(b, 0)) == false ? fail() : hasVariables(a) ? b : a
            case .pointer: return fail()
            case .class: return combineClasses(op, a, b) ?? fail()
            case .array, .set, .optional:
                return combine(op, argument(a, 0), argument(b, 0), &failed).map { types.nominal(decl(a), [$0]) }
            case .dictionary:
                guard let k = combine(op, argument(a, 0), argument(b, 0), &failed), let v = combine(op, argument(a, 1), argument(b, 1), &failed) else { return nil }
                return types.nominal(decl(a), [k, v])
            case .tuple:
                // Once for `(a, a)` of `(b, b)` of ..., which has few types and very many elements.
                let key = SwlJoin(op: op, a: a, b: b)
                if let known = joined[key] { failed = failed || known.hasFailed; return known.type }
                let x = types.tupleElements(a), y = types.tupleElements(b)
                guard x.count == y.count else { return fail() }
                var isBad = false
                let hasLabels = x.contains { !$0.label.isEmpty } && y.contains { !$0.label.isEmpty }
                var out: [(type: SwlType, label: SwlName)] = []
                for (p, q) in zip(x, y) {
                    guard let t = combine(op, p.type, q.type, &isBad) else { return nil }
                    out.append((t, hasLabels ? p.label : .empty))
                }
                let whole = types.tuple(out)
                joined[key] = (whole, isBad)
                failed = failed || isBad
                return whole
            case .function: return combineFunctions(op, a, b, &failed)
            case .metatype:
                let x = argument(a, 0), y = argument(b, 0)
                func isCovariant(_ t: SwlType) -> Bool { behavior(t) == .class || types.isTypeParameter(t) || types.kind(t) == .opened || types.kind(t) == .opaque || types.kind(t) == .member }
                guard let t = isCovariant(x) && isCovariant(y) ? combine(op, x, y, &failed) : fail() else { return nil }
                return types.make(types.kind(t) == .existential ? .existentialMetatype : .metatype, 0, [t.id])
            case .existential: return combineConstraints(op, a, b) ?? fail()
            case .existentialMetatype:
                guard let t = combineConstraints(op, argument(a, 0), argument(b, 0)) else { return fail() }
                return types.make(types.kind(t) == .existential ? .existentialMetatype : .metatype, 0, [t.id])
            }
        }
        if either(.lvalue) {
            let value = combine(op, argument(a, 0), b, &failed)
            if op == .join { return value }
            guard let value else { return nil }
            return isLikelyExact(argument(a, 0), value) == false ? fail() : a
        }
        if either(.class), kb == .none, types.isTypeParameter(b) || types.kind(b) == .opened || types.kind(b) == .opaque {
            if op == .meet { return isSubclass(b, a) ? b : fail() }
            let up = superclass(b)
            return up.isNone ? fail() : combine(op, a, up, &failed)
        }
        if either(.anyHashable) {
            if kb == .optional, behavior(argument(b, 0)) == .anyHashable { return op == .join ? b : a }
            guard let hashable = sema.known("Hashable"), conforms(b, hashable) || sema.conformance(of: b, to: hashable) != nil else { return fail() }
            return op == .join ? a : b
        }
        if either(.existential) {
            if isErasable(b, to: a) { return op == .join ? a : b }
            let up = superclass(a)
            if op == .join, !up.isNone { return combine(op, up, b, &failed) }
        }
        if either(.existentialMetatype), kb == .metatype {
            let x = argument(a, 0), y = argument(b, 0)
            if isErasable(y, to: x) { return op == .join ? a : b }
            let up = superclass(x)
            if op == .join, !up.isNone { return combine(op, types.make(.metatype, 0, [up.id]), b, &failed) }
        }
        if either(.optional) {
            guard let value = combine(op, argument(a, 0), b, &failed) else { return nil }
            return op == .join ? optional(value) : value
        }
        return fail()
    }

    /// As `fits`, but conditions of a conformance and what is in `<...>` aren't looked at.
    private func isErasable(_ a: SwlType, to b: SwlType) -> Bool {
        let flags = SwlExistentialFlags(rawValue: types.payload(b)), up = SwlType(id: types.operand(b, 0))
        if flags.contains(.anyObject), !isClass(a), superclass(a).isNone { return false }
        if !up.isNone, !isSubclass(a, up) { return false }
        return types.existentialProtocols(b).allSatisfy { id in
            let proto = sema.decls[Int(id)]
            if types.kind(a) == .existential { return fits(a, existential: types.existential([proto])) }
            return conforms(a, proto) || sema.conformance(of: a, to: proto) != nil
        }
    }

    private func combineClasses(_ op: Operation, _ a: SwlType, _ b: SwlType) -> SwlType? {
        if op == .meet { return isSubclass(a, b) ? a : isSubclass(b, a) ? b : nil }
        func line(_ t: SwlType) -> [SwlType] { var out: [SwlType] = [], at = t; while !at.isNone { out.append(at); at = superclass(at) }; return out.reversed() }
        let x = line(a), y = line(b)
        for i in (0..<min(x.count, y.count)).reversed() where isLikelyExact(x[i], y[i]) == true { return x[i] }
        return nil
    }

    private func combineConstraints(_ op: Operation, _ a: SwlType, _ b: SwlType) -> SwlType? {
        func protocols(_ t: SwlType) -> [SwlDecl] { types.existentialProtocols(t).map { sema.decls[Int($0)] } }
        let x = protocols(a), y = protocols(b)
        let fa = SwlExistentialFlags(rawValue: types.payload(a)), fb = SwlExistentialFlags(rawValue: types.payload(b))
        let ua = SwlType(id: types.operand(a, 0)), ub = SwlType(id: types.operand(b, 0))
        var list: [SwlDecl], flags: SwlExistentialFlags, up = SwlType.none, isBad = false
        let inverses: SwlExistentialFlags = [.noncopyable, .nonescapable, .nondeinitable]
        if op == .join {
            list = []
            var queue = x, seen: Set<Int32> = []
            while let p = queue.popLast() {
                guard seen.insert(p.id).inserted else { continue }
                if y.contains(where: { $0 === p || sema.inherits($0, from: p) }), !sema.isInvertible(p) { list.append(p) }
                queue += sema.inheritedProtocols(of: p)
            }
            if !ua.isNone, !ub.isNone, let t = combine(op, ua, ub, &isBad), !isBad { up = t }
            flags = fa.intersection(fb).intersection(.anyObject).union(fa.union(fb).intersection(inverses))
        } else {
            list = x + y.filter { p in !x.contains { $0 === p } }
            if !ua.isNone, !ub.isNone {
                guard let t = combine(op, ua, ub, &isBad), !isBad else { return nil }
                up = t
            } else { up = ua.isNone ? ub : ua }
            flags = fa.union(fb).intersection(.anyObject).union(fa.intersection(fb).intersection(inverses))
        }
        if list.isEmpty, up.isNone, flags.isEmpty { return nil }
        if list.isEmpty, !up.isNone { return up }
        return types.existential(sema.canonical(list), superclass: up, flags)
    }

    private func combineFunctions(_ op: Operation, _ a: SwlType, _ b: SwlType, _ failed: inout Bool) -> SwlType? {
        func fail() -> SwlType { failed = true; return op == .join ? types.existential([]) : types.never }
        let x = types.functionParams(a), y = types.functionParams(b)
        guard x.count == y.count else { return fail() }
        guard let value = combine(op, result(a), result(b), &failed) else { return nil }
        var params: [SwlParam] = []
        for (p, q) in zip(x, y) {
            let p = plain(p), q = plain(q)
            if p.flags != q.flags { return fail() }
            var type = p.type
            if p.flags.contains(.inout) || p.flags.contains(.variadic) {
                if isLikelyExact(p.type, q.type) != true { return fail() }
            } else {
                var isBad = false
                guard let t = combine(op == .join ? .meet : .join, p.type, q.type, &isBad) else { return nil }
                if isBad { return fail() }
                type = t
            }
            params.append(SwlParam(type: type, flags: p.flags, label: p.label))
        }
        let fa = functionFlags(a), fb = functionFlags(b)
        var flags = fa, thrown = SwlType.none
        let ta = throwsType(a), tb = throwsType(b)
        func set(_ flag: SwlFunctionFlags, _ on: Bool) { if on { flags.insert(flag) } else { flags.remove(flag) } }
        let isJoin = op == .join
        func more(_ flag: SwlFunctionFlags) -> Bool { isJoin ? fa.contains(flag) && fb.contains(flag) : fa.contains(flag) || fb.contains(flag) }
        func less(_ flag: SwlFunctionFlags) -> Bool { isJoin ? fa.contains(flag) || fb.contains(flag) : fa.contains(flag) && fb.contains(flag) }
        set(.escaping, more(.escaping))
        set(.sendable, more(.sendable))
        set(.async, less(.async))
        var throwing = isJoin ? !ta.isNone || !tb.isNone : !ta.isNone && !tb.isNone
        if throwing {
            if isJoin { if ta == tb, throwsOperand(a) == throwsOperand(b) { thrown = throwsOperand(a) } }
            else if throwsOperand(a).isNone { thrown = throwsOperand(b) }
            else if throwsOperand(b).isNone { thrown = throwsOperand(a) }
            else {
                var isBad = false
                guard let t = combine(.meet, ta, tb, &isBad) else { return nil }
                if isBad { throwing = false } else { thrown = t }
            }
        }
        set(.throwing, throwing)
        return types.function(params, value, throwing: thrown, flags)
    }

    /// Several types that convert to the variable's become the one they all convert to, and
    /// those that it has to convert to the one that converts to all.
    func combineBindings(_ out: inout SwlBindingSet) {
        func isViable(_ b: SwlBinding) -> Bool {
            if hasVariables(b.type) { return false }
            if types.kind(b.type) == .existential, types.operandCount(b.type) == 3, sema.isSendable(sema.decls[Int(types.existentialProtocols(b.type)[0])]) { return false }
            return true
        }
        var upper = out.bindings.filter { $0.kind == .supertypes && isViable($0) }
        let lower = out.bindings.filter { $0.kind == .subtypes && isViable($0) }
        guard upper.count > 1 || lower.count > 1 else { return }
        joined.removeAll(keepingCapacity: true)
        let any = types.existential([])
        // `Any??` counts as something in common, as it does upstream.
        func isAny(_ t: SwlType) -> Bool { t == any || object(t) == any }
        var made: [SwlBinding] = [], isBad = false
        let hasJoin = upper.count > 1, hasMeet = lower.count > 1
        if hasJoin {
            let last = upper.last!.source
            // Elements as they are written: of two function types the join has the first one's
            // convention. Of two arguments a closure's type comes later, once its body is known.
            let places = upper.map { $0.source >= 0 ? constraints[Int($0.source)].loc : SwlLoc(node: -1) }
            if places.allSatisfy({ $0.node >= 0 && $0.node == places[0].node && $0.part == places[0].part && [.element, .dictionaryKey, .dictionaryValue].contains($0.part) }) {
                upper = upper.indices.sorted { (places[$0].index, $0) < (places[$1].index, $1) }.map { upper[$0] }
            }
            func isExistential(_ t: SwlType) -> Bool { let kind = types.kind(withoutOptionals(t)); return kind == .existential || kind == .existentialMetatype }
            upper = upper.filter { isExistential($0.type) } + upper.filter { !isExistential($0.type) }
            var type = upper[0].type, source = last, unused = false
            for b in upper.dropFirst() {
                guard let next = combine(.join, type, b.type, &unused) else { return }
                type = next
            }
            if isAny(type), !upper.contains(where: { isAny($0.type) }) {
                guard let found = out.defaults.first(where: { constraints[Int($0)].kind == .defaultable && (constraints[Int($0)].b == any || behavior(constraints[Int($0)].b) == .anyHashable) }) else { return }
                type = constraints[Int(found)].b
                source = found
            }
            made.append(SwlBinding(type: type, kind: .supertypes, source: source))
        }
        if hasMeet {
            var type = lower[0].type
            for b in lower.dropFirst() {
                guard let next = combine(.meet, type, b.type, &isBad) else { return }
                type = next
            }
            if isBad {
                // Nothing converts to all of them.
                out.bindings = [SwlBinding(type: lower[0].type, kind: .exact, source: lower.last!.source)]
                out.isConflicting = true
                return
            }
            made.append(SwlBinding(type: type, kind: .subtypes, source: lower.last!.source))
        }
        if hasJoin, let other = hasMeet ? made[1] : lower.first, case .conflict = subsume(made[0], other) { made.removeFirst() }
        out.bindings = made + out.bindings.filter { b in !(hasJoin && b.kind == .supertypes && isViable(b) || hasMeet && b.kind == .subtypes && isViable(b)) }
    }
}
