// What declarations look like from outside: parameters and results, the types of
// variables, how storage is read and written, access levels, overrides, the stored
// parts of types, and the members the compiler adds.

/// How a variable or subscript is read and written.
public struct SwlStorage: Equatable {
    public enum Read: UInt8 { case stored, getter, read, yieldingBorrow, address, borrow, inherited }
    public enum Write: UInt8 { case immutable, stored, setter, modify, yieldingMutate, address, mutate, storedWithObservers, inheritedWithObservers }
    public var read: Read
    public var write: Write
    /// An accessor for changing it in place, where there is one besides `write`.
    public var hasModify = false
}

/// `T!` and `inout T!` as a parameter's type.
func swlIsUnwrapped(_ type: TypeSyntax) -> Bool {
    if let t = type.as(AttributedTypeSyntax.self), t.attributes.isEmpty, t.lateSpecifiers.isEmpty { return t.baseType.is(ImplicitlyUnwrappedOptionalTypeSyntax.self) }
    return type.is(ImplicitlyUnwrappedOptionalTypeSyntax.self)
}

extension SwlSema {
    // MARK: Functions

    /// Works out a function's, initialiser's, subscript's, enum element's or
    /// accessor's parameters, result and `self`. `type` is the result.
    func resolveInterface(_ decl: SwlDecl) {
        guard decl.typeState == .none else { return }
        if decl.kind == .variable { _ = variableType(of: decl); return }
        decl.typeState = .running
        enter(decl, ()) { self.makeInterface(decl) }
        // `Self` is a concrete type in `extension SIMDMask where Storage == SIMD2<Int8>`.
        if let signature = signature(of: decl) {
            decl.type = signature.reduce(decl.type)
            for i in decl.params.indices { decl.params[i].type = signature.reduce(decl.params[i].type) }
            if !decl.thrownType.isNone { decl.thrownType = signature.reduce(decl.thrownType) }
        }
        decl.typeState = .done
    }

    private func makeInterface(_ decl: SwlDecl) {
        _ = genericParams(of: decl)
        var scope = SwlTypeScope(decl: decl)
        func add(_ list: FunctionParameterListSyntax, labels: Bool = true) {
            for (i, p) in list.enumerated() {
                scope.place = p.ellipsis != nil ? .variadic : decl.kind == .subscript ? .subscriptParameter : .parameter
                var (type, flags) = resolveParameter(p.type, scope)
                if p.ellipsis != nil { flags.insert(.variadic) }
                for case .attribute(let a) in p.attributes where a.attributeName.trimmedDescription == "_nonEphemeral" { flags.insert(.nonEphemeral) }
                if swlIsUnwrapped(p.type) { flags.insert(.unwrapped) }
                if flags.contains(.variadic), types.kind(type) == .function { type = settingEscaping(type, true) }
                decl.params.append(SwlParamDecl(name: label(p.secondName ?? p.firstName), label: i < decl.labels.count ? decl.labels[i] : .empty,
                                                type: type, flags: flags, hasDefault: p.defaultValue != nil, syntax: Syntax(p)))
            }
        }
        func effects(_ clause: ThrowsClauseSyntax?) {
            scope.place = .other
            guard let type = clause?.type else { return }
            let thrown = resolve(type, scope)
            if thrown.isError { return }
            if thrown == types.never { decl.modifiers.remove(.throwing); decl.throwsNever = true } else if thrown != types.anyError { decl.thrownType = thrown }
        }
        switch decl.kind {
        case .function:
            guard let f = decl.syntax?.as(FunctionDeclSyntax.self) else { return }
            add(f.signature.parameterClause.parameters)
            effects(f.signature.effectSpecifiers?.throwsClause)
            scope.opaqueOwner = decl
            scope.place = .other
            decl.type = f.signature.returnClause.map { result($0.type, decl, scope) } ?? .void
            decl.selfFlags = functionSelf(decl)
        case .initializer:
            guard let f = decl.syntax?.as(InitializerDeclSyntax.self) else { return }
            add(f.signature.parameterClause.parameters)
            effects(f.signature.effectSpecifiers?.throwsClause)
            guard let nominal = decl.nominalParent else { decl.type = .error; return }
            let me = selfType(of: nominal)
            decl.type = decl.modifiers.contains(.failable) ? optional(me) : me
            decl.selfFlags = nominal.kind == .class ? [] : .inout
        case .deinitializer:
            decl.type = .void
            decl.selfFlags = .owned
        case .enumElement:
            guard let e = decl.syntax?.as(EnumCaseElementSyntax.self) else { return }
            for (i, p) in (e.parameterClause?.parameters ?? []).enumerated() {
                scope.place = .payload
                let (type, flags) = resolveParameter(p.type, scope)
                decl.params.append(SwlParamDecl(name: label(p.secondName ?? p.firstName), label: decl.labels[i], type: settingEscaping(type, true),
                                                flags: flags, hasDefault: p.defaultValue != nil, syntax: Syntax(p)))
            }
            decl.type = decl.nominalParent.map { selfType(of: $0) } ?? .error
        case .subscript:
            guard let s = decl.syntax?.as(SubscriptDeclSyntax.self) else { return }
            add(s.parameterClause.parameters)
            scope.opaqueOwner = decl
            decl.type = result(s.returnClause.type, decl, scope)
        case .accessor:
            guard let storage = decl.storage else { return }
            let value = valueType(of: storage)
            decl.params = storage.kind == .subscript ? params(of: storage) : []
            switch decl.accessorKind {
            case .set, .willSet, .didSet, .`init`:
                decl.type = .void
                if decl.accessorKind != .didSet || decl.syntax?.as(AccessorDeclSyntax.self)?.parameters != nil || usesOldValue(decl) {
                    var name = types.name(decl.accessorKind == .didSet ? "oldValue" : "newValue")
                    if let given = decl.syntax?.as(AccessorDeclSyntax.self)?.parameters?.name { name = self.name(given) }
                    decl.params.insert(SwlParamDecl(name: name, label: .empty, type: value, flags: []), at: 0)
                }
            default: decl.type = value
            }
            if let clause = decl.syntax?.as(AccessorDeclSyntax.self)?.effectSpecifiers?.throwsClause { effects(clause) }
            else if let clause = decl.syntax?.as(AccessorBlockSyntax.self)?.parent?.as(PatternBindingSyntax.self) { _ = clause }
            decl.selfFlags = accessorSelf(decl)
        default: break
        }
    }

    private func result(_ syntax: TypeSyntax, _ decl: SwlDecl, _ scope: SwlTypeScope) -> SwlType {
        if syntax.is(ImplicitlyUnwrappedOptionalTypeSyntax.self) { decl.isUnwrapped = true }
        var scope = scope
        scope.place = .result
        let (type, flags) = resolveParameter(syntax, scope)
        if flags.contains(.sending) { decl.hasSendingResult = true }
        return settingEscaping(type, true)
    }

    func optional(_ type: SwlType) -> SwlType {
        guard let decl = known("Optional"), !type.isError else { return .error }
        return types.nominal(decl, [type])
    }

    private func isValueSelf(_ decl: SwlDecl) -> Bool {
        guard let nominal = decl.nominalParent else { return false }
        if nominal.kind == .class { return false }
        if nominal.kind == .protocol, let signature = decl.parent.flatMap({ signature(of: $0) }) { return !signature.isClass(types.param(0, 0)) }
        return true
    }

    private func functionSelf(_ decl: SwlDecl) -> SwlParamFlags {
        guard decl.isInTypeContext, !decl.isStatic else { return [] }
        if decl.modifiers.contains(.mutating) { return .inout }
        if decl.modifiers.contains(.consuming) { return [.owned, .noImplicitCopy] }
        if decl.modifiers.contains(.legacyConsuming) { return .owned }
        if decl.modifiers.contains(.borrowing) { return [.shared, .noImplicitCopy] }
        return []
    }
    private func accessorSelf(_ decl: SwlDecl) -> SwlParamFlags {
        guard decl.isInTypeContext, !decl.isStatic else { return [] }
        if decl.modifiers.contains(.mutating) { return .inout }
        if decl.modifiers.contains(.nonmutating) { return [] }
        switch decl.accessorKind {
        case .set, .modify, .yieldingMutate, .mutate, .unsafeMutableAddress, .willSet: return isValueSelf(decl) ? .inout : []
        // Only where it changes something else; SH8 sees whether the body does.
        case .didSet: return isValueSelf(decl) ? .inout : []
        case .`init`: return .inout
        case .get, .read, .yieldingBorrow, .borrow, .unsafeAddress:
            let explicit = functionSelf(decl)
            // `consuming get`
            return explicit
        }
    }

    public func params(of decl: SwlDecl) -> [SwlParamDecl] { resolveInterface(decl); return decl.params }
    public func resultType(of decl: SwlDecl) -> SwlType { resolveInterface(decl); return decl.type }
    /// What it throws: `Never` as `none` if it doesn't, `any Error` for a plain `throws`.
    public func thrownType(of decl: SwlDecl) -> SwlType {
        resolveInterface(decl)
        guard decl.modifiers.contains(.throwing) else { return .none }
        return decl.thrownType.isNone ? types.anyError : decl.thrownType
    }

    /// The type of a variable's or subscript's value.
    public func valueType(of decl: SwlDecl) -> SwlType {
        decl.kind == .variable ? variableType(of: decl) : resultType(of: decl)
    }

    /// The type of a reference to a declaration, without the `Self` that a member is
    /// applied to first: `(Int) -> Bool`, a variable's type, a type's metatype.
    public func interfaceType(of decl: SwlDecl) -> SwlType {
        switch decl.kind {
        case .variable: return variableType(of: decl)
        case .function, .initializer, .deinitializer, .accessor, .subscript, .enumElement:
            resolveInterface(decl)
            if decl.kind == .enumElement, decl.syntax?.as(EnumCaseElementSyntax.self)?.parameterClause == nil { return decl.type }
            let labelled = decl.kind == .subscript
            var flags: SwlFunctionFlags = .escaping
            if decl.modifiers.contains(.throwing) { flags.insert(.throwing) }
            if decl.modifiers.contains(.async) { flags.insert(.async) }
            if decl.hasSendingResult { flags.insert(.sendingResult) }
            if decl.type.isError || decl.params.contains(where: \.type.isError) { return .error }
            return types.function(decl.params.map { SwlParam(type: $0.type, flags: $0.flags, label: labelled ? $0.label : .empty) }, decl.type, throwing: decl.thrownType, flags)
        case .struct, .class, .enum, .protocol: return types.metatype(declaredType(of: decl))
        case .typealias: return types.metatype(underlyingType(of: decl))
        case .genericParam: return types.metatype(type(of: decl))
        case .associatedType: return types.metatype(member(types.param(0, 0), decl))
        case .module: return types.make(.module, decl.id)
        default: return .error
        }
    }

    // MARK: Variables

    func variableType(of decl: SwlDecl) -> SwlType {
        switch decl.typeState {
        case .done: return decl.type
        case .running:
            report("circular reference: the type of '\(types.text(decl.name))' depends on itself", decl, id: "circular")
            return .error
        case .none: break
        }
        settleChain(before: decl)
        if decl.typeState == .done { return decl.type }
        decl.typeState = .running
        decl.type = enter(decl, .error) { self.makeVariableType(decl) }
        if let signature = signature(of: decl) { decl.type = signature.reduce(decl.type) }
        decl.typeState = .done
        return decl.type
    }

    /// Gives the variables that `decl`'s initial value names their types first, those that
    /// they name before them, and so on: a chain of them can be as long as the source likes
    /// and takes no stack. Only names count here, so a variable that a closure's parameter
    /// hides has its type early, which changes nothing. Those that name each other in a circle
    /// are left to whoever asks for them, which is where the circle is an error; so are members
    /// of values. Each initial value is looked at twice at most.
    private func settleChain(before decl: SwlDecl) {
        guard isUntyped(decl), !tangled.contains(decl.id), settling.insert(decl.id).inserted else { return }
        var open = [(decl: decl, needs: untypedNames(in: decl))]
        while var (at, needs) = open.popLast() {
            guard let next = needs.popLast() else {
                settling.remove(at.id)
                // The first is the caller's.
                if !open.isEmpty { _ = variableType(of: at) }
                continue
            }
            open.append((at, needs))
            if !isUntyped(next) || tangled.contains(next.id) { continue }
            if settling.insert(next.id).inserted { open.append((next, untypedNames(in: next))); continue }
            // One that an outer call is at is not in this list.
            guard let start = open.firstIndex(where: { $0.decl === next }) else { continue }
            for (d, _) in open[start...] { tangled.insert(d.id); settling.remove(d.id) }
            open.removeSubrange(start...)
        }
    }
    /// A variable outside of bodies whose type is its initial value's and not known yet.
    private func isUntyped(_ d: SwlDecl) -> Bool {
        d.kind == .variable && d.typeState == .none && d.file >= 0 && d.typeSyntax == nil && !d.isLocal && d.binding?.initializer != nil
    }
    /// Those that an initial value names, the first one last: `a`, `Self.a` and `S.a`.
    private func untypedNames(in decl: SwlDecl) -> [SwlDecl] {
        guard let value = decl.binding?.initializer?.value else { return [] }
        var out: [SwlDecl] = [], seen: Set<SwlName> = []
        for token in value.tokens(viewMode: .sourceAccurate) {
            guard case .identifier = token.tokenKind, let ref = token.parent?.as(DeclReferenceExprSyntax.self) else { continue }
            var found: [SwlDecl] = []
            if let member = ref.parent?.as(MemberAccessExprSyntax.self), member.declName.id == ref.id {
                guard let base = member.base, base.is(DeclReferenceExprSyntax.self), let type = typeExpression(base, SwlTypeScope(decl: decl, isSilent: true)), types.kind(type) == .nominal else { continue }
                found = decls[Int(types.payload(type))].memberTable[name(token)] ?? []
            } else if seen.insert(name(token)).inserted {
                found = values(named: name(token), from: decl)
            }
            for d in found where isUntyped(d) { out.append(d) }
        }
        out.reverse()
        return out
    }

    private func makeVariableType(_ decl: SwlDecl) -> SwlType {
        if let syntax = decl.typeSyntax, let generic = syntax.as(IdentifierTypeSyntax.self)?.genericArgumentClause,
           generic.arguments.contains(where: { if case .type(let t) = $0.argument { return t.as(IdentifierTypeSyntax.self)?.name.tokenKind == .wildcard }; return false }) {
            return inferred(decl, "its type has a placeholder")
        }
        if let syntax = decl.typeSyntax {
            var scope = SwlTypeScope(decl: decl, allowsUnbound: decl.binding?.initializer != nil)
            scope.opaqueOwner = decl
            scope.place = .variable
            var type = resolveParameter(syntax, scope).type
            if syntax.is(ImplicitlyUnwrappedOptionalTypeSyntax.self) { decl.isUnwrapped = true }
            type = settingEscaping(type, true)
            for i in decl.patternPath {
                guard types.kind(type) == .tuple, i < types.operandCount(type) / 2 else {
                    if !type.isError { report("tuple pattern doesn't match type '\(shown(type))'", decl) }
                    return .error
                }
                type = types.typeOperand(type, i * 2)
            }
            if types.contains(type, { self.types.kind($0) == .nominal && self.types.operandCount($0) != self.contextParams(of: self.decls[Int(self.types.payload($0))]).count }) {
                // `let a: Array = [1]`
                return inferred(decl, "its type leaves out generic arguments")
            }
            return type
        }
        return inferred(decl, "it has no type annotation")
    }

    private func inferred(_ decl: SwlDecl, _ why: String) -> SwlType {
        guard let value = decl.binding?.initializer?.value else {
            report("type annotation missing for '\(types.text(decl.name))'", decl)
            return .error
        }
        let scope = SwlTypeScope(decl: decl, isSilent: true)
        if let syntax = decl.typeSyntax { return countedArray(syntax, value, SwlTypeScope(decl: decl)) ?? solvedType(decl) }
        // Names in it can be of the function around it.
        if localHome(of: decl) != nil { return solvedType(decl) }
        var type = inferInitializerType(value, scope)
        for i in decl.patternPath {
            guard let whole = type, types.kind(whole) == .tuple, i < types.operandCount(whole) / 2 else { type = nil; break }
            type = types.typeOperand(whole, i * 2)
        }
        if let type, !type.isError {
            let isOptional = types.kind(type) == .nominal && decls[Int(types.payload(type))] === known("Optional")
            return decl.modifiers.contains(.weak) && !isOptional ? optional(type) : settingEscaping(type, true)
        }
        return solvedType(decl)
    }
    /// `InlineArray<_, UInt32> = [1, 2]` has as many as are written.
    func countedArray(_ type: TypeSyntax, _ value: ExprSyntax, _ scope: SwlTypeScope) -> SwlType? {
        guard let list = value.as(ArrayExprSyntax.self), let syntax = type.as(IdentifierTypeSyntax.self), let args = syntax.genericArgumentClause?.arguments, args.count == 2,
              case .type(let count) = args.first!.argument, count.as(IdentifierTypeSyntax.self)?.name.tokenKind == .wildcard,
              case .type(let element) = args.last!.argument, element.as(IdentifierTypeSyntax.self)?.name.tokenKind != .wildcard else { return nil }
        let name = types.text(name(syntax.name))
        guard name == "InlineArray" || name == "_InlineArray", let found = known(name) else { return nil }
        let made = resolve(element, scope)
        return made.isError ? .error : types.nominal(found, [types.integer(list.elements.count), made])
    }
    /// The type that the expression checker finds for a variable's initial value.
    private func solvedType(_ decl: SwlDecl) -> SwlType {
        guard let first = siblings(of: decl).first, let body = checkInitializer(of: first) else {
            needsExpressionChecker.append(decl)
            return .error
        }
        if localHome(of: first) == nil { initializers[first.id] = body }
        if body.hasErrors { return .error }
        return decl.type
    }

    /// The type of a variable's first value, for the forms that need no overload
    /// resolution: literals, `T(...)`, `T.member`, `[T]()`, `x as T`, what has only one
    /// declaration of its name, and tuples, arrays and arithmetic of these. Nil for
    /// the rest, which is SH8's.
    func inferInitializerType(_ expr: ExprSyntax, _ scope: SwlTypeScope, _ depth: Int = 0) -> SwlType? {
        if depth > 32 { return nil }
        func known(_ name: String) -> SwlType? { self.known(name).map { types.nominal($0) } }
        func infer(_ e: ExprSyntax) -> SwlType? { inferInitializerType(e, scope, depth + 1) }
        switch expr.as(ExprSyntaxEnum.self) {
        case .integerLiteralExpr: return known("Int")
        case .floatLiteralExpr: return known("Double")
        case .booleanLiteralExpr: return known("Bool")
        case .stringLiteralExpr: return known("String")
        case .prefixOperatorExpr(let e):
            guard e.operator.text == "-" || e.operator.text == "~" || e.operator.text == "!" else { return nil }
            return isLiteral(e.expression) || e.operator.text == "!" ? infer(e.expression) : nil
        case .tupleExpr(let e):
            var elements: [(type: SwlType, label: SwlName)] = []
            for element in e.elements {
                guard let type = infer(element.expression) else { return nil }
                elements.append((type, label(element.label)))
            }
            return types.tuple(elements)
        case .arrayExpr(let e):
            var type: SwlType?
            for element in e.elements {
                guard let next = infer(element.expression), type == nil || type == next else { return nil }
                type = next
            }
            guard let type, let array = self.known("Array") else { return nil }
            return types.nominal(array, [type])
        case .dictionaryExpr(let e):
            guard case .elements(let list) = e.content, let decl = self.known("Dictionary") else { return nil }
            var key: SwlType?, value: SwlType?
            for element in list {
                guard let k = infer(element.key), let v = infer(element.value), key == nil || (key == k && value == v) else { return nil }
                key = k; value = v
            }
            guard let key, let value else { return nil }
            return types.nominal(decl, [key, value])
        case .infixOperatorExpr(let e):
            guard let op = e.operator.as(BinaryOperatorExprSyntax.self)?.operator.text else { return nil }
            if ["==", "!=", "<", ">", "<=", ">=", "===", "!==", "&&", "||"].contains(op) { return known("Bool") }
            guard var left = infer(e.leftOperand), var right = infer(e.rightOperand) else { return nil }
            switch op {
            case "+", "-", "*", "/", "%", "&", "|", "^", "&+", "&-", "&*":
                // A literal is whatever the other side is.
                if isInteger(e.leftOperand) { left = right } else if isInteger(e.rightOperand) { right = left }
                guard left == right, isNumber(left) else { return nil }
                return left
            case "<<", ">>", "&<<", "&>>": return left == known("Int") && right == left ? left : nil
            default: return nil
            }
        case .asExpr(let e) where e.questionOrExclamationMark?.tokenKind != .postfixQuestionMark:
            return resolve(e.type, scope)
        case .functionCallExpr(let e):
            // `T(...)` makes a T, unless an initialiser can fail: then it is optional.
            var callee = e.calledExpression
            if let made = calledResult(callee, e, scope, infer) { return made }
            if let member = callee.as(MemberAccessExprSyntax.self), member.declName.baseName.text == "init", let base = member.base { callee = base }
            guard let type = typeExpression(callee, scope), types.kind(type) == .nominal else { return nil }
            let decl = decls[Int(types.payload(type))]
            if decl.kind == .protocol { return nil }
            var count = e.arguments.count + e.additionalTrailingClosures.count + (e.trailingClosure == nil ? 0 : 1)
            var labels = e.arguments.map { label($0.label) }
            if e.trailingClosure != nil { labels.append(.empty) }
            if count != labels.count { count = labels.count }
            let failable = (decl.memberTable[names.`init`] ?? []).contains { $0.modifiers.contains(.failable) && couldTake($0, labels, closures: e.trailingClosure != nil) }
            return failable ? nil : type
        case .declReferenceExpr(let e):
            guard e.argumentNames == nil else { return nil }
            let found = values(named: name(e.baseName), from: scope.decl)
            return found.count == 1 ? valueType(found[0], of: nil) : nil
        case .memberAccessExpr(let e):
            guard let base = e.base else { return nil }
            guard let type = typeExpression(base, scope) else {
                guard let value = infer(base), let found = members(e.declName, of: value, isStatic: false), found.count == 1 else { return nil }
                return valueType(found[0], of: value)
            }
            guard types.kind(type) == .nominal else { return nil }
            if e.declName.baseName.text == "self" { return types.metatype(type) }
            let nominal = decls[Int(types.payload(type))]
            let found = (nominal.memberTable[name(e.declName.baseName)] ?? []).filter { !$0.kind.isType }
            if found.isEmpty, hasOnlySelf(name(e.declName.baseName), nominal) { return type }
            guard found.count == 1 else { return nil }
            if found[0].kind == .enumElement { return found[0].labels.isEmpty && found[0].syntax?.as(EnumCaseElementSyntax.self)?.parameterClause == nil ? type : nil }
            guard found[0].kind == .variable, found[0].isStatic, found[0].typeState != .running, let context = found[0].parent else { return nil }
            let member = variableType(of: found[0])
            if member.isError { return nil }
            let (params, args) = contextSubstitution(of: context, for: type)
            return substitute(member, params, args)
        case .ternaryExpr(let e):
            guard let a = infer(e.thenExpression), let b = infer(e.elseExpression), a == b else { return nil }
            return a
        default: return nil
        }
    }

    private func isLiteral(_ e: ExprSyntax) -> Bool { e.is(IntegerLiteralExprSyntax.self) || e.is(FloatLiteralExprSyntax.self) }

    private func isInteger(_ e: ExprSyntax) -> Bool {
        if let e = e.as(InfixOperatorExprSyntax.self) { return isInteger(e.leftOperand) && isInteger(e.rightOperand) }
        return e.is(IntegerLiteralExprSyntax.self)
    }
    private func isNumber(_ type: SwlType) -> Bool {
        guard types.kind(type) == .nominal else { return false }
        let decl = decls[Int(types.payload(type))]
        guard decl.module === swift, decl.kind == .struct, let numeric = known("Numeric") else { return false }
        return conformances(of: decl).entries[numeric.id] != nil
    }

    /// Whether a call with these arguments could mean this declaration: every argument
    /// is some parameter, in order, and the other parameters can be left out.
    private func couldTake(_ decl: SwlDecl, _ labels: [SwlName], closures: Bool = false) -> Bool {
        if closures { return true }
        guard let list = decl.syntax?.as(InitializerDeclSyntax.self)?.signature.parameterClause.parameters
                ?? decl.syntax?.as(FunctionDeclSyntax.self)?.signature.parameterClause.parameters else { return true }
        var i = 0
        for (label, p) in zip(decl.labels, list) {
            if i < labels.count, labels[i] == label {
                i += 1
                if p.ellipsis != nil { while i < labels.count, labels[i].isEmpty { i += 1 } }
            } else if p.defaultValue == nil && p.ellipsis == nil { return false }
        }
        return i == labels.count
    }

    /// What a name without a base means, in the nearest scope that has it.
    private func values(named name: SwlName, from context: SwlDecl) -> [SwlDecl] {
        var at = context.parent
        while let scope = at {
            if scope.kind == .module { break }
            if let nominal = scope.selfNominal {
                var up: SwlDecl? = nominal
                while let next = up {
                    let found = (next.memberTable[name] ?? []).filter { !$0.kind.isType }
                    if !found.isEmpty { return found }
                    up = superclassDecl(of: next)
                }
            }
            at = scope.parent
        }
        return lookupInModules(name, from: context)
    }

    /// The members of a value's type by this name; nil if they aren't all known here.
    private func members(_ ref: DeclReferenceExprSyntax, of type: SwlType, isStatic: Bool) -> [SwlDecl]? {
        guard ref.argumentNames == nil, types.kind(type) == .nominal else { return nil }
        var up: SwlDecl? = decls[Int(types.payload(type))]
        while let next = up {
            let found = (next.memberTable[name(ref.baseName)] ?? []).filter { !$0.kind.isType && $0.isStatic == isStatic }
            if !found.isEmpty { return found }
            up = superclassDecl(of: next)
        }
        return nil
    }

    /// The type of a variable used through a value or type of type `base`.
    private func valueType(_ decl: SwlDecl, of base: SwlType?) -> SwlType? {
        guard decl.kind == .variable, decl.typeState != .running else { return nil }
        let type = variableType(of: decl)
        if type.isError || base == nil { return type.isError ? nil : type }
        guard let context = decl.parent else { return nil }
        let (params, args) = contextSubstitution(of: context, for: base!)
        return substitute(type, params, args)
    }

    /// `f(...)`, `x.f(...)` and `T.f(...)`, where whatever the arguments could mean has
    /// the same type and isn't generic.
    private func calledResult(_ callee: ExprSyntax, _ call: FunctionCallExprSyntax, _ scope: SwlTypeScope, _ infer: (ExprSyntax) -> SwlType?) -> SwlType? {
        var candidates: [SwlDecl], base: SwlType?
        if let e = callee.as(DeclReferenceExprSyntax.self) {
            if e.argumentNames != nil { return nil }
            candidates = values(named: name(e.baseName), from: scope.decl)
        } else if let e = callee.as(MemberAccessExprSyntax.self), let left = e.base, e.declName.baseName.text != "init" {
            if let type = typeExpression(left, scope) {
                base = type
                candidates = members(e.declName, of: type, isStatic: true) ?? []
                if candidates.isEmpty, types.kind(type) == .nominal {
                    candidates = (decls[Int(types.payload(type))].memberTable[name(e.declName.baseName)] ?? []).filter { $0.kind == .enumElement }
                    if candidates.count == 1 { return type }
                }
            } else if let type = infer(left) {
                base = type
                candidates = members(e.declName, of: type, isStatic: false) ?? []
            } else { return nil }
        } else { return nil }
        var result: SwlType?
        let labels = call.arguments.map { label($0.label) }
        for decl in candidates {
            guard decl.kind == .function, decl.genericClause == nil, decl.typeState != .running else { return nil }
            if !couldTake(decl, labels, closures: call.trailingClosure != nil) { continue }
            var type = resultType(of: decl)
            if type.isError || types.contains(type, { self.types.kind($0) == .opaque }) { return nil }
            if let base, let context = decl.parent {
                let (params, args) = contextSubstitution(of: context, for: base)
                type = substitute(type, params, args)
            }
            if result != nil, result != type { return nil }
            result = type
        }
        return result
    }

    /// `UInt64.max`: the type's protocols have the only members of that name, all of
    /// them of type Self.
    private func hasOnlySelf(_ name: SwlName, _ nominal: SwlDecl) -> Bool {
        var some = false
        for entry in conformances(of: nominal).list {
            for decl in entry.proto.memberTable[name] ?? [] where !decl.kind.isType {
                guard decl.kind == .variable, decl.isStatic, decl.typeSyntax?.as(IdentifierTypeSyntax.self)?.name.tokenKind == .keyword(.Self) else { return false }
                some = true
            }
        }
        return some
    }

    /// An expression that names a type: `Int`, `[UInt8]`, `Foo<Bar>.Baz`.
    private func typeExpression(_ expr: ExprSyntax, _ scope: SwlTypeScope) -> SwlType? {
        switch expr.as(ExprSyntaxEnum.self) {
        case .declReferenceExpr(let e):
            if e.argumentNames != nil { return nil }
            let name = self.name(e.baseName)
            // A variable or function of that name hides the type.
            var at: SwlDecl? = scope.decl.parent
            while let next = at {
                let table = next.selfNominal?.memberTable ?? next.memberTable
                if let found = table[name], let first = found.first { if !first.kind.isType { return nil }; break }
                at = next.parent
            }
            if name == names.bigSelf { return contextSelf(scope).map { types.kind($0) == .dynamicSelf ? types.typeOperand($0, 0) : $0 } }
            guard let found = lookupType(name, from: scope.decl) else { return nil }
            var full = scope
            full.allowsUnbound = false
            let type = use(found, nil, e, full)
            return type.isError ? nil : type
        case .genericSpecializationExpr(let e):
            guard let base = e.expression.as(DeclReferenceExprSyntax.self), let found = lookupType(name(base.baseName), from: scope.decl),
                  let args = resolve(arguments: e.genericArgumentClause, scope), !args.contains(where: \.isError) else { return nil }
            let type = use(found, args, e, scope)
            return type.isError ? nil : type
        case .memberAccessExpr(let e):
            guard let base = e.base, let type = typeExpression(base, scope),
                  let member = memberType(named: name(e.declName.baseName), of: type, from: scope.decl), !member.isError else { return nil }
            return member
        case .arrayExpr(let e):
            guard e.elements.count == 1, let only = e.elements.first, let element = typeExpression(only.expression, scope), let decl = known("Array") else { return nil }
            return types.nominal(decl, [element])
        case .dictionaryExpr(let e):
            guard case .elements(let list) = e.content, list.count == 1, let only = list.first, let decl = known("Dictionary"),
                  let key = typeExpression(only.key, scope), let value = typeExpression(only.value, scope) else { return nil }
            return types.nominal(decl, [key, value])
        case .optionalChainingExpr(let e):
            return typeExpression(e.expression, scope).map { optional($0) }
        default: return nil
        }
    }

    // MARK: Storage

    public func storage(of decl: SwlDecl) -> SwlStorage {
        func has(_ kind: SwlAccessorKind) -> Bool { decl.accessors.contains { $0.accessorKind == kind } }
        let isRequirement = decl.parent?.kind == .protocol
        if isRequirement {
            return SwlStorage(read: has(.read) || self.has(decl, names.borrowed) ? .read : has(.yieldingBorrow) ? .yieldingBorrow : has(.borrow) ? .borrow : .getter,
                              write: has(.set) ? .setter : has(.modify) ? .modify : has(.yieldingMutate) ? .yieldingMutate : has(.mutate) ? .mutate : .immutable,
                              hasModify: has(.set) || has(.modify) || has(.yieldingMutate))
        }
        let isStored = decl.kind == .variable && !decl.accessors.contains { $0.accessorKind != .willSet && $0.accessorKind != .didSet && $0.accessorKind != .`init` }
        if isStored {
            if decl.modifiers.contains(.lazy) { return SwlStorage(read: .getter, write: .setter, hasModify: true) }
            if !decl.accessors.isEmpty, !has(.`init`) {
                if decl.modifiers.contains(.override) { return SwlStorage(read: .inherited, write: .inheritedWithObservers, hasModify: true) }
                return SwlStorage(read: .stored, write: .storedWithObservers, hasModify: true)
            }
            return SwlStorage(read: .stored, write: decl.modifiers.contains(.let) ? .immutable : .stored)
        }
        let read: SwlStorage.Read = has(.get) ? .getter : has(.read) ? .read : has(.yieldingBorrow) ? .yieldingBorrow : has(.unsafeAddress) ? .address : has(.borrow) ? .borrow : .getter
        let write: SwlStorage.Write = has(.set) ? .setter : has(.modify) ? .modify : has(.yieldingMutate) ? .yieldingMutate : has(.unsafeMutableAddress) ? .address : has(.mutate) ? .mutate : .immutable
        return SwlStorage(read: read, write: write, hasModify: write != .immutable)
    }

    func hasMutatingSetter(_ d: SwlDecl) -> Bool {
        guard d.isInTypeContext, !d.isStatic, let nominal = d.nominalParent, nominal.kind != .class else { return false }
        if nominal.kind == .protocol, let parent = d.parent, let s = signature(of: parent), s.isClass(types.param(0, 0)) { return false }
        let setters = d.accessors.filter { [.set, .modify, .yieldingMutate, .unsafeMutableAddress, .mutate].contains($0.accessorKind) }
        return setters.isEmpty || !setters.allSatisfy { $0.modifiers.contains(.nonmutating) }
    }

    /// Whether a variable takes room in its type (or is a global or static one).
    public func isStored(_ decl: SwlDecl) -> Bool {
        guard decl.kind == .variable, decl.parent?.kind != .protocol, !decl.modifiers.contains(.lazy) else { return false }
        let storage = storage(of: decl)
        return storage.read == .stored
    }

    /// The stored properties of a struct or class (without its superclass's), in
    /// layout order. A lazy one is stored as an optional.
    public func storedProperties(of nominal: SwlDecl) -> [(decl: SwlDecl, type: SwlType)] {
        guard nominal.kind == .struct || nominal.kind == .class else { return [] }
        var out: [(decl: SwlDecl, type: SwlType)] = []
        for member in nominal.members where member.kind == .variable && !member.isStatic {
            if member.modifiers.contains(.lazy) { out.append((member, optional(variableType(of: member)))) }
            else if isStored(member) { out.append((member, referenceType(of: member))) }
        }
        return out
    }

    /// A variable's type as stored: `weak T?`.
    func referenceType(of decl: SwlDecl) -> SwlType {
        let type = variableType(of: decl)
        if decl.modifiers.contains(.weak) { return types.reference(.weak, type) }
        if decl.modifiers.contains(.unowned) { return types.reference(.unowned, type) }
        if decl.modifiers.contains(.unmanaged) { return types.reference(.unmanaged, type) }
        return type
    }

    /// An enum's cases in order, each with the types it carries.
    public func enumElements(of nominal: SwlDecl) -> [(decl: SwlDecl, payload: [SwlParamDecl])] {
        nominal.members.filter { $0.kind == .enumElement }.map { ($0, params(of: $0)) }
    }
    func hasPayload(_ element: SwlDecl) -> Bool { element.syntax?.as(EnumCaseElementSyntax.self)?.parameterClause != nil }

    /// The type after an enum's colon that isn't a protocol.
    public func rawType(of nominal: SwlDecl) -> SwlType {
        guard nominal.kind == .enum else { return .none }
        for entry in inherited(by: nominal) where entry.suppressed == nil {
            let kind = types.kind(entry.type)
            if kind != .existential, kind != .error { return entry.type }
        }
        return .none
    }

    // MARK: Access

    public func access(of decl: SwlDecl) -> SwlAccess {
        if let access = decl.access { return access }
        let access = makeAccess(decl)
        decl.access = access
        return access
    }
    private func makeAccess(_ decl: SwlDecl) -> SwlAccess {
        switch decl.kind {
        case .accessor:
            guard let storage = decl.storage else { return .internal }
            switch decl.accessorKind {
            case .get, .read, .yieldingBorrow, .borrow, .unsafeAddress: return access(of: storage)
            // Only the setter calls them.
            case .willSet, .didSet: return .private
            case .`init`: return .internal
            default: return setterAccess(of: storage)
            }
        case .deinitializer: return decl.nominalParent.map { max(access(of: $0), .internal) } ?? .internal
        case .enumElement: return decl.nominalParent.map { max(access(of: $0), .internal) } ?? .internal
        case .genericParam: return .internal
        default: break
        }
        if let written = decl.writtenAccess { return written }
        guard let parent = decl.parent else { return .public }
        switch parent.kind {
        case .extension: return defaultAccess(in: parent)
        case .protocol: return max(access(of: parent), decl.kind == .associatedType ? .internal : .fileprivate)
        default: return .internal
        }
    }
    /// What an extension's members have unless they say otherwise.
    func defaultAccess(in ext: SwlDecl) -> SwlAccess {
        let written = max(ext.writtenAccess ?? .internal, .fileprivate)
        // What the extension names only limits it if it has conditions.
        guard let nominal = ext.extended, let clause = ext.whereClause else { return min(written, .public) }
        var most = scopeAccess(of: nominal)
        for token in clause.tokens(viewMode: .sourceAccurate) {
            guard case .identifier = token.tokenKind, let decl = lookupType(name(token), from: ext.parent!, for: ext)?.decl, decl.kind != .associatedType, decl.kind != .genericParam else { continue }
            most = min(most, scopeAccess(of: decl))
        }
        return min(written, max(most, .fileprivate))
    }
    /// As seen from outside: also limited by the types around it.
    private func scopeAccess(of decl: SwlDecl) -> SwlAccess {
        var out = access(of: decl)
        var at = decl.parent
        while let next = at, next.kind != .module {
            if next.kind != .extension { out = min(out, access(of: next)) }
            at = next.kind == .extension ? next.extended : next.parent
        }
        return out
    }
    public func setterAccess(of decl: SwlDecl) -> SwlAccess {
        if let written = decl.writtenSetterAccess { return written }
        // `private(set)` can be on the declaration's modifiers only.
        return access(of: decl)
    }

    // MARK: Overrides

    /// The member of a superclass that a class's member takes the place of.
    public func overridden(by decl: SwlDecl) -> SwlDecl? {
        if decl.overriddenState != .none { return decl.overridden }
        decl.overriddenState = .running
        defer { decl.overriddenState = .done }
        guard let nominal = decl.nominalParent, nominal.kind == .class, decl.parent?.kind == .class,
              decl.kind.isStorage || decl.kind == .function || decl.kind == .initializer else { return nil }
        // Only `override` or a required initialiser can.
        guard decl.modifiers.contains(.override) || (decl.kind == .initializer && decl.modifiers.contains(.required))
                || decl.modifiers.contains(.implicit) else { return nil }
        if let found = inheritedMatch(decl) { decl.overridden = found; return found }
        if decl.modifiers.contains(.override) { report("'\(fullName(decl))' does not override any member of its superclass", decl) }
        return nil
    }
    /// A superclass's member that a class's one would override.
    /// With `anywhere` also one of an extension, which can't be overridden.
    func inheritedMatch(_ decl: SwlDecl, anywhere: Bool = false) -> SwlDecl? {
        guard let nominal = decl.nominalParent else { return nil }
        var base = superclass(of: nominal)
        while !base.isNone {
            let parent = decls[Int(types.payload(base))]
            for other in members(named: decl.name, of: parent) where other.kind == decl.kind && (!other.isStub || other.modifiers.contains(.required)) && other.labels == decl.labels && other.isStatic == decl.isStatic && (anywhere || other.parent?.kind == .class) && other !== decl && isUsable(other, from: decl) {
                let (params, args) = contextSubstitution(of: parent, for: base)
                if overrides(decl, other, params, args) { return other }
            }
            // An initializer that the superclass doesn't inherit isn't there any more.
            if decl.kind == .initializer { return nil }
            base = superclassType(of: base)
        }
        return nil
    }

    /// The requirements of inherited protocols that a protocol's requirement repeats:
    /// it has no entry of its own in a witness table then.
    public func overriddenRequirements(by decl: SwlDecl) -> [SwlDecl] {
        guard let proto = decl.parent, proto.kind == .protocol, decl.kind != .initializer, !has(decl, names.nonoverride) else { return [] }
        var out: [SwlDecl] = []
        for p in allInheritedProtocols(of: proto) {
            for other in p.members where other.kind == decl.kind && other.name == decl.name && other.labels == decl.labels && other.isStatic == decl.isStatic {
                if decl.kind != .associatedType {
                    guard decl.kind.isStorage || decl.kind.isFunction, genericParams(of: decl).count == genericParams(of: other).count,
                          let signature = signature(of: decl) else { continue }
                    if signature.reduce(interfaceType(of: decl)) != signature.reduce(interfaceType(of: other)) { continue }
                    // What it asks of its own parameters has to be the same too.
                    let extra = genericParams(of: decl).isEmpty ? [] : self.signature(of: other)?.requirements.filter { $0.subject != types.param(0, 0) } ?? []
                    if !extra.allSatisfy({ implies(signature.rules, $0) }) { continue }
                }
                out.append(other)
            }
        }
        // Only the nearest: not what another one of them overrides itself.
        return out.filter { a in !out.contains { b in b !== a && b.parent.map { inherits($0, from: a.parent!) } ?? false } }
    }

    /// Port of OverrideMatcher::match and isOverrideBasedOnType: a variable overrides by its
    /// name (another type is an error), a function by its type too.
    private func overrides(_ a: SwlDecl, _ b: SwlDecl, _ params: [SwlDecl], _ args: [SwlType]) -> Bool {
        if a.kind == .variable { return true }
        let mine = self.params(of: a), theirs = self.params(of: b)
        guard mine.count == theirs.count else { return false }
        // Their own generic parameters are at the same depth or their context's.
        let own = genericParams(of: a), other = genericParams(of: b)
        guard own.count == other.count else { return false }
        func adapt(_ t: SwlType) -> SwlType {
            substitute(t) { p in
                for (i, param) in params.enumerated() where i < args.count && self.type(of: param) == p { return args[i] }
                for (i, param) in other.enumerated() where self.type(of: param) == p { return self.type(of: own[i]) }
                return nil
            }
        }
        for (x, y) in zip(mine, theirs) {
            // `borrowing` is what a parameter is anyway, and `consuming` that of an initializer.
            let kinds: SwlParamFlags = [.inout, .variadic]
            func isOwned(_ p: SwlParamFlags) -> Bool { p.contains(.owned) || a.kind == .initializer && !p.contains(.shared) }
            guard x.flags.intersection(kinds) == y.flags.intersection(kinds), isOwned(x.flags) == isOwned(y.flags) else { return false }
            // `(Self, Int)` is of another class in each of the two.
            if types.flags(x.type).union(types.flags(y.type)).contains(.hasDynamicSelf) { return false }
            let theirs = adapt(y.type)
            if x.flags.contains(.inout) ? theirs != x.type : !matches(theirs, x.type) { return false }
        }
        guard a.kind == .initializer || matches(resultType(of: a), adapt(resultType(of: b))) else { return false }
        if own.isEmpty { return true }
        // What it asks of its own parameters, the other one has to ask too.
        guard let signature = self.signature(of: a), let base = self.signature(of: b) else { return false }
        let from = own.map { type(of: $0) }
        return signature.requirements.allSatisfy { r in
            guard from.contains(types.rootParam(r.subject)) else { return true }
            func back(_ t: SwlType) -> SwlType {
                t.isNone ? t : substitute(t) { p in from.firstIndex(of: p).map { self.type(of: other[$0]) } }
            }
            return implies(base.rules, r.with(back(r.subject), back(r.type)))
        }
    }

    /// Whether an overriding declaration can have `a` where the other one has `b`: a subclass,
    /// `T` for `T?`, a function that doesn't throw. Port of TypeBase::matches with
    /// AllowOverride. The recursion is over types, whose depth is bounded.
    private func matches(_ a: SwlType, _ b: SwlType, insideOptional: Bool = false) -> Bool {
        if a == b { return true }
        let a = types.kind(a) == .dynamicSelf ? types.typeOperand(a, 0) : a, b = types.kind(b) == .dynamicSelf ? types.typeOperand(b, 0) : b
        if a == b { return true }
        if !insideOptional, let optional = known("Optional"), types.kind(b) == .nominal, types.payload(b) == optional.id {
            let isOptional = types.kind(a) == .nominal && types.payload(a) == optional.id
            return matches(isOptional ? types.typeOperand(a, 0) : a, types.typeOperand(b, 0), insideOptional: true)
        }
        switch (types.kind(a), types.kind(b)) {
        case (.tuple, .tuple):
            let x = types.tupleElements(a), y = types.tupleElements(b)
            return x.count == y.count && zip(x, y).allSatisfy { matches($0.type, $1.type) }
        case (.function, .function):
            var mine = SwlFunctionFlags(rawValue: types.payload(a)), theirs = SwlFunctionFlags(rawValue: types.payload(b))
            let x = types.typeOperand(a, 1), y = types.typeOperand(b, 1)
            let widens = theirs.contains(.throwing) && !mine.contains(.throwing) && (y.isNone || y == types.anyError)
            if !widens, mine.contains(.throwing) != theirs.contains(.throwing) || x != y { return false }
            mine.remove(.throwing); theirs.remove(.throwing)
            let p = types.functionParams(a), q = types.functionParams(b)
            return mine == theirs && p.count == q.count && zip(p, q).allSatisfy { $0.flags.written == $1.flags.written && ($0.flags.contains(.inout) ? $0.type == $1.type : matches($1.type, $0.type)) }
                && matches(types.typeOperand(a, 0), types.typeOperand(b, 0))
        case (.nominal, .nominal):
            return asSuperclass(a, of: b) == b
        default: return false
        }
    }

    /// Enough of subtyping for overrides: subclasses, also under an optional.
    func isSubtype(_ a: SwlType, _ b: SwlType) -> Bool {
        if a == b { return true }
        let x = types.kind(a) == .dynamicSelf ? types.typeOperand(a, 0) : a, y = types.kind(b) == .dynamicSelf ? types.typeOperand(b, 0) : b
        if x == y { return true }
        guard types.kind(x) == .nominal, types.kind(y) == .nominal else {
            // A function that doesn't throw where one that does is wanted.
            return types.kind(x) == .function && types.kind(y) == .function && settingEscaping(x, true) == settingEscaping(y, true)
        }
        if let optional = known("Optional"), types.payload(y) == optional.id {
            return isSubtype(types.payload(x) == optional.id ? types.typeOperand(x, 0) : x, types.typeOperand(y, 0))
        }
        guard let up = asSuperclass(x, of: y) else { return false }
        return up == y
    }

    // MARK: Members the compiler adds

    /// A type's members of one name, with those the compiler makes.
    func members(named name: SwlName, of nominal: SwlDecl) -> [SwlDecl] {
        if name == names.`init` { synthesizeInitializers(of: nominal) }
        return nominal.memberTable[name] ?? []
    }

    func makeImplicit(_ kind: SwlDeclKind, _ name: SwlName, in parent: SwlDecl, _ params: [SwlParamDecl], _ result: SwlType, _ modifiers: SwlModifiers = []) -> SwlDecl {
        let decl = makeDecl(kind, name, in: parent, file: parent.file, offset: parent.offset)
        decl.modifiers = modifiers.union(.implicit)
        decl.labels = params.map(\.label)
        decl.params = params
        decl.type = result
        decl.typeState = .done
        decl.depthOfParams = Int32(genericLevels(of: parent))
        if let nominal = parent.selfNominal {
            nominal.synthesized.append(decl)
            nominal.memberTable[name, default: []].append(decl)
        }
        return decl
    }

    /// Whether a stored variable has a value before an initialiser runs.
    func isInitialized(_ decl: SwlDecl) -> Bool {
        if decl.binding?.initializer != nil || decl.modifiers.contains(.lazy) { return true }
        if decl.modifiers.contains(.let) { return false }
        // `var a: Int?`, written so, is nil.
        return decl.typeSyntax.map { startsAsNil($0) } ?? false
    }
    func startsAsNil(_ syntax: TypeSyntax) -> Bool {
        if let tuple = syntax.as(TupleTypeSyntax.self) { return tuple.elements.allSatisfy { startsAsNil($0.type) } }
        return syntax.is(OptionalTypeSyntax.self) || syntax.is(ImplicitlyUnwrappedOptionalTypeSyntax.self)
    }
    /// Whether the memberwise initialiser's parameter can be left out. Without a value
    /// of its own only if nothing in the same `var` needs one: not `var a: Int, b: Int?`.
    private func hasDefault(_ decl: SwlDecl, among all: [SwlDecl]) -> Bool {
        if decl.binding?.initializer != nil || decl.modifiers.contains(.lazy) { return true }
        guard isInitialized(decl), let list = decl.binding?.parent?.id else { return false }
        return all.allSatisfy { $0.binding?.parent?.id != list || isInitialized($0) }
    }

    /// `@available(*, unavailable)`
    func isUnavailable(_ decl: SwlDecl) -> Bool { writtenUnavailability(decl) != [] }
    /// `@available(*, unavailable)`, or `@available(swift, ...)` that leaves out Swift 5.
    private func writtenUnavailability(_ decl: SwlDecl) -> SwlUsability {
        for attribute in decl.attributes where attribute.name == names.available {
            guard case .availability(let list)? = attribute.syntax.arguments, let first = list.first else { continue }
            let platform = first.argument.trimmedDescription
            if platform == "swift" {
                for part in list {
                    guard case .availabilityLabeledArgument(let a) = part.argument, case .version(let v) = a.value, let major = Int(v.major.text) else { continue }
                    if a.label.text == "obsoleted" && major <= 5 || a.label.text == "introduced" && major > 5 { return .unavailableInSwift }
                }
            } else if platform == "*", list.contains(where: { $0.argument.trimmedDescription == "unavailable" }) { return .unavailable }
        }
        return []
    }

    private func isUnavailableInEmbedded(_ decl: SwlDecl) -> Bool { decl.attributes.contains { types.text($0.name) == "_unavailableInEmbedded" } }
    /// What the attributes of a declaration and its extension say of its uses.
    func usability(of decl: SwlDecl) -> SwlUsability {
        if let known = usabilities[decl.id] { return known }
        let up = decl.kind == .accessor ? decl.storage?.parent : decl.parent
        func has(_ test: (SwlDecl) -> Bool) -> Bool { test(decl) || up?.kind == .extension && test(up!) }
        var out: SwlUsability = []
        out.formUnion(writtenUnavailability(decl))
        if let up, up.kind == .extension { out.formUnion(writtenUnavailability(up)) }
        if has(isUnavailableInEmbedded) { out.insert(.unavailableInEmbedded) }
        if decl.attributes.contains(where: { types.text($0.name) == "_disfavoredOverload" }) { out.insert(.disfavored) }
        if decl.attributes.contains(where: { a in
            guard a.name == names.available, case .availability(let list)? = a.syntax.arguments else { return false }
            return list.contains { if case .availabilityLabeledArgument(let a) = $0.argument { a.label.text == "deprecated" } else { false } }
        }) { out.insert(.deprecated) }
        usabilities[decl.id] = out
        return out
    }
    /// Whether a declaration can't be used in a place. What Embedded Swift doesn't have,
    /// code may use that can't run there itself; `@available(*, unavailable)` says that
    /// nothing may.
    func isUnavailable(_ decl: SwlDecl, from context: SwlDecl) -> Bool {
        let how = usability(of: decl)
        return !how.isDisjoint(with: [.unavailable, .unavailableInSwift]) || how.contains(.unavailableInEmbedded) && !isUnavailableThere(context)
    }
    /// The same for a type's name, which what is unavailable for the same reason may use.
    /// (shouldAllowReferenceToUnavailableInSwiftDeclaration, TypeCheckAvailability.cpp)
    func isUnavailable(type decl: SwlDecl, from context: SwlDecl) -> Bool {
        let how = usability(of: decl).subtracting([.disfavored, .deprecated])
        return !how.isEmpty && how.isDisjoint(with: unavailability(at: context)) && !unavailability(at: context).contains(.unavailable)
    }
    /// Whether a type conforms only by an extension that can't be used.
    func isUnavailable(_ type: SwlType, _ proto: SwlDecl, from context: SwlDecl) -> Bool {
        guard types.kind(type) == .nominal, let entry = conformances(of: decls[Int(types.payload(type))]).entries[proto.id], entry.context.kind == .extension else { return false }
        return isUnavailable(type: entry.context, from: context)
    }
    /// Whether something is in an extension, type or function that can't be used.
    func isUnavailableThere(_ decl: SwlDecl) -> Bool { !unavailability(at: decl).isEmpty }
    private func unavailability(at decl: SwlDecl) -> SwlUsability {
        var chain: [SwlDecl] = [], next = Optional(decl), found: SwlUsability = []
        while let d = next {
            if let known = unavailableDecls[d.id] { found = known; break }
            chain.append(d)
            next = d.kind == .accessor ? d.storage ?? d.parent : d.parent
        }
        for d in chain.reversed() {
            found.formUnion(writtenUnavailability(d))
            if isUnavailableInEmbedded(d) { found.insert(.unavailableInEmbedded) }
            unavailableDecls[d.id] = found
        }
        return found
    }

    /// A struct's memberwise initialiser, `init()` where everything has a value, and
    /// a class's inherited initialisers.
    func synthesizeInitializers(of nominal: SwlDecl) {
        guard !nominal.hasSynthesized, nominal.kind == .struct || nominal.kind == .class else { return }
        for c in classes(above: nominal, until: { $0.hasSynthesized }) where !c.hasSynthesized { addInitializers(to: c) }
    }
    private func addInitializers(to nominal: SwlDecl) {
        nominal.hasSynthesized = true
        let written = nominal.members.contains { $0.kind == .initializer }
        let me = selfType(of: nominal)
        let stored = nominal.members.filter { $0.kind == .variable && !$0.isStatic && ($0.modifiers.contains(.lazy) || isStored($0)) }
        let ready = stored.allSatisfy { isInitialized($0) }
        if nominal.kind == .struct {
            if written || nominal.file < 0 { return }
            if nominal.attributes.contains(where: { types.text($0.name) == "_rawLayout" }) { return }
            // One without the private properties that have a value, if there is something
            // less private, and then one with everything (SE-0502).
            let all = stored.filter { !($0.modifiers.contains(.let) && $0.binding?.initializer != nil) }
            let widest = all.map { min(self.access(of: $0), .internal) }.max() ?? .internal
            let some = all.filter { self.access(of: $0) >= widest || !isInitialized($0) }
            for list in some.count == all.count ? [all] : [some, all] where !list.isEmpty {
                var params: [SwlParamDecl] = []
                var access = SwlAccess.internal
                for decl in list {
                    var type = variableType(of: decl)
                    if decl.modifiers.contains(.lazy) { type = optional(type) }
                    access = min(access, self.access(of: decl))
                    params.append(SwlParamDecl(name: decl.name, label: decl.name, type: type, flags: .owned, hasDefault: hasDefault(decl, among: stored)))
                }
                let decl = makeImplicit(.initializer, names.`init`, in: nominal, params, me)
                decl.selfFlags = .inout
                decl.access = access
            }
            if ready {
                let decl = makeImplicit(.initializer, names.`init`, in: nominal, [], me)
                decl.selfFlags = .inout
                decl.access = .internal
            }
            return
        }
        let hasDesignated = nominal.members.contains { $0.kind == .initializer && !$0.modifiers.contains(.convenience) }
        guard let base = superclassDecl(of: nominal) else {
            if !hasDesignated, ready { makeImplicit(.initializer, names.`init`, in: nominal, [], me).access = .internal }
            return
        }
        // With no designated initialiser of its own it has its superclass's. Otherwise
        // it has them too, for the vtable, but calling one is a mistake.
        let inherits = ready && !hasDesignated
        let (params, args) = contextSubstitution(of: base, for: superclass(of: nominal))
        for other in members(named: names.`init`, of: base) where !other.modifiers.contains(.convenience) && other.parent?.kind == .class && !isUnavailable(other) && isVisible(other, from: nominal) && isInScope(other, writtenAccess(orOf: other), from: nominal) {
            // `init(_: Int8)` doesn't take the place of `init(_: String)`.
            if nominal.members.contains(where: { $0.kind == .initializer && $0.labels == other.labels && overrides($0, other, params, args) }) { continue }
            let decl = makeImplicit(.initializer, names.`init`, in: nominal, [], other.modifiers.contains(.failable) ? optional(me) : me,
                                    other.modifiers.intersection([.failable, .throwing, .required]).union(.override))
            // Its own type parameters, behind those of this class instead of the superclass's.
            let theirs = genericParams(of: other)
            for param in theirs {
                let own = makeDecl(.genericParam, param.name, in: decl, file: nominal.file, offset: nominal.offset)
                (own.depth, own.index, own.modifiers) = (decl.depthOfParams, param.index, param.modifiers)
                decl.genericParams.append(own)
            }
            let from = params + theirs, to = args + decl.genericParams.map { type(of: $0) }
            decl.labels = other.labels
            decl.params = self.params(of: other).map { p in var p = p; p.type = substitute(p.type, from, to); return p }
            decl.hasOpaqueParams = other.hasOpaqueParams
            decl.thrownType = other.thrownType.isNone ? .none : substitute(other.thrownType, from, to)
            if !theirs.isEmpty {
                let outer = signature(of: nominal)
                let all = (signature(of: other)?.requirements ?? []).map { r in r.with(substitute(r.subject, from, to), r.type.isNone ? r.type : substitute(r.type, from, to)) }
                    .filter { types.isTypeParameter($0.subject) || !$0.type.isNone && types.isTypeParameter($0.type) }
                decl.signature = signature((outer?.params ?? []) + decl.genericParams.map { type(of: $0) }, (outer?.requirements ?? []) + all)
                decl.signatureState = .done
            }
            if !inherits {
                decl.isStub = true
                nominal.memberTable[names.`init`]?.removeAll { $0 === decl }
            }
            decl.access = min(self.access(of: other), max(self.access(of: nominal), .internal))
            decl.overridden = other
            decl.overriddenState = .done
        }
    }
}
