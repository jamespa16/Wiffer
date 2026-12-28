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

    func thrown(_ root: Int32, isTried: Bool) -> SwlType {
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
        // `try if b { f() } else { 1 }`: only a warning before Swift 6.
        default: return e.isTried && !body[e.node].kind.isPattern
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
        case .localDecl:
            // The initial value of a variable with observers is a body of its own, but it
            // runs where the variable is.
            return observedThrows[node.decl] ?? .none
        case .deferStmt:
            if !inner.isNone, inner != types.never, checked.insert(id).inserted { fail(id, "errors cannot be thrown out of a defer body") }
            return .none
        case .call, .binary, .prefixUnary, .postfixUnary:
            let type = body[children[0]].type
            guard types.kind(type) == .function, functionFlags(type).contains(.throwing) else { return inner }
            var throwsNow = throwsType(type)
            if throwsNow == types.never { throwsNow = .none }
            if !throwsNow.isNone, let d = calledDecl(children[0]), d.modifiers.contains(.rethrows) {
                // Those that are functions where it is declared: `T` may be one here.
                let params = sema.params(of: d)
                let args = children.dropFirst().enumerated().flatMap { i, c -> [Int32] in
                    if i < params.count, types.kind(withoutOptionals(params[i].type)) != .function { return [] }
                    return body[c].kind == .varargs ? body.children(c) : [c]
                }
                if !args.contains(where: { canThrow(argument: $0) }) { throwsNow = .none }
            }
            body[id].thrown = throwsNow
            if throwsNow.isNone { body[id].flags.remove(.throwing) } else {
                body[id].flags.insert(.throwing)
                if !e.isTried { needsTry(id, "call can throw but is not marked with 'try'") }
            }
            return both(inner, throwsNow)
        case .memberRef, .subscriptRef, .declRef:
            guard node.decl >= 0, let getter = sema.decls[Int(node.decl)].accessors.first(where: { $0.accessorKind == .get && $0.modifiers.contains(.throwing) }) else { return inner }
            let type = sema.thrownType(of: getter)
            body[id].thrown = type
            body[id].flags.insert(.throwing)
            if !e.isTried { needsTry(id, "property access can throw but is not marked with 'try'") }
            return both(inner, type)
        default: return inner
        }
    }
    /// What throws an F where an E is wanted is an error: there is no conversion. A `do` whose
    /// clauses don't take everything throws what it catches again, also when nothing in it
    /// throws; then that is `any Error` (checkNonExhaustiveDoBody, checkThrownErrorType).
    /// `wanted` is what the place of `root` takes, or none where nothing may be thrown.
    /// What catches an error is looked up by its place in the source, and that doesn't find
    /// anything in an expression pattern: neither a `try!` nor a closure or a `do`. There it has
    /// to fit what is around the pattern, so `if case try! f() = x` is an error in a function that
    /// doesn't throw. Only what an autoclosure itself throws is known (getCaughtErrorTypeAt).
    /// It is the same in a function or type that a closure in a pattern declares: those bodies
    /// are gone through again with what is `around`.
    private func checkThrownTypes(_ root: Int32, _ wanted: SwlType, around: SwlType = .none) {
        func isWrong(_ type: SwlType, _ wanted: SwlType) -> Bool {
            !wanted.isNone && !wanted.isError && wanted != types.anyError && !type.isNone && !type.isError && type != types.never && type != wanted
        }
        func report(_ at: Int32, isEnd: Bool, _ type: SwlType, _ wanted: SwlType) {
            guard checked.insert(at).inserted else { return }
            let message = "thrown expression type '\(sema.shown(type))' cannot be converted to error type '\(sema.shown(wanted))'"
            let end = Int(body[at].end)
            if isEnd { fail(SwlRange(end, end), message) } else { fail(at, message) }
        }
        func thrown(by type: SwlType) -> SwlType {
            types.kind(type) == .function && functionFlags(type).contains(.throwing) ? throwsType(type) : .none
        }
        // `around` is what the context of the pattern takes, none outside of patterns.
        var stack = [(node: root, wanted: wanted, around: around)]
        while let (id, wanted, around) = stack.popLast() {
            work += 1
            let node = body[id], children = body.children(id)
            var inside = wanted, around = around
            switch node.kind {
            case .closure:
                let closure = body.closures[Int(node.value)]
                for c in closure.captureList where c.value >= 0 { stack.append((c.value, wanted, around)) }
                inside = around.isNone ? thrown(by: body[closure.node].type) : around
            case .autoclosure: inside = thrown(by: node.type)
            case .forceTry, .optionalTry: inside = around.isNone ? types.anyError : around
            case .exprPattern where around.isNone: around = wanted.isNone ? types.never : wanted
            case .deferStmt: inside = .none
            case .doStmt where children.count > 1:
                let explicit = node.flags.contains(.explicit) ? node.thrown : .none
                let type = !explicit.isNone ? explicit : node.type.isNone || node.type == types.never ? types.anyError : node.type
                let isExhaustive = children.dropFirst().contains { clause in
                    body.children(clause).prefix(Int(body[clause].value)).contains { body[body.child($0, 1)].kind == .none && isIrrefutable(body[$0].first) }
                }
                if !isExhaustive, isWrong(type, wanted) { report(children.last!, isEnd: true, type, wanted) }
                for c in children.dropFirst() { stack.append((c, wanted, around)) }
                stack.append((children[0], !around.isNone ? around : !isExhaustive && wanted.isNone ? .none : type, around))
                continue
            case .call, .binary, .prefixUnary, .postfixUnary, .memberRef, .subscriptRef, .declRef:
                if node.flags.contains(.throwing), isWrong(node.thrown, wanted) { report(id, isEnd: false, node.thrown, wanted) }
            case .throwStmt where !around.isNone:
                var value = children[0]
                while [.erasure, .paren].contains(body[value].kind) { value = body[value].first }
                if isWrong(body[value].type, wanted) { report(value, isEnd: false, body[value].type, wanted) }
            case .localDecl:
                let type = observedThrows[node.decl] ?? .none
                if isWrong(type, wanted) { report(id, isEnd: false, type, wanted) }
                for c in around.isNone ? [] : localBodies[id] ?? [] where c.body.root >= 0 {
                    c.checkThrownTypes(c.body.root, around, around: around)
                    hasErrors = hasErrors || c.hasErrors
                }
            default: break
            }
            for c in children { stack.append((c, inside, around)) }
        }
    }
    /// Each call without a `try`, if there is nothing else wrong.
    private func needsTry(_ id: Int32, _ message: String) {
        guard !hasErrors || lacksTry, checked.insert(id).inserted else { return }
        fail(id, message)
        lacksTry = true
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
    private var isInRethrows: Bool {
        var d: SwlDecl? = context
        while let at = d, !at.kind.isType, at.kind != .module { if at.modifiers.contains(.rethrows) { return true }; d = at.parent }
        return false
    }
    /// Whether a default argument is `nil`; any other counts as what its type says, whatever
    /// function it is.
    private func isNil(default node: SwlNode) -> Bool {
        node.decl >= 0 && sema.writtenDefault(of: sema.decls[Int(node.decl)], Int(node.value))?.is(NilLiteralExprSyntax.self) == true
    }
    /// Whether a function passed to one that `rethrows` throws.
    private func canThrow(argument id: Int32) -> Bool {
        var at = id
        while [.functionConversion, .covariantFunctionConversion, .paren, .load, .injectIntoOptional].contains(body[at].kind) { at = body[at].first }
        let type = withoutOptionals(rvalues(body[at].type))
        switch body[at].kind {
        case .nilLiteral: return false
        case .defaultArgument: return mayThrow(type) && !isNil(default: body[at])
        case .autoclosure:
            // Its body throws in the place of the call.
            return !(throwing[at] ?? .none).isNone
        case .closure:
            // One with a `try` throws by its type, whatever is behind the `try`; only in a
            // function that `rethrows` it's looked at more closely.
            if body.closures[Int(body[at].value)].hasExplicitThrows { return true }
            if !isInRethrows { return mayThrow(type) }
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
        checkValues()
        if !hasErrors { for decl in ownedLocals { sema.checkOwnership(decl) } }
        checkEffects()
        checkRethrows()
        checkUnused()
        checkSelfAssignments()
        checkInitialisers()
        checkInlined()
        body.argumentEnds = [:]
    }

    // MARK: Inlined elsewhere

    /// What a body is that other modules get a copy of, or nil. (FragileFunctionKindRequest in
    /// DeclContext.cpp, without the kind that Embedded Swift has for every other function.)
    private func inlinedKind() -> String? {
        var at: SwlDecl? = context
        if body.parameter >= 0 {
            if sema.scopeOfAccess(context, inlined: true).level == .everybody { return "a default argument value" }
            // Of a local function: as what is around it.
            at = context.isLocal ? context.parent : nil
        } else if context.kind == .variable, context.isInTypeContext, !context.isLocal {
            guard !context.isStatic, let owner = context.nominalParent, owner.kind == .struct, sema.has(owner, sema.names.frozen),
                  sema.scopeOfAccess(owner, inlined: true).level == .everybody else { return nil }
            return "a property initializer in a '@frozen' type"
        }
        while let decl = at, decl.kind != .module {
            defer { at = decl.kind == .accessor ? decl.storage?.parent : decl.parent }
            guard decl.kind.isFunction, !(decl.storage ?? decl).isLocal else { continue }
            guard sema.scopeOfAccess(decl.storage ?? decl, inlined: true).level == .everybody else { return nil }
            if sema.has(decl, sema.names.transparent) || sema.has(decl.storage ?? decl, sema.names.transparent) { return "a '@_transparent' function" }
            func isBackDeployed(_ d: SwlDecl) -> Bool { sema.has(d, types.name("backDeployed")) || sema.has(d, types.name("_backDeploy")) }
            for d in [decl, decl.storage] {
                guard let d else { continue }
                switch sema.copying(of: d) {
                case .inlinable: return "an '@inlinable' function"
                case .always: return "an '@export(implementation)' function"
                default: if isBackDeployed(d) { return "a '@backDeployed' function" }
                }
            }
            return nil
        }
        return nil
    }
    /// They can't see what isn't public there. (Port of diagnoseInlinableDeclRefAccess in
    /// ResilienceDiagnostics.cpp.)
    private func checkInlined() {
        guard !hasErrors, body.root >= 0, let kind = inlinedKind() else { return }
        // Of a property only the value counts, not what it declares.
        let isProperty = context.kind == .variable && body.parameter < 0
        func check(_ decl: SwlDecl, _ id: Int32) {
            guard decl.module === context.module, !decl.isLocal, decl.kind != .genericParam, decl.kind != .associatedType else { return }
            let scope = sema.scopeOfAccess(decl, inlined: true)
            if scope.level != .everybody { fail(id, "\(sema.describe(decl)) is \(scope.text) and cannot be referenced from \(kind)") }
        }
        var stack = [body.root], read: Set<Int32> = []
        while let id = stack.popLast() {
            let node = body[id]
            stack += body.children(id)
            if isProperty, node.kind == .namedPattern || node.kind == .typedPattern { continue }
            // What is only read doesn't need the setter.
            if node.kind == .load || read.contains(id) && [.memberRef, .subscriptRef, .paren, .tupleElement, .forceValue, .bindOptional].contains(node.kind) { read.insert(node.first) }
            else if [.declRef, .memberRef, .subscriptRef].contains(node.kind), node.decl >= 0, types.kind(node.type) == .lvalue, !read.contains(id) {
                let d = sema.decls[Int(node.decl)], access = sema.setterAccess(of: d)
                if d.module === context.module, !d.isLocal, access < sema.access(of: d), sema.access(of: d) >= .public {
                    fail(id, "setter for \(sema.describe(d)) is \(access.text) and cannot be referenced from \(kind)")
                }
            }
            if node.kind == .closure { stack += body.closures[Int(node.value)].captureList.map(\.value).filter { $0 >= 0 } }
            if node.kind == .localDecl, node.decl >= 0, sema.decls[Int(node.decl)].kind.isNominal, body.parameter < 0 {
                fail(id, "type '\(types.text(sema.decls[Int(node.decl)].name))' cannot be nested inside \(kind)")
            }
            if node.decl >= 0, node.kind != .defaultArgument, node.kind != .localDecl { check(sema.decls[Int(node.decl)], id) }
            guard !node.flags.contains(.implicit) else { continue }
            switch node.kind {
            case .typeRef, .typedPattern, .coerce, .isCast, .forcedCast, .conditionalCast, .isPattern:
                _ = types.contains(node.kind == .isCast ? node.thrown : node.type) { t in
                    switch self.types.kind(t) {
                    case .nominal: check(self.sema.decls[Int(self.types.payload(t))], id)
                    case .existential: for p in self.types.existentialProtocols(t) { check(self.sema.decls[Int(p)], id) }
                    default: break
                    }
                    return false
                }
            default: break
            }
        }
    }

    // MARK: rethrows

    /// A `rethrows` function throws only what a function that it is given throws: who calls it
    /// with one that doesn't throw has no `try`. (Port of what TypeCheckEffects.cpp does in one:
    /// classifyApply, classifyArgument, classifyFunctionBody, checkDoCatch.)
    private func checkRethrows() {
        guard context.kind.isFunction, context.modifiers.contains(.rethrows), body.root >= 0, !hasErrors else { return }
        if let at = ownThrow(in: body, body.root) {
            fail(at, body[at].kind == .throwStmt ? "a function declared 'rethrows' may only throw if its parameter does"
                 : "call can throw, but the error is not handled; a function declared 'rethrows' may only throw if its parameter does")
        }
    }
    /// Something below a node that throws whatever the parameters do, outside of what stops
    /// errors; or nil. The recursion
    /// is only into bodies of `do` and of closures, whose nesting the parser limits.
    private func ownThrow(in b: SwlBody, _ root: Int32) -> Int32? {
        var stack = [root]
        while let id = stack.popLast() {
            work += 1
            let children = b.children(id)
            switch b[id].kind {
            case .localDecl where b === body && !(observedThrows[b[id].decl] ?? .none).isNone: return id
            case .closure:
                for c in b.closures[Int(b[id].value)].captureList where c.value >= 0 { stack.append(c.value) }
                continue
            case .autoclosure, .forceTry, .optionalTry: continue
            case .throwStmt: return id
            case .doStmt where children.count > 1:
                let own = ownThrow(in: b, children[0])
                let isExhaustive = children.dropFirst().contains { clause in
                    b.children(clause).prefix(Int(b[clause].value)).contains { b[b.child($0, 1)].kind == .none && isIrrefutable(b[$0].first, in: b) }
                }
                if let own, !isExhaustive { return own }
                // What a clause throws follows from the parameters if what it catches does.
                if own != nil { stack += children.dropFirst() }
                continue
            case .call, .binary, .prefixUnary, .postfixUnary:
                if b[id].flags.contains(.throwing), throwsItself(b, id, children) { return id }
            case .memberRef, .subscriptRef, .declRef: if b[id].flags.contains(.throwing) { return id }
            default: break
            }
            stack += children
        }
        return nil
    }
    private func isIrrefutable(_ id: Int32, in b: SwlBody) -> Bool {
        if b === body { return isIrrefutable(id) }
        return [.anyPattern, .namedPattern].contains(b[id].kind)
    }
    private func throwsItself(_ b: SwlBody, _ id: Int32, _ children: [Int32]) -> Bool {
        // A closure that is called where it is made.
        var callee = children[0]
        while [.paren, .dotSelf, .functionConversion, .covariantFunctionConversion, .tryExpr].contains(b[callee].kind) { callee = b[callee].first }
        if b[callee].kind == .closure { return false }
        let (isMine, decl) = function(in: b, children[0])
        if isMine { return false }
        guard let decl else { return true }
        if decl.modifiers.contains(.rethrows) || isLikeRethrows(decl) {
            let params = sema.params(of: decl)
            for (i, c) in children.dropFirst().enumerated() {
                if i < params.count, !mayThrow(withoutOptionals(params[i].type)) { continue }
                for argument in b[c].kind == .varargs ? b.children(c) : [c] where argumentThrows(b, argument) { return true }
            }
            return false
        }
        return !isInside(decl)
    }
    private func mayThrow(_ type: SwlType) -> Bool { types.kind(type) == .function && functionFlags(type).contains(.throwing) && throwsType(type) != types.never }
    /// Whether a function that is passed throws by itself.
    private func argumentThrows(_ b: SwlBody, _ id: Int32) -> Bool {
        var at = id
        while [.functionConversion, .covariantFunctionConversion, .paren, .dotSelf, .load, .injectIntoOptional, .bindOptional, .optionalEvaluation, .forceValue, .tryExpr, .unsafeExpr].contains(b[at].kind) { at = b[at].first }
        switch b[at].kind {
        case .nilLiteral: return false
        case .closure: return false
        case .autoclosure: return b.children(at).contains { ownThrow(in: b, $0) != nil }
        default: break
        }
        if !mayThrow(withoutOptionals(rvalues(b[at].type))) { return false }
        if b[at].kind == .defaultArgument { return !isNil(default: b[at]) }
        let (isMine, decl) = function(in: b, at)
        if isMine { return false }
        guard let decl else { return true }
        return decl.modifiers.contains(.rethrows) || !isInside(decl)
    }
    /// A function or closure made inside the one that `rethrows` counts as not throwing by
    /// itself, whatever it does. That is upstream's rule, as measured.
    private func isInside(_ decl: SwlDecl) -> Bool {
        var at = decl.parent
        while let next = at, next.kind != .module {
            if next === context { return true }
            if next.kind.isType || next.kind == .extension { return false }
            at = next.parent
        }
        return false
    }
    /// What a callee or argument names: a parameter of the function that `rethrows`, one that
    /// can't be changed, or a function.
    private func function(in b: SwlBody, _ id: Int32) -> (isMine: Bool, decl: SwlDecl?) {
        var at = id
        while true {
            switch b[at].kind {
            case .declRef, .otherConstructorRef, .memberRef:
                guard b[at].decl >= 0 else { return (false, nil) }
                let d = sema.decls[Int(b[at].decl)]
                if let i = body.params.firstIndex(where: { $0 === d }) {
                    let written = sema.params(of: context)
                    return (i >= written.count || !written[i].flags.contains(.inout), nil)
                }
                return (false, d.kind.isFunction ? d : nil)
            case .dotSyntaxCall, .constructorRefCall, .functionConversion, .covariantFunctionConversion, .paren, .dotSelf, .load, .bindOptional, .forceValue, .optionalEvaluation, .injectIntoOptional, .unsafeExpr: at = b[at].first
            case .dotSyntaxBaseIgnored: at = b.child(at, 1)
            default: return (false, nil)
            }
        }
    }
    /// `func f<E>(_ g: () throws(E) -> ()) throws(E)`. (isRethrowLikeTypedThrows)
    private func isLikeRethrows(_ decl: SwlDecl) -> Bool {
        guard decl.kind.isFunction, let signature = sema.signature(of: decl) else { return false }
        let thrown = sema.thrownType(of: decl)
        guard types.kind(thrown) == .param, sema.genericParams(of: decl).contains(where: { sema.type(of: $0) == thrown }) else { return false }
        let protocols = signature.protocols(of: thrown).filter { !sema.isInvertible($0) && !sema.has($0, sema.names.marker) }
        guard protocols.count == 1, protocols[0].name == sema.names.Error, protocols[0].module === sema.swift else { return false }
        return sema.params(of: decl).allSatisfy { !mayThrow($0.type) || throwsType($0.type) == thrown }
    }
    /// A function that is named and not called, or a closure, as a statement. (Port of what
    /// upstream's `checkIgnoredExpr` has errors for; its warnings aren't given.)
    /// `x = x`, for something stored. As upstream, only a statement that isn't in a closure,
    /// and a property only of what is written the same.
    private func checkSelfAssignments() {
        guard body.root >= 0 else { return }
        func place(_ id: Int32) -> Int32 {
            var at = id
            while [.paren, .dotSelf, .load].contains(body[at].kind) { at = body[at].first }
            return at
        }
        func holder(_ id: Int32) -> Int32 {
            let base = body[id].first
            return base >= 0 && body[base].kind == .load ? body[base].first : base
        }
        var stack = [body.root]
        while let id = stack.popLast() {
            if body[id].kind == .closure || body[id].kind == .autoclosure { continue }
            let children = body.children(id)
            if body[id].kind != .assign {
                // Not `try x = x`.
                stack += children.filter { body[$0].kind != .assign || body[id].kind == .brace || body[id].kind.isStatement }
                continue
            }
            let a = place(children[0]), b = place(children[1])
            guard body[a].kind == body[b].kind, body[a].decl >= 0, body[a].decl == body[b].decl else { continue }
            let d = sema.decls[Int(body[a].decl)]
            guard d.kind == .variable, sema.isStored(d) else { continue }
            if body[a].kind == .declRef { fail(id, "assigning a variable to itself") } else if body[a].kind == .memberRef {
                let x = holder(a), y = holder(b)
                if x >= 0, y >= 0, body[x].kind == .declRef, body[y].kind == .declRef, body[x].decl == body[y].decl { fail(id, "assigning a property to itself") }
            }
        }
    }
    private func checkUnused() {
        guard body.root >= 0 else { return }
        var stack = [body.root]
        while let id = stack.popLast() {
            let children = body.children(id)
            stack += children
            // `if case let x? = 1`: the Optional is only there because of the pattern.
            if body[id].kind == .bindingCondition, !body[id].flags.contains(.explicit), body[children[0]].kind == .somePattern, body[children[1]].kind == .injectIntoOptional {
                let type = rvalues(body[body[children[1]].first].type)
                if object(type) == nil, !type.isError { fail(children[0], "optional pattern '?' cannot match value of non-optional type '\(sema.shown(type))'") }
            }
            // The branches of an `if` that gives nothing aren't wanted either.
            if body[id].kind == .ifExpr || body[id].kind == .switchExpr, withoutOptionals(rvalues(body[id].type)) == .void {
                for block in branches(body[id].first) where block >= 0 {
                    if let last = body.children(block).last, body[last].kind == .thenStmt, body[last].first >= 0 { checkIgnored(body[last].first) }
                }
            }
            guard body[id].kind == .brace || body[id].kind == .closure else { continue }
            // `{ f }` where what it gives isn't wanted.
            if body[id].kind == .closure, let value = children.last, !body[value].kind.isStatement, types.kind(body[id].type) == .function, types.typeOperand(body[id].type, 0) == .void {
                var at = value
                while [.paren, .functionConversion].contains(body[at].kind) { at = body[at].first }
                let isPath = body[at].kind == .keyPath
                if isPath || types.kind(rvalues(body[value].type)) == .function {
                    fail(value, isPath ? "result of key path is unused" : "function is unused")
                    continue
                }
            }
            for c in children where !body[c].kind.isStatement && !body[c].flags.contains(.impliedResult) {
                // On a closure, `single` is about what is in it.
                if body[c].kind == .closure { fail(c, "closure expression is unused"); continue }
                if body[c].flags.contains(.single) { continue }
                checkIgnored(c)
            }
        }
    }
    /// A value that nothing wants (checkIgnoredExpr).
    private func checkIgnored(_ c: Int32) {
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
        if body[at].kind == .keyPath { fail(c, "result of key path is unused"); return }
        guard types.kind(rvalues(body[at].type)) == .function else { return }
        if body[at].kind == .call, let d = called(at), sema.has(d, types.name("discardableResult")) { return }
        fail(c, "function is unused")
    }
    /// `self.init` and `super.init`: only as a statement, one of the two kinds, and the one
    /// that the initialiser is for. (Port of BodyInitKindRequest, of checkClassConstructorBody
    /// and of the rule for RebindSelfInConstructorExpr in MiscDiagnostics.cpp.)
    private func checkInitialisers() {
        guard context.kind == .initializer, body.root >= 0 else { return }
        var stack: [(id: Int32, isStatement: Bool, isNested: Bool)] = [(body.root, true, false)]
        var isChained: Bool?, isMixed = false, first: Int32 = -1
        while let (id, isStatement, isNested) = stack.popLast() {
            let kind = body[id].kind
            if kind == .rebindSelf {
                var at = body[id].first
                while [.injectIntoOptional, .paren, .tryExpr, .forceTry, .optionalTry, .unsafeExpr, .forceValue, .dotSelf, .call].contains(body[at].kind) { at = body[at].first }
                // In a call that has an error it is still the member's base.
                let base = body[at].kind == .dotSyntaxCall ? body.child(at, 1) : body[at].first
                let isSuper = base >= 0 && isSuperRef(base)
                if !isStatement || isNested {
                    fail(id, isSuper ? "initializer chaining ('super.init') cannot be nested in another expression" : "initializer delegation ('self.init') cannot be nested in another expression")
                } else if let known = isChained {
                    if known != isSuper, !isMixed { isMixed = true; fail(id, "initializer cannot both delegate ('self.init') and chain to a superclass initializer ('super.init')") }
                } else { (isChained, first) = (isSuper, id) }
            }
            let holds = kind == .brace || kind == .closure
            for c in body.children(id).reversed() { stack.append((c, holds, isNested || kind == .closure || kind == .deferStmt)) }
        }
        guard let nominal = context.nominalParent, nominal.kind == .class else { return }
        let isConvenience = context.modifiers.contains(.convenience), name = types.text(nominal.name)
        if isChained == true, isConvenience {
            fail(first, "convenience initializer for '\(name)' must delegate (with 'self.init') rather than chaining to a superclass initializer (with 'super.init')")
        } else if isChained == false, !isConvenience, context.parent?.kind == .class {
            sema.report("designated initializer for '\(name)' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer?", context, id: "initializer")
        } else if isChained == nil, !isConvenience, let parent = sema.superclassDecl(of: nominal) {
            // `super.init()` at the end, if there is only the one to call.
            let all = parent.members.filter { $0.kind == .initializer && !$0.modifiers.contains(.convenience) }
            if all.count == 1, all[0].modifiers.contains(.throwing), sema.params(of: all[0]).allSatisfy(\.hasDefault), !context.modifiers.contains(.throwing) || context.modifiers.contains(.rethrows) {
                sema.report("missing call to superclass's initializer; 'super.init' is a throwing initializer and requires either an explicit call or that this initializer is also marked as 'throws'", context, id: "initializer")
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
        if hasErrors { return }
        var allowed = SwlType.none
        if context.kind.isFunction, context.modifiers.contains(.throwing) || context.modifiers.contains(.rethrows) {
            allowed = sema.thrownType(of: context)
            if allowed.isNone { allowed = types.anyError }
        } else if context.throwsNever { allowed = types.never }
        checkThrownTypes(body.root, isObservedValue ? types.anyError : allowed)
        if isObservedValue { return }
        if out.isNone || hasErrors || context.kind == .module || allowed == types.anyError { return }
        func isFine(_ type: SwlType) -> Bool { type.isNone || type == types.never || type == allowed }
        if isFine(out) { return }
        // Everywhere that it comes from.
        var stack = [(at: body.root, isCaught: false)], count = 0
        while let (at, isCaught) = stack.popLast(), count < 100 {
            let from = body.children(at).filter { !isFine(thrown($0, isTried: true)) }
            if !from.isEmpty {
                let isDo = body[at].kind == .doStmt && body.children(at).count > 1
                for c in from.reversed() { stack.append((c, isDo ? c == body[at].first : isCaught)) }
                continue
            }
            count += 1
            fail(at, allowed.isNone || allowed == types.never ? "errors thrown from here are not handled" + (isCaught ? " because the enclosing catch is not exhaustive" : "")
                 : "thrown expression type '\(sema.shown(thrown(at, isTried: true)))' cannot be converted to error type '\(sema.shown(allowed))'")
        }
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
