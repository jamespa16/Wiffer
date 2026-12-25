// Rules that a program can break although every name in it means something: what
// `checkAll` reports beyond the questions it asks. None of these change an answer.

/// `Foo<A, B>` as written somewhere: Foo's requirements are checked at the end, when
/// asking about conformances can't get in the way of finding them.
struct SwlGenericUse {
    var decl: SwlDecl
    var args: [SwlType]
    /// Where it is written; its signature says what the arguments' parameters are.
    var owner: SwlDecl
    var syntax: Syntax

    struct Key: Hashable { var decl: Int32; var args: [SwlType]; var owner: Int32 }
    var key: Key { Key(decl: decl.id, args: args, owner: owner.id) }
}

extension SwlSema {
    func nominalText(_ decl: SwlDecl) -> String { decl.kind == .struct ? "struct" : decl.kind == .enum ? "enum" : "class" }

    func checkRules(_ decl: SwlDecl) {
        checkSuppressed(decl)
        checkClause(decl)
        checkForeign(decl)
        checkModifiers(decl)
        checkAttributes(decl)
        checkPlacement(decl)
        checkAccessOfTypes(decl)
        checkSelf(in: decl)
        switch decl.kind {
        case .struct, .class, .enum:
            checkInheritance(decl)
            checkStoredTypes(decl)
            synthesizeInitializers(of: decl)
            checkRedeclarations(decl.memberTable)
        case .protocol:
            checkConstraints(decl)
            checkRedeclarations(decl.memberTable)
        case .module: checkRedeclarations(decl.memberTable)
        case .extension:
            checkInheritance(decl)
            // A type of another module: its own members are checked there.
            if let nominal = decl.extended, nominal.module !== decl.module {
                var table: [SwlName: [SwlDecl]] = [:]
                for member in decl.members where table[member.name] == nil {
                    table[member.name] = (nominal.memberTable[member.name] ?? []).filter { $0.module === decl.module && $0.id <= decl.members.last!.id }
                }
                checkRedeclarations(table, in: decl)
            }
        case .associatedType:
            if decl.parent?.kind != .protocol { report("associated types can only be defined in a protocol", decl, id: "place") }
            else { checkConstraints(decl) }
        case .enumElement: if decl.parent?.kind != .enum { report("enum 'case' is not allowed outside of an enum", decl, id: "place") }
        case .function, .initializer, .deinitializer, .subscript, .variable:
            checkPlace(decl)
            if decl.kind == .variable, !decl.opaqueConstraints.isEmpty, decl.binding?.initializer == nil, decl.accessors.isEmpty {
                report("property declares an opaque return type, but has no initializer expression from which to infer an underlying type", decl, id: "opaque")
            }
            checkParams(decl)
            checkOverride(decl)
            checkThrown(decl)
            for accessor in decl.accessors { checkThrown(accessor) }
            checkInferredOpaque(decl)
        default: break
        }
    }

    /// Generic arguments that don't meet the type's requirements.
    func checkGenericUses() {
        var next = 0
        while next < genericUses.count {
            let use = genericUses[next]
            next += 1
            guard let wanted = signature(of: use.decl) else { continue }
            let params = contextParams(of: use.decl), mine = signature(of: use.owner)
            guard params.count == use.args.count, !use.args.contains(where: isUnfinished) else { continue }
            for (param, arg) in zip(params, use.args) where !param.modifiers.contains(.pack) && types.isValue(arg) != param.modifiers.contains(.value) {
                if arg.isError { continue }
                report("cannot pass type '\(shown(arg))' as a \(param.modifiers.contains(.value) ? "value for generic value" : "type for generic parameter") '\(types.text(param.name))'", use.syntax, in: use.owner, id: "arguments")
            }
            for r in wanted.requirements {
                let subject = substitute(r.subject, params, use.args)
                let other = r.type.isNone ? r.type : substitute(r.type, params, use.args)
                if subject.isError || other.isError { continue }
                if isSatisfied(r.with(subject, other), mine) {
                    guard r.kind == .conformance, isUnavailable(subject, r.proto!, from: use.owner) else { continue }
                    report("conformance of '\(shown(subject))' to '\(types.text(r.proto!.name))' is unavailable", use.syntax, in: use.owner, id: "arguments")
                    break
                }
                let name = types.text((use.decl.extended ?? use.decl).name)
                switch r.kind {
                case .conformance: report("type '\(shown(subject))' does not conform to protocol '\(types.text(r.proto!.name))'", use.syntax, in: use.owner, id: "arguments")
                case .sameType: report("'\(name)' requires the types '\(shown(subject))' and '\(shown(other))' be equivalent", use.syntax, in: use.owner, id: "arguments")
                case .superclass: report("'\(name)' requires that '\(shown(subject))' inherit from '\(shown(other))'", use.syntax, in: use.owner, id: "arguments")
                case .layout: report("'\(name)' requires that '\(shown(subject))' be a class type", use.syntax, in: use.owner, id: "arguments")
                }
                break
            }
        }
        genericUses = []
        guard let error = known(names.Error) else { return }
        for use in thrownUses where !satisfies(use.type, error, signature(of: use.owner)) {
            report("thrown type '\(shown(use.type))' does not conform to the 'Error' protocol", use.syntax, in: use.owner, id: "thrown")
        }
        thrownUses = []
        guard let copyable = known(names.Copyable) else { return }
        for use in copyUses where !isUnfinished(use.type) && !satisfies(use.type, copyable, signature(of: use.owner)) {
            report(use.isParam ? "parameter of noncopyable type '\(shown(use.type))' must specify ownership" : "tuple with noncopyable element type '\(shown(use.type))' is not supported", use.syntax, in: use.owner, id: "ownership")
        }
        copyUses = []
        for use in suppressions {
            guard let signature = signature(of: use.owner) else { continue }
            let subject = signature.reduce(use.subject), name = types.text(use.proto.name)
            if types.isTypeParameter(subject), signature.conforms(subject, to: use.proto) { report("'\(shown(subject))' required to be '\(name)' but is marked with '~\(name)'", use.owner, id: "suppressed") }
        }
        suppressions = []
        for use in mixedCompositions {
            let flags = SwlExistentialFlags(rawValue: types.payload(use.type)), isClass = flags.contains(.anyObject) || types.operand(use.type, 0) != SwlType.none.id
            for (flag, name) in [(SwlExistentialFlags.noncopyable, names.Copyable), (.nonescapable, names.Escapable)] where flags.contains(flag) {
                guard let proto = known(name), isClass || types.existentialProtocols(use.type).contains(where: { let p = decls[Int($0)]; return p === proto || allInheritedProtocols(of: p).contains { $0 === proto } }) else { continue }
                report("composition cannot contain '~\(types.text(name))' when another member requires '\(types.text(name))'", use.syntax, in: use.owner, id: "suppressed")
            }
        }
        mixedCompositions = []
    }
    /// Whether a type in a body has something in it that the solver has yet to find.
    private func isUnfinished(_ type: SwlType) -> Bool {
        types.flags(type).contains(.hasError) || types.contains(type) { t in
            self.types.kind(t) == .nominal && (self.types.payload(t) == self.placeholder.id || self.types.operandCount(t) < self.contextParams(of: self.decls[Int(self.types.payload(t))]).count)
        }
    }

    /// What a protocol or an associated type is said to conform to: no `any P`, and the
    /// arguments in `Collection<Set<A>>` have to be possible ones.
    private func checkConstraints(_ decl: SwlDecl) {
        for entry in inherited(by: decl) where entry.suppressed == nil && !entry.type.isError {
            if types.kind(entry.type) == .existential, !isConstraint(entry.syntax.type, from: decl) {
                report("inheritance from non-protocol, non-class type '\(shown(entry.type))'", entry.syntax, in: decl, id: "inheritance")
            }
            for m in types.kind(entry.type) == .existential ? types.existentialMembers(entry.type).map(\.type) : [entry.type] { noteUses(in: m, entry.syntax, decl.kind == .protocol ? decl : decl.parent ?? decl) }
        }
    }
    private func noteUses(in type: SwlType, _ syntax: some SyntaxProtocol, _ owner: SwlDecl) {
        _ = types.contains(type) { t in
            guard self.types.kind(t) == .nominal, self.types.operandCount(t) > 0 else { return false }
            self.genericUses.append(SwlGenericUse(decl: self.decls[Int(self.types.payload(t))], args: (0..<self.types.operandCount(t)).map { self.types.typeOperand(t, $0) }, owner: owner, syntax: Syntax(syntax)))
            return false
        }
    }

    private func checkInheritance(_ decl: SwlDecl) {
        for (i, entry) in inherited(by: decl).enumerated() where entry.suppressed == nil {
            if entry.type.isError || types.kind(entry.type) == .existential && isConstraint(entry.syntax.type, from: decl) { continue }
            let what = shown(entry.type)
            if types.kind(entry.type) == .nominal, decl.kind == .class {
                let base = decls[Int(types.payload(entry.type))]
                if base.kind == .class {
                    if i > 0 { report("superclass '\(what)' must appear first in the inheritance clause", entry.syntax, in: decl, id: "inheritance") }
                    else if decl.writtenAccess == .open, access(of: base) < .open { report("superclass '\(what)' of open class must be open", entry.syntax, in: decl, id: "inheritance") }
                    else if base.modifiers.contains(.final) { report("inheritance from a final class '\(what)'", entry.syntax, in: decl, id: "inheritance") }
                    else if decl.module !== swift, (0..<types.operandCount(entry.type)).contains(where: { let t = types.typeOperand(entry.type, $0); return types.kind(t) == .nominal && types.payload(t) == decl.id }) {
                        report("class '\(types.text(decl.name))' cannot inherit from '\(what)' in Embedded Swift because a generic argument of the superclass refers to the subclass itself", entry.syntax, in: decl, id: "inheritance")
                    }
                    continue
                }
            }
            if decl.kind == .enum {
                if i > 0 { report("raw type '\(what)' must appear first in the enum inheritance clause", entry.syntax, in: decl, id: "inheritance") }
                let literals = ["Integer", "Float", "String", "ExtendedGraphemeCluster", "UnicodeScalar", "Boolean"]
                if !literals.contains(where: { known("ExpressibleBy" + $0 + "Literal").map { satisfies(entry.type, $0, nil) } ?? false }) {
                    report("raw type '\(what)' is not expressible by a string, integer, or floating-point literal", entry.syntax, in: decl, id: "inheritance")
                }
                continue
            }
            report("inheritance from non-protocol\(decl.kind == .class ? ", non-class" : "") type '\(what)'", entry.syntax, in: decl, id: "inheritance")
        }
    }

    /// A copyable type can't hold one that isn't, nor an escapable one a nonescapable.
    private func checkStoredTypes(_ nominal: SwlDecl) {
        for name in [names.Copyable, names.Escapable] where nominal.kind != .class || name == names.Escapable {
            guard let proto = known(name), let ref = conformance(of: selfType(of: nominal), to: proto) else { continue }
            let mine = signature(of: ref.normal?.context ?? nominal)
            func check(_ type: SwlType, _ decl: SwlDecl, _ what: String) {
                if type.isError || satisfies(type, proto, mine) { return }
                let p = types.text(name)
                report("\(what) '\(types.text(decl.name))' of '\(p)'-conforming \(nominalText(nominal)) '\(types.text(nominal.name))' has non-'\(p)' type '\(shown(type))'", decl, id: "stored")
            }
            if nominal.kind == .enum { for e in enumElements(of: nominal) { for p in e.payload { check(p.type, e.decl, "associated value") } } }
            else { for p in storedProperties(of: nominal) { check(p.type, p.decl, "stored property") } }
        }
    }

    /// Port of CheckRedeclarationRequest (lib/Sema/TypeCheckDeclPrimary.cpp).
    private func checkRedeclarations(_ table: [SwlName: [SwlDecl]], in context: SwlDecl? = nil) {
        // As they are written: a table's order is another one in every run.
        for list in table.values.filter({ $0.count > 1 }).sorted(by: { ($0[0].file, $0[0].offset) < ($1[0].file, $1[0].offset) }) {
            var keys: [Int32: SwlOverloadKey] = [:]
            for decl in list where (context == nil || decl.parent === context) && !decl.modifiers.contains(.implicit) {
                for other in list where other !== decl && other.module === decl.module {
                    // Of two in a file the second one is wrong.
                    if other.file == decl.file, !other.modifiers.contains(.implicit), decl.offset < other.offset { continue }
                    if other.modifiers.contains(.implicit), other.kind != .initializer || decl.kind != .initializer { continue }
                    // The same one overridden twice, whatever the types are.
                    if decl.modifiers.contains(.override) || decl.modifiers.contains(.required), decl.kind == other.kind, decl.isStatic == other.isStatic, decl.labels == other.labels, !other.modifiers.contains(.implicit),
                       let base = overridden(by: decl), base === overridden(by: other) {
                        report("'\(fullName(decl))' has already been overridden", decl, id: "override")
                        break
                    }
                    guard isVisible(other, from: decl), conflicts(decl, other, &keys), !isForOtherVersions(decl, other) else { continue }
                    if other.modifiers.contains(.implicit) {
                        // An inherited one: what is wrong with that the override check says.
                        if other.isStub || other.nominalParent?.kind == .class && overridden(by: other) != nil { continue }
                        report("invalid redeclaration of synthesized '\(fullName(decl))'", decl, id: "redeclaration")
                        break
                    }
                    report("invalid redeclaration of '\(fullName(decl))'", decl, id: "redeclaration")
                    break
                }
            }
        }
    }
    /// The declarations of a block: here only a full name that is the same counts.
    func checkRedeclarations(ofBlock list: [SwlDecl]) {
        var keys: [Int32: SwlOverloadKey] = [:]
        for (i, decl) in list.enumerated() where i > 0 {
            let isRepeated = list[..<i].contains { other in
                other.name == decl.name && other.labels == decl.labels && (other.kind == .function) == (decl.kind == .function) && conflicts(decl, other, &keys)
            }
            if isRepeated { report("invalid redeclaration of '\(fullName(decl))'", decl, id: "redeclaration") }
        }
    }
    /// What two functions of the same name differ in, if they can both be there.
    /// (ValueDecl::getOverloadSignatureType)
    struct SwlOverloadKey: Equatable {
        var params: [SwlType] = []
        var flags: [Int32] = []
        var result = SwlType.none
        var isOpaque = false
        var requirements: [SwlRequirement] = []
        var generics = 0
    }
    func overloadKey(_ d: SwlDecl) -> SwlOverloadKey? {
        var out = SwlOverloadKey()
        let signature = signature(of: d) ?? d.parent.flatMap { self.signature(of: $0) }
        out.requirements = signature?.requirements ?? []
        out.generics = signature?.params.count ?? 0
        if d.kind == .variable { return out }
        // A function that is passed is the same with and without `@escaping`.
        func plain(_ type: SwlType) -> SwlType {
            types.transform(type) { t in
                if self.types.kind(t) == .existential, let less = self.minimal(t) { return less == t ? nil : plain(less) }
                return self.types.kind(t) == .function && self.settingEscaping(t, true) != t ? plain(self.settingEscaping(t, true)) : nil
            }
        }
        for p in params(of: d) {
            if p.type.isError { return nil }
            out.params.append(plain(p.type))
            // A memberwise initialiser owns what it is given, but doesn't say so.
            let isMemberwise = d.kind == .initializer && d.modifiers.contains(.implicit)
            out.flags.append(p.flags.inType.subtracting(isMemberwise ? [.isolated, .owned] : .isolated).rawValue)
        }
        switch d.kind {
        case .function, .subscript:
            let result = resultType(of: d)
            if result.isError { return nil }
            out.isOpaque = !d.opaqueConstraints.isEmpty
            out.result = types.kind(result) == .opaque ? types.existential([]) : plain(result)
        case .enumElement: out.result = d.parent.map { selfType(of: $0) } ?? .none
        default: break
        }
        return out
    }
    /// `any P & Q` without what another part says already: `Q` where P inherits from it or
    /// the class conforms to it, `AnyObject` beside a class. A
    /// protocol by itself stays as it is. (getMinimalCanonicalType)
    private func minimal(_ type: SwlType) -> SwlType? {
        var base = types.typeOperand(type, 0)
        let all = types.existentialProtocols(type).map { decls[Int($0)] }
        var flags = SwlExistentialFlags(rawValue: types.payload(type))
        if all.count + (base.isNone ? 0 : 1) + (flags.contains(.anyObject) ? 1 : 0) < 2 { return nil }
        // A superclass that one of the protocols asks for is written out. (getUpperBound)
        if base.isNone, let known = opaqueSignature(types.opened(type, 0)) {
            base = known.signature.superclass(of: known.type)
            while !base.isNone, types.flags(base).contains(.hasParam) { base = superclassType(of: base) }
        }
        let kept = all.filter { p in
            if !base.isNone, conformance(of: base, to: p) != nil { return false }
            return !all.contains { $0 !== p && allInheritedProtocols(of: $0).contains { $0 === p } }
        }
        if !base.isNone || kept.contains(where: { signature(of: $0)?.isClass(types.param(0, 0)) == true }) { flags.remove(.anyObject) }
        let members = types.existentialMembers(type)
        if kept.isEmpty, members.isEmpty, flags.isEmpty, !base.isNone { return base }
        return types.existential(kept, superclass: base, flags, members: members)
    }
    /// Port of `conflicting` (lib/AST/Decl.cpp).
    private func conflicts(_ a: SwlDecl, _ b: SwlDecl, _ keys: inout [Int32: SwlOverloadKey]) -> Bool {
        func isInstance(_ d: SwlDecl) -> Bool { d.isInTypeContext && (d.kind.isStorage || d.kind == .function) && !d.isStatic }
        func isType(_ d: SwlDecl) -> Bool { d.kind.isNominal || d.kind == .typealias || d.kind == .associatedType }
        func isExtension(_ d: SwlDecl) -> Bool { d.parent?.kind == .extension && d.nominalParent?.kind == .protocol }
        func key(_ d: SwlDecl) -> SwlOverloadKey? {
            if let known = keys[d.id] { return known }
            guard let made = overloadKey(d) else { return nil }
            keys[d.id] = made
            return made
        }
        guard a.isInTypeContext == b.isInTypeContext, isExtension(a) == isExtension(b), isInstance(a) == isInstance(b),
              (a.kind == .subscript) == (b.kind == .subscript), (a.kind == .initializer) == (b.kind == .initializer),
              a.modifiers.intersection([.prefix, .postfix]) == b.modifiers.intersection([.prefix, .postfix]),
              !a.kind.isOperator, !b.kind.isOperator, a.kind != .precedenceGroup, b.kind != .precedenceGroup, a.kind != .macro, b.kind != .macro else { return false }
        func isCompound(_ d: SwlDecl) -> Bool { d.kind == .function || d.kind == .initializer || d.kind == .subscript || d.kind == .enumElement && !d.labels.isEmpty }
        if isCompound(a) != isCompound(b) {
            if a.kind == .variable && !b.labels.isEmpty || b.kind == .variable && !a.labels.isEmpty { return false }
        } else if a.labels != b.labels { return false }
        let cases = (a.kind == .enumElement, b.kind == .enumElement)
        if cases.0 && b.kind == .function || cases.1 && a.kind == .function { return key(a) != nil && key(a) == key(b) }
        if cases.0 && cases.1 || cases.0 && isType(b) || cases.1 && isType(a) { return true }
        if (a.kind == .function) != (b.kind == .function) || (a.kind == .variable) != (b.kind == .variable) { return true }
        if isType(a) {
            // Aliases can be there for other arguments.
            return a.kind != .typealias || b.kind != .typealias || a.parent === b.parent || a.parent.flatMap { signature(of: $0) } === b.parent.flatMap { signature(of: $0) }
        }
        guard let mine = key(a), let theirs = key(b) else { return false }
        return mine == theirs
    }
    /// Two that are never there together, as `@available(swift, obsoleted: 4)` says.
    private func isForOtherVersions(_ a: SwlDecl, _ b: SwlDecl) -> Bool {
        guard has(a, names.available), has(b, names.available) else { return false }
        let differs = a.kind == .initializer && b.kind == .initializer && a.modifiers.contains(.failable) != b.modifiers.contains(.failable)
            || a.kind.isFunction && b.kind.isFunction && a.modifiers.contains(.throwing) != b.modifiers.contains(.throwing)
            || a.kind == .variable && b.kind == .variable && !isStored(a) && !isStored(b) && variableType(of: a) != variableType(of: b)
        guard differs else { return false }
        func range(_ d: SwlDecl) -> (from: [Int]?, to: [Int]?) {
            var out: (from: [Int]?, to: [Int]?) = (nil, nil)
            for attribute in d.attributes where attribute.name == names.available {
                guard case .availability(let list)? = attribute.syntax.arguments, list.first?.argument.trimmedDescription == "swift" else { continue }
                for part in list {
                    guard case .availabilityLabeledArgument(let a) = part.argument, case .version(let v) = a.value else { continue }
                    let version = v.trimmedDescription.split(separator: ".").compactMap { Int($0) }
                    if a.label.text == "introduced" { out.from = version } else if a.label.text == "obsoleted" { out.to = version }
                }
            }
            return out
        }
        func ends(_ x: [Int]?, before y: [Int]?) -> Bool { x != nil && y != nil && !y!.lexicographicallyPrecedes(x!) }
        let (mine, theirs) = (range(a), range(b))
        return ends(mine.to, before: theirs.from) || ends(theirs.to, before: mine.from)
    }

    private func checkPlace(_ decl: SwlDecl) {
        guard decl.kind == .subscript || decl.kind == .initializer || decl.kind == .deinitializer else { return }
        guard let nominal = decl.nominalParent, decl.kind != .deinitializer || (decl.parent === nominal && nominal.kind != .protocol) else {
            report(decl.kind == .deinitializer ? "deinitializers may only be declared within a class or noncopyable type"
                    : "'\(types.text(decl.name))' may only be declared within a type", decl, id: "place")
            return
        }
        if decl.kind == .deinitializer, nominal.kind == .enum, let copyable = known(names.Copyable), conformance(of: selfType(of: nominal), to: copyable) == nil {
            report("deinitializers are not supported on noncopyable enums", decl, id: "place")
        }
        if decl.kind == .deinitializer, nominal.kind != .class, let copyable = known(names.Copyable), conformance(of: selfType(of: nominal), to: copyable) != nil {
            report("deinitializer cannot be declared in \(nominalText(nominal)) '\(types.text(nominal.name))' that conforms to 'Copyable'", decl, id: "place")
        }
    }

    /// What isn't implemented yet for types that can't be copied, and what needs a lifetime
    /// that can't be said without a feature that only the stdlib is built with.
    private func checkSuppressed(_ decl: SwlDecl) {
        guard decl.module !== swift, !decl.modifiers.contains(.implicit) else { return }
        if decl.kind == .enum, let copyable = known(names.Copyable), decl.modifiers.contains(.indirect) || decl.members.contains(where: { $0.kind == .enumElement && $0.modifiers.contains(.indirect) }), conformance(of: selfType(of: decl), to: copyable) == nil {
            report("noncopyable enum '\(types.text(decl.name))' cannot be marked indirect or have indirect cases yet", decl, id: "suppressed")
        }
        guard let escapable = known(names.Escapable) else { return }
        let result: SwlType, what: String
        switch decl.kind {
        case .function: (result, what) = (resultType(of: decl), decl.isInTypeContext ? "a method" : "a function")
        case .initializer: (result, what) = (decl.parent.map { selfType(of: $0) } ?? .error, "an initializer")
        case .subscript: (result, what) = (resultType(of: decl), "the 'get' accessor")
        case .variable:
            if decl.accessors.isEmpty { return }
            (result, what) = (variableType(of: decl), "the 'get' accessor")
        case .struct:
            guard decl.members.contains(where: { $0.kind == .initializer && $0.modifiers.contains(.implicit) }) || !decl.members.contains(where: { $0.kind == .initializer }) else { return }
            (result, what) = (selfType(of: decl), "an implicit initializer")
        default: return
        }
        if result.isError || result.isNone || !(types.kind(result) == .nominal || types.isTypeParameter(result)) || satisfies(result, escapable, signature(of: decl)) { return }
        report("\(what) cannot return a nonescapable result", decl, id: "suppressed")
    }

    /// Whether C has a type for it. After getForeignRepresentableIn (lib/AST/Type.cpp),
    /// without Objective-C's.
    func isForeign(_ type: SwlType, in user: SwlDecl) -> Bool {
        switch types.kind(type) {
        case .function:
            if functionFlagsOf(type).contains(.throwing) || functionFlagsOf(type).contains(.async) { return false }
            let result = types.typeOperand(type, 0)
            return types.functionParams(type).allSatisfy { $0.flags.isDisjoint(with: [.inout, .variadic]) && isForeign($0.type, in: user) } && (result == .void || isForeign(result, in: user))
        case .nominal:
            let decl = decls[Int(types.payload(type))], name = types.text(decl.name)
            if decl.kind == .enum, has(decl, types.name("c")) || has(decl, types.name("objc")) { return true }
            // What a C header has.
            if decl.module !== swift { return decl.kind != .class && decl.module !== user.module }
            let argument = types.operandCount(type) == 1 ? types.typeOperand(type, 0) : SwlType.none
            switch name {
            case "Int", "Int8", "Int16", "Int32", "Int64", "Int128", "UInt", "UInt8", "UInt16", "UInt32", "UInt64", "UInt128", "Bool", "Float", "Double", "Float16", "Float80",
                 "Scalar", "OpaquePointer", "UnsafeRawPointer", "UnsafeMutableRawPointer", "CVaListPointer": return true
            case "UnsafePointer", "UnsafeMutablePointer": return argument == .void || isForeign(argument, in: user)
            case "Optional":
                if types.kind(argument) == .function { return isForeign(argument, in: user) }
                guard types.kind(argument) == .nominal else { return types.kind(argument) == .existential && isForeign(argument, in: user) }
                return ["OpaquePointer", "UnsafeRawPointer", "UnsafeMutableRawPointer", "UnsafePointer", "UnsafeMutablePointer"].contains(types.text(decls[Int(types.payload(argument))].name)) && isForeign(argument, in: user)
            default: return false
            }
        // Nothing but `Any` and `AnyObject`: that is upstream's rule, whatever it is good for.
        case .existential: return type == types.existential([], []) || type == types.existential([], .anyObject)
        default: return false
        }
    }
    private func functionFlagsOf(_ type: SwlType) -> SwlFunctionFlags { SwlFunctionFlags(rawValue: types.payload(type)) }
    /// `@_cdecl("f")` and `@c`
    private func checkForeign(_ decl: SwlDecl) {
        guard decl.kind == .function, decl.module !== swift, let name = ["_cdecl", "c"].first(where: { has(decl, types.name($0)) }) else { return }
        if decl.isInTypeContext { return report("'@\(name)' can only be applied to global functions", decl, id: "foreign") }
        func say(_ why: String) { report("global function cannot be marked '@\(name)' because \(why)", decl, id: "foreign") }
        if !genericParams(of: decl).isEmpty { return say("it has generic parameters") }
        if decl.modifiers.contains(.throwing) { return say("it throws") }
        for p in params(of: decl) {
            if p.flags.contains(.variadic) { say("it has a variadic parameter") }
            else if p.flags.contains(.inout) { say("inout parameters cannot be represented in C") }
            else if !p.type.isError, !isForeign(p.type, in: decl) { say("the type of the parameter '\(types.text(p.name))' cannot be represented in C") }
        }
        let result = resultType(of: decl)
        if !result.isError, result != .void, result != types.never, !isForeign(result, in: decl) { say("its result type cannot be represented in C") }
    }

    /// The types in a `where` clause, once it is known what they are; and `T == [U]` with
    /// `U == T`, which has no end.
    private func checkClause(_ decl: SwlDecl) {
        var scope = SwlTypeScope(decl: decl)
        scope.place = .argument
        for p in genericParams(of: decl) {
            if let written = p.syntax?.as(GenericParameterSyntax.self)?.inheritedType, written.is(CompositionTypeSyntax.self) { _ = resolve(written, scope) }
        }
        guard let clause = decl.whereClause else { return }
        for entry in clause.requirements {
            switch entry.requirement {
            case .sameTypeRequirement(let r):
                if case .type(let t) = r.leftType { _ = resolve(t, scope) }
                if case .type(let t) = r.rightType { _ = resolve(t, scope) }
            case .conformanceRequirement(let r):
                _ = resolve(r.leftType, scope)
                if !r.rightType.is(SuppressedTypeSyntax.self) { _ = resolve(r.rightType, scope) }
            case .layoutRequirement: continue
            }
        }
        guard let list = signature(of: decl)?.requirements.filter({ $0.kind == .sameType }) else { return }
        // Which one each stands for, then what is in what that is known to be.
        var stand: [SwlType: SwlType] = [:], inside: [SwlType: [SwlType]] = [:]
        func root(_ t: SwlType) -> SwlType { var t = t, n = 0; while let next = stand[t], n < 1000 { t = next; n += 1 }; return t }
        for r in list where types.isTypeParameter(r.type) { let a = root(r.subject), b = root(r.type); if a != b { stand[a] = b } }
        for r in list where !types.isTypeParameter(r.type) {
            _ = types.contains(r.type) { t in
                if self.types.isTypeParameter(t) { inside[root(r.subject), default: []].append(root(t)) }
                return false
            }
        }
        for start in inside.keys {
            var stack = inside[start]!, seen: Set<SwlType> = []
            while let next = stack.popLast() {
                if next == start { return report("self-referential generic requirement", clause, in: decl, id: "circular") }
                if seen.insert(next).inserted { stack += inside[next] ?? [] }
            }
        }
    }

    private func checkParams(_ decl: SwlDecl) {
        guard decl.kind == .function || decl.kind == .initializer || decl.kind == .subscript, !decl.modifiers.contains(.implicit), let copyable = known(names.Copyable) else { return }
        for p in params(of: decl) where !saysOwner(p.flags) && !types.flags(p.type).contains(.hasError) && !satisfies(p.type, copyable, signature(of: decl)) {
            report("parameter of noncopyable type '\(shown(p.type))' must specify ownership", decl, id: "ownership")
        }
    }

    /// `let a = f()` where `f` gives `some P`, outside a function; and `var n: N { get throws }`.
    private func checkInferredOpaque(_ decl: SwlDecl) {
        guard decl.kind == .variable || decl.kind == .subscript else { return }
        let type = valueType(of: decl)
        if decl.kind == .variable, !decl.isLocal, decl.typeSyntax == nil, types.contains(type, { self.types.kind($0) == .opaque && self.types.payload($0) != decl.id }) {
            report("property definition has inferred type '\(shown(type))', involving the 'some' return type of another declaration", decl, id: "opaque")
        }
        if decl.accessors.contains(where: { $0.accessorKind == .get && $0.modifiers.contains(.throwing) }), let copyable = known(names.Copyable), !satisfies(type, copyable, signature(of: decl)) {
            report("getter of noncopyable type cannot be 'throws'", decl, id: "ownership")
        }
        func has(_ kind: SwlAccessorKind) -> Bool { decl.accessors.contains { $0.accessorKind == kind && !$0.modifiers.contains(.implicit) } }
        if has(.read), has(.set), let copyable = known(names.Copyable), !satisfies(type, copyable, signature(of: decl)) {
            report("noncopyable \(decl.kind == .subscript ? "subscript" : "variable") cannot provide a read and set accessor", decl, id: "ownership")
        }
    }

    private func checkThrown(_ decl: SwlDecl) {
        let type = thrownType(of: decl)
        guard !type.isNone, type != types.anyError, let error = known(names.Error), !satisfies(type, error, signature(of: decl)) else { return }
        report("thrown type '\(shown(type))' does not conform to the 'Error' protocol", decl, id: "thrown")
    }

    /// Port of checkSingleOverride's errors (lib/Sema/TypeCheckDeclOverride.cpp) for what
    /// there is without Objective-C and concurrency.
    private func checkOverride(_ decl: SwlDecl) {
        guard decl.kind != .deinitializer, !decl.modifiers.contains(.implicit), let nominal = decl.nominalParent, nominal.kind == .class else { return }
        func say(_ message: String) { report(message, decl, id: "override") }
        let hasKeyword = decl.modifiers.contains(.override)
        if decl.kind == .initializer, decl.modifiers.contains(.required) {
            // Every subclass has to call it and write its own.
            let least: SwlAccess = access(of: nominal) == .open ? .public : access(of: nominal) >= .internal ? .internal : .fileprivate
            if access(of: decl) < least { say("'required' initializer must be accessible wherever class '\(types.text(nominal.name))' can be subclassed") }
        }
        if decl.parent?.kind != .class {
            if inheritedMatch(decl, anywhere: true) != nil { say("'\(fullName(decl))' declared in an extension cannot override a member of the superclass") }
            else if hasKeyword { say("'\(fullName(decl))' does not override any member of its superclass") }
            return
        }
        guard let base = hasKeyword || (decl.kind == .initializer && decl.modifiers.contains(.required)) ? overridden(by: decl) : inheritedMatch(decl) else {
            // One of an extension isn't in the vtable.
            if let other = inheritedMatch(decl, anywhere: true), isVisible(other, from: decl) { say("'\(fullName(decl))' cannot override a declaration from an extension") }
            return
        }
        if decl.kind == .initializer {
            if base.modifiers.contains(.required), !decl.modifiers.contains(.required) {
                return say(hasKeyword ? "use the 'required' modifier to override a required initializer" : "'required' modifier must be present on all overrides of a required initializer")
            }
            if base.modifiers.contains(.convenience) {
                if hasKeyword { say("initializer does not override a designated initializer from its superclass") }
            } else if !hasKeyword, !base.modifiers.contains(.required) { say("overriding declaration requires an 'override' keyword") }
            if decl.modifiers.contains(.failable), !base.modifiers.contains(.failable) { say("failable initializer '\(fullName(decl))' cannot override a non-failable initializer") }
            return checkOverriddenEffects(decl, base)
        }
        guard isVisible(base, from: decl) else {
            if hasKeyword { say("'\(fullName(decl))' does not override any member of its superclass") }
            return
        }
        if base.modifiers.contains(.final) || (base.isStatic && !base.modifiers.contains(.class)) || base.parent?.modifiers.contains(.final) == true {
            return say("'\(fullName(decl))' overrides a \(base.modifiers.contains(.final) ? "'final'" : "'static'") declaration")
        }
        if isUnavailable(base) {
            guard hasKeyword else { return }
            if !isUnavailable(decl) { return say("cannot override '\(fullName(base))' which has been marked unavailable") }
        }
        if !hasKeyword { say("overriding declaration requires an 'override' keyword") }
        func isDynamic(_ d: SwlDecl) -> Bool { types.contains(d.kind == .function ? resultType(of: d) : valueType(of: d)) { self.types.kind($0) == .dynamicSelf } }
        if !nominal.modifiers.contains(.final), isDynamic(base), !isDynamic(decl) { say("cannot override a Self return type with a non-Self return type") }
        if decl.kind == .function, !genericParams(of: decl).isEmpty { say("generic '\(fullName(decl))' in a class cannot override another method in Embedded Swift") }
        if base.module !== decl.module, access(of: base) < .open { say("overriding non-open \(decl.kind.isStorage ? "property" : "method") outside of its defining module") }
        if access(of: decl) < min(access(of: base), access(of: nominal), .public) { say("overriding '\(fullName(decl))' must be as accessible as the declaration it overrides") }
        if decl.kind.isStorage { checkOverride(storage: decl, base) } else { checkOverriddenEffects(decl, base) }
    }

    private func checkOverride(storage decl: SwlDecl, _ base: SwlDecl) {
        func say(_ message: String) { report(message, decl, id: "override") }
        let name = types.text(decl.name), mine = storage(of: decl), theirs = storage(of: base)
        let isObserved = decl.accessors.contains { $0.accessorKind == .willSet || $0.accessorKind == .didSet }
        if decl.modifiers.contains(.lazy) || isStored(decl), !isObserved { return say("cannot override with a stored property '\(name)'") }
        // `private(set)` of another file, as if there were no setter.
        let isSettable = theirs.write != .immutable && !base.modifiers.contains(.let) && (base.writtenSetterAccess.map { $0 > .fileprivate || base.file == decl.file && isInScope(base, $0, from: decl) } ?? true)
        if mine.write == .inheritedWithObservers, !isSettable { return say("cannot observe read-only property '\(name)'; it can't change") }
        if isSettable, mine.write == .immutable { return say("cannot override mutable property with read-only property '\(name)'") }
        if base.modifiers.contains(.let) { return say("cannot override immutable 'let' property '\(name)' with the getter of a 'var'") }
        func getter(_ d: SwlDecl) -> SwlDecl? { d.accessors.first { $0.accessorKind == .get } }
        if getter(decl)?.modifiers.contains(.throwing) == true, getter(base)?.modifiers.contains(.throwing) != true { return say("cannot override non-throwing property '\(name)' with a throwing one") }
        guard let nominal = decl.nominalParent, let parent = base.nominalParent else { return }
        var up = superclass(of: nominal)
        while !up.isNone, types.payload(up) != parent.id { up = superclassType(of: up) }
        if up.isNone { return }
        let (params, args) = contextSubstitution(of: parent, for: up)
        let type = valueType(of: decl), wanted = substitute(valueType(of: base), params, args)
        if type.isError || wanted.isError { return }
        if decl.kind == .variable, !isSubtype(type, wanted) { return say("property '\(name)' with type '\(shown(type))' cannot override a property with type '\(shown(wanted))'") }
        let owned: SwlModifiers = [.weak, .unowned, .unmanaged]
        if !decl.modifiers.isDisjoint(with: owned), decl.modifiers.intersection(owned) != base.modifiers.intersection(owned) { return say("cannot override '\(name)' with a property that holds its value in another way ('weak', 'unowned')") }
        // Whoever may set it.
        let takesOther = decl.kind == .subscript && zip(self.params(of: decl), self.params(of: base)).contains { mine, theirs in
            let theirs = substitute(theirs.type, params, args)
            return !mine.type.isError && !theirs.isError && mine.type != theirs
        }
        if theirs.write != .immutable, !base.modifiers.contains(.let), type != wanted || takesOther, genericParams(of: decl).isEmpty, types.kind(wanted) != .dynamicSelf { say("cannot override mutable \(decl.kind == .subscript ? "subscript" : "property") '\(name)' of type '\(shown(wanted))' with covariant type '\(shown(type))'") }
    }

    private func checkOverriddenEffects(_ decl: SwlDecl, _ base: SwlDecl) {
        let mine = thrownType(of: decl)
        if mine.isNone || mine.isError { return }
        if thrownType(of: base).isNone { return report("cannot override non-throwing '\(fullName(base))' with a throwing one", decl, id: "override") }
        let theirs = thrownType(of: base)
        if base.modifiers.contains(.rethrows), !decl.modifiers.contains(.rethrows) { return report("override of 'rethrows' \(decl.kind == .initializer ? "initializer" : "method") should also be 'rethrows'", decl, id: "override") }
        if theirs != types.anyError, mine == types.anyError || !types.contains(theirs, { self.types.isTypeParameter($0) }) && !isSubtype(mine, theirs) {
            report("'\(fullName(decl))' throws '\(shown(mine))', which the overridden declaration's '\(shown(theirs))' doesn't allow", decl, id: "override")
        }
    }
}
