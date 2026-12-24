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
        let system = sema.makeSystem(requirements)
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
            for type in inferenceSources(of: decl, scope) { inferRequirements(from: type, &written) }
        }
        written = desugared(written, decl)
        let defaults = defaultRequirements(for: defaulted, written, inverses)
        return signature(params, desugared(contracted(written + defaults), decl), decl)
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
    private func inferenceSources(of decl: SwlDecl, _ scope: SwlTypeScope) -> [SwlType] {
        var silent = scope
        silent.isSilent = true
        silent.opaqueOwner = decl
        var out: [SwlType] = []
        func add(_ syntax: TypeSyntax) {
            if syntax.is(SomeOrAnyTypeSyntax.self) { return }
            let type = resolveParameter(syntax, silent).type
            if !types.flags(type).isDisjoint(with: [.hasParam, .hasNameMember]) { out.append(type) }
        }
        func thrown(_ syntax: TypeSyntax) {
            let count = out.count
            add(syntax)
            guard out.count > count, let type = out.last, types.isTypeParameter(type) else { return }
            out.append(types.function([], .void, throwing: type, .throwing))
        }
        func add(_ signature: FunctionSignatureSyntax) {
            for p in signature.parameterClause.parameters { add(p.type) }
            if let type = signature.effectSpecifiers?.throwsClause?.type { thrown(type) }
            if let type = signature.returnClause?.type, !hasOpaqueResult(type) { add(type) }
        }
        switch decl.kind {
        case .function: if let f = decl.syntax?.as(FunctionDeclSyntax.self) { add(f.signature) }
        case .initializer: if let f = decl.syntax?.as(InitializerDeclSyntax.self) { add(f.signature) }
        case .subscript:
            if let f = decl.syntax?.as(SubscriptDeclSyntax.self) {
                for p in f.parameterClause.parameters { add(p.type) }
                if !hasOpaqueResult(f.returnClause.type) { add(f.returnClause.type) }
            }
        case .typealias: if let syntax = decl.typeSyntax { add(syntax) }
        default: break
        }
        return out
    }
    private func hasOpaqueResult(_ type: TypeSyntax) -> Bool {
        type.tokens(viewMode: .sourceAccurate).contains { $0.tokenKind == .keyword(.some) }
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
            for requirement in signature.requirements {
                let subject = self.substitute(requirement.subject, params, args)
                let other = requirement.type.isNone ? SwlType.none : self.substitute(requirement.type, params, args)
                if subject.isError || other.isError { continue }
                // Only what is said about parameters.
                if self.types.flags(subject).isDisjoint(with: [.hasParam, .hasNameMember]),
                   other.isNone || self.types.flags(other).isDisjoint(with: [.hasParam, .hasNameMember]) { continue }
                out.append(requirement.with(subject, other))
            }
            return false
        }
    }

    // MARK: Requirements from syntax

    private func addWhere(_ clause: GenericWhereClauseSyntax, _ scope: SwlTypeScope, _ out: inout [SwlRequirement],
                          _ inverses: inout [(subject: SwlType, proto: SwlDecl)]) {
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
                let left = resolve(leftSyntax, scope), right = resolve(rightSyntax, scope)
                if left.isError || right.isError { continue }
                out.append(.same(left, right))
                inferRequirements(from: left, &out)
                inferRequirements(from: right, &out)
            case .conformanceRequirement(let r):
                let left = resolve(r.leftType, scope)
                if left.isError { continue }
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
        let type = resolve(syntax, scope)
        if type.isError { return }
        addConstraint(subject, type, syntax, scope, &out, &inverses)
        inferRequirements(from: type, &out)
    }

    private func addConstraint(_ subject: SwlType, _ type: SwlType, _ syntax: some SyntaxProtocol, _ scope: SwlTypeScope,
                               _ out: inout [SwlRequirement], _ inverses: inout [(subject: SwlType, proto: SwlDecl)]) {
        switch types.kind(type) {
        case .existential:
            let flags = SwlExistentialFlags(rawValue: types.payload(type))
            for id in types.existentialProtocols(type) { out.append(.conforms(subject, decls[Int(id)])) }
            for m in types.existentialMembers(type) {
                // Written in the protocol's Self.
                let assoc = decls[Int(types.payload(m.member))]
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
        written = desugared(written, proto)
        if !isInvertible(proto) { written += defaultRequirements(for: subjects, written, inverses) }
        var out: [SwlRequirement] = []
        for r in written where !out.contains(r) { out.append(r) }
        proto.writtenRequirements = out
        return out
    }

    /// Requirement signatures: what a protocol's witness table has beyond its members.
    /// `base` has the rules from before the group's were added.
    func minimizeRequirements(of group: [SwlDecl], on base: SwlRewriteSystem) {
        let start = ruleWork
        defer { mostMinimizing = max(mostMinimizing, ruleWork - start) }
        for proto in group {
            if ruleWork - start > SwlSema.maxMinimizing || protocolRules.gaveUp { proto.requirementSignature = writtenRequirements(of: proto); continue }
            let me = types.param(0, 0)
            let system = makeSystem([.conforms(me, proto)])
            let written = writtenRequirements(of: proto)
            let list = canonicalRequirements(written, system) {
                (self.protocolSystem(for: group, on: base) { p in
                    p === proto ? written.filter { $0.kind != .sameType }.map { self.byName($0) } : self.writtenRequirements(of: p)
                }, proto)
            }
            var kept = list
            let isPlain = ([proto] + allInheritedProtocols(of: proto)).allSatisfy { saysNoTypes($0) }
            // The largest first: what is left is what the smaller ones can't say.
            for requirement in minimizationOrder(list) {
                let others = kept.filter { $0 != requirement }
                if requirement.kind == .conformance, requirement.subject == me {
                    // Without what it inherits, its other requirements say nothing.
                    if others.contains(where: { $0.kind == .conformance && $0.subject == me && inherits($0.proto!, from: requirement.proto!) }) { kept = others }
                    continue
                }
                if isPlain, requirement.kind == .conformance, isOwn(requirement.subject, proto) {
                    // Only another protocol of the same type can imply it.
                    if others.contains(where: { $0.kind == .conformance && $0.subject == requirement.subject && inherits($0.proto!, from: requirement.proto!) }) { kept = others }
                    continue
                }
                if isTooMuch(start, proto) { break }
                let without = protocolSystem(for: group, on: base) { p in p === proto ? others.map { self.byName($0) } : self.writtenRequirements(of: p) }
                if implies(without, requirement, root: proto) { kept = others }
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
                else if types.flags(r.subject).isDisjoint(with: [.hasNameMember, .hasError]) {
                    report("type '\(shown(r.subject))' does not conform to protocol '\(types.text(r.proto!.name))'", decl)
                }
            case .superclass:
                if let up = asSuperclass(r.subject, of: r.type) { queue.append(.same(up, r.type)) }
            case .layout: continue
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

    /// Where a parameter is a concrete type, other requirements on it are about that
    /// type: dropping them later would change which spelling of others is canonical.
    private func contracted(_ list: [SwlRequirement]) -> [SwlRequirement] {
        var concrete: [SwlType: SwlType] = [:]
        for r in list where r.kind == .sameType && types.kind(r.subject) == .param && !types.isTypeParameter(r.type) {
            if concrete[r.subject] != nil || types.contains(r.type, { $0 == r.subject }) { continue }
            concrete[r.subject] = r.type
        }
        if concrete.isEmpty { return list }
        return list.map { r in
            if r.kind == .sameType, let type = concrete[r.subject], type == r.type { return r }
            let subject = substitute(r.subject) { concrete[$0] }
            let other = r.type.isNone ? r.type : substitute(r.type) { concrete[$0] }
            return subject.isError || other.isError ? r : r.with(subject, other)
        }
    }

    /// The signature with these parameters and requirements.
    func signature(_ params: [SwlType], _ requirements: [SwlRequirement], _ decl: SwlDecl? = nil) -> SwlSignature {
        let key = SwlSignatureKey(params: params, requirements: requirements)
        if let known = signatures[key] { return known }
        let system = makeSystem(requirements)
        if let decl {
            if let conflict = system.conflict {
                report("no type for a generic parameter can be both '\(shown(conflict.0))' and '\(shown(conflict.1))'", decl)
            }
            if system.gaveUp { report("the generic requirements are too complicated", decl) }
        }
        let canonical = canonicalRequirements(requirements, system) {
            (self.makeSystem(requirements.filter { $0.kind != .sameType }.map { self.byName($0) }), nil)
        }
        let minimal = minimized(canonical, decl)
        if openProtocols > 0 { return SwlSignature(self, params, minimal) }
        let minimalKey = SwlSignatureKey(params: params, requirements: minimal)
        let result = signatures[minimalKey] ?? SwlSignature(self, params, minimal, system: minimal == requirements ? system : nil)
        signatures[minimalKey] = result
        signatures[key] = result
        return result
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
    private func canonicalRequirements(_ list: [SwlRequirement], _ system: SwlRewriteSystem,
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
                if !properties(of: system.reduce(term(for: subject)), in: system).concrete.isNone { continue }
                add(r.with(subject, r.type.isNone ? r.type : reduce(r.type, in: system)))
            case .sameType:
                // A side with everything done to it that no same-type requirement does
                // to the whole: `T.Iterator.Element` is `T.Element` anyway.
                for side in [r.subject, r.type] where types.isTypeParameter(side) {
                    var member = reducePrefix(side, in: system)
                    if types.isTypeParameter(member), !plain.gaveUp {
                        let shorter = reduce(member, in: plain, root: root, keepParameter: true)
                        if !shorter.isError, !types.flags(shorter).contains(.hasNameMember) { member = shorter }
                    }
                    if types.isTypeParameter(member) { join(member, reduce(side, in: system, keepParameter: true)) }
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

    private func minimizationOrder(_ list: [SwlRequirement]) -> [SwlRequirement] {
        func rank(_ r: SwlRequirement) -> Int { r.kind == .sameType ? 0 : r.kind == .conformance ? 2 : 1 }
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
            if implies(makeSystem(others.map { byName($0) }), requirement) { kept = others }
        }
        return chained(kept).sorted { compareRequirements($0, $1) < 0 }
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
        if depth > 40 || reduceSteps > 10_000 { return .error }
        return types.transform(type, only: [.hasParam, .hasNameMember]) { t in
            guard self.types.isTypeParameter(t) else { return nil }
            let word = system.reduce(self.term(for: t, root: root))
            if !keepParameter {
                // The shortest part that is concrete: the rest is found on that type.
                for count in 1...word.count {
                    let known = self.properties(of: Array(word[..<count]), in: system).concrete
                    if known.isNone { continue }
                    // `T == [T]` has no end.
                    if self.reducing.contains(where: { $0.type == known && $0.system === system }) { return .error }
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
