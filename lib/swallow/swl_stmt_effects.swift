// What can throw, once a body has its types: which calls, what each `do` catches, and
// that every one of them is marked and handled. After lib/Sema's TypeCheckEffects.cpp
// (swl_expr.swift).

extension SwlExprChecker {
    private func both(_ a: SwlType, _ b: SwlType) -> SwlType {
        if a.isNone || a == types.never { return b }
        if b.isNone || b == types.never || a == b { return a }
        return types.anyError
    }

    /// What can come out of a node, or none. Calls get what they throw.
    func thrown(in id: Int32) -> SwlType { thrown(id, isTried: true) }

    private func thrown(_ id: Int32, isTried: Bool) -> SwlType {
        let node = body[id]
        func parts(_ list: [Int32], _ isTried: Bool) -> SwlType { list.reduce(.none) { both($0, thrown($1, isTried: isTried)) } }
        let children = body.children(id)
        switch node.kind {
        case .closure:
            let closure = body.closures[Int(node.value)]
            let out = parts(children, false)
            let type = body[closure.node].type
            if !out.isNone, types.kind(type) == .function, !functionFlags(type).contains(.throwing), !checked.contains(id) {
                checked.insert(id)
                fail(id, "invalid conversion from throwing function to a non-throwing function type")
            }
            return .none
        case .autoclosure:
            // What a `rethrows` function's argument throws comes out of the call.
            let out = parts(children, true)
            if !out.isNone, types.kind(node.type) == .function, !functionFlags(node.type).contains(.throwing), checked.insert(id).inserted {
                fail(id, "call can throw, but it is executed in a non-throwing autoclosure")
            }
            return .none
        case .tryExpr: return parts(children, true)
        case .forceTry, .optionalTry: _ = parts(children, true); return .none
        case .throwStmt:
            guard let value = children.first else { return .none }
            let inner = thrown(value, isTried: false)
            let type = body[value].kind == .erasure && body[value].flags.contains(.implicit) ? rvalues(body[body[value].first].type) : body[value].type
            return both(inner, type)
        case .doStmt:
            let inside = thrown(children[0], isTried: false)
            if children.count == 1 { return inside }
            var out = parts(Array(children.dropFirst()), false)
            let isExhaustive = children.dropFirst().contains { clause in
                body.children(clause).prefix(Int(body[clause].value)).contains { item in
                    let p = body[item].first
                    return body[body.child(item, 1)].kind == .none && isIrrefutable(p)
                }
            } || (!inside.isNone && catchesAll(id, inside))
            if !isExhaustive { out = both(out, inside) }
            return out
        case .call, .binary, .prefixUnary, .postfixUnary:
            var out = parts(children, isTried)
            let type = body[children[0]].type
            guard types.kind(type) == .function, functionFlags(type).contains(.throwing) else { return out }
            var throwsNow = throwsType(type)
            if throwsNow == types.never { throwsNow = .none }
            if !throwsNow.isNone, let d = calledDecl(children[0]), d.modifiers.contains(.rethrows) {
                let args = children.dropFirst().flatMap { body[$0].kind == .varargs ? body.children($0) : [$0] }
                if !args.contains(where: { canThrow(argument: $0) }) { throwsNow = .none }
            }
            body[id].thrown = throwsNow
            if throwsNow.isNone { body[id].flags.remove(.throwing) } else {
                body[id].flags.insert(.throwing)
                if !isTried, !hasErrors, checked.insert(id).inserted { fail(id, "call can throw but is not marked with 'try'") }
            }
            out = both(out, throwsNow)
            return out
        case .memberRef, .subscriptRef:
            var out = parts(children, isTried)
            if node.decl >= 0, let getter = sema.decls[Int(node.decl)].accessors.first(where: { $0.accessorKind == .get && $0.modifiers.contains(.throwing) }) {
                let type = sema.thrownType(of: getter)
                body[id].thrown = type
                body[id].flags.insert(.throwing)
                if !isTried, !hasErrors, checked.insert(id).inserted { fail(id, "property access can throw but is not marked with 'try'") }
                out = both(out, type)
            }
            return out
        default:
            if node.kind.isStatement || node.kind.isPattern || children.isEmpty { return parts(children, false) }
            return parts(children, isTried)
        }
    }
    /// The function that a call's callee names, if it is one.
    private func calledDecl(_ id: Int32) -> SwlDecl? {
        var at = id
        while true {
            switch body[at].kind {
            case .declRef, .otherConstructorRef: return sema.decls[Int(body[at].decl)]
            case .dotSyntaxCall, .constructorRefCall, .functionConversion, .paren, .load: at = body[at].first
            case .dotSyntaxBaseIgnored: at = body.child(at, 1)
            default: return nil
            }
        }
    }
    /// Whether a function passed to one that `rethrows` throws.
    private func canThrow(argument id: Int32) -> Bool {
        var at = id
        while [.functionConversion, .paren, .load, .injectIntoOptional].contains(body[at].kind) { at = body[at].first }
        let type = withoutOptionals(rvalues(body[at].type))
        switch body[at].kind {
        case .defaultArgument, .nilLiteral: return false
        case .autoclosure:
            // Its body throws in the place of the call.
            return !thrown(body[at].first, isTried: true).isNone
        case .closure:
            if body.closures[Int(body[at].value)].hasExplicitThrows { return true }
            return body.children(at).contains { !thrown($0, isTried: true).isNone }
        default: return types.kind(type) == .function && functionFlags(type).contains(.throwing) && throwsType(type) != types.never
        }
    }
    func isIrrefutable(_ id: Int32) -> Bool {
        switch body[id].kind {
        case .anyPattern, .namedPattern: return true
        case .typedPattern: return isIrrefutable(body[id].first)
        case .tuplePattern: return body.children(id).allSatisfy { isIrrefutable($0) }
        case .isPattern: return body[id].value == SwlCastKind.coercion.rawValue && (body[id].first < 0 || isIrrefutable(body[id].first))
        default: return false
        }
    }

    /// The last look at a body: what it throws has to be allowed.
    func checkEffects() {
        guard body.root >= 0 else { return }
        let out = thrown(body.root, isTried: false)
        guard !out.isNone, !hasErrors else { return }
        if context.kind == .module { return }
        var allowed = SwlType.none
        if context.kind.isFunction, context.modifiers.contains(.throwing) || context.modifiers.contains(.rethrows) {
            allowed = sema.thrownType(of: context)
            if allowed.isNone || allowed == types.anyError { return }
        }
        func isFine(_ type: SwlType) -> Bool { type.isNone || type == types.never || type == allowed }
        if isFine(out) { return }
        // Where it comes from.
        var at = body.root
        while let next = body.children(at).first(where: { !isFine(thrown($0, isTried: true)) }) { at = next }
        fail(at, allowed.isNone || allowed == types.never ? "errors thrown from here are not handled"
             : "thrown expression type '\(sema.text(thrown(at, isTried: true)))' cannot be converted to error type '\(sema.text(allowed))'")
    }
}
