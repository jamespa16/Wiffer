// lib/codegen: after allocation: no round of a loop has a jump that only goes back.
//
// 1. A loop with its test at the top gets that test a second time, in front of it:
//
//        top: test; jcc out          test; jcc out
//             body             ->    body: ...
//             jmp top                top: test; jncc body
//
//    The way in runs as many instructions as before and every round one fewer. (Jumping
//    to the test instead of writing it twice costs the way in a jump: js's loops are
//    short, and in some programs that was as much as the rounds gained.)
// 2. With the test at the bottom, what the next round wants elsewhere is moved in a block
//    between it and the top, with a jump. The moves go in front of the condition, if the
//    way out doesn't read what they write; then the condition itself jumps to the top.
//
// This comes after frame.swift, whose block `start` is in no loop: the second test has a frame
// if the first one has. place.swift puts the blocks in order. The allocation checker runs behind this.

final class CgLoopTurner {
    private let m: CgMIR
    private let frames: CgFramePlacer
    /// In this function: how many tests were written twice, and moves put in front of their condition.
    private(set) var tests = 0, hoisted = 0

    /// A test with more instructions than this (the head and the two jumps are three) isn't written twice.
    private let maxTest: Int32 = 7, maxTestMoves = 3, maxHoisted = 3

    private let moveStart = CgVec<Int32>(), uses = CgVec<UInt32>(), kills = CgVec<UInt32>(), live = CgVec<UInt32>()
    private var order: [UInt64] = []
    private let old = CgVec<CgMove>()

    init(_ m: CgMIR, _ frames: CgFramePlacer) { self.m = m; self.frames = frames }

    func run(_ moves: CgVec<CgMove>) {
        tests = 0; hoisted = 0
        if m.blocks.count < 3 { return }
        var some = false
        for b in 1..<m.blocks.count where m.blocks[b].depth > 0 { some = true; break }
        if !some { return }
        index(moves)
        hoist(moves)
        copyTests(moves)
    }

    private func index(_ moves: CgVec<CgMove>) {
        let nb = m.blocks.count
        moveStart.fill(0, nb + 1)
        var mv = 0
        for b in 0..<nb {
            let x = m.blocks[b], end = 2 * (x.first + x.count)
            moveStart[b] = Int32(mv)
            while mv < moves.count && moves[mv].gap < end { mv += 1 }
        }
        moveStart[nb] = Int32(moves.count)
    }

    /// Where the block goes: if its condition holds, and else. Nil if it doesn't end like that.
    private func ends(_ b: Int32) -> (Int32, Int32)? {
        let x = m.blocks[b], last = x.first + x.count - 1
        guard x.count > 2, m.insts[last].op == .jmp, m.insts[last - 1].op == .jcc else { return nil }
        return (Int32(m.insts[last - 1].imm), Int32(m.insts[last].imm))
    }

    // MARK: Moves in front of the condition

    private func hoist(_ moves: CgVec<CgMove>) {
        var known = false, changed = false
        for b in 1..<Int32(m.blocks.count) where m.blocks[b].depth > 0 && !m.blocks[b].cold {
            guard let (yes, no) = ends(b), yes != no else { continue }
            for (e, out) in [(yes, no), (no, yes)] {
                let y = m.blocks[e], from = moveStart[e], to = moveStart[e + 1]
                if y.count != 2 || y.predCount != 1 || m.insts[y.first + 1].op != .jmp || m.insts[y.first + 1].imm > Int64(b) { continue }
                if from == to || Int(to - from) > maxHoisted || moves[from].gap != moves[to - 1].gap { continue }
                let g = 2 * (m.blocks[b].first + m.blocks[b].count - 2)
                var free = true, written: UInt32 = 0
                for k in moveStart[b]..<moveStart[b + 1] where moves[k].gap == g { free = false }
                for k in from..<to { if moves[k].dst < 32 { written |= 1 << UInt32(moves[k].dst) } else { free = false } }
                if !free { continue }
                if !known { if !liveness(moves) { return }; known = true }
                if live[out] & written != 0 { continue }
                for k in from..<to { moves[k].gap = g }
                hoisted += 1; changed = true
                break
            }
        }
        if !changed { return }
        order.removeAll()
        for k in 0..<moves.count { order.append(UInt64(UInt32(bitPattern: moves[k].gap)) << 32 | UInt64(k)) }
        order.sort()
        old.removeAll()
        for k in 0..<moves.count { old.append(moves[k]) }
        for k in 0..<moves.count { moves[k] = old[Int(order[k] & 0xffff_ffff)] }
        index(moves)
    }

    /// The registers that are read at the start of each block or later, before they are written.
    private func liveness(_ moves: CgVec<CgMove>) -> Bool {
        let nb = m.blocks.count
        uses.fill(0, nb); kills.fill(0, nb); live.fill(0, nb)
        for b in 0..<nb {
            var u: UInt32 = 0, k: UInt32 = 0, mv = Int(moveStart[b])
            let x = m.blocks[b], end = Int(moveStart[b + 1])
            func gap(_ g: Int32) {
                var j = mv
                while j < end && moves[j].gap == g { let s = moves[j].src; if s >= 0 && s < 32 { u |= (1 << UInt32(s)) & ~k }; j += 1 }
                while mv < j { let d = moves[mv].dst; if d < 32 { k |= 1 << UInt32(d) }; mv += 1 }
            }
            for i in x.first..<(x.first + x.count) {
                gap(2 * i)
                let y = m.insts[i]
                for q in y.opStart..<(y.opStart + Int32(y.opCount)) where !m.operands[q].cons.isDef && m.operands[q].loc < 32 { u |= (1 << UInt32(m.operands[q].loc)) & ~k }
                for q in y.opStart..<(y.opStart + Int32(y.opCount)) where m.operands[q].cons.isDef && m.operands[q].loc < 32 { k |= 1 << UInt32(m.operands[q].loc) }
                k |= y.clobbers
                gap(2 * i + 1)
            }
            uses[b] = u; kills[b] = k
        }
        var changed = true, rounds = 0
        while changed {
            changed = false; rounds += 1
            if rounds > 24 { return false }
            for b in stride(from: nb - 1, through: 0, by: -1) {
                let x = m.blocks[b]
                var l: UInt32 = 0
                for k in x.succStart..<(x.succStart + x.succCount) { l |= live[m.succs[k]] }
                l = uses[b] | (l & ~kills[b])
                if l != live[b] { live[b] = l; changed = true }
            }
        }
        return true
    }

    // MARK: The test at the top

    private func copyTests(_ moves: CgVec<CgMove>) {
        let nb = Int32(m.blocks.count)
        // Inner loops first: the test of the outer one, written twice, then leads to the inner one's second test.
        for h in stride(from: nb - 1, to: 0, by: -1) where m.blocks[h].depth > 0 && !m.blocks[h].cold && m.blocks[h].count <= maxTest && Int(moveStart[h + 1] - moveStart[h]) <= maxTestMoves {
            guard let (yes, no) = ends(h), yes != no, yes != h, no != h else { continue }
            let x = m.blocks[h]
            func leaves(_ s: Int32) -> Bool { m.blocks[s].depth < x.depth || m.blocks[s].cold }
            if leaves(yes) == leaves(no) { continue }
            // The whole round is in this block: the test is at the bottom already.
            let body = m.blocks[leaves(yes) ? no : yes]
            if body.count == 2 && m.insts[body.first + 1].op == .jmp && m.insts[body.first + 1].imm == Int64(h) { continue }
            // Its preds that come later are the rounds; the others are the way in.
            var back = false, canCopy = true, depth: Int32 = x.depth
            for k in x.predStart..<(x.predStart + x.predCount) {
                let p = m.preds[k], q = m.blocks[p], op = m.insts[q.first + q.count - 1].op
                if op != .jmp { canCopy = false }
                if p > h { if ends(p) == nil { back = true } } else { depth = min(depth, q.depth) }
            }
            if !back || !canCopy || depth >= x.depth { continue }
            for i in x.first..<(x.first + x.count) {
                switch m.insts[i].op {
                case .call, .callR, .callM, .machine, .rmwLoop, .fill, .adjustSP, .alloca, .saveSP, .restoreSP, .yield, .coend: canCopy = false
                default: break
                }
            }
            if canCopy { copy(h, depth, moves) }
        }
        if m.blocks.count > nb { m.buildPreds() }
    }

    private func copy(_ h: Int32, _ depth: Int32, _ moves: CgVec<CgMove>) {
        let x = m.blocks[h], at = Int32(m.insts.count), new = Int32(m.blocks.count)
        for i in x.first..<(x.first + x.count) { m.insts.append(m.insts[i]) }
        for k in moveStart[h]..<moveStart[h + 1] {
            var v = moves[k]
            v.gap += 2 * (at - x.first)
            moves.append(v)
        }
        for k in x.predStart..<(x.predStart + x.predCount) where m.preds[k] < h {
            let q = m.blocks[m.preds[k]]
            for i in max(q.first, q.first + q.count - 3)..<(q.first + q.count) where (m.insts[i].op == .jmp || m.insts[i].op == .jcc) && m.insts[i].imm == Int64(h) { m.insts[i].imm = Int64(new) }
            for j in q.succStart..<(q.succStart + q.succCount) where m.succs[j] == h { m.succs[j] = new }
        }
        var y = x
        y.first = at; y.succStart = Int32(m.succs.count); y.depth = depth; y.loopEnd = -1
        for j in x.succStart..<(x.succStart + x.succCount) { m.succs.append(m.succs[j]) }
        m.blocks.append(y)
        frames.copied(h)
        m.blocks[h].isTurned = true
        tests += 1
    }
}
