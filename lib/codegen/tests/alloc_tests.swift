// What the allocator must not do to a loop with registers to spare: loads and stores of the
// frame in every round. That its allocations are right is for the checker and the random programs.

/// Reads and writes of spill slots in the loops of a function, after allocation.
private func ttSlotsInLoops(_ mir: CgMIR, _ moves: CgVec<CgMove>) -> Int {
    var n = 0
    for b in 0..<mir.blocks.count where mir.blocks[b].depth > 0 {
        let x = mir.blocks[b]
        for i in x.first..<(x.first + x.count) {
            let y = mir.insts[i]
            for k in y.opStart..<(y.opStart + Int32(y.opCount)) where mir.operands[k].loc >= cgSlotBase { n += 1 }
        }
        for k in 0..<moves.count where moves[k].gap >= 2 * x.first && moves[k].gap < 2 * (x.first + x.count) {
            if moves[k].src >= cgSlotBase || moves[k].dst >= cgSlotBase { n += 1 }
        }
    }
    return n
}

func allocationTests(_ t: Tests) {
    t.section("loops in registers")
    /// The rounds are run, too: in the evaluator and the machine code.
    func check(_ name: String, slots: Int, _ rounds: [(UInt64, UInt64)], _ build: (CgModule, CgFunction, Int32, Int32) throws(CgError) -> Void) {
        var o = CgOptions(); o.check = true
        let m = CgModule(o), p = TProgram(m)
        var found = -1
        m.compiler.inspect = { f, mir, moves in if m.symbols[Int(f.symbol)].name == "f" { found = ttSlotsInLoops(mir, moves) } }
        let g = CgFunction(m), f = CgFunction(m)
        do throws(CgError) {
            let one = try m.signature(CgSignature(.c, [CgParam(.i64)], [.i64]))
            g.begin(symbol: m.symbol("g"), sig: one)
            g.ret([g.bin(.mul, g.arg(0), g.iconst(.i64, 7))])
            try m.compile(g); p.know(g)
            f.begin(symbol: m.symbol("f"), sig: try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64), CgParam(.f64)], [.i64])))
            try build(m, f, g.symbol, one)
            try m.compile(f); p.know(f)
        } catch { t.check(false, name, error.message); return }
        t.check(found == slots, "\(name): the frame in the loop", "\(found) times, want \(slots)")
        if let e = p.link() { t.check(false, "\(name): link", e); return }
        for (a, b) in rounds {
            let e = ttCompare(p, f.symbol, TInput(a: a, b: b, c: 0), arena: [UInt8](repeating: 9, count: 64))
            t.check(e == nil, "\(name): \(a), \(b)", e ?? "")
        }
    }
    let rounds: [(UInt64, UInt64)] = [(0, 0), (5, 9), (9, 5), (7, 7), (1, 0)]

    // VFSFile.tryWrite's append(contentsOf: repeatElement(0, count:)): two ways out, both to a
    // block with a call, and the pointer isn't used in the block that they leave from.
    check("a fill with two ways out", slots: 0, rounds) { (m, f, g, one) throws(CgError) in
        let i64 = CgType.i64, h = f.block(), more = f.block(), store = f.block(), out = f.block()
        let i = f.param(h, i64), at = f.param(h, i64), n = f.param(out, i64)
        f.jump(h, [f.iconst(i64, 0), f.arg(0)])
        f.start(h); f.br(f.icmp(.eq, i, f.arg(1)), out, [i], more, [])
        f.start(more)
        let next = f.bin(.add, i, f.iconst(i64, 1))
        f.br(f.icmp(.eq, i, f.arg(2)), out, [next], store, [])
        f.start(store)
        f.store(f.iconst(.i8, 0), at)
        f.jump(h, [next, f.bin(.add, at, f.iconst(i64, 1))])
        f.start(out)
        let x = f.call(g, one, [n])
        f.ret([f.bin(.add, f.bin(.add, x, n), f.bin(.xor, f.arg(1), f.arg(2)))])
    }
    // Array(repeating:count:): the test at the bottom, and what the loop only reads comes from
    // before a call.
    check("a fill with values from before a call", slots: 0, rounds) { (m, f, g, one) throws(CgError) in
        let i64 = CgType.i64, first = f.block(), h = f.block(), again = f.block(), out = f.block()
        let i = f.param(h, i64), at = f.param(h, i64)
        let x = f.call(g, one, [f.arg(1)]), n = f.bin(.and, f.arg(1), f.iconst(i64, 15)), value = f.conv(.trunc, f.arg(2), to: .i8)
        f.br(f.icmp(.eq, n, f.iconst(i64, 0)), out, [], first, [])
        f.start(first); f.jump(h, [f.iconst(i64, 0), f.arg(0)])
        f.start(h)
        let next = f.bin(.add, i, f.iconst(i64, 1))
        f.store(value, at)
        let p = f.bin(.add, at, f.iconst(i64, 1))
        f.br(f.icmp(.eq, next, n), out, [], again, [])
        f.start(again); f.jump(h, [next, p])
        f.start(out); f.ret([f.bin(.add, x, f.load(i64, f.arg(0)))])
    }
}
