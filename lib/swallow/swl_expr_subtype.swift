// Quick answers about conversions between types that may have variables in them, for
// choosing what to try first. After lib/Sema's Subtyping.cpp (swl_expr.swift). They only
// ever say no when that is certain.

enum SwlBehavior: UInt8 {
    case none, string, `class`, anyHashable, pointer, array, dictionary, set, optional, metatype, existentialMetatype
    case function, `inout`, lvalue, tuple, existential, unknown
}

extension SwlExprChecker {
    func behavior(_ t: SwlType) -> SwlBehavior {
        switch types.kind(t) {
        case .nominal:
            let id = types.payload(t)
            if let d = optionalDecl, d.id == id { return .optional }
            if let d = arrayDecl, d.id == id { return .array }
            if let d = dictionaryDecl, d.id == id { return .dictionary }
            if let d = setDecl, d.id == id { return .set }
            if let d = anyHashableDecl, d.id == id { return .anyHashable }
            if t == stringType { return .string }
            if pointerKind(t) != nil { return .pointer }
            return decl(t).kind == .class ? .class : .none
        case .dynamicSelf: return .class
        case .metatype: return .metatype
        case .existentialMetatype: return .existentialMetatype
        case .lvalue: return types.payload(t) == 1 ? .inout : .lvalue
        case .tuple: return types.operandCount(t) == 0 ? .none : types.flags(t).contains(.hasPack) ? .unknown : .tuple
        case .function: return types.flags(t).contains(.hasPack) ? .unknown : .function
        case .existential: return .existential
        case .builtin, .opaque, .reference, .integer, .opened: return .none
        case .param: return .none
        case .member: return hasVariables(t) ? .unknown : .none
        default: return .unknown
        }
    }

    func hasProperSubtypes(_ t: SwlType) -> Bool {
        switch behavior(t) {
        case .none, .string, .lvalue, .inout: return false
        case .array, .set: return hasProperSubtypes(argument(t, 0))
        case .dictionary: return hasProperSubtypes(argument(t, 0)) || hasProperSubtypes(argument(t, 1))
        default: return true
        }
    }
    func hasProperSupertypes(_ t: SwlType) -> Bool {
        switch behavior(t) {
        case .none:
            if types.isTypeParameter(t), let signature { return !signature.superclass(of: t).isNone }
            return false
        case .class: return types.kind(t) == .dynamicSelf || !sema.superclass(of: decl(t)).isNone
        case .anyHashable: return false
        default: return true
        }
    }

    /// Whether two types are the same, up to their arguments if there are variables in them; nil if that can't be said.
    func isLikelyExact(_ a: SwlType, _ b: SwlType) -> Bool? {
        if !hasVariables(a), !hasVariables(b) { return a == b }
        if types.kind(a) == .nominal, !isVariableOrMember(b) { return types.kind(b) == .nominal && types.payload(a) == types.payload(b) }
        return nil
    }

    /// The generic signature of a declaration that isn't opened yet, and which of the two
    /// types is written with its parameters. They are not those of the function that is
    /// being checked, though both may be called `T`.
    struct SwlPattern {
        var signature: SwlSignature?
        var isSource: Bool
        var flipped: SwlPattern { SwlPattern(signature: signature, isSource: !isSource) }
    }

    func superclass(_ t: SwlType) -> SwlType {
        switch types.kind(t) {
        case .nominal: return decl(t).kind == .class ? sema.superclassType(of: t) : .none
        case .dynamicSelf: return types.typeOperand(t, 0)
        case .param, .member, .opaque:
            if types.isTypeParameter(t) { return signature?.superclass(of: t) ?? .none }
            return sema.opaqueSignature(t).map { $0.signature.superclass(of: $0.type) } ?? .none
        case .existential: return sema.superclass(ofExistential: t)
        case .opened: return superclass(types.typeOperand(t, 0))
        default: return .none
        }
    }
    func isSubclass(_ a: SwlType, _ b: SwlType, _ pattern: SwlPattern? = nil) -> Bool {
        var at = a
        while !at.isNone {
            if isLikelyExact(at, b, pattern) == true { return true }
            at = superclass(at)
        }
        return false
    }
    private func isLikelyExact(_ a: SwlType, _ b: SwlType, _ pattern: SwlPattern?) -> Bool? {
        guard let pattern, types.flags(pattern.isSource ? a : b).contains(.hasParam) else { return isLikelyExact(a, b) }
        if types.kind(a) == .nominal, !isVariableOrMember(b), pattern.isSource || !types.isTypeParameter(b) { return types.kind(b) == .nominal && types.payload(a) == types.payload(b) }
        return nil
    }

    /// Whether a value of type `a` can be put into the existential `b`.
    func fits(_ a: SwlType, existential b: SwlType) -> Bool {
        let flags = SwlExistentialFlags(rawValue: types.payload(b))
        if flags.contains(.anyObject), !isClass(a) { return false }
        let superclass = SwlType(id: types.operand(b, 0))
        if !superclass.isNone, !isSubclass(a, superclass) { return false }
        for id in types.existentialProtocols(b) {
            let proto = sema.decls[Int(id)]
            if types.kind(a) == .existential {
                if types.existentialProtocols(a).contains(where: { $0 == id || sema.inherits(sema.decls[Int($0)], from: proto) }) { continue }
                let up = self.superclass(a)
                if !up.isNone, conforms(up, proto) { continue }
                if sema.isSendable(proto) || sema.isInvertible(proto) { continue }
                return false
            }
            if !conforms(a, proto) { return false }
        }
        if let copyable = sema.known(sema.names.Copyable), !flags.contains(.noncopyable), types.kind(a) != .existential, !conforms(a, copyable) { return false }
        return true
    }
    func isClass(_ t: SwlType) -> Bool {
        types.isTypeParameter(t) ? signature?.isClass(t) == true : sema.isClassType(t)
    }

    /// Whether there is anything that keeps `a` from converting to `b`, up to the arguments of
    /// types. With a pattern one of them is the type of a parameter or result of an overload.
    func canConvert(_ a: SwlType, _ b: SwlType, _ pattern: SwlPattern? = nil) -> Bool {
        let isOpen = pattern != nil && types.flags(pattern!.isSource ? a : b).contains(.hasParam)
        if a == b, !isOpen { return true }
        let pattern = isOpen ? pattern : nil
        let isParameterA = isOpen && pattern!.isSource && types.isTypeParameter(a)
        let isParameterB = isOpen && !pattern!.isSource && types.isTypeParameter(b)
        if isParameterA || isParameterB {
            // What it has to conform to is all that says something.
            guard let signature = pattern!.signature else { return true }
            if isParameterB { return isVariableOrMember(a) || signature.protocols(of: b).allSatisfy { couldSupertypeConform(a, $0) } }
            return isVariableOrMember(b) || signature.protocols(of: a).allSatisfy { couldSubtypeConform(b, $0) }
        }
        let ka = behavior(a), kb = behavior(b)
        if ka == .unknown || kb == .unknown { return true }
        if ka == kb {
            switch ka {
            case .none: return isLikelyExact(a, b, pattern) ?? true
            case .class: return isSubclass(a, b, pattern)
            case .array, .set, .optional: return canConvert(argument(a, 0), argument(b, 0), pattern)
            case .dictionary: return canConvert(argument(a, 0), argument(b, 0), pattern) && canConvert(argument(a, 1), argument(b, 1), pattern)
            case .metatype:
                let x = argument(a, 0), y = argument(b, 0)
                if behavior(x) == .class, behavior(y) == .class { return canConvert(x, y, pattern) }
                return isLikelyExact(x, y, pattern) ?? true
            case .function:
                let fa = functionFlags(a), fb = functionFlags(b)
                if fb.contains(.escaping), !fa.contains(.escaping) { return false }
                if fa.contains(.async), !fb.contains(.async) { return false }
                // What throws where nothing may is found when they are matched, as upstream does.
                let ta = throwsType(a), tb = throwsType(b)
                if !ta.isNone, !tb.isNone, !canConvert(ta, tb, pattern) { return false }
                if !canConvert(result(a), result(b), pattern) { return false }
                let x = types.functionParams(a), y = types.functionParams(b)
                if x.count != y.count { return y.count == 1 && types.kind(y[0].type) == .tuple && x.count == types.operandCount(y[0].type) / 2 || y.count == 1 && (isVariableOrMember(y[0].type) || pattern?.isSource == false && types.isTypeParameter(y[0].type)) }
                for (p, q) in zip(x, y) {
                    if p.flags.contains(.inout) != q.flags.contains(.inout) || p.flags.contains(.variadic) != q.flags.contains(.variadic) { return false }
                    if p.flags.contains(.inout) { if isLikelyExact(p.type, q.type, pattern) == false { return false } }
                    else if !canConvert(q.type, p.type, pattern?.flipped) { return false }
                }
                return true
            case .inout, .lvalue: return isLikelyExact(argument(a, 0), argument(b, 0), pattern) ?? true
            case .tuple:
                let x = types.tupleElements(a), y = types.tupleElements(b)
                return x.count == y.count && zip(x, y).allSatisfy { canConvert($0.type, $1.type, pattern) }
            case .existential: return fits(a, existential: b)
            default: return true
            }
        }
        if ka == .lvalue { return kb == .inout ? isLikelyExact(argument(a, 0), argument(b, 0), pattern) ?? true : canConvert(argument(a, 0), b, pattern) }
        if ka == .inout { return kb == .pointer || kb == .optional || kb == .lvalue }
        switch kb {
        case .class: return isSubclass(a, b, pattern)
        case .anyHashable: return true
        case .pointer: return ka == .array || ka == .string
        case .optional: return canConvert(a, argument(b, 0), pattern)
        case .existential:
            // Which conditions its parameters fulfil isn't known.
            if isOpen, pattern!.isSource { return types.existentialProtocols(b).allSatisfy { sema.conformance(of: a, to: sema.decls[Int($0)]) != nil || conforms(a, sema.decls[Int($0)]) } }
            return fits(a, existential: b)
        case .existentialMetatype: return ka == .metatype && fits(argument(a, 0), existential: argument(b, 0))
        default: return false
        }
    }

    /// Whether a type has to conform to a protocol if one that it converts to does: not if
    /// what every such type converts to, like its optional, conforms itself.
    func isTransitive(_ proto: SwlDecl, _ kind: SwlBehavior = .none) -> Bool {
        let key = Int64(proto.id) << 8 | Int64(kind.rawValue)
        if let known = transitiveProtocols[key] { return known }
        var answer = !sema.isInvertible(proto) && !sema.isSendable(proto) && !sema.has(proto, sema.names.marker)
        var others: [SwlDecl?] = kind == .optional ? [anyHashableDecl] : [optionalDecl, anyHashableDecl]
        switch kind {
        case .none, .class, .dictionary, .set, .optional, .anyHashable, .tuple: break
        case .string, .array: others += [sema.known("UnsafePointer"), sema.known("UnsafeRawPointer")]
        case .pointer, .inout: others += ["UnsafePointer", "UnsafeRawPointer", "UnsafeMutablePointer", "UnsafeMutableRawPointer"].map { sema.known($0) }
        case .function, .metatype, .existentialMetatype, .lvalue, .existential, .unknown: answer = false
        }
        if answer { for d in others { if let d, sema.conformances(of: d).entries[proto.id] != nil { answer = false } } }
        transitiveProtocols[key] = answer
        return answer
    }
    /// Whether it conforms if its arguments do.
    private func isDeclaredToConform(_ t: SwlType, _ proto: SwlDecl) -> Bool { conforms(t, proto) || sema.conformance(of: t, to: proto) != nil }

    func couldSupertypeConform(_ t: SwlType, _ proto: SwlDecl) -> Bool {
        let t = isLValue(t) ? argument(t, 0) : t
        return !isTransitive(proto, behavior(t)) || isDeclaredToConform(rvalue(t), proto)
    }
    func couldSubtypeConform(_ t: SwlType, _ proto: SwlDecl) -> Bool {
        if sema.isSendable(proto) { return true }
        switch behavior(t) {
        case .none, .string, .array, .dictionary, .set, .tuple, .inout, .lvalue: return isDeclaredToConform(isInout(t) ? argument(t, 0) : rvalue(t), proto)
        default: return true
        }
    }

    /// The least type that both convert to; `any Any` with `isFar` if there is nothing better,
    /// nil if it can't be said.
    func join(_ a: SwlType, _ b: SwlType, _ isFar: inout Bool) -> SwlType? {
        if a == b { return a }
        let ka = behavior(a), kb = behavior(b)
        if ka == .unknown || kb == .unknown { return nil }
        let any = types.existential([])
        func far() -> SwlType { isFar = true; return any }
        if ka == .optional || kb == .optional {
            let x = object(a) ?? a, y = object(b) ?? b
            return join(x, y, &isFar).map { optional($0) }
        }
        if ka == .existential || kb == .existential {
            if ka == .existential, fits(b, existential: a) { return a }
            if kb == .existential, fits(a, existential: b) { return b }
            return far()
        }
        if ka == .lvalue || ka == .inout || kb == .lvalue || kb == .inout {
            return ka == kb && argument(a, 0) == argument(b, 0) ? a : join(rvalue(a), rvalue(b), &isFar)
        }
        if ka != kb {
            if ka == .anyHashable || kb == .anyHashable {
                guard let hashable = sema.known("Hashable"), conforms(ka == .anyHashable ? b : a, hashable) else { return far() }
                return ka == .anyHashable ? a : b
            }
            if ka == .existentialMetatype, kb == .metatype, fits(argument(b, 0), existential: argument(a, 0)) { return a }
            if kb == .existentialMetatype, ka == .metatype, fits(argument(a, 0), existential: argument(b, 0)) { return b }
            return far()
        }
        switch ka {
        case .class:
            var at = a
            while !at.isNone { if isSubclass(b, at) { return at }; at = superclass(at) }
            return far()
        case .array: return join(argument(a, 0), argument(b, 0), &isFar).map { types.nominal(arrayDecl!, [$0]) }
        case .set: return join(argument(a, 0), argument(b, 0), &isFar).map { types.nominal(setDecl!, [$0]) }
        case .dictionary:
            guard let k = join(argument(a, 0), argument(b, 0), &isFar), let v = join(argument(a, 1), argument(b, 1), &isFar) else { return nil }
            return types.nominal(dictionaryDecl!, [k, v])
        case .tuple:
            let x = types.tupleElements(a), y = types.tupleElements(b)
            guard x.count == y.count else { return far() }
            var out: [(type: SwlType, label: SwlName)] = []
            let hasLabels = x.contains { !$0.label.isEmpty } && y.contains { !$0.label.isEmpty }
            for (p, q) in zip(x, y) {
                guard let t = join(p.type, q.type, &isFar) else { return nil }
                out.append((t, hasLabels ? p.label : .empty))
            }
            return types.tuple(out)
        case .metatype:
            let x = argument(a, 0), y = argument(b, 0)
            func isCovariant(_ t: SwlType) -> Bool { behavior(t) == .class || types.isTypeParameter(t) || types.kind(t) == .opened || types.kind(t) == .opaque || types.kind(t) == .member }
            guard let t = isCovariant(x) && isCovariant(y) ? join(x, y, &isFar) : far() else { return nil }
            return types.make(types.kind(t) == .existential ? .existentialMetatype : .metatype, 0, [t.id])
        case .function:
            if canConvert(a, b) { return b }
            return canConvert(b, a) ? a : far()
        default: return far()
        }
    }
}
