// Which of several solutions is meant. After lib/Sema's CSRanking.cpp (swl_expr.swift).

extension SwlExprChecker {
    private enum Order { case better, worse, same, unknown }

    /// Leaves the best solution, if there is one; otherwise with `minimize` those with
    /// the best score.
    func filter(_ list: inout [SwlSolution], minimize: Bool) {
        guard list.count > 1 else { return }
        // Only what all solutions have an overload for is compared.
        var counts: [SwlLoc: Int] = [:]
        for i in list.indices {
            for k in list[i].overloads.indices {
                let loc = list[i].overloads[k].loc, key = SwlLoc(node: loc.node, part: loc.part)
                if counts[key, default: 0] == i { counts[key] = i + 1 }
            }
            work += 1 + list[i].overloads.count / 16
        }
        let count = list.count
        let common = counts.filter { $0.value == count }
        var best = 0
        var bestScore = list[0].score
        for i in 1..<list.count {
            work += 1 + list[i].overloads.count / 16
            if list[i].score < bestScore { bestScore = list[i].score }
            if compare(list, i, best, common) == .better { best = i }
        }
        var isAmbiguous = false
        for i in list.indices where i != best {
            work += 1 + list[i].overloads.count / 16
            switch compare(list, best, i, common) {
            case .same, .better: continue
            case .worse, .unknown: isAmbiguous = true
            }
            if isAmbiguous { break }
        }
        if !isAmbiguous { list = [list[best]]; return }
        if minimize { list.removeAll { bestScore < $0.score } }
    }

    /// How much a choice at `node` counts: as much as the node is deep in the whole
    /// expression. A list of arguments is a level of its own and statements are none, as in
    /// swiftc's `extendDepthMap`.
    private func weight(_ node: Int32) -> Int {
        if levels.isEmpty, outermost >= 0 { measureLevels() }
        // What the checker has made since then is as deep as what it is in.
        var at = node, n = 0
        while at >= 0 {
            let i = Int(at) - firstLevel
            if i >= 0, i < levels.count, levels[i] > 0 { return n + Int(levels[i]) }
            at = parent(at)
            n += 1
        }
        return max(n, 1)
    }
    private func measureLevels() {
        // Only from its first node to its last: a body can have many expressions.
        var open: [(id: Int32, level: Int32)] = [(outermost, 1)], found = open
        var low = outermost, high = outermost
        while let (id, level) = open.popLast() {
            let kind = body[id].kind
            var at = body[id].first, isFirst = true
            while at >= 0 {
                let step: Int32
                switch kind {
                case _ where kind.isStatement: step = 0
                // What a pattern compares with is an expression of its own.
                case .exprPattern: step = 1 - level
                case .call, .binary, .prefixUnary, .postfixUnary, .subscriptRef, .keyPathApplication: step = isFirst ? 1 : 2
                case .dictionary: step = 2
                // What a key path goes through is the key path itself; with subscripts' arguments.
                case .keyPath: step = 0
                case .keyPathMember, .keyPathSubscript, .keyPathChain, .keyPathForce, .keyPathTuple, .keyPathWrap, .keyPathSelf: step = 2
                default: step = 1
                }
                open.append((at, level + step))
                found.append((at, level + step))
                low = min(low, at)
                high = max(high, at)
                at = body[at].next
                isFirst = false
            }
        }
        firstLevel = Int(low)
        levels = [Int32](repeating: 0, count: Int(high - low) + 1)
        for (id, level) in found { levels[Int(id - low)] = level }
    }

    private func compare(_ list: [SwlSolution], _ i: Int, _ j: Int, _ common: [SwlLoc: Int]) -> Order {
        let a = list[i], b = list[j]
        if a.score != b.score { return a.score < b.score ? .better : .worse }
        var x = 0, y = 0
        var isSame = true
        var refinesA = false, refinesB = false
        var flattensA = false, flattensB = false
        var others: [SwlLoc: Int] = [:]
        for (k, o) in b.overloads.enumerated() { others[SwlLoc(node: o.loc.node, part: o.loc.part)] = k }
        for o in a.overloads {
            guard let k = others[SwlLoc(node: o.loc.node, part: o.loc.part)] else { continue }
            let p = b.overloads[k]
            if o.choice.kind == p.choice.kind, o.choice.decl == p.choice.decl { continue }
            if o.choice.kind != .decl || p.choice.kind != .decl { return .unknown }
            if common[SwlLoc(node: o.loc.node, part: o.loc.part)] == nil { continue }
            let w = weight(o.loc.node)
            let da = sema.decls[Int(o.choice.decl)], db = sema.decls[Int(p.choice.decl)]
            isSame = false
            var underA = false, underB = false
            if da.parent?.kind == .protocol, db.parent?.kind == .protocol, da.parent !== db.parent {
                isSame = true
                underA = sema.inherits(da.parent!, from: db.parent!)
                underB = sema.inherits(db.parent!, from: da.parent!)
            }
            if o.choice.isUnwrapped != p.choice.isUnwrapped {
                isSame = false
                if o.choice.isUnwrapped { y += w } else { x += w }
                continue
            }
            let sa = sema.isAsSpecializedOverload(da, db), sb = sema.isAsSpecializedOverload(db, da)
            if sa { x += w }
            if sb { y += w }
            if sa, sb, da.kind == .initializer, db.kind == .initializer {
                let ca = da.modifiers.contains(.convenience), cb = db.modifiers.contains(.convenience)
                if ca != cb { if cb { x += w } else { y += w } }
                else if ca, let na = da.nominalParent, let nb = db.nominalParent, na !== nb {
                    // The one of the subclass.
                    if isSubclass(sema.selfType(of: na), sema.selfType(of: nb)) { x += w } else if isSubclass(sema.selfType(of: nb), sema.selfType(of: na)) { y += w }
                }
            }
            func isInstance(_ d: SwlDecl) -> Bool { d.isInTypeContext && !d.isStatic && d.kind != .initializer && d.kind != .enumElement }
            if !isInstance(da), isInstance(db) { x += w }
            else if !isInstance(db), isInstance(da) { y += w }
            else if da.kind == .variable, db.kind == .function { x += w }
            else if db.kind == .variable, da.kind == .function { y += w }
            if !(refinesA && refinesB) {
                if isMoreConstrained(da, db) { refinesA = true }
                if isMoreConstrained(db, da) { refinesB = true }
            }
            if !(refinesA && refinesB), isSame, underA != underB { refinesA = underA; refinesB = underB }
            if types.text(da.name) == "??" {
                flattensA = da.module === sema.swift && object(sema.resultType(of: da)) != nil
                flattensB = db.module === sema.swift && object(sema.resultType(of: db)) != nil
            }
        }
        // Types of literals, joins, short initialisers, and arguments for type parameters.
        var next = 0
        for (serial, isConstructor, ta) in a.preferred {
            while next < b.preferred.count, b.preferred[next].serial < serial { next += 1 }
            guard next < b.preferred.count, b.preferred[next].serial == serial, ta != b.preferred[next].type else { continue }
            var ta = ta, tb = b.preferred[next].type
            if isConstructor {
                ta = withoutOptionals(ta); tb = withoutOptionals(tb)
                guard types.kind(ta) == .function, types.kind(tb) == .function else { continue }
                let pa = types.functionParams(ta), pb = types.functionParams(tb)
                guard pa.count == pb.count, zip(pa, pb).allSatisfy({ $0.flags.contains(.variadic) == $1.flags.contains(.variadic) }) else { continue }
                ta = types.tuple(pa.map { ($0.type, $0.label) })
                tb = types.tuple(pb.map { ($0.type, $0.label) })
                if ta == tb { continue }
            }
            if hasVariables(ta) || hasVariables(tb) { isSame = false; continue }
            let la = isSubtype(ta, tb), lb = isSubtype(tb, ta)
            if la || lb {
                if la { x += 1 }
                if lb { y += 1 }
                let na = unlabelled(ta), nb = unlabelled(tb)
                if na == nb {
                    if ta == na { x += 1; continue }
                    if tb == nb { y += 1; continue }
                }
                isSame = false
                continue
            }
            isSame = false
            // An archetype, whatever it stands for: also of `some P` and of what was in `any P`.
            func isArchetype(_ t: SwlType) -> Bool { [.param, .member, .opaque, .opened].contains(types.kind(t)) }
            let ga = isArchetype(ta), gb = isArchetype(tb)
            if ga != gb { if ga { y += 1 } else { x += 1 }; continue }
            if x == 0, y == 0 {
                if nominal(tb).map({ types.text($0.name) == "_OptionalNilComparisonType" }) == true { y += 1 }
                if nominal(ta).map({ types.text($0.name) == "_OptionalNilComparisonType" }) == true { x += 1 }
            }
        }
        #if SWL_TRACE
        trace("compare \(i) \(j): \(x) \(y) refines \(refinesA) \(refinesB) preferred " + a.preferred.map { "\($0.serial) \(sema.text($0.type))" }.joined(separator: ", ") + " | " + b.preferred.map { "\($0.serial) \(sema.text($0.type))" }.joined(separator: ", "))
        #endif
        if x == y {
            if refinesA { x += 1 }
            if refinesB { y += 1 }
        }
        if x == y {
            if flattensA { y += 1 }
            if flattensB { x += 1 }
        }
        if x != y { return x > y ? .better : .worse }
        return isSame ? .same : .unknown
    }
    private func isSubtype(_ a: SwlType, _ b: SwlType) -> Bool {
        if a == b { return true }
        // Tuples of parameters: with the same labels.
        if types.kind(a) == .tuple, types.kind(b) == .tuple {
            let x = types.tupleElements(a), y = types.tupleElements(b)
            return x.count == y.count && zip(x, y).allSatisfy { ($0.label == $1.label || $0.label.isEmpty) && isSubtype($0.type, $1.type) }
        }
        // `T?` for `U?` and for `U??`, `T` for `U?`: as `T` for `U`.
        var x = a, y = b, added = 0
        while let inner = object(y) { y = inner; added += 1 }
        while let inner = object(x) { x = inner; added -= 1 }
        if y != b, added >= 0 { return isSubtype(x, y) }
        if behavior(a) == .array, pointerKind(b) != nil { return false }
        if types.kind(a) == .function, types.kind(b) == .function {
            // canConvert only looks for what can't be; which of two is better has to be exact.
            let fa = functionFlags(a), fb = functionFlags(b)
            if fb.contains(.escaping), !fa.contains(.escaping) { return false }
            if fa.contains(.async), !fb.contains(.async) { return false }
            if fb.contains(.conventionC) && !fa.contains(.conventionC) || fa.contains(.thin) != fb.contains(.thin) { return false }
            let ta = throwsType(a), tb = throwsType(b)
            if ta != tb, !ta.isNone, ta != types.never {
                if tb.isNone || tb == types.never { return false }
                if tb != types.anyError, !isSubtype(ta, tb) { return false }
            }
            let x = types.functionParams(a), y = types.functionParams(b)
            return x.count == y.count && zip(x, y).allSatisfy { p, q in
                p.flags.contains(.variadic) == q.flags.contains(.variadic) && p.flags.contains(.inout) == q.flags.contains(.inout)
                    && (p.flags.contains(.inout) ? p.type == q.type : isSubtype(q.type, p.type))
            } && isSubtype(result(a), result(b))
        }
        if types.kind(a) == .existentialMetatype, types.kind(b) == .existentialMetatype { return isSubtype(argument(a, 0), argument(b, 0)) }
        // canConvert doesn't look at what an existential says of its associated types.
        if types.kind(a) == .existential, types.kind(b) == .existential {
            let given = types.existentialMembers(a)
            if !types.existentialMembers(b).allSatisfy({ m in given.contains { $0.member == m.member && $0.type == m.type } }) { return false }
        }
        return canConvert(a, b)
    }
    /// A type without its labels and without what its functions say of who owns their
    /// parameters. (getStrippedType: a parameter that says so keeps its own type)
    private func unlabelled(_ t: SwlType) -> SwlType {
        types.transform(t) { t in
            if types.kind(t) == .tuple { return types.tuple(types.tupleElements(t).map { (unlabelled($0.type), .empty) }) }
            guard types.kind(t) == .function else { return nil }
            var flags = functionFlags(t)
            if flags.contains(.conventionC) { flags = flags.subtracting(.conventionC).union(.thin) }
            return types.function(types.functionParams(t).map { p in
                p.flags.isDisjoint(with: [.owned, .noImplicitCopy]) ? SwlParam(type: unlabelled(p.type), flags: p.flags, label: p.label)
                    : SwlParam(type: p.type, flags: p.flags.subtracting([.owned, .noImplicitCopy]), label: p.label)
            }, unlabelled(result(t)), throwing: throwsOperand(t), flags)
        }
    }

    /// Whether a function's type parameters have to conform to more.
    private func isMoreConstrained(_ a: SwlDecl, _ b: SwlDecl) -> Bool {
        guard a.kind == b.kind, a.kind == .function || a.kind == .subscript else { return false }
        let pa = sema.genericParams(of: a), pb = sema.genericParams(of: b)
        guard !pa.isEmpty, pa.count == pb.count, let sa = sema.signature(of: a), let sb = sema.signature(of: b) else { return false }
        for (p, q) in zip(pa, pb) {
            // Without those that another one inherits: `Collection` is one, as `Sequence` is.
            let na = sema.canonical(sa.protocols(of: sema.type(of: p)).filter { !sema.isInvertible($0) }).count
            let nb = sema.canonical(sb.protocols(of: sema.type(of: q)).filter { !sema.isInvertible($0) }).count
            if na != nb { return na > nb }
        }
        return false
    }

    // MARK: Declarations

    /// Whether what this checker's declaration takes can be given to `b` too. The checker
    /// is one of its own, for the declaration `a`.
    func isAsSpecialized(_ a: SwlDecl, _ b: SwlDecl) -> Bool {
        let loc = SwlLoc(node: body.add(.none, SwlRange(0, 0)))
        allowsFree = true
        let context = b.isInTypeContext ? sema.contextParams(of: b.parent!) : []
        let all = context + (b.kind == .variable ? [] : sema.genericParams(of: b))
        var args: [SwlType] = []
        for p in all {
            let v = fresh(loc, .noescape)
            vars[index(v)].param = p.id
            args.append(v)
        }
        func open(_ t: SwlType) -> SwlType { sema.substitute(t, all, args) }
        for r in sema.signature(of: b)?.requirements ?? [] {
            if r.kind == .conformance, sema.isSendable(r.proto!) { continue }
            require(r, all, args, loc)
        }
        // The types they are in.
        if a.isInTypeContext, b.isInTypeContext, !(isOperator(a) && isOperator(b)), let na = a.nominalParent, let nb = b.nominalParent {
            let sa = sema.selfType(of: na), sb = open(sema.selfType(of: nb))
            if na === nb { require(.bind, sa, sb, loc) }
            else if na.kind == .class, nb.kind == .class {
                if isSubclass(sa, sb) { require(.subtype, sa, sb, loc) } else if isSubclass(sema.selfType(of: nb), sema.selfType(of: na)) { require(.subtype, sb, sa, loc) }
            } else if nb.kind == .protocol, b.parent === nb, na.kind != .protocol { if sema.conformance(of: sa, to: nb) != nil { requireConformance(sa, nb, loc) } }
        }
        var fewer = false, isWrong = false
        if a.kind == .variable {
            require(.subtype, sema.variableType(of: a), open(sema.variableType(of: b)), loc)
        } else {
            if a.kind == .function || a.kind == .initializer {
                let ta = sema.thrownType(of: a), tb = sema.thrownType(of: b)
                if !ta.isNone, !tb.isNone { require(.subtype, open(tb), ta, loc) }
            }
            let pa = sema.params(of: a), pb = sema.params(of: b)
            func isInstance(_ d: SwlDecl) -> Bool { d.isInTypeContext && !d.isStatic }
            if isInstance(a) != isInstance(b), a.kind == .function, b.kind == .function {
                let me = sema.selfType(of: isInstance(a) ? b.nominalParent ?? a.nominalParent! : a.nominalParent ?? b.nominalParent!)
                let list = isInstance(a) ? pb : pa
                if list.count == 1, list[0].type == me { return !isInstance(a) }
            }
            if pa.count > pb.count { return false }
            func plain(_ p: SwlParamDecl) -> SwlType {
                let t = p.flags.contains(.autoclosure) && types.kind(p.type) == .function ? result(p.type) : p.type
                return p.flags.contains(.inout) ? inout_(t) : t
            }
            func add(_ p: SwlParamDecl, _ q: SwlParamDecl) -> Bool {
                if p.flags.contains(.variadic) != q.flags.contains(.variadic) {
                    if p.flags.contains(.variadic) { return false }
                    fewer = true
                }
                require(.subtype, plain(p), open(plain(q)), loc)
                return true
            }
            let trailing = !pa.isEmpty && !pb.isEmpty && types.kind(pa.last!.type) == .function && types.kind(pb.last!.type) == .function
            let na = trailing ? pa.count - 1 : pa.count, nb = trailing ? pb.count - 1 : pb.count
            var at = 0
            for i in 0..<nb {
                if at == na {
                    if !pb[i].hasDefault, !pb[i].flags.contains(.variadic) { return false }
                    fewer = true
                    continue
                }
                if na - at < nb - i, pb[i].hasDefault { fewer = true; continue }
                if pb[i].flags.contains(.unwrapped), !pa[at].flags.contains(.unwrapped) { return false }
                if !add(pa[at], pb[i]) { return false }
                at += 1
            }
            if at < na { return false }
            if trailing, !add(pa.last!, pb.last!) { isWrong = true }
        }
        // Also those that adding the constraints has made already.
        if !isWrong, !failed, score[.valueToOptional] == 0 {
            var solutions: [SwlSolution] = []
            let m = mark()
            solve(&solutions, m)
            if solutions.contains(where: { $0.score[.valueToOptional] == 0 }) { return true }
        }
        return fewer
    }
}

extension SwlSema {
    /// Whether an overload is at least as specialised as another: whatever can be passed
    /// to `a` can be passed to `b`.
    /// Whether one generic function can be called wherever another can, with the same types:
    /// the other's type parameters are types in the first's.
    func isRefinement(_ a: SwlDecl, of b: SwlDecl) -> Bool {
        let key = Int64(a.id) << 32 | Int64(b.id)
        if let known = refinements[key] { return known }
        var bound: [SwlType: SwlType] = [:]
        func matches(_ x: SwlType, _ y: SwlType, _ depth: Int) -> Bool {
            if types.kind(y) == .param {
                if let known = bound[y] { return known == x }
                bound[y] = x
                return true
            }
            if x == y, !types.flags(y).contains(.hasParam) { return true }
            guard depth < SwlTypes.maxDepth, types.kind(x) == types.kind(y), types.payload(x) == types.payload(y), types.operandCount(x) == types.operandCount(y) else { return false }
            switch types.kind(x) {
            case .nominal, .lvalue, .metatype, .tuple:
                for i in 0..<types.operandCount(x) {
                    if types.kind(x) == .tuple, i % 2 == 1 { if types.operand(x, i) != types.operand(y, i) { return false }; continue }
                    if !matches(types.typeOperand(x, i), types.typeOperand(y, i), depth + 1) { return false }
                }
                return true
            case .function:
                let px = types.functionParams(x), py = types.functionParams(y)
                guard px.count == py.count else { return false }
                for (p, q) in zip(px, py) where p.flags != q.flags || !matches(p.type, q.type, depth + 1) { return false }
                return matches(types.typeOperand(x, 0), types.typeOperand(y, 0), depth + 1)
            default: return false
            }
        }
        let pa = params(of: a), pb = params(of: b)
        var answer = false
        if let sa = signature(of: a), let sb = signature(of: b), pa.count == pb.count, a.isStatic == b.isStatic {
            answer = zip(pa, pb).allSatisfy { $0.flags == $1.flags && matches($0.type, $1.type, 0) } && matches(resultType(of: a), resultType(of: b), 0)
            if answer {
                for r in sb.requirements {
                    let put = { (t: SwlType) -> SwlType in self.substitute(t) { bound[$0] } }
                    var q = r.with(put(r.subject), r.type.isNone ? r.type : put(r.type))
                    q.subject = sa.reduce(q.subject)
                    if !isSatisfied(q, sa) { answer = false; break }
                }
            }
        }
        refinements[key] = answer
        return answer
    }

    func isAsSpecializedOverload(_ a: SwlDecl, _ b: SwlDecl) -> Bool {
        let key = Int64(a.id) << 32 | Int64(b.id)
        if let known = specializedCache[key] { return known }
        let answer = compareOverloads(a, b)
        specializedCache[key] = answer
        return answer
    }
    private func compareOverloads(_ a: SwlDecl, _ b: SwlDecl) -> Bool {
        if a.kind != b.kind || a.kind.isType { return false }
        func isGeneric(_ d: SwlDecl) -> Bool {
            let own = genericParams(of: d)
            if own.count == 1, d.kind != .subscript, !thrownType(of: d).isNone, d.thrownType == type(of: own[0]) { return false }
            return !own.isEmpty
        }
        if a.kind != .variable {
            let ga = isGeneric(a), gb = isGeneric(b)
            if ga != gb { return gb }
        }
        let ea = a.parent?.kind == .extension && a.nominalParent?.kind == .protocol ? a.parent : nil
        let eb = b.parent?.kind == .extension && b.nominalParent?.kind == .protocol ? b.parent : nil
        if let ea, let eb {
            let x = isAsSpecialized(extension: ea, eb), y = isAsSpecialized(extension: eb, ea)
            if x != y { return x }
        } else if ea != nil || eb != nil { return eb != nil }
        let pa = a.parent?.kind == .protocol, pb = b.parent?.kind == .protocol
        if pa != pb { return pb }
        guard a.file >= 0 || b.file >= 0 else { return false }
        let checker = SwlExprChecker(self, a, front.files[Int(max(a.file, b.file, 0))])
        return checker.isAsSpecialized(a, b)
    }
}
