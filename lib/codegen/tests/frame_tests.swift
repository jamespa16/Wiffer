// Functions whose frame is made late (frame.swift), and some whose frame must be made at the
// entry. The machine model checks that rsp and the callee-saved registers come back.

func frameTests(_ t: Tests) {
    t.section("frames made late")
    let i64 = CgType.i64
    /// `f` is (arena, a, b, double) -> i64; `g` is (arena, x) -> i64 and writes to the arena.
    func check(_ name: String, late: Int, copied: Int = 0, _ build: (CgModule, TProgram, CgFunction, Int32, Int32) throws(CgError) -> Void) {
        var o = CgOptions(); o.check = true
        let m = CgModule(o), p = TProgram(m), g = CgFunction(m), f = CgFunction(m)
        do throws(CgError) {
            // It writes all that is the callee's to write.
            let two = try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64)], [.i64]))
            g.begin(symbol: m.symbol("g"), sig: two)
            var x: [Int32] = [], sum = g.arg(1)
            for k in 0..<12 { x.append(g.load(i64, g.arg(0), Int64(8 * k))) }
            for v in x { sum = g.bin(.xor, g.bin(.mul, sum, g.iconst(i64, 7)), v) }
            g.store(sum, g.arg(0)); g.ret([sum])
            try m.compile(g); p.know(g)
            let before = m.stats
            f.begin(symbol: m.symbol("f"), sig: try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64), CgParam(.f64)], [.i64])))
            try build(m, p, f, g.symbol, two)
            try m.compile(f); p.know(f)
            t.check(m.stats.lateFrames - before.lateFrames == late, "\(name): late", "\(m.stats.lateFrames - before.lateFrames), want \(late)")
            t.check(m.stats.copiedReturns - before.copiedReturns == copied, "\(name): returns written twice", "\(m.stats.copiedReturns - before.copiedReturns), want \(copied)")
        } catch { t.check(false, name, error.message); return }
        if let e = p.link() { t.check(false, "\(name): link", e); return }
        for (a, b) in [(0, 0), (0, 5), (1, 0), (1, 1), (2, 9), (5, 3), (40, 41)] as [(UInt64, UInt64)] {
            let e = ttCompare(p, f.symbol, TInput(a: a, b: b, c: 0), arena: (0..<128).map { UInt8(truncatingIfNeeded: $0 &* 11 | 1) })
            t.check(e == nil, "\(name): \(a), \(b)", e ?? "")
        }
    }
    func iszero(_ f: CgFunction, _ v: Int32) -> Int32 { f.icmp(.eq, v, f.iconst(i64, 0)) }

    // swift_release: a call on one way, and both to the same return
    check("a call that is rare", late: 1, copied: 1) { (m, p, f, g, two) throws(CgError) in
        let slow = f.block(), out = f.block(), r = f.param(out, i64)
        f.br(iszero(f, f.arg(1)), out, [f.arg(2)], slow, [])
        f.start(slow); f.jump(out, [f.bin(.add, f.call(g, two, [f.arg(0), f.arg(2)]), f.arg(1))])
        f.start(out); f.ret([r])
    }
    // Values live over the calls, so registers to save; and the way out is one of its own.
    check("registers to save", late: 1) { (m, p, f, g, two) throws(CgError) in
        let slow = f.block(), out = f.block()
        f.br(iszero(f, f.arg(1)), out, [], slow, [])
        f.start(slow)
        let x = f.call(g, two, [f.arg(0), f.arg(2)]), y = f.call(g, two, [f.arg(0), f.arg(1)])
        f.ret([f.bin(.add, f.bin(.mul, x, f.arg(1)), f.bin(.sub, y, f.arg(2)))])
        f.start(out); f.ret([f.bin(.xor, f.load(i64, f.arg(0)), f.arg(2))])
    }
    // The frame isn't made in every round.
    check("a call in a loop", late: 1, copied: 1) { (m, p, f, g, two) throws(CgError) in
        let first = f.block(), h = f.block(), again = f.block(), out = f.block(), r = f.param(out, i64), i = f.param(h, i64), s = f.param(h, i64)
        f.br(iszero(f, f.arg(1)), out, [f.arg(2)], first, [])
        f.start(first); f.jump(h, [f.arg(1), f.arg(2)])
        f.start(h)
        let x = f.call(g, two, [f.arg(0), s]), n = f.bin(.sub, i, f.iconst(i64, 1))
        f.br(iszero(f, n), out, [x], again, [])
        f.start(again); f.jump(h, [n, x])
        f.start(out); f.ret([r])
    }
    // A loop from the entry on, with the call in it: at the entry.
    check("a call in the only loop", late: 0) { (m, p, f, g, two) throws(CgError) in
        let h = f.block(), slow = f.block(), next = f.block(), out = f.block(), i = f.param(h, i64), s = f.param(h, i64), s2 = f.param(next, i64)
        f.jump(h, [f.arg(1), f.arg(2)])
        f.start(h); f.br(iszero(f, f.bin(.and, i, f.iconst(i64, 3))), slow, [], next, [s])
        f.start(slow); f.jump(next, [f.call(g, two, [f.arg(0), s])])
        f.start(next); f.br(iszero(f, i), out, [], h, [f.bin(.sub, i, f.iconst(i64, 1)), f.bin(.add, s2, i)])
        f.start(out); f.ret([s2])
    }
    // What comes after both ways is no short return: at the entry.
    check("much after both ways", late: 0) { (m, p, f, g, two) throws(CgError) in
        let slow = f.block(), out = f.block(), r = f.param(out, i64)
        f.br(iszero(f, f.arg(1)), out, [f.arg(2)], slow, [])
        f.start(slow); f.jump(out, [f.call(g, two, [f.arg(0), f.arg(2)])])
        f.start(out)
        var x = r
        for k in 0..<8 { x = f.bin(.xor, f.bin(.mul, x, f.iconst(i64, 13)), f.load(i64, f.arg(0), Int64(8 * k))) }
        f.ret([x])
    }
    // Arguments on the stack are 8 bytes from rsp without the frame, and further away with it.
    check("arguments on the stack", late: 1) { (m, p, f, g, two) throws(CgError) in
        let sig = try m.signature(CgSignature(.c, [CgParam](repeating: CgParam(.i64), count: 9), [.i64])), h = CgFunction(m)
        h.begin(symbol: m.symbol("h"), sig: sig)
        let slow = h.block(), out = h.block()
        h.br(iszero(h, h.arg(6)), out, [], slow, [])
        h.start(slow)
        let x = h.call(g, two, [h.arg(0), h.arg(7)]), y = h.call(g, two, [h.arg(0), h.arg(1)])
        h.ret([h.bin(.add, h.bin(.mul, x, h.arg(8)), h.bin(.add, y, h.bin(.mul, h.arg(6), h.arg(7))))])
        h.start(out); h.ret([h.bin(.add, h.bin(.mul, h.arg(7), h.iconst(i64, 100)), h.arg(8))])
        try m.compile(h); p.know(h)
        let k = f.iconst(i64, 77)
        f.ret([f.call(h.symbol, sig, [f.arg(0), f.arg(1), k, k, k, k, f.arg(1), f.arg(2), f.bin(.add, f.arg(2), k)])])
    }
    // Array.makeMutableAndUnique: self is read in r13 before the frame is made, and r13 written behind.
    check("self", late: 1, copied: 1) { (m, p, f, g, two) throws(CgError) in
        let one = try m.signature(CgSignature(.swallow, [CgParam(.i64, .selfContext)], [.i64])), h = CgFunction(m), copy = CgFunction(m)
        copy.begin(symbol: m.symbol("copy"), sig: one)
        copy.ret([copy.call(g, two, [copy.arg(0), copy.load(i64, copy.arg(0))])])
        try m.compile(copy); p.know(copy)
        h.begin(symbol: m.symbol("h"), sig: try m.signature(CgSignature(.swallow, [CgParam(.i64), CgParam(.i64, .selfContext)], [.i64])))
        let slow = h.block(), out = h.block(), r = h.param(out, i64)
        h.br(iszero(h, h.arg(0)), out, [h.load(i64, h.arg(1), 16)], slow, [])
        h.start(slow)
        let x = h.call(copy.symbol, one, [h.bin(.add, h.arg(1), h.iconst(i64, 8))])
        h.store(x, h.arg(1), 24); h.jump(out, [x])
        h.start(out); h.ret([r])
        try m.compile(h); p.know(h)
        f.ret([f.bin(.add, f.call(h.symbol, h.sig, [f.arg(1), f.arg(0)]), f.arg(2))])
    }
    check("a tail call without the frame", late: 1) { (m, p, f, g, two) throws(CgError) in
        let slow = f.block(), fast = f.block()
        f.br(iszero(f, f.arg(1)), fast, [], slow, [])
        f.start(slow)
        let x = f.call(g, two, [f.arg(0), f.arg(1)])
        f.ret([f.bin(.add, f.bin(.mul, x, f.arg(1)), f.arg(2))])
        f.start(fast); f.tailcall(g, two, [f.arg(0), f.arg(2)])
    }
    // The frame is made in front of the loop, in the block of the way in, which has nothing in it, as the
    // loop's value is in rdi already: jumps must not be led past it.
    check("a loop that is entered from an empty block", late: 1) { (m, p, f, g, two) throws(CgError) in
        let one = try m.signature(CgSignature(.c, [CgParam(.i64)], [.i64])), k = CgFunction(m)
        k.begin(symbol: m.symbol("k"), sig: one)
        let n = k.bin(.sub, k.load(i64, k.arg(0), 56), k.iconst(i64, 1))
        k.store(n, k.arg(0), 56)
        k.ret([k.select(k.icmp(.sgt, n, k.iconst(i64, 0)), k.arg(0), k.iconst(i64, 0))])
        try m.compile(k); p.know(k)
        let h = f.block(), out = f.block(), fast = f.block(), i = f.param(h, i64)
        f.store(f.bin(.and, f.arg(1), f.iconst(i64, 7)), f.arg(0), 56)
        f.br(iszero(f, f.arg(1)), fast, [], h, [f.arg(0)])
        f.start(h)
        let next = f.call(k.symbol, one, [i])
        f.br(iszero(f, next), out, [], h, [next])
        f.start(out); f.ret([f.iconst(i64, 5)])
        f.start(fast); f.ret([f.arg(2)])
    }
    randomFrames(t)
}

/// Functions of a few blocks, with calls in some, ways out in many, loops, self and arguments on the stack.
private func randomFrames(_ t: Tests) {
    let i64 = CgType.i64
    var rng = TestRandom(seed: 77), late = 0, copied = 0, wrong = 0
    for k in 0..<600 {
        var o = CgOptions(); o.check = true; o.mergeTails = k % 4 != 0
        let m = CgModule(o), p = TProgram(m), g = CgFunction(m), f = CgFunction(m), h = CgFunction(m)
        do throws(CgError) {
            let two = try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64)], [.i64]))
            g.begin(symbol: m.symbol("g"), sig: two)
            var x = g.arg(1), loaded: [Int32] = []
            for j in 0..<11 { loaded.append(g.load(i64, g.arg(0), Int64(8 * j))) }
            for v in loaded { x = g.bin(.xor, g.bin(.mul, x, g.iconst(i64, 11)), v) }
            g.store(x, g.arg(0), 16); g.ret([x])
            try m.compile(g); p.know(g)

            // h: the arena is self or the first argument
            let isSwallow = rng.below(2) == 0, count = 3 + rng.below(8), blocks = 4 + rng.below(7)
            var params = [CgParam](repeating: CgParam(.i64), count: count)
            if isSwallow { params[0] = CgParam(.i64, .selfContext) }
            h.begin(symbol: m.symbol("h"), sig: try m.signature(CgSignature(isSwallow ? .swallow : .c, params, [.i64])))
            var bs: [Int32] = [0], acc: [Int32] = [h.arg(1)], left: [Int32] = [h.bin(.and, h.arg(2), h.iconst(i64, 7))]
            for _ in 1..<blocks { let b = h.block(); bs.append(b); acc.append(h.param(b, i64)); left.append(h.param(b, i64)) }
            for b in 0..<blocks {
                if b > 0 { h.start(bs[b]) }
                var v = acc[b]
                let isLast = b == blocks - 1, leaves = isLast || (b > 0 && rng.below(4) == 0)
                for _ in 0..<rng.below(leaves ? 2 : 4) {
                    let a = h.arg(1 + rng.below(count - 1))
                    switch rng.below(5) {
                    case 0: v = h.bin(.xor, v, h.load(i64, h.arg(0), Int64(8 * rng.below(12))))
                    case 1: v = h.bin(.mul, v, h.bin(.or, a, h.iconst(i64, 1)))
                    case 2: h.store(v, h.arg(0), Int64(8 * rng.below(12)))
                    default: v = h.bin(.add, v, a)
                    }
                }
                if rng.below(100) < (b == 0 ? 3 : 18) {
                    let old = v
                    for _ in 0...rng.below(2) { v = h.call(g.symbol, two, [h.arg(0), v]) }
                    if rng.below(2) == 0 { v = h.bin(.sub, v, old) }
                }
                if leaves {
                    if !isLast && rng.below(8) == 0 { h.trap() }
                    else if !isSwallow && rng.below(5) == 0 { h.tailcall(g.symbol, two, [h.arg(0), v]) }
                    else { h.ret([v]) }
                    continue
                }
                let to = b + 1 + rng.below(blocks - b - 1), other = b + 1 + rng.below(blocks - b - 1)
                if b > 0 && rng.below(5) == 0 {
                    // Back, as often as `left` says
                    let back = 1 + rng.below(b), n = h.bin(.sub, left[b], h.iconst(i64, 1))
                    h.br(h.icmp(.sle, left[b], h.iconst(i64, 0)), bs[to], [v, left[b]], bs[back], [v, n])
                } else if rng.below(4) == 0 { h.jump(bs[to], [v, left[b]]) }
                else {
                    let bit = h.bin(.and, rng.below(2) == 0 ? v : h.arg(1 + rng.below(count - 1)), h.iconst(i64, Int64(1 << rng.below(3))))
                    h.br(h.icmp(.eq, bit, h.iconst(i64, 0)), bs[to], [v, left[b]], bs[other], [h.bin(.add, v, h.iconst(i64, 3)), left[b]])
                }
            }
            let before = m.stats
            try m.compile(h); p.know(h)
            late += m.stats.lateFrames - before.lateFrames; copied += m.stats.copiedReturns - before.copiedReturns

            // f has values of its own in registers over the calls
            f.begin(symbol: m.symbol("f"), sig: try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64), CgParam(.f64)], [.i64])))
            var sum = f.bin(.xor, f.arg(1), f.arg(2)), own: [Int32] = []
            for j in 0..<5 { own.append(f.bin(.mul, f.arg(1 + j % 2), f.iconst(i64, Int64(2 * j + 3)))) }
            for j in 0..<3 {
                var a = [f.arg(0)]
                for q in 1..<count { a.append(f.bin(.add, f.bin(.lshr, f.arg(1 + q % 2), f.iconst(i64, Int64(q + 3 * j))), f.iconst(i64, Int64(q * 5)))) }
                sum = f.bin(.add, f.bin(.mul, sum, f.iconst(i64, 31)), f.call(h.symbol, h.sig, a))
            }
            for v in own { sum = f.bin(.xor, f.bin(.mul, sum, f.iconst(i64, 5)), v) }
            f.ret([sum])
            try m.compile(f); p.know(f)
            if let e = p.link() { throw CgError(e) }
            for _ in 0..<4 {
                let e = ttCompare(p, f.symbol, TInput(a: rng.next(), b: rng.next(), c: 0), arena: (0..<128).map { UInt8(truncatingIfNeeded: $0 &* 13 | 1) })
                if let e, wrong < 5 { wrong += 1; t.check(false, "random frame \(k)", e + "\n" + cgDump(h)); break }
            }
        } catch { wrong += 1; if wrong < 5 { t.check(false, "random frame \(k)", error.message) } }
    }
    t.check(wrong == 0 && late >= 50 && copied >= 8, "random frames", "\(late) of 600 made late, \(copied) returns written twice, \(wrong) wrong")
    print("codegen: random frames: \(late) of 600 made late, \(copied) returns written twice")
}
