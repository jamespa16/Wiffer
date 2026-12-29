// The state of one function's body while it is made: where instructions go, which
// cleanups are open, where the variables are. SELF_HOST_ROADMAP.md SH9.
//
// After Swift's lib/SILGen (Apache License 2.0 with Runtime Library Exception; swift.org):
// SILGenFunction, SILGenBuilder, Cleanup.cpp, FormalEvaluation.cpp. The classes have the
// same parts and the instructions come in the same order, because the oracle compares
// them one by one.

/// A value and who destroys it: nobody (+0 or trivial) or a cleanup (+1). ManagedValue.
struct SgnValue {
    /// Nil: it is where the context wanted it.
    var value: Value?
    var cleanup = SgnCleanupHandle.none
    /// An address that may be written to: `inout`.
    var isLValue = false

    static let inContext = SgnValue(value: nil)
    var isInContext: Bool { value == nil }
    var hasCleanup: Bool { cleanup.index >= 0 }
    init(value: Value?) { self.value = value }
    init(_ v: Value, _ c: SgnCleanupHandle = .none, isLValue: Bool = false) { value = v; cleanup = c; self.isLValue = isLValue }
    var isAddress: Bool { value.map { $0.bridged.getType().isAddress() } ?? false }
    var type: BridgedType { value.map { $0.bridged.getType() } ?? BridgedType() }
}

/// A place in the stack of cleanups; `serial` tells whether it is still that one.
struct SgnCleanupHandle: Equatable {
    var index: Int32
    var serial: Int32
    static let none = SgnCleanupHandle(index: -1, serial: -1)
}

struct SgnCleanup {
    enum State: UInt8 { case dead, dormant, active, persistentlyActive }
    enum Action {
        case destroyValue(Value), destroyAddr(Value), destroy(Value)
        case deallocStack(Value), deallocBox(Value), deallocRef(Value)
        case endBorrow(Value), endAccess(Value), endLifetime(Value)
        case endFormalScope(Value)
        /// Of a `let` without storage: `end_formal_scope`, then a destroy.
        case endLet(Value)
        /// Of a variable's box: `end_formal_scope`, `end_borrow`, a destroy.
        case endBox(address: Value, borrow: Value?, box: Value)
        case endApply(Value)
        /// With the borrows of copies of what was yielded, which end first.
        case abortOrEndApply(Value, [Value])
        case custom((SgnFunction, _ isUnwind: Bool) throws(SgnError) -> Void)
        case nothing
    }
    var action: Action
    var state: State
    var serial: Int32
}

/// Something that ends with the evaluation of the expression around it: a borrow, an
/// access, a writeback (FormalAccess).
struct SgnAccess {
    var cleanup: SgnCleanupHandle
    /// Where it began: it ends there too.
    var place: BridgedLocation?
    var isFinished = false
    /// Instead of the cleanup when it ends normally.
    var finish: ((SgnFunction) throws(SgnError) -> Void)?
}

/// Where a jump goes, and which cleanups stay.
struct SgnJumpDest {
    var block: BasicBlock
    var depth: Int
    /// `try?`: an error is destroyed on the way.
    var discards = false
    /// Where the way's cleanups are, if not at the end of what is left.
    var end: Int32 = -1
}

/// Where a variable is (SILGenFunction::VarLoc).
struct SgnVarLoc {
    /// A `consuming` parameter of a copyable type in a closure that uses it.
    var isHeldCapture = false
    /// Its value or its address.
    var value: Value
    var box: Value?
    /// begin_access: 0 unknown, 1 static, 2 dynamic; -1 without.
    var enforcement = 0
}

final class SgnFunction {
    let e: SgnEmitter
    unowned(unsafe) let sema: SwlSema
    unowned(unsafe) let types: SwlTypes
    unowned(unsafe) let ast: NsilASTContext
    unowned(unsafe) let module: NsilModule
    let f: Function
    let info: SgnConstantInfo
    /// What the types in the body are in terms of.
    let sig: BridgedGenericSignature
    /// Null for a function without a body of its own.
    var body: SwlBody
    /// The declaration it belongs to, for the checker's questions.
    let owner: SwlDecl

    /// Nil after an instruction that doesn't come back.
    var block: BasicBlock?
    var firstPostmatter: BasicBlock?
    var isInPostmatter = false
    var location = BridgedLocation()

    var cleanups: [SgnCleanup] = []
    var cleanupSerial: Int32 = 0
    var accesses: [SgnAccess] = []
    /// Local functions that were passed: made also if nothing uses them.
    var declared: [SwlDecl] = []
    var evaluationDepth = 0

    var variables: [Int32: SgnVarLoc] = [:]
    /// Memory for variables that are values, and which ones of `pointedBody` need it (sgn_addressable.swift).
    var addressBuffers: [Int32: Value] = [:]
    var pointed: Set<Int32>?
    var pointedBody: SwlBody?
    var opaqueValues: [Int32: SgnValue] = [:]
    var argumentCount = 0
    /// The variable that the next stack slot is for.
    var wholeVariable: BridgedSILDebugVariable?
    /// sgn_sources.swift
    var variableDecls: [String: VarDecl] = [:]
    /// Those of an initialiser, also where nothing was written.
    var boundParameters: [SwlDecl] = []

    var returnDest: SgnJumpDest?
    var throwDest: SgnJumpDest?
    /// Where an error goes that is thrown indirectly.
    var throwAddress: Value?
    /// The error's formal type for `throwDest`.
    var throwType = SwlType.none
    var unwindDest: SgnJumpDest?
    var failDest: SgnJumpDest?
    var indirectError: Value?
    var needsReturn = false
    var jumps: [(node: Int32, breakDest: SgnJumpDest, continueDest: SgnJumpDest?)] = []
    var optionalDests: [SgnJumpDest] = []
    var bodyNames = SgnBodyNames()
    /// What is being made now, for errors.
    var placed: (file: Int32, offset: Int32) = (-1, -1)
    /// By body and node: the main function and initial values go from one body to another.
    var closureIndices: [ObjectIdentifier: [Int32: SgnConstant]] = [:]
    var localFunctions: [Int32: SgnConstant] = [:]
    /// Values of `if` and `switch` expressions under way.
    var branchResults: [Value?] = []
    var matchValue: SgnValue?
    var tupleValue: [SgnValue] = []
    var tupleNext = 0
    /// While what a `borrow` or `mutate` accessor returns is looked up: 1 for a value, 2 for
    /// an address. It outlives the function, so nothing is copied or accessed on the way.
    var returnPlace: UInt8 = 0
    /// Opened values of existentials that are places: where those are.
    var openedPlaces: [Int32: Int32] = [:]
    /// `self` of an initialiser: where it is, and for a class also whether it was handed on.
    var allocatorMetatype: Value?
    var selfDecl: SwlDecl?
    var initSelfState = 0
    var delegatedSelf: SgnValue?
    var depth = 0
    /// The expression that is being made and how often it was begun again meanwhile; how many
    /// places are assigned to or read for each other in it, and at which `depth`.
    var current: Int32 = -1, again: Int32 = 0
    var steps = 0, stepsDepth = -1
    /// Generic arguments for the types of a body that isn't this function's.
    var bodyMap: (params: [SwlDecl], arguments: [SwlType])?
    /// The call for which a default argument is made.
    var callSite: (body: SwlBody, node: Int32)?
    /// Everything is where the instructions are now: a `case` with an expression is compared at the subject.
    var isPlaceHeld = false
    /// In a thunk: a function is converted first, and only then no longer kept alive.
    var isTranslating = false
    /// Where what the current expression or statement still held is given back: its last token,
    /// and for the whole body the closing brace. Offsets; -1: not known.
    var ending: Int32 = -1, bodyEnd: Int32 = -1
    /// What a `for` goes through: the call that makes its iterator is there.
    var sequence: Int32 = -1
    /// The only jump to an epilogue: its instruction is there.
    var wayOut: BridgedLocation?
    /// The end of what throws, of the last such call or statement.
    var thrownAt: Int32 = -1
    /// Where the last `return` is that was written.
    var lastReturn: BridgedLocation?
    /// The calls whose arguments are being made.
    var calls: [Int32] = []
    var matches: [SgnMatch] = []
    var parameterTypes: [BridgedType] = []
    var parameterNext = 0
    var returnAddresses: [Value] = []
    var opaqueRValues: [Int32: SgnRValue] = [:]
    /// In an accessor that nobody wrote: what it is for, which it asks directly; and the
    /// property that this one overrides.
    var ownStorage: Int32 = -1, superStorage: Int32 = -1
    var captureLists: Set<Int32> = []
    /// The statements of the main file.
    var isTopLevel = false
    var scopeOfFunction: NsilDebugScope?
    /// Written by the compiler: nothing for the debugger.
    /// The `==` that the compiler writes: neither accesses for reading nor `let`s to see.
    var isDerivedEquality: Bool { isDerived && types.text(owner.name) == "==" }
    var isDerived: Bool { (owner.storage ?? owner).derivedFor != nil }
    /// `$error` has been made known to the debugger.
    var isErrorDescribed = false
    /// The end of the body can't be reached without a value.
    var mustReturn = false

    init(_ e: SgnEmitter, _ f: Function, _ info: SgnConstantInfo, _ body: SwlBody, owner: SwlDecl) {
        self.e = e; sema = e.sema; types = e.types; ast = e.ast; module = e.module
        self.f = f; self.info = info; self.body = body; self.owner = owner
        sig = info.signature
    }

    // MARK: Errors

    func error(_ message: String, _ node: Int32 = -1) -> SgnError {
        var out = SgnError(message)
        out.file = body.file
        if node >= 0, node < body.nodes.count { out.offset = body[node].start } else if placed.offset >= 0 { (out.file, out.offset) = placed }
        return out
    }
    func unsupported(_ what: String, _ node: Int32 = -1) -> SgnError { error("not supported yet: " + what, node) }
    /// Nothing is made of an expression whose type can't be represented.
    @inline(__always) func checkType(_ id: Int32) throws(SgnError) {
        if !types.flags(body[id].type).isDisjoint(with: [.hasPack, .hasExistentialMembers]), let what = e.unsupportedPart(body[id].type) { throw unsupported(what, id) }
    }

    // MARK: Types

    var fb: BridgedFunction { f.bridged }
    func environment(_ t: BridgedASTType) -> BridgedASTType { sig.isNull ? t : sig.mapTypeIntoEnvironment(t) }
    /// The formal type in the function's environment.
    func formal(_ t: SwlType) -> BridgedASTType { e.enter(body, sig); return environment(e.type(t)) }
    /// How a value of the type is held by itself.
    func lowered(_ t: SwlType) -> BridgedType { e.enter(body, sig); return BridgedType(environment(e.lowered(t, sig))) }
    func isTrivial(_ t: BridgedType) -> Bool { t.isTrivial(fb) }
    func isLoadable(_ t: BridgedType) -> Bool { t.isLoadable(fb) }
    func isLoadable(_ v: Value) -> Bool { isLoadable(v.bridged.getType()) }
    func isTrivial(_ v: Value) -> Bool { isTrivial(v.bridged.getType()) }
    func object(_ t: SwlType) -> SwlType? { sema.object(t, types) }

    // MARK: Blocks

    /// Right after another one.
    func makeBlock(after b: BasicBlock) -> BasicBlock {
        let made = module.makeBlock()
        module.insertBlock(made, in: SwiftObject(f), after: SwiftObject(b))
        return made.getAs(BasicBlock.self)
    }
    /// After the current block; at the end of its part of the function if there is none.
    func makeBlock(postmatter: Bool? = nil) -> BasicBlock {
        let made = module.makeBlock(), fp = SwiftObject(f)
        let isLast = postmatter ?? (block == nil && isInPostmatter)
        var after: SwiftObject?
        if postmatter == nil, let b = block { after = SwiftObject(b) }
        else if !isLast, let p = firstPostmatter { after = nsilBlock(SwiftObject(p)).nsilPrevious }
        else { after = fp.getAs(NsilFunctionNode.self).lastBlock }
        module.insertBlock(made, in: fp, after: after)
        let out = made.getAs(BasicBlock.self)
        if isLast, firstPostmatter == nil { firstPostmatter = out }
        return out
    }
    func erase(_ b: BasicBlock) {
        if let p = firstPostmatter, p === b { firstPostmatter = nsilBlock(SwiftObject(b)).nsilNext.map { $0.getAs(BasicBlock.self) } }
        module.eraseBlock(SwiftObject(b))
    }
    func hasPredecessors(_ b: BasicBlock) -> Bool { b.predecessors.first != nil }
    /// To the end of the function, or of its ordinary part.
    func moveToEnd(_ b: BasicBlock, isOrdinary: Bool = false) {
        let p = SwiftObject(b), fp = SwiftObject(f)
        if let q = firstPostmatter, q === b { firstPostmatter = nsilBlock(p).nsilNext.map { $0.getAs(BasicBlock.self) } }
        module.removeBlock(p)
        var after = fp.getAs(NsilFunctionNode.self).lastBlock
        if isOrdinary, let q = firstPostmatter { after = nsilBlock(SwiftObject(q)).nsilPrevious }
        module.insertBlock(p, in: fp, after: after)
    }
    func move(_ b: BasicBlock, after q: BasicBlock) {
        if b === q { return }
        if let p = firstPostmatter, p === b { firstPostmatter = nsilBlock(SwiftObject(b)).nsilNext.map { $0.getAs(BasicBlock.self) } }
        module.removeBlock(SwiftObject(b))
        module.insertBlock(SwiftObject(b), in: SwiftObject(f), after: SwiftObject(q))
    }
    /// Joins a block that ends in `br` to one that nothing else goes to; it takes that
    /// one's place. SILGenFunction::mergeCleanupBlocks
    func mergeCleanupBlocks() {
        let fp = SwiftObject(f)
        var at = fp.getAs(NsilFunctionNode.self).firstBlock
        while let p = at {
            at = nsilBlock(p).nsilNext
            let pred = p.getAs(BasicBlock.self)
            guard let br = nsilBlock(p).last?.getAs(Instruction.self) as? BranchInst else { continue }
            let next = br.targetBlock, n = SwiftObject(next)
            var others = 0
            for _ in next.predecessors { others += 1 }
            guard others == 1, next !== pred else { continue }
            var beforeNext = nsilBlock(n).nsilPrevious
            var beforePred = nsilBlock(p).nsilPrevious
            if beforePred == n { beforePred = nsilBlock(n).nsilPrevious }
            if beforeNext == p { beforeNext = nil }
            let values = Array(br.operands.map { $0.value })
            for (a, v) in zip(Array(next.arguments), values) { for u in Array(a.uses) { u.instruction.bridged.setOperand(u.index, v.bridged) } }
            module.eraseInst(SwiftObject(br))
            next.bridged.moveAllInstructionsToEnd(pred.bridged)
            module.eraseBlock(n)
            // The entry stays where it is.
            if beforePred != nil, let after = beforeNext {
                module.removeBlock(p)
                module.insertBlock(p, in: fp, after: after)
            }
            at = beforePred.map { nsilBlock($0).nsilNext } ?? fp.getAs(NsilFunctionNode.self).firstBlock
        }
    }
    func argument(_ b: BasicBlock, _ t: BridgedType, _ o: BridgedValue.Ownership = .Owned) -> Value {
        let own: BridgedValue.Ownership = t.isAddress() || isTrivial(t) ? .None : o
        return b.bridged.addBlockArgument(t, own).argument
    }
    func forwardingArgument(_ b: BasicBlock, _ t: BridgedType, _ o: Ownership) -> Value {
        b.bridged.addBlockArgument(t, isTrivial(t) ? .None : o == .none ? .Owned : o._bridged).argument
    }
    /// Continues with `b`; control falls through to it.
    func emit(_ b: BasicBlock) throws(SgnError) {
        if block != nil { try branch(b) }
        block = b
    }
    /// Continues with `b` if something goes there; removes it if not.
    @discardableResult
    func emitOrErase(_ b: BasicBlock) throws(SgnError) -> Bool {
        if !hasPredecessors(b) {
            // What falls through needs no block.
            erase(b)
            return false
        }
        try emit(b)
        return true
    }
    /// Runs `make` with instructions going to `b`, then returns to where they went.
    func at(_ b: BasicBlock, postmatter: Bool? = nil, _ make: () throws(SgnError) -> Void) throws(SgnError) {
        let saved = (block, isInPostmatter)
        block = b
        if let postmatter { isInPostmatter = postmatter }
        defer { (block, isInPostmatter) = saved }
        try make()
    }

    // MARK: Instructions

    func builder() throws(SgnError) -> BridgedBuilder {
        guard let block else { throw error("internal error: an instruction where nothing arrives") }
        return BridgedBuilder(insertAt: .endOfBlock, insertionObj: SwiftObject(block), loc: location)
    }
    @discardableResult
    func add(_ s: NsilInstSpec) throws(SgnError) -> Instruction {
        guard let block else { throw error("internal error: an instruction where nothing arrives") }
        var s = s
        s.location = location
        if let v = s.variable, s.decl == nil, !v.name.isEmpty, e.isKeepingSources { s.decl = variableDecl(v) }
        guard let made = module.append(s, to: block) else { throw error("internal error: malformed instruction \(s.kind.rawValue)") }
        return made
    }
    func value(_ s: NsilInstSpec) throws(SgnError) -> Value { try single(add(s)) }
    func single(_ i: Instruction) throws(SgnError) -> Value {
        guard let v = i as? SingleValueInstruction else { throw error("internal error: not one value") }
        return v
    }
    func single(_ i: BridgedInstruction) throws(SgnError) -> Value { try single(i.instruction) }
    func simple(_ kind: NsilInstKind, _ operands: [Value], _ type: BridgedType, _ flags: UInt32 = 0) throws(SgnError) -> Value {
        var s = NsilInstSpec(kind)
        s.operands = operands; s.types = [type]; s.flags = flags
        return try value(s)
    }
    func ends(_ kind: NsilInstKind, _ operands: [Value], _ flags: UInt32 = 0) throws(SgnError) {
        var s = NsilInstSpec(kind)
        s.operands = operands; s.flags = flags
        try add(s)
    }

    func branch(_ b: BasicBlock, _ args: [Value] = []) throws(SgnError) {
        var s = NsilInstSpec(.branchInst)
        s.operands = args; s.successors = [b]
        try add(s)
        block = nil
    }
    func condBranch(_ c: Value, _ t: BasicBlock, _ f: BasicBlock) throws(SgnError) {
        _ = try builder().createCondBranch(c.bridged, t.bridged, f.bridged)
        block = nil
    }
    func unreachable() throws(SgnError) { try ends(.unreachableInst, []); block = nil }

    func copy(_ v: Value) throws(SgnError) -> Value {
        // Taking an owned one out of its wrapper ends it, so the copy comes first.
        if isWrapped(v), v.bridged.getOwnership() == .Owned { return try unwrapped(try single(builder().createCopyValue(v.bridged))) }
        let v = try unwrapped(v)
        return isTrivial(v) ? v : try single(builder().createCopyValue(v.bridged))
    }
    func load(_ a: Value, take: Bool = false) throws(SgnError) -> Value {
        let a = try unwrapped(a), t = a.bridged.getType()
        return try single(builder().createLoad(a.bridged, isTrivial(t) ? 3 : take ? 1 : 2))
    }
    /// The same, but what is wrapped stays so.
    func loadAsIs(_ a: Value, take: Bool = false) throws(SgnError) -> Value {
        isWrapped(a) && !isTrivial(a) ? try single(builder().createLoad(a.bridged, take ? 1 : 2)) : try load(a, take: take)
    }
    func loadBorrow(_ a: Value) throws(SgnError) -> Value { try single(builder().createLoadBorrow(a.bridged)) }
    /// Into memory that has no value yet.
    func store(_ v: Value, _ a: Value) throws(SgnError) {
        let v = try unwrapped(v), a = try unwrapped(a)
        _ = try builder().createStore(v.bridged, a.bridged, isTrivial(v) ? 3 : 1)
    }
    func copyAddr(_ from: Value, _ to: Value, take: Bool, initialize: Bool) throws(SgnError) {
        let from = try unwrapped(from), to = try unwrapped(to)
        _ = try builder().createCopyAddr(from.bridged, to.bridged, take, initialize)
    }
    func destroy(_ v: Value) throws(SgnError) {
        if isTrivial(v) { return }
        if v.bridged.getType().isAddress() { _ = try builder().createDestroyAddr(v.bridged) } else { _ = try builder().createDestroyValue(v.bridged, false) }
    }
    func beginBorrow(_ v: Value, isLexical: Bool = false, fromVarDecl: Bool = false) throws(SgnError) -> Value {
        try single(builder().createBeginBorrow(v.bridged, isLexical, false, fromVarDecl))
    }
    /// `wholeVariable` is for the next one: a parameter that comes in pieces.
    func allocStack(_ t: BridgedType, _ v: BridgedSILDebugVariable? = nil, lexical: Bool = false, isFromVarDecl: Bool = true) throws(SgnError) -> Value {
        var s = NsilInstSpec(.allocStackInst)
        s.types = [t.getAddressType()]
        let v = v ?? wholeVariable, lexical = lexical || wholeVariable != nil
        wholeVariable = nil
        s.variable = v
        if t.isMoveOnly() { s.flags |= 1 << UInt32(NsilBit.moveable) }
        if lexical { s.flags |= 1 << UInt32(NsilBit.lexical) }
        if v != nil, isFromVarDecl { s.flags |= 1 << UInt32(NsilBit.fromVarDecl) }
        return try value(s)
    }
    /// Whether it is of a copyable type but not copied implicitly (`@moveOnly T`).
    func isWrapped(_ v: Value) -> Bool { v.bridged.getType().ast.node.kind == .moveOnlyWrapped }
    /// The same as a value or address of its own type.
    func unwrapped(_ v: Value) throws(SgnError) -> Value {
        guard isWrapped(v) else { return v }
        let t = v.bridged.getType(), own = BridgedType(t.ast.node.children[0], isAddress: t.isAddress())
        if t.isAddress() { return try simple(.moveOnlyWrapperToCopyableAddrInst, [v], own) }
        var s = NsilInstSpec(.moveOnlyWrapperToCopyableValueInst)
        s.operands = [v]; s.types = [own]
        s.forwardingOwnership = v.bridged.getOwnership() == .Owned ? .owned : .guaranteed
        return try value(s)
    }
    /// A copyable value or address as one that isn't copied implicitly; a value is lent, unless it is trivial.
    func wrapped(_ v: Value) throws(SgnError) -> Value {
        let t = v.bridged.getType(), own = BridgedType(ast.moveOnlyWrapped(t.ast), isAddress: t.isAddress())
        if t.isAddress() { return try simple(.copyableToMoveOnlyWrapperAddrInst, [v], own) }
        var s = NsilInstSpec(.copyableToMoveOnlyWrapperValueInst)
        s.operands = [v]; s.types = [own]; s.forwardingOwnership = isTrivial(v) ? .owned : .guaranteed
        return try value(s)
    }
    func structExtract(_ v: Value, _ i: Int) throws(SgnError) -> Value { try single(builder().createStructExtract(v.bridged, i)) }
    func structElementAddr(_ v: Value, _ i: Int) throws(SgnError) -> Value { try single(builder().createStructElementAddr(v.bridged, i)) }
    func tupleElementAddr(_ v: Value, _ i: Int) throws(SgnError) -> Value { try single(builder().createTupleElementAddr(v.bridged, i)) }
    func functionRef(_ g: Function) throws(SgnError) -> Value { try single(builder().createFunctionRef(g.bridged)) }
    func integerLiteral(_ t: BridgedASTType, _ n: Int) throws(SgnError) -> Value {
        var s = NsilInstSpec(.integerLiteralInst)
        s.types = [BridgedType(t)]
        s.payload = t.isBuiltinFixedWidthInteger(1) ? -(n & 1) : n
        return try value(s)
    }
    func builtin(_ name: String, _ type: BridgedType, _ args: [Value], _ subs: [BridgedASTType] = []) throws(SgnError) -> Value {
        var s = NsilInstSpec(.builtinInst)
        s.operands = args; s.types = [type]; s.text = ast.string(name)
        if !subs.isEmpty { s.substitutions = ast.substitutionMap(ast.genericSignature(subs.indices.map { ast.genericParam(depth: 0, index: $0) }), subs) }
        return try value(s)
    }
    func emptyTuple() throws(SgnError) -> Value { try tuple([], BridgedType(e.voidType)) }
    func tuple(_ v: [Value], _ t: BridgedType) throws(SgnError) -> Value { try simple(.tupleInst, v, t.getObjectType()) }
    func undef(_ t: BridgedType) -> Value { SwiftObject.value(nsilUndef(SwiftObject(f).getAs(NsilFunctionNode.self), t)) }
    func metatype(_ t: BridgedType) throws(SgnError) -> Value { try simple(.metatypeInst, [], t) }
    func beginAccess(_ a: Value, _ kind: Int, _ enforcement: Int, noNestedConflict: Bool = false) throws(SgnError) -> Value {
        try simple(.beginAccessInst, [a], a.bridged.getType(), UInt32(kind) << 8 | UInt32(enforcement) << 10 | (noNestedConflict ? 1 << UInt32(NsilBit.noNestedConflict) : 0))
    }
    func markUnresolved(_ v: Value, _ kind: Int, isStrict: Bool = false) throws(SgnError) -> Value {
        try single(builder().createMarkUnresolvedNonCopyableValue(v.bridged, kind, isStrict))
    }
    func debugValue(_ v: Value, _ name: String, isLet: Bool, argument: Int = 0) throws(SgnError) {
        var s = NsilInstSpec(.debugValueInst)
        s.operands = [v]
        s.variable = debugVariable(name, isLet: isLet, argument: argument)
        if v.bridged.getType().isAddress() { s.flags |= 1 << UInt32(NsilBit.deref) }
        if v.bridged.getType().isMoveOnly() { s.flags |= 1 << UInt32(NsilBit.moveable) }
        try add(s)
    }
    func debugVariable(_ name: String, isLet: Bool, argument: Int = 0) -> BridgedSILDebugVariable {
        var v = BridgedSILDebugVariable()
        v.name = ast.string(name)
        v.constant = isLet
        v.argumentNumber = argument
        return v
    }

    // MARK: Cleanups

    @discardableResult
    func push(_ a: SgnCleanup.Action, _ state: SgnCleanup.State = .active) -> SgnCleanupHandle {
        cleanupSerial += 1
        cleanups.append(SgnCleanup(action: a, state: state, serial: cleanupSerial))
        return SgnCleanupHandle(index: Int32(cleanups.count - 1), serial: cleanupSerial)
    }
    private func check(_ h: SgnCleanupHandle) throws(SgnError) {
        guard h.index >= 0, Int(h.index) < cleanups.count, cleanups[Int(h.index)].serial == h.serial else { throw error("internal error: a cleanup is gone") }
    }
    func state(_ h: SgnCleanupHandle) throws(SgnError) -> SgnCleanup.State { try check(h); return cleanups[Int(h.index)].state }
    func set(_ h: SgnCleanupHandle, _ s: SgnCleanup.State) throws(SgnError) { try check(h); cleanups[Int(h.index)].state = s }
    /// The value goes elsewhere: what would have destroyed it doesn't.
    func forward(_ h: SgnCleanupHandle) throws(SgnError) {
        if h.index < 0 { return }
        try set(h, try state(h) == .persistentlyActive ? .dormant : .dead)
    }

    /// Runs the active cleanups down to `depth`, which stay.
    func emitCleanups(to depth: Int, isUnwind: Bool = false) throws(SgnError) {
        var i = cleanups.count - 1
        while i >= depth {
            if i < cleanups.count, block != nil, cleanups[i].state == .active || cleanups[i].state == .persistentlyActive {
                try run(cleanups[i].action, isUnwind)
            }
            i -= 1
        }
    }
    func hasActiveCleanups(above depth: Int) -> Bool { cleanups[min(depth, cleanups.count)...].contains { $0.state == .active || $0.state == .persistentlyActive } }
    /// The end of a scope.
    func popCleanups(to depth: Int) throws(SgnError) {
        while cleanups.count > depth {
            let c = cleanups.removeLast()
            if block != nil, c.state == .active || c.state == .persistentlyActive { try run(c.action, false) }
        }
    }
    func branchThroughCleanups(_ d: SgnJumpDest, _ args: [Value] = [], isUnwind: Bool = false) throws(SgnError) {
        let own = ending
        if d.end >= 0 { ending = d.end }
        defer { ending = own }
        try emitCleanups(to: d.depth, isUnwind: isUnwind)
        if block != nil { try branch(d.block, args) }
    }
    func dest(postmatter: Bool? = nil) -> SgnJumpDest { SgnJumpDest(block: makeBlock(postmatter: postmatter), depth: cleanups.count) }

    private func run(_ a: SgnCleanup.Action, _ isUnwind: Bool) throws(SgnError) {
        let place = location
        defer { location = place }
        if ending >= 0 { move(to: ending, isCleanup: true) }
        switch a {
        case .destroyValue(let v), .destroyAddr(let v), .destroy(let v): try destroy(v)
        case .deallocStack(let v): try ends(.deallocStackInst, [v])
        case .deallocBox(let v): try ends(.deallocBoxInst, [v])
        case .deallocRef(let v): try ends(.deallocRefInst, [v])
        case .endBorrow(let v): try ends(.endBorrowInst, [v])
        case .endAccess(let v): try ends(.endAccessInst, [v])
        case .endLifetime(let v): try ends(.endLifetimeInst, [v])
        case .endFormalScope(let v): try ends(.endFormalScopeInst, [v])
        case .endLet(let v):
            try ends(.endFormalScopeInst, [v])
            if v.bridged.getType().isAddress() { _ = try builder().createDestroyAddr(v.bridged) } else if !isTrivial(v) { try destroy(v) } else {
                // Not for what no instruction for the variable made, like a metatype.
                if let i = v.definingInstruction, !(i is MoveValueInst), !(i is BeginBorrowInst) { return }
                try ends(.extendLifetimeInst, [v])
            }
        case .endBox(let address, let borrow, let box):
            try ends(.endFormalScopeInst, [address])
            if let borrow { try ends(.endBorrowInst, [borrow]) }
            try destroy(box)
        case .endApply(let v): _ = try builder().createEndApply(v.bridged)
        case .abortOrEndApply(let v, let lent):
            for b in lent.reversed() {
                try ends(.endBorrowInst, [b])
                try destroy((b as! BeginBorrowInst).borrowedValue)
            }
            if isUnwind { _ = try builder().createAbortApply(v.bridged) } else { _ = try builder().createEndApply(v.bridged) }
        case .custom(let make): try make(self, isUnwind)
        case .nothing: break
        }
    }

    // MARK: Scopes

    /// A scope of its own for what `make` opens.
    func scope<T>(_ make: () throws(SgnError) -> T) throws(SgnError) -> T {
        let depth = cleanups.count, access = accesses.count
        let out = try make()
        try endAccesses(to: access)
        try popCleanups(to: depth)
        return out
    }
    /// A scope that hands out one value with its cleanup (Scope::popPreservingValue).
    func preserving(_ make: () throws(SgnError) -> SgnValue) throws(SgnError) -> SgnValue {
        let depth = cleanups.count, access = accesses.count
        let v = try make()
        return try pop(depth, access, keeping: v)
    }
    func pop(_ depth: Int, _ access: Int, keeping v: SgnValue) throws(SgnError) -> SgnValue {
        guard let value = v.value, v.hasCleanup, Int(v.cleanup.index) >= depth else {
            try endAccesses(to: access)
            try popCleanups(to: depth)
            return v
        }
        let action = cleanups[Int(v.cleanup.index)].action
        try forward(v.cleanup)
        if v.isAddress, !v.isLValue {
            // The memory it is in goes with the scope (lifetimeExtendAddressOnlyRValueSubValues).
            var s = NsilInstSpec(.allocBoxInst)
            s.types = [BridgedType(e.opaqueBox(value.bridged.getType().ast))]
            let box = try self.value(s), b = isLexical(value.bridged.getType()) ? try beginBorrow(box, isLexical: true) : box, to = try projectBox(b)
            try copyAddr(value, to, take: true, initialize: true)
            try endAccesses(to: access)
            try popCleanups(to: depth)
            push(.custom { (s, _) throws(SgnError) in
                if b !== box { try s.ends(.endBorrowInst, [b]) }
                try s.ends(.deallocBoxInst, [box])
            })
            return SgnValue(to, push(.destroy(to)))
        }
        try endAccesses(to: access)
        try popCleanups(to: depth)
        return SgnValue(value, push(action), isLValue: v.isLValue)
    }
    /// FormalEvaluationScope: the accesses that `make` starts end after it.
    func evaluation<T>(_ make: () throws(SgnError) -> T) throws(SgnError) -> T {
        let access = accesses.count
        let out = try make()
        try endAccesses(to: access)
        return out
    }
    func endAccesses(to depth: Int) throws(SgnError) {
        let place = location, end = ending
        defer { location = place; ending = end }
        while accesses.count > depth {
            let a = accesses.removeLast()
            if e.isKeepingSources, let p = a.place { location = p.getCleanupLocation(); ending = -1 }
            if a.isFinished { continue }
            // Dead: ended early.
            guard a.cleanup.index >= 0 else { if block != nil { try a.finish?(self) }; continue }
            let s = try state(a.cleanup)
            let action = cleanups[Int(a.cleanup.index)].action
            if s == .dead { continue }
            try set(a.cleanup, .dead)
            if block == nil { continue }
            if let finish = a.finish { try finish(self) } else { try run(action, false) }
        }
    }
    @discardableResult
    func access(_ a: SgnCleanup.Action, finish: ((SgnFunction) throws(SgnError) -> Void)? = nil) -> SgnCleanupHandle {
        let h = push(a)
        accesses.append(SgnAccess(cleanup: h, place: location, finish: finish))
        return h
    }

    // MARK: Managed values

    /// +1, with a cleanup unless it is trivial.
    func managed(_ v: Value) -> SgnValue { isTrivial(v) || v.bridged.getOwnership() == .None && !v.bridged.getType().isAddress() ? SgnValue(v) : SgnValue(v, push(.destroy(v))) }
    /// Takes the value out: it is the caller's now.
    func forward(_ v: SgnValue) throws(SgnError) -> Value {
        guard let value = v.value else { throw error("internal error: a value that went elsewhere") }
        try forward(v.cleanup)
        return value
    }
    func isPlusOne(_ v: SgnValue) -> Bool {
        if v.hasCleanup || v.isInContext { return true }
        guard let value = v.value else { return true }
        return isTrivial(value) || !value.bridged.getType().isAddress() && value.bridged.getOwnership() == .None
    }
    func plusOne(_ v: SgnValue) throws(SgnError) -> SgnValue {
        if isPlusOne(v) { return v }
        let value = v.value!, t = value.bridged.getType()
        if t.isAddress() {
            if isLoadable(t) { return managed(try load(value)) }
            let to = try temporary(t)
            try copyAddr(value, to, take: false, initialize: true)
            return SgnValue(to, push(.destroy(to)))
        }
        return managed(try copy(value))
    }
    /// +0, for as long as the expression around it lasts.
    func borrowed(_ v: SgnValue) throws(SgnError) -> SgnValue {
        guard let value = v.value, v.hasCleanup, !value.bridged.getType().isAddress(), !isTrivial(value) else { return SgnValue(v.value!) }
        let b = try beginBorrow(value)
        access(.endBorrow(b))
        return SgnValue(b)
    }
    /// The same until the scope's end.
    func scopeBorrowed(_ v: SgnValue) throws(SgnError) -> SgnValue {
        guard let value = v.value, v.hasCleanup, !value.bridged.getType().isAddress(), !isTrivial(value) else { return SgnValue(v.value!) }
        let b = try beginBorrow(value)
        push(.endBorrow(b))
        return SgnValue(b)
    }
    /// Memory that is freed at the scope's end.
    func temporary(_ t: BridgedType) throws(SgnError) -> Value {
        let a = try allocStack(t)
        push(.deallocStack(a))
        return a
    }
    /// The value in memory (ManagedValue::materialize).
    /// `isMarked`: for what checks noncopyable values, as a place of its own.
    func materialize(_ v: SgnValue, isMarked: Bool = false) throws(SgnError) -> SgnValue {
        let value = v.value!, t = value.bridged.getType()
        if t.isAddress() { return v }
        var a = try temporary(t)
        if isMarked, t.isMoveOnly() { a = try markUnresolved(a, 1) }
        if v.hasCleanup {
            try store(try forward(v), a)
            return SgnValue(a, push(.destroy(a)))
        }
        if isTrivial(value) || value.bridged.getOwnership() == .None {
            _ = try builder().createStore(value.bridged, a.bridged, 3)
            return SgnValue(a)
        }
        // Only lent: so is the copy in memory.
        let b = try single(builder().createStoreBorrow(value.bridged, a.bridged))
        push(.endBorrow(b))
        return SgnValue(b)
    }
}

extension BridgedASTType {
    /// isAnyClassReferenceType
    var sgnIsReference: Bool {
        switch node.kind {
        case .builtinNativeObject, .builtinBridgeObject, .box: return true
        default: return getClassOrBoundClass() != nil || archetypeRequiresClass() || isClassExistential()
        }
    }
}
extension BridgedType {
    func nsilHasPayload(_ i: Int, _ f: BridgedFunction) -> Bool { getEnumCasePayload(i, f).opaqueValue != nil }
    var sgnCaseCount: Int {
        var i = getFirstEnumCaseIterator(), n = 0
        while !isEndCaseIterator(i) { i = i.getNext(); n += 1 }
        return n
    }
}

extension SwiftObject {
    static func value(_ p: SwiftObject) -> Value { BridgedValue(obj: p).value }
}

extension SwlSema {
    /// What is inside of an optional.
    func object(_ t: SwlType, _ types: SwlTypes) -> SwlType? {
        guard types.kind(t) == .nominal, let d = known("Optional"), types.payload(t) == d.id, types.operandCount(t) == 1 else { return nil }
        return types.typeOperand(t, 0)
    }
}
