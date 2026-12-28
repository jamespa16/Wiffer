// Conformances: which protocols a type conforms to and where that is said, under
// which conditions, and which declarations witness the protocol's requirements.
// Associated types that aren't written are in swl_sema_infer.swift.
//
// As in swiftc: a conformance belongs to the declaration that states it (the type
// or one extension). `struct A: Collection` states Collection and implies Sequence;
// when several imply the same protocol, a fixed order picks one, because that one
// gets the witness table.

/// A type's or extension's statement that a nominal type conforms to a protocol.
public final class SwlConformance {
    public enum Source: UInt8 { case explicit, synthesized, implied, inherited }
    unowned(unsafe) let nominal: SwlDecl
    unowned(unsafe) let proto: SwlDecl
    /// The type or extension that states it.
    unowned(unsafe) let context: SwlDecl
    /// The protocol in the inheritance clause that brings it.
    unowned(unsafe) let stated: SwlDecl
    public let source: Source
    let isUnchecked: Bool

    /// Associated types by name, in the parameters of `nominal`.
    var typeWitnesses: [SwlName: SwlType] = [:]
    var isSolving = false
    /// While it is being solved: `A` is `E` where the protocol says `A == E` and has only `E`.
    var aliases: [SwlName: SwlName] = [:]
    /// The associated types that the protocol's members name were asked for.
    var hasAskedNamed = false
    /// In the order of the protocol's members.
    var witnesses: [SwlWitness] = []
    var witnessState = SwlState.none
    var conditional: [SwlRequirement]?

    init(_ nominal: SwlDecl, _ proto: SwlDecl, _ context: SwlDecl, stated: SwlDecl, _ source: Source, unchecked: Bool) {
        self.nominal = nominal; self.proto = proto; self.context = context; self.stated = stated
        self.source = source; isUnchecked = unchecked
    }
}

public struct SwlWitness {
    public var requirement: SwlDecl
    /// Nil if there is none, which was reported.
    public var decl: SwlDecl?
    /// The witness's own generic parameters and those of the type or protocol
    /// extension around it, in terms of the requirement's environment.
    var substitutions: [SwlType] = []
}

public final class SwlConformanceTable {
    /// By protocol.
    var entries: [Int32: SwlConformance] = [:]
    /// In the order they are stated.
    var list: [SwlConformance] = []
    /// In the order they are checked in: a declaration's written ones, then what those imply.
    var order: [SwlConformance] = []
    /// The protocols in the order that a member is looked for in them: those that were entered
    /// last come first.
    var searched: [SwlDecl] = []
}

/// A type's conformance: one that a declaration states, for these generic arguments,
/// or one that types like tuples and existentials have without a declaration.
public struct SwlConformanceRef {
    /// The conforming type; for one inherited from a superclass, the superclass.
    public var type: SwlType
    public var proto: SwlDecl
    public var normal: SwlConformance?
}

extension SwlSema {
    // MARK: Tables

    public func conformances(of nominal: SwlDecl) -> SwlConformanceTable {
        if let table = nominal.conformances { return table }
        if nominal.kind == .protocol {
            let table = SwlConformanceTable()
            nominal.conformances = table
            return table
        }
        for c in classes(above: nominal, until: { $0.conformances != nil }) where c.conformances == nil { findConformances(of: c) }
        return nominal.conformances!
    }
    private func findConformances(of nominal: SwlDecl) {
        let table = SwlConformanceTable()
        nominal.conformances = table
        // The steps are ConformanceLookupTable.cpp's, because which statements are seen
        // when decides which one counts: everything explicit, then what a superclass
        // has, then what each context's protocols imply, in order.
        var all: [Int32: [SwlConformance]] = [:]
        var order: [Int32] = []
        let contexts = [nominal] + nominal.extensions
        var stated: [[SwlConformance]] = contexts.map { _ in [] }
        func add(_ new: SwlConformance, to i: Int) {
            if all[new.proto.id] == nil { order.append(new.proto.id) }
            if new.source == .implied || new.source == .synthesized {
                for old in all[new.proto.id] ?? [] {
                    if old.source == .explicit || old.source == .inherited || (old.source == .implied && old.context === new.context) { return }
                }
            }
            all[new.proto.id, default: []].append(new)
            stated[i].append(new)
        }
        for (i, context) in contexts.enumerated() {
            for entry in inherited(by: context) where types.kind(entry.type) == .existential {
                for id in types.existentialProtocols(entry.type) {
                    let proto = decls[Int(id)]
                    add(SwlConformance(nominal, proto, context, stated: proto, .explicit, unchecked: entry.isUnchecked), to: i)
                }
            }
            if context.kind == .enum {
                func synthesize(_ name: String) {
                    if let p = known(name) { add(SwlConformance(nominal, p, nominal, stated: p, .synthesized, unchecked: false), to: i) }
                }
                let elements = nominal.members.filter { $0.kind == .enumElement }
                if !rawType(of: nominal).isNone { synthesize("RawRepresentable") }
                if !elements.isEmpty, elements.allSatisfy({ !hasPayload($0) }), suppressed(by: nominal).isEmpty {
                    synthesize("Equatable")
                    synthesize("Hashable")
                }
            }
        }
        if let base = superclassDecl(of: nominal), base !== nominal {
            for c in conformances(of: base).list {
                add(SwlConformance(nominal, c.proto, c.context, stated: c.stated, .inherited, unchecked: c.isUnchecked), to: 0)
            }
        }
        for i in contexts.indices {
            var next = 0
            while next < stated[i].count {
                let from = stated[i][next]
                next += 1
                if from.source == .inherited { continue }
                for p in inheritedProtocols(of: from.proto) where !isInvertible(p) {
                    add(SwlConformance(nominal, p, contexts[i], stated: from.stated, .implied, unchecked: from.isUnchecked), to: i)
                }
            }
        }
        for id in order {
            var entries = all[id]!
            var i = 0
            while i < entries.count {
                var j = 0
                var isLost = false
                while j < entries.count {
                    if i == j { j += 1; continue }
                    let a = entries[i], b = entries[j]
                    if a.source == .explicit, b.source == .explicit { reportRedundant(b) }
                    if comesBefore(a, b) { entries.remove(at: j); if j < i { i -= 1 } } else { isLost = true; break }
                }
                if isLost { entries.remove(at: i) } else { i += 1 }
            }
            table.entries[id] = entries[0]
        }
        // By context, and there as found.
        var found: [(at: Int, entry: SwlConformance)] = []
        for id in order { found.append((found.count, table.entries[id]!)) }
        found.sort { a, b in
            let x = a.entry.context.id, y = b.entry.context.id
            return x == y ? a.at < b.at : x < y
        }
        table.order = found.map { $0.entry }
        table.searched = entered(nominal, contexts, stated, table).reversed()
        table.list = table.entries.values.sorted { a, b in a.context.id != b.context.id ? a.context.id < b.context.id : compareTypeDecls(a.proto, b.proto) < 0 }
    }
    /// The protocols of a nominal type in the order they come into upstream's table: from
    /// the source everything explicit first and what that implies at the end, from a module
    /// that is only imported each context with all that it has.
    private func entered(_ nominal: SwlDecl, _ contexts: [SwlDecl], _ stated: [[SwlConformance]], _ table: SwlConformanceTable) -> [SwlDecl] {
        var out: [SwlDecl] = [], seen: Set<Int32> = []
        func enter(_ proto: SwlDecl) { if seen.insert(proto.id).inserted { out.append(proto) } }
        let main = modules.last
        func isSource(_ i: Int) -> Bool { contexts[i].module === main }
        if isSource(0) { for c in stated[0] where c.source == .synthesized { enter(c.proto) } }
        for i in contexts.indices {
            for c in stated[i] where isSource(i) ? c.source == .explicit : c.source != .inherited && table.entries[c.proto.id] === c { enter(c.proto) }
        }
        if let base = superclassDecl(of: nominal), base !== nominal { for p in conformances(of: base).searched.reversed() { enter(p) } }
        for list in stated { for c in list { enter(c.proto) } }
        return out
    }
    private func reportRedundant(_ c: SwlConformance) {
        report("redundant conformance of '\(types.text(c.nominal.name))' to protocol '\(types.text(c.proto.name))'", c.context)
    }

    /// Which of two statements of the same conformance counts.
    private func comesBefore(_ a: SwlConformance, _ b: SwlConformance) -> Bool {
        if a.source != .implied || b.source != .implied { return a.source.rawValue <= b.source.rawValue }
        if a.stated !== b.stated {
            if inherits(b.stated, from: a.stated) { return true }
            if inherits(a.stated, from: b.stated) { return false }
        }
        let ca = a.context.kind == .extension && a.context.whereClause != nil, cb = b.context.kind == .extension && b.context.whereClause != nil
        if ca != cb { return cb }
        if a.context.file == b.context.file { return a.context.offset < b.context.offset }
        if a.context.file == a.nominal.file { return true }
        if b.context.file == a.nominal.file { return false }
        return a.context.file < b.context.file
    }

    // MARK: Looking up

    /// Whether a type isn't Copyable or Escapable unless something says so: `~Copyable`,
    /// or an extension that makes it so under a condition.
    func lacks(_ nominal: SwlDecl, _ proto: SwlDecl) -> Bool {
        if suppressed(by: nominal).contains(where: { $0 === proto }) { return true }
        if nominal.conditionalInvertibles == nil {
            var out: [Int32] = []
            for ext in nominal.extensions {
                for entry in ext.inheritance?.inheritedTypes ?? [] {
                    guard let last = entry.type.lastToken(viewMode: .sourceAccurate)?.text, last == "Copyable" || last == "Escapable" else { continue }
                    if let proto = invertible(entry.type, from: ext) { out.append(proto.id) }
                }
            }
            nominal.conditionalInvertibles = out
        }
        return nominal.conditionalInvertibles!.contains(proto.id)
    }

    /// How a type conforms to a protocol, or nil if it doesn't. Conditions that depend
    /// on its generic arguments are not checked: `conditionalRequirements` has them,
    /// `satisfies` checks everything.
    func conformance(of type: SwlType, to proto: SwlDecl, allowMissing: Bool = false) -> SwlConformanceRef? {
        let builtin = SwlConformanceRef(type: type, proto: proto, normal: nil)
        switch types.kind(type) {
        case .error, .integer, .variable, .module, .param, .nameMember: return nil
        case .nominal:
            let nominal = decls[Int(types.payload(type))]
            if nominal.kind == .protocol { return nil }
            if isInvertible(proto) {
                if nominal.kind == .class || !lacks(nominal, proto) { return builtin }
                guard let entry = conformances(of: nominal).entries[proto.id] else {
                    // Copyable implies Deinitable, wherever it comes from.
                    if proto.name == names.Deinitable, let copyable = known(names.Copyable) { return conformance(of: type, to: copyable) }
                    return nil
                }
                return SwlConformanceRef(type: type, proto: proto, normal: entry)
            }
            if var entry = conformances(of: nominal).entries[proto.id] {
                // From the class above that says it.
                var at = type
                while entry.source == .inherited {
                    at = superclassType(of: at)
                    if at.isNone { return nil }
                    guard let next = conformances(of: decls[Int(types.payload(at))]).entries[proto.id] else { return conformance(of: at, to: proto) }
                    entry = next
                }
                return SwlConformanceRef(type: at, proto: proto, normal: entry)
            }
            if isSendable(proto) { return builtin }
            if proto === known(names.BitwiseCopyable), isBitwiseCopyable(nominal) { return builtin }
            return nil
        case .dynamicSelf: return conformance(of: types.typeOperand(type, 0), to: proto)
        case .existential:
            if isInvertible(proto) { return SwlExistentialFlags(rawValue: types.payload(type)).contains(inverse(proto)) ? nil : builtin }
            if isSendable(proto) { return builtin }
            let superclass = SwlType(id: types.operand(type, 0))
            // `any C & P` isn't a `C`, only `any C & Sendable` is.
            if !superclass.isNone, types.existentialProtocols(type).allSatisfy({ isSendable(decls[Int($0)]) || isInvertible(decls[Int($0)]) || has(decls[Int($0)], names.marker) }),
               let found = conformance(of: superclass, to: proto) { return found }
            // `any Error` conforms to Error; other protocols don't conform to themselves.
            let isSelf = proto.name == names.Error && proto.module === swift || has(proto, names.marker)
            // `any Error & P` does not.
            if isSelf, !has(proto, names.marker), types.existentialProtocols(type).contains(where: { $0 != proto.id && !has(decls[Int($0)], names.marker) }) { return nil }
            for id in types.existentialProtocols(type) where isSelf && (id == proto.id || inherits(decls[Int(id)], from: proto)) { return builtin }
            return nil
        case .opaque, .member, .opened:
            guard let signature = opaqueSignature(type) else { return nil }
            let word = signature.type
            return signature.signature.conforms(word, to: proto) ? builtin : nil
        case .tuple, .function, .metatype, .existentialMetatype, .builtin, .reference, .pack, .packExpansion, .lvalue:
            if isInvertible(proto) || isSendable(proto) {
                if types.kind(type) == .function, proto.name == names.Escapable, !SwlFunctionFlags(rawValue: types.payload(type)).contains(.escaping) { return nil }
                return builtin
            }
            if proto === known(names.BitwiseCopyable) {
                switch types.kind(type) {
                case .tuple, .metatype, .existentialMetatype: return builtin
                case .builtin:
                    let kind = SwlBuiltinType(rawValue: types.payload(type))!
                    return kind == .nativeObject || kind == .bridgeObject || kind == .unsafeValueBuffer ? nil : builtin
                case .function: return SwlFunctionFlags(rawValue: types.payload(type)).isDisjoint(with: [.conventionC, .thin]) ? nil : builtin
                case .reference: return types.payload(type) == SwlReferenceKind.unmanaged.rawValue ? builtin : nil
                default: return nil
                }
            }
            return nil
        }
    }

    /// Wiffer has no concurrency, so nothing needs Sendable to be true: every type
    /// conforms, and the checker has no opinion on it.
    func isSendable(_ proto: SwlDecl) -> Bool {
        proto.module === swift && (proto.name == names.Sendable || proto.name == names.SendableMetatype)
    }

    /// What is known of `some P` and its associated types: a signature in which
    /// `Self` stands for the opaque type, and `type` in terms of it.
    func opaqueSignature(_ type: SwlType) -> (signature: SwlSignature, type: SwlType)? {
        var root = type
        while types.kind(root) == .member { root = types.typeOperand(root, 0) }
        let me = types.param(0, 0)
        var constraint: SwlType
        if types.kind(root) == .opened { constraint = types.typeOperand(root, 0) } else {
            guard types.kind(root) == .opaque else { return nil }
            let owner = decls[Int(types.payload(root))]
            let index = Int(types.operand(root, 0))
            guard index < owner.opaqueConstraints.count else { return nil }
            constraint = owner.opaqueConstraints[index]
            // `some C<T>` is written in the declaration's own parameters, which the type has arguments for.
            let args = (1..<types.operandCount(root)).map { types.typeOperand(root, $0) }
            if !args.isEmpty, types.kind(constraint) != .existential || types.operand(constraint, 0) != SwlType.none.id { constraint = substitute(constraint, contextParams(of: owner), args) }
        }
        var requirements: [SwlRequirement] = []
        if types.kind(constraint) == .existential {
            for id in types.existentialProtocols(constraint) { requirements.append(.conforms(me, decls[Int(id)])) }
            let up = SwlType(id: types.operand(constraint, 0))
            if !up.isNone { requirements.append(.superclass(me, up)) }
            let flags = SwlExistentialFlags(rawValue: types.payload(constraint))
            if flags.contains(.anyObject) { requirements.append(.anyObject(me)) }
            if !flags.contains(.noncopyable), let p = known(names.Copyable) { requirements.append(.conforms(me, p)) }
            if !flags.contains(.nonescapable), let p = known(names.Escapable) { requirements.append(.conforms(me, p)) }
        } else { requirements.append(.superclass(me, constraint)) }
        return (signature([me], requirements), types.transform(type) { $0 == root ? me : nil })
    }

    /// The superclass of an opaque type, of what is in an existential or of an associated type
    /// of these. `C<Self>` of a protocol is that of the type itself.
    func superclass(ofOpaque type: SwlType) -> SwlType {
        guard let known = opaqueSignature(type) else { return .none }
        let up = known.signature.superclass(of: known.type), me = types.param(0, 0)
        if up.isNone || !types.flags(up).contains(.hasParam) { return up }
        var root = type
        while types.kind(root) == .member { root = types.typeOperand(root, 0) }
        if known.type == me {
            // One that is written is in the parameters of whoever wrote it.
            let written = types.kind(root) == .opened ? types.typeOperand(root, 0) : decls[Int(types.payload(root))].opaqueConstraints[Int(types.operand(root, 0))]
            if types.kind(written) != .existential || types.operand(written, 0) != SwlType.none.id { return up }
        }
        return substitute(up) { $0 == me ? root : nil }
    }

    /// Whether every stored part is trivial. Public types say so themselves, unless
    /// they are frozen.
    func isBitwiseCopyable(_ nominal: SwlDecl) -> Bool {
        guard nominal.kind == .struct || nominal.kind == .enum, let proto = known(names.BitwiseCopyable) else { return false }
        if nominal.bitwiseState == .done { return nominal.isBitwise }
        if nominal.bitwiseState == .running { return true }
        _ = inherited(by: nominal)
        if nominal.isNotBitwise { return false }
        nominal.bitwiseState = .running
        defer { nominal.bitwiseState = .done }
        guard let copyable = known(names.Copyable), !lacks(nominal, copyable), access(of: nominal) < .public || has(nominal, names.frozen) else { return false }
        let signature = signature(of: nominal)
        // Not when a type isn't known: it is a promise.
        func isTrivial(_ type: SwlType) -> Bool { !type.isError && satisfies(type, proto, signature) }
        nominal.isBitwise = nominal.kind == .struct ? storedProperties(of: nominal).allSatisfy { isTrivial($0.type) }
            : !nominal.modifiers.contains(.indirect) && enumElements(of: nominal).allSatisfy { e in !e.decl.modifiers.contains(.indirect) && e.payload.allSatisfy { isTrivial($0.type) } }
        return nominal.isBitwise
    }

    // MARK: Conditions

    /// What must hold for a conformance besides the type being a valid one:
    /// `[T]: Equatable` gives `T: Equatable`, in the type's own terms.
    func conditionalRequirements(of ref: SwlConformanceRef) -> [SwlRequirement] {
        guard let normal = ref.normal else {
            guard types.kind(ref.type) == .tuple || types.kind(ref.type) == .pack else { return [] }
            return types.tupleOrPackElements(ref.type).map { .conforms($0, ref.proto) }
        }
        let own = conditions(normal)
        if own.isEmpty { return own }
        let (params, args) = contextSubstitution(of: normal.nominal, for: ref.type)
        return own.map { $0.with(substitute($0.subject, params, args), $0.type.isNone ? $0.type : substitute($0.type, params, args)) }
    }
    /// In the parameters of the nominal type.
    func conditions(_ c: SwlConformance) -> [SwlRequirement] {
        if let known = c.conditional { return known }
        if c.context.signatureState == .running { return [] }
        guard c.context.kind == .extension, c.context.whereClause != nil || !contextParams(of: c.nominal).isEmpty,
              let mine = signature(of: c.context), let base = signature(of: c.nominal), mine !== base else { c.conditional = []; return [] }
        let out = mine.requirements.filter { !implies(base.rules, $0) }
        c.conditional = out
        return out
    }

    /// Whether a type conforms, given what a signature says of the parameters in it.
    func satisfies(_ type: SwlType, _ proto: SwlDecl, _ signature: SwlSignature?, _ depth: Int = 0) -> Bool {
        if depth > 64 { return false }
        if types.isTypeParameter(type) {
            guard let signature else { return false }
            let reduced = signature.reduce(type)
            return types.isTypeParameter(reduced) ? signature.conforms(reduced, to: proto) : satisfies(reduced, proto, signature, depth + 1)
        }
        if type.isError || types.flags(type).contains(.hasVariable) { return true }
        guard let ref = conformance(of: type, to: proto) else { return false }
        return conditionalRequirements(of: ref).allSatisfy { isSatisfied($0, signature, depth + 1) }
    }

    func isSatisfied(_ r: SwlRequirement, _ signature: SwlSignature?, _ depth: Int = 0) -> Bool {
        if r.subject.isError || r.type.isError { return false }
        func reduced(_ t: SwlType) -> SwlType { signature?.reduce(t) ?? t }
        switch r.kind {
        case .conformance: return satisfies(r.subject, r.proto!, signature, depth)
        case .sameType: return reduced(r.subject) == reduced(r.type)
        case .superclass:
            let subject = reduced(r.subject), wanted = reduced(r.type)
            let type = types.isTypeParameter(subject) ? signature?.superclass(of: subject) ?? .none : types.kind(subject) == .dynamicSelf ? types.typeOperand(subject, 0)
                : types.kind(subject) == .opaque || types.kind(subject) == .member ? superclass(ofOpaque: subject) : subject
            return !type.isNone && asSuperclass(type, of: wanted) == wanted
        case .layout:
            let subject = reduced(r.subject)
            if types.isTypeParameter(subject) { return signature?.isClass(subject) ?? false }
            return isClassArgument(subject)
        }
    }
    /// Whether it can stand for a `T: AnyObject`: not an existential with witness tables,
    /// which is more than one reference.
    func isClassArgument(_ type: SwlType) -> Bool {
        guard types.kind(type) == .existential else { return isClassType(type) }
        return isClassType(type) && types.existentialProtocols(type).allSatisfy { isSendable(decls[Int($0)]) || isInvertible(decls[Int($0)]) }
    }
    func isClassType(_ type: SwlType) -> Bool {
        switch types.kind(type) {
        case .nominal: return decls[Int(types.payload(type))].kind == .class
        case .dynamicSelf: return true
        case .opened: return isClassType(types.typeOperand(type, 0))
        case .opaque, .member: return opaqueSignature(type).map { $0.signature.isClass($0.type) } ?? false
        case .existential:
            return SwlExistentialFlags(rawValue: types.payload(type)).contains(.anyObject) || types.operand(type, 0) >= 0 ||
                types.existentialProtocols(type).contains { signature(of: decls[Int($0)])?.isClass(types.param(0, 0)) == true }
        case .builtin: return types.payload(type) == SwlBuiltinType.nativeObject.rawValue
        default: return false
        }
    }

    // MARK: Witnesses

    /// A protocol's requirements that need a declaration: not associated types.
    public func requirements(of proto: SwlDecl) -> [SwlDecl] {
        proto.members.filter { $0.kind == .function || $0.kind == .initializer || $0.kind.isStorage }
    }

    public func witness(for requirement: SwlDecl, in ref: SwlConformanceRef) -> SwlDecl? {
        guard let normal = ref.normal else { return nil }
        guard let parent = requirement.parent, parent !== normal.proto else {
            checkWitnesses(normal)
            return normal.witnesses.first { $0.requirement === requirement }?.decl
        }
        return conformance(of: ref.type, to: parent).flatMap { witness(for: requirement, in: $0) }
    }

    /// Finds every witness of a conformance, and reports what is missing.
    func checkWitnesses(_ c: SwlConformance) {
        guard c.witnessState == .none else { return }
        c.witnessState = .running
        defer { c.witnessState = .done }
        if c.source == .inherited || isInvertible(c.proto) { return }
        if c.nominal.kind != .class, c.nominal.kind != .protocol, c.context.file >= 0, signature(of: c.proto)?.isClass(types.param(0, 0)) == true {
            report("non-class type '\(shown(selfType(of: c.nominal)))' cannot conform to class protocol '\(types.text(c.proto.name))'", c.context, id: "conformance")
            return
        }
        enter(c.context, ()) {
            for requirement in self.requirements(of: c.proto) { c.witnesses.append(self.findWitness(requirement, c)) }
        }
    }

    /// A function-like declaration's parts for comparing.
    struct Shape {
        var params: [SwlParamDecl] = []
        var result = SwlType.void
        var throwing = false
        var thrown = SwlType.none
        var hasError: Bool { result.isError || params.contains { $0.type.isError } }
        func mapped(_ f: (SwlType) -> SwlType) -> Shape {
            var out = self
            for i in out.params.indices { out.params[i].type = f(out.params[i].type) }
            out.result = f(out.result)
            if !thrown.isNone { out.thrown = f(thrown) }
            return out
        }
    }
    func shape(_ decl: SwlDecl) -> Shape {
        switch decl.kind {
        case .variable:
            var out = Shape(result: variableType(of: decl))
            effects(&out, decl)
            return out
        case .function, .initializer, .subscript, .enumElement:
            var out = Shape(params: params(of: decl), result: resultType(of: decl))
            out.throwing = decl.modifiers.contains(.throwing)
            out.thrown = decl.thrownType
            if decl.kind == .subscript { effects(&out, decl) }
            return out
        default: return Shape(result: .error)
        }
    }
    private func effects(_ shape: inout Shape, _ storage: SwlDecl) {
        guard let getter = storage.accessors.first(where: { $0.accessorKind == .get }), getter.modifiers.contains(.throwing) else { return }
        resolveInterface(getter)
        shape.throwing = getter.modifiers.contains(.throwing)
        shape.thrown = getter.thrownType
    }

    static let firstOwnVariable: Int32 = 1000
    func ownVariable(_ i: Int) -> SwlType { types.make(.variable, SwlSema.firstOwnVariable + Int32(i)) }

    private func findWitness(_ requirement: SwlDecl, _ c: SwlConformance) -> SwlWitness {
        let candidates = witnessCandidates(requirement, c)
        let environment = environment(requirement, c)
        var found: [(decl: SwlDecl, substitutions: [SwlType])] = []
        for decl in candidates {
            if let substitutions = matches(decl, requirement, c, environment) { found.append((decl, substitutions)) }
        }
        if found.isEmpty, let derived = derive(requirement, c) { return SwlWitness(requirement: requirement, decl: derived) }
        guard var best = found.first else {
            if types.text(requirement.name) != "" {
                report("type '\(shown(selfType(of: c.nominal)))' does not conform to protocol '\(types.text(c.proto.name))': nothing witnesses '\(fullName(requirement))'", c.context, id: "conformance")
            }
            return SwlWitness(requirement: requirement, decl: nil)
        }
        for next in found.dropFirst() where isBetter(next.decl, best.decl, requirement) { best = next }
        for other in found where other.decl !== best.decl && !isBetter(best.decl, other.decl, requirement) {
            report("type '\(shown(selfType(of: c.nominal)))' does not conform to protocol '\(types.text(c.proto.name))': '\(fullName(requirement))' has more than one possible witness", c.context, id: "ambiguousWitness")
            break
        }
        check(witness: best.decl, requirement, c)
        return SwlWitness(requirement: requirement, decl: best.decl, substitutions: best.substitutions)
    }

    /// `@_implements(P, name)` on a declaration.
    private func implements(_ decl: SwlDecl, _ requirement: SwlDecl) -> Bool {
        guard let attribute = decl.attributes.first(where: { $0.name == names.implements }),
              case .implementsArguments(let args)? = attribute.syntax.arguments else { return false }
        guard let proto = nominal(namedBy: args.type, from: decl), proto === requirement.parent else { return false }
        return name(args.declName.baseName) == requirement.name || args.declName.baseName.text == types.text(requirement.name)
    }

    /// Declarations of the right name that a type has, by itself, from a superclass or
    /// from an extension of a protocol it conforms to; for an operator also global ones.
    func witnessCandidates(_ requirement: SwlDecl, _ c: SwlConformance) -> [SwlDecl] {
        var out: [SwlDecl] = []
        let name = requirement.name
        func consider(_ decl: SwlDecl) {
            guard decl !== requirement, decl.kind == requirement.kind || decl.kind == .enumElement, decl.labels == requirement.labels else { return }
            // The compiler's own `==` and `<` have another name in truth, and are only for `Equatable` and `Comparable`.
            if decl.derivedFor != nil, isOperatorName(name) { return }
            if !out.contains(where: { $0 === decl }) { out.append(decl) }
        }
        var at: SwlDecl? = c.nominal
        while let nominal = at {
            for decl in members(named: name, of: nominal) { consider(decl) }
            // Few declarations have the attribute, and they are never looked for by it.
            if let list = implementers[c.proto.id] {
                for decl in list where decl.nominalParent === nominal && implements(decl, requirement) && !out.contains(where: { $0 === decl }) { out.append(decl) }
            }
            at = superclassDecl(of: nominal)
        }
        for entry in conformances(of: c.nominal).list {
            for decl in entry.proto.memberTable[name] ?? [] where decl.parent?.kind == .extension { consider(decl) }
            if let list = implementers[c.proto.id] {
                for decl in list where decl.nominalParent === entry.proto && implements(decl, requirement) && !out.contains(where: { $0 === decl }) { out.append(decl) }
            }
        }
        if isOperatorName(name) { for decl in lookupInModules(name, from: c.context, all: true) { consider(decl) } }
        // What a class overrides isn't there any more.
        if c.nominal.kind == .class, out.count > 1 {
            let hidden = Set(out.compactMap { overridden(by: $0)?.id })
            if !hidden.isEmpty { out.removeAll { hidden.contains($0.id) } }
        }
        return out
    }
    func isOperatorName(_ name: SwlName) -> Bool {
        types.text(name).unicodeScalars.first?.isOperatorStartCodePoint ?? false
    }

    /// The signature a requirement's witness is seen through: the conformance's
    /// context, with the requirement's own parameters one level further in.
    struct Environment {
        var signature: SwlSignature?
        var shape: Shape
        var me: SwlType
    }
    func environment(_ requirement: SwlDecl, _ c: SwlConformance) -> Environment {
        let me = selfType(of: c.nominal)
        let own = genericParams(of: requirement)
        let levels = genericLevels(of: c.nominal)
        func map(_ t: SwlType) -> SwlType? {
            if t == self.types.param(0, 0) { return me }
            for (i, p) in own.enumerated() where self.type(of: p) == t { return types.param(levels, i, p.modifiers) }
            return nil
        }
        var environment = signature(of: c.context) ?? signature(of: c.nominal)
        if !own.isEmpty, let theirs = signature(of: requirement) {
            var requirements = environment?.requirements ?? []
            for r in theirs.requirements where !(r.subject == types.param(0, 0) && r.kind == .conformance) {
                let subject = substitute(r.subject, map)
                let other = r.type.isNone ? r.type : substitute(r.type, map)
                if subject.isError || other.isError { continue }
                requirements.append(r.with(subject, other))
            }
            environment = signature((environment?.params ?? []) + own.indices.map { types.param(levels, $0, own[$0].modifiers) }, desugared(requirements, requirement))
        }
        let shape = shape(requirement).mapped { t in
            let t = self.substitute(t, map)
            return environment?.reduce(t) ?? t
        }
        return Environment(signature: environment, shape: shape, me: me)
    }

    /// Whether a declaration can witness a requirement; if so, what its generic
    /// parameters (its context's, then its own) are.
    private func matches(_ witness: SwlDecl, _ requirement: SwlDecl, _ c: SwlConformance, _ environment: Environment) -> [SwlType]? {
        let isGlobal = !witness.isInTypeContext
        guard structureMatches(witness, requirement) else { return nil }
        let theirs = environment.shape
        var mine = shape(witness)
        guard mine.params.count == theirs.params.count, !mine.hasError, !theirs.hasError else { return nil }

        let context = isGlobal ? ([], []) : contextSubstitution(of: witness.parent!, for: environment.me)
        let own = genericParams(of: witness)
        func open(_ t: SwlType) -> SwlType {
            self.substitute(t) { p in
                for (i, param) in context.0.enumerated() where i < context.1.count && self.type(of: param) == p { return context.1[i] }
                for (i, param) in own.enumerated() where self.type(of: param) == p { return self.ownVariable(i) }
                return nil
            }
        }
        // An extension with conditions is only there where they hold.
        mine = mine.mapped(open)
        for p in mine.params where !canTakeSelf(p.type) { return nil }
        var bindings = [SwlType](repeating: .none, count: own.count)
        var later: [(SwlType, SwlType)] = []
        func reduced(_ t: SwlType) -> SwlType { environment.signature?.reduce(t) ?? t }
        for (a, b) in zip(mine.params, theirs.params) {
            if a.flags.contains(.variadic) != b.flags.contains(.variadic) || a.flags.contains(.inout) != b.flags.contains(.inout) { return nil }
            if a.flags.contains(.unwrapped) != b.flags.contains(.unwrapped) { return nil }
            let have = reduced(a.type), wanted = b.type
            // A function that may be kept can't be had from one that may not.
            if types.kind(wanted) == .function, settingEscaping(wanted, true) != wanted, types.kind(have) != .function || settingEscaping(have, true) == have { return nil }
            if !unify(settingEscaping(have, true), settingEscaping(wanted, true), &bindings, &later) { return nil }
        }
        if witness.kind != .initializer, witness.isUnwrapped != requirement.isUnwrapped { return nil }
        if witness.kind != .initializer, !unify(settingEscaping(reduced(mine.result), true), settingEscaping(theirs.result, true), &bindings, &later) { return nil }
        if mine.throwing {
            let thrown = mine.thrown.isNone ? types.anyError : reduced(mine.thrown)
            let allowed = !theirs.throwing ? types.never : theirs.thrown.isNone ? types.anyError : theirs.thrown
            // `throws(Failure)` with a Failure of Never doesn't throw. Written as `throws(Never)`
            // it is no witness for what has no `throws`: as measured.
            if thrown == types.never { if !theirs.throwing, mine.thrown == types.never { return nil } }
            else if types.flags(thrown).contains(.hasVariable) { if !unify(thrown, allowed, &bindings, &later) { return nil } }
            else if allowed == types.never { return nil }
            else if allowed != types.anyError, thrown != allowed { return nil }
        }
        func close(_ t: SwlType) -> SwlType {
            let t = self.substituteVariables(t, bindings)
            return reduced(t)
        }
        for (a, b) in later where close(a) != b { return nil }
        if bindings.contains(where: \.isNone) { return nil }
        // The witness's own conditions.
        if let signature = signature(of: witness), !own.isEmpty || witness.parent?.kind == .extension || isGlobal {
            for r in signature.requirements {
                let subject = close(open(r.subject)), other = r.type.isNone ? r.type : close(open(r.type))
                if !isSatisfied(r.with(subject, other), environment.signature) { return nil }
            }
        }
        return context.1 + bindings
    }

    /// `(Self, Int)` as a parameter of a class's method: `Self` can be a subclass, so it
    /// can't be had from the class, only given (as in `(Self) -> Int`).
    private func canTakeSelf(_ type: SwlType) -> Bool {
        guard types.flags(type).contains(.hasDynamicSelf) else { return true }
        var list = [(type, true)]
        while let (t, isTaken) = list.popLast() {
            guard types.flags(t).contains(.hasDynamicSelf) else { continue }
            switch types.kind(t) {
            case .dynamicSelf: if isTaken { return false }
            case .function:
                list.append((types.typeOperand(t, 0), isTaken))
                for p in types.functionParams(t) { list.append((p.type, !isTaken)) }
            default: types.forEachOperand(t) { list.append(($0, isTaken)) }
            }
        }
        return true
    }

    func substituteVariables(_ t: SwlType, _ bindings: [SwlType]) -> SwlType {
        if !types.flags(t).contains(.hasVariable) { return t }
        return types.transform(t, only: .hasVariable) { v in
            switch self.types.kind(v) {
            case .variable:
                let i = Int(self.types.payload(v) - SwlSema.firstOwnVariable)
                return i >= 0 && i < bindings.count && !bindings[i].isNone ? bindings[i] : v
            case .member:
                let base = self.substituteVariables(self.types.typeOperand(v, 0), bindings)
                return base == self.types.typeOperand(v, 0) ? v : self.memberType(self.decls[Int(self.types.payload(v))], of: base)
            default: return nil
            }
        }
    }

    /// Kind, `static`, `mutating`, settable, fixity: what doesn't need types.
    func structureMatches(_ witness: SwlDecl, _ requirement: SwlDecl) -> Bool {
        if witness.kind == .enumElement {
            guard requirement.isStatic else { return false }
            if requirement.kind == .variable { return !hasPayload(witness) && storage(of: requirement).write == .immutable }
            return requirement.kind == .function && hasPayload(witness)
        }
        guard witness.kind == requirement.kind else { return false }
        if witness.isStatic != requirement.isStatic, witness.isInTypeContext { return false }
        switch requirement.kind {
        case .function:
            for fixity in [SwlModifiers.prefix, .postfix] where requirement.modifiers.contains(fixity) != witness.modifiers.contains(fixity) && isOperatorName(requirement.name) { return false }
            if !requirement.modifiers.contains(.mutating), witness.modifiers.contains(.mutating) { return false }
            // `throws(E)` with a parameter `E` is as good as `rethrows`.
            if requirement.modifiers.contains(.rethrows), witness.modifiers.contains(.throwing), !witness.modifiers.contains(.rethrows) {
                let thrown = witness.syntax?.as(FunctionDeclSyntax.self)?.signature.effectSpecifiers?.throwsClause?.type?.as(IdentifierTypeSyntax.self)
                guard let thrown, genericParams(of: witness).contains(where: { $0.name == name(thrown.name) }) else { return false }
            }
        case .initializer:
            if witness.modifiers.contains(.failable), !requirement.modifiers.contains(.failable), !witness.modifiers.contains(.failableIUO) { return false }
        case .variable, .subscript:
            if storage(of: requirement).write != .immutable, storage(of: witness).write == .immutable { return false }
            if storage(of: requirement).write != .immutable, !hasMutatingSetter(requirement), hasMutatingSetter(witness) { return false }
            func mutatingGet(_ d: SwlDecl) -> Bool {
                d.modifiers.contains(.lazy) || d.accessors.contains { [.get, .read, .yieldingBorrow, .unsafeAddress, .borrow].contains($0.accessorKind) && $0.modifiers.contains(.mutating) }
            }
            if mutatingGet(witness), !mutatingGet(requirement), witness.nominalParent?.kind != .class { return false }
        default: break
        }
        return true
    }

    /// Makes `a` equal to `b` by choosing its variables. Associated types of variables
    /// are compared once those are known.
    func unify(_ a: SwlType, _ b: SwlType, _ bindings: inout [SwlType], _ later: inout [(SwlType, SwlType)]) -> Bool {
        if !types.flags(a).contains(.hasVariable) {
            if a == b { return true }
            // `Self` in a class stands for the class.
            if types.kind(a) == .dynamicSelf { return types.typeOperand(a, 0) == b || types.kind(b) == .nominal && asSuperclass(b, of: types.typeOperand(a, 0)) != nil }
            if types.kind(b) == .dynamicSelf { return types.typeOperand(b, 0) == a }
        }
        switch types.kind(a) {
        case .variable:
            let i = Int(types.payload(a) - SwlSema.firstOwnVariable)
            guard i >= 0, i < bindings.count else { return false }
            if bindings[i].isNone { bindings[i] = b; return true }
            return bindings[i] == b
        case .member, .nameMember:
            later.append((a, b))
            return true
        default: break
        }
        guard types.kind(a) == types.kind(b) else { return false }
        if types.kind(a) == .function {
            let fa = SwlFunctionFlags(rawValue: types.payload(a)).subtracting(.sendable), fb = SwlFunctionFlags(rawValue: types.payload(b)).subtracting(.sendable)
            let xa = types.operand(a, 1), xb = types.operand(b, 1)
            // `throws(E)` with E to be chosen matches any way of throwing, or none.
            if xa >= 0, types.flags(SwlType(id: xa)).contains(.hasVariable) {
                let thrown = xb >= 0 ? SwlType(id: xb) : fb.contains(.throwing) ? types.anyError : types.never
                if !unify(SwlType(id: xa), thrown, &bindings, &later) { return false }
            } else if fa != fb || xa != xb { return false }
            let pa = types.functionParams(a), pb = types.functionParams(b)
            guard pa.count == pb.count else { return false }
            for (x, y) in zip(pa, pb) {
                guard x.flags.written == y.flags.written, unify(x.type, y.type, &bindings, &later) else { return false }
            }
            return unify(types.typeOperand(a, 0), types.typeOperand(b, 0), &bindings, &later)
        }
        guard types.payload(a) == types.payload(b), types.operandCount(a) == types.operandCount(b) else { return false }
        if types.kind(a) == .tuple {
            for i in 0..<types.operandCount(a) / 2 where types.operand(a, i * 2 + 1) != types.operand(b, i * 2 + 1) { return false }
        }
        var left: [SwlType] = [], right: [SwlType] = []
        types.forEachOperand(a) { left.append($0) }
        types.forEachOperand(b) { right.append($0) }
        guard left.count == right.count, !left.isEmpty else { return a == b }
        for (x, y) in zip(left, right) where !unify(x, y, &bindings, &later) { return false }
        return true
    }

    // MARK: Ranking

    private func isBetter(_ a: SwlDecl, _ b: SwlDecl, _ requirement: SwlDecl) -> Bool {
        let ia = implements(a, requirement), ib = implements(b, requirement)
        if ia != ib { return ia }
        let order = compareDecls(a, b)
        if order != 0 || (a.module === swift) == (b.module === swift) || a.nominalParent !== b.nominalParent { return order < 0 }
        // A module's own member hides the standard library's of the same type.
        return b.module === swift && a.labels.elementsEqual(b.labels) && (a.kind == .variable ? variableType(of: a) == variableType(of: b) : interfaceType(of: a) == interfaceType(of: b))
    }

    /// Which of two declarations is more specialised: negative for the first, 0 if
    /// neither is.
    func compareDecls(_ a: SwlDecl, _ b: SwlDecl) -> Int {
        let x = isAsSpecialized(a, b), y = isAsSpecialized(b, a)
        return x == y ? 0 : x ? -1 : 1
    }

    /// Parameters other than one that is only what it throws.
    private func isGeneric(_ decl: SwlDecl) -> Bool {
        let own = genericParams(of: decl)
        if own.count == 1, decl.kind == .function || decl.kind == .initializer, !decl.thrownType.isNone, decl.thrownType == type(of: own[0]) { return false }
        return !own.isEmpty
    }

    /// Whether a call that fits `a` fits `b` too.
    func isAsSpecialized(_ a: SwlDecl, _ b: SwlDecl) -> Bool {
        guard a.kind == b.kind else { return false }
        let ga = isGeneric(a), gb = isGeneric(b)
        if ga != gb { return gb }
        let ea = a.parent?.kind == .extension && a.nominalParent?.kind == .protocol ? a.parent : nil
        let eb = b.parent?.kind == .extension && b.nominalParent?.kind == .protocol ? b.parent : nil
        if let ea, let eb {
            let x = isAsSpecialized(extension: ea, eb), y = isAsSpecialized(extension: eb, ea)
            if x != y { return x }
        } else if ea != nil || eb != nil { return eb != nil }

        let mine = shape(a)
        // `b` with all of its parameters open.
        let context = b.isInTypeContext ? contextParams(of: b.parent!) : []
        let own = genericParams(of: b)
        let all = context + own
        func open(_ t: SwlType) -> SwlType {
            self.substitute(t) { p in
                for (i, param) in all.enumerated() where self.type(of: param) == p { return self.ownVariable(i) }
                return nil
            }
        }
        // An `Int` is no better than an `Int?`: a value isn't put into an Optional here.
        let optional = known("Optional")
        func depth(_ t: SwlType) -> Int {
            var t = t, n = 0
            while types.kind(t) == .nominal, types.payload(t) == optional?.id { t = types.typeOperand(t, 0); n += 1 }
            return n
        }
        let theirs = shape(b).mapped(open)
        var bindings = [SwlType](repeating: .none, count: all.count)
        if a.nominalParent != nil, a.nominalParent === b.nominalParent {
            for (i, param) in contextParams(of: a.parent!).enumerated() where i < bindings.count { bindings[i] = type(of: param) }
        }
        var later: [(SwlType, SwlType)] = []
        var fewer = false
        if a.kind == .variable {
            if !unify(theirs.result, mine.result, &bindings, &later) { return false }
        } else {
            if mine.params.count > theirs.params.count { return false }
            if mine.params.count < theirs.params.count {
                guard theirs.params.dropFirst(mine.params.count).allSatisfy(\.hasDefault) else { return false }
                fewer = true
            }
            for (x, y) in zip(mine.params, theirs.params) {
                if x.flags.contains(.variadic) != y.flags.contains(.variadic) {
                    if x.flags.contains(.variadic) { return false }
                    fewer = true
                }
                if !unify(settingEscaping(y.type, true), settingEscaping(x.type, true), &bindings, &later), !isSubtype(x.type, y.type) || depth(x.type) != depth(y.type) { return fewer }
            }
        }
        let signature = signature(of: a)
        func close(_ t: SwlType) -> SwlType {
            let t = self.substituteVariables(t, bindings)
            return signature?.reduce(t) ?? t
        }
        for (x, y) in later where close(x) != (signature?.reduce(y) ?? y) { return fewer }
        if let conditions = self.signature(of: b) {
            for r in conditions.requirements {
                let subject = close(open(r.subject)), other = r.type.isNone ? r.type : close(open(r.type))
                if types.flags(subject).contains(.hasVariable) || (!other.isNone && types.flags(other).contains(.hasVariable)) { continue }
                if !isSatisfied(r.with(subject, other), signature) { return fewer }
            }
        }
        return true
    }

    func isAsSpecialized(extension a: SwlDecl, _ b: SwlDecl) -> Bool {
        guard let pa = a.extended, let pb = b.extended else { return false }
        if pa !== pb {
            if inherits(pa, from: pb) { return true }
            if inherits(pb, from: pa) { return false }
        }
        guard let sa = signature(of: a), let sb = signature(of: b), sa !== sb else { return false }
        return sb.requirements.allSatisfy { isSatisfied($0, sa) }
    }

    // MARK: Derived witnesses

    /// Whether all that a type stores conforms to a protocol.
    private func allStored(of nominal: SwlDecl, conformTo proto: SwlDecl, _ c: SwlConformance) -> Bool {
        let signature = signature(of: c.context) ?? signature(of: nominal)
        if nominal.kind == .struct {
            return storedProperties(of: nominal).allSatisfy { satisfies(signature?.reduce($0.type) ?? $0.type, proto, signature) }
        }
        return enumElements(of: nominal).allSatisfy { $0.payload.allSatisfy { satisfies(signature?.reduce($0.type) ?? $0.type, proto, signature) } }
    }

    /// The compiler's own `==`, `hash(into:)`, `rawValue`, `allCases`: made as members
    /// without a body, which SIL generation knows how to write.
    private func derive(_ requirement: SwlDecl, _ c: SwlConformance) -> SwlDecl? {
        let nominal = c.nominal
        guard c.proto.module === swift, c.context.file >= 0, nominal.kind == .struct || nominal.kind == .enum || types.text(requirement.name) == "hashValue" else { return nil }
        let me = selfType(of: nominal)
        func param(_ name: String, _ label: String, _ type: SwlType, _ flags: SwlParamFlags = []) -> SwlParamDecl {
            SwlParamDecl(name: types.name(name), label: types.name(label), type: type, flags: flags)
        }
        func make(_ kind: SwlDeclKind, _ params: [SwlParamDecl], _ result: SwlType, _ modifiers: SwlModifiers = []) -> SwlDecl {
            let decl = makeImplicit(kind, requirement.name, in: c.context, params, result, modifiers)
            decl.access = max(min(access(of: nominal), .public), .internal)
            decl.derivedFor = requirement
            return decl
        }
        func simple(_ name: String) -> SwlType { known(name).map { types.nominal($0) } ?? .error }
        switch (types.text(c.proto.name), types.text(requirement.name)) {
        case ("Equatable", "=="):
            guard allStored(of: nominal, conformTo: c.proto, c) else { return nil }
            return make(.function, [param("a", "", me), param("b", "", me)], simple("Bool"), .static)
        case ("Comparable", "<"):
            guard nominal.kind == .enum, rawType(of: nominal).isNone, allStored(of: nominal, conformTo: c.proto, c) else { return nil }
            return make(.function, [param("a", "", me), param("b", "", me)], simple("Bool"), .static)
        case ("Hashable", "hash"):
            guard allStored(of: nominal, conformTo: c.proto, c) else { return nil }
            return make(.function, [param("hasher", "into", simple("Hasher"), .inout)], .void)
        case ("Hashable", "hashValue"):
            let decl = make(.variable, [], simple("Int"))
            decl.accessors = [implicitGetter(decl, c.context)]
            return decl
        case ("RawRepresentable", "rawValue"):
            let raw = rawType(of: nominal)
            guard !raw.isNone else { return nil }
            let decl = make(.variable, [], raw)
            decl.accessors = [implicitGetter(decl, c.context)]
            return decl
        case ("RawRepresentable", "init"):
            let raw = rawType(of: nominal)
            guard !raw.isNone else { return nil }
            let decl = make(.initializer, [param("rawValue", "rawValue", raw)], optional(me), .failable)
            decl.selfFlags = .inout
            return decl
        case ("CaseIterable", "allCases"):
            guard nominal.kind == .enum, enumElements(of: nominal).allSatisfy({ $0.payload.isEmpty }), let array = known("Array") else { return nil }
            let decl = make(.variable, [], types.nominal(array, [me]), .static)
            decl.accessors = [implicitGetter(decl, c.context)]
            return decl
        default: return nil
        }
    }
    private func implicitGetter(_ storage: SwlDecl, _ parent: SwlDecl) -> SwlDecl {
        let decl = makeDecl(.accessor, storage.name, in: parent, file: parent.file, offset: parent.offset)
        decl.modifiers = storage.modifiers
        decl.storage = storage
        decl.type = storage.type
        decl.typeState = .done
        return decl
    }
}
