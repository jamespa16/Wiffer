// lib/codegen: where the frame is made: late, if there is a way out that doesn't need one.
//
//     swift_release:  test the pointer, count down, return        most calls
//                     call the destroyer                           the others
//
// With the pushes at the entry, everybody pays for what only the call needs. Here they go to
// the start of one block, `start`, that everything which needs the frame is behind; the
// blocks not behind it are "bare": they return without an epilogue.
//
// What needs the frame: calls, the stack slots, and writing a register that is the
// caller's. Reading one is fine (self in r13), and so are the stack arguments, only
// nearer. `start` is the nearest block that dominates all of these. It must not be in a
// loop, and nothing behind it may lead to a block that is reached without it, too: such a
// block would have to know which way it was reached. A short one that returns is written
// twice instead; for another one `start` moves up.

final class CgFramePlacer {
    private let m: CgMIR
    /// The block that begins with the prologue; 0: the function does, and no block is bare.
    private(set) var start: Int32 = 0
    /// Per block: reached without the frame. Empty if `start` is 0.
    private let bare = CgVec<Bool>()
    /// Blocks written twice.
    private(set) var copies = 0

    /// A return with more than this isn't written twice.
    private let maxCopied: Int32 = 6, maxMoves = 4

    private let needs = CgVec<Bool>(), idom = CgVec<Int32>(), behind = CgVec<Bool>(), stack = CgVec<Int32>()
    private let moveStart = CgVec<Int32>(), copyOf = CgVec<Int32>()

    init(_ m: CgMIR) { self.m = m }

    func isBare(_ b: Int32) -> Bool { start != 0 && bare[b] }
    /// A copy of block `b` was added, for some of those that led to it.
    func copied(_ b: Int32) { if start != 0 { bare.append(bare[b]) } }

    /// After allocation; `saved`: the callee-saved registers that the function writes, or nil: the
    /// frame is made at the entry.
    func run(_ moves: CgVec<CgMove>, saved: UInt32?) {
        start = 0; copies = 0
        guard let saved = saved else { return }
        let nb = m.blocks.count
        if m.dynamicStack || m.isCoroutine || nb < 3 || nb > 100_000 { return }
        moveStart.fill(0, nb + 1)
        var mv = 0
        for b in 0..<nb {
            let x = m.blocks[b], end = 2 * (x.first + x.count)
            while mv < moves.count && moves[mv].gap < 2 * x.first { mv += 1 }
            moveStart[b] = Int32(mv)
            while mv < moves.count && moves[mv].gap < end { mv += 1 }
        }
        moveStart[nb] = Int32(moves.count)
        if needsFrame(0, moves, saved) { return }
        needs.fill(false, nb)
        var some = false
        for b in 1..<nb where needsFrame(b, moves, saved) { needs[b] = true; some = true }
        if !some { return }
        m.buildPreds()
        guard dominators() else { return }
        var s: Int32 = -1
        for b in 1..<nb where needs[b] { s = s < 0 ? Int32(b) : common(s, Int32(b)) }
        var tries = 0
        while s > 0 && !canStart(s, moves) { s = tries < 8 ? idom[s] : 0; tries += 1 }
        if s <= 0 || !isWorthIt() { return }
        // The returns that both ways lead to
        for r in 0..<Int32(nb) where copyOf[r] == -2 { copy(r, moves) }
        start = s
        bare.fill(false, m.blocks.count)
        for b in 0..<m.blocks.count { bare[b] = b >= nb || !behind[b] }
        if copies > 0 { m.buildPreds() }
    }

    private func needsFrame(_ b: Int, _ moves: CgVec<CgMove>, _ saved: UInt32) -> Bool {
        func isSaved(_ l: Int32) -> Bool { l >= 0 && l < 32 && saved & (1 << UInt32(l)) != 0 }
        let x = m.blocks[b]
        for i in x.first..<(x.first + x.count) {
            let y = m.insts[i]
            switch y.op {
            case .call, .callR, .callM, .adjustSP, .alloca, .saveSP, .restoreSP, .machine, .yield, .coend: return true
            default: break
            }
            if y.memKind == .slot || y.memKind == .outArg || y.clobbers & saved != 0 { return true }
            for k in y.opStart..<(y.opStart + Int32(y.opCount)) {
                let o = m.operands[k]
                if o.loc >= cgSlotBase || (o.cons.isDef && y.op != .entry && isSaved(o.loc)) { return true }
            }
        }
        for k in moveStart[b]..<moveStart[b + 1] {
            let v = moves[k]
            if v.src >= cgSlotBase || v.dst >= cgSlotBase || isSaved(v.dst) { return true }
            if v.src < 0, m.vregs[v.vreg].remat >= 0, m.remats[m.vregs[v.vreg].remat].kind == .slot { return true }
        }
        return false
    }

    /// Immediate dominators; false if the blocks aren't in an order that has a predecessor before each.
    private func dominators() -> Bool {
        let nb = Int32(m.blocks.count)
        idom.fill(-1, Int(nb))
        idom[0] = 0
        var changed = true, rounds = 0
        while changed {
            changed = false; rounds += 1
            if rounds > 16 { return false }
            for b in 1..<nb {
                let x = m.blocks[b]
                var d: Int32 = -1
                for k in x.predStart..<(x.predStart + x.predCount) {
                    let p = m.preds[k]
                    if idom[p] < 0 { continue }
                    d = d < 0 ? p : common(d, p)
                }
                if d < 0 || d >= b { return false }
                if idom[b] != d { idom[b] = d; changed = true }
            }
        }
        return true
    }
    private func common(_ x: Int32, _ y: Int32) -> Int32 {
        var a = x, b = y
        while a != b { if a > b { a = idom[a] } else { b = idom[b] } }
        return a
    }

    /// Fills `behind` and marks in `copyOf` the returns that must be written twice.
    private func canStart(_ s: Int32, _ moves: CgVec<CgMove>) -> Bool {
        let nb = m.blocks.count
        behind.fill(false, nb); copyOf.fill(-1, nb)
        stack.removeAll(); stack.append(s); behind[s] = true
        while stack.count > 0 {
            let x = m.blocks[stack[stack.count - 1]]
            stack.removeLast()
            for k in x.succStart..<(x.succStart + x.succCount) {
                let t = m.succs[k]
                if t == s { return false }
                if !behind[t] { behind[t] = true; stack.append(t) }
            }
        }
        for b in 0..<Int32(nb) where behind[b] && b != s {
            let x = m.blocks[b]
            for k in x.predStart..<(x.predStart + x.predCount) where !behind[m.preds[k]] {
                if needs[b] || x.count > maxCopied || Int(moveStart[b + 1] - moveStart[b]) > maxMoves { return false }
                switch m.insts[x.first + x.count - 1].op {
                case .ret, .tail, .tailR, .trap: break
                default: return false
                }
                // (Only a jump's target can be changed.)
                let q = m.blocks[m.preds[k]]
                if m.insts[q.first + q.count - 1].op != .jmp { return false }
                copyOf[b] = -2
            }
        }
        return true
    }

    /// Whether anybody returns without the frame, other than on an error path.
    private func isWorthIt() -> Bool {
        for b in 0..<m.blocks.count where !m.blocks[b].cold && (!behind[b] || copyOf[b] == -2) {
            let x = m.blocks[b]
            switch m.insts[x.first + x.count - 1].op {
            case .ret, .tail, .tailR: return true
            default: break
            }
        }
        return false
    }

    private func copy(_ r: Int32, _ moves: CgVec<CgMove>) {
        let x = m.blocks[r], at = Int32(m.insts.count), new = Int32(m.blocks.count)
        for i in x.first..<(x.first + x.count) { m.insts.append(m.insts[i]) }
        for k in moveStart[r]..<moveStart[r + 1] {
            var v = moves[k]
            v.gap += 2 * (at - x.first)
            moves.append(v)
        }
        for k in x.predStart..<(x.predStart + x.predCount) where !behind[m.preds[k]] {
            let q = m.blocks[m.preds[k]]
            for i in max(q.first, q.first + q.count - 3)..<(q.first + q.count) where (m.insts[i].op == .jmp || m.insts[i].op == .jcc) && m.insts[i].imm == Int64(r) { m.insts[i].imm = Int64(new) }
            for j in q.succStart..<(q.succStart + q.succCount) where m.succs[j] == r { m.succs[j] = new }
        }
        var y = x
        y.first = at; y.succStart = Int32(m.succs.count); y.succCount = 0
        m.blocks.append(y)
        copies += 1
    }
}
