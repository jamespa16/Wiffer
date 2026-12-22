// lib/asm: ends of blocks that are the same bytes are kept once (AsmEmitter.mergeTails).
//
// Who emits code marks where instructions begin (mark, bind) and where a block ends with a
// jump (endWithJump) or without a way on (end). Two ends that go to the same place
// are compared instruction by instruction, backwards; then the later one becomes a jump
// into the earlier one, or nothing at all if it was the whole block.

struct AsmMark {
    var raw: Int32, branches: Int32
    /// The label that is bound here, or -1.
    var label: Int32 = -1
    /// Nothing falls in from the instruction before.
    var isAfterEnd = false
    var isLabel: Bool { label >= 0 }
}
struct AsmEnd {
    /// The mark at which it ends, before the final jump.
    var mark: Int32
    /// Where it goes; -1: its last instruction leaves the function.
    var target: Int32
    /// Its jump, -1 if there is none.
    var branch: Int32
    /// The jump is to what comes next, so it costs nothing.
    var isFree: Bool
    var next: Int32 = -1
}
private struct AsmCut {
    var from: AsmMark, to: AsmMark
    /// The old jump (-1: none) and where to go instead; -1: no jump is needed.
    var branch: Int32, target: Int32
}

extension AsmEmitter {
    private func isSame(_ a: Int32, _ b: Int32, _ n: Int32) -> Bool {
        for k in 0..<n where code[a + k] != code[b + k] { return false }
        // What is filled in later
        func first(_ at: Int32) -> Int {
            var lo = 0, hi = relocs.count
            while lo < hi { let mid = (lo + hi) / 2; if relocs[mid].offset < at { lo = mid + 1 } else { hi = mid } }
            return lo
        }
        var i = first(a), j = first(b)
        while true {
            let x = i < relocs.count && relocs[i].offset < a + n, y = j < relocs.count && relocs[j].offset < b + n
            if x != y { return false }
            if !x { return true }
            let p = relocs[i], q = relocs[j]
            if p.offset - a != q.offset - b || p.type != q.type || p.symbol != q.symbol || p.addend != q.addend { return false }
            i += 1; j += 1
        }
    }
    /// How many marks back two ends are the same, for each of them.
    private func common(_ x: AsmEnd, _ y: AsmEnd) -> (Int32, Int32) {
        var a = x.mark, b = y.mark, best = (a, b)
        while true {
            // Several marks at one place
            while a > 0 && !marks[a].isLabel && marks[a - 1].raw == marks[a].raw && marks[a - 1].branches == marks[a].branches { a -= 1 }
            while b > 0 && !marks[b].isLabel && marks[b - 1].raw == marks[b].raw && marks[b - 1].branches == marks[b].branches { b -= 1 }
            best = (a, b)
            if a == 0 || b == 0 || marks[a].isLabel || marks[b].isLabel { break }
            let p = marks[a - 1], q = marks[b - 1], n = marks[a].raw - p.raw
            if p.branches != marks[a].branches || q.branches != marks[b].branches || n != marks[b].raw - q.raw || !isSame(p.raw, q.raw, n) { break }
            a -= 1; b -= 1
        }
        return best
    }

    /// Before finish().
    func mergeTails() {
        if ends.count < 2 { return }
        var heads = [Int32](repeating: -1, count: 256), cuts: [AsmCut] = []
        func bucket(_ e: AsmEnd) -> Int {
            // The last instruction, without what is filled in: its first byte, and the target.
            var m = e.mark
            while m > 0 && marks[m].raw == marks[e.mark].raw && !marks[m].isLabel { m -= 1 }
            let first = marks[m].raw < marks[e.mark].raw ? Int32(code[marks[m].raw]) : 0
            return Int((first &* 31 &+ e.target) & 255)
        }
        func keep(_ i: Int32) { let h = bucket(ends[i]); ends[i].next = heads[h]; heads[h] = i }
        for i in 0..<Int32(ends.count) where ends[i].isFree { keep(i) }
        for i in 0..<Int32(ends.count) where !ends[i].isFree {
            let e = ends[i], to = marks[e.mark]
            var j = heads[bucket(e)], steps = 0, best: (Int32, Int32) = (e.mark, -1)
            while j >= 0 && steps < 40 {
                if ends[j].target == e.target {
                    let (a, b) = common(e, ends[j])
                    if marks[a].raw < marks[best.0].raw { best = (a, b) }
                }
                j = ends[j].next; steps += 1
            }
            if best.1 < 0 { keep(i); continue }
            let from = marks[best.0]
            // The labels of the block, if that is where it begins
            var first = best.0, isGone = false
            while first >= 0 && marks[first].isLabel && marks[first].raw == from.raw && marks[first].branches == from.branches {
                if marks[first].isAfterEnd { isGone = true }
                first -= 1
            }
            if to.raw - from.raw < (e.branch >= 0 || isGone ? 1 : 6) { keep(i); continue }
            let there = Label(raw: marks[best.1].raw, branches: marks[best.1].branches), l = newLabel()
            labels[l] = there
            while first < best.0 { first += 1; labels[marks[first].label] = there }
            cuts.append(AsmCut(from: from, to: to, branch: e.branch, target: isGone ? -1 : l))
        }
        if !cuts.isEmpty { apply(&cuts) }
    }

    private func apply(_ cuts: inout [AsmCut]) {
        cuts.sort { $0.from.raw != $1.from.raw ? $0.from.raw < $1.from.raw : $0.from.branches < $1.from.branches }
        // Everything has a place: bytes before it and branches before it. Two cuts are never
        // at the same place: each removes something.
        var bytes: [Int32] = [0], jumps: [Int32] = [0]          // moved by, before cut k
        for c in cuts {
            bytes.append(bytes[bytes.count - 1] + c.to.raw - c.from.raw)
            jumps.append(jumps[jumps.count - 1] + (c.branch >= 0 ? 1 : 0) - (c.target >= 0 ? 1 : 0))
        }
        /// How many cuts are before a place.
        func before(_ raw: Int32, _ branches: Int32) -> Int {
            var lo = 0, hi = cuts.count
            while lo < hi {
                let mid = (lo + hi) / 2, c = cuts[mid]
                if raw > c.from.raw || (raw == c.from.raw && branches > c.from.branches) { lo = mid + 1 } else { hi = mid }
            }
            return lo
        }
        func moved(_ l: Label) -> Label { let k = before(l.raw, l.branches); return Label(raw: l.raw - bytes[k], branches: l.branches - jumps[k]) }
        for k in 0..<labels.count where labels[k].raw >= 0 { labels[k] = moved(labels[k]) }
        for k in 0..<labelRefs.count {
            let l = moved(Label(raw: labelRefs[k].raw, branches: labelRefs[k].branches))
            labelRefs[k].raw = l.raw; labelRefs[k].branches = l.branches
        }
        // Branches: the new one of a cut comes where the cut begins, its old one goes.
        var list: [Branch] = [], next = 0
        for i in 0...Int32(branches.count) {
            var dropped = false
            while next < cuts.count && cuts[next].from.branches == i {
                let c = cuts[next]
                if c.target >= 0 { list.append(Branch(raw: c.from.raw - bytes[next], target: c.target, cc: -1, size: 2, growth: 0)) }
                if c.branch >= 0 { dropped = true }
                next += 1
            }
            if Int(i) == branches.count || dropped { continue }
            var b = branches[i]
            // It is after the cuts that end before it.
            b.raw -= bytes[next]
            list.append(b)
        }
        branches.removeAll()
        for b in list { branches.append(b) }
        var n = 0, k = 0, at = 0
        while at < code.count {
            if k < cuts.count && at == Int(cuts[k].from.raw) { at = Int(cuts[k].to.raw); k += 1; continue }
            code[n] = code[at]; n += 1; at += 1
        }
        code.truncate(n)
        var kept = 0, c = 0
        for i in 0..<relocs.count {
            let r = relocs[i]
            while c < cuts.count && cuts[c].to.raw <= r.offset { c += 1 }
            if c < cuts.count && r.offset >= cuts[c].from.raw { continue }
            relocs[kept] = AsmEmitReloc(offset: r.offset - bytes[c], type: r.type, symbol: r.symbol, addend: r.addend)
            relocBranches[kept] = relocBranches[i] - jumps[c]
            kept += 1
        }
        relocs.truncate(kept); relocBranches.truncate(kept)
    }
}
