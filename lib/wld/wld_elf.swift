// lib/wld: ELF64 x86-64 relocatable objects and ar archives (SELF_HOST_ROADMAP
// SH3). The reader half of the linker: it never traps on bad input; every
// offset, size and count is checked against the file and the limits below.
//
//   wldParseObject(name, bytes) throws(WLDError) -> WLDObject
//   wldParseArchive(name, bytes) throws(WLDError) -> [WLDArchiveMember]
//   wldIsArchive(bytes) / wldIsELF(bytes)

/// A link error: one line, ready to print ("wld: " is not included).
struct WLDError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

/// Hard limits on input, so hostile objects fail cleanly.
enum WLDLimits {
    static let maxFileBytes = 1 << 30
    static let maxSections = 1 << 21
    static let maxSymbols = 1 << 23
    static let maxRelocations = 1 << 25
    static let maxArchiveMembers = 1 << 18
    static let maxOutputBytes = 1 << 30
    static let maxNameBytes = 1 << 16
    static let maxScriptBytes = 1 << 20
}

// MARK: ELF constants (the subset wld uses)

enum WLDELF {
    static let etRel: UInt16 = 1
    static let etExec: UInt16 = 2
    static let emX8664: UInt16 = 62

    static let shtNull: UInt32 = 0
    static let shtProgbits: UInt32 = 1
    static let shtSymtab: UInt32 = 2
    static let shtStrtab: UInt32 = 3
    static let shtRela: UInt32 = 4
    static let shtNote: UInt32 = 7
    static let shtNobits: UInt32 = 8
    static let shtRel: UInt32 = 9
    static let shtInitArray: UInt32 = 14
    static let shtFiniArray: UInt32 = 15
    static let shtPreinitArray: UInt32 = 16
    static let shtGroup: UInt32 = 17
    static let shtSymtabShndx: UInt32 = 18

    static let shfWrite: UInt64 = 0x1
    static let shfAlloc: UInt64 = 0x2
    static let shfExecInstr: UInt64 = 0x4
    static let shfMerge: UInt64 = 0x10
    static let shfStrings: UInt64 = 0x20
    static let shfInfoLink: UInt64 = 0x40
    static let shfLinkOrder: UInt64 = 0x80
    static let shfGroup: UInt64 = 0x200
    static let shfTLS: UInt64 = 0x400
    static let shfGNURetain: UInt64 = 0x200000
    static let shfExclude: UInt64 = 0x8000_0000

    static let shnUndef: UInt32 = 0
    static let shnLoReserve: UInt32 = 0xff00
    static let shnAbs: UInt32 = 0xfff1
    static let shnCommon: UInt32 = 0xfff2
    static let shnXindex: UInt32 = 0xffff

    static let stbLocal: UInt8 = 0
    static let stbGlobal: UInt8 = 1
    static let stbWeak: UInt8 = 2

    static let sttNotype: UInt8 = 0
    static let sttObject: UInt8 = 1
    static let sttFunc: UInt8 = 2
    static let sttSection: UInt8 = 3
    static let sttFile: UInt8 = 4
    static let sttCommon: UInt8 = 5
    static let sttTLS: UInt8 = 6

    static let ptLoad: UInt32 = 1
    static let ptGNUStack: UInt32 = 0x6474_e551

    static let pfX: UInt32 = 1
    static let pfW: UInt32 = 2
    static let pfR: UInt32 = 4

    static let grpComdat: UInt32 = 1
}

/// The R_X86_64_* relocation types wld knows.
enum WLDReloc {
    static let none: UInt32 = 0
    static let r64: UInt32 = 1
    static let pc32: UInt32 = 2
    static let got32: UInt32 = 3
    static let plt32: UInt32 = 4
    static let gotpcrel: UInt32 = 9
    static let r32: UInt32 = 10
    static let r32s: UInt32 = 11
    static let r16: UInt32 = 12
    static let pc16: UInt32 = 13
    static let r8: UInt32 = 14
    static let pc8: UInt32 = 15
    static let pc64: UInt32 = 24
    static let gotoff64: UInt32 = 25
    static let gotpc32: UInt32 = 26
    static let size32: UInt32 = 32
    static let size64: UInt32 = 33
    static let gotpcrelx: UInt32 = 41
    static let rexGotpcrelx: UInt32 = 42

    static func name(_ t: UInt32) -> String {
        switch t {
        case none: return "R_X86_64_NONE"
        case r64: return "R_X86_64_64"
        case pc32: return "R_X86_64_PC32"
        case got32: return "R_X86_64_GOT32"
        case plt32: return "R_X86_64_PLT32"
        case gotpcrel: return "R_X86_64_GOTPCREL"
        case r32: return "R_X86_64_32"
        case r32s: return "R_X86_64_32S"
        case r16: return "R_X86_64_16"
        case pc16: return "R_X86_64_PC16"
        case r8: return "R_X86_64_8"
        case pc8: return "R_X86_64_PC8"
        case pc64: return "R_X86_64_PC64"
        case gotoff64: return "R_X86_64_GOTOFF64"
        case gotpc32: return "R_X86_64_GOTPC32"
        case size32: return "R_X86_64_SIZE32"
        case size64: return "R_X86_64_SIZE64"
        case gotpcrelx: return "R_X86_64_GOTPCRELX"
        case rexGotpcrelx: return "R_X86_64_REX_GOTPCRELX"
        default: return "relocation type \(t)"
        }
    }
}

// MARK: Bounds-checked little-endian reads

@inline(__always)
func wldRead16(_ b: [UInt8], _ off: Int) -> UInt16? {
    guard off >= 0, off <= b.count - 2 else { return nil }
    return UInt16(b[off]) | UInt16(b[off + 1]) << 8
}

@inline(__always)
func wldRead32(_ b: [UInt8], _ off: Int) -> UInt32? {
    guard off >= 0, off <= b.count - 4 else { return nil }
    return UInt32(b[off]) | UInt32(b[off + 1]) << 8 | UInt32(b[off + 2]) << 16 | UInt32(b[off + 3]) << 24
}

@inline(__always)
func wldRead64(_ b: [UInt8], _ off: Int) -> UInt64? {
    guard let lo = wldRead32(b, off), let hi = wldRead32(b, off + 4) else { return nil }
    return UInt64(lo) | UInt64(hi) << 32
}

/// A NUL-terminated name at `off`, or nil if it runs off the end or past the
/// name limit. Bytes are taken as UTF-8 (invalid sequences are repaired).
func wldCString(_ b: [UInt8], _ off: Int, end: Int) -> String? {
    guard off >= 0, end <= b.count, off <= end else { return nil }
    var i = off
    while i < end && b[i] != 0 {
        i += 1
        if i - off > WLDLimits.maxNameBytes { return nil }
    }
    return String(decoding: b[off..<i], as: UTF8.self)
}

/// Checked offset + length within a file of `count` bytes.
@inline(__always)
func wldRangeOK(_ off: UInt64, _ len: UInt64, _ count: Int) -> Bool {
    let (end, o) = off.addingReportingOverflow(len)
    return !o && end <= UInt64(count)
}

// MARK: Objects

struct WLDInputSection {
    var name: String
    var type: UInt32
    var flags: UInt64
    var offset: Int
    var size: UInt64
    var align: UInt64
    var link: UInt32
    var info: UInt32
    var entsize: UInt64
    /// Index of the SHT_RELA section that applies to this one, or -1.
    var relaSection: Int = -1
}

struct WLDInputSymbol {
    var name: String
    var value: UInt64
    var size: UInt64
    var info: UInt8
    var other: UInt8
    /// The real section index (SHN_XINDEX resolved), or `absolute` or
    /// `common`. Not the file's SHN_ABS and SHN_COMMON: in an object with
    /// more than 65,280 sections those are the numbers of real sections too.
    var shndx: UInt32

    static let absolute: UInt32 = 0xffff_fff1
    static let common: UInt32 = 0xffff_fff2

    var binding: UInt8 { info >> 4 }
    var type: UInt8 { info & 0xf }
    var isUndefined: Bool { shndx == WLDELF.shnUndef }
    var isCommon: Bool { shndx == WLDInputSymbol.common }
    var isAbsolute: Bool { shndx == WLDInputSymbol.absolute }
}

struct WLDRela {
    var offset: UInt64
    var type: UInt32
    var symbol: UInt32
    var addend: Int64
}

/// One parsed relocatable object. `bytes` is kept: section contents are
/// copied out of it into the image.
final class WLDObject {
    let name: String
    let bytes: [UInt8]
    var sections: [WLDInputSection] = []
    var symbols: [WLDInputSymbol] = []
    /// Index of the first non-local symbol (sh_info of SHT_SYMTAB).
    var firstGlobal = 0
    /// COMDAT groups: (signature, member section indices).
    var groups: [(signature: String, members: [Int])] = []

    init(name: String, bytes: [UInt8]) {
        self.name = name
        self.bytes = bytes
    }

    /// The relocations that apply to section `index` (empty if none).
    func relocations(for index: Int) throws(WLDError) -> [WLDRela] {
        guard index >= 0, index < sections.count else { return [] }
        let r = sections[index].relaSection
        guard r >= 0, r < sections.count else { return [] }
        let rs = sections[r]
        guard rs.entsize == 24 || rs.entsize == 0 else { throw WLDError("\(name): bad SHT_RELA entsize in \(rs.name)") }
        let n = Int(rs.size / 24)
        guard n <= WLDLimits.maxRelocations else { throw WLDError("\(name): too many relocations in \(rs.name)") }
        var out: [WLDRela] = []
        out.reserveCapacity(n)
        var off = rs.offset
        for _ in 0..<n {
            guard let o = wldRead64(bytes, off), let info = wldRead64(bytes, off + 8),
                  let add = wldRead64(bytes, off + 16) else { throw WLDError("\(name): truncated \(rs.name)") }
            let sym = UInt32(truncatingIfNeeded: info >> 32)
            guard Int(sym) < symbols.count else { throw WLDError("\(name): relocation symbol \(sym) out of range in \(rs.name)") }
            out.append(WLDRela(offset: o, type: UInt32(truncatingIfNeeded: info), symbol: sym,
                               addend: Int64(bitPattern: add)))
            off += 24
        }
        return out
    }
}

func wldIsELF(_ b: [UInt8]) -> Bool {
    b.count >= 4 && b[0] == 0x7f && b[1] == 0x45 && b[2] == 0x4c && b[3] == 0x46
}

func wldIsArchive(_ b: [UInt8]) -> Bool {
    let magic: [UInt8] = Array("!<arch>\n".utf8)
    return b.count >= 8 && Array(b[0..<8]) == magic
}

/// Parse an ELF64 little-endian x86-64 ET_REL object.
func wldParseObject(name: String, bytes b: [UInt8]) throws(WLDError) -> WLDObject {
    guard b.count <= WLDLimits.maxFileBytes else { throw WLDError("\(name): file too large") }
    guard b.count >= 64, wldIsELF(b) else { throw WLDError("\(name): not an ELF file") }
    guard b[4] == 2, b[5] == 1 else { throw WLDError("\(name): not ELF64 little-endian") }
    guard let type = wldRead16(b, 16), let machine = wldRead16(b, 18),
          let shoff = wldRead64(b, 40), let shentsize = wldRead16(b, 58),
          let shnum16 = wldRead16(b, 60), let shstrndx16 = wldRead16(b, 62)
    else { throw WLDError("\(name): truncated ELF header") }
    guard type == WLDELF.etRel else { throw WLDError("\(name): not a relocatable object (e_type \(type))") }
    guard machine == WLDELF.emX8664 else { throw WLDError("\(name): not x86-64 (e_machine \(machine))") }
    let obj = WLDObject(name: name, bytes: b)
    if shoff == 0 { return obj }
    guard shentsize == 64 else { throw WLDError("\(name): bad e_shentsize \(shentsize)") }
    guard wldRangeOK(shoff, 64, b.count) else { throw WLDError("\(name): section headers out of range") }
    let sh0 = Int(shoff)
    var shnum = UInt64(shnum16)
    var shstrndx = UInt32(shstrndx16)
    if shnum == 0 { shnum = wldRead64(b, sh0 + 32) ?? 0 }
    if shstrndx == WLDELF.shnXindex { shstrndx = wldRead32(b, sh0 + 40) ?? 0 }
    guard shnum <= UInt64(WLDLimits.maxSections) else { throw WLDError("\(name): too many sections") }
    guard wldRangeOK(shoff, shnum * 64, b.count) else { throw WLDError("\(name): section headers out of range") }

    // Raw headers first; names need the string table.
    var nameOffs: [UInt32] = []
    nameOffs.reserveCapacity(Int(shnum))
    obj.sections.reserveCapacity(Int(shnum))
    for i in 0..<Int(shnum) {
        let h = sh0 + i * 64
        guard let nm = wldRead32(b, h), let st = wldRead32(b, h + 4), let fl = wldRead64(b, h + 8),
              let off = wldRead64(b, h + 24), let sz = wldRead64(b, h + 32), let lk = wldRead32(b, h + 40),
              let inf = wldRead32(b, h + 44), let al = wldRead64(b, h + 48), let es = wldRead64(b, h + 56)
        else { throw WLDError("\(name): truncated section header \(i)") }
        let inFile = st != WLDELF.shtNobits && st != WLDELF.shtNull
        if inFile {
            guard wldRangeOK(off, sz, b.count) else { throw WLDError("\(name): section \(i) out of range") }
        }
        let align = al == 0 ? 1 : al
        guard align & (align - 1) == 0, align <= 1 << 32 else { throw WLDError("\(name): section \(i): bad alignment \(al)") }
        nameOffs.append(nm)
        obj.sections.append(WLDInputSection(name: "", type: st, flags: fl,
                                            offset: inFile ? Int(off) : 0,
                                            size: sz, align: align, link: lk, info: inf, entsize: es))
    }
    if shnum > 0 {
        guard Int(shstrndx) < obj.sections.count, obj.sections[Int(shstrndx)].type == WLDELF.shtStrtab
        else { throw WLDError("\(name): bad section name table") }
        let strs = obj.sections[Int(shstrndx)]
        let end = strs.offset + Int(strs.size)
        for i in 0..<obj.sections.count {
            guard let s = wldCString(b, strs.offset + Int(nameOffs[i]), end: end), UInt64(nameOffs[i]) <= strs.size
            else { throw WLDError("\(name): bad section name for section \(i)") }
            obj.sections[i].name = s
        }
    }

    // Symbols (one SHT_SYMTAB at most in a relocatable object).
    var symtab = -1
    var shndxTable = -1
    for i in 0..<obj.sections.count {
        let s = obj.sections[i]
        if s.type == WLDELF.shtSymtab {
            guard symtab < 0 else { throw WLDError("\(name): more than one symbol table") }
            symtab = i
        } else if s.type == WLDELF.shtSymtabShndx {
            shndxTable = i
        } else if s.type == WLDELF.shtRel {
            throw WLDError("\(name): SHT_REL relocations are not supported (\(s.name))")
        }
    }
    if symtab >= 0 {
        let st = obj.sections[symtab]
        guard st.entsize == 24 || st.entsize == 0 else { throw WLDError("\(name): bad symbol entry size") }
        let n = Int(st.size / 24)
        guard n <= WLDLimits.maxSymbols else { throw WLDError("\(name): too many symbols") }
        guard Int(st.link) < obj.sections.count, obj.sections[Int(st.link)].type == WLDELF.shtStrtab
        else { throw WLDError("\(name): bad symbol string table") }
        let strs = obj.sections[Int(st.link)]
        let strEnd = strs.offset + Int(strs.size)
        obj.firstGlobal = min(Int(st.info), n)
        obj.symbols.reserveCapacity(n)
        for i in 0..<n {
            let e = st.offset + i * 24
            guard let nm = wldRead32(b, e), let val = wldRead64(b, e + 8), let sz = wldRead64(b, e + 16),
                  let sx = wldRead16(b, e + 6)
            else { throw WLDError("\(name): truncated symbol table") }
            let info = b[e + 4], other = b[e + 5]
            guard UInt64(nm) <= strs.size, let sname = wldCString(b, strs.offset + Int(nm), end: strEnd)
            else { throw WLDError("\(name): bad symbol name at index \(i)") }
            var shndx = UInt32(sx)
            if shndx == WLDELF.shnAbs {
                shndx = WLDInputSymbol.absolute
            } else if shndx == WLDELF.shnCommon {
                shndx = WLDInputSymbol.common
            } else {
                if shndx == WLDELF.shnXindex {
                    guard shndxTable >= 0, let x = wldRead32(b, obj.sections[shndxTable].offset + i * 4),
                          UInt64(i * 4 + 4) <= obj.sections[shndxTable].size
                    else { throw WLDError("\(name): symbol \(i): missing SHT_SYMTAB_SHNDX entry") }
                    shndx = x
                } else if shndx >= WLDELF.shnLoReserve {
                    throw WLDError("\(name): symbol \(sname): unsupported section index \(shndx)")
                }
                guard Int(shndx) < obj.sections.count else { throw WLDError("\(name): symbol \(sname): section \(shndx) out of range") }
            }
            obj.symbols.append(WLDInputSymbol(name: sname, value: val, size: sz, info: info, other: other, shndx: shndx))
        }
    }

    // Relocation sections and COMDAT groups.
    for i in 0..<obj.sections.count {
        let s = obj.sections[i]
        if s.type == WLDELF.shtRela {
            guard Int(s.link) == symtab else { throw WLDError("\(name): \(s.name): relocations against a non-symtab") }
            let target = Int(s.info)
            guard target > 0, target < obj.sections.count else { throw WLDError("\(name): \(s.name): bad target section") }
            guard obj.sections[target].relaSection < 0 else { throw WLDError("\(name): two relocation sections for \(obj.sections[target].name)") }
            obj.sections[target].relaSection = i
        } else if s.type == WLDELF.shtGroup {
            guard Int(s.link) == symtab, Int(s.info) < obj.symbols.count, s.size >= 4, s.size % 4 == 0
            else { throw WLDError("\(name): bad section group \(s.name)") }
            guard let flags = wldRead32(b, s.offset) else { throw WLDError("\(name): bad section group \(s.name)") }
            var members: [Int] = []
            var off = s.offset + 4
            while off < s.offset + Int(s.size) {
                guard let m = wldRead32(b, off), Int(m) < obj.sections.count, m > 0
                else { throw WLDError("\(name): bad member in section group \(s.name)") }
                members.append(Int(m))
                off += 4
            }
            if flags & WLDELF.grpComdat != 0 {
                obj.groups.append((signature: obj.symbols[Int(s.info)].name, members: members))
            }
        }
    }
    return obj
}

// MARK: Archives

struct WLDArchiveMember {
    var name: String
    var bytes: [UInt8]
}

/// The ELF members of a System V / GNU ar archive (the symbol index and the
/// long-name table are skipped; wld reads each member's own symbols).
func wldParseArchive(name: String, bytes b: [UInt8]) throws(WLDError) -> [WLDArchiveMember] {
    guard wldIsArchive(b) else { throw WLDError("\(name): not an ar archive") }
    guard b.count <= WLDLimits.maxFileBytes else { throw WLDError("\(name): file too large") }
    var out: [WLDArchiveMember] = []
    var longNames: [UInt8] = []
    var off = 8
    while off + 60 <= b.count {
        guard b[off + 58] == 0x60, b[off + 59] == 0x0a else { throw WLDError("\(name): bad member header at \(off)") }
        var size = 0
        var sawDigit = false
        for i in 48..<58 {
            let c = b[off + i]
            if c == 0x20 { if sawDigit { break } else { continue } }
            guard c >= 0x30 && c <= 0x39 else { throw WLDError("\(name): bad member size at \(off)") }
            size = size * 10 + Int(c - 0x30)
            sawDigit = true
            guard size <= WLDLimits.maxFileBytes else { throw WLDError("\(name): member too large") }
        }
        let data = off + 60
        guard size <= b.count - data else { throw WLDError("\(name): truncated member at \(off)") }
        var raw = Array(b[off..<(off + 16)])
        while let last = raw.last, last == 0x20 { raw.removeLast() }
        var mname = String(decoding: raw, as: UTF8.self)
        var skip = false
        var dataStart = data
        var dataSize = size
        if mname == "/" || mname == "/SYM64/" || mname == "__.SYMDEF" || mname == "__.SYMDEF SORTED" {
            skip = true
        } else if mname == "//" {
            longNames = Array(b[data..<(data + size)])
            skip = true
        } else if raw.count > 1 && raw[0] == 0x2f {
            // "/123": an offset into the long-name table.
            var n = 0
            for c in raw.dropFirst() {
                guard c >= 0x30 && c <= 0x39, n < 1 << 30 else { throw WLDError("\(name): bad long member name") }
                n = n * 10 + Int(c - 0x30)
            }
            guard n < longNames.count else { throw WLDError("\(name): bad long member name") }
            var e = n
            while e < longNames.count && longNames[e] != 0x0a && longNames[e] != 0x2f { e += 1 }
            mname = String(decoding: longNames[n..<e], as: UTF8.self)
        } else if raw.count > 3 && raw[0] == 0x23 && raw[1] == 0x31 && raw[2] == 0x2f {
            // BSD "#1/len": the name follows the header.
            var n = 0
            for c in raw.dropFirst(3) {
                guard c >= 0x30 && c <= 0x39, n < 1 << 20 else { throw WLDError("\(name): bad BSD member name") }
                n = n * 10 + Int(c - 0x30)
            }
            guard n <= size else { throw WLDError("\(name): bad BSD member name") }
            var e = data
            while e < data + n && b[e] != 0 { e += 1 }
            mname = String(decoding: b[data..<e], as: UTF8.self)
            dataStart = data + n
            dataSize = size - n
        } else if mname.hasSuffix("/") {
            mname.removeLast()
        }
        if !skip {
            let mb = Array(b[dataStart..<(dataStart + dataSize)])
            if wldIsELF(mb) {
                guard out.count < WLDLimits.maxArchiveMembers else { throw WLDError("\(name): too many members") }
                out.append(WLDArchiveMember(name: "\(name)(\(mname))", bytes: mb))
            }
        }
        off = data + size + (size & 1)
    }
    return out
}
