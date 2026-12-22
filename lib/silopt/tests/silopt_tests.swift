// lib/silopt: the analyses against naive algorithms on random graphs, the pass manager,
// and passes on functions built by hand (NtWorld, from lib/nativesil's tests).

func libTests(_ t: Tests) {
    if getenv("SILOPT_ONLY") != nil { stTestUpstream(t); return }
    if let p = getenv("SILOPT_CORPUS") { stTestCorpus(t, String(cString: p)); return }
    stTestGraphs(t)
    stTestLongGraphs(t)
    ntRun(t, stTestFunctions)
    stTestFileCheck(t)
    ntRun(t, stTestSimplification)
    ntRun(t, stTestMemoryPasses)
    ntRun(t, stTestCalls)
    ntRun(t, stTestDevirtualization)
    ntRun(t, stTestManager)
    ntRun(t, stTestLowering)
    ntRun(t, stTestPipelines)
    ntRun(t, stTestClosures)
    ntRun(t, stTestSpecializedFunctions)
    ntRun(t, stTestCasts)
    ntRun(t, stTestArrayCalls)
    stTestLarge(t)
    stTestSil(t)
    stTestSpecialize(t)
    stTestMandatory(t)
    stTestUpstream(t)
}

/// A random graph: node 0 is the root. Few edges, so that parts can be unreachable, and
/// sometimes a chain through all nodes.
func stRandomGraph(_ rng: inout TestRandom, _ n: Int) -> SoptGraph {
    var edges: [(from: Int32, to: Int32)] = []
    let chain = rng.below(3) != 0, degree = 1 + rng.below(3), exits = 1 + rng.below(6)
    for i in 0 ..< n {
        if chain && i + 1 < n { edges.append((Int32(i), Int32(i + 1))) }
        if rng.below(exits) == 0 && !chain { continue }
        for _ in 0 ..< rng.below(degree + 1) {
            // Mostly near, as in real functions; back edges as often as forward ones.
            let to = rng.below(4) == 0 ? rng.below(n) : max(0, min(n - 1, i + rng.below(9) - 4))
            edges.append((Int32(i), Int32(to)))
        }
    }
    return SoptGraph(count: n, edges: edges)
}

/// The nodes that are reachable from `root` without going through `without`.
func stReachable(_ g: SoptGraph, _ root: Int, without: Int = -1) -> [Bool] {
    var r = [Bool](repeating: false, count: g.count)
    if root == without { return r }
    var work = [root]
    r[root] = true
    while let n = work.popLast() {
        for i in g.successorRange(n) {
            let s = Int(g.successors[i])
            if s != without && !r[s] { r[s] = true; work.append(s) }
        }
    }
    return r
}

/// result[a][b]: a dominates b, for reachable a and b.
func stDominance(_ g: SoptGraph, _ root: Int) -> [[Bool]] {
    let all = stReachable(g, root)
    return (0 ..< g.count).map { a in
        if !all[a] { return [Bool](repeating: false, count: g.count) }
        let r = stReachable(g, root, without: a)
        return (0 ..< g.count).map { all[$0] && !r[$0] }
    }
}

/// By header: the natural loop's nodes; an empty array: no header.
func stLoops(_ g: SoptGraph, _ dom: [[Bool]]) -> [[Bool]] {
    (0 ..< g.count).map { h in
        var body = [Bool](repeating: false, count: g.count), work: [Int] = []
        for i in g.predecessorRange(h) where dom[h][Int(g.predecessors[i])] { work.append(Int(g.predecessors[i])) }
        if work.isEmpty { return [] }
        body[h] = true
        while let n = work.popLast() {
            if body[n] || !dom[h][n] { continue }
            body[n] = true
            for i in g.predecessorRange(n) { work.append(Int(g.predecessors[i])) }
        }
        return body
    }
}

private func stCheckGraph(_ g: SoptGraph, _ root: Int, withLoops: Bool) -> String? {
    let dom = stDominance(g, root), n = g.count
    let (idom, order) = g.immediateDominators(from: root)
    var tree = SoptTree(count: n, root: root, order: order, parent: idom)
    if order.count != dom[root].count(where: { $0 }) { return "number of reachable nodes" }
    for a in 0 ..< n where dom[root][a] {
        for b in 0 ..< n where dom[root][b] {
            if tree.isAncestor(a, of: b) != dom[a][b] { return "dominates(\(a), \(b))" }
        }
        // The immediate dominator is the strict one that all the others dominate.
        if a != root {
            let p = Int(idom[a])
            if p == a || !dom[p][a] { return "idom of \(a)" }
            for x in 0 ..< n where x != a && dom[x][a] && !dom[x][p] { return "idom of \(a)" }
        }
    }
    if !withLoops { return nil }
    let loops = SoptLoops(g, root: root, &tree), naive = stLoops(g, dom)
    if loops.loops.count != naive.count(where: { !$0.isEmpty }) { return "number of loops" }
    for (i, l) in loops.loops.enumerated() {
        let body = naive[Int(l.header)]
        if body.isEmpty { return "a loop with header \(l.header)" }
        if l.nodes.first != l.header || l.nodes.count != body.count(where: { $0 }) { return "nodes of loop \(l.header)" }
        for x in l.nodes where !body[Int(x)] { return "node \(x) in loop \(l.header)" }
        for x in 0 ..< n where loops.contains(Int32(i), node: x) != body[x] { return "contains(\(l.header), \(x))" }
        if l.parent >= 0 && !loops.loops[Int(l.parent)].inner.contains(Int32(i)) { return "inner loops" }
        if (l.parent < 0) != loops.outermost.contains(Int32(i)) { return "outermost loops" }
    }
    return nil
}

private func stTestGraphs(_ t: Tests) {
    t.section("graphs")
    var rng = TestRandom(seed: 77), loops = 0, nested = 0
    for round in 0 ..< 3000 {
        let g = stRandomGraph(&rng, 1 + rng.below(round < 2500 ? 14 : 45))
        if let e = stCheckGraph(g, 0, withLoops: true) { t.check(false, "round \(round), \(g.count) nodes", e); return }
        let (idom, order) = g.immediateDominators(from: 0)
        var tree = SoptTree(count: g.count, root: 0, order: order, parent: idom)
        let l = SoptLoops(g, root: 0, &tree)
        loops += l.loops.count
        nested += l.loops.count { $0.parent >= 0 }

        // Post-dominators: every node gets to an exit, or to the root of an endless cycle.
        let exits = g.exits(), back = g.reversed(roots: exits)
        if !stReachable(back, g.count).allSatisfy({ $0 }) { t.check(false, "round \(round): exits don't reach everything"); return }
        for n in 0 ..< g.count where g.successorRange(n).isEmpty && !exits.contains(Int32(n)) { t.check(false, "an exit is missing"); return }
        for e in exits where !g.successorRange(Int(e)).isEmpty {
            // The root of a cycle can't get to another root.
            let r = stReachable(g, Int(e))
            for x in exits where x != e && r[Int(x)] { t.check(false, "round \(round): a root too many"); return }
        }
        if let e = stCheckGraph(back, g.count, withLoops: false) { t.check(false, "post-dominators, round \(round)", e); return }

        // Components: the same if and only if there is a way in both directions.
        let c = g.components(), reach = (0 ..< g.count).map { stReachable(g, $0) }
        for a in 0 ..< g.count { for b in 0 ..< g.count where (c[a] == c[b]) != (reach[a][b] && reach[b][a]) {
            t.check(false, "round \(round): components of \(a) and \(b)"); return
        } }
        // Bottom up: a successor in another component comes first.
        let up = g.componentsBottomUp()
        var place = [Int](repeating: -1, count: g.count)
        for (i, n) in up.enumerated() { place[Int(n)] = i }
        if up.count != g.count || place.contains(-1) { t.check(false, "round \(round): bottom-up order"); return }
        for a in 0 ..< g.count { for i in g.successorRange(a) where c[Int(g.successors[i])] != c[a] && place[Int(g.successors[i])] > place[a] {
            t.check(false, "round \(round): \(g.successors[i]) comes after \(a)"); return
        } }
    }
    t.check(loops > 2000 && nested > 300, "the graphs have loops", "\(loops), \(nested) nested")
}

/// No recursion, and time that grows with the size: a chain, a nest of loops, a ladder.
private func stTestLongGraphs(_ t: Tests) {
    t.section("long graphs")
    let n = 200_000
    var chain: [(from: Int32, to: Int32)] = [], ladder = chain, nest = chain
    for i in 0 ..< n - 1 {
        chain.append((Int32(i), Int32(i + 1)))
        ladder.append((Int32(i), Int32(i + 1)))
        if i + 2 < n { ladder.append((Int32(i), Int32(i + 2))) }
    }
    // 1000 loops in each other, with 2000 nodes.
    for i in 0 ..< 2000 {
        if i + 1 < 2000 { nest.append((Int32(i), Int32(i + 1))) }
        if i >= 1000 { nest.append((Int32(i), Int32(1999 - i))) }
    }
    for (name, g) in [("chain", SoptGraph(count: n, edges: chain)), ("ladder", SoptGraph(count: n, edges: ladder)),
                      ("nest", SoptGraph(count: 2000, edges: nest))] {
        let (idom, order) = g.immediateDominators(from: 0)
        var tree = SoptTree(count: g.count, root: 0, order: order, parent: idom)
        let loops = SoptLoops(g, root: 0, &tree)
        t.check(tree.isAncestor(0, of: g.count - 1) && order.count == g.count, name)
        t.equal(loops.loops.count, name == "nest" ? 1000 : 0, name + ": loops")
        t.equal(g.exits().count, 1, name + ": exits")
        t.equal(g.componentsBottomUp().count, g.count, name + ": components")
    }
}

// MARK: - Functions

/// Fills `f` with the blocks and branches of `g`. The entry block is an extra one, since
/// it must not have predecessors. More than two successors become a chain of cond_br.
func stFill(_ f: NtFunction, _ g: SoptGraph, condition: Value) -> [BasicBlock] {
    let blocks = (0 ..< g.count).map { _ in f.block() }
    _ = f.b.createBranch(to: blocks[0])
    for n in 0 ..< g.count {
        let to = g.successorRange(n).map { blocks[Int(g.successors[$0])] }
        var at = blocks[n]
        if to.isEmpty {
            if n % 3 == 0 { _ = f.at(at).createUnreachable() } else { f.ret(at) }
            continue
        }
        for (i, s) in to.enumerated() {
            if i == to.count - 1 { _ = f.at(at).createBranch(to: s); break }
            let next = f.block()
            _ = f.at(at).createCondBranch(condition: condition, trueBlock: s, falseBlock: next)
            at = next
        }
    }
    return blocks
}

/// The trees as passes see them, on functions; splitting edges; what is stale.
private func stTestFunctions(_ t: Tests, _ w: NtWorld) {
    t.section("functions")
    var rng = TestRandom(seed: 5), splits = 0
    for round in 0 ..< 300 {
        let f = w.function("f\(round)", [(w.i1, .Direct_Unowned)])
        let g = stRandomGraph(&rng, 1 + rng.below(16))
        _ = stFill(f, g, condition: f.args(0))
        let native = f.f.bridged.node, dom = SoptDomTree(dominatorsOf: native)
        let loops = SoptLoopTree(native, dom)
        for _ in 0 ..< 4 {
            // Critical edges are those that passes split.
            var edges: [(BasicBlock, Int)] = []
            for b in f.f.blocks where dom.isReachable(b.bridged) {
                for i in 0 ..< b.successors.count { edges.append((b, i)) }
            }
            if edges.isEmpty { break }
            let (b, i) = edges[rng.below(edges.count)], target = b.successors[i]
            let new = loops.splitEdge(b.bridged, i, dom).block
            splits += 1
            if b.successors[i] != new || new.singleSuccessor != target || new.singlePredecessor != b {
                t.check(false, "round \(round): the edge is not split"); return
            }
        }
        let fresh = SoptDomTree(dominatorsOf: native)
        if !dom.isEqual(to: fresh) { t.check(false, "round \(round): the dominator tree is stale after splitting an edge"); return }
        if !loops.isEqual(to: SoptLoopTree(native, fresh)) { t.check(false, "round \(round): the loop tree is stale"); return }
        // Dead ends, by definition: no way to a return.
        let dead = SoptDeadEnds(native)
        for b in f.f.blocks {
            var work = [b], seen: Set<SwiftObject> = [b.bridged.obj], live = false
            while let x = work.popLast() {
                if x.terminator is ReturnInst { live = true }
                for s in x.successors where seen.insert(s.bridged.obj).inserted { work.append(s) }
            }
            if dead.isDeadEnd(b.bridged) == live { t.check(false, "round \(round): dead end"); return }
        }
    }
    t.check(splits > 800, "edges were split", "\(splits)")
}
