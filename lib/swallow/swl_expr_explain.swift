// What is wrong with an expression that has no solution: `SwlExprChecker.diagnose` solves
// its parts from the inside out, and the first that fails by itself is explained here,
// with the types that the parts in it have. The words are swiftc's where it is cheap.

extension SwlExprChecker {
    /// A type in a message, with `_` for what isn't known of it.
    func shown(_ t: SwlType) -> String {
        let text = Array(sema.shown(t).utf8), unknown = Array("<<error type>>".utf8)
        var out: [UInt8] = [], i = 0
        while i < text.count {
            if text[i...].starts(with: unknown) { out.append(UInt8(ascii: "_")); i += unknown.count } else { out.append(text[i]); i += 1 }
        }
        return String(decoding: out, as: UTF8.self)
    }

    func explain(_ id: Int32, _ known: [Int32: SwlType]) {
        let node = body[id]
        func type(_ i: Int) -> SwlType { known[body.child(id, i)].map { rvalue($0) } ?? .none }
        func text(_ i: Int) -> String { type(i).isNone ? "_" : shown(type(i)) }
        switch node.kind {
        case .unresolvedDot:
            let base = type(0)
            let name = SwlName(id: node.value)
            let isType = !base.isNone && types.kind(base) == .metatype
            let instance = isType ? types.typeOperand(base, 0) : base
            if !instance.isNone, !instance.isError {
                let found = members(name, of: instance)
                if !isType, found.contains(where: { $0.modifiers.contains(.mutating) }) {
                    fail(id, "cannot use mutating member on immutable value" + (whyImmutable(node.first, known).map { ": " + $0 } ?? ""))
                    return
                }
                if isType, found.contains(where: { !$0.isStatic && $0.kind != .initializer && $0.kind != .enumElement }) {
                    fail(id, "instance member '\(types.text(name))' cannot be used on type '\(shown(instance))'")
                    return
                }
                if !isType, found.contains(where: { $0.isStatic || $0.kind == .enumElement }) {
                    fail(id, "static member '\(types.text(name))' cannot be used on instance of type '\(shown(instance))'")
                    return
                }
            }
            if types.text(name) == "deinit" { fail(id, "deinitializers cannot be accessed"); return }
            fail(id, isType ? "type '\(shown(instance))' has no member '\(types.text(name))'" : "value of type '\(text(0))' has no member '\(types.text(name))'")
        case .binary, .prefixUnary, .postfixUnary:
            let function = body[node.first]
            let name = function.kind == .declRef ? types.text(sema.decls[Int(function.decl)].name) : types.text(SwlName(id: function.value))
            if name.utf8.last == UInt8(ascii: "="), !["==", "!=", "<=", ">=", "===", "!==", "~="].contains(name), body.child(id, 1) >= 0, let why = whyImmutable(body.child(id, 1), known) {
                fail(id, "left side of mutating operator isn't mutable: " + why)
            } else if name == "~=", body.child(id, 2) >= 0, body[body.child(id, 2)].kind == .matchVariable {
                let value = body[body.child(id, 2)].type
                if explain(target: SwlGoal(node: body.child(id, 1), wanted: value), known[body.child(id, 1)]) { return }
                fail(body.child(id, 1), "expression pattern of type '\(text(1))' cannot match values of type '\(shown(value))'")
            } else if node.kind == .binary {
                fail(id, "operator '\(name)' cannot be applied to operands of type '\(text(1))' and '\(text(2))'")
            } else { fail(id, "operator '\(name)' cannot be applied to an operand of type '\(text(1))'") }
        case .call:
            let function = type(0)
            if !function.isNone, ![.function, .metatype, .existentialMetatype].contains(types.kind(function)), body[node.first].kind != .unresolvedName, members(types.name("callAsFunction"), of: function).isEmpty {
                fail(id, "cannot call value of non-function type '\(text(0))'")
                return
            }
            fail(id, "no way to call this with arguments of type (\(swlJoined(body.children(id).dropFirst().map { known[$0].map { shown(rvalue($0)) } ?? "_" }, ", ")))")
        case .assign:
            let place = body.child(id, 0), value = body.child(id, 1)
            if value >= 0, body[value].kind == .inoutRef { fail(value, "'&' may only be used to pass an argument to an inout parameter") }
            else if let why = whyImmutable(place, known) { fail(place, "cannot assign to \(body[place].kind == .declRef ? "value" : "property"): " + why) }
            else { fail(id, "cannot assign value of type '\(text(1))' to type '\(text(0))'") }
        case .inoutRef: fail(id, "cannot pass immutable value as inout argument" + (whyImmutable(node.first, known).map { ": " + $0 } ?? ""))
        case .forceValue, .bindOptional: fail(id, "cannot unwrap a value of non-optional type '\(text(0))'")
        case .coerce: fail(id, "cannot convert value of type '\(text(0))' to type '\(shown(node.type))' in coercion")
        case .ternary: fail(id, "result values in '? :' expression have mismatching types '\(text(1))' and '\(text(2))'")
        case .ifExpr, .switchExpr: fail(id, hasNoValue(node.first) ? "cannot convert value of type '()' to the type that is wanted: every branch throws" : "branches have mismatching types")
        case .subscriptRef: fail(id, "no subscript of '\(text(0))' takes arguments of type (\(swlJoined(body.children(id).dropFirst().map { known[$0].map { shown(rvalue($0)) } ?? "_" }, ", ")))")
        case .nilLiteral: fail(id, "'nil' requires a contextual type")
        case .keyPath: if !explain(keyPath: id, node.subs, .none) { fail(id, "this key path has no valid type") }
        default: fail(id, "this expression has no valid type")
        }
    }

    /// Why a place can't be changed: the first thing in it that can't.
    private func whyImmutable(_ place: Int32, _ known: [Int32: SwlType]) -> String? {
        var at = place
        while at >= 0 {
            let node = body[at]
            var decl: SwlDecl?
            switch node.kind {
            case .paren, .dotSelf, .forceValue, .bindOptional, .optionalEvaluation: at = node.first; continue
            case .declRef: decl = sema.decls[Int(node.decl)]
            case .unresolvedDot, .memberRef:
                guard let base = known[node.first].map({ rvalue($0) }), !base.isNone, !base.isError else { return nil }
                if types.kind(base) == .tuple { at = node.first; continue }
                let instance = types.kind(base) == .metatype ? types.typeOperand(base, 0) : base
                decl = node.kind == .memberRef ? sema.decls[Int(node.decl)] : members(SwlName(id: node.value), of: instance).first { $0.kind.isStorage }
                if decl == nil { return nil }
            case .subscriptRef:
                let path = body.child(at, 1)
                if path >= 0, types.text(body[path].label) == "keyPath", let kind = keyPathKind(rvalue(known[path] ?? .none)), kind < 3 { return "the key path is read-only" }
            default: return nil
            }
            if let decl {
                if decl.id == selfDecl?.id { return isLValue(known[at] ?? .none) || sema.isClassType(rvalue(known[at] ?? .none)) ? nil : "'self' is immutable" }
                guard decl.kind.isStorage else { return "'\(types.text(decl.name))' is a function" }
                if decl.modifiers.contains(.let) { return "'\(types.text(decl.name))' is a 'let' constant" }
                if sema.storage(of: decl).write == .immutable { return "'\(types.text(decl.name))' is a get-only property" }
            }
            if node.kind == .declRef { return nil }
            if let base = known[node.first], types.kind(rvalue(base)) == .nominal, sema.isClassType(rvalue(base)) { return nil }
            at = node.first
        }
        return nil
    }

    /// An expression that has a type, but none that goes with what is wanted.
    func explain(target t: SwlGoal, _ type: SwlType?) -> Bool {
        var at = t.node
        while body[at].kind == .paren { at = body[at].first }
        guard !t.wanted.isNone, !t.wanted.isError else {
            if body[at].kind == .nilLiteral { fail(at, "'nil' requires a contextual type"); return true }
            if body[at].kind == .keyPath { return explain(keyPath: at, body[at].subs, .none) }
            guard t.pattern >= 0, body[t.pattern].kind == .tuplePattern, let type, !type.isError else { return false }
            guard types.kind(rvalue(type)) != .tuple || types.tupleElements(rvalue(type)).count != body.children(t.pattern).count else { return false }
            fail(t.pattern, "tuple pattern has the wrong length for tuple type '\(shown(rvalue(type)))'")
            return true
        }
        switch body[at].kind {
        case .keyPath: return explain(keyPath: at, body[at].subs, withoutOptionals(t.wanted))
        case .unresolvedChain, .unresolvedMember:
            while body[at].kind != .unresolvedMember {
                at = body[at].first
                if at < 0 { return false }
            }
            let name = SwlName(id: body[at].value)
            guard types.kind(t.wanted) == .nominal, members(name, of: t.wanted).isEmpty else { return false }
            fail(at, "type '\(shown(t.wanted))' has no member '\(types.text(name))'")
            return true
        case .closure:
            let wanted = withoutOptionals(t.wanted), closure = body.closures[Int(body[at].value)]
            guard types.kind(wanted) == .function, types.functionParams(wanted).count != closure.params.count else { return false }
            let n = types.functionParams(wanted).count
            fail(at, "contextual closure type '\(shown(wanted))' expects \(n) argument\(n == 1 ? "" : "s"), but \(closure.params.count) \(closure.params.count == 1 ? "was" : "were") used in closure body")
            return true
        default:
            guard let type, types.kind(rvalue(type)) == .function, types.kind(t.wanted) == .function else { return false }
            if functionFlags(t.wanted).contains(.escaping), !functionFlags(rvalue(type)).contains(.escaping) {
                fail(at, "using non-escaping function in a context expecting an '@escaping' closure")
                return true
            }
            return false
        }
    }
}
