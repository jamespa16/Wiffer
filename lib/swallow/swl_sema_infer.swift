// Associated type inference: what `Element` is for a type that only has a `next()`.
//
// It follows swiftc's lib/Sema/AssociatedTypeInference.cpp, because where a program
// is ambiguous the answer is whatever that finds. For one conformance: types that
// are written win. Then every requirement that mentions an unknown associated type
// is matched against each declaration that could witness it, which gives bindings; a
// search picks one witness per requirement so that the bindings agree; what is left
// comes from same-type requirements, generic parameters and defaults. Of several
// solutions the one with the more specialised witnesses is taken.
//
// During the search an associated type that isn't known is written as a member of
// variable 0, which stands for the conforming type.

extension SwlSema {
    /// The type for a conformance's associated type, in the parameters of its type.
    func typeWitness(_ name: SwlName, _ c: SwlConformance) -> SwlType {
        if let known = c.typeWitnesses[name] { return known }
        if let tentative = c.nominal.tentativeWitnesses[name] { return types.flags(tentative).contains(.hasVariable) ? .error : tentative }
        if c.isSolving { return .error }
        return enter(c.context, .error) {
            if let found = self.writtenWitness(name, c) { self.record(name, found, c); return found }
            self.ask(name, c)
            return c.typeWitnesses[name] ?? .error
        }
    }

    /// An associated type of what is in an existential or of `some P<X>`, or of an associated
    /// type of these: as the protocols' own requirements shorten it, and as `<X>` says.
    func memberOfOpaque(_ base: SwlType, _ assoc: SwlDecl) -> SwlType {
        var root = base
        while types.kind(root) == .member { root = types.typeOperand(root, 0) }
        var out = member(base, assoc)
        if let o = opaqueSignature(out) {
            let me = types.param(0, 0), short = o.signature.reduce(o.type)
            if short.isError { return out }
            out = types.transform(short) { $0 == me ? root : nil }
        }
        guard types.kind(out) == .member, types.typeOperand(out, 0) == root else { return out }
        let name = decls[Int(types.payload(out))].name
        if types.kind(root) == .opened {
            for m in types.existentialMembers(types.typeOperand(root, 0)) where decls[Int(types.payload(m.member))].name == name { return m.type }
        } else if types.kind(root) == .opaque {
            let owner = decls[Int(types.payload(root))], index = Int(types.operand(root, 0))
            guard index < owner.opaqueConstraints.count, types.kind(owner.opaqueConstraints[index]) == .existential else { return out }
            for m in types.existentialMembers(owner.opaqueConstraints[index]) where decls[Int(types.payload(m.member))].name == name {
                // In terms of the declaration's own parameters, which the type has arguments for.
                let args = (1..<types.operandCount(root)).map { types.typeOperand(root, $0) }
                return args.isEmpty ? m.type : substitute(m.type, contextParams(of: owner), args)
            }
        }
        return out
    }

    /// `makeIterator() -> some IteratorProtocol<Int>` says what a sequence's Element is.
    private func memberOfOpaque(_ base: SwlType, named name: SwlName) -> SwlType? {
        guard let known = opaqueSignature(base) else { return nil }
        for proto in known.signature.protocols(of: known.type) {
            if let found = proto.memberTable[name]?.first(where: { $0.kind == .associatedType }) { return memberOfOpaque(base, found) }
        }
        return nil
    }

    func typeWitness(_ assoc: SwlDecl, in ref: SwlConformanceRef) -> SwlType {
        guard let proto = assoc.parent else { return .error }
        guard let normal = ref.normal else {
            if types.kind(ref.type) == .existential {
                for m in types.existentialMembers(ref.type) where decls[Int(types.payload(m.member))].name == assoc.name { return m.type }
                return .error
            }
            return [.opened, .opaque, .member].contains(types.kind(ref.type)) ? memberOfOpaque(ref.type, assoc) : .error
        }
        if normal.proto !== proto {
            guard let other = conformance(of: ref.type, to: proto), other.normal !== normal else { return .error }
            return typeWitness(assoc, in: other)
        }
        let type = typeWitness(assoc.name, normal)
        if type.isError { return type }
        let (params, args) = contextSubstitution(of: normal.nominal, for: ref.type)
        return substitute(type, params, args)
    }

    /// Also for the protocols that the conformance's one inherits, if they are
    /// stated in the same place and have an associated type of that name.
    private func record(_ name: SwlName, _ type: SwlType, _ c: SwlConformance) {
        c.typeWitnesses[name] = type
        for other in conformances(of: c.nominal).list where other !== c && other.typeWitnesses[name] == nil && inherits(c.proto, from: other.proto) {
            guard other.proto.memberTable[name]?.contains(where: { $0.kind == .associatedType }) ?? false else { continue }
            guard other.context === c.context || signature(of: other.context) === signature(of: c.context) else { continue }
            other.typeWitnesses[name] = type
        }
    }

    // MARK: Written witnesses

    /// `typealias Element = Int`, a nested type or a generic parameter of that name, or
    /// an argument in `: Sequence<Int>`.
    private func writtenWitness(_ name: SwlName, _ c: SwlConformance) -> SwlType? {
        for entry in inherited(by: c.context) where types.kind(entry.type) == .existential {
            for m in types.existentialMembers(entry.type) where decls[Int(types.payload(m.member))].name == name { return m.type }
        }
        let me = selfType(of: c.nominal)
        let context = signature(of: c.context)
        func use(_ decl: SwlDecl, _ base: SwlType) -> SwlType? {
            guard decl.kind.isType, decl.kind != .associatedType, genericParams(of: decl).isEmpty || decl.kind == .protocol else { return nil }
            if let parent = decl.parent, parent.kind == .extension, parent.whereClause != nil || parent.extended !== c.nominal || parent !== c.context, let conditions = signature(of: parent) {
                let (params, args) = contextSubstitution(of: parent, for: base)
                for r in conditions.requirements where !isSatisfied(r.with(substitute(r.subject, params, args), r.type.isNone ? r.type : substitute(r.type, params, args)), context) { return nil }
            }
            if decl.kind == .typealias, decl.typeState == .running { return nil }
            guard let type = memberType(decl, through: base) else { return nil }
            return type.isError ? nil : context?.reduce(type) ?? type
        }
        func implemented(_ decl: SwlDecl) -> Bool {
            guard let attribute = decl.attributes.first(where: { $0.name == names.implements }),
                  case .implementsArguments(let args)? = attribute.syntax.arguments else { return false }
            return args.declName.baseName.text == types.text(name) && nominal(namedBy: args.type, from: decl) === c.proto
        }
        for decl in implementers[c.proto.id] ?? [] where decl.nominalParent === c.nominal && decl.kind.isType && implemented(decl) {
            if let type = use(decl, me) { return type }
        }
        var base = me
        while !base.isNone {
            let nominal = decls[Int(types.payload(base))]
            var found: [SwlType] = []
            for decl in nominal.memberTable[name] ?? [] { if let type = use(decl, base), !found.contains(type) { found.append(type) } }
            if found.count > 1 {
                // Extensions can each have their own: the one that fits is meant.
                let fitting = found.filter { fits(Binding(name: name, type: $0), c) }
                if fitting.count > 1 {
                    report("type '\(shown(me))' does not conform to protocol '\(types.text(c.proto.name))': '\(types.text(name))' could be more than one type", c.context, id: "associatedType")
                    return .error
                }
                return fitting.first ?? found[0]
            }
            if let type = found.first { return type }
            base = superclassType(of: base)
        }
        // A typealias in a protocol or its extension, unless it depends on Self.
        for entry in conformances(of: c.nominal).list {
            for decl in entry.proto.memberTable[name] ?? [] where decl.kind == .typealias && decl.genericClause == nil && decl.typeState != .running {
                let type = underlyingType(of: decl)
                if type.isError || types.flags(type).contains(.hasParam) { continue }
                if let type = use(decl, me), fits(Binding(name: name, type: type), c) { return type }
            }
        }
        // `RawValue` and `AllCases` of an enum.
        if c.proto.module === swift, c.nominal.kind == .enum {
            if name == names.RawValue, types.text(c.proto.name) == "RawRepresentable" { let raw = rawType(of: c.nominal); return raw.isNone ? nil : raw }
            if name == names.AllCases, types.text(c.proto.name) == "CaseIterable", !members(named: names.allCases, of: c.nominal).contains(where: { !$0.modifiers.contains(.implicit) }),
               let array = known("Array") { return types.nominal(array, [me]) }
        }
        return nil
    }

    private func associatedType(_ name: SwlName, _ proto: SwlDecl) -> SwlDecl? { proto.memberTable[name]?.first { $0.kind == .associatedType } }

    /// What was inferred for an associated type of the same name of another protocol, if it
    /// holds where `c` does. If it doesn't fit, the conformance is wrong.
    private func inferredWitness(_ assoc: SwlDecl, _ c: SwlConformance) -> SwlType? {
        for other in conformances(of: c.nominal).order where other !== c && other.source != .inherited && other.context.module === c.context.module {
            guard let type = other.typeWitnesses[assoc.name], !type.isError, associatedType(assoc.name, other.proto) != nil else { continue }
            let context = signature(of: c.context)
            if other.context !== c.context, let conditions = signature(of: other.context), conditions !== context, !conditions.requirements.allSatisfy({ isSatisfied($0, context) }) { continue }
            let type_ = context?.reduce(type) ?? type
            let mine = types.member(types.param(0, 0), assoc)
            for r in c.proto.requirementSignature where r.subject == mine && r.kind != .sameType {
                if r.kind == .conformance ? roughlyConforms(type_, r.proto!, context) : isSatisfied(r.with(type_, r.type), context) { continue }
                report("type '\(shown(selfType(of: c.nominal)))' does not conform to protocol '\(types.text(c.proto.name))': its '\(types.text(assoc.name))' is '\(shown(type_))' for '\(types.text(other.proto.name))', which doesn't fit", c.context, id: "associatedType")
                return .error
            }
            return type_
        }
        return nil
    }

    /// `struct S<Element>: P`: where nothing else says what `Element` is.
    private func genericWitness(_ name: SwlName, _ c: SwlConformance) -> SwlType? {
        let params = contextParams(of: c.nominal)
        guard let last = params.last else { return nil }
        let depth = types.payload(type(of: last)) >> 16
        for param in params where param.name == name && !param.modifiers.contains(.pack) && types.payload(type(of: param)) >> 16 == depth { return type(of: param) }
        return nil
    }

    // MARK: The search

    private struct Binding { var name: SwlName; var type: SwlType }
    /// One way to witness a requirement. `decl` is nil for "some witness that says
    /// nothing new".
    private struct Choice { var decl: SwlDecl?; var bindings: [Binding] = []; var isViable = true }
    private struct Solution { var types: [SwlName: SwlType]; var witnesses: [SwlDecl?]; var fromExtensions: Int }

    private struct Search {
        var c: SwlConformance
        var unknown: [SwlName]
        var choices: [[Choice]] = []
        var solutions: [Solution] = []
        /// For each requirement whether it is an associated type.
        var areTypes: [Bool] = []
        /// Those that a default was taken for.
        var defaults: Set<SwlName> = []
        var steps = 0
    }

    private var selfVariable: SwlType { types.make(.variable, 0) }

    // What is inferred is a member of the type from then on, as if it were written, so the
    // order matters where protocols have associated types of the same name. It is upstream's:
    // a type's conformances one after the other, as they are stated, then what those imply;
    // for each what its own protocol has (ResolveTypeWitnessesRequest, `solve`), then what
    // the protocol's requirements and members name (TypeWitnessRequest, `askOne`).

    /// Goes through the conformances up to this one, unless that is being done.
    private func ask(_ name: SwlName, _ c: SwlConformance) {
        if c.nominal.isAskingWitnesses { return askOne(name, c) }
        c.nominal.isAskingWitnesses = true
        defer { c.nominal.isAskingWitnesses = false }
        let asked = conformances(of: c.nominal).order.prefix { $0 !== c }.filter { $0.source != .inherited && $0.context.module === c.context.module }
        // Only those that can make a difference: they share a name with this one, or with
        // one between them that does.
        func own(_ p: SwlDecl) -> [SwlName] { p.members.filter { $0.kind == .associatedType }.map(\.name) }
        var names = Set(own(c.proto).filter { c.typeWitnesses[$0] == nil })
        var used: [SwlConformance] = [c]
        for other in asked.reversed() {
            let named = namedTypes(of: other.proto)
            guard names.contains(where: { associatedType($0, other.proto) != nil }) || named.contains(where: { d in names.contains { associatedType($0, d.parent!) != nil } }) else { continue }
            used.append(other)
            names.formUnion(own(other.proto))
            for d in named { names.formUnion(own(d.parent!)) }
        }
        for other in used.reversed() {
            enter(other.context, ()) {
                self.solve(other)
                if c.typeWitnesses[name] == nil { self.askNamed(other) }
            }
            if c.typeWitnesses[name] != nil { break }
        }
        if c.typeWitnesses[name] == nil { solve(c) }
    }
    /// The first protocol that refines this one and repeats the associated type says more
    /// (getBetterConformanceForResolvingTypeWitnesses).
    private func askOne(_ name: SwlName, _ c: SwlConformance) {
        let better = conformances(of: c.nominal).order.first { other in
            other !== c && other.context === c.context && other.source != .inherited && inherits(other.proto, from: c.proto) && associatedType(name, other.proto) != nil
        }
        if let better, !better.isSolving {
            solve(better)
            if c.typeWitnesses[name] != nil { return }
        }
        solve(c)
    }
    /// Asks for what the protocol of a conformance names, but only inherits.
    func askNamed(_ c: SwlConformance) {
        if c.hasAskedNamed || c.source == .inherited || c.proto.protocolState != .done { return }
        c.hasAskedNamed = true
        let wasAsking = c.nominal.isAskingWitnesses
        c.nominal.isAskingWitnesses = true
        defer { c.nominal.isAskingWitnesses = wasAsking }
        for assoc in namedTypes(of: c.proto) {
            guard let other = conformances(of: c.nominal).entries[assoc.parent!.id], other !== c, other.source != .inherited, other.context.module === c.context.module, !other.isSolving else { continue }
            _ = typeWitness(assoc.name, other)
        }
    }
    /// The associated types that a protocol's requirements and members name and that it only
    /// inherits. `Self.A`, or `A` in `A.B`, is the one that stands for all; `A`
    /// alone the last listed protocol's, or what that one repeats.
    private func namedTypes(of proto: SwlDecl) -> [SwlDecl] {
        if let known = namedAssociatedTypes[proto.id] { return known }
        if proto.protocolState != .done { return [] }
        let all = allInheritedProtocols(of: proto).filter { $0 !== proto }
        var names: Set<SwlName> = []
        for p in all { for m in p.members where m.kind == .associatedType && associatedType(m.name, proto) == nil { names.insert(m.name) } }
        var out: [SwlDecl] = []
        defer { namedAssociatedTypes[proto.id] = out }
        guard !names.isEmpty else { return out }
        func add(_ d: SwlDecl?) { if let d, names.contains(d.name), !out.contains(where: { $0 === d }) { out.append(d) } }
        func isMember(_ t: SwlType) -> Bool { types.kind(t) == .member && types.typeOperand(t, 0) == types.param(0, 0) }
        func common(_ name: SwlName) -> SwlDecl? {
            var best: SwlDecl?
            for p in all {
                guard let assoc = associatedType(name, p).map({ anchor(of: $0) }) else { continue }
                if best == nil || best !== assoc && compareTypeDecls(assoc.parent!, best!.parent!) < 0 { best = assoc }
            }
            return best
        }
        func last(_ name: SwlName) -> SwlDecl? {
            // One that is listed itself has its place there, also if a later one inherits it.
            var open = inheritedProtocols(of: proto), seen = Set(open.map(\.id))
            while let p = open.popLast() {
                if let found = associatedType(name, p), !all.contains(where: { associatedType(name, $0) != nil && inherits($0, from: p) }) { return anchor(of: found) }
                open += inheritedProtocols(of: p).filter { seen.insert($0.id).inserted }
            }
            return nil
        }
        for r in proto.requirementSignature {
            for side in [r.subject, r.type] where !side.isNone { _ = types.contains(side) { t in if isMember(t) { add(self.decls[Int(self.types.payload(t))]) }; return false } }
        }
        var aliases: Set<SwlName> = []
        for member in requirements(of: proto) {
            guard var open = member.syntax.map({ [Syntax($0)] }) else { continue }
            while let node = open.popLast() {
                for token in node.tokens(viewMode: .sourceAccurate) {
                    guard case .identifier = token.tokenKind, let parent = token.parent else { continue }
                    let name = self.name(token)
                    if let type = parent.as(MemberTypeSyntax.self) {
                        if type.baseType.as(IdentifierTypeSyntax.self)?.name.text == "Self" { add(common(name)) }
                    } else if parent.is(IdentifierTypeSyntax.self), !genericParams(of: member).contains(where: { $0.name == name }) {
                        if names.contains(name) { add(parent.parent?.is(MemberTypeSyntax.self) ?? false ? common(name) : last(name)) }
                        else if let alias = proto.memberTable[name]?.first(where: { $0.kind == .typealias }), let type = alias.typeSyntax, aliases.insert(name).inserted { open.append(Syntax(type)) }
                    }
                }
            }
        }
        return out
    }

    /// Infers what a conformance's own protocol has.
    private func solve(_ c: SwlConformance) {
        if c.isSolving { return }
        c.isSolving = true
        defer { c.isSolving = false }
        var unknown: [SwlName] = []
        for assoc in c.proto.members where assoc.kind == .associatedType && c.typeWitnesses[assoc.name] == nil {
            if let found = writtenWitness(assoc.name, c) ?? inferredWitness(assoc, c) { record(assoc.name, found, c) } else { unknown.append(assoc.name) }
        }
        if unknown.isEmpty { return }
        var search = Search(c: c, unknown: unknown)
        // Where the protocol says `A == E` and E is asked for, its own rules call it A.
        var aliases: [SwlName: SwlName] = [:]
        if let theirs = signature(of: c.proto) {
            for name in unknown {
                guard let short = simpleMember(theirs.reduce(types.nameMember(types.param(0, 0), name))), !unknown.contains(short), aliases[short] == nil else { continue }
                aliases[short] = name
            }
        }
        c.aliases = aliases
        defer { c.aliases = [:] }
        for member in c.proto.members {
            let choices = member.kind == .associatedType ? choices(forType: member, c, unknown) : choices(forValue: member, c, unknown, aliases)
            if !choices.isEmpty { search.choices.append(choices); search.areTypes.append(member.kind == .associatedType) }
        }
        let saved = c.nominal.tentativeWitnesses
        find(&search, 0, [:], [], 0)
        c.nominal.tentativeWitnesses = saved
        // Another protocol's were inferred meanwhile.
        if unknown.contains(where: { name in self.associatedType(name, c.proto).map { self.inferredWitness($0, c) != nil } ?? false }) {
            c.isSolving = false
            return solve(c)
        }
        guard var best = search.solutions.first else {
            for name in unknown { record(name, .error, c) }
            report("type '\(shown(selfType(of: c.nominal)))' does not conform to protocol '\(types.text(c.proto.name))': can't infer '\(types.text(unknown[0]))'", c.context, id: "associatedType")
            return
        }
        var solutions = search.solutions
        while solutions.count > 1, unknown.allSatisfy({ solutions[0].types[$0] == solutions[solutions.count - 1].types[$0] }) { solutions.removeLast() }
        solutions.removeAll { $0.fromExtensions > best.fromExtensions }
        var at = 0
        for i in solutions.indices.dropFirst() where isBetter(solutions[i], solutions[at], c) { at = i }
        best = solutions[at]
        if solutions.indices.contains(where: { $0 != at && !isBetter(best, solutions[$0], c) }) {
            let name = unknown.first { name in solutions.contains { $0.types[name] != best.types[name] } } ?? unknown[0]
            report("type '\(shown(selfType(of: c.nominal)))' does not conform to protocol '\(types.text(c.proto.name))': '\(types.text(name))' could be more than one type", c.context, id: "associatedType")
        }
        for name in unknown { record(name, best.types[name] ?? .error, c) }
    }

    /// An associated type that a same-type requirement of a protocol fixes, or a
    /// `_Default_Name` typealias of a protocol extension.
    private func choices(forType assoc: SwlDecl, _ c: SwlConformance, _ unknown: [SwlName]) -> [Choice] {
        guard unknown.contains(assoc.name) else { return [] }
        for entry in conformances(of: c.nominal).list where entry.context === c.context {
            guard entry.proto.protocolState == .done else { continue }
            for r in entry.proto.requirementSignature where r.kind == .sameType && !types.isTypeParameter(r.type) {
                guard simpleMember(r.subject) == assoc.name, !types.flags(r.type).contains(.hasParam) else { continue }
                return [Choice(decl: assoc, bindings: [Binding(name: assoc.name, type: r.type)])]
            }
        }
        let name = types.name("_Default_" + types.text(assoc.name))
        var out: [Choice] = []
        for entry in conformances(of: c.nominal).list {
            for decl in entry.proto.memberTable[name] ?? [] where decl.kind == .typealias && decl.parent?.kind == .extension {
                if out.isEmpty { out.append(Choice()) }
                out.append(Choice(decl: decl, bindings: [Binding(name: assoc.name, type: abstract(underlyingType(of: decl), c))]))
            }
        }
        return out
    }

    /// `Self.Name` gives the name.
    private func simpleMember(_ type: SwlType) -> SwlName? {
        guard types.kind(type) == .member || types.kind(type) == .nameMember, types.typeOperand(type, 0) == types.param(0, 0) else { return nil }
        return types.kind(type) == .member ? decls[Int(types.payload(type))].name : SwlName(id: types.payload(type))
    }

    /// A type of a protocol or its extension, for the conforming type: known associated
    /// types are put in, unknown ones become members of variable 0.
    private func abstract(_ type: SwlType, _ c: SwlConformance, keeping: Bool = false) -> SwlType {
        let me = selfType(of: c.nominal), zero = types.param(0, 0)
        return types.transform(type, only: [.hasParam, .hasNameMember]) { t in
            guard self.types.isTypeParameter(t) else { return nil }
            guard self.types.rootParam(t) == zero else {
                // The declaration's own parameters.
                return self.types.kind(t) == .param ? self.ownVariable(Int(self.types.payload(t) & 0xffff) >> 2) : nil
            }
            if t == zero { return me }
            let name = self.types.kind(t) == .member ? self.decls[Int(self.types.payload(t))].name : SwlName(id: self.types.payload(t))
            let outer = self.types.typeOperand(t, 0)
            if outer == zero {
                if !keeping, let own = c.aliases[name] { return self.types.nameMember(self.selfVariable, own) }
                if !keeping, let known = self.knownWitness(name, c) { return known }
                return self.types.nameMember(self.selfVariable, name)
            }
            let base = self.abstract(outer, c, keeping: keeping)
            if base.isError { return .error }
            if self.types.flags(base).contains(.hasVariable) || self.types.isTypeParameter(base) { return self.types.nameMember(base, name) }
            return self.memberType(named: name, of: base, from: nil) ?? .error
        }
    }

    /// An associated type of the conforming type that is already settled, or can be
    /// without what is being solved.
    private func knownWitness(_ name: SwlName, _ c: SwlConformance) -> SwlType? {
        if let known = c.typeWitnesses[name] { return known.isError ? nil : known }
        if c.proto.memberTable[name]?.contains(where: { $0.kind == .associatedType }) ?? false { return nil }
        for entry in conformances(of: c.nominal).list where entry !== c && !entry.isSolving {
            guard entry.proto.memberTable[name]?.contains(where: { $0.kind == .associatedType }) ?? false else { continue }
            if let known = entry.typeWitnesses[name] { return known.isError ? nil : known }
            // Not one that a protocol being solved also has.
            if conformances(of: c.nominal).list.contains(where: { $0.isSolving && ($0.proto.memberTable[name]?.contains { $0.kind == .associatedType } ?? false) }) { return nil }
            let type = typeWitness(name, entry)
            return type.isError ? nil : type
        }
        return nil
    }

    private func mentions(_ shape: Shape, _ unknown: [SwlName]) -> Bool {
        func has(_ t: SwlType) -> Bool {
            types.contains(t) { m in
                guard self.types.kind(m) == .member || self.types.kind(m) == .nameMember else { return false }
                return self.simpleMember(m).map { unknown.contains($0) } ?? false
            }
        }
        return has(shape.result) || shape.params.contains { has($0.type) } || (!shape.thrown.isNone && has(shape.thrown))
    }

    private func choices(forValue requirement: SwlDecl, _ c: SwlConformance, _ unknown: [SwlName], _ aliases: [SwlName: SwlName]) -> [Choice] {
        guard requirement.kind == .function || requirement.kind == .initializer || requirement.kind.isStorage, !isOperatorName(requirement.name) else { return [] }
        // As it is written, also `A` where the protocol says what that is. (A variable's type
        // goes through the protocol's context, like a witness's below.)
        let asked = writtenShape(requirement, c.proto)
        let aliases = requirement.kind == .variable ? aliases : [:]
        guard mentions(asked, unknown + aliases.keys) else { return [] }
        var out: [Choice] = []
        var hadSilent = false, hadUnfit = false
        let wanted = asked.mapped { self.abstract($0, c, keeping: true) }
        let context = signature(of: c.context)
        for decl in witnessCandidates(requirement, c) {
            guard decl.isInTypeContext, decl.typeState != .running else { continue }
            if !structureMatches(decl, requirement) { hadSilent = true; continue }
            let ext = decl.parent!.kind == .extension ? decl.parent! : nil
            let isProtocol = decl.nominalParent?.kind == .protocol
            if let ext, ext !== c.context {
                if isProtocol {
                    if !selfBounds(of: ext).allSatisfy({ conformance(of: selfType(of: c.nominal), to: $0) != nil }) { continue }
                } else if let theirs = signature(of: ext), !theirs.requirements.allSatisfy({ isSatisfied($0, context) }) { continue }
            }
            if !isProtocol, decl.typeState == .none, wouldCycle(decl, unknown, c) { hadSilent = true; continue }
            var bindings: [Binding] = []
            var have = isProtocol && ext != nil ? writtenShape(decl, ext!) : shape(decl)
            if isProtocol { have = have.mapped { self.abstract($0, c) } }
            else {
                let (params, args) = contextSubstitution(of: decl.parent!, for: selfType(of: c.nominal))
                let own = genericParams(of: decl)
                have = have.mapped { t in
                    self.substitute(t) { p in
                        for (i, param) in own.enumerated() where self.type(of: param) == p { return self.ownVariable(i) }
                        for (i, param) in params.enumerated() where i < args.count && self.type(of: param) == p { return args[i] }
                        return nil
                    }
                }
            }
            guard match(wanted, have, requirement, c, &bindings) else { hadSilent = true; continue }
            var kept: [Binding] = []
            var isUsable = true, isFit = true
            for var binding in bindings {
                if binding.type.isError || kept.contains(where: { $0.name == binding.name && $0.type == binding.type }) { continue }
                if isProtocol, let ext {
                    switch classify(&binding, ext, c) {
                    case .silent: continue
                    case .infinite: isUsable = false
                    case .good: break
                    }
                    if !isUsable { break }
                }
                if let name = aliases[binding.name] { binding.name = name }
                if !unknown.contains(binding.name) {
                    // Against one that is written: only a match is of use.
                    guard let known = c.typeWitnesses[binding.name] else { continue }
                    if !types.flags(binding.type).contains(.hasVariable), known != (context?.reduce(binding.type) ?? binding.type) { isUsable = false; break }
                }
                if !fits(binding, c) { isFit = false; continue }
                kept.append(binding)
            }
            if !isUsable { continue }
            if !isFit { hadUnfit = true } else if kept.isEmpty { hadSilent = true } else { out.append(Choice(decl: decl, bindings: kept)) }
        }
        // None of them can be: then nothing can, unless one that says nothing is taken.
        if hadUnfit, out.isEmpty { return hadSilent ? [Choice()] : [Choice(isViable: false)] }
        // Where every choice binds the same, there is nothing to choose.
        if !hadUnfit, let first = out.first, out.allSatisfy({ o in
            o.decl?.nominalParent?.kind != .protocol && o.bindings.count == first.bindings.count && zip(o.bindings, first.bindings).allSatisfy { $0.name == $1.name && $0.type == $1.type }
        }) { out = [first] }
        if hadSilent, !out.isEmpty { out.append(Choice()) }
        return out
    }

    /// With the types as they are written: in `extension P where B == Int`, B is Int to all
    /// but the inference, which learns nothing from a function there that names B. (A
    /// variable's type goes through the extension's context, where it becomes Int.)
    private func writtenShape(_ decl: SwlDecl, _ ext: SwlDecl) -> Shape {
        var out = shape(decl)
        guard let signature = signature(of: ext) else { return out }
        if ext.kind == .protocol {
            guard ([ext] + allInheritedProtocols(of: ext)).contains(where: { p in p.requirementSignature.contains { $0.kind == .sameType } }) else { return out }
        } else if !signature.requirements.contains(where: { $0.kind == .sameType && !types.isTypeParameter($0.type) }) { return out }
        let scope = SwlTypeScope(decl: decl, stage: .structural, isSilent: true)
        func written(_ syntax: TypeSyntax?, _ type: SwlType) -> SwlType {
            guard let syntax else { return type }
            let raw = settingEscaping(resolve(syntax, scope), true)
            return !raw.isError && signature.reduce(raw) == signature.reduce(settingEscaping(type, true)) ? raw : type
        }
        for i in out.params.indices { out.params[i].type = written(out.params[i].syntax?.as(FunctionParameterSyntax.self)?.type, out.params[i].type) }
        switch decl.kind {
        case .function: out.result = written(decl.syntax?.as(FunctionDeclSyntax.self)?.signature.returnClause?.type, out.result)
        case .subscript: out.result = written(decl.syntax?.as(SubscriptDeclSyntax.self)?.returnClause.type, out.result)
        default: break
        }
        return out
    }

    /// Whether resolving a declaration's types asks for one of the associated types
    /// being solved: they are named and only a protocol has them.
    private func wouldCycle(_ decl: SwlDecl, _ unknown: [SwlName], _ c: SwlConformance) -> Bool {
        let syntax: [Syntax]
        if let f = decl.syntax?.as(FunctionDeclSyntax.self) { syntax = [Syntax(f.signature)] }
        else if let f = decl.syntax?.as(InitializerDeclSyntax.self) { syntax = [Syntax(f.signature)] }
        else if let f = decl.syntax?.as(SubscriptDeclSyntax.self) { syntax = [Syntax(f.parameterClause), Syntax(f.returnClause)] }
        else if let t = decl.typeSyntax { syntax = [Syntax(t)] }
        else { return false }
        for node in syntax {
            for token in node.tokens(viewMode: .sourceAccurate) {
                guard case .identifier = token.tokenKind, let parent = token.parent, parent.is(IdentifierTypeSyntax.self) || parent.is(MemberTypeSyntax.self) else { continue }
                let name = self.name(token)
                guard unknown.contains(name) else { continue }
                if let member = parent.as(MemberTypeSyntax.self), member.baseType.as(IdentifierTypeSyntax.self)?.name.text != "Self" { continue }
                var at: SwlDecl? = decl
                var isFound = false
                while let scope = at, !isFound {
                    isFound = genericParams(of: scope).contains { $0.name == name } || (scope.selfNominal?.memberTable[name] ?? []).contains { $0.kind.isType }
                    at = scope.parent
                }
                if !isFound, lookupInModules(name, from: decl).allSatisfy({ !$0.kind.isType }) { return true }
                if !isFound { return true }
            }
        }
        return false
    }

    private enum Class { case good, silent, infinite }
    /// `Self.A := Self.A` says nothing, unless the extension requires `Self.A == Self.B`;
    /// `Self.A := G<Self.A>` can't be.
    private func classify(_ binding: inout Binding, _ ext: SwlDecl, _ c: SwlConformance) -> Class {
        guard let signature = signature(of: ext) else { return .good }
        let zero = types.param(0, 0)
        guard signature.protocols(of: zero).contains(where: { p in p.memberTable[binding.name]?.contains { $0.kind == .associatedType } ?? false }) else { return .good }
        let mine = signature.reduce(types.nameMember(zero, binding.name))
        func isSame(_ t: SwlType) -> Bool {
            guard types.kind(t) == .nameMember, types.typeOperand(t, 0) == selfVariable else { return false }
            return signature.reduce(types.nameMember(zero, SwlName(id: types.payload(t)))) == mine
        }
        if isSame(binding.type) {
            for r in signature.requirements where r.kind == .sameType {
                let other = simpleMember(r.subject) == binding.name ? r.type : simpleMember(r.type) == binding.name ? r.subject : .none
                if other.isNone || !types.isTypeParameter(other) || types.rootParam(other) != zero { continue }
                binding.type = abstract(other, c)
                return .good
            }
            return .silent
        }
        return types.contains(binding.type, isSame) ? .infinite : .good
    }

    /// Whether a type meets what the protocol asks of the associated type itself.
    private func fits(_ binding: Binding, _ c: SwlConformance) -> Bool {
        // `Self` of a class is no type that a witness can be.
        if types.flags(binding.type).contains(.hasDynamicSelf) { return false }
        let signature = signature(of: c.context)
        if types.flags(binding.type).contains(.hasVariable) {
            guard [.nominal, .tuple, .function].contains(types.kind(binding.type)) else { return true }
        }
        // Also what the protocols it inherits ask.
        if let theirs = self.signature(of: c.proto) {
            let member = theirs.reduce(types.nameMember(types.param(0, 0), binding.name))
            if types.isTypeParameter(member) {
                for p in theirs.protocols(of: member) where !roughlyConforms(binding.type, p, signature) { return false }
            }
        }
        for r in c.proto.requirementSignature where simpleMember(r.subject) == binding.name {
            switch r.kind {
            case .conformance: if !roughlyConforms(binding.type, r.proto!, signature) { return false }
            case .superclass:
                if types.flags(r.type).contains(.hasParam) { continue }
                if !isSatisfied(.superclass(binding.type, r.type), signature) { return false }
            case .layout: if !isSatisfied(.anyObject(binding.type), signature) { return false }
            case .sameType: continue
            }
        }
        return true
    }
    private func roughlyConforms(_ type: SwlType, _ proto: SwlDecl, _ signature: SwlSignature?) -> Bool {
        types.isTypeParameter(type) || !types.flags(type).contains(.hasVariable) ? satisfies(type, proto, signature) : conformance(of: type, to: proto) != nil
    }

    // MARK: Matching

    private func match(_ r: Shape, _ w: Shape, _ requirement: SwlDecl, _ c: SwlConformance, _ out: inout [Binding]) -> Bool {
        guard r.params.count == w.params.count else { return false }
        if requirement.kind != .initializer, !match(r.result, settingEscaping(w.result, true), c, &out) { return false }
        for (x, y) in zip(r.params, w.params) {
            if x.flags.contains(.variadic) != y.flags.contains(.variadic) || x.flags.contains(.inout) != y.flags.contains(.inout) { return false }
            if !match(settingEscaping(x.type, true), settingEscaping(y.type, true), c, &out) { return false }
        }
        let thrown = !w.throwing ? types.never : w.thrown.isNone ? types.anyError : w.thrown
        if !r.throwing { return !w.throwing || types.flags(thrown).contains(.hasVariable) }
        if !r.thrown.isNone, types.flags(r.thrown).contains(.hasVariable) { return match(r.thrown, thrown, c, &out) }
        return true
    }

    private func match(_ r: SwlType, _ w: SwlType, _ c: SwlConformance, _ out: inout [Binding]) -> Bool {
        if r.isNone || w.isNone { return r == w }
        if types.kind(r) == .nameMember || types.kind(r) == .member {
            if w.isError || types.payload(w) >= SwlSema.firstOwnVariable && types.kind(w) == .variable { return true }
            if types.contains(w, { self.types.kind($0) == .variable && self.types.payload($0) >= SwlSema.firstOwnVariable }) { return false }
            if types.typeOperand(r, 0) == selfVariable {
                let name = types.kind(r) == .nameMember ? SwlName(id: types.payload(r)) : decls[Int(types.payload(r))].name
                out.append(Binding(name: name, type: settingEscaping(w, true)))
            }
            return true
        }
        if r == w && !types.flags(r).contains(.hasVariable) || r.isError || w.isError { return true }
        if types.kind(r) == .variable { return types.kind(w) == .variable }
        if types.kind(w) == .variable { return true }
        if types.kind(w) == .dynamicSelf { return match(r, types.typeOperand(w, 0), c, &out) }
        guard types.kind(r) == types.kind(w) else {
            return types.kind(r) == .nominal && types.payload(r) == c.nominal.id && types.kind(w) == .nominal
        }
        if types.kind(r) == .function {
            let p = types.functionParams(r), q = types.functionParams(w)
            guard p.count == q.count, match(types.typeOperand(r, 0), types.typeOperand(w, 0), c, &out) else { return false }
            for (x, y) in zip(p, q) where !match(settingEscaping(x.type, true), settingEscaping(y.type, true), c, &out) { return false }
            return true
        }
        guard types.payload(r) == types.payload(w), types.operandCount(r) == types.operandCount(w) else { return false }
        var left: [SwlType] = [], right: [SwlType] = []
        types.forEachOperand(r) { left.append($0) }
        types.forEachOperand(w) { right.append($0) }
        if left.isEmpty || left.count != right.count { return r == w }
        for (x, y) in zip(left, right) where !match(x, y, c, &out) { return false }
        return true
    }

    // MARK: Solutions

    private static let maxSteps = 100_000

    private func find(_ s: inout Search, _ at: Int, _ bound: [SwlName: SwlType], _ witnesses: [SwlDecl?], _ fromExtensions: Int) {
        s.steps += 1
        if s.steps > SwlSema.maxSteps { return }
        if let first = s.solutions.first, first.fromExtensions < fromExtensions { return }
        guard at < s.choices.count else { finish(&s, bound, witnesses, fromExtensions); return }
        for choice in s.choices[at] where choice.isViable {
            var bound = bound
            var fails = false
            // What a default says goes before all that comes later.
            let isType = choice.decl.map { $0.kind == .associatedType || $0.kind == .typealias } ?? false
            if isType, let b = choice.bindings.first {
                if bound[b.name] != nil { continue }
                s.defaults.insert(b.name)
            }
            defer { if isType, let b = choice.bindings.first { s.defaults.remove(b.name) } }
            for b in choice.bindings where s.unknown.contains(b.name) {
                guard let old = bound[b.name] else { bound[b.name] = b.type; continue }
                if old == b.type || s.defaults.contains(b.name) { continue }
                let isOldOpen = types.flags(old).contains(.hasVariable), isNewOpen = types.flags(b.type).contains(.hasVariable)
                if isOldOpen == isNewOpen {
                    let x = simplified(old, bound, s.c), y = simplified(b.type, bound, s.c)
                    if x == y { continue }
                    fails = true
                    break
                }
                if isOldOpen { bound[b.name] = b.type }
            }
            if fails { continue }
            let isExtension = choice.decl.map { !isType && $0.nominalParent?.kind == .protocol } ?? !s.areTypes[at]
            find(&s, at + 1, bound, witnesses + [choice.decl], fromExtensions + (isExtension ? 1 : 0))
        }
    }

    private func simplified(_ type: SwlType, _ bound: [SwlName: SwlType], _ c: SwlConformance) -> SwlType {
        types.transform(type, only: .hasVariable) { t in
            guard self.types.kind(t) == .nameMember else { return nil }
            var name = SwlName(id: self.types.payload(t))
            let outer = self.types.typeOperand(t, 0)
            if outer == self.selfVariable, let own = c.aliases[name] { name = own }
            if outer == self.selfVariable { return bound[name] ?? self.knownWitness(name, c) ?? t }
            let base = self.simplified(outer, bound, c)
            if base == outer { return t }
            if self.types.flags(base).contains(.hasVariable) { return self.types.nameMember(base, name) }
            if self.types.isTypeParameter(base) {
                return self.memberType(named: name, ofParameter: base, self.signature(of: c.context), from: nil) ?? .error
            }
            if [.opaque, .member].contains(self.types.kind(base)) { return self.memberOfOpaque(base, named: name) ?? .error }
            if base == self.selfType(of: c.nominal), let own = self.ownMember(name, c) { return own }
            return self.memberType(named: name, of: base, from: nil) ?? .error
        }
    }

    /// `Iterator.Element` for a Sequence that is its own iterator: the Element that it
    /// has as an IteratorProtocol, which has to be found without the Sequence's.
    private func ownMember(_ name: SwlName, _ c: SwlConformance) -> SwlType? {
        for entry in conformances(of: c.nominal).list where entry !== c && !entry.isSolving && !inherits(c.proto, from: entry.proto) {
            guard entry.proto.memberTable[name]?.contains(where: { $0.kind == .associatedType }) ?? false else { continue }
            if entry.typeWitnesses[name] == nil {
                let saved = c.nominal.tentativeWitnesses
                c.nominal.tentativeWitnesses = [:]
                solve(entry)
                c.nominal.tentativeWitnesses = saved
            }
            if let known = entry.typeWitnesses[name], !known.isError { return known }
        }
        return nil
    }

    /// A full choice of witnesses: fills in what they leave open and checks it.
    private func finish(_ s: inout Search, _ chosen: [SwlName: SwlType], _ witnesses: [SwlDecl?], _ fromExtensions: Int) {
        let c = s.c
        var bound = chosen
        let left = s.unknown.filter { bound[$0] == nil }
        if !left.isEmpty {
            // Same-type requirements of the protocols stated together with this one.
            var protos = [c.proto]
            for entry in conformances(of: c.nominal).list where entry.context === c.context && entry !== c { protos.append(entry.proto) }
            // `A == B` of another protocol is about its own B, unless this one repeats that.
            func isOurs(_ t: SwlType) -> Bool {
                guard types.kind(t) == .member, let owner = decls[Int(types.payload(t))].parent else { return true }
                return owner === c.proto || inherits(c.proto, from: owner) && associatedType(decls[Int(types.payload(t))].name, c.proto) != nil
            }
            func theirs(_ t: SwlType) -> SwlType? {
                let assoc = decls[Int(types.payload(t))]
                guard let entry = conformances(of: c.nominal).entries[assoc.parent!.id], !entry.isSolving else { return nil }
                let saved = c.nominal.tentativeWitnesses
                c.nominal.tentativeWitnesses = [:]
                defer { c.nominal.tentativeWitnesses = saved }
                return typeWitness(assoc.name, entry)
            }
            while true {
                var changed = false
                for proto in protos where proto.protocolState == .done {
                    for r in proto.requirementSignature where r.kind == .sameType {
                        for (side, other) in [(r.subject, r.type), (r.type, r.subject)] {
                            guard let name = simpleMember(side), left.contains(name), bound[name] == nil else { continue }
                            if let next = simpleMember(other) {
                                if let known = bound[next] { if left.contains(next) || isOurs(other) { bound[name] = known; changed = true; continue } }
                                else if left.contains(next) { continue }
                                guard let known = isOurs(other) ? c.typeWitnesses[next] : theirs(other) else { continue }
                                if known.isError { return }
                                bound[name] = known
                            } else {
                                let type = abstract(other, c)
                                if type.isError || types.contains(type, { self.types.kind($0) == .nameMember && self.types.payload($0) == name.id && self.types.typeOperand($0, 0) == self.selfVariable }) { continue }
                                bound[name] = type
                            }
                            changed = true
                        }
                    }
                }
                if changed { continue }
                // One that has a default can say what others are.
                guard left.contains(where: { bound[$0] == nil }) else { break }
                for name in left where bound[name] == nil && !changed {
                    if let type = genericWitness(name, c) ?? defaultType(name, c) { bound[name] = type; changed = true }
                }
                if !changed { return }
            }
        }
        for _ in 0..<16 {
            var changed = false
            c.nominal.tentativeWitnesses = bound
            for name in s.unknown {
                guard let old = bound[name], types.flags(old).contains(.hasVariable) else { continue }
                let new = simplified(old, bound, c)
                if new != old { bound[name] = new; changed = true }
            }
            if !changed { break }
        }
        let signature = signature(of: c.context)
        for name in s.unknown {
            guard let type = bound[name], !type.isError, !types.flags(type).contains(.hasVariable) else { return }
            bound[name] = signature?.reduce(type) ?? type
        }
        c.nominal.tentativeWitnesses = bound
        defer { c.nominal.tentativeWitnesses = [:] }
        // Everything the protocol asks of them, and what the chosen extensions ask.
        let me = selfType(of: c.nominal), zero = types.param(0, 0)
        func holds(_ r: SwlRequirement) -> Bool {
            let subject = substitute(r.subject) { $0 == zero ? me : nil }
            let other = r.type.isNone ? r.type : substitute(r.type) { $0 == zero ? me : nil }
            if subject.isError || (!other.isNone && other.isError) { return true }
            if r.kind == .conformance { return subject.isError ? false : roughlyConforms(subject, r.proto!, signature) }
            return isSatisfied(r.with(subject, other), signature)
        }
        // One about an associated type of another protocol isn't asked here: that would infer
        // the other's first.
        func isOwn(_ type: SwlType) -> Bool {
            type.isNone || !types.contains(type) { m in
                self.types.kind(m) == .member && self.types.typeOperand(m, 0) == zero && self.associatedType(self.decls[Int(self.types.payload(m))].name, c.proto) == nil
            }
        }
        for r in c.proto.requirementSignature where r.subject != zero && isOwn(r.subject) && isOwn(r.type) && !holds(r) { return }
        var seen: [SwlDecl] = []
        for witness in witnesses {
            guard let witness, let ext = witness.parent, ext.kind == .extension, witness.nominalParent?.kind == .protocol, !seen.contains(where: { $0 === ext }) else { continue }
            // Whether a value's witness can be used is asked once its requirement is matched.
            if witness.kind != .typealias { continue }
            seen.append(ext)
            guard let conditions = self.signature(of: ext) else { continue }
            for r in conditions.requirements where !holds(r) { return }
        }
        let new = Solution(types: bound, witnesses: witnesses, fromExtensions: fromExtensions)
        if s.solutions.contains(where: { isBetter($0, new, c) }) { return }
        s.solutions.removeAll { isBetter(new, $0, c) }
        s.solutions.append(new)
    }

    /// `associatedtype A = X`, here or in the one other protocol of the type that has it.
    private func defaultType(_ name: SwlName, _ c: SwlConformance) -> SwlType? {
        func ownDefault(_ proto: SwlDecl) -> SwlType? {
            guard let assoc = proto.memberTable[name]?.first(where: { $0.kind == .associatedType }), assoc.typeSyntax != nil else { return nil }
            let type = underlyingType(of: assoc)
            return type.isError ? nil : type
        }
        if let type = ownDefault(c.proto) { return abstract(type, c) }
        var found: SwlType?
        for entry in conformances(of: c.nominal).list {
            guard let type = ownDefault(entry.proto) else { continue }
            if let found, found != type { return nil }
            found = type
        }
        return found.map { abstract($0, c) }
    }

    private func isBetter(_ a: Solution, _ b: Solution, _ c: SwlConformance) -> Bool {
        if a.fromExtensions != b.fromExtensions { return a.fromExtensions < b.fromExtensions }
        var better = false, worse = false
        for (x, y) in zip(a.witnesses, b.witnesses) where x !== y {
            let order = compareForInference(x, y)
            if order < 0 { if worse { return false }; better = true }
            if order > 0 { if better { return false }; worse = true }
        }
        return better
    }

    private func compareForInference(_ a: SwlDecl?, _ b: SwlDecl?) -> Int {
        guard let a, let b else {
            if a == nil, b?.nominalParent?.kind == .protocol { return 1 }
            if b == nil, a?.nominalParent?.kind == .protocol { return -1 }
            return 0
        }
        if a.parent === b.parent { return compareDecls(a, b) }
        let pa = a.nominalParent?.kind == .protocol, pb = b.nominalParent?.kind == .protocol
        if pa != pb { return pa ? 1 : -1 }
        if !pa { return compareDecls(a, b) }
        guard let sa = signature(of: a.parent!), let sb = signature(of: b.parent!) else { return compareDecls(a, b) }
        let zero = types.param(0, 0)
        // Only what is asked of Self itself, not what `Self.A == Self` passes on.
        func asked(_ s: SwlSignature) -> Set<Int32> {
            var out: Set<Int32> = []
            let direct = s.requirements.compactMap { $0.kind == .conformance && $0.subject == zero ? $0.proto : nil }
            for p in s.protocols(of: zero) where direct.contains(where: { $0 === p || inherits($0, from: p) }) { out.insert(Int32(p.id)) }
            return out
        }
        let mine = asked(sa), theirs = asked(sb)
        let less = mine.isSubset(of: theirs), more = theirs.isSubset(of: mine)
        if less != more { return more ? -1 : 1 }
        return compareDecls(a, b)
    }
}
