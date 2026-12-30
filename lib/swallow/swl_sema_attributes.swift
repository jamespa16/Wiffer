// What attributes are given and what they ask of their declaration, after
// lib/Parse/ParseDecl.cpp and lib/Sema/TypeCheckAttr.cpp. Which attributes there are and
// what they can be on is in swl_sema_placement.swift.

/// Those that take nothing: what stands in parentheses behind one isn't its own.
private let swlSimpleAttributes = """
    dynamicCallable main dynamicMemberLookup _transparent requires_stored_property_inits
    _neverEmitIntoClient nonobjc _fixed_layout inlinable objcMembers _lexicalLifetimes _hasStorage
    testable warn_unqualified_access usableFromInline discardableResult _weakLinked frozen
    _hasInitialValue _alwaysEmitIntoClient _implementationOnly propertyWrapper _disfavoredOverload
    resultBuilder _nonEphemeral _hasMissingDesignatedInitializers _inheritsConvenienceInitializers
    globalActor _specializeExtension _marker _unsafeInheritExecutor _implicitSelfCapture _eagerMove
    _noEagerMove _assemblyVision _noImplicitCopy _noLocks _noAllocation preconcurrency _moveOnly
    _alwaysEmitConformanceMetadata _spiOnly _noMetadata used _unsafeNonescapableResult
    _staticExclusiveOnly _noRuntime _noExistentials _noObjCBridging _noManualOwnership
    _addressableSelf _addressableForDependencies safe reparentable
    """

extension SwlSema {
    func makeSimpleAttributes() -> Set<String> { Set(swlSimpleAttributes.split { $0 == " " || $0 == "\n" }.map { String($0) }) }

    /// What goes somewhere of its own in a file has to be one thing. (visitUsedAttr, visitSectionAttr)
    private func checkPlacedSymbol(_ decl: SwlDecl, _ name: String, _ say: (String) -> Void) {
        guard decl.kind == .variable || name == "used" else { return }
        if decl.isLocal { say("'@\(name)' can only be used in a non-local scope") }
        else if decl.parent.flatMap({ signature(of: $0) }).map({ s in s.params.contains { types.isTypeParameter(s.reduce($0)) } }) == true { say("'@\(name)' cannot be used in a generic context") }
        else if decl.kind != .variable { return }
        else if !decl.isStatic, decl.isInTypeContext { say("properties with '@\(name)' must be static") }
        else if !isStored(decl) { say("'@\(name)' must not be used on computed properties") }
    }

    func checkArguments(of attribute: SwlAttribute, _ decl: SwlDecl, _ say: (String) -> Void) {
        let name = types.text(attribute.name), syntax = attribute.syntax
        let words = (syntax.arguments?.tokens(viewMode: .sourceAccurate)).map { $0.map { $0.text } } ?? []
        if syntax.leftParen != nil {
            if simpleAttributes.contains(name) { return say("'@\(name)' takes no arguments") }
        } else if ["inline", "_silgen_name", "_semantics", "_optimize", "_effects", "_cdecl", "_alignment", "exclusivity", "_section", "section", "_spi", "_specialize", "specialized", "_extern", "available", "_implements"].contains(name) {
            return say("expected '(' in '@\(name)' attribute")
        }
        func option(_ list: [String]) { if words.count != 1 || !list.contains(words[0]) { say("unknown option '\(words.joined(separator: " "))' for attribute '@\(name)'") } }
        // The stdlib is built with more of them than a program.
        let experimental = ["_lifetime": "Lifetimes", "_rawLayout": "RawLayout", "_staticExclusiveOnly": "StaticExclusiveOnly", "_addressableForDependencies": "AddressableTypes",
                            "_addressableSelf": "AddressableParameters", "const": "CompileTimeValues", "constInitialized": "CompileTimeValues", "_extern": "Extern"]
        if decl.module !== swift, let feature = experimental[name], !front.configuration.hasFeature(name: feature) { return say("'@\(name)' needs the experimental feature '\(feature)', which isn't enabled") }
        switch name {
        case "_eagerMove": if decl.kind == .function, !decl.isInTypeContext { say("'@_eagerMove' is only valid on methods") }
        case "_spi": if ![.extension, .module].contains(decl.kind), access(of: decl) < .public, !has(decl, names.usableFromInline), decl.parent?.attributes.contains(where: { types.text($0.name) == "_spi" }) != true { say("\(access(of: decl).text) declaration '\(types.text(decl.name))' cannot be '@_spi': only public and open ones can") }
        case "_nonoverride": if ![.class, .protocol].contains(decl.nominalParent?.kind ?? .module) { say("'@_nonoverride' can only be specified on class or protocol members") }
        case "_exported": say("'@_exported' may only be used on 'import' declarations")
        case "_implementationOnly": if !decl.modifiers.contains(.override) { say("'@_implementationOnly' can only be used on overrides") }
        case "concurrent": if decl.kind == .function || decl.kind == .initializer, !decl.modifiers.contains(.async) { say("cannot use '@concurrent' on '\(fullName(decl))', which isn't 'async'") }
        case "_moveOnly": say("'@_moveOnly' has been removed; use '~Copyable' instead")
        case "_noImplicitCopy": if decl.module !== swift { say("'@_noImplicitCopy' needs an experimental feature, which isn't enabled") }
        case "globalActor": if known("Actor") == nil { say("missing 'Actor' declaration, probably because the '_Concurrency' module was not imported") }
        case "inline": option(["never", "always", "__always"])
        case "_optimize": option(["none", "speed", "size"])
        case "exclusivity": option(["checked", "unchecked"])
        case "unsafe": if !words.isEmpty { option(["always"]) }
        case "_silgen_name", "_semantics", "_cdecl", "_section", "section":
            if words.first != "\"" || words.count > 3 { say("expected string literal in '@\(name)' attribute") }
            else if name == "_cdecl", words.count < 3 || words[1].isEmpty { say("'@_cdecl' symbol name cannot be empty") }
            else if name.hasSuffix("section"), words.count < 3 || words[1].isEmpty { say("'@\(name)' section name cannot be empty") }
            else if name.hasSuffix("section") { checkPlacedSymbol(decl, name, say) }
        case "used": checkPlacedSymbol(decl, name, say)
        case "_alignment":
            guard words.count == 1, let n = swlIntegerValue(words[0]), n > 0 else { return say("alignment value must be a positive integer literal") }
            if n & (n - 1) != 0 { say("alignment value must be a power of two") }
        case "available": checkAvailable(syntax, words, decl, say)
        case "frozen": if decl.kind != .enum, access(of: decl) < .package, !has(decl, names.usableFromInline) { say("'@frozen' can only be applied to '@usableFromInline', package, or public declarations, but '\(types.text(decl.name))' is \(access(of: decl).text)") }
        case "_implements": checkImplements(syntax, words, decl, say)
        case "nonobjc": if decl.nominalParent?.kind != .class && decl.extended?.kind != .class { say("only class members and extensions of classes can be declared '@nonobjc'") }
        case "objcMembers": say("Objective-C interoperability is disabled")
        case "warn_unqualified_access": if !decl.isInTypeContext { say("only methods can be declared '@warn_unqualified_access'") }
        case "implementation": if words.isEmpty { say("'@implementation' used without specifying the language being implemented") }
        case "main":
            if !members(named: types.name("main"), of: decl).contains(where: { $0.kind == .function && $0.isStatic && params(of: $0).isEmpty && resultType(of: $0) == .void }) {
                say("'\(types.text(decl.name))' is annotated with '@main' and must provide a main static function of type () -> Void or () throws -> Void")
            }
        case "dynamicMemberLookup":
            if !members(named: names.`subscript`, of: decl).contains(where: { $0.labels.first == types.name("dynamicMember") }) { say("'@dynamicMemberLookup' requires '\(types.text(decl.name))' to have a 'subscript(dynamicMember:)' method") }
        case "dynamicCallable":
            if members(named: types.name("dynamicallyCall"), of: decl).isEmpty { say("'@dynamicCallable' requires '\(types.text(decl.name))' to have a 'dynamicallyCall' method") }
        case "propertyWrapper":
            if !members(named: types.name("wrappedValue"), of: decl).contains(where: { $0.kind == .variable && !$0.isStatic }) { say("property wrapper type '\(types.text(decl.name))' does not contain a non-static property named 'wrappedValue'") }
        case "resultBuilder":
            if members(named: types.name("buildBlock"), of: decl).isEmpty, members(named: types.name("buildPartialBlock"), of: decl).isEmpty { say("result builder must provide at least one static 'buildBlock' method, or 'buildPartialBlock(first:)' and 'buildPartialBlock(accumulated:next:)'") }
        default: break
        }
    }

    private func checkAvailable(_ syntax: AttributeSyntax, _ words: [String], _ decl: SwlDecl, _ say: (String) -> Void) {
        if case .availability(let list)? = syntax.arguments {
            // With more in it than names it is only a warning.
            let isError = list.allSatisfy { if case .token(let t) = $0.argument { return !["unavailable", "deprecated", "noasync"].contains(t.text) }; return false }
            for item in list where isError {
                if case .token(let token) = item.argument, token.tokenKind != .binaryOperator("*") {
                    let known = ["unavailable", "deprecated", "noasync", "swift", "_PackageDescription", "macOS", "iOS", "tvOS", "watchOS", "visionOS", "macCatalyst", "OSX", "anyAppleOS", "Windows", "OpenBSD", "Android",
                                 "macOSApplicationExtension", "OSXApplicationExtension", "iOSApplicationExtension", "tvOSApplicationExtension", "watchOSApplicationExtension", "visionOSApplicationExtension", "macCatalystApplicationExtension"]
                    // Names of the stdlib's own, as `SwiftStdlib` and `StdlibDeploymentTarget`, stand for versions.
                    if !known.contains(token.text), decl.module !== swift { say("unknown platform or option '\(token.text)' in '@available' attribute") }
                }
            }
        }
        if words.contains("unavailable"), decl.parent?.kind == .protocol {
            if decl.kind == .associatedType { return say("associated type cannot be marked unavailable with '@available'") }
            if words.first == "*", decl.kind != .accessor, decl.kind != .typealias { return say("protocol members can only be marked unavailable in an '@objc' protocol") }
        }
        guard decl.kind == .variable, words.contains("unavailable"), words.first == "*", !decl.isStatic, decl.parent?.kind != .module, isStored(decl) else { return }
        var at = decl.parent
        while let next = at { if isUnavailable(next) { return }; at = next.parent }
        say("stored properties cannot be marked unavailable with '@available'")
    }

    /// `@_implements(P, f())`: there is an `f()` in P, and the type conforms.
    private func checkImplements(_ syntax: AttributeSyntax, _ words: [String], _ decl: SwlDecl, _ say: (String) -> Void) {
        guard case .implementsArguments(let list)? = syntax.arguments else { return }
        let type = resolve(list.type, SwlTypeScope(decl: decl))
        if type.isError { return }
        guard types.kind(type) == .existential, let id = types.existentialProtocols(type).first else { return say("'\(shown(type))' is not a protocol") }
        let proto = decls[Int(id)], name = self.name(list.declName.baseName)
        let labels = list.declName.argumentNames.map { $0.arguments.map { label($0.name) } }
        if !members(named: name, of: proto).contains(where: { $0.parent?.kind == .protocol && (labels == nil || $0.labels == labels!) }) {
            return say("protocol '\(types.text(proto.name))' has no member '\(list.declName.trimmedDescription)'")
        }
        guard let nominal = decl.nominalParent, nominal.kind != .protocol else { return }
        if conformance(of: selfType(of: nominal), to: proto) == nil { say("containing type '\(types.text(nominal.name))' does not conform to protocol '\(types.text(proto.name))'") }
    }

    /// A group that is above itself, and attributes of one that are written twice.
    func checkGroup(_ decl: SwlDecl) {
        guard let syntax = decl.syntax?.as(PrecedenceGroupDeclSyntax.self) else { return }
        var seen: Set<String> = []
        for item in syntax.groupAttributes {
            let word = Syntax(item).firstToken(viewMode: .sourceAccurate)?.text ?? ""
            if !seen.insert(word).inserted { report("'\(word)' attribute for precedence group declared multiple times", item, in: decl, id: "operator") }
        }
        func above(_ d: SwlDecl) -> [SwlDecl] {
            guard let syntax = d.syntax?.as(PrecedenceGroupDeclSyntax.self) else { return [] }
            var out: [SwlDecl] = []
            for case .precedenceGroupRelation(let r) in syntax.groupAttributes where r.higherThanOrLowerThanLabel.text == "higherThan" {
                for n in r.precedenceGroups { if let other = d.module?.memberTable[name(n.name)]?.first(where: { $0.kind == .precedenceGroup }) { out.append(other) } }
            }
            return out
        }
        var stack = above(decl), found: Set<Int32> = []
        while let next = stack.popLast() {
            if next === decl { return report("cycle in 'higherThan' relation", decl, id: "operator") }
            if found.insert(next.id).inserted { stack += above(next) }
        }
    }
}
