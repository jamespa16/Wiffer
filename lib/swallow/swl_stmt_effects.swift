// What can throw, once a body has its types: which calls, what each `do` catches, and
// that every one of them is marked and handled. After lib/Sema's TypeCheckEffects.cpp
// (swl_expr.swift).

/// A node whose children are being looked at: what comes out of the first and of the rest.
struct SwlEffects {
    let node: Int32
    let children: [Int32]
    let isTried: Bool
    /// How many of the children count as `first`.
    var split = 1
    var at = 0
    var first = SwlType.none, rest = SwlType.none
}

extension SwlExprChecker {
    private func both(_ a: SwlType, _ b: SwlType) -> SwlType {
        if a.isNone || a == types.never { return b }
        if b.isNone || b == types.never || a == b { return a }
        return types.anyError
    }

    /// What can come out of a node, or none. Calls get what they throw. A loop, as the
    /// tree is as high as operators, calls and members are long.
    func thrown(in root: Int32) -> SwlType { thrown(root, isTried: true) }

    private func thrown(_ root: Int32, isTried: Bool) -> SwlType {
        var open = [effects(of: root, isTried)]
        while true {
            let last = open.count - 1, e = open[last]
            if e.at < e.children.count {
                let c = e.children[e.at]
                open[last].at += 1
                open.append(effects(of: c, areTried(in: e)))
                continue
            }
            let out = effect(e)
            open.removeLast()
            if open.isEmpty { return out }
            let up = last - 1
            if open[up].at <= open[up].split { open[up].first = both(open[up].first, out) } else { open[up].rest = both(open[up].rest, out) }
        }
    }
    /// A closure's capture list belongs to what is around the closure.
    private func effects(of id: Int32, _ isTried: Bool) -> SwlEffects {
        guard body[id].kind == .closure else { return SwlEffects(node: id, children: body.children(id), isTried: isTried) }
        let captured = body.closures[Int(body[id].value)].captureList.map(\.value).filter { $0 >= 0 }
        return SwlEffects(node: id, children: captured + body.children(id), isTried: isTried, split: captured.count)
    }
    /// Whether the next child of a node is in a `try`.
    private func areTried(in e: SwlEffects) -> Bool {
        switch body[e.node].kind {
        case .closure: return e.at < e.split && e.isTried
        case .throwStmt, .doStmt: return false
        case .autoclosure, .tryExpr, .forceTry, .optionalTry: return true
        default: return e.isTried && !body[e.node].kind.isStatement && !body[e.node].kind.isPattern
        }
    }
    /// What comes out of a node, given what comes out of its children.
    private func effect(_ e: SwlEffects) -> SwlType {
        let id = e.node, node = body[id], children = e.children
        let inner = both(e.first, e.rest)
        switch node.kind {
        case .closure:
            let closure = body.closures[Int(node.value)]
            let type = body[closure.node].type
            let inner = e.rest
            throwing[id] = inner
            if !inner.isNone, types.kind(type) == .function, !functionFlags(type).contains(.throwing), checked.insert(id).inserted {
                fail(id, "invalid conversion from throwing function to a non-throwing function type")
            }
            return e.first
        case .autoclosure:
            // What a `rethrows` function's argument throws comes out of the call.
            throwing[id] = inner
            if !inner.isNone, types.kind(node.type) == .function, !functionFlags(node.type).contains(.throwing), checked.insert(id).inserted {
                fail(id, "call can throw, but it is executed in a non-throwing autoclosure")
            }
            return .none
        case .forceTry:
            // What it stops at, as a `do`'s type is what that catches.
            body[id].thrown = inner
            return .none
        case .optionalTry: return .none
        case .throwStmt:
            guard let value = children.first else { return .none }
            // `throw E.a` where any error is wanted throws `any Error`, also for a `catch`:
            // looking through that conversion is upstream's FullTypedThrows.
            return both(inner, body[value].type)
        case .doStmt:
            let inside = e.first
            if children.count == 1 { return inside }
            let isExhaustive = children.dropFirst().contains { clause in
                body.children(clause).prefix(Int(body[clause].value)).contains { item in
                    let p = body[item].first
                    return body[body.child(item, 1)].kind == .none && isIrrefutable(p)
                }
            }
            return isExhaustive ? e.rest : both(e.rest, inside)
        case .call, .binary, .prefixUnary, .postfixUnary:
            let type = body[children[0]].type
            guard types.kind(type) == .function, functionFlags(type).contains(.throwing) else { return inner }
            var throwsNow = throwsType(type)
            if throwsNow == types.never { throwsNow = .none }
            if !throwsNow.isNone, let d = calledDecl(children[0]), d.modifiers.contains(.rethrows) {
                let args = children.dropFirst().flatMap { body[$0].kind == .varargs ? body.children($0) : [$0] }
                if !args.contains(where: { canThrow(argument: $0) }) { throwsNow = .none }
            }
            body[id].thrown = throwsNow
            if throwsNow.isNone { body[id].flags.remove(.throwing) } else {
                body[id].flags.insert(.throwing)
                if !e.isTried, !hasErrors, checked.insert(id).inserted { fail(id, "call can throw but is not marked with 'try'") }
            }
            return both(inner, throwsNow)
        case .memberRef, .subscriptRef, .declRef:
            guard node.decl >= 0, let getter = sema.decls[Int(node.decl)].accessors.first(where: { $0.accessorKind == .get && $0.modifiers.contains(.throwing) }) else { return inner }
            let type = sema.thrownType(of: getter)
            body[id].thrown = type
            body[id].flags.insert(.throwing)
            if !e.isTried, !hasErrors, checked.insert(id).inserted { fail(id, "property access can throw but is not marked with 'try'") }
            return both(inner, type)
        default: return inner
        }
    }
    /// The function that a call's callee names, if it is one.
    private func calledDecl(_ id: Int32) -> SwlDecl? {
        var at = id
        while true {
            switch body[at].kind {
            case .declRef, .otherConstructorRef: return sema.decls[Int(body[at].decl)]
            case .dotSyntaxCall, .constructorRefCall, .functionConversion, .covariantFunctionConversion, .paren, .load: at = body[at].first
            case .dotSyntaxBaseIgnored: at = body.child(at, 1)
            default: return nil
            }
        }
    }
    /// Whether a function passed to one that `rethrows` throws.
    private func canThrow(argument id: Int32) -> Bool {
        var at = id
        while [.functionConversion, .covariantFunctionConversion, .paren, .load, .injectIntoOptional].contains(body[at].kind) { at = body[at].first }
        let type = withoutOptionals(rvalues(body[at].type))
        switch body[at].kind {
        case .defaultArgument, .nilLiteral: return false
        case .autoclosure:
            // Its body throws in the place of the call.
            return !(throwing[at] ?? .none).isNone
        case .closure:
            if body.closures[Int(body[at].value)].hasExplicitThrows { return true }
            return !(throwing[at] ?? .none).isNone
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

    /// The end of every kind of body: a function's, an initial value, a default argument,
    /// raw values, the statements of a main file.
    func finishBody() {
        settleLocals()
        checkEffects()
        checkUnused()
    }
    /// A function that is named and not called, or a closure, as a statement. (Port of what
    /// upstream's `checkIgnoredExpr` has errors for; its warnings aren't given.)
    private func checkUnused() {
        guard body.root >= 0 else { return }
        var stack = [body.root]
        while let id = stack.popLast() {
            let children = body.children(id)
            stack += children
            guard body[id].kind == .brace || body[id].kind == .closure else { continue }
            for c in children where !body[c].kind.isStatement && !body[c].flags.contains(.impliedResult) {
                // On a closure, `single` is about what is in it.
                if body[c].kind == .closure { fail(c, "closure expression is unused"); continue }
                if body[c].flags.contains(.single) { continue }
                var at = c
                drill: while true {
                    switch body[at].kind {
                    case .paren, .tryExpr, .forceTry, .unsafeExpr, .load, .covariantReturnConversion, .erasure, .bindOptional, .functionConversion: at = body[at].first
                    case .openExistential: at = body.child(at, 1)
                    case .optionalEvaluation:
                        let inner = body[at].first
                        guard [.injectIntoOptional, .call, .openExistential].contains(body[inner].kind) else { break drill }
                        at = body[inner].kind == .injectIntoOptional ? body[inner].first : inner
                    default: break drill
                    }
                }
                guard types.kind(rvalues(body[at].type)) == .function else { continue }
                if body[at].kind == .call, let d = called(at), sema.has(d, types.name("discardableResult")) { continue }
                fail(c, "function is unused")
            }
        }
    }
    /// The function that a call names.
    private func called(_ call: Int32) -> SwlDecl? {
        var at = body[call].first
        while at >= 0 {
            switch body[at].kind {
            case .paren, .functionConversion, .covariantFunctionConversion, .unsafeExpr, .dotSyntaxCall: at = body[at].first
            case .declRef, .memberRef: return body[at].decl >= 0 ? sema.decls[Int(body[at].decl)] : nil
            default: return nil
            }
        }
        return nil
    }
    /// What it throws has to be allowed.
    private func checkEffects() {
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
        var at = body.root, isCaught = false
        while let next = body.children(at).first(where: { !isFine(thrown($0, isTried: true)) }) {
            if body[at].kind == .doStmt, body.children(at).count > 1 { isCaught = next == body[at].first }
            at = next
        }
        fail(at, allowed.isNone || allowed == types.never ? "errors thrown from here are not handled" + (isCaught ? " because the enclosing catch is not exhaustive" : "")
             : "thrown expression type '\(sema.shown(thrown(at, isTried: true)))' cannot be converted to error type '\(sema.shown(allowed))'")
    }

    /// The closure that decides whether `self` can be left out: the innermost that can
    /// outlive the call or has `[weak self]`.
    struct SwlSelfHome {
        var isThere = false, isWeak = false, isEscaping = false
    }
    /// In such a closure, an object's members need a written `self.` or a `[self]`: here and
    /// in the functions in this body.
    func checkSelfUses() {
        var stack = [(checker: self, home: SwlSelfHome())]
        while let (c, home) = stack.popLast() {
            c.checkSelfUses(home)
            for l in c.locals {
                if l.decl.isInTypeContext { stack.append((l.checker, SwlSelfHome())); continue }
                var at = l.home, inner = SwlSelfHome()
                while at >= 0, !inner.isThere {
                    inner = c.home(at, inner)
                    at = c.body.closures[Int(at)].parent
                }
                stack.append((l.checker, inner.isThere ? inner : home))
            }
        }
    }
    private func home(_ closure: Int32, _ around: SwlSelfHome) -> SwlSelfHome {
        let isEscaping = isEscaping(body.closures[Int(closure)].node), isWeak = weakClosures.contains(closure)
        return isEscaping || isWeak ? SwlSelfHome(isThere: true, isWeak: isWeak, isEscaping: isEscaping) : around
    }
    private func isEscaping(_ closure: Int32) -> Bool {
        let t = body[closure].type
        return types.kind(t) == .function && functionFlags(t).contains(.escaping)
    }
    private func checkSelfUses(_ around: SwlSelfHome) {
        guard body.root >= 0, around.isThere || hasEscapingAutoclosure || !body.closures.isEmpty, let me = selfDecl, isClass(rvalue(me.type)) else { return }
        // With the member that a node is the base of, through conversions of it.
        var stack: [(node: Int32, member: Int32, home: SwlSelfHome)] = [(body.root, -1, around)]
        while let (id, member, home) = stack.popLast() {
            let node = body[id]
            switch node.kind {
            case .declRef:
                guard home.isThere, node.flags.contains(.implicit) else { continue }
                if node.decl == me.id {
                    // In a closure that can't outlive the call, `[weak self]` changes nothing.
                    if home.isWeak, !home.isEscaping { continue }
                } else {
                    guard home.isWeak, home.isEscaping, selves.captured.contains(node.decl) || selves.unwrapped.contains(node.decl), !selves.valid.contains(node.decl) else { continue }
                }
                guard checked.insert(id).inserted else { continue }
                let how = member < 0 ? .none : body[member].kind
                let of = member < 0 ? -1 : how == .memberRef ? body[member].decl : body[body[member].first].decl
                if of < 0 { fail(id, "implicit use of 'self' in closure; use 'self.' to make capture semantics explicit"); continue }
                fail(member, "\(how == .memberRef ? "reference to property" : "call to method") '\(types.text(sema.decls[Int(of)].name))' in closure requires explicit use of 'self' to make capture semantics explicit")
            case .closure:
                for c in body.children(id) { stack.append((c, -1, self.home(node.value, home))) }
            case .autoclosure:
                for c in body.children(id) { stack.append((c, -1, isEscaping(id) ? SwlSelfHome(isThere: true, isEscaping: true) : home)) }
            case .memberRef, .dotSyntaxCall:
                for c in body.children(id) { stack.append((c, id, home)) }
            case .load, .derivedToBase, .archetypeToSuper, .inoutRef, .unsafeExpr:
                for c in body.children(id) { stack.append((c, member, home)) }
            default:
                for c in body.children(id) { stack.append((c, -1, home)) }
            }
        }
    }
}
