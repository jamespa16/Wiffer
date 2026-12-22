// "dce" (lib/SILOptimizer/Transforms/DeadCodeElimination.cpp): what doesn't lead to an
// effect goes, also branches that only choose between ways to do nothing, and phis in a
// cycle. A block matters if something in it does; then the branches matter that decide
// whether it runs, which are the edges that enter its part of the post-dominator tree from
// outside (Cytron et al., control dependence).

let soptDCE = FunctionPass(name: "dce") { (f: Function, c: FunctionPassContext) in
  let tree = SoptDomTree(postDominatorsOf: f.bridged.node)
  guard let control = SoptControlDependence(f, tree) else { return }
  var d = SoptDeadCode(f, c, control)
  let changedBranches = d.run()
  d.deinitialize()
  if !changedBranches { return }
  _ = c.removeDeadBlocks(in: f)
  if c.needBreakInfiniteLoops { breakInfiniteLoops(in: f, c) }
  if c.needCompleteLifetimes { completeLifetimes(in: f, c) }
}

/// Which branches decide whether a block runs.
private struct SoptControlDependence {
  private let blocks: SoptBlocks
  private let tree: SoptTree
  private var level: [Int32]
  /// The blocks before a node that it doesn't post-dominate.
  private var deciding: [[Int32]]
  /// The lowest level of `deciding` in the node's part of the tree.
  private var lowest: [Int32]

  /// Nil if a block is not in the tree.
  init?(_ f: Function, _ post: SoptDomTree) {
    blocks = post.blocks
    var t = post.structure
    let n = t.count
    level = [Int32](repeating: 0, count: n)
    lowest = [Int32](repeating: Int32.max, count: n)
    deciding = [[Int32]](repeating: [], count: n)
    var order = [Int32(t.root)], k = 0
    while k < order.count {
      let x = Int(order[k])
      k += 1
      var c = t.firstChild[x]
      while c >= 0 { level[Int(c)] = level[x] + 1; order.append(c); c = t.nextSibling[Int(c)] }
    }
    if order.count != n { return nil }
    for b in f.blocks {
      let x = blocks.node(b.bridged)!
      for p in b.predecessors {
        let y = blocks.node(p.bridged)!
        if x != y && t.isAncestor(x, of: y) { continue }
        deciding[x].append(Int32(y))
        lowest[x] = min(lowest[x], level[y])
      }
    }
    for x in order.reversed() where Int(x) != t.root {
      let p = Int(t.parent[Int(x)])
      lowest[p] = min(lowest[p], lowest[Int(x)])
    }
    tree = t
  }

  func forEachDecidingBlock(for b: BasicBlock, _ body: (BasicBlock) -> Void) {
    guard let x = blocks.node(b.bridged) else { return }
    var work = [Int32(x)]
    while let n = work.popLast() {
      let k = Int(n)
      if lowest[k] > level[x] { continue }
      for p in deciding[k] where level[Int(p)] <= level[x] { body(BridgedBasicBlock(blocks.blocks[Int(p)]).block) }
      var c = tree.firstChild[k]
      while c >= 0 { work.append(c); c = tree.nextSibling[Int(c)] }
    }
  }

  func parent(of b: BasicBlock) -> BasicBlock? {
    guard let x = blocks.node(b.bridged) else { return nil }
    let p = Int(tree.parent[x])
    return p < 0 || p >= blocks.blocks.count ? nil : BridgedBasicBlock(blocks.blocks[p]).block
  }
}

private struct SoptDeadCode {
  private let function: Function
  private let context: FunctionPassContext
  private let control: SoptControlDependence
  private var liveArguments: ValueSet
  private var liveInstructions: InstructionSet
  private var liveBlocks: BasicBlockSet
  private var worklist: [Instruction] = []
  /// Instructions that matter if the value does.
  private var dependents: [ObjectIdentifier: [Instruction]] = [:]
  private var changedBranches = false

  init(_ f: Function, _ c: FunctionPassContext, _ d: SoptControlDependence) {
    function = f
    context = c
    control = d
    liveArguments = ValueSet(c)
    liveInstructions = InstructionSet(c)
    liveBlocks = BasicBlockSet(c)
  }
  mutating func deinitialize() {
    liveBlocks.deinitialize()
    liveInstructions.deinitialize()
    liveArguments.deinitialize()
  }

  mutating func run() -> Bool {
    markLive()
    removeDead()
    return changedBranches
  }

  // MARK: What is live

  private mutating func mark(_ i: Instruction) { if liveInstructions.insert(i) { worklist.append(i) } }

  private mutating func mark(_ v: Value) {
    if let i = v.definingInstruction { mark(i); return }
    guard let a = v as? Argument, liveArguments.insert(a) else { return }
    markDeciding(a.parentBlock)
    for u in a.uses where u.instruction is DebugValueInst { mark(u.instruction) }
    markDependents(of: a)
    let index = a.index
    if a is FunctionArgument { return }
    for p in a.parentBlock.predecessors {
      let t = p.terminator
      mark(t)
      if let br = t as? BranchInst { mark(br.operands[index].value) }
    }
  }

  private mutating func markDependents(of v: Value) {
    if let d = dependents[ObjectIdentifier(v)] { for i in d { mark(i) } }
    // A reborrow has to happen.
    if v.ownership != .guaranteed { return }
    for u in v.uses where u.endsLifetime && u.instruction is BranchInst { markDeciding(u.instruction.parentBlock) }
  }

  private mutating func markDeciding(_ b: BasicBlock) {
    if !liveBlocks.insert(b) { return }
    var found: [Instruction] = []
    control.forEachDecidingBlock(for: b) { found.append($0.terminator) }
    for t in found { mark(t) }
  }

  /// An owned value that nothing consumes ends where the program does.
  private mutating func markUnconsumed(_ v: Value) {
    if v.ownership == .owned && !v.uses.contains(where: { $0.endsLifetime }) { mark(v) }
  }

  private mutating func addDependent(_ i: Instruction, on v: Value) { dependents[ObjectIdentifier(v), default: []].append(i) }

  private func isUseful(_ i: Instruction) -> Bool {
    switch i {
    case is UnconditionalCheckedCastInst: return false
    case let l as LoadInst where l.loadOwnership == .copy: return false
    case is UnreachableInst, is AllocRefInstBase: return true
    case let b as BuiltinInst where b.id == .OnFastPath: return true
    default: break
    }
    if i.mayHaveSideEffects { return true }
    for r in i.results where r.isLexical { return true }
    if let t = i as? TermInst {
      if t.isFunctionExiting { return true }
      // It would become a destroy_value, which would run the deinit.
      for o in t.operands where o.endsLifetime && o.value.ownership == .owned && o.value.type.isValueTypeWithDeinit { return true }
    }
    // Nothing else ends the lifetime of a value that can't be copied.
    if !(i is TermInst) { for o in i.operands where o.endsLifetime && o.value.type.isMoveOnly { return true } }
    return false
  }

  /// The scopes that a reborrowed borrow is in are not found through the phis.
  private mutating func markEnclosingScopes(_ i: SingleValueInstruction) {
    if !i.uses.contains(where: { $0.endsLifetime && $0.instruction is BranchInst }) { return }
    let base: Value
    if let l = i as? LoadBorrowInst {
      guard let r = l.address.accessBase.reference else { return }
      base = r
    } else {
      base = i.operands[0].value
      if base.ownership != .guaranteed { return }
    }
    for b in base.getBorrowIntroducers(context) {
      var work: [Value] = [b.value], seen = Set<ObjectIdentifier>()
      while let v = work.popLast() {
        if !seen.insert(ObjectIdentifier(v)).inserted { continue }
        for u in v.uses where u.endsLifetime {
          if u.instruction is EndBorrowInst { mark(u.instruction) }
          if let phi = Phi(using: u) { work.append(phi.value) }
        }
        for u in v.uses where u.index == 0 { if let f = u.instruction as? BorrowedFromInst { work.append(f) } }
      }
    }
  }

  private mutating func markLive() {
    for b in function.blocks {
      for a in b.arguments { markUnconsumed(a) }
      for i in b.instructions {
        switch i {
        case let c as CondFailInst:
          // The check of an operation goes with the operation.
          if let t = c.condition as? TupleExtractInst, let b = t.tuple as? BuiltinInst { addDependent(c, on: b) } else { mark(c) }
        case is FixLifetimeInst:
          let v = i.operands[0].value
          if !v.type.isAddress && v.type.isTrivial(in: function) { addDependent(i, on: v) } else { mark(i) }
        case is EndBorrowInst:
          let v = i.operands[0].value
          if let phi = Phi((v as? BorrowedFromInst)?.borrowedValue ?? v), phi.value.isLexical || phi.value.bridged.findPointerEscape() { mark(i) }
          addDependent(i, on: v)
        case is BorrowedFromInst: addDependent(i, on: i.operands[0].value)
        case is BeginBorrowInst, is LoadBorrowInst: markEnclosingScopes(i as! SingleValueInstruction)
        default:
          if isUseful(i) { mark(i) }
          for r in i.results { markUnconsumed(r) }
        }
      }
    }
    while let i = worklist.popLast() { propagate(i) }
  }

  private mutating func propagate(_ i: Instruction) {
    markDeciding(i.parentBlock)
    switch i {
    // What it passes on matters if the phi does.
    case is BranchInst: return
    case let c as CondBranchInst: mark(c.condition)
    default:
      for o in i.operands { mark(o.value) }
      for o in i.typeDependentOperands { mark(o.value) }
    }
    if i is TermInst { return }
    for r in i.results { markDependents(of: r) }
  }

  // MARK: Removing the rest

  private func isLive(_ v: Value) -> Bool {
    if let i = v.definingInstruction { return liveInstructions.contains(i) }
    return v is Argument && liveArguments.contains(v)
  }

  /// `o` ends the lifetime of a value and goes; the value stays.
  private mutating func endLifetime(_ o: Operand, before i: Instruction) {
    let v = o.value
    if !o.endsLifetime || !isLive(v) { return }
    let b = Builder(before: i, location: i.location.asAutoGenerated, context)
    switch v.ownership {
    case .owned: liveInstructions.insert(b.createDestroyValue(operand: v))
    case .guaranteed: liveInstructions.insert(b.createEndBorrow(of: v))
    default: break
    }
  }

  private func replaceByUndef(_ v: Value) {
    if !v.uses.isEmpty { v.uses.replaceAll(with: Undef.get(type: v.type, context), context) }
  }

  private mutating func removeDead() {
    var dead: [Instruction] = []
    for i in function.instructions where !liveInstructions.contains(i) && !(i is TermInst) && !(i is DebugValueInst) { dead.append(i) }
    // Users first: what they compute goes through several instructions.
    for i in dead.reversed() { context.salvageDebugInfo(of: i) }
    for b in function.blocks {
      removeArguments(of: b)
      for i in b.instructions where !liveInstructions.contains(i) && !(i is BranchInst) && !(i is DebugValueInst) {
        guard let t = i as? TermInst else {
          for r in i.results { replaceByUndef(r) }
          context.erase(instruction: i, salvageDebugInfo: false)
          continue
        }
        var target = control.parent(of: b)
        while let x = target, !liveBlocks.contains(x) { target = control.parent(of: x) }
        guard let target else { continue }
        for o in t.operands { endLifetime(o, before: t) }
        Builder(before: t, context).createBranch(to: target, arguments: target.arguments.map { a -> Value in Undef.get(type: a.type, context) })
        context.erase(instruction: t)
        changedBranches = true
      }
    }
  }

  private mutating func removeArguments(of b: BasicBlock) {
    var k = 0
    while k < b.arguments.count {
      let a = b.arguments[k]
      k += 1
      if liveArguments.contains(a) { continue }
      if !(a is FunctionArgument) { replaceByUndef(a) }
      if !function.hasOwnership || a.ownership == .none { continue }
      guard let phi = Phi(a) else {
        if a.ownership == .owned && !(a is FunctionArgument) {
          liveInstructions.insert(Builder(atBeginOf: b, location: b.instructions.first!.location.asAutoGenerated, context).createDestroyValue(operand: a))
        }
        continue
      }
      for o in phi.incomingOperands { endLifetime(o, before: o.instruction) }
      erasePhiArgument(phi: phi, context)
      k -= 1
      changedBranches = true
    }
  }
}
