// What ranges.swift proves, where it matters: numbers at the ends of their types, and loops
// that run into them. Random functions run in the evaluator as they were built and as the
// optimizer left them, which must return, store and trap alike; and every sum that the
// optimizer says can't overflow is looked at when it runs (`Evaluator.claim`).

/// Functions of (arena, i64, i64) that compute in one type, mostly near its ends.
private final class RangeGen {
    let f: CgFunction
    var rng: TestRandom
    let t: CgType
    var pool: [Int32] = [], budget = 40, checks = 0
    let arena: Int32

    init(_ f: CgFunction, seed: UInt64) {
        self.f = f; rng = TestRandom(seed: seed)
        t = [.i8, .i16, .i32, .i64, .i64][rng.below(5)]
        arena = f.arg(0)
    }
    func chance(_ percent: Int) -> Bool { rng.below(100) < percent }
    static func border(_ rng: inout TestRandom, _ bits: Int) -> Int64 {
        let top = Int64(bitPattern: ~0 >> UInt64(65 - bits))
        switch rng.below(9) {
        case 0: return 0
        case 1: return 1
        case 2: return -1
        case 3: return top - Int64(rng.below(4))
        case 4: return -top - 1 + Int64(rng.below(4))
        case 5: return Int64(rng.below(12))
        case 6: return -Int64(rng.below(12))
        case 7: return (Int64(1) << Int64(rng.below(bits - 1))) - Int64(rng.below(3))
        default: return Int64(bitPattern: rng.next()) >> Int64(64 - bits)
        }
    }
    func const() -> Int32 { f.iconst(t, RangeGen.border(&rng, t.bits)) }
    func small() -> Int32 { f.iconst(t, Int64(rng.below(6)) - (chance(40) ? 3 : 0)) }
    func pick() -> Int32 {
        if pool.isEmpty || chance(12) { return const() }
        return chance(60) ? pool[pool.count - 1 - rng.below(min(4, pool.count))] : pool[rng.below(pool.count)]
    }
    func condition() -> Int32 {
        f.icmp([.slt, .sge, .sle, .sgt, .slt, .ult, .uge, .ule, .ugt, .eq, .ne, .ne][rng.below(12)], pick(), chance(45) ? (chance(50) ? small() : const()) : pick())
    }
    /// Something that anyone can see: what a wrong proof changes, and that nothing is stored
    /// before a trap that wasn't.
    func show() {
        let v = chance(50) ? pick() : f.select(condition(), pick(), const())
        f.store(v, arena, Int64(8 * rng.below(8)))
    }
    func value() {
        let v = pick(), narrow: CgType = t == .i8 ? .i1 : [CgType.i8, t == .i16 ? .i8 : .i16, t == .i64 ? .i32 : .i8][rng.below(3)]
        switch rng.below(12) {
        case 0: pool.append(f.conv(chance(50) ? .zext : .sext, f.conv(.trunc, v, to: narrow), to: t))
        case 1: pool.append(f.bin(.and, v, const()))
        case 2: pool.append(f.bin(chance(60) ? .lshr : .ashr, v, f.iconst(t, Int64(rng.below(t.bits)))))
        case 3: pool.append(f.divide(chance(50) ? .udiv : .urem, v, f.iconst(t, Int64(1 + rng.below(100)))))
        case 4 where t.bits >= 32: pool.append(f.divide(chance(50) ? .sdiv : .srem, v, f.iconst(t, Int64(2 + rng.below(100)))))
        case 5: pool.append(f.select(condition(), v, pick()))
        case 6:
            // A count in memory
            f.store(f.bin(.lshr, v, f.iconst(t, Int64(1 + rng.below(3)))), arena, 64)
            f.fence(.seqcst)
            let n = f.load(t, arena, 64)
            f.assumeNonNegative(n)
            pool.append(n)
        case 7: pool.append(f.bin([.add, .sub, .mul][rng.below(3)], v, chance(50) ? small() : pick()))
        case 8: pool.append(f.bin(chance(50) ? .or : .xor, v, pick()))
        case 9 where t == .i64: pool.append(f.conv(chance(50) ? .zext : .sext, f.conv(.trunc, f.bin(.add, f.conv(.trunc, v, to: .i32), f.iconst(.i32, 1)), to: .i8), to: .i64))
        case 9 where t == .i32: pool.append(f.bin(chance(50) ? .umulhi : .smulhi, v, pick()))
        case 10: pool.append(f.un([.neg, .not, .neg][rng.below(3)], v))
        default: pool.append(f.un([.ctpop, .cttz][rng.below(2)], t == .i8 ? f.conv(.zext, v, to: .i32) : v)); if t == .i8 { pool.append(f.conv(.trunc, pool.removeLast(), to: .i8)) }
        }
    }
    func checked(_ a: Int32, _ b: Int32, _ op: CgOp? = nil) -> Int32 {
        let (v, o) = f.checked(op ?? [.saddo, .saddo, .ssubo, .ssubo, .uaddo, .usubo, .smulo, .umulo][rng.below(8)], a, b)
        checks += 1
        switch rng.below(12) {
        case 0:
            // Two checks in one
            let (w, p) = f.checked(chance(50) ? .saddo : .ssubo, pick(), small())
            f.trapif(f.bin(.or, o, p)); pool.append(w)
        case 1: f.store(f.conv(.zext, o, to: .i64), arena, 72)
        case 2: leave(o)
        default: f.trapif(o)
        }
        return v
    }
    /// Return, if `c`.
    func leave(_ c: Int32) {
        let out = f.block(cold: chance(50)), on = f.block()
        if chance(50) { f.br(c, out, [], on, []) } else { f.br(f.bin(.xor, c, f.iconst(.i1, 1)), on, [], out, []) }
        f.start(out); f.store(f.iconst(.i8, 1), arena, 80); f.ret([f.iconst(.i64, 77)])
        f.start(on)
    }
    func region(_ depth: Int) {
        for _ in 0..<(1 + rng.below(6)) {
            if budget <= 0 { return }
            budget -= 1
            switch rng.below(12) {
            case 0, 1: value()
            case 2, 3: if chance(60) { f.trapif(condition()) } else { leave(condition()) }
            case 4 where depth > 0:
                let a = f.block(), b = f.block(), j = f.block(), p = f.param(j, t), n = pool.count
                f.br(condition(), a, [], b, [])
                f.start(a); region(depth - 1); f.jump(j, [pick()]); pool.removeLast(pool.count - n)
                f.start(b); if chance(60) { region(depth - 1) }; f.jump(j, [pick()]); pool.removeLast(pool.count - n)
                f.start(j); pool.append(p)
            case 5 where depth > 0, 6 where depth > 0, 7 where depth > 0: loop(depth)
            case 8: show()
            default: pool.append(checked(pick(), chance(60) ? small() : pick()))
            }
        }
    }
    /// A counter that goes up or down to a bound, by 1 or not, tested at the start or at the
    /// end, once or twice, by != or by an order. The bound may change, and the steps may not
    /// be what they seem. (Another counter ends what would never end.)
    func loop(_ depth: Int) {
        let h = f.block(), p = f.param(h, t), q = f.param(h, t), turns = f.param(h, .i32), exit = f.block(), r = f.param(exit, t)
        let n = pool.count, up = chance(60), one = f.iconst(t, 1)
        let bound = chance(75) ? pick() : const()
        var start = chance(50) ? (chance(50) ? f.iconst(t, 0) : const()) : pick()
        if chance(35) { start = f.bin(up ? .sub : .add, bound, f.iconst(t, Int64(rng.below(5)))) }
        // What keeps a loop with != from running past its bound
        if chance(50) { f.trapif(f.icmp(chance(80) ? (up ? .slt : .sgt) : .ult, bound, start)) }
        let changes = chance(15), isLate = chance(45)
        let order: CgCC = chance(55) ? .ne : up ? [.slt, .sle, .ult][rng.below(3)] : [.sgt, .sge, .ugt][rng.below(3)]
        func isGoing(_ v: Int32, isInside: Bool = true) -> Int32 {
            let b = changes && isInside ? q : bound
            return chance(80) ? f.icmp(order, v, b) : f.icmp(order.swapped, b, v)
        }
        func again(_ v: Int32) {
            // Round again with v
            let next = changes ? (chance(50) ? pick() : f.bin(.add, q, small())) : pick(), t2 = f.bin(.add, turns, f.iconst(.i32, 1))
            let on = f.block()
            f.br(f.icmp(.ult, t2, f.iconst(.i32, 9)), on, [], exit, [v])
            f.start(on)
            if isLate { f.br(isGoing(v), h, [v, next, t2], exit, [v]) } else { f.jump(h, [v, next, t2]) }
        }
        func step(_ v: Int32) -> Int32 {
            let k = chance(75) ? one : small()
            if chance(12) { return f.bin(up ? .add : .sub, v, k) }
            let isPlain = order == .ult || order == .ugt || chance(10)
            if chance(15) {
                // Checked now and then, or not at all
                let (x, o) = f.checked(up ? .saddo : .ssubo, v, k)
                if chance(50) {
                    let a = f.block(), b = f.block()
                    f.br(condition(), a, [], b, [])
                    f.start(a); f.trapif(o); f.jump(b)
                    f.start(b)
                } else { f.store(f.conv(.zext, o, to: .i64), arena, 72) }
                return x
            }
            if chance(15) { return checked(v, chance(50) ? f.iconst(t, -1) : pick(), up ? .ssubo : .saddo) }
            return checked(v, k, up ? (isPlain ? .uaddo : .saddo) : (isPlain ? .usubo : .ssubo))
        }
        var enter = true
        if isLate && chance(80) {
            if chance(50) {
                // (The edge itself goes to the loop.)
                f.br(isGoing(start, isInside: false), h, [start, changes ? bound : pick(), f.iconst(.i32, 0)], exit, [start])
                enter = false
            } else {
                let go = f.block()
                f.br(isGoing(start, isInside: false), go, [], exit, [start])
                f.start(go)
            }
        }
        if enter { f.jump(h, [start, changes ? bound : pick(), f.iconst(.i32, 0)]) }
        f.start(h)
        pool.append(q); pool.append(p)
        if !isLate {
            let body = f.block()
            f.br(isGoing(p), body, [], exit, [p])
            f.start(body)
        }
        if chance(60) { pool.append(checked(p, chance(70) ? one : small(), chance(50) ? .saddo : .ssubo)) }
        if chance(70) { region(depth - 1) }
        if chance(25) {
            // Another way round
            let a = f.block(), b = f.block()
            f.br(condition(), a, [], b, [])
            let n = pool.count
            f.start(a); again(chance(70) ? step(p) : p); pool.removeLast(pool.count - n)
            f.start(b)
        }
        if chance(30) { show() }
        again(step(p))
        f.start(exit)
        pool.removeLast(pool.count - n)
        pool.append(r)
    }
    func build() {
        for a in [f.arg(1), f.arg(2)] { pool.append(t == .i64 ? a : f.conv(.trunc, a, to: t)) }
        region(3)
        show()
        f.ret([t == .i64 ? pick() : f.conv(.zext, pick(), to: .i64)])
    }
}

private func isOverflow(_ op: CgOp) -> Bool { op == .saddo || op == .uaddo || op == .ssubo || op == .usubo || op == .smulo || op == .umulo }

func rangeTests(_ t: Tests) {
    t.section("ranges")
    provedTests(t)
    let first = envInt("CG_SEED") ?? 1, count = envInt("CG_RANGES") ?? 6000
    var before = 0, after = 0, traps = 0, returns = 0, claims = 0, bad = 0, long = 0
    let ev = Evaluator(size: 1 << 16), at = ev.base + 4096
    ev.limit = 20_000
    for seed in first..<(first + count) {
        let m = CgModule(CgOptions(check: true)), f = CgFunction(m)
        do throws(CgError) {
            f.begin(symbol: m.symbol("f"), sig: try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64)], [.i64])))
            let g = RangeGen(f, seed: UInt64(seed))
            g.build()
            do throws(CgError) { try cgVerify(f) } catch { throw CgError(error.message + (envInt("CG_SEED") != nil ? "\n" + cgDump(f) : "")) }
            let o = try CgOptimizer(m).run(f)
            do throws(CgError) { try cgVerify(o) } catch { throw CgError("optimized: \(error.message)" + (envInt("CG_SEED") != nil ? "\n" + cgDump(f) + cgDump(o) : "")) }
            for k in 0..<f.insts.count where isOverflow(f.insts[k].op) { before += 1 }
            for k in 0..<o.insts.count where isOverflow(o.insts[k].op) { after += 1 }
            func run(_ x: CgFunction, _ a: UInt64, _ b: UInt64) -> (EvStop, UInt64, [UInt64]) {
                ev.functions[f.symbol] = x; ev.stop = .none; ev.steps = 0; ev.sp = ev.base + UInt64(ev.size); ev.broken = nil
                for k in 0..<UInt64(12) { ev.write(at + 8 * k, 8, k &* 0x0101_0101_0101_0101) }
                var r: UInt64 = 0
                if case .returned(let v, _) = ev.run(f.symbol, [EvValue(lo: at), EvValue(lo: a), EvValue(lo: b)]) { r = v[0].lo }
                return (ev.stop, r, (0..<UInt64(12)).map { ev.read(at + 8 * $0, 8) })
            }
            for k in 0..<12 {
                let a = UInt64(bitPattern: RangeGen.border(&g.rng, g.t.bits)), b = k % 3 == 0 ? a &+ UInt64(g.rng.below(6)) : UInt64(bitPattern: RangeGen.border(&g.rng, g.t.bits))
                let x = run(f, a, b)
                if x.0 == .tooLong { long += 1; continue }
                if x.0 == .trap { traps += 1 } else { returns += 1 }
                let y = run(o, a, b)
                claims += ev.claims; ev.claims = 0
                if x.0 == y.0 && x.1 == y.1 && x.2 == y.2 { continue }
                bad += 1
                t.check(false, "ranges: seed \(seed)", "with \(hex64(a)), \(hex64(b)): \(ttWhat(x.0)) \(hex64(x.1)), optimized \(ttWhat(y.0)) \(hex64(y.1))" + (envInt("CG_SEED") != nil ? "\n" + cgDump(f) + cgDump(o) : ""))
                break
            }
        } catch { bad += 1; t.check(false, "ranges: seed \(seed)", error.message) }
        if bad > 12 { break }
    }
    t.check(bad == 0, "ranges: random functions")
    print("codegen: ranges: \(count) functions, \(before) checks for overflow, \(after) left; \(traps) runs trapped, \(returns) returned, \(long) too long; \(claims) sums looked at")
    // The programs must have what they are for.
    if envInt("CG_SEED") == nil { t.check(after * 10 < before * 9 && traps * 10 > returns && returns * 10 > traps && claims > count, "ranges: enough of each") }
}
private func ttWhat(_ s: EvStop) -> String { if case .error(let e) = s { return e }; return s == .trap ? "trapped" : s == .tooLong ? "ran too long" : "returned" }

/// What must be proved, and what must not.
private func provedTests(_ t: Tests) {
    /// `left`: how many overflow bits are still asked for.
    /// `runs`: the function and what the optimizer makes of it say the same for arguments at the borders.
    let ev = Evaluator(size: 1 << 12)
    ev.limit = 2000
    func check(_ name: String, _ type: CgType, left: Int, runs: Bool = false, _ build: (CgFunction, Int32, Int32) -> Void) {
        let m = CgModule(CgOptions(check: true)), f = CgFunction(m)
        do throws(CgError) {
            f.begin(symbol: m.symbol("f"), sig: try m.signature(CgSignature(.c, [CgParam(type), CgParam(type)], [type])))
            build(f, f.arg(0), f.arg(1))
            do throws(CgError) { try cgVerify(f) } catch { throw CgError(error.message + (envInt("CG_SEED") != nil ? "\n" + cgDump(f) : "")) }
            let g = try CgOptimizer(m).run(f)
            var n = 0
            for k in 0..<g.insts.count where isOverflow(g.insts[k].op) { n += 1 }
            t.check(n == left, "ranges: \(name)", "\(n) checks, want \(left)\n" + cgDump(g))
            if !runs { return }
            let top = Int64(bitPattern: ~0 >> UInt64(65 - type.bits)), borders = [-top - 1, -top, -6, -5, -1, 0, 1, 4, 5, 6, 95, 99, 100, 101, top - 6, top - 5, top - 1, top]
            var good = 0, traps = 0
            for a in borders { for b in borders {
                func run(_ x: CgFunction) -> (EvStop, UInt64) {
                    ev.functions[f.symbol] = x; ev.stop = .none; ev.steps = 0; ev.sp = ev.base + UInt64(ev.size); ev.broken = nil
                    if case .returned(let v, _) = ev.run(f.symbol, [EvValue(lo: UInt64(bitPattern: a)), EvValue(lo: UInt64(bitPattern: b))]) { return (ev.stop, v[0].lo) }
                    return (ev.stop, 0)
                }
                let x = run(f), y = run(g)
                if x.0 == .trap { traps += 1 }
                if x.0 == .tooLong && y.0 == .tooLong || x.0 == y.0 && x.1 == y.1 { good += 1 }
                else { t.check(false, "ranges: \(name)", "with \(a), \(b): \(ttWhat(x.0)) \(hex64(x.1)), optimized \(ttWhat(y.0)) \(hex64(y.1))") }
            } }
            t.check(good == borders.count * borders.count && traps > 0 && traps < good, "ranges: \(name): runs", "\(good) good, \(traps) trapped")
        } catch { t.check(false, "ranges: \(name)", error.message) }
    }
    func sum(_ f: CgFunction, _ op: CgOp, _ a: Int32, _ b: Int32) -> Int32 { let (v, o) = f.checked(op, a, b); f.trapif(o); return v }
    for w in [CgType.i8, .i16, .i32, .i64] {
        let top = Int64(bitPattern: ~0 >> UInt64(65 - w.bits))
        func k(_ f: CgFunction, _ v: Int64) -> Int32 { f.iconst(w, v) }
        check("a < b, a + 1, \(w.name)", w, left: 0) { f, a, b in f.trapif(f.icmp(.sge, a, b)); f.ret([sum(f, .saddo, a, k(f, 1))]) }
        check("a <= b, a + 1, \(w.name)", w, left: 1) { f, a, b in f.trapif(f.icmp(.sgt, a, b)); f.ret([sum(f, .saddo, a, k(f, 1))]) }
        check("a < b, a + 2, \(w.name)", w, left: 1) { f, a, b in f.trapif(f.icmp(.sge, a, b)); f.ret([sum(f, .saddo, a, k(f, 2))]) }
        check("a < b without signs, a + 1 with, \(w.name)", w, left: 1) { f, a, b in f.trapif(f.icmp(.uge, a, b)); f.ret([sum(f, .saddo, a, k(f, 1))]) }
        check("a < b with signs, a + 1 without, \(w.name)", w, left: 1) { f, a, b in f.trapif(f.icmp(.sge, a, b)); f.ret([sum(f, .uaddo, a, k(f, 1))]) }
        check("a < b without signs, a + 1, \(w.name)", w, left: 0) { f, a, b in f.trapif(f.icmp(.uge, a, b)); f.ret([sum(f, .uaddo, a, k(f, 1))]) }
        check("a > b, a - 1, \(w.name)", w, left: 0) { f, a, b in f.trapif(f.icmp(.sle, a, b)); f.ret([sum(f, .ssubo, a, k(f, 1))]) }
        check("a > b, b - 1, \(w.name)", w, left: 1) { f, a, b in f.trapif(f.icmp(.sle, a, b)); f.ret([sum(f, .ssubo, b, k(f, 1))]) }
        check("a <= the greatest - 7, \(w.name)", w, left: 1) { f, a, b in
            f.trapif(f.icmp(.sgt, a, k(f, top - 7)))
            f.ret([f.bin(.xor, sum(f, .saddo, a, k(f, 7)), sum(f, .saddo, a, k(f, 8)))])
        }
        check("a >= the least + 7, \(w.name)", w, left: 1) { f, a, b in
            f.trapif(f.icmp(.slt, a, k(f, -top - 1 + 7)))
            f.ret([f.bin(.xor, sum(f, .ssubo, a, k(f, 7)), sum(f, .ssubo, a, k(f, 8)))])
        }
        check("a - b, a >= b, \(w.name)", w, left: 1) { f, a, b in
            f.trapif(f.icmp(.ult, a, b)); f.ret([f.bin(.xor, sum(f, .usubo, a, b), sum(f, .usubo, b, a))])
        }
        check("0 - a, a isn't the least, \(w.name)", w, left: 0) { f, a, b in f.trapif(f.icmp(.eq, a, k(f, -top - 1))); f.ret([sum(f, .ssubo, k(f, 0), a)]) }
        check("0 - a, \(w.name)", w, left: 1) { f, a, b in f.trapif(f.icmp(.eq, a, k(f, -top))); f.ret([sum(f, .ssubo, k(f, 0), a)]) }
        /// for i in 0..<b, the test at the start or at the end; `bump` is what is added.
        func loop(_ f: CgFunction, _ from: Int32, _ to: Int32, late: Bool, _ bump: Int64 = 1, guarded: Bool = true) {
            let h = f.block(), i = f.param(h, w), out = f.block(), body = f.block()
            if guarded { f.trapif(f.icmp(.sgt, from, to)) }
            if late { let go = f.block(); f.br(f.icmp(.eq, from, to), out, [], go, []); f.start(go) }
            f.jump(h, [from])
            f.start(h)
            if !late { f.br(f.icmp(.eq, i, to), out, [], body, []); f.start(body) }
            f.store(i, f.symaddr(f.module.symbol("g")))
            let n = sum(f, .saddo, i, k(f, bump))
            if late { f.br(f.icmp(.eq, n, to), out, [], h, [n]) } else { f.jump(h, [n]); f.start(body == h ? out : out) }
            if late { f.start(body); f.trap(); f.start(out) }
            f.ret([k(f, 0)])
        }
        for late in [false, true] {
            let how = "\(late ? "tested at the end" : "tested at the start"), \(w.name)"
            check("0..<b, \(how)", w, left: 0) { f, a, b in loop(f, k(f, 0), b, late: late) }
            check("a..<b, \(how)", w, left: 0) { f, a, b in loop(f, a, b, late: late) }
            check("a..<b without a <= b, \(how)", w, left: 1) { f, a, b in loop(f, a, b, late: late, guarded: false) }
            check("a..<b by 2, \(how)", w, left: 1) { f, a, b in loop(f, a, b, late: late, 2) }
        }
        check("the bound changes, \(w.name)", w, left: 1) { f, a, b in
            let h = f.block(), i = f.param(h, w), n = f.param(h, w), out = f.block(), body = f.block()
            f.trapif(f.icmp(.sgt, a, b))
            f.jump(h, [a, b])
            f.start(h); f.br(f.icmp(.eq, i, n), out, [], body, [])
            f.start(body); f.jump(h, [sum(f, .saddo, i, k(f, 1)), f.bin(.sub, n, k(f, 1))])
            f.start(out); f.ret([i])
        }
        /// i starts at 0 or above and goes up by 1, as often as `test` lets it: is i - 1 fine?
        func rises(_ f: CgFunction, _ a: Int32, _ b: Int32, _ test: (Int32) -> Void) {
            let h = f.block(), i = f.param(h, w), out = f.block(), on = f.block(), g = f.symaddr(f.module.symbol("g"))
            f.trapif(f.icmp(.slt, a, k(f, 0)))
            f.jump(h, [a])
            f.start(h)
            f.store(sum(f, .ssubo, i, k(f, 1)), g)
            let (n, o) = f.checked(.saddo, i, k(f, 1))
            test(o)
            f.br(f.icmp(.eq, f.load(w, g, 8), b), out, [], on, [])
            f.start(on); f.jump(h, [n])
            f.start(out); f.ret([i])
        }
        check("a counter that is checked, \(w.name)", w, left: 1) { f, a, b in rises(f, a, b) { f.trapif($0) } }
        check("a counter that wraps, \(w.name)", w, left: 2) { f, a, b in rises(f, a, b) { f.store($0, f.symaddr(f.module.symbol("g")), 16) } }
        check("a counter that is checked at times, \(w.name)", w, left: 2) { f, a, b in
            rises(f, a, b) {
                let t = f.block(), j = f.block()
                f.br(f.icmp(.eq, f.load(w, f.symaddr(f.module.symbol("g")), 24), b), t, [], j, [])
                f.start(t); f.trapif($0); f.jump(j)
                f.start(j)
            }
        }
        check("two ways round, one without the test, \(w.name)", w, left: 2) { f, a, b in
            let h = f.block(), i = f.param(h, w), x = f.block(), y = f.block(), z = f.block(), out = f.block()
            f.trapif(f.icmp(.sgt, a, b))
            f.jump(h, [a])
            f.start(h); f.br(f.icmp(.eq, f.load(w, f.symaddr(f.module.symbol("g"))), b), x, [], y, [])
            f.start(x); f.br(f.icmp(.eq, i, b), out, [], z, [])
            f.start(z); f.jump(h, [sum(f, .saddo, i, k(f, 1))])
            f.start(y); f.jump(h, [sum(f, .saddo, i, k(f, 1))])
            f.start(out); f.ret([i])
        }
        check("a counter that steps over its bound, \(w.name)", w, left: 2) { f, a, b in
            let h = f.block(), i = f.param(h, w), body = f.block(), out = f.block()
            f.trapif(f.icmp(.sgt, b, k(f, 100)))
            f.trapif(f.icmp(.sgt, a, b))
            f.jump(h, [a])
            f.start(h); f.br(f.icmp(.eq, i, b), out, [], body, [])
            f.start(body)
            f.store(sum(f, .saddo, i, k(f, 20)), f.symaddr(f.module.symbol("g")))
            f.jump(h, [sum(f, .saddo, i, k(f, 2))])
            f.start(out); f.ret([i])
        }
        // The bound is read again every time, and is at least 0 each time.
        for late in [false, true] {
            check("another bound every time, \(late ? "at the end" : "at the start"), \(w.name)", w, left: 1) { f, a, b in
                let h = f.block(), i = f.param(h, w), body = f.block(), out = f.block(), g = f.symaddr(f.module.symbol("g"))
                func bound() -> Int32 { f.bin(.lshr, f.load(w, g, volatile: true), k(f, 1)) }
                f.jump(h, [k(f, -1)])
                f.start(h)
                let n = bound()
                if !late { f.br(f.icmp(.eq, i, n), out, [], body, []); f.start(body) }
                let j = sum(f, .saddo, i, k(f, 1))
                if late { f.br(f.icmp(.eq, j, n), out, [], body, []); f.start(body) }
                f.jump(h, [j])
                f.start(out); f.ret([i])
            }
        }
        check("a + 1 <= b, checked, \(w.name)", w, left: 1) { f, a, b in
            f.trapif(f.icmp(.sgt, sum(f, .saddo, a, k(f, 1)), k(f, 5))); f.ret([sum(f, .saddo, a, k(f, 9))])
        }
        check("a + 1 <= b, not checked, \(w.name)", w, left: 1) { f, a, b in
            f.trapif(f.icmp(.sgt, f.bin(.add, a, k(f, 1)), k(f, 5))); f.ret([sum(f, .saddo, a, k(f, 9))])
        }
        check("a - 1 <= 5 is not a < 5, \(w.name)", w, left: 2) { f, a, b in
            f.trapif(f.icmp(.sgt, sum(f, .ssubo, a, k(f, 1)), k(f, 5))); f.ret([sum(f, .saddo, a, k(f, top - 5))])
        }
        for isUpFirst in [false, true] {
            check("up one way round and down the other, \(isUpFirst), \(w.name)", w, left: 3) { f, a, b in
                let h = f.block(), i = f.param(h, w), x = f.block(), y = f.block(), g = f.symaddr(f.module.symbol("g"))
                f.trapif(f.icmp(.slt, a, k(f, 0)))
                f.jump(h, [a])
                f.start(h)
                f.store(sum(f, .ssubo, i, k(f, 1)), g)
                f.br(f.icmp(.eq, f.load(w, g, 8), b), x, [], y, [])
                for (c, isUp) in [(x, isUpFirst), (y, !isUpFirst)] {
                    f.start(c); f.jump(h, [isUp ? sum(f, .saddo, i, k(f, 1)) : sum(f, .ssubo, i, k(f, 2))])
                }
            }
        }
        check("a - b, a >= b without signs, \(w.name)", w, left: 2) { f, a, b in
            f.trapif(f.icmp(.ult, a, b)); f.ret([sum(f, .ssubo, sum(f, .ssubo, a, b), k(f, 1))])
        }
        check("a + 100 + 1 becomes a + 101, \(w.name)", w, left: 1) { f, a, b in
            let n = f.bin(.add, a, k(f, 100))
            f.trapif(f.icmp(.sgt, n, k(f, 5))); f.ret([sum(f, .ssubo, sum(f, .saddo, n, k(f, 1)), k(f, 50))])
        }
        check("4 | 3, \(w.name)", w, left: 1) { f, a, b in
            let n = f.bin(.or, f.bin(.and, a, k(f, 4)), f.bin(.and, b, k(f, 3)))
            f.ret([f.bin(.xor, sum(f, .saddo, n, k(f, top - 7)), sum(f, .saddo, n, k(f, top - 6)))])
        }
        if w.bits >= 32 {
            check("a / 10, \(w.name)", w, left: 1) { f, a, b in
                let n = f.divide(.udiv, f.bin(.and, a, k(f, 1019)), k(f, 10))
                f.ret([f.bin(.xor, sum(f, .saddo, n, k(f, top - 103)), sum(f, .saddo, n, k(f, top - 96)))])
            }
        }
        if w != .i64 {
            check("cut off, \(w.name)", w, left: 1) { f, a, b in
                let n = f.conv(.trunc, f.select(f.icmp(.eq, a, b), f.iconst(.i64, top + 50), f.iconst(.i64, 0)), to: w)
                f.ret([sum(f, .ssubo, n, k(f, 100))])
            }
        }
        /// while i < j { i += 1; j -= 1 }, tested before and at the end, as `reverse()` has it.
        func meet(_ f: CgFunction, _ a: Int32, _ b: Int32, first: CgCC, again: CgCC, _ down: Int64 = 1, isTurned: Bool = false, mid: (Int32) -> Void = { _ in }) {
            let h = f.block(), i = f.param(h, w), j = f.param(h, w), out = f.block()
            f.br(f.icmp(first, a, b), h, [a, b], out, [])
            f.start(h)
            f.store(i, f.symaddr(f.module.symbol("g")))
            let x = sum(f, .saddo, i, k(f, 1)), y = sum(f, .ssubo, j, k(f, down))
            mid(x)
            f.br(isTurned ? f.icmp(again.swapped, y, x) : f.icmp(again, x, y), h, [x, y], out, [])
            f.start(out); f.ret([k(f, 0)])
        }
        check("i < j on every edge, \(w.name)", w, left: 0) { f, a, b in meet(f, a, b, first: .slt, again: .slt) }
        check("i < j on every edge, turned, \(w.name)", w, left: 0) { f, a, b in meet(f, a, b, first: .slt, again: .slt, isTurned: true) }
        check("i <= j at first, \(w.name)", w, left: 2) { f, a, b in meet(f, a, b, first: .sle, again: .slt) }
        check("i <= j after that, \(w.name)", w, left: 2) { f, a, b in meet(f, a, b, first: .slt, again: .sle) }
        check("i < j without signs, \(w.name)", w, left: 2) { f, a, b in meet(f, a, b, first: .ult, again: .ult) }
        check("i < j, but only once with signs, \(w.name)", w, left: 2) { f, a, b in meet(f, a, b, first: .slt, again: .ult) }
        check("i > j, \(w.name)", w, left: 2) { f, a, b in meet(f, a, b, first: .sgt, again: .sgt) }
        check("i < j, by 2, \(w.name)", w, left: 1) { f, a, b in meet(f, a, b, first: .slt, again: .slt, 2) }
        check("while i < b, tested at the end, \(w.name)", w, left: 0) { f, a, b in
            let h = f.block(), i = f.param(h, w), out = f.block()
            f.br(f.icmp(.slt, a, b), h, [a], out, [])
            f.start(h); f.store(i, f.symaddr(f.module.symbol("g")))
            let n = sum(f, .saddo, i, k(f, 1))
            f.br(f.icmp(.slt, n, b), h, [n], out, [])
            f.start(out); f.ret([a])
        }
        // The test with something else; whether the way into the loop says i < j.
        let ways: [(String, Bool, (CgFunction, Int32, Int32, Int32) -> (Int32, Bool))] = [
            ("i < j && c", true, { f, i, j, c in (f.bin(.and, f.icmp(.slt, i, j), c), true) }),
            ("not (i < j && c)", false, { f, i, j, c in (f.bin(.and, f.icmp(.slt, i, j), c), false) }),
            ("not (i >= j || c)", true, { f, i, j, c in (f.bin(.or, c, f.icmp(.sge, i, j)), false) }),
            ("i < j || c", false, { f, i, j, c in (f.bin(.or, c, f.icmp(.slt, i, j)), true) }),
            ("!(i >= j || c)", true, { f, i, j, c in (f.bin(.xor, f.bin(.or, f.icmp(.sge, i, j), c), f.iconst(.i1, 1)), true) }),
            ("!(i < j || c)", false, { f, i, j, c in (f.bin(.xor, f.bin(.or, f.icmp(.slt, i, j), c), f.iconst(.i1, 1)), true) }),
        ]
        for (name, isKnown, test) in ways {
            check("a loop while \(name), \(w.name)", w, left: isKnown ? 0 : 2) { f, a, b in
                let h = f.block(), i = f.param(h, w), j = f.param(h, w), out = f.block(), g = f.symaddr(f.module.symbol("g"))
                func go(_ x: Int32, _ y: Int32) {
                    let (c, isTrue) = test(f, x, y, f.icmp(.eq, f.load(w, g, volatile: true), k(f, 3)))
                    if isTrue { f.br(c, h, [x, y], out, []) } else { f.br(c, out, [], h, [x, y]) }
                }
                go(a, b)
                f.start(h); go(sum(f, .saddo, i, k(f, 1)), sum(f, .ssubo, j, k(f, 1)))
                f.start(out); f.ret([a])
            }
        }
        check("another way round without the test, \(w.name)", w, left: 1) { f, a, b in
            let h = f.block(), i = f.param(h, w), out = f.block(), x = f.block(), g = f.symaddr(f.module.symbol("g"))
            f.br(f.icmp(.slt, a, b), h, [a], out, [])
            f.start(h); f.store(i, g)
            let n = sum(f, .saddo, i, k(f, 1))
            f.br(f.icmp(.slt, n, b), h, [n], x, [])
            f.start(x); f.br(f.icmp(.eq, f.load(w, g, 8), b), h, [n], out, [])
            f.start(out); f.ret([a])
        }
        check("another bound at the end, \(w.name)", w, left: 1) { f, a, b in
            let h = f.block(), i = f.param(h, w), out = f.block(), g = f.symaddr(f.module.symbol("g"))
            f.br(f.icmp(.slt, a, b), h, [a], out, [])
            f.start(h)
            let n = sum(f, .saddo, i, k(f, 1))
            f.br(f.icmp(.sle, n, f.load(w, g, volatile: true)), h, [n], out, [])
            f.start(out); f.ret([a])
        }
        // Round again, or in at all, only if it is the bound.
        for isInside in [true, false] {
            check("the other side of the test, \(isInside ? "at the end" : "before"), \(w.name)", w, left: 1) { f, a, b in
                let h = f.block(), i = f.param(h, w), go = f.block(), out = f.block()
                f.trapif(f.icmp(isInside ? .sge : .sgt, a, b))
                if isInside { f.jump(go) } else { f.br(f.icmp(.eq, a, b), go, [], out, []) }
                f.start(go); f.jump(h, [a])
                f.start(h)
                let n = sum(f, .saddo, i, k(f, 1))
                if isInside { f.br(f.icmp(.eq, n, b), h, [n], out, []) } else { f.br(f.icmp(.eq, n, b), out, [], h, [n]) }
                f.start(out); f.ret([a])
            }
        }
        // n is small where i is used, but i is the n from the time before, which may have come
        // the other way round.
        for isSkipped in [false, true] {
            check("the value from the last time round, \(isSkipped), \(w.name)", w, left: isSkipped ? 1 : 0) { f, a, b in
                let h = f.block(), i = f.param(h, w), body = f.block(), big = f.block(), out = f.block(), g = f.symaddr(f.module.symbol("g"))
                f.jump(h, [k(f, 0)])
                f.start(h)
                let n = f.bin(.xor, f.bin(.mul, i, a), b)
                f.br(f.icmp(.slt, n, k(f, 10)), body, [], big, [])
                f.start(body); f.store(sum(f, .saddo, i, k(f, 100)), g); f.jump(h, [n])
                f.start(big)
                if isSkipped { f.br(f.icmp(.eq, f.load(w, g, 8), b), h, [n], out, []) } else { f.jump(out) }
                f.start(out); f.ret([n])
            }
        }
        /// i goes up by 5 from a >= 0, j down by 5 from b (<= 100 if `isBounded`), while i < j.
        /// i + 5 is fine because j only goes down, and j - 5 because i only goes up.
        func converge(_ f: CgFunction, _ a: Int32, _ b: Int32, isBounded: Bool = true, isEarly: Bool = false, wraps: Bool = false) {
            let h = f.block(), i = f.param(h, w), j = f.param(h, w), out = f.block(), body = f.block()
            f.trapif(f.icmp(.slt, a, k(f, 0)))
            if isBounded { f.trapif(f.icmp(.sgt, b, k(f, 100))) }
            func up() -> Int32 { wraps ? f.bin(.add, i, k(f, 5)) : sum(f, .saddo, i, k(f, 5)) }
            f.jump(h, [a, b])
            f.start(h)
            var n: Int32 = 0
            if isEarly { n = up() }
            f.br(f.icmp(.slt, i, j), body, [], out, [])
            f.start(body)
            let d = sum(f, .ssubo, j, k(f, 5))
            if !isEarly { n = up() }
            f.jump(h, [n, d])
            f.start(out); f.ret([f.bin(.xor, i, j)])
        }
        check("two counters, each check gone because of the other, \(w.name)", w, left: 0, runs: true) { f, a, b in converge(f, a, b) }
        check("two counters, one from anywhere, \(w.name)", w, left: 1, runs: true) { f, a, b in converge(f, a, b, isBounded: false) }
        // What proves i + 5 is only asked after it: that check stays, and the other goes because it does.
        check("two counters, a sum before the test, \(w.name)", w, left: 1, runs: true) { f, a, b in converge(f, a, b, isEarly: true) }
        check("two counters, one sum isn't checked, before the test, \(w.name)", w, left: 1, runs: true) { f, a, b in converge(f, a, b, isEarly: true, wraps: true) }
        /// A loop with two ways in, to `x` and to `y`, neither of which dominates the other: i < b
        /// is asked in x, and i + 1 is right after it (`inX`) or in y.
        func twoWays(_ f: CgFunction, _ a: Int32, _ b: Int32, inX: Bool) {
            let x = f.block(), i = f.param(x, w), y = f.block(), j = f.param(y, w), out = f.block(), on = f.block()
            f.br(f.icmp(.slt, f.bin(.xor, a, b), k(f, 0)), x, [a], y, [a])
            f.start(x); f.br(f.icmp(.slt, i, b), on, [], out, [])
            f.start(on); f.jump(y, [inX ? sum(f, .saddo, i, k(f, 1)) : i])
            f.start(y)
            let n = inX ? j : sum(f, .saddo, j, k(f, 1))
            f.br(f.icmp(.eq, n, k(f, 77)), out, [], x, [n])
            f.start(out); f.ret([b])
        }
        check("a loop with two ways in, the sum after the test, \(w.name)", w, left: 0) { f, a, b in twoWays(f, a, b, inX: true) }
        check("a loop with two ways in, a way past the test, \(w.name)", w, left: 1, runs: true) { f, a, b in twoWays(f, a, b, inX: false) }
        // The same, but the test and the sum are about one value, from before the loop.
        for isSum in [true, false] { check("a loop with two ways in, a test beside the way, \(isSum ? "a + 1" : "b - a"), \(w.name)", w, left: 1, runs: true) { f, a, b in
            let x = f.block(), y = f.block(), n = f.param(y, w), on = f.block(), out = f.block()
            f.br(f.icmp(.slt, f.bin(.xor, a, b), k(f, 0)), x, [], y, [k(f, 0)])
            f.start(x); f.br(f.icmp(isSum ? .slt : .ult, a, b), on, [], out, [])
            f.start(on); f.jump(y, [k(f, 1)])
            f.start(y)
            let v = isSum ? sum(f, .saddo, a, k(f, 1)) : sum(f, .usubo, b, a)
            f.br(f.icmp(.eq, f.bin(.xor, v, n), b), out, [], x, [])
            f.start(out); f.ret([b])
        } }
        // a + 1 >= 1 is only true after the check that says so.
        check("a sum is used before its check, \(w.name)", w, left: 2, runs: true) { f, a, b in
            f.trapif(f.icmp(.slt, a, k(f, 0)))
            let (x, o) = f.checked(.saddo, a, k(f, 1)), y = sum(f, .ssubo, x, k(f, 1))
            f.trapif(o); f.ret([y])
        }
        check("a sum is used after its check, \(w.name)", w, left: 1, runs: true) { f, a, b in
            f.trapif(f.icmp(.slt, a, k(f, 0)))
            f.ret([f.bin(.xor, sum(f, .ssubo, sum(f, .saddo, a, k(f, 1)), k(f, 2)), b)])
        }
    }
}
