// The typed tree of a solved expression: one declaration for every reference, and a node
// for every conversion that isn't written. After lib/Sema's CSApply.cpp (swl_expr.swift).
//
// `apply(_:)` goes up from the leaves; each step gives the node that now stands for the
// one it was given, which may be a new one around it.

extension SwlExprChecker {
    /// Rewrites the expressions and patterns of a solved system.
    func apply() {
        for t in typed where t.type.id >= 0 {
            let type = simplify(t.type)
            body[t.node].type = type
            if body[t.node].kind == .closure { setType(closure: t.node, type) }
        }
        // In one order in every run: what is made gets numbers, and some types are ordered by theirs.
        for (closure, type) in closureInfo.sorted(by: { $0.key < $1.key }) { setType(closure: body.closures[Int(closure)].node, simplify(type)) }
        for (d, type) in localTypes.sorted(by: { $0.key < $1.key }) { settle(sema.decls[Int(d)], simplify(type)) }
        for o in overloads where o.choice.kind == .decl {
            let d = sema.decls[Int(o.choice.decl)]
            if o.choice.isUnavailable, special(d) == .none { fail(o.loc.node, "'\(types.text(d.name))' is unavailable") }
            else if d.kind == .initializer, let made = d.nominalParent, sema.isUnavailable(type: made, from: context) { fail(o.loc.node, "'\(types.text(made.name))' is unavailable") }
            checkConformances(o, d)
        }
        for t in targets { apply(t) }
        // `{ x }` that returns nothing doesn't return `x`: that is a statement.
        let closures = closureInfo.sorted { $0.key < $1.key }
        for (closure, type) in closures where result(simplify(type)) == .void {
            let node = body.closures[Int(closure)].node
            guard let value = singleValue(node), body[body[node].first].flags.contains(.implicit), self.type(value) != .void,
                  body[value].kind != .ifExpr, body[value].kind != .switchExpr else { continue }
            body.setChildren(node, [value])
        }
        for (closure, type) in closures { returnVoid(from: body.closures[Int(closure)].node, result(simplify(type))) }
    }

    /// In a closure of several statements whose result is `()`, a `return` that had no value
    /// has none again; where it is a `()?`, the closure's end returns one, too.
    /// (visitReturnStmt, addImplicitVoidReturn)
    private func returnVoid(from closure: Int32, _ type: SwlType) {
        guard withoutOptionals(type) == .void, !body[closure].flags.contains(.single) else { return }
        func value(at place: Int32) -> Int32 { coerce(make(.tuple, [], .void, at: place), type) }
        let statements = body.children(closure)
        var stack = statements
        while let at = stack.popLast() {
            if body[at].kind == .returnStmt { if type == .void, body[at].first >= 0, isNothing(body[at].first) { body.setChildren(at, []) } }
            else if body[at].kind.isStatement, body[at].kind != .localDecl { stack += body.children(at) }
        }
        guard type != .void, statements.last.map({ body[$0].kind == .returnStmt }) != true else { return }
        body.setChildren(closure, statements + [make(.returnStmt, [value(at: closure)], .none, at: closure)])
    }

    /// The best there is may still need a conformance that Embedded Swift doesn't have.
    private func checkConformances(_ o: SwlOverload, _ d: SwlDecl) {
        let requirements = sema.signature(of: d)?.requirements ?? []
        if score[.unavailable] == 0, !requirements.contains(where: { $0.kind == .superclass }) { return }
        let subs = substitutions(o, d)
        if subs.isNone { return }
        let args = (0..<types.operandCount(subs)).map { simplify(types.typeOperand(subs, $0)) }
        for r in requirements where r.kind == .superclass || r.kind == .conformance && !sema.isSendable(r.proto!) {
            var params = d.parent.map { sema.contextParams(of: $0) } ?? []
            if d.kind != .variable { params += sema.genericParams(of: d) }
            guard params.count == args.count else { return }
            let subject = reduce(sema.substitute(r.subject, params, args))
            if r.kind == .superclass {
                // An `any P` can have that superclass and still be more than one reference.
                if types.kind(subject) == .existential, !sema.isClassArgument(subject) { fail(o.loc.node, "'\(types.text(d.name))' requires that '\(sema.shown(subject))' inherit from 'AnyObject'") }
                continue
            }
            if isUnavailable(subject, r.proto!) { fail(o.loc.node, "conformance of '\(sema.shown(subject))' to '\(types.text(r.proto!.name))' is unavailable") }
        }
    }

    /// Gives a local variable its final type.
    func settle(_ d: SwlDecl, _ type: SwlType) {
        // A property's or global's type is known, unless it is this that finds it.
        if d.typeState == .done, d.isInTypeContext || !d.isLocal, !d.type.isNone { return }
        d.type = hasVariables(type) ? .error : isInout(type) ? types.typeOperand(type, 0) : rvalue(type)
        d.typeState = .done
    }
    private func setType(closure id: Int32, _ type: SwlType) {
        guard types.kind(type) == .function else { return }
        body[id].type = type
        let closure = body.closures[Int(body[id].value)]
        for (d, p) in zip(closure.params, types.functionParams(type)) {
            if p.flags.contains(.inout) { d.modifiers.remove(.let) }
            settle(d, p.type)
        }
    }

    /// `let a = []` needs a type. As upstream (MiscDiagnostics.cpp) only the outermost
    /// expression is looked at, where nothing converts it: `_ = []`, `f([])` and what is in
    /// a closure are arrays of `Any`.
    private func checkLiteral(_ id: Int32) {
        var at = id
        while [.paren, .unsafeExpr, .tryExpr].contains(body[at].kind) { at = body[at].first }
        guard body[at].kind == .array || body[at].kind == .dictionary, defaulted.contains(at) else { return }
        fail(at, body.children(at).isEmpty ? "empty collection literal requires an explicit type"
             : "heterogeneous collection literal could only be inferred to '\(sema.shown(type(at)))'; add explicit type annotation if this is intentional")
    }

    private func apply(_ t: SwlGoal) {
        #if SWL_TRACE
        trace("apply \(t.node) \(t.node < 0 ? .none : body[t.node].kind) @\(t.node < 0 ? 0 : body[t.node].start)")
        #endif
        if t.node < 0 { finish(pattern: t.pattern, simplify(t.wanted)); unlabel(pattern: t.pattern); return }
        makesEscaping = body.parameter >= 0 && t.closure < 0
        var id = apply(t.node)
        if t.purpose == .initialization, t.wanted.isNone {
            if t.pattern >= 0 { checkLabels(t.pattern, rvalues(type(id))) }
            id = coerce(id, t.pattern < 0 ? rvalues(type(id)) : shape(t.pattern, rvalues(type(id))))
        } else if !t.wanted.isNone, !(simplify(t.wanted) == .void && (t.purpose == .closureResult || t.purpose == .branch)) {
            id = coerce(id, simplify(t.wanted))
            if !t.opaque.isNone, types.kind(rvalues(body[id].type)) == .function, !functionFlags(rvalues(body[id].type)).contains(.escaping) {
                fail(id, "using non-escaping function in a context expecting an '@escaping' closure")
            }
            if !t.opaque.isNone {
                let type = self.type(id)
                if types.kind(t.opaque) == .opaque, let protos = sema.opaqueSignature(t.opaque)?.signature.protocols(of: types.param(0, 0)), let proto = protos.first(where: { isUnavailable(type, $0) }) {
                    fail(id, "conformance of '\(sema.shown(type))' to '\(types.text(proto.name))' is unavailable")
                }
                id = make(.underlyingToOpaque, [id], t.opaque, at: id)
            }
        } else if !t.whole.isNone, simplify(t.whole) != .void { id = coerce(id, simplify(t.whole)) }
        else if t.purpose == .subject || t.purpose == .sequence, isLValue(type(id)) { id = loaded(id) }
        else if t.purpose != .unused, hasLValue(type(id)) { id = rvalue(node: id) }
        if !t.isNested, t.purpose != .sequence { checkLiteral(id) }
        put(id, for: t.node)
        if t.loop >= 0 { finish(loop: t.loop, type(t.node)) }
        if t.pattern >= 0 {
            if t.purpose == .sequence { checkLabels(t.pattern, elementType(type(t.node))) }
            finish(pattern: t.pattern, patternType(t, type(t.node)))
        }
    }

    /// Lets `new` take the place of the node `old`, which others refer to by number.
    func put(_ new: Int32, for old: Int32) {
        if new == old { return }
        let next = saved[old] ?? -1
        // Exchange the two, and point what is in the new one at the right number.
        let kept = body[old]
        body[old] = body[new]
        body[old].next = next
        body[new] = kept
        var stack = [old]
        while let at = stack.popLast() {
            var c = body[at].first
            if c == old { body[at].first = new; c = new }
            while c >= 0 {
                if body[c].next == old { body[c].next = new }
                stack.append(c)
                c = body[c].next
            }
        }
        for id in [old, new] where body[id].kind == .closure { body.closures[Int(body[id].value)].node = id }
    }

    // MARK: Small things

    func type(_ id: Int32) -> SwlType { body[id].type }
    func make(_ kind: SwlNodeKind, _ children: [Int32], _ type: SwlType, at: Int32) -> Int32 {
        body.add(kind, at: at, children, type: type)
    }
    func hasLValue(_ t: SwlType) -> Bool {
        guard types.flags(t).contains(.hasLValue) else { return false }
        switch types.kind(t) {
        case .lvalue: return types.payload(t) == 0
        case .tuple: return types.tupleElements(t).contains { hasLValue($0.type) }
        default: return false
        }
    }
    func rvalues(_ t: SwlType) -> SwlType {
        if isLValue(t) { return types.typeOperand(t, 0) }
        if types.kind(t) == .tuple, hasLValue(t) { return types.tuple(types.tupleElements(t).map { (rvalues($0.type), $0.label) }) }
        return t
    }
    /// Reads a place, inside of `!` and parentheses.
    private func load(_ id: Int32) -> Int32 {
        var at = id
        while body[at].kind == .paren || body[at].kind == .forceValue { at = body[at].first }
        return outward(from: at, to: id, body[at].kind == .load ? at : make(.load, [at], rvalue(type(at)), at: at))
    }
    /// The nodes around `inner` up to `end`, one in the other, get the type of what is in
    /// them now, `new`.
    private func outward(from inner: Int32, to end: Int32, _ new: Int32) -> Int32 {
        var chain: [Int32] = [], at = end, new = new
        while at != inner { chain.append(at); at = body[at].first }
        for id in chain.reversed() {
            body.setChildren(id, [new])
            body[id].type = body[id].kind == .forceValue ? object(type(new)) ?? .error : type(new)
            new = id
        }
        return new
    }
    /// The value of an expression that may be a place.
    func rvalue(node id: Int32) -> Int32 {
        var at = id
        while hasLValue(type(at)), [.forceValue, .paren, .dotSelf, .unsafeExpr, .tryExpr, .forceTry, .optionalTry].contains(body[at].kind) { at = body[at].first }
        return outward(from: at, to: id, hasLValue(type(at)) ? rvalue(plain: at) : at)
    }
    /// The same for a whole expression: what `unsafe` and `try` are for stays a place.
    private func loaded(_ id: Int32) -> Int32 {
        var at = id
        while body[at].kind == .forceValue || body[at].kind == .paren { at = body[at].first }
        return outward(from: at, to: id, isLValue(type(at)) ? load(at) : at)
    }
    private func rvalue(plain id: Int32) -> Int32 {
        switch body[id].kind {
        case .tuple:
            let list = body.children(id).map { c -> Int32 in let new = rvalue(node: c); if new != c { body[new].label = body[c].label }; return new }
            body.setChildren(id, list)
            body[id].type = types.tuple(list.map { (type($0), body[$0].label) })
            return id
        default: return isLValue(type(id)) ? load(id) : id
        }
    }
    func fail(internal id: Int32, _ what: String) -> Int32 {
        // `run` says it of a type that was too large.
        if !types.overflowed { fail(id, "internal error: " + what) }
        body[id].type = .error
        return id
    }

    // MARK: Conversions

    /// A value of another type, as the solver decided that it converts.
    func coerce(_ id: Int32, _ to: SwlType) -> Int32 {
        let from = type(id)
        if from == to || from.isError || to.isError { return id }
        if types.kind(to) == .packExpansion {
            fail(id, SwlExprChecker.noPacks)
            body[id].type = .error
            return id
        }
        if let how = restrictions.first(where: { $0.from == from && $0.to == to })?.how {
            switch how {
            case .none, .deepEquality: break
            case .superclass: return toSuperclass(id, to)
            case .existential, .metatypeToExistential: return erase(id, to)
            case .valueToOptional:
                checkConsumption(id, to)
                return inject(coerce(id, object(to) ?? .error), to)
            case .optionalToOptional: return betweenOptionals(id, to)
            case .arrayUpcast, .dictionaryUpcast, .setUpcast: return upcast(id, to)
            case .anyHashable:
                if types.kind(from) == .existential { return opening(rvalue(node: id)) { make(.anyHashableErasure, [$0], to, at: id) } }
                return make(.anyHashableErasure, [rvalue(node: id)], to, at: id)
            case .inoutToPointer, .arrayToPointer, .stringToPointer:
                let kind: SwlNodeKind = how == .inoutToPointer ? .inoutToPointer : how == .arrayToPointer ? .arrayToPointer : .stringToPointer
                let plain = object(to) ?? to
                let out = make(kind, [id], plain, at: id)
                return plain == to ? out : inject(out, to)
            case .pointerToPointer:
                if let inner = object(from), let plain = object(to) {
                    let bound = make(.bindOptional, [id], inner, at: id)
                    return make(.optionalEvaluation, [inject(make(.pointerToPointer, [bound], plain, at: id), to)], to, at: id)
                }
                if let plain = object(to) { return inject(make(.pointerToPointer, [id], plain, at: id), to) }
                return make(.pointerToPointer, [id], to, at: id)
            }
        }
        switch types.kind(from) {
        case .lvalue:
            if types.payload(from) == 1 { return body[id].kind == .inoutRef ? coerce(body[id].first, to) : id }
            if isInout(to) { return make(.inoutRef, [id], to, at: id) }
            if isLValue(to) { return id }
            return coerce(load(id), to)
        case .tuple:
            guard types.kind(to) == .tuple else { break }
            if hasLValue(from) {
                let value = rvalue(node: id)
                return hasLValue(type(value)) ? fail(internal: id, "'\(sema.shown(from))' can't be read") : coerce(value, to)
            }
            return betweenTuples(id, to)
        case .function:
            guard types.kind(to) == .function else { break }
            if functionFlags(to).contains(.conventionC), !functionFlags(from).contains(.conventionC) { checkCFunction(id) }
            var from = from
            if functionFlags(from).contains(.escaping), !functionFlags(to).contains(.escaping) || functionFlags(to).contains(.sendable) != functionFlags(from).contains(.sendable) {
                // A closure simply is of the type that is wanted.
                var flags = functionFlags(from)
                // A default argument is made as an escaping one.
                if !functionFlags(to).contains(.escaping), !makesEscaping { flags.remove(.escaping) }
                if functionFlags(to).contains(.sendable) { flags.insert(.sendable) }
                let new = types.function(types.functionParams(from), result(from), throwing: throwsOperand(from), flags)
                if retype(closure: id, new) { from = new; if from == to { return id } }
            }
            // What a default argument's function makes is escaping; that it isn't comes last.
            if makesEscaping, functionFlags(from).contains(.escaping), !functionFlags(to).contains(.escaping) {
                let made = types.function(types.functionParams(to), result(to), throwing: throwsOperand(to), functionFlags(to).union(.escaping))
                return make(.functionConversion, [made == from ? id : make(.functionConversion, [id], made, at: id)], to, at: id)
            }
            return make(.functionConversion, [id], to, at: id)
        case .metatype, .existentialMetatype:
            if types.kind(to) == .metatype { return make(.metatypeConversion, [id], to, at: id) }
        default: break
        }
        if isUninhabited(from) { return make(.unreachable, [id], to, at: id) }
        if types.kind(to) == .existential || types.kind(to) == .existentialMetatype { return erase(id, to) }
        if let inner = object(to) {
            if object(from) != nil { return betweenOptionals(id, to) }
            checkConsumption(id, to)
            return inject(coerce(id, inner), to)
        }
        if behavior(to) == .class { return toSuperclass(id, to) }
        if types.kind(from) == .nominal, types.kind(to) == .nominal, types.payload(from) == types.payload(to), types.operandCount(from) > 0 { return upcast(id, to) }
        return fail(internal: id, "no conversion from '\(sema.shown(from))' to '\(sema.shown(to))'")
    }
    /// Where swiftc says that an expression is: at a call's function, an operator, a
    /// member's name.
    private func caret(_ id: Int32) -> Int32 {
        var at = id
        while true {
            switch body[at].kind {
            case .call, .binary, .prefixUnary, .postfixUnary, .dotSyntaxCall, .constructorRefCall, .paren, .load, .tryExpr, .forceTry, .unsafeExpr, .functionConversion, .openExistential:
                let next = body[at].kind == .openExistential ? body.child(at, 1) : body[at].first
                if next < 0 { return body[at].start }
                at = next
            case .memberRef, .tupleElement: return body.nameStarts[at] ?? body[at].end
            case .coerce, .forcedCast, .conditionalCast, .isCast:
                if let word = body.nameStarts[at] { return word }
                at = body[at].first
            case .subscriptRef, .ternary: return body[at].value >= 0 ? body[at].value : body[at].end
            case .optionalEvaluation, .injectIntoOptional, .forceValue: return body[at].end
            case .bindOptional:
                // Only a written `?` has a place of its own.
                let bound = body[at].first
                if body[bound].end != body[at].end { return body[at].end }
                at = bound
            default: return body[at].start
            }
        }
    }
    /// A C function has no context, so only a function's name or a closure can become one.
    /// (Upstream's maybeDiagnoseUnsupportedFunctionConversion; whether something is captured
    /// is for SILGen.)
    private func checkCFunction(_ id: Int32) {
        var at = id
        while true {
            switch body[at].kind {
            case .paren, .load, .unsafeExpr: at = body[at].first; continue
            case .dotSyntaxBaseIgnored: at = body.child(at, 1); continue
            case .functionConversion where functionFlags(type(at)).union(.sendable) == functionFlags(type(body[at].first)).union(.sendable): at = body[at].first; continue
            case .closure: return
            case .declRef:
                guard body[at].decl >= 0 else { break }
                let d = sema.decls[Int(body[at].decl)]
                guard d.kind == .function else { break }
                if d.isInTypeContext { fail(id, "a C function pointer cannot be formed from a method") }
                else if !sema.genericParams(of: d).isEmpty { fail(id, "a C function pointer cannot be formed from a reference to a generic function") }
                return
            default: break
            }
            fail(id, "a C function pointer can only be formed from a reference to a 'func' or a literal closure")
            return
        }
    }
    func isCopyable(_ t: SwlType) -> Bool {
        let t = rvalue(t)
        guard types.isTypeParameter(t) || [.nominal, .existential, .opaque].contains(types.kind(t)), let copyable = sema.known(sema.names.Copyable) else { return true }
        return sema.satisfies(t, copyable, signature)
    }
    /// What can't be consumed: a stored property only as a part of something noncopyable, and
    /// what is calculated not at all. (findSyntacticErrorForConsume)
    private func whyNotConsumable(_ id: Int32) -> String? {
        let isMovable = !isCopyable(type(id))
        let noStorage = "'consume' can only be used to partially consume storage"
        let isPart = "'consume' can only be used to partially consume storage of a noncopyable type"
        var at = id, partial = false
        while true {
            switch body[at].kind {
            case .declRef: return partial && !isMovable ? isPart : nil
            case .load: at = body[at].first
            case .memberRef:
                partial = true
                let d = sema.decls[Int(body[at].decl)]
                let isOpen = d.nominalParent?.kind == .class && !d.modifiers.contains(.final) && !d.nominalParent!.modifiers.contains(.final) && !d.isStatic && !body[at].flags.contains(.direct)
                if d.kind != .variable || !sema.isStored(d) || isOpen { return isMovable ? noStorage : isPart }
                at = body[at].first
            case .call, .binary, .prefixUnary, .postfixUnary, .constructorRefCall, .dotSyntaxCall, .subscriptRef: return isMovable ? noStorage : isPart
            default: return "'consume' can only be applied to a local binding ('let', 'var', or parameter)"
            }
        }
    }
    /// A value that can't be copied is used up when it is put into an optional or an
    /// existential. Where that isn't to be expected, `consume` has to say so. (willHaveConfusingConsumption)
    private func checkConsumption(_ id: Int32, _ to: SwlType) {
        guard isVisible, !isCopyable(type(id)) else { return }
        var at = id
        while body[at].kind == .paren || body[at].kind == .load { at = body[at].first }
        if body[at].kind != .consume, whyNotConsumable(at) == nil { fail(id, "implicit conversion to '\(sema.shown(to))' is consuming") }
    }
    /// As `coerce`, where nobody would think that the value is gone afterwards.
    private func coerceVisibly(_ id: Int32, _ to: SwlType) -> Int32 {
        let saved = isVisible
        isVisible = true
        defer { isVisible = saved }
        return coerce(id, to)
    }
    private func upcast(_ id: Int32, _ to: SwlType) -> Int32 {
        let from = type(id)
        var literal = id
        while body[literal].kind == .paren { literal = body[literal].first }
        if body[literal].kind == .array || body[literal].kind == .dictionary {
            // The elements of a literal convert as they are.
            let isArray = body[literal].kind == .array, children = body.children(literal)
            body.setChildren(literal, children.enumerated().map { i, c in coerce(c, types.typeOperand(to, isArray ? 0 : i % 2)) })
            var at = id
            while at != literal { body[at].type = to; at = body[at].first }
            body[literal].type = to
            return id
        }
        let place = caret(id)
        let parts = (0..<types.operandCount(from)).map { i in
            let value = make(.openedValue, [], types.typeOperand(from, i), at: id)
            body[value].start = place
            body[value].end = place
            return coerce(value, types.typeOperand(to, i))
        }
        return make(.collectionUpcast, [id] + parts, to, at: id)
    }
    private func erase(_ id: Int32, _ to: SwlType) -> Int32 {
        checkConsumption(id, to)
        if types.kind(type(id)) == .existential || types.kind(type(id)) == .existentialMetatype { return opening(id) { make(.erasure, [$0], to, at: id) } }
        return make(.erasure, [id], to, at: id)
    }
    /// An expression of what is in an existential.
    private func opening(_ id: Int32, _ use: (Int32) -> Int32) -> Int32 {
        let inner = use(make(.openedValue, [], types.opened(type(id), opening(id)), at: id))
        return make(.openExistential, [id, inner], type(inner), at: inner)
    }
    /// The end of a member or call whose existentials are open. What has the type of what is
    /// in one, or a type made of it, is erased.
    private func close(_ id: Int32, _ key: Int32) -> Int32 {
        guard let list = opened.removeValue(forKey: key) else { return id }
        var out = id
        let t = type(out)
        if types.hasOpened(t) { out = coerce(rvalue(node: out), sema.closed(rvalue(t))) }
        for o in list.reversed() { out = make(.openExistential, [o.existential, out], type(out), at: id) }
        return out
    }
    private func inject(_ id: Int32, _ to: SwlType) -> Int32 { make(.injectIntoOptional, [id], to, at: id) }
    private func isUninhabited(_ t: SwlType) -> Bool {
        guard let d = nominal(t), d.kind == .enum else { return false }
        return sema.enumElements(of: d).isEmpty && d.module === sema.swift && t == types.never
    }
    private func retype(closure id: Int32, _ type: SwlType) -> Bool {
        if body[id].kind == .paren {
            guard retype(closure: body[id].first, type) else { return false }
            body[id].type = type
            return true
        }
        guard body[id].kind == .closure else { return false }
        body[id].type = type
        return true
    }
    private func toSuperclass(_ id: Int32, _ to: SwlType) -> Int32 {
        let from = type(id)
        if types.kind(from) == .existential { return opening(id) { toSuperclass($0, to) } }
        if types.isTypeParameter(from) || types.kind(from) == .opened || types.kind(from) == .opaque || types.kind(from) == .member {
            let up = superclass(from)
            let out = make(.archetypeToSuper, [id], up, at: id)
            return up == to ? out : toSuperclass(out, to)
        }
        return make(.derivedToBase, [id], to, at: id)
    }
    private func betweenOptionals(_ id: Int32, _ to: SwlType) -> Int32 {
        var chain = [to]
        while let next = object(chain.last!) { chain.append(next) }
        let from = type(id)
        if let i = chain.firstIndex(of: from), i > 0 {
            var out = id
            for k in stride(from: i - 1, through: 0, by: -1) { out = inject(out, chain[k]) }
            return out
        }
        let bound = make(.bindOptional, [id], object(from) ?? .error, at: id)
        return make(.optionalEvaluation, [inject(coerce(bound, object(to) ?? .error), to)], to, at: id)
    }
    private func betweenTuples(_ id: Int32, _ to: SwlType) -> Int32 {
        let wanted = types.tupleElements(to)
        // `(T, T)` of `(U, U)` of ...: a few variables make a tree of any size.
        tupleParts += wanted.count
        if tupleParts > SwlExprChecker.maxTupleParts { types.overflowed = true; return id }
        if body[id].kind == .tuple {
            let children = body.children(id)
            let list = zip(children, wanted).map { c, w -> Int32 in
                let new = coerce(c, w.type)
                body[new].label = w.label
                return new
            }
            body.setChildren(id, list)
            body[id].type = to
            return id
        }
        // Only the names differ, or each element converts.
        let from = types.tupleElements(type(id))
        let list = zip(from, wanted).map { f, w -> Int32 in
            let one = make(.openedValue, [], f.type, at: id)
            let new = coerce(one, w.type)
            body[new].label = w.label
            return new
        }
        let made = make(.tuple, list, to, at: id)
        return make(.destructureTuple, [id, made], to, at: id)
    }

    // MARK: References

    /// Generic arguments of a chosen declaration.
    func substitutions(_ o: SwlOverload, _ d: SwlDecl) -> SwlType {
        if d.kind == .variable, d.isLocal, !d.isInTypeContext { return .none }
        var args: [SwlType] = []
        if d.isInTypeContext, let parent = d.parent {
            if d.nominalParent?.kind == .protocol { args = [o.base] }
            else { args = sema.contextSubstitution(of: parent, for: o.base).args }
        } else if let parent = d.parent, parent.kind != .module { args = sema.contextParams(of: parent).map { reduce(sema.type(of: $0)) } }
        args += o.args
        return args.isEmpty ? .none : types.make(.pack, 0, args.map(\.id))
    }
    /// The type whose member a declaration is, for this base.
    private func container(_ o: SwlOverload, _ d: SwlDecl) -> SwlType {
        guard let nominal = d.nominalParent, nominal.kind != .protocol else { return o.base }
        return types.nominal(nominal, sema.contextSubstitution(of: d.parent!, for: o.base).args)
    }
    /// What a member of a class gives: `Self` is the class that declares it there.
    /// `whole` is the same for the type that it was asked of; or `Self` is `asked`.
    private func declared(_ o: SwlOverload, _ d: SwlDecl, _ whole: SwlType, as asked: SwlType = .none) -> SwlType {
        guard d.isInTypeContext, let parent = d.parent, d.nominalParent?.kind == .class else { return whole }
        let me = asked.isNone ? container(o, d) : asked
        if d.kind == .initializer { return object(whole) != nil ? optional(me) : me }
        let given = d.kind == .variable ? sema.variableType(of: d) : result(sema.interfaceType(of: d))
        guard types.flags(given).contains(.hasDynamicSelf) else { return whole }
        var params = sema.contextParams(of: parent)
        if d.kind != .variable { params += sema.genericParams(of: d) }
        var t = sema.substitute(given, params, sema.contextSubstitution(of: parent, for: o.base).args + o.args)
        t = reduce(types.transform(t, only: .hasDynamicSelf) { types.kind($0) == .dynamicSelf ? me : nil })
        return isLValue(whole) ? lvalue(t) : t
    }
    private func with(result r: SwlType, _ t: SwlType) -> SwlType {
        r == result(t) ? t : types.function(types.functionParams(t), r, throwing: throwsOperand(t), functionFlags(t))
    }
    private func covariant(_ id: Int32, _ to: SwlType) -> Int32 {
        // Of an existential's value: `close` erases it.
        if type(id) == to || types.hasOpened(type(id)) { return id }
        return make(types.kind(to) == .function && types.kind(type(id)) == .function ? .covariantFunctionConversion : .covariantReturnConversion, [id], to, at: id)
    }
    private func forced(_ id: Int32, _ node: Int32) -> Int32 {
        guard forcedNodes.contains(node) else { return id }
        let t = type(id)
        let inner = object(rvalue(t)) ?? .error
        return make(.forceValue, [id], isLValue(t) ? lvalue(inner) : inner, at: id)
    }
    private func unlabelled(function t: SwlType) -> SwlType {
        types.function(types.functionParams(t).map { SwlParam(type: $0.type, flags: $0.flags) }, result(t), throwing: throwsOperand(t), functionFlags(t))
    }
    /// The curried type of a member: a function of `Self`.
    private func curried(_ t: SwlType, _ d: SwlDecl, _ me: SwlType) -> SwlType {
        var flags: SwlParamFlags = []
        var me = me
        if d.isStatic || d.kind == .initializer || d.kind == .enumElement { me = types.metatype(me) }
        else { flags = selfFlags(d) }
        return types.function([SwlParam(type: me, flags: flags)], types.kind(t) == .function ? unlabelled(function: t) : t, .escaping)
    }

    private func reference(_ id: Int32, _ o: SwlOverload) -> Int32 {
        let d = sema.decls[Int(o.choice.decl)]
        let subs = substitutions(o, d)
        if d.isInTypeContext {
            // An operator.
            let me = container(o, d)
            let base = make(.typeRef, [], types.metatype(me), at: id)
            return member(id, o, base, isApplied: body[id].flags.contains(.applied))
        }
        // Which one it is decides what is captured.
        if d.kind == .function, d.isLocal, let home = overloadHome[o.loc.node] { functionUses.append((d, home)) }
        body[id].kind = .declRef
        body[id].decl = d.id
        body[id].subs = subs
        body[id].value = -1
        body[id].type = o.type
        // In its own `didSet` it is what is stored.
        if d.kind == .variable, let f = functionHere(), f.kind == .accessor, f.storage === d, sema.isStored(d) { body[id].flags.insert(.direct) }
        if d.kind == .variable, d.modifiers.contains(.let), isInitializable(d, id) {
            // Read before it is known to have a value: checked later.
            body[id].type = lvalue(rvalue(o.type))
            return load(id)
        }
        // What a function gives is forced where it is called.
        return d.kind == .variable ? forced(id, o.loc.node) : id
    }
    private func isLet(_ decl: Int32) -> Bool { decl >= 0 && sema.decls[Int(decl)].kind == .variable && sema.decls[Int(decl)].modifiers.contains(.let) }
    private func isInitializable(_ d: SwlDecl, _ id: Int32) -> Bool {
        guard let binding = d.binding, binding.initializer == nil, !body[id].flags.contains(.assigned), !nested.contains(id) else { return false }
        if d.isLocal { return home[d.id] != nil && uninitialized.contains(d.id) }
        // Of a main file: its statements are one function.
        return Int(d.file) == file.index && binding.accessorBlock == nil && (context.kind == .module || context.kind == .variable && !context.isInTypeContext && !context.isLocal)
    }

    /// `base.member`, whose base is done.
    func member(_ id: Int32, _ o: SwlOverload, _ given: Int32, isApplied: Bool) -> Int32 {
        var base = given
        if o.choice.kind == .typeValue {
            base = rvalue(node: base)
            let instance = types.typeOperand(type(base), 0)
            let value = make(.typeValue, [], intType, at: id)
            body[value].start = body[id].end
            let given = sema.contextSubstitution(of: decl(instance), for: instance).args
            guard Int(o.choice.decl) < given.count else { return fail(internal: id, "no such argument of a type") }
            body[value].subs = given[Int(o.choice.decl)]
            body[id].kind = .dotSyntaxBaseIgnored
            body[id].type = intType
            body[id].decl = -1
            body[id].value = -1
            body.setChildren(id, [base, value])
            return id
        }
        if o.choice.kind == .tupleElement {
            // Of a `let` that gets its value later, the element is loaded, not the whole.
            let isInitializable = body[base].kind == .load && body[body[base].first].kind == .declRef && isLet(body[body[base].first].decl)
            if isInitializable { base = body[base].first } else if !isLValue(type(base)) { base = rvalue(node: base) }
            body[id].kind = .tupleElement
            body[id].value = o.choice.decl
            body[id].decl = -1
            let elements = types.tupleElements(rvalue(type(base)))
            guard Int(o.choice.decl) < elements.count else { return fail(internal: id, "no such element of a tuple") }
            let t = elements[Int(o.choice.decl)].type
            body[id].type = isLValue(type(base)) ? lvalue(t) : t
            body.setChildren(id, [base])
            return isInitializable ? load(id) : id
        }
        let d = sema.decls[Int(o.choice.decl)]
        if d.kind.isType {
            // `.Nested()`: the type, after one that only says where it is.
            base = rvalue(node: base)
            // A type in an `extension [T] where T: P` is only there for these.
            if let ext = d.parent, ext.kind == .extension, ext.whereClause != nil, let nominal = ext.extended, nominal.kind != .protocol, let wanted = sema.signature(of: ext) {
                let whole = types.kind(type(base)) == .metatype ? types.typeOperand(type(base), 0) : type(base)
                let args = sema.contextSubstitution(of: nominal, for: whole).args, params = sema.contextParams(of: ext)
                if types.kind(whole) == .nominal, args.count == params.count {
                    for r in wanted.requirements {
                        let subject = sema.substitute(r.subject, params, args), other = r.type.isNone ? r.type : sema.substitute(r.type, params, args)
                        if subject.isError || other.isError || sema.isSatisfied(r.with(subject, other), signature) { continue }
                        fail(id, "'\(types.text(d.name))' is in an extension whose requirements '\(sema.shown(whole))' does not meet")
                        break
                    }
                }
            }
            let value = make(.typeRef, [], o.type, at: id)
            body[value].start = body[id].end
            body[id].kind = .dotSyntaxBaseIgnored
            body[id].type = o.type
            body[id].decl = -1
            body[id].value = -1
            body.setChildren(id, [base, value])
            return id
        }
        if o.choice.base.isNone, !d.isInTypeContext { return reference(id, o) }
        let isSuper = body[given].kind == .superRef
        let baseType = rvalue(type(base))
        let isInstance = types.kind(baseType) != .metatype && types.kind(baseType) != .existentialMetatype
        let subs = substitutions(o, d)
        let isLater = !isInstance && !d.isStatic && d.kind == .function
        let whole = o.type
        let isValue = isLater || !isApplied && d.kind != .variable && (d.kind != .enumElement || sema.hasPayload(d))
        if isValue, d.modifiers.contains(.mutating) { fail(id, "cannot reference 'mutating' method as function value") }
        // Of an existential's value. Of a function that isn't called it is opened inside.
        if !o.opened.isNone, !isValue || isInstance && d.nominalParent?.kind != .protocol { base = open(base, o.opened, d, id) }
        let me = isValue ? sema.closed(container(o, d)) : container(o, d)
        if isInstance { base = coerce(self: base, me, d) }
        else {
            if !isLater { base = coerce(rvalue(node: base), isValue && !o.opened.isNone && types.kind(baseType) == .existentialMetatype ? baseType : types.metatype(me)) }
            base = rvalue(node: base)
        }
        if d.kind == .variable {
            body[id].kind = .memberRef
            body[id].decl = d.id
            body[id].subs = subs
            body[id].value = -1
            body[id].flags.formUnion(access(d, base, isSuper))
            body[id].type = whole
            body.setChildren(id, [base])
            if isInstance, d.modifiers.contains(.let), !isLValue(whole), isOwnInitializer(d, base) {
                body[id].type = lvalue(whole)
                return forced(load(id), id)
            }
            if ofClass(o, d) {
                body[id].type = declared(o, d, whole)
                return forced(close(covariant(id, declared(o, d, whole, as: o.opened)), id), o.loc.node)
            }
            if !o.opened.isNone { body[id].type = inside(o, d, sema.variableType(of: d), whole) }
            else { body[id].type = declared(o, d, whole); return forced(covariant(id, whole), o.loc.node) }
            return forced(close(id, id), o.loc.node)
        }
        // `init(side:)` starts at its first word.
        let start = body.nameStarts[id] ?? body[id].end
        let ref = body.add(.declRef, SwlRange(Int(start), Int(body[id].end)), [], body[id].flags.intersection(.implicit))
        body[ref].decl = d.id
        body[ref].subs = subs
        if isSuper { body[ref].flags.insert(.viaSuper) }
        body[id].decl = -1
        body[id].value = -1
        if isValue, isSuper || !isInstance && !isLater && d.kind != .enumElement, types.kind(whole) == .function {
            // A function with the base in it.
            body[ref].type = curried(with(result: declared(o, d, result(whole)), whole), d, me)
            if isSuper { return curry(ref, o, d, whole, base, at: id) }
            let place = SwlRange(types.kind(type(base)) == .existentialMetatype ? Int(start) : Int(body[id].start), Int(body[id].end))
            let made = make(.dotSelf, [base], type(base), at: base), at = body.add(.none, place)
            // What isn't known until the program runs is worked out once, outside.
            let instance = types.kind(type(base)) == .metatype ? types.typeOperand(type(base), 0) : .none
            if body[base].kind == .typeRef, !types.isTypeParameter(instance), types.kind(instance) != .dynamicSelf { return curry(ref, o, d, whole, made, at: at) }
            let holder = makeLocal(types.name("$base$"), Int(body[base].start), isLet: true, isWritten: false)
            holder.type = type(base)
            let use = make(.declRef, [], type(base), at: base)
            body[use].decl = holder.id
            if body[base].flags.contains(.implicit) { body[use].end = body[use].start }
            let out = curry(ref, o, d, whole, use, at: at)
            body.closures[Int(body[out].value)].captureList = [(holder, made)]
            body.closures[Int(body[out].value)].captures.append(holder)
            return out
        }
        if isValue, types.kind(whole) == .function {
            // A function of `self` that gives such a function.
            let own = isLater ? whole : with(result: declared(o, d, result(whole)), whole)
            let outer = isLater ? whole : curried(own, d, me)
            // `D.method` that a superclass C declares: `{ (self: D) in (self as C).method }`.
            let isAbove = isLater && d.nominalParent?.kind == .class && types.kind(result(whole)) == .function
            body[ref].type = isAbove ? curried(with(result: declared(o, d, result(result(whole))), result(whole)), d, me) : outer
            guard let param = types.functionParams(outer).first else { return fail(internal: id, "no function of 'self'") }
            let selfParam = makeLocal(types.name("self"), Int(body[ref].start), isLet: true)
            selfParam.type = param.type
            let made = thunk([selfParam], outer, at: ref) { args in
                curry(ref, o, d, result(outer), isAbove ? coerce(self: args[0], me, d) : args[0], at: ref)
            }
            body[id].kind = isLater ? .dotSyntaxBaseIgnored : .dotSyntaxCall
            body[id].type = own
            body.setChildren(id, isLater ? [base, made] : [made, base])
            if ofClass(o, d) { return close(covariant(id, with(result: declared(o, d, result(whole), as: o.opened), whole)), id) }
            return covariant(id, whole)
        }
        let own = types.kind(whole) == .function && (o.opened.isNone || ofClass(o, d)) ? with(result: declared(o, d, result(whole)), whole) : whole
        body[ref].type = curried(own, d, me)
        body[id].kind = d.kind == .initializer ? .constructorRefCall : .dotSyntaxCall
        body[id].type = own
        if !o.opened.isNone, !ofClass(o, d), let t = Optional(sema.interfaceType(of: d)), types.kind(t) == .function, types.kind(whole) == .function {
            body[id].type = types.function(insideParams(o, d, types.functionParams(whole)), inside(o, d, result(t), result(whole)), throwing: throwsOperand(whole), functionFlags(whole))
            if d.nominalParent?.kind == .protocol { body[ref].type = curried(type(id), d, me) }
        }
        body.setChildren(id, [ref, base])
        if ofClass(o, d), types.kind(whole) == .function { return covariant(id, with(result: declared(o, d, result(whole), as: o.opened), whole)) }
        return covariant(id, whole)
    }
    /// Whether it's a class's own member that is asked of what is in an `any C & P`: that
    /// gives a `C`, which is the opened type if it is declared as `Self`.
    private func ofClass(_ o: SwlOverload, _ d: SwlDecl) -> Bool { !o.opened.isNone && d.nominalParent?.kind == .class }
    /// The type of a member of an existential's value while that is open.
    private func inside(_ o: SwlOverload, _ d: SwlDecl, _ declared: SwlType, _ outside: SwlType) -> SwlType {
        guard d.nominalParent?.kind == .protocol, types.contains(declared, { $0 == types.param(0, 0) }) else { return outside }
        return sema.substitute(declared, sema.contextParams(of: d.parent!) + sema.genericParams(of: d), [o.opened] + o.args)
    }
    /// The same for its parameters, which can be functions of `Self`: what is given for these
    /// takes an `any P`, and is converted.
    private func insideParams(_ o: SwlOverload, _ d: SwlDecl, _ outside: [SwlParam]) -> [SwlParam] {
        let list = types.functionParams(sema.interfaceType(of: d))
        guard d.nominalParent?.kind == .protocol, list.count == outside.count else { return outside }
        return zip(outside, list).map { p, declared in
            var p = p
            if types.kind(p.type) == .function || object(p.type) != nil || types.kind(p.type) == .tuple || types.kind(p.type) == .nominal { p.type = inside(o, d, declared.type, p.type) }
            return p
        }
    }
    /// The base of a member of what is in it.
    private func open(_ base: Int32, _ type: SwlType, _ d: SwlDecl, _ key: Int32) -> Int32 {
        var place = base
        // A place stays one for storage, whatever its accessors are, if what declares it has values.
        let isValue = d.kind == .function ? !d.modifiers.contains(.mutating) : d.kind == .initializer
        let isObject = d.nominalParent.map { p in p.kind == .class || p.kind == .protocol && sema.signature(of: p)?.isClass(types.param(0, 0)) == true } ?? false
        if !isLValue(self.type(base)) || isValue || isObject { place = rvalue(node: base) }
        let t = self.type(place), isMeta = types.kind(rvalue(t)) == .existentialMetatype
        opened[key, default: []].append((place, type))
        let inner = isMeta ? types.metatype(type) : type
        return make(.openedValue, [], isLValue(t) ? lvalue(inner) : inner, at: base)
    }
    /// An autoclosure with parameters: what a method is as a value.
    func thunk(_ params: [SwlDecl], _ type: SwlType, at: Int32, _ make: ([Int32]) -> Int32) -> Int32 {
        let index = Int32(body.closures.count)
        body.closures.append(SwlClosure(params: params))
        for p in params { home[p.id] = index }
        let refs = params.map { p -> Int32 in
            let r = body.add(.declRef, at: at, [], type: p.type)
            body[r].decl = p.id
            return r
        }
        let id = body.add(.autoclosure, at: at, [make(refs)], type: type)
        body[id].value = index
        body.closures[Int(index)].node = id
        return id
    }
    /// `{ (a, b) in base.method(a, b) }`
    private func curry(_ ref: Int32, _ o: SwlOverload, _ d: SwlDecl, _ function: SwlType, _ base: Int32, at: Int32) -> Int32 {
        let list = types.functionParams(function)
        let written = sema.params(of: d)
        var unnamed = 0
        let params = list.enumerated().map { i, p -> SwlDecl in
            // As swiftc calls them.
            var name = i < written.count ? d.kind == .enumElement ? written[i].label : written[i].name : .empty
            if name.isEmpty { unnamed += 1; name = types.name("__argument\(d.kind == .enumElement ? unnamed : i + 1)") }
            let decl = makeLocal(name, Int(body[at].start), isLet: !p.flags.contains(.inout))
            decl.type = p.flags.contains(.variadic) ? arrayDecl.map { types.nominal($0, [p.type]) } ?? .error : p.type
            return decl
        }
        return thunk(params, function, at: at) { refs in
            var base = base, whole = Int32(-1)
            if d.nominalParent?.kind == .protocol || ofClass(o, d), types.kind(rvalue(type(base))) == .existential || types.kind(rvalue(type(base))) == .existentialMetatype {
                whole = rvalue(node: base)
                // One opened type: the reference's substitutions have it too.
                let instance = o.opened.isNone ? .none : types.kind(type(whole)) == .existentialMetatype ? types.metatype(o.opened) : o.opened
                base = make(.openedValue, [], instance.isNone ? types.opened(type(whole), opening(whole)) : instance, at: at)
            }
            let isOpen = whole >= 0 && !o.opened.isNone, isClass = isOpen && ofClass(o, d)
            if isClass { base = d.isStatic || d.kind == .initializer ? coerce(base, types.metatype(container(o, d))) : coerce(self: base, container(o, d), d) }
            let taken = isOpen && !isClass ? insideParams(o, d, list) : list
            func close(_ call: Int32) -> Int32 { whole < 0 ? call : make(.openExistential, [whole, call], type(call), at: at) }
            // Of the function itself: `Self` is the class that declares it.
            let own = isOpen && !isClass ? inside(o, d, result(sema.interfaceType(of: d)), result(function)) : result(result(type(ref)))
            let inner = types.function(taken, own, throwing: throwsOperand(function), functionFlags(function))
            if isOpen, !isClass { body[ref].type = curried(inner, d, o.opened) }
            let method = make(.dotSyntaxCall, [ref, base], unlabelled(function: inner), at: at)
            for (r, p) in zip(refs, list) where p.flags.contains(.inout) { body[r].type = lvalue(p.type) }
            let args = zip(refs, taken).map { r, p -> Int32 in
                p.flags.contains(.inout) ? make(.inoutRef, [r], inout_(p.type), at: at) : p.flags.contains(.variadic) ? make(.varargs, [r], type(r), at: at) : coerce(r, p.type)
            }
            var made = make(.call, [method] + args, own, at: at)
            if functionFlags(function).contains(.throwing) { body[made].thrown = throwsType(function) }
            if isClass { made = covariant(made, declared(o, d, result(function), as: o.opened)) }
            let call = isOpen && types.hasOpened(type(made)) ? coerce(made, result(function)) : covariant(made, result(function))
            if !functionFlags(function).contains(.throwing) { return close(call) }
            return make(.tryExpr, [close(call)], result(function), at: at)
        }
    }

    /// `let` properties can be given a value in the type's own initialisers.
    private func isOwnInitializer(_ d: SwlDecl, _ base: Int32) -> Bool {
        var at = base
        while body[at].kind == .load || body[at].kind == .paren || body[at].kind == .inoutRef { at = body[at].first }
        guard body[at].kind == .declRef, body[at].decl == selfDecl?.id, !nested.contains(at) else { return false }
        var up = Optional(context)
        while let f = up, !f.kind.isFunction { up = f.parent }
        return up?.kind == .initializer && up?.nominalParent === d.nominalParent && !delegates
    }
    /// Also where it is `Self` and used as the class.
    private func isSelf(_ base: Int32) -> Bool {
        var at = base
        while [.load, .paren, .dotSelf, .inoutRef, .derivedToBase].contains(body[at].kind) { at = body[at].first }
        return body[at].kind == .declRef && body[at].decl == selfDecl?.id || body[at].kind == .superRef
    }
    private func isNested(_ base: Int32) -> Bool {
        var at = base
        while [.load, .paren, .dotSelf, .inoutRef, .derivedToBase].contains(body[at].kind) { at = body[at].first }
        return nested.contains(at)
    }
    private func functionHere() -> SwlDecl? {
        var up = Optional(context)
        while let f = up, !f.kind.isFunction { up = f.parent }
        return up
    }
    /// Whether storage is used without its accessors here.
    private func access(_ d: SwlDecl, _ base: Int32, _ isSuper: Bool) -> SwlNodeFlags {
        var out: SwlNodeFlags = isSuper ? .viaSuper : []
        guard isSelf(base), !isNested(base), d.isInTypeContext, !d.isStatic, sema.isStored(d) else { return out }
        guard let f = functionHere() else { return out }
        if f.kind == .accessor, f.storage === d { out.insert(.direct) }
        else if f.kind == .initializer || f.kind == .deinitializer, f.nominalParent === d.nominalParent { out.insert(.direct) }
        return out
    }
    /// The `self` argument of a member.
    private func coerce(self id: Int32, _ me: SwlType, _ d: SwlDecl) -> Int32 {
        let from = type(id)
        guard isLValue(from), rvalue(from) == me else { return coerce(rvalue(node: id), me) }
        if d.kind == .function { return d.modifiers.contains(.mutating) ? coerce(id, inout_(me)) : coerce(id, me) }
        if d.kind == .initializer { return coerce(id, me) }
        let canSet = isSettable(d, from, id) || d.modifiers.contains(.let) && isOwnInitializer(d, id)
        if !hasMutatingGetter(d), !canSet || !(hasMutatingSetter(d) || d.modifiers.contains(.let) || d.nominalParent?.kind != .class && sema.isStored(d)) { return coerce(id, me) }
        return d.kind == .subscript ? coerce(id, inout_(me)) : id
    }

    // MARK: Calls

    /// Arguments in the order of the parameters, each converted, with what isn't written.
    func arguments(_ call: Int32, _ args: [Int32], _ function: SwlType, _ chosen: SwlOverload?) -> [Int32] {
        let params = types.functionParams(function)
        guard let match = matches.last(where: { $0.loc.node == call }), match.arguments.count == params.count else {
            return args.count == params.count ? zip(args, params).map { coerce($0, $1.flags.contains(.inout) ? inout_($1.type) : $1.type) } : args
        }
        var out: [Int32] = []
        let place = body[call].kind == .keyPathSubscript ? Int(body[call].start) : (body[call].kind == .call || body[call].kind == .subscriptRef) && body[call].value >= 0 ? Int(body[call].value) : Int(body[args.first ?? call].start)
        let end = SwlRange(place, place)
        for (i, p) in params.enumerated() {
            var new: Int32
            if p.flags.contains(.variadic) {
                let list = match.arguments[i].map { coerce(args[Int($0)], p.type) }
                let range = list.isEmpty ? SwlRange(Int(body[call].start), Int(body[call].end)) : SwlRange(Int(body[list[0]].start), Int(body[list.last!].end))
                new = body.add(.varargs, range, list, .implicit)
                body[new].type = arrayDecl.map { types.nominal($0, [p.type]) } ?? .error
            } else if match.arguments[i].isEmpty {
                new = body.add(.defaultArgument, end, [], .implicit)
                body[new].type = p.type
                body[new].decl = chosen?.choice.decl ?? -1
                body[new].value = Int32(i)
                if let chosen, var d = overloadDecl(chosen.choice) {
                    // An inherited initializer has the values of the one that is written.
                    while d.kind == .initializer, d.modifiers.contains(.implicit), let base = d.overridden { d = base }
                    body[new].decl = d.id
                    body[new].subs = substitutions(chosen, d)
                }
            } else {
                var given = args[Int(match.arguments[i][0])]
                if let o = openings.first(where: { $0.loc.node == call && $0.loc.part == .argument && $0.loc.index == match.arguments[i][0] }) {
                    let place = p.flags.contains(.inout) ? body[given].kind == .inoutRef ? body[given].first : given : rvalue(node: given)
                    opened[call, default: []].append((place, o.existential))
                    given = make(.openedValue, [], isLValue(type(place)) ? lvalue(o.existential) : o.existential, at: given)
                }
                let wanted = p.flags.contains(.inout) ? inout_(p.type) : p.type
                if type(given) == wanted { new = given }
                else if p.flags.contains(.autoclosure) {
                    let value = coerce(given, result(p.type))
                    var inner = value
                    while body[inner].kind == .injectIntoOptional { inner = body[inner].first }
                    if [.inoutToPointer, .arrayToPointer, .stringToPointer].contains(body[inner].kind) {
                        fail(value, "cannot perform pointer conversion of value of type '\(sema.shown(rvalues(type(given))))' to autoclosure result type '\(sema.shown(result(p.type)))'")
                    }
                    // In a default argument, also in its closures, it is made as an escaping one.
                    let flags = functionFlags(p.type), isKept = body.parameter < 0 || flags.contains(.escaping)
                    let made = isKept ? p.type : types.function(types.functionParams(p.type), result(p.type), throwing: throwsOperand(p.type), flags.union(.escaping))
                    new = make(.autoclosure, [value], made, at: value)
                    if !isKept { new = make(.functionConversion, [new], p.type, at: value) }
                    if functionFlags(p.type).contains(.escaping) { hasEscapingAutoclosure = true }
                } else { new = p.flags.contains(.noImplicitCopy) ? coerceVisibly(given, wanted) : coerce(given, wanted) }
            }
            body[new].label = p.label
            out.append(new)
        }
        return out
    }

    /// Whether what is called is a type as it's written, and not a value that is a type:
    /// `S()`, `(S.self)()`, `T.self()` and `.Nested()`, but `x.init()`.
    private func namesType(_ id: Int32) -> Bool {
        var at = id
        while [.paren, .dotSelf, .load].contains(body[at].kind) { at = body[at].first }
        if chainBases[at] != nil { return true }
        if body[at].kind == .dotSyntaxBaseIgnored { at = body.child(at, 1) }
        return body[at].kind == .typeRef
    }
    private func call(_ id: Int32, _ function: Int32, _ args: [Int32]) -> Int32 {
        if let outer = splits.removeValue(forKey: id), let match = matches.last(where: { $0.loc.node == outer }) {
            // `S() { }` is `S().callAsFunction { }`.
            let count = args.count - match.arguments.reduce(0) { $0 + $1.count }
            if let end = body.argumentEnds[id] { body[id].end = end }
            body[id].flags.remove(.trailing)
            let made = call(id, function, Array(args[..<count]))
            return call(outer, made, Array(args[count...]))
        }
        var function = function
        var node = callee(id)
        if types.kind(rvalue(type(function))) == .metatype {
            let made = types.typeOperand(rvalue(type(function)), 0)
            if types.kind(made) == .tuple {
                body[id].kind = .tuple
                body[id].type = types.tuple(args.map { (type($0), body[$0].label) })
                body.setChildren(id, args)
                return coerce(rvalue(node: id), made)
            }
            guard let o = overload(at: id) else { return fail(internal: id, "no initialiser was chosen") }
            if !namesType(function) { fail(SwlRange(Int(body[function].end), Int(body[function].end)), "initializing from a metatype value must reference 'init' explicitly") }
            let ref = body.add(.constructorRefCall, SwlRange(Int(body[function].start), Int(body[function].end)), [], .implicit)
            function = member(ref, o, function, isApplied: true)
            node = id
            body[id].flags.insert(.shortInit)
        } else if types.kind(rvalue(type(function))) != .function, let o = overload(at: id) {
            // `callAsFunction`
            let place = body[id].value >= 0 ? body[id].value : body[function].end
            let ref = body.add(.dotSyntaxCall, SwlRange(Int(body[function].start), Int(place)), [], .implicit)
            function = member(ref, o, function, isApplied: true)
            node = id
        }
        function = rvalue(node: function)
        if body[function].kind == .closure || body[function].kind == .paren && strippedKind(function) == .closure, functionFlags(type(function)).contains(.escaping) {
            let t = type(function)
            _ = retype(closure: function, types.function(types.functionParams(t), result(t), throwing: throwsOperand(t), functionFlags(t).subtracting(.escaping)))
        }
        // What is called gives its own class: the conversion is done with that.
        var outside = SwlType.none
        if body[function].kind == .covariantFunctionConversion { outside = result(type(function)); function = body[function].first }
        let t = type(function)
        guard types.kind(t) == .function else { return fail(internal: id, "'\(sema.shown(t))' is not a function") }
        let list = arguments(id, args, t, overload(at: node))
        body.setChildren(id, [function] + list)
        body[id].type = result(t)
        if functionFlags(t).contains(.throwing) { body[id].thrown = throwsType(t) }
        let out = close(close(outside.isNone ? id : covariant(id, outside), id), body[function].kind == .paren || body[function].kind == .unsafeExpr ? strippedNode(function) : function)
        // As it was written: `P.init(x:).self(1)` has a closure there by now.
        if let written = callees.removeValue(forKey: id), node != id { node = written }
        if let o = overload(at: node), o.choice.kind == .decl, sema.decls[Int(o.choice.decl)].kind != .variable { return forced(out, node) }
        return out
    }
    private func strippedNode(_ id: Int32) -> Int32 {
        var at = id
        while body[at].kind == .paren || body[at].kind == .unsafeExpr { at = body[at].first }
        return at
    }

    /// `_openExistential(x, do: f)` and `withoutActuallyEscaping(x, do: f)`: `f` is called with
    /// what stands for `x`.
    private func special(_ which: Special, _ id: Int32, _ args: [Int32]) -> Int32 {
        guard args.count == 2 else { return fail(internal: id, "two arguments are needed") }
        let whole = which == .openExistential ? rvalue(node: args[0]) : rvalue(node: args[0])
        var f = rvalue(node: args[1])
        let t = type(f)
        guard types.kind(t) == .function, var param = types.functionParams(t).first else { return fail(internal: id, "'\(sema.shown(t))' is not a function") }
        // It is called at once, so it doesn't escape.
        // What it takes may: a `(() -> Void) -> Void` is converted.
        if which == .withoutEscaping { param.type = sema.settingEscaping(param.type, true) }
        f = coerce(f, types.function([param], result(t), throwing: throwsOperand(t), functionFlags(t).subtracting(.escaping)))
        body[whole].label = .empty
        body[f].label = .empty
        let value = make(.openedValue, [], param.type, at: id)
        let call = body.add(.call, SwlRange(Int(body[f].start), Int(body[id].end)), [f, value], .implicit)
        body[call].type = result(t)
        if functionFlags(t).contains(.throwing) { body[call].thrown = throwsType(t) }
        if types.hasOpened(result(t)) { return fail(internal: id, "the result has the type of what is in the existential") }
        if which == .openExistential { return make(.openExistential, [whole, call], result(t), at: call) }
        return make(.makeTemporarilyEscapable, [whole, call], result(t), at: id)
    }

    private func subscripted(_ id: Int32, _ children: [Int32]) -> Int32 {
        guard let o = overload(at: id) else { return fail(internal: id, "no subscript was chosen") }
        if o.choice.kind == .keyPath { return applied(keyPathSubscript: id, o, children) }
        let d = sema.decls[Int(o.choice.decl)]
        var base = children[0]
        let isSuper = body[base].kind == .superRef
        let me = container(o, d)
        let function = o.type
        let list = arguments(id, Array(children[1...]), o.opened.isNone ? function : types.function(insideParams(o, d, types.functionParams(function)), result(function), throwing: throwsOperand(function), functionFlags(function)), o)
        if !o.opened.isNone { base = open(base, o.opened, d, id) }
        base = d.isStatic ? rvalue(node: base) : coerce(self: base, me, d)
        body[id].decl = d.id
        body[id].subs = substitutions(o, d)
        body[id].type = o.opened.isNone || ofClass(o, d) ? declared(o, d, result(function)) : inside(o, d, result(sema.interfaceType(of: d)), result(function))
        body[id].flags.formUnion(isSuper ? .viaSuper : [])
        body.setChildren(id, [base] + list)
        if ofClass(o, d) { return forced(close(covariant(id, declared(o, d, result(function), as: o.opened)), id), id) }
        return forced(close(o.opened.isNone ? covariant(id, result(function)) : id, id), id)
    }

    // MARK: All kinds

    /// Rewrites an expression, the parts of each node first; as `generate` a loop.
    func apply(_ root: Int32) -> Int32 {
        var open = [visit(root)]
        while true {
            let last = open.count - 1
            if open[last].at < open[last].parts.count {
                open.append(visit(open[last].parts[open[last].at]))
                open[last].at += 1
                continue
            }
            let done = open.removeLast()
            var list = done.made
            // In the order of the visit; `applied` takes them in that of the node.
            if body[done.node].kind == .binary { list.swapAt(0, 1) } else if body[done.node].kind == .postfixUnary { list.reverse() }
            let new = applied(done.node, done.kids, list)
            if open.isEmpty { return new }
            open[last - 1].made.append(new)
        }
    }
    private func visit(_ id: Int32) -> SwlVisit {
        let kids = body.children(id)
        for c in kids { saved[c] = body[c].next }
        if saved[id] == nil { saved[id] = body[id].next }
        if body[id].kind == .call { callees[id] = callee(id) }
        var out: SwlVisit
        switch body[id].kind {
        // Statements: their expressions are targets of their own.
        case .closure, .tap, .ifExpr, .switchExpr: out = SwlVisit(id, [])
        // In the order of the source.
        case .binary: out = SwlVisit(id, [kids[1], kids[0], kids[2]])
        case .postfixUnary: out = SwlVisit(id, [kids[1], kids[0]])
        default: out = SwlVisit(id, kids)
        }
        out.kids = kids
        return out
    }
    /// `self.init(...)` that can fail in an initialiser that can't.
    private func checkDelegation(_ value: Int32) {
        var at = value
        while true {
            if body[at].kind == .optionalTry { return fail(at, "a non-failable initializer cannot use 'try?' to delegate to another initializer") }
            guard [.injectIntoOptional, .paren, .tryExpr, .forceTry, .unsafeExpr].contains(body[at].kind) else { break }
            at = body[at].first
        }
        var ref = at
        while [.call, .dotSyntaxCall, .paren, .functionConversion, .covariantReturnConversion, .covariantFunctionConversion].contains(body[ref].kind) { ref = body[ref].first }
        guard body[ref].kind == .otherConstructorRef, body[ref].decl >= 0 else { return }
        let d = sema.decls[Int(body[ref].decl)]
        if object(type(at)) != nil, d.modifiers.contains(.failable), !d.modifiers.contains(.failableIUO) {
            fail(at, "a non-failable initializer cannot delegate to failable initializer '\(sema.fullName(d))' written with 'init?'")
        }
    }
    func isSuperRef(_ id: Int32) -> Bool {
        var at = id
        while [.paren, .load, .derivedToBase].contains(body[at].kind) { at = body[at].first }
        return body[at].kind == .superRef
    }
    /// What stands for a node, given what stands for its parts.
    private func applied(_ id: Int32, _ kids: [Int32], _ parts: [Int32]) -> Int32 {
        let node = body[id]
        switch node.kind {
        case .closure, .tap, .ifExpr, .switchExpr: return id
        case .integerLiteral, .floatLiteral, .booleanLiteral, .nilLiteral, .stringLiteral, .magicLiteral:
            if let name = literalProtocol(id), let proto = proto(name), isUnavailable(node.type, proto) {
                fail(id, "conformance of '\(sema.shown(node.type))' to '\(name)' is unavailable")
            }
        case .declRef, .unresolvedName:
            guard let o = overload(at: id) else { return fail(internal: id, "nothing was chosen for a name") }
            return reference(id, o)
        case .unresolvedDot:
            let label = node.label
            defer { body[id].label = label }
            guard let o = overload(at: id) else { return fail(internal: id, "nothing was chosen for a member") }
            var base = parts[0]
            if o.loc.part == .constructor, types.kind(rvalue(type(base))) != .metatype {
                // `self.init`
                let d = sema.decls[Int(o.choice.decl)]
                let me = container(o, d)
                let isClass = d.nominalParent?.kind == .class || isClass(me)
                var function = Optional(context)
                while let at = function, !at.kind.isFunction || at.kind == .function && !at.isInTypeContext { function = at.parent }
                if function?.kind != .initializer { fail(id, "'\(isSuperRef(base) ? "super" : "self").init' cannot be called outside of an initializer") }
                if isSuperRef(base), d.modifiers.contains(.convenience) || d.nominalParent?.kind == .protocol {
                    fail(id, "must call a designated initializer of the superclass '\(sema.shown(me))'")
                }
                let own = with(result: declared(o, d, result(o.type)), o.type)
                let ref = body.add(.otherConstructorRef, SwlRange(Int(node.end), Int(node.end)))
                body[ref].decl = d.id
                body[ref].subs = substitutions(o, d)
                body[ref].type = types.function([SwlParam(type: me, flags: isClass ? [] : .inout)], unlabelled(function: own), .escaping)
                base = isClass ? coerce(rvalue(node: base), me) : coerce(base, inout_(me))
                body[id].kind = .dotSyntaxCall
                body[id].type = own
                body[id].decl = -1
                body[id].value = -1
                body.setChildren(id, [ref, base])
                return covariant(id, o.type)
            }
            return member(id, o, base, isApplied: node.flags.contains(.applied))
        case .unresolvedMember:
            guard let o = overload(at: id) else { return fail(internal: id, "nothing was chosen for a member") }
            let d = sema.decls[Int(o.choice.decl)]
            let base = body.add(.typeRef, SwlRange(Int(node.start), Int(node.start)), [], .implicit)
            body[base].type = types.metatype(o.choice.kind == .decl && d.isInTypeContext ? d.nominalParent?.kind == .class ? o.base : container(o, d) : .error)
            return member(id, o, base, isApplied: node.flags.contains(.applied))
        case .unresolvedChain: return coerce(parts[0], node.type)
        case .unresolvedSpecialize: return parts[0]
        case .call where overload(at: callee(id)).map({ $0.choice.kind == .decl && special(sema.decls[Int($0.choice.decl)]) != .none }) == true:
            return special(special(sema.decls[Int(overload(at: callee(id))!.choice.decl)]), id, Array(parts[1...]))
        case .call, .binary, .prefixUnary, .postfixUnary:
            return call(id, parts[0], Array(parts[1...]))
        case .subscriptRef: return subscripted(id, parts)
        case .keyPath: return applied(keyPath: id)
        case .rebindSelf:
            var value = parts[0]
            var f = Optional(context)
            while let at = f, !at.kind.isFunction { f = at.parent }
            var at = value, tries = false
            while [.call, .dotSyntaxCall, .functionConversion, .covariantReturnConversion, .covariantFunctionConversion, .injectIntoOptional, .paren, .tryExpr, .forceTry, .optionalTry, .unsafeExpr].contains(body[at].kind) {
                tries = tries || body[at].kind == .optionalTry
                at = body[at].first
            }
            // In an extension of Optional every initializer gives one.
            let called = body[at].kind == .otherConstructorRef && body[at].decl >= 0 ? sema.decls[Int(body[at].decl)] : nil
            let isOptional = called?.nominalParent === decl(optional(.void))
            if isOptional, tries { fail(value, "'try?' is not supported for an initializer of an Optional"); return id }
            if object(type(value)) != nil, f?.modifiers.contains(.failable) == false, f?.modifiers.contains(.failableIUO) == false,
               !isOptional || !(called!.modifiers.isDisjoint(with: [.failable, .failableIUO])) {
                checkDelegation(value)
                value = make(.forceValue, [value], object(type(value)) ?? .error, at: value)
            }
            body.setChildren(id, [value])
            return id
        default: break
        }
        var list = parts
        for (new, old) in zip(list, kids) where new != old { body[new].label = body[old].label }
        func set(_ new: [Int32]) { body.setChildren(id, new) }
        switch node.kind {
        case .array:
            let element = types.kind(node.type) == .nominal && isNominal(node.type, arrayDecl) ? types.typeOperand(node.type, 0) : isInlineArray(node.type) ? types.typeOperand(node.type, 1) : literalElement(node.type, "ExpressibleByArrayLiteral", "ArrayLiteralElement")
            set(list.map { coerce($0, element) })
        case .dictionary:
            let key = literalElement(node.type, "ExpressibleByDictionaryLiteral", "Key"), value = literalElement(node.type, "ExpressibleByDictionaryLiteral", "Value")
            // `[:]` with nothing around it that says more: keys are `AnyHashable`.
            if defaulted.contains(id) || !list.isEmpty, let hashable = proto("Hashable"), isUnavailable(key, hashable) {
                fail(id, "conformance of '\(sema.shown(key))' to 'Hashable' is unavailable")
            }
            set(list.enumerated().map { i, c in coerce(c, i % 2 == 0 ? key : value) })
        case .ternary:
            list = [rvalue(node: list[0]), coerceVisibly(list[1], node.type), coerceVisibly(list[2], node.type)]
            if body[list[1]].kind == .injectIntoOptional, body[list[2]].kind == .injectIntoOptional, let inner = object(node.type) {
                set([list[0], body[list[1]].first, body[list[2]].first])
                body[id].type = inner
                return inject(id, node.type)
            }
            set(list)
        case .assign:
            set([list[0], coerceVisibly(list[1], rvalues(type(list[0])))])
        case .optionalEvaluation:
            var inner = list[0]
            while [.paren, .dotSelf, .tryExpr].contains(body[inner].kind) { inner = body[inner].first }
            if body[inner].kind == .bindOptional {
                if rvalue(type(body[inner].first)) == node.type { fail(id, "optional chain has no effect, expression already produces '\(sema.shown(node.type))'") }
                else { fail(id, "'?' must be followed by a call, member lookup, or subscript") }
            }
            set([coerce(list[0], node.type)])
        case .coerce:
            let value = rvalue(node: list[0])
            set([isBridged(type(value), node.type) ? make(.bridgeToObjC, [value], node.type, at: value) : coerce(value, node.type)])
        case .isCast, .forcedCast, .conditionalCast:
            list = [rvalue(node: list[0])]
            set(list)
            return cast(id, list[0])
        case .forceTry, .tryExpr:
            set(list)
            body[id].type = type(list[0])
        case .optionalTry:
            // Of a value that is an optional already there is only one.
            set([coerce(list[0], node.type)])
        case .bindOptional, .forceValue, .paren, .unsafeExpr, .dotSelf:
            set(list)
            let t = type(list[0])
            if [.paren, .unsafeExpr, .dotSelf].contains(node.kind) { body[id].type = t }
            else if let inner = object(rvalue(t)) { body[id].type = isLValue(t) ? lvalue(inner) : inner }
        case .tuple:
            set(list)
            body[id].type = types.tuple(list.map { (type($0), body[$0].label) })
            if let copyable = sema.known(sema.names.Copyable) {
                for c in list where types.kind(rvalue(type(c))) == .nominal || types.isTypeParameter(rvalue(type(c))) {
                    let element = rvalue(type(c))
                    if !sema.satisfies(element, copyable, signature) { fail(c, "tuple with noncopyable element type '\(sema.shown(element))' is not supported") }
                }
            }
        case .inoutRef: set(list)
        case .dynamicType where types.typeOperand(type(id), 0) != rvalues(type(list[0])):
            set([coerce(list[0], types.typeOperand(type(id), 0))])
        case .consume, .copy, .borrow, .dynamicType:
            set(list.map { node.kind == .borrow ? $0 : rvalue(node: $0) })
            if node.kind == .consume, let message = whyNotConsumable(body[id].first) { fail(id, message) }
            if node.kind == .copy {
                if !isCopyable(type(id)) { fail(id, "'copy' cannot be applied to noncopyable types") }
                var at = body[id].first
                while body[at].kind == .load { at = body[at].first }
                if body[at].kind != .declRef { fail(id, "'copy' can only be applied to a local binding ('let', 'var', or parameter)") }
            }
            if node.kind == .dynamicType, types.kind(rvalues(type(body[id].first))) == .existentialMetatype { fail(id, "'type(of:)' of a metatype of what is in an existential is not supported") }
        case .ifExpr, .switchExpr: break
        default: set(list)
        }
        return id
    }
    private func literalElement(_ type: SwlType, _ name: String, _ assoc: String) -> SwlType {
        guard let p = proto(name), let a = sema.associatedType(types.name(assoc), in: p) else { return .error }
        return reduce(sema.memberType(a, of: type))
    }

    // MARK: Casts

    /// Embedded Swift can't find out at run time what a type conforms to (upstream says
    /// nothing about patterns, nor about protocols further inside of a type).
    private func checkCast(_ to: SwlType, _ id: Int32, _ isForced: Bool) {
        // Nothing checks what can't be called.
        if sema.isUnavailableThere(context) { return }
        var type = withoutOptionals(to)
        while types.kind(type) == .metatype || types.kind(type) == .existentialMetatype {
            // `(any P).Type` is one type.
            if types.kind(type) == .metatype, types.kind(types.typeOperand(type, 0)) == .existential { return }
            type = types.typeOperand(type, 0)
        }
        guard types.kind(type) == .existential else { return }
        let protocols = types.existentialProtocols(type).map { sema.decls[Int($0)] }
        if let p = protocols.first(where: { !sema.isSendable($0) && !sema.isInvertible($0) }) {
            fail(id, "cannot perform a dynamic cast to a type involving protocol '\(types.text(p.name))' in Embedded Swift")
        }
        if !isForced, let p = protocols.first(where: { sema.isSendable($0) }) {
            fail(id, "marker protocol '\(types.text(p.name))' cannot be used in a conditional cast")
        }
    }
    /// How a checked cast is done.
    func castKind(_ from: SwlType, _ to: SwlType) -> SwlCastKind {
        let a = withoutOptionals(from), b = withoutOptionals(to)
        // A string or an array becomes a pointer only as an argument.
        let isPassed = behavior(b) == .pointer && [.string, .array].contains(behavior(a))
        if from == to || !isPassed && canConvert(from, to) { return .coercion }
        if behavior(a) == .array, behavior(b) == .array { return .array }
        if behavior(a) == .dictionary, behavior(b) == .dictionary { return .dictionary }
        if behavior(a) == .set, behavior(b) == .set { return .set }
        return .value
    }
    /// `Optional` of a type without copies, as such a type itself.
    func castsWhole(_ from: SwlType, _ to: SwlType) -> Bool {
        guard let inner = object(from), object(inner) == nil, object(to) == nil, let copyable = sema.known(sema.names.Copyable) else { return false }
        return !conforms(inner, copyable)
    }
    /// Anything can be boxed as an `AnyObject`, also an optional, so such a cast is of the
    /// whole value. (Upstream's bridging conversions, without Objective-C.)
    func isBoxed(_ from: SwlType, _ to: SwlType) -> Bool {
        guard let copyable = sema.known(sema.names.Copyable) else { return false }
        var left = [(from, to)]
        while let (whole, wanted) = left.popLast() {
            if !conforms(whole, copyable) { return false }
            var a = whole, b = wanted, given = 0, asked = 0
            while let next = object(a) { a = next; given += 1 }
            while let next = object(b) { b = next; asked += 1 }
            if types.kind(b) == .existential, b == types.existential([], .anyObject) { continue }
            if given > asked { return false }
            switch (behavior(a), behavior(b)) {
            case (.array, .array), (.set, .set): left.append((argument(a, 0), argument(b, 0)))
            case (.dictionary, .dictionary):
                for i in 0..<2 where argument(a, i) != argument(b, i) && !canConvert(argument(a, i), argument(b, i)) { left.append((argument(a, i), argument(b, i))) }
            default: return false
            }
        }
        return true
    }
    private func cast(_ id: Int32, _ value: Int32) -> Int32 {
        let kind = body[id].kind
        let from = type(value)
        if !isCopyable(from) || !isCopyable(kind == .isCast ? simplify(body[id].thrown) : body[id].type) { fail(id, "noncopyable types cannot be conditionally cast"); return id }
        let to = kind == .conditionalCast ? object(body[id].type) ?? .error : kind == .isCast ? simplify(body[id].thrown) : body[id].type
        checkCast(to, id, kind == .forcedCast)
        let how = castKind(from, to)
        body[id].value = how.rawValue
        // Taking an optional apart would consume what can't be copied.
        let isWhole = how == .value && castsWhole(from, to)
        let isBoxed = how != .coercion && self.isBoxed(from, to)
        if isBoxed { body[id].value = SwlCastKind.value.rawValue }
        if kind == .isCast {
            func count(_ t: SwlType) -> Int { var n = 0, at = t; while let next = object(at) { at = next; n += 1 }; return n }
            if isWhole || count(from) == count(to) && (isBoxed || [.coercion, .value].contains(how)) { return id }
            let asked = make(.conditionalCast, [value], optional(to), at: value)
            let found = cast(asked, value)
            body[id].kind = .enumIsCase
            body[id].value = 0
            body[id].start = body[value].start
            body[id].end = body[value].end
            body.setChildren(id, [found])
            return id
        }
        if how == .coercion || isBoxed || isWhole && kind == .conditionalCast { return id }
        // Optionals around the value are taken off first.
        var levels: [SwlType] = [], inner = from
        while let next = object(inner) { levels.append(inner); inner = next }
        var wanted = 0, bare = to
        while let next = object(bare) { bare = next; wanted += 1 }
        // A type parameter can stand for an optional, unless it is a class: then the value
        // stays as it is, and whoever knows the type takes it apart.
        if types.isTypeParameter(bare), signature?.isClass(bare) != true, levels.count > wanted { levels = Array(levels.prefix(wanted)) }
        if levels.isEmpty || levels.count < wanted { return id }
        var at = value
        let needed = levels.count - wanted
        for i in levels.indices {
            let t = object(levels[i])!
            at = make(kind == .forcedCast && i < needed ? .forceValue : .bindOptional, [at], t, at: at)
        }
        body.setChildren(id, [at])
        if wanted == 0 {
            if kind == .forcedCast { return id }
            return make(.optionalEvaluation, [id], body[id].type, at: id)
        }
        var out = id
        if kind == .conditionalCast {
            let whole = body[id].type
            body[id].type = optional(bare)
            out = make(.bindOptional, [id], bare, at: id)
            var t = optional(bare)
            while true {
                out = make(.optionalEvaluation, [inject(out, t)], t, at: id)
                if t == whole { return out }
                t = optional(t)
            }
        }
        body[id].type = bare
        var t = optional(bare)
        while true {
            out = make(.optionalEvaluation, [inject(out, t)], t, at: id)
            if t == to { return out }
            t = optional(t)
        }
    }

    // MARK: Literals

    /// What makes a literal's value: `builtin` from the literal itself, then
    /// `initializer`, if there is one, from what that made, whose type is `type`.
    public struct LiteralInitializers {
        public var builtin: SwlDecl?
        public var builtinType = SwlType.none
        public var initializer: SwlDecl?
        /// Whose conformance they are from: a superclass, for `T: C`.
        public var type = SwlType.none
    }
    func literalInitializers(_ id: Int32) -> LiteralInitializers {
        let node = body[id]
        func names(_ kind: Int) -> (proto: String, assoc: String, label: String, builtin: String, builtinLabels: [String]) {
            switch kind {
            case 0: return ("ExpressibleByIntegerLiteral", "IntegerLiteralType", "integerLiteral", "_ExpressibleByBuiltinIntegerLiteral", ["_builtinIntegerLiteral"])
            case 1: return ("ExpressibleByFloatLiteral", "FloatLiteralType", "floatLiteral", "_ExpressibleByBuiltinFloatLiteral", ["_builtinFloatLiteral"])
            case 2: return ("ExpressibleByBooleanLiteral", "BooleanLiteralType", "booleanLiteral", "_ExpressibleByBuiltinBooleanLiteral", ["_builtinBooleanLiteral"])
            case 3: return ("ExpressibleByStringLiteral", "StringLiteralType", "stringLiteral", "_ExpressibleByBuiltinStringLiteral", ["_builtinStringLiteral", "utf8CodeUnitCount", "isASCII"])
            case 4: return ("ExpressibleByExtendedGraphemeClusterLiteral", "ExtendedGraphemeClusterLiteralType", "extendedGraphemeClusterLiteral", "_ExpressibleByBuiltinExtendedGraphemeClusterLiteral", ["_builtinExtendedGraphemeClusterLiteral", "utf8CodeUnitCount", "isASCII"])
            default: return ("ExpressibleByUnicodeScalarLiteral", "UnicodeScalarLiteralType", "unicodeScalarLiteral", "_ExpressibleByBuiltinUnicodeScalarLiteral", ["_builtinUnicodeScalarLiteral"])
            }
        }
        // What a superclass conforms to is known, whoever is behind `T: C` or `some C`.
        func conforming(_ type: SwlType, _ proto: SwlDecl) -> SwlType {
            guard [.param, .member, .opaque, .opened].contains(types.kind(type)) else { return type }
            let up = superclass(type)
            return up.isNone || sema.conformance(of: up, to: proto) == nil ? type : up
        }
        func made(_ name: String, _ label: String) -> LiteralInitializers {
            guard let proto = proto(name) else { return LiteralInitializers() }
            let type = conforming(node.type, proto)
            return LiteralInitializers(initializer: witness(type, proto, [label]), type: type)
        }
        func witness(_ type: SwlType, _ proto: SwlDecl, _ labels: [String]) -> SwlDecl? {
            guard let ref = sema.conformance(of: type, to: proto) else { return types.isTypeParameter(type) ? requirement(proto, labels) : nil }
            guard let r = requirement(proto, labels) else { return nil }
            // What an opaque type or its associated types use is only known as the requirement.
            return sema.witness(for: r, in: ref) ?? (ref.normal == nil ? r : nil)
        }
        func requirement(_ proto: SwlDecl, _ labels: [String]) -> SwlDecl? {
            proto.members.first { $0.kind == .initializer && $0.labels.map { types.text($0) } == labels }
        }
        let which: Int
        switch node.kind {
        case .integerLiteral: which = 0
        case .floatLiteral: which = 1
        case .booleanLiteral: which = 2
        case .magicLiteral where node.decl == 1: which = 0
        case .stringLiteral, .magicLiteral:
            if let p = proto("ExpressibleByStringLiteral"), conforms(node.type, p) { which = 3 }
            else if let p = proto("ExpressibleByExtendedGraphemeClusterLiteral"), conforms(node.type, p) { which = 4 } else { which = 5 }
        case .nilLiteral:
            if object(node.type) != nil { return LiteralInitializers() }
            return made("ExpressibleByNilLiteral", "nilLiteral")
        case .array: return made("ExpressibleByArrayLiteral", "arrayLiteral")
        case .dictionary: return made("ExpressibleByDictionaryLiteral", "dictionaryLiteral")
        case .interpolatedString: return made("ExpressibleByStringInterpolation", "stringInterpolation")
        default: return LiteralInitializers()
        }
        let n = names(which)
        guard let builtin = proto(n.builtin) else { return LiteralInitializers() }
        if conforms(node.type, builtin) {
            let type = conforming(node.type, builtin)
            return LiteralInitializers(builtin: witness(type, builtin, n.builtinLabels), builtinType: type, type: type)
        }
        guard let p = proto(n.proto), let a = sema.associatedType(types.name(n.assoc), in: p) else { return LiteralInitializers() }
        let type = conforming(node.type, p), inner = reduce(sema.memberType(a, of: type)), from = conforming(inner, builtin)
        return LiteralInitializers(builtin: witness(from, builtin, n.builtinLabels), builtinType: from, initializer: witness(type, p, [n.label]), type: type)
    }
}
