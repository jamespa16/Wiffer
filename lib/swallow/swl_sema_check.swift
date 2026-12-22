// Checking whole modules, and unqualified lookup for expressions.

extension SwlSema {
    /// Works out everything there is to know about the declarations of a module, so
    /// that every error in them is found.
    public func checkAll(_ module: SwlDecl) {
        var stack = Array(module.members.reversed())
        while let decl = stack.popLast() {
            check(decl)
            checkRules(decl)
            stack += decl.members.reversed()
        }
        checkRules(module)
        checkGenericUses()
    }

    public func check(_ decl: SwlDecl) {
        _ = access(of: decl)
        _ = signature(of: decl)
        switch decl.kind {
        case .struct, .class, .enum:
            _ = superclass(of: decl)
            synthesizeInitializers(of: decl)
            checkLayout(decl)
            checkConformances(of: decl)
        case .protocol:
            _ = allInheritedProtocols(of: decl)
        case .extension:
            _ = inherited(by: decl)
            // Those that it adds to another module's type.
            if let nominal = decl.extended, nominal.module !== decl.module { checkConformances(of: nominal, in: decl) }
        case .typealias: _ = underlyingType(of: decl)
        case .associatedType:
            if decl.typeSyntax != nil { _ = underlyingType(of: decl) }
        case .variable, .subscript:
            _ = valueType(of: decl)
            _ = storage(of: decl)
            _ = overridden(by: decl)
            for accessor in decl.accessors { resolveInterface(accessor) }
        case .function, .initializer, .deinitializer, .enumElement:
            resolveInterface(decl)
            _ = overridden(by: decl)
        default: break
        }
    }

    func checkConformances(of nominal: SwlDecl, in context: SwlDecl? = nil) {
        for c in conformances(of: nominal).list where c.source != .inherited && !isInvertible(c.proto) && (context == nil || c.context === context) {
            for assoc in c.proto.members where assoc.kind == .associatedType { _ = typeWitness(assoc.name, c) }
            checkWitnesses(c)
        }
    }

    /// `struct A { let a: A }` has no size. Follows stored values, not references.
    private func checkLayout(_ nominal: SwlDecl) {
        guard nominal.kind == .struct || nominal.kind == .enum, nominal.layoutState == .none else { return }
        // Its own stack: (type, what it holds, which is next).
        var stack: [(decl: SwlDecl, parts: [SwlDecl], next: Int)] = []
        func parts(_ decl: SwlDecl) -> [SwlDecl] {
            var out: [SwlDecl] = []
            func add(_ type: SwlType) {
                switch types.kind(type) {
                case .nominal:
                    let d = decls[Int(types.payload(type))]
                    if d.kind == .struct || d.kind == .enum { out.append(d) }
                    if d === known("Optional") { add(types.typeOperand(type, 0)) }
                case .tuple: types.forEachOperand(type) { add($0) }
                default: break
                }
            }
            if decl.kind == .struct { for p in storedProperties(of: decl) { add(p.type) } }
            else if !decl.modifiers.contains(.indirect) {
                for e in enumElements(of: decl) where !e.decl.modifiers.contains(.indirect) { for p in e.payload { add(p.type) } }
            }
            return out
        }
        nominal.layoutState = .running
        stack.append((nominal, parts(nominal), 0))
        while let top = stack.indices.last {
            if stack[top].next == stack[top].parts.count { stack[top].decl.layoutState = .done; stack.removeLast(); continue }
            let part = stack[top].parts[stack[top].next]
            stack[top].next += 1
            switch part.layoutState {
            case .done: continue
            case .running:
                report("value type '\(types.text(part.name))' cannot have a stored property that recursively contains it", part, id: "circular")
            case .none:
                part.layoutState = .running
                stack.append((part, parts(part), 0))
            }
        }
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
                if !hidden.contains(decl.id) { out.append(decl) }
                // Also what one that is hidden itself overrides.
                if let over = overridden(by: decl) { hidden.insert(over.id) }
            }
        }
        var at: SwlDecl? = nominal
        while let next = at { add(members(named: name, of: next)); at = superclassDecl(of: next) }
        if nominal.kind == .protocol { for p in allInheritedProtocols(of: nominal) { add(p.memberTable[name] ?? []) } }
        else { for c in conformances(of: nominal).list { add(c.proto.memberTable[name] ?? []) } }
        return out
    }
}
