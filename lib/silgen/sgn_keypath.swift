// Key paths: the pattern of one, the functions that reach its computed properties, and
// what `a[keyPath: k]` calls. SELF_HOST_ROADMAP.md SH9.
//
// After visitKeyPathExpr, emitKeyPathComponentForDecl and getOrCreateKeyPathGetter/Setter in
// Swift's lib/SILGen/SILGenExpr.cpp, and LogicalKeyPathApplicationComponent in
// SILGenLValue.cpp (Apache License 2.0 with Runtime Library Exception; swift.org). Not
// supported yet: subscripts in a path, and changing a part of what a path leads to.

/// `a[keyPath: k]`: the path, evaluated.
struct SgnPathUse {
    /// The root is a member of a noncopyable value.
    var isValue = false
    var path: SgnValue
    var type: SwlType
    var root: SwlType
    var value: SwlType
    /// 2: KeyPath, 3: WritableKeyPath, 4: ReferenceWritableKeyPath
    var kind: Int
    /// A coroutine lends the place; otherwise a function gets or sets the value.
    var isLent = false
}

extension SgnEmitter {
    /// 0: AnyKeyPath, 1: PartialKeyPath, and on as in SgnPathUse.
    func keyPathKind(_ t: SwlType) -> Int? {
        guard types.kind(t) == .nominal else { return nil }
        let id = types.payload(t)
        return ["AnyKeyPath", "PartialKeyPath", "KeyPath", "WritableKeyPath", "ReferenceWritableKeyPath"].firstIndex { sema.known($0)?.id == id }
    }
    func isSetterMutating(_ d: SwlDecl) -> Bool {
        if sema.storage(of: d).write == .stored { return d.parent?.selfNominal?.kind != .class }
        let a = accessor(d, .set)
        _ = sema.params(of: a)
        return a.selfFlags.contains(.inout)
    }

    /// The function that gets or sets a property for a key path.
    func pathAccessor(_ d: SwlDecl, _ subs: [SwlType], root: SwlType, value: SwlType, isSetter: Bool, _ owner: SwlDecl, _ sig: SwlSignature?, isInlinable: Bool) throws(SgnError) -> Function {
        let name = names.mangle(d) { m in
            m.entity(d)
            if let sig { m.signature(sig) }
            m.type(root, sig)
            m.op(isSetter ? "Tk" : "TK")
            if isInlinable { m.op("q") }
        }
        if let f = module.function(named: name) { return f }
        let t = NsilFunctionInfo(), g = signature(sig)
        func lowered(_ t: SwlType) -> BridgedASTType { ast.lower(type(t), opaquePattern: true) }
        t.representation = isSetter ? .KeyPathAccessorSetter : .KeyPathAccessorGetter
        t.calleeConvention = .Direct_Unowned
        t.invocationSignature = g
        let base = BridgedParameterInfo(lowered(root).canonical, isSetter && isSetterMutating(d) ? .Indirect_Inout : .Indirect_In_Guaranteed)
        if isSetter { t.parameters = [BridgedParameterInfo(lowered(value).canonical, .Indirect_In_Guaranteed), base] } else {
            t.parameters = [base]
            t.results = [BridgedResultInfo(lowered(value).canonical, .Indirect)]
        }
        let made = ast.silFunctionType(t)
        guard let f = module.makeFunction(name, made, linkage: .Shared) else { throw SgnError("internal error: not a function type: \(name)") }
        f.nsilThunkKind = .IsThunk
        if isInlinable { f.nsilSerialized = .IsSerialized }
        if sig != nil { f.nsilParameterNames = sema.contextParams(of: owner.kind == .accessor ? owner.storage ?? owner : owner).map { ast.identifier(types.text($0.name)) } }
        var shape = SgnShape()
        shape.signature = sig
        try fill(f) { () throws(SgnError) in try SgnFunction(self, f, SgnConstantInfo(SgnConstant(kind: .function, decl: -1), name, shape, made, g), SwlBody(owner: mainModule, file: -1), owner: owner).emitPathAccessor(d, subs, root: root, value: value, isSetter: isSetter) }
        return f
    }
}

extension SgnFunction {
    // MARK: The path

    func keyPath(_ id: Int32) throws(SgnError) -> SgnRValue {
        let t = type(id), sig = sema.signature(of: owner)
        guard let kind = e.keyPathKind(t), kind >= 2 else { throw unsupported("a key path of this type", id) }
        let root = types.typeOperand(t, 0), isGeneric = types.contains(root) { self.types.kind($0) == .param }, own = isGeneric ? sig : nil
        var pattern = NsilKeyPathPattern(root: e.type(root)), base = root
        if isGeneric { pattern.signature = sig.map { self.e.signature($0) } ?? BridgedGenericSignature() }
        for one in body.children(id) {
            let node = body[one], to = type(one)
            func add(_ k: NsilKeyPathComponent.Kind) { pattern.components.append(NsilKeyPathComponent(k, e.type(to))) }
            switch node.kind {
            case .keyPathSelf: continue
            case .keyPathChain: add(.optionalChain)
            case .keyPathForce: add(.optionalForce)
            case .keyPathWrap: add(.optionalWrap)
            case .keyPathTuple:
                add(.tupleElement)
                pattern.components[pattern.components.count - 1].element = Int(node.value)
            case .keyPathMember:
                guard types.kind(base) != .existential else { throw unsupported("a key path through a protocol type", one) }
                pattern.components.append(try component(sema.decls[Int(node.decl)], arguments(one), base, to, own, one))
            default: throw unsupported("a subscript in a key path", one)
            }
            base = to
        }
        var s = NsilInstSpec(.keyPathInst)
        s.keyPath = pattern
        if let own { s.substitutions = e.substitutions(e.signature(own), e.identity(owner).map { formal($0) }) }
        s.types = [lowered(t)]
        return SgnRValue(t, managed(try value(s)))
    }

    private func component(_ d: SwlDecl, _ subs: [SwlType], _ root: SwlType, _ t: SwlType, _ sig: SwlSignature?, _ id: Int32) throws(SgnError) -> NsilKeyPathComponent {
        let storage = sema.storage(of: d), isMutable = storage.write != .immutable
        let how = strategy(d, isDirect: false, isMutable ? .readWrite : .ownedObject)
        if case .storage = how, !d.isStatic, sema.referenceType(of: d) == sema.valueType(of: d) {
            let own = sema.valueType(of: d), g = d.parent.map { e.signature(sema.signature(of: $0)) } ?? BridgedGenericSignature()
            func inside(_ x: BridgedASTType) -> BridgedASTType { g.isNull ? x : g.mapTypeIntoEnvironment(x) }
            if inside(e.lowered(own, g)).type == inside(ast.lower(e.type(own), opaquePattern: true)).type {
                var c = NsilKeyPathComponent(.storedProperty, e.type(t))
                c.property = e.member(d)
                return c
            }
        }
        var c = NsilKeyPathComponent(isMutable ? .settableProperty : .gettableProperty, e.type(t))
        let getter = e.constant(.function, e.accessor(d, e.opaqueRead(d)))
        var at = how
        while case .materialize(let read, _) = at { at = read }
        switch (how, at) {
        case (.storage, _) where !d.isStatic:
            guard let p = e.member(d) else { throw error("internal error: a property without a declaration", id) }
            c.id = .property(p)
        case (_, .accessor(_, false)): c.id = .method(e.member(getter))
        default: c.id = .function(e.function(getter))
        }
        let isInlinable = e.isSerialized(info.constant)
        c.getter = try e.pathAccessor(d, subs, root: root, value: t, isSetter: false, owner, sig, isInlinable: isInlinable)
        if isMutable { c.setter = try e.pathAccessor(d, subs, root: root, value: t, isSetter: true, owner, sig, isInlinable: isInlinable) }
        return c
    }

    // MARK: Its functions

    func emitPathAccessor(_ d: SwlDecl, _ subs: [SwlType], root: SwlType, value t: SwlType, isSetter: Bool) throws(SgnError) {
        try makeEntry()
        try emitResultParameters()
        let first = try nextParameter(), base = isSetter ? try nextParameter() : first
        try scope { () throws(SgnError) in
            var value: SgnValue?
            if isSetter { value = try self.natural(try self.copied(first), t) }
            let isPlace = isSetter && self.e.isSetterMutating(d)
            let parent = d.parent?.selfNominal, isClass = parent?.kind == .class
            var from = SgnValue(base, isLValue: true), type = root
            if !isPlace {
                from = try self.natural(try self.copied(base), root)
                // Of a class above the one that has it.
                if isClass, let parent, self.types.kind(root) == .nominal, self.types.payload(root) != parent.id {
                    guard let up = self.e.superclass(of: root, parent) else { throw self.unsupported("a key path to a property of another class") }
                    type = up
                    from = try self.upcast(from, self.lowered(up))
                }
            }
            let kind: SgnAccessKind = isSetter ? .write : .ownedObject
            let use = SgnAccessorUse(storage: d, strategy: self.strategy(d, isDirect: false, kind), subs: subs, isSuper: false, indices: [], baseType: type, type: t)
            let l = self.continuing(from, use, use.strategy, kind)
            if isSetter { return try self.assign(.value(try self.rvalue(t, value!)), l) }
            try self.evaluation { () throws(SgnError) in
                let r = try self.converted(try self.single(try self.load(l, .none)), self.returnAddresses[0].bridged.getType().getObjectType())
                try self.initialize(self.returnAddresses[0], try self.plusOne(r), isInit: true)
            }
        }
        try emitReturn(value: try emptyTuple())
    }
    /// ManagedValue::copy
    private func copied(_ v: Value) throws(SgnError) -> SgnValue {
        if isTrivial(v) { return SgnValue(v) }
        guard v.bridged.getType().isAddress() else { return managed(try copy(v)) }
        let to = try temporary(v.bridged.getType())
        try copyAddr(v, to, take: false, initialize: true)
        return SgnValue(to, push(.destroy(to)))
    }

    // MARK: Using one

    /// visitKeyPathApplicationExpr, for places.
    func pathPlace(_ id: Int32, _ kind: SgnAccessKind) throws(SgnError) -> SgnLValue {
        let from = body.child(id, 0), path = body.child(id, 1), pt = type(path), t = objectType(type(id))
        guard let k = e.keyPathKind(pt), k >= 2 else { throw unsupported("a key path without the type of its value", id) }
        let isLent: Bool
        switch kind {
        case .ownedObject, .ownedAddress, .ignoredRead, .write: isLent = false
        default: isLent = true
        }
        // A value is held until the end, not lent.
        var l: SgnLValue
        if types.kind(type(from)) == .lvalue || body[from].kind == .inoutRef { l = try lvalue(from, kind.isRead || k == 4 ? .borrowedAddress : .readWrite) } else if [.memberRef, .subscriptRef].contains(body[stripped(from)].kind), isMoveOnly(type(body.child(stripped(from), 0))) {
            // A member of a noncopyable value is read when it is needed.
            l = try lvalue(stripped(from), .borrowedObject)
        } else {
            l = SgnLValue(parts: [.value(try single(try emit(from, .none)), enforcement: -1, isRValue: true)], kind: kind, type: type(from))
        }
        let v = try single(try emit(path, .none)), isValue = l.kind == .borrowedObject
        l.parts.append(.path(SgnPathUse(isValue: isValue, path: v, type: pt, root: types.typeOperand(pt, 0), value: types.typeOperand(pt, 1), kind: k, isLent: isLent)))
        l.kind = kind; l.type = t
        return l
    }
    /// makeBaseConsumableMaterializedRValue
    private func room(_ base: SgnValue) throws(SgnError) -> SgnValue {
        guard let v = base.value else { throw error("internal error: a key path of nothing") }
        if base.isAddress, !base.isLValue, base.hasCleanup || isTrivial(v) { return base }
        let to = try temporary(v.bridged.getType().getObjectType())
        if base.isAddress { try copyAddr(v, to, take: false, initialize: true) }
        else { try store(base.hasCleanup ? try forward(base) : try copy(v), to) }
        return SgnValue(to, isTrivial(v) ? .none : push(.destroy(to)))
    }
    /// PhysicalKeyPathApplicationComponent: `_read` and `_modify` of KeyPath's own subscripts.
    func lend(_ u: SgnPathUse, _ base: SgnValue, _ l: SgnLValue) throws(SgnError) -> SgnValue {
        let isRead = l.kind.isRead
        let (owner, label): (String, String) = isRead ? ("KeyPath", "_borrowedProjection") : u.kind == 4 ? ("ReferenceWritableKeyPath", "_referenceMutableProjection") : ("WritableKeyPath", "_mutableProjection")
        guard isRead || u.kind > 2, let nominal = sema.known(owner),
              let d = sema.members(named: sema.names.`subscript`, of: nominal).first(where: { sema.params(of: $0).first.map { types.text($0.label) == label } ?? false }),
              let a = d.accessors.first(where: { $0.accessorKind == (isRead ? .read : .modify) }) else { throw error("the standard library can't lend what a key path leads to") }
        let c = try plain(a, [u.root, u.value]), general = types.nominal(nominal, [u.root, u.value])
        let path = isRead && u.kind > 2 ? try upcast(u.path, lowered(general)) : u.path
        let me = isRead || u.kind == 4 ? try room(base) : SgnValue(base.value!)
        let held = path.hasCleanup ? path : SgnValue(path.value!)
        let (yields, end) = try beginApply(c, [me, held])
        accesses.append(SgnAccess(cleanup: end, place: location))
        guard yields.count == 1, yields[0].type.getObjectType() == lowered(l.type) else { throw unsupported("lending a function that a key path leads to") }
        return yields[0]
    }
    func get(_ u: SgnPathUse, _ base: SgnValue, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        var path = u.path
        guard let general = sema.known("KeyPath") else { throw error("the standard library has no KeyPath") }
        let readable = types.nominal(general, [u.root, u.value])
        if u.kind > 2 { path = try upcast(path, lowered(readable)) }
        let c = try plain(library("_getAtKeyPath"), [u.root, u.value])
        return try call(c, nil, [.value(SgnRValue(u.root, try room(base))), .value(SgnRValue(readable, path))], u.value, want, functionFirst: true)
    }
    func set(_ u: SgnPathUse, _ value: SgnArg, _ base: SgnValue) throws(SgnError) {
        let isReference = u.kind == 4
        let c = try plain(library(isReference ? "_setAtReferenceWritableKeyPath" : "_setAtWritableKeyPath"), [u.root, u.value])
        let me = isReference ? SgnArg.value(SgnRValue(u.root, try room(base)))
            : .place(SgnLValue(parts: [.value(base, enforcement: -1, isRValue: false)], kind: .readWrite, type: u.root))
        let inside = BridgedType(environment(ast.lower(e.type(u.value), opaquePattern: true)))
        var given: SgnValue
        if case .node = value {
            let to = try temporaryInit(inside)
            try emit(value, original: to)
            given = to.managed
        } else {
            given = try argument(value, inside.getAddressType(), .Indirect_In)
            if !given.isAddress || !given.hasCleanup && !isTrivial(given.type) {
                let to = try temporaryInit(inside)
                if given.isAddress { try copyAddr(given.value!, to.to, take: false, initialize: true) } else { try store(try forward(try plusOne(given)), to.to) }
                try to.finish(self)
                given = to.managed
            }
        }
        _ = try call(c, nil, [me, .value(SgnRValue(u.type, u.path)), .value(SgnRValue(u.value, given))], .void, .none, functionFirst: true)
    }
}
