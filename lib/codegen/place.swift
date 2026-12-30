// lib/codegen: the order the blocks of a function are written in.
//
// The allocator wants definitions before uses; the code wants a block to be followed by
// one that it jumps to. So blocks are put in chains here, after allocation: every jump
// that ends a block, those in loops first, joins the chain that ends with the block and
// the one that begins with its target. Cold blocks stay at the end.

final class CgPlacer {
    private let m: CgMIR
    /// The blocks to write, in order.
    let sequence = CgVec<Int32>()
    private let at = CgVec<Int32>()
    private let next = CgVec<Int32>(), prev = CgVec<Int32>(), chain = CgVec<Int32>(), done = CgVec<Bool>()

    private struct Edge { var from: Int32, to: Int32, rank: Int32 }

    init(_ m: CgMIR) { self.m = m }

    /// Whether block b is the `k`th or before it.
    func isWritten(_ b: Int32, by k: Int) -> Bool { at[b] <= Int32(k) }

    private func find(_ b: Int32) -> Int32 {
        var x = b
        while chain[x] != x { chain[x] = chain[chain[x]]; x = chain[x] }
        return x
    }

    /// `thread`: where jumps to a block really go; blocks that aren't their own aren't written.
    func run(_ thread: CgVec<Int32>) {
        let nb = m.blocks.count
        next.fill(-1, nb); prev.fill(-1, nb); chain.fill(0, nb); done.fill(false, nb)
        for b in 0..<nb { chain[b] = Int32(b) }
        var edges: [Edge] = []
        for b in 0..<Int32(nb) where thread[b] == b {
            let x = m.blocks[b], last = x.first + x.count - 1
            func add(_ i: Int32) {
                let s = thread[Int32(m.insts[i].imm)], y = m.blocks[s]
                if s == 0 || s == b || y.cold != x.cold { return }
                // A turned loop's test comes last in it: its condition jumps back.
                if x.isTurned && y.depth >= x.depth { return }
                // Deep in loops first, then those that have no other way in.
                edges.append(Edge(from: b, to: s, rank: min(1000, min(x.depth, y.depth)) * -2 + (y.predCount == 1 || (y.isTurned && s < b) ? 0 : 1)))
            }
            if m.insts[last].op != .jmp { continue }
            add(last)
            // The other side of a condition can follow, too.
            if x.count > 1 && m.insts[last - 1].op == .jcc && !(x.count > 2 && m.insts[last - 2].op == .jcc) { add(last - 1) }
        }
        var order: [Int32] = []
        for k in 0..<edges.count { order.append(Int32(k)) }
        order.sort { edges[Int($0)].rank != edges[Int($1)].rank ? edges[Int($0)].rank < edges[Int($1)].rank : $0 < $1 }
        for k in order {
            let e = edges[Int(k)]
            if next[e.from] >= 0 || prev[e.to] >= 0 { continue }
            let p = find(e.from), q = find(e.to)
            if p == q { continue }
            next[e.from] = e.to; prev[e.to] = e.from; chain[q] = p
        }
        sequence.removeAll(); at.fill(0, nb)
        for cold in [false, true] {
            for b in 0..<Int32(nb) where thread[b] == b && !done[b] && m.blocks[b].cold == cold {
                var x = b
                while prev[x] >= 0 { x = prev[x] }
                while x >= 0 { at[x] = Int32(sequence.count); sequence.append(x); done[x] = true; x = next[x] }
            }
        }
    }
}
