// AsmEmitter (the back end's binary encoder) against the text assembler,
// whose encodings golden.txt checks against clang; its branches and jump
// tables; and AsmObjectWriter read back by asmReadELF.

private let emR8 = ["%al", "%cl", "%dl", "%bl", "%spl", "%bpl", "%sil", "%dil",
                    "%r8b", "%r9b", "%r10b", "%r11b", "%r12b", "%r13b", "%r14b", "%r15b"]
private let emR16 = ["%ax", "%cx", "%dx", "%bx", "%sp", "%bp", "%si", "%di",
                     "%r8w", "%r9w", "%r10w", "%r11w", "%r12w", "%r13w", "%r14w", "%r15w"]
private let emR32 = ["%eax", "%ecx", "%edx", "%ebx", "%esp", "%ebp", "%esi", "%edi",
                     "%r8d", "%r9d", "%r10d", "%r11d", "%r12d", "%r13d", "%r14d", "%r15d"]
private let emR64 = ["%rax", "%rcx", "%rdx", "%rbx", "%rsp", "%rbp", "%rsi", "%rdi",
                     "%r8", "%r9", "%r10", "%r11", "%r12", "%r13", "%r14", "%r15"]
private func emR(_ size: Int, _ r: Int) -> String {
    switch size { case 1: return emR8[r]; case 2: return emR16[r]; case 4: return emR32[r]; default: return emR64[r] }
}
private func emX(_ r: Int) -> String { "%xmm\(r)" }
private func emS(_ size: Int) -> String { size == 1 ? "b" : size == 2 ? "w" : size == 4 ? "l" : "q" }

func asmEmitterTests(_ t: Tests) {
    t.section("emitter encodings")
    let e = AsmEmitter()
    var n = 0
    func same(_ text: String, _ body: () -> Void) {
        e.reset()
        body()
        guard e.finish() else { t.check(false, text, "finish"); return }
        let a = AsmAssembler()
        do {
            try a.assemble(Array((text + "\n").utf8), include: { _ in nil })
            try a.finish()
        } catch { t.check(false, text, error.message); return }
        let got = Array(UnsafeBufferPointer(start: e.code.base, count: e.code.count))
        t.equal(got, a.sections[0].data, text)
        let rs = a.sections[0].relocs
        t.check(rs.count == e.relocs.count, text + " relocations")
        for i in 0..<min(rs.count, e.relocs.count) {
            t.check(rs[i].offset == Int(e.relocs[i].offset) && rs[i].type == e.relocs[i].type && rs[i].addend == e.relocs[i].addend, text + " relocation")
        }
        n += 1
    }
    // Memory operands: every base, disp sizes, index and scale, %rip.
    var mems: [(String, AsmRM)] = []
    for b in 0..<16 {
        mems.append(("(\(emR64[b]))", .mem(b)))
        mems.append(("8(\(emR64[b]))", .mem(b, 8)))
        mems.append(("-129(\(emR64[b]))", .mem(b, -129)))
        let i = (b * 5 + 3) & 15
        if i != 4 {
            let sc = UInt8(b & 3)
            mems.append(("(\(emR64[b]),\(emR64[i]),\(1 << sc))", .mem(b, index: i, scale: sc)))
            mems.append(("127(\(emR64[b]),\(emR64[i]),\(1 << sc))", .mem(b, index: i, scale: sc, 127)))
            mems.append(("4096(\(emR64[b]),\(emR64[i]),\(1 << sc))", .mem(b, index: i, scale: sc, 4096)))
            mems.append(("16(,\(emR64[i]),8)", .mem(-1, index: i, scale: 3, 16)))
        }
    }
    mems.append(("sym(%rip)", .sym(0)))
    mems.append(("sym+24(%rip)", .sym(0, 24)))
    var gs = AsmRM.mem(-1, 8); gs.seg = 0x65
    mems.append(("%gs:8", gs))
    let small: [(String, AsmRM)] = [mems[1], mems[20], ("sym+4(%rip)", .sym(0, 4)), ("(%r12)", .mem(12)), ("(%r13,%r9,4)", .mem(13, index: 9, scale: 2))]
    for (k, (s, m)) in mems.enumerated() {
        let r = k & 15
        same("movq \(s), \(emR64[r])") { e.movLoad(8, r, m) }
        same("movl \(emR32[r]), \(s)") { e.mov(4, m, r) }
        same("addl \(s), \(emR32[r])") { e.aluLoad(0, 4, r, m) }
        same("cmpb $5, \(s)") { e.aluImm(7, 1, m, 5) }
        same("cmpw $500, \(s)") { e.aluImm(7, 2, m, 500) }
        same("movsd \(s), \(emX(r))") { e.sse(0xf2, 0x10, r, m) }
        if k < 48 { same("leaq \(s), \(emR64[r])") { e.lea(8, r, m) } }
    }
    let aluNames = ["add", "or", "adc", "sbb", "and", "sub", "xor", "cmp"]
    for a in 0..<16 {
        let b = (a * 7 + 2) & 15
        for size in [1, 2, 4, 8] {
            let x = emR(size, a), y = emR(size, b), s = emS(size)
            let op = a & 7
            same("\(aluNames[op])\(s) \(x), \(y)") { e.alu(UInt8(op), size, .reg(b), a) }
            same("\(aluNames[op])\(s) $\(a), \(y)") { e.aluImm(UInt8(op), size, .reg(b), Int32(a)) }
            if size > 1 {
                same("\(aluNames[op])\(s) $1000, \(x)") { e.aluImm(UInt8(op), size, .reg(a), 1000) }
                same("imul\(s) \(x), \(y)") { e.imul(size, b, .reg(a)) }
                same("imul\(s) $100, \(x), \(y)") { e.imulImm(size, b, .reg(a), 100) }
                same("imul\(s) $1000, \(x), \(y)") { e.imulImm(size, b, .reg(a), 1000) }
                same("cmov\(a & 1 == 0 ? "ne" : "l")\(s) \(x), \(y)") { e.cmov(a & 1 == 0 ? 5 : 12, size, b, .reg(a)) }
                same("bsf\(s) \(x), \(y)") { e.bitScan(0xbc, prefix: 0, size, b, .reg(a)) }
                same("popcnt\(s) \(x), \(y)") { e.bitScan(0xb8, prefix: 0xf3, size, b, .reg(a)) }
                same("lzcnt\(s) \(x), \(y)") { e.bitScan(0xbd, prefix: 0xf3, size, b, .reg(a)) }
                same("bt\(s) \(x), \(y)") { e.bt(size, .reg(b), a) }
                same("bt\(s) $\(a), \(y)") { e.btImm(size, .reg(b), UInt8(a)) }
                same("\(["bts", "btr", "btc"][a % 3])\(s) $\(a), \(y)") { e.btImm(size, .reg(b), UInt8(a), digit: 5 + a % 3) }
                same("shld\(s) $3, \(x), \(y)") { e.shiftDouble(left: true, size, .reg(b), a, imm: 3) }
                same("shrd\(s) %cl, \(x), \(y)") { e.shiftDouble(left: false, size, .reg(b), a, imm: nil) }
            }
            same("test\(s) \(x), \(y)") { e.test(size, .reg(b), a) }
            same("test\(s) $64, \(y)") { e.testImm(size, .reg(b), 64) }
            same("mov\(s) \(x), \(y)") { e.mov(size, .reg(b), a) }
            same("xchg\(s) \(x), \(y)") { e.xchg(size, .reg(b), a) }
            let sh = [4, 5, 7, 0, 1][a % 5], shn = ["shl", "shr", "sar", "rol", "ror"][a % 5]
            same("\(shn)\(s) $1, \(y)") { e.shiftImm(UInt8(sh), size, .reg(b), 1) }
            same("\(shn)\(s) $5, \(y)") { e.shiftImm(UInt8(sh), size, .reg(b), 5) }
            same("\(shn)\(s) %cl, \(y)") { e.shiftCL(UInt8(sh), size, .reg(b)) }
            let un = 2 + a % 6, unn = ["not", "neg", "mul", "imul", "div", "idiv"][a % 6]
            same("\(unn)\(s) \(y)") { e.unary(UInt8(un), size, .reg(b)) }
            same("inc\(s) \(y)") { e.incdec(dec: false, size, .reg(b)) }
            same("dec\(s) \(y)") { e.incdec(dec: true, size, .reg(b)) }
        }
        same("movzbl \(emR8[a]), \(emR32[b])") { e.movzx(from: 1, b, .reg(a)) }
        same("movzwl \(emR16[a]), \(emR32[b])") { e.movzx(from: 2, b, .reg(a)) }
        same("movsbl \(emR8[a]), \(emR32[b])") { e.movsx(from: 1, to: 4, b, .reg(a)) }
        same("movsbq \(emR8[a]), \(emR64[b])") { e.movsx(from: 1, to: 8, b, .reg(a)) }
        same("movswq \(emR16[a]), \(emR64[b])") { e.movsx(from: 2, to: 8, b, .reg(a)) }
        same("movslq \(emR32[a]), \(emR64[b])") { e.movsx(from: 4, to: 8, b, .reg(a)) }
        same("set\(a & 1 == 0 ? "o" : "a") \(emR8[a])") { e.setcc(a & 1 == 0 ? 0 : 7, .reg(a)) }
        same("bswapq \(emR64[a])") { e.bswap(8, a) }
        same("bswapl \(emR32[a])") { e.bswap(4, a) }
        same("pushq \(emR64[a])") { e.push(a) }
        same("popq \(emR64[a])") { e.pop(a) }
        same("callq *\(emR64[a])") { e.call(.reg(a)) }
        same("jmpq *\(emR64[a])") { e.jmp(.reg(a)) }
        same("movl $5, \(emR32[a])") { e.movConst(a, 5) }
        same("movq $-5, \(emR64[a])") { e.movConst(a, -5) }
        same("movabsq $0x123456789abc, \(emR64[a])") { e.movConst(a, 0x1234_5678_9abc) }
        same("movabsq $sym+3, \(emR64[a])") { e.movAbs(a, symbol: 0, 3) }
        // SSE
        same("addsd \(emX(a)), \(emX(b))") { e.sse(0xf2, 0x58, b, .reg(a)) }
        same("ucomiss \(emX(a)), \(emX(b))") { e.sse(0, 0x2e, b, .reg(a)) }
        same("movaps \(emX(a)), \(emX(b))") { e.sse(0, 0x28, b, .reg(a)) }
        same("cvtsi2sdq \(emR64[a]), \(emX(b))") { e.sse(0xf2, 0x2a, b, .reg(a), wide: true) }
        same("cvttss2si \(emX(a)), \(emR32[b])") { e.sse(0xf3, 0x2c, b, .reg(a)) }
        same("movq \(emR64[a]), \(emX(b))") { e.movGX(8, b, .reg(a)) }
        same("movd \(emR32[a]), \(emX(b))") { e.movGX(4, b, .reg(a)) }
        same("movq \(emX(a)), \(emR64[b])") { e.movXG(8, .reg(b), a) }
        same("movd \(emX(a)), \(emR32[b])") { e.movXG(4, .reg(b), a) }
        same("roundsd $9, \(emX(a)), \(emX(b))") { e.round(8, b, .reg(a), mode: 1) }
    }
    for (s, m) in small {
        same("pushq \(s)") { e.push(m) }
        same("popq \(s)") { e.pop(m) }
        same("callq *\(s)") { e.call(m) }
        same("lock cmpxchgq %rcx, \(s)") { e.lock(); e.cmpxchg(8, m, 1) }
        same("lock xaddb %sil, \(s)") { e.lock(); e.xadd(1, m, 6) }
        same("xchgw %r9w, \(s)") { e.xchg(2, m, 9) }
        same("movq $-7, \(s)") { e.movImm(8, m, -7) }
        same("movw $7, \(s)") { e.movImm(2, m, 7) }
        same("movb $7, \(s)") { e.movImm(1, m, 7) }
        same("imulq $1000, \(s), %rdx") { e.imulImm(8, 2, m, 1000) }
        same("testl $1000, \(s)") { e.testImm(4, m, 1000) }
        same("shrl $4, \(s)") { e.shiftImm(5, 4, m, 4) }
        same("movups %xmm9, \(s)") { e.sse(0, 0x11, 9, m) }
        same("movq %xmm3, \(s)") { e.movXG(8, m, 3) }
        same("roundss $11, \(s), %xmm1") { e.round(4, 1, m, mode: 3) }
        same("movzbl \(s), %r8d") { e.movzx(from: 1, 8, m) }
        same("incl \(s)") { e.incdec(dec: false, 4, m) }
    }
    same("cqto") { e.signExtendAcc(8) }
    same("cltd") { e.signExtendAcc(4) }
    same("pushq $5") { e.pushImm(5) }
    same("pushq $500") { e.pushImm(500) }
    same("call sym") { e.call(symbol: 0) }
    same("jmp sym") { e.jmp(symbol: 0) }
    same("jne sym") { e.jcc(5, symbol: 0) }
    t.check(n > 1500, "emitter forms compared", "\(n)")

    t.section("emitter branches")
    // Random branches and gaps against the text assembler's relaxation.
    var rng = TestRandom(seed: 77)
    for round in 0..<40 {
        let nl = 2 + rng.below(12)
        var pieces: [(Int, Int, Int)] = []      // (kind, target, bytes)
        for _ in 0..<(nl * 3) { pieces.append((rng.below(4), rng.below(nl), rng.below(round < 20 ? 60 : 140))) }
        e.reset()
        var src = ""
        e.newLabels(nl)
        for (k, p) in pieces.enumerated() {
            if k < nl { e.bind(Int32(k)); src += "l\(k):\n" }
            for _ in 0..<p.2 { e.byte(0x90) }
            src += ".fill \(p.2), 1, 0x90\n"
            // A jump to the next instruction is dropped by the emitter, not the assembler.
            e.byte(0xc3); src += "ret\n"
            if p.0 == 0 { e.jmp(Int32(p.1)); src += "jmp l\(p.1)\n" }
            else if p.0 == 1 { e.jcc(5, Int32(p.1)); src += "jne l\(p.1)\n" }
            e.byte(0xcc); src += "int3\n"
        }
        guard e.finish() else { t.check(false, "branches finish"); continue }
        let a = AsmAssembler()
        do { try a.assemble(Array(src.utf8), include: { _ in nil }); try a.finish() } catch { t.check(false, "branches", error.message); continue }
        t.check(Array(UnsafeBufferPointer(start: e.code.base, count: e.code.count)) == a.sections[0].data, "random branches \(round)")
    }
    // A jump to the next instruction disappears; tables and label references.
    e.reset()
    e.newLabels(4)
    e.jmp(0)
    e.bind(0)
    e.lea(8, 0, .label(3))
    e.byte(0xc3)
    e.bind(1); e.byte(0x90)
    e.bind(2); e.byte(0xc3)
    e.jumpTable(3, count: 3)
    e.jumpTableEntry(2); e.jumpTableEntry(1); e.jumpTableEntry(0)
    t.check(e.finish(), "table finish")
    t.equal(Array(UnsafeBufferPointer(start: e.code.base, count: e.code.count)),
            unhex("488d0505000000 c3 90 c3 cccc fdffffff fcffffff f4ffffff"), "jump table")

    t.section("object writer")
    let w = AsmObjectWriter()
    let f = w.symbol("main"), g = w.symbol("other"), loc = w.symbol("local", bind: .local)
    _ = w.symbol("never")
    let s1 = w.section(prefix: ".text.", symbol: f, name: "main", type: asmSHT_PROGBITS, flags: asmSHF_ALLOC | asmSHF_EXECINSTR, align: 16)
    w.append(s1, [0xe8, 0, 0, 0, 0, 0xc3])
    w.reloc(s1, offset: 1, type: asmR_X86_64_PLT32, symbol: g, addend: -4)
    w.define(f, section: s1, value: 0, size: 6, type: asmSTT_FUNC)
    let s2 = w.section(".data", type: asmSHT_PROGBITS, flags: asmSHF_ALLOC | asmSHF_WRITE, align: 8)
    w.append(s2, [UInt8](repeating: 7, count: 8))
    w.reloc(s2, offset: 0, type: asmR_X86_64_64, symbol: f, addend: 0)
    w.define(loc, section: s2, value: 0, size: 8, type: asmSTT_OBJECT)
    let s3 = w.section(".bss", type: asmSHT_NOBITS, flags: asmSHF_ALLOC | asmSHF_WRITE, align: 16)
    w.reserve(s3, zeros: 100)
    if let o = asmReadELF(w.finish()) {
        t.check(o.sections.count == 8, "sections", "\(o.sections.count)")
        t.equal(o.sections[1].name, ".text.main", "section name")
        t.equal(o.sections[2].data, [UInt8](repeating: 7, count: 8), "data")
        t.equal(o.sections[3].size, 100, "bss size")
        t.equal(o.symbols.map { $0.name }.joined(separator: " "), " local main other", "symbols, locals first")
        t.check(o.symbols[2].size == 6 && o.symbols[2].type == asmSTT_FUNC && o.symbols[3].shndx == 0, "symbol fields")
        t.check(o.relocs.count == 2 && o.relocs[0].section == 1 && o.relocs[0].symbol == 3 && o.relocs[1].symbol == 2, "relocations")
    } else { t.check(false, "object reads back") }
}
