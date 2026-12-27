// Host tests for lib/codegen. Every program runs three ways: the reference
// evaluator (ir_eval.swift), the emitted code in the x86-64 interpreter
// (x86_interp.swift), and, for a batch per run, the emitted code in QEMU
// (qemu_tests.swift). The allocation checker runs on every function.

let ttBase: UInt64 = 0x20_0000, ttSize = 1 << 22, ttArena: UInt64 = 0x48_0000

/// A linked program and the evaluator that knows its functions.
final class TProgram {
    let m: CgModule
    let ev = Evaluator(size: 1 << 20)
    var linked = WLDOutput()
    var machine: XMachine? = nil
    /// The object file, once linked.
    var object: [UInt8] = []
    var datas: [(Int32, [UInt8])] = []
    private var nextData: UInt64 = 0x11_0000

    init(_ m: CgModule) { self.m = m }

    func know(_ f: CgFunction) {
        ev.functions[f.symbol] = f
        let a = 0x7000_0000 + UInt64(f.symbol) * 16
        ev.symbolAddress[f.symbol] = a
        ev.functionAt[a] = f.symbol
    }
    func know(data s: Int32, _ bytes: [UInt8]) {
        ev.symbolAddress[s] = nextData
        for (i, b) in bytes.enumerated() { ev.write(nextData + UInt64(i), 1, UInt64(b)) }
        datas.append((s, bytes))
        nextData += UInt64(bytes.count + 63) & ~63
    }
    func link() -> String? {
        do throws(CgError) {
            if m.usesWideDivision {
                let (sym, sig) = try m.wideDivision(), f = CgFunction(m)
                f.begin(symbol: sym, sig: sig)
                cgBuildWideDivision(f)
                know(f)
            }
            let obj = try m.finish()
            object = obj
            do throws(WLDError) {
                linked = try wldLink([WLDInput(name: "t.o", bytes: obj)], WLDOptions())
            } catch { return "link: \(error.message)" }
        } catch { return error.message }
        let x = XMachine(base: ttBase, size: ttSize, stack: 1 << 18)
        if !x.loadELF(linked.bytes) { return "image does not load" }
        machine = x
        return nil
    }
}

func ttError(_ s: XStop) -> String {
    switch s {
    case .running: return "running"
    case .returned: return "returned"
    case .trapped: return "trapped"
    case .stepLimit: return "step limit"
    case .error(let e): return e
    }
}
private func ttStop(_ s: EvStop) -> String { if case .error(let e) = s { return e }; return s == .trap ? "trap" : "none" }

/// Programs given up on because the evaluator ran for too long.
nonisolated(unsafe) var ttSkipped = 0
/// Values that went in front of loops in the random programs.
nonisolated(unsafe) var ttHoisted = 0, ttChoices = 0

struct TInput { var a: UInt64; var b: UInt64; var c: Double }

/// Run `entry` (i64 (arena, i64, i64, f64)) in the evaluator and in the
/// interpreter; nil if they agree on the result, the trap and the arena.
func ttCompare(_ p: TProgram, _ entry: Int32, _ x: TInput, arena: [UInt8], evArena: UInt64 = 0x10_4000) -> String? {
    let ev = p.ev, mc = p.machine!
    ev.stop = .none; ev.steps = 0; ev.sp = ev.base + UInt64(ev.size)
    for (i, b) in arena.enumerated() { ev.write(evArena + UInt64(i), 1, UInt64(b)); mc.write(ttArena + UInt64(i), 1, UInt64(b)) }
    let tracing = getenv("CG_TRACE") != nil
    if tracing {
        ev.traceFrom = evArena; ev.traceTo = evArena + UInt64(arena.count); ev.trace = []
        mc.traceFrom = ttArena; mc.traceTo = ttArena + UInt64(arena.count); mc.trace = []
    }
    defer {
        if tracing {
            for k in 0..<max(ev.trace.count, mc.trace.count) {
                let e = k < ev.trace.count ? ev.trace[k] : (0, 0, 0, -1, 0), x = k < mc.trace.count ? mc.trace[k] : (0, 0, 0, 0)
                if e.0 == x.0 && e.1 == x.1 && e.2 == x.2 { continue }
                print("write \(k): evaluator \(p.m.symbols[max(0, Int(e.3))].name) inst \(e.4): [\(e.0)].\(e.1) = \(hex64(e.2)); machine at \(hex64(x.3)): [\(x.0)].\(x.1) = \(hex64(x.2))")
                for j in max(0, k - 6)..<k { print("  before: \(p.m.symbols[Int(ev.trace[j].3)].name) inst \(ev.trace[j].4): [\(ev.trace[j].0)].\(ev.trace[j].1) = \(hex64(ev.trace[j].2)); machine at \(hex64(mc.trace[j].3))") }
                break
            }
        }
    }
    let o = ev.run(entry, [EvValue(lo: evArena), EvValue(lo: x.a), EvValue(lo: x.b), EvValue(lo: x.c.bitPattern)])
    var want: UInt64 = 0
    if case .returned(let r, _) = o { want = r.isEmpty ? 0 : r[0].lo } else if ev.stop == .tooLong { return "" } else if ev.stop != .trap { return "evaluator: \(ttStop(ev.stop))" }

    let name = p.m.symbols[Int(entry)].name
    guard let at = p.linked.symbols[name] else { return "no symbol \(name)" }
    var saved: [UInt64] = []
    for i in 0..<16 { mc.r[i] = 0x1111_1111_1111_1111 &* UInt64(i); mc.xl[i] = 0x7ff4_dead_7f94_dead; mc.xh[i] = 0x7ff4_dead_7f94_dead }
    mc.r[4] = mc.stackHigh - 64
    mc.r[7] = ttArena; mc.r[6] = x.a; mc.r[2] = x.b; mc.xl[0] = x.c.bitPattern
    for i in [3, 4, 5, 12, 13, 14, 15] { saved.append(mc.r[i]) }
    let s = mc.call(at, limit: 40_000_000)
    if ev.stop == .trap {
        if s != .trapped { return "should trap, but \(ttError(s))" }
    } else {
        if s != .returned { return "should return, but \(ttError(s))" }
        if mc.r[0] != want { return "returned \(hex64(mc.r[0])), want \(hex64(want))" }
        for (k, i) in [3, 4, 5, 12, 13, 14, 15].enumerated() where mc.r[i] != saved[k] { return "\(CgReg.name(i)) not restored" }
    }
    for i in 0..<arena.count {
        let g = mc.read(ttArena + UInt64(i), 1), w = ev.read(evArena + UInt64(i), 1)
        if g != w { return "arena byte \(i) is \(g), want \(w)" }
    }
    return nil
}

func ttRandomProgram(_ seed: UInt64, _ opt: GenOptions, _ options: CgOptions) throws(CgError) -> (TProgram, Gen, Int32) {
    let m = CgModule(options), g = Gen(m, seed: seed, opt), p = TProgram(m)
    if let d = getenv("CG_DUMP") {
        let want = String(cString: d)
        m.compiler.inspect = { f, mir, moves in
            if m.symbols[Int(f.symbol)].name != want { return }
            print(cgDump(f)); print(cgDumpMIR(mir))
            for k in 0..<moves.count { let x = moves[k]; print("move gap \(x.gap) (inst \(x.gap / 2)\(x.gap & 1 == 1 ? "+" : "")) \(x.src) -> \(x.dst) v\(x.vreg) \(mir.vregs[x.vreg].type.name)\(mir.vregs[x.vreg].wide ? " wide" : "")") }
        }
    }
    let c = try g.program("p") { p.know($0) }
    p.know(data: g.global, g.globalBytes)
    return (p, g, c.sym)
}

func ttOneSeed(_ seed: UInt64, _ opt: GenOptions, _ options: CgOptions, runs: Int, stats: inout CgStats) -> String? {
    do throws(CgError) {
        let (p, g, entry) = try ttRandomProgram(seed, opt, options)
        if let e = p.link() { return e }
        stats.functions += p.m.stats.functions; stats.irInsts += p.m.stats.irInsts
        stats.codeBytes += p.m.stats.codeBytes; stats.spilledValues += p.m.stats.spilledValues
        stats.reloads += p.m.stats.reloads; stats.lateFrames += p.m.stats.lateFrames; stats.copiedReturns += p.m.stats.copiedReturns
        stats.turnedTests += p.m.stats.turnedTests; stats.hoistedMoves += p.m.stats.hoistedMoves
        ttHoisted += p.m.hoister.count; ttChoices += p.m.hoister.choices
        for k in 0..<runs {
            let x = TInput(a: k == 0 ? 0 : g.rng.next(), b: k == 1 ? ~0 : g.rng.next() >> UInt64(g.rng.below(60)), c: Double(g.rng.below(1000)) - 300.25)
            let arena = (0..<Gen.arenaSize).map { _ in UInt8(truncatingIfNeeded: g.rng.next()) }
            if let e = ttCompare(p, entry, x, arena: arena) { if e.isEmpty { ttSkipped += 1; return nil }; return e }
        }
        return nil
    } catch { return error.message }
}

func libTests(_ t: Tests) {
    smokeTests(t)
    if getenv("CG_SEED") == nil {
        interpreterTests(t)
        cInteropTests(t)
        goldenTests(t)
        objectTests(t)
        verifierTests(t)
        optimizerTests(t)
        rangeTests(t)
        reviewTests(t)
        inlineTests(t)
        allocationTests(t)
        fillTests(t)
        frameTests(t)
        loopTests(t)
        shiftTests(t)
        partTests(t)
        hoistTests(t)
        noSSETests(t)
        repeatTests(t)
        mutationTests(t)
        builtinTests(t)
        expansionTests(t)
        scaleTests(t)
        if getenv("CG_NOQEMU") == nil { qemuTests(t) }
    }
    if getenv("CG_SEED") != nil && getenv("CG_RANGES") != nil { rangeTests(t) } else { randomTests(t) }
}

func envInt(_ name: String) -> Int? {
    guard let p = getenv(name) else { return nil }
    return Int(String(cString: p))
}

private func randomTests(_ t: Tests) {
    t.section("random programs")
    var o = CgOptions()
    o.check = true
    let first = envInt("CG_SEED") ?? 1, count = envInt("CG_COUNT") ?? 400, size = envInt("CG_SIZE") ?? 0
    var stats = CgStats(), bad = 0
    for s in first..<(first + count) {
        var opt = GenOptions()
        switch size > 0 ? size : s % 4 + 1 {
        case 1: opt.functions = 2; opt.statements = 4; opt.depth = 1
        case 2: opt.functions = 3; opt.statements = 6; opt.depth = 2
        case 3: break
        default: opt.functions = 7; opt.statements = 16; opt.depth = 4
        }
        o.framePointers = s % 5 == 0
        o.separateTraps = s % 3 == 0
        o.optimize = s % 5 != 1
        o.inline = s % 2 == 0
        o.mergeTails = s % 6 != 2
        o.inlineLimits.small = s % 4 == 0 ? 10 : 60
        if s % 7 == 0 { o.features = CgFeatures(popcnt: true, lzcnt: true, bmi: true, sse41: true) } else { o.features = CgFeatures() }
        if let e = ttOneSeed(UInt64(s), opt, o, runs: 3, stats: &stats) {
            bad += 1
            t.check(false, "seed \(s)", e)
            if bad > 12 { break }
        } else { t.check(true, "seed \(s)") }
    }
    print("codegen: random: \(stats.functions) functions, \(stats.irInsts) IR instructions, \(stats.codeBytes) bytes, \(stats.spilledValues) spilled, \(stats.reloads) reloads, \(stats.lateFrames) frames made late, \(stats.copiedReturns) returns and \(stats.turnedTests) loop tests written twice, \(stats.hoistedMoves) moves hoisted, \(ttHoisted) values and \(ttChoices) branches in front of loops; \(ttSkipped) programs cut short (too many steps)")
}

private func smokeTests(_ t: Tests) {
    t.section("smoke")
    var o = CgOptions(); o.check = true
    let m = CgModule(o), f = CgFunction(m), p = TProgram(m)
    do throws(CgError) {
        let sig = try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64), CgParam(.f64)], [.i64]))
        let s = m.symbol("smoke")
        f.begin(symbol: s, sig: sig)
        let r = f.bin(.add, f.arg(1), f.bin(.mul, f.arg(2), f.iconst(.i64, 3)))
        f.ret([f.bin(.xor, r, f.load(.i64, f.arg(0), 8))])
        try m.compile(f)
        p.know(f)
    } catch { t.check(false, "compile", error.message); return }
    if let e = p.link() { t.check(false, "link", e); return }
    let e = ttCompare(p, f.symbol, TInput(a: 5, b: 7, c: 0), arena: [UInt8](repeating: 1, count: 64))
    t.check(e == nil, "smoke", e ?? "")
}
