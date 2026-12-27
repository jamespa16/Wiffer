// What expressions give, and where they may put it. SELF_HOST_ROADMAP.md SH9.
//
// After Swift's lib/SILGen (Apache License 2.0 with Runtime Library Exception; swift.org):
// RValue.cpp, Initialization.h, SGFContext.h and the loads of SILGenLValue.cpp.

/// The value of an expression: a tuple's leaves one by one (RValue).
struct SgnRValue {
    var type: SwlType
    var values: [SgnValue]
    /// It is where the context wanted it.
    var isInContext = false
    init(_ type: SwlType, _ values: [SgnValue]) { self.type = type; self.values = values }
    init(_ type: SwlType, _ value: SgnValue) { self.type = type; values = [value]; isInContext = value.isInContext }
    static let inContext: SgnRValue = { var v = SgnRValue(.void, []); v.isInContext = true; return v }()
}

/// What the expression around would like (SGFContext).
struct SgnWant {
    enum Zero: UInt8 { case none, immediate, guaranteed }
    var initialization: SgnInit?
    var zero = Zero.none
    /// The lowered type that a closure should have.
    var function: BridgedType?
    /// A result of this lowered type isn't converted to the natural one.
    var kept: BridgedType?
    /// Where a result that is `kept` goes before the accesses around its call end, if it is a tuple.
    var place: Value?
    /// It is made as a part of something else, which is told apart from `none` only by what
    /// happens to the elements of a tuple that nobody asked for.
    var isPart = false
    /// It is called at once, in the abstraction in which it is stored.
    var isCalled = false
    static let none = SgnWant()
    static let immediate = SgnWant(zero: .immediate)
    static let guaranteed = SgnWant(zero: .guaranteed)
    init(_ i: SgnInit? = nil, zero: Zero = .none, function: BridgedType? = nil) { initialization = i; self.zero = zero; self.function = function }
    var afterSideEffects: SgnWant { var w = self; if zero == .immediate { w.zero = .none }; return w }
    var ofProjection: SgnWant { SgnWant(zero: zero) }
}

/// Where a value goes that initialises something (Initialization).
class SgnInit {
    /// Memory to put it in directly. Asking for it may be what makes it.
    func address(_ s: SgnFunction) throws(SgnError) -> Value? { nil }
    /// The type of that memory, without making it.
    func room(_ s: SgnFunction) throws(SgnError) -> BridgedType? { try address(s)?.bridged.getType().getObjectType() }
    final func address(_ s: SgnFunction, of t: BridgedType) throws(SgnError) -> Value? { try room(s) == t.getObjectType() ? try address(s) : nil }
    /// For a tuple's elements one by one.
    func split(_ s: SgnFunction, _ type: SwlType) throws(SgnError) -> [SgnInit]? { nil }
    /// `isInit`: the value is given up; otherwise it is copied.
    func store(_ s: SgnFunction, _ v: SgnValue, isInit: Bool) throws(SgnError) {}
    func finish(_ s: SgnFunction) throws(SgnError) {}
    var isBlackHole: Bool { false }
    /// Changes the form of what it gets.
    var isConverting: Bool { false }
}

/// Memory, with the cleanup that takes effect once it has its value.
class SgnAddressInit: SgnInit {
    let to: Value
    var cleanup: SgnCleanupHandle
    private var parts: [SgnAddressInit] = []
    /// It does more than keep the value.
    var isVariable: Bool { false }
    init(_ a: Value, _ c: SgnCleanupHandle = .none) { to = a; cleanup = c }
    override func address(_ s: SgnFunction) throws(SgnError) -> Value? { to }
    override func split(_ s: SgnFunction, _ type: SwlType) throws(SgnError) -> [SgnInit]? {
        let t = to.bridged.getType()
        guard t.ast.node.kind == .tuple else { return nil }
        // Each way of an `if` that is a value takes it apart for itself.
        var made: [SgnAddressInit] = []
        for i in 0..<t.getNumTupleElements() {
            let a = try s.tupleElementAddr(to, i)
            made.append(SgnAddressInit(a, s.isTrivial(a) ? .none : s.push(.destroy(a), .dormant)))
        }
        parts += made
        return made.map { $0 }
    }
    override func store(_ s: SgnFunction, _ v: SgnValue, isInit: Bool) throws(SgnError) { try s.initialize(to, v, isInit: isInit) }
    override func finish(_ s: SgnFunction) throws(SgnError) {
        for p in parts where p.cleanup.index >= 0 { try s.set(p.cleanup, .dead) }
        parts = []
        if cleanup.index >= 0 { try s.set(cleanup, .active) }
    }
    /// Its value for whoever made it.
    var managed: SgnValue { SgnValue(to, cleanup) }
}

final class SgnTupleInit: SgnInit {
    let parts: [SgnInit]
    init(_ p: [SgnInit]) { parts = p }
    override var isConverting: Bool { parts.contains { $0.isConverting } }
    override func split(_ s: SgnFunction, _ type: SwlType) throws(SgnError) -> [SgnInit]? { parts }
    override func store(_ s: SgnFunction, _ v: SgnValue, isInit: Bool) throws(SgnError) {
        for (x, p) in zip(try s.elements(v), parts) {
            try p.store(s, x, isInit: isInit)
            try p.finish(s)
        }
    }
    override func finish(_ s: SgnFunction) throws(SgnError) { for p in parts { try p.finish(s) } }
}

/// Memory for a value of another abstraction (ConvertingInitialization).
final class SgnConvertedInit: SgnInit {
    let to: SgnInit, type: BridgedType
    init(_ i: SgnInit, _ t: BridgedType) { to = i; type = t }
    override var isConverting: Bool { true }
    override func store(_ s: SgnFunction, _ v: SgnValue, isInit: Bool) throws(SgnError) { try to.store(s, try s.converted(v, type), isInit: isInit) }
    override func finish(_ s: SgnFunction) throws(SgnError) { try to.finish(s) }
}

/// A result that is returned directly.
final class SgnResultInit: SgnInit {
    var value: SgnValue?
    override func store(_ s: SgnFunction, _ v: SgnValue, isInit: Bool) throws(SgnError) { value = try s.plusOne(isInit ? v : SgnValue(v.value!)) }
}

/// `_`
final class SgnIgnored: SgnInit {
    override var isBlackHole: Bool { true }
    override func split(_ s: SgnFunction, _ type: SwlType) throws(SgnError) -> [SgnInit]? { s.types.tupleElements(type).map { _ in SgnIgnored() } }
    override func store(_ s: SgnFunction, _ v: SgnValue, isInit: Bool) throws(SgnError) {
        guard var value = v.value else { return }
        if value.bridged.getType().isMoveOnly() {
            let owned = try s.plusOne(v)
            if owned.isAddress { return }
            value = try s.single(s.builder().createMoveValue(s.forward(owned).bridged, false, false, false))
            s.push(.destroy(value))
        }
        try s.ends(.ignoredUseInst, [value])
    }
}

extension SgnFunction {
    // MARK: Memory

    /// ManagedValue::forwardInto and copyInto.
    func initialize(_ to: Value, _ v: SgnValue, isInit: Bool) throws(SgnError) {
        guard let value = v.value else { return }
        if value.bridged.getType().isAddress() {
            let take = isInit && v.hasCleanup
            if take { try forward(v.cleanup) }
            try copyAddr(value, to, take: take, initialize: true)
            return
        }
        if isInit, isPlusOne(v) { try store(try forward(v), to) } else { try store(try copy(value), to) }
    }
    /// ManagedValue::assignInto.
    func assign(_ v: SgnValue, _ to: Value) throws(SgnError) {
        let v = v.isAddress ? v : try plusOne(v)
        guard let value = v.value else { return }
        let to = try unwrapped(to)
        if value.bridged.getType().isAddress() {
            let take = v.hasCleanup
            if take { try forward(v.cleanup) }
            try copyAddr(value, to, take: take, initialize: false)
        } else { _ = try builder().createAssign(try forward(v).bridged, to.bridged, 0) }
    }
    func temporaryInit(_ t: BridgedType) throws(SgnError) -> SgnAddressInit {
        var a = try temporary(t)
        if t.isMoveOnly() { a = try markUnresolved(a, 1) }
        return SgnAddressInit(a, isTrivial(t) ? .none : push(.destroy(a), .dormant))
    }

    /// SILGenFunction::emitLoad with the same type on both sides.
    func load(_ a: Value, _ want: SgnWant, take: Bool = false, isGuaranteed: Bool = false) throws(SgnError) -> SgnValue {
        let t = a.bridged.getType()
        let isZeroOk = !take && (isGuaranteed ? want.zero != .none : want.zero == .immediate)
        if !isLoadable(t) {
            if isZeroOk { return SgnValue(try unwrapped(a)) }
            let own = isWrapped(a) ? BridgedType(t.ast.node.children[0], isAddress: true) : t
            return try buffer(own, want) { (to) throws(SgnError) in try self.copyAddr(a, to, take: take, initialize: true) }
        }
        if isZeroOk, !isTrivial(t) {
            let b = try loadBorrow(a)
            push(.endBorrow(b))
            return SgnValue(b)
        }
        return managed(try load(a, take: take))
    }
    /// bufferForExpr: the context's memory or a temporary.
    func buffer(_ t: BridgedType, _ want: SgnWant, _ make: (Value) throws(SgnError) -> Void) throws(SgnError) -> SgnValue {
        if let i = want.initialization, let a = try i.address(self, of: t) {
            try make(a)
            try i.finish(self)
            return .inContext
        }
        let a = try temporary(t)
        try make(a)
        return isTrivial(t) ? SgnValue(a) : SgnValue(a, push(.destroy(a)))
    }

    // MARK: Tuples

    func isTuple(_ t: SwlType) -> Bool { types.kind(t) == .tuple }

    /// The elements of a tuple in one piece.
    func elements(_ v: SgnValue) throws(SgnError) -> [SgnValue] {
        var out: [SgnValue] = []
        try forEachElement(v) { (_, x) throws(SgnError) in out.append(x) }
        return out
    }
    /// In memory each one is used before the next one's address is made (ExplodeTupleValue).
    /// `isLoaded`: tuples are loaded, too.
    private func forEachElement(_ v: SgnValue, isLoaded: Bool = false, _ use: (Int, SgnValue) throws(SgnError) -> Void) throws(SgnError) {
        guard let value = v.value else { return }
        let t = value.bridged.getType(), n = t.getNumTupleElements()
        if n == 0 { return }
        if t.isAddress() {
            let isOwned = v.hasCleanup
            if isOwned { try forward(v.cleanup) }
            for i in 0..<n {
                let a = try tupleElementAddr(value, i), et = a.bridged.getType()
                if isLoadable(et), isLoaded || et.ast.node.kind != .tuple {
                    if isOwned || isTrivial(et) { try use(i, managed(try load(a, take: isOwned))) } else {
                        let b = try loadBorrow(a)
                        push(.endBorrow(b))
                        try use(i, SgnValue(b))
                    }
                } else { try use(i, isOwned && !isTrivial(et) ? SgnValue(a, push(.destroy(a))) : SgnValue(a)) }
            }
            return
        }
        let isOwned = v.hasCleanup
        var s = NsilInstSpec(.destructureTupleInst)
        s.operands = [isOwned ? try forward(v) : value]
        s.types = (0..<n).map { t.getTupleElementType($0) }
        // All of them are owned before the first is used.
        let parts = Array(try add(s).results).map { isOwned ? managed($0) : SgnValue($0) }
        for (i, x) in parts.enumerated() { try use(i, x) }
    }
    /// One element of a tuple in memory that is only lent.
    func element(_ tuple: Value, _ i: Int) throws(SgnError) -> SgnValue {
        let a = try tupleElementAddr(tuple, i), et = a.bridged.getType()
        guard isLoadable(et), et.ast.node.kind != .tuple else { return SgnValue(a) }
        if isTrivial(et) { return managed(try load(a)) }
        let b = try loadBorrow(a)
        push(.endBorrow(b))
        return SgnValue(b)
    }
    /// An rvalue of the formal type from a value in one piece.
    func rvalue(_ type: SwlType, _ v: SgnValue) throws(SgnError) -> SgnRValue {
        if v.isInContext { return .inContext }
        guard isTuple(type) else { return SgnRValue(type, v) }
        return SgnRValue(type, try flatten(type, v))
    }
    private func flatten(_ type: SwlType, _ v: SgnValue) throws(SgnError) -> [SgnValue] {
        guard isTuple(type) else { return [v] }
        let inner = types.tupleElements(type)
        if inner.isEmpty { return [] }
        var out: [SgnValue] = []
        try forEachElement(v, isLoaded: true) { (i, x) throws(SgnError) in out += try self.flatten(inner[i].type, x) }
        return out
    }
    func leafTypes(_ t: SwlType) -> [SwlType] { isTuple(t) ? types.tupleElements(t).flatMap { leafTypes($0.type) } : [t] }
    func leafTypes(_ t: BridgedType) -> [BridgedType] { t.sgnIsTuple ? (0..<t.getNumTupleElements()).flatMap { leafTypes(t.getTupleElementType($0).getObjectType()) } : [t] }
    func leafCount(_ t: SwlType) -> Int { isTuple(t) ? types.tupleElements(t).reduce(0) { $0 + leafCount($1.type) } : 1 }

    /// The elements of a tuple's rvalue.
    func elements(_ v: SgnRValue) -> [SgnRValue] {
        guard isTuple(v.type) else { return [v] }
        var out: [SgnRValue] = [], at = 0
        for t in types.tupleElements(v.type) {
            let n = leafCount(t.type)
            out.append(SgnRValue(t.type, Array(v.values[min(at, v.values.count)..<min(at + n, v.values.count)])))
            at += n
        }
        return out
    }
    /// In one piece (RValue::getAsSingleValue). `isLent`: of what is only lent, as a parameter's parts.
    func single(_ v: SgnRValue, isLent: Bool = false) throws(SgnError) -> SgnValue {
        if v.isInContext { return .inContext }
        guard isTuple(v.type) else {
            guard let only = v.values.first else { throw error("internal error: an rvalue without a value") }
            return only
        }
        if v.values.isEmpty, types.tupleElements(v.type).isEmpty { return SgnValue(try emptyTuple()) }
        let t = lowered(v.type)
        // One that has never been taken apart.
        if v.values.count == 1, v.values[0].type.getObjectType() == t || v.values[0].type.sgnIsTuple { return v.values[0] }
        if !isLoadable(t) {
            let to = try temporaryInit(t)
            // Each part is owned before it goes there (ImplodeAddressOnlyTuple).
            try into(v, to, isOwned: true)
            return to.managed
        }
        let isOwned = v.values.contains { $0.hasCleanup || !isLent && !isTrivial($0.type) }
        func implode(_ v: SgnRValue) throws(SgnError) -> Value {
            guard isTuple(v.type) else {
                guard let x = v.values.first else { throw error("internal error: a tuple with too few values") }
                return isOwned ? try forward(try plusOne(x)) : x.isAddress ? try load(x.value!, .guaranteed).value! : x.value!
            }
            var parts: [Value] = []
            for x in elements(v) { parts.append(try implode(x)) }
            return try tuple(parts, lowered(v.type))
        }
        let made = try implode(v)
        return isOwned ? managed(made) : SgnValue(made)
    }

    /// Puts it into `i` (RValue::forwardInto).
    func into(_ v: SgnRValue, _ i: SgnInit, isOwned: Bool = false) throws(SgnError) {
        if v.isInContext { return }
        if isTuple(v.type), !(try isWhole(i, v.type)), let parts = try i.split(self, v.type) {
            for (x, p) in zip(elements(v), parts) { try into(x, p, isOwned: isOwned) }
        } else {
            let x = try single(v)
            try i.store(self, isOwned ? try plusOne(x) : x, isInit: true)
        }
        try i.finish(self)
    }
    /// A trivial tuple goes into a global at once.
    func isWhole(_ i: SgnInit, _ t: SwlType) throws(SgnError) -> Bool {
        if !isTrivial(lowered(t)) || i is SgnExistentialInit { return false }
        return try i.address(self) is GlobalAddrInst
    }
    func plusOne(_ v: SgnRValue) throws(SgnError) -> SgnRValue {
        var out = v
        for i in v.values.indices { out.values[i] = try plusOne(v.values[i]) }
        return out
    }
    func isPlusOne(_ v: SgnRValue) -> Bool { v.values.allSatisfy { isPlusOne($0) } }

    // MARK: Optionals

    func none(_ t: BridgedType) throws(SgnError) -> Value { try enumValue(t, noneIndex, nil) }
    var someIndex: Int { 1 }
    var noneIndex: Int { 0 }
    func enumValue(_ t: BridgedType, _ i: Int, _ payload: Value?) throws(SgnError) -> Value {
        var s = NsilInstSpec(.enumInst)
        s.operands = payload.map { [$0] } ?? []; s.types = [t.getObjectType()]; s.small = i
        return try value(s)
    }
    func injectEnum(_ a: Value, _ i: Int) throws(SgnError) {
        var s = NsilInstSpec(.injectEnumAddrInst)
        s.operands = [a]; s.small = i
        try add(s)
    }
    /// `unchecked_take_enum_data_addr` only where taking the payload out breaks the enum (isDestructive):
    /// with several payloads that share their memory with the case.
    /// Whether taking a payload out in memory changes the memory.
    func isDestructive(_ t: BridgedType) -> Bool { isLoadable(t.getObjectType()) && (0..<caseCount(t)).filter { t.nsilHasPayload($0, fb) }.count > 1 }
    func enumPayload(_ kind: NsilInstKind, _ v: Value, _ i: Int) throws(SgnError) -> Value {
        let t = v.bridged.getType()
        var s = NsilInstSpec(kind == .uncheckedTakeEnumDataAddrInst && !isDestructive(t) ? .uncheckedInPlaceEnumDataAddrInst : kind)
        s.operands = [v]; s.small = i
        s.types = [t.getEnumCasePayload(i, fb)]
        return try value(s)
    }
    /// `switch_enum`; every block gets its payload as an argument.
    /// What a value without ownership, as `nil` is, is for the blocks after it if its type isn't
    /// trivial (deriveForwardingOwnership). Nil: the same as the operand.
    func forwarded(_ v: Value, _ t: BridgedType) -> Ownership? {
        v.bridged.getType().isAddress() || v.bridged.getOwnership() != .None || isTrivial(t) ? nil : .owned
    }
    func switchEnum(_ v: Value, _ cases: [(Int, BasicBlock)], _ other: BasicBlock? = nil) throws(SgnError) {
        var s = NsilInstSpec(v.bridged.getType().isAddress() ? .switchEnumAddrInst : .switchEnumInst)
        s.operands = [v]
        s.indices = cases.map { $0.0 }
        s.successors = cases.map { $0.1 } + (other.map { [$0] } ?? [])
        if other != nil { s.flags = 1 << UInt32(NsilBit.hasDefault) }
        s.forwardingOwnership = forwarded(v, v.bridged.getType())
        try add(s)
        block = nil
    }

    // MARK: Projections

    func refElementAddr(_ v: Value, _ field: SwlDecl) throws(SgnError) -> Value {
        guard let i = e.fieldIndex(field) else { throw error("internal error: no such field") }
        var s = NsilInstSpec(.refElementAddrInst)
        s.operands = [v]
        s.small = i + inheritedFields(field)
        s.types = [v.bridged.getType().getFieldType(s.small, fb, false).getAddressType()]
        return try value(s)
    }
    /// How many stored properties the superclasses have.
    func inheritedFields(_ field: SwlDecl) -> Int {
        guard var at = field.parent?.selfNominal else { return 0 }
        var n = 0, steps = 0
        while steps < sema.decls.count {
            let up = sema.superclass(of: at)
            guard !up.isNone, types.kind(up) == .nominal else { break }
            at = sema.decls[Int(types.payload(up))]
            n += sema.storedProperties(of: at).count
            steps += 1
        }
        return n
    }
    /// Views an object as one of the class that has the field.
    func upcast(_ v: SgnValue, _ to: BridgedType) throws(SgnError) -> SgnValue {
        if v.type.getObjectType() == to.getObjectType() { return v }
        // Only from a class to one above it: a class in a value of a protocol type has to be opened.
        if v.type.ast.node.kind == .existential || to.ast.node.kind == .existential { throw unsupported("a member of a value whose type is a protocol") }
        if v.hasCleanup { return managed(try simple(.upcastInst, [try forward(v)], to)) }
        return SgnValue(try simple(.upcastInst, [v.value!], to))
    }
}
