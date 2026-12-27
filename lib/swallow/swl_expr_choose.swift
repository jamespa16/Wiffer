// Which set of overloads to go through first, and which of them to prefer. After
// lib/Sema's CSOptimizer.cpp and CSDisjunction.cpp (swl_expr.swift). It matters twice:
// for time, and for the answer, since the search stops at the first group of overloads
// in which one works.

/// What is known of a call's set of overloads, and for which arguments and result: most of
/// it holds from one step of the search to the next.
struct SwlAnalysis {
    var isMade = false
    /// The last variable in `arguments`, `wanted` and `upper`, or -1. Once it is undone the next one
    /// with its number is another.
    var newest: Int32 = -1
    var arguments: [SwlType] = []
    var wanted = SwlType.none
    /// What `wanted` has to convert to.
    var upper: [SwlType] = []
    var disabled: [UInt64] = []
    var active: [Int] = []
    var isSupported = false
    var candidates: [[SwlCandidate]] = []
    var results: [SwlType] = []
    var info: SwlExprChecker.Info?
}
/// A type that an argument could have.
struct SwlCandidate: Equatable {
    var type: SwlType
    var isLiteral = false
}

extension SwlExprChecker {
    struct Info {
        var score: Int?
        var favored: [Int] = []
        var isSpeculative = false
    }
    private struct Options: OptionSet {
        let rawValue: UInt8
        static let onParam = Options(rawValue: 1)
        static let literal = Options(rawValue: 2)
        static let exactOnly = Options(rawValue: 4)
        static let interpolation = Options(rawValue: 8)
    }

    typealias Candidate = SwlCandidate
    func overloadDecl(_ c: SwlChoice) -> SwlDecl? { c.kind == .decl ? sema.decls[Int(c.decl)] : nil }
    func isOperator(_ d: SwlDecl) -> Bool { d.kind == .function && sema.isOperatorName(d.name) }
    private func isOperatorSet(_ id: Int32) -> Bool {
        guard let first = choices[Int(constraints[Int(id)].extra)].first, let d = overloadDecl(first) else { return false }
        return isOperator(d)
    }
    private func activeCount(_ id: Int32) -> Int {
        let set = constraints[Int(id)].extra
        // Upstream's repair (`unwrapEarly`) is a choice as well, which only a second attempt takes.
        let loc = constraints[Int(id)].loc
        let repairs = loc.part == .contextual && loc.node == unwrapped ? 1 : 0
        return disabledBits(set).reduce(choices[Int(set)].count + repairs) { $0 - $1.nonzeroBitCount }
    }
    fileprivate func isGeneric(_ d: SwlDecl) -> Bool { !sema.genericParams(of: d).isEmpty || d.isInTypeContext && !sema.contextParams(of: d.parent!).isEmpty }

    /// The disjunction to try next.
    func selectDisjunction() -> (id: Int32, favored: [Int])? {
        var list: [Int32] = []
        for id in scopeConstraints where states[Int(id)] != .retired && constraints[Int(id)].kind == .disjunction { list.append(id) }
        if list.isEmpty { return nil }
        // In the order of when they were looked at: which of them is best isn't transitive.
        list = inOrder(list)
        var infos: [Info] = []
        chains.removeAll(keepingCapacity: true)
        for id in list { infos.append(info(id)); if failed { return nil } }
        #if SWL_TRACE
        trace("sets " + list.indices.map { "@\(body[constraints[Int(list[$0])].loc.node].start) \(infos[$0].score.map { String($0) } ?? "-")/\(infos[$0].favored.count)/\(activeCount(list[$0]))" }.joined(separator: ", "))
        #endif
        var best = 0
        for i in list.indices.dropFirst() where isBefore(list[i], infos[i], list[best], infos[best]) { best = i }
        return (list[best], infos[best].favored)
    }
    private func isBefore(_ a: Int32, _ x: Info, _ b: Int32, _ y: Info) -> Bool {
        let na = activeCount(a), nb = activeCount(b)
        if na <= 1 || nb <= 1 { return na < nb }
        var sa = x.score, sb = y.score
        let oa = isOperatorSet(a), ob = isOperatorSet(b)
        if oa != ob {
            if oa, x.isSpeculative { sa = 0 }
            if ob, y.isSpeculative { sb = 0 }
        }
        if let sa, let sb, sa != sb { return sa > sb }
        var fa = (sa ?? 0) != 0 ? x.favored.count : 0, fb = (sb ?? 0) != 0 ? y.favored.count : 0
        if fa == fb, na != nb { return na < nb }
        fa = fa != 0 ? fa : na
        fb = fb != 0 ? fb : nb
        return fa < fb
    }

    /// The call that a set's choice is applied in.
    func application(of id: Int32) -> SwlConstraint? {
        let v = resolved(constraints[Int(id)].a)
        guard isVariable(v) else { return nil }
        var found: SwlConstraint?
        for c in varLists[index(v)] where c >= floor && states[Int(c)] != .retired && constraints[Int(c)].kind == .applicable && resolved(constraints[Int(c)].b) == v {
            if found != nil { return nil }
            found = constraints[Int(c)]
        }
        return found
    }

    private func shape(_ choice: SwlChoice, _ d: SwlDecl, _ isCompound: Bool) -> Parameters? {
        guard !d.kind.isStorage || d.kind == .subscript, d.kind != .enumElement || sema.hasPayload(d) else { return nil }
        // `T!` can be either, so there isn't one type to ask about.
        if d.isImplicitlyUnwrapped || choice.isUnwrapped { return nil }
        if !choice.base.isNone, d.isInTypeContext, !d.isStatic, d.kind == .function || d.kind == .subscript {
            let value = resolved(rvalue(choice.base))
            // Of a type parameter there is no type that could be asked about.
            if types.kind(value) == .metatype || types.kind(value) != .nominal { return nil }
        }
        let isOp = isOperator(d)
        let params = sema.params(of: d)
        var p = Parameters(params: params.enumerated().map { k, q in SwlParam(type: q.type, flags: q.flags, label: isOp || isCompound ? .empty : k < d.labels.count ? d.labels[k] : q.label) },
                           hasDefault: params.map(\.hasDefault), takesClosure: [])
        p.takesClosure = parameters(p.params, SwlOverload(loc: SwlLoc(node: 0), choice: choice, type: .none)).takesClosure
        return p
    }

    /// What a call of a choice gives, with the type it is called on for `Self` and for a
    /// class that an initialiser makes; nil without one.
    private func resultType(_ choice: SwlChoice, _ d: SwlDecl) -> SwlType? {
        let type = sema.resultType(of: d)
        let isMaking = d.kind == .initializer && d.nominalParent?.kind == .class
        if !isMaking, !types.contains(type, { self.types.kind($0) == .dynamicSelf }) { return type }
        guard !choice.base.isNone else { return nil }
        var base = resolved(rvalue(choice.base))
        if types.kind(base) == .metatype || types.kind(base) == .existentialMetatype { base = resolved(argument(base, 0)) }
        base = withoutOptionals(base)
        if isMaking { return object(type) == nil ? base : optional(base) }
        return types.transform(type) { self.types.kind($0) == .dynamicSelf ? base : nil }
    }
    /// What a variable can be, with the type of a key path whose parts are known.
    private func finalBindings(of v: Int) -> SwlBindingSet {
        var b = bindings(of: v)
        if isKeyPath(b) { _ = finalize(keyPath: &b) }
        return b
    }

    private func info(_ id: Int32) -> Info {
        let c = constraints[Int(id)]
        let set = c.extra
        let list = choices[Int(set)]
        if list.contains(where: \.isFavored) {
            return Info(score: 200, favored: list.indices.filter { list[$0].isFavored && !isDisabled(set, $0) })
        }
        guard list.contains(where: { $0.kind == .decl }) else { return Info() }
        guard let call = application(of: id) else {
            var up = parent(c.loc.node)
            if up >= 0, body[up].kind == .optionalEvaluation { up = parent(up) }
            guard up >= 0, [.binary, .prefixUnary, .postfixUnary, .unresolvedDot].contains(body[up].kind) else { return Info() }
            return Info(score: 100, favored: list.indices.filter { i in overloadDecl(list[i]).map { $0.kind == .variable || $0.kind == .enumElement && !sema.hasPayload($0) } ?? false })
        }
        guard types.kind(call.a) == .function else { failed = true; return Info() }
        let node = call.loc.node
        let isOp = body[node].kind == .binary || body[node].kind == .prefixUnary || body[node].kind == .postfixUnary
        let (labels, trailing) = written(node)
        let names = isOp ? [SwlName](repeating: .empty, count: labels.count) : labels
        let last = isOp ? nil : trailing
        let isCompound = body[c.loc.node].flags.contains(.compound)
        let arguments = types.functionParams(call.a).map { simplify($0.type) }
        let wanted = simplify(result(call.a))
        func bindings(_ p: Parameters) -> [[Int32]]? {
            if let last {
                return matchArguments(names, p, trailing: last, forward: true) ?? matchArguments(names, p, trailing: last, forward: false)
            }
            return matchArguments(names, p, trailing: nil, forward: true)
        }

        // Rule out what can't take these arguments; what was found for them before holds.
        while analyses.count <= Int(set) { analyses.append(SwlAnalysis()) }
        var known = analyses[Int(set)]
        // What the result has to convert to, as far as that's known.
        let upper = isVariable(wanted) ? upperTypes(of: index(wanted)) : [rvalue(wanted)]
        let isKnown = known.isMade && known.wanted == wanted && known.upper == upper && known.arguments == arguments && known.disabled == disabledBits(set)
        work += isKnown ? 1 : list.count
        if !isKnown { for (i, choice) in list.enumerated() where !isDisabled(set, i) {
            guard let d = overloadDecl(choice), let p = shape(choice, d, isCompound), let out = resultType(choice, d), let found = bindings(p) else { continue }
            let signature = sema.signature(of: d)
            var isBad = false
            for (k, param) in p.params.enumerated() where found[k].count == 1 && !param.flags.contains(.variadic) {
                var type = param.type
                if param.flags.contains(.autoclosure), types.kind(type) == .function { type = result(type) }
                if param.flags.contains(.inout) { type = inout_(type) }
                if !canConvert(arguments[Int(found[k][0])], type, SwlPattern(signature: signature, isSource: false)) { isBad = true; break }
            }
            if !isBad, upper.contains(where: { !canConvert(out, $0, SwlPattern(signature: signature, isSource: true)) }) { isBad = true }
            #if SWL_TRACE
            if isBad { trace("  can't be " + sema.key(d) + " " + sema.describe(d)) }
            #endif
            if isBad { disable(set, i) }
        } }
        let active = isKnown ? known.active : list.indices.filter { !isDisabled(set, $0) }
        if active.isEmpty { failed = true; return Info() }
        if active.count == 1 { return Info(score: 0) }
        if !isKnown {
            known = SwlAnalysis(isMade: true, arguments: arguments, wanted: wanted, upper: upper, disabled: disabledBits(set), active: active)
            for t in arguments + [wanted] + upper { variables(in: t) { known.newest = max(known.newest, Int32($0)) } }
            newestAnalysed = max(newestAnalysed, known.newest)
            analyses[Int(set)] = known
        }

        // The only one with as many parameters as there are arguments.
        if body[c.loc.node].kind == .unresolvedName, c.loc.part == .node {
            let all = body.alternatives[Int(body[c.loc.node].decl)]
            if all.reduce(0, { $0 + (!$1.kind.isStorage && sema.params(of: $1).count == labels.count ? 1 : 0) }) <= 1 {
                var favored: [Int] = [], isVariadic = false
                for i in active where !list[i].isUnavailable && !list[i].isDisfavored {
                    guard let d = overloadDecl(list[i]) else { continue }
                    if d.kind.isStorage {
                        if let f = functionType(ofVariable: d, list[i], node), types.functionParams(f).count == labels.count { favored.append(i) }
                        continue
                    }
                    if sema.genericParams(of: d).contains(where: { $0.modifiers.contains(.pack) }) { isVariadic = true; continue }
                    let params = sema.params(of: d)
                    if params.count == labels.count || params.reduce(0, { $0 + ($1.hasDefault ? 0 : 1) }) == labels.count { favored.append(i) }
                }
                if !isVariadic, !favored.isEmpty { return Info(score: 1, favored: favored) }
            }
        }
        if let one = unaryInfo(id, node, list, active, isOp) { return one }
        if !isKnown {
            known.isSupported = isSupported(list, active)
            analyses[Int(set)].isSupported = known.isSupported
        }
        if !known.isSupported { return Info() }

        // What the arguments and the result could be.
        var candidates: [[Candidate]] = []
        var hasCandidates = false, hasFirm = false
        for (i, argument) in arguments.enumerated() {
            var levels = 0, type = argument, found: [Candidate] = []
            if hasVariables(type) {
                var inner = type, n = 0
                while let next = object(inner) { inner = resolved(next); n += 1 }
                if isVariable(inner) { type = inner; levels = n }
            }
            func wrapped(_ t: SwlType) -> SwlType { var t = t; for _ in 0..<levels { t = optional(t) }; return t }
            if isVariable(type) {
                let v = vars[index(type)]
                if v.param >= 0 || v.loc.part == .ternary { candidates.append([]); continue }
                let b = finalBindings(of: index(type))
                for x in b.bindings { found.append(Candidate(type: wrapped(x.type))) }
                for l in b.literals where !l.type.isNone { found.append(Candidate(type: wrapped(l.type), isLiteral: true)) }
                if v.loc.part == .result { let chain = chainType(v.loc.node); if !chain.isNone { found.append(Candidate(type: chain, isLiteral: true)) } }
            } else { found.append(Candidate(type: type)) }
            _ = i
            hasCandidates = hasCandidates || !found.isEmpty
            hasFirm = hasFirm || found.contains { !$0.isLiteral }
            candidates.append(found)
        }
        var results: [SwlType] = []
        let name = types.text(overloadDecl(list[0])?.name ?? .empty)
        if isVariable(wanted) {
            let b = finalBindings(of: index(wanted))
            if !b.isViable, name == "??" {
                for x in varLists[index(wanted)] where x >= floor && states[Int(x)] != .retired && constraints[Int(x)].kind == .optionalObject && resolved(constraints[Int(x)].a) == wanted { return Info() }
            }
            for x in b.bindings { results.append(x.type) }
            for (other, _) in b.subtypeOf where vars[other].loc.part == .ternary && body[vars[other].loc.node].kind == .ternary {
                for x in finalBindings(of: other).bindings { results.append(x.type) }
            }
        } else { results.append(wanted) }
        if isKnown, let info = known.info, known.candidates == candidates, known.results == results { return info }
        work += list.count
        let onlyGuesses = hasCandidates && !hasFirm
        let isOpSet = overloadDecl(list[0]).map { isOperator($0) } ?? false
        let usesResult = isOpSet && !["==", "!=", "<", "<=", ">", ">="].contains(name)

        var best = 0
        var favored: [(index: Int, score: Int)] = []
        next: for i in active where !list[i].isUnavailable {
            guard let d = overloadDecl(list[i]), let p = shape(list[i], d, isCompound), let out = resultType(list[i], d), let found = bindings(p) else { continue }
            let signature = sema.signature(of: d)
            let exact = onlyGuesses && (!usesResult || results.isEmpty)
            var score = 0, defaulted = 0
            for (k, param) in p.params.enumerated() {
                if found[k].isEmpty { defaulted += 1; continue }
                if found[k].count > 1 { continue next }
                let a = Int(found[k][0])
                if candidates[a].isEmpty || param.flags.contains(.variadic) { continue }
                var type = param.type
                if param.flags.contains(.autoclosure), types.kind(type) == .function { type = result(type) }
                if types.kind(withoutOptionals(type)) == .function { continue }
                var top = 0, misses = 0
                for candidate in candidates[a] {
                    if top == 100 { break }
                    if param.flags.contains(.inout), types.kind(candidate.type) != .lvalue { misses += 1; continue }
                    var options: Options = .onParam
                    if candidate.isLiteral { options.insert(.literal) }
                    if exact { options.insert(.exactOnly) }
                    if strippedKind(argumentNode(node, a)) == .interpolatedString { options.insert(.interpolation) }
                    let s = match(signature, d, k, rvalue(candidate.type), type, options)
                    if s > 0 { top = max(top, s); continue }
                    if !hasVariables(candidate.type) { misses += 1 }
                }
                if misses == candidates[a].count { continue next }
                score += top
            }
            if defaulted == p.params.count { continue }
            score /= p.params.count - defaulted
            if usesResult, score > 0 || !hasCandidates, results.contains(where: { match(signature, d, -1, out, $0, []) > 0 }) { score += 100 }
            if score > 0 {
                if p.params.count == 2, isOperator(d), ["+", "-", "*", "/", "%", "&+", "&-", "&*"].contains(types.text(d.name)), !types.flags(out).contains(.hasParam), p.params.allSatisfy({ $0.type == out }) { score += 1 }
                favored.append((i, score))
                best = max(best, score)
            }
        }
        let isGuess = onlyGuesses && (!usesResult || !results.contains { $0 != doubleType })
        let info = Info(score: best, favored: favored.filter { $0.score == best }.map(\.index), isSpeculative: isGuess)
        known.candidates = candidates
        known.results = results
        known.info = info
        analyses[Int(set)] = known
        return info
    }

    /// `f(x)` where only the argument's type can tell: an exact match settles it.
    private func unaryInfo(_ id: Int32, _ call: Int32, _ list: [SwlChoice], _ active: [Int], _ isOp: Bool) -> Info? {
        let children = body.children(call)
        guard body[call].kind != .subscriptRef, body[call].kind != .keyPathSubscript, children.count == 2, body[children[1]].label.isEmpty else { return nil }
        if list.contains(where: { c in
            guard let d = overloadDecl(c) else { return false }
            return d.parent?.kind == .protocol || !c.isDisfavored && sema.genericParams(of: d).contains { $0.modifiers.contains(.pack) }
        }) { return nil }
        let node = constraints[Int(id)].loc.node
        if body[node].kind == .unresolvedName, constraints[Int(id)].loc.part == .node {
            if body.alternatives[Int(body[node].decl)].reduce(0, { $0 + (!$1.kind.isStorage && sema.params(of: $1).count == 1 ? 1 : 0) }) >= 2 { return nil }
        }
        var argument = children[1]
        while body[argument].kind == .paren { argument = body[argument].first }
        // As it was when the constraints were made: what came out since doesn't count.
        var type = rvalue(part(argument))
        let kind = body[argument].kind
        var isLiteral = false
        switch kind {
        case .declRef, .call, .prefixUnary, .postfixUnary, .subscriptRef: break
        case .binary: type = chainType(argument); if type.isNone { return Info() }
        case .integerLiteral, .floatLiteral, .booleanLiteral, .stringLiteral, .interpolatedString, .magicLiteral, .nilLiteral:
            isLiteral = true
            type = literalType(argument)
            if type.isNone { return Info() }
        case .unresolvedDot: if hasVariables(type) { return Info() }
        default: return Info()
        }
        if hasVariables(type) { return Info() }
        let favored = active.filter { i in
            guard !list[i].isDisfavored, !list[i].isUnavailable, let d = overloadDecl(list[i]) else { return false }
            var params = [SwlParam]()
            if !d.kind.isStorage || d.kind == .subscript { params = sema.params(of: d).map { SwlParam(type: $0.type, flags: $0.flags, label: $0.label) } }
            else if let f = functionType(ofVariable: d, list[i], node) { params = types.functionParams(f) }
            guard params.count == 1 else { return false }
            if params[0].flags.rawValue != 0, isLiteral || kind == .binary { return false }
            // `T` of the function isn't the `T` of the body, though both may be its first.
            return params[0].type == type && !types.flags(type).contains(.hasParam)
        }
        return Info(score: favored.isEmpty ? 0 : 100, favored: favored)
    }
    /// The type of a variable that is a function and can't be set here.
    private func functionType(ofVariable d: SwlDecl, _ choice: SwlChoice, _ node: Int32) -> SwlType? {
        guard d.kind == .variable, !d.isImplicitlyUnwrapped, !choice.isUnwrapped else { return nil }
        let type = localTypes[d.id] ?? sema.variableType(of: d)
        guard types.kind(type) == .function else { return nil }
        let isMeta = types.kind(resolved(rvalue(choice.base))) == .metatype
        return isSettable(d, isMeta ? .none : choice.base, node) ? nil : type
    }
    private func literalType(_ node: Int32) -> SwlType {
        guard body[node].kind != .nilLiteral, let name = literalProtocol(node) else { return .none }
        return proto(name).map { defaultType(ofLiteral: $0.id) } ?? .none
    }
    func literalProtocol(_ node: Int32) -> String? {
        switch body[node].kind {
        case .integerLiteral: return "ExpressibleByIntegerLiteral"
        case .floatLiteral: return "ExpressibleByFloatLiteral"
        case .booleanLiteral: return "ExpressibleByBooleanLiteral"
        case .nilLiteral: return "ExpressibleByNilLiteral"
        case .stringLiteral: return stringProtocol(node)
        case .interpolatedString: return "ExpressibleByStringInterpolation"
        case .magicLiteral: return body[node].decl == 1 ? "ExpressibleByIntegerLiteral" : "ExpressibleByStringLiteral"
        default: return nil
        }
    }

    /// The one type that every part of `a + b * 2` has, or none. Each part is looked at once
    /// for all the operators of a selection; a part that can't be told has no types.
    private func chainType(_ node: Int32) -> SwlType {
        func partial(_ found: inout [(type: SwlType, isLiteral: Bool)], _ type: SwlType, _ isLiteral: Bool) {
            if isLiteral, type == intType { if found.contains(where: { $0.type == doubleType || $0.type == known("Float") }) { return } }
            else if isLiteral, type == doubleType { found.removeAll { $0.type == intType && $0.isLiteral } }
            if !found.contains(where: { $0.type == type && $0.isLiteral == isLiteral }) { found.append((type, isLiteral)) }
        }
        var stack: [(node: Int32, isDone: Bool)] = [(node, false)]
        while let (id, isDone) = stack.popLast() {
            if chains[id] != nil { continue }
            work += 1
            let n = body[id]
            var found: [(type: SwlType, isLiteral: Bool)] = []
            switch n.kind {
            case .binary, .prefixUnary, .postfixUnary, .paren:
                let parts = n.kind == .paren ? [n.first] : Array(body.children(id).dropFirst())
                if n.kind != .paren {
                    guard body[n.first].kind == .unresolvedName, let op = body.alternatives[Int(body[n.first].decl)].first, ["+", "-", "*", "/", "%"].contains(types.text(op.name)) else { break }
                }
                if !isDone {
                    stack.append((id, true))
                    for p in parts { stack.append((p, false)) }
                    continue
                }
                for p in parts.reversed() {
                    guard let known = chains[p], !known.isEmpty else { found = []; break }
                    for x in known { partial(&found, x.type, x.isLiteral) }
                }
            case .integerLiteral, .floatLiteral, .stringLiteral, .booleanLiteral, .interpolatedString, .magicLiteral:
                partial(&found, literalType(id), true)
            case .unresolvedDot, .declRef:
                if let type = nodeType(id), !hasVariables(type) { partial(&found, type, false) }
            default: break
            }
            chains[id] = found
        }
        let found = chains[node] ?? []
        return found.count == 1 ? found[0].type : .none
    }
    /// The type that was generated for a node of the expression being solved.
    func nodeType(_ id: Int32) -> SwlType? {
        if Int(id) < typedAt.count {
            let i = Int(typedAt[Int(id)])
            if i >= 0, i < typed.count, typed[i].node == id { return simplify(typed[i].type) }
        }
        guard let i = typed.lastIndex(where: { $0.node == id }) else { return nil }
        while typedAt.count <= Int(id) { typedAt.append(-1) }
        typedAt[Int(id)] = Int32(i)
        return simplify(typed[i].type)
    }

    private func isSupported(_ list: [SwlChoice], _ active: [Int]) -> Bool {
        guard let first = overloadDecl(list[0]) else { return false }
        if isOperator(first) {
            switch types.text(first.name) {
            case "+", "-", "*", "/", "%", "&+", "&-", "&*", "==", "!=", "<", "<=", ">", ">=", "&", "|", "^", "~", "<<", ">>", "&<<", "&>>", "??", "&&", "||": return true
            default:
                return list.contains { c in
                    let name = overloadDecl(c)?.nominalParent.map { types.text($0.name) } ?? ""
                    return name.utf8.starts(with: "SIMD".utf8)
                }
            }
        }
        if first.kind == .initializer, let nominal = first.nominalParent {
            switch types.text(nominal.name) {
            case "Int", "Int8", "Int16", "Int32", "Int64", "UInt", "UInt8", "UInt16", "UInt32", "UInt64", "Float", "Double", "Float80": if nominal.module === sema.swift { return true }
            default: break
            }
        }
        for i in active {
            guard let d = overloadDecl(list[i]), !d.isImplicitlyUnwrapped, d.kind != .variable, d.kind != .enumElement || sema.hasPayload(d) else { return false }
            if !isGeneric(d) { continue }
            for r in sema.signature(of: d)?.requirements ?? [] where r.kind == .sameType { return false }
            for p in sema.params(of: d) where types.kind(p.type) != .param && types.flags(p.type).contains(.hasParam) { return false }
        }
        return true
    }

    /// How well a type goes with the type of parameter `i`, from 0 to 100; with -1, how the
    /// overload's result goes with what is wanted. Type parameters in `param` are the
    /// overload's in the first case, and those of the code around it in the second.
    private func match(_ s: SwlSignature?, _ d: SwlDecl, _ i: Int, _ candidate: SwlType, _ param: SwlType, _ options: Options) -> Int {
        if options.contains(.exactOnly) {
            if options.contains(.literal), isUnbound(candidate) { return types.kind(param) == .nominal && types.payload(param) == types.payload(candidate) ? 30 : 0 }
            return candidate != param || types.flags(param).contains(.hasParam) ? 0 : options.contains(.literal) ? 30 : 100
        }
        let isOpen = i >= 0 && types.flags(param).contains(.hasParam)
        if candidate == param, !types.flags(param).contains(.hasParam) { return options.contains(.literal) ? 30 : 100 }
        let isOp = isOperator(d)
        if options.contains(.literal) {
            if types.flags(param).contains(.hasParam) || types.kind(param) == .existential {
                if match(s, d, i, candidate, param, options.subtracting(.literal)) == 0 { return 0 }
                return isOp && object(param) != nil ? 20 : 30
            }
            func takes(_ name: String) -> Bool { proto(name).map { conforms(param, $0) } ?? false }
            if candidate == intType, takes("ExpressibleByIntegerLiteral") { return 30 }
            if candidate == doubleType, takes("ExpressibleByFloatLiteral") { return 30 }
            if candidate == boolType, takes("ExpressibleByBooleanLiteral") { return 30 }
            if candidate == stringType, takes(options.contains(.interpolation) ? "ExpressibleByStringInterpolation" : "ExpressibleByStringLiteral") { return 30 }
            // Also `Array` without its argument, which is what a literal brings.
            if isNominal(candidate, arrayDecl), takes("ExpressibleByArrayLiteral") { return 30 }
            if isNominal(candidate, dictionaryDecl), takes("ExpressibleByDictionaryLiteral") { return 30 }
            return 0
        }
        var a = candidate, b = param, na = 0, nb = 0
        while let next = object(a) { a = next; na += 1 }
        while let next = object(b) { b = next; nb += 1 }
        if na > 0 || nb > 0 {
            guard nb == 0 && isOpen && types.kind(b) == .param || nb >= na else { return 0 }
            let score = match(s, d, i, a, b, options)
            return score > 0 && isOp && nb > na ? score - 10 : score
        }
        if types.kind(param) == .existential, !isOpen, !hasVariables(candidate) {
            // The overload's own T: every protocol is good, but nothing says that it is a class.
            if i < 0, types.isTypeParameter(candidate) {
                if !SwlExistentialFlags(rawValue: types.payload(param)).contains(.anyObject), SwlType(id: types.operand(param, 0)).isNone { return isOp ? 90 : 100 }
            } else if fits(candidate, existential: param) { return isOp ? 90 : 100 }
        }
        if behavior(param) == .class, isSubclass(candidate, param, SwlPattern(signature: s, isSource: i < 0)) { return 100 }
        if options.contains(.onParam), behavior(candidate) == .array, pointerKind(param) != nil { return 100 }
        if types.kind(candidate) == .tuple, types.kind(param) == .tuple, types.operandCount(candidate) == types.operandCount(param) { return 100 }
        func instance(_ t: SwlType) -> SwlType { [.metatype, .existentialMetatype].contains(types.kind(t)) ? argument(t, 0) : t }
        if types.kind(param) == .existentialMetatype, types.kind(candidate) == .existentialMetatype || types.kind(candidate) == .metatype && types.kind(instance(candidate)) != .existential, fits(argument(candidate, 0), existential: argument(param, 0)) { return isOp ? 90 : 100 }
        if options.contains(.onParam), types.kind(instance(rvalue(candidate))) == .existential, types.kind(instance(param)) == .param, canOpen(d, i, instance(param), instance(rvalue(candidate))) { return isOp ? 90 : 100 }
        if isOpen, types.isTypeParameter(param) {
            guard let s else { return 0 }
            func byProtocols() -> Int {
                // `Array` without its argument conforms to whatever some array does.
                let open = isUnbound(candidate) ? nominal(candidate) : nil
                return s.protocols(of: param).allSatisfy { p in open.map { sema.isInvertible(p) || sema.conformances(of: $0).entries[p.id] != nil } ?? conforms(candidate, p) && !isUnavailable(candidate, p) } ? 70 : 0
            }
            if hasVariables(candidate) || isUnbound(candidate) || types.kind(param) != .param { return byProtocols() }
            var mine: [SwlRequirement] = [], isMixed = false
            for r in s.requirements {
                // Upstream doesn't count it either.
                if r.kind == .conformance, r.proto!.name == sema.names.Deinitable, r.proto!.module === sema.swift { continue }
                var roots: [SwlType] = []
                func note(_ t: SwlType) { _ = types.contains(t) { x in if self.types.kind(x) == .param, !roots.contains(x) { roots.append(x) }; return false } }
                note(r.subject)
                if r.kind == .superclass || r.kind == .sameType { note(r.type) }
                if roots.contains(param) { mine.append(r); if roots.count > 1 { isMixed = true } }
            }
            if mine.isEmpty { return 70 }
            if isMixed { return byProtocols() }
            for r in mine {
                func put(_ t: SwlType) -> SwlType { sema.substitute(t) { $0 == param ? candidate : nil } }
                var q = r.with(put(r.subject), r.type.isNone ? r.type : put(r.type))
                q.subject = reduce(q.subject)
                if !q.type.isNone { q.type = reduce(q.type) }
                if q.subject.isError || !sema.isSatisfied(q, signature) { return 0 }
                if r.kind == .conformance, r.subject == param, isUnavailable(candidate, r.proto!) { return 0 }
            }
            return isOp ? 90 : 100
        }
        if isOpen, types.kind(candidate) == .nominal, types.kind(param) == .nominal, types.payload(candidate) == types.payload(param) {
            return hasVariables(candidate) ? 80 : isOp ? 90 : 100
        }
        return 0
    }

    // MARK: Trying them

    /// The step that goes through the overloads: the favoured ones, the rest, then
    /// unavailable ones.
    func choiceStep(_ id: Int32, _ favored: [Int]) -> SwlChoiceStep {
        let c = constraints[Int(id)]
        let list = choices[Int(c.extra)]
        retire(id)
        var parts: [[Int]] = [[], [], []]
        var late: [Int] = []
        var favored = favored
        if favored.isEmpty, let one = moreSpecialized(id, c, list) { favored = [one] }
        var plain: [Int] = []
        for i in list.indices where !isDisabled(c.extra, i) {
            if favored.contains(i) { parts[0].append(i) }
            else if overloadDecl(list[i])?.kind == .variable { parts[1].append(i) }
            else if list[i].isDisfavored { late.append(i) }
            else if list[i].isUnavailable { parts[2].append(i) }
            else { plain.append(i) }
        }
        parts[1] += plain + late
        return SwlChoiceStep(c, list, parts, score)
    }
    /// Whether a choice need not be tried after what `step` has found.
    fileprivate func isNeedless(_ choice: SwlChoice, _ d: SwlDecl?, isGeneric: Bool, _ step: SwlChoiceStep) -> Bool {
        if choice.isUnavailable { return true }
        if choice.isDisfavored, let last = step.last, last.score[.hole] == 0, last.score[.unavailable] == 0, last.score[.forwardTrailing] == 0, last.score[.disfavored] == 0 { return true }
        guard isGeneric, let d else { return false }
        // What takes the same and less.
        if let last = step.last, let other = overloadDecl(step.list[last.choice]), last.score == step.before, isSpecific(other.name), sema.isRefinement(other, of: d) { return true }
        if let best = step.bestPlain, ![.forceUnchecked, .unavailable, .userConversion, .functionConversion].contains(where: { (k: SwlScore.Kind) in best[k] > 0 }) {
            if !(best[.valueConversion] > 0 && sema.params(of: d).count == 1) { return true }
        }
        return false
    }

    /// Arithmetic, bitwise and shift operators.
    private func isSpecific(_ name: SwlName) -> Bool {
        ["+", "-", "*", "/", "%", "&+", "&-", "&*", "&", "|", "^", "~", "<<", ">>", "&<<", "&>>"].contains(types.text(name))
    }
    /// Of two generic functions that are left, the one that is more specialized: the other
    /// is only tried if that doesn't work.
    private func moreSpecialized(_ id: Int32, _ c: SwlConstraint, _ list: [SwlChoice]) -> Int? {
        let bits = disabledBits(c.extra)
        guard list.count - bits.reduce(0, { $0 + $1.nonzeroBitCount }) == 2 else { return nil }
        let left = list.indices.filter { !isDisabled(c.extra, $0) }
        guard let a = overloadDecl(list[left[0]]), let b = overloadDecl(list[left[1]]), !list[left[0]].isFavored, !list[left[1]].isFavored else { return nil }
        if let call = application(of: id), types.functionParams(call.a).contains(where: { p in
            let t = resolved(p.type)
            guard isVariable(t) else { return false }
            let kind = vars[index(t)].literal >= 0 ? body[vars[index(t)].loc.node].kind : .none
            return kind == .integerLiteral || kind == .floatLiteral
        }) { return nil }
        let any = types.existential([])
        for (d, i) in [(a, left[0]), (b, left[1])] {
            guard d.kind == .function || d.kind == .initializer, !sema.genericParams(of: d).isEmpty, !list[i].isDisfavored else { return nil }
            let own = sema.genericParams(of: d)
            if own.count == 1, sema.thrownType(of: d) == sema.type(of: own[0]) { return nil }
            if ([sema.resultType(of: d)] + sema.params(of: d).map(\.type)).contains(where: { t in types.contains(t) { $0 == any || self.object($0) != nil } }) || d.modifiers.contains(.failable) { return nil }
        }
        let x = sema.isAsSpecializedOverload(a, b), y = sema.isAsSpecializedOverload(b, a)
        return x == y ? nil : x ? left[0] : left[1]
    }

    /// Takes one of a disjunction's choices.
    func attempt(_ choice: SwlChoice, _ i: Int, _ c: SwlConstraint) {
        switch choice.kind {
        case .decl, .tupleElement, .typeValue, .function, .keyPath: resolve(choice, c.a, c.loc, set: c.extra, i)
        case .type:
            if i == 1 { score.add(.forceUnchecked); forcedNodes.append(c.loc.node) }
            require(.bind, c.a, choice.base, c.loc)
        case .result: require(.bind, c.a, choice.base, c.loc)
        case .coercion: require(.conversion, c.a, choice.base, c.loc)
        case .bridging: failed = true
        case .direction:
            var call = c
            call.kind = .applicable
            call.extra = -1
            call.trailing = choice.decl == 1 ? .forward : .backward
            if simplifyApplicable(call) == .failed { failed = true }
        case .restriction:
            switch simplify(restriction: choice.restriction, resolved(c.a), resolved(c.b), c.relation, c.loc) {
            case .failed: failed = true
            case .solved: break
            case .unsolved:
                var one = c
                one.kind = c.relation
                one.restriction = choice.restriction
                one.extra = -1
                add(one)
            }
        }
    }
}

/// One overload, or other choice, after the other.
final class SwlChoiceStep: SwlStep {
    let constraint: SwlConstraint
    let list: [SwlChoice]
    let parts: [[Int]]
    var part = 0, at = 0
    /// The last that worked, with the best score it led to.
    var last: (choice: Int, score: SwlScore)?
    var bestPlain: SwlScore?
    let before: SwlScore
    var tried: (mark: SwlMark, choice: Int, solutions: Int)?

    init(_ constraint: SwlConstraint, _ list: [SwlChoice], _ parts: [[Int]], _ score: SwlScore) {
        self.constraint = constraint
        self.list = list
        self.parts = parts
        before = score
    }
    override func next(_ c: SwlExprChecker, _ goals: inout [SwlSearch]) -> Bool {
        if let tried {
            c.undo(to: tried.mark)
            self.tried = nil
            let goal = goals[goals.count - 1]
            note(c, tried.choice, goal.solutions[tried.solutions...], goal.base.score)
        }
        while part < parts.count {
            if at == 0, let last, last.score[.unavailable] == before[.unavailable] { return false }
            while at < parts[part].count {
                let i = parts[part][at]
                at += 1
                if c.isTooComplex { return false }
                let choice = list[i]
                // `T?` to `T?` that worked needs no `T` to `T?`.
                if let last, choice.kind == .restriction {
                    if choice.restriction == .optionalToOptional { return false }
                    if list[last.choice].restriction == .arrayToPointer, choice.restriction == .inoutToPointer { return false }
                }
                let d = c.overloadDecl(choice)
                if c.isNeedless(choice, d, isGeneric: d.map { c.isOperator($0) && c.isGeneric($0) } ?? false, self) { continue }
                let m = c.mark()
                c.attempt(choice, i, constraint)
                #if SWL_TRACE
                c.trace("try @\(c.body[constraint.loc.node].start) \(choice.kind) " + (d.map { c.sema.key($0) + " " + c.sema.describe($0) } ?? "\(choice.restriction) \(c.sema.text(choice.base))") + (part == 0 ? " favoured" : "") + (c.failed ? " FAILED" : ""))
                #endif
                if !c.failed { tried = (m, i, goals[goals.count - 1].solutions.count); return true }
                c.undo(to: m)
            }
            part += 1
            at = 0
        }
        return false
    }
    /// What a choice led to.
    private func note(_ c: SwlExprChecker, _ i: Int, _ solutions: ArraySlice<SwlSolution>, _ around: SwlScore) {
        guard var top = solutions.first?.score else { return }
        for s in solutions where s.score < top { top = s.score }
        // A solution of a part has only the part's score; `before` is all of it.
        top = top + around
        last = (i, top)
        guard let d = c.overloadDecl(list[i]), c.isOperator(d), !c.isGeneric(d) else { return }
        let params = c.sema.params(of: d)
        if params.count != 2 || params[0].type == params[1].type, bestPlain == nil || top < bestPlain! { bestPlain = top }
    }
}
