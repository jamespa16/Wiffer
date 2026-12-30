// Host tests for lib/asm (SELF_HOST_ROADMAP.md SH2).
//
// - golden encodings: lib/asm/fixtures/golden.txt, one instruction form
//   per line with the bytes clang gives for it (checked in, so this runs
//   without clang)
// - relocations, expressions, macros, directives, errors, a fuzzer
// - the repo's .S files against clang: same sections (and bytes), symbols
//   and relocations. Skipped when clang is not on PATH.

private func asmTestAssemble(_ src: String, _ t: Tests, _ label: String) -> AsmAssembler? {
    let a = AsmAssembler()
    do {
        try a.assemble(Array(src.utf8), include: { _ in nil })
        try a.finish()
        return a
    } catch {
        t.check(false, label, "line \(error.line): \(error.message)")
        return nil
    }
}

private func asmTestError(_ src: String) -> AsmError? {
    let a = AsmAssembler()
    do {
        try a.assemble(Array(src.utf8), include: { _ in nil })
        try a.finish()
        _ = try asmWriteELF(a)
        return nil
    } catch {
        return error
    }
}

private func asmTestText(_ a: AsmAssembler) -> [UInt8] {
    for s in a.sections where s.name == ".text" { return s.data }
    return []
}

private func asmGolden(_ t: Tests) {
    t.section("golden encodings")
    guard let file = t.readFile("lib/asm/fixtures/golden.txt") else { return }
    var lines: [[UInt8]] = []
    var cur: [UInt8] = []
    for c in file { if c == 0x0a { lines.append(cur); cur = [] } else { cur.append(c) } }
    if !cur.isEmpty { lines.append(cur) }
    var n = 0
    for l in lines {
        if l.isEmpty || l[0] == 0x23 { continue }
        guard let tab = l.firstIndex(of: 0x09) else { t.check(false, "golden line without a tab"); continue }
        let src = asmString(Array(l[0..<tab]))
        let want = unhex(asmString(Array(l[(tab + 1)...])))
        guard let a = asmTestAssemble(src + "\n", t, src) else { continue }
        t.equal(asmTestText(a), want, src)
        n += 1
    }
    t.check(n > 250, "golden file has the expected number of forms", "\(n)")
}

private struct AsmRelocWant {
    var src: String
    var bytes: String
    var offset: Int
    var type: UInt32
    var symbol: String
    var addend: Int64
}

private func asmRelocations(_ t: Tests) {
    t.section("relocations")
    let cases: [AsmRelocWant] = [
        AsmRelocWant(src: "leaq foo(%rip), %rax", bytes: "488d0500000000", offset: 3, type: 2, symbol: "foo", addend: -4),
        AsmRelocWant(src: "testb $3, foo(%rip)", bytes: "f6050000000003", offset: 2, type: 2, symbol: "foo", addend: -5),
        AsmRelocWant(src: "movq foo+16(%rip), %rax", bytes: "488b0500000000", offset: 3, type: 2, symbol: "foo", addend: 12),
        AsmRelocWant(src: "movq foo, %rax", bytes: "488b042500000000", offset: 4, type: 11, symbol: "foo", addend: 0),
        AsmRelocWant(src: "movq $foo, %rax", bytes: "48c7c000000000", offset: 3, type: 11, symbol: "foo", addend: 0),
        AsmRelocWant(src: "movl $foo, %eax", bytes: "b800000000", offset: 1, type: 10, symbol: "foo", addend: 0),
        AsmRelocWant(src: "pushq $foo", bytes: "6800000000", offset: 1, type: 11, symbol: "foo", addend: 0),
        AsmRelocWant(src: "call foo", bytes: "e800000000", offset: 1, type: 4, symbol: "foo", addend: -4),
        AsmRelocWant(src: "call foo@PLT", bytes: "e800000000", offset: 1, type: 4, symbol: "foo", addend: -4),
        AsmRelocWant(src: "jmp foo", bytes: "e900000000", offset: 1, type: 4, symbol: "foo", addend: -4),
        AsmRelocWant(src: "jne foo", bytes: "0f8500000000", offset: 2, type: 4, symbol: "foo", addend: -4),
        AsmRelocWant(src: ".long foo", bytes: "00000000", offset: 0, type: 10, symbol: "foo", addend: 0),
        AsmRelocWant(src: ".long foo - .", bytes: "00000000", offset: 0, type: 2, symbol: "foo", addend: 0),
        AsmRelocWant(src: ".quad foo + 8", bytes: "0000000000000000", offset: 0, type: 1, symbol: "foo", addend: 8),
        AsmRelocWant(src: ".short foo", bytes: "0000", offset: 0, type: 12, symbol: "foo", addend: 0),
        AsmRelocWant(src: ".byte foo", bytes: "00", offset: 0, type: 14, symbol: "foo", addend: 0),
    ]
    for c in cases {
        guard let a = asmTestAssemble(c.src + "\n", t, c.src) else { continue }
        t.equal(asmTestText(a), unhex(c.bytes), c.src + " bytes")
        let rs = a.sections[0].relocs
        guard rs.count == 1 else { t.check(false, c.src + " one relocation", "\(rs.count)"); continue }
        let r = rs[0]
        t.equal(r.offset, c.offset, c.src + " offset")
        t.check(r.type == c.type, c.src + " type", "got \(r.type)")
        t.equal(r.symbol >= 0 ? a.symbols[r.symbol].name : "", c.symbol, c.src + " symbol")
        t.check(r.addend == c.addend, c.src + " addend", "got \(r.addend)")
    }
    // A local label in another section: the section symbol plus an offset.
    if let a = asmTestAssemble("""
        nop
        here: nop
        .section .rodata
        .quad here
        """, t, "local reloc") {
        let ro = a.sections[1]
        t.check(ro.relocs.count == 1 && ro.relocs[0].section == 0 && ro.relocs[0].addend == 1, "local label uses the section symbol")
    }
}

private func asmBranches(_ t: Tests) {
    t.section("branches and relaxation")
    // Short forward and backward jumps, resolved in the assembler.
    if let a = asmTestAssemble("""
        1: nop
        jmp 1b
        jz 2f
        nop
        2: ret
        """, t, "short") {
        t.equal(asmTestText(a), unhex("90 ebfd 7401 90 c3"), "short jumps")
        t.equal(a.sections[0].relocs.count, 0, "no relocations")
    }
    // A target more than 127 bytes away needs rel32.
    if let a = asmTestAssemble("""
        jmp far
        jne far
        .zero 200
        far: ret
        """, t, "long") {
        let d = asmTestText(a)
        t.equal(Array(d.prefix(11)), unhex("e9 ce000000 0f85 c8000000"), "long jumps")
    }
    // Growing one branch pushes another out of range (needs a second round).
    var src = "jmp a\njmp b\n.zero 124\na: nop\nb: nop\n"
    if let a = asmTestAssemble(src, t, "cascade") {
        // jmp a: 2 + 2 + 124 = 128 > 127 from the end of the first jmp? first
        // jmp ends at 2; a at 128: disp 126 fits. Second jmp ends at 4, b at
        // 129: disp 125 fits. Both short.
        t.equal(Array(asmTestText(a).prefix(4)), unhex("eb7e eb7d"), "both short")
    }
    src = "jmp b\njmp a\n.zero 125\na: nop\nb: nop\n"
    if let a = asmTestAssemble(src, t, "cascade2") {
        // jmp a (second) ends at 4, a at 129: 125 fits. jmp b ends at 2, b at
        // 130: 128 doesn't: long. Then a moves to 132 and jmp a (ends at 7)
        // has 125: still short.
        t.equal(Array(asmTestText(a).prefix(7)), unhex("e9 80000000 eb7d"), "first long, second short")
    }
    // Alignment padding uses LLVM's NOPs (at most 10 bytes each).
    if let a = asmTestAssemble("nop\n.p2align 4\nret\n", t, "nops") {
        t.equal(asmTestText(a), unhex("90 662e0f1f840000000000 0f1f440000 c3"), "15 bytes of NOPs")
    }
    if let a = asmTestAssemble(".section .rodata\n.byte 1\n.p2align 3\n.byte 2\n", t, "zero pad") {
        t.equal(a.sections[1].data, unhex("01 00000000000000 02"), "data sections pad with zeros")
        t.equal(a.sections[1].align, 8, "section alignment")
    }
}

private func asmDirectives(_ t: Tests) {
    t.section("expressions and directives")
    if let a = asmTestAssemble("""
        .set A, 3
        .set B, A * 4 + 1
        .equ C, (B << 2) | 1
        D = C - 1
        .byte A, B, C, D, -1, 'a', 10 % 3, ~0 & 0xff, !0, 1 == 1, 2 > 1 && 1 < 2
        .short 0x1234
        .long 0x12345678
        .quad -2
        .ascii "ab"
        .asciz "c\\n"
        .zero 2
        .fill 2, 2, 0x0101
        .byte 0b101, 017
        """, t, "data") {
        t.equal(asmTestText(a), unhex("""
            03 0d 35 34 ff 61 01 ff 01 ff 01
            3412 78563412 feffffffffffffff
            6162 630a00 0000 01010101 05 0f
            """), "values")
    }
    if let a = asmTestAssemble("""
        start:
        .rept 3
        nop
        .endr
        .irp r, rax, rbx
        pushq %\\r
        .endr
        .macro TWICE insn, n=2
        .rept \\n
        \\insn
        .endr
        .endm
        TWICE ret
        TWICE hlt, 1
        .if 1 - 1
        ud2
        .elseif 0
        ud2
        .else
        int3
        .endif
        .ifdef start
        cli
        .endif
        .ifndef nothing
        sti
        .endif
        end:
        .size start, end - start
        .type start, @function
        .globl start
        """, t, "macros") {
        t.equal(asmTestText(a), unhex("909090 50 53 c3c3 f4 cc fa fb"), "expansion")
        if let s = a.symbolIndex["start"] {
            t.check(a.symbols[s].size == 11 && a.symbols[s].type == asmSTT_FUNC && a.symbols[s].bind == .global, "start symbol")
        } else { t.check(false, "start symbol") }
    }
    // .altmacro %expr arguments and labels built from them (cpu.S's ISR stubs).
    if let a = asmTestAssemble("""
        .altmacro
        .macro STUB n
        stub_\\n: pushq $\\n
        .endm
        .set i, 0
        .rept 3
        STUB %i
        .set i, i + 1
        .endr
        .noaltmacro
        .quad stub_2 - stub_0
        """, t, "altmacro") {
        t.equal(asmTestText(a), unhex("6a00 6a01 6a02 0400000000000000"), "altmacro")
        t.check(a.symbolIndex["stub_1"] != nil, "stub_1 defined")
    }
    t.check(asmTestError(".incbin \"missing\"\n") != nil, "missing .incbin fails")
    let a = AsmAssembler()
    do {
        try a.assemble(Array(".section .bss\nbuf: .zero 64\n.skip 16\n.section .data\n.incbin \"x\", 1, 2\n".utf8),
                       include: { $0 == "x" ? [1, 2, 3, 4] : nil })
        try a.finish()
        t.equal(a.sections[1].name, ".bss", "bss section")
        t.equal(a.sections[1].size, 80, "bss size")
        t.check(a.sections[1].type == asmSHT_NOBITS, "bss is nobits")
        t.equal(a.sections[2].data, [2, 3], ".incbin skip and count")
        let elf = try asmWriteELF(a)
        if let o = asmReadELF(elf) {
            t.check(o.sections.contains { $0.name == ".bss" && $0.size == 80 && $0.type == asmSHT_NOBITS }, "ELF bss")
            t.check(o.symbols.contains { $0.name == "buf" && $0.bind == 0 }, "ELF local buf")
        } else { t.check(false, "read back ELF") }
    } catch {
        t.check(false, "bss/incbin", error.message)
    }
}

private func asmErrors(_ t: Tests) {
    t.section("errors")
    let bad: [String] = [
        "movq %rax", "addq $1", "frob %rax", "movl %eax, %rbx", "movq $1, (%rax", "jmp 1b", "jmp 1f",
        ".rept 2\nnop", ".macro X\nnop", ".if 1\nnop", ".endif", ".endr", "foo: foo: nop", ".byte 256",
        "movb %ah, %r8b", "leaq (%rsp,%rsp), %rax", "movl (%eax), %eax", ".p2align 40", ".unknown",
        "movq $0x123456789abc, (%rax)", "#include <x.h>", ".intel_syntax", "/* open", ".byte \"x",
        "shlq %rbx, %rax", "movl 4(%rax,%rbx,3), %eax", "%rax", ".set x, y\n.quad x\ny = x",
        ".macro R\nR\n.endm\nR", "jmp", ".long a - b",
    ]
    for s in bad {
        let e = asmTestError(s + "\n")
        t.check(e != nil, "rejects: \(s)")
    }
    if let e = asmTestError("nop\nnop\nmovq %rax\n") { t.equal(e.line, 3, "error line number") }
    // Expansion limits: a .rept bomb fails cleanly.
    var lim = AsmLimits()
    lim.maxStatements = 10_000
    let a = AsmAssembler(limits: lim)
    do {
        try a.assemble(Array(".rept 1000\n.rept 1000\nnop\n.endr\n.endr\n".utf8), include: { _ in nil })
        t.check(false, ".rept bomb is limited")
    } catch {
        t.check(error.message.hasPrefix("too many"), ".rept bomb is limited", error.message)
    }
}

private func asmFuzz(_ t: Tests) {
    t.section("fuzz")
    var seeds: [[UInt8]] = []
    for path in ["cpu.S", "user/libwiffer/start.S"] {
        if let b = t.readFileIfPresent(path) { seeds.append(Array(b.prefix(3000))) }
    }
    seeds.append(Array(".altmacro\n.macro M n\nl\\n: .quad l\\n - .\n.endm\n.set i,0\n.rept 4\nM %i\n.set i,i+1\n.endr\n".utf8))
    seeds.append(Array("1: jmp 1b; jz 1f; .p2align 4; 1: movq %gs:16(%rax,%rbx,8), %r9\n.section .data,\"aw\",@progbits\n.long 1b-.\n".utf8))
    var lim = AsmLimits()
    lim.maxStatements = 20_000
    lim.maxSectionBytes = 1 << 20
    t.fuzz("asm", seeds: seeds, iterations: 3000) { input in
        let a = AsmAssembler(limits: lim)
        do {
            try a.assemble(input, include: { _ in [1, 2, 3] })
            try a.finish()
            let elf = try asmWriteELF(a)
            _ = asmReadELF(elf)
        } catch {}
    }
    // The ELF reader on mutated objects.
    if let a = asmTestAssemble("nop\ncall x\n.section .rodata\n.quad 1\n", t, "fuzz elf seed"),
       let elf = try? asmWriteELF(a) {
        t.fuzz("elf", seeds: [elf], iterations: 3000) { input in _ = asmReadELF(input) }
    }
}

// MARK: - Against clang

private func asmSecName(_ o: AsmELFObject, _ idx: Int) -> String {
    if idx == 0xfff1 { return "*ABS*" }
    if idx == 0 { return "*UND*" }
    return idx < o.sections.count ? o.sections[idx].name : "?"
}

private func asmSymName(_ o: AsmELFObject, _ idx: Int) -> String {
    guard idx < o.symbols.count else { return "?" }
    let s = o.symbols[idx]
    if s.type == asmSTT_SECTION { return "[" + asmSecName(o, s.shndx) + "]" }
    return s.name
}

private func asmSummary(_ o: AsmELFObject) -> (sections: [String], symbols: [String], relocs: [String]) {
    var secs: [String] = []
    for s in o.sections where s.type != 0 && s.type != asmSHT_SYMTAB && s.type != asmSHT_STRTAB && s.type != asmSHT_RELA {
        secs.append("\(s.name) type=\(s.type) flags=\(s.flags) align=\(s.align) entsize=\(s.entsize) size=\(s.size) bytes=\(fnvHex(s.data))")
    }
    var syms: [String] = []
    for (k, s) in o.symbols.enumerated() where k > 0 {
        syms.append("\(asmSymName(o, k)) bind=\(s.bind) type=\(s.type) other=\(s.other) sec=\(asmSecName(o, s.shndx)) value=\(s.value) size=\(s.size)")
    }
    var rels: [String] = []
    for r in o.relocs {
        rels.append("\(asmSecName(o, r.section)) +\(r.offset) type=\(r.type) \(asmSymName(o, r.symbol)) \(r.addend)")
    }
    return (secs.sorted(), syms.sorted(), rels.sorted())
}

private func fnvHex(_ b: [UInt8]) -> String {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    for c in b { h = (h ^ UInt64(c)) &* 0x100_0000_01b3 }
    var out: [UInt8] = []
    for k in 0..<8 { out.append(UInt8(truncatingIfNeeded: h >> UInt64(8 * k))) }
    return hex(out)
}

private func asmCompareLists(_ t: Tests, _ what: String, _ mine: [String], _ theirs: [String]) {
    if mine == theirs { t.passed += 1; return }
    var shown = 0
    for m in mine where !theirs.contains(m) && shown < 6 { print("  only ours:  \(m)"); shown += 1 }
    for c in theirs where !mine.contains(c) && shown < 12 { print("  only clang: \(c)"); shown += 1 }
    t.check(false, what, "\(mine.count) vs \(theirs.count)")
}

private func asmAgainstClang(_ t: Tests) {
    t.section("against clang")
    if host_system("command -v clang >/dev/null 2>&1") != 0 {
        print("skip asm: clang not on PATH, .S comparison not run")
        return
    }
    let files: [(String, String)] = [
        ("cpu.S", "-mno-red-zone -mcmodel=kernel"),
        ("font.S", "-mno-red-zone -mcmodel=kernel"),
        ("user/libwiffer/start.S", ""),
        ("user/libwiffer/font.S", ""),
    ]
    for (path, flags) in files {
        var flat = ""
        for c in path.utf8 { flat.unicodeScalars.append(Unicode.Scalar(c == 0x2f ? 0x5f : c)) }
        let out = "build/hosttest/asm-clang-\(flat).o"
        if host_system("clang -target x86_64-unknown-none-elf \(flags) -c \(path) -o \(out)") != 0 {
            t.check(false, "clang assembles \(path)")
            continue
        }
        guard let theirsBytes = t.readFile(out), let theirs = asmReadELF(theirsBytes) else {
            t.check(false, "read clang's object for \(path)"); continue
        }
        guard let src = t.readFile(path) else { continue }
        let mineBytes: [UInt8]
        do {
            mineBytes = try asmAssemble(src, include: { hostReadFile($0) })
        } catch {
            t.check(false, "assemble \(path)", "line \(error.line): \(error.message)")
            continue
        }
        _ = hostWriteFile("build/hosttest/asm-ours-\(flat).o", mineBytes)
        guard let mine = asmReadELF(mineBytes) else { t.check(false, "read our object for \(path)"); continue }
        let a = asmSummary(mine), b = asmSummary(theirs)
        asmCompareLists(t, "\(path): sections and bytes", a.sections, b.sections)
        asmCompareLists(t, "\(path): symbols", a.symbols, b.symbols)
        asmCompareLists(t, "\(path): relocations", a.relocs, b.relocs)
    }
}

func libTests(_ t: Tests) {
    asmGolden(t)
    asmRelocations(t)
    asmBranches(t)
    asmDirectives(t)
    asmErrors(t)
    asmEmitterTests(t)
    asmFuzz(t)
    asmAgainstClang(t)
}
