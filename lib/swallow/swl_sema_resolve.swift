// From type syntax to types.
//
// A type is resolved for one of two stages. While a generic signature is being
// built, `T.Element` can't be looked up yet, because what T conforms to is what is
// being found out: such a member stays a name (`nameMember`), and the rewrite
// system finds out what it is. Everywhere else the enclosing declaration's
// signature is known and answers it.

/// Where a type is written, and what it may be.
/// The typealiases that types are written with, and what stands for the parameters
/// around and of each: only the types they stand for remain in a type.
final class SwlAliasUses { var all: [(decl: SwlDecl, params: [SwlDecl], args: [SwlType])] = [] }

struct SwlTypeScope {
    enum Stage { case structural, interface }
    var decl: SwlDecl
    var stage: Stage = .interface
    /// In an inheritance clause: outside the declaration's own members.
    var isClause = false
    /// A type without its generic arguments is allowed, and gets `unbound` set.
    var allowsUnbound = false
    /// `some P` is allowed: the declaration whose result it is.
    var opaqueOwner: SwlDecl?
    /// Nothing is reported.
    var isSilent = false
    /// Where the next type to resolve is written; the types in it are elsewhere again.
    var place = SwlTypePlace.other
    /// In a function type's parameters, where `some P` can't be.
    var isFunctionInput = false
    /// In what a function type gives.
    var isFunctionResult = false
    /// What a class's `Self` can't be named in.
    var noSelf: String?
    /// After `each`.
    var isEach = false
    /// In an expression or a statement: `T` where `T == Int` is known is `Int`.
    var isBody = false
    /// Where what is written may ask something of the parameters around it.
    var aliases: SwlAliasUses?
}

/// Where a type is written, as far as it matters for what may stand there. (TypeResolverContext)
enum SwlTypePlace { case argument, parameter, variadic, subscriptParameter, payload, result, variable, inoutParameter, other }

extension SwlSema {
    // MARK: Generic parameters

    /// The parameters a declaration adds. An extension's are those of its type,
    /// from the outermost in.
    func genericParams(of decl: SwlDecl) -> [SwlDecl] {
        if decl.kind == .extension { return decl.extended.map { contextParams(of: $0) } ?? [] }
        if decl.depthOfParams >= 0 { return decl.genericParams }
        decl.depthOfParams = Int32(decl.parent.map { genericLevels(of: $0) } ?? 0)
        func add(_ name: SwlName, _ syntax: Syntax?, _ modifiers: SwlModifiers) -> SwlDecl {
            let param = makeDecl(.genericParam, name, in: decl, file: decl.file, offset: decl.offset, syntax)
            param.depth = decl.depthOfParams
            param.index = Int32(decl.genericParams.count)
            param.modifiers = modifiers
            decl.genericParams.append(param)
            return param
        }
        if decl.kind == .protocol { _ = add(names.bigSelf, nil, .implicit); return decl.genericParams }
        for param in decl.genericClause?.parameters ?? [] {
            switch param.specifier?.tokenKind {
            case .keyword(.each)?: _ = add(name(param.name), Syntax(param), .pack)
            case .keyword(.let)?: _ = add(name(param.name), Syntax(param), .value)
            default: _ = add(name(param.name), Syntax(param), [])
            }
        }
        // `some P` in a parameter is one more generic parameter.
        for type in opaqueParameterTypes(of: decl) {
            for t in someTypes(in: type) { opaqueParams[t.id] = add(types.name("some"), Syntax(t), .implicit) }
            decl.hasOpaqueParams = true
        }
        return decl.genericParams
    }

    /// `some Sequence<some P>` is two, the outer one first.
    private func someTypes(in outer: SomeOrAnyTypeSyntax) -> [SomeOrAnyTypeSyntax] {
        var out = [outer]
        for token in outer.constraint.tokens(viewMode: .sourceAccurate) where token.tokenKind == .keyword(.some) {
            if let inner = token.parent?.as(SomeOrAnyTypeSyntax.self) { out.append(inner) }
        }
        return out
    }

    private func opaqueParameterTypes(of decl: SwlDecl) -> [SomeOrAnyTypeSyntax] {
        let list: FunctionParameterListSyntax
        if let f = decl.syntax?.as(FunctionDeclSyntax.self) { list = f.signature.parameterClause.parameters }
        else if let f = decl.syntax?.as(InitializerDeclSyntax.self) { list = f.signature.parameterClause.parameters }
        else if let f = decl.syntax?.as(SubscriptDeclSyntax.self), decl.kind == .subscript { list = f.parameterClause.parameters }
        else { return [] }
        final class Finder: SyntaxVisitor {
            var found: [SomeOrAnyTypeSyntax] = []
            init() { super.init(viewMode: .sourceAccurate) }
            override func visit(_ node: SomeOrAnyTypeSyntax) -> SyntaxVisitorContinueKind {
                if node.someOrAnySpecifier.tokenKind == .keyword(.some) { found.append(node); return .skipChildren }
                return .visitChildren
            }
        }
        let finder = Finder()
        for param in list { finder.walk(param.type) }
        return finder.found
    }

    /// How many levels of generic parameters there are inside a declaration.
    func genericLevels(of decl: SwlDecl) -> Int {
        if decl.kind == .extension { return decl.extended.map { genericLevels(of: $0) } ?? 0 }
        let own = genericParams(of: decl)
        return Int(decl.depthOfParams) + (own.isEmpty ? 0 : 1)
    }

    /// All parameters in scope in a declaration, outermost first.
    func contextParams(of decl: SwlDecl) -> [SwlDecl] {
        if decl.kind == .extension { return decl.extended.map { contextParams(of: $0) } ?? [] }
        if decl.kind == .accessor, let storage = decl.storage { return contextParams(of: storage) }
        let own = genericParams(of: decl)
        guard let parent = decl.parent, parent.kind != .module else { return own }
        let outer = contextParams(of: parent)
        return outer.isEmpty ? own : outer + own
    }

    func type(of param: SwlDecl) -> SwlType { types.param(Int(param.depth), Int(param.index), param.modifiers) }

    /// `Array<Element>` inside Array; a protocol's `Self`.
    func selfType(of nominal: SwlDecl) -> SwlType {
        nominal.kind == .protocol ? types.param(0, 0) : types.nominal(nominal, contextParams(of: nominal).map { type(of: $0) })
    }

    /// What a use of the name of a nominal type means outside any generics: for a
    /// protocol, `any P`.
    func declaredType(of nominal: SwlDecl) -> SwlType {
        nominal.kind == .protocol ? types.existential([nominal]) : selfType(of: nominal)
    }

    // MARK: Substitution

    /// Replaces generic parameters. `map` gives a parameter's replacement, or nil to
    /// leave it. Associated types of what becomes concrete are looked up.
    func substitute(_ type: SwlType, _ map: (SwlType) -> SwlType?) -> SwlType {
        types.transform(type, only: [.hasParam, .hasNameMember]) { t in
            switch self.types.kind(t) {
            case .param: return map(t) ?? t
            case .member:
                let base = self.substitute(self.types.typeOperand(t, 0), map)
                let assoc = self.decls[Int(self.types.payload(t))]
                return base == self.types.typeOperand(t, 0) ? t : self.memberType(assoc, of: base)
            case .nameMember:
                let base = self.substitute(self.types.typeOperand(t, 0), map)
                let name = SwlName(id: self.types.payload(t))
                if base == self.types.typeOperand(t, 0) { return t }
                if self.types.isTypeParameter(base) || self.types.kind(base) == .variable { return self.types.nameMember(base, name) }
                return self.memberType(named: name, of: base, from: nil) ?? .error
            case .packExpansion: return self.substitutePackExpansion(t, map)
            case .tuple, .pack, .nominal, .function:
                guard self.types.flags(t).contains(.hasPack) else { return nil }
                return self.spliced(self.types.mapOperands(t) { self.substitute($0, map) })
            default: return nil
            }
        }
    }

    func substitute(_ type: SwlType, _ params: [SwlDecl], _ args: [SwlType]) -> SwlType {
        guard !params.isEmpty, types.flags(type).contains(.hasParam) else { return type }
        return substitute(type) { t in
            for (i, param) in params.enumerated() where i < args.count && self.type(of: param) == t { return args[i] }
            return nil
        }
    }

    /// `repeat P` where its packs become known: a Pack of what P is for each element.
    private func substitutePackExpansion(_ t: SwlType, _ map: (SwlType) -> SwlType?) -> SwlType {
        let pattern = types.typeOperand(t, 0)
        let count = substitute(types.typeOperand(t, 1), map)
        guard types.kind(count) == .pack else {
            return types.make(.packExpansion, 0, [substitute(pattern, map).id, count.id])
        }
        var out: [Int32] = []
        for i in 0..<types.operandCount(count) {
            let element = types.typeOperand(count, i)
            if types.kind(element) == .packExpansion { out.append(element.id); continue }
            out.append(substitute(pattern) { p in
                guard let new = map(p) else { return nil }
                return self.types.kind(new) == .pack && i < self.types.operandCount(new) ? self.types.typeOperand(new, i) : new
            }.id)
        }
        return types.make(.pack, 0, out)
    }

    /// A Pack inside a tuple, a parameter list or a Pack becomes its elements.
    private func spliced(_ t: SwlType) -> SwlType {
        switch types.kind(t) {
        case .tuple:
            guard types.tupleElements(t).contains(where: { types.kind($0.type) == .pack }) else { return t }
            var out: [(type: SwlType, label: SwlName)] = []
            for e in types.tupleElements(t) {
                if types.kind(e.type) == .pack {
                    for i in 0..<types.operandCount(e.type) { out.append((types.typeOperand(e.type, i), i == 0 ? e.label : .empty)) }
                } else { out.append(e) }
            }
            return types.tuple(out)
        case .pack:
            var out: [Int32] = []
            for i in 0..<types.operandCount(t) {
                let e = types.typeOperand(t, i)
                if types.kind(e) == .pack { out += types.allOperands(e) } else { out.append(e.id) }
            }
            return types.make(.pack, 0, out)
        case .function:
            let params = types.functionParams(t)
            guard params.contains(where: { types.kind($0.type) == .pack }) else { return t }
            var out: [SwlParam] = []
            for p in params {
                if types.kind(p.type) == .pack {
                    for i in 0..<types.operandCount(p.type) {
                        out.append(SwlParam(type: types.typeOperand(p.type, i), flags: p.flags, label: i == 0 ? p.label : .empty))
                    }
                } else { out.append(p) }
            }
            return types.function(out, types.typeOperand(t, 0), throwing: SwlType(id: types.operand(t, 1)), SwlFunctionFlags(rawValue: types.payload(t)))
        default: return t
        }
    }

    /// An associated type of a type: a member of a type parameter, or the witness.
    func memberType(_ assoc: SwlDecl, of base: SwlType) -> SwlType {
        switch types.kind(base) {
        case .error: return .error
        case .param, .variable, .nameMember: return member(base, assoc)
        case .member:
            var root = base
            while types.kind(root) == .member { root = types.typeOperand(root, 0) }
            return types.kind(root) == .opaque || types.kind(root) == .opened ? memberOfOpaque(base, assoc) : member(base, assoc)
        default: break
        }
        guard let proto = assoc.parent, let conformance = conformance(of: base, to: proto) else { return .error }
        return typeWitness(assoc, in: conformance)
    }

    /// `base.assoc`, by the associated type that introduced the name.
    func member(_ base: SwlType, _ assoc: SwlDecl) -> SwlType { types.member(base, anchor(of: assoc)) }

    /// The parameters and arguments that replace a context's own when one of its
    /// members is used through `base`.
    func contextSubstitution(of context: SwlDecl, for base: SwlType) -> (params: [SwlDecl], args: [SwlType]) {
        guard let nominal = context.selfNominal else { return ([], []) }
        let params = contextParams(of: nominal)
        if nominal.kind == .protocol { return (params, [base]) }
        var base = base
        while !base.isNone {
            switch types.kind(base) {
            case .nominal:
                let decl = decls[Int(types.payload(base))]
                if decl === nominal { return (params, (0..<types.operandCount(base)).map { types.typeOperand(base, $0) }) }
                // A nested type's outer parameters come first.
                if params.count <= types.operandCount(base), isAncestor(nominal, of: decl) {
                    return (params, (0..<params.count).map { types.typeOperand(base, $0) })
                }
                base = superclassType(of: base)
            case .dynamicSelf, .opened: base = types.typeOperand(base, 0)
            case .existential: base = superclass(ofExistential: base)
            default: return ([], [])
            }
        }
        return ([], [])
    }
    private func isAncestor(_ outer: SwlDecl, of decl: SwlDecl) -> Bool {
        var at = decl.parent
        while let next = at {
            if next.selfNominal === outer { return true }
            at = next.kind == .extension ? next.extended?.parent : next.parent
        }
        return false
    }

    /// The class that a value in an existential has: written, or from `protocol P: C`.
    func superclass(ofExistential t: SwlType) -> SwlType {
        let written = SwlType(id: types.operand(t, 0))
        if !written.isNone { return written }
        for id in types.existentialProtocols(t) {
            let up: SwlType
            if let known = protocolSuperclasses[id] { up = known } else {
                let found = signature(of: decls[Int(id)])?.superclass(of: types.param(0, 0)) ?? .none
                // Of `C<Self.A>` only a superclass that doesn't name Self counts here.
                var outside = types.kind(found) == .nominal ? found : .none
                while !outside.isNone, types.flags(outside).contains(.hasParam) { outside = superclassType(of: outside) }
                up = outside
                protocolSuperclasses[id] = up
            }
            if !up.isNone { return up }
        }
        return .none
    }
    /// The superclass of a class type, with its arguments put in.
    func superclassType(of type: SwlType) -> SwlType {
        guard types.kind(type) == .nominal else { return .none }
        let decl = decls[Int(types.payload(type))]
        let superclass = superclass(of: decl)
        if superclass.isNone { return .none }
        return substitute(superclass, contextParams(of: decl), (0..<types.operandCount(type)).map { types.typeOperand(type, $0) })
    }

    // MARK: Member types by name

    /// `base.name`, for a base that isn't a type parameter.
    func memberType(named name: SwlName, of base: SwlType, from context: SwlDecl?, args: [SwlType]? = nil) -> SwlType? {
        var nominal: SwlDecl
        switch types.kind(base) {
        case .nominal: nominal = decls[Int(types.payload(base))]
        case .dynamicSelf: return memberType(named: name, of: types.typeOperand(base, 0), from: context, args: args)
        case .existential:
            for id in types.existentialProtocols(base) {
                if let found = lookupMemberType(name, in: decls[Int(id)], from: context), found.decl.kind != .associatedType {
                    // Nobody knows what `typealias X = Self` is here.
                    if found.decl.kind == .typealias, found.decl.nominalParent?.kind == .protocol, types.contains(underlyingType(of: found.decl), { $0 == self.types.param(0, 0) }) { continue }
                    return use(found.decl, through: base, in: found.via ?? decls[Int(id)], args: args)
                }
            }
            return nil
        default: return nil
        }
        guard let found = lookupMemberType(name, in: nominal, from: context) else { return nil }
        if found.decl.kind == .associatedType { return memberType(found.decl, of: base) }
        nominal = found.via ?? nominal
        return use(found.decl, through: base, in: nominal, args: args)
    }

    /// A nominal type or typealias that is a member of `context`, reached by `base`.
    /// Nil if it needs generic arguments and has none.
    private func use(_ decl: SwlDecl, through base: SwlType, in context: SwlDecl, args: [SwlType]?) -> SwlType? {
        if decl.kind == .protocol { return args == nil ? types.existential([decl]) : nil }
        let (params, outer) = contextSubstitution(of: context, for: base)
        let own = genericParams(of: decl)
        if !own.isEmpty, args == nil || args!.count != own.count, !own.contains(where: { $0.modifiers.contains(.pack) }) { return nil }
        let all = outer + packed(args ?? [], for: own)
        if decl.kind == .typealias { return substitute(underlyingType(of: decl), params + own, all) }
        // A type nested in a protocol's extension has no generic context of its own.
        return types.nominal(decl, all)
    }

    /// A member type that is known, reached by `base`.
    func memberType(_ decl: SwlDecl, through base: SwlType) -> SwlType? {
        guard let parent = decl.parent else { return nil }
        return use(decl, through: base, in: parent, args: nil)
    }

    /// Generic arguments, with those of a parameter pack put together.
    func packed(_ args: [SwlType], for params: [SwlDecl]) -> [SwlType] {
        guard let at = params.firstIndex(where: { $0.modifiers.contains(.pack) }) else { return args }
        let after = params.count - at - 1
        guard args.count >= at + after else { return args }
        let pack = types.make(.pack, 0, args[at..<(args.count - after)].map(\.id))
        return Array(args[..<at]) + [pack] + Array(args[(args.count - after)...])
    }

    /// `base.name` where the base is a type parameter, given what is known of it.
    func memberType(named name: SwlName, ofParameter base: SwlType, _ signature: SwlSignature?, from context: SwlDecl?) -> SwlType? {
        guard let signature else { return nil }
        let reduced = signature.reduce(base)
        if !types.isTypeParameter(reduced) { return memberType(named: name, of: reduced, from: context) }
        let protocols = signature.protocols(of: reduced)
        var alias: SwlDecl?
        for proto in protocols {
            for decl in proto.memberTable[name] ?? [] {
                if decl.kind == .associatedType { return signature.reduce(member(reduced, decl)) }
                if alias == nil, decl.kind.isType { alias = decl }
            }
        }
        if let alias, let context = alias.parent { return use(alias, through: reduced, in: context, args: nil).map { signature.reduce($0) } }
        let superclass = signature.superclass(of: reduced)
        return superclass.isNone ? nil : memberType(named: name, of: superclass, from: context)
    }

    // MARK: Resolving

    /// The type that syntax means. The recursion follows the syntax, whose height
    /// the front end limits.
    func resolve(_ syntax: TypeSyntax, _ scope: SwlTypeScope) -> SwlType {
        let type = resolveRaw(syntax, scope)
        if types.overflowed {
            types.overflowed = false
            fail("type is nested too deeply", syntax, scope)
        }
        if scope.place != .argument, types.isValue(type), scope.stage == .interface {
            fail("the value '\(shown(type))' cannot be used as a type here", syntax, scope)
            return .error
        }
        // `Copyable` alone says nothing: as a type of values it is `Any`. (What `T: Copyable`
        // names comes through here, too.)
        if ![.argument, .other].contains(scope.place), types.kind(type) == .existential, type != types.existential([]) { return withoutInvertible(type) }
        return scope.isBody && !types.flags(type).isDisjoint(with: .hasParam) ? signature(of: scope.decl)?.reduce(type) ?? type : type
    }

    private func withoutInvertible(_ type: SwlType) -> SwlType {
        let protocols = types.existentialProtocols(type)
        return !protocols.isEmpty && types.operand(type, 0) < 0 && protocols.allSatisfy { isInvertible(decls[Int($0)]) } ? types.existential([], SwlExistentialFlags(rawValue: types.payload(type))) : type
    }

    private func fail(_ message: String, _ node: some SyntaxProtocol, _ scope: SwlTypeScope, id: String = "type") {
        if !scope.isSilent { report(message, node, in: scope.decl, id: id) }
    }

    /// Types are nested as deep as the parser allows. Each form has its own function, not inlined:
    /// all of them in one frame are 3.4 KB for a level.
    private func resolveRaw(_ syntax: TypeSyntax, _ scope: SwlTypeScope) -> SwlType {
        let place = scope.place
        var scope = scope
        scope.place = .other
        switch syntax.as(TypeSyntaxEnum.self) {
        case .identifierType(let t): return resolve(t, scope)
        case .memberType(let t): return resolve(t, scope)
        case .arrayType(let t): return sugar("Array", [t.element], syntax, scope)
        case .dictionaryType(let t): return sugar("Dictionary", [t.key, t.value], syntax, scope)
        case .optionalType(let t): return sugar("Optional", [t.wrappedType], syntax, scope)
        case .implicitlyUnwrappedOptionalType(let t):
            if scope.isFunctionInput || scope.isFunctionResult || ![.parameter, .subscriptParameter, .payload, .result, .variable].contains(place) { fail("using '!' is not allowed here; perhaps '?' was intended?", t, scope) }
            return sugar("Optional", [t.wrappedType], syntax, scope)
        case .inlineArrayType(let t):
            guard let decl = known("InlineArray") else { return .error }
            let count = resolve(argument: t.count, scope)
            let element = resolve(argument: t.element, scope)
            return count.isError || element.isError ? .error : types.nominal(decl, [count, element])
        case .tupleType(let t):
            return resolve(t, scope, place)
        case .functionType(let t): return resolve(t, [], scope)
        case .attributedType(let t):
            scope.place = place
            return resolve(t, scope).type
        case .compositionType(let t): return resolve(t, scope)
        case .someOrAnyType(let t): return resolve(t, scope)
        case .metatypeType(let t): return resolve(t, scope)
        case .suppressedType(let t):
            guard let p = invertible(t.type, from: scope.decl) else {
                fail("'\(t.type.trimmedDescription)' cannot be suppressed", t, scope)
                return .error
            }
            return types.existential([], inverse(p))
        case .packExpansionType(let t):
            let pattern = resolve(t.repetitionPattern, scope)
            if pattern.isError { return .error }
            guard let count = packParam(in: pattern) else { fail("pack expansion has no pack in it", t, scope); return .error }
            return types.make(.packExpansion, 0, [pattern.id, count.id])
        case .packElementType(let t):
            scope.isEach = true
            return resolve(t.pack, scope)
        case .classRestrictionType: return types.existential([], .anyObject)
        case .namedOpaqueReturnType, .missingType:
            fail("type is not supported", syntax, scope)
            return .error
        }
    }

    @inline(never) private func resolve(_ t: TupleTypeSyntax, _ scope: SwlTypeScope, _ place: SwlTypePlace) -> SwlType {
        var scope = scope
        var elements: [(type: SwlType, label: SwlName)] = []
        let isParen = t.elements.count == 1 && t.elements.first!.firstName == nil
        if isParen, place != .other { scope.place = place }
        for e in t.elements {
            if e.ellipsis != nil { fail("variadic parameter cannot appear outside of a function parameter list", e, scope); return .error }
            let type = resolve(e.type, scope)
            if type.isError { return .error }
            if let first = e.firstName, let second = e.secondName { fail(first.tokenKind == .wildcard ? "tuple element cannot have two labels" : "tuple element cannot have two labels: '\(first.text)' and '\(second.text)'", e, scope) }
            elements.append((type, label(e.firstName)))
        }
        if elements.count == 1, !isParen, !elements[0].label.isEmpty { fail("cannot create a single-element tuple with an element label", t, scope) }
        if elements.count > 1, elements.enumerated().contains(where: { i, e in !e.label.isEmpty && elements[..<i].contains { $0.label == e.label } }) { fail("cannot create a tuple with a duplicate element label", t, scope) }
        if elements.count > 1 { for (e, syntax) in zip(elements, t.elements) { note(copyOf: e.type, isParam: false, syntax, scope) } }
        return types.tuple(elements)
    }
    @inline(never) private func resolve(_ t: MetatypeTypeSyntax, _ scope: SwlTypeScope) -> SwlType {
        let base = resolve(t.baseType, scope)
        if base.isError { return .error }
        if t.metatypeSpecifier.tokenKind == .keyword(.Type), types.kind(base) == .existential, isConstraint(t.baseType, from: scope.isClause ? clauseContext(scope.decl) : scope.decl) {
            return types.make(.existentialMetatype, 0, [base.id])
        }
        // `P.Type.Type`: the type of one of those is in it, not of `(any P).Type`.
        if types.kind(base) == .existentialMetatype, t.baseType.is(MetatypeTypeSyntax.self) { fail("'\(t.trimmedDescription)' is not supported", t, scope); return .error }
        if t.metatypeSpecifier.tokenKind != .keyword(.Type), types.kind(base) != .existential { fail("cannot use 'Protocol' with non-protocol type '\(shown(base))'", t, scope); return .error }
        return types.metatype(base)
    }

    /// The first parameter pack in a pattern: the one that gives its length.
    private func packParam(in type: SwlType) -> SwlType? {
        var found: SwlType?
        _ = types.contains(type) { t in
            guard self.types.isPack(t) else { return false }
            if found == nil || self.types.payload(t) < self.types.payload(found!) { found = t }
            return false
        }
        return found
    }

    func inverse(_ proto: SwlDecl) -> SwlExistentialFlags {
        proto.name == names.Copyable ? .noncopyable : proto.name == names.Escapable ? .nonescapable : .nondeinitable
    }

    private func sugar(_ name: String, _ args: [TypeSyntax], _ syntax: TypeSyntax, _ scope: SwlTypeScope) -> SwlType {
        guard let decl = known(name) else { fail("the standard library has no '\(name)'", syntax, scope); return .error }
        var out: [SwlType] = []
        for arg in args {
            let type = resolve(arg, scope)
            if type.isError { return .error }
            out.append(type)
        }
        note(decl, out, syntax, scope)
        return types.nominal(decl, out)
    }
    /// Its requirements are checked at the end: checkGenericUses.
    func note(member ext: SwlDecl, of base: SwlType, _ syntax: some SyntaxProtocol, _ scope: SwlTypeScope) {
        guard !scope.isSilent, scope.stage == .interface, ext.kind == .extension, ext.whereClause != nil, let nominal = ext.extended else { return }
        var at: SwlDecl? = scope.decl
        while let next = at { if next === ext { return }; at = next.parent }
        if nominal.kind == .protocol { return note(ext, [base], syntax, scope) }
        guard types.kind(base) == .nominal, types.payload(base) == nominal.id else { return }
        note(ext, (0..<types.operandCount(base)).map { types.typeOperand(base, $0) }, syntax, scope)
    }
    func saysOwner(_ flags: SwlParamFlags) -> Bool { !flags.isDisjoint(with: [.inout, .owned, .shared, .noImplicitCopy]) }
    func note(copyOf type: SwlType, isParam: Bool, _ syntax: some SyntaxProtocol, _ scope: SwlTypeScope) {
        guard !scope.isSilent, scope.stage == .interface, types.kind(type) == .nominal || types.kind(type) == .existential || types.isTypeParameter(type) else { return }
        if knownCopies.insert(CopyKey(type: type, isParam: isParam, owner: scope.decl.id)).inserted { copyUses.append((type, isParam, scope.decl, Syntax(syntax))) }
    }
    private func note(_ decl: SwlDecl, _ args: [SwlType], _ syntax: some SyntaxProtocol, _ scope: SwlTypeScope) {
        if scope.isSilent { return }
        let use = SwlGenericUse(decl: decl, args: args, owner: scope.decl, syntax: Syntax(syntax))
        if knownUses.insert(use.key).inserted { genericUses.append(use) }
    }

    /// A generic argument: a type, or an integer for a `let n: Int` parameter.
    private func resolve(argument: GenericArgumentSyntax, _ scope: SwlTypeScope) -> SwlType {
        switch argument.argument {
        case .type(let type):
            var scope = scope
            scope.place = .argument
            return resolve(type, scope)
        case .expr(let expr):
            var expr = expr
            var negative = false
            if let prefix = expr.as(PrefixOperatorExprSyntax.self), prefix.operator.text == "-" { negative = true; expr = prefix.expression }
            if let literal = expr.as(IntegerLiteralExprSyntax.self), let value = swlIntegerValue(literal.literal.text) {
                return types.integer(negative ? 0 - value : value)
            }
            fail("expected a type or an integer literal", argument, scope)
            return .error
        }
    }

    func resolve(arguments: GenericArgumentClauseSyntax?, _ scope: SwlTypeScope) -> [SwlType]? {
        guard let arguments else { return nil }
        return arguments.arguments.map { resolve(argument: $0, scope) }
    }

    @inline(never) private func resolve(_ t: IdentifierTypeSyntax, _ scope: SwlTypeScope) -> SwlType {
        let name = self.name(t.name)
        let args = resolve(arguments: t.genericArgumentClause, scope)
        if let args, args.contains(where: \.isError) { return .error }
        if case .wildcard = t.name.tokenKind, scope.allowsUnbound, args == nil { return types.nominal(placeholder) }
        if case .wildcard = t.name.tokenKind { fail("a type placeholder is not allowed here", t, scope); return .error }
        if let selector = t.moduleSelector {
            guard let module = module(named: self.name(selector.moduleName)) else {
                fail("cannot find module '\(selector.moduleName.text)'", t, scope); return .error
            }
            return member(name, ofModule: module, args, t, scope)
        }
        if name == names.bigSelf, t.name.tokenKind == .keyword(.Self) {
            guard let type = contextSelf(scope) else { fail("'Self' is only available in a type", t, scope); return .error }
            if args != nil { fail("cannot specialize 'Self'", t, scope); return .error }
            if let place = scope.noSelf, types.kind(type) == .dynamicSelf { fail("covariant 'Self' type cannot be referenced from a \(place)", t, scope, id: "self"); return .error }
            return type
        }
        if name == names.bigAny, t.name.tokenKind == .keyword(.Any) { return types.existential([]) }
        let start = scope.isClause ? clauseContext(scope.decl) : scope.decl
        if scope.isClause {
            // A clause sees the declaration's own parameters, not its members.
            for param in genericParams(of: scope.decl) where param.name == name { return type(of: param) }
        }
        if let found = lookupType(name, from: start, for: scope.decl), found.decl.kind == .genericParam, found.decl.modifiers.contains(.pack), !scope.isEach {
            fail("type pack '\(types.text(name))' must be referenced with 'each'", t, scope)
            return .error
        }
        guard let found = lookupType(name, from: start, for: scope.decl) else {
            fail("cannot find type '\(types.text(name))' in scope", t, scope, id: "unknownType")
            return .error
        }
        return use(found, args, t, scope)
    }

    /// Where the names in a declaration's clauses are looked up from.
    private func clauseContext(_ decl: SwlDecl) -> SwlDecl {
        switch decl.kind {
        case .extension, .struct, .class, .enum, .protocol: return decl.parent ?? decl
        default: return decl
        }
    }

    /// `Self`: the type itself, or in a class whatever subclass it turns out to be.
    func contextSelf(_ scope: SwlTypeScope) -> SwlType? {
        var at: SwlDecl? = scope.decl
        while let decl = at {
            if let nominal = decl.selfNominal {
                let type = selfType(of: nominal)
                // Where it is a member's type, `Self` in a class is dynamic. A final
                // class's is too: it is only printed as the class.
                if nominal.kind == .class, !scope.isClause { return types.make(.dynamicSelf, 0, [type.id]) }
                return type
            }
            at = decl.parent
        }
        return nil
    }

    func use(_ found: FoundType, _ args: [SwlType]?, _ syntax: some SyntaxProtocol, _ scope: SwlTypeScope) -> SwlType {
        let decl = found.decl
        if decl.kind == .genericParam {
            if args != nil { fail("cannot specialize non-generic type '\(types.text(decl.name))'", syntax, scope); return .error }
            return type(of: decl)
        }
        // What the context's own parameters are where it was found.
        var base = SwlType.none
        if let nominal = found.scope?.selfNominal { base = selfType(of: nominal) }
        if decl.kind == .associatedType {
            if base.isNone { return .error }  // outside a protocol: checkPlace reports it
            if types.isTypeParameter(base) { return reduce(member(base, decl), scope) }
            checkDefault(decl, base, syntax, scope)
            let type = memberType(decl, of: base)
            if type.isError { fail("type '\(shown(base))' has no '\(types.text(decl.name))': its conformance to '\(types.text(decl.parent!.name))' is incomplete", syntax, scope) }
            return type
        }
        let context = found.via ?? found.scope
        // A class's member, seen from a protocol whose types inherit from it.
        if types.isTypeParameter(base), context?.selfNominal?.kind == .class, let scope = found.scope { base = selfSuperclass(of: scope) }
        let (params, outer) = base.isNone || context == nil ? ([], []) : contextSubstitution(of: context!, for: base)
        // One of an extension with conditions, which have to hold here too.
        if !base.isNone, let ext = decl.parent { note(member: ext, of: base, syntax, scope) }
        return use(decl, params, outer, args, syntax, scope)
    }

    /// Two protocols that have nothing to do with each other give an associated type of one name
    /// different defaults. Which one counts depends in swiftc on who asks first: a declaration
    /// that names it, or the check of the conformances once the type's own declarations are done.
    /// After the type that's always the latter, which is what there is here; before that
    /// it has to be written.
    private func checkDefault(_ assoc: SwlDecl, _ base: SwlType, _ syntax: some SyntaxProtocol, _ scope: SwlTypeScope) {
        guard !scope.isBody, !scope.isSilent, types.kind(base) == .nominal else { return }
        let nominal = decls[Int(types.payload(base))]
        guard let whole = nominal.syntax, nominal.file >= 0, scope.decl.file >= 0,
              (scope.decl.file, syntax.position.utf8Offset) < (nominal.file, whole.endPosition.utf8Offset) else { return }
        func written(_ proto: SwlDecl) -> SwlType? {
            guard let own = proto.memberTable[assoc.name]?.first(where: { $0.kind == .associatedType }), own.typeSyntax != nil else { return nil }
            let type = underlyingType(of: own)
            return type.isError ? nil : type
        }
        let all = conformances(of: nominal).list.map { $0.proto }.filter { written($0) != nil }
        for (i, a) in all.enumerated() {
            for b in all[(i + 1)...] where a !== b && written(a) != written(b) && !inherits(a, from: b) && !inherits(b, from: a) {
                fail("'\(types.text(assoc.name))' has different defaults in '\(types.text(a.name))' and '\(types.text(b.name))', and which one counts here is not supported; add a typealias to '\(types.text(nominal.name))'", syntax, scope, id: "associatedType")
                return
            }
        }
    }

    private func use(_ decl: SwlDecl, _ params: [SwlDecl], _ outer: [SwlType], _ args: [SwlType]?, _ syntax: some SyntaxProtocol, _ scope: SwlTypeScope) -> SwlType {
        if isUnavailable(type: decl, from: scope.decl) { fail("'\(types.text(decl.name))' is unavailable", syntax, scope, id: "unavailable") }
        let own = genericParams(of: decl)
        if decl.kind == .protocol {
            guard let args else { return types.existential([decl]) }
            return parameterized(decl, args, syntax, scope)
        }
        var ownArgs: [SwlType] = []
        if own.isEmpty {
            if args != nil {
                // `Foo<T>` where Foo is a typealias of a generic type without arguments.
                if decl.kind == .typealias, let nominal = nominal(namedBy: decl.typeSyntax!, from: decl), genericParams(of: nominal).count == args!.count {
                    return types.nominal(nominal, args!)
                }
                fail("cannot specialize non-generic type '\(types.text(decl.name))'", syntax, scope)
                return .error
            }
        } else if let args {
            ownArgs = packed(args, for: own)
            if ownArgs.count != own.count {
                fail("generic type '\(types.text(decl.name))' specialized with \(args.count < own.count ? "too few" : "too many") type parameters (got \(args.count), but expected \(own.count))", syntax, scope)
                return .error
            }
        } else {
            // Inside the type itself its own arguments are meant.
            var at: SwlDecl? = scope.decl
            var inside = false
            while let next = at {
                if next.selfNominal === decl { inside = true; break }
                at = next.kind == .extension ? next.extended?.parent : next.parent
            }
            if inside, decl.kind.isNominal { return selfType(of: decl) }
            if scope.allowsUnbound { return types.nominal(decl, outer) }
            fail("reference to generic type '\(types.text(decl.name))' requires arguments in <...>", syntax, scope)
            return .error
        }
        if !ownArgs.isEmpty { note(decl, outer + ownArgs, syntax, scope) }
        if decl.kind == .typealias {
            scope.aliases?.all.append((decl, params + own, outer + ownArgs))
            let underlying = underlyingType(of: decl, silently: scope.isSilent)
            if own.isEmpty, !scope.allowsUnbound, types.kind(underlying) == .nominal {
                let target = decls[Int(types.payload(underlying))]
                if types.operandCount(underlying) < contextParams(of: target).count {
                    fail("reference to generic type '\(types.text(decl.name))' requires arguments in <...>", syntax, scope)
                    return .error
                }
            }
            if hidesOpaque(underlying, params + own, outer + ownArgs, syntax, scope) {
                fail("'some' cannot appear in parameter position in '\(types.text(decl.name))'", syntax, scope)
                return .error
            }
            // `A<_>` stands for one type and has the alias's own requirements: it is opened as a whole.
            if scope.allowsUnbound, ownArgs.contains(where: hasPlaceholder) { return types.nominal(decl, outer + ownArgs) }
            return reduce(substitute(underlying, params + own, outer + ownArgs), scope)
        }
        // Local types keep the parameters of the functions around them.
        let expected = contextParams(of: decl).count - own.count
        var all = outer
        if all.count != expected {
            all = expected == 0 ? [] : contextParams(of: decl).prefix(expected).map { type(of: $0) }
        }
        return types.nominal(decl, all + ownArgs)
    }

    private func hasPlaceholder(_ type: SwlType) -> Bool { types.contains(type) { self.types.kind($0) == .nominal && self.types.payload($0) == self.placeholder.id } }
    private func isInSome(_ syntax: Syntax) -> Bool {
        var at = syntax.parent
        while let next = at, !next.is(FunctionParameterSyntax.self), !next.is(CodeBlockItemSyntax.self) {
            if next.is(SomeOrAnyTypeSyntax.self) { return true }
            at = next.parent
        }
        return false
    }
    /// The type of a `some P` of the declaration that `scope` is of.
    private func isOpaque(_ type: SwlType, _ scope: SwlTypeScope) -> Bool {
        switch types.kind(type) {
        case .opaque: return scope.opaqueOwner?.id == types.payload(type)
        case .param: return genericParams(of: scope.decl).contains { $0.modifiers.contains(.implicit) && self.type(of: $0) == type }
        default: return false
        }
    }

    /// What a type parameter is, given the signature around it: nothing is known
    /// while that is being built.
    func reduce(_ type: SwlType, _ scope: SwlTypeScope) -> SwlType {
        guard scope.stage == .interface, !types.flags(type).isDisjoint(with: [.hasMember, .hasNameMember]) else { return type }
        return signature(of: scope.decl)?.reduce(type) ?? type
    }

    private func parameterized(_ proto: SwlDecl, _ args: [SwlType], _ syntax: some SyntaxProtocol, _ scope: SwlTypeScope) -> SwlType {
        let primary = primaryAssociatedTypes(of: proto)
        guard primary.count >= args.count, !args.isEmpty else {
            fail("protocol type '\(types.text(proto.name))' specialized with too many type arguments (got \(args.count), but expected \(primary.count))", syntax, scope)
            return .error
        }
        var members: [(member: SwlType, type: SwlType)] = []
        for (assoc, arg) in zip(primary, args) { members.append((member(types.param(0, 0), assoc), arg)) }
        return types.existential([proto], members: canonical(members))
    }

    func primaryAssociatedTypes(of proto: SwlDecl) -> [SwlDecl] {
        guard let clause = proto.syntax?.as(ProtocolDeclSyntax.self)?.primaryAssociatedTypeClause else { return [] }
        return clause.primaryAssociatedTypes.compactMap { entry in
            let name = self.name(entry.name)
            if let own = proto.memberTable[name]?.first(where: { $0.kind == .associatedType }) { return own }
            for p in allInheritedProtocols(of: proto) {
                if let found = p.memberTable[name]?.first(where: { $0.kind == .associatedType }) { return found }
            }
            return nil
        }
    }

    private func member(_ name: SwlName, ofModule module: SwlDecl, _ args: [SwlType]?, _ syntax: some SyntaxProtocol, _ scope: SwlTypeScope) -> SwlType {
        if module === builtin {
            if let type = builtinType(types.text(name), args ?? []) { return type }
            fail("module 'Builtin' has no type '\(types.text(name))'", syntax, scope)
            return .error
        }
        guard let decl = module.memberTable[name]?.first(where: { $0.kind.isType && isVisible($0, from: scope.decl) }) else {
            fail("no type named '\(types.text(name))' in module '\(types.text(module.name))'", syntax, scope, id: "unknownType")
            return .error
        }
        return use(FoundType(decl: decl), args, syntax, scope)
    }

    @inline(never) private func resolve(_ t: MemberTypeSyntax, _ scope: SwlTypeScope) -> SwlType {
        let name = self.name(t.name)
        let args = resolve(arguments: t.genericArgumentClause, scope)
        if let args, args.contains(where: \.isError) { return .error }
        if let base = t.baseType.as(IdentifierTypeSyntax.self), base.genericArgumentClause == nil, let module = module(named: self.name(base.name)),
           lookupType(self.name(base.name), from: scope.isClause ? clauseContext(scope.decl) : scope.decl, for: scope.decl) == nil {
            return member(name, ofModule: module, args, t, scope)
        }
        let base = resolve(t.baseType, scope)
        if base.isError { return .error }
        if types.isTypeParameter(base) {
            if scope.stage == .structural { return types.nameMember(base, name) }
            if let type = memberType(named: name, ofParameter: base, signature(of: scope.decl), from: scope.decl) {
                return type
            }
        } else if let args, types.kind(base) == .nominal, let proto = lookupMemberType(name, in: decls[Int(types.payload(base))], from: scope.decl)?.decl, proto.kind == .protocol {
            return parameterized(proto, args, t, scope)
        } else if let type = memberType(named: name, of: base, from: scope.decl, args: args) {
            if types.kind(base) == .nominal, args != nil || scope.aliases != nil, let found = lookupMemberType(name, in: decls[Int(types.payload(base))], from: scope.decl)?.decl, let parent = found.parent {
                if found.kind == .associatedType {
                    // What was found for it is as good as a typealias where the conformance is stated.
                    if let c = conformance(of: base, to: parent)?.normal {
                        let (params, outer) = contextSubstitution(of: c.context, for: base)
                        scope.aliases?.all.append((c.context, params, outer))
                    }
                } else if found.kind == .typealias || found.kind.isNominal {
                    let (params, outer) = contextSubstitution(of: parent, for: base), own = genericParams(of: found), mine = packed(args ?? [], for: own)
                    if mine.count == own.count {
                        if !own.isEmpty { note(found, outer + mine, t, scope) }
                        if found.kind == .typealias { scope.aliases?.all.append((found, params + own, outer + mine)) }
                    }
                }
            }
            // `extension S where T == Int { typealias I = ... }`
            if !scope.isSilent, types.kind(base) == .nominal {
                let nominal = decls[Int(types.payload(base))]
                let all = (nominal.memberTable[name] ?? []).filter { $0.kind == .typealias && isVisible($0, from: scope.decl) }
                if all.count > 1, all.contains(where: { underlyingType(of: $0) != underlyingType(of: all[0]) }) { fail("ambiguous type name '\(types.text(name))' in '\(shown(base))'", t, scope) }
                if let found = lookupMemberType(name, in: nominal, from: scope.decl)?.decl {
                    if let ext = found.parent { note(member: ext, of: base, t, scope) }
                    if found.kind == .typealias, types.operandCount(base) > 0, let parent = found.parent {
                        let (params, outer) = contextSubstitution(of: parent, for: base)
                        if hidesOpaque(underlyingType(of: found, silently: true), params, outer, t, scope) {
                            fail("'some' cannot appear in parameter position in '\(types.text(name))'", t, scope)
                            return .error
                        }
                    }
                    if found.kind == .associatedType { checkDefault(found, base, t, scope) }
                }
            }
            return reduce(type, scope)
        }
        fail("'\(types.text(name))' is not a member type of type '\(shown(base))'", t, scope, id: "unknownType")
        return .error
    }

    @inline(never) private func resolve(_ t: CompositionTypeSyntax, _ scope: SwlTypeScope) -> SwlType {
        var parts: [SwlType] = []
        for element in t.elements {
            let type = resolve(element.type, scope)
            if type.isError { return .error }
            parts.append(type)
        }
        guard let type = composition(parts) else { fail("only protocols and a class can be composed with '&'", t, scope); return .error }
        if !scope.isSilent, scope.stage == .interface, !SwlExistentialFlags(rawValue: types.payload(type)).isDisjoint(with: [.noncopyable, .nonescapable]) { mixedCompositions.append((type, scope.decl, Syntax(t))) }
        return type
    }

    /// Whether a type is written as the protocols themselves: `any P.Type` and `P.Type` are
    /// the types of those that conform, `(any P).Type` is the type of `(any P).self`. The
    /// same if a typealias stands for either. `T.Type` where T is `any P` is the second.
    func isConstraint(_ syntax: TypeSyntax, from context: SwlDecl, _ depth: Int = 0) -> Bool {
        if depth > 100 { return false }
        switch syntax.as(TypeSyntaxEnum.self) {
        case .compositionType, .suppressedType, .classRestrictionType: return true
        case .tupleType(let t): return t.elements.count == 1 && isConstraint(t.elements.first!.type, from: context, depth + 1)
        case .attributedType(let t): return isConstraint(t.baseType, from: context, depth + 1)
        case .identifierType(let t):
            if t.name.tokenKind == .keyword(.Any) { return true }
            if t.name.tokenKind == .keyword(.Self) { return false }
            let name = self.name(t.name)
            if let selector = t.moduleSelector { return module(named: self.name(selector.moduleName))?.memberTable[name]?.contains { isConstraint($0, depth + 1) } ?? false }
            return lookupType(name, from: context, for: context).map { isConstraint($0.decl, depth + 1) } ?? false
        case .memberType(let t):
            let name = self.name(t.name)
            if let base = t.baseType.as(IdentifierTypeSyntax.self), let module = module(named: self.name(base.name)), lookupType(self.name(base.name), from: context) == nil {
                return module === builtin || module.memberTable[name]?.contains { isConstraint($0, depth + 1) } ?? false
            }
            return isConstraint(name, memberOf: resolve(t.baseType, SwlTypeScope(decl: context, isSilent: true)), from: context, depth + 1)
        default: return false
        }
    }
    func isConstraint(_ decl: SwlDecl, _ depth: Int = 0) -> Bool {
        decl.kind == .protocol || decl.kind == .typealias && decl.typeSyntax.map { isConstraint($0, from: decl, depth + 1) } ?? false
    }
    func isConstraint(_ name: SwlName, memberOf base: SwlType, from context: SwlDecl, _ depth: Int = 0) -> Bool {
        if types.isTypeParameter(base) {
            return signature(of: context)?.protocols(of: base).contains { lookupMemberType(name, in: $0, from: context).map { isConstraint($0.decl, depth + 1) } ?? false } ?? false
        }
        let base = types.kind(base) == .dynamicSelf ? types.typeOperand(base, 0) : base
        guard types.kind(base) == .nominal else { return false }
        return lookupMemberType(name, in: decls[Int(types.payload(base))], from: context).map { isConstraint($0.decl, depth + 1) } ?? false
    }

    func composition(_ parts: [SwlType]) -> SwlType? {
        var protocols: [SwlDecl] = []
        var flags: SwlExistentialFlags = []
        var superclass = SwlType.none
        var members: [(member: SwlType, type: SwlType)] = []
        for part in parts {
            switch types.kind(part) {
            case .existential:
                for id in types.existentialProtocols(part) where !protocols.contains(where: { $0.id == id }) { protocols.append(decls[Int(id)]) }
                flags.formUnion(SwlExistentialFlags(rawValue: types.payload(part)))
                let other = SwlType(id: types.operand(part, 0))
                if !other.isNone {
                    if !superclass.isNone, superclass != other { return nil }
                    superclass = other
                }
                for m in types.existentialMembers(part) where !members.contains(where: { $0.member == m.member }) { members.append(m) }
            case .nominal where decls[Int(types.payload(part))].kind == .class:
                if !superclass.isNone, superclass != part { return nil }
                superclass = part
            default: return nil
            }
        }
        return types.existential(canonical(protocols), superclass: superclass, flags, members: canonical(members))
    }

    /// Protocols in the order types list them, without those that others inherit.
    func canonical(_ protocols: [SwlDecl]) -> [SwlDecl] {
        var out: [SwlDecl] = []
        for p in protocols where !protocols.contains(where: { $0 !== p && inherits($0, from: p) }) && !out.contains(where: { $0 === p }) { out.append(p) }
        return out.sorted { compareTypeDecls($0, $1) < 0 }
    }
    /// What an existential says of associated types, by their names and then their protocols:
    /// `any A<Int> & B<Int>` is `any B<Int> & A<Int>`.
    func canonical(_ members: [(member: SwlType, type: SwlType)]) -> [(member: SwlType, type: SwlType)] {
        members.sorted { x, y in
            let a = decls[Int(types.payload(x.member))], b = decls[Int(types.payload(y.member))]
            return a.name == b.name ? compareTypeDecls(a, b) < 0 : types.text(a.name) < types.text(b.name)
        }
    }

    /// `FN<some P>` with `typealias FN<T> = (T) -> ()`.
    private func hidesOpaque(_ underlying: SwlType, _ params: [SwlDecl], _ args: [SwlType], _ syntax: some SyntaxProtocol, _ scope: SwlTypeScope) -> Bool {
        guard args.contains(where: { isOpaque($0, scope) }), !isInSome(Syntax(syntax)) else { return false }
        let hidden = zip(params, args).filter { isOpaque($0.1, scope) }.map { type(of: $0.0) }
        return types.contains(underlying) { t in self.types.kind(t) == .function && self.types.functionParams(t).contains { p in self.types.contains(p.type) { hidden.contains($0) } } }
    }

    @inline(never) private func resolve(_ t: SomeOrAnyTypeSyntax, _ scope: SwlTypeScope) -> SwlType {
        if t.someOrAnySpecifier.tokenKind == .keyword(.any) {
            let named = t.constraint.as(MetatypeTypeSyntax.self)?.baseType ?? t.constraint
            if named.is(IdentifierTypeSyntax.self) || named.is(MemberTypeSyntax.self), named.tokens(viewMode: .sourceAccurate).contains(where: { $0.tokenKind == .keyword(.some) }) { fail("'some' types cannot be used in constraints on existential types", t, scope); return .error }
            var inner = t.constraint
            while let tuple = inner.as(TupleTypeSyntax.self), tuple.elements.count == 1, let only = tuple.elements.first, only.firstName == nil { inner = only.type }
            if inner.as(SomeOrAnyTypeSyntax.self)?.someOrAnySpecifier.tokenKind == .keyword(.any) { fail("redundant 'any' in type '\(t.trimmedDescription)'", t, scope); return .error }
            let type = resolve(t.constraint, scope)
            if !type.isError, types.kind(type) != .existential, types.kind(type) != .existentialMetatype { fail("'any' has no effect on \(types.isTypeParameter(type) ? "type parameter" : "concrete type") '\(shown(type))'", t, scope) }
            return types.kind(type) == .existential ? withoutInvertible(type) : type
        }
        if scope.isFunctionInput { fail("'some' cannot appear in parameter position in a function type", t, scope); return .error }
        if t.parent?.as(FunctionParameterSyntax.self)?.ellipsis != nil { fail("'some' types are only permitted in properties, subscripts, and functions", t, scope); return .error }
        if let param = opaqueParams[t.id] { return type(of: param) }
        if let known = opaqueResults[t.id] { return known }
        guard let owner = scope.opaqueOwner else { fail("'some' types are only permitted in parameters, results and variables", t, scope); return .error }
        if owner.parent?.kind == .protocol { fail("'some' type cannot be the return type of a protocol requirement; did you mean to add an associated type?", t, scope); return .error }
        var inner = scope
        inner.opaqueOwner = nil
        let constraint = resolve(t.constraint, inner)
        if constraint.isError { return .error }
        if types.kind(constraint) != .existential, types.kind(constraint) != .nominal || decls[Int(types.payload(constraint))].kind != .class {
            fail("a 'some' type must specify only 'Any', 'AnyObject', protocols, and/or a base class", t, scope)
            return .error
        }
        let index = Int32(owner.opaqueConstraints.count)
        owner.opaqueConstraints.append(constraint)
        let type = types.make(.opaque, owner.id, [index] + contextParams(of: owner).map { self.type(of: $0).id })
        opaqueResults[t.id] = type
        return type
    }

    // MARK: Functions

    @inline(never) private func resolve(_ t: FunctionTypeSyntax, _ flags: SwlFunctionFlags, _ scope: SwlTypeScope) -> SwlType {
        var params: [SwlParam] = []
        var inner = scope
        inner.opaqueOwner = nil
        inner.isFunctionInput = true
        for p in t.parameters {
            inner.place = p.ellipsis == nil ? .parameter : .variadic
            let (type, flags) = resolveParameter(p.type, inner)
            if type.isError { return .error }
            // `(_ x: Int) -> Int`: only the second name is documentation.
            if let label = p.firstName, label.tokenKind != .wildcard { fail("function types cannot have argument labels; use '_' before '\(label.text)'", label, scope) }
            if p.ellipsis == nil, !saysOwner(flags) { note(copyOf: type, isParam: true, p, scope) }
            params.append(SwlParam(type: type, flags: p.ellipsis == nil ? flags : flags.union(.variadic)))
        }
        var flags = flags.union(.escaping)
        var thrown = SwlType.none
        if let clause = t.effectSpecifiers?.throwsClause {
            flags.insert(.throwing)
            if let type = clause.type {
                thrown = resolve(type, inner)
                if thrown.isError { return .error }
                if scope.stage == .interface, !scope.isSilent, thrown != types.anyError, thrown != types.never, types.kind(thrown) != .param || scope.isBody { thrownUses.append((thrown, scope.decl, Syntax(type))) }
            }
        }
        if let async = t.effectSpecifiers?.asyncSpecifier {
            if scope.decl.module !== swift { fail(SwlSema.noConcurrency, async, scope) }
            flags.insert(.async)
        }
        var resultSyntax = t.returnClause.type
        if let attributed = resultSyntax.as(AttributedTypeSyntax.self), specifiers(attributed).contains(.sending) {
            flags.insert(.sendingResult)
            resultSyntax = attributed.baseType
        }
        inner = scope
        inner.place = .result
        inner.isFunctionResult = true
        let result = resolve(resultSyntax, inner)
        if result.isError { return .error }
        return types.function(params, result, throwing: thrown, flags)
    }

    /// A parameter's type, with what `inout` and the attributes in front of it say.
    /// A function in this place doesn't escape unless it says so.
    func resolveParameter(_ syntax: TypeSyntax, _ scope: SwlTypeScope) -> (type: SwlType, flags: SwlParamFlags) {
        var type: SwlType
        var flags: SwlParamFlags = []
        var escaping = false
        var syntax = syntax
        while let tuple = syntax.as(TupleTypeSyntax.self), tuple.elements.count == 1, let only = tuple.elements.first, only.firstName == nil, only.ellipsis == nil { syntax = only.type }
        if let attributed = syntax.as(AttributedTypeSyntax.self) {
            (type, flags) = resolve(attributed, scope)
            escaping = attributed.attributes.contains { $0.as(AttributeSyntax.self)?.attributeName.trimmedDescription == "escaping" }
        } else {
            type = resolve(syntax, scope)
        }
        // Below `inout` it is a variable's type, which can keep it.
        if types.kind(type) == .function, !escaping, !flags.contains(.inout) { type = settingEscaping(type, false) }
        return (type, flags)
    }

    func settingEscaping(_ type: SwlType, _ escaping: Bool) -> SwlType {
        guard types.kind(type) == .function else { return type }
        var flags = SwlFunctionFlags(rawValue: types.payload(type))
        // A C function has no context that could go away.
        if escaping || !flags.isDisjoint(with: [.conventionC, .thin]) { flags.insert(.escaping) } else { flags.remove(.escaping) }
        return types.make(.function, flags.rawValue, types.allOperands(type))
    }

    private func specifiers(_ t: AttributedTypeSyntax) -> SwlParamFlags {
        var flags: SwlParamFlags = []
        for specifier in t.specifiers {
            guard case .simpleTypeSpecifier(let simple) = specifier else { continue }
            switch simple.specifier.tokenKind {
            case .keyword(.inout): flags.insert(.inout)
            case .keyword(.__owned): flags.insert(.owned)
            case .keyword(.__shared): flags.insert(.shared)
            case .keyword(.consuming): flags.formUnion([.owned, .noImplicitCopy])
            case .keyword(.borrowing): flags.formUnion([.shared, .noImplicitCopy])
            case .keyword(.sending): flags.insert(.sending)
            case .keyword(.isolated): flags.insert(.isolated)
            case .keyword(._const): flags.insert(.const)
            default: break
            }
        }
        return flags
    }

    @inline(never) private func resolve(_ t: AttributedTypeSyntax, _ scope: SwlTypeScope) -> (type: SwlType, flags: SwlParamFlags) {
        var flags = specifiers(t)
        let place = scope.place
        var scope = scope
        let owned = t.specifiers.compactMap { s -> TokenSyntax? in
            guard case .simpleTypeSpecifier(let simple) = s else { return nil }
            return [.keyword(.inout), .keyword(.__owned), .keyword(.__shared), .keyword(.consuming), .keyword(.borrowing)].contains(simple.specifier.tokenKind) ? simple.specifier : nil
        }
        if let first = owned.first {
            func refuse(_ why: String) { fail("'\(first.text)' \(why)", first, scope) }
            switch place {
            case .parameter: if owned.count > 1 { fail("parameter may have at most one of the 'inout', 'borrowing', or 'consuming' specifiers", owned[1], scope) }
            case .variadic: refuse("must not be used on variadic parameters"); return (.error, [])
            case .subscriptParameter, .payload: refuse("may only be used on function or initializer parameters"); return (.error, [])
            default: refuse("may only be used on parameters"); return (.error, [])
            }
            if flags.contains(.inout), !t.baseType.is(ImplicitlyUnwrappedOptionalTypeSyntax.self) { scope.place = .inoutParameter }
        }
        if flags.contains(.isolated) { fail("'isolated' is not supported: Wiffer has no concurrency", t, scope); return (.error, []) }
        var function: SwlFunctionFlags = []
        for case .attribute(let attribute) in t.attributes {
            switch attribute.attributeName.trimmedDescription {
            case "autoclosure": flags.insert(.autoclosure)
            case "Sendable": function.insert(.sendable)
            case "convention":
                let text = attribute.arguments?.trimmedDescription ?? ""
                if text == "c" { function.insert(.conventionC) }
                else if text == "thin" { function.insert(.thin) }
                else if text != "swift" { fail("'@convention(\(text))' isn't supported", attribute, scope) }
            case "once", "callable", "differentiable":
                fail("'@\(attribute.attributeName.trimmedDescription)' isn't supported", attribute, scope)
            case "_nonEphemeral": flags.insert(.nonEphemeral)
            case "_addressable": flags.insert(.addressable)
            default: break
            }
        }
        var type = resolve(t.baseType, scope)
        if scope.stage == .interface, !scope.isSilent, !type.isError { check(attributesOf: t, type, place, scope) }
        if flags.isSuperset(of: [.owned, .noImplicitCopy]), types.kind(type) == .function, let word = owned.first,
           !t.attributes.contains(where: { if case .attribute(let a) = $0 { a.attributeName.trimmedDescription == "escaping" } else { false } }) {
            fail("'consuming' cannot be applied to nonescaping closure", word, scope)
            return (.error, [])
        }
        if !function.isEmpty, types.kind(type) == .function {
            type = types.make(.function, types.payload(type) | function.rawValue, types.allOperands(type))
        }
        return (type, flags)
    }

    /// What only functions can be, and only parameters.
    private func check(attributesOf t: AttributedTypeSyntax, _ type: SwlType, _ place: SwlTypePlace, _ scope: SwlTypeScope) {
        for case .attribute(let attribute) in t.attributes {
            let name = attribute.attributeName.trimmedDescription
            if ["thin", "thick", "noescape"].contains(name) { fail("unknown attribute '\(name)'", attribute, scope); continue }
            guard ["escaping", "autoclosure", "Sendable", "convention"].contains(name) else { continue }
            guard types.kind(type) == .function else {
                let isOptional = types.kind(type) == .nominal && decls[Int(types.payload(type))] === known("Optional") && types.kind(types.typeOperand(type, 0)) == .function
                fail(name == "escaping" && isOptional ? "closure is already escaping in optional type argument" : "'@\(name)' only applies to function types", attribute, scope)
                continue
            }
            let isParameter = place == .parameter || place == .subscriptParameter
            if name == "convention", attribute.arguments?.trimmedDescription == "c", scope.decl.module !== swift, !isForeign(type, in: scope.decl) {
                fail("'\(shown(type))' is not representable in C, so it cannot be used with '@convention(c)'", attribute, scope)
            }
            if name == "escaping", !isParameter || !t.specifiers.isEmpty && specifiers(t).contains(.inout) { fail("'@escaping' may only be used in function parameter position", attribute, scope) }
            if name == "autoclosure" {
                if place == .variadic { fail("'@autoclosure' must not be used on variadic parameters", attribute, scope) }
                else if !isParameter, place != .payload { fail("'@autoclosure' may only be used on parameters", attribute, scope) }
                else if !types.functionParams(type).isEmpty { fail("argument type of '@autoclosure' parameter must be '()'", attribute, scope) }
            }
        }
    }

    // MARK: Typealiases

    func underlyingType(of decl: SwlDecl, silently: Bool = false) -> SwlType {
        switch decl.typeState {
        case .done: return decl.type
        case .running:
            report("type alias '\(types.text(decl.name))' references itself", decl, id: "circular")
            return .error
        case .none: break
        }
        guard let syntax = decl.typeSyntax else { return decl.type.isNone ? .error : decl.type }
        decl.typeState = .running
        decl.type = enter(decl, .error) { 
            // `typealias A = Array` stands for the type without its arguments.
            var scope = SwlTypeScope(decl: decl)
            if decl.kind == .typealias, genericParams(of: decl).isEmpty {
                scope.allowsUnbound = syntax.as(IdentifierTypeSyntax.self).map { $0.genericArgumentClause == nil } ?? syntax.as(MemberTypeSyntax.self).map { $0.genericArgumentClause == nil } ?? false
            }
            return self.resolve(syntax, scope)
        }
        decl.typeState = .done
        return decl.type
    }

    // MARK: Builtin

    func builtinType(_ name: String, _ args: [SwlType]) -> SwlType? {
        switch name {
        case "RawPointer": return types.builtin(.rawPointer)
        case "Word": return types.builtin(.word)
        case "IntLiteral": return types.builtin(.intLiteral)
        case "NativeObject": return types.builtin(.nativeObject)
        case "BridgeObject": return types.builtin(.bridgeObject)
        case "UnsafeValueBuffer": return types.builtin(.unsafeValueBuffer)
        case "RawUnsafeContinuation": return types.builtin(.rawUnsafeContinuation)
        case "Executor": return types.builtin(.executor)
        case "Job": return types.builtin(.job)
        case "DefaultActorStorage": return types.builtin(.defaultActorStorage)
        case "NonDefaultDistributedActorStorage": return types.builtin(.nonDefaultDistributedActorStorage)
        case "PackIndex": return types.builtin(.packIndex)
        case "SILToken": return types.builtin(.silToken)
        case "AnyObject": return types.existential([], .anyObject)
        case "FixedArray": return args.count == 2 ? types.make(.builtin, SwlBuiltinType.fixedArray.rawValue, [args[0].id, args[1].id]) : nil
        case "Borrow": return args.count == 1 ? types.builtin(.borrow, 0, args[0]) : nil
        default: break
        }
        func number(_ text: Substring) -> Int? {
            guard !text.isEmpty, text.utf8.count < 6 else { return nil }
            var n = 0
            for c in text.utf8 { guard c >= 48, c <= 57 else { return nil }; n = n * 10 + Int(c - 48) }
            return n
        }
        if name.hasPrefix("Int"), let width = number(name.dropFirst(3)), width > 0 { return types.builtin(.int, width) }
        if name.hasPrefix("FPIEEE"), let width = number(name.dropFirst(6)), [16, 32, 64, 80, 128].contains(width) { return types.builtin(.fpIEEE, width) }
        if name.hasPrefix("Vec"), let x = name.firstIndex(of: "x"), let count = number(name[..<x].dropFirst(3)), count > 0,
           let element = builtinType(String(name[name.index(after: x)...]), []) { return types.builtin(.vector, count, element) }
        return nil
    }
}

/// The value of an integer literal: digits in any base, with `_`, after a `-` maybe.
func swlInteger(_ text: String) -> (magnitude: UInt64, isNegative: Bool)? {
    var digits = Array(text.utf8.filter { $0 != UInt8(ascii: "_") })
    var isNegative = false
    if digits.first == UInt8(ascii: "-") { isNegative = true; digits.removeFirst() }
    var base: UInt64 = 10
    if digits.count > 2, digits[0] == UInt8(ascii: "0"), [UInt8(ascii: "x"), UInt8(ascii: "o"), UInt8(ascii: "b")].contains(digits[1]) {
        base = digits[1] == UInt8(ascii: "x") ? 16 : digits[1] == UInt8(ascii: "o") ? 8 : 2
        digits.removeFirst(2)
    }
    if digits.isEmpty { return nil }
    var out: UInt64 = 0
    for c in digits {
        let digit: UInt64
        switch c {
        case 0x30...0x39: digit = UInt64(c - 0x30)
        case 0x41...0x46: digit = UInt64(c - 0x41 + 10)
        case 0x61...0x66: digit = UInt64(c - 0x61 + 10)
        default: return nil
        }
        if digit >= base { return nil }
        let (high, low) = out.multipliedFullWidth(by: base)
        let (sum, isOver) = low.addingReportingOverflow(digit)
        if high != 0 || isOver { return nil }
        out = sum
    }
    return (out, isNegative && out != 0)
}

/// An integer literal's value, nil if it doesn't fit.
func swlIntegerValue(_ text: String) -> Int? {
    guard let value = swlInteger(text), !value.isNegative else { return nil }
    return Int(exactly: value.magnitude)
}
