// lib/codegen: register allocation, a linear scan over split live ranges.
//
// - Liveness is found per register, by walking backwards from each use to
//   the definition; the work is the number of blocks a value is live in.
// - A value's live range is cut at its holes into contiguous segments, and
//   each segment is allocated by itself. So at most one segment occupies a
//   register at any point, there is no "inactive" set, and the scan is
//   linear. Moves at block edges connect the segments.
// - Values are in SSA form, so a spilled value is stored once, right after
//   its definition; taking its register away later costs nothing, and
//   coming back is one load. Constants have no slot: their "home" is the
//   instruction that makes them again.
// - When no register is free, the segment whose next use is furthest away
//   loses (the current one included). Registers that calls and fixed
//   operands take are known in advance per register, as sorted lists.
//
// The result: `loc` in every operand, and `moves`, parallel within each gap.
//
// The blocks on the way out of a loop stand among the loop's own, and cut the values that only
// the loop wants in pieces. A piece without a use keeps its register if that costs nothing
// (`stay`); else the back edge would load what is still there, every time round.
//
// Open: nothing here knows about loops. A loop's parameter is defined every time round, so if
// it loses its register anywhere, also after the loop, its store runs every time; and the next
// use that is furthest away says nothing of how often it comes. Counting the next time round as
// near and what comes after the loop as far was tried: js runs as many instructions as before
// (within 0.003% on json, regex, richards and strings). What moving stores and loads out of
// their loops could save there is at most 0.3 to 2.7%, most of it in long loops (`execute`).

struct CgMove {
    /// The gap: 2 * instruction, + 1 for the one after it.
    var gap: Int32
    /// A location, or -1: make constant `vreg` again.
    var src: Int32
    var dst: Int32
    var vreg: Int32
}

private struct CgSeg {
    var vreg: Int32
    var start: Int32, end: Int32
    /// A register, or -1: the value is only in its home.
    var reg: Int32 = -1
    /// Uses in this segment, and how far the scan has read them.
    var useLo: Int32, useHi: Int32, useCur: Int32
    var next: Int32 = -1
}

private struct CgUse {
    var pos: Int32
    /// Operand index; -1 - k for edge argument k; Int32.min for a hold.
    var op: Int32
    var kind: UInt8
}
private let useMust: UInt8 = 0, useAnyK: UInt8 = 1, useGapK: UInt8 = 2, useHold: UInt8 = 3

private struct CgBusy { var start: Int32, end: Int32, owner: Int32 }

private let never = Int32.max

/// Sort `idx` by `key(idx)`, stable, 11 bits at a time.
func cgRadixSort(_ idx: CgVec<Int32>, _ tmp: CgVec<Int32>, _ counts: CgVec<Int32>, maxKey: Int32, _ key: (Int32) -> Int32) {
    var shift: Int32 = 0
    while shift == 0 || (shift < 32 && maxKey >> shift != 0) {
        counts.fill(0, 2049)
        for i in 0..<idx.count { counts[Int((key(idx[i]) >> shift) & 2047) + 1] += 1 }
        for i in 1..<2049 { counts[i] += counts[i - 1] }
        tmp.fill(0, idx.count)
        for i in 0..<idx.count {
            let k = Int((key(idx[i]) >> shift) & 2047)
            tmp[counts[k]] = idx[i]
            counts[k] += 1
        }
        for i in 0..<idx.count { idx[i] = tmp[i] }
        shift += 11
    }
}

final class CgAllocator {
    private let m: CgMIR
    let moves = CgVec<CgMove>()
    /// Slot sizes in 8-byte units, and callee-saved registers to save.
    let slotSizes = CgVec<UInt8>()
    private(set) var usedCalleeSaved: UInt32 = 0
    private(set) var segmentCount = 0, spilled = 0, reloads = 0, remats = 0

    private let uses = CgVec<CgUse>(capacity: 2048)
    private let useStart = CgVec<Int32>()
    private let defPos = CgVec<Int32>(), defOp = CgVec<Int32>()
    private let blockOf = CgVec<Int32>()
    private let want = CgVec<Int32>(), origin = CgVec<Int32>(), lastReg = CgVec<Int32>()
    private let segs = CgVec<CgSeg>(capacity: 1024)
    private let firstSeg = CgVec<Int32>(), slotOf = CgVec<Int32>()
    private var busy: [CgVec<CgBusy>] = []
    private var cursor = [Int32](repeating: 0, count: 32)
    private let queue = CgVec<Int32>(), heap = CgVec<Int32>()
    private var regSeg = [Int32](repeating: -1, count: 32)
    private let stamp = CgVec<Int32>(), liveTo = CgVec<Int32>(), work = CgVec<Int32>(), list = CgVec<Int32>()
    private let tmp = CgVec<Int32>(), counts = CgVec<Int32>()
    private let slotHeap = CgVec<Int32>(), slotEnd = CgVec<Int32>()
    private var allowed: UInt32 = 0
    private var failed = false

    init(_ m: CgMIR) {
        self.m = m
        for _ in 0..<32 { busy.append(CgVec<CgBusy>()) }
    }

    func run(noSSE: Bool, framePointer: Bool) throws(CgError) {
        allowed = CgReg.allGPR | (noSSE ? 0 : CgReg.allXMM)
        if framePointer { allowed &= ~(1 << 5) }
        moves.removeAll(); slotSizes.removeAll(); segs.removeAll(); queue.removeAll(); heap.removeAll()
        usedCalleeSaved = 0
        spilled = 0; reloads = 0; remats = 0; failed = false
        collect()
        hints()
        buildSegments()
        scan()
        if failed { throw CgError("register allocation: an instruction needs more registers than there are") }
        assignSlots()
        rewrite()
        connect()
        if failed { throw CgError("register allocation: a definition without a register") }
        segmentCount = segs.count
        cgSortMoves()
    }

    /// Where a block parameter lives when its block starts, or -1.
    func parameterLocation(_ p: Int32) -> Int32 {
        let f = firstSeg[p]
        if f < 0 { return -1 }
        return segs[f].reg >= 0 ? segs[f].reg : slotOf[p] >= 0 ? cgSlotBase + slotOf[p] : -1
    }
    /// Its spill slot, or -1.
    func slot(of v: Int32) -> Int32 { slotOf[v] >= 0 ? cgSlotBase + slotOf[v] : -1 }
    var bytesReserved: Int {
        var n = uses.bytesReserved + useStart.bytesReserved + defPos.bytesReserved + defOp.bytesReserved + blockOf.bytesReserved
        n += want.bytesReserved + origin.bytesReserved + lastReg.bytesReserved + segs.bytesReserved + firstSeg.bytesReserved
        n += slotOf.bytesReserved + queue.bytesReserved + heap.bytesReserved + stamp.bytesReserved + liveTo.bytesReserved
        n += work.bytesReserved + list.bytesReserved + tmp.bytesReserved + counts.bytesReserved + moves.bytesReserved
        for b in busy { n += b.bytesReserved }
        return n
    }

    private func blockStart(_ b: Int32) -> Int32 { m.blocks[b].first * 4 }
    private func blockEnd(_ b: Int32) -> Int32 { (m.blocks[b].first + m.blocks[b].count) * 4 }

    // MARK: Uses, definitions, busy registers

    private func collect() {
        let nv = m.vregs.count
        useStart.fill(0, nv + 1)
        defPos.fill(-1, nv); defOp.fill(-1, nv)
        for r in 0..<32 { busy[r].removeAll() }
        for k in 0..<m.operands.count {
            let o = m.operands[k]
            if !o.cons.isDef { useStart[o.vreg] += o.cons.isLate ? 2 : 1 }
        }
        for k in stride(from: 1, to: m.edgeArgs.count, by: 2) { useStart[m.edgeArgs[k]] += 1 }
        var total: Int32 = 0
        for v in 0...nv { let c = useStart[v]; useStart[v] = total; total += c }
        uses.fill(CgUse(pos: 0, op: 0, kind: 0), Int(total))
        let at = tmp
        at.removeAll()
        at.append(useStart.base, nv)
        func add(_ v: Int32, _ u: CgUse) { uses[at[v]] = u; at[v] += 1 }

        blockOf.fill(0, m.insts.count)
        for b in 0..<m.blocks.count {
            let blk = m.blocks[b]
            for p in m.paramStart[b]..<m.paramStart[b + 1] { defPos[m.params[p]] = blk.first * 4 }
            for i in blk.first..<(blk.first + blk.count) {
                blockOf[i] = Int32(b)
                let x = m.insts[i], pos = i * 4
                var late = false
                for k in x.opStart..<(x.opStart + Int32(x.opCount)) where m.operands[k].cons.isLate { late = true }
                let from = late ? pos + 1 : pos + 2
                for k in x.opStart..<(x.opStart + Int32(x.opCount)) {
                    let o = m.operands[k], v = o.vreg
                    let remat = m.vregs[v].remat >= 0
                    switch o.cons {
                    case .use: add(v, CgUse(pos: pos + 1, op: k, kind: useMust))
                    case .useAny: add(v, CgUse(pos: pos + 1, op: k, kind: remat ? useMust : useAnyK))
                    case .useLate, .useAnyLate:
                        add(v, CgUse(pos: pos + 1, op: k, kind: remat || o.cons == .useLate ? useMust : useAnyK))
                        add(v, CgUse(pos: pos + 2, op: Int32.min, kind: useHold))
                    case .useFixed:
                        add(v, CgUse(pos: pos, op: k, kind: useGapK))
                        busy[Int(o.reg)].append(CgBusy(start: pos + 1, end: pos + 2, owner: v))
                        if CgReg.calleeSaved & (1 << UInt32(o.reg)) != 0 && v != m.selfVReg { usedCalleeSaved |= 1 << UInt32(o.reg) }
                    case .useGap: add(v, CgUse(pos: pos, op: k, kind: useGapK))
                    case .def: defPos[v] = pos + 2; defOp[v] = k
                    case .defEarly, .defReuse: defPos[v] = pos + 1; defOp[v] = k
                    case .defFixed, .defFixedEarly: defPos[v] = pos + 3; defOp[v] = k
                    }
                }
                for k in x.opStart..<(x.opStart + Int32(x.opCount)) {
                    let o = m.operands[k]
                    if o.cons == .defFixed || o.cons == .defFixedEarly {
                        busy[Int(o.reg)].append(CgBusy(start: o.cons == .defFixed ? from : pos + 1, end: pos + 3, owner: -1))
                        // The entry's registers are the caller's, not ours to use up.
                        if x.op != .entry { usedCalleeSaved |= CgReg.calleeSaved & (1 << UInt32(o.reg)) }
                    }
                }
                var c = x.clobbers & allowed
                if x.op != .yield { usedCalleeSaved |= c & CgReg.calleeSaved }
                while c != 0 {
                    let r = c.trailingZeroBitCount
                    c &= c - 1
                    busy[r].append(CgBusy(start: from, end: pos + 3, owner: -1))
                }
            }
            // Arguments for the successor's parameters are read at the jump.
            let jump = (blk.first + blk.count - 1) * 4
            for a in stride(from: blk.argStart, to: blk.argStart + blk.argCount, by: 2) {
                add(m.edgeArgs[a + 1], CgUse(pos: jump, op: -1 - a, kind: useGapK))
            }
        }
    }

    /// Where values want to be: `want` looks forward (the fixed register or
    /// block parameter it ends up in), `origin` back (what it is made from).
    private func hints() {
        let nv = m.vregs.count
        want.fill(-1, nv); origin.fill(-1, nv); lastReg.fill(-1, nv)
        for b in stride(from: m.blocks.count - 1, through: 0, by: -1) {
            let blk = m.blocks[b]
            for a in stride(from: blk.argStart, to: blk.argStart + blk.argCount, by: 2) {
                let p = m.edgeArgs[a], v = m.edgeArgs[a + 1]
                if want[v] < 0 { want[v] = want[p] >= 0 && want[p] < 32 ? want[p] : 64 + p }
                if origin[p] < 0 || blk.depth < 1 { origin[p] = 64 + v }
            }
            for i in stride(from: blk.first + blk.count - 1, through: blk.first, by: -1) {
                let x = m.insts[i]
                for k in x.opStart..<(x.opStart + Int32(x.opCount)) {
                    let o = m.operands[k]
                    switch o.cons {
                    case .useFixed: if want[o.vreg] < 0 { want[o.vreg] = Int32(o.reg) }
                    case .defFixed, .defFixedEarly: origin[o.vreg] = Int32(o.reg)
                    case .useGap:
                        let d = m.operands[k - 1].vreg
                        origin[d] = 64 + o.vreg
                        if want[o.vreg] < 0 { want[o.vreg] = want[d] >= 0 ? want[d] : -1 }
                    case .useAny where x.op == .copy || x.op == .movzx:
                        let d = m.operands[k - 1].vreg
                        origin[d] = 64 + o.vreg
                        if want[o.vreg] < 0 { want[o.vreg] = want[d] }
                    default: break
                    }
                }
            }
        }
    }

    // MARK: Segments

    private func newSeg(_ v: Int32, _ start: Int32, _ end: Int32, _ lo: Int32, _ hi: Int32) -> Int32 {
        segs.append(CgSeg(vreg: v, start: start, end: end, useLo: lo, useHi: hi, useCur: lo))
        return Int32(segs.count - 1)
    }

    private func buildSegments() {
        let nv = m.vregs.count
        firstSeg.fill(-1, nv)
        stamp.fill(-1, m.blocks.count)
        liveTo.fill(0, m.blocks.count)
        for v in 0..<Int32(nv) {
            let lo = useStart[v], hi = useStart[v + 1]
            if m.vregs[v].remat >= 0 { constantSegments(v, lo, hi); continue }
            let d = defPos[v]
            if d < 0 { continue }
            if lo == hi {
                let e = d & 3 == 0 ? d + 1 : (d | 3) + (d & 3 == 3 ? 1 : 0)
                firstSeg[v] = newSeg(v, d, e, lo, hi)
                queue.append(firstSeg[v])
                continue
            }
            let db = blockOf[d >> 2]
            list.removeAll(); work.removeAll()
            for k in lo..<hi {
                let u = uses[k], b = blockOf[u.pos >> 2], e = u.pos + 1
                if stamp[b] == v { if liveTo[b] < e { liveTo[b] = e }; continue }
                stamp[b] = v; liveTo[b] = e; list.append(b)
                if b != db { let x = m.blocks[b]; for p in x.predStart..<(x.predStart + x.predCount) { work.append(m.preds[p]) } }
            }
            while work.count > 0 {
                let b = work[work.count - 1]
                work.removeLast()
                let e = blockEnd(b)
                if stamp[b] == v { liveTo[b] = e; continue }
                stamp[b] = v; liveTo[b] = e; list.append(b)
                if b != db { let x = m.blocks[b]; for p in x.predStart..<(x.predStart + x.predCount) { work.append(m.preds[p]) } }
            }
            sortBlocks()
            // Join blocks that follow each other without a gap.
            var last: Int32 = -1, u = lo
            var k = 0
            while k < list.count {
                let b = list[k]
                let s = b == db ? d : blockStart(b)
                var e = liveTo[b]
                k += 1
                while k < list.count && e == blockStart(list[k]) && list[k] != db { e = liveTo[list[k]]; k += 1 }
                let from = u
                while u < hi && uses[u].pos < e { u += 1 }
                let g = newSeg(v, s, e, from, u)
                if last < 0 { firstSeg[v] = g } else { segs[last].next = g }
                last = g
                queue.append(g)
            }
        }
    }

    private func sortBlocks() {
        let n = list.count
        if n < 24 {
            let p = list.base
            for i in 1..<max(1, n) {
                let x = p[i]
                var j = i
                while j > 0 && p[j - 1] > x { p[j] = p[j - 1]; j -= 1 }
                p[j] = x
            }
        } else { cgRadixSort(list, tmp, counts, maxKey: Int32(m.blocks.count)) { $0 } }
    }

    /// A constant is only given registers between nearby uses in one block.
    private func constantSegments(_ v: Int32, _ lo: Int32, _ hi: Int32) {
        var last: Int32 = -1, k = lo
        while k < hi {
            if uses[k].kind != useMust { k += 1; continue }
            let from = k, start = uses[k].pos, b = blockOf[start >> 2]
            var end = start + 1, to = k + 1
            k += 1
            while k < hi, uses[k].pos - end < 96, blockOf[uses[k].pos >> 2] == b {
                if uses[k].kind != useGapK { end = uses[k].pos + 1; to = k + 1 }
                k += 1
            }
            let g = newSeg(v, start, end, from, to)
            if last < 0 { firstSeg[v] = g } else { segs[last].next = g }
            last = g
            queue.append(g)
            k = max(k, to)
        }
    }

    // MARK: The scan

    private func push(_ g: Int32) {
        heap.append(g)
        var i = heap.count - 1
        let s = segs[g].start
        while i > 0 {
            let p = (i - 1) / 2
            if segs[heap[p]].start <= s { break }
            heap[i] = heap[p]
            i = p
        }
        heap[i] = g
    }
    private func pop() -> Int32 {
        let top = heap[0], x = heap[heap.count - 1]
        heap.removeLast()
        let n = heap.count
        if n > 0 {
            let s = segs[x].start
            var i = 0
            while true {
                var c = 2 * i + 1
                if c >= n { break }
                if c + 1 < n && segs[heap[c + 1]].start < segs[heap[c]].start { c += 1 }
                if segs[heap[c]].start >= s { break }
                heap[i] = heap[c]
                i = c
            }
            heap[i] = x
        }
        return top
    }

    /// Whether the value must be in a register where `g` starts.
    private func definedIn(_ g: CgSeg) -> Bool {
        if g.start != defPos[g.vreg] || m.vregs[g.vreg].remat >= 0 { return false }
        let k = defOp[g.vreg]
        if k < 0 { return false }
        let c = m.operands[k].cons
        return c != .defFixed && c != .defFixedEarly
    }
    private func firstMust(_ i: Int32) -> Int32 {
        let g = segs[i]
        if definedIn(g) { return g.start }
        var k = g.useCur
        while k < g.useHi { if uses[k].kind == useMust && uses[k].pos >= g.start { return uses[k].pos }; k += 1 }
        return never
    }
    /// The first use at or after `s`; the end if there is none, since the
    /// value being live there means some later block wants it.
    private func nextUse(_ i: Int32, _ s: Int32) -> Int32 {
        var g = segs[i]
        if s == g.start && definedIn(g) { return s }
        while g.useCur < g.useHi && uses[g.useCur].pos < s { g.useCur += 1 }
        segs[i].useCur = g.useCur
        return g.useCur < g.useHi ? uses[g.useCur].pos : g.end
    }
    private func hasUse(_ i: Int32, from s: Int32) -> Bool {
        let g = segs[i]
        var k = g.useCur
        while k < g.useHi { if uses[k].pos >= s { return true }; k += 1 }
        return false
    }
    private func usedAt(_ i: Int32, _ pos: Int32) -> Bool {
        let g = segs[i]
        var k = g.useCur
        while k < g.useHi && uses[k].pos <= pos { if uses[k].pos == pos { return true }; k += 1 }
        return false
    }
    /// When register `r` is next taken by a fixed operand or clobber (not
    /// one of `v` itself), at or after `s`.
    private func nextBusy(_ r: Int, _ s: Int32, _ v: Int32) -> Int32 {
        let b = busy[r]
        var c = Int(cursor[r])
        while c < b.count && b[c].end <= s { c += 1 }
        cursor[r] = Int32(c)
        while c < b.count && b[c].owner == v && v >= 0 { c += 1 }
        return c < b.count ? max(b[c].start, s) : never
    }

    /// Cut segment `i` at `p`; the new second part.
    private func split(_ i: Int32, at p: Int32) -> Int32 {
        var g = segs[i]
        var k = g.useCur
        while k > g.useLo && uses[k - 1].pos >= p { k -= 1 }
        while k < g.useHi && uses[k].pos < p { k += 1 }
        let n = newSeg(g.vreg, p, g.end, k, g.useHi)
        segs[n].next = g.next
        g.next = n; g.end = p; g.useHi = k
        if g.useCur > k { g.useCur = k }
        segs[i] = g
        return n
    }
    /// Leave `i` without a register until it must have one.
    private func sendHome(_ i: Int32) {
        segs[i].reg = -1
        let u = firstMust(i)
        if u == never { return }
        if u <= segs[i].start { failed = true; return }
        push(split(i, at: u))
    }

    private func assign(_ i: Int32, _ r: Int) {
        segs[i].reg = Int32(r)
        regSeg[r] = i
        let v = segs[i].vreg
        lastReg[v] = Int32(r)
        // self in r13 is where our caller left it.
        if CgReg.calleeSaved & (1 << UInt32(r)) != 0 && !(v == m.selfVReg && r == CgReg.r13) { usedCalleeSaved |= 1 << UInt32(r) }
    }

    /// `i` has register `r`, which something else takes at `f`.
    private func cut(_ i: Int32, at f: Int32) {
        let g = segs[i]
        if f >= g.end { return }
        if f & 3 == 2 {
            // Taken in the middle of an instruction: move away before it,
            // unless the instruction itself reads the value.
            let e = f - 1
            if e > g.start && !usedAt(i, e) { push(split(i, at: e)); return }
            sendHome(split(i, at: f))
            return
        }
        let rest = split(i, at: f)
        if firstMust(rest) == never { segs[rest].reg = -1 } else { push(rest) }
    }

    private func evict(_ r: Int, _ s: Int32) {
        let a = regSeg[r]
        regSeg[r] = -1
        if segs[a].start == s { sendHome(a); return }
        sendHome(split(a, at: s))
    }

    private func preferred(_ v: Int32) -> (Int32, Int32) {
        func resolve(_ h: Int32) -> Int32 { h >= 64 ? lastReg[h - 64] : h }
        return (resolve(want[v]), lastReg[v] >= 0 ? lastReg[v] : resolve(origin[v]))
    }

    private static let gprOrder: [Int8] = [0, 1, 2, 6, 7, 8, 9, 10, 11, 3, 5, 14, 15, 12, 13]
    private static let xmmOrder: [Int8] = [16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31]

    private func scan() {
        for r in 0..<32 { regSeg[r] = -1; cursor[r] = 0 }
        let maxPos = Int32(m.insts.count) * 4 + 4
        cgRadixSort(queue, tmp, counts, maxKey: maxPos) { segs.base[Int($0)].start }
        var q = 0
        let gprs = CgAllocator.gprOrder, xmms = CgAllocator.xmmOrder
        while q < queue.count || heap.count > 0 {
            let c: Int32
            if heap.count > 0 && (q >= queue.count || segs[heap[0]].start <= segs[queue[q]].start) { c = pop() }
            else { c = queue[q]; q += 1 }
            allocate(c, m.vregs[segs[c].vreg].isSSE ? xmms : gprs)
            if failed { return }
        }
    }

    private func allocate(_ c: Int32, _ order: [Int8]) {
        let g = segs[c], s = g.start, e = g.end, v = g.vreg
        let must = firstMust(c)
        // Nothing here wants it: no register, or the one it is in.
        if must == never && !hasUse(c, from: s) { segs[c].reg = -1; stay(c, order); return }

        let (h1, h2) = preferred(v)
        var best = -1, bestFree = s, chosen = -1, rank = 100
        var victim = -1, victimUse = s, victimBusy = s
        for k in 0..<order.count {
            let r = Int(order[k])
            if allowed & (1 << UInt32(r)) == 0 { continue }
            var a = regSeg[r]
            if a >= 0 && segs[a].end <= s { regSeg[r] = -1; a = -1 }
            let b = nextBusy(r, s, v)
            if b <= s { continue }
            if a >= 0 {
                var u = nextUse(a, s)
                if u <= s { continue }
                if m.vregs[segs[a].vreg].remat >= 0 { u += 32 }     // cheap to make again
                // Prefer a register that is free for long enough.
                if u > victimUse || (u == victimUse && b > victimBusy) { victim = r; victimUse = u; victimBusy = b }
                continue
            }
            if b >= e {
                // Free for the whole segment: hints first, then registers
                // already paid for, in order.
                var q = k + 10
                if Int32(r) == h1 { q = 0 } else if Int32(r) == h2 { q = 1 }
                else if CgReg.calleeSaved & (1 << UInt32(r)) != 0 && usedCalleeSaved & (1 << UInt32(r)) == 0 { q += 40 }
                if q < rank { rank = q; chosen = r }
            }
            if b > bestFree || (b == bestFree && Int32(r) == h1) { best = r; bestFree = b }
        }
        if chosen >= 0 { assign(c, chosen); return }
        if must == never { segs[c].reg = -1; return }

        if best >= 0 && bestFree > must {
            // Free for a while. Better to evict if the victim's next use is
            // after ours, and its register stays free.
            if victim >= 0 && victimBusy >= e && victimUse > max(nextUseAfter(c, bestFree), bestFree) {
                evict(victim, s)
                assign(c, victim)
                return
            }
            assign(c, best)
            cut(c, at: bestFree)
            return
        }
        if victim >= 0 && victimUse > must && victimBusy > must {
            evict(victim, s)
            assign(c, victim)
            cut(c, at: victimBusy)
            return
        }
        if must > s { sendHome(c); return }
        // Needed right now: any register that can be taken.
        if best >= 0 { assign(c, best); cut(c, at: bestFree); return }
        failed = true
    }
    /// `c` has no use, but the value may come in a register and be wanted in one again behind it.
    /// It stays there if that is free all along; a block's parameter may have any that is. No
    /// register is saved in the prologue for this.
    private func stay(_ c: Int32, _ order: [Int8]) {
        let g = segs[c], v = g.vreg, isNew = g.start == defPos[v]
        let (h1, h2) = preferred(v)
        var chosen = -1, rank = 100
        for k in 0..<order.count {
            let r = Int(order[k]), bit = UInt32(1) << UInt32(r)
            if !isNew && Int32(r) != lastReg[v] { continue }
            if allowed & bit == 0 || (CgReg.calleeSaved & bit != 0 && usedCalleeSaved & bit == 0) { continue }
            if regSeg[r] >= 0 && segs[regSeg[r]].end > g.start { continue }
            if nextBusy(r, g.start, v) < g.end { continue }
            let q = Int32(r) == h2 ? 0 : Int32(r) == h1 ? 1 : k + 10
            if q < rank { rank = q; chosen = r }
        }
        if chosen >= 0 { assign(c, chosen) }
    }
    private func nextUseAfter(_ i: Int32, _ s: Int32) -> Int32 {
        let g = segs[i]
        var k = g.useCur
        while k < g.useHi { if uses[k].pos >= s { return uses[k].pos }; k += 1 }
        return g.end
    }

    // MARK: Slots

    /// One slot per spilled value, shared by values that are never live at
    /// the same time. Live ranges have holes (cold blocks are far away from
    /// the code they belong to), so a free slot is checked range by range;
    /// only a few are tried, and very ragged ranges count as whole ones.
    private func assignSlots() {
        let nv = m.vregs.count
        slotOf.fill(-1, nv)
        list.removeAll()
        for v in 0..<Int32(nv) where m.vregs[v].remat < 0 {
            var g = firstSeg[v]
            while g >= 0 { if segs[g].reg < 0 && (segs[g].useLo < segs[g].useHi || needsHome(g)) { list.append(v); break }; g = segs[g].next }
        }
        if list.count == 0 { return }
        spilled = list.count
        cgRadixSort(list, tmp, counts, maxKey: Int32(m.insts.count) * 4 + 4) { defPos[$0] }
        // Slots in use now, as a heap by when; and what each will still be
        // used for, in order.
        slotEnd.removeAll(); slotHeap.removeAll()
        var taken: [[(start: Int32, end: Int32)]] = []
        var free8: [Int32] = [], free16: [Int32] = []
        var need: [(start: Int32, end: Int32)] = []
        func before(_ a: Int32, _ b: Int32) -> Bool { slotEnd[a] < slotEnd[b] }
        func fits(_ s: Int32) -> Bool {
            let have = taken[Int(s)]
            var i = 0, k = 0
            while i < have.count && k < need.count {
                if have[i].end <= need[k].start { i += 1 } else if need[k].end <= have[i].start { k += 1 } else { return false }
            }
            return true
        }
        for i in 0..<list.count {
            let v = list[i], now = defPos[v]
            while slotHeap.count > 0 && slotEnd[slotHeap[0]] <= now {
                let x = slotHeap[0], l = slotHeap[slotHeap.count - 1]
                slotHeap.removeLast()
                var j = 0
                while slotHeap.count > 0 {
                    var ch = 2 * j + 1
                    if ch >= slotHeap.count { slotHeap[j] = l; break }
                    if ch + 1 < slotHeap.count && before(slotHeap[ch + 1], slotHeap[ch]) { ch += 1 }
                    if !before(slotHeap[ch], l) { slotHeap[j] = l; break }
                    slotHeap[j] = slotHeap[ch]
                    j = ch
                }
                if slotSizes[x] == 1 { free8.append(x) } else { free16.append(x) }
            }
            need.removeAll(keepingCapacity: true)
            var g = firstSeg[v]
            while g >= 0 {
                let x = segs[g]
                if let l = need.last, l.end == x.start || need.count >= 24 { need[need.count - 1].end = x.end }
                else { need.append((x.start, x.end)) }
                g = x.next
            }
            let big = m.vregs[v].type == .v128
            var slot: Int32 = -1, tries = 0
            var k = (big ? free16.count : free8.count) - 1
            while k >= 0 && tries < 12 {
                let s = big ? free16[k] : free8[k]
                taken[Int(s)].removeAll { $0.end <= now }
                if taken[Int(s)].count < 64 && fits(s) {
                    slot = s
                    if big { free16.swapAt(k, free16.count - 1); free16.removeLast() } else { free8.swapAt(k, free8.count - 1); free8.removeLast() }
                    break
                }
                k -= 1; tries += 1
            }
            if slot < 0 { slot = Int32(slotSizes.count); slotSizes.append(big ? 2 : 1); slotEnd.append(0); taken.append([]) }
            // Merge the new ranges into the slot's, both in order.
            var merged: [(start: Int32, end: Int32)] = []
            let have = taken[Int(slot)]
            merged.reserveCapacity(have.count + need.count)
            var a = 0, b = 0
            while a < have.count || b < need.count {
                if b == need.count || (a < have.count && have[a].start < need[b].start) { merged.append(have[a]); a += 1 } else { merged.append(need[b]); b += 1 }
            }
            taken[Int(slot)] = merged
            slotEnd[slot] = need[0].end
            slotOf[v] = slot
            slotHeap.append(slot)
            var j = slotHeap.count - 1
            while j > 0 && before(slotHeap[j], slotHeap[(j - 1) / 2]) {
                let p = (j - 1) / 2, t = slotHeap[j]
                slotHeap[j] = slotHeap[p]; slotHeap[p] = t
                j = p
            }
        }
    }
    /// A segment without uses still needs the slot if the value goes on.
    private func needsHome(_ g: Int32) -> Bool {
        let x = segs[g]
        return x.next >= 0 || x.end > x.start + 1
    }

    // MARK: Results

    private func move(_ gap: Int32, _ src: Int32, _ dst: Int32, _ v: Int32) {
        if src == dst { return }
        if src < 0 { remats += 1 } else if src >= cgSlotBase && dst < cgSlotBase { reloads += 1 }
        moves.append(CgMove(gap: gap, src: src, dst: dst, vreg: v))
    }
    private func home(_ v: Int32) -> Int32 { m.vregs[v].remat >= 0 ? -1 : cgSlotBase + slotOf[v] }

    /// Fill in every operand, and make the moves that belong to operands and
    /// to splits inside blocks.
    private func rewrite() {
        for v in 0..<Int32(m.vregs.count) {
            let lo = useStart[v], hi = useStart[v + 1]
            let first = firstSeg[v], d = defOp[v], h = home(v)
            if d >= 0 {
                let r = segs[first].reg, i = defPos[v] >> 2, c = m.operands[d].cons
                if c == .defFixed || c == .defFixedEarly {
                    let fixed = Int32(m.operands[d].reg)
                    m.operands[d].loc = fixed
                    if r >= 0 { move(i * 2 + 1, fixed, r, v) }
                    if slotOf[v] >= 0 { move(i * 2 + 1, fixed, h, v) }
                } else {
                    if r < 0 { failed = true; return }
                    m.operands[d].loc = r
                    if slotOf[v] >= 0 { move(i * 2 + 1, r, h, v) }
                }
            } else if first >= 0 && m.vregs[v].remat < 0 && slotOf[v] >= 0 && segs[first].reg >= 0 {
                move((defPos[v] >> 2) * 2 + 1, segs[first].reg, h, v)      // a block parameter
            }
            // Splits.
            var g = first, prev: Int32 = -1
            while g >= 0 {
                let x = segs[g]
                if x.reg >= 0 && x.start != defPos[v] && !(x.start & 3 == 0) {
                    let from = prev >= 0 && segs[prev].end == x.start && segs[prev].reg >= 0 ? segs[prev].reg : h
                    move((x.start >> 2) * 2 + (x.start & 3 == 3 ? 1 : 0), from, x.reg, v)
                }
                prev = g
                g = x.next
            }
            // Uses.
            g = first
            for k in lo..<hi {
                let u = uses[k]
                if u.op == Int32.min { continue }
                while g >= 0 && segs[g].end <= u.pos { g = segs[g].next }
                let r = g >= 0 && segs[g].start <= u.pos ? segs[g].reg : -1
                let loc = r >= 0 ? r : h
                if u.kind != useGapK { m.operands[u.op].loc = loc; continue }
                if u.op >= 0 {
                    let o = m.operands[u.op]
                    let to = o.cons == .useFixed ? Int32(o.reg) : segs[firstSeg[m.operands[u.op - 1].vreg]].reg
                    m.operands[u.op].loc = to
                    move((u.pos >> 2) * 2, loc, to, v)
                } else {
                    let p = m.edgeArgs[-1 - u.op], f = firstSeg[p]
                    if f < 0 || (segs[f].reg < 0 && slotOf[p] < 0) { continue }
                    move((u.pos >> 2) * 2, loc, segs[f].reg >= 0 ? segs[f].reg : cgSlotBase + slotOf[p], v)
                }
            }
        }
    }

    /// Moves on block edges, for values whose segments live in different places.
    private func connect() {
        for v in 0..<Int32(m.vregs.count) where m.vregs[v].remat < 0 {
            let first = firstSeg[v]
            if first < 0 || segs[first].next < 0 { continue }
            list.removeAll()
            var g = first, same = true
            while g >= 0 { list.append(g); if segs[g].reg != segs[first].reg { same = false }; g = segs[g].next }
            if same { continue }
            for k in 0..<list.count {
                let x = segs[list[k]]
                if x.reg < 0 { continue }
                // Blocks starting inside this segment, where the value comes in.
                var b = blockOf[min(Int(x.start >> 2), m.insts.count - 1)]
                if blockStart(b) < x.start { b += 1 }
                while b < Int32(m.blocks.count) && blockStart(b) < x.end {
                    if blockStart(b) != defPos[v] {
                        let blk = m.blocks[b]
                        for p in blk.predStart..<(blk.predStart + blk.predCount) {
                            let q = m.preds[p], at = blockEnd(q) - 1
                            var lo = 0, hi = list.count - 1
                            while lo < hi { let mid = (lo + hi + 1) / 2; if segs[list[mid]].start <= at { lo = mid } else { hi = mid - 1 } }
                            let r = segs[list[lo]].reg
                            if r == x.reg { continue }
                            // Before the jump if that is q's only way out, else here.
                            let gap = m.blocks[q].succCount == 1 ? (blockEnd(q) / 4 - 1) * 2 : blk.first * 2
                            move(gap, r >= 0 ? r : home(v), x.reg, v)
                        }
                    }
                    b += 1
                }
            }
        }
    }

    private func cgSortMoves() {
        list.removeAll()
        for i in 0..<moves.count { list.append(Int32(i)) }
        if list.count < 2 { return }
        cgRadixSort(list, tmp, counts, maxKey: Int32(m.insts.count) * 2 + 2) { moves.base[Int($0)].gap }
        let sorted = CgVec<CgMove>(capacity: moves.count)
        for i in 0..<list.count { sorted.append(moves[list[i]]) }
        moves.removeAll()
        moves.append(sorted.base, sorted.count)
    }
}
