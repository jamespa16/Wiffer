// Dominator tree, post-dominator tree, loop tree and dead-end blocks of a function: what
// DominanceAnalysis, PostDominanceAnalysis, SILLoopAnalysis and DeadEndBlocksAnalysis
// are upstream (lib/SILOptimizer/Analysis).

/// The blocks of a function as the nodes of a SoptGraph.
struct SoptBlocks {
  private(set) var blocks: [SwiftObject] = []
  private var nodes: [Int32]           // by NsilBlockNode.nsilNumber

  init(_ f: NsilFunctionNode) {
    nodes = [Int32](repeating: -1, count: Int(f.blockNumbers))
    var b = f.firstBlock
    while let p = b { _ = add(p); b = nsilBlock(p).nsilNext }
  }
  mutating func add(_ p: SwiftObject) -> Int {
    let k = Int(nsilBlock(p).nsilNumber)
    while nodes.count <= k { nodes.append(-1) }
    nodes[k] = Int32(blocks.count)
    blocks.append(p)
    return blocks.count - 1
  }
  /// Nil for a block that was made after the analysis.
  func node(_ b: BridgedBasicBlock) -> Int? {
    let k = Int(nsilBlock(b.obj).nsilNumber)
    if k >= nodes.count || nodes[k] < 0 { return nil }
    return Int(nodes[k])
  }

  func graph() -> SoptGraph {
    var edges: [(from: Int32, to: Int32)] = []
    edges.reserveCapacity(blocks.count * 2)
    for (i, p) in blocks.enumerated() {
      guard let t = nsilBlock(p).last, let e = nsilInst(t).extra, let s = e.successors else { continue }
      for k in 0 ..< e.numSuccessors {
        guard let target = s[k].target, let n = node(BridgedBasicBlock(target)) else { continue }
        edges.append((Int32(i), Int32(n)))
      }
    }
    return SoptGraph(count: blocks.count, edges: edges)
  }
}

/// A dominator or post-dominator tree. As in LLVM, everything dominates a block that
/// can't be reached, and such a block dominates only itself.
final class SoptDomTree {
  fileprivate(set) var blocks: SoptBlocks
  fileprivate var tree: SoptTree

  init(dominatorsOf f: NsilFunctionNode) {
    blocks = SoptBlocks(f)
    if blocks.blocks.isEmpty { tree = SoptTree(count: 0, root: 0, order: [], parent: []); return }
    let (idom, order) = blocks.graph().immediateDominators(from: 0)
    tree = SoptTree(count: blocks.blocks.count, root: 0, order: order, parent: idom)
  }
  init(postDominatorsOf f: NsilFunctionNode) {
    blocks = SoptBlocks(f)
    let n = blocks.blocks.count, g = blocks.graph()
    let (idom, order) = g.reversed(roots: g.exits()).immediateDominators(from: n)
    tree = SoptTree(count: n + 1, root: n, order: order, parent: idom)
  }

  /// The nodes are those of `blocks`; a post-dominator tree has the function's end as one more.
  var structure: SoptTree { tree }

  func dominates(_ a: BridgedBasicBlock, _ b: BridgedBasicBlock) -> Bool {
    if a.obj == b.obj { return true }
    guard let y = blocks.node(b), tree.isInTree[y] else { return true }
    guard let x = blocks.node(a), tree.isInTree[x] else { return false }
    return tree.isAncestor(x, of: y)
  }
  /// The position of the block in the tree, and the last one of those below it. Nil if the
  /// block can't be reached.
  func interval(_ b: BridgedBasicBlock) -> (first: Int32, last: Int32)? {
    guard let n = blocks.node(b), tree.isInTree[n] else { return nil }
    return tree.interval(n)
  }
  /// Nil for the entry block, an unreachable block and, in a post-dominator tree, one
  /// that only the function's end post-dominates.
  func parent(of b: BridgedBasicBlock) -> SwiftObject? {
    guard let n = blocks.node(b), tree.parent[n] >= 0 else { return nil }
    return block(tree.parent[n])
  }
  private func block(_ n: Int32) -> SwiftObject? { n >= 0 && Int(n) < blocks.blocks.count ? blocks.blocks[Int(n)] : nil }
  func firstChild(of b: BridgedBasicBlock) -> Int32 { blocks.node(b).map { tree.firstChild[$0] } ?? -1 }
  func child(_ n: Int32) -> (block: SwiftObject, next: Int32) { (blocks.blocks[Int(n)], tree.nextSibling[Int(n)]) }

  /// Adds a block that `b` immediately dominates.
  func add(_ new: BridgedBasicBlock, under b: BridgedBasicBlock) {
    let n = blocks.add(new.obj)
    let m = tree.addNode()
    precondition(n == m, "silopt: only dominator trees can be updated")
    if let p = blocks.node(b), tree.isInTree[p] { tree.attach(n, to: p) }
  }
  func setParent(of b: BridgedBasicBlock, to p: BridgedBasicBlock) {
    guard let n = blocks.node(b), let m = blocks.node(p), tree.isInTree[n], tree.isInTree[m] else { return }
    tree.move(n, to: m)
  }
  func nearestCommonDominator(_ a: BridgedBasicBlock, _ b: BridgedBasicBlock) -> BridgedBasicBlock {
    var x = a
    while !dominates(x, b) { x = BridgedBasicBlock(parent(of: x)!) }
    return x
  }

  /// The same tree, whatever the order of children.
  func isEqual(to other: SoptDomTree) -> Bool {
    if blocks.blocks.count != other.blocks.blocks.count { return false }
    for p in blocks.blocks {
      let b = BridgedBasicBlock(p)
      guard let n = blocks.node(b), let m = other.blocks.node(b) else { return false }
      if tree.isInTree[n] != other.tree.isInTree[m] || parent(of: b) != other.parent(of: b) { return false }
    }
    return true
  }
}

final class SoptLoopTree {
  private(set) var blocks: SoptBlocks
  private(set) var loops: SoptLoops

  init(_ f: NsilFunctionNode, _ dom: SoptDomTree) {
    // The nodes are those of the dominator tree, in which blocks may have been added.
    blocks = dom.blocks
    if blocks.blocks.isEmpty { loops = SoptLoops(nodes: 0); return }
    loops = SoptLoops(blocks.graph(), root: 0, &dom.tree)
  }

  func innermostLoop(_ b: BridgedBasicBlock) -> Int32 { blocks.node(b).map { loops.loopOf[$0] } ?? -1 }
  func contains(_ l: Int32, _ b: BridgedBasicBlock) -> Bool { loops.contains(l, loop: innermostLoop(b)) }

  func preheader(_ l: Int32) -> SwiftObject? {
    let header = blocks.blocks[Int(loops.loops[Int(l)].header)]
    var out: SwiftObject? = nil
    var p = nsilBlock(header).firstPred
    while let s = p {
      let b = nsilInst(s.pointee.terminator).parent!
      if !contains(l, BridgedBasicBlock(b)) {
        if let out, out != b { return nil }
        out = b
      }
      p = s.pointee.next
    }
    guard let out, let t = nsilBlock(out).last, nsilInst(t).extra!.numSuccessors == 1 else { return nil }
    return out
  }

  /// Both trees get the new block (splitEdge in lib/SIL/Utils/BasicBlockUtils.cpp).
  func splitEdge(_ b: BridgedBasicBlock, _ index: Int, _ dom: SoptDomTree) -> BridgedBasicBlock {
    let new = soptSplitEdge(b, index, dom)
    let target = BridgedBasicBlock(nsilInst(nsilBlock(new.obj).last!).extra!.successors![0].target!)
    let from = innermostLoop(b), to = innermostLoop(target)
    var l: Int32 = -1
    if from >= 0 && to >= 0 {
      if loops.contains(to, loop: from) { l = to } else if loops.contains(from, loop: to) { l = from } else {
        l = loops.loops[Int(to)].parent
      }
    }
    _ = blocks.add(new.obj)
    loops.addNode(in: l)
    return new
  }

  func isEqual(to other: SoptLoopTree) -> Bool {
    if blocks.blocks.count != other.blocks.blocks.count || loops.loops.count != other.loops.loops.count { return false }
    for p in blocks.blocks {
      let b = BridgedBasicBlock(p), l = innermostLoop(b), m = other.innermostLoop(b)
      if (l < 0) != (m < 0) { return false }
      if l >= 0 && blocks.blocks[Int(loops.loops[Int(l)].header)] != other.blocks.blocks[Int(other.loops.loops[Int(m)].header)] {
        return false
      }
    }
    return true
  }
}

/// Puts a new block on an edge.
func soptSplitEdge(_ b: BridgedBasicBlock, _ index: Int, _ dom: SoptDomTree?) -> BridgedBasicBlock {
  let m = b.getFunction().node.module
  let t = nsilBlock(b.obj).last!
  let term = nsilInst(t)
  let target = term.extra!.successors![index].target!
  let new = m.makeBlock()
  m.insertBlock(new, in: b.getFunction().obj, after: b.obj)
  // The new block passes on what the terminator gives to the target.
  var arguments: [SwiftObject] = []
  if term.nsilKind == .branchInst {
    for i in 0 ..< Int(term.numOperands) { arguments.append(term.nsilOperands![i].value!) }
  } else {
    for a in nsilBlock(target).nsilArguments {
      let v = a.getAs(NsilOwnedValueNode.self)
      let n = m.addArgument(new, at: .max, v.nsilValueType, v.storedOwnership, isFunctionArgument: false)
      n.getAs(NsilValueNode.self).flags = v.flags
      arguments.append(n)
    }
  }
  let br = m.makeInst(.branchInst, term.nsilLocation, operands: arguments)
  m.setSuccessors(br, [target])
  m.insert(br, in: new, before: nil)
  if term.nsilKind == .branchInst { m.setOperands(t, [], typeDependent: []) }
  let s = term.extra!.successors! + index
  s.unlink()
  s.link(to: new)

  if let dom {
    dom.add(BridgedBasicBlock(new), under: b)
    // The new block dominates the target if every other way into it comes from it.
    let d = BridgedBasicBlock(target)
    var p = nsilBlock(target).firstPred, all = true
    while let q = p {
      let from = nsilInst(q.pointee.terminator).parent!
      if from != new && !dom.dominates(d, BridgedBasicBlock(from)) { all = false; break }
      p = q.pointee.next
    }
    if all { dom.setParent(of: d, to: BridgedBasicBlock(new)) }
  }
  return BridgedBasicBlock(new)
}

extension SoptDomTree {
  func isReachable(_ b: BridgedBasicBlock) -> Bool { blocks.node(b).map { tree.isInTree[$0] } ?? false }
}

/// Blocks from which no path leads out of the function.
final class SoptDeadEnds {
  private var blocks: SoptBlocks
  private var isLive: [Bool] = []
  private let function: NsilFunctionNode

  init(_ f: NsilFunctionNode) {
    function = f
    blocks = SoptBlocks(f)
    compute()
  }

  private func compute() {
    isLive = [Bool](repeating: false, count: blocks.blocks.count)
    var work: [SwiftObject] = []
    for (i, p) in blocks.blocks.enumerated() {
      if let t = nsilBlock(p).last, BridgedInstruction(t).nsilExitsFunction { isLive[i] = true; work.append(p) }
    }
    while let p = work.popLast() {
      var s = nsilBlock(p).firstPred
      while let q = s {
        let b = nsilInst(q.pointee.terminator).parent!
        if let n = blocks.node(BridgedBasicBlock(b)), !isLive[n] { isLive[n] = true; work.append(b) }
        s = q.pointee.next
      }
    }
  }

  func isDeadEnd(_ b: BridgedBasicBlock) -> Bool {
    if let n = blocks.node(b) { return !isLive[n] }
    // A block that the pass has just made. Upstream calls it a dead end.
    blocks = SoptBlocks(function)
    compute()
    return blocks.node(b).map { !isLive[$0] } ?? true
  }

  func isEqual(to other: SoptDeadEnds) -> Bool {
    for p in blocks.blocks where isDeadEnd(BridgedBasicBlock(p)) != other.isDeadEnd(BridgedBasicBlock(p)) { return false }
    return true
  }
}

extension BridgedInstruction {
  /// TermInst::isFunctionExiting.
  var nsilExitsFunction: Bool {
    switch kind {
    case .returnInst, .returnBorrowInst, .throwInst, .throwAddrInst, .unwindInst: return true
    default: return false
    }
  }
}

// MARK: - Bridging

public struct BridgedDomTree {
  let tree: SoptDomTree
  public func dominates(_ dominating: BridgedBasicBlock, _ dominated: BridgedBasicBlock) -> Bool {
    tree.dominates(dominating, dominated)
  }
  public func getImmediateDominator(_ block: BridgedBasicBlock) -> OptionalBridgedBasicBlock {
    OptionalBridgedBasicBlock(obj: tree.parent(of: block))
  }
}

public struct BridgedDomChildrenIterator {
  private let tree: SoptDomTree
  private var node: Int32
  public init(_ tree: BridgedDomTree, _ bb: BridgedBasicBlock) {
    self.tree = tree.tree
    node = tree.tree.firstChild(of: bb)
  }
  public mutating func next() -> OptionalBridgedBasicBlock {
    if node < 0 { return OptionalBridgedBasicBlock(obj: nil) }
    let (b, n) = tree.child(node)
    node = n
    return OptionalBridgedBasicBlock(obj: b)
  }
}

public struct BridgedPostDomTree {
  let tree: SoptDomTree
  public func postDominates(_ dominating: BridgedBasicBlock, _ dominated: BridgedBasicBlock) -> Bool {
    tree.dominates(dominating, dominated)
  }
}

public struct BridgedDeadEndBlocksAnalysis {
  let blocks: SoptDeadEnds
  public func isDeadEnd(_ block: BridgedBasicBlock) -> Bool { blocks.isDeadEnd(block) }
}

public struct BridgedLoop {
  let tree: SoptLoopTree
  let index: Int32
  private var loop: SoptLoops.Loop { tree.loops.loops[Int(index)] }
  public func getInnerLoopCount() -> Int { loop.inner.count }
  public func getInnerLoop(_ i: Int) -> BridgedLoop { BridgedLoop(tree: tree, index: loop.inner[i]) }
  public func getBasicBlockCount() -> Int { loop.nodes.count }
  public func getBasicBlock(_ i: Int) -> BridgedBasicBlock { BridgedBasicBlock(tree.blocks.blocks[Int(loop.nodes[i])]) }
  public func getPreheader() -> OptionalBridgedBasicBlock { OptionalBridgedBasicBlock(obj: tree.preheader(index)) }
  public func getHeader() -> BridgedBasicBlock { BridgedBasicBlock(tree.blocks.blocks[Int(loop.header)]) }
  public func contains(_ block: BridgedBasicBlock) -> Bool { tree.contains(index, block) }
}

public struct BridgedLoopTree {
  let tree: SoptLoopTree
  public func getTopLevelLoopCount() -> Int { tree.loops.outermost.count }
  public func getLoop(_ index: Int) -> BridgedLoop { BridgedLoop(tree: tree, index: tree.loops.outermost[index]) }
  public func splitEdge(_ bb: BridgedBasicBlock, _ edgeIndex: Int, _ domTree: BridgedDomTree) -> BridgedBasicBlock {
    tree.splitEdge(bb, edgeIndex, domTree.tree)
  }
}
