// Values whose type is a protocol: opening one for what is in it. SELF_HOST_ROADMAP.md SH9.
//
// After emitOpenExistential in Swift's lib/SILGen/SILGenConvert.cpp, visitOpenExistentialExpr
// in SILGenExpr.cpp and OpenAddressExistentialComponent in SILGenLValue.cpp (Apache License
// 2.0 with Runtime Library Exception; swift.org).

extension SgnEmitter {
    /// What is in an existential while it is open, or an associated type of that: an
    /// archetype whose number is this opening's.
    func openedType(_ t: SwlType) -> BridgedASTType? {
        guard let (sig, inner) = sema.opaqueSignature(t) else { return nil }
        var root = t
        while types.kind(root) == .member { root = types.typeOperand(root, 0) }
        let me = ast.genericParam(depth: 0, index: 0, name: ast.identifier("Self")), plain = type(types.param(0, 0))
        func named(_ t: BridgedASTType) -> BridgedASTType { ast.map(t) { $0.type == plain.type ? me : nil } }
        let constraint = types.typeOperand(root, 0), own: BridgedGenericSignature
        if let known = openedSignatures[constraint] { own = known } else {
            let made = signature(sig).node.requirements.map { r -> NsilRequirement in
                switch r {
                case .conformance(let s, let p): return .conformance(named(s), p)
                // What isn't `Self` belongs to the function around it.
                case .superclass(let s, let t): return .superclass(named(s), openedOuter.isNull ? t : openedOuter.mapTypeIntoEnvironment(t))
                case .sameType(let s, let t): return .sameType(named(s), named(t))
                case .layout(let s, let name, let isClass): return .layout(named(s), name: name, isClass: isClass)
                }
            }
            own = ast.genericSignature([me], made)
            openedSignatures[constraint] = own
        }
        let key = SgnOpening(body: openedBody, type: root)
        if openedNumbers[key] == nil {
            openedCount += 1
            openedNumbers[key] = openedCount
        }
        hasOpened = true
        return ast.archetype(.opened, named(type(inner)), own, id: openedNumbers[key]!)
    }
    /// The checker numbers what is open by its place in a body: another body's are others.
    func enter(_ b: SwlBody, _ outer: BridgedGenericSignature) {
        let id = ObjectIdentifier(b)
        if openedBody == id { return }
        openedOuter = outer
        openedSignatures = [:]
        openedBody = id
        openedTypes = [:]
    }
}

/// An opened type: the checker's name for it is unique in a body.
struct SgnOpening: Hashable {
    var body: ObjectIdentifier?
    var type: SwlType
}

extension SgnFunction {
    /// The opened values in `id` that belong to something outside of it. `inExistentials`:
    /// what is in an existential, otherwise what stands for a value or a part of it.
    func openedNodes(_ id: Int32, inExistentials: Bool) -> [Int32] {
        var out: [Int32] = [], work = [id]
        while let n = work.popLast() {
            let k = body[n].kind
            if k == .openedValue { if isOpened(n) == inExistentials { out.append(n) } }
            if !inExistentials, k == .destructureTuple || k == .makeTemporarilyEscapable || k == .collectionUpcast { work.append(body.child(n, 0)); continue }
            work += body.children(n).reversed()
        }
        return out
    }
    private func isOpened(_ n: Int32) -> Bool { !openedRoot(n).isNone }
    /// The opened type of an openedValue; `none` if it stands for something else.
    private func openedRoot(_ n: Int32) -> SwlType {
        var t = objectType(type(n))
        if types.kind(t) == .metatype { t = types.typeOperand(t, 0) }
        return types.kind(t) == .opened ? t : .none
    }

    /// The openedValue that stands for what is in the existential of an openExistential:
    /// it was made where that is written. Two that could both be it are an error.
    private func openedValue(of id: Int32) throws(SgnError) -> Int32 {
        let from = body.child(id, 0)
        var t = objectType(type(from))
        if types.kind(t) == .existentialMetatype { t = types.typeOperand(t, 0) }
        let all = openedNodes(body.child(id, 1), inExistentials: true).filter { n in
            opaqueValues[n] == nil && openedPlaces[n] == nil && types.typeOperand(openedRoot(n), 0) == t
        }
        if all.count == 1 { return all[0] }
        let near = all.filter { body[$0].start == body[from].start && body[$0].end == body[from].end }
        guard near.count == 1 else { throw error("internal error: \(all.count) opened values for an existential", id) }
        return near[0]
    }

    /// Evaluates what an existential is open for.
    func opening<R>(_ id: Int32, _ use: (Int32) throws(SgnError) -> R) throws(SgnError) -> R {
        let from = body.child(id, 0), n = try openedValue(of: id)
        if types.kind(type(from)) == .lvalue || body[from].kind == .inoutRef {
            // The place is found when it is used.
            openedPlaces[n] = from
            defer { openedPlaces[n] = nil }
            return try use(body.child(id, 1))
        }
        let v: SgnValue, s = stripped(from)
        if isMoveOnly(type(from)), body[s].kind == .load { v = try borrowedValue(try lvalue(body.child(s, 0), .borrowedAddress)) } else {
            v = try single(try emit(from, .guaranteed))
        }
        opaqueValues[n] = try open(v, objectType(type(n)), isRead: true)
        defer { opaqueValues[n] = nil }
        return try use(body.child(id, 1))
    }

    /// emitOpenExistential
    func open(_ given: SgnValue, _ to: SwlType, isRead: Bool) throws(SgnError) -> SgnValue {
        var v = given
        guard let value = v.value else { throw error("internal error: nothing to open") }
        let t = value.bridged.getType().getObjectType(), lt = lowered(to)
        let inside = formal(to), root = inside.node.kind == .metatype ? inside.node.children[0] : inside
        guard root.node.kind == .archetype else { throw error("internal error: not an opened type") }
        var s: NsilInstSpec
        if t.ast.node.kind == .existentialMetatype {
            s = NsilInstSpec(.openExistentialMetatypeInst)
            s.types = [lt]
        } else if t == lowered(types.anyError) {
            if v.isAddress { v = try formal(managed(try load(value))) }
            s = NsilInstSpec(.openExistentialBoxInst)
            v = try borrowed(v)
            s.types = [lt.getAddressType()]
        } else if t.ast.isClassExistential() {
            if v.isAddress { v = isRead ? managed(try load(value)) : try formal(managed(try load(value))) }
            s = NsilInstSpec(.openExistentialRefInst)
            s.types = [lt]
        } else {
            guard v.isAddress else { throw error("internal error: an existential that isn't in memory") }
            s = NsilInstSpec(.openExistentialAddrInst)
            s.types = [lt.getAddressType()]
            if isRead { s.flags = 1 << UInt32(NsilBit.immutable) }
        }
        s.environment = BridgedGenericEnvironment(signature: root.node.signature, id: root.node.b)
        if s.kind == .openExistentialRefInst, v.hasCleanup {
            s.operands = [try forward(v)]
            return managed(try self.value(s))
        }
        s.operands = [v.value!]
        return SgnValue(try self.value(s), isLValue: !isRead && s.kind == .openExistentialAddrInst)
    }
}
