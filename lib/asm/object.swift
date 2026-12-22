// lib/asm: sections, fragments, symbols, branch relaxation and fixups.
//
// A section is a list of fragments: data (bytes + fixups), a relaxable
// branch, an alignment, or a fill. Branches to labels start short (rel8)
// and grow to rel32 until every displacement fits, the way LLVM's
// MCAssembler does, so the bytes match clang's.

enum AsmFragKind: UInt8 { case data, branch, align, fill }

struct AsmFrag {
    var kind: AsmFragKind
    var bytes: [UInt8] = []
    var fixups: [AsmFixup] = []
    // branch
    var cc: Int = -1
    var target: AsmExpr? = nil
    var long = false
    var line = 0
    // align / fill
    var alignTo = 1
    var fillByte: UInt8? = nil   // nil in a code section: NOPs
    var maxSkip = 0
    var count = 0
    // layout
    var offset = 0
    var size = 0
}

// ELF constants the assembler uses.
let asmSHT_PROGBITS: UInt32 = 1, asmSHT_SYMTAB: UInt32 = 2, asmSHT_STRTAB: UInt32 = 3
let asmSHT_RELA: UInt32 = 4, asmSHT_NOTE: UInt32 = 7, asmSHT_NOBITS: UInt32 = 8
let asmSHT_INIT_ARRAY: UInt32 = 14, asmSHT_FINI_ARRAY: UInt32 = 15, asmSHT_PREINIT_ARRAY: UInt32 = 16
let asmSHF_WRITE: UInt64 = 1, asmSHF_ALLOC: UInt64 = 2, asmSHF_EXECINSTR: UInt64 = 4
let asmSHF_MERGE: UInt64 = 0x10, asmSHF_STRINGS: UInt64 = 0x20, asmSHF_INFO_LINK: UInt64 = 0x40
let asmSHF_TLS: UInt64 = 0x400
let asmSTT_NOTYPE: UInt8 = 0, asmSTT_OBJECT: UInt8 = 1, asmSTT_FUNC: UInt8 = 2
let asmSTT_SECTION: UInt8 = 3, asmSTT_TLS: UInt8 = 6

/// A relocation: at `offset`, against `symbol` (an assembler symbol index)
/// or the section symbol of `section` (exactly one is >= 0, or neither for
/// an absolute target).
struct AsmReloc {
    var offset: Int
    var type: UInt32
    var symbol: Int = -1
    var section: Int = -1
    var addend: Int64
}

final class AsmSection {
    var name: String
    var type: UInt32
    var flags: UInt64
    var align: Int
    var entsize: Int
    var frags: [AsmFrag] = []
    // After finish():
    var data: [UInt8] = []
    var size = 0
    var relocs: [AsmReloc] = []

    init(name: String, type: UInt32, flags: UInt64, align: Int, entsize: Int) {
        self.name = name; self.type = type; self.flags = flags; self.align = align; self.entsize = entsize
    }
    var isCode: Bool { flags & asmSHF_EXECINSTR != 0 }
}

enum AsmBind: UInt8 { case local, global, weak }

struct AsmSymbol {
    var name: String
    var temporary: Bool
    var defined = false
    var section = -1        // >= 0 a section; -2 absolute; -1 undefined
    var frag = 0
    var fragOffset = 0
    var value: Int64 = 0    // absolute value, or the offset once laid out
    var bind: AsmBind = .local
    var type: UInt8 = 0
    var visibility: UInt8 = 0
    var sizeExpr: AsmExpr? = nil
    var size: Int64 = 0
    var referenced = false
    var declared = false    // named by .globl/.weak/.type/...
    var isSet = false
    var equated: AsmExpr? = nil
    var line = 0
}

/// Limits for hostile input.
struct AsmLimits {
    var maxSourceBytes = 16 << 20
    var maxStatements = 4_000_000      // after macro and .rept expansion
    var maxNesting = 64                // macro / .rept frames, .if depth
    var maxSectionBytes = 256 << 20
    var maxSymbols = 1_000_000
    var maxIncludeBytes = 64 << 20
    var maxStatementBytes = 1 << 16
}

/// The assembler: feed it source with `assemble`, then read `sections` and
/// `symbols`, or write an object with `asmWriteELF`.
final class AsmAssembler {
    var limits: AsmLimits
    var sections: [AsmSection] = []
    var symbols: [AsmSymbol] = []
    var symbolIndex: [String: Int] = [:]
    var cur = 0
    var line = 0
    var finished = false

    // Reader state (asm_reader.swift).
    var frames: [AsmFrame] = []
    var conds: [AsmCond] = []
    var capture: AsmCapture? = nil
    var macros: [String: AsmMacro] = [:]
    var macroCounter = 0
    var altMacro = false
    var statementCount = 0
    var numericLabels: [Int64: Int] = [:]
    var tempCounter = 0
    var sectionStack: [(Int, Int)] = []
    var previousSection = 0
    var includedBytes = 0

    init(limits: AsmLimits = AsmLimits()) {
        self.limits = limits
        // LLVM starts every ELF object with .text (4-byte aligned).
        sections.append(AsmSection(name: ".text", type: asmSHT_PROGBITS, flags: asmSHF_ALLOC | asmSHF_EXECINSTR, align: 4, entsize: 0))
    }

    // MARK: symbols

    func isTemporaryName(_ n: String) -> Bool { n.hasPrefix(".L") || n.hasPrefix("\u{1}") }

    func symbolRef(_ name: String) throws(AsmError) -> Int {
        if let i = symbolIndex[name] { return i }
        if symbols.count >= limits.maxSymbols { throw AsmError("too many symbols", line: line) }
        symbols.append(AsmSymbol(name: name, temporary: isTemporaryName(name)))
        symbolIndex[name] = symbols.count - 1
        return symbols.count - 1
    }

    /// The current end of the current section, as (fragment, offset).
    func here() -> (Int, Int) {
        let s = sections[cur]
        if let last = s.frags.last, last.kind == .data { return (s.frags.count - 1, last.bytes.count) }
        s.frags.append(AsmFrag(kind: .data))
        return (s.frags.count - 1, 0)
    }

    func defineLabel(_ idx: Int) throws(AsmError) {
        if symbols[idx].defined || symbols[idx].isSet {
            throw AsmError("symbol '\(symbols[idx].name)' is already defined", line: line)
        }
        let (f, o) = here()
        symbols[idx].defined = true
        symbols[idx].section = cur
        symbols[idx].frag = f
        symbols[idx].fragOffset = o
        symbols[idx].line = line
    }

    /// A fresh temporary label at the current position (for `.`).
    func tempLabelHere() throws(AsmError) -> Int {
        tempCounter += 1
        let idx = try symbolRef("\u{1}dot\(tempCounter)")
        try defineLabel(idx)
        return idx
    }

    // MARK: emitting

    private func dataFrag() -> Int {
        let s = sections[cur]
        if let last = s.frags.last, last.kind == .data { return s.frags.count - 1 }
        s.frags.append(AsmFrag(kind: .data))
        return s.frags.count - 1
    }

    /// Running upper bound of the output size (all sections), for the limit.
    var outputBound = 0

    private func grow(_ n: Int) throws(AsmError) {
        outputBound += n
        if n > limits.maxSectionBytes || outputBound > limits.maxSectionBytes {
            throw AsmError("output too large", line: line)
        }
    }

    func emit(_ bytes: [UInt8], _ fixups: [AsmFixup] = []) throws(AsmError) {
        try grow(bytes.count)
        let fi = dataFrag()
        let s = sections[cur]
        let base = s.frags[fi].bytes.count
        s.frags[fi].bytes.append(contentsOf: bytes)
        for var f in fixups {
            f.offset += base
            f.line = line
            s.frags[fi].fixups.append(f)
        }
    }

    func emitBranch(cc: Int, target: AsmExpr) throws(AsmError) {
        try grow(6)
        sections[cur].frags.append(AsmFrag(kind: .branch, cc: cc, target: target, line: line))
    }

    func emitAlign(_ align: Int, fill: UInt8?, maxSkip: Int) throws(AsmError) {
        try grow(align)
        let s = sections[cur]
        if align > s.align { s.align = align }
        s.frags.append(AsmFrag(kind: .align, line: line, alignTo: align, fillByte: fill, maxSkip: maxSkip))
    }

    func emitFill(_ count: Int, _ byte: UInt8) throws(AsmError) {
        if count <= 0 { return }
        try grow(count)
        sections[cur].frags.append(AsmFrag(kind: .fill, line: line, fillByte: byte, count: count))
    }

    /// A data value of `size` bytes: a constant now, or a fixup.
    func emitValue(_ e: AsmExpr, size: Int) throws(AsmError) {
        if let c = e.constant {
            let ok: Bool
            switch size {
            case 1: ok = c >= -128 && c <= 255
            case 2: ok = c >= -32768 && c <= 65535
            case 4: ok = c >= -0x8000_0000 && c <= 0xffff_ffff
            default: ok = true
            }
            if !ok { throw AsmError("value out of range for a \(size)-byte field", line: line) }
            var b: [UInt8] = []
            asmAppendLE(&b, c, size)
            try emit(b)
            return
        }
        let kind: AsmFixKind
        switch size {
        case 1: kind = .abs8
        case 2: kind = .abs16
        case 4: kind = .abs32
        default: kind = .abs64
        }
        try emit([UInt8](repeating: 0, count: size), [AsmFixup(offset: 0, kind: kind, expr: e)])
    }

    // MARK: layout

    private func layoutOffsets() {
        for s in sections {
            var off = 0
            for i in 0..<s.frags.count {
                s.frags[i].offset = off
                let f = s.frags[i]
                var size: Int
                switch f.kind {
                case .data: size = f.bytes.count
                case .branch: size = f.long ? (f.cc < 0 ? 5 : 6) : 2
                case .fill: size = f.count
                case .align:
                    let a = f.alignTo
                    size = (a - off % a) % a
                    if f.maxSkip > 0 && size > f.maxSkip { size = 0 }
                }
                s.frags[i].size = size
                off += size
            }
            s.size = off
        }
    }

    func labelOffset(_ i: Int) -> Int64 {
        let sym = symbols[i]
        if sym.section < 0 { return sym.value }
        let s = sections[sym.section]
        guard sym.frag < s.frags.count else { return 0 }
        return Int64(s.frags[sym.frag].offset + sym.fragOffset)
    }

    /// Absolute symbols become constants; labels stay symbolic.
    private func resolveAbs(_ i: Int) -> AsmValue? {
        guard i >= 0 && i < symbols.count else { return nil }
        if symbols[i].section == -2 && (symbols[i].isSet || symbols[i].defined) { return AsmValue(c: symbols[i].value) }
        return nil
    }

    private func branchFits(_ sec: Int, _ f: AsmFrag) -> Bool {
        guard let t = f.target, let v = try? asmEvaluate(t, { resolveAbs($0) }) else { return false }
        guard v.sub < 0, v.add >= 0 else { return false }
        let sym = symbols[v.add]
        guard sym.defined && sym.section == sec && sym.bind != .weak else { return false }
        let d = labelOffset(v.add) &+ v.c &- Int64(f.offset + 2)
        return d >= -128 && d <= 127
    }

    /// Lay out, relax, resolve symbols and fixups. Call once, after all
    /// source is in.
    func finish() throws(AsmError) {
        if finished { return }
        finished = true
        // Relaxation: grow branches until all fit (monotone, so it ends).
        var rounds = 0
        while true {
            layoutOffsets()
            var changed = false
            for si in 0..<sections.count {
                let s = sections[si]
                for fi in 0..<s.frags.count where s.frags[fi].kind == .branch && !s.frags[fi].long {
                    if !branchFits(si, s.frags[fi]) { s.frags[fi].long = true; changed = true }
                }
            }
            if !changed { break }
            rounds += 1
            if rounds > 200 {
                // Pathological input: make every branch long (still correct).
                for s in sections { for fi in 0..<s.frags.count where s.frags[fi].kind == .branch { s.frags[fi].long = true } }
                layoutOffsets()
                break
            }
        }
        // Symbol values.
        for i in 0..<symbols.count where symbols[i].defined && symbols[i].section >= 0 {
            symbols[i].value = labelOffset(i)
        }
        // Equated symbols (.set to a non-constant), in definition order.
        for i in 0..<symbols.count {
            guard let e = symbols[i].equated else { continue }
            line = symbols[i].line
            let v = try evalFinal(e)
            if v.isConstant {
                symbols[i].section = -2; symbols[i].value = v.c
            } else if v.sub < 0, symbols[v.add].defined, symbols[v.add].section >= 0, symbols[v.add].equated == nil || v.add < i {
                symbols[i].section = symbols[v.add].section
                symbols[i].value = symbols[v.add].value &+ v.c
            } else {
                throw AsmError("can't resolve the value of '\(symbols[i].name)'", line: line)
            }
            symbols[i].defined = true
            symbols[i].equated = nil
        }
        // Undefined temporaries are errors; other undefined references are
        // external (global).
        for i in 0..<symbols.count where !symbols[i].defined && !symbols[i].isSet {
            if symbols[i].referenced && symbols[i].temporary {
                throw AsmError("undefined local label", line: symbols[i].line)
            }
            if symbols[i].referenced && symbols[i].bind == .local { symbols[i].bind = .global }
        }
        // .size
        for i in 0..<symbols.count {
            guard let e = symbols[i].sizeExpr else { continue }
            line = symbols[i].line
            let v = try evalFinal(e)
            guard v.isConstant else { throw AsmError(".size of '\(symbols[i].name)' is not a constant", line: line) }
            symbols[i].size = v.c
        }
        // Bytes and relocations.
        for si in 0..<sections.count { try emitSection(si) }
    }

    /// Evaluate with labels resolved: differences of labels in one section
    /// fold to constants.
    func evalFinal(_ e: AsmExpr) throws(AsmError) -> AsmValue {
        var v: AsmValue
        do { v = try asmEvaluate(e, { resolveAbs($0) }) } catch { throw AsmError(error.message, line: line) }
        if v.add >= 0, v.sub >= 0 {
            let a = symbols[v.add], b = symbols[v.sub]
            if a.defined && b.defined && a.section >= 0 && a.section == b.section {
                v.c = v.c &+ a.value &- b.value
                v.add = -1; v.sub = -1
            }
        }
        if v.sub >= 0 && symbols[v.sub].defined && symbols[v.sub].section == -2 {
            v.c = v.c &- symbols[v.sub].value; v.sub = -1
        }
        if v.add >= 0 && symbols[v.add].defined && symbols[v.add].section == -2 {
            v.c = v.c &+ symbols[v.add].value; v.add = -1
        }
        return v
    }

    private static let nops: [[UInt8]] = [
        [0x90],
        [0x66, 0x90],
        [0x0f, 0x1f, 0x00],
        [0x0f, 0x1f, 0x40, 0x00],
        [0x0f, 0x1f, 0x44, 0x00, 0x00],
        [0x66, 0x0f, 0x1f, 0x44, 0x00, 0x00],
        [0x0f, 0x1f, 0x80, 0x00, 0x00, 0x00, 0x00],
        [0x0f, 0x1f, 0x84, 0x00, 0x00, 0x00, 0x00, 0x00],
        [0x66, 0x0f, 0x1f, 0x84, 0x00, 0x00, 0x00, 0x00, 0x00],
        [0x66, 0x2e, 0x0f, 0x1f, 0x84, 0x00, 0x00, 0x00, 0x00, 0x00],
    ]

    private func emitSection(_ si: Int) throws(AsmError) {
        let s = sections[si]
        let nobits = s.type == asmSHT_NOBITS
        var out: [UInt8] = []
        if !nobits { out.reserveCapacity(s.size) }
        for f in s.frags {
            line = f.line
            switch f.kind {
            case .data:
                if nobits {
                    for b in f.bytes where b != 0 { throw AsmError("non-zero data in a nobits section \(s.name)", line: line) }
                    if !f.fixups.isEmpty { throw AsmError("relocation in a nobits section \(s.name)", line: line) }
                    continue
                }
                let base = out.count
                out.append(contentsOf: f.bytes)
                for fx in f.fixups {
                    line = fx.line
                    try applyFixup(si, &out, base + fx.offset, fx)
                }
            case .branch:
                if nobits { throw AsmError("instruction in a nobits section", line: line) }
                guard let t = f.target else { continue }
                if !f.long {
                    let v = try evalFinal(t)
                    let d = (v.add >= 0 ? symbols[v.add].value : 0) &+ v.c &- Int64(f.offset + 2)
                    out.append(f.cc < 0 ? 0xeb : 0x70 + UInt8(f.cc & 15))
                    out.append(UInt8(truncatingIfNeeded: d))
                } else {
                    if f.cc < 0 { out.append(0xe9) } else { out.append(0x0f); out.append(0x80 + UInt8(f.cc & 15)) }
                    let at = out.count
                    out.append(contentsOf: [0, 0, 0, 0])
                    try applyFixup(si, &out, at, AsmFixup(offset: 0, kind: .plt32, expr: t, pcAdjust: 4, line: f.line))
                }
            case .align:
                if nobits { continue }
                var n = f.size
                if let b = f.fillByte ?? (s.isCode ? nil : 0) {
                    for _ in 0..<n { out.append(b) }
                } else {
                    while n > 0 {
                        let k = min(n, AsmAssembler.nops.count)
                        out.append(contentsOf: AsmAssembler.nops[k - 1])
                        n -= k
                    }
                }
            case .fill:
                if nobits {
                    if f.fillByte != 0 { throw AsmError("non-zero fill in a nobits section", line: line) }
                    continue
                }
                for _ in 0..<f.count { out.append(f.fillByte ?? 0) }
            }
        }
        s.data = nobits ? [] : out
    }

    private func relocType(_ k: AsmFixKind) -> UInt32 {
        switch k {
        case .abs8: return 14
        case .abs16: return 12
        case .abs32: return 10
        case .abs32s: return 11
        case .abs64: return 1
        case .pc8: return 15
        case .pc32: return 2
        case .plt32: return 4
        case .pc64: return 24
        }
    }

    private func applyFixup(_ si: Int, _ out: inout [UInt8], _ at: Int, _ fx: AsmFixup) throws(AsmError) {
        var v = try evalFinal(fx.expr)
        var kind = fx.kind
        var pcAdjust = fx.pcAdjust
        if v.sub >= 0 {
            // sym - label-in-this-section: PC-relative.
            let b = symbols[v.sub]
            guard b.defined && b.section == si && !kind.pcrel else {
                throw AsmError("can't subtract a symbol from another section", line: line)
            }
            v.c = v.c &+ Int64(at) &- b.value
            v.sub = -1
            switch kind {
            case .abs8: kind = .pc8
            case .abs32, .abs32s: kind = .pc32
            case .abs64: kind = .pc64
            default: throw AsmError("unsupported PC-relative size", line: line)
            }
            pcAdjust = 0
        }
        let size = kind.size
        if kind.pcrel {
            let pcBase = Int64(at + pcAdjust)
            if v.add >= 0 {
                let a = symbols[v.add]
                if a.defined && a.section == si && a.bind != .weak {
                    try put(&out, at, a.value &+ v.c &- pcBase, size, signed: true)
                    return
                }
            }
            try addReloc(si, at, kind, v.add, v.c &- Int64(pcAdjust))
            return
        }
        if v.add < 0 {
            try put(&out, at, v.c, size, signed: kind == .abs32s)
            return
        }
        try addReloc(si, at, kind, v.add, v.c)
    }

    private func addReloc(_ si: Int, _ at: Int, _ kind: AsmFixKind, _ sym: Int, _ addend: Int64) throws(AsmError) {
        var r = AsmReloc(offset: at, type: relocType(kind), addend: addend)
        if sym >= 0 {
            let a = symbols[sym]
            if a.temporary && !a.defined { throw AsmError("undefined local label", line: line) }
            if a.defined && a.section >= 0 && a.bind == .local {
                r.section = a.section
                r.addend = addend &+ a.value
            } else {
                r.symbol = sym
                symbols[sym].referenced = true
            }
        }
        sections[si].relocs.append(r)
    }

    private func put(_ out: inout [UInt8], _ at: Int, _ v: Int64, _ size: Int, signed: Bool) throws(AsmError) {
        let ok: Bool
        switch size {
        case 1: ok = signed ? (v >= -128 && v <= 127) : (v >= -128 && v <= 255)
        case 2: ok = v >= -32768 && v <= 65535
        case 4: ok = signed ? (v >= -0x8000_0000 && v <= 0x7fff_ffff) : (v >= -0x8000_0000 && v <= 0xffff_ffff)
        default: ok = true
        }
        if !ok { throw AsmError("value out of range", line: line) }
        var u = UInt64(bitPattern: v)
        for k in 0..<size where at + k < out.count { out[at + k] = UInt8(truncatingIfNeeded: u); u >>= 8 }
    }
}
