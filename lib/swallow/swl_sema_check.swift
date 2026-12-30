// Checking whole modules, and unqualified lookup for expressions.

extension SwlSema {
    /// Works out everything there is to know about the declarations of a module, so
    /// that every error in them is found.
    public func checkAll(_ module: SwlDecl) {
        let files = front.modules.first(where: { $0.name == types.text(module.name) })?.files ?? []
        for file in files where !file.isOverLimit { checkImports(file) }
        var stack = Array(module.members.reversed())
        while let decl = stack.popLast() {
            check(decl)
            checkRules(decl)
            stack += decl.members.reversed()
        }
        checkRules(module)
        checkGenericUses()
        for file in files where !file.isOverLimit { checkAttributes(file, in: module) }
    }

    /// An `import` adds nothing, since the modules that were given are all in scope; but it has to
    /// name one of them, or `Builtin`. None of them has submodules.
    private func checkImports(_ file: SwlFile) {
        for item in file.resolved.statements {
            guard case .decl(let d) = item.item, let i = d.as(ImportDeclSyntax.self), let first = i.path.first, !first.name.text.isEmpty else { continue }
            // `import struct M.S` names something in the module.
            let path = i.importKindSpecifier != nil && i.path.count > 1 ? Array(i.path.dropLast()) : Array(i.path)
            let name = path.map { types.text(self.name($0.name)) }.joined(separator: ".")
            if name == "Builtin" || front.modules.contains(where: { $0.name == name }) { continue }
            report("no such module '\(name)'", first.name, file, id: "import")
        }
    }

    /// Attributes that aren't the language's own, wherever they are: property wrappers and
    /// result builders, which would change what the code means and aren't supported, and
    /// names that mean nothing. The text is searched first, since there are hardly any.
    private func checkAttributes(_ file: SwlFile, in module: SwlDecl) {
        guard swlCustomAttributes(file.source, attributeNames).first != nil else { return }
        for at in swlCustomAttributes(file.resolved.syntaxTextBytes, attributeNames) {
            // It may be in a string or a comment.
            var node = Syntax(file.resolved)
            while !node.is(TokenSyntax.self) {
                guard let child = node.children(viewMode: .sourceAccurate).first(where: { $0.position.utf8Offset <= at && at < $0.endPosition.utf8Offset }) else { break }
                node = child
            }
            guard node.positionAfterSkippingLeadingTrivia.utf8Offset == at, node.as(TokenSyntax.self)?.tokenKind == .atSign,
                  let attribute = node.parent?.as(AttributeSyntax.self) else { continue }
            let text = attribute.attributeName.trimmedDescription
            let found = attribute.attributeName.as(IdentifierTypeSyntax.self).flatMap { lookupType(name($0.name), from: module) }?.decl
            func has(_ name: String) -> Bool { found?.attributes.contains { types.text($0.name) == name } == true }
            report(has("propertyWrapper") ? "property wrappers are not supported" : has("resultBuilder") ? "result builders are not supported"
                   : found != nil ? "'\(text)' cannot be used as an attribute" : "unknown attribute '\(text)'", attribute.attributeName, file)
        }
    }

    public func check(_ decl: SwlDecl) {
        _ = access(of: decl)
        _ = signature(of: decl)
        checkClashes(decl)
        switch decl.kind {
        case .struct, .class, .enum:
            checkNesting(decl)
            _ = superclass(of: decl)
            synthesizeInitializers(of: decl)
            checkLayout(decl)
            checkConformances(of: decl)
        case .protocol:
            _ = allInheritedProtocols(of: decl)
        case .extension:
            if boundByWitness.contains(decl.id), let syntax = decl.typeSyntax, let module = decl.module {
                let type = resolve(syntax, SwlTypeScope(decl: module, allowsUnbound: true))
                if !type.isError, types.kind(type) != .nominal || decls[Int(types.payload(type))] !== decl.extended {
                    report("cannot find type '\(syntax.trimmedDescription)' in scope", syntax, in: decl, id: "unknownType")
                }
            }
            if let nominal = decl.extended, let syntax = decl.typeSyntax, isUnavailable(type: nominal, from: decl) { report("'\(types.text(nominal.name))' is unavailable", syntax, in: decl, id: "unavailable") }
            _ = inherited(by: decl)
            // Those that it adds to another module's type.
            if let nominal = decl.extended, nominal.module !== decl.module { checkConformances(of: nominal, in: decl) }
        case .typealias: _ = underlyingType(of: decl)
        case .associatedType:
            if let type = decl.typeSyntax {
                let own = type.as(IdentifierTypeSyntax.self).map { $0.genericArgumentClause == nil && name($0.name) == decl.name } ?? false
                let ofSelf = type.as(MemberTypeSyntax.self).map { name($0.name) == decl.name && $0.baseType.trimmedDescription == "Self" } ?? false
                if own || ofSelf { report("associated type '\(types.text(decl.name))' references itself", decl, id: "circular") }
                _ = underlyingType(of: decl)
            }
        case .variable, .subscript:
            _ = valueType(of: decl)
            _ = storage(of: decl)
            _ = overridden(by: decl)
            for accessor in decl.accessors { resolveInterface(accessor) }
        case .function, .initializer, .deinitializer, .enumElement:
            resolveInterface(decl)
            _ = overridden(by: decl)
            if decl.kind == .enumElement, decl.modifiers.contains(.indirect), !hasPayload(decl) { report("enum case '\(types.text(decl.name))' without associated value cannot be 'indirect'", decl) }
        default: break
        }
    }

    func checkConformances(of nominal: SwlDecl, in context: SwlDecl? = nil) {
        for c in conformances(of: nominal).list where c.source != .inherited && !isInvertible(c.proto) && (context == nil || c.context === context) {
            for assoc in c.proto.members where assoc.kind == .associatedType { _ = typeWitness(assoc.name, c) }
            askNamed(c)
            checkImplied(c)
            checkInterpolation(c)
            checkRequirements(c)
            checkWitnesses(c)
        }
    }
    /// (diagnoseMissingAppendInterpolationMethod)
    private func checkInterpolation(_ c: SwlConformance) {
        guard c.proto === known("StringInterpolationProtocol"), c.context.file >= 0, c.nominal.kind != .protocol else { return }
        let places = [c.nominal] + conformances(of: c.nominal).list.flatMap { $0.source == .inherited ? [$0.nominal, $0.proto] : [$0.proto] }
        let isThere = places.flatMap { members(named: types.name("appendInterpolation"), of: $0) }.contains { d in
            d.kind == .function && !d.isStatic && d.parent?.kind != .protocol && (resultType(of: d) == .void || has(d, types.name("discardableResult"))) && access(of: d) >= access(of: c.nominal)
        }
        if !isThere { report("type conforming to 'StringInterpolationProtocol' does not implement a valid 'appendInterpolation' method", c.nominal, id: "conformance") }
    }
    /// `extension S: Hashable where T: Hashable` doesn't make S Equatable, which could need less.
    private func checkImplied(_ c: SwlConformance) {
        guard c.source == .implied, c.context.kind == .extension, c.context.file >= 0, !has(c.proto, names.marker),
              conditions(c).contains(where: { r in r.proto.map { !isInvertible($0) } ?? true }) else { return }
        report("conditional conformance of type '\(shown(selfType(of: c.nominal)))' to protocol '\(types.text(c.stated.name))' does not imply conformance to inherited protocol '\(types.text(c.proto.name))'", c.context, id: "conformance")
    }

    /// What a protocol asks of its associated types, and that the type also conforms to the
    /// protocols it inherits, under the conditions there are here. (ensureRequirementsAreSatisfied)
    private func checkRequirements(_ c: SwlConformance) {
        guard c.context.file >= 0, c.nominal.kind != .protocol else { return }
        let me = selfType(of: c.nominal), zero = types.param(0, 0), context = signature(of: c.context)
        func here(_ t: SwlType) -> SwlType { t.isNone ? t : substitute(t) { $0 == zero ? me : nil } }
        for name in [names.Copyable, names.Escapable] {
            guard !isInvertible(c.proto), let kind = known(name), satisfies(zero, kind, signature(of: c.proto)), !satisfies(me, kind, context) else { continue }
            report("type '\(shown(me))' does not conform to protocol '\(types.text(name))', which '\(types.text(c.proto.name))' requires", c.context, id: "conformance")
        }
        for r in c.proto.requirementSignature {
            let subject = here(r.subject), other = here(r.type)
            // One that isn't known has its own message.
            if subject.isError || other.isError || isSatisfied(r.with(subject, other), context) { continue }
            let what: String
            switch r.kind {
            case .conformance: what = "'\(shown(subject))' does not conform to '\(types.text(r.proto!.name))'"
            case .sameType: what = "'\(shown(subject))' and '\(shown(other))' have to be the same"
            case .superclass: what = "'\(shown(subject))' does not inherit from '\(shown(other))'"
            case .layout: what = "'\(shown(subject))' is not a class"
            }
            report("type '\(shown(me))' does not conform to protocol '\(types.text(c.proto.name))': \(what)", c.context, id: "conformance")
        }
    }

    /// What a type is can't depend on the arguments of a function around it.
    private func checkNesting(_ decl: SwlDecl) {
        var at = decl.parent
        while let next = at, !next.kind.isFunction { if next.kind == .module { return }; at = next.parent }
        guard let function = at, !contextParams(of: function).isEmpty else { return }
        let name = !function.labels.isEmpty && function.labels.allSatisfy(\.isEmpty) ? types.text(function.name) : fullName(function)
        report("type '\(types.text(decl.name))' cannot be nested in generic function '\(name)'", decl)
    }

    /// `struct A { let a: A }` has no size. Follows stored values, not references.
    private func checkLayout(_ nominal: SwlDecl) {
        guard nominal.kind == .struct || nominal.kind == .enum, nominal.layoutState == .none else { return }
        // Its own stack: (type, what it holds, which is next).
        typealias Part = (decl: SwlDecl, property: SwlDecl)
        var stack: [(decl: SwlDecl, parts: [Part], next: Int)] = []
        func parts(_ decl: SwlDecl) -> [Part] {
            var out: [Part] = []
            func add(_ type: SwlType, _ property: SwlDecl) {
                switch types.kind(type) {
                case .nominal:
                    let d = decls[Int(types.payload(type))]
                    if d.kind == .struct || d.kind == .enum { out.append((d, property)) }
                    for i in inlineParams(of: d) where i < types.operandCount(type) { add(types.typeOperand(type, i), property) }
                case .tuple: types.forEachOperand(type) { add($0, property) }
                default: break
                }
            }
            if decl.kind == .struct { for p in storedProperties(of: decl) { add(p.type, p.decl) } }
            else if !decl.modifiers.contains(.indirect) {
                for e in enumElements(of: decl) where !e.decl.modifiers.contains(.indirect) { for p in e.payload { add(p.type, e.decl) } }
            }
            return out
        }
        nominal.layoutState = .running
        stack.append((nominal, parts(nominal), 0))
        while let top = stack.indices.last {
            if stack[top].next == stack[top].parts.count { stack[top].decl.layoutState = .done; stack.removeLast(); continue }
            let part = stack[top].parts[stack[top].next]
            stack[top].next += 1
            switch part.decl.layoutState {
            case .done: continue
            case .running:
                // Each type on the way round, at the property that goes on.
                let first = stack.firstIndex { $0.decl === part.decl } ?? top
                for level in stack[first...] {
                    let name = types.text(level.decl.name)
                    if level.decl.kind == .enum { report("recursive enum '\(name)' is not marked 'indirect'", level.decl, id: "circular") }
                    else { report("value type '\(name)' cannot have a stored property that recursively contains it", level.parts[level.next - 1].property, id: "circular") }
                }
            case .none:
                part.decl.layoutState = .running
                stack.append((part.decl, parts(part.decl), 0))
            }
        }
    }

    /// Which of its arguments a value of a generic type has in it, not behind a reference.
    private func inlineParams(of decl: SwlDecl, _ depth: Int = 0) -> [Int] {
        if let known = inlineParams[decl.id] { return known }
        guard decl.kind == .struct || decl.kind == .enum else { return [] }
        let params = contextParams(of: decl)
        if params.isEmpty { return [] }
        if depth > 100 { return Array(params.indices) }
        if decl.module === swift, types.text(decl.name) == "InlineArray" { return [1] }
        inlineParams[decl.id] = []  // while it is being worked out
        var out: Set<Int> = []
        func add(_ type: SwlType) {
            switch types.kind(type) {
            case .param: if let i = params.firstIndex(where: { self.type(of: $0) == type }) { out.insert(i) }
            case .nominal: for i in inlineParams(of: decls[Int(types.payload(type))], depth + 1) where i < types.operandCount(type) { add(types.typeOperand(type, i)) }
            case .tuple: types.forEachOperand(type) { add($0) }
            default: break
            }
        }
        if decl.kind == .struct { for p in storedProperties(of: decl) { add(p.type) } }
        else if !decl.modifiers.contains(.indirect) {
            for e in enumElements(of: decl) where !e.decl.modifiers.contains(.indirect) { for p in e.payload { add(p.type) } }
        }
        inlineParams[decl.id] = out.sorted()
        return out.sorted()
    }

    // MARK: Unqualified lookup

    /// What a name can mean inside a declaration, for an expression, once no local
    /// declaration has it: members of the types around it, then module members. The
    /// innermost scope that has the name decides; its declarations are overloads.
    public func lookupUnqualified(_ name: SwlName, from context: SwlDecl) -> (found: [SwlDecl], base: SwlDecl?) {
        var at: SwlDecl? = context
        while let scope = at {
            let params = genericParams(of: scope).filter { $0.name == name }
            if !params.isEmpty { return (params, nil) }
            if let nominal = scope.selfNominal {
                var found = lookupMembers(name, of: nominal, from: context)
                // `extension Collection where Self: BidirectionalCollection` has the members of both.
                if nominal.kind == .protocol, scope.kind == .extension {
                    for p in selfBounds(of: scope) { for d in lookupMembers(name, of: p, from: context) where !found.contains(where: { $0 === d }) { found.append(d) } }
                }
                // `protocol P where Self: C` has those of the class.
                if nominal.kind == .protocol, let up = signature(of: scope)?.superclass(of: types.param(0, 0)), types.kind(up) == .nominal {
                    for d in lookupMembers(name, of: decls[Int(types.payload(up))], from: context) where !found.contains(where: { $0 === d }) { found.append(d) }
                }
                if !found.isEmpty { return (found, scope) }
            }
            at = scope.parent
        }
        return (lookupInModules(name, from: context), nil)
    }

    /// Members of a nominal type, its superclasses and the protocols it conforms to,
    /// without the requirements and overridden members that others stand for.
    public func lookupMembers(_ name: SwlName, of nominal: SwlDecl, from context: SwlDecl) -> [SwlDecl] {
        var out: [SwlDecl] = []
        var hidden: Set<Int32> = []
        func add(_ list: [SwlDecl]) {
            for decl in list where isVisible(decl, from: context) && !out.contains(where: { $0 === decl }) {
                out.append(decl)
                // Also what one that is hidden itself overrides.
                if let over = overridden(by: decl) { hidden.insert(over.id) }
            }
        }
        // What a type's protocols have comes before what its superclass has.
        func addProtocols() {
            if nominal.kind == .protocol { for p in allInheritedProtocols(of: nominal) { add(p.memberTable[name] ?? []) } }
            else { for p in conformances(of: nominal).searched { add(p.memberTable[name] ?? []) } }
        }
        var at: SwlDecl? = nominal
        if name == names.`init` {
            // A superclass's can only be called if there is one here for each that is designated
            // there; and then those are found first, which leaves the convenience ones.
            var isInherited = false
            while let next = at {
                add(members(named: name, of: next).filter { !isInherited || $0.modifiers.contains(.convenience) })
                if !isInherited { addProtocols() }
                if next.members.contains(where: { $0.isStub }) { break }
                isInherited = true
                at = superclassDecl(of: next)
            }
        } else {
            while let next = at {
                add(members(named: name, of: next))
                if next === nominal { addProtocols() }
                at = superclassDecl(of: next)
            }
        }
        out.removeAll { hidden.contains($0.id) }
        return out
    }
}

/// Where there is an `@` with a name after it that isn't one of `known`.
private func swlCustomAttributes(_ text: [UInt8], _ known: Set<String>) -> [Int] {
    var out: [Int] = []
    for i in text.indices where text[i] == 0x40 {
        var end = i + 1
        while end < text.count, text[end] == 0x5f || text[end] | 0x20 >= 0x61 && text[end] | 0x20 <= 0x7a || text[end] >= 0x30 && text[end] <= 0x39 || text[end] >= 0x80 { end += 1 }
        if end == i + 1 || !known.contains(String(decoding: text[(i + 1)..<end], as: UTF8.self)) { out.append(i) }
    }
    return out
}

/// The attributes that swiftc has for source files, found by asking it about each name in
/// its binary; without those that are only for SIL and for other platforms.
let swlAttributeNames = """
    Sendable _accessScope _addressable _addressableForDependencies _addressableSelf _alignment _allowFeatureSuppression
    _alwaysEmitConformanceMetadata _alwaysEmitIntoClient _assemblyVision _backDeploy _borrowed _cdecl _compilerInitialized
    _const _disallowFeatureSuppression _disfavoredOverload _documentation _dynamicReplacement _eagerMove _effects _exported
    _expose _extern _fixed_layout _hasInitialValue _hasMissingDesignatedInitializers _hasStorage _implementationOnly
    _implements _implicitSelfCapture _inheritActorContext _inheritsConvenienceInitializers _lexicalLifetimes _lifetime _local
    _marker _moveOnly _neverEmitIntoClient _noAllocation _noEagerMove _noExistentials _noImplicitCopy _noLocks
    _noManualOwnership _noMetadata _noObjCBridging _noRuntime _nonEphemeral _nonSendable _nonescapable _nonoverride
    _objcImplementation _objcRuntimeName _objc_non_lazy_realization _opaqueReturnTypeOf _optimize _originallyDefinedIn _owned
    _preInverseGenerics _preInverseGenericsExceptCopyable _predatesConcurrency _private _projectedValueProperty _rawLayout
    _scopeParams _scoped _section _semantics _show_in_interface _silgen_name _specialize _specializeExtension _spi _spiOnly
    _spi_available _staticExclusiveOnly _transparent _typeEraser _unavailableFromAsync _unavailableInEmbedded
    _unsafeInheritExecutor _unsafeNonescapableResult _unsafeSelfDependentResult _used _weakLinked abi attached autoclosure
    available backDeployed c callable concurrent const constInitialized convention derivative diagnose differentiable
    discardableResult dynamicCallable dynamicMemberLookup escaping exclusivity export extractConstantsFromMembers freestanding
    frozen globalActor implementation inlinable inline isolated lifetime main noDerivative noescape nonexhaustive nonisolated
    nonobjc objc objcMembers once preconcurrency propertyWrapper reparentable reparented requires_stored_property_inits
    resultBuilder retroactive safe section specialized storageRestrictions testable thick thin transpose unchecked unknown
    unsafe usableFromInline used warn warn_unqualified_access yield_once yield_once_2
    """
