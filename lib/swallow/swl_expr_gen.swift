// Constraints from expressions: what each kind of node requires of the types of its
// parts. After lib/Sema's CSGen.cpp (swl_expr.swift). Order matters: of two overload
// sets that promise the same, the one that was made first is tried first.

/// A node whose parts are being visited.
struct SwlVisit {
    let node: Int32
    /// In the order of the visit, and how many of them it has come to.
    let parts: [Int32]
    var at = 0
    /// What became of each, and all of them as the node has them (`apply`).
    var made: [Int32] = [], kids: [Int32] = []
    init(_ node: Int32, _ parts: [Int32]) { self.node = node; self.parts = parts }
}

extension SwlExprChecker {
    @discardableResult
    func set(_ node: Int32, _ type: SwlType) -> SwlType {
        while typedAt.count <= Int(node) { typedAt.append(-1) }
        typedAt[Int(node)] = Int32(typed.count)
        typed.append((node, type))
        return type
    }
    func setParent(_ node: Int32, _ parent: Int32) {
        while parents.count <= Int(node) { parents.append(-1) }
        parents[Int(node)] = parent
    }
    func parent(_ node: Int32) -> Int32 { Int(node) < parents.count ? parents[Int(node)] : -1 }

    /// The type of an expression, with variables for what isn't known yet. `wanted` is what
    /// is around it: a whole expression's contextual type. The parts of a node come before
    /// it, from left to right, and what is open is in a list: chains of operators, members
    /// and calls are as long as the source likes.
    @discardableResult
    func generate(_ root: Int32, _ wanted: SwlType = .none) -> SwlType {
        if failed { return .error }
        var open = [SwlVisit(root, parts(root))]
        while let visit = open.last {
            let last = open.count - 1
            if visit.at < visit.parts.count, visit.at == 0 || goesOn(visit) {
                let next = visit.parts[visit.at]
                open[last].at += 1
                open.append(SwlVisit(next, parts(next)))
                continue
            }
            if failed { return .error }
            set(visit.node, simplify(generated(visit.node, last == 0 ? wanted : .none)))
            if failed { return .error }
            open.removeLast()
        }
        return part(root)
    }
    /// The type of a part, which there is already.
    func part(_ id: Int32) -> SwlType {
        guard id >= 0, Int(id) < typedAt.count, typedAt[Int(id)] >= 0, Int(typedAt[Int(id)]) < typed.count, typed[Int(typedAt[Int(id)])].node == id else { return .error }
        return typed[Int(typedAt[Int(id)])].type
    }
    private func part(_ id: Int32, _ i: Int) -> SwlType { part(body.child(id, i)) }

    /// The parts of a node that have a type of their own, in the order in which they get
    /// it. Variables that a node has before its parts are made here.
    private func parts(_ id: Int32) -> [Int32] {
        let children = body.children(id)
        for c in children { setParent(c, id) }
        let loc = SwlLoc(node: id)
        switch body[id].kind {
        case .interpolatedString, .closure, .ifExpr, .switchExpr, .tap: return []
        case .coerce, .forcedCast, .conditionalCast:
            let to = openUnbounds(in: body[id].type, loc)
            early[id] = to
            if to.isError { return [] }
        case .isCast:
            let to = body[id].thrown.isError ? .error : openUnbounds(in: body[id].thrown, loc)
            early[id] = to
            if to.isError { return [] }
        case .assign: markAssigned(children[0])
        default: break
        }
        return children
    }
    /// Between two parts.
    private func goesOn(_ visit: SwlVisit) -> Bool {
        if failed { return false }
        switch body[visit.node].kind {
        case .ternary where visit.at == 1:
            require(.conversion, part(visit.parts[0]), boolType, SwlLoc(node: visit.node).with(.condition))
            return !failed
        case .subscriptRef where visit.at == 1: return !part(visit.parts[0]).isError
        default: return true
        }
    }

    private func generated(_ id: Int32, _ wanted: SwlType) -> SwlType {
        let node = body[id]
        let loc = SwlLoc(node: id)
        switch node.kind {
        case .integerLiteral: return literal("ExpressibleByIntegerLiteral", loc)
        case .floatLiteral: return literal("ExpressibleByFloatLiteral", loc)
        case .booleanLiteral: return literal("ExpressibleByBooleanLiteral", loc)
        case .nilLiteral: return literal("ExpressibleByNilLiteral", loc)
        case .stringLiteral: return literal(stringProtocol(id), loc)
        case .magicLiteral: return literal(node.decl == 1 ? "ExpressibleByIntegerLiteral" : "ExpressibleByStringLiteral", loc)
        case .interpolatedString:
            guard let interpolation = proto("ExpressibleByStringInterpolation"), let assoc = sema.associatedType(types.name("StringInterpolation"), in: interpolation) else { return bad(id, "string interpolation needs the standard library") }
            let v = fresh(loc, [.subtype, .noescape])
            vars[index(v)].literal = interpolation.id
            add(SwlConstraint(kind: .literal, a: v, b: .none, loc: loc, proto: interpolation.id))
            let appended = fresh(loc.with(.element), .noescape)
            require(.equal, appended, types.member(v, assoc), loc)
            let tap = body[id].first
            setParent(tap, id)
            let t = fresh(SwlLoc(node: tap), .noescape)
            vars[index(t)].closure = tap
            vars[index(t)].isTap = true
            noteUses(tap)
            set(tap, t)
            require(.conversion, t, appended, loc)
            return v
        case .declRef:
            // What is wrong with it was said where it is declared.
            if let known = localTypes[node.decl] ?? (sema.decls[Int(node.decl)].isLocal && sema.decls[Int(node.decl)].kind == .variable ? sema.decls[Int(node.decl)].type : nil), known.isError {
                failed = true
                isReported = true
                return .error
            }
            return reference(choice(sema.decls[Int(node.decl)]), id)
        case .unresolvedName:
            let v = fresh(loc, [.lvalue, .noescape])
            return chooseAmong(body.alternatives[Int(node.decl)].map { choice($0) }, v, loc) == .failed ? .error : v
        case .superRef:
            guard let me = selfDecl, let nominal = context.nominalParent else { return .error }
            let up = sema.superclassType(of: sema.selfType(of: nominal))
            if up.isNone || up.isError { return bad(id, "'super' members cannot be referenced in a root class") }
            return types.kind(me.type) == .metatype ? types.metatype(up) : up
        case .typeValue: return node.type
        case .typeRef:
            let t = openUnbounds(in: node.type, loc)
            return t
        case .unresolvedDot:
            let base = part(id, 0)
            if base.isError { return .error }
            let name = SwlName(id: node.value)
            if isDelegation(id) {
                let v = fresh(loc.with(.constructor), .noescape)
                add(SwlConstraint(kind: .initializerParams, a: v, b: .none, loc: loc))
                add(SwlConstraint(kind: .member, a: types.metatype(rvalue(base)), b: v, loc: loc.with(.constructor), name: name), active: true)
                return v
            }
            let v = fresh(loc.with(.member), [.lvalue, .noescape])
            add(SwlConstraint(kind: .member, a: base, b: v, loc: loc.with(.member), name: name, extra: node.decl), active: true)
            simplifyAll()
            return v
        case .unresolvedMember:
            let base = fresh(loc.with(.memberBase), .noescape)
            let v = fresh(loc.with(.member), [.lvalue, .noescape])
            chainBases[id] = base
            add(SwlConstraint(kind: .implicitMember, a: types.metatype(base), b: v, loc: loc.with(.member), name: SwlName(id: node.value)), active: true)
            return v
        case .unresolvedChain:
            let tail = part(id, 0)
            var at = node.first
            while body[at].kind != .unresolvedMember { at = body[at].first }
            let v = fresh(loc.with(.chainResult), [.lvalue, .noescape])
            require(.conversion, tail, v, loc.with(.chainResult))
            add(SwlConstraint(kind: .chainBase, a: v, b: chainBases[at] ?? .error, loc: loc.with(.chainResult)), active: true)
            return v
        case .unresolvedSpecialize:
            let t = part(id, 0)
            var at = node.first
            while body[at].kind == .paren { at = body[at].first }
            add(SwlConstraint(kind: .arguments, a: t, b: openUnbounds(in: node.subs, loc), loc: SwlLoc(node: at)), active: true)
            return t
        // `a.self` is the same place as `a`.
        case .paren, .unsafeExpr, .dotSelf: return part(id, 0)
        case .consume, .copy, .borrow: return rvalue(resolved(part(id, 0)))
        case .tryExpr: return part(id, 0)
        case .rebindSelf: _ = part(id, 0); return .void
        // Their own variable comes after their operand's, as upstream makes them: of two that
        // turn out to be one the older one's place counts.
        case .forceTry:
            let v = fresh(loc, [.subtype, .noescape])
            require(.equal, v, part(id, 0), loc)
            return v
        case .optionalTry, .optionalEvaluation:
            let t = optional(fresh(loc, [.subtype, .noescape]))
            require(.conversion, part(id, 0), t, loc)
            return t
        case .tuple:
            return types.tuple(body.children(id).map { (part($0), body[$0].label) })
        case .subscriptRef: return subscripted(id)
        case .keyPath: return generated(keyPath: id)
        // The path does them in turn.
        case .keyPathMember, .keyPathSubscript, .keyPathChain, .keyPathForce, .keyPathSelf: return .void
        case .array: return array(id, wanted)
        case .dictionary: return dictionary(id, wanted)
        case .closure: return closure(id, wanted)
        case .inoutRef:
            let v = fresh(loc, .noescape)
            require(.conversion, part(id, 0), lvalue(v), loc)
            return inout_(v)
        case .call, .binary, .prefixUnary, .postfixUnary: return call(id)
        case .dynamicType:
            // A call whose parameter has the type that the argument is converted to:
            // `[A.self, type(of: c)]` can be the type of `c` as an `A`.
            let t = part(id, 0)
            let input = fresh(loc.with(.argument, 0), .noescape), v = fresh(loc)
            add(SwlConstraint(kind: .dynamicType, a: v, b: input, loc: loc), active: true)
            require(.argument, t, input, loc.with(.argument, 0))
            simplifyAll()
            return v
        case .ternary:
            let a = part(id, 1), b = part(id, 2)
            return join([(a, loc.with(.ternary, 0)), (b, loc.with(.ternary, 1))], loc)
        case .coerce:
            let to = early[id]!
            if to.isError { return .error }
            let from = part(id, 0)
            if isBridged(from, to) { return to }
            if hasVariables(from) || hasVariables(to) {
                // Upstream has a disjunction of this and of bridging to Objective-C. What it
                // says of a variable is only seen when its turn comes: in `{ $0 as T? }`, `$0`
                // is what the context gives.
                choices.append([SwlChoice(kind: .coercion, base: to, isFavored: true), SwlChoice(kind: .bridging, base: to)])
                add(SwlConstraint(kind: .disjunction, a: from, b: .none, loc: loc.with(.coercion), extra: Int32(choices.count - 1)))
            } else { require(.conversion, from, to, loc.with(.coercion)) }
            return to
        case .forcedCast, .conditionalCast:
            let to = early[id]!
            if to.isError { return .error }
            add(SwlConstraint(kind: .checkedCast, a: part(id, 0), b: to, loc: loc), active: true)
            return node.kind == .forcedCast ? to : optional(to)
        case .isCast:
            let to = early[id]!
            if to.isError { return .error }
            add(SwlConstraint(kind: .checkedCast, a: part(id, 0), b: to, loc: loc), active: true)
            return boolType
        case .discardAssignment: return lvalue(fresh(loc, .noescape))
        case .assign:
            let place = part(id, 0)
            let value = part(id, 1)
            let to = destination(body.child(id, 0), place)
            require(.conversion, value, to, loc)
            return .void
        case .bindOptional:
            let v = fresh(loc, [.subtype, .lvalue, .noescape])
            add(SwlConstraint(kind: .optionalObject, a: part(id, 0), b: v, loc: loc), active: true)
            // At once, as upstream does it: `a[b!]` asks what type `b!` has.
            simplifyAll()
            return v
        case .forceValue:
            let v = fresh(loc, body[body[id].first].kind == .unresolvedDot ? [.lvalue, .noescape, .subtype] : [.lvalue, .noescape])
            add(SwlConstraint(kind: .optionalObject, a: part(id, 0), b: v, loc: loc), active: true)
            // At once, as upstream does it: `a[b!]` asks what type `b!` has.
            simplifyAll()
            return v
        case .ifExpr, .switchExpr:
            let v = fresh(loc)
            // Where every branch throws, the value is `()`, whatever is wanted of it.
            if hasNoValue(node.first) { require(.bind, v, .void, loc) }
            if node.flags.contains(.impliedResult), closure >= 0, singleValue(body.closures[Int(closure)].node) == id {
                // All that a closure has in it, without `return`: a statement after all if
                // its branches don't go together.
                choices.append([SwlChoice(kind: .result, base: resultType, isFavored: true), SwlChoice(kind: .result, base: .void)])
                add(SwlConstraint(kind: .disjunction, a: v, b: .none, loc: loc, extra: Int32(choices.count - 1)))
            }
            noteUses(id)
            if closure >= 0 { statementClosures[id] = closure }
            add(SwlConstraint(kind: .statementBody, a: v, b: .none, loc: loc, extra: id))
            return v
        case .matchVariable: return node.type
        case .error: failed = true; isReported = true; return .error
        case .packExpansion, .packElement: return bad(id, SwlExprChecker.noPacks)
        default: return bad(id, "this expression is not supported here")
        }
    }
    static let noPacks = "parameter packs in expressions are not supported yet"
    private func bad(_ id: Int32, _ message: String) -> SwlType { fail(id, message); failed = true; isReported = true; return .error }

    // MARK: Parts

    func choice(_ d: SwlDecl) -> SwlChoice {
        var c = SwlChoice(decl: d.id)
        c.isUnavailable = sema.isUnavailable(d, from: context)
        c.isDisfavored = sema.usability(of: d).contains(.disfavored)
        return c
    }
    /// The local variables in a string's interpolations, or in the statement of an `if` or
    /// `switch` expression, whose types may be to be found: the statement is solved together
    /// with what says something of them.
    private func noteUses(_ tap: Int32) {
        if localTypes.isEmpty || tapUses[tap] != nil { return }
        var found: [Int32] = [], stack = [tap]
        while let id = stack.popLast() {
            if body[id].kind == .declRef, localTypes[body[id].decl] != nil, !found.contains(body[id].decl) { found.append(body[id].decl) }
            stack += body.children(id)
            if body[id].kind == .closure { stack += body.closures[Int(body[id].value)].captureList.map(\.value).filter { $0 >= 0 } }
        }
        if !found.isEmpty { tapUses[tap] = found }
    }
    /// Whether `x as AnyObject` puts a value into an object.
    func isBridged(_ from: SwlType, _ to: SwlType) -> Bool {
        guard to == types.existential([], .anyObject), sema.isUnavailableThere(context) else { return false }
        let from = resolvedValue(from)
        return !isVariableOrMember(from) && !canConvert(from, to)
    }
    private func reference(_ c: SwlChoice, _ id: Int32) -> SwlType {
        let loc = SwlLoc(node: id)
        let v = fresh(loc, [.lvalue, .noescape])
        resolve(c, v, loc)
        return simplify(v)
    }

    func stringProtocol(_ id: Int32) -> String {
        let text = body.texts[Int(body[id].value)]
        let scalars = text.unicodeScalars
        if let first = scalars.first {
            if scalars.index(after: scalars.startIndex) == scalars.endIndex { _ = first; return "ExpressibleByUnicodeScalarLiteral" }
            if text.index(after: text.startIndex) == text.endIndex { return "ExpressibleByExtendedGraphemeClusterLiteral" }
        }
        return "ExpressibleByStringLiteral"
    }
    private func literal(_ name: String, _ loc: SwlLoc) -> SwlType {
        guard let p = proto(name) else { return bad(loc.node, "literals need the protocol '\(name)'") }
        let v = fresh(loc, [.subtype, .noescape])
        vars[index(v)].literal = p.id
        add(SwlConstraint(kind: .literal, a: v, b: .none, loc: loc, proto: p.id))
        return v
    }

    /// One type that all of these convert to; literals of a kind share a variable.
    func join(_ list: [(type: SwlType, loc: SwlLoc)], _ loc: SwlLoc, _ super_: SwlType = .none) -> SwlType {
        if list.isEmpty { return super_ }
        if list.count == 1, super_.isNone { return list[0].type }
        let out = super_.isNone ? fresh(loc.with(.ternary), [.subtype, .noescape]) : super_
        var firsts: [(proto: Int32, variable: Int)] = []
        for (type, loc) in list {
            if isVariable(type), let kind = literalKind(type) {
                let root = find(index(type))
                if let first = firsts.first(where: { $0.proto == kind }) {
                    if find(first.variable) != root { merge(find(first.variable), root) }
                    continue
                }
                firsts.append((kind, root))
            }
            require(.conversion, type, out, loc)
        }
        return out
    }
    /// The protocol of a plain literal's variable: not of arrays or interpolations.
    private func literalKind(_ t: SwlType) -> Int32? {
        let v = vars[index(t)]
        guard v.literal >= 0, v.loc.part == .node else { return nil }
        switch body[v.loc.node].kind {
        case .integerLiteral, .floatLiteral, .booleanLiteral, .nilLiteral: return v.literal
        // Whatever its protocol.
        case .stringLiteral: return -2
        default: return nil
        }
    }

    private func array(_ id: Int32, _ wanted: SwlType) -> SwlType {
        let loc = SwlLoc(node: id)
        guard let p = proto("ExpressibleByArrayLiteral"), let assoc = sema.associatedType(types.name("ArrayLiteralElement"), in: p) else { return bad(id, "array literals need the standard library") }
        let elements = body.children(id).enumerated().map { i, c in (type: part(c), loc: loc.with(.element, i)) }
        if failed { return .error }
        if !wanted.isNone, !isWantedOpen, behavior(wanted) == .array || isInlineArray(wanted) {
            add(SwlConstraint(kind: .literal, a: wanted, b: .none, loc: loc, proto: p.id), active: true)
            _ = join(elements, loc, types.typeOperand(wanted, types.operandCount(wanted) - 1))
            return wanted
        }
        let v = fresh(loc, [.subtype, .noescape])
        vars[index(v)].literal = p.id
        add(SwlConstraint(kind: .literal, a: v, b: .none, loc: loc, proto: p.id))
        let element = types.member(v, assoc)
        _ = join(elements, loc, element)
        add(SwlConstraint(kind: .defaultable, a: element, b: types.existential([]), loc: loc))
        return v
    }

    private func dictionary(_ id: Int32, _ wanted: SwlType) -> SwlType {
        let loc = SwlLoc(node: id)
        guard let p = proto("ExpressibleByDictionaryLiteral"), let keyType = sema.associatedType(types.name("Key"), in: p), let valueType = sema.associatedType(types.name("Value"), in: p) else { return bad(id, "dictionary literals need the standard library") }
        let list = body.children(id).map { ($0, part($0)) }
        if failed { return .error }
        var out = wanted
        if wanted.isNone || isWantedOpen || behavior(wanted) != .dictionary {
            out = fresh(loc, [.subtype, .noescape])
            vars[index(out)].literal = p.id
        }
        add(SwlConstraint(kind: .literal, a: out, b: .none, loc: loc, proto: p.id), active: true)
        let isOpen = isVariable(out)
        let key = isOpen ? types.member(out, keyType) : argument(out, 0), value = isOpen ? types.member(out, valueType) : argument(out, 1)
        var firstKeys: [(kind: Int32, type: SwlType)] = [], firstValues: [(kind: Int32, type: SwlType)] = []
        func isRepeated(_ t: SwlType, _ firsts: inout [(kind: Int32, type: SwlType)]) -> Bool {
            guard isOpen, wanted.isNone, isVariable(t), let kind = literalKind(t), body[vars[index(t)].loc.node].kind != .booleanLiteral, body[vars[index(t)].loc.node].kind != .nilLiteral else { return false }
            guard let first = firsts.first(where: { $0.kind == kind }) else { firsts.append((kind, t)); return false }
            merge(find(index(first.type)), find(index(t)))
            return true
        }
        var i = 0
        while i + 1 < list.count {
            let sameKey = isRepeated(list[i].1, &firstKeys), sameValue = isRepeated(list[i + 1].1, &firstValues)
            if !(sameKey && sameValue) {
                require(.conversion, list[i].1, key, loc.with(.dictionaryKey, i / 2))
                require(.conversion, list[i + 1].1, value, loc.with(.dictionaryValue, i / 2))
            }
            i += 2
        }
        if isOpen {
            if let d = anyHashableDecl { add(SwlConstraint(kind: .defaultable, a: key, b: types.nominal(d), loc: loc)) }
            add(SwlConstraint(kind: .defaultable, a: value, b: types.existential([]), loc: loc))
        }
        return out
    }

    private func parameters(_ ids: ArraySlice<Int32>) -> [SwlParam] {
        ids.map { SwlParam(type: part($0), label: body[$0].label) }
    }

    private func subscripted(_ id: Int32) -> SwlType { subscripted(id, of: part(body[id].first)) }
    func subscripted(_ id: Int32, of object: SwlType) -> SwlType {
        let loc = SwlLoc(node: id)
        let children = body.children(id)
        var base = object
        if base.isError || failed { return .error }
        let params = parameters(children[1...])
        if failed { return .error }
        var out = known(subscripting: base, children, params)
        if out.isNone { out = fresh(loc.with(.result), [.lvalue, .noescape]) }
        if isInout(base) { base = lvalue(types.typeOperand(base, 0)) }
        let member = fresh(loc.with(.member), [.lvalue, .noescape])
        add(SwlConstraint(kind: .member, a: base, b: member, loc: loc.with(.member), name: sema.names.`subscript`), active: true)
        add(SwlConstraint(kind: .applicable, a: types.function(params, out, .escaping), b: member, loc: loc.with(.function)), active: true)
        simplifyAll()
        return out
    }
    /// What an array's or dictionary's element is needs no search.
    private func known(subscripting base: SwlType, _ children: [Int32], _ params: [SwlParam]) -> SwlType {
        guard params.count == 1, params[0].label.isEmpty else { return .none }
        let base = simplify(base)
        let object = rvalue(base), argument = simplify(params[0].type)
        let kind = body[children[1]].kind
        func result(_ t: SwlType) -> SwlType { isLValue(base) ? lvalue(t) : t }
        if behavior(object) == .array {
            return argument == intType || kind == .integerLiteral ? result(self.argument(object, 0)) : .none
        }
        if behavior(object) == .dictionary {
            let key = self.argument(object, 0), value = optional(self.argument(object, 1))
            if key == stringType, kind == .stringLiteral || kind == .interpolatedString { return result(value) }
            if key == intType, kind == .integerLiteral { return result(value) }
            if key == argument { return result(value) }
        }
        return .none
    }

    private func call(_ id: Int32) -> SwlType {
        let loc = SwlLoc(node: id)
        let children = body.children(id)
        let function: SwlType, params: [SwlParam]
        if body[id].kind == .binary {
            function = part(children[0])
            params = [SwlParam(type: part(children[1])), SwlParam(type: part(children[2]))]
        } else {
            function = part(children[0])
            params = parameters(children[1...])
        }
        if failed || function.isError { return .error }
        let out = fresh(loc.with(.result), .noescape)
        // What is called doesn't wait for what it gives, also if it could be set.
        let called = resolved(function)
        add(SwlConstraint(kind: .applicable, a: types.function(params, out, .escaping), b: isLValue(called) && types.kind(rvalue(called)) == .function ? rvalue(called) : function, loc: loc.with(.function)), active: true)
        reconsider(function)
        simplifyAll()
        return out
    }

    private func markAssigned(_ id: Int32) {
        if body[id].kind == .tuple { for c in body.children(id) { markAssigned(c) }; return }
        if body[id].kind == .paren { markAssigned(body[id].first); return }
        body[id].flags.insert(.assigned)
    }
    private func destination(_ id: Int32, _ type: SwlType) -> SwlType {
        if body[id].kind == .tuple {
            let elements = types.tupleElements(type)
            return types.tuple(zip(body.children(id), elements).map { (destination($0, $1.type), $1.label) })
        }
        let v = fresh(SwlLoc(node: id, part: .lvalueObject), .noescape)
        add(SwlConstraint(kind: .lvalueObject, a: type, b: v, loc: SwlLoc(node: id, part: .lvalueObject)), active: true)
        return v
    }

    // MARK: Closures

    private func closure(_ id: Int32, _ wanted: SwlType) -> SwlType {
        let loc = SwlLoc(node: id)
        let number = body[id].value
        let closure = body.closures[Int(number)]
        let v = fresh(loc, .noescape)
        vars[index(v)].closure = number
        var params: [SwlParam] = []
        for i in closure.params.indices {
            let written = closure.paramTypes[i]
            let place = loc.with(.closureParam, i)
            if written.isError { return bad(id, "the closure's parameter has no valid type") }
            if written.isNone { params.append(SwlParam(type: fresh(place, [.inout, .noescape]))) }
            else if isInout(written) { params.append(SwlParam(type: openUnbounds(in: argument(written, 0), place), flags: .inout)) }
            else { params.append(SwlParam(type: openUnbounds(in: written, place), flags: closure.paramFlags[i].inType)) }
        }
        var flags: SwlFunctionFlags = .escaping
        var thrown = SwlType.none
        let known = types.kind(wanted.isNone || isWantedOpen ? .void : wanted) == .function ? wanted : .none
        if closure.hasExplicitThrows { flags.insert(.throwing); if closure.throwsClause != types.anyError { thrown = closure.throwsClause } }
        else if !known.isNone, functionFlags(known).contains(.throwing), types.operand(known, 1) >= 0, closure.parent < 0 {
            // `let f: () throws(E) -> () = { }`: also if nothing in it throws. Inside of a
            // closure and in a branch the closure is what it is by itself, and converted.
            flags.insert(.throwing)
            thrown = throwsOperand(known)
        } else if canThrow(id) { flags.insert(.throwing) }
        let out: SwlType
        if !closure.resultType.isNone {
            if closure.resultType.isError { return bad(id, "the closure's result has no valid type") }
            out = openUnbounds(in: sema.settingEscaping(closure.resultType, true), loc)
        } else if !known.isNone { out = result(known) } else { out = fresh(loc.with(.closureResult)) }
        let type = types.function(params, out, throwing: thrown, flags)
        setClosureType(number, type)
        add(SwlConstraint(kind: .fallback, a: v, b: type, loc: loc))
        return v
    }

    /// Whether something in a closure throws that nothing in it catches.
    func canThrow(_ id: Int32) -> Bool {
        var stack = body.children(id)
        while let c = stack.popLast() {
            switch body[c].kind {
            case .tryExpr, .throwStmt: return true
            // A `defer` is a function of its own, and none that throws.
            case .forceTry, .optionalTry, .deferStmt: continue
            // What a closure captures by value is worked out here, outside of it.
            case .closure: stack += body.closures[Int(body[c].value)].captureList.map(\.value).filter { $0 >= 0 }
            case .doStmt:
                let parts = body.children(c)
                let isExhaustive = parts.dropFirst().contains { clause in
                    body.children(clause).prefix(Int(body[clause].value)).contains { item in
                        var p = body[item].first
                        // `catch let e as any Error`
                        if body[p].kind == .isPattern, body[p].thrown == types.anyError {
                            if body[p].first < 0 { return body[body.child(item, 1)].kind == .none }
                            p = body[p].first
                        }
                        return body[p].kind == .none || (body[p].kind == .anyPattern || body[p].kind == .namedPattern) && body[body.child(item, 1)].kind == .none
                    }
                }
                if parts.count > 1, isExhaustive { for clause in parts.dropFirst() { stack += body.children(clause) } } else { stack += parts }
            // The value of a local variable with observers is a body of its own.
            case .localDecl where body[c].decl >= 0:
                let d = sema.decls[Int(body[c].decl)]
                if d.kind == .variable, !d.modifiers.contains(.lazy), let value = d.binding?.initializer, hasTry(Syntax(value)) { return true }
            default: stack += body.children(c)
            }
        }
        return false
    }
    private func hasTry(_ root: Syntax) -> Bool {
        var stack = [root]
        while let s = stack.popLast() {
            if s.is(ClosureExprSyntax.self) { continue }
            if let t = s.as(TryExprSyntax.self) {
                if t.questionOrExclamationMark == nil { return true }
                continue
            }
            stack += s.children(viewMode: .sourceAccurate)
        }
        return false
    }
}
