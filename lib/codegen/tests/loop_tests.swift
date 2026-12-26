// Loops are turned round (turn.swift): no round has a jump that only goes back. Each is run, too, in the evaluator and as machine code.

func loopTests(_ t: Tests) {
    t.section("loops turned round")
    let i64 = CgType.i64
    /// `f` is (arena of 64 bytes, a, b) -> i64; `back`: the jumps back that are left; `tests`: written
    /// twice; `hoisted`: blocks whose moves are now in front of the condition.
    func check(_ name: String, back: Int, tests: Int, hoisted: Int, _ rounds: [(UInt64, UInt64)] = [(0, 0), (1, 1), (5, 9), (9, 5), (31, 7), (7, 31)], _ build: (CgModule, CgFunction) throws(CgError) -> Void) {
        var o = CgOptions(); o.check = true
        let m = CgModule(o), p = TProgram(m), f = CgFunction(m)
        do throws(CgError) {
            f.begin(symbol: m.symbol("f"), sig: try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64), CgParam(.f64)], [.i64])))
            try build(m, f)
            try m.compile(f); p.know(f)
        } catch { t.check(false, name, error.message); return }
        t.check(m.stats.jumpsBack == back, "\(name): jumps back", "\(m.stats.jumpsBack), want \(back)")
        t.check(m.stats.turnedTests == tests && m.stats.hoistedMoves == hoisted, "\(name): what was done", "\(m.stats.turnedTests) tests, \(m.stats.hoistedMoves) hoisted, want \(tests), \(hoisted)")
        if let e = p.link() { t.check(false, "\(name): link", e); return }
        for (a, b) in rounds {
            let e = ttCompare(p, f.symbol, TInput(a: a, b: b, c: 0), arena: (0..<64).map { $0 == 40 ? 3 : 0 })
            t.check(e == nil, "\(name): \(a), \(b)", e ?? "")
        }
    }
    func add(_ f: CgFunction, _ a: Int32, _ n: Int64) -> Int32 { f.bin(.add, a, f.iconst(i64, n)) }

    check("the test at the top", back: 0, tests: 1, hoisted: 0) { (m, f) throws(CgError) in
        let h = f.block(), b = f.block(), out = f.block(), i = f.param(h, i64), s = f.param(h, i64)
        f.jump(h, [f.iconst(i64, 0), f.arg(2)])
        f.start(h); f.br(f.icmp(.ult, i, f.arg(1)), b, [], out, [])
        f.start(b); f.jump(h, [add(f, i, 1), f.bin(.xor, f.bin(.mul, s, f.arg(2)), i)])
        f.start(out); f.ret([s])
    }
    // RamDisk.writeSectors: is there a byte that isn't 0?
    check("a search, with two ways out", back: 0, tests: 1, hoisted: 0) { (m, f) throws(CgError) in
        let h = f.block(), b = f.block(), on = f.block(), none = f.block(), found = f.block(), i = f.param(h, i64)
        f.jump(h, [f.iconst(i64, 0)])
        f.start(h); f.br(f.icmp(.eq, i, f.iconst(i64, 64)), none, [], b, [])
        f.start(b)
        let x = f.load(.i8, f.bin(.add, f.arg(0), i))
        f.br(f.icmp(.ne, x, f.iconst(.i8, 0)), found, [], on, [])
        f.start(on); f.jump(h, [add(f, i, 1)])
        f.start(none); f.ret([f.arg(1)])
        f.start(found); f.ret([f.bin(.add, i, f.arg(2))])
    }
    check("one in the other", back: 0, tests: 2, hoisted: 0) { (m, f) throws(CgError) in
        let h = f.block(), h2 = f.block(), b2 = f.block(), next = f.block(), first = f.block(), out = f.block()
        let i = f.param(h, i64), s = f.param(h, i64), j = f.param(h2, i64), s2 = f.param(h2, i64)
        f.jump(h, [f.iconst(i64, 0), f.arg(2)])
        f.start(h); f.br(f.icmp(.ult, i, f.arg(1)), first, [], out, [])
        f.start(first); f.jump(h2, [i, s])
        f.start(h2); f.br(f.icmp(.ult, j, f.arg(2)), b2, [], next, [])
        f.start(b2); f.jump(h2, [add(f, j, 1), f.bin(.xor, f.bin(.mul, s2, f.arg(1)), j)])
        f.start(next); f.jump(h, [add(f, i, 1), add(f, s2, 5)])
        f.start(out); f.ret([s])
    }
    // The way out is after half of the round.
    check("a test in the middle", back: 0, tests: 1, hoisted: 0) { (m, f) throws(CgError) in
        let h = f.block(), b = f.block(), out = f.block(), i = f.param(h, i64), s = f.param(h, i64)
        f.jump(h, [f.iconst(i64, 0), f.arg(2)])
        f.start(h)
        let s1 = f.bin(.mul, s, f.iconst(i64, 31))
        f.br(f.icmp(.uge, i, f.arg(1)), out, [], b, [])
        f.start(b); f.jump(h, [add(f, i, 1), f.bin(.xor, s1, i)])
        f.start(out); f.ret([s1])
    }
    // One half falls into the test; the other one jumps down to it.
    check("two halves", back: 0, tests: 1, hoisted: 0) { (m, f) throws(CgError) in
        let h = f.block(), b = f.block(), odd = f.block(), even = f.block(), out = f.block(), i = f.param(h, i64), s = f.param(h, i64)
        f.jump(h, [f.iconst(i64, 0), f.arg(2)])
        f.start(h); f.br(f.icmp(.ult, i, f.arg(1)), b, [], out, [])
        f.start(b)
        let n = add(f, i, 1)
        f.br(f.icmp(.eq, f.bin(.and, f.bin(.xor, i, s), f.iconst(i64, 1)), f.iconst(i64, 0)), even, [], odd, [])
        f.start(odd); f.jump(h, [n, f.bin(.mul, s, f.arg(2))])
        f.start(even); f.jump(h, [n, add(f, s, 77)])
        f.start(out); f.ret([s])
    }

    // The test at the bottom. The loop's values change places every round, so there are moves.
    // (What is stored last is compared, too: it is in the arena.)
    check("moves for the next round", back: 0, tests: 0, hoisted: 1) { (m, f) throws(CgError) in
        let h = f.block(), out = f.block(), n = f.param(h, i64), a = f.param(h, i64), b = f.param(h, i64)
        f.jump(h, [f.bin(.and, f.arg(1), f.iconst(i64, 31)), f.arg(1), f.arg(2)])
        f.start(h)
        let left = f.bin(.sub, n, f.iconst(i64, 1))
        f.store(a, f.arg(0), 8)
        f.br(f.icmp(.sgt, left, f.iconst(i64, 0)), h, [left, b, a], out, [])
        f.start(out); f.ret([f.load(i64, f.arg(0), 16)])
    }
    // The same, but what they write is read after the loop: they stay on their way.
    check("moves that the way out would see", back: 1, tests: 0, hoisted: 0) { (m, f) throws(CgError) in
        let h = f.block(), out = f.block(), n = f.param(h, i64), a = f.param(h, i64), b = f.param(h, i64)
        f.jump(h, [f.bin(.and, f.arg(1), f.iconst(i64, 31)), f.arg(1), f.arg(2)])
        f.start(h)
        let left = f.bin(.sub, n, f.iconst(i64, 1))
        f.br(f.icmp(.sgt, left, f.iconst(i64, 0)), h, [left, b, a], out, [])
        f.start(out); f.ret([f.bin(.add, f.bin(.mul, a, f.iconst(i64, 3)), b)])
    }
    // Much work before the test isn't written twice.
    check("a long test", back: 1, tests: 0, hoisted: 0) { (m, f) throws(CgError) in
        let h = f.block(), b = f.block(), out = f.block(), i = f.param(h, i64), s = f.param(h, i64)
        f.jump(h, [f.iconst(i64, 0), f.arg(2)])
        f.start(h)
        var x = s
        for k in 0..<6 { x = f.bin(.xor, f.bin(.mul, x, f.iconst(i64, 31)), f.load(i64, f.arg(0), Int64(8 * k))) }
        f.br(f.icmp(.ult, i, f.arg(1)), b, [], out, [])
        f.start(b); f.jump(h, [add(f, i, 1), x])
        f.start(out); f.ret([x])
    }

    // What allocation rarely leaves, by hand: a loop whose condition goes to block 3 for the next
    // round and to 2 for the way out, both only there for their moves (at gaps 18 and 14).
    // The condition's own gap is 8.
    func turned(_ name: String, _ before: [(Int32, Int32, Int32)], want: [(Int32, Int32, Int32)]) {
        let m = CgMIR(), moves = CgVec<CgMove>()
        func block(depth: Int32, _ insts: [CgMInst], to: [Int32]) {
            var b = CgMBlock()
            b.first = Int32(m.insts.count); b.count = Int32(insts.count) + 1; b.depth = depth
            b.succStart = Int32(m.succs.count); b.succCount = Int32(to.count)
            m.insts.append(CgMInst(.head)); for x in insts { m.insts.append(x) }
            for s in to { m.succs.append(s) }
            m.blocks.append(b)
        }
        block(depth: 0, [CgMInst(.jmp, imm: 1)], to: [1])
        block(depth: 1, [CgMInst(.cmpRI, size: 8), CgMInst(.jcc, cc: 4, imm: 3), CgMInst(.jmp, imm: 2)], to: [3, 2])
        block(depth: 0, [CgMInst(.jmp, imm: 4)], to: [4])
        block(depth: 1, [CgMInst(.jmp, imm: 1)], to: [1])
        block(depth: 0, [CgMInst(.ret)], to: [])
        m.buildPreds()
        for x in before { moves.append(CgMove(gap: x.0, src: x.1, dst: x.2, vreg: 0)) }
        let turner = CgLoopTurner(m, CgFramePlacer(m))
        turner.run(moves)
        var got = "", wanted = ""
        for k in 0..<moves.count { got += " \(moves[k].gap): \(moves[k].src)->\(moves[k].dst)" }
        for x in want { wanted += " \(x.0): \(x.1)->\(x.2)" }
        t.check(got == wanted, "by hand: " + name, got + ", want" + wanted)
    }
    turned("behind the moves of the way out", [(14, 3, 1), (18, 0, 2)], want: [(8, 0, 2), (14, 3, 1)])
    turned("what the way out moves elsewhere", [(14, 2, 1), (18, 0, 2)], want: [(14, 2, 1), (18, 0, 2)])
    turned("another move is there", [(8, 5, 0), (18, 0, 2)], want: [(8, 5, 0), (18, 0, 2)])
    turned("to a slot", [(18, 0, cgSlotBase)], want: [(18, 0, cgSlotBase)])
    turned("too many", [(18, 0, 1), (18, 1, 2), (18, 2, 3), (18, 3, 0)], want: [(18, 0, 1), (18, 1, 2), (18, 2, 3), (18, 3, 0)])
}
