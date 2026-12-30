// lib/codegen: what a review of the optimizer found, each as a small function that goes
// through the evaluator and the machine code.


func reviewTests(_ t: Tests) {
    t.section("review")
    func check(_ name: String, _ inputs: [(UInt64, UInt64)], _ build: (CgModule, CgFunction) throws(CgError) -> Void) {
        let m = CgModule(CgOptions(check: true)), p = TProgram(m), f = CgFunction(m)
        do throws(CgError) {
            let sig = try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64), CgParam(.f64)], [.i64]))
            let entry = m.symbol("chain")
            f.begin(symbol: entry, sig: sig)
            try build(m, f)
            try cgVerify(f)
            p.know(f)
            let g = try CgOptimizer(m).run(f), dump = cgDump(g)
            try m.compile(f)
            if let e = p.link() { t.check(false, name, e); return }
            for (a, b) in inputs {
                let e = ttCompare(p, entry, TInput(a: a, b: b, c: 0), arena: [UInt8](repeating: 1, count: 64))
                t.check(e == nil, "\(name) (\(a), \(b))", (e ?? "") + "\n" + dump)
            }
        } catch { t.check(false, name, error.message) }
    }
    // A loop with two ways in, one of them cut by a constant in the same round.
    for v in 0..<4 {
        check("loop with two entries \(v)", [(0, 3), (2, 9), (7, 1)]) { _, f in
            let e2 = f.block(), h = f.block(), body = f.block(), n = f.param(body, .i64), out = f.block(), hp = f.param(h, .i64)
            let c = f.icmp(.eq, f.iconst(.i64, 1), f.iconst(.i64, v & 1 == 0 ? 1 : 2))
            if v & 1 == 0 { f.br(c, body, [f.iconst(.i64, 0)], e2, []) } else { f.br(c, e2, [], body, [f.iconst(.i64, 0)]) }
            f.start(e2); f.store(f.arg(1), f.arg(0), 8); f.jump(h, [f.arg(1)])
            f.start(h); f.store(hp, f.arg(0), 16); f.jump(body, [f.bin(.add, hp, f.iconst(.i64, 1))])
            f.start(body)
            f.store(n, f.arg(0), 24)
            let more = f.icmp(.ult, n, f.arg(2))
            if v & 2 == 0 { f.br(more, h, [n], out, []) } else { f.br(f.icmp(.uge, n, f.arg(2)), out, [], h, [n]) }
            f.start(out); f.ret([n])
        }
    }
    // A chain of comparisons that is also entered in the middle, where less is known.
    var inputs: [(UInt64, UInt64)] = []
    for a in 0..<7 { for b in 3..<8 { inputs.append((UInt64(a), UInt64(b))) } }
    for v in 0..<2 {
        check("chain with a second way in \(v)", inputs) { _, f in
            let x = f.arg(1), w = f.arg(2)
            let b = f.block(), other = f.block(), end = f.block(), r = f.param(end, .i64), no = f.block()
            var c: [CgBlockID] = []
            for _ in 0..<6 { c.append(f.block()) }
            f.br(f.icmp(.eq, w, f.iconst(.i64, 5)), b, [], other, [])
            f.start(b); f.store(w, f.arg(0), 8); f.br(f.icmp(.eq, x, f.iconst(.i64, 0)), end, [w], c[0], [])
            f.start(other); f.store(x, f.arg(0), 16); f.br(f.icmp(.eq, w, f.iconst(.i64, 6)), no, [], c[v], [])
            for k in 0..<6 {
                f.start(c[k])
                f.br(f.icmp(.eq, x, f.iconst(.i64, Int64(k + 1))), end, [w], k == 5 ? no : c[k + 1], [])
            }
            f.start(end); f.ret([f.bin(.add, r, f.iconst(.i64, 100))])
            f.start(no); f.ret([f.iconst(.i64, 1)])
        }
    }
    // A pointer that may be a slot's address, and a load from that slot between two stores.
    check("stores through a pointer to a slot", [(0, 0), (1, 0)]) { _, f in
        let s = f.slotaddr(f.slot(size: 16, align: 8))
        f.store(f.iconst(.i64, 99), s); f.store(f.iconst(.i64, 98), s, 8)
        let a = f.block(), b = f.block(), end = f.block(), p = f.param(end, .i64)
        f.br(f.icmp(.eq, f.arg(1), f.iconst(.i64, 0)), a, [], b, [])
        f.start(a); f.store(f.arg(1), f.arg(0), 32); f.jump(end, [s])
        f.start(b); f.store(f.arg(1), f.arg(0), 40); f.jump(end, [f.arg(0)])
        f.start(end)
        f.store(f.iconst(.i32, 1), p)
        let x = f.load(.i32, s)
        f.store(f.iconst(.i32, 0), p, 4)
        f.ret([f.conv(.zext, x, to: .i64)])
    }
    // The same with a place in the slot that isn't known, whose address goes nowhere.
    check("stores to an unknown place in a slot", [(0, 0), (1, 0)]) { _, f in
        let s = f.slotaddr(f.slot(size: 32, align: 8))
        for k in 0..<4 { f.store(f.iconst(.i64, 99), s, Int64(8 * k)) }
        let p = f.ptradd(s, f.bin(.and, f.arg(1), f.iconst(.i64, 1)), scale: 8)
        f.store(f.iconst(.i32, 1), p)
        let x = f.load(.i32, s)
        f.store(f.iconst(.i32, 0), p, 4)
        f.ret([f.conv(.zext, x, to: .i64)])
    }
    // More sums away from the slot than anybody follows.
    for n in [10, 20, 40, 80] {
        check("an address \(n) sums away from its slot", [(0, 0), (1, 0)]) { _, f in
            let s = f.slotaddr(f.slot(size: 16, align: 8))
            f.store(f.arg(2), s); f.store(f.arg(2), s, 8)
            var p = s
            for k in 0..<n { p = f.appendInst(CgInst(op: .lea, type: .i64, aux: 1, a: p, b: -1, imm: k & 1 == 0 ? 8 : -8), 1, .i64) }
            f.store(f.iconst(.i32, 1), p)
            let x = f.load(.i32, s)
            f.store(f.iconst(.i32, 0), p, 4)
            f.ret([f.conv(.zext, x, to: .i64)])
        }
    }
    // Two zeros in one register, from two ways: the store merger's and the function's own.
    check("equal constants where two ways meet", [(0, 3), (1, 3)]) { _, f in
        let a = f.block(), b = f.block(), j = f.block(), z = f.vzero()
        f.br(f.icmp(.eq, f.arg(1), f.iconst(.i64, 0)), a, [], b, [])
        f.start(a); f.store(f.iconst(.i64, 0), f.arg(0), 16); f.store(f.iconst(.i64, 0), f.arg(0), 24); f.jump(j)
        // (Another kind of zero, so that instruction selection names the first one twice.)
        f.start(b); f.store(f.bin(.fadd, f.arg(3), f.fconst(0.0)), f.arg(0), 48); f.store(z, f.arg(0), 32); f.jump(j)
        f.start(j); f.store(z, f.arg(0)); f.ret([f.arg(2)])
    }
    // Returns that differ in the carry flag have one epilogue: with both, no more than its size and a jump go.
    var sizes: [Int] = []
    for merge in [false, true] {
        var o = CgOptions(check: true)
        o.mergeTails = merge
        let m = CgModule(o), f = CgFunction(m)
        do throws(CgError) {
            let other = try m.signature(CgSignature(.swallow, [CgParam(.i64)], [.i64])), callee = m.symbol("other")
            f.begin(symbol: m.symbol("throws"), sig: try m.signature(CgSignature(.swallow, (0..<5).map { _ in CgParam(.i64) }, [.i64], canThrow: true)))
            var sum = f.arg(0)
            for k in 0..<3 { sum = f.bin(.add, f.call(callee, other, [sum]), f.bin(.mul, f.bin(.xor, f.arg(1), f.arg(3)), f.bin(.add, f.bin(.xor, f.arg(2), f.arg(4)), f.iconst(.i64, Int64(k))))) }
            let bad = f.block(cold: true), good = f.block()
            f.br(f.icmp(.eq, sum, f.arg(1)), bad, [], good, [])
            f.start(bad); f.store(sum, f.arg(1)); f.ret([f.arg(2)], threw: f.iconst(.i1, 1))
            f.start(good); f.ret([sum], threw: f.iconst(.i1, 0))
            try m.compile(f)
            sizes.append(m.stats.codeBytes)
        } catch { t.check(false, "one epilogue", error.message) }
    }
    t.check(sizes.count == 2 && sizes[1] + 4 <= sizes[0], "one epilogue", sizes.map { String($0) }.joined(separator: " "))
    // Every way into such a loop is cut: it goes, and the call in it is reported as gone.
    let m = CgModule(CgOptions(check: true)), f = CgFunction(m)
    do throws(CgError) {
        let sig = try m.signature(CgSignature(.c, [CgParam(.i64)], [.i64])), gone = m.symbol("gone")
        f.begin(symbol: m.symbol("cut"), sig: sig)
        let a = f.block(), b = f.block(), ap = f.param(a, .i64), bp = f.param(b, .i64), other = f.block(), out = f.block(), no = f.iconst(.i64, 1)
        f.br(f.icmp(.eq, no, f.iconst(.i64, 2)), a, [f.arg(0)], other, [])
        f.start(other); f.br(f.icmp(.eq, no, f.iconst(.i64, 3)), b, [f.arg(0)], out, [])
        f.start(a); f.jump(b, [f.call(gone, sig, [ap])])
        f.start(b); f.jump(a, [f.bin(.add, bp, f.iconst(.i64, 1))])
        f.start(out); f.ret([f.arg(0)])
        try cgVerify(f)
        let g = try m.optimizer.run(f)
        try cgVerify(g)
        var calls = 0
        for k in 0..<g.insts.count where g.insts[k].op == .call { calls += 1 }
        t.check(calls == 0, "a loop with two entries that are cut", cgDump(g))
        t.check(m.unreached.contains { $0.to == gone }, "and its call is in the list")
    } catch { t.check(false, "a loop with two entries that are cut", error.message) }
}
