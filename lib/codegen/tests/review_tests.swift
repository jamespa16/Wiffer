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
}
