// Applying functions: which argument is for which parameter, initialisers called by a
// type's name, closures given their type. After matchCallArguments,
// simplifyApplicableFnConstraint and resolveClosure in lib/Sema's CSSimplify.cpp
// (swl_expr.swift).

/// A generic parameter that an existential was opened for in a call.
struct SwlOpenedParameter {
    var variable: SwlType
    /// The existential, and what stands for the value in it.
    var existential: SwlType
    var type: SwlType
}

extension SwlExprChecker {
    // MARK: Arguments to parameters

    struct Parameters {
        var params: [SwlParam]
        var hasDefault: [Bool]
        /// It takes an unlabelled trailing closure.
        var takesClosure: [Bool]
    }
    /// What is known of the parameters of the function that a node refers to.
    func parameters(_ list: [SwlParam], _ chosen: SwlOverload?, isCurried: Bool = false) -> Parameters {
        var out = Parameters(params: list, hasDefault: Array(repeating: false, count: list.count), takesClosure: Array(repeating: true, count: list.count))
        guard let chosen, chosen.choice.kind == .decl, !isCurried else { return out }
        let d = sema.decls[Int(chosen.choice.decl)]
        guard !d.kind.isStorage || d.kind == .subscript else { return out }
        let params = sema.params(of: d)
        guard params.count == list.count else { return out }
        for (i, p) in params.enumerated() {
            out.hasDefault[i] = p.hasDefault
            var t = withoutOptionals(p.type)
            if p.flags.contains(.autoclosure), types.kind(t) == .function { t = withoutOptionals(result(t)) }
            out.takesClosure[i] = !p.flags.contains(.inout) && types.kind(t) == .function
        }
        return out
    }
    private func takesClosureBackward(_ p: SwlParam) -> Bool {
        let t = withoutOptionals(resolved(p.type))
        return types.kind(t) == .function || isVariableOrMember(t) || t == types.existential([])
    }

    /// Which arguments each parameter gets, or nil if they don't fit. `trailing` is the
    /// index of the unlabelled trailing closure.
    func matchArguments(_ labels: [SwlName], _ p: Parameters, trailing: Int?, forward: Bool) -> [[Int32]]? {
        let n = labels.count
        var claimed = [Bool](repeating: false, count: n)
        var count = 0
        var out = [[Int32]](repeating: [], count: p.params.count)
        var isOutOfOrder = false
        func skip(_ from: Int) -> Int { var i = from; while i < n, claimed[i] { i += 1 }; return i }
        func claim(_ i: Int) -> Int { claimed[i] = true; count += 1; return i }
        func next(_ at: inout Int, _ label: SwlName, more: Bool = false) -> Int? {
            at = skip(at)
            if at == n { return nil }
            for i in at..<n {
                let own = i == trailing ? SwlName.empty : labels[i]
                if own != label { if more { return nil }; continue }
                if claimed[i] { continue }
                if i != at {
                    if own.isEmpty { return nil }
                    isOutOfOrder = true
                }
                let found = claim(i)
                at = skip(at)
                return found
            }
            return nil
        }
        func isNeeded(_ i: Int) -> Bool { !p.hasDefault[i] && !p.params[i].flags.contains(.variadic) }
        func anyNeeded(_ from: Int, _ label: SwlName?) -> Bool {
            var i = from
            while i < p.params.count {
                if let label, p.params[i].label == label { return false }
                if isNeeded(i) { return true }
                i += 1
            }
            return false
        }
        if let trailing, !forward {
            guard var at = p.params.indices.last else { return nil }
            var takes = takesClosureBackward(p.params[at])
            if !takes, at > 0, p.hasDefault[at], types.kind(resolved(p.params[at - 1].type)) == .function { takes = true; at -= 1 }
            guard takes else { return nil }
            out[at] = [Int32(claim(trailing))]
        }
        var at = 0
        for i in p.params.indices where out[i].isEmpty {
            var label = p.params[i].label
            if let trailing, forward, skip(at) == trailing {
                // First only a parameter that is written as a function gets it.
                if !p.takesClosure[i] { continue }
                if !isNeeded(i), anyNeeded(i + 1, trailing + 1 < n ? labels[trailing + 1] : nil) { continue }
                label = .empty
            }
            if p.params[i].flags.contains(.variadic) || types.kind(p.params[i].type) == .packExpansion {
                guard let first = next(&at, label) else { continue }
                out[i].append(Int32(first))
                var from = first
                while true {
                    if forward, let trailing, skip(from) == trailing, !p.takesClosure[i] { break }
                    guard let more = next(&from, .empty, more: true) else { break }
                    out[i].append(Int32(more))
                }
                at = skip(at)
                continue
            }
            if let found = next(&at, label) { out[i].append(Int32(found)) }
        }
        // A closure that none of them got is for the first other one: a `T` or an `Any`.
        if let trailing, forward, count == n - 1, !claimed[trailing] {
            for i in p.params.indices where out[i].isEmpty {
                if !isNeeded(i) {
                    var later = p.takesClosure[i]
                    for k in (i + 1)..<max(i + 1, p.params.count) where !later && out[k].isEmpty { later = p.takesClosure[k] || takesClosureBackward(p.params[k]) }
                    if !later || anyNeeded(i + 1, trailing + 1 < n ? labels[trailing + 1] : nil) { continue }
                }
                out[i].append(Int32(claim(trailing)))
                break
            }
        }
        if count != n || isOutOfOrder { return nil }
        for i in p.params.indices where out[i].isEmpty && isNeeded(i) && types.kind(p.params[i].type) != .packExpansion { return nil }
        // In order.
        var last: Int32 = -1
        for list in out { for a in list { if a < last { return nil }; last = a } }
        return out
    }
    private func needsBothDirections(_ p: Parameters, _ n: Int, _ trailing: Int?) -> Bool {
        guard let trailing, trailing == n - 1 else { return false }
        var saw = false
        for (i, param) in p.params.enumerated() {
            if takesClosureBackward(param) { if saw { return true }; saw = true; continue }
            if saw, p.hasDefault[i] { return true }
        }
        return false
    }

    /// The labels of a call's arguments, and which is an unlabelled trailing closure.
    func written(_ node: Int32) -> (labels: [SwlName], trailing: Int?) {
        var labels: [SwlName] = [], trailing: Int?
        var at = body[body[node].first].next
        while at >= 0 {
            // On a call the flag says that it has a trailing closure, not that it is one.
            if trailing == nil, body[at].flags.contains(.trailing), body[at].kind != .call, body[at].kind != .subscriptRef { trailing = labels.count }
            labels.append(body[at].label)
            at = body[at].next
        }
        return (labels, trailing)
    }
    private func isOperator(_ node: Int32) -> Bool {
        switch body[node].kind { case .binary, .prefixUnary, .postfixUnary: return true; default: return false }
    }
    func argumentNode(_ call: Int32, _ i: Int) -> Int32 { body.child(call, i + 1) }

    // MARK: Applying

    /// The node whose overload a call calls.
    func callee(_ call: Int32) -> Int32 {
        if body[call].kind == .subscriptRef || body[call].kind == .keyPathSubscript { return call }
        var at = body[call].first
        while [.paren, .dotSelf, .unresolvedSpecialize].contains(body[at].kind) { at = body[at].first }
        return body[at].kind == .typeRef ? call : at
    }

    func simplifyApplicable(_ c: SwlConstraint) -> SwlMatchResult {
        let function = resolvedValue(c.b)
        if isVariableOrMember(function) { return .unsolved }
        let node = c.loc.node
        switch types.kind(function) {
        case .function: break
        case .metatype: return construct(c, resolved(types.typeOperand(function, 0)))
        case .existentialMetatype: return .failed
        case .nominal, .param, .member, .existential, .dynamicSelf:
            // `callAsFunction`
            let name = types.name("callAsFunction")
            let list = viableMembers(name, of: resolved(c.b), node: node, isImplicit: false)
            if list.isEmpty { return .failed }
            let v = fresh(c.loc.with(.member), .noescape)
            if chooseAmong(list, v, SwlLoc(node: node, part: .constructor)) == .failed { return .failed }
            add(SwlConstraint(kind: .applicable, a: c.a, b: v, loc: c.loc.with(.applyArgs)), active: true)
            return .solved
        default: return .failed
        }
        let isConstructor = body[body[node].first].kind == .typeRef || c.loc.part == .applyArgs
        let (labels, trailing) = written(node)
        let chosen = overload(at: isConstructor ? node : callee(node))
        var isCurried = false
        if let chosen, chosen.choice.kind == .decl { isCurried = types.kind(chosen.type) != .function || types.functionParams(chosen.type).count != types.functionParams(function).count || chosen.type != function && isMethodOfType(chosen) }
        var p = parameters(types.functionParams(function), chosen, isCurried: isCurried)
        // What `C.f(c)` gives has its labels, if it is called: `C.f(c)(x: 1)`.
        if chosen == nil, body[callee(node)].kind != .call { for i in p.params.indices { p.params[i].label = .empty } }
        let isOp = isOperator(node)
        var forward = true
        if !isOp {
            if c.trailing != .any { forward = c.trailing == .forward }
            else if needsBothDirections(p, labels.count, trailing) {
                let f = matchArguments(labels, p, trailing: trailing, forward: true), b = matchArguments(labels, p, trailing: trailing, forward: false)
                if let f, let b, f != b {
                    choices.append([SwlChoice(kind: .direction, decl: 1), SwlChoice(kind: .direction, decl: 0)])
                    add(SwlConstraint(kind: .disjunction, a: c.a, b: c.b, loc: c.loc, extra: Int32(choices.count - 1)))
                    return .solved
                }
                forward = f != nil || b == nil
            }
        }
        let own = isOp ? [SwlName](repeating: .empty, count: labels.count) : labels
        if isOp { for i in p.params.indices { p.params[i].label = .empty } }
        var wanted = result(c.a), match = matchArguments(own, p, trailing: isOp ? nil : trailing, forward: forward)
        if match == nil, !isOp, let trailing, let split = split(c, function, p, chosen, labels, trailing) { (match, wanted) = split }
        guard let found = match else { return .failed }
        if c.trailing == .forward { score.add(.forwardTrailing) }
        matches.append(SwlMatch(loc: c.loc, arguments: found, function: function, isForward: forward))
        let arguments = types.functionParams(c.a)
        let kind: SwlConstraintKind = isOp ? .operatorArgument : .argument
        var opened: [SwlOpenedParameter] = []
        for (i, param) in p.params.enumerated() {
            if types.kind(param.type) == .packExpansion { if !packArguments(found[i], arguments, param.type, c.loc) { return .failed }; continue }
            if found[i].isEmpty {
                // `= .a` with a generic type: the default's type is the parameter's.
                if let chosen, param.flags.contains(.variadic) == false, hasVariables(param.type) { defaultArgument(chosen, i, param.type, c.loc) }
                if failed { return .failed }
                continue
            }
            for a in found[i] {
                var to = param.type
                var loc = c.loc.with(.argument, Int(a))
                let from = arguments[Int(a)].type
                let written = argumentNode(node, Int(a))
                if param.flags.contains(.autoclosure) {
                    if strippedKind(written) == .closure { score.add(.functionToAutoclosure) }
                    let f = resolved(to)
                    if types.kind(f) == .function { to = result(f); loc.inAutoclosure = true }
                }
                if param.flags.contains(.inout) {
                    // `x += 1`, not `&x += 1`.
                    if isOp, body[written].kind == .inoutRef { return .failed }
                    to = inout_(to)
                }
                if types.kind(resolved(from)) == .lvalue, isInout(resolved(from)), !param.flags.contains(.inout), body[written].kind == .inoutRef {
                    let bare = withoutOptionals(resolved(to))
                    if pointerKind(bare) == nil, !isVariableOrMember(bare) { return .failed }
                }
                // What later arguments are given, or have to give back, is the existential:
                // `f(p) { x in }` has an `any P`. Only a generic function can take what is in it.
                if !opened.isEmpty, hasVariables(to), !isGenericFunction(from, written) { to = erasedInside(to, opened, isCovariant: false) }
                if let chosen, !param.flags.contains(.variadic), let found = opening(chosen, i, to, from, written) {
                    // The value in it is what is passed.
                    var type = types.opened(found.existential, opening(node, Int(a)))
                    opened.append(SwlOpenedParameter(variable: found.variable, existential: found.binding, type: type))
                    openings.append(SwlOpening(loc: loc, existential: type))
                    if isInout(resolved(from)) { type = inout_(type) }
                    if !isInout(to) { transferConformances(type, to, loc) }
                    require(kind, type, to, loc)
                } else {
                    if !isInout(to) { transferConformances(from, to, loc) }
                    require(kind, from, to, loc)
                }
                if failed { return .failed }
            }
        }
        var made = result(function)
        if !opened.isEmpty {
            // Outside of the call it is an existential again.
            made = erased(made, opened)
            if types.flags(made).contains(.hasError) { return .failed }
        }
        return later(.bind, made, wanted, c.loc.with(.result))
    }
    /// `S(1) { }` where no parameter of the initializer takes the closure is
    /// `S(1).callAsFunction { }`. (Port of what upstream's simplifyApplicableFnConstraint does when the
    /// arguments don't match.) The call around it is a node of its own from here on; it has the
    /// closures as its arguments, which the first call has as well until the solution is applied.
    private func split(_ c: SwlConstraint, _ function: SwlType, _ p: Parameters, _ chosen: SwlOverload?, _ labels: [SwlName], _ trailing: Int) -> ([[Int32]], SwlType)? {
        let node = c.loc.node
        guard body[node].kind == .call, let chosen, chosen.choice.kind == .decl, sema.decls[Int(chosen.choice.decl)].kind == .initializer, hasCallAsFunction(result(function)),
              let found = matchArguments(Array(labels[..<trailing]), p, trailing: nil, forward: true) else { return nil }
        let outer: Int32
        if let known = splits[node] { outer = known } else {
            let range = SwlRange(Int(body[node].start), Int(body[node].end))
            outer = body.add(.call, range, [], .implicit)
            let callee = body.add(.none, range, [], .implicit)
            body[callee].next = argumentNode(node, trailing)
            body[outer].first = callee
            splits[node] = outer
            setParent(outer, parent(node))
        }
        let callable = fresh(SwlLoc(node: outer), .noescape)
        let closures = types.function(Array(types.functionParams(c.a)[trailing...]), result(c.a))
        add(SwlConstraint(kind: .applicable, a: closures, b: callable, loc: SwlLoc(node: outer, part: .function)), active: true)
        return (found, callable)
    }
    private func hasCallAsFunction(_ type: SwlType) -> Bool {
        let t = resolved(type)
        return [.nominal, .param, .member, .existential, .dynamicSelf].contains(types.kind(t)) && !members(types.name("callAsFunction"), of: t).isEmpty
    }
    /// `any P` for a T, what is known of a `T.E`, or `any` of what it conforms to.
    private func erased(_ whole: SwlType, _ opened: [SwlOpenedParameter]) -> SwlType {
        func inside(_ t: SwlType) -> SwlType? {
            var isIn = false
            let new = types.transform(t) { v in
                guard self.types.kind(v) == .variable, let o = opened.first(where: { $0.variable == self.resolved(v) }) else { return nil }
                isIn = true
                return o.type
            }
            return isIn ? sema.closed(reduce(new)) : nil
        }
        return types.transform(whole) { t in
            switch types.kind(t) {
            case .variable: return opened.first { $0.variable == resolved(t) }?.existential
            case .metatype:
                let instance = types.typeOperand(t, 0)
                if types.kind(instance) == .member { return inside(t) }
                return opened.first { $0.variable == resolved(instance) }.map { types.make(.existentialMetatype, 0, [$0.existential.id]) }
            case .member, .opaque: return inside(t)
            default: return nil
            }
        }
    }
    /// The same for a parameter's type, only where a value comes out of the call: the
    /// parameters of a function that is an argument (typeEraseOpenedExistentialReference).
    private func erasedInside(_ type: SwlType, _ opened: [SwlOpenedParameter], isCovariant: Bool, _ depth: Int = 0) -> SwlType {
        let t = resolved(type)
        if depth > 32 || !hasVariables(t) { return type }
        switch types.kind(t) {
        case .function:
            let params = types.functionParams(t).map { p -> SwlParam in
                var p = p
                if !p.flags.contains(.inout) { p.type = erasedInside(p.type, opened, isCovariant: !isCovariant, depth + 1) }
                return p
            }
            return types.function(params, erasedInside(result(t), opened, isCovariant: isCovariant, depth + 1), throwing: throwsOperand(t), functionFlags(t))
        case .tuple:
            return types.tuple(types.tupleElements(t).map { (type: erasedInside($0.type, opened, isCovariant: isCovariant, depth + 1), label: $0.label) })
        default:
            if let inner = object(t) {
                let new = erasedInside(inner, opened, isCovariant: isCovariant, depth + 1)
                return new == inner ? type : optional(new)
            }
            return isCovariant ? erased(t, opened) : type
        }
    }
    private func isGenericFunction(_ from: SwlType, _ written: Int32) -> Bool {
        let from = resolved(from)
        guard hasVariables(from) else { return false }
        func isGeneric(_ d: SwlDecl) -> Bool { d.kind.isFunction && !sema.genericParams(of: d).isEmpty }
        if let known = overload(at: written) { return known.choice.kind == .decl && isGeneric(sema.decls[Int(known.choice.decl)]) }
        guard isVariable(from) else { return false }
        return varLists[index(from)].contains { id in
            guard states[Int(id)] != .retired, constraints[Int(id)].kind == .disjunction, resolved(constraints[Int(id)].a) == from else { return false }
            return choices[Int(constraints[Int(id)].extra)].contains { overloadDecl($0).map(isGeneric) ?? false }
        }
    }
    /// Whether an argument that is an existential is opened for a generic parameter, which
    /// then stands for the type of what is in it: `canOpenExistentialCallArgument` upstream.
    private func opening(_ chosen: SwlOverload, _ i: Int, _ to: SwlType, _ from: SwlType, _ written: Int32) -> (variable: SwlType, binding: SwlType, existential: SwlType)? {
        guard chosen.choice.kind == .decl else { return nil }
        // The argument's type as it was when the call was made: one that only an overload
        // chosen since then says is a variable there, and isn't opened.
        if isVariable(types.kind(from) == .lvalue ? types.typeOperand(from, 0) : from) { return nil }
        let from = resolvedValue(from)
        guard types.kind(from) == .existential || types.kind(from) == .existentialMetatype else { return nil }
        let d = sema.decls[Int(chosen.choice.decl)]
        guard d.kind.isFunction || d.kind == .subscript, special(d) == .none else { return nil }
        let params = sema.params(of: d)
        guard i < params.count else { return nil }
        // `x as any P` says that the existential is wanted. What `type(of:)` gives isn't
        // known yet when upstream looks here.
        if [.coerce, .forcedCast, .conditionalCast].contains(body[written].kind) || strippedKind(written) == .dynamicType { return nil }
        var formal = params[i].type, given = resolved(to), binding = from
        if isInout(given) { given = resolved(types.typeOperand(given, 0)) }
        if let inner = object(formal) { formal = inner; given = object(given).map { resolved($0) } ?? given }
        if types.kind(formal) == .metatype {
            guard types.kind(given) == .metatype, types.kind(from) == .existentialMetatype else { return nil }
            formal = types.typeOperand(formal, 0); given = resolved(types.typeOperand(given, 0)); binding = resolved(types.typeOperand(from, 0))
        }
        guard isVariable(given) else { return nil }
        let existential = types.kind(binding) == .existentialMetatype ? resolved(types.typeOperand(binding, 0)) : binding
        guard types.kind(existential) == .existential, canOpen(d, i, formal, existential) else { return nil }
        return (given, binding, from)
    }
    /// Whether what is in an existential can be the argument for parameter `i`, of type
    /// `param` or an optional or metatype of it: `canOpenExistentialAt` upstream.
    func canOpen(_ d: SwlDecl, _ i: Int, _ param: SwlType, _ existential: SwlType) -> Bool {
        guard let signature = sema.signature(of: d), sema.genericParams(of: d).contains(where: { sema.type(of: $0) == param }) else { return false }
        // One that conforms itself is passed as it is.
        if signature.protocols(of: param).allSatisfy({ sema.conformance(of: existential, to: $0) != nil }) { return false }
        // It is in what comes out only, itself or an associated type of it that isn't known.
        let known = types.existentialMembers(existential).map { sema.decls[Int(types.payload($0.member))].name }
        return sema.places(of: param, in: d, skipping: i) { t in
            known.isEmpty ? t : self.types.transform(t) { x in
                self.types.kind(x) == .member && self.types.typeOperand(x, 0) == param && known.contains(self.sema.decls[Int(self.types.payload(x))].name) ? .void : nil
            }
        }.isDisjoint(with: .notCovariant)
    }
    func strippedKind(_ node: Int32) -> SwlNodeKind {
        var at = node
        while body[at].kind == .paren { at = body[at].first }
        return body[at].kind
    }
    private func isMethodOfType(_ o: SwlOverload) -> Bool {
        let d = sema.decls[Int(o.choice.decl)]
        return d.kind == .function && !d.isStatic && !o.choice.base.isNone && types.kind(resolved(rvalue(o.choice.base))) == .metatype
    }
    /// What a generic parameter has to conform to says something about the argument.
    private func transferConformances(_ from: SwlType, _ to: SwlType, _ loc: SwlLoc) {
        let p = resolved(to)
        guard isVariable(p), vars[index(p)].param >= 0 else { return }
        for id in varLists[index(p)] where states[Int(id)] != .retired && constraints[Int(id)].kind == .conforms && resolved(constraints[Int(id)].a) == p {
            let proto = sema.decls[Int(constraints[Int(id)].proto)]
            if sema.isInvertible(proto) || sema.isSendable(proto) { continue }
            requireConformance(from, proto, loc, .transitivelyConforms)
        }
    }
    private func defaultArgument(_ chosen: SwlOverload, _ i: Int, _ type: SwlType, _ loc: SwlLoc) {
        let d = sema.decls[Int(chosen.choice.decl)]
        let params = sema.params(of: d)
        guard i < params.count, let syntax = params[i].syntax?.as(FunctionParameterSyntax.self), let value = syntax.defaultValue?.value else { return }
        if value.is(MacroExpansionExprSyntax.self) || !isTypeOpen(params[i].type, d) { return }
        if d.isLocal {
            // What it can use is only known where it is declared.
            let found = sema.inferInitializerType(value, SwlTypeScope(decl: d, isSilent: true))
            if let found, !value.is(NilLiteralExprSyntax.self), !found.isError, !types.flags(found).contains(.hasParam) { require(.argument, type, found, loc) }
            return
        }
        let found = sema.defaultArgumentType(of: d, i)
        let type = params[i].flags.contains(.autoclosure) && types.kind(type) == .function ? result(type) : type
        if !found.isNone { require(.argument, type, found, loc) }
    }
    private func isTypeOpen(_ t: SwlType, _ d: SwlDecl) -> Bool {
        let own = sema.contextParams(of: d)
        return own.contains { p in types.contains(t) { $0 == sema.type(of: p) } }
    }
    private func packArguments(_ list: [Int32], _ arguments: [SwlParam], _ expansion: SwlType, _ loc: SwlLoc) -> Bool {
        let count = types.typeOperand(expansion, 1)
        var elements: [Int32] = []
        for a in list {
            let v = fresh(loc.with(.argument, Int(a)), .noescape)
            elements.append(v.id)
            let pattern = types.transform(types.typeOperand(expansion, 0)) { $0 == count ? v : nil }
            require(.argument, arguments[Int(a)].type, pattern, loc.with(.argument, Int(a)))
            if failed { return false }
        }
        require(.bind, count, types.make(.pack, 0, elements), loc)
        return !failed
    }

    /// `T(...)`
    private func construct(_ c: SwlConstraint, _ type: SwlType) -> SwlMatchResult {
        if isVariableOrMember(type) { return .unsolved }
        let node = c.loc.node
        if types.kind(type) == .tuple || types.kind(type) == .function {
            let arguments = types.functionParams(c.a)
            require(.conversion, types.tuple(arguments.map { ($0.type, $0.label) }), type, c.loc)
            return failed ? .failed : later(.bind, type, result(c.a), c.loc)
        }
        let loc = SwlLoc(node: node, part: .constructor)
        let v = fresh(loc, .noescape)
        let list = viableMembers(sema.names.`init`, of: types.metatype(type), node: node, isImplicit: false)
        if list.isEmpty { return .failed }
        if chooseAmong(list, v, loc) == .failed { return .failed }
        if isVariableOrMember(resolved(v)) { add(SwlConstraint(kind: .initializerParams, a: v, b: .none, loc: c.loc)) }
        var again = c
        again.b = v
        again.loc = c.loc.with(.applyArgs)
        add(again, active: true)
        return .solved
    }

    // MARK: Overloads and labels

    /// Rules out overloads that don't take these arguments. If one is left it is chosen.
    func simplifyDisjunction(_ id: Int32) -> SwlMatchResult {
        let c = constraints[Int(id)]
        guard c.relation == .bind, c.b.isNone else { return .unsolved }
        let v = resolved(c.a)
        guard isVariable(v) else { return only(id, c) }
        for a in varLists[index(v)] where states[Int(a)] != .retired && constraints[Int(a)].kind == .applicable && resolved(constraints[Int(a)].b) == v {
            filter(id, constraints[Int(a)])
            break
        }
        return only(id, c)
    }
    private func only(_ id: Int32, _ c: SwlConstraint) -> SwlMatchResult {
        var left = -1, count = 0
        let list = choices[Int(c.extra)]
        for i in list.indices where !isDisabled(c.extra, i) { left = i; count += 1; if count > 1 { return .unsolved } }
        guard count == 1 else { return .failed }
        if list[left].kind == .decl { resolve(list[left], c.a, c.loc, set: c.extra, left) } else { attempt(list[left], left, c) }
        return failed ? .failed : .solved
    }
    private func filter(_ id: Int32, _ call: SwlConstraint) {
        let c = constraints[Int(id)]
        let node = call.loc.node
        let isOp = isOperator(node)
        let (labels, trailing) = written(node)
        // A closure behind it can be for `callAsFunction` of what is made: then all of them count,
        // but not for `S.init() { }`.
        if trailing != nil, c.loc.part == .constructor, let first = choices[Int(c.extra)].first, first.kind == .decl, sema.decls[Int(first.decl)].kind == .initializer,
           let nominal = sema.decls[Int(first.decl)].nominalParent, hasCallAsFunction(sema.selfType(of: nominal)) { return }
        var common = SwlType.none, isCommon = true
        for (i, choice) in choices[Int(c.extra)].enumerated() where !isDisabled(c.extra, i) {
            guard choice.kind == .decl else { isCommon = false; continue }
            let d = sema.decls[Int(choice.decl)]
            guard !d.kind.isStorage || d.kind == .subscript else {
                isCommon = false
                // A variable that can't be called. What its type is doesn't depend on whether
                // somebody has asked for it before.
                if d.kind == .variable, let known = localTypes[d.id] ?? (d.isLocal ? nil : sema.variableType(of: d)) {
                    let t = withoutOptionals(rvalue(known))
                    if !mayBeCallable(t) { disable(c.extra, i); continue }
                    if types.kind(t) == .function {
                        let list = types.functionParams(t).map { SwlParam(type: $0.type, flags: $0.flags, label: .empty) }
                        var p = Parameters(params: list, hasDefault: [Bool](repeating: false, count: list.count), takesClosure: [])
                        p.takesClosure = parameters(p.params, SwlOverload(loc: c.loc, choice: choice, type: .none)).takesClosure
                        if matchArguments(labels, p, trailing: trailing, forward: true) == nil, trailing == nil || matchArguments(labels, p, trailing: trailing, forward: false) == nil { disable(c.extra, i) }
                    }
                }
                continue
            }
            if !choice.base.isNone, !d.isStatic, d.kind == .function, types.kind(resolved(rvalue(choice.base))) == .metatype { isCommon = false; continue }
            if d.kind == .enumElement, !sema.hasPayload(d) { isCommon = false; continue }
            let params = sema.params(of: d)
            var p = Parameters(params: params.enumerated().map { k, q in SwlParam(type: q.type, flags: q.flags, label: isOp || body[c.loc.node].flags.contains(.compound) ? .empty : k < d.labels.count ? d.labels[k] : q.label) },
                               hasDefault: params.map(\.hasDefault), takesClosure: [])
            p.takesClosure = parameters(p.params, SwlOverload(loc: c.loc, choice: choice, type: .none)).takesClosure
            let names = isOp ? [SwlName](repeating: .empty, count: labels.count) : labels
            let t = isOp ? nil : trailing
            // Parameters are open here: a trailing closure can be for any type parameter.
            if matchArguments(names, p, trailing: t, forward: true) == nil, t == nil || matchArguments(names, p, trailing: t, forward: false) == nil { disable(c.extra, i); continue }
            // Of a subclass's, that is the subclass.
            if d.kind == .initializer, d.nominalParent?.kind == .class { isCommon = false; continue }
            var r = sema.resultType(of: d)
            if d.kind == .subscript, isSettable(d, types.kind(resolved(rvalue(choice.base))) == .metatype ? .none : choice.base, c.loc.node) { r = lvalue(r) }
            if types.flags(r).isDisjoint(with: [.hasParam, .hasDynamicSelf]), !d.isImplicitlyUnwrapped { if common.isNone { common = r } else if common != r { isCommon = false } } else { isCommon = false }
        }
        if isCommon, !common.isNone { require(.equal, result(call.a), common, call.loc.with(.result)) }
    }

    /// What a call can be of. Of types that aren't known yet any can be.
    private func mayBeCallable(_ t: SwlType) -> Bool {
        switch types.kind(t) {
        case .function, .metatype, .existentialMetatype, .param, .member, .nameMember, .variable, .error: return true
        case .nominal where hasVariables(t) || types.contains(t) { types.kind($0) == .error }: return true
        default: return isVariableOrMember(t) || types.isTypeParameter(t) || !members(types.name("callAsFunction"), of: t).isEmpty
        }
    }

    // MARK: Closures

    /// A closure's variable gets a type: what is around it says, or else what the
    /// closure itself does. Its body is solved after everything that could tell more.
    func resolve(closure v: Int, _ contextual: SwlType, _ loc: SwlLoc) -> Bool {
        if vars[v].isTap {
            assign(v, contextual)
            let tap = vars[v].closure
            setLocal(sema.decls[Int(body[tap].decl)], contextual)
            add(SwlConstraint(kind: .tapBody, a: contextual, b: .none, loc: SwlLoc(node: tap), extra: tap))
            return true
        }
        let index = vars[v].closure
        let closure = body.closures[Int(index)]
        guard let inferred = closureInfo[index] else { return false }
        let wanted = withoutOptionals(contextual)
        guard couldHoldFunction(wanted) else { return false }
        var params = types.functionParams(inferred)
        var given: [SwlParam]?
        // One parameter for one tuple isn't known before what the call says of the closure as
        // a whole (upstream's getContextualParamAt): the body's result comes after that then.
        var isLater = false
        var flags = functionFlags(inferred)
        if types.kind(wanted) == .function {
            let list = types.functionParams(wanted).map(plain)
            if list.count == 1, params.count != 1, types.kind(resolved(list[0].type)) == .tuple, list[0].flags.isDisjoint(with: [.inout, .variadic]) {
                let elements = types.tupleElements(resolved(list[0].type))
                if elements.count == params.count { given = elements.map { SwlParam(type: $0.type) } }
            } else if list.count == params.count {
                given = list
                isLater = list.count == 1 && !list[0].flags.contains(.inout) && types.kind(resolved(list[0].type)) == .tuple
            }
            if functionFlags(wanted).contains(.sendable) { flags.insert(.sendable) }
        }
        let node = closure.node
        // `$0` for a function of more than one parameter is not one of them. One parameter
        // that isn't known yet can become a tuple of as many as there are, or a `Void`.
        if !closure.hasSignature, given == nil, types.kind(wanted) == .function {
            let list = types.functionParams(wanted)
            if list.count != params.count, list.count != 1 || !isVariableOrMember(resolved(list[0].type)) { return false }
        }
        for i in params.indices {
            let part = SwlLoc(node: node, part: .closureParam, index: Int32(i))
            if let given, i < given.count, closure.paramTypes[i].isNone {
                if given[i].flags.contains(.inout) { params[i].flags.insert(.inout) }
                params[i].flags.formUnion(given[i].flags.intersection([.owned, .shared, .noImplicitCopy]))
                let type = resolved(given[i].type)
                if !isLater, !isVariableOrMember(type) { require(.bind, params[i].type, type, part) }
                if failed { return false }
            }
            var type = params[i].type
            if params[i].flags.contains(.inout) { type = inout_(type) }
            // Parameters whose types aren't known yet stay open: the body waits for them. What
            // the body sees is a variable of its own, so that nothing in it decides the type
            // before everything else had its chance.
            if closure.paramTypes[i].isNone, isVariable(resolved(type)) {
                let inside = fresh(part, [.lvalue, .noescape])
                require(.bindParam, type, inside, part)
                type = inside
            }
            setLocal(closure.params[i], type)
        }
        let type = types.function(params, result(inferred), throwing: throwsOperand(inferred), flags)
        assign(v, type)
        setClosureType(index, type)
        // The only expression of a body is one with what is around the closure.
        if body[node].flags.contains(.single), closure.captureList.isEmpty, let value = singleValue(node) {
            generate(value, of: index, type)
            return !failed
        }
        // Without a `return` that has a value it can only be `Void`, which what is around
        // the closure may know before the body is looked at.
        let statements = body.children(node)
        if closure.resultType.isNone, !statements.contains(where: { returnsValue($0) }) {
            let loc = SwlLoc(node: node, part: .closureResult)
            if statements.isEmpty { require(.bind, result(type), .void, loc) }
            else if isVariable(resolved(result(type))) { add(SwlConstraint(kind: .defaultable, a: result(type), b: .void, loc: loc)) }
            if failed { return false }
        }
        add(SwlConstraint(kind: .closureBody, a: type, b: .none, loc: SwlLoc(node: node, part: .closureBody), extra: index))
        return true
    }
    /// The only expression of a closure whose type is `type`.
    func generate(_ value: Int32, of index: Int32, _ type: SwlType) {
        let outer = (isNested, self.closure, resultType, caught)
        defer { (isNested, self.closure, resultType, caught) = outer }
        isNested = true
        self.closure = index
        caught = []
        resultType = result(type)
        var target = SwlGoal(node: value, wanted: resultType, purpose: .closureResult)
        // What the closure's type tells the constraints around it comes after its own:
        // with `Never` against what is wanted, the later one of the two is tried.
        let waiting = worklist[workAt...]
        worklist = []
        workAt = 0
        generate(&target)
        worklist += waiting
        target.isNested = true
        targets.append(target)
    }
    func isSingleResult(_ id: Int32) -> Bool { body.closures.contains { $0.node >= 0 && singleValue($0.node) == id } }
    /// `x` of `{ x }` and `{ return x }`.
    func singleValue(_ closure: Int32) -> Int32? {
        let statement = body[closure].first
        guard statement >= 0, body[statement].kind == .returnStmt, body[statement].next < 0, body[statement].first >= 0 else { return nil }
        return body[statement].first
    }
}
