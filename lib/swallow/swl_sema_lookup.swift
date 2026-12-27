// Name lookup for the declaration checker: modules, scopes, members, and what
// inheritance clauses bring in.

extension SwlSema {
    // MARK: Tables

    func fillMemberTables(of container: SwlDecl) {
        var stack = container.members
        while let decl = stack.popLast() {
            guard decl.kind.isNominal else { continue }
            decl.hasMemberTable = true
            for member in decl.members { decl.memberTable[member.name, default: []].append(member) }
            for member in decl.members where member.kind.isNominal { stack.append(member) }
        }
    }

    /// Finds what each extension of a module extends. An extension can add the type
    /// that another one extends, so this goes round until nothing changes.
    func bindExtensions(of module: SwlDecl) {
        var waiting = module.members.filter { $0.kind == .extension }
        for decl in waiting { fillMemberTables(of: decl) }
        while !waiting.isEmpty {
            var left: [SwlDecl] = []
            for decl in waiting {
                guard let syntax = decl.typeSyntax, let nominal = nominal(namedBy: syntax, from: decl) else { left.append(decl); continue }
                decl.extended = nominal
                nominal.extensions.append(decl)
                for member in decl.members { nominal.memberTable[member.name, default: []].append(member) }
            }
            if left.count == waiting.count {
                for decl in left {
                    if let syntax = decl.typeSyntax {
                        report("cannot find type '\(syntax.trimmedDescription)' in scope", syntax, in: decl, id: "unknownType")
                    }
                }
                break
            }
            waiting = left
        }
        // In source order, whatever order they were found in.
        for decl in module.members where decl.kind == .extension {
            if let nominal = decl.extended, nominal.extensions.count > 1 { nominal.extensions.sort { $0.id < $1.id } }
        }
    }

    /// The nominal type that a type names, found without generic arguments,
    /// conformances or anything else that depends on extensions being bound.
    func nominal(namedBy syntax: TypeSyntax, from context: SwlDecl, _ depth: Int = 0) -> SwlDecl? {
        if depth > 32 { return nil }
        func follow(_ found: [SwlDecl]) -> SwlDecl? {
            for decl in found {
                if decl.kind.isNominal { return decl }
                if decl.kind == .typealias, let syntax = decl.typeSyntax { return nominal(namedBy: syntax, from: decl, depth + 1) }
            }
            return nil
        }
        switch syntax.as(TypeSyntaxEnum.self) {
        case .identifierType(let type):
            let name = self.name(type.name)
            var at: SwlDecl? = context
            while let scope = at {
                if let nominal = scope.selfNominal, scope !== context || context.kind != .extension {
                    if let found = follow(nominal.memberTable[name] ?? []) { return found }
                }
                at = scope.parent
            }
            return follow(lookupInModules(name, from: context).filter { $0.kind.isType })
        case .memberType(let type):
            let name = self.name(type.name)
            if let base = type.baseType.as(IdentifierTypeSyntax.self), let module = module(named: self.name(base.name)),
               lookupInModules(self.name(base.name), from: context).isEmpty {
                return follow((module.memberTable[name] ?? []).filter { $0.kind.isType })
            }
            guard let base = nominal(namedBy: type.baseType, from: context, depth + 1) else { return nil }
            if let found = follow((base.memberTable[name] ?? []).filter { $0.kind.isType }) { return found }
            guard base.module !== context.module, let found = witness(named: name, of: base, depth + 1) else { return nil }
            boundByWitness.insert(context.id)
            return found
        case .arrayType: return known("Array")
        case .dictionaryType: return known("Dictionary")
        case .optionalType: return known("Optional")
        case .attributedType(let type): return nominal(namedBy: type.baseType, from: context, depth + 1)
        case .tupleType(let type):
            guard type.elements.count == 1, let only = type.elements.first else { return nil }
            return nominal(namedBy: only.type, from: context, depth + 1)
        default: return nil
        }
    }

    /// `String.StringInterpolation`: an associated type of a type in another module, which
    /// upstream sees as if it were written there. Conformances can't be asked for before all
    /// extensions are bound, so this goes by names: the requirement that has the type, and the
    /// member that is called the same. `check` compares it with the real one.
    private func witness(named name: SwlName, of nominal: SwlDecl, _ depth: Int) -> SwlDecl? {
        guard nominal.kind != .protocol, nominal.genericClause == nil, nominal.parent?.kind == .module else { return nil }
        var protocols: [SwlDecl] = [], waiting = [nominal] + nominal.extensions
        while let next = waiting.popLast(), protocols.count < 200 {
            for entry in next.inheritance?.inheritedTypes ?? [] {
                guard let proto = self.nominal(namedBy: entry.type, from: next, depth), proto.kind == .protocol, !protocols.contains(where: { $0 === proto }) else { continue }
                protocols.append(proto); waiting.append(proto)
            }
        }
        for proto in protocols where proto.memberTable[name]?.contains(where: { $0.kind == .associatedType }) == true {
            for requirement in proto.members {
                guard let at = writtenTypes(of: requirement).firstIndex(where: { $0.as(IdentifierTypeSyntax.self).map { self.name($0.name) == name } ?? false }) else { continue }
                for member in nominal.memberTable[requirement.name] ?? [] where member.kind == requirement.kind && member.labels == requirement.labels {
                    let types = writtenTypes(of: member)
                    if at < types.count, let found = self.nominal(namedBy: types[at], from: member, depth) { return found }
                }
            }
        }
        return nil
    }
    private func writtenTypes(of decl: SwlDecl) -> [TypeSyntax] {
        if let f = decl.syntax?.as(FunctionDeclSyntax.self) { return f.signature.parameterClause.parameters.map(\.type) + [f.signature.returnClause?.type].compactMap { $0 } }
        if let f = decl.syntax?.as(InitializerDeclSyntax.self) { return f.signature.parameterClause.parameters.map(\.type) }
        if let f = decl.syntax?.as(SubscriptDeclSyntax.self) { return f.parameterClause.parameters.map(\.type) + [f.returnClause.type] }
        return decl.kind == .variable ? [decl.typeSyntax].compactMap { $0 } : []
    }

    // MARK: Modules

    func module(named name: SwlName) -> SwlDecl? {
        name == names.Builtin ? builtin : modules.first { $0.name == name }
    }

    /// A declaration of the stdlib that the checker itself needs.
    func known(_ text: String) -> SwlDecl? { known(types.name(text)) }
    func known(_ name: SwlName) -> SwlDecl? {
        if let decl = knownDecls[name] { return decl }
        let decl = swift?.memberTable[name]?.first { $0.kind.isType }
        guard let decl, isAsExpected(decl) else { return nil }
        knownDecls[name] = decl
        return decl
    }
    /// A module `Swift` is only source code too, and could have an `Array<A, B, C>`.
    private func isAsExpected(_ decl: SwlDecl) -> Bool {
        let name = types.text(decl.name), params = decl.genericClause?.parameters.count ?? 0
        switch name {
        case "Array", "Optional": return decl.kind.isNominal && decl.kind != .protocol && params == 1
        case "Dictionary", "InlineArray": return decl.kind.isNominal && decl.kind != .protocol && params == 2
        case "Copyable", "Escapable", "Deinitable", "BitwiseCopyable", "Sendable", "SendableMetatype", "Error", "Numeric",
             "Equatable", "Hashable", "Comparable", "RawRepresentable", "CaseIterable": return decl.kind == .protocol
        case "Int", "Double", "Bool", "String", "Never", "Hasher": return decl.kind != .protocol && params == 0
        default: return !name.utf8.starts(with: "ExpressibleBy".utf8) || decl.kind == .protocol
        }
    }

    /// Declarations at the top level of a module, then of the ones it can see. A
    /// module's own hide those of others with the same name. `private` ones are
    /// only seen from their file.
    func lookupInModules(_ name: SwlName, from context: SwlDecl, all: Bool = false) -> [SwlDecl] {
        var out: [SwlDecl] = []
        let own = context.kind == .module ? context : context.module
        // Functions don't hide those that another module has of the same name (lookupInModule).
        func isEnough() -> Bool { !all && out.contains { $0.kind != .function } }
        if let own {
            for decl in own.memberTable[name] ?? [] where isVisible(decl, from: context) { out.append(decl) }
            if isEnough() { return out }
        }
        // The stdlib uses its C shims, and those the stdlib's integers.
        for module in modules.reversed() where module !== own {
            if let own, module.id > own.id, !(own === swift && module.name == names.SwiftShims), !(module === swift && own.name == names.SwiftShims) { continue }
            for decl in module.memberTable[name] ?? [] where isVisible(decl, from: context) { out.append(decl) }
            if isEnough() { return out }
        }
        return out
    }

    /// Whether access control lets `context` see a declaration.
    func isVisible(_ decl: SwlDecl, from context: SwlDecl) -> Bool {
        if decl.file == context.file || decl.file < 0 || decl.kind == .module { return true }
        switch accessAsWritten(decl) {
        case .private, .fileprivate: return false
        case .internal, .package: 
            let module = context.kind == .module ? context : context.module
            return decl.module === module || isStdlibPair(decl, module)
        case .public, .open: return true
        }
    }
    /// Whether code in `context` can name it: not what only the stdlib's own inlined code can.
    func isUsable(_ decl: SwlDecl, from context: SwlDecl) -> Bool {
        guard isVisible(decl, from: context), isInScope(decl, writtenAccess(orOf: decl), from: context) else { return false }
        let module = context.kind == .module ? context : context.module
        if decl.module === module || decl.kind == .module || decl.module?.name == names.SwiftShims || module?.name == names.SwiftShims { return true }
        if access(of: decl) < .public { return false }
        return decl.attributes.isEmpty || !decl.attributes.contains { types.text($0.name) == "_spi" }
    }
    private func isStdlibPair(_ a: SwlDecl, _ b: SwlDecl?) -> Bool {
        a.module?.name == names.SwiftShims || a.module === swift && has(a, names.usableFromInline)
            || a.module === swift && b?.name == names.SwiftShims
    }

    /// Without asking for other types' access.
    func writtenAccess(orOf decl: SwlDecl) -> SwlAccess {
        decl.modifiers.contains(.implicit) && decl.kind == .initializer ? access(of: decl) : decl.writtenAccess ?? .internal
    }
    /// `private` members are for their type, and its extensions in the same file.
    func isInScope(_ decl: SwlDecl, _ access: SwlAccess, from context: SwlDecl) -> Bool {
        guard access == .private, let nominal = decl.nominalParent else { return true }
        guard decl.file == context.file else { return false }
        var at = Optional(context)
        while let next = at {
            if next.selfNominal === nominal { return true }
            at = next.parent
        }
        return false
    }
    private func accessAsWritten(_ decl: SwlDecl) -> SwlAccess {
        if let access = decl.writtenAccess { return access }
        if decl.derivedFor != nil, let access = decl.access { return access }
        if let parent = decl.parent {
            if parent.kind == .extension, let access = parent.writtenAccess { return access == .private ? .fileprivate : access }
            if parent.kind == .protocol || decl.kind == .enumElement { return accessAsWritten(parent) }
        }
        return .internal
    }

    // MARK: Types

    /// Something a type name can mean, and the scope whose member it is, which
    /// says what its generic context's parameters are there.
    struct FoundType {
        var decl: SwlDecl
        /// The nominal type or extension it was found through, if it is a member.
        var scope: SwlDecl?
        /// The class or protocol among the scope's supertypes that has it.
        var via: SwlDecl?
    }

    /// What `name` means as a type inside `context`.
    /// `user` is what names it, if that is not where the lookup starts: a clause's own
    /// declaration, whose file says what it sees.
    func lookupType(_ name: SwlName, from context: SwlDecl, for user: SwlDecl? = nil) -> FoundType? {
        // First without what types have from their protocols: in a type nested in
        // Dictionary, `Index` is Dictionary's before it is Collection's.
        lookupType(name, from: context, for: user ?? context, inProtocols: false) ?? lookupType(name, from: context, for: user ?? context, inProtocols: true)
    }
    private func lookupType(_ name: SwlName, from context: SwlDecl, for user: SwlDecl, inProtocols: Bool) -> FoundType? {
        var at: SwlDecl? = context
        while let scope = at {
            for param in genericParams(of: scope) where param.name == name { return FoundType(decl: param) }
            if scope.kind == .accessor, let storage = scope.storage, storage.kind == .subscript {
                for param in genericParams(of: storage) where param.name == name { return FoundType(decl: param) }
            }
            if let nominal = scope.selfNominal {
                // An extension's own type name and clauses are outside it, but what
                // its members see includes the type's members.
                if let found = lookupMemberType(name, in: nominal, from: user, extension: scope.kind == .extension ? scope : nil, inProtocols: inProtocols || nominal.kind == .protocol) {
                    return FoundType(decl: found.decl, scope: scope, via: found.via)
                }
            } else {
                for decl in scope.memberTable[name] ?? [] where decl.kind.isType && scope.kind != .module { return FoundType(decl: decl) }
            }
            at = scope.parent
        }
        return lookupInModules(name, from: user).first { $0.kind.isType }.map { FoundType(decl: $0) }
    }

    /// A type that is a member of a nominal type: its own, an associated type or
    /// typealias of a protocol it conforms to, or its superclass's.
    func lookupMemberType(_ name: SwlName, in nominal: SwlDecl, from context: SwlDecl?, extension ext: SwlDecl? = nil, inProtocols: Bool = true) -> (decl: SwlDecl, via: SwlDecl?)? {
        func pick(_ list: [SwlDecl]?) -> SwlDecl? {
            guard let list else { return nil }
            var best: SwlDecl?
            for decl in list where decl.kind.isType {
                if let context, !isVisible(decl, from: context) { continue }
                // An associated type before a typealias with its default.
                if best == nil || (decl.kind == .associatedType && best!.kind != .associatedType) { best = decl }
            }
            return best
        }
        if let decl = pick(nominal.memberTable[name]) { return (decl, nil) }
        var seen: Set<Int32> = [nominal.id]
        var queue: [SwlDecl] = []
        func addProtocols(of decl: SwlDecl) {
            if !inProtocols { return }
            for p in directProtocols(of: decl) where seen.insert(p.id).inserted { queue.append(p) }
        }
        if let ext, inProtocols { for p in selfBounds(of: ext) where seen.insert(p.id).inserted { queue.append(p) } }
        // A superclass's own members come before protocols' defaults.
        var superclass = superclassDecl(of: nominal)
        while let decl = superclass, seen.insert(decl.id).inserted {
            if let found = pick(decl.memberTable[name]) { return (found, decl) }
            addProtocols(of: decl)
            superclass = superclassDecl(of: decl)
        }
        addProtocols(of: nominal)
        var next = 0
        var alias: (SwlDecl, SwlDecl)?
        // One that needs more steps inherits too many, which is an error where it is.
        var steps = 0, end = queue.count
        while next < queue.count {
            if next == end { steps += 1; end = queue.count }
            if steps > SwlSema.maxInherited { break }
            let proto = queue[next]
            next += 1
            if let found = pick(proto.memberTable[name]) {
                if found.kind == .associatedType { return (found, proto) }
                if alias == nil { alias = (found, proto) }
            }
            for p in inheritedProtocols(of: proto) where seen.insert(p.id).inserted { queue.append(p) }
        }
        if alias == nil, inProtocols, nominal.kind == .protocol || ext != nil {
            for scope in [ext, nominal].compactMap({ $0 }) where scope.kind != .class {
                let base = selfSuperclass(of: scope)
                if types.kind(base) == .nominal, let found = lookupMemberType(name, in: decls[Int(types.payload(base))], from: context) {
                    return (found.decl, found.via ?? decls[Int(types.payload(base))])
                }
            }
        }
        return alias
    }

    /// The class that a protocol's types inherit from, as it is written: `protocol P: C`,
    /// `where Self: C`, also of what it inherits; and the same for an extension.
    func selfSuperclass(of decl: SwlDecl) -> SwlType {
        guard decl.kind == .extension || decl.kind == .protocol, decl.selfNominal?.kind == .protocol else { return .none }
        if let known = writtenSelfSuperclasses[decl.id] { return known }
        writtenSelfSuperclasses[decl.id] = SwlType.none
        var out = SwlType.none
        func note(_ type: SwlType) {
            guard out.isNone else { return }
            let type = types.kind(type) == .existential ? SwlType(id: types.operand(type, 0)) : type
            if !type.isNone, types.kind(type) == .nominal, decls[Int(types.payload(type))].kind == .class { out = type }
        }
        func bounds(_ d: SwlDecl) {
            for r in d.whereClause?.requirements ?? [] {
                guard case .conformanceRequirement(let r) = r.requirement, let left = r.leftType.as(IdentifierTypeSyntax.self), name(left.name) == names.bigSelf,
                      !r.rightType.is(SuppressedTypeSyntax.self) else { continue }
                var scope = SwlTypeScope(decl: d, stage: .structural, isClause: true)
                scope.isSilent = true
                note(resolve(r.rightType, scope))
            }
        }
        bounds(decl)
        if let nominal = decl.selfNominal {
            var isWhole = true
            for p in [nominal] + allInheritedProtocols(of: nominal) where out.isNone {
                if p.inheritedState == .running { isWhole = false }
                for entry in inherited(by: p) where entry.suppressed == nil { note(entry.type) }
                if p !== decl { bounds(p) }
            }
            // Asked while its own clause is looked at: what it says isn't known yet.
            if !isWhole || nominal.allInheritedState != .done { writtenSelfSuperclasses[decl.id] = nil; return out }
        }
        writtenSelfSuperclasses[decl.id] = out
        return out
    }

    /// Protocols that an extension's or protocol's `where Self: P` clause names.
    func selfBounds(of decl: SwlDecl) -> [SwlDecl] {
        guard let clause = decl.whereClause else { return [] }
        var out: [SwlDecl] = []
        for requirement in clause.requirements {
            guard case .conformanceRequirement(let r) = requirement.requirement,
                  let left = r.leftType.as(IdentifierTypeSyntax.self), name(left.name) == names.bigSelf else { continue }
            collectProtocols(r.rightType, from: decl, &out)
        }
        return out
    }

    private func collectProtocols(_ syntax: TypeSyntax, from context: SwlDecl, _ out: inout [SwlDecl]) {
        if let composition = syntax.as(CompositionTypeSyntax.self) {
            for element in composition.elements { collectProtocols(element.type, from: context, &out) }
            return
        }
        // From outside the declaration: its clauses don't see its members.
        guard let decl = nominal(namedBy: syntax, from: context) else { return }
        if decl.kind == .protocol { out.append(decl) }
    }

    // MARK: Inheritance clauses

    /// The types an inheritance clause lists.
    func inherited(by decl: SwlDecl) -> [SwlInherited] {
        guard decl.inheritedState == .none else { return decl.inherited }
        guard let clause = decl.inheritance else { decl.inheritedState = .done; return [] }
        decl.inheritedState = .running
        decl.inherited = enter(decl, []) {
            var out: [SwlInherited] = []
            let scope = SwlTypeScope(decl: decl, stage: .structural, isClause: true)
            let allowed = ["unchecked", "retroactive", "preconcurrency", "unsafe", "safe", "reparented"]
            for entry in clause.inheritedTypes {
                var syntax = entry.type
                var isUnchecked = false
                while let attributed = syntax.as(AttributedTypeSyntax.self) {
                    for case .attribute(let attribute) in attributed.attributes where attribute.attributeName.trimmedDescription == "unchecked" { isUnchecked = true }
                    if decl.kind != .extension, let bad = attributed.attributes.first(where: { $0.as(AttributeSyntax.self)?.attributeName.trimmedDescription == "retroactive" }) {
                        report("'@retroactive' only applies in inheritance clauses in extensions", bad, in: decl)
                    }
                    for word in attributed.specifiers { report("'\(word.trimmedDescription)' may only be used on parameters", word, in: decl) }
                    for case .attribute(let attribute) in attributed.attributes where !allowed.contains(attribute.attributeName.trimmedDescription) {
                        report("'@\(attribute.attributeName.trimmedDescription)' cannot be used in an inheritance clause", attribute, in: decl)
                    }
                    syntax = attributed.baseType
                }
                if let suppressed = syntax.as(SuppressedTypeSyntax.self) {
                    if let proto = invertible(suppressed.type, from: decl) {
                        out.append(SwlInherited(type: .void, syntax: entry, suppressed: proto))
                    } else if let proto = nominal(namedBy: suppressed.type, from: decl), proto === known(names.BitwiseCopyable), decl.kind != .protocol {
                        decl.isNotBitwise = true
                    } else {
                        report("'\(suppressed.type.trimmedDescription)' cannot be suppressed", suppressed, in: decl)
                    }
                    continue
                }
                if syntax.is(ClassRestrictionTypeSyntax.self) {
                    out.append(SwlInherited(type: types.existential([], .anyObject), syntax: entry))
                    continue
                }
                let type = resolve(syntax, scope)
                if !type.isError { out.append(SwlInherited(type: type, syntax: entry, isUnchecked: isUnchecked)) }
            }
            return out
        }
        decl.inheritedState = .done
        return decl.inherited
    }

    /// Copyable, Escapable or Deinitable, named by the X of `~X`.
    func invertible(_ syntax: TypeSyntax, from context: SwlDecl) -> SwlDecl? {
        guard let decl = nominal(namedBy: syntax, from: context), isInvertible(decl) else { return nil }
        return decl
    }
    func isInvertible(_ decl: SwlDecl) -> Bool {
        decl.module === swift && (decl.name == names.Copyable || decl.name == names.Escapable || decl.name == names.Deinitable)
    }

    /// The protocols of a type's inheritance clause and its extensions', with the
    /// members of compositions; not those that they inherit.
    func directProtocols(of nominal: SwlDecl) -> [SwlDecl] {
        var out = protocols(in: inherited(by: nominal))
        for ext in nominal.extensions where ext.inheritance != nil { out += protocols(in: inherited(by: ext)) }
        return out
    }
    func protocols(in list: [SwlInherited]) -> [SwlDecl] {
        var out: [SwlDecl] = []
        for entry in list where types.kind(entry.type) == .existential {
            for id in types.existentialProtocols(entry.type) { out.append(decls[Int(id)]) }
        }
        return out
    }

    /// What a protocol inherits directly: its clause, `where Self: P`, and Copyable
    /// and Escapable unless they are suppressed.
    func inheritedProtocols(of proto: SwlDecl) -> [SwlDecl] {
        if proto.inheritsTooMany { return defaultProtocols(suppressed: [], for: proto) }
        var out = protocols(in: inherited(by: proto)) + selfBounds(of: proto)
        for ext in proto.extensions where ext.inheritance != nil { out += protocols(in: inherited(by: ext)) }
        for p in defaultProtocols(suppressed: suppressed(by: proto), for: proto) where !out.contains(where: { $0 === p }) { out.append(p) }
        return out
    }

    func suppressed(by decl: SwlDecl) -> [SwlDecl] {
        if let known = decl.suppressed { return known }
        let out = findSuppressed(by: decl)
        if decl.inheritedState == .done { decl.suppressed = out }
        return out
    }
    private func findSuppressed(by decl: SwlDecl) -> [SwlDecl] {
        var out: [SwlDecl] = []
        for entry in inherited(by: decl) {
            if let not = entry.suppressed { out.append(not); continue }
            guard types.kind(entry.type) == .existential else { continue }
            // `: Equatable & ~Copyable`
            let flags = SwlExistentialFlags(rawValue: types.payload(entry.type))
            for (flag, name) in [(SwlExistentialFlags.noncopyable, names.Copyable), (.nonescapable, names.Escapable), (.nondeinitable, names.Deinitable)] {
                if flags.contains(flag), let proto = known(name) { out.append(proto) }
            }
        }
        if decl.kind == .protocol, let clause = decl.whereClause {
            for requirement in clause.requirements {
                guard case .conformanceRequirement(let r) = requirement.requirement, let not = r.rightType.as(SuppressedTypeSyntax.self),
                      let left = r.leftType.as(IdentifierTypeSyntax.self), name(left.name) == names.bigSelf,
                      let p = invertible(not.type, from: decl) else { continue }
                out.append(p)
            }
        }
        return out
    }

    /// Copyable and Escapable, minus the suppressed ones; and Deinitable where
    /// Copyable, which implies it, is gone.
    func defaultProtocols(suppressed: [SwlDecl], for proto: SwlDecl? = nil) -> [SwlDecl] {
        if let proto, isInvertible(proto) { return [] }
        guard let copyable = known(names.Copyable), let escapable = known(names.Escapable) else { return [] }
        var out: [SwlDecl] = []
        func has(_ p: SwlDecl) -> Bool { suppressed.contains { $0 === p } }
        if !has(copyable) { out.append(copyable) }
        if !has(escapable) { out.append(escapable) }
        if has(copyable), let deinitable = known(names.Deinitable), !has(deinitable) { out.append(deinitable) }
        return out
    }

    /// Everything a protocol inherits, directly or not; not itself.
    func allInheritedProtocols(of proto: SwlDecl) -> [SwlDecl] {
        if proto.allInheritedState == .done { return proto.allInherited }
        if proto.allInheritedState == .running { return [] }
        proto.allInheritedState = .running
        var out: [SwlDecl] = []
        var seen: Set<Int32> = [proto.id]
        var queue = inheritedProtocols(of: proto)
        var next = 0
        while next < queue.count {
            let p = queue[next]
            next += 1
            if p === proto {
                report("protocol '\(types.text(proto.name))' refines itself", proto, id: "circular")
                continue
            }
            guard seen.insert(p.id).inserted else { continue }
            if out.count == SwlSema.maxInherited {
                report("protocol '\(types.text(proto.name))' inherits from too many others", proto, id: "limit")
                proto.inheritsTooMany = true
                out = inheritedProtocols(of: proto)
                break
            }
            out.append(p)
            queue += inheritedProtocols(of: p)
        }
        proto.allInherited = out
        proto.allInheritedSet = Set(out.map(\.id))
        proto.allInheritedState = .done
        return out
    }
    func inherits(_ proto: SwlDecl, from other: SwlDecl) -> Bool {
        _ = allInheritedProtocols(of: proto)
        return proto.allInheritedSet.contains(other.id)
    }

    /// The class a class inherits from, as a type of the subclass's parameters.
    func superclass(of decl: SwlDecl) -> SwlType {
        let type = writtenSuperclass(of: decl)
        // Named before the class's own signature was known: `Box<Base.Element>`.
        guard !type.isNone, types.flags(type).contains(.hasNameMember), decl.signatureState != .running, let signature = signature(of: decl) else { return type }
        decl.superclass = signature.reduce(type)
        return decl.superclass
    }
    private func writtenSuperclass(of decl: SwlDecl) -> SwlType {
        guard decl.kind == .class else { return .none }
        if decl.superclassCount >= 0 || decl.superclassState == .running { return decl.superclass }
        // Up to the first that is known, then down again.
        var line: [SwlDecl] = [], places: [Int32: Int] = [:]
        var at = decl
        while true {
            if at.superclassState == .none { findSuperclass(of: at) }
            places[at.id] = line.count
            line.append(at)
            if at.superclassCount >= 0 || at.superclass.isNone { break }
            let next = decls[Int(types.payload(at.superclass))]
            // Asked for while that one's is looked for: how many there are is found later.
            if next.superclassState == .running { return decl.superclass }
            if let first = places[next.id] {
                // `class A: B {}`, `class B: A {}`: at the first one that is written.
                let ring = line[first...].min { $0.id < $1.id }!
                report("'\(types.text(ring.name))' inherits from itself", ring, id: "circular")
                at.superclass = .none
                break
            }
            at = next
        }
        for d in line.reversed() where d.superclassCount < 0 {
            d.superclassCount = d.superclass.isNone ? 0 : decls[Int(types.payload(d.superclass))].superclassCount + 1
            if d.superclassCount == SwlSema.maxClasses {
                report("class '\(types.text(d.name))' inherits from too many others", d, id: "limit")
                d.superclass = .none
                d.superclassCount = 0
            }
        }
        return decl.superclass
    }
    /// The first class in the inheritance clause.
    private func findSuperclass(of decl: SwlDecl) {
        decl.superclassState = .running
        for entry in inherited(by: decl) {
            // `: Base & P`, by an alias
            let type = types.kind(entry.type) == .existential ? SwlType(id: types.operand(entry.type, 0)) : entry.type
            if !type.isNone, types.kind(type) == .nominal, decls[Int(types.payload(type))].kind == .class { decl.superclass = type; break }
        }
        decl.superclassState = .done
    }
    /// A class and those above it that something isn't done for yet, the uppermost first: what
    /// a class has from its superclass is worked out from there, not by a recursion.
    func classes(above nominal: SwlDecl, until isDone: (SwlDecl) -> Bool) -> [SwlDecl] {
        var line = [nominal]
        while let next = superclassDecl(of: line[line.count - 1]), !isDone(next), line.count <= SwlSema.maxClasses { line.append(next) }
        return line.reversed()
    }
    func superclassDecl(of decl: SwlDecl) -> SwlDecl? {
        let type = writtenSuperclass(of: decl)
        return type.isNone ? nil : decls[Int(types.payload(type))]
    }
}
