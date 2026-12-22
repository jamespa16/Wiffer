// "definite-init": every variable is initialised before it is used, exactly one store to a
// `let`, and every property before `self` is (lib/SILOptimizer/Mandatory/
// DefiniteInitialization.cpp). Stores that may be the first or a later one are resolved, if
// necessary at run time with a control variable, and so are destroys of what may not have a
// value. The messages are in sopt_mand_init_diagnose.swift.

enum SoptInitState { case no, yes, partial }

private func soptMerge(_ a: SoptInitState?, _ b: SoptInitState?) -> SoptInitState? {
  guard let a, let b else { return a ?? b }
  return a == b ? a : .partial
}

/// For each element whether it has a value; nil: not known (yet).
typealias SoptInitStates = [SoptInitState?]

extension Array where Element == SoptInitState? {
  func isAll(_ s: SoptInitState) -> Bool { allSatisfy { $0 == s } }
  func hasAny(_ s: SoptInitState) -> Bool { contains { $0 == s } }
}

private struct SoptInitBlock {
  /// Something in the block initialises, or has to be checked as if it did.
  var hasNonLoadUse = false, isInWorkList = false
  /// What the block itself decides, and what holds at its end.
  var local: SoptInitStates, out: SoptInitStates
  /// Whether the box has `self` again after `self.init` or `super.init` has taken it.
  var localSelf: SoptInitState? = nil, outSelf: SoptInitState? = nil

  init(_ n: Int) { local = Array(repeating: nil, count: n); out = local }

  var hasUnknown: Bool { outSelf == nil || out.contains { $0 == nil } }

  mutating func setUnknownToNo() {
    for i in local.indices { if local[i] == nil { local[i] = .no }; if out[i] == nil { out[i] = .no } }
    if localSelf == nil { localSelf = .no }
    if outSelf == nil { outSelf = .no }
  }

  /// True if that changes something.
  mutating func merge(from p: SoptInitBlock) -> Bool {
    var changed = false
    func step(_ out: inout SoptInitState?, _ local: SoptInitState?, _ pred: SoptInitState?) {
      let r = local ?? soptMerge(out, pred)
      if r != nil && r != out { out = r; changed = true }
    }
    for i in out.indices { step(&out[i], local[i], p.out[i]) }
    step(&outSelf, localSelf, p.outSelf)
    return changed
  }
}

final class SoptInitChecker {
  let memory: SoptInitMemory
  let f: Function
  let c: FunctionPassContext
  private(set) var uses: [SoptInitUse]
  private var destroys: [Instruction?]
  private let storesToSelf: [Instruction]
  private var blocks: [SoptInitBlock] = [], blockIndex: [SwiftObject: Int] = [:]
  /// What isn't just a load, by instruction: indices in `uses`.
  private var nonLoads: [SwiftObject: [Int]] = [:]
  private var toUpdate: [Int] = []
  private var conditionalDestroys: [(destroy: Int, states: SoptInitStates, isSelfInitialized: SoptInitState)] = []

  private var hasConditionalInit = false, hasConditionalDestroy = false, hasConditionalSelf = false

  // sopt_mand_init_diagnose.swift
  var wantsCrossModuleDiagnostic: Bool
  /// One error per place.
  var errors: [Location] = []
  var reachable: Set<SwiftObject> = []
  var hasSuggestedInit = false

  init(_ m: SoptInitMemory, _ c: FunctionPassContext) {
    memory = m
    f = m.function
    self.c = c
    let u = soptCollectInitUses(m)
    uses = u.uses
    destroys = u.destroys
    storesToSelf = u.storesToSelf
    wantsCrossModuleDiagnostic = m.mark.kind == .crossModuleRootSelf
    for (n, u) in uses.enumerated() {
      switch u.kind {
      case .load, .loadForTypeOfSelf, .typeOfSelf, .escape, .flowSensitiveSelfIsolation: continue
      default: break
      }
      nonLoads[SwiftObject(u.inst!), default: []].append(n)
      let b = block(u.inst!.parentBlock)
      blocks[b].hasNonLoadUse = true
      // Uses that aren't stores are checked, so after them there is a value, too.
      for i in u.elements { blocks[b].local[i] = .yes; blocks[b].out[i] = .yes }
    }
    for i in storesToSelf {
      let b = block(i.parentBlock)
      blocks[b].localSelf = .yes
      blocks[b].outSelf = .yes
    }
    let b = block(m.mark.parentBlock)
    blocks[b].hasNonLoadUse = true
    blocks[b].setUnknownToNo()
  }

  private func block(_ b: BasicBlock) -> Int {
    if let i = blockIndex[SwiftObject(b)] { return i }
    blocks.append(SoptInitBlock(memory.numElements))
    blockIndex[SwiftObject(b)] = blocks.count - 1
    return blocks.count - 1
  }

  // MARK: What is initialised where

  private func solvePredecessors(of b: BasicBlock) {
    var work: [(block: BasicBlock, index: Int)] = [], next = 0
    func add(_ p: BasicBlock) {
      let i = block(p)
      if blocks[i].isInWorkList || !blocks[i].hasUnknown { return }
      blocks[i].isInWorkList = true
      work.append((p, i))
    }
    for p in b.predecessors { add(p) }
    while next < work.count {
      let w = work[next].block
      next += 1
      for p in w.predecessors { add(p) }
    }
    var changed = !work.isEmpty
    while changed {
      changed = false
      for (w, i) in work.reversed() {
        for p in w.predecessors where blocks[i].merge(from: blocks[block(p)]) { changed = true }
        blocks[i].isInWorkList = false
      }
    }
  }

  /// The states of some elements before an instruction; those of the others mean nothing.
  func states(at i: Instruction, _ elements: Range<Int>) -> SoptInitStates {
    var result = SoptInitStates(repeating: nil, count: memory.numElements)
    if elements.isEmpty { return result }
    let b = i.parentBlock
    var needed = [Bool](repeating: false, count: result.count), left = elements.count
    for e in elements { needed[e] = true }
    if blocks[block(b)].hasNonLoadUse {
      var at = i.previous
      while let x = at {
        at = x.previous
        if x == memory.value {
          for e in elements { result[e] = needed[e] ? .no : .yes }
          return result
        }
        guard let all = nonLoads[SwiftObject(x)] else { continue }
        for u in all { for e in uses[u].elements where needed[e] { needed[e] = false; left -= 1 } }
        if left == 0 { return SoptInitStates(repeating: .yes, count: result.count) }
      }
    }
    solvePredecessors(of: b)
    for p in b.predecessors {
      let out = blocks[block(p)].out
      for e in result.indices { result[e] = soptMerge(result[e], out[e]) }
    }
    // Nothing is known in a cycle that can't be reached.
    for e in elements where !needed[e] || result[e] == nil { result[e] = .yes }
    return result
  }

  func firstUninitialized(at i: Instruction, _ elements: Range<Int>) -> Int? {
    let s = states(at: i, elements)
    return elements.first { s[$0] != .yes }
  }

  private var allElements: Range<Int> { 0 ..< memory.numElements }

  /// Whether the box has `self`. `no` where the other initialiser has thrown: it took `self`.
  func selfState(at i: Instruction) -> SoptInitState {
    let b = i.parentBlock
    if let s = blocks[block(b)].localSelf { return s }
    solvePredecessors(of: b)
    var r: SoptInitState? = nil
    for p in b.predecessors { r = soptMerge(r, blocks[block(p)].outSelf) }
    return r ?? .yes
  }

  struct Answer {
    var isInitialized = true, isUninitialized = true
    var isSuperInitDone = true
    /// `self` is gone: the other initialiser was called and has thrown.
    var isSelfConsumed = false
  }

  func check(_ u: SoptInitUse) -> Answer {
    var r = Answer()
    let s = states(at: u.inst!, u.elements)
    if u.elements.upperBound == memory.numElements && memory.isAnyDerivedSelf && s.last! != .yes { r.isSuperInitDone = false }
    for e in u.elements {
      if s[e] != .yes { r.isInitialized = false }
      if s[e] != .no { r.isUninitialized = false }
    }
    if r.isInitialized && isSelfConsumed(at: u.inst!) { r.isInitialized = false; r.isSelfConsumed = true }
    return r
  }

  private func isSelfConsumed(at i: Instruction) -> Bool {
    memory.isNonRootClassSelf && selfState(at: i) != .yes && states(at: i, allElements).isAll(.yes)
  }

  // MARK: The uses

  func run() {
    // Upstream adds hop_to_executor where `self` is complete.
    if memory.isSelf, f.isAsync, let k = memory.type.nominal as? ClassDecl, k.nsilFlags.contains(.isActor) { report("an async initialiser of an actor") }
    var n = 0
    while n < uses.count {
      let u = uses[n]
      if let i = u.inst {
        switch u.kind {
        // SILGen knows what it does when it makes an initialisation.
        case .initialization, .assign, .set: break
        // SILGen's variables of trivial type may have several lives (`for`).
        case .initOrAssign where i is StoreInst: break
        case .initOrAssign, .partialStore: checkStore(n)
        case .load, .indirectIn:
          let a = check(u)
          if !a.isInitialized { diagnoseLoad(u, a) }
          else if let x = i as? AssignOrInitInst, u.field == nil { diagnoseSecondInit(x); uses[n].kind = .set; toUpdate.append(n) }
        case .inOutArgument, .inOutSelfArgument: checkInOut(u)
        case .escape:
          let a = check(u)
          if !a.isInitialized { diagnoseEscape(u, a) }
        case .selfInit: checkSelfInit(n)
        case .loadForTypeOfSelf, .typeOfSelf: if !check(u).isInitialized { replaceTypeOfSelf(n) }
        case .flowSensitiveSelfIsolation: replaceIsolation(n)
        }
      }
      n += 1
    }
    if !errors.isEmpty {
      // The checker of noncopyable types would only repeat them.
      let ignore = f.bridged.node.module.ast.string("sil.optimizer.moveonly.diagnostic.ignore")
      if !f.bridged.node.nsilSemanticsAttrs.contains(where: { $0.isSame(ignore) }) { f.bridged.node.nsilSemanticsAttrs.append(ignore) }
      return
    }
    if memory.mark.kind == .indirectResult && !checkResult() { return }
    if !memory.type.isTrivial(in: f) { for n in destroys.indices { resolveDestroy(n) } }

    var control: Value? = nil
    if hasConditionalInit || hasConditionalDestroy || hasConditionalSelf {
      control = resolveConditionalInits()
      switch memory.value.operands[0].value {
      case let s as AllocStackInst: s.setDynamicLifetime(c)
      case let b as AllocBoxInst: b.setDynamicLifetime(c)
      default: break
      }
      if memory.type.isMoveOnly { diagnose(.noncopyable_dynamic_lifetime_unsupported, [], at: memory.value.location) }
    }
    resolveConditionalDestroys(control)
    for n in toUpdate { update(n) }
  }

  private func checkStore(_ n: Int) {
    let u = uses[n], i = u.inst!
    let s = states(at: i, u.elements)
    let isInitialized = u.elements.allSatisfy { s[$0] == .yes }, isUninitialized = u.elements.allSatisfy { s[$0] == .no }
    if isSelfConsumed(at: i) { diagnoseConsumed(i); return }
    if u.kind == .partialStore && !isInitialized { diagnoseInit(u, .struct_not_fully_initialized); return }
    let isWhole = isStoreToAll(i)
    // A second store to a `let`. `self = ...` in a struct's initialiser replaces it all.
    if (u.kind == .partialStore || !isUninitialized) && !(isWhole && memory.isStructSelf),
       diagnoseLetStore(u, s) { return }
    if !isInitialized && wantsCrossModuleDiagnostic && !isWhole { diagnoseCrossModule(i, isUninitialized: isUninitialized) }

    func isAllInitialized() -> Bool { firstUninitialized(at: i, allElements) == nil }
    let a = i as? AssignOrInitInst
    if isUninitialized {
      uses[n].kind = a != nil && u.count == 0 && isAllInitialized() ? .set : .initialization
    } else if isInitialized {
      if let a {
        diagnoseSecondInit(a)
        uses[n].kind = isAllInitialized() ? .set : .assign
      } else { uses[n].kind = .assign }
    } else {
      // That depends on the way here. For trivial types it makes no difference, except that a
      // root class's partial instance is destroyed differently from a complete one.
      if memory.isRootClassSelf || !isTrivial(u) { hasConditionalInit = true }
      return
    }
    toUpdate.append(n)
  }

  /// Without a setter there is only the first value.
  private func diagnoseSecondInit(_ a: AssignOrInitInst) {
    if a.setter is Undef { diagnose(.immutable_property_already_initialized, [a.soptPropertyName], at: a.location) }
  }

  private func isStoreToAll(_ i: Instruction) -> Bool {
    var a: Value
    switch i {
    case let x as CopyAddrInst: a = x.destination
    case let x as MarkUnresolvedMoveAddrInst: a = x.destination
    case let x as AssignInst: a = x.destination
    default: return false
    }
    if let b = a as? BeginAccessInst { a = b.address }
    if let p = a as? ProjectBoxInst { a = p.box }
    return a == memory.value
  }

  /// All of it is of trivial type and isn't stored by a function.
  private func isTrivial(_ u: SoptInitUse) -> Bool {
    if u.inst is AssignOrInitInst { return false }
    return u.elements.allSatisfy { $0 != memory.numMemoryElements && memory.type(of: $0)?.isTrivial(in: f) ?? false }
  }

  private func checkSelfInit(_ n: Int) {
    let u = uses[n], i = u.inst!, s = states(at: i, allElements)
    if s.last! != .no {
      if selfState(at: i) != .yes { diagnoseConsumed(i) }
      else if shouldDiagnose(i) { diagnose(.selfinit_multiple_times, [memory.isDelegating ? "1" : "0"], at: i.location) }
      return
    }
    if memory.isDelegating { if i is AssignInst || i is AssignOrInitInst { toUpdate.append(n) } }
    else if s.dropLast().contains(where: { $0 != .yes }) {
      diagnoseInit(u, i.location.soptHasSource ? .ivar_not_initialized_at_superinit : .ivar_not_initialized_at_implicit_superinit)
    }
  }

  /// The metatype that the initialiser has got is the type of what it will make.
  private func replaceTypeOfSelf(_ n: Int) {
    let i = uses[n].inst!, load = i as? LoadBorrowInst
    let metatype = i as? ValueMetatypeInst ?? load!.uses.lazy.compactMap { $0.instruction as? ValueMetatypeInst }.first!
    guard var argument: Value = f.selfArgument else { return }
    if argument.type != metatype.type {       // T.Type and @dynamic_self T.Type
      argument = Builder(before: metatype, c).createUncheckedTrivialBitCast(from: argument, to: metatype.type)
    }
    metatype.replace(with: argument, c)
    uses[n].inst = nil
    guard let load, load.uses.allSatisfy({ $0.instruction is EndBorrowInst }) else { return }
    for u in Array(load.uses) { c.erase(instruction: u.instruction) }
    c.erase(instruction: load)
  }

  /// `#isolation` in an actor's initialiser: `self` when it is complete, before that nil.
  private func replaceIsolation(_ n: Int) {
    let b = uses[n].inst as! BuiltinInst, make = Builder(before: b, c), optional = b.type
    if b.id == .FlowSensitiveDistributedSelfIsolation { report("the isolation of a distributed actor's initialiser"); return }
    var actor: Value? = nil
    if check(uses[n]).isInitialized {
      let a = b.operands[0].value
      let own: Value = a.type.isAddress ? make.createLoad(fromAddress: a, ownership: .copy) : make.createCopyValue(operand: a)
      actor = make.createInitExistentialRef(instance: own, existentialType: optional.bridged.getEnumCasePayload(1, f.bridged).type,
                                            formalConcreteType: own.type.canonicalType, conformances: ConformanceArray(bridged: BridgedConformanceArray(b.substitutionMap.conformances.map { $0.bridged })))
    }
    b.replace(with: make.createEnum(caseIndex: actor == nil ? 0 : 1, payload: actor, enumType: optional), c)
    uses[n].inst = nil
  }

  func report(_ what: String) { c.bridgedPassContext.context.manager.report(what + " is not supported", f) }

  /// `initializes:` of an init accessor: the results have to be initialised on all ways.
  private func checkResult() -> Bool {
    if memory.type.isTuple && memory.type.soptElementCount == 0 { return true }
    var isGood = true
    func missing() {
      isGood = false
      diagnose(.ivar_not_initialized_by_init_accessor, ["'" + memory.name(of: 0).text + "'"], at: f.location)
    }
    if uses.isEmpty { missing(); return false }
    // As upstream: from the block that returns to the end of the function.
    var isAfterReturn = false
    for b in f.blocks {
      if b.terminator is ReturnInst { isAfterReturn = true }
      if isAfterReturn && !(b.terminator is UnreachableInst),
         !check(SoptInitUse(inst: b.terminator, kind: .load, first: 0, count: 1)).isInitialized { missing() }
    }
    return true
  }

  // MARK: Marking the stores

  /// SILGen makes a dynamic access for the first store to a `var`. Nothing else can access it yet.
  private func setInitAccess(_ a: Value) {
    if let b = a as? BeginAccessInst, b.enforcement == .dynamic {
      b.set(enforcement: .static, context: c)
      if b.accessKind == .modify { b.set(accessKind: .`init`, context: c) }
    }
    var m = a
    while let b = m as? BeginAccessInst { m = b.address }
    // The old value isn't consumed, because there is none.
    if let m = m as? MarkUnresolvedNonCopyableValueInst, m.checkKind == .assignableButNotConsumable {
      m.bridged.node.flags[NsilBit.kind] = MarkUnresolvedNonCopyableValueInst.CheckKind.initableButNotConsumable.rawValue
    }
  }

  private func update(_ n: Int) {
    let u = uses[n], isInit = u.kind == .initialization || u.kind == .selfInit
    guard let i = u.inst else { return }
    switch i {
    case let x as CopyAddrInst:
      x.set(isInitializationOfDestination: isInit, c)
      if isInit { setInitAccess(x.destination) }
    case is StoreWeakInst, is StoreUnownedInst:
      c.notifyInstructionsChanged()
      i.bridged.CopyAddrInst_setIsInitializationOfDest(isInit)
    case let x as TupleAddrConstructorInst:
      x.set(isInitializationOfDestination: isInit, c)
      if isInit { setInitAccess(x.destinationOperand.value) }
    case let x as AssignInst:
      uses[n].inst = nil
      if memory.isClassSelf && u.kind == .selfInit { x.set(ownership: .reinitialize, c) } else {
        x.set(ownership: isInit ? .initialize : .reassign, c)
        if isInit { setInitAccess(x.destination) }
      }
    case let x as AssignOrInitInst:
      uses[n].inst = nil
      c.notifyInstructionsChanged()
      if u.kind == .assign, let d = u.field, let k = x.soptProperty?.nsilInitAccessor?.initializes.firstIndex(where: { $0 === d }) {
        x.bridged.AssignOrInitInst_addInitialized(k)
      }
      x.bridged.AssignOrInitInst_setMode(u.kind == .set ? 2 : 1)
    default: break
    }
  }

  // MARK: Destroys

  private func builder(_ i: Instruction, _ l: Location) -> Builder { Builder(before: i, location: l.withScope(of: i.location), c) }

  /// Frees memory whose fields have no values (any more), before `at`. `isConsumed`: the
  /// instance of a class is gone; only its box is left.
  private func destroyUninitialized(_ d: Instruction, isConsumed: Bool, before at: Instruction) {
    let b = Builder(before: at, location: d.location, c)
    var box = d.operands[0].value as? MarkUninitializedInst
    if !(box?.operand.value is AllocBoxInst) { box = nil }
    if memory.isClassSelf && !isConsumed {
      var p: Value = box?.uses.singleUser(ofType: ProjectBoxInst.self) ?? d.operands[0].value
      if p.type.isAddress { p = b.createLoad(fromAddress: p, ownership: .take) }
      if let u = p as? UpcastInst { p = b.createUncheckedRefCast(from: p, to: u.operand.value.type) }
      // An inherited convenience initialiser may have got an instance of a subclass.
      let metatype: SingleValueInstruction = memory.isDelegating
        ? b.bridged.createValueMetatype(p.bridged).instruction as! SingleValueInstruction
        : b.createMetatype(ofInstanceType: memory.type.canonicalType, representation: .thick)
      if !memory.isDelegating, let k = memory.type.nominal as? ClassDecl, k.nsilFlags.contains(.isActor) { report("a failing initialiser of an actor") }
      _ = b.bridged.createDeallocPartialRef(p.bridged, metatype.bridged)
    }
    if let box { destroys.append(b.bridged.createDeallocBox(box.bridged).instruction) }
  }

  private func erase(_ n: Int) {
    c.erase(instruction: destroys[n]!)
    destroys[n] = nil
  }

  private func resolveDestroy(_ n: Int) {
    guard let d = destroys[n], !(d is DeallocStackInst || d is DeallocBoxInst || d is DeallocRefInst || d is DeallocPartialRefInst) else { return }
    let s = states(at: d, allElements), isInSelf = memory.isNonRootClassSelf ? selfState(at: d) : .yes
    if s.isAll(.yes) && isInSelf == .yes { return }
    // The other initialiser took `self` and has thrown.
    if s.isAll(.yes) && isInSelf == .no { destroyUninitialized(d, isConsumed: true, before: d); erase(n); return }
    if s.isAll(.no) && isInSelf == .no { destroyUninitialized(d, isConsumed: false, before: d); erase(n); return }
    if s.hasAny(.partial) { hasConditionalDestroy = true }
    if isInSelf == .partial { hasConditionalSelf = true }
    conditionalDestroys.append((n, s, isInSelf))
  }

  /// Splits the block before `at`: two new blocks in between, each with only a branch.
  private func split(_ condition: Value, before at: Instruction, _ l: Location) -> (yes: Instruction, no: Instruction) {
    let start = at.parentBlock, l = l.withScope(of: at.location)
    let rest = c.splitBlock(before: at)
    let no = c.createBlock(after: start), yes = c.createBlock(after: start)
    let y = Builder(atEndOf: yes, location: l, c).createBranch(to: rest)
    let n = Builder(atEndOf: no, location: l, c).createBranch(to: rest)
    Builder(atEndOf: start, location: l, c).createCondBranch(condition: condition, trueBlock: yes, falseBlock: no)
    return (y, n)
  }

  private func destroyElement(_ e: Int, before at: Instruction, _ l: Location) -> Value {
    let b = builder(at, l)
    var scopes: [(value: Value, scope: SoptInitMemory.Scope)] = []
    let a = memory.address(of: e, b, &scopes)
    if let d = soptDestroyAddr(a, b, before: at, c) { destroys.append(d) }
    for (v, s) in scopes.reversed() {
      if s == .borrow { b.createEndBorrow(of: v) } else { b.createEndAccess(beginAccess: v as! BeginAccessInst) }
    }
    return a
  }

  private func destroyElements(_ d: Instruction, _ s: SoptInitStates, _ control: Value?, before at: Instruction) {
    if memory.isClassSelf && memory.isDelegating { return }
    let previous = d.previous, l = d.location
    for e in 0 ..< memory.numMemoryElements {
      if s[e] == .no { continue }
      if s[e] == .yes { _ = destroyElement(e, before: at, l); continue }
      let ways = split(testBit(e, control!, builder(at, l)), before: at, l)
      let a = destroyElement(e, before: ways.yes, l)
      moveEndBorrow(of: a, from: previous, before: at)
    }
  }

  /// SILGen ends the borrow of a variable's box just before it destroys the box. The address in
  /// the box is now used after that.
  private func moveEndBorrow(of a: Value, from previous: Instruction?, before at: Instruction) {
    guard let borrow = (a as? ProjectBoxInst)?.box as? BeginBorrowInst else { return }
    var found: EndBorrowInst? = nil, i = previous
    while let x = i {
      if let e = x as? EndBorrowInst, e.borrow == borrow { found = e }
      i = x.previous
    }
    found?.move(before: at, c)
  }

  /// `super.init` or `self.init` was called; whether it has thrown is only known at run time.
  private func destroyUnlessConsumed(_ d: Instruction, _ control: Value, before at: Instruction) {
    let ways = split(testBit(memory.numElements, control, builder(at, d.location)), before: at, d.location)
    d.move(before: ways.yes, c)
    destroyUninitialized(d, isConsumed: true, before: ways.no)
  }

  private func resolveConditionalDestroys(_ control: Value?) {
    for (n, s, isInSelf) in conditionalDestroys {
      let d = destroys[n]!, l = d.location
      if !memory.isNonRootClassSelf {
        if memory.isClassSelf && s.hasAny(.partial) {
          // If all properties have a value, `self` may have been used: its deinit has to run. What
          // follows `d` goes on where it was.
          let ways = split(testAllBits(control!, builder(d, l)), before: d, l), after = d.next!
          d.move(before: ways.yes, c)
          _ = after
          destroyElements(d, s, control, before: ways.no)
          destroyUninitialized(d, isConsumed: false, before: ways.no)
        } else {
          destroyElements(d, s, control, before: d)
          destroyUninitialized(d, isConsumed: false, before: d)
          erase(n)
        }
        continue
      }
      switch (s.last!!, isInSelf) {
      case (.no, _):
        destroyElements(d, s, control, before: d)
        destroyUninitialized(d, isConsumed: false, before: d)
        erase(n)
      case (.yes, _): destroyUnlessConsumed(d, control!, before: d)
      case (.partial, let isInSelf):
        let ways = split(testBit(memory.numElements - 1, control!, builder(d, l)), before: d, l)
        // Before `d` moves, because of the end_borrow before it.
        destroyElements(d, s, control, before: ways.no)
        destroyUninitialized(d, isConsumed: false, before: ways.no)
        if isInSelf == .partial { destroyUnlessConsumed(d, control!, before: ways.yes) }
        else { destroyUninitialized(d, isConsumed: true, before: ways.yes); erase(n) }
      }
    }
  }

  // MARK: The control variable: a bit for each element

  private func mask(_ elements: Range<Int>, _ width: Int) -> [UInt] {
    var w = [UInt](repeating: 0, count: (width + 63) / 64)
    for e in elements { w[e / 64] |= 1 << UInt(e % 64) }
    return w
  }

  private func setBits(_ elements: Range<Int>, _ control: Value, _ b: Builder) {
    let type = control.type.objectType, width = type.bridged.ast.node.a
    var v: Value = b.bridged.createIntegerLiteral(type.bridged, words: mask(elements, width)).instruction as! SingleValueInstruction
    if elements.count != width {
      let old = b.createLoad(fromAddress: control, ownership: .trivial)
      // Upstream makes the literal first.
      v = b.createBuiltinBinaryFunction(name: "or", operandType: type, resultType: type, arguments: [old, v])
    }
    b.createStore(source: v, destination: control, ownership: .trivial)
  }

  private var bit: Type { c.getBuiltinIntegerType(bitWidth: 1) }

  private func testBit(_ e: Int, _ control: Value, _ b: Builder) -> Value {
    var v: Value = b.createLoad(fromAddress: control, ownership: .trivial)
    let type = v.type, width = type.bridged.ast.node.a
    if width == 1 { return v }
    if e != 0 {
      let n = b.createIntegerLiteral(e, type: type)
      v = b.createBuiltinBinaryFunction(name: "lshr", operandType: type, resultType: type, arguments: [v, n])
    }
    return b.createBuiltin(name: StringRef(bridged: f.bridged.node.module.ast.string("trunc_Int\(width)_Int1")), type: bit, arguments: [v])
  }

  private func testAllBits(_ control: Value, _ b: Builder) -> Value {
    let v = b.createLoad(fromAddress: control, ownership: .trivial)
    if v.type.bridged.ast.node.a == 1 { return v }
    let all = b.bridged.createIntegerLiteral(v.type.bridged, -1, true).instruction as! SingleValueInstruction
    return b.createBuiltinBinaryFunction(name: "cmp_eq", operandType: v.type, resultType: bit, arguments: [v, all])
  }

  private func resolveConditionalInits() -> Value {
    let l = memory.mark.location.asAutoGenerated, width = memory.numElements + (hasConditionalSelf ? 1 : 0)
    let first = f.entryBlock.instructions.first!
    let control = Builder(before: first, location: Location(bridged: BridgedLocation().getAutogeneratedLocation()).withScope(of: first.location), c)
      .createAllocStack(c.getBuiltinIntegerType(bitWidth: width))
    for b in f.blocks where b.terminator.isFunctionExiting { builder(b.terminator, l).createDeallocStack(control) }
    let start = builder(memory.value.next!, l)
    start.createStore(source: start.createIntegerLiteral(0, type: control.type.objectType), destination: control, ownership: .trivial)

    for n in uses.indices {
      let u = uses[n]
      guard let i = u.inst, memory.isRootClassSelf || !isTrivial(u) else { continue }
      switch u.kind {
      case .initOrAssign:
        for e in u.elements {
          let ways = split(testBit(e, control, builder(i, l)), before: i, l)
          _ = destroyElement(e, before: ways.yes, l)
        }
        // There is no value now, whatever the way.
        uses[n].kind = .initialization
        toUpdate.append(n)
      case .selfInit, .initialization: break
      default: continue
      }
      setBits(u.elements, control, builder(i, l))
    }
    if hasConditionalSelf {
      for i in storesToSelf { setBits(width - 1 ..< width, control, builder(i.parentBlock.instructions.first!, l)) }
    }
    return control
  }
}

/// SILBuilder::emitDestroyAddr: a copy just before becomes a move. Else the new destroy_addr.
func soptDestroyAddr(_ a: Value, _ b: Builder, before at: Instruction, _ c: FunctionPassContext) -> DestroyAddrInst? {
  var access: BeginAccessInst? = nil, copy: CopyAddrInst? = nil, next = at.previous
  while let i = next {
    next = i.previous
    if let x = i as? CopyAddrInst, !x.isTakeOfSource {
      if x.source == a { x.set(isTakeOfSource: true, c); return nil }
      if let access, x.source == access { copy = x; continue }
    }
    if let copy, let access, access == i, access.enforcement != .dynamic {
      access.set(accessKind: .deinit, context: c)
      copy.set(isTakeOfSource: true, c)
      return nil
    }
    if i is DeallocStackInst || i is EndBorrowInst { continue }
    if let e = i as? EndAccessInst, e.beginAccess.address == a { access = e.beginAccess; continue }
    if i.mayHaveSideEffects { break }
  }
  return b.createDestroyAddr(address: a)
}

let soptDefiniteInitialization = FunctionPass(name: "definite-init") { (f: Function, c: FunctionPassContext) in
  if f.wasDeserializedCanonical { return }
  for b in f.blocks {
    for i in b.instructions {
      if let m = i as? MarkUninitializedInst { SoptInitChecker(SoptInitMemory(m), c).run() }
    }
  }
}
