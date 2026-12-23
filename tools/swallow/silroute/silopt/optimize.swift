// silroute object --optimize: lib/silopt's performance and lowering pipelines on what
// swiftc prints before its own (-Osize -Xfrontend -disable-sil-perf-optzns -emit-sil).
// SILROUTE_TIMES=1 prints the time of each pass, SILROUTE_VERIFY=1 checks after each,
// SILROUTE_TRACE=1 names each pass and function before it runs (the last line is what
// trapped), SILROUTE_DUMP=<file> writes the SIL, SILROUTE_PASSES=<n> stops after n passes and
// SILROUTE_DISABLE=<names> leaves some out. SILROUTE_DEBUGINFO=1 keeps debug_values, which must
// not make a difference. SILROUTE_FUNCTION=<symbol> prints that function
// before the first pass and after each that changes it.

/// `watchesCalls`: a call that a pass erases without a reason is an error.
func slrOptimize(_ p: SlrProgram, watchesCalls: Bool) -> Bool {
    let module = p.loader.module
    var o = SoptOptions()
    o.assertConfiguration = .Release
    // The back end writes none.
    o.dropsDebugInfo = getenv("SILROUTE_DEBUGINFO") == nil
    o.verifyEach = getenv("SILROUTE_VERIFY") != nil
    if let s = getenv("SILROUTE_PASSES") { o.maxPasses = Int(String(cString: s)) ?? Int.max }
    if let s = getenv("SILROUTE_DISABLE") { o.disabledPasses = String(cString: s).split(separator: ",").map { String($0) } }
    let layouts = p.layouts
    o.typeLayout = { t in
        guard let l = try? layouts.layout(t), !l.isDynamic else { return nil }
        // Weak references, too, can be moved as bits: swift_weakTakeInit of the Embedded runtime
        // copies the pointer. Existentials have them inline as well (SlwLayout.isInline).
        return SoptOptions.Layout(size: l.size, alignment: l.align, stride: l.stride, isBitwiseTakable: true)
    }
    let m = SoptPassManager(module, o)
    m.watchesCalls = watchesCalls
    var start = clock()
    m.loadReachable { p.load($0) }
    slrCount("loaded", module, start)
    var times: [String: (micros: Int, runs: Int, changes: Int)] = [:], t0 = 0
    if getenv("SILROUTE_TRACE") != nil {
        m.willRun = { n, f in print(f.map { "run \(n) " + $0.name.string } ?? "run " + n); fflush(nil) }
    } else if getenv("SILROUTE_TIMES") != nil {
        m.willRun = { _, _ in t0 = Int(clock()) }
        m.didRun = { n, _, isChanged in
            times[n, default: (0, 0, 0)].micros += Int(clock()) - t0
            times[n]!.runs += 1
            if isChanged { times[n]!.changes += 1 }
        }
    }
    if let n = getenv("SILROUTE_FUNCTION") {
        let name = String(cString: n), printer = SldPrinter(p.loader)
        func show(_ pass: String, _ f: Function?) {
            guard let f, f.name.string == name else { return }
            print("--- " + pass)
            print(String(decoding: printer.text(f), as: UTF8.self))
        }
        for f in module.functions { show("before", f) }
        let next = m.didRun
        m.didRun = { n, f, isChanged in
            next?(n, f, isChanged)
            if isChanged { show(n, f) }
        }
    }
    start = clock()
    let missing = m.run(pipelines: SoptPipelines.performance()) + m.run(pipelines: SoptPipelines.lowering())
    slrCount("optimized", module, start)
    if getenv("SILROUTE_TIMES") != nil {
        print("not here: " + missing.joined(separator: " "))
        for (n, t) in times.sorted(by: { $0.value.micros > $1.value.micros }).prefix(40) { print("  \(t.micros / 1000) ms in \(t.runs) runs of \(n), \(t.changes) with changes") }
    }
    for l in m.lostCalls.prefix(20) { print("\(l.pass) lost a call of @\(l.callee) in @\(l.caller)") }
    for e in m.errors.prefix(20) { print("after \(e.pass): \(e.message) in @\(e.function)") }
    if let path = getenv("SILROUTE_DUMP") {
        // Without the Swift declarations: the input's first part.
        _ = hostWriteFile(String(cString: path), SldPrinter(p.loader).text())
    }
    p.optimized = module.functions.filter { $0.isDefinition }
    return m.errors.isEmpty && m.lostCalls.isEmpty
}

/// Instructions without debug_value, calls, and reference counting.
private func slrCount(_ title: String, _ m: NsilModule, _ start: UInt) {
    var functions = 0, instructions = 0, calls = 0, counting = 0
    let micros = clock() - start
    for f in m.functions where f.isDefinition {
        functions += 1
        for i in f.instructions {
            if i is DebugValueInst { continue }
            instructions += 1
            if i.nsilAsFullApplySite != nil { calls += 1; continue }
            switch i {
            case is StrongRetainInst, is StrongReleaseInst, is RetainValueInst, is ReleaseValueInst, is CopyAddrInst, is DestroyAddrInst,
                 is CopyValueInst, is DestroyValueInst: counting += 1
            default: break
            }
        }
    }
    print("\(title): \(functions) functions, \(instructions) instructions, \(calls) calls, \(counting) reference counting; \(micros / 1000) ms")
}
