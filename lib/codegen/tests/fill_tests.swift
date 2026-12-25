// Loops that become fills (fills.swift), and loops that must stay loops. Each is run in the
// evaluator, as it was built, and as machine code; a fill that writes a byte too many or too
// few, or leaves another value behind, differs in the arena or in the result.

private typealias Build = (CgModule, CgFunction) throws(CgError) -> Void

func fillTests(_ t: Tests) {
    t.section("fills")
    /// `f` is (arena, count, value, double) -> i64. `fills`: how many of its loops become one.
    func check(_ name: String, fills: Int, traps: Int? = nil, noSSE: Bool = false, _ rounds: [(UInt64, UInt64)], _ build: Build) {
        for check in 0..<2 {
            var o = CgOptions(); o.check = true; o.inline = check == 1
            let m = CgModule(o), p = TProgram(m), f = CgFunction(m)
            var left = -1
            m.compiler.inspect = { f, mir, _ in
                if m.symbols[Int(f.symbol)].name != "f" { return }
                left = 0
                for i in 0..<mir.insts.count where mir.insts[i].op == .trapcc { left += 1 }
            }
            do throws(CgError) {
                f.begin(symbol: m.symbol("f"), sig: try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64)] + (noSSE ? [] : [CgParam(.f64)]), [.i64])))
                f.noSSE = noSSE
                try build(m, f)
                try m.compile(f); p.know(f)
            } catch { t.check(false, name, error.message); return }
            if let e = p.link() { t.check(false, "\(name): link", e); return }
            t.check(m.fills.count == fills, "\(name): fills", "\(m.fills.count), want \(fills)")
            if let n = traps { t.check(left == n, "\(name): traps", "\(left), want \(n)") }
            for (a, b) in rounds {
                let e = ttCompare(p, f.symbol, TInput(a: a, b: b, c: 1.5), arena: (0..<2048).map { UInt8(truncatingIfNeeded: $0 &* 7 | 1) })
                t.check(e == nil, "\(name): \(a), \(b)", e ?? "")
            }
        }
    }
    let i64 = CgType.i64
    let some: [(UInt64, UInt64)] = [(0, 0), (1, 0x1ff), (7, 0x8081_8283_8485_8687), (8, 3), (9, 0xfe), (64, 0xa5), (65, 1), (200, 0x1234_5678_9abc_def0)]
    let notNone: [(UInt64, UInt64)] = [(1, 0x1ff), (2, 77), (8, 0xfedc_ba98_7654_3210), (33, 0xfe), (100, 0x1234_5678_9abc_def0)]

    /// while i != n { store; i += 1 }: the test first. `body` stores for round i.
    func top(_ f: CgFunction, from: Int64 = 0, _ limit: Int32, _ cc: CgCC? = nil, by: Int64 = 1, after: ((Int32) -> Int32)? = nil, _ body: (Int32) throws(CgError) -> Void) throws(CgError) {
        let h = f.block(), b = f.block(), out = f.block(), i = f.param(h, i64)
        f.jump(h, [f.iconst(i64, from)])
        f.start(h); f.br(f.icmp(cc ?? .ne, i, limit), b, [], out, [])
        f.start(b); try body(i); f.jump(h, [f.bin(.add, i, f.iconst(i64, by))])
        f.start(out); f.ret([after?(i) ?? f.arg(1)])
    }
    /// The same with the test at the end, and one before the loop if `guarded`.
    func bottom(_ f: CgFunction, _ limit: Int32, guarded: Bool = true, _ cc: CgCC? = nil, _ body: (Int32) throws(CgError) -> Void) throws(CgError) {
        let h = f.block(), again = f.block(), out = f.block(), i = f.param(h, i64), zero = f.iconst(i64, 0)
        if guarded { let g = f.block(); f.br(f.icmp(.eq, limit, zero), out, [], g, []); f.start(g) }
        f.jump(h, [zero])
        f.start(h); try body(i)
        let next = f.bin(.add, i, f.iconst(i64, 1))
        f.br(f.icmp(cc ?? .ne, next, limit), again, [], out, [])
        f.start(again); f.jump(h, [next])
        f.start(out); f.ret([f.arg(2)])
    }

    // What becomes a fill
    for type in [CgType.i8, .i16, .i32, .i64] {
        check("a value of \(type.name)", fills: 1, traps: 0, some) { (_, f) throws(CgError) in
            let v = type == .i64 ? f.arg(2) : f.conv(.trunc, f.arg(2), to: type)
            try top(f, f.arg(1)) { (i) throws(CgError) in f.store(v, f.ptradd(f.arg(0), i, scale: Int64(type.size), 16)) }
        }
        check("a value of \(type.name), the test at the end", fills: 1, traps: 0, some) { (_, f) throws(CgError) in
            try bottom(f, f.arg(1)) { (i) throws(CgError) in f.store(type == .i64 ? f.arg(2) : f.conv(.trunc, f.arg(2), to: type), f.ptradd(f.arg(0), i, scale: Int64(type.size))) }
        }
        for count in [Int64(0), 1, 3, 8, 13, 100] {
            check("\(count) times \(type.name)", fills: 1, traps: 0, noSSE: true, [(1, 0x8877_6655_4433_2211)]) { (_, f) throws(CgError) in
                let v = type == .i64 ? f.arg(2) : f.conv(.trunc, f.arg(2), to: type)
                try top(f, f.iconst(i64, count)) { (i) throws(CgError) in f.store(v, f.ptradd(f.arg(0), i, scale: Int64(type.size), 8)) }
            }
        }
    }
    check("nothing says that there is a round", fills: 1, traps: 1, notNone) { (_, f) throws(CgError) in
        try bottom(f, f.arg(1), guarded: false) { (i) throws(CgError) in f.store(f.iconst(.i8, 9), f.ptradd(f.arg(0), i)) }
    }
    // RamDisk.readSectors: compared before it is counted up
    check("a sector, by the count before", fills: 1, traps: 0, [(0, 0)]) { (_, f) throws(CgError) in
        let h = f.block(), again = f.block(), out = f.block(), i = f.param(h, i64), at = f.param(h, i64), one = f.iconst(i64, 1)
        f.jump(h, [f.iconst(i64, 0), f.arg(0)])
        f.start(h); let next = f.bin(.add, i, one)
        f.store(f.iconst(.i8, 0), at)
        let p = f.ptradd(at, one)
        f.br(f.icmp(.eq, i, f.iconst(i64, 511)), out, [], again, [])
        f.start(again); f.jump(h, [next, p])
        f.start(out); f.ret([f.bin(.sub, p, f.arg(0))])
    }
    check("two ways in, with the same count or not", fills: 2, traps: 1, some) { (_, f) throws(CgError) in
        let one = f.iconst(i64, 1), x = f.block(), y = f.block(), h = f.block(), again = f.block(), mid = f.block(), g = f.block(), more = f.block(), out = f.block()
        let i = f.param(h, i64), at = f.param(h, i64), j = f.param(g, i64), p = f.param(g, i64)
        let isOdd = f.icmp(.ne, f.bin(.and, f.arg(2), one), f.iconst(i64, 0))
        f.br(isOdd, x, [], y, [])
        f.start(x); f.jump(h, [f.iconst(i64, 0), f.ptradd(f.arg(0), 100)])
        f.start(y); f.jump(h, [f.iconst(i64, 0), f.ptradd(f.arg(0), f.arg(1))])
        // 512 bytes: no check and no rest
        f.start(h); f.store(f.iconst(.i8, 0), at)
        f.br(f.icmp(.eq, i, f.iconst(i64, 511)), mid, [], again, [])
        f.start(again); f.jump(h, [f.bin(.add, i, one), f.ptradd(at, 1)])
        f.start(mid); f.br(isOdd, g, [f.iconst(i64, 40), f.arg(0)], more, [])
        f.start(more); f.jump(g, [f.arg(1), f.ptradd(f.arg(0), 1000)])
        f.start(g); f.store(f.iconst(.i8, 3), p)
        let next = f.bin(.add, j, one), b = f.block()
        f.br(f.icmp(.eq, next, f.iconst(i64, 300)), out, [], b, [])
        f.start(b); f.jump(g, [next, f.ptradd(p, 1)])
        f.start(out); f.ret([f.arg(1)])
    }
    check("a pointer that goes up", fills: 1, traps: 0, some) { (_, f) throws(CgError) in
        let h = f.block(), b = f.block(), out = f.block(), left = f.param(h, i64), at = f.param(h, i64)
        f.jump(h, [f.arg(1), f.ptradd(f.arg(0), 24)])
        f.start(h); f.br(f.icmp(.eq, left, f.iconst(i64, 0)), out, [], b, [])
        f.start(b); f.store(f.iconst(.i32, -2), at); f.jump(h, [f.bin(.sub, left, f.iconst(i64, 1)), f.ptradd(at, 4)])
        // Where it got to is the result
        f.start(out); f.ret([f.bin(.sub, f.bin(.add, f.bin(.sub, at, f.arg(0)), left), f.arg(1))])
    }
    check("the values after it, on the way out", fills: 1, traps: 1, some) { (_, f) throws(CgError) in
        let g = f.block(), h = f.block(), again = f.block(), out = f.block(), i = f.param(h, i64), at = f.param(h, i64), x = f.param(out, i64), y = f.param(out, i64), z = f.param(out, i64)
        let zero = f.iconst(i64, 0), one = f.iconst(i64, 1)
        f.br(f.icmp(.eq, f.arg(1), zero), out, [zero, one, zero], g, [])
        f.start(g); f.jump(h, [f.iconst(i64, 5), f.arg(0)])
        f.start(h); f.store(f.iconst(.i64, 0), at)
        let next = f.bin(.add, i, one), end = f.ptradd(at, 8)
        f.br(f.icmp(.eq, next, f.bin(.add, f.arg(1), f.iconst(i64, 5))), out, [i, next, f.bin(.sub, end, f.arg(0))], again, [])
        f.start(again); f.jump(h, [next, end])
        f.start(out); f.ret([f.bin(.add, f.bin(.mul, x, f.iconst(i64, 1 << 20)), f.bin(.add, f.bin(.mul, y, f.iconst(i64, 1 << 40)), z))])
    }
    for (cc, name) in [(CgCC.slt, "less"), (.ult, "less without a sign")] {
        check("as long as it is \(name)", fills: 1, traps: 0, some + [(1 << 63, 1), (~0, 7)].filter { _ in cc == .slt }) { (_, f) throws(CgError) in
            try top(f, from: 3, f.arg(1), cc, after: { $0 }) { (i) throws(CgError) in f.store(f.iconst(.i16, 0x0102), f.ptradd(f.arg(0), i, scale: 2)) }
        }
        check("as long as it is \(name), the test at the end", fills: 1, traps: 0, some) { (_, f) throws(CgError) in
            try bottom(f, f.arg(1), guarded: false, cc) { (i) throws(CgError) in f.store(f.iconst(.i8, 0x33), f.ptradd(f.arg(0), i)) }
        }
    }
    check("down, as long as it is more", fills: 1, traps: 0, some) { (_, f) throws(CgError) in
        let h = f.block(), b = f.block(), out = f.block(), k = f.param(h, i64), at = f.param(h, i64)
        f.jump(h, [f.arg(1), f.arg(0)])
        f.start(h); f.br(f.icmp(.sgt, k, f.iconst(i64, 5)), b, [], out, [])
        f.start(b); f.store(f.conv(.trunc, f.arg(2), to: .i16), at, 6); f.jump(h, [f.bin(.add, k, f.iconst(i64, -1)), f.ptradd(at, 2)])
        f.start(out); f.ret([k])
    }
    check("two loops, one after the other", fills: 2, traps: 0, some) { (_, f) throws(CgError) in
        let h = f.block(), b = f.block(), g = f.block(), c = f.block(), out = f.block(), i = f.param(h, i64), j = f.param(g, i64), n = f.iconst(i64, 300)
        f.jump(h, [f.iconst(i64, 0)])
        f.start(h); f.br(f.icmp(.eq, i, f.arg(1)), g, [i], b, [])
        f.start(b); f.store(f.iconst(.i8, 1), f.ptradd(f.arg(0), i)); f.jump(h, [f.bin(.add, i, f.iconst(i64, 1))])
        f.start(g); f.br(f.icmp(.eq, j, n), out, [], c, [])
        f.start(c); f.store(f.iconst(.i8, 2), f.ptradd(f.arg(0), j)); f.jump(g, [f.bin(.add, j, f.iconst(i64, 1))])
        f.start(out); f.ret([f.bin(.add, f.bin(.mul, i, n), j)])
    }
    check("a double, and a bool", fills: 2, traps: 0, some) { (_, f) throws(CgError) in
        let h = f.block(), b = f.block(), mid = f.block(), i = f.param(h, i64), flag = f.icmp(.ugt, f.arg(2), f.iconst(i64, 200))
        f.jump(h, [f.iconst(i64, 0)])
        f.start(h); f.br(f.icmp(.ne, i, f.iconst(i64, 40)), b, [], mid, [])
        f.start(b); f.store(f.arg(3), f.ptradd(f.arg(0), i, scale: 8)); f.jump(h, [f.bin(.add, i, f.iconst(i64, 1))])
        f.start(mid)
        try top(f, f.arg(1)) { (i) throws(CgError) in f.store(flag, f.ptradd(f.arg(0), i, 800)) }
    }
    check("fields that are the same bytes", fills: 1, traps: 1, some.filter { $0.0 < 80 }) { (_, f) throws(CgError) in
        try top(f, f.arg(1)) { (i) throws(CgError) in
            let p = f.ptradd(f.arg(0), f.bin(.mul, i, f.iconst(i64, 24)))
            f.store(f.iconst(i64, 0), p, 8); f.store(f.iconst(i64, 0), p); f.store(f.iconst(.i32, 0), p, 16); f.store(f.iconst(.i32, 0), p, 20)
        }
    }
    check("fields that repeat after 8 bytes, all of them written", fills: 1, traps: 0, some) { (_, f) throws(CgError) in
        try top(f, f.arg(1)) { (i) throws(CgError) in
            let p = f.ptradd(f.arg(0), i, scale: 8)
            f.store(f.iconst(.i32, 7), p); f.store(f.iconst(.i16, 0x102), p, 6); f.store(f.iconst(.i16, 3), p, 4)
        }
    }

    // What stays a loop
    func stays(_ name: String, _ rounds: [(UInt64, UInt64)]? = nil, _ build: Build) { check(name, fills: 0, rounds ?? some, build) }
    stays("a volatile store") { (_, f) throws(CgError) in
        try top(f, f.arg(1)) { (i) throws(CgError) in f.store(f.iconst(.i8, 0), f.ptradd(f.arg(0), i), volatile: true) }
    }
    stays("one of the stores is volatile") { (_, f) throws(CgError) in
        try top(f, f.arg(1)) { (i) throws(CgError) in let p = f.ptradd(f.arg(0), i, scale: 2); f.store(f.iconst(.i8, 0), p); f.store(f.iconst(.i8, 0), p, 1, volatile: true) }
    }
    stays("an atomic store") { (_, f) throws(CgError) in
        try top(f, f.arg(1)) { (i) throws(CgError) in f.atomicStore(f.iconst(.i8, 0), f.ptradd(f.arg(0), i), .monotonic) }
    }
    stays("a barrier") { (_, f) throws(CgError) in
        try top(f, f.arg(1)) { (i) throws(CgError) in f.store(f.iconst(.i8, 0), f.ptradd(f.arg(0), i)); f.barrier() }
    }
    stays("a load whose value is wanted", some.filter { $0.0 > 0 }) { (_, f) throws(CgError) in
        try top(f, f.arg(1)) { (i) throws(CgError) in f.store(f.load(.i8, f.arg(0), 5), f.ptradd(f.arg(0), i)) }
    }
    stays("a check in every round") { (_, f) throws(CgError) in
        try top(f, f.arg(1)) { (i) throws(CgError) in f.trapif(f.icmp(.uge, i, f.iconst(i64, 64))); f.store(f.iconst(.i8, 0), f.ptradd(f.arg(0), i)) }
    }
    stays("two ways out") { (_, f) throws(CgError) in
        let h = f.block(), b = f.block(), c = f.block(), out = f.block(), i = f.param(h, i64)
        f.jump(h, [f.iconst(i64, 0)])
        f.start(h); f.br(f.icmp(.eq, i, f.arg(1)), out, [], b, [])
        f.start(b); f.br(f.icmp(.eq, i, f.iconst(i64, 50)), out, [], c, [])
        f.start(c); f.store(f.iconst(.i8, 0), f.ptradd(f.arg(0), i)); f.jump(h, [f.bin(.add, i, f.iconst(i64, 1))])
        f.start(out); f.ret([i])
    }
    stays("another value every time") { (_, f) throws(CgError) in
        try top(f, f.arg(1)) { (i) throws(CgError) in f.store(f.conv(.trunc, i, to: .i8), f.ptradd(f.arg(0), i)) }
    }
    stays("two values in turns") { (_, f) throws(CgError) in
        let h = f.block(), b = f.block(), out = f.block(), i = f.param(h, i64), x = f.param(h, .i8), y = f.param(h, .i8)
        f.jump(h, [f.iconst(i64, 0), f.conv(.trunc, f.arg(2), to: .i8), f.iconst(.i8, 9)])
        f.start(h); f.br(f.icmp(.eq, i, f.arg(1)), out, [], b, [])
        f.start(b); f.store(x, f.ptradd(f.arg(0), i)); f.jump(h, [f.bin(.add, i, f.iconst(i64, 1)), y, x])
        f.start(out); f.ret([i])
    }
    stays("holes between the elements") { (_, f) throws(CgError) in
        try top(f, f.arg(1)) { (i) throws(CgError) in f.store(f.iconst(.i32, 0), f.ptradd(f.arg(0), i, scale: 8)) }
    }
    stays("bytes that don't repeat") { (_, f) throws(CgError) in
        try top(f, f.arg(1)) { (i) throws(CgError) in let p = f.ptradd(f.arg(0), i, scale: 8); f.store(f.iconst(.i32, 1), p); f.store(f.iconst(.i32, 0), p, 4); f.store(f.iconst(.i32, 2), p, 4) }
    }
    stays("elements on top of each other") { (_, f) throws(CgError) in
        try top(f, f.arg(1)) { (i) throws(CgError) in f.store(f.arg(2), f.ptradd(f.arg(0), i)) }
    }
    stays("the same place every time") { (_, f) throws(CgError) in
        try top(f, f.arg(1)) { (_) throws(CgError) in f.store(f.arg(2), f.arg(0)) }
    }
    stays("downwards") { (_, f) throws(CgError) in
        try top(f, f.arg(1)) { (i) throws(CgError) in f.store(f.iconst(.i8, 0), f.bin(.sub, f.ptradd(f.arg(0), 500), i)) }
    }
    stays("counting by 2", [(0, 0), (2, 0), (64, 0)]) { (_, f) throws(CgError) in
        try top(f, f.arg(1), by: 2) { (i) throws(CgError) in f.store(f.iconst(.i16, 0), f.ptradd(f.arg(0), i)) }
    }
    stays("a limit that moves", [(0, 0), (8, 0), (64, 0)]) { (_, f) throws(CgError) in
        try top(f, f.arg(1), .slt) { (i) throws(CgError) in f.store(f.iconst(i64, 100), f.ptradd(f.arg(0), i, scale: 8)); f.store(f.load(i64, f.arg(0)), f.arg(0), 1000) }
    }
    stays("some before the way out and some after it") { (_, f) throws(CgError) in
        let h = f.block(), b = f.block(), out = f.block(), i = f.param(h, i64)
        f.jump(h, [f.iconst(i64, 0)])
        f.start(h); let p = f.ptradd(f.arg(0), i, scale: 2)
        f.store(f.iconst(.i8, 0), p); f.br(f.icmp(.eq, i, f.arg(1)), out, [], b, [])
        f.start(b); f.store(f.iconst(.i8, 0), p, 1); f.jump(h, [f.bin(.add, i, f.iconst(i64, 1))])
        f.start(out); f.ret([i])
    }
    stays("something computed from the count that isn't a sum") { (_, f) throws(CgError) in
        try top(f, f.arg(1), after: { f.bin(.xor, $0, f.arg(2)) }) { (i) throws(CgError) in f.store(f.iconst(.i8, 0), f.ptradd(f.arg(0), f.bin(.xor, i, f.iconst(i64, 1)))) }
    }

    // Loops of all these kinds, by chance
    var seed: UInt64 = 0x9e37_79b9_7f4a_7c15, made = 0, wrong = 0
    func random(_ n: Int) -> Int {
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
        return Int(seed >> 33) % n
    }
    for k in 0..<600 {
        let isUp = random(4) > 0, isTop = random(2) == 0, isConstant = random(2) == 0, before = random(2) == 0
        let first = Int64(random(3) * random(20)), count = random(3) == 0 ? random(200) : random(24), rounds = isTop ? count : count + 1
        let step = [1, 2, 4, 8, 3, 12, 16, 24][random(8)], offset = Int64(random(20)), cc: CgCC = random(2) == 0 ? .ne : isUp ? (random(2) == 0 ? .slt : .ult) : .sgt
        // What a round stores: pieces from the first byte of the element to its last, sometimes with a hole
        var pieces: [(Int, CgType, UInt64?)] = [], at = 0
        let same = UInt64(random(3)) &* 0x0101_0101_0101_0101, hole = random(12) == 0
        while at < step {
            let fits = [CgType.i8, .i16, .i32, .i64].filter { at + $0.size <= step }, t = fits[random(3) == 0 ? random(fits.count) : fits.count - 1]
            if !(hole && at > 0) { pieces.append((at, t, t.size == step && random(2) == 0 ? nil : random(5) == 0 ? UInt64(random(1 << 20)) : same)) }
            at += t.size
        }
        let used = random(3), o = CgOptions(check: true), m = CgModule(o), p = TProgram(m), f = CgFunction(m)
        do throws(CgError) {
            f.begin(symbol: m.symbol("f"), sig: try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64), CgParam(.f64)], [.i64])))
            let h = f.block(), b = f.block(), out = f.block(), i = f.param(h, i64), q = f.param(h, i64), r = f.param(out, i64), one = f.iconst(i64, 1)
            // From `from` in `rounds` rounds to `limit`
            let from = first + (isUp ? 0 : Int64(rounds)), limit = isUp ? first + Int64(rounds) : first
            let n = isConstant ? f.iconst(i64, limit) : f.arg(1)
            f.jump(h, [f.iconst(i64, from), f.ptradd(f.arg(0), offset)])
            func body() {
                let v = f.arg(2)
                for (at, t, c) in pieces { f.store(c.map { f.iconst(t, Int64(bitPattern: $0 & CgOptimizer.mask(t))) } ?? (t == .i64 ? v : f.conv(.trunc, v, to: t)), q, Int64(at)) }
            }
            func next() -> (Int32, Int32) { (isUp ? f.bin(.add, i, one) : f.bin(.sub, i, one), f.ptradd(q, Int64(step))) }
            f.start(h)
            if isTop {
                let e = before ? next() : (-1, -1)
                f.br(f.icmp(cc, i, n), b, [], out, [used == 0 ? n : used == 1 ? i : q])
                f.start(b); body()
                let x = before ? e : next()
                f.jump(h, [x.0, x.1])
            } else {
                body()
                let x = next()
                f.br(f.icmp(cc, x.0, n), b, [], out, [used == 0 ? i : used == 1 ? x.0 : x.1])
                f.start(b); f.jump(h, [x.0, x.1])
            }
            f.start(out); f.ret([used == 2 ? f.bin(.sub, r, f.arg(0)) : r])
            try m.compile(f); p.know(f)
            if let e = p.link() { throw CgError(e) }
            let e = ttCompare(p, f.symbol, TInput(a: UInt64(bitPattern: limit), b: 0x8877_6655_4433_2211, c: 0), arena: (0..<5000).map { UInt8(truncatingIfNeeded: $0 &* 5 | 1) })
            made += m.fills.count
            if let e, wrong < 5 { wrong += 1; t.check(false, "random fill \(k)", e + "\n" + cgDump(f)) }
        } catch { t.check(false, "random fill \(k)", error.message) }
    }
    t.check(wrong == 0 && made > 300, "random fills", "\(made) of 600 loops became fills")
}
