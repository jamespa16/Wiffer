// lib/codegen: checks a register allocation without trusting it.
//
// The state is "which virtual register's value is in each location". It is
// pushed through every instruction and every resolved move until nothing
// changes, keeping only what all predecessors agree on; then each operand
// must find its value where the allocator said, definitions must respect
// their constraints, and flags must survive between the instruction that
// sets them and the one that reads them. It uses the instructions, the
// operands' locations and the moves, and none of the allocator's own data
// (no liveness, no segments).

final class CgChecker {
    private let m: CgMIR
    private let resolver = CgMoveResolver()
    private var state: [Int32] = []
    private var problem = ""

    init(_ m: CgMIR) { self.m = m }

    func check(_ moves: CgVec<CgMove>, slots: CgVec<UInt8>, reserved: UInt32) throws(CgError) {
        let nl = Int(cgSlotBase) + slots.count, nb = m.blocks.count
        resolver.prepare(slots: slots.count)
        problem = ""
        // Moves per gap.
        let at = CgVec<Int32>()
        at.fill(0, m.insts.count * 2 + 1)
        for i in 0..<moves.count {
            if i > 0 && moves[i].gap < moves[i - 1].gap { throw CgError("checker: moves out of order") }
            at[Int(moves[i].gap) + 1] += 1
        }
        for i in 1..<at.count { at[i] += at[i - 1] }

        var inState = [[Int32]?](repeating: nil, count: nb)
        inState[0] = [Int32](repeating: -1, count: nl)
        var work: [Int] = [0], queued = [Bool](repeating: false, count: nb)
        queued[0] = true
        var visits = 0
        var final = false
        func run(_ b: Int) {
            state = inState[b]!
            let blk = m.blocks[b]
            for i in Int(blk.first)..<Int(blk.first + blk.count) {
                gap(moves, at, 2 * i, i)
                if final { reads(i) }
                writes(i, final, reserved)
                gap(moves, at, 2 * i + 1, i)
                if final && problem != "" { problem = "inst \(i) (op \(m.insts[i].op.rawValue)) in block \(b): " + problem; return }
            }
        }
        while let b = work.popLast() {
            queued[b] = false
            visits += 1
            if visits > nb * 200 + 1000 { throw CgError("checker: did not settle") }
            run(b)
            let blk = m.blocks[b]
            for k in blk.succStart..<(blk.succStart + blk.succCount) {
                let s = Int(m.succs[k])
                var next = state
                if blk.argCount > 0 {
                    // The jump's moves put each argument where its parameter
                    // lives; there it now goes by the parameter's name.
                    let given = next
                    for l in 0..<nl { for a in stride(from: blk.argStart, to: blk.argStart + blk.argCount, by: 2) where given[l] == m.edgeArgs[a + 1] { if paramAt(m.edgeArgs[a], l) { next[l] = m.edgeArgs[a] } } }
                }
                if let old = inState[s] {
                    var merged = old, changed = false
                    for l in 0..<nl where old[l] >= 0 && old[l] != next[l] { merged[l] = -1; changed = true }
                    if !changed { continue }
                    inState[s] = merged
                } else { inState[s] = next }
                if !queued[s] { queued[s] = true; work.append(s) }
            }
        }
        final = true
        for b in 0..<nb where inState[b] != nil {
            run(b)
            if problem != "" { throw CgError("allocation checker: " + problem) }
        }
    }

    /// The parameter locations the allocator chose (its only claim used
    /// here; a wrong one shows up as a failed read).
    var paramLoc: [Int32: Int32] = [:]
    private func paramAt(_ p: Int32, _ l: Int) -> Bool { paramLoc[p] == Int32(l) }

    private func gap(_ moves: CgVec<CgMove>, _ at: CgVec<Int32>, _ g: Int, _ i: Int) {
        let from = Int(at[g]), to = Int(at[g + 1])
        if from == to { return }
        resolver.resolve(moves, from, to)
        var temp: Int32 = -1
        for k in 0..<resolver.steps.count {
            let s = resolver.steps[k]
            switch s.kind {
            case .move: state[Int(s.dst)] = state[Int(s.src)]
            case .swap: state.swapAt(Int(s.dst), Int(s.src))
            case .save: temp = state[Int(s.src)]
            case .restore: state[Int(s.dst)] = temp
            case .remat:
                if m.vregs[s.vreg].remat < 0 { problem = "v\(s.vreg) made again but not a constant" }
                state[Int(s.dst)] = s.vreg
            }
        }
    }

    private func reads(_ i: Int) {
        let x = m.insts[i]
        for k in x.opStart..<(x.opStart + Int32(x.opCount)) {
            let o = m.operands[k]
            if o.cons.isDef { continue }
            if o.loc < 0 || Int(o.loc) >= state.count { problem = "operand \(k - x.opStart) (v\(o.vreg)) has no location"; return }
            if state[Int(o.loc)] != o.vreg {
                problem = "operand \(k - x.opStart) expects v\(o.vreg) in \(name(o.loc)), which holds v\(state[Int(o.loc)])"
                return
            }
            let sse = m.vregs[o.vreg].isSSE
            if o.loc < cgSlotBase && (o.loc >= 16) != sse { problem = "operand \(k - x.opStart) in the wrong register class"; return }
            switch o.cons {
            case .use, .useLate, .useGap: if o.loc >= cgSlotBase { problem = "operand \(k - x.opStart) must be in a register"; return }
            case .useFixed: if o.loc != Int32(o.reg) { problem = "operand \(k - x.opStart) must be in \(name(Int32(o.reg)))"; return }
            default: break
            }
        }
        if x.readsFlags && !(i > 0 && (m.insts[i - 1].readsFlags || setsFlags(m.insts[i - 1]))) { problem = "reads flags nobody set"; return }
    }
    private func setsFlags(_ x: CgMInst) -> Bool {
        switch x.op {
        case .cmpRR, .cmpRI, .cmpRM, .cmpMR, .cmpMI, .testRR, .testRI, .testMI, .btRI, .ucomis, .ucomisM, .cmpxchg, .bitscan: return true
        case .aluRR, .aluRI, .aluRM, .aluSelf, .imulRR, .imulRM, .imulRI, .imulSelf, .mulWide, .call, .callR, .callM, .adjustSP: return x.keepFlags
        default: return false
        }
    }

    private func writes(_ i: Int, _ final: Bool, _ reserved: UInt32) {
        let x = m.insts[i]
        let s = Int(x.opStart), n = Int(x.opCount)
        if final {
            for k in s..<(s + n) {
                let d = m.operands[k]
                if !d.cons.isDef { continue }
                if d.loc < 0 || d.loc >= 32 { problem = "definition \(k - s) (v\(d.vreg)) must be in a register"; return }
                if d.loc == 4 || reserved & (1 << UInt32(d.loc)) != 0 { problem = "definition in a reserved register"; return }
                if (d.loc >= 16) != m.vregs[d.vreg].isSSE { problem = "definition \(k - s) in the wrong register class"; return }
                if d.cons == .defFixed || d.cons == .defFixedEarly { if d.loc != Int32(d.reg) { problem = "fixed definition elsewhere"; return } }
                if d.cons == .defReuse && m.operands[k + 1].loc != d.loc { problem = "reused operand elsewhere"; return }
                for j in s..<(s + n) where j != k {
                    let o = m.operands[j]
                    if o.cons.isDef { if o.loc == d.loc { problem = "two definitions in \(name(d.loc))"; return }; continue }
                    if o.loc != d.loc { continue }
                    let early = d.cons == .defEarly || d.cons == .defFixedEarly || (d.cons == .defReuse && j != k + 1)
                    if early || o.cons.isLate { problem = "definition \(k - s) overlaps operand \(j - s) in \(name(d.loc))"; return }
                }
            }
            for j in s..<(s + n) where m.operands[j].cons.isLate && m.operands[j].loc < 32 {
                if x.clobbers & (1 << UInt32(m.operands[j].loc)) != 0 { problem = "late operand \(j - s) is clobbered"; return }
            }
        }
        var c = x.clobbers
        while c != 0 { let r = c.trailingZeroBitCount; c &= c - 1; state[r] = -1 }
        for k in s..<(s + n) {
            let d = m.operands[k]
            if !d.cons.isDef || d.loc < 0 || Int(d.loc) >= state.count { continue }
            // The value exists nowhere else any more (a loop may have left
            // the previous one lying about).
            for l in 0..<state.count where state[l] == d.vreg { state[l] = -1 }
            state[Int(d.loc)] = d.vreg
        }
        // Without a definition the registers keep what they had.
    }

    private func name(_ l: Int32) -> String { l < 32 ? CgReg.name(Int(l)) : "slot \(l - cgSlotBase)" }
}
