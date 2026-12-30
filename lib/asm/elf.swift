// lib/asm: ELF64 relocatable objects. asmWriteELF lays out what the
// assembler produced (section order as LLVM's: null, .strtab, each section
// followed by its .rela, .symtab last; one string table for section and
// symbol names). asmReadELF parses an ELF64 x86-64 relocatable object
// (hostile input: bounds-checked, never traps) for tests and, later, the
// linker (SH3).

private func asmPut16(_ b: inout [UInt8], _ v: Int) { asmAppendLE(&b, Int64(v), 2) }
private func asmPut32(_ b: inout [UInt8], _ v: Int) { asmAppendLE(&b, Int64(v), 4) }
private func asmPut64(_ b: inout [UInt8], _ v: Int64) { asmAppendLE(&b, v, 8) }

private struct AsmStrtab {
    var bytes: [UInt8] = [0]
    var seen: [String: Int] = [:]
    mutating func add(_ s: String) -> Int {
        if s.isEmpty { return 0 }
        if let o = seen[s] { return o }
        let o = bytes.count
        bytes.append(contentsOf: Array(s.utf8))
        bytes.append(0)
        seen[s] = o
        return o
    }
}

/// Write the assembled object as ELF64 (ET_REL, EM_X86_64). Call after
/// `finish()`.
func asmWriteELF(_ a: AsmAssembler) throws(AsmError) -> [UInt8] {
    if !a.finished { try a.finish() }
    let secs = a.sections
    // Section header indices.
    var secIndex: [Int] = []
    var relaIndex: [Int] = []
    var next = 2   // 0 null, 1 .strtab
    for s in secs {
        secIndex.append(next); next += 1
        if !s.relocs.isEmpty { relaIndex.append(next); next += 1 } else { relaIndex.append(-1) }
    }
    let symtabIndex = next
    let shnum = next + 1

    // Symbol table: null, section symbols used by relocations, locals,
    // then globals.
    var strtab = AsmStrtab()
    var symtab: [UInt8] = [UInt8](repeating: 0, count: 24)
    var symMap = [Int](repeating: 0, count: a.symbols.count)
    var secSym = [Int](repeating: 0, count: secs.count)
    var nsyms = 1
    func addSym(_ name: Int, _ info: UInt8, _ other: UInt8, _ shndx: Int, _ value: Int64, _ size: Int64) {
        asmPut32(&symtab, name)
        symtab.append(info)
        symtab.append(other)
        asmPut16(&symtab, shndx)
        asmPut64(&symtab, value)
        asmPut64(&symtab, size)
        nsyms += 1
    }
    for (k, s) in secs.enumerated() {
        _ = s
        var used = false
        for t in secs { for r in t.relocs where r.section == k { used = true; break }; if used { break } }
        if used {
            secSym[k] = nsyms
            addSym(0, asmSTT_SECTION, 0, secIndex[k], 0, 0)
        }
    }
    func shndx(_ sym: AsmSymbol) -> Int {
        if sym.section >= 0 && sym.defined { return secIndex[sym.section] }
        if sym.section == -2 { return 0xfff1 }
        return 0
    }
    for (i, sym) in a.symbols.enumerated() where !sym.temporary && sym.bind == .local && (sym.defined || sym.isSet) {
        symMap[i] = nsyms
        addSym(strtab.add(sym.name), sym.type, sym.visibility, shndx(sym), sym.value, sym.size)
    }
    let firstGlobal = nsyms
    for (i, sym) in a.symbols.enumerated() where !sym.temporary && sym.bind != .local &&
        (sym.defined || sym.referenced || sym.declared) {
        symMap[i] = nsyms
        let bind: UInt8 = sym.bind == .weak ? 2 : 1
        addSym(strtab.add(sym.name), (bind << 4) | sym.type, sym.visibility, shndx(sym),
               sym.defined ? sym.value : 0, sym.size)
    }

    // Relocation sections.
    var relas: [[UInt8]] = []
    for s in secs {
        var b: [UInt8] = []
        for r in s.relocs {
            var symIdx = 0
            if r.symbol >= 0 {
                symIdx = symMap[r.symbol]
                if symIdx == 0 { throw AsmError("relocation against a symbol not in the symbol table: \(a.symbols[r.symbol].name)") }
            } else if r.section >= 0 { symIdx = secSym[r.section] }
            asmPut64(&b, Int64(r.offset))
            asmPut64(&b, Int64(symIdx) << 32 | Int64(r.type))
            asmPut64(&b, r.addend)
        }
        relas.append(b)
    }

    // Names.
    let strtabName = strtab.add(".strtab")
    let symtabName = strtab.add(".symtab")
    var secName: [Int] = []
    var relaName: [Int] = []
    for s in secs {
        secName.append(strtab.add(s.name))
        relaName.append(s.relocs.isEmpty ? 0 : strtab.add(".rela" + s.name))
    }

    // Layout: header, then contents in header order (.strtab content goes
    // after .symtab, like LLVM; any order is valid), then section headers.
    var out = [UInt8](repeating: 0, count: 64)
    func align(_ n: Int) { while out.count % n != 0 { out.append(0) } }
    var secOff: [Int] = []
    for (k, s) in secs.enumerated() {
        if s.type != asmSHT_NOBITS { align(max(1, s.align)) }
        secOff.append(out.count)
        out.append(contentsOf: s.data)
        _ = k
    }
    var relaOff: [Int] = []
    for b in relas {
        align(8)
        relaOff.append(out.count)
        out.append(contentsOf: b)
    }
    align(8)
    let symtabOff = out.count
    out.append(contentsOf: symtab)
    let strtabOff = out.count
    out.append(contentsOf: strtab.bytes)
    align(8)
    let shoff = out.count

    func sh(_ name: Int, _ type: UInt32, _ flags: UInt64, _ off: Int, _ size: Int, _ link: Int, _ info: Int, _ al: Int, _ ent: Int) {
        asmPut32(&out, name)
        asmPut32(&out, Int(type))
        asmPut64(&out, Int64(bitPattern: flags))
        asmPut64(&out, 0)
        asmPut64(&out, Int64(off))
        asmPut64(&out, Int64(size))
        asmPut32(&out, link)
        asmPut32(&out, info)
        asmPut64(&out, Int64(al))
        asmPut64(&out, Int64(ent))
    }
    sh(0, 0, 0, 0, 0, 0, 0, 0, 0)
    sh(strtabName, asmSHT_STRTAB, 0, strtabOff, strtab.bytes.count, 0, 0, 1, 0)
    for (k, s) in secs.enumerated() {
        sh(secName[k], s.type, s.flags, secOff[k], s.type == asmSHT_NOBITS ? s.size : s.data.count, 0, 0, max(1, s.align), s.entsize)
        if relaIndex[k] >= 0 {
            sh(relaName[k], asmSHT_RELA, asmSHF_INFO_LINK, relaOff[k], relas[k].count, symtabIndex, secIndex[k], 8, 24)
        }
    }
    sh(symtabName, asmSHT_SYMTAB, 0, symtabOff, symtab.count, 1, firstGlobal, 8, 24)

    // ELF header.
    var h: [UInt8] = [0x7f, 0x45, 0x4c, 0x46, 2, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    asmPut16(&h, 1)        // ET_REL
    asmPut16(&h, 62)       // EM_X86_64
    asmPut32(&h, 1)
    asmPut64(&h, 0)        // entry
    asmPut64(&h, 0)        // phoff
    asmPut64(&h, Int64(shoff))
    asmPut32(&h, 0)        // flags
    asmPut16(&h, 64)
    asmPut16(&h, 0)
    asmPut16(&h, 0)
    asmPut16(&h, 64)
    asmPut16(&h, shnum)
    asmPut16(&h, 1)        // shstrndx: .strtab
    for k in 0..<64 { out[k] = h[k] }
    return out
}

// MARK: - Reading

struct AsmELFSection {
    var name: String
    var type: UInt32
    var flags: UInt64
    var offset: Int
    var size: Int
    var link: Int
    var info: Int
    var align: Int
    var entsize: Int
    var data: [UInt8]       // empty for SHT_NOBITS
}

struct AsmELFSymbol {
    var name: String
    var bind: UInt8
    var type: UInt8
    var other: UInt8
    var shndx: Int
    var value: UInt64
    var size: UInt64
}

struct AsmELFReloc {
    var section: Int        // the section it applies to
    var offset: UInt64
    var type: UInt32
    var symbol: Int
    var addend: Int64
}

struct AsmELFObject {
    var sections: [AsmELFSection] = []
    var symbols: [AsmELFSymbol] = []
    var relocs: [AsmELFReloc] = []
}

private func asmRd(_ b: [UInt8], _ off: Int, _ n: Int) -> UInt64? {
    guard off >= 0, n > 0, off <= b.count, n <= b.count - off else { return nil }
    var v: UInt64 = 0
    for k in stride(from: n - 1, through: 0, by: -1) { v = (v << 8) | UInt64(b[off + k]) }
    return v
}

private func asmCString(_ b: [UInt8], _ off: Int, limit: Int) -> String? {
    guard off >= 0 && off < b.count else { return off == 0 ? "" : nil }
    var e = off
    while e < b.count && b[e] != 0 && e - off < limit { e += 1 }
    return asmString(Array(b[off..<e]))
}

/// Parse an ELF64 little-endian relocatable object. Nil on anything
/// malformed (out-of-range offsets, bad sizes, too many entries).
func asmReadELF(_ b: [UInt8], maxEntries: Int = 4_000_000) -> AsmELFObject? {
    guard b.count >= 64, b[0] == 0x7f, b[1] == 0x45, b[2] == 0x4c, b[3] == 0x46, b[4] == 2, b[5] == 1 else { return nil }
    guard let shoffU = asmRd(b, 0x28, 8), let shentsize = asmRd(b, 0x3a, 2), let shnumU = asmRd(b, 0x3c, 2),
          let shstrndxU = asmRd(b, 0x3e, 2) else { return nil }
    guard shentsize == 64, shoffU < UInt64(b.count) else { return nil }
    let shoff = Int(shoffU), shnum = Int(shnumU), shstrndx = Int(shstrndxU)
    guard shnum <= (b.count - shoff) / 64 else { return nil }
    var o = AsmELFObject()
    struct Raw { var name: Int; var type: UInt32; var flags: UInt64; var off: Int; var size: Int; var link: Int; var info: Int; var align: Int; var ent: Int }
    var raws: [Raw] = []
    for k in 0..<shnum {
        let p = shoff + k * 64
        guard let name = asmRd(b, p, 4), let type = asmRd(b, p + 4, 4), let flags = asmRd(b, p + 8, 8),
              let off = asmRd(b, p + 24, 8), let size = asmRd(b, p + 32, 8), let link = asmRd(b, p + 40, 4),
              let info = asmRd(b, p + 44, 4), let al = asmRd(b, p + 48, 8), let ent = asmRd(b, p + 56, 8) else { return nil }
        guard off <= UInt64(b.count), size <= UInt64(Int.max / 2), al <= 1 << 32, ent <= 1 << 16 else { return nil }
        if UInt32(type) != asmSHT_NOBITS && size > UInt64(b.count) - off { return nil }
        raws.append(Raw(name: Int(name), type: UInt32(type), flags: flags, off: Int(off), size: Int(size),
                        link: Int(link), info: Int(info), align: Int(al), ent: Int(ent)))
    }
    guard shstrndx < raws.count else { return nil }
    let shstr = raws[shstrndx]
    guard shstr.type != asmSHT_NOBITS else { return nil }
    let shstrData = Array(b[shstr.off..<(shstr.off + shstr.size)])
    for r in raws {
        guard let name = asmCString(shstrData, r.name, limit: 4096) else { return nil }
        let data = r.type == asmSHT_NOBITS ? [] : Array(b[r.off..<(r.off + r.size)])
        o.sections.append(AsmELFSection(name: name, type: r.type, flags: r.flags, offset: r.off, size: r.size,
                                        link: r.link, info: r.info, align: r.align, entsize: r.ent, data: data))
    }
    // Symbols (the first SHT_SYMTAB).
    if let st = o.sections.firstIndex(where: { $0.type == asmSHT_SYMTAB }) {
        let s = o.sections[st]
        guard s.link < o.sections.count else { return nil }
        let strs = o.sections[s.link].data
        let n = s.data.count / 24
        if n > maxEntries { return nil }
        for k in 0..<n {
            let p = k * 24
            guard let nm = asmRd(s.data, p, 4), let info = asmRd(s.data, p + 4, 1), let other = asmRd(s.data, p + 5, 1),
                  let shndx = asmRd(s.data, p + 6, 2), let value = asmRd(s.data, p + 8, 8), let size = asmRd(s.data, p + 16, 8),
                  let name = asmCString(strs, Int(nm), limit: 4096) else { return nil }
            o.symbols.append(AsmELFSymbol(name: name, bind: UInt8(info >> 4), type: UInt8(info & 15), other: UInt8(other),
                                          shndx: Int(shndx), value: value, size: size))
        }
    }
    for s in o.sections where s.type == asmSHT_RELA {
        let n = s.data.count / 24
        if n > maxEntries || o.relocs.count > maxEntries { return nil }
        for k in 0..<n {
            let p = k * 24
            guard let off = asmRd(s.data, p, 8), let info = asmRd(s.data, p + 8, 8), let add = asmRd(s.data, p + 16, 8) else { return nil }
            o.relocs.append(AsmELFReloc(section: s.info, offset: off, type: UInt32(info & 0xffff_ffff),
                                        symbol: Int(info >> 32), addend: Int64(bitPattern: add)))
        }
    }
    return o
}
