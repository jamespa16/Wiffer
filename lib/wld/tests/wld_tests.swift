// Host tests for lib/wld (SELF_HOST_ROADMAP SH3): hand-built objects for
// each feature, then clang-built objects linked by both wld and ld.lld with
// the layout and bytes compared, then the fuzzer.

// MARK: A tiny ELF64 relocatable builder

private struct TSec {
    var name: String
    var type: UInt32 = WLDELF.shtProgbits
    var flags: UInt64
    var data: [UInt8]
    var align: UInt64 = 1
    var size: UInt64? = nil          // NOBITS size
    var relocs: [(UInt64, UInt32, Int, Int64)] = []   // offset, type, symbol (1-based), addend
    var groupMembers: [Int]? = nil   // SHT_GROUP: member section numbers (1-based); info = symbol
    var groupSym = 0
}

private struct TSym {
    var name: String
    var bind: UInt8 = WLDELF.stbGlobal
    var type: UInt8 = WLDELF.sttNotype
    var sec: Int                     // 1-based section number; 0 undef; 0xfff1 abs; 0xfff2 common
    var value: UInt64 = 0
    var size: UInt64 = 0
    var extended = false             // `sec` through SHN_XINDEX, also where it equals a SHN_* value
}

private func tHas(_ s: String, _ sub: String) -> Bool {
    let a = Array(s.utf8), b = Array(sub.utf8)
    guard b.count <= a.count else { return false }
    if b.isEmpty { return true }
    for i in 0...(a.count - b.count) where Array(a[i..<(i + b.count)]) == b { return true }
    return false
}

private func le(_ v: UInt64, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(truncatingIfNeeded: v >> (8 * UInt64($0))) } }

/// Sections are numbered 1... in order; symbols 1... in order (locals first).
private func tObject(_ secs: [TSec], _ syms: [TSym]) -> [UInt8] {
    var shstr: [UInt8] = [0]
    var strtab: [UInt8] = [0]
    func add(_ t: inout [UInt8], _ s: String) -> UInt32 {
        let o = UInt32(t.count); t += Array(s.utf8); t.append(0); return o
    }
    var body: [UInt8] = []
    var headers: [[UInt8]] = [[UInt8](repeating: 0, count: 64)]
    func hdr(_ name: UInt32, _ type: UInt32, _ flags: UInt64, _ off: Int, _ size: UInt64, _ link: UInt32,
             _ info: UInt32, _ align: UInt64, _ ent: UInt64) -> [UInt8] {
        le(UInt64(name), 4) + le(UInt64(type), 4) + le(flags, 8) + le(0, 8) + le(UInt64(off + 64), 8) +
            le(size, 8) + le(UInt64(link), 4) + le(UInt64(info), 4) + le(align, 8) + le(ent, 8)
    }
    let nUser = secs.count
    let relaSecs = secs.enumerated().filter { !$0.element.relocs.isEmpty }.map { $0.offset }
    let symtabIndex = nUser + relaSecs.count + 1
    let extended = syms.contains { $0.extended }
    let firstGlobal = 1 + syms.prefix { $0.bind == WLDELF.stbLocal }.count
    for s in secs {
        while body.count % 8 != 0 { body.append(0) }
        let off = body.count
        var data = s.data
        if let m = s.groupMembers { data = le(1, 4); for x in m { data += le(UInt64(x), 4) } }
        if s.type != WLDELF.shtNobits { body += data }
        let size = s.size ?? UInt64(data.count)
        let isGroup = s.groupMembers != nil
        headers.append(hdr(add(&shstr, s.name), isGroup ? WLDELF.shtGroup : s.type, s.flags, off, size,
                           isGroup ? UInt32(symtabIndex) : 0, isGroup ? UInt32(s.groupSym) : 0, s.align, isGroup ? 4 : 0))
    }
    for i in relaSecs {
        while body.count % 8 != 0 { body.append(0) }
        let off = body.count
        for r in secs[i].relocs { body += le(r.0, 8) + le(UInt64(r.2) << 32 | UInt64(r.1), 8) + le(UInt64(bitPattern: r.3), 8) }
        headers.append(hdr(add(&shstr, ".rela" + secs[i].name), WLDELF.shtRela, WLDELF.shfInfoLink, off,
                           UInt64(secs[i].relocs.count * 24), UInt32(symtabIndex), UInt32(i + 1), 8, 24))
    }
    while body.count % 8 != 0 { body.append(0) }
    let symOff = body.count
    body += [UInt8](repeating: 0, count: 24)
    for s in syms {
        body += le(UInt64(add(&strtab, s.name)), 4) + [s.bind << 4 | s.type, 0] + le(s.extended ? 0xffff : UInt64(s.sec), 2) + le(s.value, 8) + le(s.size, 8)
    }
    headers.append(hdr(add(&shstr, ".symtab"), WLDELF.shtSymtab, 0, symOff, UInt64((syms.count + 1) * 24),
                       UInt32(symtabIndex + 1), UInt32(firstGlobal), 8, 24))
    let strOff = body.count
    body += strtab
    headers.append(hdr(add(&shstr, ".strtab"), WLDELF.shtStrtab, 0, strOff, UInt64(strtab.count), 0, 0, 1, 0))
    if extended {
        while body.count % 8 != 0 { body.append(0) }
        let off = body.count
        body += le(0, 4)
        for s in syms { body += le(s.extended ? UInt64(s.sec) : 0, 4) }
        headers.append(hdr(add(&shstr, ".symtab_shndx"), WLDELF.shtSymtabShndx, 0, off, UInt64((syms.count + 1) * 4),
                           UInt32(symtabIndex), 0, 4, 4))
    }
    let shName = add(&shstr, ".shstrtab")
    let shstrOff = body.count
    body += shstr
    headers.append(hdr(shName, WLDELF.shtStrtab, 0, shstrOff, UInt64(shstr.count), 0, 0, 1, 0))
    while body.count % 8 != 0 { body.append(0) }
    let shoff = 64 + body.count
    var ehdr: [UInt8] = [0x7f, 0x45, 0x4c, 0x46, 2, 1, 1, 0] + [UInt8](repeating: 0, count: 8)
    ehdr += le(1, 2) + le(62, 2) + le(1, 4) + le(0, 8) + le(0, 8) + le(UInt64(shoff), 8) + le(0, 4)
    // Numbers from SHN_LORESERVE on are in the first section header.
    if headers.count >= 0xff00 {
        headers[0].replaceSubrange(32..<40, with: le(UInt64(headers.count), 8))
        headers[0].replaceSubrange(40..<44, with: le(UInt64(headers.count - 1), 4))
        ehdr += le(64, 2) + le(0, 2) + le(0, 2) + le(64, 2) + le(0, 2) + le(0xffff, 2)
    } else {
        ehdr += le(64, 2) + le(0, 2) + le(0, 2) + le(64, 2) + le(UInt64(headers.count), 2) + le(UInt64(headers.count - 1), 2)
    }
    var out = ehdr + body
    for h in headers { out += h }
    return out
}

private func tArchive(_ members: [(String, [UInt8])]) -> [UInt8] {
    var out = Array("!<arch>\n".utf8)
    func field(_ s: String, _ n: Int) -> [UInt8] {
        var b = Array(s.utf8); while b.count < n { b.append(0x20) }; return Array(b.prefix(n))
    }
    for (name, data) in members {
        out += field(name + "/", 16) + field("0", 12) + field("0", 6) + field("0", 6) + field("644", 8)
        out += field("\(data.count)", 10) + [0x60, 0x0a]
        out += data
        if data.count % 2 == 1 { out.append(0x0a) }
    }
    return out
}

private let AX: UInt64 = WLDELF.shfAlloc | WLDELF.shfExecInstr
private let AW: UInt64 = WLDELF.shfAlloc | WLDELF.shfWrite
private let A: UInt64 = WLDELF.shfAlloc

private let testScript = """
ENTRY(_start)
PHDRS { text PT_LOAD FLAGS(5); rodata PT_LOAD FLAGS(4); data PT_LOAD FLAGS(6); }
SECTIONS {
  . = 0x400000;
  .text : { KEEP(*(.text.keep)) *(.text .text.*) } :text
  . = ALIGN(CONSTANT(MAXPAGESIZE));
  .rodata : { *(.rodata .rodata.*) } :rodata
  . = ALIGN(4096);
  .data : { *(.data .data.*) *(.got) } :data
  .bss : { *(.bss .bss.*) *(COMMON) } :data
  /DISCARD/ : { *(.eh_frame*) *(.note .note.*) *(.comment) }
}
"""

private func link(_ objs: [[UInt8]], gc: Bool = true, script: String? = testScript,
                  configure: (inout WLDOptions) -> Void = { _ in }) -> Result<WLDOutput, WLDError> {
    var o = WLDOptions()
    o.gcSections = gc
    do throws(WLDError) {
        if let s = script { o.script = try wldParseScript(Array(s.utf8)) }
        configure(&o)
        let inputs = objs.enumerated().map { WLDInput(name: "t\($0.offset).o", bytes: $0.element) }
        return .success(try wldLink(inputs, o))
    } catch {
        return .failure(error)
    }
}

/// Bytes at virtual address `addr` in a linked image (via the section table in the output).
private func bytesAt(_ out: WLDOutput, _ addr: UInt64, _ n: Int) -> [UInt8] {
    for s in out.sections where !s.nobits && addr >= s.address && addr + UInt64(n) <= s.address + s.size {
        let off = Int(s.offset + (addr - s.address))
        return Array(out.bytes[off..<(off + n)])
    }
    return []
}

private func u32(_ b: [UInt8]) -> UInt32 { b.count < 4 ? 0 : UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24 }
private func u64(_ b: [UInt8]) -> UInt64 { b.count < 8 ? 0 : UInt64(u32(Array(b[0..<4]))) | UInt64(u32(Array(b[4..<8]))) << 32 }

func libTests(_ t: Tests) {
    scriptTests(t)
    globTests(t)
    x86Tests(t)
    relocationTests(t)
    resolutionTests(t)
    gcTests(t)
    layoutTests(t)
    simdCheckTests(t)
    clangTests(t)
    fuzzTests(t)
}

// MARK: Script

private func scriptTests(_ t: Tests) {
    t.section("script")
    for path in ["linker.ld", "user/user.ld"] {
        guard let b = t.readFile(path) else { continue }
        do throws(WLDError) {
            let s = try wldParseScript(b)
            t.check(s.hasSections, "\(path): SECTIONS")
            t.check(s.entry == "kernel_main" || s.entry == "_start", "\(path): ENTRY")
            t.check(s.phdrs.count >= 3, "\(path): PHDRS")
            var outs: [String] = []
            for c in s.commands { if case .output(let d) = c { outs.append(d.name) } }
            t.check(outs.contains(".text") && outs.contains(".bss") && outs.contains("/DISCARD/"), "\(path): sections", outs.joined(separator: " "))
        } catch {
            t.check(false, "\(path) parses", error.message)
        }
    }
    func eval(_ e: String, dot: UInt64 = 0) -> UInt64? {
        do throws(WLDError) {
            let s = try wldParseScript(Array("SECTIONS { x = \(e); }".utf8))
            guard case .assign(_, let ex, _) = s.commands[0] else { return nil }
            var c = WLDExprContext()
            c.dot = dot
            c.maxPageSize = 0x1000
            return try ex.evaluate(c)
        } catch { return nil }
    }
    t.equal(eval("1 + 2 * 3"), 7, "precedence")
    t.equal(eval("(1 + 2) * 3"), 9, "parentheses")
    t.equal(eval("0x10 << 4 | 1"), 0x101, "shift and or")
    t.equal(eval("ALIGN(0x1000)", dot: 0x1234), 0x2000, "ALIGN(a)")
    t.equal(eval("ALIGN(0x1001, 16)"), 0x1010, "ALIGN(x, a)")
    t.equal(eval("ALIGN(CONSTANT(MAXPAGESIZE))", dot: 1), 0x1000, "CONSTANT(MAXPAGESIZE)")
    t.equal(eval("MAX(3, 9) - MIN(3, 9)"), 6, "MAX MIN")
    t.equal(eval("4K + 1M"), 4096 + (1 << 20), "K/M suffixes")
    t.equal(eval("-1"), UInt64.max, "unary minus")
    t.equal(eval(". + 8", dot: 0x10), 0x18, "dot")
    t.check(eval("1 / 0") == nil, "division by zero is an error")
    t.check(eval("ALIGN(3)") == nil, "ALIGN by a non-power of two is an error")
    t.check(eval("(1 + 2") == nil, "unbalanced parentheses")
    t.check(eval("1 +") == nil, "dangling operator")
    // Nesting is bounded by the token limit, not the stack.
    let deep = String(repeating: "(", count: 3000) + "1" + String(repeating: ")", count: 3000)
    t.check(eval(deep) == nil, "very deep nesting fails cleanly")
    for bad in ["SECTIONS {", "PHDRS { x PT_BOGUS; }", "INPUT(foo.o)", "SECTIONS { .t : { SORT(*)(.text) } }",
                "SECTIONS { /* unterminated", "ENTRY(a b)"] {
        var failed = false
        do throws(WLDError) { _ = try wldParseScript(Array(bad.utf8)) } catch { failed = true }
        t.check(failed, "rejects: \(bad)")
    }
}

private func globTests(_ t: Tests) {
    t.section("glob")
    t.check(wldGlob(".text.*", ".text.foo"), ".text.* matches .text.foo")
    t.check(!wldGlob(".text.*", ".text"), ".text.* does not match .text")
    t.check(wldGlob("*", ""), "* matches empty")
    t.check(wldGlob("*kernelEntry*", "$e4main11kernelEntryyyF"), "infix")
    t.check(wldGlob(".eh_frame*", ".eh_frame"), "trailing *")
    t.check(wldGlob("a?c", "abc") && !wldGlob("a?c", "ac"), "?")
    t.check(wldGlob("[a-c]x", "bx") && !wldGlob("[a-c]x", "dx") && wldGlob("[!a]x", "bx"), "classes")
    t.check(!wldGlob("abc", "abcd") && wldGlob("a*b*c", "aXXbYYc"), "backtracking")
}

// MARK: x86 decoder

private func x86Tests(_ t: Tests) {
    t.section("x86 decoder")
    let cases: [([UInt8], Int, Bool)] = [
        ([0x55], 1, false),                                   // push %rbp
        ([0x48, 0x89, 0xe5], 3, false),                       // mov %rsp,%rbp
        ([0x48, 0xb8, 1, 2, 3, 4, 5, 6, 7, 8], 10, false),     // movabs
        ([0xb8, 1, 2, 3, 4], 5, false),                       // mov $imm32,%eax
        ([0x66, 0xb8, 1, 2], 4, false),                       // mov $imm16,%ax
        ([0xe8, 0, 0, 0, 0], 5, false),                       // call rel32
        ([0x0f, 0x84, 0, 0, 0, 0], 6, false),                 // je rel32
        ([0x48, 0x8b, 0x05, 0, 0, 0, 0], 7, false),           // mov rip+disp32
        ([0x48, 0x8b, 0x44, 0x24, 0x08], 5, false),           // mov 8(%rsp),%rax
        ([0x8b, 0x04, 0x25, 0, 0, 0, 0], 7, false),           // SIB no base
        ([0xf6, 0x45, 0xf0, 0x01], 4, false),                 // testb $1,-0x10(%rbp)
        ([0xf7, 0xd8], 2, false),                             // neg %eax (no imm)
        ([0x0f, 0x10, 0x07], 3, true),                        // movups (%rdi),%xmm0
        ([0x66, 0x0f, 0xef, 0xc0], 4, true),                  // pxor
        ([0xf3, 0x0f, 0x1e, 0xfa], 4, false),                 // endbr64
        ([0x0f, 0xae, 0x00], 3, false),                       // fxsave (%rax)
        ([0x66, 0x0f, 0x3a, 0x0f, 0xc1, 0x08], 6, true),      // palignr
        ([0xc5, 0xf8, 0x77], 2, true),                        // vzeroupper (VEX: flagged)
        ([0xc3], 1, false),
        ([0x0f, 0x05], 2, false),                             // syscall
        ([0xc8, 0x10, 0x00, 0x00], 4, false),                 // enter
        ([0xa1, 1, 2, 3, 4, 5, 6, 7, 8], 9, false),           // movabs moffs
        ([0x0f, 0x38, 0xf0, 0x07], 4, false),                 // movbe (not SIMD)
    ]
    for (code, len, simd) in cases {
        let r = wldX86Length(code, 0)
        t.equal(r?.length ?? -1, simd && code[0] == 0xc5 ? 1 : len, "length of \(hex(code))")
        t.check((r?.simd ?? !simd) == simd, "SIMD flag of \(hex(code))")
    }
    t.check(wldX86Length([0x48], 0) == nil, "lone REX")
    t.check(wldX86Length([0x06], 0) == nil, "invalid in 64-bit mode")
    t.check(wldX86Length([0xe8, 0, 0], 0) == nil, "truncated immediate")
    t.check(wldFindSIMD([0x55, 0x48, 0x89, 0xe5, 0x5d, 0xc3]) == .clean, "clean function")
    t.check(wldFindSIMD([0x55, 0x0f, 0x28, 0xc1, 0xc3]) == .simd(offset: 1), "movaps found at 1")
    t.check(wldFindSIMD([0x90, 0x06]) == .undecodable(offset: 1), "undecodable reported")
}

// MARK: Relocations

private func relocationTests(_ t: Tests) {
    t.section("relocations")
    // _start: call f (PLT32); movabs $data,%rax (64); mov data(%rip),%eax (PC32);
    // mov $data,%ecx (32S); mov f@GOTPCREL(%rip),%rax (REX_GOTPCRELX -> lea);
    // call *f@GOTPCREL(%rip) (GOTPCRELX -> addr32 call); jmp *f@GOTPCREL(%rip) (-> jmp; nop)
    // add g@GOTPCREL(%rip),%rax (REX_GOTPCRELX, not relaxable -> .got)
    var code: [UInt8] = []
    var rel: [(UInt64, UInt32, Int, Int64)] = []
    code += [0xe8, 0, 0, 0, 0]; rel.append((1, WLDReloc.plt32, 3, -4))                      // 0
    code += [0x48, 0xb8] + [UInt8](repeating: 0, count: 8); rel.append((7, WLDReloc.r64, 2, 8)) // 5
    code += [0x8b, 0x05, 0, 0, 0, 0]; rel.append((17, WLDReloc.pc32, 2, -4))               // 15
    code += [0xc7, 0xc1, 0, 0, 0, 0]; rel.append((23, WLDReloc.r32s, 2, 0))                 // 21
    code += [0x48, 0x8b, 0x05, 0, 0, 0, 0]; rel.append((30, WLDReloc.rexGotpcrelx, 3, -4))  // 27
    code += [0xff, 0x15, 0, 0, 0, 0]; rel.append((36, WLDReloc.gotpcrelx, 3, -4))          // 34
    code += [0xff, 0x25, 0, 0, 0, 0]; rel.append((42, WLDReloc.gotpcrelx, 3, -4))          // 40
    code += [0x48, 0x03, 0x05, 0, 0, 0, 0]; rel.append((49, WLDReloc.rexGotpcrelx, 4, -4))  // 46
    code += [0, 0, 0, 0]; rel.append((53, WLDReloc.size32, 2, 1))                          // 53
    let start = 0x400000 as UInt64
    let a = tObject([TSec(name: ".text", flags: AX, data: code, align: 16, relocs: rel),
                     TSec(name: ".data", flags: AW, data: [1, 2, 3, 4, 5, 6, 7, 8], align: 8)],
                    [TSym(name: "_start", type: WLDELF.sttFunc, sec: 1, size: UInt64(code.count)),
                     TSym(name: "data", type: WLDELF.sttObject, sec: 2, size: 8),
                     TSym(name: "f", sec: 0),
                     TSym(name: "g", sec: 0)])
    let b = tObject([TSec(name: ".text.f", flags: AX, data: [0xc3], align: 1),
                     TSec(name: ".rodata.g", flags: A, data: [9, 9, 9, 9], align: 4)],
                    [TSym(name: "f", type: WLDELF.sttFunc, sec: 1, size: 1),
                     TSym(name: "g", type: WLDELF.sttObject, sec: 2, size: 4)])
    switch link([a, b]) {
    case .failure(let e): t.check(false, "link", e.message)
    case .success(let out):
        let f = out.symbols["f"] ?? 0, data = out.symbols["data"] ?? 0, g = out.symbols["g"] ?? 0
        t.equal(out.entry, start, "entry is _start at the script's base")
        t.equal(Int64(Int32(bitPattern: u32(bytesAt(out, start + 1, 4)))), Int64(f) - Int64(start + 5), "PLT32")
        t.equal(u64(bytesAt(out, start + 7, 8)), data + 8, "R_X86_64_64 with addend")
        t.equal(Int64(Int32(bitPattern: u32(bytesAt(out, start + 17, 4)))), Int64(data) - Int64(start + 21), "PC32")
        t.equal(UInt64(u32(bytesAt(out, start + 23, 4))), data, "32S")
        t.equal(bytesAt(out, start + 28, 1), [0x8d], "mov GOTPCREL relaxed to lea")
        t.equal(Int64(Int32(bitPattern: u32(bytesAt(out, start + 30, 4)))), Int64(f) - Int64(start + 34), "lea target")
        t.equal(bytesAt(out, start + 34, 2), [0x67, 0xe8], "call *GOT relaxed to addr32 call")
        t.equal(Int64(Int32(bitPattern: u32(bytesAt(out, start + 36, 4)))), Int64(f) - Int64(start + 40), "call target")
        t.equal(bytesAt(out, start + 40, 1), [0xe9], "jmp *GOT relaxed to jmp")
        t.equal(bytesAt(out, start + 45, 1), [0x90], "jmp relaxation pads with nop")
        t.equal(Int64(Int32(bitPattern: u32(bytesAt(out, start + 41, 4)))), Int64(f) - Int64(start + 45), "jmp target")
        t.equal(out.gotEntries, 1, "one GOT entry (add is not relaxable)")
        let slot = Int64(start + 53) + Int64(Int32(bitPattern: u32(bytesAt(out, start + 49, 4))))
        t.equal(u64(bytesAt(out, UInt64(slot), 8)), g, "GOT slot holds g")
        t.equal(u32(bytesAt(out, start + 53, 4)), 9, "SIZE32 = size + addend")
        t.equal(out.relaxedGOT, 3, "three relaxations")
        t.check(out.segments.count == 3, "three PT_LOADs", "\(out.segments.count)")
        t.check(out.segments.allSatisfy { $0.offset % 0x1000 == $0.vaddr % 0x1000 }, "offset ≡ vaddr mod page")
        t.equal(out.segments.first?.flags ?? 0, 5, "text R+X")
    }
    // Overflow: 32S of an address above 2 GiB.
    let hi = tObject([TSec(name: ".text", flags: AX, data: [0xc7, 0xc1, 0, 0, 0, 0], relocs: [(2, WLDReloc.r32s, 1, 0)])],
                     [TSym(name: "_start", sec: 1)])
    if case .failure(let e) = link([hi], script: "ENTRY(_start) SECTIONS { . = 0x100000000; .text : { *(.text) } }") {
        t.check(tHas(e.message, "out of range"), "32S overflow message", e.message)
    } else { t.check(false, "32S overflow is an error") }
    // R_X86_64_32 at 0xffffffff80000000 is out of range; 32S is fine.
    let k32 = tObject([TSec(name: ".text", flags: AX, data: [0, 0, 0, 0, 0, 0, 0, 0],
                            relocs: [(0, WLDReloc.r32s, 1, 0)])], [TSym(name: "_start", sec: 1)])
    if case .success(let out) = link([k32], script: "ENTRY(_start) SECTIONS { . = 0xffffffff80000000; .text : { *(.text) } }") {
        t.equal(u32(bytesAt(out, 0xffffffff80000000, 4)), 0x80000000, "32S in the kernel's top 2 GiB")
    } else { t.check(false, "kernel-model link") }
    // Unsupported relocation type.
    let bad = tObject([TSec(name: ".text", flags: AX, data: [0, 0, 0, 0], relocs: [(0, 19, 1, 0)])], [TSym(name: "_start", sec: 1)])
    if case .failure(let e) = link([bad]) { t.check(tHas(e.message, "unsupported"), "unsupported relocation", e.message) }
    else { t.check(false, "TLS relocation rejected") }
}

// MARK: Resolution

private func resolutionTests(_ t: Tests) {
    t.section("resolution")
    let user = tObject([TSec(name: ".text", flags: AX, data: [0xe8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                             relocs: [(1, WLDReloc.plt32, 2, -4), (5, WLDReloc.r64, 3, 0)])],
                       [TSym(name: "_start", sec: 1), TSym(name: "f", sec: 0),
                        TSym(name: "w", bind: WLDELF.stbWeak, sec: 0)])
    // Undefined.
    if case .failure(let e) = link([user]) {
        t.check(tHas(e.message, "undefined symbol: f"), "undefined symbol reported", e.message)
        t.check(!tHas(e.message, "undefined symbol: w"), "weak undefined is not an error")
    } else { t.check(false, "undefined symbol is an error") }
    // Weak definition replaced by a strong one; weak undefined resolves to 0.
    let weakF = tObject([TSec(name: ".text.wf", flags: AX, data: [0xcc])],
                        [TSym(name: "f", bind: WLDELF.stbWeak, type: WLDELF.sttFunc, sec: 1, size: 1)])
    let strongF = tObject([TSec(name: ".text.sf", flags: AX, data: [0xc3])],
                          [TSym(name: "f", type: WLDELF.sttFunc, sec: 1, size: 1)])
    if case .success(let out) = link([user, weakF, strongF]) {
        let f = out.symbols["f"] ?? 0
        t.equal(bytesAt(out, f, 1), [0xc3], "strong definition wins over weak")
        t.equal(u64(bytesAt(out, 0x400005, 8)), 0, "undefined weak is 0")
    } else { t.check(false, "weak/strong link") }
    // Duplicate.
    if case .failure(let e) = link([user, strongF, strongF]) {
        t.check(tHas(e.message, "duplicate symbol: f"), "duplicate symbol", e.message)
    } else { t.check(false, "duplicate symbol is an error") }
    // Archive: only the member that defines f is pulled in.
    let other = tObject([TSec(name: ".text.o", flags: AX, data: [0x90])], [TSym(name: "other", sec: 1),
                                                                         TSym(name: "f", sec: 0)])
    let ar = tArchive([("other.o", other), ("f.o", strongF)])
    if case .success(let out) = link([user, ar]) {
        t.check(out.symbols["f"] != nil, "archive member pulled for f")
        t.check(out.symbols["other"] == nil, "unneeded member left out")
    } else { t.check(false, "archive link") }
    // Members can be parsed independently and names survive.
    do throws(WLDError) {
        let ms = try wldParseArchive(name: "lib.a", bytes: ar)
        t.equal(ms.map { $0.name }, ["lib.a(other.o)", "lib.a(f.o)"], "archive member names")
    } catch { t.check(false, "archive parse", error.message) }
    // COMMON symbols: largest size and alignment win; a definition beats them.
    let c1 = tObject([TSec(name: ".text", flags: AX, data: [0, 0, 0, 0, 0, 0, 0, 0], relocs: [(0, WLDReloc.r64, 2, 0)])],
                     [TSym(name: "_start", sec: 1), TSym(name: "buf", type: WLDELF.sttObject, sec: 0xfff2, value: 8, size: 16)])
    let c2 = tObject([], [TSym(name: "buf", type: WLDELF.sttObject, sec: 0xfff2, value: 64, size: 100)])
    if case .success(let out) = link([c1, c2]) {
        let buf = out.symbols["buf"] ?? 1
        t.equal(buf % 64, 0, "common alignment")
        t.check(out.sections.contains { $0.name == ".bss" && $0.nobits && $0.size >= 100 }, "common in .bss")
    } else { t.check(false, "common link") }
    // COMDAT: the second copy of a group is dropped.
    func comdat(_ byte: UInt8) -> [UInt8] {
        tObject([TSec(name: ".group", flags: 0, data: [], groupMembers: [2], groupSym: 1),
                 TSec(name: ".text.inl", flags: AX | WLDELF.shfGroup, data: [byte])],
                [TSym(name: "inl", bind: WLDELF.stbWeak, type: WLDELF.sttFunc, sec: 2, size: 1)])
    }
    let callInl = tObject([TSec(name: ".text", flags: AX, data: [0xe8, 0, 0, 0, 0], relocs: [(1, WLDReloc.plt32, 2, -4)])],
                          [TSym(name: "_start", sec: 1), TSym(name: "inl", sec: 0)])
    if case .success(let out) = link([callInl, comdat(0xc3), comdat(0xcc)]) {
        t.equal(bytesAt(out, out.symbols["inl"] ?? 0, 1), [0xc3], "first COMDAT copy kept")
        let text = out.sections.first { $0.name == ".text" }
        t.equal(Int(text?.size ?? 0), 6, "second copy dropped")
    } else { t.check(false, "COMDAT link") }
    // More than 65,280 sections: numbers that equal SHN_LORESERVE, SHN_ABS,
    // SHN_COMMON and SHN_XINDEX are real sections when they come through
    // the table of extended numbers.
    let many: [Int] = [0xfeff, 0xff00, 0xfff1, 0xfff2, 0xffff, 0x10000]
    var secs = [TSec(name: ".text._start", flags: AX, data: [UInt8](repeating: 0, count: many.count * 8),
                     relocs: many.indices.map { (UInt64($0 * 8), WLDReloc.r64, $0 + 2, 0) })]
    for k in 2...0x10000 { secs.append(TSec(name: ".text.f", flags: AX, data: [UInt8(truncatingIfNeeded: k * 7 >> 3)])) }
    let big = tObject(secs, [TSym(name: "_start", sec: 1)]
                      + many.map { TSym(name: "f\($0)", type: WLDELF.sttFunc, sec: $0, size: 1, extended: $0 >= 0xff00) }
                      + [TSym(name: "abs", sec: 0xfff1, value: 0x1234)])
    for gc in [false, true] {
        switch link([big], gc: gc) {
        case .success(let out):
            for (i, k) in many.enumerated() {
                let a = u64(bytesAt(out, (out.symbols["_start"] ?? 0) + UInt64(i * 8), 8))
                t.equal(a, out.symbols["f\(k)"] ?? 0, "section \(k), gc \(gc): the reference")
                t.equal(bytesAt(out, a, 1), [UInt8(truncatingIfNeeded: k * 7 >> 3)], "section \(k), gc \(gc): its bytes")
            }
            t.equal(out.symbols["abs"] ?? 0, 0x1234, "SHN_ABS itself, gc \(gc)")
            let size = out.sections.first { $0.name == ".text" }?.size ?? 0
            t.equal(Int(size), many.count * 8 + (gc ? many.count : 0xffff), "size of .text, gc \(gc)")
        case .failure(let e): t.check(false, "many sections, gc \(gc)", e.message)
        }
    }
    // __start_/__stop_ for a C-identifier section.
    let ss = tObject([TSec(name: ".text", flags: AX, data: [UInt8](repeating: 0, count: 16),
                           relocs: [(0, WLDReloc.r64, 2, 0), (8, WLDReloc.r64, 3, 0)]),
                      TSec(name: "myset", flags: AW, data: [1, 2, 3, 4, 5, 6])],
                     [TSym(name: "_start", sec: 1), TSym(name: "__start_myset", sec: 0), TSym(name: "__stop_myset", sec: 0)])
    if case .success(let out) = link([ss]) {
        let s0 = u64(bytesAt(out, 0x400000, 8)), s1 = u64(bytesAt(out, 0x400008, 8))
        t.equal(s1 &- s0, 6, "__stop_ - __start_ is the section size")
        t.check(out.sections.contains { $0.name == "myset" }, "myset kept as an orphan (gc root via __start_)")
    } else { t.check(false, "__start_ link") }
}

// MARK: GC

private func gcTests(_ t: Tests) {
    t.section("gc-sections")
    let obj = tObject([TSec(name: ".text._start", flags: AX, data: [0xe8, 0, 0, 0, 0], relocs: [(1, WLDReloc.plt32, 2, -4)]),
                       TSec(name: ".text.used", flags: AX, data: [0xc3]),
                       TSec(name: ".text.unused", flags: AX, data: [0xc3, 0xc3]),
                       TSec(name: ".text.keep", flags: AX, data: [0x90, 0x90, 0x90]),
                       TSec(name: ".eh_frame", flags: A, data: [0, 0, 0, 0], relocs: [(0, WLDReloc.pc32, 3, 0)]),
                       TSec(name: ".data.dead", flags: AW, data: [1])],
                      [TSym(name: "_start", sec: 1), TSym(name: "used", sec: 2), TSym(name: "unused", sec: 3)])
    if case .success(let out) = link([obj]) {
        t.check(out.symbols["used"] != nil, "referenced section kept")
        t.check(out.symbols["unused"] == nil, "unreferenced section dropped (eh_frame is discarded, not a root)")
        let text = out.sections.first { $0.name == ".text" }
        t.equal(Int(text?.size ?? 0), 3 + 5 + 1, "KEEP section first, then the live ones")
        t.equal(bytesAt(out, 0x400000, 3), [0x90, 0x90, 0x90], "KEEP(*(.text.keep)) placed first")
        t.check(!out.sections.contains { $0.name == ".data" }, "dead .data dropped")
    } else { t.check(false, "gc link") }
    if case .success(let out) = link([obj], gc: false) {
        t.check(out.symbols["unused"] != nil, "no gc: everything kept")
    } else { t.check(false, "no-gc link") }
    // Reference from a live section into /DISCARD/ is an error.
    let disc = tObject([TSec(name: ".text", flags: AX, data: [0, 0, 0, 0], relocs: [(0, WLDReloc.pc32, 2, 0)]),
                        TSec(name: ".comment", flags: A, data: [1])],
                       [TSym(name: "_start", sec: 1), TSym(name: "c", sec: 2)])
    if case .failure(let e) = link([disc]) { t.check(tHas(e.message, "discarded"), "reference to discarded section", e.message) }
    else { t.check(false, "reference into /DISCARD/ is an error") }
}

// MARK: Layout

private func layoutTests(_ t: Tests) {
    t.section("layout")
    let obj = tObject([TSec(name: ".text", flags: AX, data: [0xc3], align: 16),
                       TSec(name: ".rodata.x", flags: A, data: [1, 2, 3], align: 8),
                       TSec(name: ".data", flags: AW, data: [4], align: 4),
                       TSec(name: ".bss", type: WLDELF.shtNobits, flags: AW, data: [], align: 32, size: 0x2000),
                       TSec(name: ".weird", flags: A, data: [7])],
                      [TSym(name: "_start", sec: 1)])
    if case .success(let out) = link([obj], gc: false) {
        let names = out.sections.map { $0.name }
        t.equal(names, [".text", ".rodata", ".weird", ".data", ".bss"], "script order; orphan after .rodata")
        if let ro = out.sections.first(where: { $0.name == ".rodata" }) { t.equal(ro.address, 0x401000, "ALIGN(MAXPAGESIZE)") }
        if let d = out.sections.first(where: { $0.name == ".data" }), let b = out.sections.first(where: { $0.name == ".bss" }) {
            t.equal(d.address, 0x402000, ".data at ALIGN(4096)")
            t.equal(b.address % 32, 0, ".bss aligned")
            t.check(b.address >= d.address + d.size, ".bss after .data")
        }
        let data = out.segments.first { $0.flags == 6 }
        t.check(data != nil && data!.memsz > data!.filesz, ".bss in memsz only")
        t.check(out.warnings.contains { tHas($0, ".weird") }, "orphan warning")
        t.equal(out.bytes[0..<4].map { $0 }, [0x7f, 0x45, 0x4c, 0x46], "ELF magic")
        t.equal(Int(out.bytes[16]), 2, "ET_EXEC")
        t.check(out.segments.allSatisfy { $0.offset + $0.filesz <= UInt64(out.bytes.count) }, "segments inside the file")
    } else { t.check(false, "layout link") }
    // A data segment with only .bss must still have p_offset inside the file
    // (elf.swift rejects "segment outside the file").
    let bssOnly = tObject([TSec(name: ".text", flags: AX, data: [0xc3]),
                           TSec(name: ".bss", type: WLDELF.shtNobits, flags: AW, data: [], align: 8, size: 16)],
                          [TSym(name: "_start", sec: 1)])
    for emit in [true, false] {
        if case .success(let out) = link([bssOnly], gc: false, configure: { $0.emitSymbols = emit }) {
            t.check(out.segments.allSatisfy { $0.offset <= UInt64(out.bytes.count) && $0.offset + $0.filesz <= UInt64(out.bytes.count) },
                    "bss-only segment offset inside the file (symbols \(emit))")
        } else { t.check(false, "bss-only link") }
    }
    // Default layout (no script) and PT_GNU_STACK size.
    if case .success(let out) = link([obj], gc: false, script: nil, configure: { $0.stackSize = 0x80000 }) {
        let st = out.segments.first { $0.type == WLDELF.ptGNUStack }
        t.equal(st?.memsz ?? 0, 0x80000, "PT_GNU_STACK p_memsz = stack size")
        t.equal(st?.flags ?? 0, 6, "PT_GNU_STACK is RW, not X")
        t.equal(out.entry, out.sections.first { $0.name == ".text" }?.address ?? 1, "default entry _start")
    } else { t.check(false, "default layout link") }
    if case .success(let out) = link([obj], gc: false, configure: { $0.stackSize = 0x4000 }) {
        t.equal(out.segments.last?.type ?? 0, WLDELF.ptGNUStack, "stack size adds PT_GNU_STACK to PHDRS")
    } else { t.check(false, "PHDRS + stack link") }
    if case .success(let out) = link([obj], gc: false) {
        t.check(!out.segments.contains { $0.type == WLDELF.ptGNUStack }, "PHDRS without stack size: no PT_GNU_STACK (as lld)")
    }
    // Missing entry: a warning, entry 0.
    let noEntry = tObject([TSec(name: ".text", flags: AX, data: [0xc3])], [TSym(name: "main", sec: 1)])
    if case .success(let out) = link([noEntry], gc: false) {
        t.equal(out.entry, 0, "no entry symbol: e_entry 0")
        t.check(out.warnings.contains { tHas($0, "entry symbol") }, "entry warning")
    } else { t.check(false, "no-entry link") }
}

// MARK: SIMD check

private func simdCheckTests(_ t: Tests) {
    t.section("entry-point SIMD check")
    let obj = tObject([TSec(name: ".text", flags: AX, data: [0x55, 0x5d, 0xc3, 0x0f, 0x28, 0xc1, 0xc3])],
                      [TSym(name: "_start", type: WLDELF.sttFunc, sec: 1, value: 0, size: 3),
                       TSym(name: "vec", type: WLDELF.sttFunc, sec: 1, value: 3, size: 4)])
    if case .success = link([obj], configure: { $0.noSIMDSymbols = ["_start"] }) {} else { t.check(false, "clean entry passes") }
    if case .failure(let e) = link([obj], configure: { $0.noSIMDSymbols = ["_start", "v*"] }) {
        t.check(tHas(e.message, "SIMD instruction in vec+0x0"), "SIMD found", e.message)
    } else { t.check(false, "SIMD in a checked function is an error") }
    if case .failure(let e) = link([obj], configure: { $0.noSIMDSymbols = ["kernel_main"] }) {
        t.check(tHas(e.message, "no symbol kernel_main"), "missing exact name", e.message)
    } else { t.check(false, "missing checked symbol is an error") }
    if case .success = link([obj], configure: { $0.noSIMDSymbols = ["*nomatch*"] }) {} else { t.check(false, "glob matching nothing is fine") }
}

// MARK: clang objects vs ld.lld

/// Section (name -> (addr, bytes)) and symbols of an ELF executable, read
/// with lib/wld's own bounds-checked helpers.
private func readExec(_ b: [UInt8]) -> ([String: (UInt64, [UInt8])], [String: UInt64], UInt64)? {
    guard b.count > 64, let shoff = wldRead64(b, 40), let shnum = wldRead16(b, 60), let shstr = wldRead16(b, 62),
          let entry = wldRead64(b, 24) else { return nil }
    func sh(_ i: Int) -> (UInt32, UInt32, UInt64, UInt64, UInt64, UInt32)? {
        let h = Int(shoff) + i * 64
        guard let n = wldRead32(b, h), let ty = wldRead32(b, h + 4), let ad = wldRead64(b, h + 16),
              let of = wldRead64(b, h + 24), let sz = wldRead64(b, h + 32), let lk = wldRead32(b, h + 40) else { return nil }
        return (n, ty, ad, of, sz, lk)
    }
    guard let ss = sh(Int(shstr)) else { return nil }
    var secs: [String: (UInt64, [UInt8])] = [:]
    var syms: [String: UInt64] = [:]
    for i in 1..<Int(shnum) {
        guard let s = sh(i), let name = wldCString(b, Int(ss.3) + Int(s.0), end: Int(ss.3 + ss.4)) else { return nil }
        if s.1 == WLDELF.shtProgbits && s.2 != 0 { secs[name] = (s.2, Array(b[Int(s.3)..<Int(s.3 + s.4)])) }
        if s.1 == WLDELF.shtSymtab, let st = sh(Int(s.5)) {
            var k = Int(s.3) + 24
            while k + 24 <= Int(s.3 + s.4) {
                if let n = wldRead32(b, k), let v = wldRead64(b, k + 8), b[k + 4] >> 4 != 0,
                   let nm = wldCString(b, Int(st.3) + Int(n), end: Int(st.3 + st.4)) { syms[nm] = v }
                k += 24
            }
        }
    }
    return (secs, syms, entry)
}

private func clangTests(_ t: Tests) {
    t.section("clang objects vs ld.lld")
    guard host_system("command -v clang >/dev/null 2>&1 && command -v ld.lld >/dev/null 2>&1") == 0 else {
        print("SKIP wld: clang/ld.lld not found"); return
    }
    let dir = "build/hosttest/wld-work"
    _ = host_system("mkdir -p \(dir)")
    let a = """
    extern int counter; extern int table[]; int helper(int);
    static const char msg[] = "hello, wld";
    const char *names[] = { "a", "bb", "ccc" };
    long big_init = 0x1122334455667788;
    __attribute__((used)) int never_called(void) { return 7; }
    int unused_fn(int x) { return x * 3; }
    void _start(void) {
      counter += helper(msg[1]) + names[2][1] + table[4];
      for (;;) { __asm__ volatile("pause"); }
    }
    """
    let b = """
    int counter = 5;
    int table[16] = { 1, 2, 3, 4, 5 };
    static int bss_arr[1000];
    __attribute__((weak)) int weak_val = 3;
    int helper(int x) { bss_arr[x & 7] += x; return x + counter + weak_val + bss_arr[3]; }
    """
    let c = """
    float scale(float v) { return v * 1.5f; }
    int plain(int v) { return v + 1; }
    """
    guard hostWriteFile("\(dir)/a.c", Array(a.utf8)), hostWriteFile("\(dir)/b.c", Array(b.utf8)),
          hostWriteFile("\(dir)/c.c", Array(c.utf8)) else { t.check(false, "write sources"); return }
    struct Variant { var name: String; var flags: String; var script: String }
    let variants = [
        Variant(name: "user-pic", flags: "-O2 -fPIC -ffunction-sections -fdata-sections", script: "user/user.ld"),
        Variant(name: "kernel", flags: "-O2 -mcmodel=kernel -mno-red-zone -ffunction-sections -fdata-sections -fno-pic", script: "linker.ld"),
        Variant(name: "user-nosections", flags: "-O1 -fPIC", script: "user/user.ld"),
    ]
    for v in variants {
        var ok = true
        for f in ["a", "b", "c"] {
            let cmd = "clang -target x86_64-unknown-none-elf -ffreestanding -nostdlib \(v.flags) -c \(dir)/\(f).c -o \(dir)/\(v.name)-\(f).o"
            if host_system(cmd) != 0 { ok = false }
        }
        guard ok else { t.check(false, "\(v.name): clang"); continue }
        let entry = v.script == "linker.ld" ? "-e _start" : ""
        let lld = "ld.lld -T \(v.script) \(entry) --gc-sections -z max-page-size=0x1000 --build-id=none -static -nostdlib \(dir)/\(v.name)-a.o \(dir)/\(v.name)-b.o \(dir)/\(v.name)-c.o -o \(dir)/\(v.name).lld 2>/dev/null"
        guard host_system(lld) == 0, let lb = t.readFile("\(dir)/\(v.name).lld"), let L = readExec(lb) else {
            t.check(false, "\(v.name): ld.lld link"); continue
        }
        var inputs: [WLDInput] = []
        for f in ["a", "b", "c"] {
            if let ob = t.readFile("\(dir)/\(v.name)-\(f).o") { inputs.append(WLDInput(name: "\(f).o", bytes: ob)) }
        }
        guard let sb = t.readFile(v.script) else { continue }
        var opt = WLDOptions()
        opt.gcSections = true
        opt.entry = "_start"
        opt.noSIMDSymbols = ["_start", "helper"]
        do throws(WLDError) {
            opt.script = try wldParseScript(sb)
            let out = try wldLink(inputs, opt)
            _ = hostWriteFile("\(dir)/\(v.name).wld", out.bytes)
            guard let W = readExec(out.bytes) else { t.check(false, "\(v.name): output re-reads"); continue }
            t.equal(W.2, L.2, "\(v.name): entry matches ld.lld")
            for name in ["_start", "helper", "counter", "table", "names", "big_init", "weak_val"] {
                t.check(W.1[name] == L.1[name], "\(v.name): address of \(name)",
                        "wld \(wldHex(W.1[name] ?? 0)), lld \(wldHex(L.1[name] ?? 0))")
            }
            t.check((W.1["unused_fn"] == nil) == (L.1["unused_fn"] == nil), "\(v.name): unused_fn kept or collected as lld does")
            for sec in [".text", ".data"] {
                guard let ws = W.0[sec], let ls = L.0[sec] else { t.check(W.0[sec] == nil && L.0[sec] == nil, "\(v.name): \(sec) in both"); continue }
                t.equal(ws.0, ls.0, "\(v.name): \(sec) address")
                // lld appends an empty .got to .data in PIC links; compare the common prefix.
                let n = min(ws.1.count, ls.1.count)
                t.equal(Array(ws.1.prefix(n)), Array(ls.1.prefix(n)), "\(v.name): \(sec) bytes")
            }
            // The SIMD check: scale() uses SSE, so naming it must fail.
            var o2 = opt
            o2.noSIMDSymbols = ["scale"]
            o2.gcSections = false
            var failed = false
            do throws(WLDError) { _ = try wldLink(inputs, o2) } catch { failed = tHas(error.message, "SIMD") }
            t.check(failed, "\(v.name): SSE in scale() detected")
        } catch {
            t.check(false, "\(v.name): wld link", error.message)
        }
    }
}

// MARK: Fuzz

private func fuzzTests(_ t: Tests) {
    t.section("fuzz")
    let seedObj = tObject([TSec(name: ".text", flags: AX, data: [0xe8, 0, 0, 0, 0, 0x48, 0x8b, 0x05, 0, 0, 0, 0],
                                relocs: [(1, WLDReloc.plt32, 2, -4), (8, WLDReloc.rexGotpcrelx, 2, -4)]),
                           TSec(name: ".data", flags: AW, data: [1, 2, 3, 4, 5, 6, 7, 8], relocs: [(0, WLDReloc.r64, 1, 0)]),
                           TSec(name: ".group", flags: 0, data: [], groupMembers: [2], groupSym: 2)],
                          [TSym(name: "_start", sec: 1), TSym(name: "f", sec: 1, value: 5)])
    let ar = tArchive([("x.o", seedObj)])
    var opt = WLDOptions()
    opt.gcSections = true
    opt.noSIMDSymbols = ["_start"]
    t.fuzz("objects", seeds: [seedObj, ar], iterations: 20000) { m in
        do throws(WLDError) { _ = try wldLink([WLDInput(name: "f.o", bytes: m)], opt) } catch {}
    }
    var seeds: [[UInt8]] = [Array(testScript.utf8)]
    if let l = t.readFileIfPresent("linker.ld") { seeds.append(l) }
    t.fuzz("scripts", seeds: seeds, iterations: 20000) { m in
        do throws(WLDError) {
            var o = WLDOptions()
            o.script = try wldParseScript(m)
            _ = try wldLink([WLDInput(name: "s.o", bytes: seedObj)], o)
        } catch {}
    }
    var rng = TestRandom(seed: 0x77_6c64)
    for _ in 0..<20000 {
        var code: [UInt8] = []
        for _ in 0..<(1 + rng.below(16)) { code.append(UInt8(truncatingIfNeeded: rng.next())) }
        _ = wldFindSIMD(code)
    }
    t.check(true, "decoder survives random bytes")
}
