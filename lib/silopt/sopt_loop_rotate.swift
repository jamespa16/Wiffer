// loop-rotate (lib/SILOptimizer/LoopTransforms/LoopRotate.cpp): a loop that starts with the test
// that ends it gets a copy of the test in front, and the test moves to the end. Then what the
// loop does first is done in every round, which hoisting (LICM, bcopts) needs to know.
//
// First every loop gets one block in front of it and one way back (canonicalizeLoop).

let soptLoopRotate = FunctionPass(name: "loop-rotate") { (f: Function, c: FunctionPassContext) in
  var rotation = SoptLoopRotation(f, c)
  if !rotation.run() { return }
  updateGuaranteedPhis(in: f, c)
  if c.needBreakInfiniteLoops { breakInfiniteLoops(in: f, c) }
  if c.needCompleteLifetimes { completeLifetimes(in: f, c) }
}

private struct SoptLoopRotation {
  private static let sizeLimit = 20
  private let context: FunctionPassContext
  /// Outer loops come before the loops in them. Kept up to date here: the pass manager's trees
  /// would have to be computed again after each loop.
  private var loops: [(header: BasicBlock, parent: Int)] = []
  private var innermost: [BasicBlock: Int] = [:]
  private var deadEnds: Set<BasicBlock> = []

  init(_ f: Function, _ c: FunctionPassContext) {
    context = c
    var work = c.loopTree.loops.map { (loop: $0, parent: -1) }, next = 0
    while next < work.count {
      let (l, parent) = work[next]
      loops.append((l.header, parent))
      for b in l.loopBlocks { innermost[b] = next }
      for i in l.innerLoops { work.append((i, next)) }
      next += 1
    }
    if loops.isEmpty { return }
    let dead = c.deadEndBlocks
    for b in f.blocks where dead.isDeadEnd(b) { deadEnds.insert(b) }
  }

  mutating func run() -> Bool {
    var changed = false
    for l in loops.indices.reversed() {
      if canonicalize(l) { changed = true }
      if rotate(l) { changed = true }
    }
    return changed
  }

  // MARK: Which block is in which loop

  private func contains(_ l: Int, _ b: BasicBlock) -> Bool {
    var x = innermost[b] ?? -1
    // An outer loop has a smaller number.
    while x > l { x = loops[x].parent }
    return x == l
  }
  private mutating func add(_ b: BasicBlock, _ l: Int) { if l >= 0 { innermost[b] = l } }
  /// A block on the way from one to the other: it is in the loops that both are in.
  private mutating func add(_ b: BasicBlock, from: BasicBlock, to: BasicBlock) {
    var l = innermost[from] ?? -1
    while l >= 0 && !contains(l, to) { l = loops[l].parent }
    add(b, l)
    if deadEnds.contains(to) { deadEnds.insert(b) }
  }
  private func waysIn(_ l: Int) -> [BasicBlock] { loops[l].header.predecessors.filter { !contains(l, $0) } }
  private func waysBack(_ l: Int) -> [BasicBlock] { loops[l].header.predecessors.filter { contains(l, $0) } }

  // MARK: One way in and one way back

  private mutating func canonicalize(_ l: Int) -> Bool {
    let header = loops[l].header
    var changed = false
    let before = waysIn(l)
    if before.count != 1 || !(before[0].terminator is BranchInst) {
      guard let last = header.previous, !before.isEmpty, canRedirect(before, to: header) else { return false }
      add(join(before, header, after: last), loops[l].parent)
      changed = true
    }
    let back = waysBack(l)
    if back.count > 1 && back.allSatisfy({ $0.terminator is BranchInst || $0.terminator is CondBranchInst }) && canRedirect(back, to: header) {
      add(join(back, header, after: back.last!), l)
      changed = true
    }
    return changed
  }

  /// Other terminators than branches would have to make the new block's arguments.
  private func canRedirect(_ from: [BasicBlock], to header: BasicBlock) -> Bool {
    header.arguments.isEmpty || from.allSatisfy { $0.terminator is BranchInst }
  }

  /// A block through which all of `from` go to the header.
  private func join(_ from: [BasicBlock], _ header: BasicBlock, after: BasicBlock) -> BasicBlock {
    let location = from.last!.terminator.location
    let new = context.createBlock(after: after)
    for a in header.arguments {
      let n = new.addArgument(type: a.type, ownership: a.ownership, context)
      n.bridged.obj.getAs(NsilValueNode.self).flags = a.bridged.obj.getAs(NsilValueNode.self).flags
    }
    for b in from { b.terminator.replaceBranchTarget(from: header, to: new, context) }
    Builder(atEndOf: new, location: location, context).createBranch(to: header, arguments: new.arguments.map { $0 as Value })
    context.notifyBranchesChanged()
    return new
  }

  // MARK: Rotation

  private mutating func rotate(_ l: Int) -> Bool {
    let header = loops[l].header
    guard let preheader = waysIn(l).singleElement, let entry = preheader.terminator as? BranchInst,
          let latch = waysBack(l).singleElement, latch != header, latch.terminator is BranchInst,
          !isOneBlock(header, latch), let test = header.terminator as? CondBranchInst else { return false }
    let staysIfTrue = contains(l, test.trueBlock)
    if staysIfTrue == contains(l, test.falseBlock) { return false }
    let body = staysIfTrue ? test.trueBlock : test.falseBlock, exit = staysIfTrue ? test.falseBlock : test.trueBlock
    // A body that can leave the loop too would not be done as a whole. One with another way in
    // is a loop of its own.
    if body.successors.contains(where: { !contains(l, $0) }) || body.singlePredecessor == nil || deadEnds.contains(exit) { return false }

    var cloner = SoptBlockCloner(header, context)
    guard let moves = whatToMove(l, header, &cloner) else { return false }
    for i in moves { i.move(before: entry, context) }
    let copy = cloner.cloneTarget(of: entry)
    cloner.updateSSA(copy)
    for (from, outer) in [(copy, preheader), (header, header)] {
      for s in from.successors { add(s, from: outer, to: s.successors[0]) }
    }
    loops[l].header = body
    _ = soptMergeWithSuccessor(preheader, context)
    _ = soptMergeWithSuccessor(latch, context)
    context.notifyBranchesChanged()
    return true
  }

  /// A loop of one block, but for the block on the way back.
  private func isOneBlock(_ header: BasicBlock, _ latch: BasicBlock) -> Bool {
    if latch.singlePredecessor != header { return false }
    return latch.instructions.allSatisfy { $0 is TermInst || soptInlineCost($0.bridged) == 0 }
  }

  /// canDuplicateOrMoveToPreheader: what the header computes from outside of the loop needs no
  /// copy. Nil if the rest can't be copied, or is too much.
  private func whatToMove(_ l: Int, _ header: BasicBlock, _ cloner: inout SoptBlockCloner) -> [Instruction]? {
    var moves: [Instruction] = [], isInvariant: Set<ObjectIdentifier> = [], cost = 0
    func hasInvariantOperands(_ i: Instruction) -> Bool {
      i.operands.allSatisfy { o in
        if o.value is Undef { return false }
        if let d = o.value.definingInstruction, isInvariant.contains(ObjectIdentifier(d)) { return true }
        return !contains(l, o.value.parentBlock)
      }
    }
    for i in header.instructions {
      if i is DeallocStackInst || !cloner.canClone(i) { return nil }
      var moves1 = false
      switch i {
      case is FunctionRefInst, is DynamicFunctionRefInst, is PreviousDynamicFunctionRefInst, is IntegerLiteralInst: moves1 = true
      case is ClassMethodInst, is SuperMethodInst, is WitnessMethodInst:
        if !hasInvariantOperands(i) { continue }
        moves1 = true
      case is TermInst, is AllocStackInst, is AllocRefInstBase, is AllocBoxInst, is AllocExistentialBoxInst: break
      default:
        moves1 = !i.mayHaveSideEffects && !i.mayReadFromMemory && !hasOwnership(i) && hasInvariantOperands(i)
      }
      if moves1 {
        moves.append(i)
        isInvariant.insert(ObjectIdentifier(i))
      } else {
        cost += soptInlineCost(i.bridged)
        if cost >= SoptLoopRotation.sizeLimit { return nil }
      }
    }
    return moves
  }

  private func hasOwnership(_ i: Instruction) -> Bool {
    if !i.parentFunction.hasOwnership { return false }
    return i.operands.contains { $0.value.ownership != .none } || i.results.contains { $0.ownership != .none }
  }
}
