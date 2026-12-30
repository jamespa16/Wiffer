// The outside world: the interpreter against clang's code, C calls in both
// directions, exact bytes for chosen functions, and what the object file says
// about linkage and sections.

func ttLink(_ objects: [(String, [UInt8])], _ options: WLDOptions = WLDOptions()) -> (WLDOutput?, String) {
    do throws(WLDError) { return (try wldLink(objects.map { WLDInput(name: $0.0, bytes: $0.1) }, options), "") }
    catch { return (nil, error.message) }
}

/// Call a C function in the interpreter with integer arguments.
private func callC(_ mc: XMachine, _ at: UInt64, _ args: [UInt64]) -> UInt64? {
    for i in 0..<16 { mc.r[i] = 0x7777_7777_7777_0000 + UInt64(i) }
    mc.r[4] = mc.stackHigh - 64
    for (k, a) in args.enumerated() { mc.r[Int(CgSignature.intArgs[k])] = a }
    return mc.call(at, limit: 50_000_000) == .returned ? mc.r[0] : nil
}

/// fixtures/xcheck.c, compiled by clang: the answers it gives in the
/// interpreter must be the ones it gave natively on the machine that ran gen.sh.
func interpreterTests(_ t: Tests) {
    t.section("interpreter against clang")
    guard let text = t.readFile("lib/codegen/fixtures/xcheck.txt") else { return }
    var want: [UInt64] = [], v: UInt64 = 0
    for c in text {
        if c == 10 { want.append(v); v = 0 } else { v = v << 4 | UInt64(c < 0x3a ? c - 0x30 : c - 0x57) }
    }
    t.equal(want.count, 40, "answers in xcheck.txt")
    for level in ["O0", "O1", "O2", "Os"] {
        guard let obj = t.readFile("lib/codegen/fixtures/xcheck-\(level).o"), want.count == 40 else { continue }
        let (out, e) = ttLink([("xcheck.o", obj)])
        guard let o = out, let at = o.symbols["xcheck"] else { t.check(false, "link xcheck-\(level)", e); continue }
        let mc = XMachine(base: ttBase, size: ttSize, stack: 1 << 18)
        if !mc.loadELF(o.bytes) { t.check(false, "load xcheck-\(level)"); continue }
        for w in 0..<10 {
            for s in 1...4 {
                let got = callC(mc, at, [UInt64(w), UInt64(s) &* 0x9e37_79b9_7f4a_7c15])
                t.check(got == want[w * 4 + s - 1], "xcheck -\(level), part \(w), seed \(s)", got == nil ? ttError(mc.stop) : hex64(got!))
                if got == nil { break }
            }
        }
    }
}

/// The ir_* functions of fixtures/cabi.c.
func buildABI(_ m: CgModule) throws(CgError) {
    let f = CgFunction(m)
    func add(_ v: Int32, _ k: Int) -> Int32 {
        let t = f.type(v)
        if t == .f64 { return f.bin(.fadd, v, f.fconst(Double(k))) }
        if t == .f32 { return f.bin(.fadd, v, f.fconst(Float(k))) }
        return f.bin(.add, v, f.iconst(t, Int64(k)))
    }
    let s8 = CgParam(.i8, signed: true), s16 = CgParam(.i16, signed: true), s32 = CgParam(.i32, signed: true)
    do {
        let sig = try m.signature(CgSignature(.c, [CgParam(.i8), s8, CgParam(.i16), s16, CgParam(.i32), s32, CgParam(.i64), s8, CgParam(.i16), CgParam(.f64), CgParam(.f32), s32], [.i64]))
        f.begin(symbol: m.symbol("ir_ints"), sig: sig)
        f.ret([f.call(m.symbol("c_ints"), sig, (0..<12).map { add(f.arg($0), $0 + 1) })])
        try m.compile(f)
    }
    // Structs that travel in registers: fields, size, and the type of k.
    func small(_ name: String, _ fields: [(Int, CgType)], _ size: Int, _ k: CgType) throws(CgError) {
        guard let pieces = cgClassifyC(fields, size: size) else { throw CgError("\(name): classified as memory") }
        var types: [CgType] = []
        for p in pieces { guard let ty = p.type else { throw CgError("\(name): odd piece") }; types.append(ty) }
        let sig = try m.signature(CgSignature(.c, types.map { CgParam($0) } + [CgParam(k, signed: true)], types))
        f.begin(symbol: m.symbol("ir_" + name), sig: sig)
        let slot = f.slot(size: 16, align: 8), at = f.slotaddr(slot)
        for (i, p) in pieces.enumerated() { f.store(f.arg(i), at, Int64(p.offset)) }
        for (i, x) in fields.enumerated() { f.store(add(f.load(x.1, at, Int64(x.0)), i + 1), at, Int64(x.0)) }
        var args = pieces.enumerated().map { f.load(types[$0.offset], at, Int64($0.element.offset)) }
        args.append(add(f.arg(pieces.count), fields.count + 1))
        let r = f.call(m.symbol("c_" + name), sig, args)
        f.ret((0..<pieces.count).map { r + Int32($0) })
        try m.compile(f)
    }
    try small("s12", [(0, .i32), (4, .i32), (8, .i32)], 12, .i32)
    try small("ff", [(0, .f32), (4, .f32)], 8, .f32)
    try small("di", [(0, .f64), (8, .i32)], 16, .i64)
    do {
        let sig = try m.signature(CgSignature(.c, [CgParam(.i64), .byval(size: 40, align: 8), s32], [.i64]))
        f.begin(symbol: m.symbol("ir_big"), sig: sig)
        let at = f.slotaddr(f.slot(size: 40, align: 8))
        for k in 0..<5 { f.store(add(f.load(.i64, f.arg(1), Int64(8 * k)), k + 1), at, Int64(8 * k)) }
        f.ret([f.call(m.symbol("c_big"), sig, [f.arg(0), at, add(f.arg(2), 6)])])
        try m.compile(f)
    }
    do {
        let sig = try m.signature(CgSignature(.c, [s32], [.i8]))
        f.begin(symbol: m.symbol("ir_narrow"), sig: sig)
        f.ret([f.call(m.symbol("c_narrow"), sig, [add(f.arg(0), 1)])])
        try m.compile(f)
        let b = try m.signature(CgSignature(.c, [CgParam(.i64)], [.i1]))
        f.begin(symbol: m.symbol("ir_bool"), sig: b)
        f.ret([f.call(m.symbol("c_bool"), b, [add(f.arg(0), 1)])])
        try m.compile(f)
        let two = try m.signature(CgSignature(.c, [CgParam(.i64), CgParam(.i64)], [.i64]))
        f.begin(symbol: m.symbol("ir_callback"), sig: two)
        let x = add(f.arg(1), 1)
        let p = f.call(indirect: f.arg(0), two, [x, f.iconst(.i64, 3)]), q = f.call(indirect: f.arg(0), two, [f.iconst(.i64, 7), x])
        f.ret([f.bin(.add, f.bin(.mul, p, f.iconst(.i64, 5)), q)])
        try m.compile(f)
    }
}

func cInteropTests(_ t: Tests) {
    t.section("C calls both ways")
    // Memory, and what each eightbyte is.
    t.check(cgClassifyC([(0, .i64), (8, .i64), (16, .i64)], size: 24) == nil, "24 bytes go in memory")
    t.check(cgClassifyC([(0, .i32), (4, .f32)], size: 8)! == [CgCPiece(offset: 0, size: 8, isFloat: false)], "int and float share an integer register")
    t.check(cgClassifyC([(0, .f32), (4, .f32), (8, .f32)], size: 12)! == [CgCPiece(offset: 0, size: 8, isFloat: true), CgCPiece(offset: 8, size: 4, isFloat: true)], "three floats")
    t.check(cgClassifyC([(1, .i32)], size: 8) == nil, "a misaligned field goes in memory")
    for framePointers in [false, true] {
        let m = CgModule(CgOptions(check: true))
        m.options.framePointers = framePointers
        do throws(CgError) { try buildABI(m); try ttDefineMemory(m, TProgram(m)) } catch { t.check(false, "compile", error.message); continue }
        var bytes: [UInt8] = []
        do throws(CgError) { bytes = try m.finish() } catch { t.check(false, "finish", error.message); continue }
        for level in ["O0", "O2"] {
            guard let obj = t.readFile("lib/codegen/fixtures/cabi-\(level).o") else { continue }
            let (out, e) = ttLink([("cabi.o", obj), ("ir.o", bytes)])
            guard let o = out, let direct = o.symbols["c_direct"], let through = o.symbols["c_through"] else { t.check(false, "link cabi-\(level)", e); continue }
            let mc = XMachine(base: ttBase, size: ttSize, stack: 1 << 18)
            if !mc.loadELF(o.bytes) { t.check(false, "load cabi-\(level)"); continue }
            var rng = TestRandom(seed: 9)
            for k in 0..<40 {
                let x = k < 3 ? UInt64(k) : rng.next()
                let a = callC(mc, direct, [x]), why = ttError(mc.stop), b = callC(mc, through, [x])
                t.check(a != nil && a == b, "cabi -\(level) \(hex64(x))", a == nil ? why : b == nil ? ttError(mc.stop) : "results differ")
            }
        }
    }
}

// MARK: Exact bytes

private func assembleBytes(_ src: String) -> [UInt8]? {
    let a = AsmAssembler()
    do throws(AsmError) { try a.assemble(Array(src.utf8), include: { _ in nil }); try a.finish() } catch { print("golden: \(error.message)"); return nil }
    for s in a.sections where s.name == ".text" { return s.data }
    return nil
}

func ttHexBytes(_ b: [UInt8]) -> String { b.map { asmHex2($0) }.joined(separator: " ") }

/// The bytes of a function's section, relocated fields still zero.
func ttSectionBytes(_ obj: [UInt8], _ name: String) -> [UInt8]? {
    guard let o = asmReadELF(obj) else { return nil }
    for s in o.sections where s.name == name { return s.data }
    return nil
}

func goldenTests(_ t: Tests) {
    t.section("exact code")
    func golden(_ label: String, _ conv: CgConv, _ params: [CgParam], _ results: [CgType], canThrow: Bool = false, features: CgFeatures? = nil,
                _ want: String, _ build: (CgModule, CgFunction) throws(CgError) -> Void) {
        let m = CgModule(CgOptions(check: true)), f = CgFunction(m)
        if let x = features { m.options.features = x }
        do throws(CgError) {
            f.begin(symbol: m.symbol("g"), sig: try m.signature(CgSignature(conv, params, results, canThrow: canThrow)))
            try build(m, f)
            try m.compile(f)
            let obj = try m.finish()
            guard let got = ttSectionBytes(obj, ".text.g") else { t.check(false, label, "no section"); return }
            guard let w = assembleBytes(want + "\n") else { t.check(false, label, "the expected text does not assemble"); return }
            t.check(got == w, label, "got \(ttHexBytes(got)), want \(ttHexBytes(w))")
        } catch { t.check(false, label, error.message) }
    }
    let i64 = CgParam(.i64), i32 = CgParam(.i32)
    golden("checked add", .swallow, [i64, i64], [.i64], "movq %rdi, %rax\naddq %rsi, %rax\njo 1f\nret\n1: ud2") { _, f in
        let r = f.checked(.saddo, f.arg(0), f.arg(1))
        f.trapif(r.overflow)
        f.ret([r.value])
    }
    golden("load, increment, store is one instruction", .swallow, [i64], [], "incq 16(%rdi)\nret") { _, f in
        f.store(f.bin(.add, f.load(.i64, f.arg(0), 16), f.iconst(.i64, 1)), f.arg(0), 16)
        f.ret()
    }
    golden("indexed load with bounds check", .swallow, [i64, i64], [.i32], "cmpq 16(%rdi), %rsi\njae 1f\nmovl 32(%rdi,%rsi,4), %eax\nret\n1: ud2") { _, f in
        f.trapif(f.icmp(.uge, f.arg(1), f.load(.i64, f.arg(0), 16)))
        f.ret([f.load(.i32, f.ptradd(f.arg(0), f.arg(1), scale: 4, 32))])
    }
    golden("lea for three-operand sums", .swallow, [i64, i64], [.i64], "leaq 7(%rdi,%rsi,8), %rax\nret") { _, f in
        f.ret([f.ptradd(f.arg(0), f.arg(1), scale: 8, 7)])
    }
    golden("an index less Int64.min doesn't fit an address", .swallow, [i64, i64], [.i64],
           "movabsq $0x8000000000000000, %rax\naddq %rax, %rsi\nmovq (%rdi,%rsi), %rax\nret") { _, f in
        f.ret([f.load(.i64, f.ptradd(f.arg(0), f.bin(.add, f.arg(1), f.iconst(.i64, .min))))])
    }
    golden("zero, and small constants", .swallow, [], [.i64, .i64, .i64], "xorl %eax, %eax\nmovl $5, %edx\nmovq $-1, %rcx\nret") { _, f in
        f.ret([f.iconst(.i64, 0), f.iconst(.i64, 5), f.iconst(.i64, -1)])
    }
    golden("throwing", .swallow, [i64], [.i64], canThrow: true, "movq %rdi, %rax\nstc\nret") { _, f in
        f.ret([f.arg(0)], threw: f.iconst(.i1, 1))
    }
    golden("carry that doesn't throw", .swallow, [i64, i64], [.i64], "movq %rdi, %rax\naddq %rsi, %rax\ntestl %eax, %eax\nret") { _, f in
        f.clearsCarry = true
        f.ret([f.bin(.add, f.arg(0), f.arg(1))])
    }
    golden("a C function's carry means nothing", .c, [i64], [.i64], "movq %rdi, %rax\nnegq %rax\nret") { _, f in
        f.clearsCarry = true
        f.ret([f.bin(.sub, f.iconst(.i64, 0), f.arg(0))])
    }
    golden("tail call", .swallow, [i64, i64], [.i64], "jmp ext") { m, f in
        f.tailcall(m.symbol("ext"), f.sig, [f.arg(0), f.arg(1)])
    }
    golden("a throwing call and its test", .swallow, [i64], [.i64], canThrow: true, "pushq %rax\ncall ext\njc 1f\nleaq 1(%rax), %rax\npopq %r11\ntestl %eax, %eax\nret\n1: popq %r11\nstc\nret") { m, f in
        let ok = f.block(), bad = f.block(cold: true)
        let r = f.call(m.symbol("ext"), f.sig, [f.arg(0)])
        f.br(r + 1, bad, [], ok, [])
        f.start(ok)
        f.ret([f.bin(.add, r, f.iconst(.i64, 1))], threw: f.iconst(.i1, 0))
        f.start(bad)
        f.ret([r], threw: f.iconst(.i1, 1))
    }
    golden("atomic counter", .swallow, [i64], [], "lock addq $1, (%rdi)\nret") { _, f in
        f.atomicRMW(.add, f.arg(0), f.iconst(.i64, 1), .monotonic)
        f.ret()
    }
    golden("a relaxed load and a seqcst store", .swallow, [i64, i64], [.i64], "movq (%rdi), %rax\nxchgq %rsi, 8(%rdi)\nret") { _, f in
        let v = f.atomicLoad(.i64, f.arg(0), .monotonic)
        f.atomicStore(f.arg(1), f.ptradd(f.arg(0), 8), .seqcst)
        f.ret([v])
    }
    // swift_retain: whether the object's count is one that never changes.
    golden("the low half of a relaxed load", .swallow, [i64], [], "cmpl $-1, 8(%rdi)\nje 1f\nlock addq $1, 8(%rdi)\n1: ret") { _, f in
        let one = f.block(), out = f.block(), at = f.ptradd(f.arg(0), 8)
        f.br(f.icmp(.eq, f.bin(.and, f.atomicLoad(.i64, at, .monotonic), f.iconst(.i64, 0xffff_ffff)), f.iconst(.i64, 0xffff_ffff)), out, [], one, [])
        f.start(one)
        f.atomicRMW(.add, at, f.iconst(.i64, 1), .monotonic)
        f.ret()
        f.start(out)
        f.ret()
    }
    golden("a relaxed load with a store behind it stays in front of it", .swallow, [i64, i64], [], "movq (%rdi), %rax\nmovq %rsi, (%rdi)\ncmpb $7, %al\njae 1f\nret\n1: ud2") { _, f in
        let v = f.bin(.and, f.atomicLoad(.i64, f.arg(0), .monotonic), f.iconst(.i64, 0xff))
        f.store(f.arg(1), f.arg(0))
        f.trapif(f.icmp(.uge, v, f.iconst(.i64, 7)))
        f.ret()
    }
    golden("popcnt", .swallow, [i64], [.i64], features: CgFeatures(popcnt: true), "popcntq %rdi, %rax\nret") { _, f in
        f.ret([f.un(.ctpop, f.arg(0))])
    }
    golden("unsigned division by a power of two", .swallow, [i32], [.i32], "movl %edi, %eax\nshrl $4, %eax\nret") { _, f in
        f.ret([f.divide(.udiv, f.arg(0), f.iconst(.i32, 16))])
    }
    golden("128-bit sum", .swallow, [i64, i64, i64, i64], [.i64, .i64], "movq %rdi, %rax\naddq %rdx, %rax\nmovq %rsi, %rdx\nadcq %rcx, %rdx\nret") { _, f in
        let r = f.addWide(f.wide(f.arg(0), f.arg(1)), f.wide(f.arg(2), f.arg(3)))
        f.ret([r.lo, r.hi])
    }
    // Machine operations: the instructions build.sh gets from bridge.h.
    func machine(_ op: CgMachine, _ params: [CgType], _ results: [CgType], _ want: String) {
        golden("machine: \(want)", .c, params.map { CgParam($0) }, results, want) { _, f in
            let r = f.machine(op, params.count > 0 ? f.arg(0) : -1, params.count > 1 ? f.arg(1) : -1, params.count > 2 ? f.arg(2) : -1)
            f.ret(results.isEmpty ? [] : [r])
        }
    }
    machine(.outb, [.i16, .i8], [], "movl %esi, %eax\nmovl %edi, %edx\noutb %al, %dx\nret")
    machine(.outw, [.i16, .i16], [], "movl %esi, %eax\nmovl %edi, %edx\noutw %ax, %dx\nret")
    machine(.outl, [.i16, .i32], [], "movl %esi, %eax\nmovl %edi, %edx\noutl %eax, %dx\nret")
    machine(.inb, [.i16], [.i8], "movl %edi, %edx\ninb %dx, %al\nret")
    machine(.inl, [.i16], [.i32], "movl %edi, %edx\ninl %dx, %eax\nret")
    machine(.sti, [], [], "sti\nret")
    machine(.cli, [], [], "cli\nret")
    machine(.hlt, [], [], "hlt\nret")
    machine(.stihlt, [], [], "sti\nhlt\nret")
    machine(.pause, [], [], "pause\nret")
    machine(.wbinvd, [], [], "wbinvd\nret")
    machine(.fninit, [], [], "fninit\nret")
    machine(.stac, [], [], "stac\nret")
    machine(.clac, [], [], "clac\nret")
    machine(.mfence, [], [], "mfence\nret")
    machine(.swapgs, [], [], "swapgs\nret")
    machine(.invlpg, [.i64], [], "invlpg (%rdi)\nret")
    machine(.lidt, [.i64], [], "lidt (%rdi)\nret")
    machine(.lgdt, [.i64], [], "lgdt (%rdi)\nret")
    machine(.sidt, [.i64], [], "sidt (%rdi)\nret")
    machine(.sgdt, [.i64], [], "sgdt (%rdi)\nret")
    machine(.ltr, [.i16], [], "ltr %di\nret")
    machine(.readcr0, [], [.i64], "movq %cr0, %rax\nret")
    machine(.readcr2, [], [.i64], "movq %cr2, %rax\nret")
    machine(.readcr3, [], [.i64], "movq %cr3, %rax\nret")
    machine(.readcr4, [], [.i64], "movq %cr4, %rax\nret")
    machine(.writecr0, [.i64], [], "movq %rdi, %cr0\nret")
    machine(.writecr3, [.i64], [], "movq %rdi, %cr3\nret")
    machine(.writecr4, [.i64], [], "movq %rdi, %cr4\nret")
    machine(.rdtsc, [], [.i64], "rdtsc\nshlq $32, %rdx\norq %rdx, %rax\nret")
    machine(.rdmsr, [.i32], [.i64], "movl %edi, %ecx\nrdmsr\nshlq $32, %rdx\norq %rdx, %rax\nret")
    golden("syscall, C arguments to the kernel's registers", .c, [i64, i64, i64, i64, i64], [.i64],
           "movq %r8, %r10\nmovq %rdi, %rax\nmovq %rsi, %rdi\nmovq %rdx, %rsi\nmovq %rcx, %rdx\nsyscall\nret") { _, f in
        f.ret([f.syscall((0..<5).map { f.arg($0) })])
    }
    machine(.wrmsr, [.i32, .i64], [], "movq %rsi, %rax\nmovl %edi, %ecx\nmovq %rax, %rdx\nshrq $32, %rdx\nwrmsr\nret")
}

// MARK: Linkage, sections, options

func objectTests(_ t: Tests) {
    t.section("object file")
    let m = CgModule(CgOptions(check: true)), f = CgFunction(m)
    m.options.separateTraps = true
    var obj: [UInt8] = []
    do throws(CgError) {
        let sig = try m.signature(CgSignature(.c, [CgParam(.i64)], [.i64]))
        func leaf(_ name: String, _ link: CgLinkage, _ k: Int64, _ set: (CgFunction) -> Void = { _ in }) throws(CgError) -> Int32 {
            let s = m.symbol(name, link)
            f.begin(symbol: s, sig: sig)
            set(f)
            f.ret([f.bin(.add, f.arg(0), f.iconst(.i64, k))])
            try m.compile(f)
            return s
        }
        let hidden = try leaf("hidden", .hidden, 1), weak = try leaf("weak", .weak, 2), inner = try leaf("inner", .internal, 3)
        _ = try leaf("unused", .external, 4)
        _ = try leaf("kept", .external, 5) { $0.retain = true; $0.section = ".text.special"; $0.align = 64 }
        let table = m.symbol("table", .internal), zeros = m.symbol("zeros", .internal), used = m.symbol("used", .external)
        try m.define(CgData(symbol: table, bytes: [UInt8](repeating: 0, count: 28), align: 16, relocs: [
            CgDataReloc(offset: 0, symbol: hidden), CgDataReloc(offset: 8, symbol: weak), CgDataReloc(offset: 16, symbol: zeros, addend: 24),
            CgDataReloc(offset: 24, symbol: inner, kind: .pc32)], writable: false))
        try m.define(CgData(symbol: zeros, size: 5000, align: 4096))
        try m.define(CgData(symbol: used, bytes: [1, 2, 3], section: ".mark", retain: true))
        f.begin(symbol: m.symbol("main"), sig: sig)
        f.trapif(f.icmp(.eq, f.arg(0), f.iconst(.i64, 13)))
        f.trapif(f.icmp(.eq, f.arg(0), f.iconst(.i64, 14)))
        let t0 = f.symaddr(table)
        var r = f.call(indirect: f.load(.i64, t0), sig, [f.arg(0)])
        r = f.call(indirect: f.load(.i64, t0, 8), sig, [r])
        r = f.call(indirect: f.ptradd(f.ptradd(t0, 24), f.conv(.sext, f.load(.i32, t0, 24), to: .i64)), sig, [r])
        // Zeros: the tagged address of zeros + 24 less that of zeros is 24.
        r = f.bin(.add, r, f.bin(.sub, f.load(.i64, t0, 16), f.symaddr(zeros)))
        f.ret([f.bin(.add, r, f.load(.i64, f.symaddr(zeros), 4992))])
        try m.compile(f)
        obj = try m.finish()
    } catch { t.check(false, "compile", error.message); return }

    guard let e = asmReadELF(obj) else { t.check(false, "readable"); return }
    func symbol(_ n: String) -> AsmELFSymbol? { for s in e.symbols where s.name == n { return s }; return nil }
    func section(_ n: String) -> AsmELFSection? { for s in e.sections where s.name == n { return s }; return nil }
    t.check(symbol("hidden")?.bind == 1 && (symbol("hidden")?.other ?? 0) & 3 == 2, "hidden")
    t.check(symbol("weak")?.bind == 2, "weak")
    t.check(symbol("inner")?.bind == 0, "internal is local")
    t.check(section(".text.special")?.align == 64 && (section(".text.special")?.flags ?? 0) & asmSHF_GNU_RETAIN != 0, "section, alignment and retain of a function")
    t.check(section(".rodata.table") != nil && section(".bss.zeros")?.align == 4096 && section(".mark") != nil, "data sections")
    t.equal(m.trapSites.count, 2, "one trap per check")
    if let main = ttSectionBytes(obj, ".text.main") {
        for s in m.trapSites { t.check(Int(s.offset) + 1 < main.count && main[Int(s.offset)] == 0x0f && main[Int(s.offset) + 1] == 0x0b, "a trap site is a ud2") }
    }
    var o = WLDOptions()
    o.entry = "main"; o.gcSections = true
    let (out, why) = ttLink([("a.o", obj)], o)
    guard let image = out else { t.check(false, "link", why); return }
    t.check(image.symbols["unused"] == nil, "--gc-sections drops what nobody uses")
    t.check(image.symbols["kept"] != nil && image.symbols["used"] != nil, "and keeps @used")
    let mc = XMachine(base: ttBase, size: ttSize, stack: 1 << 18)
    let loaded = mc.loadELF(image.bytes)
    t.check(loaded, "load")
    if loaded, let at = image.symbols["main"] {
        t.check(callC(mc, at, [100]) == 130, "relocated data", ttError(mc.stop))
        t.check(callC(mc, at, [14]) == nil && mc.stop == .trapped, "second trap")
    }
    let n = CgModule(CgOptions(check: true)), g = CgFunction(n)
    var text = ""
    do throws(CgError) {
        let sig = try n.signature(CgSignature(.c, [CgParam(.i64)], [.i64]))
        for k in 0..<2 {
            g.begin(symbol: n.symbol("twice"), sig: sig)
            g.ret([g.iconst(.i64, Int64(1000 + k))])
            try n.compile(g)
        }
    } catch { text = error.message }
    t.check(text.utf8.count > 0, "defining a symbol twice is refused")
}
