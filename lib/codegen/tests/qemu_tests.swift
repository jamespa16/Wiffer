// Generated code on a real (emulated) processor: random programs, the C
// calls and the machine operations, in one image that QEMU boots through
// fixtures/src/boot.S and driver.c. Every program has first agreed between
// the evaluator and the interpreter; QEMU must leave the same result and
// the same memory. CG_QEMU=n: that many programs (default 150).

private let imageBase: UInt64 = 0x20_0000

private let imageScript = """
ENTRY(start32)
SECTIONS
{
    . = 0x200000;
    .boot : { KEEP(*(.boot)) }
    .text : { *(.text .text.*) }
    .rodata : { *(.rodata .rodata.*) }
    .data : { *(.data .data.*) }
    .bss : { *(.bss .bss.*) *(COMMON) }
    /DISCARD/ : { *(.eh_frame*) *(.note .note.*) *(.comment) *(.llvm_addrsig) }
}
"""

/// The operations that need ring 0, or hardware: driver.c checks the results.
private func buildMachineOps(_ m: CgModule) throws(CgError) {
    let f = CgFunction(m)
    f.begin(symbol: m.symbol("machine_ops"), sig: try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64)], [.i64])))
    f.noSSE = true
    let out = f.arg(0)
    func put(_ v: Int32, _ k: Int) { f.store(f.type(v) == .i64 ? v : f.conv(.zext, v, to: .i64), out, Int64(8 * k)) }
    func k16(_ v: Int64) -> Int32 { f.iconst(.i16, v) }
    func k32(_ v: Int64) -> Int32 { f.iconst(.i32, v) }
    let cr0 = f.machine(.readcr0), cr3 = f.machine(.readcr3), cr4 = f.machine(.readcr4)
    f.machine(.writecr0, cr0); f.machine(.writecr3, cr3); f.machine(.writecr4, cr4)
    put(cr0, 0); put(cr3, 1); put(cr4, 2); put(f.machine(.readcr2), 3)
    put(f.machine(.rdmsr, k32(0xC000_0080)), 4)
    let id = f.machine(.cpuid, k32(1), k32(0))
    for k in 0..<4 { put(id + Int32(k), 5 + k) }
    put(f.machine(.rdtsc), 9)
    for x in [CgMachine.pause, .mfence, .wbinvd, .fninit, .stac, .clac] { f.machine(x) }
    f.machine(.invlpg, out)
    put(f.machine(.rdtsc), 10)
    // %gs at out + 256; the kernel's base is 0 until swapgs.
    f.store(f.iconst(.i64, Int64(bitPattern: 0xfeed_face_1234_5678)), out, 256 + 40)
    f.machine(.wrmsr, k32(0xC000_0101), f.ptradd(out, 256))
    put(f.machine(.readgs, offset: 40), 11)
    f.store(f.iconst(.i64, 0x99), out, 320 + 40)
    f.machine(.wrmsr, k32(0xC000_0102), f.ptradd(out, 320))
    f.machine(.swapgs)
    put(f.machine(.readgs, offset: 40), 31)
    f.machine(.swapgs)
    f.machine(.writemxcsr, k32(0x1f80))
    put(f.machine(.readmxcsr), 12)
    f.machine(.sti)
    put(f.machine(.readflags), 13)
    f.machine(.cli)
    put(f.machine(.readflags), 14)
    put(f.machine(.readcs), 15)
    let ss = f.machine(.readss)
    put(ss, 16)
    f.machine(.loadss, ss)
    put(f.machine(.readtr), 17)
    f.machine(.outl, k16(0xcf8), k32(0x8000_0000))
    put(f.machine(.inl, k16(0xcf8)), 18)
    put(f.machine(.inw, k16(0xcfc)), 19)
    f.machine(.outw, k16(0xcf8), k16(0))
    f.machine(.sgdt, f.ptradd(out, 160)); f.machine(.lgdt, f.ptradd(out, 160))
    f.machine(.sidt, f.ptradd(out, 192)); f.machine(.lidt, f.ptradd(out, 192))
    // They may fail now and then: ten tries.
    for (k, op) in [CgMachine.rdrand, .rdseed].enumerated() {
        var ok = f.iconst(.i1, 0)
        for _ in 0..<10 { ok = f.bin(.or, ok, f.machine(op) + 1) }
        put(ok, 28 + k)
    }
    put(f.machine(.inb, k16(0xe9)), 30)
    f.machine(.outb, k16(0xe9), f.iconst(.i8, 10))
    f.machine(.switchstack, f.arg(2), f.arg(1), f.iconst(.i64, 0x12_3456_7890))
    f.trap()
    try m.compile(f)
}

func qemuTests(_ t: Tests) {
    t.section("QEMU")
    if host_system("command -v qemu-system-x86_64 >/dev/null 2>&1") != 0 {
        print("codegen: SKIP: no qemu-system-x86_64, so no generated code ran on an (emulated) processor")
        return
    }
    var objects: [(String, [UInt8])] = []
    for n in ["boot", "driver", "cabi-O2"] {
        guard let b = t.readFile("lib/codegen/fixtures/\(n).o") else { return }
        objects.append((n + ".o", b))
    }
    struct Job { var name: String; var input: TInput; var arena: [UInt8]; var trapped: Bool; var result: UInt64; var hash: UInt64 }
    var jobs: [Job] = []
    let programs = envInt("CG_QEMU") ?? 150, first = 5000
    var functions = 0
    do throws(CgError) {
        for s in first..<(first + programs) {
            var opt = GenOptions(), o = CgOptions(check: true)
            if s % 2 == 0 { opt.functions = 3; opt.statements = 7; opt.depth = 2 }
            o.framePointers = s % 5 == 0; o.separateTraps = s % 3 == 0
            if s % 4 == 1 { o.features = CgFeatures(popcnt: true, lzcnt: true, bmi: true, sse41: true) }
            let m = CgModule(o), g = Gen(m, seed: UInt64(s), opt), p = TProgram(m)
            let c = try g.program("q\(s)") { p.know($0) }
            p.know(data: g.global, g.globalBytes)
            if let e = p.link() { t.check(false, "seed \(s)", e); return }
            var mine: [Job] = [], bad = false
            // The global data carries over from run to run, there as here.
            for k in 0..<3 {
                let x = TInput(a: k == 0 ? 0 : g.rng.next(), b: g.rng.next() >> UInt64(g.rng.below(60)), c: Double(g.rng.below(1000)) - 300.25)
                let arena = (0..<Gen.arenaSize).map { _ in UInt8(truncatingIfNeeded: g.rng.next()) }
                if let e = ttCompare(p, c.sym, x, arena: arena) { if !e.isEmpty { t.check(false, "seed \(s)", e) }; bad = true; break }
                let mc = p.machine!, trapped = mc.stop == .trapped, result = trapped ? 0 : mc.r[0]
                var h: UInt64 = 0xcbf2_9ce4_8422_2325
                mc.r[4] = mc.stackHigh - 64
                for i in 0..<Gen.arenaSize { h = (h ^ mc.read(ttArena + UInt64(i), 1)) &* 0x100_0000_01b3 }
                mine.append(Job(name: "q\(s)_top", input: x, arena: arena, trapped: trapped, result: result, hash: h))
            }
            if bad { continue }
            functions += m.stats.functions
            objects.append(("q\(s).o", p.object))
            jobs += mine
        }
        let m = CgModule(CgOptions(check: true))
        try buildABI(m)
        try buildMachineOps(m)
        var table = CgData(symbol: m.symbol("jobs")), arenas: [UInt8] = []
        for j in jobs {
            table.relocs.append(CgDataReloc(offset: table.bytes.count, symbol: m.symbol(j.name)))
            for v in [0, j.input.a, j.input.b, j.input.c.bitPattern, UInt64(arenas.count)] { asmAppendLE(&table.bytes, Int64(bitPattern: v), 8) }
            arenas += j.arena
        }
        var n: [UInt8] = []
        asmAppendLE(&n, Int64(jobs.count), 8)
        try m.define(table)
        try m.define(CgData(symbol: m.symbol("job_count"), bytes: n))
        try m.define(CgData(symbol: m.symbol("arenas"), bytes: arenas, align: 16))
        objects.append(("ir.o", try m.finish()))
    } catch { t.check(false, "compile", error.message); return }

    var options = WLDOptions()
    do throws(WLDError) { options.script = try wldParseScript(Array(imageScript.utf8)) } catch { t.check(false, "script", error.message); return }
    let (linked, why) = ttLink(objects, options)
    guard let image = linked, let flat = flatten(image.bytes) else { t.check(false, "link", why); return }
    let path = "build/hosttest/codegen-qemu.bin"
    if !hostWriteFile(path, flat) { t.check(false, "can't write \(path)"); return }
    let started = hostSeconds()
    guard let p = host_popen("""
        perl -e 'alarm 100; exec @ARGV' qemu-system-x86_64 -M pc -cpu max -m 128 -display none -monitor none -serial none -parallel none -no-reboot \
        -net none -debugcon stdio -device isa-debug-exit,iobase=0xf4,iosize=0x04 -kernel \(path) </dev/null 2>&1
        """) else { t.check(false, "popen"); return }
    var lines: [String] = [], cur: [UInt8] = []
    var buf = [UInt8](repeating: 0, count: 4096)
    while true {
        let k = fread(&buf, 1, 4096, p)
        if k <= 0 { break }
        for c in buf[0..<Int(k)] { if c == 10 { lines.append(String(decoding: cur, as: UTF8.self)); cur = [] } else { cur.append(c) } }
    }
    let rc = host_pclose(p)
    // isa-debug-exit: (0x10 << 1 | 1), as wait() reports it.
    t.check(rc == 33 << 8, "QEMU ended as it should", "status \(rc), last line: \(lines.last ?? "none")")
    t.check(lines.contains("START") && lines.contains("DONE"), "ran to the end")
    var next = 0, bad = 0, machine = 0, trapped = 0
    for l in lines {
        if ttHasPrefix(l, "J") {
            if next >= jobs.count { t.check(false, "too many results"); break }
            let j = jobs[next]
            let want = "J\(j.trapped ? 1 : 0) \(hex16(j.trapped ? 0 : j.result)) \(hex16(j.hash))"
            if j.trapped { trapped += 1 }
            if l != want { bad += 1 }
            if bad < 10 || l == want { t.check(l == want, "\(j.name) run \(next % 3)", "got \(l), want \(want)") }
            next += 1
        } else if ttHasPrefix(l, "M ") {
            machine += 1
            t.check(ttHasPrefix(l, "M ok"), l)
        } else if ttHasPrefix(l, "FAULT") { t.check(false, "job \(next)", l) }
    }
    t.equal(next, jobs.count, "every job reported")
    t.equal(machine, 21, "every check of the machine operations reported")
    print("codegen: QEMU: \(jobs.count) runs of \(functions) functions (\(trapped) trap), \(bad) differ; \(machine) checks of C calls and machine operations; \(flat.count) bytes, \(hostSeconds() - started) s")
}

private func hostSeconds() -> Int { Int(time(nil)) }
private func hex16(_ v: UInt64) -> String { let h = hex64(v); return String(repeating: "0", count: 16 - h.utf8.count) + h }

/// The loadable segments as one run of bytes from the image's base.
private func flatten(_ b: [UInt8]) -> [UInt8]? {
    guard let off = wldRead64(b, 32), let n = wldRead16(b, 56) else { return nil }
    var out: [UInt8] = []
    for k in 0..<Int(n) {
        let h = Int(off) + 56 * k
        guard let type = wldRead32(b, h), let from = wldRead64(b, h + 8), let addr = wldRead64(b, h + 16),
              let files = wldRead64(b, h + 32), let mems = wldRead64(b, h + 40) else { return nil }
        if type != 1 { continue }
        if addr < imageBase || addr + mems > imageBase + (64 << 20) { return nil }
        let at = Int(addr - imageBase)
        if out.count < at + Int(mems) { out += [UInt8](repeating: 0, count: at + Int(mems) - out.count) }
        for i in 0..<Int(files) { out[at + i] = b[Int(from) + i] }
    }
    return out
}
