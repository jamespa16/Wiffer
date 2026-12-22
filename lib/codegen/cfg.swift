// lib/codegen: the control-flow graph of an IR function: edges, loops, and
// the order blocks are laid out in. Everything is linear (loops: linear per
// nesting level, with a budget) and uses explicit stacks.

final class CgCFG {
    let succStart = CgVec<Int32>(), succs = CgVec<Int32>()
    let predStart = CgVec<Int32>(), preds = CgVec<Int32>()
    /// Reachable blocks in reverse postorder, loops kept together.
    let order = CgVec<Int32>()
    /// Position in `order`, -1 if unreachable.
    let position = CgVec<Int32>()
    let loopDepth = CgVec<Int32>()
    let cold = CgVec<Bool>()

    private let state = CgVec<UInt8>(), stack = CgVec<Int32>(), cursor = CgVec<Int32>(), post = CgVec<Int32>()
    private let backTo = CgVec<Int32>(), backFrom = CgVec<Int32>(), mark = CgVec<Int32>()

    func build(_ f: CgFunction, layout: Bool) {
        let n = f.blocks.count
        succStart.removeAll(); succs.removeAll()
        for b in 0..<n {
            succStart.append(Int32(succs.count))
            f.forEachSuccessor(f.terminator(Int32(b))) { succs.append($0) }
        }
        succStart.append(Int32(succs.count))
        predStart.fill(0, n + 1)
        for k in 0..<succs.count { predStart[succs[k]] += 1 }
        var total: Int32 = 0
        for b in 0...n { let c = predStart[b]; predStart[b] = total; total += c }
        preds.fill(0, succs.count)
        cursor.fill(0, n)
        for b in 0..<n {
            for k in succStart[b]..<succStart[b + 1] {
                let s = succs[k]
                preds[predStart[s] + cursor[s]] = Int32(b)
                cursor[s] += 1
            }
        }
        loopDepth.fill(0, n)
        cold.fill(false, n)
        backTo.removeAll(); backFrom.removeAll()
        walk(n, ordered: false)
        if layout {
            findLoops(n)
            for k in stride(from: order.count - 1, to: 0, by: -1) {
                let b = order[k], a = succStart[b], e = succStart[b + 1]
                var c = f.blocks[b].cold || (a == e && f.terminator(b).op == .trap)
                if !c && a < e {
                    c = true
                    for s in a..<e where !cold[succs[s]] { c = false; break }
                }
                cold[b] = c
            }
            // What only cold blocks lead to is cold too, so that a hot block
            // is never placed before the definitions it uses.
            position.fill(-1, n)
            for k in 0..<order.count { position[order[k]] = Int32(k) }
            for k in 1..<max(1, order.count) {
                let b = order[k]
                if cold[b] { continue }
                var c = true
                for p in predStart[b]..<predStart[b + 1] {
                    let q = preds[p]
                    if position[q] >= 0 && position[q] < Int32(k) && !(cold[q] && q != 0) { c = false; break }
                }
                cold[b] = c
            }
            cold[0] = false
            walk(n, ordered: true)
        }
        position.fill(-1, n)
        for k in 0..<order.count { position[order[k]] = Int32(k) }
    }

    private func walk(_ n: Int, ordered: Bool) {
        state.fill(0, n)
        cursor.fill(0, n)
        post.removeAll(); stack.removeAll(); order.removeAll()
        stack.append(0); state[0] = 1
        while stack.count > 0 {
            let b = stack[stack.count - 1]
            let a = succStart[b], cnt = succStart[b + 1] - a
            var k = cursor[b], next: Int32 = -1
            // Ordered: two rounds over the successors, first the ones to
            // place far away (cold, or out of the loop), then the rest, the
            // last of which follows the block directly.
            while k < (ordered ? 2 * cnt : cnt) {
                let s = succs[a + (k < cnt ? k : 2 * cnt - 1 - k)]
                let first = k < cnt
                k += 1
                if ordered && first && !(cold[s] || loopDepth[s] < loopDepth[b]) { continue }
                if state[s] == 0 { next = s; break }
                if state[s] == 1 && !ordered { backTo.append(s); backFrom.append(b) }
            }
            cursor[b] = k
            if next >= 0 { state[next] = 1; stack.append(next); continue }
            state[b] = 2
            post.append(b)
            stack.removeLast()
        }
        for i in stride(from: post.count - 1, through: 0, by: -1) { order.append(post[i]) }
    }

    private func findLoops(_ n: Int) {
        // Group the back edges by header.
        let m = backTo.count
        if m == 0 { return }
        cursor.fill(-1, n)                       // header -> last back edge
        let chain = post                         // reuse: edge -> previous edge of the header
        chain.fill(-1, m)
        for e in 0..<m { chain[e] = cursor[backTo[e]]; cursor[backTo[e]] = Int32(e) }
        mark.fill(-1, n)
        var budget = 64 * n + 1024
        for e in 0..<m where cursor[backTo[e]] == Int32(e) {
            let h = backTo[e]
            stack.removeAll()
            mark[h] = h
            loopDepth[h] += 1
            var x = Int32(e)
            while x >= 0 {
                let t = backFrom[x]
                if mark[t] != h { mark[t] = h; loopDepth[t] += 1; stack.append(t) }
                x = chain[x]
            }
            while stack.count > 0 && budget > 0 {
                let b = stack[stack.count - 1]
                stack.removeLast()
                for p in predStart[b]..<predStart[b + 1] {
                    let q = preds[p]
                    budget -= 1
                    if mark[q] != h && state[q] != 0 { mark[q] = h; loopDepth[q] += 1; stack.append(q) }
                }
            }
        }
    }
}
