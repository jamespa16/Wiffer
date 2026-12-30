// The allocator (and everything around it) on functions as big as the
// biggest real ones: time, memory and spills are printed, and time and
// memory are checked against generous limits, so that a quadratic pass fails.

private func shape(_ kind: Int, _ f: CgFunction, _ size: Int, _ rng: inout TestRandom, callee: (Int32, Int32)) {
    let arena = f.arg(0)
    switch kind {
    case 0:
        // One block, up to `keep` values alive at any time.
        var live: [Int32] = [f.arg(1), f.arg(2)]
        while f.insts.count < size {
            let a = live[rng.below(live.count)], b = live[rng.below(live.count)]
            let v = f.bin([.add, .xor, .mul, .sub][rng.below(4)], a, b)
            if live.count < 60 { live.append(v) } else { live[rng.below(60)] = v }
            if rng.below(12) == 0 { f.store(v, arena, Int64(rng.below(100) * 8)) }
        }
        f.ret([live.reduce(f.iconst(.i64, 0)) { f.bin(.add, $0, $1) }])
    case 1:
        // 300 values alive across the whole function and thousands of calls.
        var long: [Int32] = []
        for k in 0..<300 { long.append(f.load(.i64, arena, Int64(k * 8 % 1000))) }
        var x = f.arg(1)
        while f.insts.count < size {
            x = f.call(callee.0, callee.1, [x, long[rng.below(300)], long[rng.below(300)]])
            for _ in 0..<8 { x = f.bin(.xor, x, long[rng.below(300)]) }
        }
        f.ret([long.reduce(x) { f.bin(.add, $0, $1) }])
    case 2:
        // A chain of diamonds with block parameters, inside one loop.
        let head = f.block(), exit = f.block()
        let n = f.param(head, .i64), h0 = (0..<12).map { _ in f.param(head, .i64) }
        f.jump(head, [f.iconst(.i64, 0)] + (0..<12).map { k in f.load(.i64, arena, Int64(k * 8)) })
        f.start(head)
        var vals = h0
        while f.insts.count < size {
            let a = f.block(), b = f.block(cold: rng.below(10) == 0), j = f.block()
            let ps = (0..<4).map { _ in f.param(j, .i64) }
            f.br(f.icmp(.slt, vals[rng.below(12)], vals[rng.below(12)]), a, [], b, [])
            for s in [a, b] {
                f.start(s)
                var mine = vals
                for _ in 0..<6 { mine[rng.below(12)] = f.bin(rng.below(2) == 0 ? .add : .xor, mine[rng.below(12)], mine[rng.below(12)]) }
                f.jump(j, (0..<4).map { _ in mine[rng.below(12)] })
            }
            f.start(j)
            for p in ps { vals[rng.below(12)] = p }
        }
        let next = f.bin(.add, n, f.iconst(.i64, 1))
        f.br(f.icmp(.ult, next, f.iconst(.i64, 3)), head, [next] + vals, exit, [])
        f.start(exit)
        f.ret([vals.reduce(next) { f.bin(.add, $0, $1) }])
    case 3:
        // Switches with hundreds of cases, all meeting in blocks with
        // parameters, and values alive across everything.
        var vals = (0..<20).map { k in f.load(.i64, arena, Int64(k * 8)) }
        while f.insts.count < size {
            let j = f.block(), ps = (0..<8).map { _ in f.param(j, .i64) }
            var list: [(Int64, CgBlockID)] = []
            for c in 0..<300 { list.append((Int64(c * (rng.below(2) + 1)), f.block())) }
            var seen: [Int64: Bool] = [:]
            var used: [(Int64, CgBlockID)] = [], spare: [CgBlockID] = []
            for (c, b) in list { if seen[c] == nil { seen[c] = true; used.append((c, b)) } else { spare.append(b) } }
            let d = f.block()
            f.switch_(f.bin(.and, vals[rng.below(20)], f.iconst(.i64, 511)), used, default: d)
            for (_, b) in used { f.start(b); f.jump(j, (0..<8).map { _ in f.bin(.add, vals[rng.below(20)], vals[rng.below(20)]) }) }
            for b in spare { f.start(b); f.trap() }
            f.start(d); f.jump(j, (0..<8).map { _ in vals[rng.below(20)] })
            f.start(j)
            for p in ps { vals[rng.below(20)] = p }
        }
        f.ret([vals.reduce(f.arg(1)) { f.bin(.add, $0, $1) }])
    default:
        // What Swift code looks like: load, check, trap, call, error branch.
        var vals = (0..<6).map { k in f.load(.i64, arena, Int64(k * 8)) }
        let bad = f.block(cold: true)
        while f.insts.count < size {
            let i = vals[rng.below(vals.count)]
            f.trapif(f.icmp(.uge, f.bin(.and, i, f.iconst(.i64, 63)), f.iconst(.i64, 64)))
            let e = f.load(.i64, f.ptradd(arena, f.bin(.and, i, f.iconst(.i64, 63)), scale: 8))
            let (s, o) = f.checked(.saddo, f.bin(.and, e, f.iconst(.i64, 0xffff)), f.iconst(.i64, 1))
            f.trapif(o)
            vals[rng.below(6)] = s
            if rng.below(3) == 0 {
                let r = f.call(callee.0, callee.1, [s, vals[rng.below(6)], vals[rng.below(6)]]), ok = f.block()
                f.br(f.icmp(.eq, r, f.iconst(.i64, 0x7777_7777_7777)), bad, [], ok, [])
                f.start(ok)
                vals[rng.below(6)] = r
            }
        }
        f.ret([vals.reduce(f.arg(1)) { f.bin(.add, $0, $1) }])
        f.start(bad)
        f.ret([f.iconst(.i64, -1)])
    }
}

func scaleTests(_ t: Tests) {
    t.section("scale")
    let names = ["one block, 60 live", "300 long-lived values, calls", "3,000 diamonds in a loop", "300-way switches", "Swift-like"]
    let size = 100_000
    for kind in 0..<5 {
        var rng = TestRandom(seed: UInt64(kind + 9))
        let m = CgModule(), f = CgFunction(m), g = CgFunction(m), p = TProgram(m)
        do throws(CgError) {
            let sig = try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64), CgParam(.f64)], [.i64]))
            let sig3 = try m.signature(CgSignature(.swallow, [CgParam(.i64), CgParam(.i64), CgParam(.i64)], [.i64]))
            let h = m.symbol("helper", .internal), s = m.symbol("big")
            g.begin(symbol: h, sig: sig3)
            g.ret([g.bin(.add, g.bin(.xor, g.arg(0), g.arg(1)), g.arg(2))])
            try m.compile(g)
            p.know(g)
            f.begin(symbol: s, sig: sig)
            shape(kind, f, size, &rng, callee: (h, sig3))
            try cgVerify(f)
            let start = hostMillis()
            try m.compile(f)
            let ms = hostMillis() - start
            p.know(f)
            let x = m.stats
            print("codegen: scale: \(names[kind]): \(f.insts.count) IR, \(f.blocks.count) blocks -> \(x.codeBytes) bytes in \(ms) ms, \(m.compiler.bytesReserved >> 20) MB; \(x.virtualRegisters) vregs, \(x.segments) segments, \(x.spilledValues) spilled, \(x.reloads) reloads, \(x.rematerialised) rematerialised, frame \(x.frameBytes)")
            t.check(ms < 1500, "\(names[kind]): time", "\(ms) ms")
            t.check(m.compiler.bytesReserved < 256 << 20, "\(names[kind]): memory")
            // It must also be right.
            if let e = p.link() { t.check(false, names[kind], e); continue }
            let e = ttCompare(p, s, TInput(a: 5, b: 7, c: 1), arena: (0..<1024).map { UInt8(truncatingIfNeeded: $0 &* 37) })
            t.check(e == nil, "\(names[kind]): result", e ?? "")
        } catch { t.check(false, names[kind], error.message) }
    }
}
