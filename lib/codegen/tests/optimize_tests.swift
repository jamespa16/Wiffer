// What the optimizer (optimizer.swift) must do and must not do, on functions small enough
// to say so. That it keeps the meaning is for the random programs, whose evaluator runs
// the function as it was built.

/// How often each operation is in the reachable blocks.
func ttOps(_ f: CgFunction) -> (CgOp) -> Int {
    let cfg = CgCFG()
    cfg.build(f, layout: false)
    var n = [Int](repeating: 0, count: 256)
    for k in 0..<cfg.order.count {
        let b = f.blocks[cfg.order[k]]
        for i in b.first..<(b.first + b.count) { n[Int(f.insts[i].op.rawValue)] += 1 }
    }
    return { n[Int($0.rawValue)] }
}

func optimizerTests(_ t: Tests) {
    t.section("optimizer")
    func check(_ name: String, _ params: [CgType], _ results: [CgType], _ build: (CgModule, CgFunction) throws(CgError) -> Void,
               _ want: [(CgOp, Int)]) {
        let m = CgModule(CgOptions(check: true)), f = CgFunction(m)
        do throws(CgError) {
            let sig = try m.signature(CgSignature(.c, params.map { CgParam($0) }, results))
            f.begin(symbol: m.symbol("f"), sig: sig)
            try build(m, f)
            try cgVerify(f)
            let before = f.insts.count, g = try CgOptimizer(m).run(f)
            try cgVerify(g)
            let n = ttOps(g)
            for (op, k) in want { t.check(n(op) == k, "\(name): \(cgOpName(op))", "\(n(op)) times, want \(k)\n" + cgDump(g)) }
            t.check(f.insts.count == before, "\(name): the function itself stays as it is")
        } catch { t.check(false, name, error.message) }
    }
    check("a constant decides", [.i64], [.i64], { _, f in
        let a = f.block(), b = f.block()
        f.br(f.icmp(.ne, f.bin(.and, f.iconst(.i64, 0x2000), f.iconst(.i64, 0xe700)), f.iconst(.i64, 0)), a, [], b, [])
        f.start(a); f.ret([f.arg(0)])
        f.start(b); f.ret([f.bin(.mul, f.arg(0), f.arg(0))])
    }, [(.br, 0), (.icmp, 0), (.and, 0), (.mul, 0), (.ret, 1)])
    check("the same check again", [.i64, .i64], [.i64], { _, f in
        f.trapif(f.icmp(.uge, f.arg(0), f.arg(1)))
        let a = f.block(), b = f.block()
        // Its opposite, with the operands the other way around
        f.br(f.icmp(.ugt, f.arg(1), f.arg(0)), a, [], b, [])
        f.start(a); f.trapif(f.icmp(.uge, f.arg(0), f.arg(1))); f.ret([f.arg(0)])
        f.start(b); f.ret([f.arg(1)])
    }, [(.trapif, 1), (.icmp, 1), (.br, 0)])
    check("known in one branch only", [.i64], [.i64], { _, f in
        let a = f.block(), b = f.block(), c = f.iconst(.i64, 7)
        f.br(f.icmp(.eq, f.arg(0), c), a, [], b, [])
        f.start(a); f.ret([f.bin(.add, f.arg(0), c)])       // 14
        f.start(b); f.ret([f.bin(.add, f.arg(0), c)])
    }, [(.add, 1), (.br, 1)])
    check("padding that was written before", [.i64, .i8], [.i64], { _, f in
        f.store(f.iconst(.i8, 7), f.arg(0), 1)
        f.store(f.arg(1), f.arg(0), padding: 1)
        f.store(f.iconst(.i8, 7), f.arg(0), 1)      // not there any more, perhaps
        f.ret([f.arg(0)])
    }, [(.store, 3)])
    check("a slot nobody else sees", [.i64], [.i64], { (m, f) throws(CgError) in
        let s = f.slot(size: 16, align: 8), g = m.symbol("g")
        f.store(f.arg(0), f.slotaddr(s))
        f.store(f.iconst(.i64, 3), f.slotaddr(s), 8)
        f.call(g, try m.signature(CgSignature(.c, [], [])), [])
        f.ret([f.bin(.add, f.load(.i64, f.slotaddr(s)), f.load(.i64, f.slotaddr(s), 8))])
    }, [(.load, 0), (.store, 0), (.call, 1), (.add, 1)])
    check("a slot whose address is given away", [.i64], [.i64], { (m, f) throws(CgError) in
        let s = f.slot(size: 8, align: 8), g = m.symbol("g")
        f.store(f.arg(0), f.slotaddr(s))
        f.call(g, try m.signature(CgSignature(.c, [CgParam(.i64)], [])), [f.slotaddr(s)])
        f.ret([f.load(.i64, f.slotaddr(s))])
    }, [(.load, 1), (.store, 1), (.call, 1)])
    check("two pointers may be the same", [.i64, .i64], [.i64], { _, f in
        let x = f.load(.i64, f.arg(0))
        f.store(f.iconst(.i64, 1), f.arg(1))
        f.store(f.iconst(.i64, 2), f.arg(0), 8)
        f.ret([f.bin(.add, x, f.load(.i64, f.arg(0)))])
    }, [(.load, 2), (.store, 2)])
    check("volatile", [.i64], [.i64], { _, f in
        f.store(f.iconst(.i64, 1), f.arg(0), volatile: true)
        f.store(f.iconst(.i64, 1), f.arg(0), volatile: true)
        _ = f.load(.i64, f.arg(0), volatile: true)
        f.ret([f.load(.i64, f.arg(0), volatile: true)])
    }, [(.load, 2), (.store, 2)])
    check("a branch on what a predecessor passes", [.i64], [.i64], { _, f in
        let a = f.block(), b = f.block(), c = f.block(), p = f.param(c, .i1), x = f.block(), y = f.block()
        f.br(f.icmp(.slt, f.arg(0), f.iconst(.i64, 9)), a, [], b, [])
        f.start(a); f.store(f.arg(0), f.arg(0)); f.jump(c, [f.iconst(.i1, 1)])
        f.start(b); f.store(f.arg(0), f.arg(0), 8); f.jump(c, [f.iconst(.i1, 0)])
        f.start(c); f.br(p, x, [], y, [])
        f.start(x); f.ret([f.iconst(.i64, 1)])
        f.start(y); f.ret([f.arg(0)])
    }, [(.br, 1), (.jump, 0), (.ret, 2)])
    check("a loop keeps what changes", [.i64], [.i64], { _, f in
        let l = f.block(), i = f.param(l, .i64), k = f.param(l, .i64), e = f.block()
        f.jump(l, [f.iconst(.i64, 0), f.arg(0)])
        f.start(l)
        let n = f.bin(.add, i, f.iconst(.i64, 1))
        f.br(f.icmp(.ult, n, k), l, [n, k], e, [])
        f.start(e); f.ret([n])
    }, [(.br, 1), (.add, 1), (.icmp, 1)])
    check("bounds of what isn't negative", [.i64, .i64], [.i64], { _, f in
        let zero = f.iconst(.i64, 0), i = f.bin(.lshr, f.arg(0), f.iconst(.i64, 8))
        f.trapif(f.bin(.or, f.icmp(.slt, i, zero), f.icmp(.sge, i, f.arg(1))))
        // Now arg 1 is above i.
        f.trapif(f.bin(.or, f.icmp(.slt, f.arg(0), zero), f.icmp(.sge, f.arg(0), f.arg(1))))
        f.trapif(f.icmp(.slt, f.arg(1), zero))
        f.ret([f.arg(0)])
    }, [(.trapif, 2), (.icmp, 2), (.or, 0)])
    func subscripts(_ f: CgFunction, assume: Bool, between: () -> Void = {}) {
        let i = f.arg(0)
        f.trapif(f.icmp(.slt, i, f.iconst(.i64, 0)))
        between()
        let n = f.load(.i64, f.arg(1), 16)
        if assume { f.assumeNonNegative(n) }
        f.trapif(f.icmp(.sge, i, n))
        f.trapif(f.icmp(.slt, i, f.iconst(.i64, 0)))
        f.ret([f.load(.i64, f.bin(.add, i, f.arg(1)), 32)])
    }
    check("two bounds, one check", [.i64, .i64], [.i64], { _, f in subscripts(f, assume: true) }, [(.trapif, 1), (.icmp, 1), (.load, 2)])
    check("a count that may be negative", [.i64, .i64], [.i64], { _, f in subscripts(f, assume: false) }, [(.trapif, 2), (.icmp, 2)])
    check("a store between two bounds", [.i64, .i64], [.i64], { _, f in subscripts(f, assume: true) { f.store(f.arg(0), f.arg(1), 64) } }, [(.trapif, 2), (.icmp, 2)])
    check("a load of what was checked", [.i64, .i64], [.i64], { _, f in
        let i = f.arg(0)
        f.trapif(f.icmp(.slt, i, f.iconst(.i64, 0)))
        let n = f.load(.i64, f.bin(.add, i, f.arg(1)))
        f.assumeNonNegative(n)
        f.trapif(f.icmp(.sge, i, n)); f.ret([n])
    }, [(.trapif, 2), (.icmp, 2)])
    check("a bound that isn't negative as the other isn't", [.i64], [.i64], { _, f in
        let i = f.arg(0)
        f.trapif(f.icmp(.slt, i, f.iconst(.i64, 0)))
        f.trapif(f.icmp(.sge, i, f.bin(.ashr, i, f.iconst(.i64, 1)))); f.ret([i])
    }, [(.trapif, 2), (.icmp, 2)])
    check("two conditions", [.i64, .i64], [.i64], { _, f in
        let a = f.block(), b = f.block()
        f.br(f.bin(.and, f.icmp(.ult, f.arg(0), f.arg(1)), f.icmp(.ne, f.arg(1), f.iconst(.i64, 5))), a, [], b, [])
        f.start(a); f.ret([f.arg(0)])
        f.start(b); f.ret([f.arg(1)])
    }, [(.br, 2), (.and, 0), (.icmp, 2)])
    check("a chain of comparisons is a switch", [.i8], [.i8], { _, f in
        // (rawValue: 0, 1, 2, ... -> the case with that number; else 200)
        let end = f.block(), p = f.param(end, .i8)
        for k in 0..<150 {
            let yes = f.block(), no = f.block()
            f.br(f.icmp(.eq, f.arg(0), f.iconst(.i8, Int64(k))), yes, [], no, [])
            f.start(yes); f.jump(end, [f.iconst(.i8, Int64(k))])
            f.start(no)
        }
        f.jump(end, [f.iconst(.i8, 200)])
        f.start(end); f.ret([p])
    }, [(.icmp, 1), (.switch_, 0), (.load, 0)])
    chainTests(t)
    storeTests(t)
    sameTests(t)
    unreachedTests(t)
    temporaryTests(t)
}

/// slots.swift: which temporaries share memory.
private func temporaryTests(_ t: Tests) {
    t.section("temporaries")
    func check(_ name: String, _ want: Int, _ build: (CgFunction, (Int) -> Int32, (Int32) -> Int32) -> Void) {
        let m = CgModule(CgOptions(check: true)), f = CgFunction(m), sharing = CgSlotSharing()
        do throws(CgError) {
            let sig = try m.signature(CgSignature(.c, [CgParam(.i64)], [.i64])), x = m.symbol("x")
            f.begin(symbol: m.symbol("f"), sig: sig)
            build(f, { let a = f.slotaddr(f.slot(size: $0, align: 8, temporary: true)); for k in 0..<($0 / 8) { f.store(f.arg(0), a, Int64(8 * k)) }; return a },
                  { f.call(x, sig, [$0]) })
            try cgVerify(f)
            sharing.run(f)
            try cgVerify(f)
            var used: Set<Int32> = []
            for i in 0..<f.insts.count where f.insts[i].op == .slotaddr { used.insert(f.insts[i].a) }
            t.check(used.count == want, name, "\(used.count) slots, want \(want)")
            try m.compile(f)
        } catch { t.check(false, name, error.message) }
    }
    check("one after the other", 1) { f, new, call in
        let a = new(64), x = call(a), b = new(80), y = call(b)
        f.ret([f.bin(.add, x, y)])
    }
    check("both at once", 2) { f, new, call in
        let a = new(64), b = new(64), x = call(a), y = call(b)
        f.ret([f.bin(.add, x, y)])
    }
    check("a chain of copies", 2) { f, new, call in
        var a = new(64)
        for _ in 0..<5 { let b = new(64); f.store(f.load(.i64, a, 8), b); a = b }
        f.ret([call(a)])
    }
    check("one whose address is stored", 2) { f, new, call in
        let a = new(64); f.store(a, f.arg(0)); let x = call(a), b = new(64), y = call(b)
        f.ret([f.bin(.add, x, y)])
    }
    check("one whose address a block gets", 2) { f, new, call in
        let l = f.block(), p = f.param(l, .i64), a = new(64)
        f.jump(l, [a]); f.start(l)
        let b = new(64), y = call(b)
        f.ret([f.bin(.add, f.load(.i64, p), y)])
    }
    check("one from before a loop, two in it", 2) { f, new, call in
        let l = f.block(), e = f.block(), a = new(64)
        f.jump(l, []); f.start(l)
        let b = new(64), x = call(b), c = new(64), y = call(c), z = f.load(.i64, a, 16)
        f.br(f.icmp(.eq, f.bin(.add, x, y), z), l, [], e, [])
        f.start(e); f.ret([z])
    }
    check("one on each way", 1) { f, new, call in
        let a = f.block(), b = f.block()
        f.br(f.icmp(.eq, f.arg(0), f.iconst(.i64, 0)), a, [], b, [])
        f.start(a); f.ret([call(new(64))])
        f.start(b); f.ret([call(new(48))])
    }
}

/// CgModule.unreached: only what went away with a branch that was decided. (And what an
/// inlined function ignores: inline_tests.swift.)
private func unreachedTests(_ t: Tests) {
    t.section("calls that are never reached")
    func check(_ name: String, _ want: [String], _ build: (CgModule, CgFunction, Int32) throws(CgError) -> Void) {
        let m = CgModule(CgOptions(check: true)), f = CgFunction(m)
        do throws(CgError) {
            let sig = try m.signature(CgSignature(.c, [CgParam(.i64)], [.i64]))
            f.begin(symbol: m.symbol("f"), sig: sig)
            try build(m, f, sig)
            try m.compile(f)
            let got = m.unreached.map { m.symbols[Int($0.from)].name + " " + m.symbols[Int($0.to)].name }
            t.check(got == want, name, "\(got), want \(want)")
        } catch { t.check(false, name, error.message) }
    }
    /// if c { x() } else { y() }
    func diamond(_ f: CgFunction, _ c: Int32, _ x: Int32, _ y: Int32, _ sig: Int32) {
        let a = f.block(), b = f.block()
        f.br(c, a, [], b, [])
        f.start(a); f.ret([f.call(x, sig, [f.arg(0)])])
        f.start(b); f.ret([f.call(y, sig, [f.arg(0)])])
    }
    check("a branch that is decided", ["f y"]) { m, f, sig in diamond(f, f.iconst(.i1, 1), m.symbol("x"), m.symbol("y"), sig) }
    check("one that isn't", []) { m, f, sig in diamond(f, f.icmp(.eq, f.arg(0), f.iconst(.i64, 3)), m.symbol("x"), m.symbol("y"), sig) }
    check("the other way calls it, too", []) { m, f, sig in diamond(f, f.iconst(.i1, 1), m.symbol("x"), m.symbol("x"), sig) }
    check("after a trap", ["f x"]) { m, f, sig in f.trapif(f.iconst(.i1, 1)); f.ret([f.call(m.symbol("x"), sig, [f.arg(0)])]) }
    check("an address, used only there", ["f x"]) { m, f, sig in
        let x = f.symaddr(m.symbol("x")), a = f.block(), b = f.block()
        f.br(f.iconst(.i1, 1), a, [], b, [])
        f.start(a); f.ret([f.arg(0)])
        f.start(b); f.ret([f.bin(.add, x, f.arg(0))])
    }
    check("an address, used elsewhere, too", []) { m, f, sig in
        let x = f.symaddr(m.symbol("x")), a = f.block(), b = f.block()
        f.br(f.iconst(.i1, 1), a, [], b, [])
        f.start(a); f.ret([f.bin(.sub, x, f.arg(0))])
        f.start(b); f.ret([f.bin(.add, x, f.arg(0))])
    }
    // Nothing explains this one: silroute check has to say that x was lost.
    check("an address that nobody uses isn't excused by a branch that is decided", ["f y"]) { m, f, sig in
        _ = f.symaddr(m.symbol("x"))
        let a = f.block(), b = f.block()
        f.br(f.iconst(.i1, 1), a, [], b, [])
        f.start(a); f.ret([f.arg(0)])
        f.start(b); f.ret([f.call(m.symbol("y"), sig, [f.arg(0)])])
    }
    check("a block that nothing leads to: lost before", []) { m, f, sig in
        f.ret([f.arg(0)])
        f.start(f.block()); f.ret([f.call(m.symbol("x"), sig, [f.arg(0)])])
    }
}

/// cgemit.swift: functions that are the same are written once.
private func sameTests(_ t: Tests) {
    t.section("same functions")
    let m = CgModule(CgOptions(check: true)), f = CgFunction(m)
    func add(_ name: String, _ merged: Int, _ build: (Int32) throws(CgError) -> Void) {
        do throws(CgError) {
            let sig = try m.signature(CgSignature(.c, [CgParam(.i64)], [.i64]))
            f.begin(symbol: m.symbol(name), sig: sig)
            try build(sig)
            try m.compile(f)
            t.check(m.stats.mergedFunctions == merged, name, "\(m.stats.mergedFunctions) merged, want \(merged)")
        } catch { t.check(false, name, error.message) }
    }
    func calls(_ to: String, _ plus: Int64) -> (Int32) throws(CgError) -> Void {
        { (sig) throws(CgError) in f.ret([f.bin(.add, f.call(m.symbol(to), sig, [f.arg(0)]), f.iconst(.i64, plus))]) }
    }
    func triple(_ sig: Int32) throws(CgError) { f.ret([f.bin(.mul, f.arg(0), f.iconst(.i64, 77))]) }
    add("a", 0, triple); add("b", 1, triple)
    add("calls something", 1, calls("x", 1)); add("calls something else", 1, calls("y", 1)); add("adds something else", 1, calls("x", 2))
    add("calls it, too", 2, calls("x", 1))
    add("calls itself", 2, calls("calls itself", 3)); add("calls itself, too", 3, calls("calls itself, too", 3))
    add("calls a", 3, calls("a", 1)); add("calls b, which is a", 4, calls("b", 1))
    do throws(CgError) { t.check(try m.finish().count > 0, "the object") } catch { t.check(false, "the object", error.message) }
}

/// stores.swift: which stores of constants become one, and which must not.
private func storeTests(_ t: Tests) {
    t.section("stores of constants")
    func check(_ name: String, _ want: [CgType], _ build: (CgModule, CgFunction) throws(CgError) -> Void) {
        let m = CgModule(CgOptions(check: true)), f = CgFunction(m)
        do throws(CgError) {
            f.begin(symbol: m.symbol("f"), sig: try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64)], [.i64])))
            try build(m, f)
            let g = try CgOptimizer(m).run(f)
            CgStoreMerger().run(g)
            try cgVerify(g)
            var got: [CgType] = []
            for i in 0..<g.insts.count where g.insts[i].op == .store { got.append(g.insts[i].type) }
            t.check(got == want, name, cgDump(g))
        } catch { t.check(false, name, error.message) }
    }
    func zero(_ f: CgFunction, _ t: CgType, _ at: Int64, _ v: Int64 = 0) { f.store(f.iconst(t, v), f.arg(0), at) }
    check("fields of zeros", [.v128, .v128, .i16]) { _, f in
        for k in 0..<4 { zero(f, .i64, Int64(8 * k)) }
        zero(f, .i8, 33); zero(f, .i8, 32)
        f.ret([f.arg(1)])
    }
    check("bytes that make a number", [.i32]) { _, f in
        for k in 0..<4 { zero(f, .i8, Int64(k), Int64(k + 1)) }
        f.ret([f.arg(1)])
    }
    check("a load of one between them", [.i64, .i64]) { _, f in
        zero(f, .i64, 0)
        let v = f.load(.i64, f.arg(1))
        zero(f, .i64, 8)
        f.ret([v])
    }
    check("a trap between them", [.i64, .i64]) { _, f in
        zero(f, .i64, 0)
        f.trapif(f.icmp(.eq, f.arg(1), f.iconst(.i64, 9)))
        zero(f, .i64, 8)
        f.ret([f.arg(1)])
    }
    check("a call between them", [.i64, .i64]) { (m, f) throws(CgError) in
        zero(f, .i64, 0)
        f.call(m.symbol("g"), try m.signature(CgSignature(.c, [], [])), [])
        zero(f, .i64, 8)
        f.ret([f.arg(1)])
    }
    check("a copy of fields", [.v128, .i64]) { _, f in
        let list: [(CgType, Int64, Int)] = [(.i8, 0, 1), (.i16, 2, 4), (.i64, 8, 0), (.i32, 16, 0), (.i32, 20, 0)]
        let v = list.map { f.load($0.0, f.arg(1), $0.1) }
        for k in 0..<5 { f.store(v[k], f.arg(0), list[k].1, padding: list[k].2) }
        f.ret([f.arg(1)])
    }
    check("a copy whose gap is somebody's", [.i8, .i16, .i64]) { _, f in
        let list: [(CgType, Int64)] = [(.i8, 0), (.i16, 2), (.i64, 8)], v = list.map { f.load($0.0, f.arg(1), $0.1) }
        for k in 0..<3 { f.store(v[k], f.arg(0), list[k].1) }
        f.ret([f.arg(1)])
    }
    check("a copy by turns: they may overlap", [.i64, .i64]) { _, f in
        for k in 0..<2 { f.store(f.load(.i64, f.arg(1), Int64(8 * k)), f.arg(0), Int64(8 * k)) }
        f.ret([f.arg(1)])
    }
    check("a gap between them", [.i64, .i64]) { _, f in
        zero(f, .i64, 0); zero(f, .i64, 16)
        f.ret([f.arg(1)])
    }
}

/// Random chains of comparisons and switches with one value, whose cases pass constants on
/// (all the same, going up with the value, two of them, any) or do different things.
private func chainTests(_ t: Tests) {
    t.section("chains")
    var rng = UInt64(0x51ce_77a1)
    func random(_ n: Int) -> Int { rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17; return Int(rng >> 8) % n }
    var switches = 0, tables = 0
    for round in 0..<300 {
        let m = CgModule(CgOptions(check: true)), p = TProgram(m), f = CgFunction(m)
        do throws(CgError) {
            let sig = try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64), CgParam(.f64)], [.i64]))
            let entry = m.symbol("chain")
            f.begin(symbol: entry, sig: sig)
            let types: [CgType] = [.i8, .i16, .i32, .i64], type = types[random(4)], want = types[random(4)]
            let v = type == .i64 ? f.arg(1) : f.conv(.trunc, f.arg(1), to: type)
            let n = 1 + random(random(3) == 0 ? 90 : 12), low = random(3) == 0 ? 0 : random(5) == 0 ? -3 : random(120)
            let step = random(4) == 0 ? 1 + random(9) : 1, gaps = random(3) == 0, isSwitch = random(4) == 0, kind = random(5), base = Int64(random(1 << 20))
            var keys: [Int] = []
            for k in 0..<n where !(gaps && random(4) == 0) { keys.append(low + k * step) }
            if random(3) == 0 { for k in 0..<keys.count { keys.swapAt(k, random(keys.count)) } }
            if random(6) == 0 && !isSwitch { keys.append(keys.first ?? 1) }
            let end = f.block(), q = f.param(end, want), r = f.param(end, .i1)
            func pass(_ k: Int) {
                let i = Int64(k)
                let x: Int64 = kind == 0 ? base : kind == 1 ? base &+ i : kind == 2 ? (k % 3 == 0 ? base : 7) : i &* 0x9e37_79b9 ^ i << 40
                if kind == 4 && k % 7 == 3 { f.ret([f.iconst(.i64, x)]) } else { f.jump(end, [f.iconst(want, x), f.iconst(.i1, k % 5 == 0 ? 1 : 0)]) }
            }
            if isSwitch {
                var blocks: [(Int64, CgBlockID)] = []
                for k in keys {
                    let mask: Int64 = type == .i64 ? -1 : 1 << Int64(type.bits) - 1
                    var isNew = true
                    for (other, _) in blocks where (other ^ Int64(k)) & mask == 0 { isNew = false }
                    if isNew { blocks.append((Int64(k), f.block())) }
                }
                let d = f.block()
                f.switch_(v, blocks, default: d)
                for (k, b) in blocks { f.start(b); pass(Int(k)) }
                f.start(d); pass(1000 + random(5))
            } else {
                for k in keys {
                    let yes = f.block(), no = f.block(), c = f.iconst(type, Int64(k))
                    if random(4) == 0 { f.br(f.icmp(.ne, v, c), no, [], yes, []) } else { f.br(f.icmp(.eq, v, c), yes, [], no, []) }
                    f.start(yes); pass(k)
                    f.start(no)
                }
                if random(3) == 0 { f.store(v, f.arg(0)) }
                pass(1000 + random(5))
            }
            f.start(end)
            let wide = want == .i64 ? q : f.conv(.zext, q, to: .i64)
            f.ret([f.bin(.add, f.bin(.mul, wide, f.iconst(.i64, 3)), f.conv(.zext, r, to: .i64))])
            p.know(f)
            let g = try CgOptimizer(m).run(f), ops = ttOps(g)
            switches += ops(.switch_); tables += ops(.load)
            try m.compile(f)
            if let e = p.link() { t.check(false, "round \(round)", e); continue }
            var inputs = [UInt64(1) << 40, ~0, 0, 0x80, 0xff, 0x8000]
            for k in (keys.min() ?? 0) - 2 ... (keys.max() ?? 0) + 2 { inputs.append(UInt64(bitPattern: Int64(k))) }
            var error: String? = nil
            for a in inputs where error == nil {
                if let e = ttCompare(p, entry, TInput(a: a, b: 0, c: 0), arena: [UInt8](repeating: 1, count: 16)) { error = "\(hex64(a)): " + e }
            }
            t.check(error == nil, "round \(round)", (error ?? "") + "\n" + cgDump(f) + cgDump(g))
        } catch { t.check(false, "round \(round)", error.message) }
    }
    t.check(switches > 20 && tables > 20, "both switches and tables", "\(switches), \(tables)")
}
