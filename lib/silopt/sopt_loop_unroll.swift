// loop-unroll (lib/SILOptimizer/LoopTransforms/LoopUnroll.cpp): an innermost loop that counts
// from one literal to another becomes one copy of its body per round, if that is not much. What
// it is there for: a string literal's bytes are packed into a small string by such a loop, and
// only without the loop is the string a constant.

let soptLoopUnroll = FunctionPass(name: "loop-unroll") { (f: Function, c: FunctionPassContext) in
  var loops: [[BasicBlock]] = []
  for l in c.loopTree.loops {
    var work = [l], next = 0
    while next < work.count {
      let x = work[next]
      next += 1
      if x.innerLoops.isEmpty { loops.append(Array(x.loopBlocks)) } else { work += Array(x.innerLoops) }
    }
  }
  if loops.isEmpty { return }
  var changed = false
  for l in loops where SoptUnroller(l, c)?.run() ?? false { changed = true }
  if !changed { return }
  updateGuaranteedPhis(in: f, c)
  _ = c.removeDeadBlocks(in: f)
  if c.needBreakInfiniteLoops { breakInfiniteLoops(in: f, c) }
  if c.needCompleteLifetimes { completeLifetimes(in: f, c) }
}

private struct SoptUnroller {
  private static let maxRounds = 32, threshold = 250
  private let context: FunctionPassContext
  private let blocks: [BasicBlock]
  private let isInLoop: Set<BasicBlock>
  private let header: BasicBlock
  private let latch: BasicBlock
  private let preheader: BasicBlock

  /// Nil if the loop doesn't have one way in and one way back.
  init?(_ b: [BasicBlock], _ c: FunctionPassContext) {
    context = c
    blocks = b
    let inside = Set(b)
    isInLoop = inside
    guard let h = b.first(where: { $0.predecessors.contains { !inside.contains($0) } }),
          let l = h.predecessors.filter({ inside.contains($0) }).singleElement,
          let p = h.predecessors.filter({ !inside.contains($0) }).singleElement, p.terminator is BranchInst else { return nil }
    header = h
    latch = l
    preheader = p
  }

  func run() -> Bool {
    guard let (rounds, test) = tripCount(), rounds <= UInt64(SoptUnroller.maxRounds), isWorthwhile(Int(rounds)) else { return false }
    for b in blocks where !(b.terminator is CondBranchInst) && b.successors.contains(where: { !isInLoop.contains($0) }) { return false }
    unroll(Int(rounds), test)
    return true
  }

  // MARK: How often

  /// The most rounds that the loop can take, and the branch that decides at the end of each.
  private func tripCount() -> (UInt64, CondBranchInst)? {
    func leaves(_ b: BasicBlock) -> Bool { b.successors.contains { !isInLoop.contains($0) } }
    // The way back has a block of its own: a branch with two targets passes no arguments.
    guard let exiting = latch.singlePredecessor, isInLoop.contains(exiting), leaves(exiting), let test = exiting.terminator as? CondBranchInst, let compare = test.condition as? BuiltinInst,
          compare.arguments.count == 2, let phi = Phi(compareArgument(compare)), phi.value.parentBlock == header else { return nil }
    guard let end = (compare.arguments[1] as? IntegerLiteralInst)?.value, let isUp = step(compare.arguments[0]) else { return nil }
    let i = phi.value.index
    guard let start = ((preheader.terminator as! BranchInst).operands[i].value as? IntegerLiteralInst)?.value,
          let back = latch.terminator as? BranchInst, back.operands[i].value == compare.arguments[0] else { return nil }

    var exit = test.trueBlock, extra: UInt64 = 0
    switch (compare.id, isUp) {
    case (.ICMP_EQ, _), (.ICMP_SGE, true), (.ICMP_SLE, false): break
    case (.ICMP_SGT, true), (.ICMP_SLT, false): extra = 1
    case (.ICMP_NE, _), (.ICMP_SLT, true), (.ICMP_SGT, false): exit = test.falseBlock
    case (.ICMP_SLE, true), (.ICMP_SGE, false): exit = test.falseBlock; extra = 1
    default: return nil
    }
    if isInLoop.contains(exit) { return nil }
    let (low, high) = isUp ? (start, end) : (end, start)
    if low >= high { return nil }
    return (UInt64(bitPattern: Int64(high &- low)) &+ extra, test)
  }

  /// The counter that the compared value is one more or less than; the value itself if it isn't.
  private func compareArgument(_ compare: BuiltinInst) -> Value { counting(compare.arguments[0])?.counter ?? compare }

  private func step(_ v: Value) -> Bool? { counting(v)?.isUp }

  private func counting(_ v: Value) -> (counter: Value, isUp: Bool)? {
    var b = v as? BuiltinInst
    var hasFlag = false
    if let t = v as? TupleExtractInst, t.fieldIndex == 0 { b = t.tuple as? BuiltinInst; hasFlag = true }
    if let r = v as? MultipleValueInstructionResult, r.index == 0, let d = r.parentInstruction as? DestructureTupleInst {
      b = d.tuple as? BuiltinInst
      hasFlag = true
    }
    guard let b, b.arguments.count >= 2, let one = b.arguments[1] as? IntegerLiteralInst, one.value == 1 else { return nil }
    switch (b.id, hasFlag) {
    case (.SAddOver, true), (.UAddOver, true), (.Add, false): return (b.arguments[0], true)
    case (.SSubOver, true), (.USubOver, true), (.Sub, false): return (b.arguments[0], false)
    default: return nil
    }
  }

  // MARK: Whether

  private func isWorthwhile(_ rounds: Int) -> Bool {
    var cost = 0
    for b in blocks {
      for i in b.instructions {
        if !canDuplicate(i) { return false }
        cost += soptInlineCost(i.bridged) == 0 ? 0 : 1
        if let a = i.nsilAsFullApplySite {
          // What is not known yet may become a big body later.
          guard let f = a.referencedFunction else { return false }
          // A big callee is better inlined into one round.
          if f.isDefinition && f.inlineStrategy != .never && f != b.parentFunction { cost += f.blocks.reduce(0) { n, _ in n + 1 } * 4 }
        }
        if cost * rounds > SoptUnroller.threshold { return false }
      }
    }
    return true
  }

  /// canDuplicateLoopInstruction. Scopes have to be in the loop as a whole; addresses are not computed
  /// again after the loop, as upstream does.
  private func canDuplicate(_ i: Instruction) -> Bool {
    func staysInside() -> Bool { i.results.allSatisfy { $0.uses.allSatisfy { isInLoop.contains($0.instruction.parentBlock) } } }
    for r in i.results {
      if r.type.isAddress && !staysInside() { return false }
      if r.ownership == .guaranteed {
        for u in r.uses where !isInLoop.contains(u.instruction.parentBlock) && context.deadEndBlocks.isDeadEnd(u.instruction.parentBlock) { return false }
      }
    }
    switch i {
    case is DeallocStackInst, is DeallocStackRefInst:
      return i.operands[0].value.definingInstruction.map { isInLoop.contains($0.parentBlock) } ?? false
    case is AllocStackInst, is OpenExistentialAddrInst, is OpenExistentialRefInst, is OpenExistentialMetatypeInst, is OpenExistentialValueInst,
         is OpenExistentialBoxInst, is OpenExistentialBoxValueInst, is BeginAccessInst: return staysInside()
    case let a as AllocRefInstBase where a.canAllocOnStack: return staysInside()
    case is BeginApplyInst: return staysInside()
    default: return soptCanDuplicate(i)
    }
  }

  // MARK: The copies

  private func unroll(_ rounds: Int, _ test: CondBranchInst) {
    let f = header.parentFunction, module = f.bridged.node.module, entry = header.bridged.obj
    // Values that are used after the loop, and their copies.
    var live: [(value: Value, copies: [Value])] = []
    for b in blocks {
      let values = b.arguments.map { $0 as Value } + b.instructions.flatMap { Array($0.results) }
      for v in values where v.uses.contains(where: { !isInLoop.contains($0.instruction.parentBlock) }) { live.append((v, [])) }
    }
    var exits: [SwiftObject] = []
    for b in blocks { for s in b.successors where !isInLoop.contains(s) { exits.append(s.bridged.obj) } }

    var headers = [header], latches = [latch], tests = [test], leaving = blocks.filter { $0.successors.contains { !isInLoop.contains($0) } }
    let leavingOnce = leaving
    var last = latch
    for _ in 1 ..< rounds {
      let cloner = NsilInstCloner(module)
      cloner.function = f.bridged.node
      for e in exits { cloner.blocks[e] = e }
      let new = context.createBlock(after: last)
      for a in header.arguments {
        let n = new.addArgument(type: a.type, ownership: a.ownership, context)
        n.bridged.obj.getAs(NsilValueNode.self).flags = a.bridged.obj.getAs(NsilValueNode.self).flags
        cloner.values[a.bridged.obj] = n.bridged.obj
      }
      cloner.cloneBlocks(from: entry, to: new.bridged.obj)
      func copy(_ b: BasicBlock) -> BasicBlock { BridgedBasicBlock(cloner.blocks[b.bridged.obj]!).block }
      headers.append(new)
      last = copy(latch)
      latches.append(last)
      tests.append(copy(test.parentBlock).terminator as! CondBranchInst)
      leaving += leavingOnce.map(copy)
      for k in live.indices { live[k].copies.append(BridgedValue(obj: cloner.mapped(live[k].value.bridged.obj)).value) }
    }
    context.notifyInstructionsChanged()
    context.notifyCallsChanged()
    context.notifyBranchesChanged()

    // Each round goes on to the next, and the last one leaves.
    for k in 0 ..< rounds - 1 {
      let br = latches[k].terminator as! BranchInst
      Builder(before: br, context).createBranch(to: headers[k + 1], arguments: Array(br.operands.values))
      context.erase(instruction: br)
    }
    // An exit has several predecessors now.
    for b in leaving {
      let c = b.terminator
      for k in 0 ..< 2 where exits.contains(c.successors[k].bridged.obj) { _ = soptSplitEdge(b.bridged, k, nil) }
    }
    let t = tests[rounds - 1]
    Builder(before: t, context).createBranch(to: isInLoop.contains(test.trueBlock) ? t.falseBlock : t.trueBlock)
    context.erase(instruction: t)
    context.notifyBranchesChanged()
    for (v, copies) in live { join(v, copies) }
  }

  private func join(_ value: Value, _ copies: [Value]) {
    enum Use { case operand(Operand), argument(BasicBlock, Int) }
    // The loop has consumed what only a debug_value mentions after it.
    if value.ownership == .owned && !value.uses.ignoreDebugUses.contains(where: { !isInLoop.contains($0.instruction.parentBlock) }) {
      for u in Array(value.uses) where !isInLoop.contains(u.instruction.parentBlock) { u.set(to: Undef.get(type: value.type, context), context) }
      return
    }
    var uses: [Use] = []
    for u in value.uses where !isInLoop.contains(u.instruction.parentBlock) {
      // The updater makes branches anew.
      uses.append(u.instruction is BranchInst ? .argument(u.instruction.parentBlock, u.index) : .operand(u))
    }
    var updater = SSAUpdater(type: value.type, ownership: value.ownership, context)
    defer { updater.deinitialize() }
    updater.addAvailableValue(value, in: value.parentBlock)
    for c in copies { updater.addAvailableValue(c, in: c.parentBlock) }
    for u in uses {
      switch u {
      case .operand(let o): o.set(to: updater.getValue(atBeginOf: o.instruction.parentBlock), context)
      case .argument(let b, let k): b.terminator.operands[k].set(to: updater.getValue(atBeginOf: b), context)
      }
    }
  }
}
