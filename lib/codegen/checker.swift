// lib/codegen: checks a register allocation without trusting it.
//
// The state is "which virtual register's value is in each location". It is
// pushed through every instruction and every resolved move until nothing
// changes, keeping only what all predecessors agree on; then each operand
// must find its value where the allocator said, definitions must respect
// their constraints, flags must survive between the instruction that sets
// them and the one that reads them, and a callee-saved register may only be
// written if the frame saves it. It uses the instructions, the
// operands' locations and the moves, and none of the allocator's own data
// (no liveness, no segments).

final class CgChecker {
    private let m: CgMIR
    private let resolver = CgMoveResolver()
    private var state: [Int32] = []
    private var problem = ""
    private var unsaved: UInt32 = 0, hasFrame = true
    /// The states have settled: look for problems.
    private var final = false

    init(_ m: CgMIR) { self.m = m }

    func check(_ moves: CgVec<CgMove>, slots: CgVec<UInt8>, reserved: UInt32, saved: UInt32, _ frames: CgFramePlacer) throws(CgError) {
        let nl = Int(cgSlotBase) + slots.count, nb = m.blocks.count
        resolver.prepare(slots: slots.count)
        problem = ""
        try frame(frames)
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
        final = false
        func run(_ b: Int) {
            state = inState[b]!
            let blk = m.blocks[b]
            hasFrame = !frames.isBare(Int32(b))
            unsaved = CgReg.calleeSaved & ~(hasFrame ? saved : 0)
            for i in Int(blk.first)..<Int(blk.first + blk.count) {
                gap(moves, at, 2 * i, i)
                if final { reads(i); if !hasFrame && touchesFrame(i) && problem == "" { problem = "the frame is used before it is made" } }
                writes(i, reserved)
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
                    // What still goes by the parameter's name is its value from
                    // the last time round, unless it is passed on as it is.
                    for a in stride(from: blk.argStart, to: blk.argStart + blk.argCount, by: 2) where m.edgeArgs[a] != m.edgeArgs[a + 1] {
                        for l in 0..<nl where given[l] == m.edgeArgs[a] { next[l] = -1 }
                    }
                    for l in 0..<nl { for a in stride(from: blk.argStart, to: blk.argStart + blk.argCount, by: 2) where isSame(given[l], m.edgeArgs[a + 1]) { if paramAt(m.edgeArgs[a], l) { next[l] = m.edgeArgs[a] } } }
                }
                if let old = inState[s] {
                    var merged = old, changed = false
                    for l in 0..<nl where old[l] >= 0 && !isSame(old[l], next[l]) { merged[l] = -1; changed = true }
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
            // The states went along the lists of successors; the code goes where the jumps say.
            let blk = m.blocks[b]
            for i in blk.first..<(blk.first + blk.count) where m.insts[i].op == .jmp || m.insts[i].op == .jcc {
                var isKnown = false
                for k in blk.succStart..<(blk.succStart + blk.succCount) where Int64(m.succs[k]) == m.insts[i].imm { isKnown = true }
                if !isKnown { throw CgError("checker: block \(b) jumps to \(m.insts[i].imm), which isn't one of its successors") }
            }
        }
    }

    /// The frame is made on every way to a block that isn't bare, once, and on none to one that is.
    private func frame(_ frames: CgFramePlacer) throws(CgError) {
        if frames.start == 0 { return }
        if !frames.isBare(0) || frames.isBare(frames.start) { throw CgError("checker: the function begins without a frame, and its frame's block with it") }
        for b in 0..<Int32(m.blocks.count) {
            let x = m.blocks[b]
            for k in x.succStart..<(x.succStart + x.succCount) {
                let s = m.succs[k]
                if s == frames.start ? !frames.isBare(b) : frames.isBare(b) != frames.isBare(s) { throw CgError("checker: block \(b) leads to \(s) with another frame") }
            }
        }
    }
    /// What the instruction does with the frame, in a block without one.
    private func touchesFrame(_ i: Int) -> Bool {
        let x = m.insts[i]
        switch x.op {
        case .call, .callR, .callM, .adjustSP, .alloca, .saveSP, .restoreSP, .machine, .yield, .coend: return true
        default: break
        }
        if x.memKind == .slot || x.memKind == .outArg { return true }
        for k in x.opStart..<(x.opStart + Int32(x.opCount)) where m.operands[k].loc >= cgSlotBase { return true }
        return false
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
            if final && !hasFrame && (s.src >= cgSlotBase || s.dst >= cgSlotBase || (s.kind == .remat && m.vregs[s.vreg].remat >= 0 && m.remats[m.vregs[s.vreg].remat].kind == .slot)) && problem == "" {
                problem = "a move uses the frame before it is made"
            }
            if s.kind != .save { written(s.dst, s.kind == .remat || s.kind == .restore ? s.vreg : state[Int(s.src)]) }
            if s.kind == .swap { written(s.src, state[Int(s.dst)]) }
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

    /// Location l gets value v. r13 may have self, which it came with.
    private func written(_ l: Int32, _ v: Int32) {
        if final && l < 32 && unsaved & (1 << UInt32(l)) != 0 && !(l == 13 && v == m.selfVReg && v >= 0) && problem == "" {
            problem = "\(name(l)) is written but not saved"
        }
    }

    /// The same value: also two constants that are equal.
    private func isSame(_ a: Int32, _ b: Int32) -> Bool {
        if a == b { return true }
        if a < 0 || b < 0 || m.vregs[a].remat < 0 || m.vregs[b].remat < 0 { return false }
        let x = m.remats[m.vregs[a].remat], y = m.remats[m.vregs[b].remat]
        return x.kind == y.kind && x.sym == y.sym && x.value == y.value && (x.size == y.size || !m.vregs[a].isSSE)
    }

    private func reads(_ i: Int) {
        let x = m.insts[i]
        for k in x.opStart..<(x.opStart + Int32(x.opCount)) {
            let o = m.operands[k]
            if o.cons.isDef { continue }
            if o.loc < 0 || Int(o.loc) >= state.count { problem = "operand \(k - x.opStart) (v\(o.vreg)) has no location"; return }
            if !isSame(state[Int(o.loc)], o.vreg) {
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
        if x.readsFlags && !(i > 0 && (m.insts[i - 1].readsFlags || setsFlags(i - 1))) { problem = "reads flags nobody set"; return }
    }
    private func setsFlags(_ i: Int) -> Bool {
        let x = m.insts[i]
        switch x.op {
        // A comparison with 0 that forward.swift took out
        case .head: return x.keepFlags && i > 0 && setsFlags(i - 1)
        case .shiftRI, .unary: return x.keepFlags
        case .cmpRR, .cmpRI, .cmpRM, .cmpMR, .cmpMI, .testRR, .testRI, .btRI, .ucomis, .ucomisM, .cmpxchg, .bitscan: return true
        case .aluRR, .aluRI, .aluRM, .aluSelf, .imulRR, .imulRM, .imulRI, .imulSelf, .mulWide, .call, .callR, .callM, .adjustSP: return x.keepFlags
        default: return false
        }
    }

    private func writes(_ i: Int, _ reserved: UInt32) {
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
        // (.entry only names what the caller left there.)
        if x.op != .entry { for k in s..<(s + n) where m.operands[k].cons.isDef && m.operands[k].loc >= 0 { written(m.operands[k].loc, m.operands[k].vreg) } }
        if x.op != .yield && x.clobbers & unsaved != 0 && problem == "" { problem = "clobbers a register that is not saved" }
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
