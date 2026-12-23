// lib/asm: jumps to jumps (AsmEmitter.threadJumps). Once equal ends are merged, some blocks
// are nothing but their jump: whoever goes there can go on at once, and a condition that
// only steps over a jump can jump itself.

extension AsmEmitter {
    /// The jmp that stands where `l` is bound, or -1.
    private func jump(at l: Int32) -> Int32 {
        let x = labels[l]
        if x.raw < 0 || Int(x.branches) >= branches.count { return -1 }
        let b = branches[x.branches]
        return b.cc < 0 && b.raw == x.raw ? x.branches : -1
    }
    private func threaded(_ l: Int32) -> Int32 {
        var x = l
        for _ in 0..<16 {
            let j = jump(at: x)
            if j < 0 { return x }
            x = branches[j].target
        }
        return x
    }

    /// After mergeTails(), before finish().
    func threadJumps() {
        let n = branches.count
        if n == 0 { return }
        var isUsed = [Bool](repeating: false, count: n)
        func use(_ l: Int32) { let j = jump(at: l); if j >= 0 { isUsed[Int(j)] = true } }
        for i in 0..<n { let t = threaded(branches[i].target); branches[i].target = t }
        var t = 0
        while t < tables.count {
            let count = Int(tables[t + 1])
            for k in 0..<count { let l = threaded(tables[t + 2 + k]); tables[t + 2 + k] = l; use(l) }
            t += 2 + count
        }
        for i in 0..<n { use(branches[i].target) }
        for k in 0..<labelRefs.count { use(labelRefs[k].label) }
        for i in 0..<max(0, n - 1) {
            let b = branches[i], j = branches[i + 1]
            if b.raw != j.raw || j.cc >= 0 || isUsed[i + 1] || b.size == 0 { continue }
            if b.cc < 0 { branches[i + 1].size = 0; continue }          // nobody gets there
            let to = labels[b.target]
            if to.raw != b.raw || Int(to.branches) != i + 2 { continue }
            branches[i].cc = b.cc ^ 1; branches[i].target = j.target; branches[i + 1].size = 0
        }
    }
}
