// The checks themselves: the verifier refuses bad IR, the allocation checker
// notices damaged allocations, and noSSE functions have no SSE in them.

func verifierTests(_ t: Tests) {
    t.section("verifier")
    func refuse(_ label: String, _ why: String, noSSE: Bool = false, sig: CgSignature? = nil,
                _ build: (CgFunction) throws(CgError) -> Void) {
        let m = CgModule(CgOptions(check: true)), f = CgFunction(m)
        do throws(CgError) {
            f.begin(symbol: m.symbol("bad"), sig: try m.signature(sig ?? CgSignature(.swallow, [CgParam(.i64), CgParam(.i32)], [.i64])))
            f.noSSE = noSSE
            try build(f)
            try m.compile(f)
            t.check(false, label, "accepted")
        } catch { t.check(ttContains(error.message, why), label, "said: \(error.message)") }
    }
    refuse("operand types", "operand types") { f in f.ret([f.appendInst(CgInst(op: .add, type: .i64, a: f.arg(0), b: f.arg(1)), 1, .i64)]) }
    refuse("not a value", "not a value") { f in f.ret([f.appendInst(CgInst(op: .add, type: .i64, a: f.arg(0), b: 999), 1, .i64)]) }
    refuse("use before definition", "dominate") { f in f.ret([f.appendInst(CgInst(op: .add, type: .i64, a: f.arg(0), b: 2), 1, .i64)]) }
    refuse("definition on one path only", "dominate") { f in
        let a = f.block(), b = f.block()
        f.br(f.icmp(.eq, f.arg(0), f.iconst(.i64, 0)), a, [], b, [])
        f.start(a)
        let v = f.bin(.add, f.arg(0), f.arg(0))
        f.jump(b)
        f.start(b)
        f.ret([v])
    }
    refuse("no terminator", "no terminator") { f in _ = f.bin(.add, f.arg(0), f.arg(0)) }
    refuse("a block that is never started", "never started") { f in f.jump(f.block()) }
    refuse("block arguments", "block argument count") { f in
        let b = f.block()
        _ = f.param(b, .i64)
        f.jump(b)
        f.start(b)
        f.ret([f.arg(0)])
    }
    refuse("type of a block argument", "type of block argument") { f in
        let b = f.block(), p = f.param(b, .i64)
        f.jump(b, [f.arg(1)])
        f.start(b)
        f.ret([p])
    }
    refuse("result type", "type of argument") { f in f.ret([f.arg(1)]) }
    refuse("result count", "argument count") { f in f.ret([]) }
    refuse("missing threw flag", "threw flag", sig: CgSignature(.swallow, [CgParam(.i64)], [.i64], canThrow: true)) { f in f.ret([f.arg(0)]) }
    refuse("floats without SSE", "noSSE", noSSE: true) { f in f.ret([f.conv(.fptosi, f.conv(.sitofp, f.arg(0), to: .f64), to: .i64)]) }
    refuse("jump to the entry block", "bad successor") { f in f.jump(0, [f.arg(0), f.arg(1)]) }
    refuse("two instructions with the same operands in the pool", "shares operands") { f in
        let b = f.block(), end = f.block(), p = f.param(end, .i64)
        f.br(f.icmp(.eq, f.arg(0), f.iconst(.i64, 0)), b, [], end, [f.arg(0)])
        let edge = f.insts[f.insts.count - 1].poolStart + 2
        f.start(b); f.appendInst(CgInst(op: .jump, type: .void, poolStart: edge, poolCount: 3), 0, .void)
        f.start(end); f.ret([p])
    }
    refuse("shift of an i1", "operand types") { f in
        let c = f.icmp(.eq, f.arg(0), f.arg(0))
        f.appendInst(CgInst(op: .shl, type: .i1, a: c, b: c), 1, .i1)
        f.ret([f.arg(0)])
    }
    refuse("fround without SSE4.1", "sse41") { f in
        f.appendInst(CgInst(op: .fround, type: .f64, a: f.fconst(1.5)), 1, .f64)
        f.ret([f.arg(0)])
    }
    // Signatures.
    let m = CgModule()
    func bad(_ label: String, _ s: CgSignature) { var ok = false; do throws(CgError) { _ = try m.signature(s) } catch { ok = true }; t.check(ok, label) }
    bad("eight integer results", CgSignature(.swallow, [], [CgType](repeating: .i64, count: 8)))
    bad("three C results", CgSignature(.c, [], [.i64, .i64, .i64]))
    bad("a throwing C function", CgSignature(.c, [], [], canThrow: true))
    bad("two selfs", CgSignature(.swallow, [CgParam(.i64, .selfContext), CgParam(.i64, .selfContext)], []))
}

func ttContains(_ s: String, _ p: String) -> Bool {
    let a = Array(s.utf8), b = Array(p.utf8)
    if b.count > a.count { return false }
    for i in 0...(a.count - b.count) { var k = 0; while k < b.count && a[i + k] == b[k] { k += 1 }; if k == b.count { return true } }
    return false
}

/// The same input gives the same bytes, whatever was compiled before.
func repeatTests(_ t: Tests) {
    t.section("repeatable output")
    for seed in 0..<20 {
        var objects: [[UInt8]] = []
        for _ in 0..<2 {
            do throws(CgError) {
                let m = CgModule(), g = Gen(m, seed: UInt64(300 + seed), GenOptions())
                _ = try g.program("p") { _ in }
                objects.append(try m.finish())
            } catch { t.check(false, "seed \(300 + seed)", error.message) }
        }
        t.check(objects.count == 2 && objects[0] == objects[1], "seed \(300 + seed)")
    }
}

/// Random noSSE functions, looked at by wld's instruction walker.
func noSSETests(_ t: Tests) {
    t.section("noSSE")
    var scanned = 0, bytes = 0
    for seed in 0..<60 {
        var opt = GenOptions()
        opt.functions = 6; opt.coroutines = false
        do throws(CgError) {
            let m = CgModule(CgOptions(check: true)), g = Gen(m, seed: UInt64(900 + seed), opt)
            var names: [String] = []
            _ = try g.program("p") { f in if f.noSSE { names.append(m.symbols[Int(f.symbol)].name) } }
            guard let o = asmReadELF(try m.finish()) else { t.check(false, "readable"); return }
            for s in o.sections {
                for n in names where s.name == ".text." + n {
                    scanned += 1; bytes += s.data.count
                    // Jump tables follow the code only in .rodata, so all of it decodes.
                    switch wldFindSIMD(s.data) {
                    case .clean: t.check(true, n)
                    case .simd(let at): t.check(false, "seed \(900 + seed) \(n)", "SIMD at \(at): \(ttHexBytes(Array(s.data[at..<min(at + 12, s.data.count)])))")
                    case .undecodable(let at): t.check(false, "seed \(900 + seed) \(n)", "can't decode at \(at): \(ttHexBytes(Array(s.data[at..<min(at + 12, s.data.count)])))")
                    }
                }
            }
        } catch { t.check(false, "seed \(900 + seed)", error.message) }
    }
    t.check(scanned > 20, "enough noSSE functions")
    print("codegen: noSSE: \(scanned) functions, \(bytes) bytes without SIMD")
}

/// Damage one thing in one function's allocation. Either the checker says so,
/// or the program must still work (the change didn't matter).
func mutationTests(_ t: Tests) {
    t.section("damaged allocations")
    var caught = 0, harmless = 0, nothing = 0, rng = TestRandom(seed: 31)
    let rounds = envInt("CG_DAMAGE") ?? 1500
    for k in 0..<rounds {
        let seed = UInt64(1 + k % 97)
        var opt = GenOptions()
        opt.functions = 3; opt.statements = 7; opt.depth = 2
        let m = CgModule(CgOptions(check: true)), g = Gen(m, seed: seed, opt), p = TProgram(m)
        let victim = rng.below(4), kind = k % 3, pick = rng.next(), other = rng.next()
        var done = false, what = "", index = 0
        m.compiler.inspect = { _, mir, moves in
            defer { index += 1 }
            if index != victim { return }
            // Locations of the same class that the function uses already.
            func swapFor(_ l: Int32) -> Int32 {
                var c: [Int32] = []
                for i in 0..<mir.operands.count { let o = mir.operands[i].loc; if o != l && o >= 0 && (o >= cgSlotBase) == (l >= cgSlotBase) && (o >= 16) == (l >= 16) { c.append(o) } }
                return c.isEmpty ? l : c[Int(other % UInt64(c.count))]
            }
            if kind == 2 {
                if mir.operands.count == 0 { return }
                let i = Int(pick % UInt64(mir.operands.count)), l = mir.operands[i].loc
                if l < 0 { return }
                mir.operands[i].loc = swapFor(l)
                what = "operand \(i): \(l) -> \(mir.operands[i].loc)"
                done = mir.operands[i].loc != l
            } else {
                if moves.count == 0 { return }
                let i = Int(pick % UInt64(moves.count)), x = moves[i]
                if kind == 0 { if x.src < 0 { return }; moves[i].src = x.dst; what = "move \(i) dropped"; done = x.src != x.dst }
                else { moves[i].dst = swapFor(x.dst); what = "move \(i): to \(moves[i].dst), not \(x.dst)"; done = moves[i].dst != x.dst }
            }
        }
        do throws(CgError) {
            let c = try g.program("p") { p.know($0) }
            if !done { nothing += 1; continue }
            p.know(data: g.global, g.globalBytes)
            if let e = p.link() { t.check(false, "link", e); continue }
            var bad: String? = nil
            for r in 0..<4 where bad == nil {
                let arena = (0..<Gen.arenaSize).map { _ in UInt8(truncatingIfNeeded: g.rng.next()) }
                bad = ttCompare(p, c.sym, TInput(a: r == 0 ? 0 : g.rng.next(), b: g.rng.next(), c: 3.5), arena: arena)
                if bad == "" { bad = nil; break }
            }
            t.check(bad == nil, "seed \(seed) function \(victim), \(what): the checker accepted it", bad ?? "")
            harmless += 1
        } catch {
            if ttContains(error.message, "checker") { caught += 1; t.check(true, "caught") } else { t.check(false, "seed \(seed)", error.message) }
        }
    }
    t.check(caught > rounds / 2, "most damage is caught")
    print("codegen: damaged allocations: \(caught) refused by the checker, \(harmless) accepted and harmless, \(nothing) had nothing to damage")
}
