// simplify-cfg (lib/SILOptimizer/Transforms/SimplifyCFG.cpp): simplifies terminators from a
// worklist of blocks, merges blocks, makes phis go away, copies a small block into a
// predecessor that decides where it leads (jump threading), and uses that a branch's condition
// is known in what the branch dominates. Without casts, which Embedded Swift hardly has, and
// Objective-C. The single terminators are in sopt_cfg_terminators.swift.

private func soptSimplifyCFG(_ f: Function, _ c: FunctionPassContext, threadsEdges: Bool) {
  SoptCFG(f, c, threadsEdges: threadsEdges).run()
  if c.needBreakInfiniteLoops { breakInfiniteLoops(in: f, c) }
  if c.needCompleteLifetimes { completeLifetimes(in: f, c) }
}

let soptSimplifyCFGPass = FunctionPass(name: "simplify-cfg") { (f: Function, c: FunctionPassContext) in
  soptSimplifyCFG(f, c, threadsEdges: false)
}
let soptJumpThreadingPass = FunctionPass(name: "jumpthread-simplify-cfg") { (f: Function, c: FunctionPassContext) in
  soptSimplifyCFG(f, c, threadsEdges: true)
}

// For tests of a part.
let soptSimplifyBlockArguments = FunctionPass(name: "simplify-bb-args") { (f: Function, c: FunctionPassContext) in
  SoptCFG(f, c, threadsEdges: false).simplifyAllArguments()
}
let soptSplitBlockArguments = FunctionPass(name: "sroa-bb-args") { (f: Function, c: FunctionPassContext) in
  SoptCFG(f, c, threadsEdges: false).splitArguments()
}
let soptMoveCondFails = FunctionPass(name: "move-cond-fail-to-preds") { (f: Function, c: FunctionPassContext) in
  let cfg = SoptCFG(f, c, threadsEdges: false)
  for b in f.blocks { cfg.moveCondFail(fromStartOf: b) }
}

/// Something for each block, also for blocks that are made later.
struct SoptBlockTable<T> {
  private var items: [T] = []
  private let empty: T
  init(_ empty: T) { self.empty = empty }
  subscript(b: BasicBlock) -> T {
    get { let k = Int(b.bridged.node.nsilNumber); return k < items.count ? items[k] : empty }
    set {
      let k = Int(b.bridged.node.nsilNumber)
      while items.count <= k { items.append(empty) }
      items[k] = newValue
    }
  }
}

final class SoptCFG {
  let function: Function
  let context: FunctionPassContext
  let edit: SimplifyContext
  let values: SoptValues
  private let threadsEdges: Bool
  /// Then what isn't linear is left out.
  private let isVeryLarge: Bool

  private var worklist: [BasicBlock?] = []
  private var position = SoptBlockTable<Int>(-1)
  private var erased = SoptBlockTable<Bool>(false)

  private var isLoopHeader = SoptBlockTable<Bool>(false)
  private var isClonedLoopHeader = SoptBlockTable<Bool>(false)
  /// What threading jumps through the block has cost so far.
  private var threadingCost = SoptBlockTable<Int>(0)
  private var dominators: SoptDomTree? = nil

  init(_ f: Function, _ c: FunctionPassContext, threadsEdges: Bool) {
    function = f
    context = c
    edit = c.createSimplifyContext(preserveDebugInfo: false, notifyInstructionChanged: { _ in })
    values = SoptValues(function: f)
    self.threadsEdges = threadsEdges
    var n = 0
    for _ in f.blocks { n += 1 }
    isVeryLarge = n > 10_000
  }

  func run() {
    if function.entryBlock.next == nil && function.entryBlock.predecessors.isEmpty {
      if let x = function.entryBlock.terminator as? UnreachableInst { simplify(x) }
      return
    }
    _ = context.removeDeadBlocks(in: function)
    findLoopHeaders()
    splitArguments()
    simplifyBlocks()
    if simplifyByDominance() { simplifyBlocks() }
    useCasesForDefaults()
  }

  private func newDominators() -> SoptDomTree {
    if context.hasChanged(.Branches) { return SoptDomTree(dominatorsOf: function.bridged.node) }
    return context.bridgedPassContext.manager.dominators(function)
  }

  // MARK: The worklist

  func add(_ b: BasicBlock) {
    if position[b] >= 0 || erased[b] { return }
    position[b] = worklist.count
    worklist.append(b)
  }
  private func remove(_ b: BasicBlock) {
    let k = position[b]
    if k < 0 { return }
    worklist[k] = nil
    position[b] = -1
  }
  /// Its block has one way in less.
  func addWithPredecessors(_ b: BasicBlock) {
    add(b)
    for p in b.predecessors { add(p) }
  }
  /// `new` takes the place of `old` as a target of other blocks.
  private func replaced(_ old: BasicBlock, by new: BasicBlock) {
    if isLoopHeader[old] { isLoopHeader[new] = true }
  }
  private func eraseEmpty(_ b: BasicBlock) {
    remove(b)
    erased[b] = true
    context.erase(block: b)
  }
  @discardableResult
  func removeIfDead(_ b: BasicBlock) -> Bool {
    if erased[b] { return true }
    if !b.predecessors.isEmpty || b == function.entryBlock { return false }
    for s in b.successors where s != b { add(s) }
    b.dropAllReferences(context)
    eraseEmpty(b)
    return true
  }

  /// Replaces the terminator by a branch.
  func branch(_ t: TermInst, to b: BasicBlock, _ arguments: [Value] = []) {
    Builder(before: t, context).createBranch(to: b, arguments: arguments)
    context.erase(instruction: t)
  }

  private func simplifyBlocks() {
    for b in function.blocks { add(b) }
    var changed = false
    while let last = worklist.popLast() {
      guard let b = last else { continue }
      position[b] = -1
      if removeIfDead(b) { changed = true; continue }
      let t = b.terminator
      if !context.continueWithNextSubpassRun(for: t) { break }
      switch t {
      case let x as BranchInst:
        if simplifyBranch(x) || !isVeryLarge && threadJump(x) { changed = true; continue }
      case let x as CondBranchInst: if simplify(x) { changed = true }
      case let x as SwitchValueInst: if simplify(x) { changed = true }
      case let x as SwitchEnumInst:
        if simplify(x) { changed = true }
        if joinTargets(of: b) { changed = true }
      case is SwitchEnumAddrInst: if joinTargets(of: b) { changed = true }
      case let x as UnreachableInst: simplify(x)
      case let x as TryApplyInst: if simplify(x) { changed = true }
      default: break
      }
      if erased[b] { continue }
      moveCondFail(fromStartOf: b)
      if simplifyArguments(of: b) { changed = true }
    }
    clearWorklist()
    if changed { _ = context.removeDeadBlocks(in: function) }
  }
  private func clearWorklist() {
    for case let b? in worklist { position[b] = -1 }
    worklist.removeAll(keepingCapacity: true)
  }

  // MARK: Loops

  private func findLoopHeaders() {
    isLoopHeader = SoptBlockTable(false)
    var visited = SoptBlockTable(false), isOpen = SoptBlockTable(false)
    var stack: [(block: BasicBlock, next: Int)] = [(function.entryBlock, 0)]
    visited[function.entryBlock] = true
    isOpen[function.entryBlock] = true
    while let (b, k) = stack.last {
      let s = b.successors
      if k == s.count { isOpen[b] = false; stack.removeLast(); continue }
      stack[stack.count - 1].next += 1
      let t = s[k]
      if isOpen[t] { isLoopHeader[t] = true }
      if visited[t] { continue }
      visited[t] = true
      isOpen[t] = true
      stack.append((t, 0))
    }
  }

  // MARK: Branches

  /// Replaces operands by simpler equal values.
  @discardableResult
  func simplifyOperands(_ i: Instruction) -> Bool {
    var changed = false
    for k in 0 ..< i.operands.count {
      var steps = 0
      while let v = i.operands[k].value as? SingleValueInstruction, let new = values.simplified(v), new != v, steps < 100 {
        let payload = v.operands.first?.value as? UncheckedEnumDataInst
        if !soptReplace(v, with: new, edit) { break }
        // The payload of an enum was put into the same enum again.
        if let payload, !payload.isDeleted, isDead(payload) { context.erase(instruction: payload) }
        changed = true
        steps += 1
      }
    }
    return changed
  }

  /// Merges the block with its target, or skips a target that only branches on.
  func simplifyBranch(_ br: BranchInst) -> Bool {
    let simplified = simplifyOperands(br)
    let b = br.parentBlock, target = br.targetBlock
    if b != target && target != function.entryBlock && target.hasSinglePredecessor {
      // In a cycle that can't be reached, a value may depend on itself.
      for (a, o) in zip(target.arguments, br.operands) where o.value == a || o.value.lookThroughBorrowedFrom == a { return simplified }
      let constants = Array(br.operands.values.filter { $0 is IntegerLiteralInst || $0 is StructInst || $0 is TupleInst })
      for (a, o) in zip(target.arguments, br.operands) {
        if let borrowed = Phi(a)?.borrowedFrom { borrowed.replace(with: o.value, context) }
        a.uses.replaceAll(with: o.value, context)
      }
      let payloads = Array(br.operands.values.filter { $0 is UncheckedEnumDataInst })
      target.eraseAllArguments(context)
      context.erase(instruction: br)
      // Made for a phi that nobody used.
      for p in payloads { if let i = p as? UncheckedEnumDataInst, !i.isDeleted, isDead(i) { context.erase(instruction: i) } }
      // The smaller block goes into the larger one, or merging many would be quadratic.
      let kept: BasicBlock, gone: BasicBlock
      if b != function.entryBlock && b.soptIsSmaller(than: target) {
        (kept, gone) = (target, b)
        for p in b.predecessors { p.terminator.replaceBranchTarget(from: b, to: target, context) }
        b.moveAllInstructions(toBeginOf: target, context)
        b.moveAllArguments(to: target, context)
      } else {
        (kept, gone) = (b, target)
        target.moveAllInstructions(toEndOf: b, context)
      }
      add(kept)
      for s in kept.successors { add(s) }
      replaced(gone, by: kept)
      threadingCost[kept] += threadingCost[gone]
      eraseEmpty(gone)
      if !isVeryLarge { for case let v as SingleValueInstruction in constants where !v.isDeleted { fold(usersOf: v) } }
      return true
    }
    if let t = SoptTrampoline(from: b, over: target, context) {
      branch(br, to: t.destination, t.arguments)
      replaced(target, by: t.destination)
      add(t.destination)
      removeIfDead(target)
      add(b)
      return true
    }
    return simplified
  }

  /// Evaluates what depends on a literal, or takes a struct or tuple apart again.
  private func fold(usersOf value: SingleValueInstruction) {
    var work: [SingleValueInstruction] = [value]
    while let v = work.popLast() {
      if v.isDeleted { continue }
      for u in Array(v.uses) {
        let user = u.instruction
        if user.isDeleted { continue }
        var new: Value? = nil
        switch user {
        case is StructInst, is TupleInst: work.append(user as! SingleValueInstruction); continue
        case let x as StructExtractInst: new = (v as? StructInst)?.operands[x.fieldIndex].value
        case let x as TupleExtractInst: new = (v as? TupleInst)?.operands[x.fieldIndex].value
        case let x as BuiltinInst: new = v is IntegerLiteralInst ? edit.constantFold(builtin: x) : nil
        case let x as CondFailInst:
          if values.literal(v)?.bits == 0 { context.erase(instruction: x) }
          continue
        default: continue
        }
        guard let new, let old = user as? SingleValueInstruction, new != old, new.ownership == .none || !function.hasOwnership else { continue }
        old.replace(with: new, context)
        if let n = new as? SingleValueInstruction { work.append(n) }
      }
      if v.isTriviallyDead { context.erase(instruction: v) }
    }
  }

  // MARK: Known cases

  /// The case that an enum has where the block uses it.
  func knownCase(_ v: Value, in b: BasicBlock) -> Int? {
    var visited: [Value] = []
    return knownCase(v, b, 0, &visited)
  }
  private func knownCase(_ v: Value, _ block: BasicBlock, _ depth: Int, _ visited: inout [Value]) -> Int? {
    if depth > 3 { return nil }
    if let e = v as? EnumInst { return e.caseIndex }
    var b = block, steps = 0
    while steps < 2, let p = b.singlePredecessor {
      if let s = p.terminator as? SwitchEnumInst, s.enumOp == v { return s.soptCase(of: b) }
      b = p
      steps += 1
    }
    guard let phi = Phi(v) else { return nil }
    visited.append(v)
    var common: Int? = nil
    for o in phi.incomingOperands {
      if visited.contains(where: { $0 == o.value }) { continue }
      guard let c = knownCase(o.value, o.instruction.parentBlock, depth + 1, &visited), common == nil || common == c else { return nil }
      common = c
    }
    return common
  }

  // MARK: Jump threading

  private func cost(_ i: Instruction) -> Int {
    if !soptCanDuplicate(i) || i is ApplyInst { return 1000 }
    return soptInlineCost(i.bridged) != 0 ? 1 : 0
  }

  /// Whether a known enum or integer in the argument's place would simplify the block, or one
  /// that it is passed on to.
  private func helps(_ a: Argument, _ budget: Int, _ depth: Int = 0) -> Bool {
    let b = a.parentBlock
    var rest: Int? = nil
    for u in a.uses where u.instruction.parentBlock == b {
      switch u.instruction {
      case is SwitchEnumInst, is SelectEnumInst, is EnumInst: return true
      case is SwitchValueInst: if u.index == 0 { return true }
      case let br as BranchInst:
        if depth >= 6 { return false }
        if rest == nil {
          var n = budget
          for i in b.instructions { n -= cost(i); if n < 0 { break } }
          rest = n
        }
        if rest! > 0 && helps(br.getArgument(for: u), rest!, depth + 1) { return true }
      default: break
      }
    }
    return false
  }

  /// Whether the condition is computed from the argument within the block.
  private func depends(_ c: CondBranchInst, on a: Argument) -> Bool {
    var list = ValueWorklist(context), count = 0
    defer { list.deinitialize() }
    list.pushIfNotVisited(c.condition)
    while let v = list.pop() {
      if v == a { return true }
      guard let i = v.definingInstruction, i.parentBlock == c.parentBlock else { continue }
      count += 1
      if count > 16 { return false }
      for o in i.operands { list.pushIfNotVisited(o.value) }
    }
    return false
  }

  private func couldRemoveRelease(_ v: Value, in b: BasicBlock, _ a: Argument) -> Bool {
    v.uses.contains { $0.instruction.parentBlock == b && ($0.instruction is StrongRetainInst || $0.instruction is RetainValueInst) }
      && a.uses.contains { $0.instruction.parentBlock == a.parentBlock && ($0.instruction is StrongReleaseInst || $0.instruction is ReleaseValueInst) }
  }

  private func mayWrite(_ b: BasicBlock) -> Bool {
    for (n, i) in b.instructions.enumerated() where i.mayWriteToMemory || n > 50 { return true }
    return false
  }
  /// Whether the case that the enum in memory has at the block's end was set in the block.
  private func setsCase(_ b: BasicBlock, of address: Value) -> Bool {
    for (n, i) in b.instructions.reversed().enumerated() {
      if let x = i as? InjectEnumAddrInst { return x.enum == address }
      if i.mayWriteToMemory || n > 50 { return false }
    }
    return false
  }

  /// Copies the target into the block if the arguments decide something there.
  private func threadJump(_ br: BranchInst) -> Bool {
    let b = br.parentBlock, target = br.targetBlock, end = target.terminator
    if end.isFunctionExiting || target.hasSinglePredecessor || target == function.entryBlock { return false }
    if br.operands.isEmpty && !(end is SwitchEnumAddrInst) { return false }

    var budget = 0
    for (o, a) in zip(br.operands, target.arguments) {
      if !function.hasOwnership && !o.value.type.isTrivial(in: function) && couldRemoveRelease(o.value, in: b, a) { budget = 8; break }
      if !(o.value is IntegerLiteralInst) && knownCase(o.value, in: b) == nil { continue }
      if helps(a, 8) { budget = 8; break }
    }
    if budget == 0 {
      if let c = end as? CondBranchInst {
        for (o, a) in zip(br.operands, target.arguments) where o.value is IntegerLiteralInst || o.value is FloatLiteralInst {
          if depends(c, on: a) { budget = 4; break }
        }
      } else if let s = end as? SwitchEnumAddrInst, !mayWrite(target), setsCase(b, of: s.enumOp) { budget = 4 }
    }
    budget -= threadingCost[b] + threadingCost[target]
    if budget <= 0 { return false }
    // Entering a loop elsewhere makes it irreducible. A switch_enum may be taken out of its
    // loop once.
    let isHeader = isLoopHeader[target]
    if isHeader && (!(end is SwitchEnumInst) || isClonedLoopHeader[target]) { return false }

    var cloner = SoptBlockCloner(target, context), total = 0
    for i in target.instructions {
      total += cost(i)
      if budget <= total || !cloner.canClone(i) { return false }
    }
    threadingCost[target] += total
    let new = cloner.cloneTarget(of: br)
    cloner.updateSSA(new)
    add(b)
    add(new)
    for s in new.successors { add(s) }
    addWithPredecessors(target)
    if isHeader {
      isClonedLoopHeader[new] = true
      findLoopHeaders()
    }
    return true
  }

  // MARK: What dominance tells

  private struct Thread { let from: BasicBlock, over: BasicBlock, known: Int }

  /// True if something changed.
  private func simplifyByDominance() -> Bool {
    var rounds = 0, changed = true
    while changed && rounds < 10 {
      changed = false
      rounds += 1
      dominators = newDominators()
      for b in function.blocks { if simplifyArguments(of: b) { changed = true } }
      var threads: [Thread] = []
      if useKnownConditions(&threads) { changed = true }
      dominators = nil
      for t in threads where thread(t) { changed = true }
      if changed { simplifyKnownTerminators() }
    }
    if changed {
      dominators = newDominators()
      for b in function.blocks { _ = simplifyArguments(of: b) }
      dominators = nil
    }
    clearWorklist()
    return rounds > 1
  }

  /// A block that is only reached if a condition has a certain value.
  private struct Known { let first: Int32, last: Int32, block: BasicBlock, index: Int, switchEnum: SwitchEnumInst? }

  /// Where the way that a branch took is certain, its condition is known. Looks at all
  /// branches on a condition together: many can have the same one.
  private func useKnownConditions(_ threads: inout [Thread]) -> Bool {
    let dom = dominators!
    var numbers: [SwiftObject: Int] = [:], conditions: [Value] = [], known: [[Known]] = []
    for b in function.blocks {
      let condition: Value, end = b.terminator, s = end as? SwitchEnumInst
      if let c = end as? CondBranchInst { condition = c.condition.soptWithoutExpect } else if let s { condition = s.enumOp } else { continue }
      if condition is Undef || condition.uses.isSingleUse && !(condition.uses.singleUse!.instruction is BuiltinInst) { continue }
      for (k, t) in b.successors.enumerated() where t.hasSinglePredecessor {
        guard let index = s == nil ? k : s!.soptCase(of: t), let x = dom.interval(t.bridged) else { continue }
        let n: Int
        if let m = numbers[condition.bridged.obj] { n = m } else {
          n = conditions.count
          numbers[condition.bridged.obj] = n
          conditions.append(condition)
          known.append([])
        }
        known[n].append(Known(first: x.first, last: x.last, block: t, index: index, switchEnum: s))
      }
    }
    var changed = false, isThreadable = SoptBlockTable<Bool?>(nil)
    for (n, condition) in conditions.enumerated() { if useKnown(condition, known[n].sorted { $0.first < $1.first }, &threads, &isThreadable) { changed = true } }
    return changed
  }

  private func useKnown(_ condition: Value, _ known: [Known], _ threads: inout [Thread], _ isThreadable: inout SoptBlockTable<Bool?>) -> Bool {
    let dom = dominators!, isEnum = known[0].switchEnum != nil
    // The innermost of the blocks that dominates the asked one: they are nested or apart.
    var outer = [Int](repeating: -1, count: known.count), open: [Int] = []
    for (k, x) in known.enumerated() {
      while let o = open.last, known[o].last < x.first { open.removeLast() }
      outer[k] = open.last ?? -1
      open.append(k)
    }
    func innermost(_ b: BasicBlock) -> Known? {
      guard let at = dom.interval(b.bridged)?.first else { return nil }
      var low = 0, high = known.count
      while low < high { let m = (low + high) / 2; if known[m].first <= at { low = m + 1 } else { high = m } }
      var k = low - 1
      while k >= 0 && known[k].last < at { k = outer[k] }
      return k < 0 ? nil : known[k]
    }
    var users: [Instruction] = [], changed = false
    for u in condition.uses {
      if let e = u.instruction as? BuiltinInst, e.soptIsExpect { users += e.uses.map { $0.instruction } } else { users.append(u.instruction) }
    }
    for u in users where !u.isDeleted {
      if isEnum && !(u is SwitchEnumInst) && !(u is SelectEnumInst) { continue }
      let at = u.parentBlock
      if let x = innermost(at) {
        var known: Value? = nil
        for o in u.operands where o.value.soptWithoutExpect == condition {
          if known == nil { known = value(of: condition, x, before: u) }
          o.set(to: known!, context)
          changed = true
        }
        continue
      }
      if !threadsEdges || !(u is CondBranchInst || u is SwitchEnumInst) { continue }
      if isThreadable[at] == nil { isThreadable[at] = canThread(at) }
      if isThreadable[at] == false { continue }
      // One way in for each of the known values.
      var done: [Int] = []
      for p in at.predecessors where p.terminator is BranchInst {
        guard let x = innermost(p), !done.contains(x.index) else { continue }
        done.append(x.index)
        threads.append(Thread(from: p, over: at, known: x.index))
      }
    }
    return changed

    func value(of v: Value, _ x: Known, before i: Instruction) -> Value {
      let b = Builder(before: i, context)
      if !isEnum { return b.createIntegerLiteral(x.index == 0 ? -1 : 0, type: v.type) }
      let payload = v.type.getEnumCases(in: function)?[x.index]?.payload
      return b.createEnum(caseIndex: x.index, payload: payload.map { b.createUncheckedEnumData(enum: v, caseIndex: x.index, resultType: $0) }, enumType: v.type)
    }
  }

  private func canThread(_ b: BasicBlock) -> Bool {
    if isLoopHeader[b] { return false }
    var cost = 0
    for i in b.instructions {
      if !soptCanDuplicate(i) || i.nsilAsFullApplySite != nil { return false }
      if soptInlineCost(i.bridged) != 0 { cost += 1; if cost == 4 { return false } }
    }
    return true
  }

  /// Copies a block for one predecessor from which it is known where the copy goes on.
  private func thread(_ t: Thread) -> Bool {
    if erased[t.from] || erased[t.over] { return false }
    guard let br = t.from.terminator as? BranchInst, br.targetBlock == t.over, !t.over.hasSinglePredecessor else { return false }
    let end = t.over.terminator
    if !(end is CondBranchInst) && !(end is SwitchEnumInst) { return false }
    var cloner = SoptBlockCloner(t.over, context)
    if !cloner.canCloneBlock() { return false }
    let new = cloner.cloneTarget(of: br), targets = Array(new.successors)
    let next: BasicBlock
    if let s = new.terminator as? SwitchEnumInst {
      next = s.getSuccessor(forCaseIndex: t.known)
      if replaceSwitch(s, case: t.known, to: next) { cloner.hasNewPhi(next) }
    } else {
      next = targets[t.known]
      branch(new.terminator, to: next)
    }
    for s in targets where s != next { removeIfDead(s) }
    cloner.updateSSA(new)
    return true
  }

  private func simplifyKnownTerminators() {
    for b in function.blocks where !erased[b] {
      switch b.terminator {
      case let s as SwitchEnumInst:
        guard let e = s.enumOp as? EnumInst else { continue }
        let t = s.getSuccessor(forCaseIndex: e.caseIndex), others = Array(s.successors.filter { $0 != t })
        _ = replaceSwitch(s, case: e.caseIndex, to: t)
        for x in others { removeIfDead(x) }
      case let c as CondBranchInst:
        guard let x = values.literal(c.condition), let l = c.condition as? IntegerLiteralInst else { continue }
        let (t, other) = x.bits != 0 ? (c.trueBlock, c.falseBlock) : (c.falseBlock, c.trueBlock)
        branch(c, to: t)
        if l.uses.isEmpty { context.erase(instruction: l) }
        if other != t { removeIfDead(other) }
      default: break
      }
    }
    _ = context.removeDeadBlocks(in: function)
  }

  // MARK: Block arguments

  func simplifyAllArguments() {
    dominators = newDominators()
    for b in function.blocks { _ = simplifyArguments(of: b) }
    dominators = nil
  }

  /// Removes arguments that nothing uses, or for which the same value always comes in.
  func simplifyArguments(of b: BasicBlock) -> Bool {
    if b.arguments.isEmpty || b == function.entryBlock || b.predecessors.isEmpty { return false }
    for p in b.predecessors where !(p.terminator is BranchInst) { return false }
    var changed = false
    for k in (0 ..< b.arguments.count).reversed() {
      let a = b.arguments[k]
      if let dominators { replaceBySameValue(a, dominators) }
      if a.uses.isEmpty {
        erase(Phi(a)!)
        changed = true
      } else if dominators == nil && b.arguments.count == 1 && a.type.isBuiltinInteger && selectInteger(a) { changed = true }
    }
    return changed
  }

  /// Taking the payload of an enum that nobody owns ends nothing, so it goes with ownership, too.
  private func isDead(_ i: SingleValueInstruction) -> Bool {
    if i is UncheckedEnumDataInst && i.uses.ignoreDebugUses.isEmpty && i.operands[0].value.ownership == .none { return true }
    return i.isTriviallyDead
  }

  /// With what was only computed for it.
  private func erase(_ phi: Phi) {
    let incoming = Array(phi.incomingValues)
    erasePhiArgument(phi: phi, context)
    for case let v as SingleValueInstruction in incoming {
      var next: SingleValueInstruction? = v
      while let i = next, !i.isDeleted, isDead(i) {
        next = i.operands.count == 1 ? i.operands[0].value as? SingleValueInstruction : nil
        context.erase(instruction: i)
      }
    }
  }

  private func replaceBySameValue(_ a: Argument, _ dom: SoptDomTree) {
    guard let phi = Phi(a) else { return }
    var same: Value? = nil
    for v in phi.incomingValues where v != a {
      if let same, same != v { return }
      same = v
    }
    guard let v = same else { return }
    if !(v is Undef) && !dom.dominates(v.parentBlock.bridged, a.parentBlock.bridged) { return }
    while let o = a.uses.first {
      if let borrowed = o.instruction as? BorrowedFromInst {
        if o.index == 0 { borrowed.replace(with: v, context); continue }
        if let x = v as? BorrowedFromInst { o.set(to: x.borrowedValue, context); continue }
      }
      o.set(to: v, context)
    }
  }

  /// An integer that only depends on an enum's case is the result of a select_enum.
  private func selectInteger(_ a: Argument) -> Bool {
    let b = a.parentBlock
    var literals: [BasicBlock: IntegerLiteralInst] = [:], found: SwitchEnumInst? = nil
    for p in b.predecessors {
      guard let l = p.terminator.operands[0].value as? IntegerLiteralInst, let (s, blocks) = switchEnum(before: p) else { continue }
      if let found, found != s { continue }
      found = s
      for x in blocks { literals[x] = l }
    }
    guard let s = found else { return false }
    for x in s.successors where literals[x] == nil { return false }
    let builder = Builder(before: s, context)
    func literal(_ x: BasicBlock) -> IntegerLiteralInst { builder.createIntegerLiteral(literals[x]!.value ?? 0, type: a.type) }
    for x in s.successors where literals[x]!.value == nil { return false }
    var cases: [(index: Int, block: BasicBlock)] = s.cases.map { ($0.0, $0.1) }
    var last = s.getSuccessorForDefault()
    if last == nil, let all = s.enumOp.type.getEnumCases(in: function), Array(all).count == cases.count { last = cases.removeLast().block }
    let all = cases.map { (index: $0.index, value: literal($0.block)) }, end = last.map { literal($0) }
    let chosen = all.filter { end == nil || $0.value.value != end!.value }.map { (index: $0.index, value: ($0.value as Value).bridged) }
    let select = builder.bridged.createSelectEnum(s.enumOp.bridged, a.type.bridged, chosen, OptionalBridgedValue(obj: end?.bridged.obj)).instruction
      as! SelectEnumInst
    context.notifyInstructionsChanged()
    let targets = Array(s.successors)
    branch(s, to: b, [select])
    add(select.parentBlock)
    for x in targets { add(x) }
    return true
  }

  /// The switch_enum that leads to a block that has at most a literal, and through which blocks.
  private func switchEnum(before b: BasicBlock) -> (SwitchEnumInst, [BasicBlock])? {
    guard let first = b.instructions.first else { return nil }
    if first != b.terminator {
      guard let l = first as? IntegerLiteralInst, l.next == b.terminator, l.uses.allSatisfy({ $0.instruction == b.terminator }) else { return nil }
    }
    if let p = b.singlePredecessor, let s = p.terminator as? SwitchEnumInst { return (s, [b]) }
    if !b.arguments.isEmpty { return nil }
    var common: BasicBlock? = nil, blocks: [BasicBlock] = []
    for p in b.predecessors {
      guard p.instructions.first is BranchInst, let q = p.singlePredecessor, common == nil || common == q else { return nil }
      common = q
      blocks.append(p)
    }
    guard let s = common?.terminator as? SwitchEnumInst else { return nil }
    return (s, blocks)
  }

  /// Makes an argument for each field of a struct or tuple with several fields that are
  /// counted. Not in ownership SSA.
  func splitArguments() {
    if function.hasOwnership { return }
    var work: [Argument] = []
    for b in function.blocks where b != function.entryBlock && !b.arguments.isEmpty {
      if b.predecessors.contains(where: { !($0.terminator is BranchInst) }) { continue }
      for x in b.arguments where x.type.isObject && (x.type.isTuple || x.type.isStruct) { work.append(x) }
    }
    while let a = work.popLast() {
      let b = a.parentBlock, isTuple = a.type.isTuple
      let fields: [Type]
      if isTuple { fields = Array(a.type.tupleElements) } else {
        // A part that is queued below can be anything.
        guard a.type.isStruct, let x = a.type.getNominalFields(in: function) else { continue }
        fields = Array(x)
      }
      if fields.count < 2 || fields.filter({ !$0.isTrivial(in: function) }).count < 2 { continue }
      let index = a.index
      let new = fields.map { b.addArgument(type: $0, ownership: .owned, context) }
      let elements = new.map { (n: Argument) -> Value in n }, builder = Builder(before: b.instructions.first!, context)
      let whole: SingleValueInstruction = isTuple ? builder.createTuple(type: a.type, elements: elements)
        : builder.createStruct(type: a.type, elements: elements)
      a.uses.replaceAll(with: whole, context)
      for p in b.predecessors {
        let br = p.terminator as! BranchInst, v = br.operands[index].value, at = Builder(before: br, context)
        var parts = Array(br.operands.values.enumerated().filter { $0.offset != index }.map { $0.element })
        for k in fields.indices {
          parts.append(isTuple ? at.createTupleExtract(tuple: v, elementIndex: k) : at.createStructExtract(struct: v, fieldIndex: k))
        }
        branch(br, to: b, parts)
      }
      b.eraseArgument(at: index, context)
      for u in Array(whole.uses) {
        if let e = u.instruction as? StructExtractInst { e.replace(with: new[e.fieldIndex], context) }
        else if let e = u.instruction as? TupleExtractInst { e.replace(with: new[e.fieldIndex], context) }
      }
      if whole.uses.ignoreDebugUses.isEmpty { context.erase(instruction: whole) }
      for n in new.reversed() { if n.uses.isEmpty { erase(Phi(n)!) } else { work.append(n) } }
    }
  }
}

extension BasicBlock {
  func soptIsSmaller(than other: BasicBlock) -> Bool {
    var a = instructions, b = other.instructions
    while true {
      if b.next() == nil { return false }
      if a.next() == nil { return true }
    }
  }
}

extension Value {
  /// The value for which `expect` only says what is likely.
  var soptWithoutExpect: Value {
    var v: Value = self
    while let b = v as? BuiltinInst, b.soptIsExpect { v = b.operands[0].value }
    return v
  }
}

extension BuiltinInst {
  var soptIsExpect: Bool { id == .Expect || name.startsWith("int_expect_") }
}

extension SwitchEnumInst {
  /// The only case with which the switch goes to a block.
  func soptCase(of b: BasicBlock) -> Int? {
    if let c = getUniqueCase(forSuccessor: b) { return c }
    return getSuccessorForDefault() == b ? getUniqueCaseForDefault() : nil
  }
}
