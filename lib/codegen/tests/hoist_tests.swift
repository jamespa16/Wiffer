// Shifts that undo each other (optimizer.swift), and what goes in front of a loop (hoist.swift).

func shiftTests(_ t: Tests) {
    t.section("shifts")
    let i64 = CgType.i64
    func check(_ name: String, _ want: [(CgOp, Int)], _ build: (CgFunction, Int32) -> Int32) {
        let m = CgModule(CgOptions(check: true)), f = CgFunction(m)
        do throws(CgError) {
            f.begin(symbol: m.symbol("f"), sig: try m.signature(CgSignature(.c, [CgParam(i64)], [i64])))
            f.ret([build(f, f.arg(0))])
            let g = try CgOptimizer(m).run(f), n = ttOps(g)
            try cgVerify(g)
            for (op, k) in want { t.check(n(op) == k, "\(name): \(cgOpName(op))", "\(n(op)) times, want \(k)\n" + cgDump(g)) }
        } catch { t.check(false, name, error.message) }
    }
    func op(_ f: CgFunction, _ o: CgOp, _ a: Int32, _ k: Int64) -> Int32 { f.bin(o, a, f.iconst(i64, k)) }
    // String.Index: the position is in the upper 48 bits.
    check("the next position", [(.shl, 1), (.lshr, 1), (.add, 1), (.or, 1), (.and, 0)]) { f, x in
        op(f, .or, op(f, .shl, op(f, .add, op(f, .lshr, op(f, .shl, op(f, .lshr, x, 16), 16), 16), 1), 16), 4)
    }
    check("up and down again", [(.shl, 1), (.lshr, 1), (.and, 0)]) { f, x in op(f, .lshr, op(f, .shl, x, 16), 16) }
    check("up and down, few bits left", [(.shl, 0), (.lshr, 0), (.and, 1)]) { f, x in op(f, .lshr, op(f, .shl, x, 40), 40) }
    check("down and up again", [(.shl, 0), (.lshr, 0), (.and, 1)]) { f, x in op(f, .shl, op(f, .lshr, x, 16), 16) }
    check("up what has room", [(.shl, 0), (.lshr, 1)]) { f, x in op(f, .lshr, op(f, .shl, op(f, .lshr, x, 20), 14), 14) }
    check("further down", [(.shl, 0), (.lshr, 1)]) { f, x in op(f, .lshr, op(f, .shl, op(f, .lshr, x, 20), 14), 18) }
    check("twice down", [(.lshr, 1)]) { f, x in op(f, .lshr, op(f, .lshr, x, 20), 14) }
    check("all of it out", [(.lshr, 0), (.shl, 0)]) { f, x in op(f, .lshr, op(f, .lshr, x, 40), 30) }
    check("a flag that is shifted out", [(.or, 0), (.lshr, 1)]) { f, x in op(f, .lshr, op(f, .or, x, 7), 14) }
    check("a flag that is not", [(.or, 1), (.lshr, 1)]) { f, x in op(f, .lshr, op(f, .or, x, 0x4001), 14) }
    check("a mask for what goes anyway", [(.and, 0), (.lshr, 1)]) { f, x in op(f, .lshr, op(f, .and, x, ~0xffff), 16) }
    check("a mask for more", [(.and, 1), (.lshr, 1)]) { f, x in op(f, .lshr, op(f, .and, x, ~0x1ffff), 16) }
    check("a count that is cut", [(.and, 0), (.shl, 1)]) { f, x in f.bin(.shl, f.iconst(i64, 16), op(f, .and, x, 63)) }
    check("a count that is cut too short", [(.and, 1), (.shl, 1)]) { f, x in f.bin(.shl, f.iconst(i64, 16), op(f, .and, x, 31)) }

    // Whatever comes of chains of them must be the same number.
    var rng: UInt64 = 0x5eed_0001, wrong = 0, fewer = 0
    func random(_ n: Int) -> Int { rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17; return Int(rng % UInt64(n)) }
    for round in 0..<400 {
        let m = CgModule(CgOptions(check: true)), p = TProgram(m), f = CgFunction(m)
        let type = [CgType.i8, .i16, .i32, .i64, .i64][random(5)], favourite = 1 + random(type.bits - 1)
        do throws(CgError) {
            f.begin(symbol: m.symbol("f"), sig: try m.signature(CgSignature(.c, [CgParam(i64), CgParam(i64), CgParam(i64), CgParam(.f64)], [i64])))
            var x = type == i64 ? f.arg(1) : f.conv(.trunc, f.arg(1), to: type), all: [Int32] = [x]
            for _ in 0..<(3 + random(6)) {
                let k = random(3) == 0 ? 1 + random(type.bits - 1) : favourite, low = Int64(bitPattern: ~0 << UInt64(k))
                switch random(9) {
                case 0, 1, 2: x = f.bin(.lshr, x, f.iconst(type, Int64(k)))
                case 3, 4, 5: x = f.bin(.shl, x, f.iconst(type, Int64(k)))
                case 6: x = f.bin(.and, x, f.iconst(type, random(2) == 0 ? low : ~low))
                case 7: x = f.bin(random(2) == 0 ? .or : .xor, x, f.iconst(type, Int64(1 + random(9))))
                default:
                    if type == .i32 || type == .i64 {
                        let y = f.bin(.and, x, f.iconst(type, [15, 31, 63, 127][random(4)]))
                        x = f.bin([.shl, .lshr, .ashr][random(3)], x, y)
                    } else { x = f.bin(.add, x, f.iconst(type, 1)) }
                }
                all.append(x)
            }
            // Sometimes what comes on the way is wanted, too.
            if random(2) == 0 { x = f.bin(.xor, x, all[random(all.count)]) }
            f.ret([type == i64 ? x : f.conv(.zext, x, to: i64)])
            p.know(f)
            let g = try CgOptimizer(m).run(f), a = ttOps(f), b = ttOps(g)
            if a(.shl) + a(.lshr) > b(.shl) + b(.lshr) { fewer += 1 }
            try m.compile(f)
            if let e = p.link() { throw CgError(e) }
            for k in 0..<8 {
                let v = k == 0 ? 0 : k == 1 ? ~0 : UInt64(random(1 << 62)) &* 0x9e37_79b9_7f4a_7c15
                if let e = ttCompare(p, f.symbol, TInput(a: v, b: 0, c: 0), arena: [0]), wrong < 5 { wrong += 1; t.check(false, "chain \(round)", hex64(v) + ": " + e + "\n" + cgDump(f) + cgDump(g)) }
            }
        } catch { t.check(false, "chain \(round)", error.message) }
    }
    t.check(wrong == 0 && fewer > 200, "chains of shifts", "\(fewer) of 400 are shorter")
}

/// Comparisons of a part of something with a constant (select.swift, `compareLow`).
func partTests(_ t: Tests) {
    t.section("comparisons of a part")
    let i64 = CgType.i64, masks: [Int64] = [0xff, 0xffff_ffff, 0x7f, 0xffff, 0x7fff_ffff]
    let numbers: [Int64] = [0, 1, 0x7f, 0x80, 0xff, 0x100, 0xffff, 0x7fff_ffff, 0x8000_0000, 0xffff_ffff, 0x1_0000_0000]
    let codes: [CgCC] = [.eq, .ne, .ult, .uge, .ule, .ugt, .slt, .sge, .sle, .sgt]
    var rng: UInt64 = 0x5eed_0002, wrong = 0
    func random(_ n: Int) -> Int { rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17; return Int(rng % UInt64(n)) }
    for (at, cc) in codes.enumerated() {
        for (k, mask) in masks.enumerated() {
          for optimize in [true, false] {
            var o = CgOptions(check: true)
            o.optimize = optimize
            let m = CgModule(o), p = TProgram(m)
            do throws(CgError) {
                var all: [(Int32, Int64)] = []
                for (j, c) in numbers.enumerated() {
                    for isLoad in [false, true] {
                        let f = CgFunction(m), type = !isLoad && j % 3 == 1 && mask <= 0x7fff_ffff && c <= 0x7fff_ffff ? CgType.i32 : i64
                        f.begin(symbol: m.symbol("f\(all.count)"), sig: try m.signature(CgSignature(.c, [CgParam(i64), CgParam(i64), CgParam(i64), CgParam(.f64)], [i64])))
                        let x = isLoad ? f.atomicLoad(i64, f.arg(0), .monotonic) : type == i64 ? f.arg(1) : f.conv(.trunc, f.arg(1), to: type)
                        let y = f.bin(.and, x, f.iconst(type, mask)), yes = f.icmp(cc, y, f.iconst(type, c)), kind = random(5)
                        if kind == 4 {
                            // The condition twice, in one block
                            f.ret([f.bin(.xor, f.select(yes, f.arg(1), f.arg(2)), f.select(yes, f.arg(2), f.iconst(i64, 77)))])
                        } else if kind == 0 {
                            // The condition twice, and something that writes to where it was read
                            let a = f.block(), b = f.block()
                            f.br(yes, a, [], b, [])
                            f.start(a)
                            f.store(f.arg(2), f.arg(0))
                            f.ret([f.conv(.zext, yes, to: i64)])
                            f.start(b)
                            f.ret([f.iconst(i64, 9)])
                        } else {
                            if kind == 1 { f.store(f.arg(2), f.arg(0)) }
                            let r = f.conv(.zext, yes, to: i64)
                            f.ret([kind == 2 ? f.bin(.add, r, type == i64 ? y : f.conv(.zext, y, to: i64)) : r])
                        }
                        p.know(f)
                        try m.compile(f)
                        all.append((f.symbol, c))
                    }
                }
                if let e = p.link() { throw CgError(e) }
                for (f, c) in all {
                    for d: Int64 in [-1, 0, 1] {
                        for high: Int64 in [0, 0x100, 0x7300_0000_0000, .min] {
                            let v = UInt64(bitPattern: (c + d) ^ high), bytes = (0..<8).map { UInt8(truncatingIfNeeded: v >> UInt64(8 * $0)) }
                            if let e = ttCompare(p, f, TInput(a: v, b: 5, c: 0), arena: bytes), wrong < 5 { wrong += 1; t.check(false, "comparison \(at), mask \(k)", hex64(v) + " with " + hex64(UInt64(c)) + ": " + e) }
                        }
                    }
                }
            } catch { t.check(false, "comparison \(at), mask \(k)", error.message) }
          }
        }
    }
    t.check(wrong == 0, "comparisons of a part")
}

func hoistTests(_ t: Tests) {
    t.section("in front of loops")
    let i64 = CgType.i64
    /// `f` is (arena of 64 bytes, a, b) -> i64; `moved`: values that are computed in front
    /// of a loop now; `choices`: branches that aren't in it any more.
    func check(_ name: String, moved: Int, choices: Int = 0, _ rounds: [(UInt64, UInt64)] = [(0, 0), (1, 1), (5, 9), (9, 5), (31, 7), (7, 31 << 40)], _ build: (CgModule, CgFunction) throws(CgError) -> Void) {
        var o = CgOptions(); o.check = true
        let m = CgModule(o), p = TProgram(m), f = CgFunction(m)
        var dump = ""
        m.emitted = { dump = cgDump($0) }
        do throws(CgError) {
            f.begin(symbol: m.symbol("f"), sig: try m.signature(CgSignature(.c, [CgParam(i64), CgParam(i64), CgParam(i64), CgParam(.f64)], [i64])))
            try build(m, f)
            try m.compile(f); p.know(f)
        } catch { t.check(false, name, error.message); return }
        t.check(m.hoister.count == moved, "\(name): what was moved", "\(m.hoister.count), want \(moved)\n" + dump)
        t.check(m.hoister.choices == choices, "\(name): branches that were taken out", "\(m.hoister.choices), want \(choices)\n" + dump)
        if let e = p.link() { t.check(false, "\(name): link", e); return }
        for (a, b) in rounds {
            let e = ttCompare(p, f.symbol, TInput(a: a, b: b, c: 0), arena: (0..<64).map { UInt8($0) })
            t.check(e == nil, "\(name): \(a), \(b)", e ?? "")
        }
    }
    func op(_ f: CgFunction, _ o: CgOp, _ a: Int32, _ k: Int64) -> Int32 { f.bin(o, a, f.iconst(i64, k)) }
    /// Some value of b in two operations, and a copy of b
    func some(_ f: CgFunction) -> Int32 { op(f, .xor, op(f, .lshr, f.arg(2), 3), 0x55) }
    /// A loop i < a & 31 with a sum; `body` gives what is added.
    func loop(_ f: CgFunction, _ body: (Int32) -> Int32) {
        let h = f.block(), b = f.block(), out = f.block(), n = op(f, .and, f.arg(1), 31), i = f.param(h, i64), s = f.param(h, i64)
        f.jump(h, [f.iconst(i64, 0), f.arg(2)])
        f.start(h); f.br(f.icmp(.ult, i, n), b, [], out, [])
        f.start(b)
        let x = body(i)
        f.jump(h, [op(f, .add, i, 1), f.bin(.xor, f.bin(.mul, s, f.arg(2)), x)])
        f.start(out); f.ret([s])
    }
    check("two operations", moved: 2) { _, f in loop(f) { f.bin(.add, $0, some(f)) } }
    check("one operation", moved: 0) { _, f in loop(f) { f.bin(.add, $0, op(f, .lshr, f.arg(2), 3)) } }
    check("the same twice", moved: 2) { _, f in
        loop(f) { i in
            let yes = f.block(), no = f.block(), on = f.block(), r = f.param(on, i64)
            f.br(f.icmp(.eq, op(f, .and, i, 1), f.iconst(i64, 0)), yes, [], no, [])
            f.start(yes); f.jump(on, [f.bin(.add, i, op(f, .lshr, op(f, .shl, f.arg(2), 16), 16))])
            f.start(no); f.jump(on, [f.bin(.sub, i, op(f, .lshr, op(f, .shl, f.arg(2), 16), 16))])
            f.start(on)
            return r
        }
    }
    check("not the same in every round", moved: 0) { _, f in loop(f) { i in op(f, .xor, op(f, .lshr, i, 3), 0x55) } }
    // A divisor of 0 must be met only where it was.
    check("a division", moved: 0) { _, f in
        loop(f) { i in
            let yes = f.block(), on = f.block(), r = f.param(on, i64)
            f.br(f.icmp(.ne, f.arg(2), f.iconst(i64, 0)), yes, [], on, [i])
            f.start(yes); f.jump(on, [f.bin(.udiv, f.iconst(i64, 1000), f.arg(2))])
            f.start(on)
            return r
        }
    }
    check("what a store may change", moved: 0) { _, f in
        loop(f) { i in
            let x = op(f, .xor, op(f, .mul, f.load(i64, f.arg(0), 8), 31), 0x55)
            f.store(i, f.arg(0), 8)
            return x
        }
    }
    check("only on an error path", moved: 0) { _, f in
        loop(f) { i in
            let bad = f.block(cold: true), on = f.block()
            f.br(f.icmp(.eq, i, f.iconst(i64, 7)), bad, [], on, [])
            f.start(bad); f.store(some(f), f.arg(0)); f.jump(on, [])
            f.start(on)
            return i
        }
    }
    // Out of both loops at once; the inner one's header has two ways in.
    check("one in the other", moved: 2) { _, f in
        loop(f) { i in
            let h = f.block(), b = f.block(), out = f.block(), j = f.param(h, i64), s = f.param(h, i64)
            f.br(f.icmp(.ugt, i, f.iconst(i64, 3)), h, [f.iconst(i64, 0), i], h, [f.iconst(i64, 2), f.arg(2)])
            f.start(h); f.br(f.icmp(.ult, j, f.iconst(i64, 5)), b, [], out, [])
            f.start(b); f.jump(h, [op(f, .add, j, 1), f.bin(.add, f.bin(.mul, s, j), some(f))])
            f.start(out)
            return s
        }
    }
    // Out of the inner one only: the outer one makes it. Both edges of a branch go in.
    check("in front of the inner one", moved: 2) { _, f in
        loop(f) { i in
            let h = f.block(), b = f.block(), out = f.block(), j = f.param(h, i64), s = f.param(h, i64)
            f.br(f.icmp(.ugt, i, f.iconst(i64, 3)), h, [f.iconst(i64, 0), i], h, [f.iconst(i64, 2), f.arg(2)])
            f.start(h); f.br(f.icmp(.ult, j, f.iconst(i64, 5)), b, [], out, [])
            f.start(b); f.jump(h, [op(f, .add, j, 1), f.bin(.add, f.bin(.mul, s, j), op(f, .xor, op(f, .shl, i, 3), 0x55))])
            f.start(out)
            return s
        }
    }
    /// `yes` or `no`, as a bit of b says
    func choice(_ f: CgFunction, _ bit: Int64, _ yes: () -> Int32, _ no: () -> Int32) -> Int32 {
        let y = f.block(), n = f.block(), on = f.block(), r = f.param(on, i64)
        f.br(f.icmp(.ne, op(f, .and, f.arg(2), bit), f.iconst(i64, 0)), y, [], n, [])
        f.start(y); let a = yes(); f.jump(on, [a])
        f.start(n); let b = no(); f.jump(on, [b])
        f.start(on)
        return r
    }
    // and, icmp, the two values with 1 and 2 instructions, select
    check("a branch that goes one way", moved: 6, choices: 1) { _, f in
        loop(f) { i in f.bin(.add, i, choice(f, 1, { op(f, .lshr, f.arg(2), 5) }, { op(f, .xor, op(f, .lshr, f.arg(2), 7), 9) })) }
    }
    check("one in the other branch", moved: 7, choices: 2) { _, f in
        loop(f) { i in f.bin(.add, i, choice(f, 1, { op(f, .lshr, f.arg(2), 5) }, { choice(f, 2, { f.arg(1) }, { f.iconst(i64, 7) }) })) }
    }
    check("a branch where something happens", moved: 0) { _, f in
        loop(f) { i in f.bin(.add, i, choice(f, 1, { f.store(i, f.arg(0)); return f.arg(1) }, { f.arg(2) })) }
    }
    check("a branch that brings something new", moved: 0) { _, f in
        loop(f) { i in choice(f, 1, { op(f, .add, i, 3) }, { f.arg(2) }) }
    }
    check("a branch that brings what changes", moved: 0) { _, f in loop(f) { i in choice(f, 1, { i }, { f.arg(2) }) } }
    check("one that goes another way each time", moved: 0) { _, f in
        loop(f) { i in
            let y = f.block(), n = f.block(), on = f.block(), r = f.param(on, i64)
            f.br(f.icmp(.ne, op(f, .and, i, 1), f.iconst(i64, 0)), y, [], n, [])
            f.start(y); f.jump(on, [f.arg(1)])
            f.start(n); f.jump(on, [f.arg(2)])
            f.start(on)
            return r
        }
    }
}
