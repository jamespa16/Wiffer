// Where a protocol's or a class's own type may stand. `Self` in a class is whatever subclass
// it turns out to be, and in a protocol's requirement whatever conforms, so that a type with
// it is only sound in some places. Ports of findGenericParameterReferences
// (swift, lib/Sema/OpenedExistentials.cpp), checkNonFinalClassWitness
// (lib/Sema/TypeCheckProtocol.cpp), getSelfTypeKind (lib/Sema/TypeCheckType.cpp) and
// checkDynamicSelfType (lib/Sema/TypeCheckDeclPrimary.cpp); Apache 2.0 with the Runtime
// Library Exception.

/// Which places a type parameter has in a declaration's type.
struct SwlSelfPlaces: OptionSet {
    let rawValue: UInt8
    static let covariant = SwlSelfPlaces(rawValue: 1)
    static let contravariant = SwlSelfPlaces(rawValue: 2)
    static let invariant = SwlSelfPlaces(rawValue: 4)
    /// The same for its member types.
    static let memberCovariant = SwlSelfPlaces(rawValue: 8)
    static let memberContravariant = SwlSelfPlaces(rawValue: 16)
    static let memberInvariant = SwlSelfPlaces(rawValue: 32)
    /// It is what the declaration gives, itself or in optionals.
    static let result = SwlSelfPlaces(rawValue: 64)
    static let notCovariant: SwlSelfPlaces = [.contravariant, .invariant, .memberContravariant, .memberInvariant]
}

extension SwlSema {
    private enum Place { case covariant, contravariant, invariant
        var flipped: Place { self == .covariant ? .contravariant : self == .contravariant ? .covariant : .invariant }
    }

    /// The places of `me` in what a function, subscript or variable takes and gives. `seen`
    /// is how a type looks from outside, `skipping` a parameter that doesn't count.
    func places(of me: SwlType, in decl: SwlDecl, skipping skipped: Int = -1, _ seen: (SwlType) -> SwlType = { $0 }) -> SwlSelfPlaces {
        var out: SwlSelfPlaces = []
        if !decl.kind.isStorage || decl.kind == .subscript {
            for (i, p) in params(of: decl).enumerated() where i != skipped { out.formUnion(places(of: me, in: seen(p.type), p.flags.contains(.inout) ? .invariant : .contravariant, canBeResult: false)) }
        }
        switch decl.kind {
        case .variable: out.formUnion(places(of: me, in: seen(variableType(of: decl)), .covariant, canBeResult: true))
        case .function, .subscript: out.formUnion(places(of: me, in: seen(resultType(of: decl)), .covariant, canBeResult: true))
        case .initializer: out.insert(.result)
        default: break
        }
        return out
    }
    private func places(of me: SwlType, in type: SwlType, _ place: Place, canBeResult: Bool) -> SwlSelfPlaces {
        var out: SwlSelfPlaces = []
        struct Entry: Hashable { var type: SwlType; var place: Place; var canBeResult: Bool }
        var stack = [Entry(type: type, place: place, canBeResult: canBeResult)], seen: Set<Entry> = []
        while let e = stack.popLast() {
            let t = e.type
            if t.isNone || t.isError || !seen.insert(e).inserted { continue }
            if t == me {
                out.insert(e.canBeResult && e.place == .covariant ? .result : e.place == .covariant ? .covariant : e.place == .contravariant ? .contravariant : .invariant)
                continue
            }
            switch types.kind(t) {
            case .member:
                if types.contains(t, { $0 == me }) { out.insert(e.place == .covariant ? .memberCovariant : e.place == .contravariant ? .memberContravariant : .memberInvariant) }
            case .tuple: for part in types.tupleElements(t) { stack.append(Entry(type: part.type, place: e.place, canBeResult: false)) }
            case .function:
                for p in types.functionParams(t) { stack.append(Entry(type: p.type, place: p.flags.contains(.inout) ? .invariant : e.place.flipped, canBeResult: false)) }
                stack.append(Entry(type: SwlType(id: types.operand(t, 0)), place: e.place, canBeResult: e.canBeResult))
            case .metatype, .existentialMetatype: stack.append(Entry(type: types.typeOperand(t, 0), place: e.place, canBeResult: e.canBeResult))
            case .dynamicSelf: stack.append(Entry(type: types.typeOperand(t, 0), place: e.place, canBeResult: false))
            case .nominal:
                let d = decls[Int(types.payload(t))], count = types.operandCount(t)
                let name = d.module === swift && d.parent?.kind == .module ? types.text(d.name) : ""
                for i in 0..<count {
                    let isOptional = name == "Optional"
                    let keeps = isOptional || name == "Array" || name == "Dictionary" && i == 1
                    stack.append(Entry(type: types.typeOperand(t, i), place: keeps ? e.place : .invariant, canBeResult: isOptional && e.canBeResult))
                }
            // What an opaque type stands for isn't seen, but `some P<T>` and `some C<T>` say it.
            case .opaque:
                let owner = decls[Int(types.payload(t))], index = Int(types.operand(t, 0))
                guard index < owner.opaqueConstraints.count else { continue }
                let args = (1..<max(1, types.operandCount(t))).map { types.typeOperand(t, $0) }
                let constraint = args.isEmpty ? owner.opaqueConstraints[index] : substitute(owner.opaqueConstraints[index], contextParams(of: owner), args)
                if types.kind(constraint) != .existential { stack.append(Entry(type: constraint, place: .invariant, canBeResult: false)); continue }
                for m in types.existentialMembers(constraint) { stack.append(Entry(type: m.type, place: .invariant, canBeResult: false)) }
                stack.append(Entry(type: SwlType(id: types.operand(constraint, 0)), place: .invariant, canBeResult: false))
            default: types.forEachOperand(t) { stack.append(Entry(type: $0, place: .invariant, canBeResult: false)) }
            }
        }
        return out
    }

    // MARK: Witnesses

    /// What a witness has to be beyond matching.
    func check(witness decl: SwlDecl, _ requirement: SwlDecl, _ c: SwlConformance) {
        checkAccess(ofWitness: decl, requirement, c)
        // One of the stdlib's for a program that can't use it is checked with the stdlib.
        if !usability(of: decl).isDisjoint(with: [.unavailable, .unavailableInSwift]), !isUnavailableThere(c.context), !isUnavailable(requirement) {
            report("type '\(shown(selfType(of: c.nominal)))' does not conform to protocol '\(types.text(c.proto.name))': '\(fullName(decl))', which witnesses '\(fullName(requirement))', is unavailable", c.context, id: "conformance")
        }
        guard c.nominal.kind == .class, !c.nominal.modifiers.contains(.final) else { return }
        let me = types.text(c.nominal.name), proto = types.text(c.proto.name)
        // At the witness, if it is written with the conformance.
        func say(_ message: String) { report(message, decl.parent === c.context ? decl : c.context, id: "witness") }
        if decl.kind == .initializer, !decl.modifiers.contains(.required), decl.nominalParent?.kind != .protocol {
            say("initializer requirement '\(fullName(requirement))' can only be satisfied by a 'required' initializer in non-final class '\(me)'")
        }
        let found = places(of: types.param(0, 0), in: requirement)
        if found.contains(.invariant) || found.contains(.covariant) && !found.contains(.result) {
            say("protocol '\(proto)' requirement '\(fullName(requirement))' cannot be satisfied by a non-final class ('\(me)') because it uses 'Self' in a non-parameter, non-result type position")
        } else if found.contains(.result), decl.nominalParent?.kind == .class, decl.kind != .initializer {
            let type = decl.kind == .variable ? variableType(of: decl) : resultType(of: decl)
            if type.isError || types.contains(type, { self.types.kind($0) == .dynamicSelf }) { return }
            say("\(decl.kind == .function ? "method" : decl.kind == .subscript ? "subscript" : "property") '\(fullName(decl))' in non-final class '\(me)' must \(decl.kind == .function ? "return" : "specify type") 'Self' to conform to protocol '\(proto)'")
        } else if !found.contains(.result), let own = signature(of: requirement)?.requirements, own.contains(where: { $0.kind == .sameType && ($0.subject == types.param(0, 0) || $0.type == types.param(0, 0)) }),
                  let mine = signature(of: decl)?.requirements, mine.contains(where: { $0.kind == .sameType && ([$0.subject, $0.type].contains { types.kind($0) == .nominal && decls[Int(types.payload($0))] === c.nominal }) }) {
            say("\(kindName(decl)) '\(fullName(decl))' in non-final class '\(me)' cannot be used to satisfy requirement '\(fullName(requirement))' (in protocol '\(proto)') due to same-type requirement involving 'Self'")
        }
        // One in a protocol's extension gives the same type for a subclass; that is only
        // seen where nothing else depends on the type.
        if decl.nominalParent?.kind == .protocol, decl.kind == .function || decl.kind == .subscript, found.contains(.result), !found.isDisjoint(with: [.memberCovariant, .memberContravariant, .memberInvariant]) {
            report("\(kindName(requirement)) '\(fullName(requirement))' in non-final class '\(me)' cannot be implemented in a protocol extension because it returns 'Self' and has associated type requirements", c.context, id: "witness")
        }
    }

    // MARK: `Self` in a class

    /// `Self` only as what a member of a class gives.
    func checkSelf(in decl: SwlDecl) {
        guard decl.file >= 0, !decl.modifiers.contains(.implicit), !decl.isLocal, let around = decl.kind == .extension ? decl.extended : decl.nominalParent, around.kind == .class else { return }
        let name = types.text(around.name)
        func refuse(in syntax: Syntax?, isParameter: Bool = false) {
            guard let syntax else { return }
            var stack = [syntax]
            while let next = stack.popLast() {
                if let named = next.as(IdentifierTypeSyntax.self), named.name.tokenKind == .keyword(.Self), named.moduleSelector == nil {
                    report("covariant 'Self' or 'Self?' can only appear as the type of a property, subscript or method result; did you mean '\(name)'?", named, in: decl, id: "self")
                    continue
                }
                // Inside another type a parameter's is as in a body.
                if isParameter, next.is(FunctionTypeSyntax.self) || (next.as(TupleTypeSyntax.self)?.elements.count ?? 1) > 1 { continue }
                // A default value is an expression.
                if next.is(InitializerClauseSyntax.self) { continue }
                for child in next.children(viewMode: .sourceAccurate) { stack.append(child) }
            }
        }
        func isDynamic(_ type: SwlType) -> Bool { types.contains(type) { self.types.kind($0) == .dynamicSelf } }
        func checkPlace(_ type: SwlType, _ message: String) {
            var plain = type
            if types.kind(type) == .nominal, types.operandCount(type) == 1, decls[Int(types.payload(type))] === known("Optional") { plain = types.typeOperand(type, 0) }
            if types.kind(plain) != .dynamicSelf, isDynamic(type) { report(message, decl, id: "self") }
        }
        switch decl.kind {
        case .function, .initializer:
            let signature = decl.syntax?.as(FunctionDeclSyntax.self)?.signature ?? decl.syntax?.as(InitializerDeclSyntax.self)?.signature
            refuse(in: signature.map { Syntax($0.parameterClause) }, isParameter: true)
            if decl.kind == .function { checkPlace(resultType(of: decl), "covariant 'Self' or 'Self?' can only appear at the top level of method result type") }
        case .subscript:
            refuse(in: decl.syntax?.as(SubscriptDeclSyntax.self).map { Syntax($0.parameterClause) }, isParameter: true)
            let type = resultType(of: decl)
            checkPlace(type, "covariant 'Self' or 'Self?' can only appear at the top level of subscript element type")
            if isDynamic(type), storage(of: decl).write != .immutable { report("mutable subscript cannot have covariant 'Self' type", decl, id: "self") }
        case .variable:
            let type = variableType(of: decl)
            guard isDynamic(type) else { return }
            if isStored(decl) || decl.modifiers.contains(.lazy) { report("stored property cannot have covariant 'Self' type", decl, id: "self") }
            else if storage(of: decl).write != .immutable { report("mutable property cannot have covariant 'Self' type", decl, id: "self") }
            else { checkPlace(type, "covariant 'Self' or 'Self?' can only appear at the top level of property type") }
        case .typealias: refuse(in: decl.typeSyntax.map { Syntax($0) }); refuse(in: decl.genericClause.map { Syntax($0) })
        case .extension: refuse(in: decl.whereClause.map { Syntax($0) })
        default: break
        }
    }
}
