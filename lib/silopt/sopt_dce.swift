// "dce" (lib/SILOptimizer/Transforms/DeadCodeElimination.cpp): what doesn't lead to an
// effect goes, also branches that only choose between ways to do nothing, and phis in a
// cycle. A block matters if something in it does; then the branches matter that decide
// whether it runs, which are the edges that enter its part of the post-dominator tree from
// outside (Cytron et al., control dependence).
//
// What is live is found on the nodes of lib/nativesil: the pass runs dozens of times on each
// function and rarely finds anything.

let soptDCE = FunctionPass(name: "dce") { (f: Function, c: FunctionPassContext) in
  guard let control = SoptControlDependence(f, BridgedPassContext(c._bridged).manager.postDominators(f)) else { return }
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
  let blocks: SoptBlocks
  private let tree: SoptTree
  private var level: [Int32] = []
  /// The blocks before a node that it doesn't post-dominate: lists in `entries`.
  private var firstDeciding: [Int32] = []
  private var entries: [(block: Int32, next: Int32)] = []
  /// The lowest level of the deciding blocks in the node's part of the tree.
  private var lowest: [Int32] = []

  /// Nil if a block is not in the tree.
  init?(_ f: Function, _ post: SoptDomTree) {
    blocks = post.blocks
    var t = post.structure
    let n = t.count
    if blocks.blocks.count == 1 { tree = t; return }
    level = [Int32](repeating: 0, count: n)
    lowest = [Int32](repeating: Int32.max, count: n)
    firstDeciding = [Int32](repeating: -1, count: n)
    var order = [Int32(t.root)], k = 0
    order.reserveCapacity(n)
    while k < order.count {
      let x = Int(order[k])
      k += 1
      var c = t.firstChild[x]
      while c >= 0 { level[Int(c)] = level[x] + 1; order.append(c); c = t.nextSibling[Int(c)] }
    }
    if order.count != n { return nil }
    for x in 0 ..< blocks.blocks.count {
      var p = nsilBlock(blocks.blocks[x]).firstPred
      while let q = p {
        p = q.pointee.next
        let y = blocks.node(BridgedBasicBlock(nsilInst(q.pointee.terminator).parent!))!
        if x != y && t.isAncestor(x, of: y) { continue }
        entries.append((Int32(y), firstDeciding[x]))
        firstDeciding[x] = Int32(entries.count - 1)
        lowest[x] = min(lowest[x], level[y])
      }
    }
    for x in order.reversed() where Int(x) != t.root {
      let p = Int(t.parent[Int(x)])
      lowest[p] = min(lowest[p], lowest[Int(x)])
    }
    tree = t
  }

  func appendDecidingBlocks(for x: Int, to found: inout [Int32]) {
    if level.isEmpty { return }
    var work = [Int32(x)]
    while let n = work.popLast() {
      let k = Int(n)
      if lowest[k] > level[x] { continue }
      var e = firstDeciding[k]
      while e >= 0 {
        let (p, next) = entries[Int(e)]
        if level[Int(p)] <= level[x] { found.append(p) }
        e = next
      }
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
  private let hasOwnership: Bool
  /// Instructions and arguments.
  private let live: NsilBitfield
  private let hasDependents: NsilBitfield
  private var isLiveBlock: [Bool]
  private var worklist: [SwiftObject] = []
  /// Instructions that matter if the value does.
  private var dependents: [SwiftObject: [SwiftObject]] = [:]
  private var deciding: [Int32] = []
  private var changedBranches = false

  init(_ f: Function, _ c: FunctionPassContext, _ d: SoptControlDependence) {
    function = f
    context = c
    control = d
    hasOwnership = f.hasOwnership
    live = NsilBitfield(f)
    hasDependents = NsilBitfield(f)
    isLiveBlock = [Bool](repeating: false, count: d.blocks.blocks.count)
  }
  func deinitialize() {
    hasDependents.release()
    live.release()
  }

  mutating func run() -> Bool {
    markLive()
    removeDead()
    return changedBranches
  }

  // MARK: What is live

  private mutating func mark(instruction p: SwiftObject) { if live.assign(node: p, true) { worklist.append(p) } }

  private mutating func mark(value p: SwiftObject) {
    let n = p.getAs(NsilValueNode.self)
    switch n.nodeKind {
    case .instruction, .singleValueInstruction: mark(instruction: p); return
    case .multiValueResult: mark(instruction: p.getAs(NsilOwnedValueNode.self).owner!); return
    case .undef, .placeholder: return
    case .argument, .functionArgument: break
    }
    if !live.assign(node: p, true) { return }
    let a = p.getAs(NsilOwnedValueNode.self), block = a.owner!
    markDeciding(block)
    var u = n.firstUse
    while let o = u {
      let user = o.pointee.user
      if nsilInst(user).nsilKind == .debugValueInst { mark(instruction: user) }
      u = o.pointee.nextUse
    }
    markDependents(of: p)
    if n.nodeKind == .functionArgument { return }
    let index = nsilBlock(block).nsilArguments.firstIndex(of: p)!
    var s = nsilBlock(block).firstPred
    while let x = s {
      let t = x.pointee.terminator, i = nsilInst(t)
      mark(instruction: t)
      if i.nsilKind == .branchInst, let v = i.nsilOperands![index].value { mark(value: v) }
      s = x.pointee.next
    }
  }

  private mutating func markDependents(of v: SwiftObject) {
    if hasDependents.contains(node: v), let d = dependents[v] { for i in d { mark(instruction: i) } }
    // A reborrow has to happen.
    if !hasOwnership || BridgedValue(obj: v).getOwnership() != .Guaranteed { return }
    var u = v.getAs(NsilValueNode.self).firstUse
    while let o = u {
      let i = nsilInst(o.pointee.user)
      if i.nsilKind == .branchInst, BridgedOperand(op: o).isLifetimeEnding() { markDeciding(i.parent!) }
      u = o.pointee.nextUse
    }
  }

  private mutating func markDeciding(_ b: SwiftObject) {
    guard let n = control.blocks.node(BridgedBasicBlock(b)), !isLiveBlock[n] else { return }
    isLiveBlock[n] = true
    deciding.removeAll(keepingCapacity: true)
    control.appendDecidingBlocks(for: n, to: &deciding)
    for p in deciding { mark(instruction: nsilBlock(control.blocks.blocks[Int(p)]).last!) }
  }

  /// An owned value that nothing consumes ends where the program does.
  private mutating func markUnconsumed(_ v: SwiftObject) {
    if !hasOwnership || BridgedValue(obj: v).getOwnership() != .Owned { return }
    var u = v.getAs(NsilValueNode.self).firstUse
    while let o = u {
      if BridgedOperand(op: o).isLifetimeEnding() { return }
      u = o.pointee.nextUse
    }
    mark(value: v)
  }

  private mutating func addDependent(_ i: SwiftObject, on v: SwiftObject) {
    _ = hasDependents.assign(node: v, true)
    dependents[v, default: []].append(i)
  }

  private func isUseful(_ p: SwiftObject) -> Bool {
    let i = BridgedInstruction(p), n = nsilInst(p)
    switch n.nsilKind {
    case .unconditionalCheckedCastInst: return false
    case .loadInst: if i.LoadInst_getLoadOwnership() == 2 { return false }
    case .unreachableInst, .allocRefInst, .allocRefDynamicInst, .unconditionalCheckedCastAddrInst: return true
    case .returnInst, .returnBorrowInst, .throwInst, .throwAddrInst, .unwindInst: return true
    case .builtinInst: if i.BuiltinInst_getID() == .OnFastPath { return true }
    case .moveValueInst: if i.MoveValue_isLexical() { return true }
    case .beginBorrowInst: if i.BeginBorrow_isLexical() { return true }
    case .allocStackInst: if i.AllocStackInst_isLexical() { return true }
    default: break
    }
    switch i.getMemBehavior() {
    case .None, .MayRead: break
    default: return true
    }
    if !hasOwnership { return false }
    let isTerminator = n.nsilKind.category == .term
    for k in 0 ..< Int(n.numOperands - n.numTypeDependent) {
      let o = BridgedOperand(op: n.nsilOperands! + k), t = o.getValue().getType()
      if isTerminator {
        // It would become a destroy_value, which would run the deinit.
        if t.type.isValueTypeWithDeinit, o.isLifetimeEnding(), o.getValue().getOwnership() == .Owned { return true }
      } else if t.isMoveOnly(), o.isLifetimeEnding() { return true }
      // Nothing else ends the lifetime of a value that can't be copied.
    }
    return false
  }

  /// The scopes that a reborrowed borrow is in are not found through the phis.
  private mutating func markEnclosingScopes(_ i: SingleValueInstruction) {
    if !i.uses.contains(where: { $0.instruction is BranchInst && $0.endsLifetime }) { return }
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
          if u.instruction is EndBorrowInst { mark(instruction: SwiftObject(u.instruction)) }
          if let phi = Phi(using: u) { work.append(phi.value) }
        }
        for u in v.uses where u.index == 0 { if let f = u.instruction as? BorrowedFromInst { work.append(f) } }
      }
    }
  }

  private mutating func markLive() {
    for b in control.blocks.blocks {
      if hasOwnership { for a in nsilBlock(b).nsilArguments { markUnconsumed(a) } }
      var next = nsilBlock(b).first
      while let p = next {
        next = nsilInst(p).nsilNext
        collect(p)
      }
    }
    while let p = worklist.popLast() { propagate(p) }
  }

  /// Marks `p` if it matters in itself, or remembers what it depends on.
  private mutating func collect(_ p: SwiftObject) {
    let n = nsilInst(p)
    switch n.nsilKind {
    case .condFailInst:
      // The check of an operation goes with the operation.
      if let c = n.nsilOperands![0].value, c.getAs(NsilValueNode.self).nodeKind == .singleValueInstruction,
        nsilInst(c).nsilKind == .tupleExtractInst, let b = nsilInst(c).nsilOperands![0].value,
        b.getAs(NsilValueNode.self).nodeKind == .singleValueInstruction, nsilInst(b).nsilKind == .builtinInst { addDependent(p, on: b) }
      else { mark(instruction: p) }
    case .fixLifetimeInst:
      let v = n.nsilOperands![0].value!, t = BridgedValue(obj: v).getType()
      if !t.isAddress() && t.isTrivial(function.bridged) { addDependent(p, on: v) } else { mark(instruction: p) }
    case .endBorrowInst:
      let v = BridgedValue(obj: n.nsilOperands![0].value!).value
      if let phi = Phi((v as? BorrowedFromInst)?.borrowedValue ?? v), phi.value.isLexical || phi.value.bridged.findPointerEscape() { mark(instruction: p) }
      addDependent(p, on: v.bridged.obj)
    case .borrowedFromInst: addDependent(p, on: n.nsilOperands![0].value!)
    case .beginBorrowInst, .loadBorrowInst: markEnclosingScopes(p.getAs(SingleValueInstruction.self))
    default:
      if isUseful(p) { mark(instruction: p) }
      if !hasOwnership { return }
      if n.nodeKind == .singleValueInstruction { markUnconsumed(p) }
      else if n.nsilKind.category == .multiple, let e = n.extra { for r in e.results { markUnconsumed(r) } }
    }
  }

  private mutating func propagate(_ p: SwiftObject) {
    let n = nsilInst(p)
    markDeciding(n.parent!)
    switch n.nsilKind {
    // What it passes on matters if the phi does.
    case .branchInst: return
    case .condBranchInst: mark(value: n.nsilOperands![0].value!)
    default: for k in 0 ..< Int(n.numOperands) { if let v = n.nsilOperands![k].value { mark(value: v) } }
    }
    if n.nodeKind == .singleValueInstruction { markDependents(of: p) }
    else if n.nsilKind.category == .multiple, let e = n.extra { for r in e.results { markDependents(of: r) } }
  }

  // MARK: Removing the rest

  /// `o` ends the lifetime of a value and goes; the value stays.
  private func endLifetime(_ o: Operand, before i: Instruction) {
    let v = o.value
    if !o.endsLifetime || !live.contains(node: v.definingInstruction.map { SwiftObject($0) } ?? v.bridged.obj) { return }
    let b = Builder(before: i, location: i.location.asAutoGenerated, context)
    switch v.ownership {
    case .owned: _ = live.assign(node: SwiftObject(b.createDestroyValue(operand: v)), true)
    case .guaranteed: _ = live.assign(node: SwiftObject(b.createEndBorrow(of: v)), true)
    default: break
    }
  }

  private func replaceByUndef(_ v: Value) {
    if !v.uses.isEmpty { v.uses.replaceAll(with: Undef.get(type: v.type, context), context) }
  }

  private mutating func removeDead() {
    var dead: [SwiftObject] = [], hasDeadArguments = false
    for b in control.blocks.blocks {
      let x = nsilBlock(b)
      for a in x.nsilArguments {
        let n = a.getAs(NsilValueNode.self)
        if n.nodeKind == .argument && (hasOwnership || n.firstUse != nil) && !live.contains(node: a) { hasDeadArguments = true }
      }
      var next = x.first
      while let p = next {
        let n = nsilInst(p)
        next = n.nsilNext
        if n.nsilKind != .debugValueInst && n.nsilKind != .branchInst && !live.contains(node: p) { dead.append(p) }
      }
    }
    if dead.isEmpty && !hasDeadArguments { return }
    // Users first: what they compute goes through several instructions.
    for p in dead.reversed() where nsilInst(p).nsilKind.category != .term { context.salvageDebugInfo(of: p.getAs(Instruction.self)) }
    for b in function.blocks {
      removeArguments(of: b)
      for i in b.instructions where !live.contains(node: SwiftObject(i)) && !(i is BranchInst) && !(i is DebugValueInst) {
        guard let t = i as? TermInst else {
          for r in i.results { replaceByUndef(r) }
          context.erase(instruction: i, salvageDebugInfo: false)
          continue
        }
        var target = control.parent(of: b)
        while let x = target, !isLiveBlock[control.blocks.node(x.bridged)!] { target = control.parent(of: x) }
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
      if a is FunctionArgument || live.contains(node: SwiftObject(a)) { continue }
      replaceByUndef(a)
      if !hasOwnership || a.ownership == .none { continue }
      guard let phi = Phi(a) else {
        if a.ownership == .owned {
          _ = live.assign(node: SwiftObject(Builder(atBeginOf: b, location: b.instructions.first!.location.asAutoGenerated, context).createDestroyValue(operand: a)), true)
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
