// Generic signatures: from what is written to a minimal list of requirements, and
// questions about the parameters.
//
// The list is the one swiftc makes (tools/swallow/oracle compares them): subjects
// are canonical, each requirement is needed, and they are in a fixed order. It is
// what witness tables and generic arguments are laid out by. Whether one is needed
// is tested directly: build a rewrite system without it and ask.

public struct SwlRequirement: Hashable {
    public enum Kind: Int32 { case superclass, layout, conformance, sameType }
    public var kind: Kind
    public var subject: SwlType
    /// `conformance`: the protocol.
    public var proto: SwlDecl? { protoRef?.decl }
    /// `superclass` and `sameType`: the other type.
    public var type = SwlType.none
    private var protoRef: Ref?

    private struct Ref: Hashable {
        var decl: SwlDecl
        static func == (a: Ref, b: Ref) -> Bool { a.decl === b.decl }
        func hash(into hasher: inout Hasher) { hasher.combine(decl.id) }
    }
    private init(_ kind: Kind, _ subject: SwlType, _ type: SwlType, _ proto: SwlDecl?) {
        self.kind = kind; self.subject = subject; self.type = type; protoRef = proto.map { Ref(decl: $0) }
    }
    static func conforms(_ subject: SwlType, _ proto: SwlDecl) -> SwlRequirement { SwlRequirement(.conformance, subject, .none, proto) }
    static func superclass(_ subject: SwlType, _ type: SwlType) -> SwlRequirement { SwlRequirement(.superclass, subject, type, nil) }
    static func anyObject(_ subject: SwlType) -> SwlRequirement { SwlRequirement(.layout, subject, .none, nil) }
    static func same(_ subject: SwlType, _ type: SwlType) -> SwlRequirement { SwlRequirement(.sameType, subject, type, nil) }
    func with(_ subject: SwlType, _ type: SwlType) -> SwlRequirement { SwlRequirement(kind, subject, type, proto) }
}

struct SwlSignatureKey: Hashable {
    var params: [SwlType]
    var requirements: [SwlRequirement]
}

public final class SwlSignature {
    /// Outermost first.
    public let params: [SwlType]
    /// Minimal, in canonical order. `T: Copyable` and `T: Escapable` are written out.
    public let requirements: [SwlRequirement]
    unowned(unsafe) let sema: SwlSema
    private var system: SwlRewriteSystem?
    private var isBuilding = false
    private var reduced: [SwlType: SwlType] = [:]

    init(_ sema: SwlSema, _ params: [SwlType], _ requirements: [SwlRequirement], system: SwlRewriteSystem? = nil) {
        self.sema = sema
        self.params = params
        self.requirements = requirements
        self.system = system
    }

    var rules: SwlRewriteSystem {
        if let system { return system }
        let system = sema.makeSystem(sema.named(requirements))
        self.system = system
        return system
    }

    /// The canonical form of a type: the same for all types that are equal here, and
    /// concrete if it is known to be. An associated type that doesn't exist is an error.
    public func reduce(_ type: SwlType) -> SwlType {
        if sema.types.flags(type).isDisjoint(with: [.hasParam, .hasNameMember]) { return type }
        if let known = reduced[type] { return known }
        let result = sema.reduce(type, in: rules)
        reduced[type] = result
        return result
    }

    /// What a type parameter conforms to, inherited protocols included.
    public func protocols(of type: SwlType) -> [SwlDecl] {
        sema.protocols(of: rules.reduce(sema.term(for: reduce(type))), in: rules)
    }
    func properties(of type: SwlType) -> SwlProperties {
        sema.properties(of: rules.reduce(sema.term(for: reduce(type))), in: rules)
    }
    public func superclass(of type: SwlType) -> SwlType {
        let type = properties(of: type).superclass
        return type.isNone ? type : reduce(type)
    }
    /// It is a class: by an `AnyObject` or superclass requirement.
    public func isClass(_ type: SwlType) -> Bool {
        let known = properties(of: type)
        return known.anyObject || !known.superclass.isNone
    }
    public func conforms(_ type: SwlType, to proto: SwlDecl) -> Bool {
        sema.implies(rules, .conforms(type, proto))
    }
}

/// A type parameter that is `type` and has to conform to `proto` or inherit from
/// `superclass`; with neither it has to be a class. Without `type` the subject is a type.
/// If `type` is an error the parameter would be a type that contains itself.
struct SwlClash {
    var subject: SwlType
    var type: SwlType
    unowned(unsafe) var proto: SwlDecl?
    var superclass: SwlType
}

extension SwlSema {
    // MARK: Signatures of declarations

    /// What is known about the generic parameters in scope in a declaration; nil if
    /// there are none.
    public func signature(of decl: SwlDecl) -> SwlSignature? {
        if decl.signatureState == .done { return decl.signature }
        if decl.kind == .module { return nil }
        if decl.signatureState == .running {
            // `extension Foo where Bar: P`, with Bar found through Foo's own members.
            return decl.parent.flatMap { signature(of: $0) }
        }
        decl.signatureState = .running
        decl.signature = enter(decl, nil) { self.makeSignature(of: decl) }
        guard openProtocols == 0 else {
            decl.signatureState = .none
            return decl.signature
        }
        decl.signatureState = .done
        return decl.signature
    }

    private func makeSignature(of decl: SwlDecl) -> SwlSignature? {
        if decl.kind == .accessor, let storage = decl.storage { return signature(of: storage) }
        if decl.kind == .protocol {
            ensureRules(for: decl)
            return signature([types.param(0, 0)], [.conforms(types.param(0, 0), decl)])
        }
        let outer = decl.parent.flatMap { signature(of: $0) }
        let own = decl.kind == .extension ? [] : genericParams(of: decl)
        if decl.kind != .extension, own.isEmpty, decl.whereClause == nil { return outer }
        let scope = SwlTypeScope(decl: decl, stage: .structural)

        var written: [SwlRequirement] = []
        var params = outer?.params ?? []
        var defaulted: [SwlType] = []
        var inverses: [(subject: SwlType, proto: SwlDecl)] = []
        if decl.kind == .extension {
            guard let nominal = decl.extended, let base = signature(of: nominal) else { return nil }
            params = base.params
            defaulted = params.filter { !types.isInteger(param: $0) }
            written = base.requirements
            if let syntax = decl.typeSyntax { written += extensionRequirements(syntax, decl, nominal) }
        } else {
            written = outer?.requirements ?? []
            for param in own {
                let me = type(of: param)
                params.append(me)
                if param.modifiers.contains(.value) { continue }
                defaulted.append(me)
                if let syntax = param.syntax?.as(GenericParameterSyntax.self)?.inheritedType {
                    constrain(me, syntax, scope, &written, &inverses)
                } else if let some = param.syntax?.as(SomeOrAnyTypeSyntax.self) {
                    constrain(me, some.constraint, scope, &written, &inverses)
                }
            }
        }
        if params.isEmpty { return nil }
        if let clause = decl.whereClause { addWhere(clause, scope, &written, &inverses) }
        if !own.isEmpty || decl.whereClause != nil {
            for type in inferenceSources(of: decl, scope, &written) { inferRequirements(from: type, &written) }
        }
        for i in inverses { suppressions.append((i.subject, i.proto, decl)) }
        written = desugared(written, decl)
        let defaults = defaultRequirements(for: defaulted, written, inverses)
        return signature(params, desugared(contracted(desugared(written + defaults, decl)), decl), decl)
    }

    /// `extension Array<Int>` and `extension [Int]` say what the parameters are.
    private func extensionRequirements(_ syntax: TypeSyntax, _ decl: SwlDecl, _ nominal: SwlDecl) -> [SwlRequirement] {
        if contextParams(of: nominal).isEmpty || nominal.kind == .protocol { return protocolExtensionRequirements(syntax, decl, nominal) }
        // Only written arguments, or a typealias that has some, add anything.
        let type = resolve(syntax, SwlTypeScope(decl: decl, stage: .structural, isClause: true, allowsUnbound: true, isSilent: true))
        guard types.kind(type) == .nominal else { return [] }
        if types.payload(type) != nominal.id { return aliasRequirements(syntax, decl, nominal) }
        let params = contextParams(of: nominal)
        guard types.operandCount(type) == params.count else { return [] }
        var out: [SwlRequirement] = []
        for (i, param) in params.enumerated() {
            let arg = types.typeOperand(type, i), me = self.type(of: param)
            if arg != me { out.append(types.isTypeParameter(arg) ? .same(me, arg) : .same(me, arg)) }
        }
        return out
    }

    /// `extension Few` where `typealias Few<T: Collection> = Many<T>`: what the
    /// typealias asks of its parameters holds in the extension.
    private func aliasRequirements(_ syntax: TypeSyntax, _ decl: SwlDecl, _ nominal: SwlDecl) -> [SwlRequirement] {
        guard let name = syntax.as(IdentifierTypeSyntax.self)?.name, let alias = decl.parent.flatMap({ lookupType(self.name(name), from: $0) })?.decl,
              alias.kind == .typealias, !genericParams(of: alias).isEmpty, let signature = signature(of: alias) else { return [] }
        let target = underlyingType(of: alias), params = contextParams(of: nominal)
        guard types.kind(target) == .nominal, types.payload(target) == nominal.id, types.operandCount(target) == params.count else { return [] }
        var place: [SwlType: SwlType] = [:]
        for (i, param) in params.enumerated() { place[types.typeOperand(target, i)] = type(of: param) }
        return signature.requirements.map { r in
            r.with(substitute(r.subject) { place[$0] }, r.type.isNone ? r.type : substitute(r.type) { place[$0] })
        }.filter { !$0.subject.isError }
    }

    /// `extension Collection<Int>`
    private func protocolExtensionRequirements(_ syntax: TypeSyntax, _ decl: SwlDecl, _ nominal: SwlDecl) -> [SwlRequirement] {
        guard nominal.kind == .protocol else { return [] }
        let type = resolve(syntax, SwlTypeScope(decl: decl, stage: .structural, isClause: true, isSilent: true))
        guard types.kind(type) == .existential else { return [] }
        return types.existentialMembers(type).map { .same($0.member, $0.type) }
    }

    /// Types whose own requirements a declaration's parameters must meet:
    /// `func f<T>(_: Set<T>)` makes T Hashable.
    private func inferenceSources(of decl: SwlDecl, _ scope: SwlTypeScope, _ asked: inout [SwlRequirement]) -> [SwlType] {
        var silent = scope
        silent.isSilent = true
        silent.opaqueOwner = decl
        var out: [SwlType] = []
        func add(_ syntax: TypeSyntax, _ place: SwlTypePlace? = nil) {
            if syntax.is(SomeOrAnyTypeSyntax.self) { return }
            // `inout Set<T>` can only stand where a parameter does.
            let outer = silent.place
            if let place { silent.place = place }
            defer { silent.place = outer }
            silent.aliases = SwlAliasUses()
            let type = resolveParameter(syntax, silent).type
            inferRequirements(from: silent.aliases!, &asked)
            if !types.flags(type).isDisjoint(with: [.hasParam, .hasNameMember]) { out.append(type) }
        }
        func thrown(_ syntax: TypeSyntax) {
            let count = out.count
            add(syntax)
            guard out.count > count, let type = out.last, types.isTypeParameter(type) else { return }
            out.append(types.function([], .void, throwing: type, .throwing))
        }
        func add(_ signature: FunctionSignatureSyntax) {
            for p in signature.parameterClause.parameters { add(p.type, .parameter) }
            if let type = signature.effectSpecifiers?.throwsClause?.type { thrown(type) }
            if let type = signature.returnClause?.type, !hasOpaqueResult(type) { add(type) }
        }
        switch decl.kind {
        case .function: if let f = decl.syntax?.as(FunctionDeclSyntax.self) { add(f.signature) }
        case .initializer: if let f = decl.syntax?.as(InitializerDeclSyntax.self) { add(f.signature) }
        case .subscript:
            if let f = decl.syntax?.as(SubscriptDeclSyntax.self) {
                for p in f.parameterClause.parameters { add(p.type, .subscriptParameter) }
                if !hasOpaqueResult(f.returnClause.type) { add(f.returnClause.type) }
                for accessor in decl.accessors { if let type = accessor.syntax?.as(AccessorDeclSyntax.self)?.effectSpecifiers?.throwsClause?.type { thrown(type) } }
            }
        default: break  // What a typealias stands for asks nothing of its parameters.
        }
        return out
    }
    private func hasOpaqueResult(_ type: TypeSyntax) -> Bool {
        type.tokens(viewMode: .sourceAccurate).contains { $0.tokenKind == .keyword(.some) }
    }

    /// `Dictionary<K, V>.Element` is only a tuple, and still makes K Hashable.
    private func inferRequirements(from aliases: SwlAliasUses, _ out: inout [SwlRequirement]) {
        for use in aliases.all where use.params.count == use.args.count && !use.args.contains(where: { types.kind($0) == .pack }) {
            guard let signature = signature(of: use.decl) else { continue }
            infer(signature, use.params, use.args, &out)
        }
    }
    private func infer(_ signature: SwlSignature, _ params: [SwlDecl], _ args: [SwlType], _ out: inout [SwlRequirement]) {
        for requirement in signature.requirements {
            let subject = substitute(requirement.subject, params, args)
            let other = requirement.type.isNone ? SwlType.none : substitute(requirement.type, params, args)
            if subject.isError || other.isError { continue }
            // Only what is said about parameters.
            if types.flags(subject).isDisjoint(with: [.hasParam, .hasNameMember]),
               other.isNone || types.flags(other).isDisjoint(with: [.hasParam, .hasNameMember]) { continue }
            out.append(requirement.with(subject, other))
        }
    }

    private func inferRequirements(from type: SwlType, _ out: inout [SwlRequirement]) {
        _ = types.contains(type) { t in
            if self.types.kind(t) == .function, let error = self.known(self.names.Error) {
                // `throws(E)` makes E an Error.
                let thrown = SwlType(id: self.types.operand(t, 1))
                if !thrown.isNone, self.types.isTypeParameter(thrown) { out.append(.conforms(thrown, error)) }
                return false
            }
            guard self.types.kind(t) == .nominal, !self.types.flags(t).isDisjoint(with: [.hasParam, .hasNameMember]) else { return false }
            let decl = self.decls[Int(self.types.payload(t))]
            guard let signature = self.signature(of: decl) else { return false }
            let params = self.contextParams(of: decl)
            let args = (0..<self.types.operandCount(t)).map { self.types.typeOperand(t, $0) }
            if args.contains(where: { self.types.kind($0) == .pack }) { return false }
            self.infer(signature, params, args, &out)
            return false
        }
    }

    // MARK: Requirements from syntax

    private func addWhere(_ clause: GenericWhereClauseSyntax, _ scope: SwlTypeScope, _ out: inout [SwlRequirement],
                          _ inverses: inout [(subject: SwlType, proto: SwlDecl)]) {
        var scope = scope
        scope.place = .argument
        for requirement in clause.requirements {
            switch requirement.requirement {
            case .sameTypeRequirement(let r):
                guard case .type(let leftSyntax) = r.leftType, case .type(let rightSyntax) = r.rightType else {
                    // `where n == 3` for an integer parameter.
                    var sides: [SwlType] = []
                    func side(_ syntax: Syntax) {
                        if let type = syntax.as(TypeSyntax.self) { sides.append(resolve(type, scope)) }
                        else if let literal = syntax.as(IntegerLiteralExprSyntax.self), let n = swlIntegerValue(literal.literal.text) { sides.append(types.integer(n)) }
                        else { report("expected a type or an integer literal", syntax, in: scope.decl) }
                    }
                    switch r.leftType { case .type(let t): side(Syntax(t)); case .expr(let e): side(Syntax(e)) }
                    switch r.rightType { case .type(let t): side(Syntax(t)); case .expr(let e): side(Syntax(e)) }
                    if sides.count == 2, !sides[0].isError, !sides[1].isError { out.append(.same(sides[0], sides[1])) }
                    continue
                }
                var scope = scope
                scope.aliases = SwlAliasUses()
                let left = resolve(leftSyntax, scope), right = resolve(rightSyntax, scope)
                if left.isError || right.isError { continue }
                if types.isValue(left) != types.isValue(right) {
                    report("cannot constrain value parameter '\(shown(types.isValue(left) ? left : right))' to be type '\(shown(types.isValue(left) ? right : left))'", r, in: scope.decl, id: "generic")
                    continue
                }
                // `T == X<T>` has no end.
                func holds(_ whole: SwlType, _ part: SwlType) -> Bool { types.isTypeParameter(part) && !types.isTypeParameter(whole) && types.contains(whole) { $0 == part } }
                if holds(left, right) || holds(right, left) {
                    report("self-referential generic requirement", r, in: scope.decl, id: "circular")
                    continue
                }
                if types.kind(left) == .dynamicSelf || types.kind(right) == .dynamicSelf {
                    report("a generic parameter can't be the same as a class's 'Self'", r, in: scope.decl, id: "generic")
                    continue
                }
                if scope.decl.kind == .protocol || scope.decl.kind == .associatedType, left == types.param(0, 0) && !types.isTypeParameter(right) || right == types.param(0, 0) && !types.isTypeParameter(left) {
                    report("same-type requirement makes generic parameter 'Self' non-generic", r, in: scope.decl, id: "generic")
                    continue
                }
                out.append(.same(left, right))
                if !infers(scope.decl) { continue }
                inferRequirements(from: scope.aliases!, &out)
                inferRequirements(from: left, &out)
                inferRequirements(from: right, &out)
            case .conformanceRequirement(let r):
                var scope = scope
                scope.aliases = SwlAliasUses()
                let left = resolve(r.leftType, scope)
                if left.isError { continue }
                if types.isValue(left) {
                    report("cannot use type constraint with generic value parameter '\(shown(left))'", r, in: scope.decl, id: "generic")
                    continue
                }
                if infers(scope.decl) {
                    inferRequirements(from: scope.aliases!, &out)
                    inferRequirements(from: left, &out)
                }
                if scope.decl.kind == .associatedType, left == types.param(0, 0) {
                    report("constraint with subject type of 'Self' is not supported; add it to the protocol's inheritance clause", r, in: scope.decl, id: "generic")
                    continue
                }
                constrain(left, r.rightType, scope, &out, &inverses)
            case .layoutRequirement: continue  // @_specialize's `T: _Trivial`
            }
        }
    }

    /// `subject: constraint`
    private func constrain(_ subject: SwlType, _ syntax: TypeSyntax, _ scope: SwlTypeScope, _ out: inout [SwlRequirement],
                           _ inverses: inout [(subject: SwlType, proto: SwlDecl)]) {
        if let not = syntax.as(SuppressedTypeSyntax.self) {
            if let proto = invertible(not.type, from: scope.decl) { inverses.append((subject, proto)) }
            else { report("'\(not.type.trimmedDescription)' cannot be suppressed", not, in: scope.decl) }
            return
        }
        if let all = syntax.as(CompositionTypeSyntax.self) {
            for element in all.elements { constrain(subject, element.type, scope, &out, &inverses) }
            return
        }
        var scope = scope
        scope.aliases = SwlAliasUses()
        let type = resolve(syntax, scope)
        if type.isError { return }
        if types.kind(type) == .existential, !isConstraint(syntax, from: scope.decl) {
            report("type '\(shown(subject))' constrained to non-protocol, non-class type '\(shown(type))'", syntax, in: scope.decl)
            return
        }
        addConstraint(subject, type, syntax, scope, &out, &inverses)
        if !infers(scope.decl) { return }
        inferRequirements(from: scope.aliases!, &out)
        inferRequirements(from: type, &out)
    }
    /// A protocol says itself what its associated types are: `B == Set<A>` needs `A: Hashable`.
    private func infers(_ decl: SwlDecl) -> Bool { decl.kind != .protocol && decl.kind != .associatedType }

    private func addConstraint(_ subject: SwlType, _ type: SwlType, _ syntax: some SyntaxProtocol, _ scope: SwlTypeScope,
                               _ out: inout [SwlRequirement], _ inverses: inout [(subject: SwlType, proto: SwlDecl)]) {
        switch types.kind(type) {
        case .existential:
            let flags = SwlExistentialFlags(rawValue: types.payload(type))
            for id in types.existentialProtocols(type) { out.append(.conforms(subject, decls[Int(id)])) }
            for m in types.existentialMembers(type) {
                // Written in the protocol's Self.
                let assoc = decls[Int(types.payload(m.member))]
                if types.kind(m.type) == .dynamicSelf { report("a generic parameter can't be the same as a class's 'Self'", syntax, in: scope.decl, id: "generic"); continue }
                out.append(.same(types.isTypeParameter(subject) ? types.nameMember(subject, assoc.name) : memberType(assoc, of: subject), m.type))
            }
            let superclass = SwlType(id: types.operand(type, 0))
            if !superclass.isNone { out.append(.superclass(subject, superclass)) }
            if flags.contains(.anyObject) { out.append(.anyObject(subject)) }
            for (flag, name) in [(SwlExistentialFlags.noncopyable, names.Copyable), (.nonescapable, names.Escapable), (.nondeinitable, names.Deinitable)] {
                if flags.contains(flag), let proto = known(name) { inverses.append((subject, proto)) }
            }
        case .nominal where decls[Int(types.payload(type))].kind == .class: out.append(.superclass(subject, type))
        default:
            report("type '\(shown(subject))' constrained to non-protocol, non-class type '\(shown(type))'", syntax, in: scope.decl)
        }
    }

    // MARK: Defaults

    /// `T: Copyable` and `T: Escapable` for the parameters that a declaration adds, and
    /// for the primary associated types of what they conform to, where nothing takes
    /// them away with `~Copyable`.
    private func defaultRequirements(for params: [SwlType], _ written: [SwlRequirement], _ inverses: [(subject: SwlType, proto: SwlDecl)]) -> [SwlRequirement] {
        if params.isEmpty { return [] }
        guard let copyable = known(names.Copyable), let escapable = known(names.Escapable) else { return [] }
        var subjects = params
        var seen = Set(params.map { spelling($0) })
        let roots = Set(params.map { types.rootParam($0) })
        for r in written where r.kind == .conformance && types.isTypeParameter(r.subject) && roots.contains(types.rootParam(r.subject)) {
            for assoc in primaryAssociatedTypes(of: r.proto!) {
                let member = types.nameMember(r.subject, assoc.name)
                if seen.insert(spelling(member)).inserted { subjects.append(member) }
            }
        }
        // `T == U` makes them one subject; `T == Int` leaves nothing to default.
        var stand: [SwlType: SwlType?] = [:]
        for s in subjects { stand[spelling(s)] = .some(spelling(s)) }
        func representative(_ t: SwlType) -> SwlType? {
            var at = t
            while true {
                guard let known = stand[at], let next = known else { return nil }
                if next == at { return at }
                at = next
            }
        }
        for r in written where r.kind == .sameType {
            let a = spelling(r.subject), b = spelling(r.type)
            let hasA = stand[a] != nil, hasB = stand[b] != nil
            if !hasA && !hasB { continue }
            if hasA && hasB {
                if a == b { continue }
                let smaller = compareTypes(a, b) < 0 ? a : b
                guard let end = representative(smaller) else { stand[smaller == a ? b : a] = .some(nil); continue }
                stand[smaller == a ? b : a] = .some(end)
            } else {
                let other = hasA ? r.type : r.subject
                if types.isTypeParameter(other) || other.isError { continue }
                if let end = representative(hasA ? a : b) { stand[end] = .some(nil) }
            }
        }
        var taken: [SwlType: Set<Int32>] = [:]
        for inverse in inverses {
            if let end = representative(spelling(inverse.subject)) { taken[end, default: []].insert(inverse.proto.id) }
        }
        var out: [SwlRequirement] = []
        for subject in subjects {
            let key = spelling(subject)
            guard let known = stand[key], known == key else { continue }
            let gone = taken[key] ?? []
            if !gone.contains(copyable.id) { out.append(.conforms(subject, copyable)) }
            else if let deinitable = self.known(names.Deinitable), !gone.contains(deinitable.id) { out.append(.conforms(subject, deinitable)) }
            if !gone.contains(escapable.id) { out.append(.conforms(subject, escapable)) }
        }
        return out
    }

    /// A type parameter by names alone, so that differently resolved ones compare equal.
    private func spelling(_ type: SwlType) -> SwlType {
        guard types.kind(type) == .member || types.kind(type) == .nameMember else { return type }
        let name = types.kind(type) == .member ? decls[Int(types.payload(type))].name : SwlName(id: types.payload(type))
        return types.nameMember(spelling(types.typeOperand(type, 0)), name)
    }

    // MARK: Protocols

    /// A protocol's requirements as written, with the defaults, about its `Self`.
    func writtenRequirements(of proto: SwlDecl) -> [SwlRequirement] {
        if proto.hasWrittenRequirements { return proto.writtenRequirements }
        proto.hasWrittenRequirements = true
        _ = genericParams(of: proto)
        let me = types.param(0, 0)
        let scope = SwlTypeScope(decl: proto, stage: .structural)
        var written: [SwlRequirement] = []
        var inverses: [(subject: SwlType, proto: SwlDecl)] = []
        _ = allInheritedProtocols(of: proto)
        let clause = proto.inheritsTooMany ? [] : inherited(by: proto)
        for p in protocols(in: clause) { written.append(.conforms(me, p)) }
        for entry in clause {
            if let not = entry.suppressed { inverses.append((me, not)); continue }
            var rest: [SwlRequirement] = []
            addConstraint(me, entry.type, entry.syntax, scope, &rest, &inverses)
            written += rest.filter { $0.kind != .conformance }
        }
        for ext in proto.extensions where ext.inheritance != nil {
            for p in protocols(in: inherited(by: ext)) { written.append(.conforms(me, p)) }
        }
        if let clause = proto.whereClause { addWhere(clause, scope, &written, &inverses) }
        if proto.inheritsTooMany { written.removeAll { $0.kind == .conformance && $0.subject == me } }
        var subjects = [me]
        for assoc in proto.members where assoc.kind == .associatedType {
            let member = types.member(me, anchor(of: assoc))
            subjects.append(member)
            for entry in inherited(by: assoc) {
                if let not = entry.suppressed { inverses.append((member, not)); continue }
                addConstraint(member, entry.type, entry.syntax, scope, &written, &inverses)
                inferRequirements(from: entry.type, &written)
            }
            if let clause = assoc.whereClause { addWhere(clause, SwlTypeScope(decl: assoc, stage: .structural), &written, &inverses) }
        }
        for i in inverses { suppressions.append((i.subject, i.proto, proto)) }
        written = desugared(written, proto)
        if !isInvertible(proto) { written += defaultRequirements(for: subjects, written, inverses) }
        if written.contains(where: { $0.kind == .superclass || $0.kind == .sameType && !types.isTypeParameter($0.type) }) { written = desugared(contracted(written), proto) }
        var out: [SwlRequirement] = []
        for r in written where !out.contains(r) { out.append(r) }
        proto.writtenRequirements = out
        return out
    }

    /// Requirement signatures: what a protocol's witness table has beyond its members.
    /// `base` without what is `hidden` has the rules from before the group's were added.
    func minimizeRequirements(of group: [SwlDecl], on base: SwlRewriteSystem, without hidden: Set<Int32>) {
        let start = ruleWork
        defer { mostMinimizing = max(mostMinimizing, ruleWork - start) }
        for proto in group {
            if ruleWork - start > SwlSema.maxMinimizing || protocolRules.gaveUp { proto.requirementSignature = writtenRequirements(of: proto); continue }
            let me = types.param(0, 0)
            let system = makeSystem([.conforms(me, proto)])
            let written = writtenRequirements(of: proto)
            var list = canonicalRequirements(written, system, isProtocol: true) {
                (self.protocolSystem(for: group, on: base, without: hidden) { p in
                    p === proto ? written.filter { $0.kind != .sameType }.map { self.byName($0) } : self.writtenRequirements(of: p)
                }, proto)
            }
            // `associatedtype A: P where A == Self` in P asks for nothing.
            list.removeAll { $0.kind == .conformance && $0.subject == me && $0.proto === proto }
            /// Something else than a protocol that it inherits can say what Self conforms to.
            let saysSelf = list.contains { ($0.kind == .sameType || $0.kind == .superclass) && $0.subject == me }
            var kept = list
            let isPlain = ([proto] + allInheritedProtocols(of: proto)).allSatisfy { saysNoTypes($0) }
            // The largest first: what is left is what the smaller ones can't say.
            for requirement in minimizationOrder(list) {
                let others = kept.filter { $0 != requirement }
                if requirement.kind == .conformance, requirement.subject == me {
                    // Without what it inherits, its other requirements say nothing.
                    if others.contains(where: { $0.kind == .conformance && $0.subject == me && inherits($0.proto!, from: requirement.proto!) }) { kept = others; continue }
                    if !saysSelf { continue }
                    // An equal type doesn't say these, a superclass does.
                    if requirement.proto!.name == names.Copyable || requirement.proto!.name == names.Escapable, !list.contains(where: { $0.kind == .superclass && $0.subject == me }) { continue }
                }
                if isPlain, requirement.kind == .conformance, isOwn(requirement.subject, proto) {
                    // Only another protocol of the same type can imply it.
                    if others.contains(where: { $0.kind == .conformance && $0.subject == requirement.subject && inherits($0.proto!, from: requirement.proto!) }) { kept = others }
                    continue
                }
                if isTooMuch(start, proto) { break }
                let without = protocolSystem(for: group, on: base, without: hidden) { p in p === proto ? others.map { self.byName($0) } : self.writtenRequirements(of: p) }
                if implies(without, requirement, root: proto) { kept = others }
            }
            shorten(&kept, start, proto, root: proto) { some in
                protocolSystem(for: group, on: base, without: hidden) { p in p === proto ? some.map { self.byName($0) } : self.writtenRequirements(of: p) }
            }
            proto.requirementSignature = chained(kept).sorted { compareRequirements($0, $1) < 0 }
        }
    }

    /// A protocol that says of no type parameter that it is another type, or a class's.
    private func saysNoTypes(_ proto: SwlDecl) -> Bool {
        !writtenRequirements(of: proto).contains { $0.kind == .sameType || $0.kind == .superclass } && !proto.members.contains { $0.kind == .typealias }
    }
    /// `Self.A` where A is the protocol's own, and none that it inherits has such a name.
    private func isOwn(_ type: SwlType, _ proto: SwlDecl) -> Bool {
        guard types.kind(type) == .member, types.typeOperand(type, 0) == types.param(0, 0) else { return false }
        let assoc = decls[Int(types.payload(type))]
        return assoc.parent === proto && !allInheritedProtocols(of: proto).contains { p in p.members.contains { $0.kind == .associatedType && $0.name == assoc.name } }
    }

    /// Whether finding the minimal requirements has to stop: they are too complicated.
    private func isTooMuch(_ start: Int, _ decl: SwlDecl?) -> Bool {
        if ruleWork - start < SwlSema.maxMinimizing { return false }
        if let decl { report("the generic requirements are too complicated", decl, id: "limit") }
        return true
    }

    // MARK: Making a signature

    /// Splits what can be split: requirements on types that aren't parameters.
    func desugared(_ list: [SwlRequirement], _ decl: SwlDecl) -> [SwlRequirement] {
        var out: [SwlRequirement] = []
        var queue = Array(list.reversed())
        var steps = 0
        while let r = queue.popLast() {
            steps += 1
            if steps > 10_000 { break }
            if types.isTypeParameter(r.subject) {
                if r.kind == .sameType, r.type == r.subject { continue }
                out.append(r)
                continue
            }
            switch r.kind {
            case .sameType:
                if types.isTypeParameter(r.type) { out.append(.same(r.type, r.subject)); continue }
                var conflict: (SwlType, SwlType)?
                splitSame(r.subject, r.type, &queue, &conflict)
                if let conflict { report("same-type requirement makes '\(shown(conflict.0))' and '\(shown(conflict.1))' equal, which they are not", decl) }
            case .conformance:
                // Its own requirements remain: `[T]: Equatable` needs `T: Equatable`.
                if r.subject.isError { continue }
                if let conformance = conformance(of: r.subject, to: r.proto!, allowMissing: true) { queue += conditionalRequirements(of: conformance).reversed() }
                else if types.flags(r.subject).contains(.hasNameMember) {
                    // Asked again when the signature is made.
                    clashes[decl.id, default: []].append(SwlClash(subject: r.subject, type: .none, proto: r.proto, superclass: .none))
                } else if types.flags(r.subject).isDisjoint(with: .hasError) {
                    report("type '\(shown(r.subject))' does not conform to protocol '\(types.text(r.proto!.name))'", decl)
                }
            case .superclass:
                if let up = asSuperclass(r.subject, of: r.type) { queue.append(.same(up, r.type)) }
                else if types.flags(r.subject).isDisjoint(with: .hasError) { report("type '\(shown(r.subject))' does not inherit from '\(shown(r.type))'", decl) }
            case .layout:
                if types.flags(r.subject).isDisjoint(with: .hasError), types.kind(r.subject) == .existential || !isClassType(r.subject) {
                    report("type '\(shown(r.subject))' is not a class", decl)
                }
            }
        }
        return out
    }
    private func splitSame(_ a: SwlType, _ b: SwlType, _ queue: inout [SwlRequirement], _ conflict: inout (SwlType, SwlType)?) {
        if a == b || a.isError || b.isError { return }
        if types.isTypeParameter(a) { queue.append(.same(a, b)); return }
        if types.isTypeParameter(b) { queue.append(.same(b, a)); return }
        guard types.kind(a) == types.kind(b), types.payload(a) == types.payload(b), types.operandCount(a) == types.operandCount(b),
              types.operandCount(a) > 0, types.kind(a) != .integer else { conflict = (a, b); return }
        var left: [SwlType] = [], right: [SwlType] = []
        types.forEachOperand(a) { left.append($0) }
        types.forEachOperand(b) { right.append($0) }
        for (x, y) in zip(left, right) { splitSame(x, y, &queue, &conflict) }
    }

    /// What is said of a type parameter that is a concrete type, or that has a superclass, is
    /// said of that type: `T: C, U == T.A` for a typealias A of the class C, and a conformance
    /// that the type has anyway. Only what the list itself says counts, not what a protocol
    /// says. The subjects are type parameters, those of the result needn't be.
    /// (Port of ConcreteContraction.cpp.)
    private func contracted(_ list: [SwlRequirement]) -> [SwlRequirement] {
        var concrete: [SwlType: [SwlType]] = [:], superclasses: [SwlType: [SwlType]] = [:]
        for r in list where r.kind == .superclass || r.kind == .sameType && !types.isTypeParameter(r.type) {
            let key = spelling(r.subject)
            // `T: C<T.A>` would have no end.
            if r.type.isError || types.contains(r.type, { t in
                (self.types.kind(t) == .member || self.types.kind(t) == .nameMember) && self.spelling(self.types.typeOperand(t, 0)) == key
            }) { continue }
            if r.kind == .superclass {
                if !(superclasses[key] ?? []).contains(r.type) { superclasses[key, default: []].append(r.type) }
            } else if !(concrete[key] ?? []).contains(r.type) { concrete[key, default: []].append(r.type) }
        }
        if concrete.isEmpty && superclasses.isEmpty { return list }
        // `T: P, T: C` where P itself asks for C: P is what remains.
        for r in list where r.kind == .conformance {
            let key = spelling(r.subject)
            guard let up = superclasses[key], up.count == 1, conformance(of: up[0], to: r.proto!) != nil, selfSuperclass(of: r.proto!) == up[0] else { continue }
            superclasses[key] = nil
        }
        func only(_ key: SwlType) -> SwlType? {
            if let list = concrete[key], list.count == 1 { return list[0] }
            if let list = superclasses[key], list.count == 1 { return list[0] }
            return nil
        }
        /// What stands for a type parameter, if it is known; itself only as `isBase`.
        func known(_ t: SwlType, isBase: Bool) -> SwlType? {
            if isBase, let type = only(spelling(t)) { return type }
            guard types.kind(t) == .member || types.kind(t) == .nameMember, let base = known(types.typeOperand(t, 0), isBase: true), !types.isTypeParameter(base) else { return nil }
            var out: SwlType?
            if types.kind(t) == .member {
                let assoc = decls[Int(types.payload(t))]
                // A subclass can conform where the class doesn't.
                if let proto = assoc.parent, let ref = conformance(of: base, to: proto) { out = typeWitness(assoc, in: ref) }
            } else { out = memberType(named: SwlName(id: types.payload(t)), of: base, from: nil) }
            return out.map { $0.isError } ?? true ? nil : out
        }
        func inside(_ type: SwlType) -> SwlType { types.transform(type) { self.types.isTypeParameter($0) ? known($0, isBase: false) ?? $0 : nil } }
        /// A member that a protocol has, of what is known.
        func hasResolvedMember(_ type: SwlType) -> Bool {
            types.contains(type) { t in self.types.kind(t) == .member && only(self.spelling(self.types.typeOperand(t, 0))) != nil }
        }
        /// A protocol's associated type and the class's typealias of the same name are both meant.
        func isKept(_ r: SwlRequirement) -> Bool {
            var at = spelling(r.subject)
            while superclasses[at] == nil {
                guard types.kind(at) == .nameMember else { return false }
                at = types.typeOperand(at, 0)
            }
            return !hasResolvedMember(r.subject) && !hasResolvedMember(r.type)
        }
        var out: [SwlRequirement] = []
        for r in list {
            let new: SwlRequirement
            switch r.kind {
            case .sameType, .superclass: new = r.with(known(r.subject, isBase: false) ?? r.subject, inside(r.type))
            case .layout: new = r.with(known(r.subject, isBase: false) ?? r.subject, r.type)
            case .conformance:
                let type = known(r.subject, isBase: true) ?? r.subject
                let conforms = types.isTypeParameter(type) || conformance(of: type, to: r.proto!, allowMissing: concrete[spelling(r.subject)] != nil) != nil
                new = r.with(conforms ? type : known(r.subject, isBase: false) ?? r.subject, r.type)
            }
            out.append(new)
            if r.kind == .sameType, new != r, isKept(r) { out.append(r) }
        }
        return out
    }

    /// What is known to be a concrete type and has other requirements too. Whether the type
    /// meets them can only be asked once all signatures are made.
    private func clashes(_ subjects: [SwlType], in system: SwlRewriteSystem, root: SwlDecl? = nil) -> [SwlClash] {
        if system.gaveUp { return [] }
        var out: [SwlClash] = []
        var seen: Set<SwlType> = [], queue = subjects.map { (type: $0, depth: 0) }, next = 0
        // What came out of the requirements together, like `V.A.A == Int` out of
        // `V.E: D<Int>` where a protocol says `E: D<A.A>`.
        for (_, term) in system.propertyTerms.sorted(by: { $0.key < $1.key }) where !properties(of: term, in: system).concrete.isNone { queue.append((canonicalType(term, in: system), 0)) }
        // Enough for `T: P & Q` where P says something of A.B.C that Q contradicts.
        while next < queue.count, next < 300 {
            let (subject, depth) = queue[next]
            next += 1
            guard types.isTypeParameter(subject), seen.insert(subject).inserted else { continue }
            let word = system.reduce(term(for: subject, root: root)), known = properties(of: word, in: system)
            let protocols = protocols(of: word, in: system).filter { !isInvertible($0) }
            if known.concrete.isNone {
                // One protocol alone was looked at where it is.
                let own = protocols.count < 2 ? [] : protocols.filter { p in !protocols.contains { $0 !== p && inherits($0, from: p) } }
                if own.count > 1, depth < 5 {
                    var names: Set<SwlName> = []
                    for p in protocols { for a in p.members where a.kind == .associatedType && names.insert(a.name).inserted { queue.append((types.member(subject, a), depth + 1)) } }
                }
                continue
            }
            if known.concrete.isError || types.flags(known.concrete).contains(.hasError) { continue }
            sawEndless = false
            let type = reduce(known.concrete, in: system, root: root)
            if type.isError || types.flags(type).contains(.hasError) {
                if sawEndless { out.append(SwlClash(subject: subject, type: .error, proto: nil, superclass: .none)) }
                continue
            }
            for p in protocols { out.append(SwlClash(subject: subject, type: type, proto: p, superclass: .none)) }
            if !known.superclass.isNone { out.append(SwlClash(subject: subject, type: type, proto: nil, superclass: known.superclass)) }
            else if known.anyObject, types.kind(type) == .existential || !isClassType(type) { out.append(SwlClash(subject: subject, type: type, proto: nil, superclass: .none)) }
        }
        return out
    }

    /// `T: Base<T.E>`: then T.E is what the superclass's E is, and so on without an end.
    private func checkRecursive(_ list: [SwlRequirement], in system: SwlRewriteSystem, _ decl: SwlDecl) {
        if system.gaveUp { return }
        for r in list where r.kind == .superclass && types.isTypeParameter(r.subject) && (decl.kind != .protocol || r.subject != types.param(0, 0)) && types.flags(r.type).contains(.hasParam) {
            let word = system.reduce(term(for: r.subject))
            // `T.E` in `Base<T.E>`, not the `T` that it is said with.
            var isInside = false
            _ = types.transform(r.type) { t in
                guard self.types.isTypeParameter(t) else { return nil }
                let part = system.reduce(self.term(for: t))
                if part.count > word.count && part.starts(with: word) { isInside = true }
                return t
            }
            if isInside { report("superclass constraint '\(shown(r.subject))' : '\(shown(r.type))' is recursive", decl, id: "circular") }
        }
    }

    /// `E == Int` and `E: Collection` together.
    func checkClashes(_ decl: SwlDecl) {
        var list = clashes[decl.id] ?? []
        let mine = list.contains { $0.type.isNone } ? signature(of: decl) : nil
        if decl.kind == .protocol, decl.protocolState == .done, !decl.isTooComplicated {
            let me = types.param(0, 0)
            var subjects: [SwlType] = [], names: Set<SwlName> = []
            for p in [decl] + allInheritedProtocols(of: decl) {
                for assoc in p.members where assoc.kind == .associatedType && names.insert(assoc.name).inserted { subjects.append(types.member(me, assoc)) }
            }
            let system = makeSystem([.conforms(me, decl)])
            for r in writtenRequirements(of: decl) where r.kind == .sameType { for side in [r.subject, r.type] where types.isTypeParameter(side) { subjects.append(side) } }
            if !subjects.isEmpty { list = clashes(subjects, in: system) }
            checkRecursive(writtenRequirements(of: decl), in: system, decl)
        }
        for clash in list {
            if clash.type.isNone {
                let type = mine?.reduce(clash.subject) ?? .error
                if type.isError || types.flags(type).contains(.hasError) || satisfies(type, clash.proto!, mine) { continue }
                report("type '\(shown(type))' does not conform to protocol '\(types.text(clash.proto!.name))'", decl)
                return
            }
            if clash.type.isError {
                report("no type for '\(shown(clash.subject))' can meet the requirements: it would contain itself", decl)
                return
            }
            let name = shown(clash.subject), type = shown(clash.type)
            if let proto = clash.proto {
                if conformance(of: clash.type, to: proto, allowMissing: true) != nil { continue }
                report("no type for '\(name)' can satisfy both '\(name) == \(type)' and '\(name) : \(types.text(proto.name))'", decl)
            } else if clash.superclass.isNone {
                report("no type for '\(name)' can satisfy both '\(name) == \(type)' and '\(name) : AnyObject'", decl)
            } else if asSuperclass(clash.type, of: clash.superclass) == nil {
                report("no type for '\(name)' can satisfy both '\(name) == \(type)' and '\(name) : \(shown(clash.superclass))'", decl)
            } else { continue }
            return
        }
    }

    private func reportConflict(_ a: SwlType, _ b: SwlType, _ decl: SwlDecl) {
        report("no type for a generic parameter can be both '\(shown(a))' and '\(shown(b))'", decl)
    }
    /// The signature with these parameters and requirements.
    func signature(_ params: [SwlType], _ requirements: [SwlRequirement], _ decl: SwlDecl? = nil) -> SwlSignature {
        let key = SwlSignatureKey(params: params, requirements: requirements)
        if let known = signatures[key] {
            if let decl, let faults = concreteClashes[key] { clashes[decl.id, default: []] += faults }
            if let decl, let (a, b) = conflicts[key] { reportConflict(a, b, decl) }
            return known
        }
        var requirements = requirements, system = makeSystem(named(requirements))
        if let decl {
            // As often as one conformance leads to the next.
            for _ in 0..<8 {
                let more = conditions(in: system, decl)
                if more.isEmpty { break }
                requirements += more
                system = makeSystem(named(requirements))
            }
            if let (a, b) = system.conflict {
                conflicts[key] = (a, b)
                reportConflict(a, b, decl)
            }
            if system.gaveUp { report("the generic requirements are too complicated", decl) }
            let faults = clashes(requirements.map { $0.subject }, in: system)
            if !faults.isEmpty { concreteClashes[key] = faults; clashes[decl.id, default: []] += faults }
            checkRecursive(requirements, in: system, decl)
        }
        let canonical = canonicalRequirements(requirements, system, isProtocol: false) {
            (self.makeSystem(requirements.filter { $0.kind != .sameType }.map { self.byName($0) }), nil)
        }
        var minimal = minimized(canonical, decl)
        // A typealias of a class that only a protocol names: swiftc forgets it, too.
        if !system.gaveUp, openProtocols == 0 {
            minimal.removeAll { types.flags($0.subject).contains(.hasNameMember) || !$0.type.isNone && types.flags($0.type).contains(.hasNameMember) }
        }
        if openProtocols > 0 { return SwlSignature(self, params, minimal) }
        let minimalKey = SwlSignatureKey(params: params, requirements: minimal)
        let result = signatures[minimalKey] ?? SwlSignature(self, params, minimal, system: minimal == requirements ? system : nil)
        signatures[minimalKey] = result
        signatures[key] = result
        return result
    }

    /// `T.A == [U]`, where A is Equatable, needs `U: Equatable`: what the types that
    /// parameters are equal to ask for to conform as they have to
    /// (PropertyMap::inferConditionalRequirements).
    private func conditions(in system: SwlRewriteSystem, _ decl: SwlDecl) -> [SwlRequirement] {
        if system.gaveUp { return [] }
        var out: [SwlRequirement] = []
        for (_, term) in system.propertyTerms.sorted(by: { $0.key < $1.key }) {
            var type = properties(of: term, in: system).concrete
            // `T.A == [U.B]` is written with names, which the system knows by now.
            if !type.isNone, types.flags(type).contains(.hasNameMember) { type = reduce(type, in: system) }
            if type.isNone || !types.flags(type).contains(.hasParam) || !types.flags(type).isDisjoint(with: [.hasError, .hasNameMember]) { continue }
            for proto in protocols(of: term, in: system) where !isInvertible(proto) {
                guard let conformance = conformance(of: type, to: proto, allowMissing: true) else { continue }
                out += conditionalRequirements(of: conformance)
            }
        }
        if out.isEmpty { return out }
        // What doesn't conform is reported with the types' own requirements.
        var seen: Set<SwlRequirement> = []
        return desugared(out, decl).filter { types.isTypeParameter($0.subject) && !implies(system, $0) && seen.insert($0).inserted }
    }

    func makeSystem(_ requirements: [SwlRequirement]) -> SwlRewriteSystem {
        for r in requirements { if let proto = r.proto { ensureRules(for: proto) } }
        let system = SwlRewriteSystem(base: protocolRules)
        if requirements.contains(where: { $0.proto?.isTooComplicated == true }) {
            system.gaveUp = true
            system.isComplete = true
            return system
        }
        var work: [Work] = []
        for r in requirements { lower(r, root: nil, &work, &system.conflict) }
        complete(system, work, isProtocol: false)
        return system
    }

    /// The requirements with canonical subjects, one for each fact, not all needed.
    /// `plainSystem` makes one that lacks the same-type requirements.
    private func canonicalRequirements(_ list: [SwlRequirement], _ system: SwlRewriteSystem, isProtocol: Bool,
                                       _ plainSystem: () -> (system: SwlRewriteSystem, root: SwlDecl?)) -> [SwlRequirement] {
        let (plain, root) = list.contains { $0.kind == .sameType } ? plainSystem() : (system, nil)
        var out: [SwlRequirement] = []
        var seen: Set<SwlRequirement> = []
        func add(_ r: SwlRequirement) { if seen.insert(r).inserted { out.append(r) } }
        /// The types that are made equal, by their canonical form.
        var classes: [(root: SwlType, members: [SwlType])] = []
        func join(_ member: SwlType, _ root: SwlType) {
            if let i = classes.firstIndex(where: { $0.root == root }) {
                if member != root, !classes[i].members.contains(member) { classes[i].members.append(member) }
            } else { classes.append((root, member == root ? [] : [member])) }
        }
        for r in list {
            switch r.kind {
            case .conformance, .layout, .superclass:
                let subject = reduce(r.subject, in: system, keepParameter: true)
                guard types.isTypeParameter(subject) else { continue }
                // `T.Indices: P` where P says that Element is Self makes T.Indices and T.Index equal.
                if r.kind == .conformance, types.kind(r.subject) != .param, r.subject != subject {
                    let member = reducePrefix(r.subject, in: system)
                    if types.isTypeParameter(member), member != subject { join(member, subject) }
                }
                if !properties(of: system.reduce(term(for: subject)), in: system).concrete.isNone { continue }
                add(r.with(subject, r.type.isNone ? r.type : reduce(r.type, in: system)))
            case .sameType:
                // A side with everything done to it that no same-type requirement does
                // to the whole: `T.Iterator.Element` is `T.Element` anyway.
                for written in [r.subject, r.type] where types.isTypeParameter(written) {
                    var side = written
                    // Where a protocol says that `T.E.B` is T.E, that's what is made equal.
                    if !plain.gaveUp, types.kind(written) != .param {
                        let own = reduce(written, in: plain, root: root, keepParameter: true)
                        if types.isTypeParameter(own), types.kind(own) != .param, !types.flags(own).contains(.hasNameMember) { side = own }
                    }
                    var member = reducePrefix(side, in: system)
                    if types.isTypeParameter(member), !plain.gaveUp {
                        let shorter = reduce(member, in: plain, root: root, keepParameter: true)
                        if !shorter.isError, !types.flags(shorter).contains(.hasNameMember) { member = shorter }
                    }
                    if types.isTypeParameter(member) { join(member, reduce(side, in: system, keepParameter: true)) }
                    // `U.A` is U where its protocol says so: that is what is made equal here.
                    if !plain.gaveUp, types.kind(side) != .param {
                        let own = reduce(side, in: plain, root: root, keepParameter: true)
                        if types.kind(own) == .param { join(own, reduce(side, in: system, keepParameter: true)) }
                    }
                }
            }
        }
        // Where a protocol says that Self is `Self.E.B`, `T.E == U.E` says that T is U.
        if !isProtocol, list.contains(where: { $0.kind == .sameType }) {
            var bases: [SwlType] = []
            for r in list {
                for side in [r.subject, r.type] where !side.isNone && types.isTypeParameter(side) {
                    var base = side
                    while types.kind(base) != .param { base = types.typeOperand(base, 0) }
                    if !bases.contains(base) { bases.append(base) }
                }
            }
            for base in bases {
                let whole = reduce(base, in: system, keepParameter: true)
                if types.isTypeParameter(whole), whole != base { join(base, whole) }
            }
        }
        // Where a protocol says that Self is one of its types, that can be what is needed of it:
        // `T: P & Q` is `T: Q, T == T.E` if Q says that E is a P.
        if !isProtocol {
            let subjects = list.filter { $0.kind == .conformance }.map(\.subject)
            for r in list where r.kind == .conformance && subjects.lazy.filter({ $0 == r.subject }).count > 1 {
                for p in [r.proto!] + allInheritedProtocols(of: r.proto!) where p.protocolState == .done {
                    for s in p.requirementSignature where s.kind == .sameType && s.subject == types.param(0, 0) && types.isTypeParameter(s.type) {
                        let side = types.transform(s.type) { $0 == self.types.param(0, 0) ? r.subject : nil }
                        let member = reducePrefix(side, in: system), whole = reduce(r.subject, in: system, keepParameter: true)
                        if types.isTypeParameter(member), member != whole { join(member, whole) }
                    }
                }
            }
        }
        // `U: Base<T>, U: Derived` says what T is, without a same-type requirement; so does
        // `U == Derived<T>, U: Base<Int>`.
        if list.contains(where: { $0.kind == .superclass }) {
            for r in list where (r.kind == .superclass || r.kind == .sameType && !types.isTypeParameter(r.type)) && types.flags(r.type).contains(.hasParam) {
                var sides: [SwlType] = []
                _ = types.contains(r.type) { t in
                    guard self.types.isTypeParameter(t) else { return false }
                    if !sides.contains(t) { sides.append(t) }
                    return false
                }
                for side in sides {
                    let member = reducePrefix(side, in: system), root = reduce(side, in: system, keepParameter: true)
                    if types.isTypeParameter(member), member != root || !properties(of: system.reduce(term(for: root)), in: system).concrete.isNone { join(member, root) }
                }
            }
        }
        for (root, members) in classes {
            let concrete = properties(of: system.reduce(term(for: root)), in: system).concrete
            let all = members.sorted { compareTypes($0, $1) < 0 }
            if concrete.isNone {
                for m in all { add(.same(root, m)) }
            } else {
                let type = reduce(concrete, in: system)
                add(.same(root, type))
                for m in all { add(.same(m, type)) }
            }
        }
        return out
    }

    /// With members by name alone. That `T.Element` is a Sequence's says that T is one,
    /// which a requirement on T has to: a system made to see whether that is needed
    /// must not learn it from the others.
    private func byName(_ r: SwlRequirement) -> SwlRequirement {
        r.with(types.isTypeParameter(r.subject) ? spelling(r.subject) : r.subject, !r.type.isNone && types.isTypeParameter(r.type) ? spelling(r.type) : r.type)
    }

    /// For a signature with equal types: of `T: P & Q, T.A == T` can remain `T: Q, T.A == T`,
    /// and then T.A mustn't be the A of P, which Q's A has to say first.
    func named(_ list: [SwlRequirement]) -> [SwlRequirement] { list.contains { $0.kind == .sameType } ? list.map { byName($0) } : list }

    private func minimizationOrder(_ list: [SwlRequirement]) -> [SwlRequirement] {
        func rank(_ r: SwlRequirement) -> Int { r.kind == .sameType ? 2 : r.kind == .conformance ? 1 : 0 }
        return list.sorted { a, b in
            let ra = rank(a), rb = rank(b)
            return ra != rb ? ra < rb : compareRequirements(a, b) > 0
        }
    }

    /// Takes out what the others imply, and chains equal types: `A == B, B == C`.
    private func minimized(_ list: [SwlRequirement], _ decl: SwlDecl?) -> [SwlRequirement] {
        var kept = list
        let start = ruleWork
        defer { mostMinimizing = max(mostMinimizing, ruleWork - start) }
        let isPlain = !list.contains { $0.kind != .conformance || types.kind($0.subject) != .param }
        for requirement in minimizationOrder(list) {
            let others = kept.filter { $0 != requirement }
            if isPlain || (requirement.kind == .conformance && types.kind(requirement.subject) == .param
                           && !list.contains { $0.kind == .sameType || $0.kind == .superclass }) {
                // Only another protocol of the same parameter can imply it.
                if others.contains(where: { $0.kind == .conformance && $0.subject == requirement.subject && inherits($0.proto!, from: requirement.proto!) }) { kept = others }
                continue
            }
            if isTooMuch(start, decl) { break }
            if implies(makeSystem(independent(others, of: requirement).map { byName($0) }), requirement) { kept = others }
        }
        shorten(&kept, start, decl, root: nil) { makeSystem($0.map { byName($0) }) }
        return chained(kept).sorted { compareRequirements($0, $1) < 0 }
    }

    /// `T == U.Index, U.Indices == U.SubSequence` is `T == U.Element` and the second: the other
    /// side of an equation is as short as the other requirements make it.
    private func shorten(_ kept: inout [SwlRequirement], _ start: Int, _ decl: SwlDecl?, root: SwlDecl?, _ system: ([SwlRequirement]) -> SwlRewriteSystem) {
        guard kept.lazy.filter({ $0.kind == .sameType }).count > 1 else { return }
        for i in kept.indices where kept[i].kind == .sameType && types.kind(kept[i].type) == .member {
            if isTooMuch(start, decl) { return }
            let r = kept[i]
            var others = kept
            others.remove(at: i)
            let shorter = reduce(r.type, in: system(others), root: root, keepParameter: true)
            if types.kind(shorter) == .member, !types.flags(shorter).contains(.hasNameMember), shorter != r.subject, compareTypes(shorter, r.type) < 0 { kept[i] = .same(r.subject, shorter) }
        }
    }

    /// Those that can say that T conforms to P: `T.A: Q` can't if A is only P's, because
    /// it says something only about a T that conforms already.
    private func independent(_ others: [SwlRequirement], of r: SwlRequirement) -> [SwlRequirement] {
        guard r.kind == .conformance else { return others }
        func members(_ o: SwlRequirement) -> [SwlName] {
            var out: [SwlName] = []
            for side in [o.subject, o.type] where !side.isNone {
                _ = types.contains(side) { m in
                    if self.types.kind(m) == .member, self.types.typeOperand(m, 0) == r.subject { out.append(self.decls[Int(self.types.payload(m))].name) }
                    return false
                }
            }
            return out
        }
        var waiting = others.map { (requirement: $0, members: members($0)) }
        if waiting.allSatisfy({ $0.members.isEmpty }) { return others }
        var sure: [SwlRequirement] = []
        while true {
            let known = sure.isEmpty ? [] : { system in self.protocols(of: system.reduce(self.term(for: r.subject)), in: system) }(makeSystem(sure.map { byName($0) }))
            let ready = waiting.filter { w in w.members.allSatisfy { name in known.contains { self.associatedType(name, in: $0) != nil } } }
            if ready.isEmpty { return sure }
            sure += ready.map(\.requirement)
            waiting.removeAll { w in w.members.allSatisfy { name in known.contains { self.associatedType(name, in: $0) != nil } } }
        }
    }

    /// `A == B, A == C` as `A == B, B == C`.
    private func chained(_ list: [SwlRequirement]) -> [SwlRequirement] {
        var out: [SwlRequirement] = []
        var last: [SwlType: SwlType] = [:]
        for r in list.sorted(by: { compareRequirements($0, $1) < 0 }) {
            guard r.kind == .sameType, types.isTypeParameter(r.type) else { out.append(r); continue }
            out.append(.same(last[r.subject] ?? r.subject, r.type))
            last[r.subject] = r.type
        }
        return out
    }

    /// Whether a system already says what a requirement says.
    func implies(_ system: SwlRewriteSystem, _ r: SwlRequirement, root: SwlDecl? = nil) -> Bool {
        guard types.isTypeParameter(r.subject) else {
            if r.kind == .conformance { return conformance(of: r.subject, to: r.proto!, allowMissing: true) != nil }
            return r.kind == .sameType && r.subject == r.type
        }
        if system.gaveUp { return false }
        let word = system.reduce(term(for: r.subject, root: root))
        let known = properties(of: word, in: system)
        switch r.kind {
        case .conformance:
            if system.reduce(word + [symbol(protocol: r.proto!)]) == word { return true }
            let type = known.concrete.isNone ? known.superclass : known.concrete
            if !type.isNone { return conformance(of: type, to: r.proto!, allowMissing: true) != nil }
            return false
        case .layout: return known.anyObject || !known.superclass.isNone
        case .superclass: return !known.superclass.isNone && asSuperclass(known.superclass, of: r.type) != nil
        case .sameType:
            if types.isTypeParameter(r.type) {
                let other = system.reduce(term(for: r.type, root: root))
                if other == word { return true }
                let theirs = properties(of: other, in: system).concrete
                return !theirs.isNone && !known.concrete.isNone && reduce(theirs, in: system, root: root) == reduce(known.concrete, in: system, root: root)
            }
            return !known.concrete.isNone && reduce(known.concrete, in: system, root: root) == reduce(r.type, in: system, root: root)
        }
    }

    // MARK: Canonical types

    /// Replaces each type parameter in a type by its canonical form.
    func reduce(_ type: SwlType, in system: SwlRewriteSystem, root: SwlDecl? = nil, keepParameter: Bool = false, _ depth: Int = 0) -> SwlType {
        if depth == 0, reducing.isEmpty { reduceSteps = 0 }
        reduceSteps += 1
        if depth > 40 || reduceSteps > 10_000 { sawEndless = true; return .error }
        return types.transform(type, only: [.hasParam, .hasNameMember]) { t in
            guard self.types.isTypeParameter(t) else { return nil }
            let word = system.reduce(self.term(for: t, root: root))
            if !keepParameter {
                // The shortest part that is concrete: the rest is found on that type.
                for count in 1...word.count {
                    let known = self.properties(of: Array(word[..<count]), in: system).concrete
                    if known.isNone { continue }
                    // `T == [T]` has no end.
                    if self.reducing.contains(where: { $0.type == known && $0.system === system }) { self.sawEndless = true; return .error }
                    self.reducing.append((known, system))
                    var result = self.reduce(known, in: system, root: root, depth + 1)
                    self.reducing.removeLast()
                    for symbol in word[count...] {
                        let entry = self.rewriteSymbols.entries[Int(symbol)]
                        let name = SwlName(id: entry.kind == .assoc ? entry.b : entry.a)
                        if entry.kind == .assoc, let assoc = self.associatedType(name, in: self.decls[Int(entry.a)]) { result = self.memberType(assoc, of: result) }
                        else { result = self.memberType(named: name, of: result, from: nil) ?? .error }
                    }
                    return self.reduce(result, in: system, root: root, depth + 1)
                }
            }
            return self.canonicalType(word, in: system)
        }
    }

    /// A word as a type, each associated type being the canonical one of its name
    /// among the protocols that what is before it conforms to.
    private func canonicalType(_ word: SwlTerm, in system: SwlRewriteSystem) -> SwlType {
        var type = SwlType.none
        for (i, symbol) in word.enumerated() {
            let entry = rewriteSymbols.entries[Int(symbol)]
            switch entry.kind {
            case .param: type = types.make(.param, entry.a)
            case .proto: if type.isNone { type = types.param(0, 0) }
            case .name: type = types.nameMember(type, SwlName(id: entry.a))
            case .assoc:
                let name = SwlName(id: entry.b)
                var best: SwlDecl?
                func consider(_ proto: SwlDecl) {
                    guard let assoc = proto.memberTable[name]?.first(where: { $0.kind == .associatedType }) else { return }
                    let anchor = anchor(of: assoc)
                    if best == nil || (best !== anchor && compareTypeDecls(anchor.parent!, best!.parent!) < 0) { best = anchor }
                }
                if i == 0 { consider(decls[Int(entry.a)]); for p in allInheritedProtocols(of: decls[Int(entry.a)]) { consider(p) } }
                else { for p in protocols(of: Array(word[..<i]), in: system) { consider(p) } }
                if best == nil { best = associatedType(name, in: decls[Int(entry.a)]).map { anchor(of: $0) } }
                guard let best else { return .error }
                type = types.member(type.isNone ? types.param(0, 0) : type, best)
            }
        }
        return type
    }

    /// Canonical but for its last step: the other side of a `T.A == U.B` rule.
    private func reducePrefix(_ type: SwlType, in system: SwlRewriteSystem) -> SwlType {
        guard types.kind(type) != .param else { return type }
        let base = reduce(types.typeOperand(type, 0), in: system)
        if !types.isTypeParameter(base) { return .error }
        let name = types.kind(type) == .member ? decls[Int(types.payload(type))].name : SwlName(id: types.payload(type))
        var best: SwlDecl?
        for p in protocols(of: system.reduce(term(for: base)), in: system) {
            guard let assoc = p.memberTable[name]?.first(where: { $0.kind == .associatedType }) else { continue }
            let anchor = anchor(of: assoc)
            if best == nil || (best !== anchor && compareTypeDecls(anchor.parent!, best!.parent!) < 0) { best = anchor }
        }
        // A typealias of a protocol is no type of its own.
        return best.map { types.member(base, $0) } ?? .error
    }

    /// The canonical order of type parameters: by parameter, then member by member.
    func compareTypes(_ a: SwlType, _ b: SwlType) -> Int {
        if a == b { return 0 }
        let pa = types.kind(a) == .param, pb = types.kind(b) == .param
        if pa && pb { return types.payload(a) < types.payload(b) ? -1 : 1 }
        if pa != pb { return pa ? -1 : 1 }
        guard types.isTypeParameter(a), types.isTypeParameter(b) else { return a.id < b.id ? -1 : 1 }
        let base = compareTypes(types.typeOperand(a, 0), types.typeOperand(b, 0))
        if base != 0 { return base }
        func name(_ t: SwlType) -> SwlName { types.kind(t) == .member ? decls[Int(types.payload(t))].name : SwlName(id: types.payload(t)) }
        let c = compareText(name(a), name(b))
        if c != 0 { return c }
        guard types.kind(a) == .member, types.kind(b) == .member else { return types.kind(a) == .member ? -1 : 1 }
        return compareTypeDecls(decls[Int(types.payload(a))].parent!, decls[Int(types.payload(b))].parent!)
    }

    func compareRequirements(_ a: SwlRequirement, _ b: SwlRequirement) -> Int {
        let subject = compareTypes(a.subject, b.subject)
        if subject != 0 { return subject }
        if a.kind != b.kind { return a.kind.rawValue < b.kind.rawValue ? -1 : 1 }
        if let p = a.proto, let q = b.proto { return compareTypeDecls(p, q) }
        return a.type == b.type ? 0 : compareTypes(a.type, b.type)
    }
}
