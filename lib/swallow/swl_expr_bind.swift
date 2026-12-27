// What a type variable can be: read off the constraints on it. After lib/Sema's
// CSBindings.cpp and BindingProducer.cpp (swl_expr.swift), whose order of trying is
// part of the language.

struct SwlBinding {
    /// `exact`: this type. `subtypes`: it or one that converts to it. `supertypes`: it or
    /// one it converts to. `fallback`: if nothing else works.
    enum Kind: UInt8 { case exact, supertypes, subtypes, fallback }
    var type: SwlType
    var kind: Kind
    /// The constraint it comes from, or -1.
    var source: Int32
    /// The default type of a literal by this protocol, or -1.
    var literal: Int32 = -1
}

struct SwlBindingSet {
    struct Literal {
        var proto: Int32
        var source: Int32
        var type: SwlType
        var isDirect = true
        var isCovered = false
        var isViable: Bool { !isCovered && !type.isNone }
    }
    var variable: Int
    var bindings: [SwlBinding] = []
    var literals: [Literal] = []
    var defaults: [Int32] = []
    var protocols: [Int32] = []
    var isConflicting = false
    var isDelayed = false
    /// Something that may still turn it into an lvalue.
    var mayBeLValue = false
    var isLValue = false
    var hasAdjacent = false
    var hasDelays = false
    var isParameterUse = false
    var subtypeOf: [(variable: Int, source: Int32)] = []
    var supertypeOf: [(variable: Int, source: Int32)] = []
    var equivalentTo: [Int] = []
    var delayedApplications: [Int32] = []
    /// `T.Element` and `T.ArrayLiteralElement`, where something says what they are.
    var elementTypes: [SwlType] = []
    /// Others had something to add: upstream makes it anew the next time.
    var isMixed = false

    var exactCount: Int { bindings.reduce(0) { $0 + ($1.kind == .exact ? 1 : 0) } }
    var isViable: Bool { !bindings.isEmpty || literals.contains(where: \.isViable) || !defaults.isEmpty }
}

/// Where each variable's set is in a list of them.
struct SwlPlaces {
    private var at: [Int32]
    init(_ count: Int) { at = [Int32](repeating: -1, count: count) }
    subscript(_ variable: Int) -> Int? {
        get { variable < at.count && at[variable] >= 0 ? Int(at[variable]) : nil }
        set { at[variable] = Int32(newValue ?? -1) }
    }
}

extension SwlExprChecker {
    func proto(_ name: String) -> SwlDecl? { sema.known(name) }
    /// The protocol for a kind of literal, with what a literal is without context.
    func defaultType(ofLiteral proto: Int32) -> SwlType {
        if let known = literalDefaults[proto] { return known }
        var out = SwlType.none
        func alias(_ name: String) -> SwlType {
            guard let decl = sema.known(name) else { return .none }
            return decl.kind == .typealias ? sema.underlyingType(of: decl) : types.nominal(decl)
        }
        switch types.text(sema.decls[Int(proto)].name) {
        case "ExpressibleByIntegerLiteral": out = alias("IntegerLiteralType")
        case "ExpressibleByFloatLiteral": out = alias("FloatLiteralType")
        case "ExpressibleByBooleanLiteral": out = alias("BooleanLiteralType")
        case "ExpressibleByStringLiteral", "ExpressibleByStringInterpolation": out = alias("StringLiteralType")
        case "ExpressibleByUnicodeScalarLiteral": out = alias("UnicodeScalarType")
        case "ExpressibleByExtendedGraphemeClusterLiteral": out = alias("ExtendedGraphemeClusterType")
        // Without arguments: opened when it is tried.
        case "ExpressibleByArrayLiteral": out = arrayDecl.map { types.nominal($0) } ?? .none
        case "ExpressibleByDictionaryLiteral": out = dictionaryDecl.map { types.nominal($0) } ?? .none
        default: break
        }
        literalDefaults[proto] = out
        return out
    }
    private var nilProto: Int32 { proto("ExpressibleByNilLiteral")?.id ?? -1 }

    // MARK: Collecting

    func bindings(of v: Int) -> SwlBindingSet {
        var out = SwlBindingSet(variable: v)
        let me = types.variable(v)
        let options = vars[v].options
        var potential: [SwlBinding] = []
        lookedAt.append(contentsOf: repeatElement(0, count: max(0, constraints.count - lookedAt.count)))
        look += 1
        for id in varLists[v] where id >= floor && states[Int(id)] != .retired && lookedAt[Int(id)] != look {
            lookedAt[Int(id)] = look
            let c = constraints[Int(id)]
            switch c.kind {
            case .bind, .equal, .bindParam, .subtype, .conversion, .argument, .operatorArgument, .optionalObject, .chainBase, .lvalueObject:
                relational(id, c, me, options, &out, &potential)
            case .conforms:
                if resolved(c.a) == me, !out.protocols.contains(c.proto) { out.protocols.append(c.proto) }
            case .literal:
                if resolved(c.a) == me, !out.literals.contains(where: { $0.proto == c.proto }) {
                    out.literals.append(.init(proto: c.proto, source: id, type: defaultType(ofLiteral: c.proto)))
                    if !out.protocols.contains(c.proto) { out.protocols.append(c.proto) }
                }
            case .defaultable, .fallback:
                if resolved(c.a) == me, !out.defaults.contains(where: { constraints[Int($0)].b == c.b }) { out.defaults.append(id) }
            case .disjunction: out.isDelayed = true; out.mayBeLValue = true
            case .applicable:
                if resolved(c.b) != me {
                    out.isDelayed = true
                    let b = resolved(c.b)
                    if isVariable(b), varLists[index(b)].contains(where: { states[Int($0)] != .retired && [.disjunction, .member, .implicitMember].contains(constraints[Int($0)].kind) }) { out.mayBeLValue = true }
                }
            case .member, .implicitMember:
                if rvalue(resolved(c.b)) == me { out.isDelayed = true; out.mayBeLValue = true }
            case .dynamicType, .openedOf, .escaping:
                if resolved(c.a) == me { out.isDelayed = true }
            case .keyPathApplication:
                // The path's type first.
                let value = simplify(types.typeOperand(c.b, 2))
                if types.contains(value, { $0 == me }) { out.isDelayed = true }
            case .transitivelyConforms, .checkedCast, .closureBody, .tapBody, .statementBody, .patternBody, .classLayout, .forEach, .arguments, .keyPath, .initializerParams: break
            }
        }
        if !options.contains(.lvalue) { out.mayBeLValue = false }
        // `[A]` for a `T` whose elements are known: with these, whatever `A` is. That
        // decides where an element is converted, and with it the closure's type of a `map`.
        if out.elementTypes.count == 1, let element = out.elementTypes.first.map({ rvalue($0) }), !hasVariables(element) {
            for i in potential.indices where potential[i].kind == .subtypes || potential[i].kind == .supertypes {
                switch behavior(potential[i].type) {
                case .array, .set: potential[i].type = types.make(.nominal, types.payload(potential[i].type), [element.id])
                default: break
                }
            }
        }
        // Upstream looks at a constraint again when a variable in it gets a type: what that
        // one says then comes last.
        if potential.count < 2 { for b in potential { add(b, to: &out) } }
        else {
            var order: [(at: Int32, index: Int)] = []
            for i in potential.indices { order.append((lastChange(potential[i].source, of: v), i)) }
            order.sort { $0.at != $1.at ? $0.at < $1.at : $0.index < $1.index }
            for o in order { add(potential[o.index], to: &out) }
        }
        // So do the variables that convert to it: the last one's literal decides its rank.
        if out.supertypeOf.count > 1 {
            let order = out.supertypeOf.indices.map { (at: lastChange(out.supertypeOf[$0].source, of: v), index: $0) }.sorted { $0.at != $1.at ? $0.at < $1.at : $0.index < $1.index }
            out.supertypeOf = order.map { out.supertypeOf[$0.index] }
        }
        combineBindings(&out)
        return out
    }

    /// What constraints say of a closure's parameter by themselves.
    func parameterBindings(of v: Int) -> [SwlType] {
        var unused = SwlBindingSet(variable: v), potential: [SwlBinding] = []
        let me = types.variable(v)
        for id in varLists[v] where id >= floor && states[Int(id)] != .retired {
            let c = constraints[Int(id)]
            switch c.kind {
            case .bind, .equal, .bindParam, .subtype, .conversion, .argument, .operatorArgument, .optionalObject, .chainBase, .lvalueObject:
                relational(id, c, me, vars[v].options, &unused, &potential)
            default: break
            }
        }
        return potential.map(\.type)
    }

    /// The types that a variable has to convert to by itself, without what others say of it.
    func upperTypes(of v: Int) -> [SwlType] {
        var unused = SwlBindingSet(variable: v), potential: [SwlBinding] = []
        let me = types.variable(v)
        for id in varLists[v] where id >= floor && states[Int(id)] != .retired {
            let c = constraints[Int(id)]
            switch c.kind {
            case .bind, .equal, .bindParam, .subtype, .conversion, .argument, .operatorArgument, .optionalObject, .chainBase, .lvalueObject:
                if resolved(c.a) == me { relational(id, c, me, vars[v].options, &unused, &potential) }
            default: break
            }
        }
        var out: [SwlType] = []
        for b in potential where b.kind == .subtypes && !out.contains(b.type) { out.append(b.type) }
        return out
    }

    private func isElement(_ t: SwlType, of me: SwlType) -> Bool {
        guard types.kind(t) == .member, types.typeOperand(t, 0) == me else { return false }
        let assoc = sema.decls[Int(types.payload(t))], name = types.text(assoc.name)
        return name == "Element" && assoc.parent === proto("Sequence") || name == "ArrayLiteralElement" && assoc.parent === proto("ExpressibleByArrayLiteral")
    }
    /// Whether an element's type was known when the constraint about `member` was made, or its
    /// variable became the one that it is now: upstream doesn't look at it again (updateAdjacencies).
    private func wasKnown(_ element: SwlType, _ member: SwlType, _ id: Int32) -> Bool {
        var at = origins[Int(id)].made, base = member
        while types.kind(base) == .member { base = types.typeOperand(base, 0) }
        if types.kind(base) == .variable {
            var v = index(base)
            while Int(vars[v].parent) != v { at = max(at, vars[v].fixedAt); v = Int(vars[v].parent) }
        }
        var stack = [element], steps = 0
        while let t = stack.popLast() {
            if t.id < 0 || !hasVariables(t) { continue }
            steps += 1
            if steps > 256 { return false }
            if types.kind(t) == .variable {
                let v = vars[find(index(t))]
                if v.fixed.isNone || v.fixedAt > at { return false }
                stack.append(v.fixed)
            } else { types.forEachOperand(t) { stack.append($0) } }
        }
        work += steps / 16
        return true
    }
    /// When a constraint was made, or when the last variable in it got its type, as `variable` sees it.
    private func lastChange(_ id: Int32, of variable: Int) -> Int32 {
        guard id >= 0 else { return 0 }
        let o = origins[Int(id)]
        var out = side(o.a) == variable ? o.atA : side(o.b) == variable ? o.atB : o.at, stack = [o.a, o.b], steps = 0
        while let t = stack.popLast() {
            if t.id < 0 || !hasVariables(t) { continue }
            steps += 1
            if steps > 256 { break }
            if types.kind(t) == .variable {
                var at = index(t)
                while Int(vars[at].parent) != at { out = max(out, vars[at].fixedAt); at = Int(vars[at].parent) }
                let v = vars[at]
                if !v.fixed.isNone { out = max(out, v.fixedAt); stack.append(v.fixed) }
            } else { types.forEachOperand(t) { stack.append($0) } }
        }
        work += steps / 16
        return out
    }

    private func relational(_ id: Int32, _ c: SwlConstraint, _ me: SwlType, _ options: SwlVarOptions, _ out: inout SwlBindingSet, _ potential: inout [SwlBinding]) {
        let a = simplify(c.a), b = simplify(c.b)
        if a == me, b == me { return }
        var type: SwlType
        var kind: SwlBinding.Kind
        if a == me { type = b; kind = .subtypes } else if b == me { type = a; kind = .supertypes } else {
            if isInout(a), types.typeOperand(a, 0) == me, let pointer = pointerKind(withoutOptionals(b)) {
                let to = pointee(withoutOptionals(b))
                if pointer < 2, !isVariableOrMember(to) { potential.append(SwlBinding(type: to, kind: .fallback, source: id)) }
                return
            }
            if isVariable(a), vars[index(a)].closure >= 0, !vars[index(a)].isTap { out.isDelayed = true; return }
            // `[{ }, { 1 }]`: a closure that an element of a literal's type waits for. Upstream
            // looks at a constraint again when a closure in it has its type, but only for a
            // variable that is one side of it, not for the `$T` of `$T.ArrayLiteralElement`:
            // that goes on waiting, and what is in the closures is decided before it.
            let origin = origins[Int(id)]
            if types.kind(origin.a) == .variable, vars[index(origin.a)].closure >= 0, !vars[index(origin.a)].isTap, types.kind(origin.b) == .member { out.isDelayed = true; return }
            if c.kind == .bind || c.kind == .equal {
                if isElement(a, of: me) { out.elementTypes.append(wasKnown(origin.b, origin.a, id) ? b : origin.b) }
                else if isElement(b, of: me) { out.elementTypes.append(wasKnown(origin.a, origin.b, id) ? a : origin.a) }
            }
            let ra = isVariableOrMember(a), rb = isVariableOrMember(b)
            if ra || rb, isIntroduced(out.variable, to: id) {
                // Under a function, tuple or optional the direction still tells something.
                let found = occurrences(of: me, in: ra ? b : a)
                if found.isInvariant { out.hasAdjacent = true }
                if found.isVariant { out.hasDelays = true }
            }
            return
        }
        if type.isError || types.flags(type).contains(.hasError) { return }
        let isClosure = vars[index(me)].closure >= 0
        if isClosure, kind == .subtypes, isVariableOrMember(type), body[c.loc.node].kind == .assign { out.isDelayed = true }
        if c.kind == .lvalueObject {
            guard kind == .subtypes else { out.isDelayed = true; return }
            if isVariableOrMember(type) { if isVariable(type) { out.isLValue = true }; return }
            type = lvalue(type)
        }
        if c.kind == .optionalObject, kind == .subtypes { type = optional(type); if type.isError { return } }
        let bare = withoutOptionals(rvalue(type))
        if types.kind(bare) == .member, hasVariables(bare) {
            var containsMe = false
            variables(in: type) { if $0 == self.index(me) { containsMe = true } else { out.hasAdjacent = true } }
            if !containsMe { out.isDelayed = true }
            return
        }
        if occurs(index(me), in: type) || isVariable(rvalue(type)) {
            let other = rvalue(type)
            guard isVariable(other) else { return }
            switch c.kind {
            case .subtype, .conversion, .argument, .operatorArgument:
                if kind == .subtypes { out.subtypeOf.append((index(other), id)) } else { out.supertypeOf.append((index(other), id)) }
            case .bind, .bindParam, .equal:
                out.equivalentTo.append(index(other)); out.hasAdjacent = true
                if c.kind == .bindParam, b == me { out.isParameterUse = true }
            case .chainBase: out.equivalentTo.append(index(other))
            case .optionalObject:
                if kind == .supertypes { out.hasAdjacent = true; if self.options(other).contains(.lvalue) { out.isDelayed = true; out.mayBeLValue = true } }
            default: break
            }
            return
        }
        if types.kind(type) == .function, vars[index(me)].param >= 0 { type = sema.settingEscaping(type, true) }
        if isInout(type), !options.contains(.inout) { type = lvalue(types.typeOperand(type, 0)) }
        if isLValue(type), !options.contains(.lvalue) { type = types.typeOperand(type, 0) }
        if c.kind == .bindParam {
            if kind == .subtypes, isLValue(type) { type = inout_(types.typeOperand(type, 0)) }
            if kind == .supertypes, isInout(type) { type = lvalue(types.typeOperand(type, 0)) }
            kind = .exact
        }
        if kind == .subtypes, type == .void, isImplied(c.loc) || isClosureResult(out.variable) { kind = .fallback }
        // `AnyKeyPath & Sendable` says of a path what the class in it says.
        if kind == .subtypes, vars[out.variable].loc.part == .keyPathType, types.kind(type) == .existential {
            let path = superclass(type)
            if !path.isNone, keyPathKind(path) != nil { type = path }
        }
        potential.append(SwlBinding(type: type, kind: kind, source: id))
    }
    /// Whether a constraint says something of a variable that is only part of one of its
    /// types, as upstream finds out: it was made with it, or with one that stands for
    /// itself and got a type that has it, not with one merged into another before.
    private func isIntroduced(_ v: Int, to id: Int32) -> Bool {
        let origin = origins[Int(id)]
        func has(_ t: SwlType, _ depth: Int) -> Bool {
            types.contains(t) { x in
                guard self.types.kind(x) == .variable else { return false }
                let raw = self.index(x)
                // In the type that another variable got it has to be this one: what was
                // seen of one through that type isn't passed on when it is merged.
                if depth == 0 ? self.find(raw) == v : raw == v { return true }
                return depth == 0 && Int(self.vars[raw].parent) == raw && !self.vars[raw].fixed.isNone && has(self.vars[raw].fixed, 1)
            }
        }
        return has(origin.a, 0) || !origin.b.isNone && has(origin.b, 0)
    }
    /// Whether a variable is where nothing but the same type will do, and whether it is where
    /// a conversion can change it. In `$T.A` it is neither: knowing the other side says
    /// nothing of `$T`.
    private func occurrences(of me: SwlType, in t: SwlType) -> (isInvariant: Bool, isVariant: Bool) {
        var out = (isInvariant: false, isVariant: false)
        func fixed(_ t: SwlType) {
            if t.id < 0 || !hasVariables(t) || types.kind(t) == .member { return }
            if t == me { out.isInvariant = true; return }
            types.forEachOperand(t) { fixed($0) }
        }
        func look(_ t: SwlType) {
            if t.id < 0 || !hasVariables(t) { return }
            if t == me { out.isVariant = true; return }
            switch types.kind(t) {
            case .function:
                for p in types.functionParams(t) { if p.flags.contains(.inout) { fixed(p.type) } else { look(p.type) } }
                look(result(t))
                fixed(throwsType(t))
            case .tuple: for e in types.tupleElements(t) { look(e.type) }
            case .metatype: look(argument(t, 0))
            case .nominal where [.optional, .array, .set, .dictionary].contains(behavior(t)): types.forEachOperand(t) { look($0) }
            default: fixed(t)
            }
        }
        look(t)
        return out
    }
    /// Whether a variable, or one merged into it, is what a closure gives.
    private func isClosureResult(_ v: Int) -> Bool { vars.indices.contains { vars[$0].loc.part == .closureResult && find($0) == v } }
    /// The value of a closure's only expression, or of an `if` expression's branch.
    func isImplied(_ loc: SwlLoc) -> Bool { (loc.part == .contextual || loc.part == .branch) && body[loc.node].flags.contains([.impliedResult, .onlyResult]) }

    // MARK: Putting them together

    enum Better { case both, existing, new, conflict }

    func subsume(_ b: SwlBinding, _ e: SwlBinding) -> Better {
        let same = isLikelyExact(b.type, e.type)
        func byVariables() -> Better { hasVariables(b.type) ? .existing : .new }
        switch (e.kind, b.kind) {
        case (.exact, .exact): return same == false ? .conflict : .existing
        case (.exact, .supertypes): return canConvert(b.type, e.type) ? .existing : .conflict
        case (.exact, .subtypes): return canConvert(e.type, b.type) ? .existing : .conflict
        case (.exact, .fallback): return b.type == e.type ? .existing : .both
        case (.supertypes, .exact): return canConvert(e.type, b.type) ? .new : .conflict
        case (.supertypes, .supertypes):
            if b.type == e.type { return .existing }
            if same == true { if hasVariables(b.type) { return .existing }; if hasVariables(e.type) { return .new } }
            return .both
        case (.supertypes, .subtypes):
            if !canConvert(e.type, b.type) { return .conflict }
            if b.type == e.type { return .new }
            if same == true { if hasVariables(b.type) { return .existing }; if hasVariables(e.type) { return .new } }
            return .both
        case (.supertypes, .fallback):
            if b.type == e.type { return .existing }
            return same == true ? byVariables() : .both
        case (.subtypes, .exact): return canConvert(b.type, e.type) ? .new : .conflict
        case (.subtypes, .supertypes):
            if !canConvert(b.type, e.type) { return .conflict }
            return b.type == e.type ? .existing : .both
        case (.subtypes, .subtypes), (.subtypes, .fallback): return b.type == e.type ? .existing : .both
        case (.fallback, .exact): return b.type == e.type ? .new : same == true ? byVariables() : .both
        case (.fallback, _): return b.type == e.type ? .new : .both
        }
    }

    func add(_ binding: SwlBinding, to out: inout SwlBindingSet) {
        var b = binding
        if !vars[out.variable].options.contains(.lvalue) {
            var bad = false
            variables(in: b.type) { if self.vars[$0].options.contains(.lvalue) { bad = true } }
            if bad { return }
        }
        reduce(&b, &out)
        var i = 0
        while i < out.bindings.count {
            switch subsume(b, out.bindings[i]) {
            case .existing: return
            case .new: out.bindings.remove(at: i)
            case .both: i += 1
            case .conflict:
                out.isConflicting = true
                b.kind = .exact
                out.bindings = []
            }
        }
        out.bindings.append(b)
    }

    private func reduce(_ b: inout SwlBinding, _ out: inout SwlBindingSet) {
        let canBeNil = out.literals.contains { $0.proto == nilProto }
        let checks = !out.protocols.isEmpty && !canBeNil
        func decl(_ id: Int32) -> SwlDecl { sema.decls[Int(id)] }
        switch b.kind {
        case .exact:
            let type = rvalue(b.type)
            if !isVariableOrMember(type), !out.protocols.allSatisfy({ conforms(type, decl($0)) }) { out.isConflicting = true }
        case .subtypes:
            if vars[out.variable].closure >= 0, !vars[out.variable].isTap, !couldHoldFunction(b.type) { out.isConflicting = true; b.kind = .exact; return }
            if checks, let inner = object(b.type),
               out.protocols.contains(where: { conforms(inner, decl($0)) && !conforms(b.type, decl($0)) }) { b.type = inner }
            if !hasProperSubtypes(b.type) {
                if out.isLValue { if types.kind(b.type) != .lvalue { b.type = lvalue(b.type) }; b.kind = .exact }
                else if !out.mayBeLValue { b.kind = .exact }
            }
            if checks, !isVariableOrMember(rvalue(b.type)), !out.protocols.allSatisfy({ couldSubtypeConform(rvalue(b.type), decl($0)) }) { out.isConflicting = true; b.kind = .exact }
        case .supertypes:
            // `(a, b)` of variables is a tuple of their values.
            if !out.mayBeLValue, types.kind(b.type) == .tuple { b.type = rvalues(b.type) }
            func isPlain(_ d: SwlDecl) -> Bool { sema.isInvertible(d) || sema.isSendable(d) || sema.has(d, sema.names.marker) || d.name == sema.names.Error }
            // `any C & P` where a protocol is wanted that `C` conforms to: `C`.
            if !out.protocols.isEmpty, let whole = Optional(withoutOptionals(b.type)), types.kind(whole) == .existential,
               types.existentialProtocols(whole).contains(where: { !isPlain(decl($0)) }) {
                let up = superclass(whole)
                if !up.isNone, out.protocols.contains(where: { !isPlain(decl($0)) && conforms(up, decl($0)) }) {
                    var levels = 0, at = b.type
                    while let inner = object(at) { at = inner; levels += 1 }
                    b.type = up
                    for _ in 0..<levels { b.type = optional(b.type) }
                }
            }
            let type = rvalue(b.type)
            if checks, !isVariableOrMember(type), !out.protocols.allSatisfy({ couldSupertypeConform(type, decl($0)) }) { out.isConflicting = true; b.kind = .exact; return }
            if !hasProperSupertypes(b.type), out.protocols.contains(where: { decl($0).name != sema.names.Error && isTransitive(decl($0)) }) { b.kind = .exact }
        case .fallback: break
        }
    }
    func couldHoldFunction(_ t: SwlType) -> Bool {
        let t = withoutOptionals(t)
        if isVariableOrMember(t) { return true }
        switch types.kind(t) {
        case .function: return true
        case .existential: return types.operand(t, 0) < 0 && types.existentialProtocols(t).allSatisfy { sema.isSendable(sema.decls[Int($0)]) || sema.has(sema.decls[Int($0)], sema.names.marker) }
        default: return false
        }
    }

    private func coverLiterals(_ out: inout SwlBindingSet) {
        guard !out.literals.isEmpty else { return }
        let canBeNil = out.literals.contains { $0.proto == nilProto }
        for l in out.literals.indices where out.literals[l].isViable {
            let literal = out.literals[l]
            let proto = sema.decls[Int(literal.proto)]
            for (i, b) in out.bindings.enumerated() where b.kind != .fallback {
                var type = b.kind == .exact ? b.type : rvalue(b.type)
                var unwraps = false, covered = false
                while !isVariableOrMember(type) {
                    if covers(type, proto, literal.type, b.kind) { covered = true; break }
                    guard !canBeNil, literal.isDirect, b.kind == .subtypes, let inner = object(type) else { break }
                    unwraps = true
                    type = inner
                }
                guard covered else { continue }
                out.literals[l].isCovered = true
                if unwraps {
                    out.bindings.remove(at: i)
                    var new = b
                    new.type = type
                    add(new, to: &out)
                    out.isMixed = true
                }
                break
            }
        }
    }
    private func covers(_ type: SwlType, _ proto: SwlDecl, _ standard: SwlType, _ kind: SwlBinding.Kind) -> Bool {
        if types.kind(type) == .nominal || types.isTypeParameter(type) || types.kind(type) == .dynamicSelf, conforms(type, proto) { return true }
        if standard.isNone { return false }
        if isUnbound(standard) { return types.kind(type) == .nominal && types.payload(type) == types.payload(standard) }
        switch kind {
        case .exact, .fallback: return type == standard
        case .supertypes: return (types.kind(type) == .nominal || types.kind(type) == .existential) && canConvert(standard, type)
        case .subtypes: return (types.kind(type) == .nominal || types.kind(type) == .existential) && canConvert(type, standard)
        }
    }

    // MARK: Choosing

    private struct Rank: Equatable {
        var values: (UInt8, UInt8, UInt8, UInt8, UInt8, Int)
        static func == (a: Rank, b: Rank) -> Bool { a.values == b.values }
        static func < (a: Rank, b: Rank) -> Bool { a.values < b.values }
    }
    func involvesVariables(_ s: SwlBindingSet) -> Bool {
        if s.hasAdjacent || s.hasDelays || !s.subtypeOf.isEmpty || !s.supertypeOf.isEmpty { return true }
        return s.bindings.contains { hasVariables($0.type) }
    }
    func isDelayed(_ s: SwlBindingSet) -> Bool {
        let loc = vars[s.variable].loc
        if loc.part == .memberBase, s.bindings.isEmpty { return true }
        if loc.part == .memberBase, types.kind(s.bindings[0].type) == .existential, s.bindings[0].kind == .fallback { return true }
        if loc.part == .node, body[loc.node].kind == .forceValue, vars[s.variable].options.contains(.lvalue) { return !s.bindings.contains { isLValue($0.type) } }
        if loc.part == .keyPathType, !s.defaults.isEmpty { return true }
        return s.isDelayed
    }
    private func rank(_ s: SwlBindingSet) -> Rank {
        let isClosure = vars[s.variable].closure >= 0 && !vars[s.variable].isTap
        let count = s.bindings.count + s.literals.reduce(0) { $0 + ($1.isViable ? 1 : 0) }
        let some = count > 0 ? count : isClosure ? 1 : 0
        let existential = !s.bindings.isEmpty && !s.literals.contains { $0.isViable } && s.bindings.allSatisfy { $0.kind == .subtypes && types.kind($0.type) == .existential }
        var literal: UInt8 = 0
        for l in s.literals where l.isViable {
            let name = types.text(sema.decls[Int(l.proto)].name)
            // The last one says it, but a collection stays one (getLiteralForScore).
            switch name {
            case "ExpressibleByArrayLiteral", "ExpressibleByDictionaryLiteral", "ExpressibleByStringInterpolation": literal = 1
            case "ExpressibleByFloatLiteral": literal = 2
            default: if literal != 1 { literal = 3 }
            }
        }
        return Rank(values: (some == 0 ? 1 : 0, isDelayed(s) ? 1 : 0, existential ? 1 : 0, involvesVariables(s) ? 1 : 0, literal, -some))
    }
    private func isIncomplete(_ s: SwlBindingSet) -> Bool {
        let v = vars[s.variable]
        if v.param >= 0 || s.isParameterUse { return true }
        if v.loc.part == .chainResult { return s.bindings.contains { b in b.kind == .subtypes && object(b.type).map { isVariableOrMember($0) } == true } }
        return false
    }
    private func defaultCount(_ s: SwlBindingSet) -> Int {
        s.defaults.reduce(0) { n, id in
            let c = constraints[Int(id)]
            return c.kind == .defaultable && !s.bindings.contains { $0.type == c.b } ? n + 1 : n
        }
    }

    /// The variable to try next, and what it can be.
    func bestBindings() -> SwlBindingSet? {
        var sets: [SwlBindingSet] = []
        var place = SwlPlaces(vars.count)
        for v in scopeVars {
            let v = Int(v)
            if Int(vars[v].parent) != v || !vars[v].fixed.isNone { continue }
            place[v] = sets.count
            sets.append(bindings(of: v))
            leaveOut(&sets[sets.count - 1])
            work += varLists[v].count / 8 + 1
        }
        var best: Int?
        var bestRank = Rank(values: (0, 0, 0, 0, 0, 0))
        // What a literal's variable converts to can be the literal's type.
        for i in sets.indices {
            switch vars[sets[i].variable].loc.part {
            case .keyPathRoot: inferRoot(&sets[i], sets, place); sets[i].isMixed = true
            case .keyPathType: sets[i].isMixed = true; if !finalize(keyPath: &sets[i]) { continue }
            default: break
            }
            if vars[sets[i].variable].loc.part == .memberBase, !sets[i].isViable { inferBase(&sets[i], sets, place) }
            let isViable = sets[i].isViable
            for (other, source) in sets[i].supertypeOf {
                guard let j = place[other] else { continue }
                for l in sets[j].literals where !sets[i].literals.contains(where: { $0.proto == l.proto }) {
                    var l = l
                    l.isDirect = false
                    l.isCovered = false
                    sets[i].literals.append(l)
                    sets[i].isMixed = true
                }
                if constraints[Int(source)].kind == .subtype {
                    for b in sets[j].bindings where (b.kind == .exact || b.kind == .supertypes) && !occurs(sets[i].variable, in: b.type) && !isVariableOrMember(rvalue(b.type)) {
                        add(SwlBinding(type: b.type, kind: .supertypes, source: b.source), to: &sets[i])
                        sets[i].isMixed = true
                    }
                }
            }
            coverLiterals(&sets[i])
            if !isViable { continue }
            let r = rank(sets[i])
            #if SWL_TRACE
            trace("  $\(sets[i].variable) rank \(r.values) incomplete \(isIncomplete(sets[i])) exact \(sets[i].exactCount)")
            #endif
            guard let k = best else { best = i; bestRank = r; continue }
            if isBefore(sets[i], r, sets[k], bestRank) { best = i; bestRank = r }
        }
        guard let best else { return nil }
        var out = sets[best]
        var left = SwlLeftOut()
        // An integer among floating-point literals is one of them.
        if let i = out.literals.firstIndex(where: { sema.decls[Int($0.proto)] === proto("ExpressibleByIntegerLiteral") }),
           out.literals.contains(where: { sema.decls[Int($0.proto)] === proto("ExpressibleByFloatLiteral") }) {
            out.literals.remove(at: i)
            left.integer = true
        }
        if !out.defaults.isEmpty, out.literals.isEmpty, out.bindings.contains(where: { $0.kind == .supertypes }), !out.bindings.contains(where: { $0.kind == .supertypes && hasVariables($0.type) }) {
            let count = out.defaults.count
            out.defaults.removeAll { isAnyDefault($0) }
            left.any = out.defaults.count < count
        }
        if !out.isMixed, left.any || left.integer {
            let old = vars[out.variable].leftOut
            left.any = left.any || old.any
            left.integer = left.integer || old.integer
            left.at = now
            left.count = liveCount(out.variable)
            left.next = Int32(constraints.count)
            vars[out.variable].leftOut = left
        }
        return out
    }
    private func isAnyDefault(_ id: Int32) -> Bool {
        let c = constraints[Int(id)]
        return c.kind == .defaultable && (c.b == types.existential([]) || isNominal(c.b, anyHashableDecl))
    }
    private func liveCount(_ v: Int) -> Int32 {
        work += varLists[v].count / 16
        return varLists[v].reduce(0) { states[Int($1)] == .retired ? $0 : $0 + 1 }
    }
    /// What was left out of these before, unless something new is said of the variable.
    private func leaveOut(_ s: inout SwlBindingSet) {
        let v = s.variable, left = vars[v].leftOut
        if !left.any && !left.integer { return }
        if liveCount(v) != left.count || varLists[v].contains(where: { states[Int($0)] != .retired && ($0 >= left.next || lastChange($0, of: v) > left.at) }) {
            vars[v].leftOut = SwlLeftOut()
            return
        }
        if left.any { s.defaults.removeAll { isAnyDefault($0) } }
        if left.integer { s.literals.removeAll { sema.decls[Int($0.proto)] === proto("ExpressibleByIntegerLiteral") } }
    }
    /// `.member` where only protocols are known of the result.
    private func inferBase(_ s: inout SwlBindingSet, _ sets: [SwlBindingSet], _ place: SwlPlaces) {
        var protocols: [SwlDecl] = [], seen: Set<Int> = [s.variable], stack = [s.variable]
        while let v = stack.popLast() {
            guard let i = place[v] else { continue }
            for p in sets[i].protocols {
                let decl = sema.decls[Int(p)]
                if sema.isInvertible(decl) || sema.isSendable(decl) || protocols.contains(where: { $0 === decl }) { continue }
                if sema.lookupMembers(SwlName(id: body[vars[s.variable].loc.node].value), of: decl, from: context).isEmpty { continue }
                protocols.append(decl)
            }
            for next in sets[i].subtypeOf.map(\.variable) + sets[i].equivalentTo where seen.insert(next).inserted { stack.append(next) }
        }
        if protocols.isEmpty { return }
        s.bindings.append(SwlBinding(type: types.existential(sema.canonical(protocols)), kind: .fallback, source: -1))
    }

    private func isBefore(_ x: SwlBindingSet, _ rx: Rank, _ y: SwlBindingSet, _ ry: Rank) -> Bool {
        if x.isConflicting != y.isConflicting { return x.isConflicting }
        let ex = x.exactCount == 1, ey = y.exactCount == 1
        if ex != ey { return ex }
        if ex { return false }
        if rx != ry { return rx < ry }
        let dx = defaultCount(x), dy = defaultCount(y)
        if dx != dy { return dx < dy }
        if x.subtypeOf.contains(where: { $0.variable == y.variable && constraints[Int($0.source)].kind == .subtype }) { return false }
        if y.subtypeOf.contains(where: { $0.variable == x.variable && constraints[Int($0.source)].kind == .subtype }) { return true }
        return !isIncomplete(x) && isIncomplete(y)
    }

    func isFavored(_ s: SwlBindingSet, overDisjunction id: Int32) -> Bool {
        if s.exactCount == 1 { return true }
        if isDelayed(s) { return false }
        let v = vars[s.variable]
        if v.closure >= 0, !v.isTap { return isVariable(withoutOptionals(simplify(constraints[Int(id)].a))) }
        if s.literals.contains(where: { let d = sema.decls[Int($0.proto)]; return $0.isDirect && (d === proto("ExpressibleByArrayLiteral") || d === proto("ExpressibleByDictionaryLiteral")) }) { return !involvesVariables(s) }
        if s.bindings.isEmpty { return false }
        if v.loc.part == .keyPathType { return true }
        return !involvesVariables(s)
    }

    // MARK: Attempts

    /// What to try, a round at a time: a later round follows if none of one worked.
    struct Producer {
        var variable: Int
        var canBeNil: Bool
        var round: [SwlBinding]
        var delayed: [SwlBinding]
        var explored: Set<SwlType> = []
        var tries = 0
    }
    func producer(_ s: SwlBindingSet) -> Producer {
        var out = Producer(variable: s.variable, canBeNil: s.literals.contains { $0.proto == nilProto }, round: [], delayed: [])
        let nilDecl = proto("ExpressibleByNilLiteral")
        func adjusted(_ b: SwlBinding) -> SwlBinding {
            guard out.canBeNil, let nilDecl else { return b }
            let kind = types.kind(rvalue(b.type))
            if b.kind == .supertypes && (kind == .tuple || kind == .function || !conforms(rvalue(b.type), nilDecl)) || b.kind == .fallback && b.type == types.existential([]) {
                var b = b
                b.type = optional(b.type)
                return b
            }
            return b
        }
        for b in s.bindings { if b.kind == .fallback { out.delayed.append(adjusted(b)) } else { out.round.append(adjusted(b)) } }
        for l in s.literals where l.isViable {
            out.round.append(adjusted(SwlBinding(type: l.type, kind: l.isDirect ? .subtypes : .supertypes, source: l.source, literal: l.proto)))
        }
        for id in s.defaults { out.delayed.append(adjusted(SwlBinding(type: constraints[Int(id)].b, kind: .fallback, source: id))) }
        if out.round.isEmpty {
            out.round = out.delayed
            out.delayed = []
        }
        for b in out.round { out.explored.insert(b.type) }
        return out
    }
    func nextRound(_ p: inout Producer) -> Bool {
        let v = vars[p.variable]
        if v.closure >= 0, !v.isTap { return false }
        var new: [SwlBinding] = []
        let isResult = v.loc.part == .closureResult
        func add(_ b: SwlBinding, _ type: SwlType, _ kind: SwlBinding.Kind) {
            if type.isError || !p.explored.insert(type).inserted { return }
            var b = b
            b.type = type
            b.kind = kind
            b.literal = -1
            new.append(b)
        }
        for b in p.round {
            if p.tries == 0, b.literal >= 0 {
                for type in alternatives(b.literal) { add(b, type, .subtypes) }
            }
            if b.kind == .subtypes, let inner = object(b.type), !(isResult && inner != .void && !isVariableOrMember(inner)), body[v.loc.node].kind != .ifExpr, body[v.loc.node].kind != .switchExpr {
                if !isVariable(inner) || options(inner).contains(.lvalue) == v.options.contains(.lvalue) { add(b, inner, .subtypes) }
            }
            // Not for `T?`: `f(ints, [c])` has no `T` then. Nor for what a closure that is
            // the argument gives: `f([1], ["a"]) { ints }`.
            if b.source >= 0, constraints[Int(b.source)].loc.part == .argument, !constraints[Int(b.source)].loc.isInner, !constraints[Int(b.source)].loc.inFunction, !hasVariables(b.type), [.array, .dictionary, .set].contains(behavior(b.type)) {
                add(b, openUnbound(types.nominal(decl(b.type)), v.loc), b.kind)
            }
            if b.kind == .supertypes {
                if isResult { add(b, .void, .exact) }
                if types.kind(b.type) == .lvalue { add(b, types.typeOperand(b.type, 0), .supertypes) }
                var levels = 0, type = rvalue(b.type)
                while let inner = object(type) { type = inner; levels += 1 }
                if types.kind(type) != .existential, !isVariableOrMember(type) {
                    var up = superclass(type)
                    if !up.isNone {
                        for _ in 0..<levels { up = optional(up) }
                        add(b, up, .supertypes)
                    }
                }
            }
        }
        if new.isEmpty {
            for b in p.delayed {
                if b.source >= 0, constraints[Int(b.source)].kind == .fallback, !p.explored.isEmpty { continue }
                add(b, b.type, .fallback)
            }
            p.delayed = []
        }
        if new.isEmpty { return false }
        p.round = new
        p.tries += 1
        return true
    }
    /// An integer literal can be a floating-point number.
    private func alternatives(_ literal: Int32) -> [SwlType] {
        guard sema.decls[Int(literal)] === proto("ExpressibleByIntegerLiteral"), let float = proto("ExpressibleByFloatLiteral") else { return [] }
        return [defaultType(ofLiteral: float.id)].filter { !$0.isNone }
    }

    /// `Array` as a type, or `S<_, Int>`: with variables for what isn't written, and what has
    /// to hold for the arguments. The recursion is as deep as the type, which is limited.
    /// (InferableTypeOpener, TypeOfReference.cpp)
    func openUnbound(_ type: SwlType, _ loc: SwlLoc) -> SwlType {
        if !types.contains(type, { self.isUnbound($0) }) { return type }
        guard types.kind(type) == .nominal else { return types.mapOperands(type) { self.openUnbound($0, loc) } }
        let d = decl(type)
        // Each `_` is another type.
        if d === sema.placeholder { return fresh(loc.with(.parameter), [.noescape, .subtype]) }
        let params = sema.contextParams(of: d)
        var args = (0..<types.operandCount(type)).map { openUnbound(types.typeOperand(type, $0), loc) }
        for i in args.count..<params.count {
            let v = fresh(loc.with(.parameter, i), [.noescape, .subtype])
            vars[index(v)].param = params[i].id
            args.append(v)
        }
        if let signature = sema.signature(of: d) {
            for r in signature.requirements { require(r, params, args, loc) }
        }
        if d.kind == .typealias { return openUnbound(reduce(sema.substitute(sema.underlyingType(of: d), params, args)), loc) }
        return types.nominal(d, args)
    }
    /// `some P<X>` in a type as variables for what is behind it, with what that has to be.
    func openOpaques(in type: SwlType, _ loc: SwlLoc, pattern: Int32) -> SwlType {
        var made: [SwlType: SwlType] = [:]
        let me = types.param(0, 0)
        return types.transform(type) { t in
            guard self.types.kind(t) == .opaque, self.isOwn(opaque: t, pattern: pattern) else { return nil }
            if let known = made[t] { return known }
            let v = self.fresh(loc.with(.parameter, made.count), [.subtype, .noescape])
            made[t] = v
            let owner = self.sema.decls[Int(self.types.payload(t))], index = Int(self.types.operand(t, 0))
            guard index < owner.opaqueConstraints.count else { return v }
            let constraint = owner.opaqueConstraints[index]
            for r in self.sema.opaqueSignature(t)?.signature.requirements ?? [] {
                func here(_ x: SwlType) -> SwlType { x.isNone ? x : self.types.transform(x) { $0 == me ? v : nil } }
                switch r.kind {
                case .conformance: self.requireConformance(v, r.proto!, loc)
                case .superclass:
                    self.require(.subtype, v, r.type, loc)
                    self.add(SwlConstraint(kind: .classLayout, a: v, b: .none, loc: loc), active: true)
                case .layout: self.add(SwlConstraint(kind: .classLayout, a: v, b: .none, loc: loc), active: true)
                case .sameType: self.require(.bind, here(r.subject), here(r.type), loc)
                }
            }
            if self.types.kind(constraint) == .existential {
                // The type that a member has is written in the declaration's own terms.
                for m in self.types.existentialMembers(constraint) { self.require(.bind, self.types.transform(m.member) { $0 == me ? v : nil }, m.type, loc) }
            }
            return v
        }
    }
    /// The declaration's own type parameters in a type as variables, with what is required
    /// of those.
    func openParameters(in type: SwlType, _ loc: SwlLoc) -> SwlType {
        let params = sema.contextParams(of: context)
        var used: [SwlDecl] = [], args: [SwlType] = []
        for p in params where types.contains(type, { $0 == sema.type(of: p) }) {
            let v = fresh(loc.with(.parameter, used.count), .noescape)
            vars[index(v)].param = p.id
            used.append(p); args.append(v)
        }
        for r in signature?.requirements ?? [] {
            func isOpen(_ t: SwlType) -> Bool { !t.isNone && types.contains(t) { t in used.contains { sema.type(of: $0) == t } } }
            if isOpen(r.subject) || isOpen(r.type) { require(r, used, args, loc) }
        }
        return sema.substitute(type, used, args)
    }
    func openUnbounds(in type: SwlType, _ loc: SwlLoc) -> SwlType {
        openUnbound(type, loc)
    }
}
