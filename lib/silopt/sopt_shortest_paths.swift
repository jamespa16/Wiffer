// What the inliner knows about how often a block runs: blocks that are only reached when
// `_slowPath` is true (lib/SILOptimizer/Analysis/ColdBlockInfo.cpp, without profiles), the
// cost of instructions (instructionInlineCost in Utils/SILInliner.cpp), and the shortest way
// through a function and its loops (ShortestPathAnalysis in Utils/PerformanceInlinerUtils.cpp).

/// The blocks by their node in the dominator tree; empty if no block is cold.
struct SoptColdBlocks {
  private enum Temperature: UInt8 { case unknown = 0, warm = 1, cold = 2, both = 3 }
  private var state: [UInt8] = []

  func isCold(_ n: Int) -> Bool { n < state.count && state[n] == 2 }

  /// Bool's integer, if the condition takes it out of one.
  private static func condition(_ v: Value) -> Value {
    guard let e = v as? StructExtractInst else { return v }
    if let s = e.struct as? StructInst, e.fieldIndex < s.operands.count { return s.operands[e.fieldIndex].value }
    return e.struct
  }
  private static func expected(_ v: Value) -> Bool? {
    switch v {
    case let b as BuiltinInst where b.id == .Expect || b.name.string.hasPrefix("int_expect"):
      if b.arguments.count > 1, let l = condition(b.arguments[1]) as? IntegerLiteralInst, let x = l.value { return x != 0 }
    case let a as ApplyInst:
      guard let f = a.referencedFunction, !f.bridged.node.nsilSemanticsAttrs.isEmpty else { return nil }
      if f.hasSemanticsAttribute("slowpath") { return false }
      if f.hasSemanticsAttribute("fastpath") { return true }
    default: break
    }
    return nil
  }

  init(_ f: Function, _ dom: SoptDomTree, postDominators: () -> SoptDomTree) {
    let blocks = dom.blocks.blocks
    var changed = false, hasExpectation = [Bool](repeating: false, count: 0)
    var s: [UInt8] = []
    func set(_ c: CondBranchInst, _ value: Bool) {
      // A critical edge leads to a block that is reached in other ways, too.
      if c.trueBlock.singlePredecessor == nil || c.falseBlock.singlePredecessor == nil { return }
      if s.isEmpty { s = [UInt8](repeating: 0, count: blocks.count) }
      for (b, t) in [(c.trueBlock, value ? 1 : 2), (c.falseBlock, value ? 2 : 1)] as [(BasicBlock, UInt8)] {
        guard let n = dom.blocks.node(b.bridged), s[n] & t == 0 else { continue }
        s[n] |= t
        changed = true
      }
    }
    for (n, b) in blocks.enumerated() {
      guard let c = BridgedBasicBlock(b).block.terminator as? CondBranchInst,
            let v = SoptColdBlocks.expected(SoptColdBlocks.condition(c.condition)) else { continue }
      if hasExpectation.isEmpty { hasExpectation = [Bool](repeating: false, count: blocks.count) }
      set(c, v)
      hasExpectation[n] = true
    }
    if !changed { return }

    // What a cold block dominates is cold, and what leads only to one.
    var work: [Int32] = []
    for n in blocks.indices where s[n] == 2 { work.append(Int32(n)) }
    while let n = work.popLast() {
      var c = dom.firstChild(of: BridgedBasicBlock(blocks[Int(n)]))
      while c >= 0 {
        if s[Int(c)] != 2 { s[Int(c)] = 2; work.append(c) }
        c = dom.child(c).next
      }
    }
    let post = postDominators()
    for n in blocks.indices where s[n] == 2 { work.append(Int32(n)) }
    while let n = work.popLast() {
      var c = post.firstChild(of: BridgedBasicBlock(blocks[Int(n)]))
      while c >= 0 {
        let (b, next) = post.child(c)
        if let m = dom.blocks.node(BridgedBasicBlock(b)), s[m] != 2 { s[m] = 2; work.append(Int32(m)) }
        c = next
      }
    }
    state = s
    // Backwards, until nothing changes: a phi that says which way to go, on the first round,
    // and blocks whose successors are all cold.
    var isFirst = true
    repeat {
      changed = false
      for n in blocks.indices.reversed() {
        let t = BridgedBasicBlock(blocks[n]).block.terminator
        if isFirst, !hasExpectation[n], let c = t as? CondBranchInst,
           let v = search(SoptColdBlocks.condition(c.condition), dom, 0) { set(c, v); state = s }
        if s[n] == 2 || t.successors.isEmpty { continue }
        if t.successors.allSatisfy({ b in dom.blocks.node(b.bridged).map { s[$0] == 2 } ?? false }) { s[n] = 2; state = s; changed = true }
      }
      isFirst = false
    } while changed
  }

  /// The value that a phi has on all ways that aren't cold.
  private func search(_ v: Value, _ dom: SoptDomTree, _ depth: Int) -> Bool? {
    if depth > 3 { return nil }
    guard let phi = Phi(v) else { return nil }
    var found: Bool? = nil
    for o in phi.incomingOperands {
      if let n = dom.blocks.node(o.instruction.parentBlock.bridged), isCold(n) { continue }
      var x: Bool? = nil
      if let l = o.value as? IntegerLiteralInst { x = l.value.map { $0 != 0 } } else { x = search(o.value, dom, depth + 1) }
      guard let x else { return nil }
      if let found, found != x { return nil }
      found = x
    }
    return found
  }
}

/// 0 for what costs no code, else 1.
func soptInlineCost(_ i: BridgedInstruction) -> Int {
  switch i.kind {
  case .integerLiteralInst, .floatLiteralInst, .debugValueInst, .debugStepInst, .stringLiteralInst, .fixLifetimeInst, .endBorrowInst,
       .beginBorrowInst, .borrowedFromInst, .markDependenceInst, .markDependenceAddrInst, .mergeIsolationRegionInst,
       .previousDynamicFunctionRefInst, .dynamicFunctionRefInst, .functionRefInst, .allocGlobalInst, .globalAddrInst,
       .baseAddrForOffsetInst, .endLifetimeInst, .extendLifetimeInst, .diagnoseInst, .uncheckedOwnershipConversionInst, .bindMemoryInst,
       .rebindMemoryInst, .moveValueInst, .dropDeinitInst, .markUnresolvedNonCopyableValueInst, .copyableToMoveOnlyWrapperValueInst,
       .moveOnlyWrapperToCopyableValueInst, .specifyTestInst, .uncheckedOwnershipInst, .implicitActorToOpaqueIsolationCastInst, .markUnresolvedReferenceBindingInst, .endFormalScopeInst, .moveOnlyWrapperToCopyableAddrInst, .copyableToMoveOnlyWrapperAddrInst,
       .moveOnlyWrapperToCopyableBoxInst, .ignoredUseInst, .makeBorrowInst, .dereferenceBorrowInst, .makeAddrBorrowInst,
       .dereferenceAddrBorrowInst, .initBorrowAddrInst, .dereferenceBorrowAddrInst,
       .tupleElementAddrInst, .structElementAddrInst, .projectBlockStorageInst, .packLengthInst, .typeValueInst, .dynamicPackIndexInst,
       .packPackIndexInst, .scalarPackIndexInst, .tupleInst, .structInst, .structExtractInst, .tupleExtractInst, .destructureStructInst,
       .destructureTupleInst, .addressToPointerInst, .pointerToAddressInst, .uncheckedRefCastInst, .uncheckedRefCastAddrInst,
       .uncheckedAddrCastInst, .uncheckedTrivialBitCastInst, .uncheckedBitwiseCastInst, .uncheckedValueCastInst, .rawPointerToRefInst,
       .refToRawPointerInst, .upcastInst, .endInitLetRefInst, .thinToThickFunctionInst, .convertFunctionInst,
       .convertEscapeToNoEscapeInst, .bridgeObjectToWordInst, .objCProtocolInst, .objCExistentialMetatypeToObjectInst,
       .objCMetatypeToObjectInst, .unreachableInst, .returnInst, .returnBorrowInst, .throwInst, .throwAddrInst, .unwindInst, .yieldInst,
       .endCOWMutationInst, .endCOWMutationAddrInst, .getAsyncContinuationAddrInst, .getAsyncContinuationInst:
    return 0
  case .beginAccessInst: return i.getAs(BeginAccessInst.self).enforcement == .dynamic ? 1 : 0
  case .endAccessInst: return i.getAs(EndAccessInst.self).beginAccess.enforcement == .dynamic ? 1 : 0
  case .metatypeInst: return i.getAs(MetatypeInst.self).type.bridged.ast.getRepresentationOfMetatype() == .Thin ? 0 : 1
  // Free in an empty block, upstream. There a debug_value is enough to make a block not empty, and
  // that is what the limits are made for: without debug_values far more would be inlined.
  case .branchInst: return i.node.nsilPrevious == nil && !i.node.module!.lacksDebugInfo ? 0 : 1
  case .builtinInst:
    switch i.BuiltinInst_getID() {
    case .OnFastPath, .Expect: return 0
    case .None: return i.BuiltinInst_getName().hasPrefix("int_expect") ? 0 : 1
    default: return 1
    }
  default: return 1
  }
}

struct SoptWeight {
  /// How long the scope around the call takes, a loop or the function; negative: not known yet.
  var length = -1
  /// Larger inside of loops.
  var loop = 0

  /// The basic idea upstream: length is bad, loops are good. The largest benefit counts.
  func update(_ benefit: inout Int, _ importance: Int) {
    let new: Int
    switch length {
    case 321...: new = importance
    case 161 ... 320: new = importance + loop * 4
    case 81 ... 160: new = importance + loop * 8
    case 41 ... 80: new = importance + loop * 12
    case 21 ... 40: new = importance + loop * 16
    default: new = importance + 20 + loop * 16
    }
    if new > benefit { benefit = new }
  }
}

final class SoptShortestPaths {
  static var coldLength: Int { 1000 }
  static var defaultCallLength: Int { 10 }
  static var far: Int { 1 << 29 }
  private static var loopCount: Int { 10 }
  private static var levels: Int { 4 }
  private static var singleLoopWeight: Int { 4 }

  private struct Distance { var fromEntry = SoptShortestPaths.far, toExit = SoptShortestPaths.far, header = 0 }
  private var distances: [Distance] = []      // `levels` for each block: the function's, and those of the loops
  private var lengths: [Int32] = []
  let tree: SoptLoopTree

  /// `callLength`: how long a call takes. Functions of more than 2000 blocks have no paths.
  init(_ f: Function, _ loops: SoptLoopTree, _ cold: SoptColdBlocks, callLength: (Instruction) -> Int) {
    tree = loops
    let blocks = loops.blocks.blocks
    if blocks.count > 2000 { return }
    lengths.reserveCapacity(blocks.count)
    distances = [Distance](repeating: Distance(), count: blocks.count * SoptShortestPaths.levels)
    for (n, b) in blocks.enumerated() {
      var length = 0
      if cold.isCold(n) { length = SoptShortestPaths.coldLength } else {
        var i = nsilBlock(b).first
        while let p = i {
          let x = BridgedInstruction(p)
          switch x.kind {
          case .applyInst, .tryApplyInst, .beginApplyInst: length += callLength(x.getAs(Instruction.self))
          default: length += soptInlineCost(x)
          }
          i = nsilInst(p).nsilNext
        }
      }
      lengths.append(Int32(clamping: length))
      if n == 0 { distances[0].fromEntry = 0 }
      switch BridgedInstruction(nsilBlock(b).last!).kind {
      case .returnInst: distances[n * SoptShortestPaths.levels].toExit = length
      case .throwInst, .throwAddrInst: distances[n * SoptShortestPaths.levels].toExit = length + SoptShortestPaths.coldLength
      default: break
      }
    }
    let g = loops.blocks.graph()
    // Inner loops first.
    var order: [(loop: Int32, depth: Int)] = [], next = 0
    for l in loops.loops.outermost { order.append((l, 1)) }
    while next < order.count {
      let (l, d) = order[next]
      next += 1
      if d + 1 < SoptShortestPaths.levels { for i in loops.loops.loops[Int(l)].inner { order.append((i, d + 1)) } }
    }
    for (l, d) in order.reversed() { analyze(l, d, g) }
    solve(blocks.indices.map { Int32($0) }, 0, g)
  }

  private subscript(_ n: Int, _ depth: Int) -> Distance {
    get { distances[n * SoptShortestPaths.levels + depth] }
    set { distances[n * SoptShortestPaths.levels + depth] = newValue }
  }

  private func distanceFromEntry(_ n: Int, _ depth: Int, _ g: SoptGraph) -> Int {
    var r = SoptShortestPaths.far
    for i in g.predecessorRange(n) {
      let p = Int(g.predecessors[i]), d = self[p, depth]
      r = min(r, d.fromEntry + Int(lengths[p]) + d.header)
    }
    return r
  }
  private func distanceToExit(_ n: Int, _ depth: Int, _ g: SoptGraph) -> Int {
    var r = SoptShortestPaths.far
    for i in g.successorRange(n) { r = min(r, self[Int(g.successors[i]), depth].toExit) }
    return r
  }

  private func solve(_ nodes: [Int32], _ depth: Int, _ g: SoptGraph) {
    var changed = true
    while changed {
      changed = false
      for n in nodes {
        let d = distanceFromEntry(Int(n), depth, g)
        if d < self[Int(n), depth].fromEntry { self[Int(n), depth].fromEntry = d; changed = true }
      }
    }
    changed = true
    while changed {
      changed = false
      for n in nodes.reversed() {
        let d = distanceToExit(Int(n), depth, g) + Int(lengths[Int(n)]) + self[Int(n), depth].header
        if d < self[Int(n), depth].toExit { self[Int(n), depth].toExit = d; changed = true }
      }
    }
  }

  private func analyze(_ l: Int32, _ depth: Int, _ g: SoptGraph) {
    let loop = tree.loops.loops[Int(l)], header = Int(loop.header)
    self[header, depth].fromEntry = 0
    self[header, depth].toExit = 0
    solve(loop.nodes, depth, g)
    let length = distanceToExit(header, depth, g) + Int(lengths[header]) + self[header, depth].header
    self[header, depth].toExit = length
    // An edge around the loop is for when it runs no time, the rarer case: the loop's length
    // counts where that edge starts, so that it isn't the shorter way.
    let at = bypass(l) ?? header
    self[at, depth - 1].header = SoptShortestPaths.loopCount * length
  }

  /// The block in front of the preheader, if it can also go to an exit of the loop.
  private func bypass(_ l: Int32) -> Int? {
    guard let pre = tree.preheader(l).map({ BridgedBasicBlock($0).block }), let before = pre.singlePredecessor,
          let c = before.terminator as? CondBranchInst else { return nil }
    let other = c.trueBlock == pre ? c.falseBlock : c.trueBlock
    for p in other.predecessors {
      let exiting = p.singlePredecessor ?? p
      if tree.contains(l, exiting.bridged) { return tree.blocks.node(before.bridged) }
    }
    return nil
  }

  /// The shortest way through the scope that passes the block.
  func scopeLength(_ n: Int, _ depth: Int) -> Int {
    if distances.isEmpty { return SoptShortestPaths.coldLength }
    let d = self[n, min(depth, SoptShortestPaths.levels - 1)]
    return d.fromEntry + d.toExit
  }

  /// `caller`: the weight of the call through which this function is looked at.
  func weight(_ n: Int, _ caller: SoptWeight) -> SoptWeight {
    if distances.isEmpty { return SoptWeight(length: caller.length + SoptShortestPaths.coldLength, loop: caller.loop) }
    var l = tree.loops.loopOf[n]
    if l < 0 { return SoptWeight(length: caller.length + scopeLength(n, 0), loop: caller.loop) }
    var depth = 0, x = l
    while x >= 0 { depth += 1; x = tree.loops.loops[Int(x)].parent }
    while depth >= SoptShortestPaths.levels { depth -= 1; l = tree.loops.loops[Int(l)].parent }
    var w = SoptWeight(length: scopeLength(n, depth), loop: SoptShortestPaths.singleLoopWeight)
    while l >= 0 {
      let header = Int(tree.loops.loops[Int(l)].header)
      let inner = scopeLength(header, depth) * SoptShortestPaths.loopCount
      var outerLoop = SoptShortestPaths.singleLoopWeight, outer = scopeLength(header, depth - 1)
      if depth == 1 {
        if caller.loop < 4 { return w }
        outer = max(outer, caller.length)
        outerLoop = caller.loop
      }
      // How much of the outer loop is this one?
      if outer < inner * 2 { w.loop += outerLoop - 1 }
      else if outer < inner * 3 { w.loop += outerLoop - 2 }
      else if outer < inner * 4 { w.loop += outerLoop - 3 }
      else { return w }
      depth -= 1
      l = tree.loops.loops[Int(l)].parent
    }
    return w
  }
}
