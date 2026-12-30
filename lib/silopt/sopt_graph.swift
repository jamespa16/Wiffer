// Dominators and loops on plain graphs: the algorithms under sopt_domtree.swift and
// sopt_loops.swift. Nodes are small integers, so tests can run them on random graphs.
// Nothing here is recursive, and all of it is (nearly) linear in nodes and edges.

/// A directed graph in compressed form. The order of a node's successors is kept, and
/// the order of predecessors is that of the edges they come from.
struct SoptGraph {
  let count: Int
  private(set) var successorStart: [Int32]
  private(set) var successors: [Int32]
  private(set) var predecessorStart: [Int32]
  private(set) var predecessors: [Int32]

  /// `edges`: grouped by `from`, in increasing order.
  init(count: Int, edges: [(from: Int32, to: Int32)]) {
    self.count = count
    successorStart = [Int32](repeating: 0, count: count + 1)
    predecessorStart = [Int32](repeating: 0, count: count + 1)
    successors = []
    successors.reserveCapacity(edges.count)
    for e in edges {
      successorStart[Int(e.from) + 1] += 1
      predecessorStart[Int(e.to) + 1] += 1
      successors.append(e.to)
    }
    for i in 0 ..< count {
      successorStart[i + 1] += successorStart[i]
      predecessorStart[i + 1] += predecessorStart[i]
    }
    predecessors = [Int32](repeating: 0, count: edges.count)
    var next = predecessorStart
    for e in edges {
      predecessors[Int(next[Int(e.to)])] = e.from
      next[Int(e.to)] += 1
    }
  }

  func successorRange(_ n: Int) -> Range<Int> { Int(successorStart[n]) ..< Int(successorStart[n + 1]) }
  func predecessorRange(_ n: Int) -> Range<Int> { Int(predecessorStart[n]) ..< Int(predecessorStart[n + 1]) }

  /// All edges turned round, and a new node (the last one) with edges to `roots`.
  func reversed(roots: [Int32]) -> SoptGraph {
    var e: [(from: Int32, to: Int32)] = []
    e.reserveCapacity(successors.count + roots.count)
    for n in 0 ..< count { for i in predecessorRange(n) { e.append((Int32(n), predecessors[i])) } }
    for r in roots { e.append((Int32(count), r)) }
    return SoptGraph(count: count + 1, edges: e)
  }

  /// The nodes reachable from `root`, in depth-first preorder, and for each its parent's
  /// position in that list.
  func preorder(from root: Int) -> (nodes: [Int32], parents: [Int32]) {
    var nodes: [Int32] = [], parents: [Int32] = []
    var visited = [Bool](repeating: false, count: count)
    var work: [(node: Int32, parent: Int32)] = [(Int32(root), -1)]
    while let (n, parent) = work.popLast() {
      if visited[Int(n)] { continue }
      visited[Int(n)] = true
      let me = Int32(nodes.count)
      nodes.append(n)
      parents.append(parent)
      for i in successorRange(Int(n)).reversed() where !visited[Int(successors[i])] { work.append((successors[i], me)) }
    }
    return (nodes, parents)
  }

  /// The nodes reachable from `root`, in depth-first postorder.
  func postorder(from root: Int) -> [Int32] {
    var result: [Int32] = []
    var visited = [Bool](repeating: false, count: count)
    var work: [(node: Int, next: Int)] = [(root, successorRange(root).lowerBound)]
    visited[root] = true
    while let (n, i) = work.last {
      if i == successorRange(n).upperBound { result.append(Int32(n)); work.removeLast(); continue }
      work[work.count - 1].next = i + 1
      let s = Int(successors[i])
      if !visited[s] { visited[s] = true; work.append((s, successorRange(s).lowerBound)) }
    }
    return result
  }

  /// Immediate dominators in the graph seen from `root`: Lengauer and Tarjan with path
  /// compression, O(edges * log nodes). -1 for the root and for unreachable nodes.
  /// `order`: the reachable nodes in depth-first preorder.
  func immediateDominators(from root: Int) -> (idom: [Int32], order: [Int32]) {
    if successors.isEmpty { return ([Int32](repeating: -1, count: count), [Int32(root)]) }
    let (order, parent) = preorder(from: root)
    let n = order.count
    // Everything below is in positions of `order`.
    var position = [Int32](repeating: -1, count: count)
    for i in 0 ..< n { position[Int(order[i])] = Int32(i) }
    var semi = [Int32](repeating: 0, count: n)
    for i in 0 ..< n { semi[i] = Int32(i) }
    var label = semi
    var ancestor = [Int32](repeating: -1, count: n)
    var dom = [Int32](repeating: 0, count: n)
    var bucket = [Int32](repeating: -1, count: n)        // the first of a list
    var bucketNext = [Int32](repeating: -1, count: n)
    var path: [Int] = []

    /// The node with the smallest semidominator above `v` in the forest linked so far.
    func eval(_ v: Int) -> Int {
      if ancestor[v] < 0 { return v }
      var x = v
      while ancestor[Int(ancestor[x])] >= 0 { path.append(x); x = Int(ancestor[x]) }
      while let y = path.popLast() {
        let a = Int(ancestor[y])
        if semi[Int(label[a])] < semi[Int(label[y])] { label[y] = label[a] }
        ancestor[y] = ancestor[a]
      }
      return Int(label[v])
    }

    for w in stride(from: n - 1, to: 0, by: -1) {
      for i in predecessorRange(Int(order[w])) {
        let v = position[Int(predecessors[i])]
        if v < 0 { continue }
        let u = eval(Int(v))
        if semi[u] < semi[w] { semi[w] = semi[u] }
      }
      let s = Int(semi[w])
      bucketNext[w] = bucket[s]
      bucket[s] = Int32(w)
      let p = Int(parent[w])
      ancestor[w] = Int32(p)
      var b = bucket[p]
      bucket[p] = -1
      while b >= 0 {
        let v = Int(b), u = eval(v)
        dom[v] = semi[u] < semi[v] ? Int32(u) : Int32(p)
        b = bucketNext[v]
      }
    }
    var idom = [Int32](repeating: -1, count: count)
    if n > 1 {
      for w in 1 ..< n {
        if dom[w] != semi[w] { dom[w] = dom[Int(dom[w])] }
        idom[Int(order[w])] = order[Int(dom[w])]
      }
    }
    return (idom, order)
  }

  /// The number of each node's strongly connected component.
  func components() -> [Int32] {
    var r = [Int32](repeating: 0, count: count)
    _ = componentsBottomUp(&r)
    return r
  }
  func componentsBottomUp() -> [Int32] {
    var r = [Int32](repeating: 0, count: count)
    return componentsBottomUp(&r)
  }
  /// All nodes, grouped by strongly connected component, each component after those that
  /// it has edges to (Tarjan).
  private func componentsBottomUp(_ component: inout [Int32]) -> [Int32] {
    var result: [Int32] = [], number: Int32 = 0
    result.reserveCapacity(count)
    var index = [Int32](repeating: -1, count: count), low = index, next: Int32 = 0
    var onStack = [Bool](repeating: false, count: count)
    var stack: [Int32] = []
    for start in 0 ..< count where index[start] < 0 {
      var frames: [(node: Int, next: Int)] = [(start, successorRange(start).lowerBound)]
      index[start] = next; low[start] = next; next += 1
      stack.append(Int32(start)); onStack[start] = true
      while let (n, i) = frames.last {
        if i < successorRange(n).upperBound {
          frames[frames.count - 1].next = i + 1
          let s = Int(successors[i])
          if index[s] < 0 {
            index[s] = next; low[s] = next; next += 1
            stack.append(Int32(s)); onStack[s] = true
            frames.append((s, successorRange(s).lowerBound))
          } else if onStack[s] { low[n] = min(low[n], index[s]) }
          continue
        }
        frames.removeLast()
        if let up = frames.last { low[up.node] = min(low[up.node], low[n]) }
        if low[n] == index[n] {
          while let m = stack.popLast() { onStack[Int(m)] = false; component[Int(m)] = number; result.append(m); if m == Int32(n) { break } }
          number += 1
        }
      }
    }
    return result
  }

  /// The nodes from which the post-dominator tree starts: those without successors, and
  /// one in every cycle that nothing leaves (LLVM's choice of such a node may differ).
  func exits() -> [Int32] {
    var roots: [Int32] = []
    var seen = [Bool](repeating: false, count: count)
    var work: [Int32] = []
    for n in 0 ..< count where successorRange(n).isEmpty { roots.append(Int32(n)); seen[n] = true; work.append(Int32(n)) }
    while let n = work.popLast() {
      for i in predecessorRange(Int(n)) where !seen[Int(predecessors[i])] {
        seen[Int(predecessors[i])] = true
        work.append(predecessors[i])
      }
    }
    // The rest never gets to an exit. Tarjan's strongly connected components; one without
    // an edge to another component gets a root.
    var index = [Int32](repeating: -1, count: count), low = index
    var onStack = [Bool](repeating: false, count: count)
    var stack: [Int32] = [], next: Int32 = 0
    var leaves = [Bool](repeating: false, count: count)     // an edge out of the component
    for start in 0 ..< count where !seen[start] && index[start] < 0 {
      var frames: [(node: Int, next: Int)] = [(start, successorRange(start).lowerBound)]
      index[start] = next; low[start] = next; next += 1
      stack.append(Int32(start)); onStack[start] = true
      while let (n, i) = frames.last {
        if i < successorRange(n).upperBound {
          frames[frames.count - 1].next = i + 1
          let s = Int(successors[i])
          if index[s] < 0 {
            index[s] = next; low[s] = next; next += 1
            stack.append(Int32(s)); onStack[s] = true
            frames.append((s, successorRange(s).lowerBound))
          } else if onStack[s] {
            low[n] = min(low[n], index[s])
          } else {
            leaves[n] = true
          }
          continue
        }
        frames.removeLast()
        if low[n] == index[n] {
          var isSink = true, last = Int32(n)
          for k in stride(from: stack.count - 1, through: 0, by: -1) {
            let m = Int(stack[k])
            if leaves[m] { isSink = false }
            if index[m] > index[Int(last)] { last = Int32(m) }
            if m == n { break }
          }
          while let m = stack.popLast() { onStack[Int(m)] = false; if m == Int32(n) { break } }
          if isSink { roots.append(last) }
          if let up = frames.last { leaves[up.node] = true }
        } else if let up = frames.last {
          low[up.node] = min(low[up.node], low[n])
        }
      }
    }
    return roots
  }
}

/// A tree over nodes 0..<count that can change, with queries in constant time when it
/// doesn't. Nodes that are not in the tree have no depth.
struct SoptTree {
  private(set) var parent: [Int32] = []
  private(set) var firstChild: [Int32] = []
  private var lastChild: [Int32] = []
  private(set) var nextSibling: [Int32] = []
  private var previousSibling: [Int32] = []
  private(set) var isInTree: [Bool] = []
  // Intervals: valid until the tree changes.
  private var enter: [Int32] = []
  private var leave: [Int32] = []
  private var hasIntervals = false
  private var slowQueries = 0
  let root: Int

  /// `order`: the root first, and parents before children; children keep this order.
  init(count: Int, root: Int, order: [Int32], parent p: [Int32]) {
    self.root = root
    for _ in 0 ..< count { _ = addNode() }
    if count == 0 { return }
    isInTree[root] = true
    for n in order where Int(n) != root { attach(Int(n), to: Int(p[Int(n)])) }
    number()
  }

  var count: Int { parent.count }

  /// A node outside the tree.
  mutating func addNode() -> Int {
    parent.append(-1); firstChild.append(-1); lastChild.append(-1); nextSibling.append(-1); previousSibling.append(-1)
    isInTree.append(false); enter.append(0); leave.append(0)
    return parent.count - 1
  }

  mutating func attach(_ n: Int, to p: Int) {
    isInTree[n] = true
    parent[n] = Int32(p)
    previousSibling[n] = lastChild[p]
    nextSibling[n] = -1
    if lastChild[p] >= 0 { nextSibling[Int(lastChild[p])] = Int32(n) } else { firstChild[p] = Int32(n) }
    lastChild[p] = Int32(n)
    hasIntervals = false
    slowQueries = 0
  }

  /// Moves `n` with everything below it.
  mutating func move(_ n: Int, to p: Int) {
    let old = Int(parent[n])
    if old == p { return }
    if previousSibling[n] >= 0 { nextSibling[Int(previousSibling[n])] = nextSibling[n] } else { firstChild[old] = nextSibling[n] }
    if nextSibling[n] >= 0 { previousSibling[Int(nextSibling[n])] = previousSibling[n] } else { lastChild[old] = previousSibling[n] }
    attach(n, to: p)
  }

  private mutating func number() {
    var clock: Int32 = 0
    var n = root
    enter[n] = 0
    // Down to the first child, then to siblings, then up.
    while true {
      if firstChild[n] >= 0 { n = Int(firstChild[n]); clock += 1; enter[n] = clock; continue }
      while true {
        leave[n] = clock
        if n == root { hasIntervals = true; return }
        if nextSibling[n] >= 0 { n = Int(nextSibling[n]); clock += 1; enter[n] = clock; break }
        n = Int(parent[n])
      }
    }
  }

  /// The numbers of a node and of everything below it, which are consecutive.
  mutating func interval(_ n: Int) -> (first: Int32, last: Int32) {
    if !hasIntervals { number() }
    return (enter[n], leave[n])
  }

  /// `a` is `b` or above it. Both are in the tree.
  mutating func isAncestor(_ a: Int, of b: Int) -> Bool {
    if a == b { return true }
    if !hasIntervals {
      // After a change a few queries walk up before the tree is numbered again.
      slowQueries += 1
      if slowQueries > 16 || count < 64 { number() } else {
        var x = Int(parent[b]), steps = 0
        while x >= 0 {
          if x == a { return true }
          steps += 1
          if steps > 256 { number(); break }
          x = Int(parent[x])
        }
        if !hasIntervals { return false }
      }
    }
    return enter[a] <= enter[b] && leave[b] <= leave[a]
  }
}

/// The natural loops of a graph (LLVM's LoopInfo): a loop is a header that dominates the
/// sources of edges to it, and everything between. Irreducible cycles are no loops.
struct SoptLoops {
  struct Loop {
    let header: Int32
    var parent: Int32 = -1
    /// The header first, then in reverse postorder.
    var nodes: [Int32] = []
    var inner: [Int32] = []
    // Loops inside are numbered enter + 1 ... leave.
    var enter: Int32 = 0
    var leave: Int32 = 0
  }
  private(set) var loops: [Loop] = []
  private(set) var outermost: [Int32] = []
  /// The innermost loop around a node, or -1.
  private(set) var loopOf: [Int32]

  /// No loops.
  init(nodes: Int) { loopOf = [Int32](repeating: -1, count: nodes) }

  init(_ g: SoptGraph, root: Int, _ tree: inout SoptTree) {
    loopOf = [Int32](repeating: -1, count: g.count)
    // Outermost loop found so far around a loop, with path compression.
    var outer: [Int32] = []
    func outermostLoop(_ l: Int32) -> Int32 {
      var x = l
      while outer[Int(x)] != x { outer[Int(x)] = outer[Int(outer[Int(x)])]; x = outer[Int(x)] }
      return x
    }
    // The dominator tree in postorder: inner loops come first.
    var work: [Int32] = []
    var n = root
    down: while true {
      while tree.firstChild[n] >= 0 { n = Int(tree.firstChild[n]) }
      while true {
        work.removeAll(keepingCapacity: true)
        for i in g.predecessorRange(n) {
          let p = g.predecessors[i]
          if tree.isInTree[Int(p)] && tree.isAncestor(n, of: Int(p)) { work.append(p) }
        }
        if !work.isEmpty {
          let me = Int32(loops.count)
          loops.append(Loop(header: Int32(n)))
          outer.append(me)
          while let p = work.popLast() {
            if loopOf[Int(p)] < 0 {
              if !tree.isInTree[Int(p)] { continue }
              loopOf[Int(p)] = me
              if Int(p) == n { continue }
              for i in g.predecessorRange(Int(p)) { work.append(g.predecessors[i]) }
            } else {
              let sub = outermostLoop(loopOf[Int(p)])
              if sub == me { continue }
              loops[Int(sub)].parent = me
              outer[Int(sub)] = me
              for i in g.predecessorRange(Int(loops[Int(sub)].header)) {
                let q = g.predecessors[i]
                if loopOf[Int(q)] < 0 || outermostLoop(loopOf[Int(q)]) != me { work.append(q) }
              }
            }
          }
        }
        if n == root { break down }
        if tree.nextSibling[n] >= 0 { n = Int(tree.nextSibling[n]); break }
        n = Int(tree.parent[n])
      }
    }
    if loops.isEmpty { return }

    for l in 0 ..< loops.count { loops[l].nodes = [loops[l].header] }
    for n in g.postorder(from: root) {
      var l = loopOf[Int(n)]
      if l >= 0 && loops[Int(l)].header == n {
        let p = loops[Int(l)].parent
        if p >= 0 { loops[Int(p)].inner.append(l) } else { outermost.append(l) }
        loops[Int(l)].nodes[1...].reverse()
        loops[Int(l)].inner.reverse()
        l = p
      }
      while l >= 0 { loops[Int(l)].nodes.append(n); l = loops[Int(l)].parent }
    }
    // Loops in the order of their nesting, without recursion.
    var clock: Int32 = 0
    var pending: [(loop: Int32, isEnd: Bool)] = outermost.reversed().map { ($0, false) }
    while let (l, isEnd) = pending.popLast() {
      if isEnd { loops[Int(l)].leave = clock; continue }
      clock += 1
      loops[Int(l)].enter = clock
      pending.append((l, true))
      for i in loops[Int(l)].inner { pending.append((i, false)) }
    }
  }

  func contains(_ outer: Int32, loop inner: Int32) -> Bool {
    inner >= 0 && loops[Int(outer)].enter <= loops[Int(inner)].enter && loops[Int(inner)].leave <= loops[Int(outer)].leave
  }
  func contains(_ l: Int32, node: Int) -> Bool { contains(l, loop: loopOf[node]) }

  /// A new node of the graph, numbered `loopOf.count`; -1: in no loop.
  mutating func addNode(in l: Int32) {
    let n = Int32(loopOf.count)
    loopOf.append(l)
    var x = l
    while x >= 0 { loops[Int(x)].nodes.append(n); x = loops[Int(x)].parent }
  }
}
