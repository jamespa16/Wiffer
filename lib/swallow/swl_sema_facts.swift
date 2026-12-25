// What the checker found out about a file's declarations, one fact a line, for
// comparing with swiftc: tools/swallow/oracle makes the same lines from its output.
//
//   <file>:<offset> <kind>\t<field>\t<value>
//
// The offset is where the introducer is (`func`, `struct`), or the name of a
// variable or enum element.

extension SwlSema {
    public func facts(of module: SwlDecl, _ emit: (String) -> Void) {
        var stack = Array(module.members.reversed())
        while let decl = stack.popLast() {
            facts(decl, emit)
            stack += decl.members.reversed()
        }
    }

    /// `Type: Protocol (module m)` for each conformance that a module states or implies.
    public func conformanceList(of module: SwlDecl, _ emit: (String) -> Void) {
        for decl in decls where decl.kind == .struct || decl.kind == .enum || decl.kind == .class {
            for c in conformances(of: decl).list where c.source != .inherited && c.context.module === module {
                emit(path(of: decl) + ": " + path(of: c.proto) + " (module " + types.text(module.name) + ")")
            }
        }
    }
    /// `Unicode.Scalar`
    private func path(of nominal: SwlDecl) -> String {
        var out = types.text(nominal.name)
        var at = nominal.parent?.selfNominal
        while let next = at {
            out = types.text(next.name) + "." + out
            at = next.parent?.selfNominal
        }
        return out
    }

    private func kindText(_ decl: SwlDecl) -> String {
        switch decl.kind {
        case .struct: return "struct"
        case .class: return "class"
        case .enum: return "enum"
        case .protocol: return "protocol"
        case .extension: return "extension"
        case .typealias: return "typealias"
        case .associatedType: return "associatedtype"
        case .function: return "func"
        case .initializer: return "init"
        case .deinitializer: return "deinit"
        case .accessor: return decl.accessorKind.text
        case .variable: return "var"
        case .subscript: return "subscript"
        case .enumElement: return "case"
        default: return ""
        }
    }

    func key(_ decl: SwlDecl) -> String {
        guard decl.file >= 0 else { return "?" }
        return front.files[Int(decl.file)].path + ":\(decl.offset)"
    }

    /// Where its name is, as `<file>:<line>:<column>`.
    private func place(_ decl: SwlDecl, from module: SwlDecl? = nil) -> String {
        // An implicit initialiser is where its type's name is, one that a class inherits where its members start.
        if decl.kind == .initializer, decl.modifiers.contains(.implicit), decl.derivedFor == nil, let nominal = decl.nominalParent,
           let token = nominal.syntax?.as(StructDeclSyntax.self)?.name ?? nominal.syntax?.as(ClassDeclSyntax.self).map({ overridden(by: decl) == nil ? $0.name : $0.memberBlock.leftBrace }) {
            let file = front.files[Int(nominal.file)]
            let at = file.location(file.offset(of: token.positionAfterSkippingLeadingTrivia))
            return file.path + ":\(at.line):\(at.column)"
        }
        if decl.modifiers.contains(.implicit) || decl.file < 0 { return "derived" }
        if let module, decl.module !== module {
            // The oracle has no places in a module that it only imports.
            // It prints labels only where there is one.
            var path = decl.kind == .initializer || decl.kind == .subscript || decl.labels.isEmpty || decl.labels.contains { !$0.isEmpty } ? fullName(decl) : types.text(decl.name)
            var at = decl.parent?.selfNominal
            while let next = at {
                path = types.text(next.name) + "." + path
                at = next.parent?.selfNominal
            }
            return types.text(decl.module!.name) + ": " + path
        }
        let file = front.files[Int(decl.file)]
        var offset = Int(decl.offset)
        if let f = decl.syntax?.as(FunctionDeclSyntax.self) { offset = file.offset(of: f.name.positionAfterSkippingLeadingTrivia) }
        let at = file.location(offset)
        return file.path + ":\(at.line):\(at.column)"
    }

    private func facts(_ decl: SwlDecl, _ emit: (String) -> Void) {
        let kind = kindText(decl)
        if kind.isEmpty || decl.file < 0 { return }
        let start = key(decl) + " " + kind + "\t"
        func fact(_ field: String, _ value: String) { emit(start + field + "\t" + value) }
        func signatureFact() {
            if let signature = signature(of: decl) { fact("signature", text(signature)) }
        }
        func paramsFact(_ params: [SwlParamDecl]) {
            fact("params", "(" + swlJoined(params.map { p in
                (p.label.isEmpty ? "_" : types.text(p.label)) + ": " + factText(p)
            }, ", ") + ")")
        }
        func conformanceFacts(_ nominal: SwlDecl) {
            for c in conformances(of: nominal).list where c.context === decl {
                let source: String
                switch c.source {
                case .explicit: source = "explicit"
                case .implied: source = "implied"
                case .synthesized: source = "synthesized"
                case .inherited: continue
                }
                let proto = types.text(c.proto.name)
                fact("conforms " + qualifiedName(c.proto), source)
                for assoc in c.proto.members where assoc.kind == .associatedType {
                    fact("type " + proto + "." + types.text(assoc.name), shortText(typeWitness(assoc.name, c), in: decl))
                }
                checkWitnesses(c)
                for w in c.witnesses { fact("witness " + proto + "." + fullName(w.requirement), w.decl.map { place($0, from: decl.module) } ?? "missing") }
            }
        }
        if decl.kind == .struct || decl.kind == .enum, let bitwise = known(names.BitwiseCopyable), conformances(of: decl).entries[bitwise.id] == nil, isBitwiseCopyable(decl) {
            fact("conforms Swift.BitwiseCopyable", "synthesized")
        }
        if decl.kind != .extension { fact("access", access(of: decl).text) }
        switch decl.kind {
        case .struct, .class, .enum:
            fact("name", fullName(decl))
            signatureFact()
            let up = superclass(of: decl)
            if !up.isNone { fact("superclass", text(up)) }
            let raw = rawType(of: decl)
            if !raw.isNone { fact("raw", text(raw)) }
            conformanceFacts(decl)
            synthesizeInitializers(of: decl)
            for made in decl.synthesized where made.kind == .initializer && made.derivedFor == nil {
                emit(start + "init" + "\t(" + swlJoined(made.params.map { ($0.label.isEmpty ? "_" : types.text($0.label)) + ": " + ($0.flags.contains(.variadic) ? "[" + text($0.type) + "]" : text($0.type)) + ($0.hasDefault ? " = " : "") }, ", ") + ") " + access(of: made).text)
            }
        case .protocol:
            fact("name", fullName(decl))
            ensureRules(for: decl)
            fact("requirements", swlJoined(decl.requirementSignature.map { text($0) }, ", "))
        case .extension:  // its members have its signature
            if let nominal = decl.extended { fact("extends", qualifiedName(nominal)); conformanceFacts(nominal) }
        case .typealias:
            fact("name", fullName(decl))
            signatureFact()
            fact("type", text(underlyingType(of: decl)))
        case .associatedType:
            fact("name", fullName(decl))
            if decl.typeSyntax != nil { fact("default", text(underlyingType(of: decl))) }
            for over in overriddenRequirements(by: decl) where over.module === decl.module { fact("overrides", key(over)) }
        case .function, .initializer, .deinitializer, .accessor:
            fact("name", decl.kind == .accessor ? decl.storage.map { fullName($0) } ?? "" : fullName(decl))
            signatureFact()
            if ![.read, .modify, .yieldingBorrow, .yieldingMutate].contains(decl.accessorKind) { 
                // An accessor takes what the subscript's caller made of `T...`.
                paramsFact(params(of: decl).map { p in
                    var p = p
                    if decl.kind == .accessor || decl.modifiers.contains(.implicit), p.flags.contains(.variadic), let array = known("Array") { p.flags.remove(.variadic); p.type = types.nominal(array, [p.type]) }
                    return p
                })
            }
            if decl.kind == .function { fact("result", text(resultType(of: decl))) }
            fact("throws", decl.modifiers.contains(.`rethrows`) ? "rethrows" : decl.modifiers.contains(.throwing) ? decl.thrownType.isNone ? "Swift.Error" : text(decl.thrownType) : "")
            fact("flags", flagsText(decl))
            if let over = overridden(by: decl), over.module === decl.module, !over.modifiers.contains(.implicit) { fact("overrides", key(over)) }
            for over in overriddenRequirements(by: decl) where over.module === decl.module { fact("overrides", key(over)) }
        case .variable, .subscript:
            fact("name", fullName(decl))
            if decl.kind == .subscript { signatureFact(); fact("type", text(interfaceType(of: decl))) }
            else { fact("type", needsExpressionChecker.contains { $0 === decl } ? "?" : text(referenceType(of: decl))) }
            fact("storage", storageText(storage(of: decl)))
            fact("flags", flagsText(decl))
            if let over = overridden(by: decl), over.module === decl.module, !over.modifiers.contains(.implicit) { fact("overrides", key(over)) }
            for over in overriddenRequirements(by: decl) where over.module === decl.module { fact("overrides", key(over)) }
            for accessor in decl.accessors { facts(accessor, emit) }
        case .enumElement:
            fact("name", fullName(decl))
            fact("type", text(interfaceType(of: decl)))
        default: break
        }
    }

    private func factText(_ p: SwlParamDecl) -> String {
        var out = ""
        if p.flags.contains(.inout) { out += "inout " }
        if p.flags.contains(.owned) { out += p.flags.contains(.noImplicitCopy) ? "consuming " : "__owned " }
        if p.flags.contains(.shared) { out += p.flags.contains(.noImplicitCopy) ? "borrowing " : "__shared " }
        if p.flags.contains(.autoclosure) { out += "@autoclosure " }
        if p.flags.contains(.nonEphemeral) { out += "@_nonEphemeral " }
        out += text(p.type)
        if p.flags.contains(.variadic) { out += "..." }
        if p.hasDefault { out += " = " }
        return out
    }

    private func flagsText(_ decl: SwlDecl) -> String {
        var out: [String] = []
        if decl.isStatic { out.append("static") }
        if decl.modifiers.contains(.failable) { out.append("failable") }
        if decl.modifiers.contains(.let) { out.append("let") }
        if decl.kind.isFunction, decl.kind != .deinitializer, decl.isInTypeContext, !decl.isStatic {
            resolveInterface(decl)
            if decl.selfFlags.contains(.inout) { out.append("inout-self") }
            if decl.selfFlags.contains(.owned) { out.append("owned-self") }
            if decl.selfFlags.contains(.shared) { out.append("shared-self") }
        }
        return swlJoined(out, " ")
    }

    private func storageText(_ s: SwlStorage) -> String {
        let read: String, write: String
        switch s.read {
        case .stored: read = "stored"
        case .getter: read = "getter"
        case .read: read = "read_coroutine"
        case .yieldingBorrow: read = "yielding_borrow"
        case .address: read = "addressor"
        case .borrow: read = "borrow"
        case .inherited: read = "inherited"
        }
        switch s.write {
        case .immutable: return read
        case .stored: write = "stored"
        case .setter: write = "setter"
        case .modify: write = "modify_coroutine"
        case .yieldingMutate: write = "yielding_mutate"
        case .address: write = "mutable_addressor"
        case .mutate: write = "mutate"
        case .storedWithObservers: write = "stored_with_observers"
        case .inheritedWithObservers: write = "inherited_with_observers"
        }
        return read + " " + write
    }
}
