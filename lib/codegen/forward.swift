// lib/codegen: after allocation: what a register still holds isn't loaded or made again.
//
// The allocator thinks of a register as free once it has given it to nobody, but the value
// is still in it until something is written there. This follows what each register holds,
// block by block in layout order (a block with a predecessor that comes later starts with
// nothing), and
// - loads from a spill slot, and constants, become copies of a register or nothing;
// - operands in a spill slot are read from the register;
// - a value that nobody loads any more isn't stored either.
// It changes `loc` in operands and `src` in moves, so the allocation checker, which runs
// afterwards, covers it.

final class CgForwarder {
    private let m: CgMIR
    private var holds = [Int32](repeating: -1, count: 32)
    private let out = CgVec<Int32>()                // 32 per block, at its end
    private let same = CgVec<Int32>()               // per vreg: the first equal constant, or itself
    private let loads = CgVec<Int32>()              // per vreg: reads of its slot
    private let slotUsed = CgVec<UInt8>()
    private let done = CgVec<UInt8>()

    init(_ m: CgMIR) { self.m = m }

    private struct Key: Hashable { var kind: UInt8, sym: Int32, value: Int64, size: UInt8 }

    /// `place`: where a block parameter is when its block starts; `home`: a value's slot; or -1.
    func run(_ moves: CgVec<CgMove>, slots: CgVec<UInt8>, place: (Int32) -> Int32, home: (Int32) -> Int32) {
        let nb = m.blocks.count, nv = m.vregs.count
        same.fill(0, nv)
        for v in 0..<Int32(nv) { same[v] = v }
        if m.remats.count > 1 {
            var first: [Key: Int32] = [:]
            for v in 0..<Int32(nv) where m.vregs[v].remat >= 0 {
                let r = m.remats[m.vregs[v].remat], k = Key(kind: r.kind.rawValue, sym: r.sym, value: r.value, size: m.vregs[v].isSSE ? r.size : 0)
                if let f = first[k] { same[v] = f } else { first[k] = v }
            }
        }
        out.fill(-1, nb * 32)
        done.fill(0, nb)
        var mv = 0, kept = 0
        for b in 0..<nb {
            enter(b, place)
            let blk = m.blocks[b]
            for i in blk.first..<(blk.first + blk.count) {
                (mv, kept) = gap(moves, mv, kept, 2 * i)
                inst(m.insts[i])
                if i > blk.first { flags(i, moves, kept) }
                (mv, kept) = gap(moves, mv, kept, 2 * i + 1)
            }
            for r in 0..<32 { out[b * 32 + r] = holds[r] }
            done[b] = 1
        }
        moves.truncate(kept)
        dropStores(moves, slots, place, home)
    }

    private func enter(_ b: Int, _ place: (Int32) -> Int32) {
        let x = m.blocks[b]
        var known = x.predCount > 0
        for p in x.predStart..<(x.predStart + x.predCount) where done[m.preds[p]] == 0 { known = false }
        for r in 0..<32 { holds[r] = known ? out[m.preds[x.predStart] * 32 + Int32(r)] : -1 }
        if known && x.predCount > 1 {
            for p in (x.predStart + 1)..<(x.predStart + x.predCount) {
                let q = Int(m.preds[p]) * 32
                for r in 0..<32 where holds[r] != out[q + r] { holds[r] = -1 }
            }
        }
        if b == 0 { return }
        for k in m.paramStart[b]..<m.paramStart[b + 1] {
            let p = m.params[k], at = place(p)
            if at >= 0 && at < 32 { holds[Int(at)] = p }
        }
    }

    private func holder(_ v: Int32) -> Int32 {
        let s = same[v], from = m.vregs[v].isSSE ? 16 : 0
        for r in from..<(from + 16) where holds[r] == s { return Int32(r) }
        return -1
    }

    private func gap(_ moves: CgVec<CgMove>, _ start: Int, _ keptBefore: Int, _ g: Int32) -> (Int, Int) {
        var at = start, kept = keptBefore
        while at < moves.count && moves[at].gap < g { moves[kept] = moves[at]; kept += 1; at += 1 }
        let from = kept
        while at < moves.count && moves[at].gap == g {
            var x = moves[at]
            at += 1
            if x.dst < 32 && holds[Int(x.dst)] == same[x.vreg] { continue }
            if x.src < 0 || x.src >= cgSlotBase {
                let h = holder(x.vreg)
                if h >= 0 && (x.src >= 0 || !isShort(x.vreg)) { x.src = h }
            }
            moves[kept] = x; kept += 1
        }
        for k in from..<kept where moves[k].dst < 32 { holds[Int(moves[k].dst)] = same[moves[k].vreg] }
        return (at, kept)
    }
    /// Zero is as short as a copy.
    private func isShort(_ v: Int32) -> Bool {
        let r = m.remats[m.vregs[v].remat]
        return r.kind == .zero || ((r.kind == .int || r.kind == .float) && r.value == 0)
    }

    private func inst(_ x: CgMInst) {
        let from = x.opStart, to = x.opStart + Int32(x.opCount)
        switch x.op {
        case .copy, .movzx, .movsx, .aluRR, .cmpRR, .cmpRI, .testRR, .testRI, .btRI, .imulRR, .imulRI, .cmov, .bitscan, .callR,
             .farith, .fsqrt, .fround, .ucomis, .cvtFI, .cvtFF, .cvtIF:
            for k in from..<to where m.operands[k].cons == .useAny && m.operands[k].loc >= cgSlotBase {
                let h = holder(m.operands[k].vreg)
                if h < 0 { continue }
                var free = true
                for j in from..<to where m.operands[j].cons == .defReuse || m.operands[j].cons == .defEarly { if m.operands[j].loc == h { free = false } }
                if free { m.operands[k].loc = h }
            }
        case .yield: for r in 0..<32 { holds[r] = -1 }
        default: break
        }
        var c = x.clobbers
        while c != 0 { holds[c.trailingZeroBitCount] = -1; c &= c - 1 }
        for k in from..<to where m.operands[k].cons.isDef {
            let o = m.operands[k]
            for r in 0..<32 where holds[r] == o.vreg { holds[r] = -1 }
        }
        for k in from..<to where m.operands[k].cons.isDef && m.operands[k].loc < 32 { holds[Int(m.operands[k].loc)] = m.operands[k].vreg }
    }

    /// A comparison of a register with 0 right after the instruction that made what is in
    /// it: the flags are there. The moves before `to` in
    /// the two gaps come between them.
    private func flags(_ i: Int32, _ moves: CgVec<CgMove>, _ to: Int) {
        let x = m.insts[i], a = m.insts[i - 1]
        guard (x.op == .cmpRI && x.imm == 0) || x.op == .testRR else { return }
        let r = m.operands[x.opStart].loc
        if r >= 32 || (x.op == .testRR && m.operands[x.opStart + 1].loc != r) { return }
        // Whether the carry and overflow flags are clear, as after a comparison with 0
        var clear = false
        switch a.op {
        case .aluRR, .aluRI, .aluRM, .aluSelf:
            if a.sub == 2 || a.sub == 3 || a.sub == 7 { return }
            clear = a.sub == 1 || a.sub == 4 || a.sub == 6
        case .shiftRI: if a.imm & (a.size == 8 ? 63 : 31) == 0 || a.sub < 4 { return }
        case .unary: if a.sub != 3 { return }
        default: return
        }
        if a.keepFlags || a.size != x.size || a.size < 4 || m.operands[a.opStart].loc != r { return }
        var k = to - 1
        while k >= 0 && moves[k].gap >= 2 * i - 1 { if moves[k].dst == r { return }; k -= 1 }
        // Who reads them?
        var j = i + 1
        while j < Int32(m.insts.count) && m.insts[j].readsFlags {
            let y = m.insts[j]
            switch y.op {
            case .setcc, .cmov, .fcmov, .jcc, .trapcc: if !clear && !(y.cc == 4 || y.cc == 5 || y.cc == 8 || y.cc == 9 || y.cc == 12 || y.cc == 13) { return }
            default: return
            }
            j += 1
        }
        if j == i + 1 { return }
        // Less than 0 is the sign.
        if !clear { for k in (i + 1)..<j { if m.insts[k].cc == 12 { m.insts[k].cc = 8 } else if m.insts[k].cc == 13 { m.insts[k].cc = 9 } } }
        m.insts[i - 1].keepFlags = true
        m.insts[i].op = .head; m.insts[i].opCount = 0; m.insts[i].keepFlags = true
    }

    /// Stores to slots that nothing reads; and slots that nothing uses.
    private func dropStores(_ moves: CgVec<CgMove>, _ slots: CgVec<UInt8>, _ place: (Int32) -> Int32, _ home: (Int32) -> Int32) {
        if slots.count == 0 { return }
        loads.fill(0, m.vregs.count)
        for i in 0..<moves.count where moves[i].src >= cgSlotBase { loads[moves[i].vreg] += 1 }
        for k in 0..<m.operands.count where m.operands[k].loc >= cgSlotBase { loads[m.operands[k].vreg] += 1 }
        slotUsed.fill(0, slots.count)
        // An argument that is in its parameter's slot already has no move.
        for a in stride(from: 0, to: m.edgeArgs.count, by: 2) {
            let at = place(m.edgeArgs[a])
            if at >= cgSlotBase && at == home(m.edgeArgs[a + 1]) { loads[m.edgeArgs[a + 1]] += 1; slotUsed[at - cgSlotBase] = 1 }
        }
        for k in 0..<m.operands.count where m.operands[k].loc >= cgSlotBase { slotUsed[m.operands[k].loc - cgSlotBase] = 1 }
        var kept = 0
        for i in 0..<moves.count {
            let x = moves[i]
            // In the gap after an instruction: the value's own store, after its definition.
            if x.gap & 1 == 1 && x.dst >= cgSlotBase && loads[x.vreg] == 0 { continue }
            if x.dst >= cgSlotBase { slotUsed[x.dst - cgSlotBase] = 1 }
            if x.src >= cgSlotBase { slotUsed[x.src - cgSlotBase] = 1 }
            moves[kept] = x; kept += 1
        }
        moves.truncate(kept)
        for s in 0..<slots.count where slotUsed[s] == 0 { slots[s] = 0 }
    }
}
