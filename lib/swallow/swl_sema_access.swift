// Whether a declaration's own type names only what everybody who sees the declaration can
// see: `public func f(_: Hidden)`. A port of the errors of AccessControlChecker and
// UsableFromInlineChecker (swift, lib/Sema/TypeCheckAccess.cpp, Apache 2.0 with the Runtime
// Library Exception) for a program in one module; what is only a warning there is left out.

/// Who sees a declaration: everybody, the package, the module, a file, or what is inside
/// one type.
struct SwlScopeOfAccess {
    enum Level: UInt8 { case everybody, package, module, file, type }
    var level = Level.everybody
    var type: SwlDecl?

    var text: String {
        switch level {
        case .everybody: return "public"
        case .package: return "package"
        case .module: return "internal"
        case .file: return "fileprivate"
        case .type: return "private"
        }
    }
    /// Whether everybody in it is also in `other`. The files are the same if both are one:
    /// a file doesn't see what is only for another one.
    func isInside(_ other: SwlScopeOfAccess) -> Bool {
        guard other.level == .type else { return level.rawValue >= other.level.rawValue }
        var at = type
        while let decl = at {
            if decl.selfNominal === other.type { return true }
            at = decl.kind == .extension ? decl.extended?.parent : decl.parent
        }
        return false
    }
}

/// See `SwlSema.copying`.
enum SwlCopying { case inlinable, always, never }

extension SwlSema {
    /// `inlined` counts `@usableFromInline` as public: what code sees that is inlined elsewhere.
    func scopeOfAccess(_ decl: SwlDecl, inlined: Bool = false, isAlone: Bool = false) -> SwlScopeOfAccess {
        var out = SwlScopeOfAccess()
        var at = Optional(decl)
        while let next = at, next.kind != .module {
            if next.kind == .extension { at = next.extended; continue }
            var access = access(of: next)
            if inlined, access < .public, isUsableFromInline(next) { access = .public }
            var here = SwlScopeOfAccess()
            switch access {
            case .open, .public: break
            case .package: here.level = .package
            case .internal: here.level = .module
            case .fileprivate: here.level = .file
            case .private:
                here.type = next.parent?.selfNominal
                here.level = here.type == nil ? .file : .type
            }
            if here.level.rawValue > out.level.rawValue { out = here }
            if isAlone { break }
            at = next.parent
        }
        return out
    }
    /// What a declaration says of whether other modules get a copy of its body, or nil.
    /// (getExplicitCodeGenerationModel in Decl.cpp)
    func copying(of decl: SwlDecl) -> SwlCopying? {
        var out: SwlCopying?
        for attribute in decl.attributes {
            let words = attribute.syntax.arguments?.tokens(viewMode: .sourceAccurate).map(\.text)
            switch types.text(attribute.name) {
            case "export": return words?.first == "interface" ? .never : .always
            case "_alwaysEmitIntoClient": return .always
            case "_neverEmitIntoClient": return .never
            case "inlinable": out = .inlinable
            case "inline": if words?.first == "always", access(of: decl) >= .package, scopeOfAccess(decl).level.rawValue <= SwlScopeOfAccess(level: .package).level.rawValue { out = .inlinable }
            default: break
            }
        }
        if out == nil, let storage = decl.storage, storage !== decl, scopeOfAccess(storage).level == .everybody { return copying(of: storage) }
        return out
    }
    private func isUsableFromInline(_ decl: SwlDecl) -> Bool {
        for d in [decl, decl.storage] {
            guard let d else { continue }
            if has(d, names.usableFromInline) { return true }
            if let how = copying(of: d), how != .never { return true }
        }
        // One that a class inherits is as the one that was written, which other modules have to
        // see (configureInheritedDesignatedInitAttributes in CodeSynthesis.cpp).
        if decl.kind == .initializer, decl.syntax == nil, var other = decl.overridden {
            while let parent = other.parent, scopeOfAccess(parent, inlined: true).level == .everybody {
                guard other.syntax == nil, let next = other.overridden else { return access(of: other) >= .public || isUsableFromInline(other) }
                other = next
            }
            return false
        }
        // Requirements and cases are as their type.
        if let parent = decl.parent, parent.kind == .protocol || decl.kind == .enumElement { return has(parent, names.usableFromInline) || access(of: parent) >= .public }
        return false
    }

    /// The narrowest scope of what a type names, if it is narrower than `limit`.
    private func tooNarrow(_ type: SwlType, _ syntax: Syntax?, for limit: SwlScopeOfAccess, _ user: SwlDecl, _ inlined: Bool) -> SwlScopeOfAccess? {
        var worst: SwlScopeOfAccess?
        func note(_ decl: SwlDecl) {
            // Other modules' only names what is public there.
            guard decl.module === user.module, decl.kind != .genericParam, decl.kind != .associatedType else { return }
            let scope = scopeOfAccess(decl, inlined: inlined)
            if !limit.isInside(scope), worst == nil || !worst!.isInside(scope) { worst = scope }
        }
        if !type.isNone, !type.isError {
            _ = types.contains(type) { t in
                switch self.types.kind(t) {
                case .nominal: note(self.decls[Int(self.types.payload(t))])
                case .existential: for id in self.types.existentialProtocols(t) { note(self.decls[Int(id)]) }
                case .opaque:
                    let owner = self.decls[Int(self.types.payload(t))], index = Int(self.types.operand(t, 0))
                    if index < owner.opaqueConstraints.count, self.types.kind(owner.opaqueConstraints[index]) == .existential {
                        for id in self.types.existentialProtocols(owner.opaqueConstraints[index]) { note(self.decls[Int(id)]) }
                    }
                default: break
                }
                return false
            }
        }
        // A typealias that is hidden isn't in the type any more.
        if let syntax, let module = user.module {
            let hidden = hiddenAliases(of: module)
            if !hidden.isEmpty {
                var stack = [syntax]
                while let next = stack.popLast() {
                    if let named = next.as(IdentifierTypeSyntax.self) {
                        let name = name(named.name)
                        if hidden.contains(name), let found = lookupType(name, from: user)?.decl, found.kind == .typealias { note(found) }
                    }
                    for child in next.children(viewMode: .sourceAccurate) { stack.append(child) }
                }
            }
        }
        return worst
    }
    /// Names of a module's typealiases that not everybody sees.
    private func hiddenAliases(of module: SwlDecl) -> Set<SwlName> {
        if let known = hiddenAliasNames[module.id] { return known }
        var out: Set<SwlName> = []
        for decl in decls where decl.kind == .typealias && decl.module === module && access(of: decl) < .public { out.insert(decl.name) }
        hiddenAliasNames[module.id] = out
        return out
    }

    func checkAccessOfTypes(_ decl: SwlDecl) {
        guard decl.file >= 0, !decl.modifiers.contains(.implicit), decl.kind != .module, !isInBody(decl) else { return }
        checkAccessOfTypes(decl, inlined: false)
        guard decl.kind != .extension else { return }
        let access = access(of: decl)
        if access == .internal || access == .package, isUsableFromInline(decl) { checkAccessOfTypes(decl, inlined: true) }
    }

    private func checkAccessOfTypes(_ decl: SwlDecl, inlined: Bool) {
        // A function's own types are seen in it alone.
        if decl.isLocal { return }
        var limit: SwlScopeOfAccess
        if decl.kind == .extension {
            // Only one that says what its members are.
            guard let written = decl.writtenAccess, let nominal = decl.extended else { return }
            limit = scopeOfAccess(nominal)
            let own = SwlScopeOfAccess(level: written >= .public ? .everybody : written == .package ? .package : written == .internal ? .module : .file)
            if own.level.rawValue < limit.level.rawValue, limit.level != .type || own.level != .file {
                return report("extension of \(limit.text) \(nominal.kind == .protocol ? "protocol" : nominalText(nominal)) cannot be declared \(written.text)", decl, id: "access")
            }
            limit = own
        } else { limit = scopeOfAccess(decl, inlined: inlined) }
        var worst: SwlScopeOfAccess?, what = ""
        func check(_ type: SwlType, _ syntax: Syntax?, _ use: @autoclosure () -> String) {
            guard let found = tooNarrow(type, syntax, for: limit, decl, inlined) else { return }
            if worst == nil || !worst!.isInside(found) { worst = found; what = use() }
        }
        func say(_ kind: String) {
            guard let worst else { return }
            if inlined { report("\(kind) of a '@usableFromInline' declaration: \(what) must be '@usableFromInline' or public", decl, id: "access") }
            else if decl.writtenAccess != nil || decl.parent?.kind == .protocol { report("\(kind) cannot be declared \(access(of: decl).text) because \(what) \(worst.level == .module ? "an" : "a") \(worst.text) type", decl, id: "access") }
            else { report("\(kind) must be declared \(worst.level == .type || worst.level == .file && decl.parent?.kind == .module ? "private or fileprivate" : worst.text) because \(what) \(worst.level == .module ? "an" : "a") \(worst.text) type", decl, id: "access") }
        }
        /// Generic parameters and `where` have an error of their own.
        func checkGenerics(_ kind: String) {
            var scope = SwlTypeScope(decl: decl)
            scope.isSilent = true
            for p in decl.genericClause?.parameters ?? [] {
                if let type = p.inheritedType { check(resolve(type, scope), Syntax(type), "its generic parameter uses") }
            }
            checkWhere(decl.whereClause, scope, "its generic requirement uses")
            say(kind)
            worst = nil
        }
        func checkWhere(_ clause: GenericWhereClauseSyntax?, _ scope: SwlTypeScope, _ use: String) {
            for r in clause?.requirements ?? [] {
                switch r.requirement {
                case .conformanceRequirement(let c): check(resolve(c.leftType, scope), Syntax(c.leftType), use); check(resolve(c.rightType, scope), Syntax(c.rightType), use)
                case .sameTypeRequirement(let s):
                    if case .type(let t) = s.leftType { check(resolve(t, scope), Syntax(t), use) }
                    if case .type(let t) = s.rightType { check(resolve(t, scope), Syntax(t), use) }
                default: break
                }
            }
        }
        func checkInherited(_ use: String, only wanted: (SwlType) -> Bool) {
            for entry in inherited(by: decl) where entry.suppressed == nil && wanted(entry.type) { check(entry.type, Syntax(entry.syntax), use) }
        }
        let isMember = decl.isInTypeContext
        if let ext = decl.parent, ext.kind == .extension, ext.whereClause != nil, let written = decl.writtenAccess, !inlined {
            // What an extension asks for limits its members.
            let mine = limit
            limit = SwlScopeOfAccess(level: written >= .public ? .everybody : written == .package ? .package : written == .internal ? .module : .file)
            var scope = SwlTypeScope(decl: ext)
            scope.isSilent = true
            checkWhere(ext.whereClause, scope, "")
            if let found = worst { report("cannot declare \(written == .internal ? "an" : "a") \(written.text) member in an extension with \(found.text) requirements", decl, id: "access") }
            limit = mine
            worst = nil
        }
        switch decl.kind {
        case .function, .initializer:
            let kind = decl.kind == .initializer ? "initializer" : isMember ? "method" : "function"
            checkGenerics(kind)
            for p in params(of: decl) { check(p.type, p.syntax, "its parameter uses") }
            check(thrownType(of: decl), nil, "its thrown error uses")
            if decl.kind == .function { check(decl.type, decl.syntax?.as(FunctionDeclSyntax.self)?.signature.returnClause.map { Syntax($0) }, "its result uses") }
            say(kind)
        case .subscript:
            for p in params(of: decl) { check(p.type, p.syntax, "its index uses") }
            check(decl.type, decl.syntax?.as(SubscriptDeclSyntax.self).map { Syntax($0.returnClause) }, "its element type uses")
            say("subscript")
        case .variable:
            // Everybody knows how such a struct is laid out.
            if !decl.isStatic, let owner = decl.nominalParent, owner.kind == .struct, has(owner, names.frozen), scopeOfAccess(owner, inlined: true).level == .everybody, isStored(decl),
               tooNarrow(variableType(of: decl), decl.typeSyntax.map { Syntax($0) }, for: SwlScopeOfAccess(), decl, true) != nil {
                report("type referenced from a stored property in a '@frozen' struct must be '@usableFromInline' or public", decl, id: "access")
            }
            check(variableType(of: decl), decl.typeSyntax.map { Syntax($0) }, "its type uses")
            say(isMember ? "property" : decl.modifiers.contains(.let) ? "constant" : "variable")
        case .typealias:
            check(underlyingType(of: decl), decl.typeSyntax.map { Syntax($0) }, "its underlying type uses")
            say("type alias")
        case .associatedType:
            checkInherited("its requirement uses") { _ in true }
            if let type = decl.typeSyntax {
                var scope = SwlTypeScope(decl: decl)
                scope.isSilent = true
                check(resolve(type, scope), Syntax(type), "its default definition uses")
            }
            say("associated type")
        case .struct, .enum, .class:
            checkGenerics(nominalText(decl))
            if decl.kind == .enum { checkInherited("its raw type uses") { types.kind($0) != .existential } }
            if decl.kind == .class {
                let base = superclass(of: decl)
                if !base.isNone { checkInherited("its superclass uses") { $0 == base || types.kind($0) == .existential && types.operand($0, 0) == base.id } }
            }
            say(nominalText(decl))
        case .protocol:
            checkInherited("it refines") { _ in true }
            say("protocol")
        case .enumElement:
            // Only the payload, and against the enum.
            for e in decl.parent.map({ enumElements(of: $0) }) ?? [] where e.decl === decl { for p in e.payload { check(p.type, p.syntax, "its associated value uses") } }
            say("enum case")
        case .extension:
            if decl.whereClause != nil { checkGenerics("extension") }
        default: break
        }
    }

    /// A witness has to be seen by everybody who sees the conformance. (Port of
    /// `checkWitnessAccess` and `witness_not_accessible_proto`.)
    func checkAccess(ofWitness decl: SwlDecl, _ requirement: SwlDecl, _ c: SwlConformance) {
        guard decl.module === c.context.module, !decl.modifiers.contains(.implicit), decl.derivedFor == nil, decl.kind != .enumElement else { return }
        let proto = scopeOfAccess(c.proto), nominal = scopeOfAccess(c.nominal)
        let wanted = proto.isInside(nominal) ? proto : nominal
        // An extension's members are as its type is, whatever their own type is; but a
        // protocol's extension counts for nothing here.
        let at = decl.parent === c.context ? decl : c.context
        let mine = scopeOfAccess(decl, isAlone: decl.nominalParent?.kind == .protocol)
        if !wanted.isInside(mine) {
            let level = min(access(of: c.nominal), access(of: c.proto), .public)
            report("\(decl.kind == .function ? "method" : decl.kind == .initializer ? "initializer" : decl.kind == .typealias ? "type alias" : "property") '\(fullName(decl))' must be declared \(level == .public ? "public" : max(level, .fileprivate).text) because it matches a requirement in \(access(of: c.proto).text) protocol '\(types.text(c.proto.name))'", at, id: "access")
            return
        }
        guard decl.kind.isStorage, storage(of: requirement).write != .immutable, let setter = decl.writtenSetterAccess else { return }
        if setter < max(min(access(of: c.nominal), access(of: c.proto), .public), .fileprivate) {
            report("setter for property '\(types.text(decl.name))' must be as accessible as its enclosing type because it matches a requirement in protocol '\(types.text(c.proto.name))'", at, id: "access")
        }
    }
}
