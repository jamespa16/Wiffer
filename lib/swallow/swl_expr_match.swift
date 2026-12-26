// How two types relate: equality, subtyping and implicit conversions, with variables
// in either. After matchTypes and what it calls in lib/Sema's CSSimplify.cpp
// (swl_expr.swift).
//
// `match` answers `solved` after it has required whatever else follows, `failed`, or
// `unsolved` if it can't tell yet. Where more than one conversion would do, it makes a
// disjunction of them, which the search goes through like overloads.

extension SwlConstraintKind {
    /// How much a relation allows; 0 for those that only want the same type.
    var strength: Int {
        switch self {
        case .subtype: return 1
        case .conversion: return 2
        case .argument: return 3
        case .operatorArgument: return 4
        default: return 0
        }
    }
    /// Inside a tuple, an array or a function's result.
    var inner: SwlConstraintKind { self == .argument || self == .operatorArgument ? .conversion : self }
}

extension SwlExprChecker {
    // MARK: Variables

    private func bind(_ v: Int, _ type: SwlType, _ kind: SwlConstraintKind, _ loc: SwlLoc, isFirst: Bool) -> SwlMatchResult {
        var type = type
        let options = vars[v].options
        // What a closure's parameter is inside is what it is outside. Upstream gives the
        // variable that type as it is: those inside of it can still be places.
        if kind == .bindParam {
            type = simplify(type)
            if isVariableOrMember(type), !isVariable(type) { return .unsolved }
            if occurs(v, in: type) { return .failed }
            if types.flags(type).contains(.hasError) || types.overflowed { return .failed }
            if isFirst, isLValue(type) {
                guard options.contains(.inout) else { return .failed }
                type = inout_(types.typeOperand(type, 0))
            } else if !isFirst, isInout(type) {
                guard options.contains(.lvalue) else { return .failed }
                type = lvalue(types.typeOperand(type, 0))
            }
            assign(v, type)
            return .solved
        }
        if isLValue(type), !options.contains(.lvalue) {
            if kind != .equal { return .failed }
            type = types.typeOperand(type, 0)
        }
        if isInout(type), !options.contains(.inout) { return .failed }
        if isVariableOrMember(type), !isVariable(type) { return .unsolved }
        if occurs(v, in: type) { return .failed }
        let simple = simplify(type)
        if types.flags(simple).contains(.hasError) || types.overflowed { return .failed }
        if !options.contains(.noescape), types.kind(simple) == .function, !functionFlags(simple).contains(.escaping) { return .failed }
        if hasVariables(simple) {
            variables(in: simple) { other in
                var new = self.vars[other].options
                if !options.contains(.lvalue) { new.remove(.lvalue) }
                if !options.contains(.noescape) { new.remove(.noescape) }
                self.setOptions(other, new)
            }
        }
        if vars[v].closure >= 0 { return resolve(closure: v, simple, loc) ? .solved : .failed }
        if vars[v].literal >= 0 {
            let standard = defaultType(ofLiteral: vars[v].literal)
            if !standard.isNone, isUnbound(standard) ? !(types.kind(simple) == .nominal && types.payload(simple) == types.payload(standard)) : simple != standard { score.add(.nonDefaultLiteral) }
        }
        assign(v, simple)
        return .solved
    }

    // MARK: Relations

    func match(_ a0: SwlType, _ b0: SwlType, _ kind: SwlConstraintKind, _ loc: SwlLoc) -> SwlMatchResult {
        if a0 == b0 { return .solved }
        var a = resolved(a0), b = resolved(b0)
        if a == b { return .solved }
        if a.isError || b.isError { return .failed }
        let va = isVariable(a), vb = isVariable(b)
        if va || vb {
            guard kind.strength == 0 else { return .unsolved }
            if va, vb {
                let x = index(a), y = index(b)
                if kind == .bindParam, vars[x].options.contains(.inout), vars[y].options.contains(.lvalue) { return .unsolved }
                if kind != .bindParam, vars[x].options.contains(.lvalue) != vars[y].options.contains(.lvalue), kind == .equal { return .unsolved }
                if vars[x].closure >= 0 || vars[y].closure >= 0 { return .unsolved }
                merge(x, y)
                return .solved
            }
            return va ? bind(index(a), b, kind, loc, isFirst: true) : bind(index(b), a, kind, loc, isFirst: false)
        }
        if isVariableOrMember(a) || isVariableOrMember(b) { return .unsolved }
        // Associated types and parameters that are the same here.
        if types.isTypeParameter(a) { a = reduce(a) }
        if types.isTypeParameter(b) { b = reduce(b) }
        if a == b { return .solved }

        // Places.
        if types.kind(a) == .lvalue || types.kind(b) == .lvalue {
            if types.kind(a) == .lvalue, types.kind(b) == .lvalue {
                if types.payload(a) != types.payload(b), kind != .bindParam { return isLValue(a) && kind.strength >= 4 ? later(.bind, argument(a, 0), argument(b, 0), loc) : .failed }
                return later(.bind, argument(a, 0), argument(b, 0), loc)
            }
            if isLValue(a), kind.strength > 0 || kind == .equal || kind == .bindParam { return later(kind, argument(a, 0), b, loc) }
            if isInout(a), kind.strength >= 3 { return inoutToPointer(a, b, kind, loc) }
            if isLValue(b), kind == .equal { return later(kind, a, argument(b, 0), loc) }
            return .failed
        }
        if kind.strength == 0 { return structure(a, b, .bind, loc) }
        return convert(a, b, kind, loc)
    }

    /// The same type constructor with related parts.
    private func structure(_ a: SwlType, _ b: SwlType, _ kind: SwlConstraintKind, _ loc: SwlLoc) -> SwlMatchResult {
        let k = types.kind(a)
        if k != types.kind(b) {
            // `Self` in a class is the class.
            if k == .dynamicSelf { return kind.strength > 0 || sameClass(a, b) ? later(kind, argument(a, 0), b, loc) : .failed }
            return .failed
        }
        switch k {
        case .function: return function(a, b, kind, loc)
        case .tuple: return tuple(a, b, kind, loc)
        case .metatype, .existentialMetatype:
            let x = argument(a, 0), y = argument(b, 0)
            let isClass = kind.strength > 0 && mayHaveSuperclass(resolved(x)) && behavior(resolved(y)) == .class
            return later(isClass ? .subtype : .bind, x, y, loc)
        default: break
        }
        guard types.payload(a) == types.payload(b), types.operandCount(a) == types.operandCount(b) else { return .failed }
        if types.operandCount(a) == 0 { return a == b ? .solved : .failed }
        switch k {
        case .nominal, .pack, .packExpansion, .reference, .dynamicSelf, .member:
            for i in 0..<types.operandCount(a) {
                require(.bind, types.typeOperand(a, i), types.typeOperand(b, i), loc)
                if failed { return .failed }
            }
            return .solved
        case .opaque:
            // What one function gives is one type where its parameters are the same.
            guard types.operand(a, 0) == types.operand(b, 0) else { return .failed }
            for i in 1..<types.operandCount(a) {
                require(.bind, types.typeOperand(a, i), types.typeOperand(b, i), loc)
                if failed { return .failed }
            }
            return .solved
        case .builtin:
            guard types.operand(a, 0) == types.operand(b, 0), types.operandCount(a) == 2, types.operand(a, 1) >= 0, types.operand(b, 1) >= 0 else { return .failed }
            return later(.bind, types.typeOperand(a, 1), types.typeOperand(b, 1), loc)
        case .existential:
            let x = types.existentialMembers(a), y = types.existentialMembers(b)
            guard types.existentialProtocols(a) == types.existentialProtocols(b), types.operand(a, 0) == types.operand(b, 0), x.count == y.count, zip(x, y).allSatisfy({ $0.member == $1.member }) else { return .failed }
            for (p, q) in zip(x, y) { require(.bind, p.type, q.type, loc) }
            return failed ? .failed : .solved
        default: return .failed
        }
    }
    private func sameClass(_ a: SwlType, _ b: SwlType) -> Bool { false }

    private func tuple(_ a: SwlType, _ b: SwlType, _ kind: SwlConstraintKind, _ loc: SwlLoc) -> SwlMatchResult {
        let x = types.tupleElements(a), y = types.tupleElements(b)
        guard x.count == y.count else { return .failed }
        // `(a, a)` of one again and again has few types and very many elements, and each takes
        // as long as several other steps. (Many such conversions go over `maxWork`, one doesn't.)
        work += 8 * x.count
        if work > sema.workLimit { isTooComplex = true; return .failed }
        for (p, q) in zip(x, y) {
            if p.label != q.label {
                // Labels can be left out or added, not changed, except in subtypes.
                if kind.strength == 0 { return .failed }
                if kind.strength == 1 { if !q.label.isEmpty, x.contains(where: { $0.label == q.label }) { return .failed } }
                else if !p.label.isEmpty, !q.label.isEmpty { return .failed }
            }
            require(kind.inner, p.type, q.type, loc)
            if failed { return .failed }
        }
        return .solved
    }

    private func function(_ a: SwlType, _ b: SwlType, _ kind: SwlConstraintKind, _ loc: SwlLoc) -> SwlMatchResult {
        let fa = functionFlags(a), fb = functionFlags(b)
        let isConversion = kind.strength > 0
        if isConversion {
            if fb.contains(.escaping), !fa.contains(.escaping) { return .failed }
            if fa.contains(.async), !fb.contains(.async) { return .failed }
            // A C function is a subtype of a Swift one; the other way it takes a conversion.
            if fb.contains(.conventionC), !fa.contains(.conventionC), kind.strength < 2 { return .failed }
        } else {
            if fa.contains(.async) != fb.contains(.async) || fa.contains(.conventionC) != fb.contains(.conventionC) { return .failed }
        }
        // Where a type is written the same representation is better.
        // (Not for the only expression of a closure, which isn't said to be wanted there.)
        if fa.contains(.conventionC) != fb.contains(.conventionC), [.contextual, .branch, .optionalPayload].contains(loc.part), !isSingleResult(loc.node) { score.add(.functionConversion) }
        // What they throw: nothing is `Never`.
        var ta = throwsType(a), tb = throwsType(b)
        if ta.isNone { ta = types.never }
        if tb.isNone { tb = types.never }
        if ta != tb, !types.never.isNone {
            let ra = resolved(ta), rb = resolved(tb)
            if ra != rb {
                if !isConversion { require(.bind, ta, tb, loc) }
                else if ra == types.never || rb == types.anyError {
                    // Not throwing is always all right; what is still open will be `Never`.
                    if isVariable(rb), ra == types.never { require(.bind, rb, types.never, loc) }
                    else if isVariable(ra) { require(.bind, ra, types.anyError, loc) }
                }
                else { require(isVariable(ra) || isVariable(rb) ? .bind : .subtype, ta, tb, loc) }
                if failed { return .failed }
            }
        }
        var x = types.functionParams(a), y = types.functionParams(b)
        if x.count != y.count {
            // `{ (a, b) in }` for a function of one pair, `{ }` for one of a `Void`: only as
            // an argument itself.
            guard kind.strength >= 3 else { return .failed }
            if y.count == 1, y[0].flags.isDisjoint(with: [.inout, .variadic]), x.count != 1 {
                let whole = resolved(y[0].type)
                if isVariableOrMember(whole) {
                    // Whatever it will be, the parameters are its elements.
                    if x.contains(where: { !$0.flags.isDisjoint(with: [.inout, .variadic]) }) { return .failed }
                    x = [SwlParam(type: types.tuple(x.map { ($0.type, $0.label) }))]
                } else {
                    guard types.kind(whole) == .tuple, types.operandCount(whole) / 2 == x.count else { return .failed }
                    y = types.tupleElements(whole).map { SwlParam(type: $0.type) }
                }
                score.add(.functionConversion)
            } else { return .failed }
        }
        for (p, q) in zip(x, y) {
            if p.flags.contains(.variadic) != q.flags.contains(.variadic) { return .failed }
            if p.flags.contains(.autoclosure) != q.flags.contains(.autoclosure), types.kind(p.flags.contains(.autoclosure) ? q.type : p.type) == .function { score.add(.functionToAutoclosure) }
            let p = plain(p), q = plain(q)
            if p.flags.contains(.inout) != q.flags.contains(.inout) {
                let open = resolved(p.flags.contains(.inout) ? q.type : p.type)
                guard isVariable(open) else { return .failed }
                require(.bind, open, inout_(p.flags.contains(.inout) ? p.type : q.type), loc)
                if failed { return .failed }
                continue
            }
            if p.flags.contains(.inout) { require(.bind, p.type, q.type, loc) }
            else { require(isConversion ? .subtype : .bind, q.type, p.type, loc.function()) }
            if failed { return .failed }
        }
        // The value of a closure without a `return` can be dropped.
        let ra = result(a), rb = result(b)
        require(isConversion ? .subtype : .bind, ra, rb, loc.function())
        return failed ? .failed : .solved
    }

    // MARK: Conversions

    private func convert(_ a: SwlType, _ b: SwlType, _ kind: SwlConstraintKind, _ loc: SwlLoc) -> SwlMatchResult {
        let ka = types.kind(a), kb = types.kind(b)
        // What a closure without `return` gives where nothing is wanted.
        // The one of a function or a branch only if it never returns.
        if loc.part == .contextual || loc.part == .branch, !loc.inFunction, kind.strength >= 1, a == types.never && !body[loc.node].flags.isDisjoint(with: [.impliedResult, .onlyResult]) || b == .void && isImplied(loc) {
            score.add(.functionConversion)
            return .solved
        }
        var list: [SwlRestriction] = []
        if ka == kb {
            switch ka {
            case .function: return function(a, b, kind, loc)
            case .tuple: return tuple(a, b, kind, loc)
            case .metatype: return structure(a, b, kind, loc)
            case .nominal where types.payload(a) == types.payload(b): list.append(.deepEquality)
            case .opaque where types.payload(a) == types.payload(b) && types.operand(a, 0) == types.operand(b, 0): list.append(.deepEquality)
            case .member where types.payload(a) == types.payload(b) && (hasVariables(a) || hasVariables(b)): list.append(.deepEquality)
            case .existential, .existentialMetatype: break
            case .builtin: return structure(a, b, .bind, loc)
            default: if a == b { return .solved }
            }
        }
        let ba = behavior(a), bb = behavior(b)
        if ba == .class || types.isTypeParameter(a) || ka == .existential || ka == .opaque || ka == .opened || ka == .member, bb == .class, !superclass(a).isNone || ka == .dynamicSelf { if types.payload(a) != types.payload(b) || ka != kb { list.append(.superclass) } }
        if kb == .existential { list = ka == .existential && a == b ? [.deepEquality] : [.existential] }
        // `(any P).Type` is the type of one type, which doesn't conform to `P`.
        if kb == .existentialMetatype, ka == .metatype, types.kind(argument(a, 0)) == .existential,
           !types.existentialProtocols(argument(b, 0)).allSatisfy({ conforms(argument(a, 0), sema.decls[Int($0)]) }) { return .failed }
        if kb == .existentialMetatype, ka == .metatype || ka == .existentialMetatype { return later(.subtype, argument(a, 0), argument(b, 0), loc) }
        if kind.strength >= 1, ba == bb {
            if ba == .array { list.append(.arrayUpcast) }
            if ba == .dictionary { list.append(.dictionaryUpcast) }
            if ba == .set { list.append(.setUpcast) }
        }
        if kind.strength >= 2, bb == .anyHashable, ba != .anyHashable { list.append(.anyHashable) }
        if kind.strength >= 3 {
            let inner = withoutOptionals(b)
            if let to = pointerKind(inner), body[loc.node].kind != .none {
                // Not for an operator, whose pointer would have to be written.
                let isPassed = kind == .argument && !loc.inAutoclosure
                let from = withoutOptionals(a), fits = object(a) == nil || object(b) != nil
                switch behavior(from) {
                case .array where to == 0 || to == 2: if fits, isPassed { list.append(.arrayToPointer) }
                case .string where to == 0 || to == 2: if fits, isPassed { list.append(.stringToPointer) }
                // Mutable to immutable, typed to raw; also `UnsafePointer<T>` while `T` isn't known.
                case .pointer where fits && kind == .argument && from != inner:
                    switch (pointerKind(from)!, to) {
                    case (1, _), (3, 2):
                        if pointerKind(from)! != to { score.add(.valueToPointer) }
                        list.append(.pointerToPointer)
                    case (0, 0), (0, 2): list.append(.pointerToPointer)
                    default: break
                    }
                default: break
                }
            }
        }
        // A value of `T` is one of `T?`. Unless both have the same number of `?`, that is one way.
        if let inner = object(b) {
            if object(a) != nil { list.append(.optionalToOptional) }
            // Also besides a pointer's own way: what comes of a closure after that can be
            // another choice, `$0 == 10` with an Int.
            func depth(_ t: SwlType) -> Int { var t = t, n = 0; while let inner = object(t) { t = inner; n += 1 }; return n }
            if isVariableOrMember(withoutOptionals(b)) || depth(b) > depth(a) { list.append(.valueToOptional) }
            _ = inner
        }
        if list.isEmpty { return a == types.never && loc.part == .ternary ? .failed : .failed }
        if list.count == 1 { return simplify(restriction: list[0], a, b, kind, loc) }
        var made: [SwlChoice] = []
        for r in list {
            var c = SwlChoice(kind: .restriction, restriction: r)
            c.isFavored = r == .deepEquality
            made.append(c)
        }
        choices.append(made)
        add(SwlConstraint(kind: .disjunction, a: a, b: b, loc: loc, extra: Int32(choices.count - 1), relation: kind))
        return .solved
    }
    private func optionalDepth(_ t: SwlType) -> Int {
        var t = resolved(t), n = 0
        while let inner = object(t) { t = resolved(inner); n += 1 }
        return n
    }

    /// Whether it is or has in it a function that must not outlive a call.
    private func isNoEscape(_ t: SwlType) -> Bool {
        switch types.kind(t) {
        case .function: return !functionFlags(t).contains(.escaping)
        case .tuple: return types.tupleElements(t).contains { isNoEscape(resolved($0.type)) }
        default: return false
        }
    }
    private func inoutToPointer(_ a: SwlType, _ b: SwlType, _ kind: SwlConstraintKind, _ loc: SwlLoc) -> SwlMatchResult {
        let inner = withoutOptionals(b)
        guard let to = pointerKind(inner) else { return isVariableOrMember(inner) ? .unsolved : .failed }
        if loc.inAutoclosure { return .failed }
        let from = resolved(argument(a, 0))
        if isVariableOrMember(from) { return .unsolved }
        guard behavior(from) == .array else { return simplify(restriction: .inoutToPointer, a, b, kind, loc) }
        // To its elements; or to the array itself, if the pointer says that it is one.
        if to == 2 || to == 3 { return simplify(restriction: .arrayToPointer, a, b, kind, loc) }
        choices.append([.arrayToPointer, .inoutToPointer].map { SwlChoice(kind: .restriction, restriction: $0) })
        add(SwlConstraint(kind: .disjunction, a: a, b: b, loc: loc, extra: Int32(choices.count - 1), relation: kind))
        return .solved
    }

    func simplify(restriction r: SwlRestriction, _ a: SwlType, _ b: SwlType, _ kind: SwlConstraintKind, _ loc: SwlLoc) -> SwlMatchResult {
        func note() { restrictions.append((a, b, r)) }
        func wraps() -> Int { max(0, optionalDepth(b) - optionalDepth(a)) }
        // Better inside of a closure than around it.
        if loc.inFunction {
            switch r {
            case .none, .deepEquality, .pointerToPointer, .arrayUpcast, .setUpcast, .dictionaryUpcast: break
            default: score.add(.functionConversion)
            }
        }
        switch r {
        case .none: return .failed
        case .deepEquality: return structure(a, b, .bind, loc)
        case .superclass:
            var at = types.kind(a) == .dynamicSelf ? types.typeOperand(a, 0) : superclass(a)
            while !at.isNone {
                if types.kind(at) == .nominal, types.payload(at) == types.payload(b) { note(); return structure(at, b, .bind, loc) }
                at = superclass(at)
            }
            return .failed
        case .existential, .metatypeToExistential:
            if types.kind(a) != .existential, types.existentialMembers(b).isEmpty == false || hasVariables(b) {
                for m in types.existentialMembers(b) {
                    // `any Collection<Int>`
                    let found = sema.substitute(m.member) { $0 == self.types.param(0, 0) ? a : nil }
                    require(.bind, found, m.type, loc)
                }
            }
            // `any Collection<Int>` as an `any Sequence<Int>`: what it says of the associated
            // type of that name. If it says nothing, it isn't one.
            if types.kind(a) == .existential {
                let given = types.existentialMembers(a)
                func name(_ member: SwlType) -> SwlName { sema.decls[Int(types.payload(member))].name }
                for m in types.existentialMembers(b) {
                    guard let own = given.first(where: { name($0.member) == name(m.member) }) else { return .failed }
                    require(.bind, own.type, m.type, loc)
                    if failed { return .failed }
                }
            }
            // `[1, $T]: Equatable`, `($T, $U): P`: what `fits` can't tell yet.
            if hasVariables(a), types.kind(a) != .existential {
                for id in types.existentialProtocols(b) where !sema.isSendable(sema.decls[Int(id)]) { requireConformance(a, sema.decls[Int(id)], loc) }
            }
            if failed || !fits(a, existential: b) || isNoEscape(a) { return .failed }
            if r == .existential, kind.strength >= SwlConstraintKind.conversion.strength, types.existentialProtocols(b).isEmpty, types.operand(b, 0) < 0 { score.add(.emptyExistential) }
            note()
            return .solved
        case .valueToOptional:
            score.add(.valueToOptional)
            note()
            // `{ x }` for a `() -> ()?` gives an `x`: only for a `() -> ()` nothing.
            return later(kind, a, object(b)!, payload(loc))
        case .optionalToOptional:
            note()
            return later(kind, object(a)!, object(b)!, payload(loc))
        case .arrayToPointer:
            for _ in 0..<wraps() { score.add(.valueToOptional) }
            score.add(.valueToPointer)
            note()
            let from = isInout(a) ? resolved(argument(a, 0)) : withoutOptionals(a)
            return pointees(argument(from, 0), withoutOptionals(b), loc)
        case .stringToPointer:
            for _ in 0..<wraps() { score.add(.valueToOptional) }
            score.add(.valueToPointer)
            note()
            let to = withoutOptionals(b)
            if pointerKind(to) == 2 { return .solved }
            let type = resolved(pointee(to))
            if isVariableOrMember(type) { return .unsolved }
            return type == .void || type == known("Int8") || type == known("UInt8") || type == known("CChar") ? .solved : .failed
        case .inoutToPointer:
            for _ in 0..<optionalDepth(b) { score.add(.valueToOptional) }
            score.add(.valueToPointer)
            note()
            return pointees(resolved(argument(a, 0)), withoutOptionals(b), loc)
        case .pointerToPointer:
            note()
            let x = withoutOptionals(a), y = withoutOptionals(b)
            return types.operandCount(x) == 1 && types.operandCount(y) == 1 ? later(.bind, pointee(x), pointee(y), loc) : .solved
        case .arrayUpcast, .setUpcast:
            score.add(.collectionUpcast)
            note()
            return later(kind.inner, argument(a, 0), argument(b, 0), loc)
        case .dictionaryUpcast:
            score.add(.collectionUpcast)
            note()
            require(kind.inner, argument(a, 0), argument(b, 0), loc)
            return failed ? .failed : later(kind.inner, argument(a, 1), argument(b, 1), loc)
        case .anyHashable:
            score.add(.userConversion)
            note()
            guard let hashable = sema.known("Hashable") else { return .failed }
            requireConformance(a, hashable, loc)
            return failed ? .failed : .solved
        }
    }
    /// What a pointer to `from` can point to: the same, or anything if it's raw.
    private func payload(_ loc: SwlLoc) -> SwlLoc {
        if loc.part == .contextual || loc.part == .branch { return loc.with(.optionalPayload) }
        var loc = loc
        if loc.part == .argument { loc.inOptional = true }
        return loc
    }
    private func pointees(_ from: SwlType, _ pointer: SwlType, _ loc: SwlLoc) -> SwlMatchResult {
        if types.operandCount(pointer) == 0 || resolved(pointee(pointer)) == .void {
            // Any will do: `[]` has elements of type `()` then.
            let from = resolved(from)
            if isVariable(from) { add(SwlConstraint(kind: .defaultable, a: from, b: .void, loc: loc)) }
            return .solved
        }
        return later(.bind, from, pointee(pointer), loc)
    }

    // MARK: Other relations

    func simplifyConformance(_ c: SwlConstraint) -> SwlMatchResult {
        let out = simplify(conformance: c)
        if case .solved = out, c.kind == .conforms || c.kind == .literal {
            let type = rvalue(resolved(c.a)), proto = sema.decls[Int(c.proto)]
            if isUnavailable(type, proto) { score.add(sema.isSendable(proto) ? .missingConformance : .unavailable) }
        }
        return out
    }
    /// Whether what says that a type conforms can't be used here.
    func isUnavailable(_ type: SwlType, _ proto: SwlDecl) -> Bool {
        sema.isUnavailable(type, proto, from: context)
    }
    private func simplify(conformance c: SwlConstraint) -> SwlMatchResult {
        let type = resolved(c.a)
        let proto = sema.decls[Int(c.proto)]
        if isVariableOrMember(type) { return .unsolved }
        let value = rvalue(type)
        if value.isError { return .failed }
        if c.kind == .transitivelyConforms {
            // A composition could stand for its class or one of its protocols, and of the
            // pointers there are too many.
            if types.contains(value, { self.types.kind($0) == .existential && self.types.existentialProtocols($0).count + (self.types.operand($0, 0) >= 0 ? 1 : 0) > 1 }) { return .solved }
            if pointerKind(value) != nil { return .solved }
            if conforms(value, proto) || sema.conformance(of: value, to: proto) != nil { return .solved }
            // What it converts to would only make a worse solution.
            if let bestScore, score == bestScore { return .failed }
            var others = [object(value) == nil ? optionalDecl : nil, anyHashableDecl]
            if value == stringType || behavior(value) == .array { others += [sema.known("UnsafePointer"), sema.known("UnsafeRawPointer")] }
            if isInout(type) { others += ["UnsafePointer", "UnsafeRawPointer", "UnsafeMutablePointer", "UnsafeMutableRawPointer"].map { sema.known($0) } }
            return others.contains { $0 != nil && sema.conformances(of: $0!).entries[proto.id] != nil } ? .solved : .failed
        }
        if c.kind == .literal, isInlineArray(value) {
            // Of an array literal: with as many elements as are written.
            guard body[c.loc.node].kind == .array else { return .failed }
            let count = resolved(types.typeOperand(value, 0)), written = types.integer(body.children(c.loc.node).count)
            return isVariable(count) ? later(.bind, count, written, c.loc) : count == written ? .solved : .failed
        }
        if c.kind == .literal, types.kind(value) == .nominal || types.kind(value) == .dynamicSelf || types.isTypeParameter(value) || types.kind(value) == .opaque {
            guard conforms(value, proto) else { return .failed }
            return conditions(value, proto, c.loc)
        }
        if c.kind == .literal { return .failed }
        if hasVariables(value) {
            // Without its conditions, which follow.
            guard sema.conformance(of: value, to: proto) != nil else { return .failed }
            return conditions(value, proto, c.loc)
        }
        return conforms(value, proto) ? .solved : .failed
    }
    /// `[$T]: Equatable` needs `$T: Equatable`.
    private func conditions(_ type: SwlType, _ proto: SwlDecl, _ loc: SwlLoc) -> SwlMatchResult {
        guard hasVariables(type), let ref = sema.conformance(of: type, to: proto) else { return .solved }
        for r in sema.conditionalRequirements(of: ref) { require(r, [], [], loc) }
        return failed ? .failed : .solved
    }

    /// A requirement of a generic declaration, with what stands for its parameters.
    func require(_ r: SwlRequirement, _ params: [SwlDecl], _ args: [SwlType], _ loc: SwlLoc) {
        if failed { return }
        // As it is spelled here: `S.Element` can be another parameter's.
        let subject = reduce(sema.substitute(r.subject, params, args))
        switch r.kind {
        case .conformance: requireConformance(subject, r.proto!, loc)
        case .sameType: require(.bind, subject, reduce(sema.substitute(r.type, params, args)), loc)
        case .superclass:
            require(.subtype, subject, reduce(sema.substitute(r.type, params, args)), loc)
            // An `any P` can have that superclass and still be more than one reference: then it
            // is the class that is taken.
            add(SwlConstraint(kind: .classLayout, a: subject, b: .none, loc: loc), active: true)
        case .layout: add(SwlConstraint(kind: .classLayout, a: subject, b: .none, loc: loc), active: true)
        }
    }

    func simplifyOptionalObject(_ c: SwlConstraint) -> SwlMatchResult {
        let a = resolved(c.a)
        let value = resolvedValue(a)
        if isVariableOrMember(value) { return .unsolved }
        guard var inner = object(value) else { return .failed }
        if isLValue(a) { inner = lvalue(inner) }
        return later(.bind, inner, c.b, c.loc)
    }

    /// Whether a value of one type can ever be one of another.
    func simplifyCast(_ c: SwlConstraint) -> SwlMatchResult {
        var a = resolvedValue(c.a), b = resolved(c.b)
        // Through optionals and metatypes, which one can cast through.
        while true {
            if isVariableOrMember(a) || isVariableOrMember(b) { return .unsolved }
            let before = (a, b)
            while let inner = object(a) { a = resolved(inner) }
            while let inner = object(b) { b = resolved(inner) }
            while types.kind(a) == .metatype, types.kind(b) == .metatype { a = resolved(types.typeOperand(a, 0)); b = resolved(types.typeOperand(b, 0)) }
            if before == (a, b) { break }
        }
        if !hasVariables(a), !hasVariables(b) { return .solved }
        // `x as? C<_>` and `list as? [_]`: what is cast says something of the type.
        let known = [arrayDecl, dictionaryDecl, sema.known("Set")]
        if let from = nominal(a), from === nominal(b), known.contains(where: { $0 === from }) {
            for i in 0..<types.operandCount(a) { add(SwlConstraint(kind: .checkedCast, a: types.typeOperand(a, i), b: types.typeOperand(b, i), loc: c.loc), active: true) }
            return .solved
        }
        func isClass(_ t: SwlType) -> Bool { nominal(t)?.kind == .class || types.kind(t) == .existential && types.operand(t, 0) >= 0 }
        if isClass(a), isClass(b) { require(.subtype, b, a, c.loc) }
        return .solved
    }

    /// The type of `.a.b()` is that in which `a` was found, up to `?`.
    func simplifyChainBase(_ c: SwlConstraint) -> SwlMatchResult {
        let result = resolvedValue(c.a), base = resolved(c.b)
        if isVariable(result), isVariable(base) { return .unsolved }
        if isVariable(result) { return .unsolved }
        if isVariable(base) { return later(.equal, result, base, c.loc) }
        if result == base { return .solved }
        // `.member` of an extension of a protocol gives something that conforms to it.
        if types.kind(base) == .existential {
            if isVariableOrMember(result) { return .unsolved }
            return types.existentialProtocols(base).allSatisfy { conforms(result, sema.decls[Int($0)]) } ? .solved : .failed
        }
        return later(.equal, result, base, c.loc)
    }

    func simplifyForEach(_ c: SwlConstraint) -> SwlMatchResult {
        let sequence = resolvedValue(c.a)
        if isVariableOrMember(sequence) { return .unsolved }
        guard let proto = sema.known("Sequence"), let element = sema.associatedType(types.name("Element"), in: proto) else { return .failed }
        var type = sequence
        if types.kind(type) == .existential {
            // `for x in s` would open it.
            return .failed
        }
        if types.kind(type) == .dynamicSelf { type = types.typeOperand(type, 0) }
        guard sema.conformance(of: type, to: proto) != nil || conforms(type, proto) else { return .failed }
        requireConformance(type, proto, c.loc)
        return failed ? .failed : later(.conversion, reduce(sema.memberType(element, of: type)), c.b, c.loc)
    }
}
