// What may stand where: modifiers on declarations, declarations in types, accessors of a
// variable, bodies, parameters. All of it can be said from the syntax and the kind of the
// declaration around, but the types that `weak` and `unowned` ask about.
//
// The table of modifiers is that of upstream's include/swift/AST/DeclAttr.def; the rest
// follows lib/Sema/TypeCheckAttr.cpp, TypeCheckDeclPrimary.cpp and lib/Parse/ParseDecl.cpp.

/// Kinds of declarations, as a set.
private struct SwlOn: OptionSet {
    let rawValue: UInt32
    static let function = SwlOn(rawValue: 1), accessor = SwlOn(rawValue: 2), variable = SwlOn(rawValue: 4), `subscript` = SwlOn(rawValue: 8)
    static let initializer = SwlOn(rawValue: 16), deinitializer = SwlOn(rawValue: 32), `struct` = SwlOn(rawValue: 64), `class` = SwlOn(rawValue: 128)
    static let `enum` = SwlOn(rawValue: 256), `protocol` = SwlOn(rawValue: 512), `extension` = SwlOn(rawValue: 1024), alias = SwlOn(rawValue: 2048)
    static let associated = SwlOn(rawValue: 4096), element = SwlOn(rawValue: 8192), `operator` = SwlOn(rawValue: 16384), macro = SwlOn(rawValue: 32768)
    static let storage: SwlOn = [.variable, .subscript]
    static let nominal: SwlOn = [.struct, .class, .enum, .protocol]

    init(rawValue: UInt32) { self.rawValue = rawValue }
    init(_ kind: SwlDeclKind) {
        switch kind {
        case .function: self = .function
        case .accessor: self = .accessor
        case .variable: self = .variable
        case .subscript: self = .subscript
        case .initializer: self = .initializer
        case .deinitializer: self = .deinitializer
        case .struct: self = .struct
        case .class: self = .class
        case .enum: self = .enum
        case .protocol: self = .protocol
        case .extension: self = .extension
        case .typealias: self = .alias
        case .associatedType: self = .associated
        case .enumElement: self = .element
        case .infixOperator, .prefixOperator, .postfixOperator, .precedenceGroup: self = .operator
        case .macro: self = .macro
        case .module, .genericParam: self = []
        }
    }
    /// What a modifier can be on; nil for one that isn't a declaration's.
    static func of(_ modifier: String, isForSetter: Bool) -> SwlOn? {
        switch modifier {
        case "private", "fileprivate", "internal", "package", "public", "open":
            return isForSetter ? .storage : [.function, .accessor, .extension, .nominal, .alias, .storage, .initializer, .macro]
        case "final": return [.class, .function, .accessor, .storage]
        case "required", "convenience": return .initializer
        case "optional": return [.initializer, .function, .accessor, .storage]
        case "lazy", "weak", "unowned", "_const": return .variable
        case "dynamic": return [.function, .accessor, .storage, .initializer]
        case "infix", "prefix", "postfix": return [.function, .operator]
        case "__consuming", "mutating", "nonmutating", "consuming", "borrowing": return [.function, .accessor]
        case "override": return [.function, .accessor, .storage, .initializer, .associated]
        case "indirect": return [.enum, .element]
        case "nonisolated": return [.function, .initializer, .deinitializer, .storage, .nominal, .extension]
        case "static", "class": return [.function, .storage]
        case "yielding": return .accessor
        default: return nil
        }
    }
}

extension SwlSema {
    private func modifiers(of decl: SwlDecl) -> DeclModifierListSyntax? {
        guard let syntax = decl.syntax else { return nil }
        switch decl.kind {
        case .enumElement: return syntax.parent?.parent?.as(EnumCaseDeclSyntax.self)?.modifiers
        case .struct: return syntax.as(StructDeclSyntax.self)?.modifiers
        case .class: return syntax.as(ClassDeclSyntax.self)?.modifiers
        case .enum: return syntax.as(EnumDeclSyntax.self)?.modifiers
        case .protocol: return syntax.as(ProtocolDeclSyntax.self)?.modifiers
        case .extension: return syntax.as(ExtensionDeclSyntax.self)?.modifiers
        case .typealias: return syntax.as(TypeAliasDeclSyntax.self)?.modifiers
        case .associatedType: return syntax.as(AssociatedTypeDeclSyntax.self)?.modifiers
        case .function: return syntax.as(FunctionDeclSyntax.self)?.modifiers
        case .initializer: return syntax.as(InitializerDeclSyntax.self)?.modifiers
        case .deinitializer: return syntax.as(DeinitializerDeclSyntax.self)?.modifiers
        case .accessor: return syntax.as(AccessorDeclSyntax.self)?.modifiers
        case .variable: return syntax.as(VariableDeclSyntax.self)?.modifiers
        case .subscript: return syntax.as(SubscriptDeclSyntax.self)?.modifiers
        case .macro: return syntax.as(MacroDeclSyntax.self)?.modifiers
        case .infixOperator, .prefixOperator, .postfixOperator, .precedenceGroup, .module, .genericParam: return nil
        }
    }
    /// Whether it is the first of those that its syntax declares: what they share is said once.
    private func isFirst(_ decl: SwlDecl) -> Bool {
        if decl.kind == .variable { return decl.patternPath.allSatisfy { $0 == 0 } && decl.binding.map { $0.id == decl.syntax?.as(VariableDeclSyntax.self)?.bindings.first?.id } ?? true }
        if decl.kind == .enumElement { return decl.syntax?.as(EnumCaseElementSyntax.self)?.id == decl.syntax?.parent?.parent?.as(EnumCaseDeclSyntax.self)?.elements.first?.id }
        return true
    }
    /// Directly in a function or a statement, not in a local type.
    func isInBody(_ decl: SwlDecl) -> Bool { !decl.isInTypeContext && decl.isLocal }
    private func contextText(_ decl: SwlDecl) -> String {
        switch decl.nominalParent?.kind {
        case .struct: return "structs"
        case .enum: return "enums"
        case .protocol: return "protocols"
        default: return "classes"
        }
    }
    func kindName(_ decl: SwlDecl) -> String {
        switch decl.kind {
        case .variable: return decl.isInTypeContext ? "property" : "variable"
        case .subscript: return "subscript"
        case .initializer: return "initializer"
        case .function: return decl.isInTypeContext ? "method" : "function"
        default: return "declaration"
        }
    }

    // MARK: Modifiers

    /// Those of a declaration that mean nothing on it, or not there.
    func checkModifiers(_ decl: SwlDecl) {
        guard !decl.modifiers.contains(.implicit), isFirst(decl), let list = modifiers(of: decl), !list.isEmpty else { return }
        let on = SwlOn(decl.kind), local = isInBody(decl), nominal = decl.nominalParent, parent = decl.parent
        let isInProtocol = parent?.kind == .protocol, isInClass = nominal?.kind == .class
        var seen: [String] = []
        for modifier in list {
            let text = modifier.name.text, detail = modifier.detail?.detail.text, isForSetter = detail == "set"
            func say(_ message: String) { report(message, modifier, in: decl, id: "modifier") }
            let access = ["private", "fileprivate", "internal", "package", "public", "open"].contains(text)
            // `public private(set)` has two things to say.
            let role = access ? (isForSetter ? "access(set)" : "access") : text == "unowned" || text == "weak" ? "ownership" : text
            if seen.contains(role), role != "static", role != "class" { say("duplicate modifier"); continue }
            seen.append(role)
            guard let allowed = SwlOn.of(text, isForSetter: isForSetter) else { continue }
            if text == "static" || text == "class" {
                if allowed.isDisjoint(with: on) { say("declaration cannot be marked '\(text)'") }
                else if seen.dropLast().contains(where: { $0 == "static" || $0 == "class" }) { say("'\(text)' cannot appear after another 'static' or 'class' keyword") }
                else if decl.kind != .subscript, !decl.isInTypeContext { say("\(text) \(kindName(decl)) may only be declared on a type") }
                else if text == "class", let nominal, nominal.kind != .class { say("class \(kindName(decl)) is only allowed within classes; use 'static' to declare a static one") }
                continue
            }
            if access, local { say("'\(text)' can only be used in a non-local scope"); continue }
            if allowed.isDisjoint(with: on) { say("'\(text)' modifier cannot be applied to this declaration"); continue }
            switch text {
            case "final":
                if decl.kind == .class { if decl.writtenAccess == .open { say("a class cannot be both 'final' and 'open'") } }
                else if !isInClass { say("only classes and class members may be marked with 'final'") }
                else if decl.writtenAccess == .open { say("a \(kindName(decl)) cannot be both 'final' and 'open'") }
                else if decl.modifiers.contains(.static), parent?.kind != .extension { say("static declarations are already final") }
            case "required":
                if !isInClass { say("'required' initializer in non-class type") }
                else if parent?.kind == .extension { say("'required' initializer must be declared directly in a class, not in an extension") }
            case "convenience": if !isInClass { say("initializers in \(contextText(decl)) are not marked with 'convenience'") }
            case "optional": say(isInProtocol ? "'optional' requirements are an Objective-C compatibility feature, which is not supported" : "'optional' can only be applied to protocol members")
            case "override":
                if let parent, parent.kind != .class, parent.kind != .protocol, !(parent.kind == .extension && (isInClass || nominal?.kind == .protocol)) { say("'override' can only be specified on class members") }
                else if nominal?.kind == .protocol, parent?.kind == .extension || overriddenRequirements(by: decl).isEmpty { say("\(kindName(decl)) does not override any \(kindName(decl)) from its parent protocol") }
            case "lazy":
                if decl.modifiers.contains(.let) { say("'lazy' cannot be used on a let") }
                else if isInProtocol { say("'lazy' isn't allowed on a protocol requirement") }
                else if decl.isStatic || !decl.isInTypeContext && !local { say("'lazy' cannot be used on an already-lazy global") }
                else if !decl.modifiers.isDisjoint(with: [.weak, .unowned, .unmanaged]) { say("lazy variables must be strong references") }
                else if decl.binding?.initializer == nil { say("lazy properties must have an initializer") }
            case "infix": if decl.kind == .function { say("'infix' modifier is not required or allowed on func declarations") }
            case "prefix", "postfix":
                if seen.contains(text == "prefix" ? "postfix" : "prefix") || seen.contains("infix") { say("'\(text)' contradicts the previous modifier") }
                if decl.kind == .function {
                    if case .identifier = decl.syntax?.as(FunctionDeclSyntax.self)?.name.tokenKind { say("'\(text)' requires a function with an operator identifier") }
                    else if decl.labels.count != 1 { say("'\(text)' requires a function with one argument") }
                }
            case "mutating", "nonmutating", "consuming", "borrowing", "__consuming": checkMutation(decl, text, seen, modifier)
            case "_const": if !decl.modifiers.contains(.let), !isInProtocol { say("'_const' may only be used on 'let' declarations") }
                else if decl.isInTypeContext, !decl.isStatic { say("'static' is required for a '_const' variable declaration") }
            case "nonisolated":
                if modifier.detail == nil, decl.kind == .variable, !decl.modifiers.contains(.let), !isInProtocol, isStored(decl) || decl.accessors.contains(where: { $0.accessorKind == .willSet || $0.accessorKind == .didSet }) {
                    say("'nonisolated' cannot be applied to mutable stored properties")
                }
            case "private", "fileprivate", "internal", "package", "public", "open": checkAccess(decl, text, isForSetter: isForSetter, modifier)
            default: break
            }
        }
    }

    /// Those of a local variable, which isn't made like a member.
    func checkLocalModifiers(_ list: DeclModifierListSyntax, isLet: Bool, _ decl: SwlDecl) {
        for modifier in list where !["weak", "unowned", "nonisolated", "_const", "dynamic"].contains(modifier.name.text) {
            report(modifier.name.text == "final" ? "only classes and class members may be marked with 'final'" : "'\(modifier.name.text)' cannot be used on a local variable", modifier, in: decl, id: "modifier")
        }
        for modifier in list where modifier.name.text == "_const" && !isLet || modifier.name.text == "nonisolated" && modifier.detail == nil {
            report(isLet || modifier.name.text != "_const" ? "'nonisolated' cannot be applied to local variables" : "'_const' may only be used on 'let' declarations", modifier, in: decl, id: "modifier")
        }
    }

    func checkLocalAttributes(_ list: AttributeListSyntax, _ decl: SwlDecl) {
        var seen: [SwlName] = []
        for case .attribute(let syntax) in list {
            let text = syntax.attributeName.trimmedDescription, name = types.name(text)
            func say(_ message: String) { report(message, syntax, in: decl, id: "attribute") }
            guard let known = attributeKinds[text == "_section" ? types.name("section") : name] else { continue }
            if known.on == 0 { say("attribute '@\(text)' can only be applied to types, not declarations"); continue }
            if known.on & SwlOn.variable.rawValue == 0 || text == "inlinable" { say("'@\(text)' attribute cannot be applied to this declaration"); continue }
            if seen.contains(name), !known.isRepeatable { say("duplicate attribute"); continue }
            seen.append(name)
            switch text {
            case "usableFromInline", "_silgen_name", "_section", "section", "_cdecl", "_extern", "_exported": say("'@\(text)' can only be used in a non-local scope")
            case "exclusivity": say("'@exclusivity' can only be used on class properties, static properties and global variables")
            case "available" where syntax.arguments?.tokens(viewMode: .sourceAccurate).map(\.text).starts(with: ["*", ",", "unavailable"]) == true: say("stored properties cannot be marked unavailable with '@available'")
            default: checkArguments(of: SwlAttribute(name: name, syntax: syntax), decl, say)
            }
        }
    }

    private func checkMutation(_ decl: SwlDecl, _ text: String, _ seen: [String], _ node: DeclModifierSyntax) {
        func say(_ message: String) { report(message, node, in: decl, id: "modifier") }
        guard let nominal = decl.nominalParent else { return say("'\(text)' is only valid on methods") }
        if let other = seen.dropLast().first(where: { ["mutating", "nonmutating", "consuming", "borrowing", "__consuming"].contains($0) }) {
            return say("method must not be declared both \(other) and \(text)")
        }
        if text == "mutating" || text == "nonmutating" {
            if nominal.kind == .class { return say("'\(text)' is not valid on methods in classes") }
            if nominal.kind == .protocol, let signature = signature(of: nominal), signature.isClass(types.param(0, 0)) { return say("'\(text)' is not valid on methods in class-bound protocols") }
        }
        if decl.isStatic { return say("static functions must not be declared \(text)") }
        if decl.kind == .accessor, text == "consuming" || text == "__consuming" || text == "borrowing" && decl.accessorKind == .mutate,
           decl.accessorKind == .borrow || decl.accessorKind == .mutate { say("a '\(decl.accessorKind.text)' accessor cannot be marked '\(text)'") }
    }

    private func checkAccess(_ decl: SwlDecl, _ text: String, isForSetter: Bool, _ node: DeclModifierSyntax) {
        func say(_ message: String) { report(message, node, in: decl, id: "access") }
        guard let level = SwlAccess(text) else { return }
        if decl.kind == .extension {
            if decl.inheritance?.inheritedTypes.isEmpty == false { return say("'\(text)' modifier cannot be used with extensions that declare protocol conformances") }
            if level == .open { return say("extensions cannot be declared 'open'; declare individual members as 'open' instead") }
            if let nominal = decl.extended, level > access(of: nominal) { return say("extension of \(access(of: nominal).text) type cannot be declared \(text)") }
        }
        if decl.kind == .accessor { return say("'\(text)' modifier cannot be applied to an accessor") }
        if decl.parent?.kind == .protocol { return say("'\(text)' modifier cannot be used in protocols") }
        if level == .package, packageName == nil { return say("the package access level requires a package name") }
        if isForSetter {
            if storage(of: decl).write == .immutable { return say("'\(text)(set)' modifier cannot be applied to read-only \(decl.kind == .subscript ? "subscripts" : "variables")") }
            if level > access(of: decl) { say("\(access(of: decl).text) \(kindName(decl)) cannot have \(text == "internal" || text == "open" ? "an" : "a") \(text) setter") }
            return
        }
        if level == .open, decl.kind != .class, decl.kind != .extension {
            guard decl.kind == .function || decl.kind.isStorage, decl.nominalParent?.kind == .class, !decl.modifiers.contains(.static) else {
                return say("only classes and overridable class members can be declared 'open'; use 'public'")
            }
            if decl.modifiers.contains(.final) { return }
            if decl.modifiers.contains(.let) { say("'let' properties are implicitly 'final'; use 'public' instead of 'open'") }
            else if decl.nominalParent!.modifiers.contains(.final) { say("members of 'final' classes are implicitly 'final'; use 'public' instead of 'open'") }
        }
    }

    // MARK: Members

    /// A declaration where there can't be one, or without what it needs there.
    func checkPlacement(_ decl: SwlDecl) {
        guard !decl.modifiers.contains(.implicit), let parent = decl.parent, decl.file >= 0 else { return }
        func say(_ message: String) { report(message, decl, id: "place") }
        let nominal = decl.nominalParent, local = isInBody(decl), isRequirement = parent.kind == .protocol
        if isReserved(decl.name) { say(reservedMessage(decl.name)) }
        if decl.kind != .extension, decl.kind != .protocol, decl.kind != .associatedType, decl.whereClause != nil, signature(of: decl)?.params.isEmpty ?? true { say("'where' clause cannot be applied to a non-generic top-level declaration") }
        // `foo.Type` and `foo.Protocol` are something else. A function's name has its labels.
        if nominal != nil || isRequirement, decl.kind != .function, decl.kind != .accessor, decl.kind != .enumElement || params(of: decl).isEmpty {
            let name = types.text(decl.name)
            if name == "Type" || name == "Protocol", !isEscaped(decl) { say("type member must not be named '\(name)', since it would conflict with the 'foo.\(name)' expression") }
        }
        switch decl.kind {
        case .extension:
            if parent.kind != .module { say("an extension is only valid at file scope") }
            if let nominal = decl.extended {
                if nominal.kind == .protocol, inherited(by: decl).contains(where: { $0.suppressed == nil }) { say("extension of protocol '\(types.text(nominal.name))' cannot declare inheritance relationship") }
                for entry in inherited(by: decl) {
                    if let proto = entry.suppressed { say("cannot suppress '\(types.text(proto.name))' in extension") }
                    else if types.kind(entry.type) == .existential, let id = types.existentialProtocols(entry.type).first, isInvertible(decls[Int(id)]), nominal.kind != .protocol { checkConditions(decl, nominal, decls[Int(id)]) }
                }
                if decl.whereClause != nil, nominal.kind != .protocol, signature(of: nominal)?.params.isEmpty ?? true { say("'where' clause cannot be applied to a non-generic top-level declaration") }
            }
        case .infixOperator, .prefixOperator, .postfixOperator, .precedenceGroup:
            if parent.kind != .module { say("'\(decl.kind == .precedenceGroup ? "precedencegroup" : "operator")' may only be declared at file scope") }
            if decl.kind == .precedenceGroup { checkGroup(decl) }
            else if decl.kind != .infixOperator, !decl.precedenceGroup.isEmpty { say("only infix operators may declare a precedence") }
        case .struct, .class, .enum, .protocol:
            if let nominal, nominal.kind == .protocol { say("type '\(types.text(decl.name))' cannot be nested in \(isRequirement ? "protocol" : "protocol extension of") '\(types.text(nominal.name))'") }
            else if decl.kind == .protocol, parent.kind != .module, let signature = signature(of: parent), !signature.params.isEmpty {
                say("protocol '\(types.text(decl.name))' cannot be nested in a generic context")
            }
            checkDistinct(decl)
            checkHasInitializer(decl)
            checkClauses(decl)
            if decl.kind == .enum { checkRawElements(decl) }
        case .typealias: checkDistinct(decl)
        case .enumElement:
            var seen: Set<SwlName> = []
            for p in decl.syntax?.as(EnumCaseElementSyntax.self)?.parameterClause?.parameters ?? [] {
                if let first = p.firstName, let second = p.secondName, first.tokenKind != .wildcard { report("enum case cannot have keyword arguments", second, in: decl, id: "parameter") }
                guard let token = p.secondName ?? p.firstName, token.tokenKind != .wildcard else { continue }
                if !seen.insert(name(token)).inserted { report("invalid redeclaration of '\(token.text)'", token, in: decl, id: "redeclaration") }
            }
        case .variable: checkVariable(decl, local: local)
        case .subscript:
            checkAccessors(decl)
            checkParameters(decl)
        case .function, .initializer, .deinitializer:
            checkBody(decl)
            checkParameters(decl)
            if decl.kind == .function { checkOperator(decl, local: local) }
            if isRequirement, decl.whereClause != nil, let own = signature(of: decl), let outer = signature(of: parent) {
                // A requirement can't say more about the type than its protocol does.
                for r in own.requirements where types.rootParam(r.subject) == types.param(0, 0) {
                    if !r.type.isNone, types.contains(r.type, { self.types.kind($0) == .param && $0 != self.types.param(0, 0) }) { continue }
                    if !isSatisfied(r, outer) { say("requirement '\(fullName(decl))' cannot add a constraint on 'Self'"); break }
                }
            }
            if decl.modifiers.contains(.rethrows), !params(of: decl).contains(where: { throwsFunction($0.type) }), nominal?.kind != .protocol || !has(nominal!, types.name("rethrows")) {
                say("'rethrows' function must take a throwing function argument")
            }
            if decl.kind == .initializer, parent.kind == .extension, nominal?.kind == .class, !decl.modifiers.contains(.convenience), decl.modifiers.isDisjoint(with: [.required]) {
                say("designated initializer cannot be declared in an extension of '\(types.text(nominal!.name))'; did you mean this to be a convenience initializer?")
            }
        default: break
        }
    }

    /// A function that throws, or something with one in it.
    private func throwsFunction(_ type: SwlType) -> Bool {
        var stack = [type]
        while let t = stack.popLast() {
            switch types.kind(t) {
            case .function: if SwlFunctionFlags(rawValue: types.payload(t)).contains(.throwing) { return true }
            case .tuple: stack += types.tupleElements(t).map(\.type)
            case .nominal: if decls[Int(types.payload(t))] === known("Optional") { stack.append(types.typeOperand(t, 0)) }
            default: break
            }
        }
        return false
    }
    /// `extension Box: Copyable where T: Copyable` can only depend on that, and has to say it
    /// of each parameter that needn't be.
    private func checkConditions(_ decl: SwlDecl, _ nominal: SwlDecl, _ proto: SwlDecl) {
        guard let base = signature(of: nominal), let mine = signature(of: decl) else { return }
        let name = types.text(proto.name)
        for r in mine.requirements where !base.requirements.contains(r) {
            if r.kind == .conformance, isInvertible(r.proto!) { continue }
            report("conditional conformance to suppressible protocol '\(name)' cannot depend on '\(shown(r.subject))'", decl, id: "conditions")
        }
        for param in contextParams(of: nominal) where !param.modifiers.contains(.value) && !base.conforms(type(of: param), to: proto) {
            let isSaid = decl.whereClause?.requirements.contains { entry in
                guard case .conformanceRequirement(let r) = entry.requirement, r.leftType.trimmedDescription == types.text(param.name) else { return false }
                let all = r.rightType.as(CompositionTypeSyntax.self)?.elements.map(\.type) ?? [r.rightType]
                return all.contains { self.nominal(namedBy: $0.as(SuppressedTypeSyntax.self)?.type ?? $0, from: decl) === proto }
            } ?? false
            if !isSaid { report("conditional conformance to '\(name)' must explicitly state whether '\(types.text(param.name))' is required to conform to '\(name)' or not", decl, id: "conditions") }
        }
    }
    /// Inheritance and parameter clauses that contradict themselves.
    private func checkClauses(_ decl: SwlDecl) {
        if let entries = decl.inheritance?.inheritedTypes, !entries.isEmpty {
            let list = inherited(by: decl)
            for entry in list {
                guard let proto = entry.suppressed else { continue }
                let name = types.text(proto.name)
                if decl.kind == .class { report("classes cannot be '~\(name)'", entry.syntax, in: decl, id: "inheritance") }
                else if decl.kind != .protocol, list.contains(where: { $0.suppressed == nil && types.kind($0.type) == .existential && types.existentialProtocols($0.type) == [proto.id] }) {
                    report("'\(types.text(decl.name))' required to be '\(name)' but is marked with '~\(name)'", entry.syntax, in: decl, id: "inheritance")
                }
            }
        }
        if decl.kind != .protocol, genericParams(of: decl).filter({ $0.modifiers.contains(.pack) }).count > 1 { report("generic type cannot declare more than one type pack", decl, id: "generic") }
        if decl.kind == .protocol, let primary = decl.syntax?.as(ProtocolDeclSyntax.self)?.primaryAssociatedTypeClause {
            var seen: Set<SwlName> = []
            for p in primary.primaryAssociatedTypes where !seen.insert(name(p.name)).inserted { report("duplicate primary associated type name '\(p.name.text)'", p, in: decl, id: "generic") }
            for p in primary.primaryAssociatedTypes where !([decl] + allInheritedProtocols(of: decl)).contains(where: { $0.members.contains { $0.kind == .associatedType && $0.name == name(p.name) } }) {
                report("an associated type named '\(p.name.text)' must be declared in the protocol '\(types.text(decl.name))' or a protocol it inherits", p, in: decl, id: "generic")
            }
        }
        for d in decl.members.filter({ $0.kind == .deinitializer }).dropFirst() { report("invalid redeclaration of 'deinit'", d, id: "redeclaration") }
    }

    private func checkRawElements(_ decl: SwlDecl) {
        let raw = rawType(of: decl), elements = decl.members.filter { $0.kind == .enumElement }
        if elements.isEmpty, !raw.isNone { report("an enum with no cases cannot declare a raw type", decl, id: "raw") }
        for e in elements {
            guard let syntax = e.syntax?.as(EnumCaseElementSyntax.self) else { continue }
            if let value = syntax.rawValue, raw.isNone { report("enum case cannot have a raw value if the enum does not have a raw type", value, in: decl, id: "raw") }
            if let clause = syntax.parameterClause {
                if clause.parameters.isEmpty { report("enum element with associated values must have at least one associated value", clause, in: decl, id: "raw") }
                else if !raw.isNone { report("enum with raw type cannot have cases with arguments", e, id: "raw") }
            }
        }
    }

    private func checkBody(_ decl: SwlDecl) {
        let isRequirement = decl.parent?.kind == .protocol
        guard let syntax = decl.syntax else { return }
        let body: CodeBlockSyntax?
        switch decl.kind {
        case .function: body = syntax.as(FunctionDeclSyntax.self)?.body
        case .initializer: body = syntax.as(InitializerDeclSyntax.self)?.body
        case .deinitializer: body = syntax.as(DeinitializerDeclSyntax.self)?.body
        default: return
        }
        if decl.kind == .initializer, let clause = syntax.as(InitializerDeclSyntax.self)?.signature.returnClause { report("initializers cannot have a result type", clause, in: decl, id: "body") }
        if isRequirement {
            if let body { report("protocol \(decl.kind == .initializer ? "initializers" : "methods") must not have bodies", body.leftBrace, in: decl, id: "body") }
        } else if body == nil, !decl.attributes.contains(where: { ["_extern", "_silgen_name"].contains(types.text($0.name)) }) {
            report(decl.kind == .function ? "expected '{' in body of function declaration" : decl.kind == .initializer ? "initializer requires a body" : "deinitializer requires a body", decl, id: "body")
        }
    }

    private func checkVariable(_ decl: SwlDecl, local: Bool) {
        guard let binding = decl.binding else { return }
        func say(_ message: String) { report(message, decl, id: "storage") }
        let parent = decl.parent!, nominal = decl.nominalParent
        checkAccessors(decl)
        checkOwnership(decl)
        if parent.kind == .protocol {
            if binding.initializer != nil { say("initial value is not allowed here") }
            return
        }
        let isObserved = decl.accessors.contains { $0.accessorKind == .willSet || $0.accessorKind == .didSet }
        guard isStored(decl) || decl.modifiers.contains(.lazy) || isObserved else { return }
        if decl.modifiers.contains(.let), isObserved { say("'let' declarations cannot be observing properties") }
        // What it observes is the superclass's.
        if decl.isStatic, isObserved, storage(of: decl).write == .inheritedWithObservers { return }
        if decl.isStatic {
            if parent.kind == .extension, nominal?.kind == .protocol { say("static stored properties not supported in protocol extensions") }
            else if let signature = signature(of: parent), signature.params.contains(where: { types.isTypeParameter(signature.reduce($0)) }) { say("static stored properties not supported in generic types") }
            else if decl.modifiers.contains(.class) { say("class stored properties not supported in classes; did you mean 'static'?") }
        } else if parent.kind == .extension { return say("extensions must not contain stored properties") }
        else if parent.kind == .enum { return say("enums must not contain stored properties") }
        // `static var x: Int`, or one of a module: nothing would ever give it a value.
        let isExtern = decl.attributes.contains { ["_extern", "_silgen_name", "_hasStorage"].contains(types.text($0.name)) }
        if hasInitialValue(decl) || isExtern { return }
        // Without a type, or with a wrong one, that is what is said.
        if decl.typeSyntax == nil || variableType(of: decl).isError { return }
        if decl.isStatic { say("static \(decl.modifiers.contains(.let) ? "'let'" : "'var'") declaration requires an initializer expression or an explicitly stated getter") }
        else if parent.kind == .module, !decl.modifiers.contains(.inStatement), !isMainFile(decl) { say("global \(decl.modifiers.contains(.let) ? "'let'" : "'var'") declaration requires an initializer expression or an explicitly stated getter") }
        else if isObserved, !decl.isInTypeContext { say("non-member observing properties require an initializer") }
    }

    /// `main.swift`, or a program's only file with statements outside of declarations: its
    /// variables get their values in order, as a function's do.
    private func isMainFile(_ decl: SwlDecl) -> Bool { isMain(front.files[Int(decl.file)]) }
    func isMain(_ file: SwlFile) -> Bool {
        if file.path == "main.swift" || file.path.hasSuffix("/main.swift") { return true }
        if front.modules.first(where: { $0.files.contains { $0 === file } })?.files.count != 1 { return false }
        return file.resolved.statements.contains { if case .decl = $0.item { return false }; return true }
    }

    /// Statements in a file that isn't the main one would never run.
    func isMainOrEmpty(_ file: SwlFile) -> Bool {
        if isMain(file) { return true }
        var isEmpty = true
        for item in file.resolved.statements {
            switch item.item {
            case .decl: continue
            case .stmt: report("statements are not allowed at the top level", item, file, id: "place")
            case .expr: report("expressions are not allowed at the top level", item, file, id: "place")
            }
            isEmpty = false
        }
        return isEmpty
    }

    func checkOwnership(_ decl: SwlDecl) {
        let isWeak = decl.modifiers.contains(.weak)
        guard isWeak || !decl.modifiers.isDisjoint(with: [.unowned, .unmanaged]) else { return }
        let type = variableType(of: decl), word = isWeak ? "weak" : "unowned"
        if type.isError { return }
        var object = type
        if let optional = known("Optional"), types.kind(type) == .nominal, types.payload(type) == optional.id { object = types.typeOperand(type, 0) }
        if isWeak, object == type { return report("'weak' variable should have optional type '\(shown(type))?'", decl, id: "ownership") }
        if !allowsOwnership(object, signature(of: decl.parent!)) { report("'\(word)' may only be applied to class and class-bound protocol types, not '\(shown(object))'", decl, id: "ownership") }
    }
    private func allowsOwnership(_ type: SwlType, _ signature: SwlSignature?) -> Bool {
        if type.isError { return true }
        if types.kind(type) == .dynamicSelf || types.kind(type) == .builtin { return true }
        return types.isTypeParameter(type) ? signature?.isClass(type) ?? false : isClassType(type)
    }

    /// A class whose stored properties have no values needs an initialiser of its own.
    private func checkHasInitializer(_ decl: SwlDecl) {
        guard decl.kind == .class else { return }
        let written = decl.members.filter { $0.kind == .initializer && !$0.modifiers.contains(.implicit) }
        if written.contains(where: { !$0.modifiers.contains(.convenience) }) {
            // Those of the superclass that this one would only have as traps.
            _ = members(named: names.`init`, of: decl)
            guard let last = written.last?.syntax, let missing = decl.synthesized.first(where: { $0.isStub && $0.modifiers.contains(.required) }) else { return }
            let end = front.files[Int(decl.file)].range(of: last).end
            report("'required' initializer '\(fullName(missing))' must be provided by a subclass", file: decl.file, SwlRange(Int(end), Int(end)), "initializer")
            return
        }
        let empty = decl.members.filter { $0.kind == .variable && !$0.isStatic && isStored($0) && !isInitialized($0) && !$0.modifiers.contains(.override) }
        if !empty.isEmpty { report("class '\(types.text(decl.name))' has no initializers", decl, id: "initializer") }
    }

    // MARK: Accessors

    private func checkAccessors(_ decl: SwlDecl) {
        let isRequirement = decl.parent?.kind == .protocol
        let block = decl.kind == .subscript ? decl.syntax?.as(SubscriptDeclSyntax.self)?.accessorBlock : decl.patternPath.isEmpty ? decl.binding?.accessorBlock : nil
        let what = decl.kind == .subscript ? "subscript" : "variable"
        guard let block else {
            if decl.kind == .subscript { report("subscript must have accessors specified", decl, id: "accessor") }
            else if isRequirement { report("property in protocol must have explicit { get } or { get set } specifier", decl, id: "accessor") }
            return
        }
        if decl.accessors.isEmpty { return report("\(what) must have accessors specified", block, in: decl, id: "accessor") }
        var seen: [SwlAccessorKind: SwlDecl] = [:]
        for accessor in decl.accessors {
            let kind = accessor.accessorKind
            func say(_ message: String) { report(message, accessor, id: "accessor") }
            checkModifiers(accessor)
            let syntax = accessor.syntax?.as(AccessorDeclSyntax.self)
            if seen[kind] != nil { say("\(what) already has a '\(kind.text)' accessor"); continue }
            seen[kind] = accessor
            if isRequirement {
                if syntax == nil { say("property in protocol must have explicit { get } or { get set } specifier") }
                else if syntax?.body != nil { say("protocol property must not have a body for its '\(kind.text)'") }
                if ![.get, .set, .read, .modify, .borrow, .mutate, .yieldingBorrow, .yieldingMutate].contains(kind) { say("expected 'get' or 'set' in a protocol property") }
            } else if let syntax, syntax.body == nil, !decl.attributes.contains(where: { ["_extern", "_silgen_name", "_hasStorage"].contains(types.text($0.name)) }) {
                say("expected '{' to start the definition of '\(kind.text)'")
            }
            if let async = syntax?.effectSpecifiers?.asyncSpecifier, decl.module !== swift { report(Self.noConcurrency, async, in: accessor, id: "concurrency") }
            if let effects = syntax?.effectSpecifiers, effects.throwsClause != nil || effects.asyncSpecifier != nil, kind != .get { say("'\(kind.text)' accessor cannot have specifier 'throws' or 'async'") }
            if let parameters = syntax?.parameters, kind != .set, kind != .willSet, kind != .didSet, kind != .`init` { report("'\(kind.text)' accessor cannot have a parameter", parameters, in: decl, id: "accessor") }
        }
        func has(_ list: SwlAccessorKind...) -> SwlDecl? { decl.accessors.first { list.contains($0.accessorKind) } }
        let reads = [has(.get), has(.read), has(.yieldingBorrow), has(.unsafeAddress), has(.borrow)].compactMap { $0 }
        let writes = [has(.set), has(.modify), has(.yieldingMutate), has(.unsafeMutableAddress), has(.mutate)].compactMap { $0 }
        if let observer = has(.willSet, .didSet) {
            if decl.kind == .subscript { report("'\(observer.accessorKind.text)' is not allowed in subscripts", observer, id: "accessor") }
            else if !(reads + writes).isEmpty { report("'\(observer.accessorKind.text)' cannot be provided together with a '\((reads + writes)[0].accessorKind.text)'", observer, id: "accessor") }
            return
        }
        if has(.`init`) != nil, reads.isEmpty, writes.isEmpty { return }
        if reads.isEmpty, let write = writes.first { report("\(what) with a '\(write.accessorKind.text)' must also have a getter", write, id: "accessor") }
        if decl.modifiers.contains(.let) { report("'let' declarations cannot be computed properties", decl, id: "accessor") }
        if isRequirement { return }
        if decl.binding?.initializer != nil { report("variable with getter/setter cannot have an initial value", decl, id: "accessor") }
        // Two ways to do one thing.
        if reads.count > 1 { report("\(what) cannot provide both a '\(reads[0].accessorKind.text)' accessor and a '\(reads[1].accessorKind.text)' accessor", reads[1], id: "accessor") }
        if has(.unsafeMutableAddress) != nil, writes.count > 1 { report("\(what) cannot provide both an 'unsafeMutableAddress' accessor and another one that writes", writes[0], id: "accessor") }
        if let getter = has(.get), !writes.isEmpty, getter.modifiers.contains(.throwing) || getter.modifiers.contains(.async) { report("'set' accessor is not allowed on a property with a 'get' accessor that is 'async' or 'throws'", writes[0], id: "accessor") }
    }

    // MARK: Parameters

    /// Generic parameters with one name.
    private func checkDistinct(_ decl: SwlDecl) {
        guard let clause = decl.genericClause else { return }
        var seen: Set<SwlName> = []
        for p in clause.parameters {
            if !seen.insert(name(p.name)).inserted { report("invalid redeclaration of '\(p.name.text)'", p.name, in: decl, id: "redeclaration") }
            if isReserved(name(p.name)) { report(reservedMessage(name(p.name)), p.name, in: decl, id: "name") }
        }
    }

    private func checkParameters(_ decl: SwlDecl) {
        checkDistinct(decl)
        let list = params(of: decl)
        var seen: Set<SwlName> = [], afterVariadic = false
        for p in list {
            guard let syntax = p.syntax?.as(FunctionParameterSyntax.self) else { continue }
            if decl.kind == .subscript, p.flags.contains(.inout) { report("'inout' may only be used on function or initializer parameters", syntax, in: decl, id: "parameter") }
            if !p.name.isEmpty, decl.parent?.kind != .protocol, !seen.insert(p.name).inserted { report("invalid redeclaration of '\(types.text(p.name))'", syntax.secondName ?? syntax.firstName, in: decl, id: "redeclaration") }
            for name in [name(syntax.firstName), p.name] where isReserved(name) { report(reservedMessage(name), syntax, in: decl, id: "name") }
            for case .attribute(let attribute) in syntax.attributes {
                let text = attribute.attributeName.trimmedDescription
                guard let known = attributeKinds[types.name(text)], !swlParameterAttributes.contains(text) else { continue }
                report(known.on == 0 ? "attribute '@\(text)' can only be applied to types, not declarations" : "'@\(text)' attribute cannot be applied to this declaration", attribute, in: decl, id: "attribute")
            }
            let label = decl.kind == .subscript && syntax.secondName == nil ? .empty : p.label
            if afterVariadic, label.isEmpty { report("a parameter following a variadic parameter requires a label", syntax, in: decl, id: "parameter") }
            afterVariadic = syntax.ellipsis != nil
            guard let value = syntax.defaultValue else { continue }
            if syntax.ellipsis != nil { report("variadic parameter cannot have a default value", value, in: decl, id: "parameter") }
            else if p.flags.contains(.inout) { report("cannot provide default value to inout parameter '\(types.text(p.name))'", value, in: decl, id: "parameter") }
            else if decl.parent?.kind == .protocol { report("default argument not permitted in a protocol \(kindName(decl))", value, in: decl, id: "parameter") }
        }
        checkGenericParamsUsed(decl, list)
        if decl.kind == .function, decl.writtenAccess == .open, !genericParams(of: decl).isEmpty, decl.nominalParent?.kind == .class, !decl.modifiers.contains(.final) {
            report("generic instance method '\(types.text(decl.name))' in a class cannot be 'open' in Embedded Swift", decl, id: "embedded")
        }
    }

    /// `$x` is for what a property wrapper makes.
    func isReserved(_ name: SwlName) -> Bool {
        var text = types.text(name).utf8.makeIterator()
        guard text.next() == 0x24, let next = text.next() else { return false }
        return next < 0x30 || next > 0x39
    }
    func reservedMessage(_ name: SwlName) -> String {
        "cannot declare entity named '\(types.text(name))'; the '$' prefix is reserved for implicitly-synthesized declarations"
    }
    /// Whether a name is written in backticks.
    private func isEscaped(_ decl: SwlDecl) -> Bool {
        guard let syntax = decl.syntax else { return false }
        var name: TokenSyntax?
        if let d = syntax.as(StructDeclSyntax.self) { name = d.name }
        else if let d = syntax.as(EnumDeclSyntax.self) { name = d.name }
        else if let d = syntax.as(ClassDeclSyntax.self) { name = d.name }
        else if let d = syntax.as(ProtocolDeclSyntax.self) { name = d.name }
        else if let d = syntax.as(TypeAliasDeclSyntax.self) { name = d.name }
        else if let d = syntax.as(AssociatedTypeDeclSyntax.self) { name = d.name }
        else if let d = syntax.as(EnumCaseElementSyntax.self) { name = d.name }
        if name == nil, decl.kind == .variable, decl.file >= 0, decl.offset >= 0 { return front.files[Int(decl.file)].source[Int(decl.offset)] == 0x60 }
        return name?.text.utf8.first == 0x60
    }
    /// A parameter that no argument can say has no value in any call.
    private func checkGenericParamsUsed(_ decl: SwlDecl, _ list: [SwlParamDecl]) {
        let mine = genericParams(of: decl)
        guard !mine.isEmpty, let signature = signature(of: decl) else { return }
        // A type with an error may have named it.
        if decl.type.isError || list.contains(where: { $0.type.isError }) { return }
        // Port of checkReferencedGenericParams (lib/Sema/TypeCheckGeneric.cpp): `T.Element`
        // alone doesn't say what T is.
        func found(in type: SwlType) -> [SwlType] {
            if type.isNone || type.isError { return [] }
            var out: [SwlType] = [], open = [type], seen: Set<SwlType> = []
            while let t = open.popLast() {
                if !seen.insert(t).inserted { continue }
                if types.isTypeParameter(t) { out.append(t) } else { types.forEachOperand(t) { open.append($0) } }
            }
            return out
        }
        var used: Set<SwlType> = []
        func add(_ type: SwlType) { used.formUnion(found(in: type)) }
        for p in list { add(p.type) }
        add(decl.type)
        // The type around it is known from `self`.
        if let parent = decl.parent, decl.isInTypeContext { for p in contextParams(of: parent) { used.insert(type(of: p)) }; add(selfType(of: parent)); add(thrownType(of: decl)) }
        // What a used one's requirement names follows from it.
        var grows = true
        while grows {
            grows = false
            for r in signature.requirements {
                let named = found(in: r.subject) + (r.type.isNone ? [] : found(in: r.type))
                guard named.contains(where: { used.contains(types.rootParam($0)) }) else { continue }
                for t in named where types.kind(t) == .param && used.insert(t).inserted { grows = true }
            }
        }
        for p in mine where !used.contains(type(of: p)) {
            if signature.reduce(type(of: p)) != type(of: p) { continue }
            report("generic parameter '\(types.text(p.name))' is not used in function signature", p, id: "generic")
        }
    }

    // MARK: Operators

    private func checkOperator(_ decl: SwlDecl, local: Bool) {
        guard let name = decl.syntax?.as(FunctionDeclSyntax.self)?.name else { return }
        if case .identifier = name.tokenKind { return }
        if name.presence == .missing { return }
        func say(_ message: String) { report(message, name, in: decl, id: "operator") }
        let text = name.text
        if local { return say("operator functions can only be declared at global or in type scope") }
        if let nominal = decl.nominalParent, !decl.isStatic { return say("operator '\(text)' declared in type '\(types.text(nominal.name))' must be 'static'") }
        if decl.modifiers.contains(.class), !decl.modifiers.contains(.final), decl.nominalParent?.modifiers.contains(.final) == false { return say("operator '\(text)' declared in non-final class '\(types.text(decl.nominalParent!.name))' must be 'final'") }
        let count = decl.labels.count, isUnary = !decl.modifiers.isDisjoint(with: [.prefix, .postfix])
        if count == 1, !isUnary { return say("unary operator implementation must have a 'prefix' or 'postfix' modifier") }
        if count == 0 || count > 2 { return say("operators must have one or two arguments") }
        if text == "=" || text == "->" || count == 1 && (decl.modifiers.contains(.prefix) ? text == "&" || text == "?" || text == "<" : text == "!" || text == "?" || text == ">") { return say("cannot declare a custom operator '\(text)'") }
        let kind: SwlDeclKind = decl.modifiers.contains(.prefix) ? .prefixOperator : decl.modifiers.contains(.postfix) ? .postfixOperator : .infixOperator
        if let list = decl.syntax?.as(FunctionDeclSyntax.self)?.signature.parameterClause.parameters, let p = list.first(where: { $0.secondName != nil && $0.firstName.tokenKind != .wildcard }) {
            report("operator cannot have keyword arguments", p, in: decl, id: "operator")
        }
        if !(modules.contains { ($0.memberTable[decl.name] ?? []).contains { $0.kind == kind } }) { return say("operator implementation without matching operator declaration") }
        guard let nominal = decl.nominalParent else { return }
        // As upstream's isMemberOperator: a parameter of the type itself, or its metatype.
        let isOwn = params(of: decl).contains { p in
            var type = p.type
            if types.kind(type) == .metatype || types.kind(type) == .existentialMetatype { type = types.typeOperand(type, 0) }
            if types.kind(type) == .dynamicSelf || type.isError { return true }
            if types.kind(type) == .nominal { return types.payload(type) == nominal.id }
            if nominal.kind == .protocol { return type == types.param(0, 0) || decl.parent !== nominal && types.kind(type) == .existential && types.existentialProtocols(type).contains(nominal.id) }
            // `extension P where Self: C`, or a parameter that must be the type.
            return types.isTypeParameter(type) && nominal.kind == .class && signature(of: decl).map { s in !s.superclass(of: type).isNone && asSuperclass(s.superclass(of: type), of: selfType(of: nominal)) != nil } ?? false
        }
        if !isOwn { say("member operator '\(text)' must have at least one argument of type '\(types.text(nominal.name))'") }
    }
}

extension SwlAccess {
    init?(_ text: String) {
        switch text {
        case "private": self = .private
        case "fileprivate": self = .fileprivate
        case "internal": self = .internal
        case "package": self = .package
        case "public": self = .public
        case "open": self = .open
        default: return nil
        }
    }
}

/// What an attribute can be on: the kinds as the bits of `SwlOn`, in hexadecimal, and a `+`
/// where it can be there more than once. Made from upstream's DeclAttr.def; without
/// those that can be on anything.
private let swlAttributeKinds = """
    Sendable:13 _addressableForDependencies:3c0 _addressableSelf:1b _alignment:140 _alwaysEmitConformanceMetadata:200
    _alwaysEmitIntoClient:3f _assemblyVision:3c1 _backDeploy:3f+ _borrowed:c _cdecl:103 _compilerInitialized:4
    _disfavoredOverload:3f _dynamicReplacement:3f _eagerMove:3c5 _effects:33+ _expose:3d5+ _extern:5+ _fixed_layout:2c4
    _hasInitialValue:4 _hasMissingDesignatedInitializers:80 _hasStorage:4 _implementationOnly:3dd _implements:80f
    _inheritsConvenienceInitializers:80 _lexicalLifetimes:1 _lifetime:1b+ _marker:200 _moveOnly:3c0
    _neverEmitIntoClient:3f _noAllocation:3b _noEagerMove:3c5 _noExistentials:3b _noImplicitCopy:5 _noLocks:3b
    _noManualOwnership:3b _noObjCBridging:3b _noRuntime:3b _nonSendable:3c0+ _nonescapable:3c0 _nonoverride:101f
    _objcImplementation:433 _objcRuntimeName:80 _objc_non_lazy_realization:80 _optimize:3f _originallyDefinedIn:7c5+
    _owned:c _preInverseGenerics:43f _preInverseGenericsExceptCopyable:43f _projectedValueProperty:4 _rawLayout:40
    _scopeParams:151 _semantics:3ff+ _show_in_interface:200 _silgen_name:37 _specialize:13+ _specializeExtension:400
    _spi:afff+ _staticExclusiveOnly:40 _transparent:37 _typeEraser:200+ _unavailableFromAsync:8011
    _unsafeInheritExecutor:1 _unsafeNonescapableResult:3b _unsafeSelfDependentResult:2 _weakLinked:37df abi:1d
    attached:8000+ available:bfff+ backDeployed:3f+ c:103 concurrent:1d const:5 constInitialized:4 derivative:1+
    diagnose:bfff+ differentiable:1f+ discardableResult:8013 dynamicCallable:3c0 dynamicMemberLookup:3c0 exclusivity:4
    export:5ff extractConstantsFromMembers:3c0 freestanding:8000+ frozen:140 globalActor:1c0 implementation:433
    inlinable:3f inline:3f lifetime:1b+ main:5c0 noDerivative:3f nonexhaustive:100 nonobjc:41f objcMembers:80
    preconcurrency:2bdd propertyWrapper:1c0 reparentable:200 requires_stored_property_inits:80 resultBuilder:3c0
    safe:a7ff section:37 specialized:5d3+ storageRestrictions:2 transpose:1+ unsafe:afff usableFromInline:bff used:37
    warn_unqualified_access:3 yield_once:1
    """
/// Those that a parameter can have.
private let swlParameterAttributes = ["_const", "const", "_local", "_inheritActorContext", "_eagerMove", "_noEagerMove", "_implicitSelfCapture", "_noImplicitCopy", "_nonEphemeral"]
/// Those that only a type can have, from TypeAttr.def.
private let swlTypeAttributes = """
    autoclosure convention escaping retroactive reparented _opaqueReturnTypeOf _addressable _scoped _accessScope
    yield_once_2 noescape thin thick unchecked
    """

extension SwlSema {
    func makeAttributeKinds() -> [SwlName: (on: UInt32, isRepeatable: Bool)] {
        var out: [SwlName: (on: UInt32, isRepeatable: Bool)] = [:]
        for row in swlAttributeKinds.split(whereSeparator: { $0 == " " || $0 == "\n" }) {
            guard let colon = row.firstIndex(of: ":") else { continue }
            let isRepeatable = row.last == "+"
            out[types.name(String(row[..<colon]))] = (UInt32(row[row.index(after: colon)...].dropLast(isRepeatable ? 1 : 0), radix: 16) ?? .max, isRepeatable)
        }
        for name in swlTypeAttributes.split(whereSeparator: { $0 == " " || $0 == "\n" }) { out[types.name(String(name))] = (0, true) }
        return out
    }

    /// Attributes on what they can't be on, and twice.
    func checkAttributes(_ decl: SwlDecl) {
        guard !decl.attributes.isEmpty, !decl.modifiers.contains(.implicit), isFirst(decl) else { return }
        let on = SwlOn(decl.kind), sectionOld = types.name("_section")
        for (i, attribute) in decl.attributes.enumerated() {
            func say(_ message: String) { report(message, attribute.syntax, in: decl, id: "attribute") }
            if attribute.name == names.objc { say("Objective-C interoperability is disabled"); continue }
            guard let known = attributeKinds[attribute.name == sectionOld ? types.name("section") : attribute.name] else { continue }
            let text = types.text(attribute.name)
            if known.on == 0 { say("attribute '@\(text)' can only be applied to types, not declarations") }
            else if known.on & on.rawValue == 0 { say("'@\(text)' attribute cannot be applied to this declaration") }
            else if !known.isRepeatable, decl.attributes[..<i].contains(where: { $0.name == attribute.name }) { say("duplicate attribute") }
            else if text == "usableFromInline" || text == "inlinable" { checkInlinable(decl, text, say) }
            else { checkArguments(of: attribute, decl, say) }
        }
    }
    private func checkInlinable(_ decl: SwlDecl, _ text: String, _ say: (String) -> Void) {
        if isInBody(decl) { return say("'@\(text)' can only be used in a non-local scope") }
        if decl.kind == .accessor || decl.kind == .deinitializer { return }
        let access = access(of: decl)
        if access < .internal || text == "usableFromInline" && access >= .public {
            say("'@\(text)' attribute can only be applied to \(text == "inlinable" ? "internal or public" : "internal") declarations, but '\(fullName(decl))' is \(access.text)")
        }
    }
}
