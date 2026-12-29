// Places: how a variable, property or subscript is reached, read and written.
// SELF_HOST_ROADMAP.md SH9.
//
// After Swift's lib/SILGen/SILGenLValue.cpp and the access strategies of lib/AST/Decl.cpp
// (Apache License 2.0 with Runtime Library Exception; swift.org). A place is a path of
// parts that nothing is made for until it is used, so that `a[i].b += f()` evaluates
// `i`, then `f()`, and only then starts to change `a`.

/// What a place is wanted for (SGFAccessKind).
enum SgnAccessKind: UInt8 {
    case ignoredRead, borrowedAddress, borrowedObject, ownedAddress, ownedObject, write, addressConsume, objectConsume, readWrite
    var isRead: Bool { rawValue <= SgnAccessKind.ownedObject.rawValue }
    var isConsume: Bool { self == .addressConsume || self == .objectConsume }
}

/// AccessStrategy.
indirect enum SgnStrategy {
    case storage
    case accessor(SwlAccessorKind, isDirect: Bool)
    /// Read into a temporary, written back afterwards.
    case materialize(read: SgnStrategy, write: SgnStrategy)
}

/// A property or subscript that is used through its accessors.
struct SgnAccessorUse {
    var storage: SwlDecl
    var strategy: SgnStrategy
    var subs: [SwlType]
    var isSuper: Bool
    var indices: [SgnArg]
    var baseType: SwlType
    var type: SwlType
}

enum SgnPart {
    /// The start of a path. `enforcement` of its begin_access, -1 without one.
    case value(SgnValue, enforcement: Int, isRValue: Bool)
    case structField(SwlDecl)
    case classField(SwlDecl)
    case tupleElement(Int)
    case forceValue(isObject: Bool, Int32)
    case accessor(SgnAccessorUse)
    /// `weak` and `unowned` storage as the value it refers to.
    case ownership(SwlType)
    /// A borrowed value from an address.
    case borrow
    /// What is in an existential: its opened type.
    case opened(SwlType, isObject: Bool)
    /// What a key path leads to.
    case path(SgnPathUse)
    /// A function in memory as one of another abstraction, whose lowered type this is.
    case translated(BridgedType)

    var isPhysical: Bool {
        switch self {
        case .accessor(let u):
            if case .accessor(let k, _) = u.strategy { return k != .get && k != .set }
            return false
        case .path(let u): return u.isLent
        case .ownership, .translated: return false
        case .forceValue(let isObject, _): return !isObject
        case .opened(_, let isObject): return !isObject
        default: return true
        }
    }
}

struct SgnLValue {
    var parts: [SgnPart]
    var kind: SgnAccessKind
    /// The formal type of the value.
    var type: SwlType
    /// Where the source says what happens with it, if that is known.
    var position: Int32 = -1
    /// Where an access to it begins, as an argument.
    var place: Int32 = -1
    /// Of a property that is a function: its lowered type in memory, which may be more
    /// abstract than the value's own.
    var stored: BridgedType?
}

extension SgnFunction {
    // MARK: Strategies

    /// The formal type of a node, in terms of this function's parameters.
    func type(_ id: Int32) -> SwlType { mapped(body[id].type) }
    func mapped(_ t: SwlType) -> SwlType {
        guard let m = bodyMap, !t.isNone else { return e.expanded(t) }
        return e.expanded(sema.substitute(t, m.params, m.arguments))
    }
    func arguments(_ id: Int32) -> [SwlType] { e.arguments(mapped(body[id].subs)) }
    func objectType(_ t: SwlType) -> SwlType { types.kind(t) == .lvalue ? types.typeOperand(t, 0) : t }
    /// Through nodes that change nothing.
    func stripped(_ id: Int32) -> Int32 {
        var at = id
        while true {
            switch body[at].kind {
            case .paren, .unsafeExpr, .tryExpr: at = body.child(at, 0)
            case .dotSelf where types.kind(type(at)) == .lvalue: at = body.child(at, 0)
            case .coerce where body[body.child(at, 0)].type == body[at].type: at = body.child(at, 0)
            default: return at
            }
        }
    }

    /// Whether a subclass or a conforming type may have its own (isPolymorphic).
    func isPolymorphic(_ d: SwlDecl) -> Bool {
        guard let parent = d.parent else { return false }
        if parent.kind == .protocol { return true }
        guard parent.kind == .class else { return false }
        return !isFinal(d)
    }
    func isFinal(_ d: SwlDecl) -> Bool {
        guard let parent = d.parent, parent.kind == .class else { return true }
        if d.modifiers.contains(.final) || parent.modifiers.contains(.final) { return true }
        if d.modifiers.contains(.static), !d.modifiers.contains(.class) { return true }
        if d.kind == .variable, d.modifiers.contains(.let) { return true }
        if d.kind == .accessor, let s = d.storage { return isFinal(s) }
        // Embedded Swift has no table entries for them (mustBeStaticallyDispatchedInEmbedded).
        return d.kind != .initializer && !d.genericParams.isEmpty
    }

    /// In an accessor that is there for a protocol alone, which calls the property's getter as
    /// others do.
    private func isReadForProtocol(_ d: SwlDecl) -> Bool {
        info.constant.kind == .function && info.constant.decl >= 0 && e.isOnlyForProtocol(e.decl(info.constant)) && !sema.isStored(d)
    }
    func strategy(_ d: SwlDecl, isDirect: Bool, _ kind: SgnAccessKind) -> SgnStrategy {
        let s = sema.storage(of: d)
        let isStored = s.read == .stored
        if isDirect, isStored || d.modifiers.contains(.lazy) { return .storage }
        if d.id == superStorage { return .accessor(kind.isRead ? .get : kind == .write ? .set : .modify, isDirect: true) }
        if isPolymorphic(d), !isDirect, d.id != ownStorage || isReadForProtocol(d) { return opaque(d, s, kind) }
        func read() -> SgnStrategy {
            switch s.read {
            case .stored: return .storage
            case .getter, .inherited: return .accessor(.get, isDirect: true)
            case .read: return .accessor(.read, isDirect: true)
            case .yieldingBorrow: return .accessor(.yieldingBorrow, isDirect: true)
            case .address: return .accessor(.unsafeAddress, isDirect: true)
            case .borrow: return .accessor(.borrow, isDirect: true)
            }
        }
        func write() -> SgnStrategy {
            switch s.write {
            case .immutable, .stored: return .storage
            case .setter, .storedWithObservers, .inheritedWithObservers: return .accessor(.set, isDirect: true)
            case .modify: return .accessor(.modify, isDirect: true)
            case .yieldingMutate: return .accessor(.yieldingMutate, isDirect: true)
            case .address: return .accessor(.unsafeMutableAddress, isDirect: true)
            case .mutate: return .accessor(.mutate, isDirect: true)
            }
        }
        if kind.isRead { return read() }
        if kind == .write { return write() }
        // getReadWriteImpl
        for k in [SwlAccessorKind.modify, .yieldingMutate, .unsafeMutableAddress, .mutate] where d.accessors.contains(where: { $0.accessorKind == k }) {
            return .accessor(k, isDirect: true)
        }
        if isStored, s.write == .stored || s.write == .immutable { return .storage }
        if s.write == .storedWithObservers || s.write == .inheritedWithObservers, e.hasSimpleDidSet(d), d.isInTypeContext { return .accessor(.modify, isDirect: true) }
        return .materialize(read: read(), write: write())
    }
    private func opaque(_ d: SwlDecl, _ s: SwlStorage, _ kind: SgnAccessKind) -> SgnStrategy {
        let read = SgnStrategy.accessor(e.opaqueRead(d), isDirect: false)
        if kind.isRead { return read }
        if kind == .write {
            if d.parent?.kind == .protocol, !d.accessors.contains(where: { $0.accessorKind == .set }) {
                if d.accessors.contains(where: { $0.accessorKind == .yieldingMutate }) { return .accessor(.yieldingMutate, isDirect: false) }
                if d.accessors.contains(where: { $0.accessorKind == .mutate }) { return .accessor(.mutate, isDirect: false) }
            }
            return .accessor(.set, isDirect: false)
        }
        if e.requiresModify(d) { return .accessor(d.accessors.contains { $0.accessorKind == .yieldingMutate } ? .yieldingMutate : .modify, isDirect: false) }
        return .materialize(read: read, write: .accessor(.set, isDirect: false))
    }

    /// How the thing it is a member of is used (getBaseAccessKind).
    func baseKind(_ d: SwlDecl, _ s: SgnStrategy, _ kind: SgnAccessKind, _ baseType: SwlType, isBorrow: Bool) -> SgnAccessKind {
        switch s {
        case .storage: return kind == .write ? .readWrite : kind
        case .materialize(let r, let w):
            let write = baseKind(d, w, .write, baseType, isBorrow: false)
            if write == .readWrite { return write }
            let read = baseKind(d, r, .ownedAddress, baseType, isBorrow: false)
            if read == write { return read }
            return read.isRead && write.isRead ? .ownedObject : .readWrite
        case .accessor(let k, _):
            let a = e.accessor(d, k)
            _ = sema.params(of: a)
            if a.selfFlags.contains(.inout) { return .readWrite }
            let isIndirect = isSelfIndirect(a)
            if a.isStatic || a.selfFlags.contains(.owned) || !(isBorrow || isMoveOnly(baseType)) { return isIndirect ? .ownedAddress : .ownedObject }
            return isIndirect ? .borrowedAddress : .borrowedObject
        }
    }
    func isSelfIndirect(_ d: SwlDecl) -> Bool {
        let i = e.info(e.constant(.function, d))
        guard i.shape.me != nil, let last = i.type.node.function!.parameters.last(where: { _ in true }) else { return false }
        return nsilIsIndirect(last.convention, true)
    }
    /// Whether it reads a `consuming` or `borrowing` parameter of a copyable type.
    func isOfWrapped(_ id: Int32) -> Bool {
        var at = stripped(id)
        while body[at].kind == .load { at = stripped(body.child(at, 0)) }
        guard body[at].kind == .declRef, let v = variables[body[at].decl] else { return false }
        return isWrapped(v.value)
    }
    func isMoveOnly(_ t: SwlType) -> Bool { !t.isNone && lowered(t).isMoveOnly() }

    // MARK: Making places

    /// `at`: the offset that a failing `!` in it reports, if not its own.
    func lvalue(_ id: Int32, _ kind: SgnAccessKind, at: Int32) throws(SgnError) -> SgnLValue {
        var l = try lvalue(id, kind)
        l.position = at
        return l
    }
    func lvalue(_ id: Int32, _ kind: SgnAccessKind) throws(SgnError) -> SgnLValue {
        depth += 1
        defer { depth -= 1 }
        if isTooDeep { throw error("expression nested too deeply", id) }
        try checkType(id)
        let node = body[id]
        switch node.kind {
        case .paren, .inoutRef, .load, .unsafeExpr, .tryExpr, .borrow: return try lvalue(body.child(id, 0), kind)
        case .dotSelf where types.kind(type(id)) == .lvalue: return try lvalue(body.child(id, 0), kind)
        case .declRef: return try variable(sema.decls[Int(node.decl)], arguments(id), kind, objectType(type(id)), isDirect: node.flags.contains(.direct))
        case .memberRef: return try member(id, kind)
        case .subscriptRef: return try member(id, kind)
        case .tupleElement:
            var l = try base(body.child(id, 0), kind == .write ? .readWrite : kind)
            l.parts.append(.tupleElement(Int(node.value)))
            l.stored = l.stored.flatMap { $0.sgnIsTuple ? $0.getTupleElementType(Int(node.value)).getObjectType() : nil }
            l.type = objectType(type(id)); l.kind = kind
            return l
        case .forceValue:
            var c = body.child(id, 0), l: SgnLValue
            if kind == .borrowedAddress || kind == .borrowedObject {
                if body[stripped(c)].kind == .load { c = body.child(stripped(c), 0) }
                l = isMoveOnly(objectType(type(c))) ? try base(c, kind) : try lvalue(c, kind)
            } else { l = try lvalue(c, kind == .write ? .readWrite : kind) }
            let isObject = kind != .readWrite && kind != .write && !(l.parts.last?.isPhysical ?? true)
            l.parts.append(.forceValue(isObject: isObject, id))
            l.stored = l.stored.flatMap { $0.ast.isOptional() ? $0.getEnumCasePayload(someIndex, fb).getObjectType() : nil }
            l.type = objectType(type(id)); l.kind = kind
            return l
        case .bindOptional:
            let c = body.child(id, 0)
            // The place of the payload, once it is known to be there.
            var whole: SgnValue
            if isMoveOnly(objectType(type(c))), kind == .borrowedAddress || kind == .borrowedObject {
                // What can't be copied is held as it is until the end of the chain.
                var l = try base(c, kind)
                l.position = body[id].end
                whole = try borrowedValue(l)
                if let a = whole.value, whole.isAddress {
                    whole = SgnValue(try enterAccess(a, kind, 1, isAlone: true))
                    if isLoadable(a) { whole = SgnValue(try loadBorrow(whole.value!)); access(.endBorrow(whole.value!)) }
                } else if let a = whole.value {
                    whole = SgnValue(try beginBorrow(a))
                    whole.value!.definingInstruction?.flags[NsilBit.isFixed] = true
                    access(.endBorrow(whole.value!))
                }
            } else if isMoveOnly(objectType(type(c))), kind.isConsume {
                whole = try addressOf(try lvalue(c, .addressConsume, at: body[id].end))
                whole = SgnValue(try enterAccess(whole.value!, .addressConsume, 1, isAlone: true))
                whole = SgnValue(whole.value!, push(.destroy(whole.value!)))
            } else { whole = try addressOf(try lvalue(c, kind.isRead ? .borrowedAddress : .readWrite, at: body[id].end)) }
            guard let a = whole.value, let failure = optionalDests.last else { throw error("internal error: `?` outside of a chain", id) }
            let has = try isSome(a), some = makeBlock()
            try condBranch(has, some, try block(for: failure))
            block = some
            if kind.isConsume { try forward(whole.cleanup) }
            let payload = try enumPayload(whole.isAddress ? .uncheckedInPlaceEnumDataAddrInst : .uncheckedEnumDataInst, a, someIndex)
            return SgnLValue(parts: [.value(SgnValue(payload, isLValue: whole.isAddress), enforcement: -1, isRValue: !whole.isAddress)], kind: kind, type: objectType(type(id)))
        case .dotSyntaxBaseIgnored:
            try ignored(body.child(id, 0))
            return try lvalue(body.child(id, 1), kind)
        case .openedValue:
            if let from = openedPlaces[id] {
                var l = try lvalue(from, kind)
                l.type = objectType(type(id)); l.kind = kind
                l.parts.append(.opened(l.type, isObject: lowered(objectType(type(from))).ast.isClassExistential() || types.kind(l.type) == .metatype))
                return l
            }
            guard let v = opaqueValues[id] else { throw error("internal error: an opened value without its existential", id) }
            return SgnLValue(parts: [.value(v, enforcement: -1, isRValue: !v.isLValue)], kind: kind, type: objectType(type(id)))
        case .keyPathApplication: return try pathPlace(id, kind)
        case .openExistential: return try opening(id) { (x) throws(SgnError) in try self.lvalue(x, kind) }
        default: throw unsupported("this expression as a place (\(node.kind.rawValue))", id)
        }
    }

    /// What a member is looked up in: a place, or a value that is evaluated now (visitRec).
    /// `isLent`: of a member that isn't copied (SILGenBorrowedBaseVisitor).
    func base(_ id: Int32, _ kind: SgnAccessKind, isField: Bool = false, isLent: Bool = false) throws(SgnError) -> SgnLValue {
        let node = body[id], t = node.type
        if types.kind(t) == .lvalue || node.kind == .inoutRef { return try lvalue(id, kind) }
        let s = stripped(id), n = body[s]
        // Of a tuple that got its value late only the part is loaded.
        if n.kind == .load, types.kind(t) == .tuple || isField && body[stripped(body.child(s, 0))].kind == .tupleElement, isLateLet(s) { return try lvalue(body.child(s, 0), kind) }
        if isField, n.kind == .tupleElement, isLateLet(body.child(s, 0)) { return try lvalue(s, kind) }
        // A member of a noncopyable value isn't copied either.
        let isPart = (n.kind == .memberRef || n.kind == .subscriptRef) && isMoveOnly(type(body.child(s, 0)))
        if isMoveOnly(t) || returnPlace != 0 || isPart || isLent && n.kind == .load || n.kind == .load && isOfWrapped(s) {
            // Noncopyable values stay where they are.
            let lent = returnPlace == 2 ? SgnAccessKind.borrowedAddress : .borrowedObject
            switch n.kind {
            case .memberRef where !isMoveOnly(t) && returnPlace == 0, .subscriptRef where !isMoveOnly(t) && returnPlace == 0: return try member(s, lent, isLent: true)
            case .load:
                var l = try lvalue(body.child(s, 0), .borrowedAddress)
                l.parts.append(.borrow)
                l.kind = .borrowedObject
                return l
            case .memberRef, .subscriptRef: return try member(s, lent, isLent: true)
            case .declRef where returnPlace == 2: return try lvalue(s, lent)
            case .declRef where sema.decls[Int(n.decl)].kind == .variable:
                if isMutable(sema.decls[Int(n.decl)]) { return try lvalue(s, .borrowedAddress) }
                // Lent until the end of the scope around (emitImmediateBaseValue).
                let l = try lvalue(s, .borrowedObject)
                let v = try project(l.parts[0], nil, l)
                guard let a = v.value else { return l }
                let b: Value
                if v.isAddress {
                    // Marked once, not again when it is used.
                    if !isLoadable(a) { return l.parts.count == 1 && a is MarkUnresolvedNonCopyableValueInst ? SgnLValue(parts: [.value(v, enforcement: -1, isRValue: false)], kind: .borrowedObject, type: l.type) : l }
                    b = try loadBorrow(a)
                } else if a.bridged.getOwnership() == .Owned { b = try beginBorrow(a) } else { return l }
                push(.endBorrow(b))
                return SgnLValue(parts: [.value(SgnValue(returnPlace == 1 ? checkedCopySource(b) : b), enforcement: -1, isRValue: true)], kind: .borrowedObject, type: mapped(t))
            default: break
            }
        }
        var want = SgnWant.none
        if n.kind == .declRef, let d = Optional(sema.decls[Int(n.decl)]), d.kind == .variable, d.modifiers.contains(.let) || d.isParameter {
            want = .guaranteed
        } else if isIndirectSelf(mapped(t)) { want = .guaranteed }
        let v = try single(try emit(id, want))
        return SgnLValue(parts: [.value(try formal(v), enforcement: -1, isRValue: true)], kind: kind, type: mapped(t))
    }
    /// isIndirectPlusZeroSelfParameter
    private func isIndirectSelf(_ t: SwlType) -> Bool {
        !isLoadable(lowered(t)) && (types.kind(t) == .existential || types.isTypeParameter(t) || [.opened, .opaque, .member].contains(types.kind(t)))
    }
    /// `var v: T` in a type with `T: ~Copyable`, whatever T is here.
    private func isNoncopyableAsDeclared(_ d: SwlDecl) -> Bool {
        guard let t = d.type, types.kind(t) != .nominal || types.operandCount(t) > 0, let copyable = sema.known(sema.names.Copyable) else { return false }
        return !sema.satisfies(t, copyable, sema.signature(of: d))
    }
    /// The value for as long as the access lasts (emitFormalAccessManagedRValueWithCleanup).
    func formal(_ v: SgnValue) throws(SgnError) -> SgnValue {
        guard v.hasCleanup, let value = v.value else { return v }
        try forward(v.cleanup)
        return SgnValue(value, access(.destroy(value)))
    }

    /// Whether a local variable is used by way of its accessors: `lazy`, and writes to one with
    /// observers. Its own accessors use the storage.
    func isThroughAccessor(_ d: SwlDecl, _ kind: SgnAccessKind) -> Bool {
        e.hasLocalAccessors(d) && owner.storage !== d && (!kind.isRead || e.isLocalLazy(d))
    }
    func variable(_ d: SwlDecl, _ subs: [SwlType], _ kind: SgnAccessKind, _ t: SwlType, isDirect: Bool) throws(SgnError) -> SgnLValue {
        let s = variables[d.id] != nil && !isThroughAccessor(d, kind) ? .storage : strategy(d, isDirect: isDirect, kind)
        guard case .storage = s else {
            let u = SgnAccessorUse(storage: d, strategy: s, subs: subs, isSuper: false, indices: [], baseType: .none, type: t)
            return SgnLValue(parts: [.accessor(u)], kind: kind, type: t)
        }
        var out = SgnLValue(parts: [], kind: kind, type: t)
        if let at = variables[d.id] {
            if !at.value.bridged.getType().isAddress() {
                out.parts = [.value(SgnValue(at.value), enforcement: -1, isRValue: true)]
                if at.value.bridged.getType().ast.node.kind.isReference { out.parts.append(.ownership(t)) } else { out.parts.append(.borrow) }
                return out
            }
            out.parts = [.value(SgnValue(at.value, isLValue: true), enforcement: isMutable(d) && (!isDirect || e.hasLocalAccessors(d) && !(kind.isRead && e.isLocalLazy(d))) && returnPlace == 0 && !(kind.isRead && isDerivedEquality) ? at.enforcement : -1, isRValue: false)]
        } else {
            guard d.parent?.kind == .module || d.isStatic else { throw error("internal error: \(types.text(d.name)) isn't known here") }
            out.parts = [.value(SgnValue(try globalAddress(d), isLValue: true), enforcement: isMutable(d) && isMoveOnly(t) ? 3 : -1, isRValue: false)]
        }
        if case .value(let v, _, _) = out.parts[0], v.type.ast.node.kind.isReference { out.parts.append(.ownership(t)) }
        return out
    }
    /// Whether what is stored as `x` is a function or a metatype in another form than `t`'s own.
    private func isAbstracted(_ t: SwlType, _ x: BridgedType) -> Bool {
        (isFunction(t) && x.ast.isLoweredFunction() || types.kind(t) == .metatype) && x.getObjectType() != lowered(t).getObjectType()
    }
    /// Whether it is a function, maybe in an optional.
    private func isFunction(_ t: SwlType) -> Bool {
        var t = t, steps = 0
        while let x = object(t), steps < 100 { t = x; steps += 1 }
        return types.kind(t) == .function
    }
    func isMutable(_ d: SwlDecl) -> Bool {
        if d.isParameter || d === selfDecl, let at = variables[d.id], at.box != nil, at.value.bridged.getType().isMoveOnly() { return at.enforcement >= 0 }
        if d.modifiers.contains(.let) { return false }
        if let at = variables[d.id], at.isHeldCapture { return true }
        return !d.isParameter || !(variables[d.id].map { $0.box == nil && $0.enforcement == 0 && !d.selfFlags.contains(.inout) && !isInOut(d) } ?? true)
    }

    private func member(_ id: Int32, _ kind: SgnAccessKind, isLent: Bool = false) throws(SgnError) -> SgnLValue {
        let node = body[id], d = sema.decls[Int(node.decl)], children = body.children(id)
        let t = objectType(type(id)), baseType = objectType(type(children[0]))
        let s = strategy(d, isDirect: node.flags.contains(.direct), kind), subs = arguments(id)
        if case .storage = s, d.isStatic {
            try ignored(children[0], isMetatype: true)
            return try variable(d, subs, kind, t, isDirect: true)
        }
        let up = baseKind(d, s, kind, baseType, isBorrow: isMoveOnly(t) || isMoveOnly(baseType) || isOfWrapped(children[0]))
        var isField = d.parent?.selfNominal?.kind != .class
        if case .accessor = s { isField = false }
        if case .materialize = s { isField = false }
        // What it lends may point into the base.
        if case .accessor = s, !isMoveOnly(baseType), !escapes(t), isPointedInto(baseType), up.isRead, let a = try addressable(children[0]) {
            var u = SgnAccessorUse(storage: d, strategy: s, subs: subs, isSuper: false, indices: [], baseType: baseType, type: t)
            u.indices = try indices(children.dropFirst(), d, subs)
            return SgnLValue(parts: [.value(a, enforcement: -1, isRValue: true), .accessor(u)], kind: kind, type: t)
        }
        var l = try base(children[0], up, isField: isField, isLent: isLent)
        l.kind = kind; l.type = t; l.stored = nil
        switch s {
        case .storage:
            let isClass = d.parent?.selfNominal?.kind == .class
            l.parts.append(isClass ? .classField(d) : .structField(d))
            if kind == .write || kind == .readWrite, let i = e.fieldIndex(d) { l.stored = lowered(baseType).getFieldType(i + (isClass ? inheritedFields(d) : 0), fb, false).getObjectType() }
            if sema.referenceType(of: d) != sema.valueType(of: d) { l.stored = nil; l.parts.append(.ownership(t)) }
        default:
            let indices = try indices(children.dropFirst(), d, subs)
            l.parts.append(.accessor(SgnAccessorUse(storage: d, strategy: s, subs: subs, isSuper: node.flags.contains(.viaSuper), indices: indices, baseType: baseType, type: t)))
            if kind == .write || kind == .readWrite, case .accessor(let k, _) = s, k != .set { l.stored = yielded(d, t) }
        }
        return l
    }
    /// What a place has that an accessor yields: a generic parameter's is as abstract as can be.
    private func yielded(_ d: SwlDecl, _ t: SwlType) -> BridgedType? {
        var own = sema.valueType(of: d), steps = 0
        while let x = object(own), steps < 100 { own = x; steps += 1 }
        guard types.kind(own) == .param || types.kind(own) == .member else { return nil }
        return BridgedType(environment(ast.lower(e.type(t), opaquePattern: true)))
    }
    /// A subscript's arguments are evaluated once, before the access.
    private func indices(_ list: ArraySlice<Int32>, _ d: SwlDecl, _ subs: [SwlType]) throws(SgnError) -> [SgnArg] {
        var out: [SgnArg] = []
        for (i, c) in list.enumerated() { out.append(try index(c, d, i, subs)) }
        // Default arguments come after the others, but before what is assigned.
        for (i, c) in list.enumerated() where body[c].kind == .defaultArgument { out[i] = .value(try emit(c, .none)) }
        return out
    }
    private func index(_ id: Int32, _ d: SwlDecl, _ i: Int, _ subs: [SwlType]) throws(SgnError) -> SgnArg {
        let k = body[id].kind
        if k == .defaultArgument { return .node(id) }
        // A closure needs the parameter's own type.
        let p = sema.params(of: d)[i]
        if p.flags.contains(.inout) { return .node(id) }
        let own = lowered(type(id))
        return .value(try emit(id, isLoadable(own) && isTrivial(own) ? .guaranteed : .none))
    }

    // MARK: Projecting

    func enterAccess(_ a: Value, _ kind: SgnAccessKind, _ enforcement: Int, isAlone: Bool = false) throws(SgnError) -> Value {
        let b = try beginAccess(a, kind.isRead ? 1 : kind.isConsume ? 3 : 2, enforcement, noNestedConflict: isAlone)
        access(.endAccess(b))
        return b
    }
    /// `self` in the arguments of `super.init`: its place is empty meanwhile
    /// (emitFormalEvaluationRValueForSelfInDelegationInit).
    func givenSelf(_ place: Value) throws(SgnError) -> Value? {
        guard initSelfState == 3, let given = delegatedSelf?.value, let me = selfDecl, variables[me.id].map({ $0.value === place }) == true else { return nil }
        let lent = try beginBorrow(given)
        access(.endBorrow(lent))
        return try simple(.uncheckedRefCastInst, [lent], place.bridged.getType().getObjectType())
    }
    private func marked(_ a: Value, _ kind: SgnAccessKind) throws(SgnError) -> Value {
        a.bridged.getType().isMoveOnly() ? try markUnresolved(a, kind.isRead ? 2 : 3) : a
    }

    func project(_ p: SgnPart, _ base: SgnValue?, _ l: SgnLValue) throws(SgnError) -> SgnValue {
        if case .accessor = p { return try step { () throws(SgnError) in try projectOnce(p, base, l) } }
        return try projectOnce(p, base, l)
    }
    private func projectOnce(_ p: SgnPart, _ base: SgnValue?, _ l: SgnLValue) throws(SgnError) -> SgnValue {
        switch p {
        case .value(let v, let enforcement, _):
            guard let a = v.value else { return v }
            if v.isAddress, a.bridged.getType().isMoveOnly(), a is ProjectBoxInst || a is GlobalAddrInst || a is PointerToAddressInst || a is CopyableToMoveOnlyWrapperAddrInst {
                let b = enforcement >= 0 ? try enterAccess(a, l.kind, enforcement) : a
                return SgnValue(try marked(b, l.kind), isLValue: !l.kind.isRead)
            }
            return enforcement < 0 ? v : SgnValue(try enterAccess(a, l.kind, enforcement), isLValue: !l.kind.isRead)
        case .structField(let d):
            guard let base, let v = base.value, let i = e.fieldIndex(d) else { throw error("internal error: no such field") }
            if v.bridged.getType().isAddress() { return SgnValue(try structElementAddr(try unwrapped(v), i), isLValue: !l.kind.isRead) }
            return SgnValue(try structExtract(try borrowed(base).value!, i))
        case .classField(let d):
            guard let base, let v = base.value else { throw error("internal error: a field of nothing") }
            let object: SgnValue
            if v.bridged.getType().isAddress() {
                if let given = try givenSelf(v) { object = SgnValue(given) } else {
                    let b = try loadBorrow(v)
                    access(.endBorrow(b))
                    object = SgnValue(b)
                }
            } else { object = try borrowed(base) }
            var a = try refElementAddr(object.value!, d)
            if !d.modifiers.contains(.let) {
                if e.has(d, "exclusivity"), e.argument(e.attribute(d, "exclusivity")!) == "checked" { a = try enterAccess(a, l.kind, 2) }
                else if a.bridged.getType().isMoveOnly() || isNoncopyableAsDeclared(d) { a = try enterAccess(a, l.kind, 3) }
            }
            return SgnValue(try marked(a, l.kind), isLValue: !l.kind.isRead)
        case .tupleElement(let i):
            guard let base, let v = base.value else { throw error("internal error: an element of nothing") }
            if v.bridged.getType().isAddress() { return SgnValue(try tupleElementAddr(try unwrapped(v), i), isLValue: !l.kind.isRead) }
            return SgnValue(try single(builder().createTupleExtract(try scopeBorrowed(base).value!.bridged, i)))
        case .forceValue(_, let id):
            guard let base else { throw error("internal error: `!` of nothing") }
            return try forced(base, isLValue: !l.kind.isRead, at: id, position: l.position)
        case .borrow:
            guard let base, let v = base.value else { throw error("internal error: a borrow of nothing") }
            if !v.bridged.getType().isAddress() { return try borrowed(base) }
            if !isLoadable(v) { return base }
            if isTrivial(v) { return SgnValue(try load(v)) }
            let b = try single(builder().createLoadBorrow(v.bridged))
            b.definingInstruction?.flags[NsilBit.unchecked] = true
            access(.endBorrow(b))
            return SgnValue(b)
        case .accessor(let u):
            if case .accessor(let k, let isDirect) = u.strategy, k != .get, k != .set {
                let a = e.accessor(u.storage, k)
                let me = try accessorBase(base, u, a)
                let c = try accessorCallee(a, u, isDirect: isDirect, me)
                switch k {
                case .unsafeAddress, .unsafeMutableAddress:
                    let p = try single(try call(c, me.map { .value($0) }, u.indices, pointerType(k, u.type), .none))
                    return try address(ofPointer: p, me?.values.first?.value, u.type, l.kind)
                case .borrow, .mutate: return try callPlace(c, me.map { .value($0) }, u.indices)
                default:
                    let (yields, end) = try callCoroutine(c, me.map { .value($0) }, u.indices)
                    accesses.append(SgnAccess(cleanup: end, place: location))
                    guard yields.count == 1 else { throw unsupported("a coroutine that yields a tuple") }
                    let y = yields[0]
                    if y.isAddress || l.kind != .borrowedAddress && l.kind != .ownedAddress { return y }
                    var t = try temporary(y.type)
                    if y.type.isMoveOnly() { t = try markUnresolved(t, 2) }
                    if isTrivial(y.type) { try store(y.value!, t); return SgnValue(t) }
                    let b = try single(builder().createStoreBorrow(y.value!.bridged, t.bridged))
                    access(.endBorrow(b))
                    return SgnValue(b)
                }
            }
            return try materialized(p, base, l)
        case .path(let u) where u.isLent:
            guard let base else { throw error("internal error: a key path of nothing") }
            return try lend(u, base, l)
        case .ownership, .path, .translated: return try materialized(p, base, l)
        case .opened(let t, let isObject):
            guard let base else { throw error("internal error: an existential that is nowhere") }
            return isObject ? try materialized(p, base, l) : try open(base, t, isRead: l.kind.isRead)
        }
    }
    private func pointerType(_ k: SwlAccessorKind, _ t: SwlType) -> SwlType { e.pointer(k == .unsafeAddress ? "UnsafePointer" : "UnsafeMutablePointer", to: t) }

    private func address(ofPointer p: SgnValue, _ base: Value?, _ t: SwlType, _ kind: SgnAccessKind) throws(SgnError) -> SgnValue {
        let raw = try structExtract(p.value!, 0)
        let a = try single(builder().createPointerToAddress(raw.bridged, lowered(t).getAddressType(), true, false, 0))
        let held = try base.map { (o) throws(SgnError) in try single(builder().createMarkDependence(a.bridged, o.bridged, .Unresolved)) } ?? a
        let b = try enterAccess(held, kind.isConsume ? .readWrite : kind, 3)
        guard b.bridged.getType().isMoveOnly() else { return SgnValue(b, isLValue: true) }
        return SgnValue(try markUnresolved(b, kind.isRead ? 2 : 1), isLValue: true)
    }

    /// The part with copies of the indices of its own.
    private func cloned(_ p: SgnPart) throws(SgnError) -> SgnPart {
        guard case .accessor(var u) = p else { return p }
        for (i, x) in u.indices.enumerated() {
            guard case .value(var r) = x else { continue }
            for k in r.values.indices where r.values[k].hasCleanup { r.values[k] = try plusOne(SgnValue(r.values[k].value!)) }
            u.indices[i] = .value(r)
        }
        return .accessor(u)
    }

    /// The value in a temporary, written back when the access ends.
    private func materialized(_ p: SgnPart, _ base: SgnValue?, _ l: SgnLValue) throws(SgnError) -> SgnValue {
        // Only an address needs memory (LogicalPathComponent::projectForRead).
        if l.kind.isRead, l.kind != .ownedAddress, l.kind != .borrowedAddress { return try single(try get(p, base, l.type, .none)) }
        // The setter gets copies of the indices.
        let write = l.kind.isRead ? p : try cloned(p)
        var t = lowered(l.type)
        if case .translated(let own) = p { t = own }
        // The type of what is in an existential is only there once that is open.
        var v: SgnRValue?
        if case .opened = p { v = try plusOne(try get(p, base, l.type, .none)) }
        var to = try temporary(t)
        if t.isMoveOnly() { to = try markUnresolved(to, 1) }
        // Before what the value needs on its way, like temporaries of its own.
        let release = isTrivial(t) ? SgnCleanupHandle.none : access(.destroyAddr(to))
        if !isTrivial(t) { try set(release, .dormant) }
        if v == nil { v = try get(p, base, l.type, SgnWant(SgnAddressInit(to))) }
        if let v, !v.isInContext { try into(try plusOne(v), SgnAddressInit(to)) }
        if !isTrivial(t) { try set(release, .active) }
        if l.kind.isRead { return SgnValue(to, release) }
        let kept = base
        // On the way out of a coroutine or because of an error it is written back too.
        func back(_ s: SgnFunction, isFinal: Bool) throws(SgnError) {
            let depth = s.cleanups.count, access = s.accesses.count
            let value: SgnValue
            if s.isLoadable(t) {
                if isFinal { try s.forward(release) }
                value = s.managed(try s.load(to, take: isFinal))
            } else if isFinal { value = SgnValue(to, release) } else {
                let copy = try s.temporary(t)
                try s.copyAddr(to, copy, take: false, initialize: true)
                value = SgnValue(copy, s.push(.destroy(copy)))
            }
            // They stay for the other ways out (LogicalPathComponent::clone).
            let part = isFinal ? write : try s.cloned(write)
            try s.set(part, .value(try s.rvalue(l.type, value)), kept)
            try s.endAccesses(to: access)
            try s.popCleanups(to: depth)
        }
        access(.custom { (s, _) throws(SgnError) in try back(s, isFinal: false) }) { (s) throws(SgnError) in try back(s, isFinal: true) }
        return SgnValue(to, isLValue: true)
    }

    /// `self` for an accessor, as its convention wants it (prepareAccessorBaseArgForFormalAccess).
    private func accessorBase(_ base: SgnValue?, _ u: SgnAccessorUse, _ a: SwlDecl, isSet: Bool = false) throws(SgnError) -> SgnRValue? {
        guard let base, let v = base.value else { return nil }
        _ = sema.params(of: a)
        if a.selfFlags.contains(.inout) || v.bridged.getType().ast.isMetatypeType() { return SgnRValue(u.baseType, base) }
        let isIndirect = isSelfIndirect(a)
        if v.bridged.getType().isAddress() {
            // What changes later isn't lent as it is (shouldLoadBaseAddress).
            let isLent = isIndirect && (!base.isLValue || a.accessorKind == .borrow || !escapes(u.type) && isPointedInto(u.baseType))
            if isLent || !isLoadable(v) { return SgnRValue(u.baseType, SgnValue(v)) }
            let b = SgnValue(try isTrivial(v) ? load(v) : loadBorrow(v))
            if !isTrivial(v) { access(.endBorrow(b.value!)) }
            return SgnRValue(u.baseType, b)
        }
        if a.selfFlags.contains(.owned) { return SgnRValue(u.baseType, base) }
        // A setter that doesn't change its value gets a copy of one that isn't in memory.
        if isSet, isIndirect, !isTrivial(v) { return SgnRValue(u.baseType, try materialize(managed(try copy(v)))) }
        // A case without a payload has nothing to destroy, but is lent as the others are.
        var b = isSet && !isIndirect ? SgnValue(v) : try borrowed(base)
        if !isSet, !base.hasCleanup, v.bridged.getOwnership() == .None, !isTrivial(v.bridged.getType()) {
            b = SgnValue(try beginBorrow(v))
            access(.endBorrow(b.value!))
        }
        return SgnRValue(u.baseType, isIndirect ? try inMemory(b) : b)
    }
    /// Memory for as long as the access (formallyMaterialize).
    func inMemory(_ v: SgnValue, untilThen: Bool = false) throws(SgnError) -> SgnValue {
        let t: Value
        if untilThen { t = try allocStack(v.type); access(.deallocStack(t)) } else { t = try temporary(v.type) }
        if isTrivial(v.type) {
            try store(v.value!, t)
            return SgnValue(t)
        }
        let lent = try single(builder().createStoreBorrow(v.value!.bridged, t.bridged))
        access(.endBorrow(lent))
        return SgnValue(lent)
    }

    // MARK: Reading and writing

    /// Everything but the last part.
    private func drill(_ l: SgnLValue) throws(SgnError) -> SgnValue? {
        var at: SgnValue?
        for (i, p) in l.parts.dropLast().enumerated() {
            // Parts before a temporary are only read for reading.
            var inner = l
            switch p {
            case .accessor, .ownership, .opened: inner.type = partType(l, i)
            default: break
            }
            inner.kind = kind(l, i)
            at = try project(p, at, inner)
        }
        return at
    }
    /// What a part is used for: where a later one changes it, for reading and writing.
    private func kind(_ l: SgnLValue, _ i: Int) -> SgnAccessKind {
        var out = l.kind
        for p in l.parts[(i + 1)...].reversed() {
            // An object is only read, whatever happens to its fields.
            if case .classField = p { out = .borrowedObject; continue }
            // What is lent is lent from memory (visitLoadExpr).
            if case .borrow = p { out = .borrowedAddress; continue }
            if case .path(let u) = p {
                // The functions that follow a key path take the address of its root.
                out = u.isValue ? .borrowedObject : out.isRead || u.kind == 4 ? .borrowedAddress : .readWrite
                continue
            }
            guard case .accessor(let u) = p, !u.baseType.isNone else { continue }
            out = baseKind(u.storage, u.strategy, out, u.baseType, isBorrow: false)
        }
        return out
    }
    private func partType(_ l: SgnLValue, _ i: Int) -> SwlType {
        if case .accessor(let u) = l.parts[i] { return u.type }
        if case .opened(let t, _) = l.parts[i] { return t }
        if case .ownership(let t) = l.parts[i] { return t }
        return l.type
    }

    private func get(_ p: SgnPart, _ base: SgnValue?, _ t: SwlType, _ want: SgnWant) throws(SgnError) -> SgnRValue {
        switch p {
        case .accessor(let u):
            switch u.strategy {
            case .accessor(let k, let isDirect):
                let a = e.accessor(u.storage, k)
                return try evaluation { () throws(SgnError) in
                    let me = try accessorBase(base, u, a)
                    return try call(try accessorCallee(a, u, isDirect: isDirect, me), me.map { .value($0) }, u.indices, t, want)
                }
            case .materialize(let read, _): return try load(continuing(base, u, read, .ownedObject), want)
            case .storage: return try load(continuing(base, u, .storage, .ownedObject), want)
            }
        case .ownership:
            guard let v = base?.value else { throw error("internal error: no reference") }
            let k = v.bridged.getType().ast.node.kind, to = lowered(t)
            var made: Value
            if v.bridged.getType().isAddress() {
                switch k {
                case .weakStorage: made = try simple(.loadWeakInst, [v], to)
                case .unownedStorage where isLoadable(v.bridged.getType()):
                    let b = try loadBorrow(v)
                    made = try simple(.strongCopyUnownedValueInst, [b], to)
                    try ends(.endBorrowInst, [b])
                case .unownedStorage: made = try simple(.loadUnownedInst, [v], to)
                default: made = try simple(.strongCopyUnmanagedValueInst, [try load(v)], to)
                }
            } else { made = try simple(k == .unownedStorage ? .strongCopyUnownedValueInst : .strongCopyUnmanagedValueInst, [v], to) }
            if made.bridged.getType() != to { made = v }
            return SgnRValue(t, managed(made))
        case .path(let u):
            guard let base else { throw error("internal error: a key path of nothing") }
            return try get(u, base, want)
        case .translated(let own):
            guard let from = base?.value else { throw error("internal error: a function that is nowhere") }
            let v = managed(try load(from))
            guard isTuple(t), own.sgnIsTuple else { return SgnRValue(t, try converted(v, own)) }
            // Each element goes to its place as it is made (emitTransformedTuple).
            let list = try rvalue(t, v).values, forms = leafTypes(own)
            guard list.count == forms.count, let to = try want.initialization?.split(self, t), to.count == list.count else { return SgnRValue(t, try converted(v, own)) }
            for (i, x) in list.enumerated() { try into(SgnRValue(leafTypes(t)[i], try plusOne(try converted(x, forms[i]))), to[i]) }
            try want.initialization!.finish(self)
            return .inContext
        case .opened(let to, _):
            guard let base else { throw error("internal error: an existential that is nowhere") }
            return SgnRValue(to, try open(base, to, isRead: true))
        default: throw error("internal error: a part that has an address")
        }
    }
    func continuing(_ base: SgnValue?, _ u: SgnAccessorUse, _ s: SgnStrategy, _ kind: SgnAccessKind) -> SgnLValue {
        var l = SgnLValue(parts: base.map { [.value($0, enforcement: -1, isRValue: !$0.isLValue)] } ?? [], kind: kind, type: u.type)
        if case .storage = s {
            if base == nil || u.storage.isStatic, let at = try? variable(u.storage, u.subs, kind, u.type, isDirect: true) { return at }
            l.parts.append(u.storage.parent?.selfNominal?.kind == .class ? .classField(u.storage) : .structField(u.storage))
        } else {
            var v = u
            v.strategy = s
            l.parts.append(.accessor(v))
        }
        return l
    }

    /// emitLoadOfLValue.
    func load(_ l: SgnLValue, _ want: SgnWant, isBaseGuaranteed: Bool = false) throws(SgnError) -> SgnRValue {
        let out = try step { () throws(SgnError) in try evaluation { () throws(SgnError) -> SgnRValue in
            let base = try drill(l), p = l.parts[l.parts.count - 1]
            // `x!` of what an accessor gave is a value that is there already.
            var isForced = false
            if case .forceValue = p { isForced = true }
            guard p.isPhysical || isForced else {
                let r = try get(p, base, l.type, want)
                if l.kind == .ignoredRead, self.block != nil { for x in r.values { try SgnIgnored().store(self, x, isInit: true) } }
                return r
            }
            var v = try project(p, base, l)
            let isValue = !v.isAddress
            if isValue, let x = v.value, isWrapped(x) {
                // A tuple is taken apart later, as a copy of its own.
                if isTuple(l.type), !isTrivial(x) { v = managed(try copy(x)) } else if want.zero == .none { v = SgnValue(try unwrapped(x)) }
            }
            let isBehindAccessor = isValue && l.parts.dropLast().contains { if case .accessor = $0 { true } else { false } }
            if v.isAddress {
                let isAbstract = isLoadable(v.type) && v.type.getObjectType() != lowered(l.type).getObjectType()
                let inner = isAbstract ? SgnWant.none : l.kind == .borrowedAddress || l.kind == .borrowedObject || l.kind == .ignoredRead ? want : SgnWant(want.initialization, zero: isBaseGuaranteed || want.zero == .immediate ? want.zero : .none)
                v = try load(v.value!, inner, isGuaranteed: isBaseGuaranteed)
                // A class's `let` that is only called stays as it is.
                var isKeptAsIs = false
                if want.isCalled, case .classField(let u) = p, u.modifiers.contains(.let) { isKeptAsIs = true }
                if !isKeptAsIs, v.value != nil, !v.isAddress, isAbstracted(l.type, v.type) { v = try converted(v, lowered(l.type)) }
            } else if !isPlusOne(v), l.kind == .ownedAddress || l.kind == .ownedObject || l.kind == .borrowedAddress && want.zero != .immediate && !isMoveOnly(l.type) {
                // A function in another abstraction: the thunk for it holds the copy.
                // One that is only called stays as it is, except in what an accessor gave.
                if !want.isCalled || isBehindAccessor, isAbstracted(l.type, v.type) {
                    if v.type.ast.isLoweredFunction(), isCompatible(v.type.ast, lowered(l.type).ast) { v = managed(try copy(v.value!)) }
                    v = try converted(v, lowered(l.type))
                }
                if isTuple(l.type), v.type != lowered(l.type) {
                    // The same for each part of a tuple.
                    var parts = try rvalue(l.type, v), own = leafTypes(l.type)
                    if own.count != parts.values.count { own = [] }
                    // Each goes to its place as it is made.
                    if !own.isEmpty, let list = try want.initialization?.split(self, l.type), list.count == own.count {
                        for (i, x) in parts.values.enumerated() {
                            let y = x.type.getObjectType() == lowered(own[i]).getObjectType() ? x : try converted(x, lowered(own[i]))
                            try into(SgnRValue(own[i], try plusOne(y)), list[i])
                        }
                        try want.initialization!.finish(self)
                        return .inContext
                    }
                    for (i, x) in parts.values.enumerated() where i < own.count && !isPlusOne(x) && !x.isAddress && x.value != nil {
                        if isAbstracted(own[i], x.type) { parts.values[i] = try converted(x, lowered(own[i])) }
                        if !isPlusOne(parts.values[i]) { parts.values[i] = managed(try copy(parts.values[i].value!)) }
                        if x.type.ast.isOptional(), x.type != lowered(own[i]) { parts.values[i] = try converted(parts.values[i], lowered(own[i])) }
                    }
                    return parts
                }
                if !isPlusOne(v) { v = managed(try copy(v.value!)) }
            }
            // What an accessor gave is converted even if it is ignored.
            if isValue, l.kind == .ignoredRead, isBehindAccessor, !isPlusOne(v) {
                var parts = try rvalue(l.type, v)
                let own = leafTypes(l.type)
                for (i, x) in parts.values.enumerated() where own.count == parts.values.count && x.value != nil && !x.isAddress && x.type != lowered(own[i]) {
                    if isAbstracted(own[i], x.type) { parts.values[i] = try converted(x, lowered(own[i])) } else if x.type.ast.isOptional() { parts.values[i] = try converted(managed(try copy(x.value!)), lowered(own[i])) }
                }
                for x in parts.values { try SgnIgnored().store(self, x, isInit: true) }
                return parts
            }
            // An optional with a function of another abstraction in it becomes its own type here.
            if !isValue || !want.isCalled, v.value != nil, !v.isAddress, v.type.ast.isOptional() || v.type.ast.isMetatypeType(), v.type != lowered(l.type) { v = try converted(v, lowered(l.type)) }
            var r = try rvalue(l.type, v)
            if isTuple(l.type), !v.isInContext {
                // Each element in its own form, unless what it goes into sees to that.
                let own = leafTypes(l.type), isKept = want.initialization?.isConverting == true || want.isCalled
                if !isKept, own.count == r.values.count, zip(own, r.values).contains(where: { $1.value != nil && !$1.isAddress && isAbstracted($0, $1.type) }), let list = try want.initialization?.split(self, l.type), list.count == own.count {
                    // Each goes to its place as it is made.
                    for (i, x) in r.values.enumerated() {
                        let y = x.value != nil && !x.isAddress && isAbstracted(own[i], x.type) ? try converted(x, lowered(own[i])) : x
                        try into(SgnRValue(own[i], try plusOne(y)), list[i])
                    }
                    try want.initialization!.finish(self)
                    return .inContext
                }
                for i in r.values.indices where own.count == r.values.count && r.values[i].value != nil && !r.values[i].isAddress && (!isKept && isPlusOne(r.values[i]) || types.kind(own[i]) == .metatype) && isAbstracted(own[i], r.values[i].type) { r.values[i] = try converted(r.values[i], lowered(own[i])) }
            }
            // What converts it is part of the access.
            if isValue, l.kind != .ignoredRead, let i = want.initialization as? SgnTupleInit, i.isConverting { try into(try plusOne(r), i); return .inContext }
            if l.kind == .ignoredRead { for x in r.values { try SgnIgnored().store(self, x, isInit: true) } }
            return r
        } }
        return out
    }

    /// The address, for as long as the evaluation around it lasts.
    func addressOf(_ l: SgnLValue) throws(SgnError) -> SgnValue {
        let base = try drill(l)
        let v = try project(l.parts[l.parts.count - 1], base, l)
        if v.isAddress { return v }
        return try materialize(v)
    }
    /// The address of it as `t`, which may be another abstraction of what is there.
    func addressOf(_ l: SgnLValue, as t: BridgedType) throws(SgnError) -> SgnValue {
        let v = try addressOf(l)
        if v.type.getObjectType() == t.getObjectType() { return v }
        if let x = v.value, isWrapped(x), BridgedType(v.type.ast.node.children[0]) == t.getObjectType() { return v }
        guard isLoadable(v.type), isLoadable(t) else { throw unsupported("`inout` with another abstraction") }
        var whole = l
        whole.kind = .readWrite
        return try project(.translated(t.getObjectType()), v, whole)
    }
    /// emitRawProjectedLValue
    func projected(_ l: SgnLValue) throws(SgnError) -> SgnValue {
        let base = try drill(l)
        return try project(l.parts[l.parts.count - 1], base, l)
    }
    /// A borrowed value or its address.
    func borrowedValue(_ l: SgnLValue) throws(SgnError) -> SgnValue {
        let v = try projected(l)
        if let x = v.value, !v.isAddress, x.bridged.getType().isMoveOnly(), x.bridged.getOwnership() == .Owned, !v.hasCleanup {
            let b = try beginBorrow(x)
            access(.endBorrow(b))
            return SgnValue(b)
        }
        return v.hasCleanup ? try borrowed(v) : v
    }

    private func set(_ p: SgnPart, _ value: SgnArg, _ base: SgnValue?) throws(SgnError) {
        switch p {
        case .accessor(let u):
            switch u.strategy {
            case .accessor(let k, let isDirect) where k == .set:
                let a = e.accessor(u.storage, .set)
                try evaluation { () throws(SgnError) in
                    let me = try accessorBase(base, u, a)
                    _ = try call(try accessorCallee(a, u, isDirect: isDirect, me), me.map { .value($0) }, [value] + u.indices, .void, .none)
                }
            case .materialize(_, let write): try assign(value, continuing(base, u, write, .write))
            case .storage: try assign(value, continuing(base, u, .storage, .write))
            // The others are places, and `get` can't be assigned to.
            case .accessor: throw error("internal error: \(types.text(u.storage.name)) can't be assigned to")
            }
        case .ownership:
            guard let to = base?.value, case .value(let r) = value else { throw error("internal error: no reference") }
            try storeReference(try single(r), to, isInit: false)
        case .path(let u):
            guard let base else { throw error("internal error: a key path of nothing") }
            try set(u, value, base)
        case .translated:
            guard let to = base?.value, case .value(let r) = value else { throw error("internal error: a function that is nowhere") }
            let form = to.bridged.getType().getObjectType()
            guard isTuple(r.type), form.sgnIsTuple, r.values.count == leafCount(r.type) else { return try assign(try converted(try single(r), form), to) }
            if r.values.isEmpty { return }
            var s = NsilInstSpec(.tupleAddrConstructorInst), parts: [SgnValue] = []
            for (x, f) in zip(r.values, leafTypes(form)) { parts.append(try plusOne(try converted(x, f))) }
            s.operands = [to]
            for x in parts { s.operands.append(try forward(x)) }
            _ = try add(s)
        case .opened(let t, _):
            guard let to = base?.value, case .value(let r) = value else { throw error("internal error: an existential that is nowhere") }
            let lt = to.bridged.getType().getObjectType(), inside = formal(t), isMeta = types.kind(t) == .metatype
            var s = NsilInstSpec(isMeta ? .initExistentialMetatypeInst : .initExistentialRefInst)
            s.operands = [try forward(try single(r))]; s.types = [lt]
            if !isMeta { s.formalTypes = [inside] }
            let instance = isMeta ? inside.node.children[0] : inside
            s.conformances = instance.node.signature.node.requirements.compactMap { q in
                if case .conformance(let x, let p) = q, x.type == instance.node.children[0].type { return self.ast.lookupConformance(instance, p) }
                return nil
            }
            try assign(managed(try self.value(s)), to)
        default: throw error("internal error: a part that has an address")
        }
    }
    /// Into `weak`, `unowned` or `unmanaged` memory.
    func storeReference(_ v: SgnValue, _ to: Value, isInit: Bool) throws(SgnError) {
        // It is given up here, but not taken.
        var given = v.value!
        if v.hasCleanup { try forward(v.cleanup) }
        let t = to.bridged.getType()
        // `weak var x = c`: the checker's tree gives `x` the optional type, but not the value.
        if t.ast.node.kind == .weakStorage, !given.bridged.getType().ast.isOptional() {
            given = try enumValue(BridgedType(t.ast.node.children[0]), someIndex, given)
        }
        switch t.ast.node.kind {
        case .weakStorage: try ends(.storeWeakInst, [given, to], isInit ? 1 << UInt32(NsilBit.initialize) : 0)
        case .unownedStorage:
            let u = try copy(try simple(.refToUnownedInst, [given], t.getObjectType()))
            if isInit { try store(u, to) } else { _ = try builder().createAssign(u.bridged, to.bridged, 0) }
        default:
            let u = try simple(.refToUnmanagedInst, [given], t.getObjectType())
            if isInit { try store(u, to) } else { _ = try builder().createAssign(u.bridged, to.bridged, 0) }
        }
        if v.hasCleanup { try destroy(given) }
    }

    /// emitAssignToLValue.
    func assign(_ value: SgnArg, _ l: SgnLValue) throws(SgnError) { try step { () throws(SgnError) in try assignOnce(value, l) } }
    private func assignOnce(_ value: SgnArg, _ l: SgnLValue) throws(SgnError) {
        try scope { () throws(SgnError) in
            let last = l.parts[l.parts.count - 1]
            // The setter evaluates it as an argument.
            if case .accessor(let u) = last, case .accessor(let k, let isDirect) = u.strategy, k == .set {
                let a = e.accessor(u.storage, .set)
                _ = sema.params(of: a)
                var me: SgnArg?
                var hint: SgnRValue?
                if l.parts.count > 1 {
                    if a.selfFlags.contains(.inout) {
                        var up = l
                        up.parts.removeLast(); up.kind = .readWrite; up.type = u.baseType
                        me = .place(up)
                    } else {
                        let r = try accessorBase(try drill(l), u, a, isSet: true)
                        hint = r
                        me = r.map { .value($0) }
                    }
                }
                _ = try call(try accessorCallee(a, u, isDirect: isDirect, hint), me, [value] + u.indices, .void, .none)
                return
            }
            var v: SgnRValue
            if case .node(let id) = value { v = try emit(id, .none) } else if case .value(let r) = value { v = r } else { throw error("internal error: an assignment of a place") }
            if let to = l.stored, to != lowered(l.type).getObjectType() {
                let parts = leafTypes(to)
                if v.values.count == parts.count { for (i, t) in parts.enumerated() { v.values[i] = try converted(v.values[i], t) } }
                else { v = SgnRValue(v.type, try converted(try single(v), to)) }
            }
            let base = try drill(l)
            guard last.isPhysical else { return try set(last, .value(v), base) }
            let to = try project(last, base, l)
            guard let a = to.value, to.isAddress else { throw error("internal error: no address to assign to") }
            if isTuple(v.type), v.values.isEmpty { return }
            if isTuple(v.type), !v.values.isEmpty {
                // Its elements at once (RValue::assignInto).
                var s = NsilInstSpec(.tupleAddrConstructorInst)
                s.operands = [a]
                for x in try plusOne(v).values { s.operands.append(try forward(x)) }
                return _ = try add(s)
            }
            try assign(try single(v), a)
        }
    }

    /// emitAssignLValueToLValue: a write always might be in the way of the read.
    func copy(_ from: SgnLValue, _ to: SgnLValue) throws(SgnError) {
        var from = from
        if case .accessor(let u) = from.parts[from.parts.count - 1], case .accessor(let k, _) = u.strategy, k == .get { from.kind = .ownedObject }
        try assign(.value(try load(from, .none)), to)
    }
    // MARK: Accessors

    func accessorCallee(_ a: SwlDecl, _ u: SgnAccessorUse, isDirect: Bool, _ me: SgnRValue?) throws(SgnError) -> SgnCallee {
        let c = e.constant(.function, a)
        if a.isLocal, !a.isInTypeContext {
            resolveCaptures(of: a)
            return callee(.constant(c), c, e.identity(owner))
        }
        if !isDirect, a.parent?.kind == .protocol, let s = u.subs.first { return callee(.witness(c, s), c, u.subs) }
        if u.isSuper { return callee(.constant(c), c, u.subs) }
        if !isDirect, a.parent?.kind == .class, !e.isOnlyForProtocol(a) { return callee(.classMethod(c), c, u.subs) }
        return callee(.constant(c), c, u.subs)
    }

    // MARK: Globals

    func globalAddress(_ d: SwlDecl) throws(SgnError) -> Value {
        if e.isLazyGlobal(d), e.givenName(d) == nil {
            let g = e.function(e.constant(.globalAccessor, d))
            let p = try single(builder().createApply(try functionRef(g).bridged, BridgedSubstitutionMap(), BridgedValueArray(base: nil, count: 0), false, false, BridgedGenericSpecializationInformation(), OptionalBridgedInstruction()))
            return try single(builder().createPointerToAddress(p.bridged, lowered(sema.referenceType(of: d)).getAddressType(), true, false, 0))
        }
        // Once, where the function starts.
        guard let g = e.global(d), !f.blocks.isEmpty else { throw error("internal error: a global without a place") }
        let made = try single(BridgedBuilder(insertAt: .startOfFunction, insertionObj: SwiftObject(f), loc: BridgedLocation()).createGlobalAddr(g.bridged, OptionalBridgedValue(obj: nil)))
        variables[d.id] = SgnVarLoc(value: made, box: nil, enforcement: -1)
        return made
    }
}
