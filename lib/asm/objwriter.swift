// lib/asm: an ELF64 relocatable-object writer for compiler back ends
// (SELF_HOST_ROADMAP SH6). asmWriteELF writes what the assembler parsed;
// this one takes finished section bytes and is built for tens of thousands
// of sections (one per function and per datum): everything is appended to
// flat buffers, and more than 65,279 sections use SHT_SYMTAB_SHNDX.
//
//   let w = AsmObjectWriter()
//   let f = w.symbol("main", bind: .global, type: asmSTT_FUNC)
//   let s = w.section(".text.main", type: asmSHT_PROGBITS, flags: ..., align: 16)
//   w.append(s, bytes); w.reloc(s, offset:, type:, symbol:, addend:); w.define(f, section: s, value: 0, size: n)
//   let bytes = w.finish()

let asmSHF_GNU_RETAIN: UInt64 = 0x20_0000
let asmSHT_SYMTAB_SHNDX: UInt32 = 18



final class AsmObjectWriter {
    private struct Section {
        var name: Int32, type: UInt32, flags: UInt64, align: Int32, entsize: Int32
        var start: Int, size: Int
        var relocStart: Int, relocCount: Int
    }
    private struct Symbol {
        var name: Int32, bind: UInt8, type: UInt8, other: UInt8
        var section: Int32          // -1 undefined, -2 absolute
        var value: UInt64, size: UInt64
        var used: Bool
    }
    private struct Reloc { var offset: UInt64, symbol: Int32, type: UInt32, addend: Int64 }

    private let sections = AsmVec<Section>()
    private let symbols = AsmVec<Symbol>()
    private let relocs = AsmVec<Reloc>()
    private let blob = AsmVec<UInt8>(capacity: 1 << 16)
    private let strtab = AsmVec<UInt8>(capacity: 1 << 14)
    private var commonNames: [String: Int32] = [:]

    init() { strtab.append(0) }

    var sectionCount: Int { sections.count }
    var symbolCount: Int { symbols.count }

    private func elfBind(_ b: AsmBind) -> UInt8 { b == .local ? 0 : b == .global ? 1 : 2 }
    private func addString(_ s: String) -> Int32 {
        if s.isEmpty { return 0 }
        let at = Int32(strtab.count)
        for c in s.utf8 { strtab.append(c) }
        strtab.append(0)
        return at
    }

    /// An undefined symbol until define() is called. No deduplication.
    func symbol(_ name: String, bind: AsmBind = .global, type: UInt8 = 0, visibility: UInt8 = 0) -> Int32 {
        symbols.append(Symbol(name: addString(name), bind: elfBind(bind), type: type, other: visibility, section: -1,
                              value: 0, size: 0, used: false))
        return Int32(symbols.count - 1)
    }
    func setBinding(_ s: Int32, _ bind: AsmBind, visibility: UInt8) {
        symbols[s].bind = elfBind(bind)
        symbols[s].other = visibility
    }
    func define(_ s: Int32, section: Int32, value: UInt64, size: UInt64, type: UInt8) {
        var x = symbols[s]
        x.section = section; x.value = value; x.size = size; x.type = type; x.used = true
        symbols[s] = x
    }
    func defineAbsolute(_ s: Int32, value: UInt64) {
        var x = symbols[s]
        x.section = -2; x.value = value; x.used = true
        symbols[s] = x
    }

    /// A new section. Its bytes must be appended before the next section is
    /// started. `prefix` + the name of `suffix` makes names like .text.main
    /// without storing the symbol's name twice.
    func section(_ name: String, type: UInt32, flags: UInt64, align: Int, entsize: Int = 0) -> Int32 {
        let n: Int32
        if let c = commonNames[name] { n = c } else { n = addString(name); commonNames[name] = n }
        return add(n, type, flags, align, entsize)
    }
    func section(prefix: String, symbol: Int32, name: String, type: UInt32, flags: UInt64, align: Int) -> Int32 {
        let at = addString(prefix + name)
        symbols[symbol].name = at + Int32(prefix.utf8.count)   // share the string
        return add(at, type, flags, align, 0)
    }
    private func add(_ name: Int32, _ type: UInt32, _ flags: UInt64, _ align: Int, _ entsize: Int) -> Int32 {
        if type != asmSHT_NOBITS { while blob.count % max(1, min(align, 4096)) != 0 { blob.append(0) } }
        sections.append(Section(name: name, type: type, flags: flags, align: Int32(max(1, align)), entsize: Int32(entsize),
                                start: blob.count, size: 0, relocStart: relocs.count, relocCount: 0))
        return Int32(sections.count - 1)
    }
    /// Whether these are the bytes of a section.
    func isSection(_ s: Int32, _ p: UnsafePointer<UInt8>, _ n: Int) -> Bool {
        let x = sections[s]
        if x.size != n || x.type == asmSHT_NOBITS { return false }
        for k in 0..<n where blob[x.start + k] != p[k] { return false }
        return true
    }
    func append(_ s: Int32, _ p: UnsafePointer<UInt8>, _ n: Int) {
        precondition(Int(s) == sections.count - 1)
        blob.append(p, n)
        sections[s].size += n
    }
    func append(_ s: Int32, _ b: [UInt8]) {
        b.withUnsafeBufferPointer { p in if let q = p.baseAddress { append(s, q, p.count) } }
    }
    func reserve(_ s: Int32, zeros n: Int) {
        precondition(Int(s) == sections.count - 1)
        if sections[s].type != asmSHT_NOBITS { blob.append(copies: n, of: 0) }
        sections[s].size += n
    }
    /// Relocations too belong to the section being built.
    func reloc(_ s: Int32, offset: Int, type: UInt32, symbol: Int32, addend: Int64) {
        precondition(Int(s) == sections.count - 1)
        symbols[symbol].used = true
        relocs.append(Reloc(offset: UInt64(offset), symbol: symbol, type: type, addend: addend))
        sections[s].relocCount += 1
    }

    /// The whole object. Symbols never defined nor referenced are left out.
    func finish() -> [UInt8] {
        // Section numbers: 1... for ours, then .rela, .symtab, [.symtab_shndx], .strtab.
        let n = sections.count
        var relaCount = 0
        for i in 0..<n where sections[i].relocCount > 0 { relaCount += 1 }
        let symtabIndex = 1 + n + relaCount
        let big = symtabIndex + 3 >= 0xff00
        let strtabIndex = symtabIndex + (big ? 2 : 1)
        let shnum = strtabIndex + 1

        let map = AsmVec<Int32>()
        map.fill(0, symbols.count)
        var order: [Int32] = []
        order.reserveCapacity(symbols.count)
        for i in 0..<symbols.count where symbols[i].used && symbols[i].bind == 0 { order.append(Int32(i)); map[i] = Int32(order.count) }
        let firstGlobal = order.count + 1
        for i in 0..<symbols.count where symbols[i].used && symbols[i].bind != 0 { order.append(Int32(i)); map[i] = Int32(order.count) }

        // .rela names are ".rela" + the section's; keep one shared name, since
        // nothing reads it but people.
        let relaName = addString(".rela"), symtabName = addString(".symtab"), strtabName = addString(".strtab")
        let shndxName = big ? addString(".symtab_shndx") : 0

        let out = AsmVec<UInt8>(capacity: 64 + blob.count + relocs.count * 24 + symbols.count * 24 + strtab.count + shnum * 64 + 64)
        func p16(_ v: Int) { out.append(UInt8(truncatingIfNeeded: v)); out.append(UInt8(truncatingIfNeeded: v >> 8)) }
        func p32(_ v: Int) { p16(v); p16(v >> 16) }
        func p64(_ v: UInt64) { p32(Int(truncatingIfNeeded: v & 0xffff_ffff)); p32(Int(truncatingIfNeeded: v >> 32)) }
        func align(_ a: Int) { while out.count % a != 0 { out.append(0) } }

        out.append(copies: 64, of: 0)
        // Align the blob to its largest section alignment (at most a page).
        var blobAlign = 16
        for i in 0..<n { blobAlign = max(blobAlign, min(4096, Int(sections[i].align))) }
        align(blobAlign)
        let blobAt = out.count
        out.append(blob.base, blob.count)
        align(8)
        let relaAt = out.count
        for i in 0..<relocs.count {
            let r = relocs[i]
            p64(r.offset)
            p64(UInt64(UInt32(map[r.symbol])) << 32 | UInt64(r.type))
            p64(UInt64(bitPattern: r.addend))
        }
        let symtabAt = out.count
        out.append(copies: 24, of: 0)
        for i in order {
            let s = symbols[i]
            p32(Int(s.name))
            out.append(s.bind << 4 | s.type)
            out.append(s.other)
            let idx = s.section == -1 ? 0 : s.section == -2 ? 0xfff1 : Int(s.section) + 1
            p16(s.section >= 0 && idx >= 0xff00 ? 0xffff : idx)
            p64(s.value)
            p64(s.size)
        }
        let shndxAt = out.count
        if big {
            p32(0)
            for i in order {
                let s = symbols[i]
                p32(s.section >= 0 && Int(s.section) + 1 >= 0xff00 ? Int(s.section) + 1 : 0)
            }
        }
        let strtabAt = out.count
        out.append(strtab.base, strtab.count)
        align(8)
        let shoff = out.count
        func sh(_ name: Int32, _ type: UInt32, _ flags: UInt64, _ off: Int, _ size: Int, _ link: Int, _ info: Int, _ al: Int, _ ent: Int) {
            p32(Int(name)); p32(Int(type)); p64(flags); p64(0); p64(UInt64(off)); p64(UInt64(size))
            p32(link); p32(info); p64(UInt64(al)); p64(UInt64(ent))
        }
        // Section 0 holds the real counts when they don't fit the header.
        sh(0, 0, 0, 0, shnum >= 0xff00 ? shnum : 0, shnum >= 0xff00 ? strtabIndex : 0, 0, 0, 0)
        for i in 0..<n {
            let s = sections[i]
            sh(s.name, s.type, s.flags, blobAt + s.start, s.size, 0, 0, Int(s.align), Int(s.entsize))
        }
        for i in 0..<n where sections[i].relocCount > 0 {
            let s = sections[i]
            sh(relaName, asmSHT_RELA, asmSHF_INFO_LINK, relaAt + s.relocStart * 24, s.relocCount * 24, symtabIndex, i + 1, 8, 24)
        }
        sh(symtabName, asmSHT_SYMTAB, 0, symtabAt, (order.count + 1) * 24, strtabIndex, firstGlobal, 8, 24)
        if big { sh(shndxName, asmSHT_SYMTAB_SHNDX, 0, shndxAt, (order.count + 1) * 4, symtabIndex, 0, 4, 4) }
        sh(strtabName, asmSHT_STRTAB, 0, strtabAt, strtab.count, 0, 0, 1, 0)

        let head: [UInt8] = [0x7f, 0x45, 0x4c, 0x46, 2, 1, 1]
        for k in 0..<head.count { out[k] = head[k] }
        func put(_ at: Int, _ v: Int, _ size: Int) { for k in 0..<size { out[at + k] = UInt8(truncatingIfNeeded: v >> (8 * k)) } }
        put(16, 1, 2); put(18, 62, 2); put(20, 1, 4); put(40, shoff, 8); put(52, 64, 2); put(58, 64, 2)
        put(60, shnum >= 0xff00 ? 0 : shnum, 2)
        put(62, shnum >= 0xff00 ? 0xffff : strtabIndex, 2)
        return [UInt8](UnsafeBufferPointer(start: out.base, count: out.count))
    }
}
