// lib/asm: the x86-64 encoder. AT&T operands (source first) in, bytes and
// fixups out. Encodings follow LLVM's choices where there is more than one
// (the host tests compare against clang): reg-reg ALU ops use the
// "r/m, reg" opcodes, immediates that fit in 8 bits use the sign-extended
// form, the accumulator gets the short form for wider immediates, and
// branches to labels are relaxable (short first, see object.swift).

enum AsmRegKind: UInt8 { case gpr8, gpr8h, gpr16, gpr32, gpr64, seg, xmm, cr, dr, rip }

struct AsmReg: Equatable {
    var kind: AsmRegKind
    var num: UInt8

    /// Size in bytes for general-purpose registers, else 0.
    var size: Int {
        switch kind {
        case .gpr8, .gpr8h: return 1
        case .gpr16: return 2
        case .gpr32: return 4
        case .gpr64: return 8
        default: return 0
        }
    }
    var isGPR: Bool { size != 0 }
}

/// %name (already lowercased, without the %) to a register.
func asmRegister(_ name: [UInt8]) -> AsmReg? {
    let s = asmString(name)
    let r64 = ["rax", "rcx", "rdx", "rbx", "rsp", "rbp", "rsi", "rdi"]
    let r32 = ["eax", "ecx", "edx", "ebx", "esp", "ebp", "esi", "edi"]
    let r16 = ["ax", "cx", "dx", "bx", "sp", "bp", "si", "di"]
    let r8 = ["al", "cl", "dl", "bl", "spl", "bpl", "sil", "dil"]
    let r8h = ["ah", "ch", "dh", "bh"]
    let sg = ["es", "cs", "ss", "ds", "fs", "gs"]
    for i in 0..<8 {
        if s == r64[i] { return AsmReg(kind: .gpr64, num: UInt8(i)) }
        if s == r32[i] { return AsmReg(kind: .gpr32, num: UInt8(i)) }
        if s == r16[i] { return AsmReg(kind: .gpr16, num: UInt8(i)) }
        if s == r8[i] { return AsmReg(kind: .gpr8, num: UInt8(i)) }
    }
    for i in 0..<4 where s == r8h[i] { return AsmReg(kind: .gpr8h, num: UInt8(i + 4)) }
    for i in 0..<6 where s == sg[i] { return AsmReg(kind: .seg, num: UInt8(i)) }
    if s == "rip" { return AsmReg(kind: .rip, num: 0) }
    // r8..r15 with b/w/d suffixes, xmm0..15, cr0..15, dr0..15
    func number(_ from: Int) -> (Int, Int)? { // (value, end index)
        var v = 0
        var i = from
        while i < name.count && asmIsDigit(name[i]) && i - from < 2 { v = v * 10 + Int(name[i] - 0x30); i += 1 }
        return i == from ? nil : (v, i)
    }
    if name.count >= 2 && name[0] == 0x72, let (v, e) = number(1), v >= 8 && v <= 15 { // r8..r15
        if e == name.count { return AsmReg(kind: .gpr64, num: UInt8(v)) }
        if e + 1 == name.count {
            switch name[e] {
            case 0x64: return AsmReg(kind: .gpr32, num: UInt8(v)) // d
            case 0x77: return AsmReg(kind: .gpr16, num: UInt8(v)) // w
            case 0x62: return AsmReg(kind: .gpr8, num: UInt8(v))  // b
            default: return nil
            }
        }
        return nil
    }
    if s.hasPrefix("xmm"), let (v, e) = number(3), e == name.count, v < 16 { return AsmReg(kind: .xmm, num: UInt8(v)) }
    if s.hasPrefix("cr"), let (v, e) = number(2), e == name.count, v < 16 { return AsmReg(kind: .cr, num: UInt8(v)) }
    if s.hasPrefix("dr"), let (v, e) = number(2), e == name.count, v < 16 { return AsmReg(kind: .dr, num: UInt8(v)) }
    return nil
}

/// A memory operand: seg:disp(base, index, scale). `bare` is a plain
/// expression with no parentheses (a branch target, or an absolute
/// address).
struct AsmMem {
    var seg: Int = -1
    var disp: AsmExpr? = nil
    var base: AsmReg? = nil
    var index: AsmReg? = nil
    var scale: UInt8 = 1
    var bare: Bool = false
}

enum AsmOperand {
    case reg(AsmReg)
    case imm(AsmExpr)
    case mem(AsmMem)

    var reg: AsmReg? { if case .reg(let r) = self { return r }; return nil }
    var isMem: Bool { if case .mem = self { return true }; return false }
}

/// One parsed instruction.
struct AsmInst {
    var mnemonic: String
    var ops: [AsmOperand] = []
    var indirect: Bool = false     // `*` before the operand (call/jmp)
    var prefixes: [UInt8] = []     // rep/lock written before it on the line
}

enum AsmFixKind: UInt8 {
    case abs8, abs16, abs32, abs32s, abs64, pc8, pc32, plt32, pc64
    var size: Int {
        switch self {
        case .abs8, .pc8: return 1
        case .abs16: return 2
        case .abs32, .abs32s, .pc32, .plt32: return 4
        case .abs64, .pc64: return 8
        }
    }
    var pcrel: Bool { self == .pc8 || self == .pc32 || self == .plt32 || self == .pc64 }
}

/// A value to fill in once symbols are known: at `offset`, `kind.size`
/// bytes of `expr`. For PC-relative kinds the CPU's base is
/// `offset + pcAdjust` (the end of the instruction).
struct AsmFixup {
    var offset: Int
    var kind: AsmFixKind
    var expr: AsmExpr
    var pcAdjust: Int = 0
    var line: Int = 0
}

enum AsmEncoded {
    case bytes([UInt8], [AsmFixup])
    /// A relaxable jmp (cc = -1) or jcc to a symbolic target.
    case branch(cc: Int, target: AsmExpr)
}

// MARK: - The instruction builder

private struct AsmBuilder {
    var legacy: [UInt8] = []
    var opsize = false
    var mandatory: UInt8 = 0
    var w = false, r = false, x = false, b = false
    var forceRex = false, noRex = false
    var opcode: [UInt8] = []
    var modrm: UInt8? = nil
    var sib: UInt8? = nil
    var dispSize = 0
    var dispExpr: AsmExpr? = nil
    var dispValue: Int64 = 0
    var dispKind: AsmFixKind = .abs32s
    var immSize = 0
    var immExpr: AsmExpr? = nil
    var immValue: Int64 = 0
    var immKind: AsmFixKind = .abs32

    mutating func note(_ reg: AsmReg) {
        if reg.kind == .gpr8 && reg.num >= 4 && reg.num < 8 { forceRex = true }
        if reg.kind == .gpr8h { noRex = true }
    }

    mutating func size(_ s: Int) {
        if s == 2 { opsize = true }
        if s == 8 { w = true }
    }

    /// ModRM with a register in the r/m field.
    mutating func rmReg(_ reg: UInt8, _ rm: AsmReg) {
        note(rm)
        if reg >= 8 { r = true }
        if rm.num >= 8 { b = true }
        modrm = 0xc0 | ((reg & 7) << 3) | (rm.num & 7)
    }

    mutating func regField(_ reg: AsmReg) -> UInt8 { note(reg); return reg.num }

    /// ModRM (+SIB, displacement) for a memory operand.
    mutating func rmMem(_ reg: UInt8, _ m: AsmMem) throws(AsmError) {
        if reg >= 8 { r = true }
        if m.seg >= 0 { legacy.append([0x26, 0x2e, 0x36, 0x3e, 0x64, 0x65][m.seg]) }
        let dc: Int64? = m.disp == nil ? 0 : m.disp!.constant
        if let base = m.base, base.kind == .rip {
            if m.index != nil { throw AsmError("%rip can't take an index") }
            modrm = ((reg & 7) << 3) | 5
            dispSize = 4
            dispKind = .pc32
            dispExpr = m.disp ?? AsmExpr(constant: 0)
            return
        }
        if let base = m.base, base.kind != .gpr64 { throw AsmError("memory base must be a 64-bit register") }
        if let index = m.index {
            if index.kind != .gpr64 { throw AsmError("memory index must be a 64-bit register") }
            if index.num == 4 { throw AsmError("%rsp can't be an index") }
        }
        let scaleBits: UInt8
        switch m.scale {
        case 1: scaleBits = 0
        case 2: scaleBits = 1
        case 4: scaleBits = 2
        case 8: scaleBits = 3
        default: throw AsmError("scale must be 1, 2, 4 or 8")
        }
        if let c = dc, c < -0x8000_0000 || c > 0xffff_ffff { throw AsmError("displacement out of range") }
        guard let base = m.base else {
            // No base: SIB with base 101 and a 32-bit displacement.
            modrm = ((reg & 7) << 3) | 4
            if let index = m.index {
                if index.num >= 8 { x = true }
                sib = (scaleBits << 6) | ((index.num & 7) << 3) | 5
            } else {
                sib = 0x25
            }
            setDisp(m.disp, dc, size: 4)
            return
        }
        if base.num >= 8 { b = true }
        var mod: UInt8
        if let c = dc {
            if c == 0 && (base.num & 7) != 5 { mod = 0 }
            else if c >= -128 && c <= 127 { mod = 1 }
            else { mod = 2 }
        } else {
            mod = 2
        }
        if m.index != nil || (base.num & 7) == 4 {
            modrm = (mod << 6) | ((reg & 7) << 3) | 4
            var idx: UInt8 = 4
            if let index = m.index { idx = index.num & 7; if index.num >= 8 { x = true } }
            sib = (scaleBits << 6) | (idx << 3) | (base.num & 7)
        } else {
            modrm = (mod << 6) | ((reg & 7) << 3) | (base.num & 7)
        }
        if mod == 1 { setDisp(m.disp, dc, size: 1) }
        if mod == 2 { setDisp(m.disp, dc, size: 4) }
    }

    private mutating func setDisp(_ e: AsmExpr?, _ c: Int64?, size: Int) {
        dispSize = size
        dispKind = .abs32s
        if let c = c { dispValue = c } else { dispExpr = e }
    }

    mutating func rm(_ reg: UInt8, _ op: AsmOperand) throws(AsmError) {
        switch op {
        case .reg(let rr): rmReg(reg, rr)
        case .mem(let m): try rmMem(reg, m)
        case .imm: throw AsmError("immediate not allowed here")
        }
    }

    /// An immediate of `size` bytes; `kind` for symbolic values of size 4.
    mutating func imm(_ e: AsmExpr, size: Int, kind4: AsmFixKind = .abs32) throws(AsmError) {
        immSize = size
        if let c = e.constant {
            let ok: Bool
            switch size {
            case 1: ok = c >= -128 && c <= 255
            case 2: ok = c >= -32768 && c <= 65535
            case 4: ok = kind4 == .abs32s ? (c >= -0x8000_0000 && c <= 0x7fff_ffff) : (c >= -0x8000_0000 && c <= 0xffff_ffff)
            default: ok = true
            }
            if !ok { throw AsmError("immediate out of range") }
            immValue = c
        } else {
            immExpr = e
            switch size {
            case 1: immKind = .abs8
            case 2: immKind = .abs16
            case 4: immKind = kind4
            default: immKind = .abs64
            }
        }
    }

    func finish() throws(AsmError) -> AsmEncoded {
        var out = legacy
        if opsize { out.append(0x66) }
        if mandatory != 0 { out.append(mandatory) }
        let needRex = w || r || x || b || forceRex
        if needRex {
            if noRex { throw AsmError("%ah/%bh/%ch/%dh can't be used with a REX prefix") }
            out.append(0x40 | (w ? 8 : 0) | (r ? 4 : 0) | (x ? 2 : 0) | (b ? 1 : 0))
        }
        out.append(contentsOf: opcode)
        if let m = modrm { out.append(m) }
        if let s = sib { out.append(s) }
        var fixups: [AsmFixup] = []
        if dispSize > 0 {
            if let e = dispExpr {
                fixups.append(AsmFixup(offset: out.count, kind: dispKind, expr: e))
                for _ in 0..<dispSize { out.append(0) }
            } else {
                asmAppendLE(&out, dispValue, dispSize)
            }
        }
        if immSize > 0 {
            if let e = immExpr {
                fixups.append(AsmFixup(offset: out.count, kind: immKind, expr: e))
                for _ in 0..<immSize { out.append(0) }
            } else {
                asmAppendLE(&out, immValue, immSize)
            }
        }
        for i in 0..<fixups.count where fixups[i].kind.pcrel {
            fixups[i].pcAdjust = out.count - fixups[i].offset
        }
        return .bytes(out, fixups)
    }
}

func asmAppendLE(_ out: inout [UInt8], _ v: Int64, _ size: Int) {
    var u = UInt64(bitPattern: v)
    for _ in 0..<size { out.append(UInt8(truncatingIfNeeded: u)); u >>= 8 }
}

// MARK: - Mnemonics

enum AsmOp {
    case alu(UInt8)            // add or adc sbb and sub xor cmp
    case test, mov, movabs, push, pop, lea
    case movx(sign: Bool, src: Int, dst: Int)
    case shift(UInt8)          // rol ror rcl rcr shl shr - sar
    case shiftd(left: Bool)
    case unary(UInt8)          // F6/F7 group: not neg mul imul div idiv
    case imul, xchg
    case incdec(UInt8)
    case bt(UInt8)             // 4 bt, 5 bts, 6 btr, 7 btc
    case bitscan(UInt8, UInt8) // (mandatory prefix, second opcode byte)
    case bswap, cmpxchg, xadd
    case jcc(UInt8), jmp, call, ret, lret, iret, sysret
    case setcc(UInt8), cmovcc(UInt8)
    case fixed([UInt8])
    case memGroup([UInt8], UInt8, rexW: Bool)   // opcode, /digit; memory operand
    case rmGroup([UInt8], UInt8)                // opcode, /digit; reg or memory
    case fnstsw
    case string(UInt8)         // byte form opcode
    case prefix(UInt8)
    case int, inPort, outPort
    case nopRM
    case sse(UInt8, UInt8, UInt8)   // mandatory prefix, load opcode, store opcode (0 = none)
    case cvtToXmm(UInt8)            // cvtsi2ss/sd: prefix
    case cvtToGPR(UInt8, UInt8)     // cvt(t)ss2si/sd2si: prefix, opcode
    case movd, movqSSE
    case sseRound(UInt8)            // roundss/roundsd: opcode after 0F 3A
}

private let asmCCNames: [(String, UInt8)] = [
    ("o", 0), ("no", 1), ("b", 2), ("c", 2), ("nae", 2), ("ae", 3), ("nb", 3), ("nc", 3),
    ("e", 4), ("z", 4), ("ne", 5), ("nz", 5), ("be", 6), ("na", 6), ("a", 7), ("nbe", 7),
    ("s", 8), ("ns", 9), ("p", 10), ("pe", 10), ("np", 11), ("po", 11), ("l", 12), ("nge", 12),
    ("ge", 13), ("nl", 13), ("le", 14), ("ng", 14), ("g", 15), ("nle", 15),
]

private func asmCC(_ s: Substring) -> UInt8? {
    for (n, v) in asmCCNames where s == n { return v }
    return nil
}

/// A mnemonic without its size suffix.
func asmBaseOp(_ m: String) -> AsmOp? {
    switch m {
    case "add": return .alu(0)
    case "or": return .alu(1)
    case "adc": return .alu(2)
    case "sbb": return .alu(3)
    case "and": return .alu(4)
    case "sub": return .alu(5)
    case "xor": return .alu(6)
    case "cmp": return .alu(7)
    case "test": return .test
    case "mov": return .mov
    case "movabs": return .movabs
    case "push": return .push
    case "pop": return .pop
    case "lea": return .lea
    case "movzbw": return .movx(sign: false, src: 1, dst: 2)
    case "movzbl": return .movx(sign: false, src: 1, dst: 4)
    case "movzbq": return .movx(sign: false, src: 1, dst: 8)
    case "movzwl": return .movx(sign: false, src: 2, dst: 4)
    case "movzwq": return .movx(sign: false, src: 2, dst: 8)
    case "movsbw": return .movx(sign: true, src: 1, dst: 2)
    case "movsbl": return .movx(sign: true, src: 1, dst: 4)
    case "movsbq": return .movx(sign: true, src: 1, dst: 8)
    case "movswl": return .movx(sign: true, src: 2, dst: 4)
    case "movswq": return .movx(sign: true, src: 2, dst: 8)
    case "movslq": return .movx(sign: true, src: 4, dst: 8)
    case "rol": return .shift(0)
    case "ror": return .shift(1)
    case "rcl": return .shift(2)
    case "rcr": return .shift(3)
    case "shl", "sal": return .shift(4)
    case "shr": return .shift(5)
    case "sar": return .shift(7)
    case "shld": return .shiftd(left: true)
    case "shrd": return .shiftd(left: false)
    case "not": return .unary(2)
    case "neg": return .unary(3)
    case "mul": return .unary(4)
    case "div": return .unary(6)
    case "idiv": return .unary(7)
    case "imul": return .imul
    case "inc": return .incdec(0)
    case "dec": return .incdec(1)
    case "xchg": return .xchg
    case "bt": return .bt(4)
    case "bts": return .bt(5)
    case "btr": return .bt(6)
    case "btc": return .bt(7)
    case "bsf": return .bitscan(0, 0xbc)
    case "bsr": return .bitscan(0, 0xbd)
    case "tzcnt": return .bitscan(0xf3, 0xbc)
    case "lzcnt": return .bitscan(0xf3, 0xbd)
    case "popcnt": return .bitscan(0xf3, 0xb8)
    case "bswap": return .bswap
    case "cmpxchg": return .cmpxchg
    case "xadd": return .xadd
    case "jmp": return .jmp
    case "call": return .call
    case "ret": return .ret
    case "lret": return .lret
    case "iret": return .iret
    case "sysret": return .sysret
    case "nop": return .nopRM
    case "int": return .int
    case "in": return .inPort
    case "out": return .outPort
    // No operands.
    case "hlt": return .fixed([0xf4])
    case "cli": return .fixed([0xfa])
    case "sti": return .fixed([0xfb])
    case "cld": return .fixed([0xfc])
    case "std": return .fixed([0xfd])
    case "clc": return .fixed([0xf8])
    case "stc": return .fixed([0xf9])
    case "cmc": return .fixed([0xf5])
    case "int3": return .fixed([0xcc])
    case "int1": return .fixed([0xf1])
    case "ud2": return .fixed([0x0f, 0x0b])
    case "pause": return .fixed([0xf3, 0x90])
    case "rdtsc": return .fixed([0x0f, 0x31])
    case "rdtscp": return .fixed([0x0f, 0x01, 0xf9])
    case "rdmsr": return .fixed([0x0f, 0x32])
    case "wrmsr": return .fixed([0x0f, 0x30])
    case "rdpmc": return .fixed([0x0f, 0x33])
    case "cpuid": return .fixed([0x0f, 0xa2])
    case "swapgs": return .fixed([0x0f, 0x01, 0xf8])
    case "syscall": return .fixed([0x0f, 0x05])
    case "sysenter": return .fixed([0x0f, 0x34])
    case "sysexit": return .fixed([0x0f, 0x35])
    case "iretq": return .fixed([0x48, 0xcf])
    case "lretq": return .fixed([0x48, 0xcb])
    case "sysretq": return .fixed([0x48, 0x0f, 0x07])
    case "sysretl": return .fixed([0x0f, 0x07])
    case "fninit": return .fixed([0xdb, 0xe3])
    case "fnclex": return .fixed([0xdb, 0xe2])
    case "fwait", "wait": return .fixed([0x9b])
    case "emms": return .fixed([0x0f, 0x77])
    case "leave", "leaveq": return .fixed([0xc9])
    case "pushf", "pushfq": return .fixed([0x9c])
    case "popf", "popfq": return .fixed([0x9d])
    case "sahf": return .fixed([0x9e])
    case "lahf": return .fixed([0x9f])
    case "clac": return .fixed([0x0f, 0x01, 0xca])
    case "stac": return .fixed([0x0f, 0x01, 0xcb])
    case "xgetbv": return .fixed([0x0f, 0x01, 0xd0])
    case "xsetbv": return .fixed([0x0f, 0x01, 0xd1])
    case "monitor": return .fixed([0x0f, 0x01, 0xc8])
    case "mwait": return .fixed([0x0f, 0x01, 0xc9])
    case "invd": return .fixed([0x0f, 0x08])
    case "wbinvd": return .fixed([0x0f, 0x09])
    case "clts": return .fixed([0x0f, 0x06])
    case "mfence": return .fixed([0x0f, 0xae, 0xf0])
    case "lfence": return .fixed([0x0f, 0xae, 0xe8])
    case "sfence": return .fixed([0x0f, 0xae, 0xf8])
    case "endbr64": return .fixed([0xf3, 0x0f, 0x1e, 0xfa])
    case "cltq", "cdqe": return .fixed([0x48, 0x98])
    case "cqto", "cqo": return .fixed([0x48, 0x99])
    case "cltd", "cdq": return .fixed([0x99])
    case "cwtl", "cwde": return .fixed([0x98])
    case "cbtw", "cbw": return .fixed([0x66, 0x98])
    case "cwtd", "cwd": return .fixed([0x66, 0x99])
    // System instructions with a memory (or r/m) operand.
    case "lgdt": return .memGroup([0x0f, 0x01], 2, rexW: false)
    case "lidt": return .memGroup([0x0f, 0x01], 3, rexW: false)
    case "sgdt": return .memGroup([0x0f, 0x01], 0, rexW: false)
    case "sidt": return .memGroup([0x0f, 0x01], 1, rexW: false)
    case "invlpg": return .memGroup([0x0f, 0x01], 7, rexW: false)
    case "fxsave": return .memGroup([0x0f, 0xae], 0, rexW: false)
    case "fxrstor": return .memGroup([0x0f, 0xae], 1, rexW: false)
    case "fxsave64": return .memGroup([0x0f, 0xae], 0, rexW: true)
    case "fxrstor64": return .memGroup([0x0f, 0xae], 1, rexW: true)
    case "ldmxcsr": return .memGroup([0x0f, 0xae], 2, rexW: false)
    case "stmxcsr": return .memGroup([0x0f, 0xae], 3, rexW: false)
    case "xsave": return .memGroup([0x0f, 0xae], 4, rexW: false)
    case "xrstor": return .memGroup([0x0f, 0xae], 5, rexW: false)
    case "xsave64": return .memGroup([0x0f, 0xae], 4, rexW: true)
    case "xrstor64": return .memGroup([0x0f, 0xae], 5, rexW: true)
    case "clflush": return .memGroup([0x0f, 0xae], 7, rexW: false)
    case "fnstcw": return .memGroup([0xd9], 7, rexW: false)
    case "fldcw": return .memGroup([0xd9], 5, rexW: false)
    case "fnstenv": return .memGroup([0xd9], 6, rexW: false)
    case "fldenv": return .memGroup([0xd9], 4, rexW: false)
    case "fnstsw": return .fnstsw
    case "ltr": return .rmGroup([0x0f, 0x00], 3)
    case "lldt": return .rmGroup([0x0f, 0x00], 2)
    case "str": return .rmGroup([0x0f, 0x00], 1)
    case "sldt": return .rmGroup([0x0f, 0x00], 0)
    case "lmsw": return .rmGroup([0x0f, 0x01], 6)
    case "smsw": return .rmGroup([0x0f, 0x01], 4)
    case "rdrand": return .rmGroup([0x0f, 0xc7], 6)
    case "rdseed": return .rmGroup([0x0f, 0xc7], 7)
    // String instructions (size from the suffix).
    case "movs": return .string(0xa4)
    case "stos": return .string(0xaa)
    case "lods": return .string(0xac)
    case "cmps": return .string(0xa6)
    case "scas": return .string(0xae)
    case "ins": return .string(0x6c)
    case "outs": return .string(0x6e)
    case "rep", "repe", "repz": return .prefix(0xf3)
    case "repne", "repnz": return .prefix(0xf2)
    case "lock": return .prefix(0xf0)
    // SSE.
    case "movaps": return .sse(0, 0x28, 0x29)
    case "movapd": return .sse(0x66, 0x28, 0x29)
    case "movups": return .sse(0, 0x10, 0x11)
    case "movupd": return .sse(0x66, 0x10, 0x11)
    case "movdqa": return .sse(0x66, 0x6f, 0x7f)
    case "movdqu": return .sse(0xf3, 0x6f, 0x7f)
    case "movss": return .sse(0xf3, 0x10, 0x11)
    case "movsd": return .sse(0xf2, 0x10, 0x11)   // with no operands: the string op (below)
    case "addss": return .sse(0xf3, 0x58, 0)
    case "addsd": return .sse(0xf2, 0x58, 0)
    case "addps": return .sse(0, 0x58, 0)
    case "addpd": return .sse(0x66, 0x58, 0)
    case "mulss": return .sse(0xf3, 0x59, 0)
    case "mulsd": return .sse(0xf2, 0x59, 0)
    case "mulps": return .sse(0, 0x59, 0)
    case "mulpd": return .sse(0x66, 0x59, 0)
    case "subss": return .sse(0xf3, 0x5c, 0)
    case "subsd": return .sse(0xf2, 0x5c, 0)
    case "subps": return .sse(0, 0x5c, 0)
    case "subpd": return .sse(0x66, 0x5c, 0)
    case "minss": return .sse(0xf3, 0x5d, 0)
    case "minsd": return .sse(0xf2, 0x5d, 0)
    case "divss": return .sse(0xf3, 0x5e, 0)
    case "divsd": return .sse(0xf2, 0x5e, 0)
    case "divps": return .sse(0, 0x5e, 0)
    case "divpd": return .sse(0x66, 0x5e, 0)
    case "maxss": return .sse(0xf3, 0x5f, 0)
    case "maxsd": return .sse(0xf2, 0x5f, 0)
    case "sqrtss": return .sse(0xf3, 0x51, 0)
    case "sqrtsd": return .sse(0xf2, 0x51, 0)
    case "ucomiss": return .sse(0, 0x2e, 0)
    case "ucomisd": return .sse(0x66, 0x2e, 0)
    case "comiss": return .sse(0, 0x2f, 0)
    case "comisd": return .sse(0x66, 0x2f, 0)
    case "xorps": return .sse(0, 0x57, 0)
    case "xorpd": return .sse(0x66, 0x57, 0)
    case "andps": return .sse(0, 0x54, 0)
    case "andpd": return .sse(0x66, 0x54, 0)
    case "andnps": return .sse(0, 0x55, 0)
    case "andnpd": return .sse(0x66, 0x55, 0)
    case "orps": return .sse(0, 0x56, 0)
    case "orpd": return .sse(0x66, 0x56, 0)
    case "cvtss2sd": return .sse(0xf3, 0x5a, 0)
    case "cvtsd2ss": return .sse(0xf2, 0x5a, 0)
    case "cvtdq2ps": return .sse(0, 0x5b, 0)
    case "cvttps2dq": return .sse(0xf3, 0x5b, 0)
    case "unpcklps": return .sse(0, 0x14, 0)
    case "unpcklpd": return .sse(0x66, 0x14, 0)
    case "pxor": return .sse(0x66, 0xef, 0)
    case "por": return .sse(0x66, 0xeb, 0)
    case "pand": return .sse(0x66, 0xdb, 0)
    case "pandn": return .sse(0x66, 0xdf, 0)
    case "paddb": return .sse(0x66, 0xfc, 0)
    case "paddw": return .sse(0x66, 0xfd, 0)
    case "paddd": return .sse(0x66, 0xfe, 0)
    case "paddq": return .sse(0x66, 0xd4, 0)
    case "psubb": return .sse(0x66, 0xf8, 0)
    case "psubw": return .sse(0x66, 0xf9, 0)
    case "psubd": return .sse(0x66, 0xfa, 0)
    case "psubq": return .sse(0x66, 0xfb, 0)
    case "pcmpeqb": return .sse(0x66, 0x74, 0)
    case "pcmpeqw": return .sse(0x66, 0x75, 0)
    case "pcmpeqd": return .sse(0x66, 0x76, 0)
    case "cvtsi2ss": return .cvtToXmm(0xf3)
    case "cvtsi2sd": return .cvtToXmm(0xf2)
    case "cvttss2si": return .cvtToGPR(0xf3, 0x2c)
    case "cvttsd2si": return .cvtToGPR(0xf2, 0x2c)
    case "cvtss2si": return .cvtToGPR(0xf3, 0x2d)
    case "cvtsd2si": return .cvtToGPR(0xf2, 0x2d)
    case "movd": return .movd
    case "unpckhpd": return .sse(0x66, 0x15, 0)
    case "punpcklqdq": return .sse(0x66, 0x6c, 0)
    case "roundss": return .sseRound(0x0a)
    case "roundsd": return .sseRound(0x0b)
    default: break
    }
    if m.hasPrefix("j"), let cc = asmCC(m.dropFirst()) { return .jcc(cc) }
    if m.hasPrefix("set"), let cc = asmCC(m.dropFirst(3)) { return .setcc(cc) }
    if m.hasPrefix("cmov"), let cc = asmCC(m.dropFirst(4)) { return .cmovcc(cc) }
    return nil
}

/// A mnemonic to (operation, suffix size in bytes or nil).
func asmLookupMnemonic(_ m: String, operandCount: Int) -> (AsmOp, Int?)? {
    // String ops written out in full (movsb, stosq, ...), and movsd/cmpsd
    // with no operands (the doubleword string op, not SSE).
    let strings: [(String, UInt8)] = [("movs", 0xa4), ("stos", 0xaa), ("lods", 0xac), ("cmps", 0xa6),
                                      ("scas", 0xae), ("ins", 0x6c), ("outs", 0x6e)]
    for (base, op) in strings where m.hasPrefix(base) && m.utf8.count == base.utf8.count + 1 {
        if m == "movsd" && operandCount > 0 { break }
        switch m.utf8.last! {
        case 0x62: return (.string(op), 1)
        case 0x77: return (.string(op), 2)
        case 0x6c, 0x64: return (.string(op), 4)
        case 0x71: return (.string(op), 8)
        default: break
        }
    }
    if m == "movq" { return (.movqSSE, 8) }   // decided by operand kinds in the encoder
    if let op = asmBaseOp(m) { return (op, nil) }
    guard let last = m.utf8.last else { return nil }
    let size: Int
    switch last {
    case 0x62: size = 1
    case 0x77: size = 2
    case 0x6c: size = 4
    case 0x71: size = 8
    default: return nil
    }
    let base = String(m.dropLast())
    if base.isEmpty { return nil }
    if let op = asmBaseOp(base) {
        switch op {
        case .fixed, .jcc, .setcc, .prefix, .sse, .movd, .sseRound: return nil
        default: return (op, size)
        }
    }
    return nil
}

// MARK: - Encoding

private func asmFitsI8(_ e: AsmExpr) -> Bool {
    if let c = e.constant { return c >= -128 && c <= 127 }
    return false
}

private func asmIsAcc(_ op: AsmOperand) -> Bool {
    if case .reg(let r) = op { return r.isGPR && r.kind != .gpr8h && r.num == 0 }
    return false
}

/// The operand size: the suffix if there is one (checked against GPR
/// operands), else the GPR operands' common size.
private func asmOpSize(_ suffix: Int?, _ ops: [AsmOperand]) throws(AsmError) -> Int {
    var size = suffix ?? 0
    for op in ops {
        guard let r = op.reg, r.isGPR else { continue }
        if size == 0 { size = r.size }
        else if size != r.size { throw AsmError("operand size mismatch") }
    }
    if size == 0 { throw AsmError("ambiguous operand size (add a b/w/l/q suffix)") }
    return size
}

private func asmNeedReg(_ op: AsmOperand) throws(AsmError) -> AsmReg {
    guard let r = op.reg, r.isGPR else { throw AsmError("expected a general-purpose register") }
    return r
}

private func asmNeedXmm(_ op: AsmOperand) throws(AsmError) -> AsmReg {
    guard let r = op.reg, r.kind == .xmm else { throw AsmError("expected an %xmm register") }
    return r
}

private func asmCount(_ i: AsmInst, _ n: Int) throws(AsmError) {
    if i.ops.count != n { throw AsmError("\(i.mnemonic) takes \(n) operand\(n == 1 ? "" : "s")") }
}

private func asmIsBranchTarget(_ op: AsmOperand) -> AsmExpr? {
    if case .mem(let m) = op, m.bare, m.seg < 0, let d = m.disp { return d }
    return nil
}

/// Encode one instruction.
func asmEncode(_ inst: AsmInst) throws(AsmError) -> AsmEncoded {
    guard let (op, suffix) = asmLookupMnemonic(inst.mnemonic, operandCount: inst.ops.count) else {
        throw AsmError("unknown instruction '\(inst.mnemonic)'")
    }
    var e = AsmBuilder()
    e.legacy = inst.prefixes
    let ops = inst.ops
    if inst.indirect {
        switch op {
        case .jmp, .call: break
        default: throw AsmError("'*' only applies to call and jmp")
        }
    }
    switch op {
    case .alu(let d):
        try asmCount(inst, 2)
        let size = try asmOpSize(suffix, ops)
        e.size(size)
        switch (ops[0], ops[1]) {
        case (.imm(let v), _):
            if ops[1].reg == nil && !ops[1].isMem { throw AsmError("bad destination") }
            if size == 1 {
                if asmIsAcc(ops[1]) { e.opcode = [0x04 + d * 8]; if let r = ops[1].reg { e.note(r) } }
                else { e.opcode = [0x80]; try e.rm(d, ops[1]) }
                try e.imm(v, size: 1)
            } else if asmFitsI8(v) {
                e.opcode = [0x83]; try e.rm(d, ops[1]); try e.imm(v, size: 1)
            } else {
                if asmIsAcc(ops[1]) { e.opcode = [0x05 + d * 8] }
                else { e.opcode = [0x81]; try e.rm(d, ops[1]) }
                try e.imm(v, size: size == 2 ? 2 : 4, kind4: size == 8 ? .abs32s : .abs32)
            }
        case (.reg(let s), _):
            guard s.isGPR else { throw AsmError("bad source register") }
            e.opcode = [(size == 1 ? 0x00 : 0x01) + d * 8]
            try e.rm(e.regField(s), ops[1])
        case (.mem, .reg(let r)):
            guard r.isGPR else { throw AsmError("bad destination register") }
            e.opcode = [(size == 1 ? 0x02 : 0x03) + d * 8]
            try e.rm(e.regField(r), ops[0])
        default: throw AsmError("bad operands for \(inst.mnemonic)")
        }

    case .test:
        try asmCount(inst, 2)
        let size = try asmOpSize(suffix, ops)
        e.size(size)
        switch (ops[0], ops[1]) {
        case (.imm(let v), _):
            if asmIsAcc(ops[1]) { e.opcode = [size == 1 ? 0xa8 : 0xa9]; if let r = ops[1].reg { e.note(r) } }
            else { e.opcode = [size == 1 ? 0xf6 : 0xf7]; try e.rm(0, ops[1]) }
            try e.imm(v, size: min(size, 4), kind4: size == 8 ? .abs32s : .abs32)
        case (.reg(let s), _):
            e.opcode = [size == 1 ? 0x84 : 0x85]; try e.rm(e.regField(s), ops[1])
        case (.mem, .reg(let r)):
            e.opcode = [size == 1 ? 0x84 : 0x85]; try e.rm(e.regField(r), ops[0])
        default: throw AsmError("bad operands for test")
        }

    case .mov:
        try asmCount(inst, 2)
        return try asmEncodeMov(&e, inst, suffix)

    case .movqSSE:
        try asmCount(inst, 2)
        let xmm0 = ops[0].reg?.kind == .xmm, xmm1 = ops[1].reg?.kind == .xmm
        if !xmm0 && !xmm1 { return try asmEncodeMov(&e, inst, 8) }
        if xmm0 && xmm1 {
            e.mandatory = 0xf3; e.opcode = [0x0f, 0x7e]; try e.rm(ops[1].reg!.num, ops[0])
        } else if xmm1 {   // gpr/mem -> xmm
            if let r = ops[0].reg {
                guard r.kind == .gpr64 else { throw AsmError("movq needs a 64-bit register") }
                e.mandatory = 0x66; e.w = true; e.opcode = [0x0f, 0x6e]; e.rmReg(ops[1].reg!.num, r)
            } else {
                e.mandatory = 0xf3; e.opcode = [0x0f, 0x7e]; try e.rm(ops[1].reg!.num, ops[0])
            }
        } else {           // xmm -> gpr/mem
            if let r = ops[1].reg {
                guard r.kind == .gpr64 else { throw AsmError("movq needs a 64-bit register") }
                e.mandatory = 0x66; e.w = true; e.opcode = [0x0f, 0x7e]; e.rmReg(ops[0].reg!.num, r)
            } else {
                e.mandatory = 0x66; e.opcode = [0x0f, 0xd6]; try e.rm(ops[0].reg!.num, ops[1])
            }
        }

    case .movd:
        try asmCount(inst, 2)
        if let x = ops[1].reg, x.kind == .xmm {
            if let r = ops[0].reg, r.kind != .gpr32 { throw AsmError("movd needs a 32-bit register") }
            e.mandatory = 0x66; e.opcode = [0x0f, 0x6e]; try e.rm(x.num, ops[0])
        } else if let x = ops[0].reg, x.kind == .xmm {
            if let r = ops[1].reg, r.kind != .gpr32 { throw AsmError("movd needs a 32-bit register") }
            e.mandatory = 0x66; e.opcode = [0x0f, 0x7e]; try e.rm(x.num, ops[1])
        } else { throw AsmError("movd needs an %xmm register") }

    case .movabs:
        try asmCount(inst, 2)
        guard case .imm(let v) = ops[0], let r = ops[1].reg, r.kind == .gpr64 else {
            throw AsmError("movabs supports $imm64, %reg64 only")
        }
        e.w = true
        if r.num >= 8 { e.b = true }
        e.opcode = [0xb8 + (r.num & 7)]
        try e.imm(v, size: 8)

    case .push, .pop:
        try asmCount(inst, 1)
        let isPush: Bool
        if case .push = op { isPush = true } else { isPush = false }
        if let s = suffix, s != 8 && s != 2 { throw AsmError("push/pop are 64-bit (or 16-bit) in long mode") }
        switch ops[0] {
        case .reg(let r):
            if r.kind == .seg {
                if r.num == 4 { e.opcode = [0x0f, isPush ? 0xa0 : 0xa1] }
                else if r.num == 5 { e.opcode = [0x0f, isPush ? 0xa8 : 0xa9] }
                else { throw AsmError("only %fs and %gs can be pushed in long mode") }
            } else {
                guard r.kind == .gpr64 || r.kind == .gpr16 else { throw AsmError("push/pop need a 64-bit register") }
                if let s = suffix, s != r.size { throw AsmError("operand size mismatch") }
                if r.kind == .gpr16 { e.opsize = true }
                if r.num >= 8 { e.b = true }
                e.opcode = [(isPush ? 0x50 : 0x58) + (r.num & 7)]
            }
        case .imm(let v):
            guard isPush else { throw AsmError("can't pop an immediate") }
            if asmFitsI8(v) { e.opcode = [0x6a]; try e.imm(v, size: 1) }
            else { e.opcode = [0x68]; try e.imm(v, size: 4, kind4: .abs32s) }
        case .mem:
            if suffix == 2 { e.opsize = true }
            e.opcode = [isPush ? 0xff : 0x8f]
            try e.rm(isPush ? 6 : 0, ops[0])
        }

    case .lea:
        try asmCount(inst, 2)
        guard ops[0].isMem else { throw AsmError("lea needs a memory operand") }
        let r = try asmNeedReg(ops[1])
        let size = try asmOpSize(suffix, [ops[1]])
        if size == 1 { throw AsmError("lea can't be 8-bit") }
        e.size(size)
        e.opcode = [0x8d]
        try e.rm(e.regField(r), ops[0])

    case .movx(let sign, let src, let dst):
        try asmCount(inst, 2)
        let r = try asmNeedReg(ops[1])
        if r.size != dst { throw AsmError("operand size mismatch") }
        if let s = ops[0].reg, s.size != src { throw AsmError("operand size mismatch") }
        if case .imm = ops[0] { throw AsmError("bad operands") }
        e.size(dst)
        if src == 4 { e.opcode = [0x63] }
        else { e.opcode = [0x0f, (sign ? 0xbe : 0xb6) + (src == 2 ? 1 : 0)] }
        try e.rm(e.regField(r), ops[0])

    case .shift(let d):
        if ops.count == 1 {
            let size = try asmOpSize(suffix, ops)
            e.size(size)
            e.opcode = [size == 1 ? 0xd0 : 0xd1]
            try e.rm(d, ops[0])
        } else {
            try asmCount(inst, 2)
            let size = try asmOpSize(suffix, [ops[1]])
            e.size(size)
            switch ops[0] {
            case .imm(let v):
                if v.constant == 1 { e.opcode = [size == 1 ? 0xd0 : 0xd1]; try e.rm(d, ops[1]) }
                else { e.opcode = [size == 1 ? 0xc0 : 0xc1]; try e.rm(d, ops[1]); try e.imm(v, size: 1) }
            case .reg(let c) where c.kind == .gpr8 && c.num == 1:
                e.opcode = [size == 1 ? 0xd2 : 0xd3]; try e.rm(d, ops[1])
            default: throw AsmError("shift count must be $imm or %cl")
            }
        }

    case .shiftd(let left):
        try asmCount(inst, 3)
        let s = try asmNeedReg(ops[1])
        let size = try asmOpSize(suffix, [ops[1], ops[2]])
        if size == 1 { throw AsmError("shld/shrd can't be 8-bit") }
        e.size(size)
        switch ops[0] {
        case .imm(let v):
            e.opcode = [0x0f, left ? 0xa4 : 0xac]; try e.rm(e.regField(s), ops[2]); try e.imm(v, size: 1)
        case .reg(let c) where c.kind == .gpr8 && c.num == 1:
            e.opcode = [0x0f, left ? 0xa5 : 0xad]; try e.rm(e.regField(s), ops[2])
        default: throw AsmError("shift count must be $imm or %cl")
        }

    case .unary(let d):
        try asmCount(inst, 1)
        let size = try asmOpSize(suffix, ops)
        e.size(size)
        e.opcode = [size == 1 ? 0xf6 : 0xf7]
        try e.rm(d, ops[0])

    case .incdec(let d):
        try asmCount(inst, 1)
        let size = try asmOpSize(suffix, ops)
        e.size(size)
        e.opcode = [size == 1 ? 0xfe : 0xff]
        try e.rm(d, ops[0])

    case .imul:
        if ops.count == 1 {
            let size = try asmOpSize(suffix, ops)
            e.size(size)
            e.opcode = [size == 1 ? 0xf6 : 0xf7]
            try e.rm(5, ops[0])
        } else if ops.count == 2, case .imm(let v) = ops[0] {
            let r = try asmNeedReg(ops[1])
            let size = try asmOpSize(suffix, [ops[1]])
            e.size(size)
            e.opcode = [asmFitsI8(v) ? 0x6b : 0x69]
            e.rmReg(e.regField(r), r)
            try e.imm(v, size: asmFitsI8(v) ? 1 : (size == 2 ? 2 : 4), kind4: .abs32s)
        } else if ops.count == 2 {
            let r = try asmNeedReg(ops[1])
            let size = try asmOpSize(suffix, ops)
            if size == 1 { throw AsmError("imul can't be 8-bit here") }
            e.size(size)
            e.opcode = [0x0f, 0xaf]
            try e.rm(e.regField(r), ops[0])
        } else {
            try asmCount(inst, 3)
            guard case .imm(let v) = ops[0] else { throw AsmError("bad operands for imul") }
            let r = try asmNeedReg(ops[2])
            let size = try asmOpSize(suffix, [ops[1], ops[2]])
            e.size(size)
            e.opcode = [asmFitsI8(v) ? 0x6b : 0x69]
            try e.rm(e.regField(r), ops[1])
            try e.imm(v, size: asmFitsI8(v) ? 1 : (size == 2 ? 2 : 4), kind4: .abs32s)
        }

    case .xchg:
        try asmCount(inst, 2)
        let size = try asmOpSize(suffix, ops)
        e.size(size)
        if size != 1, let a = ops[0].reg, let b = ops[1].reg, (a.num == 0 || b.num == 0),
           !(size == 4 && a.num == 0 && b.num == 0) {
            let other = a.num == 0 ? b : a
            if other.num >= 8 { e.b = true }
            e.opcode = [0x90 + (other.num & 7)]
        } else if let a = ops[0].reg {
            e.opcode = [size == 1 ? 0x86 : 0x87]; try e.rm(e.regField(a), ops[1])
        } else if let b = ops[1].reg {
            e.opcode = [size == 1 ? 0x86 : 0x87]; try e.rm(e.regField(b), ops[0])
        } else { throw AsmError("bad operands for xchg") }

    case .bt(let d):
        try asmCount(inst, 2)
        let size = try asmOpSize(suffix, ops)
        if size == 1 { throw AsmError("bt can't be 8-bit") }
        e.size(size)
        switch ops[0] {
        case .imm(let v): e.opcode = [0x0f, 0xba]; try e.rm(d, ops[1]); try e.imm(v, size: 1)
        case .reg(let s): e.opcode = [0x0f, [0xa3, 0xab, 0xb3, 0xbb][Int(d - 4)]]; try e.rm(e.regField(s), ops[1])
        default: throw AsmError("bad operands for bt")
        }

    case .bitscan(let pfx, let opc):
        try asmCount(inst, 2)
        let r = try asmNeedReg(ops[1])
        let size = try asmOpSize(suffix, ops)
        if size == 1 { throw AsmError("can't be 8-bit") }
        e.size(size)
        e.mandatory = pfx
        e.opcode = [0x0f, opc]
        try e.rm(e.regField(r), ops[0])

    case .bswap:
        try asmCount(inst, 1)
        let r = try asmNeedReg(ops[0])
        guard r.size >= 4 else { throw AsmError("bswap needs a 32- or 64-bit register") }
        e.size(r.size)
        if r.num >= 8 { e.b = true }
        e.opcode = [0x0f, 0xc8 + (r.num & 7)]

    case .cmpxchg, .xadd:
        try asmCount(inst, 2)
        let s = try asmNeedReg(ops[0])
        let size = try asmOpSize(suffix, ops)
        e.size(size)
        let base: UInt8
        if case .cmpxchg = op { base = 0xb0 } else { base = 0xc0 }
        e.opcode = [0x0f, base + (size == 1 ? 0 : 1)]
        try e.rm(e.regField(s), ops[1])

    case .jcc(let cc):
        try asmCount(inst, 1)
        guard let t = asmIsBranchTarget(ops[0]), !inst.indirect else { throw AsmError("conditional jumps need a label") }
        if !inst.prefixes.isEmpty { throw AsmError("prefix not supported on a jump") }
        return .branch(cc: Int(cc), target: t)

    case .jmp, .call:
        try asmCount(inst, 1)
        let isCall: Bool
        if case .call = op { isCall = true } else { isCall = false }
        if !inst.indirect, let t = asmIsBranchTarget(ops[0]) {
            if !inst.prefixes.isEmpty { throw AsmError("prefix not supported on a branch") }
            if !isCall { return .branch(cc: -1, target: t) }
            return .bytes([0xe8, 0, 0, 0, 0], [AsmFixup(offset: 1, kind: .plt32, expr: t, pcAdjust: 4)])
        }
        if let r = ops[0].reg, r.kind != .gpr64 { throw AsmError("indirect branch needs a 64-bit register") }
        e.opcode = [0xff]
        try e.rm(isCall ? 2 : 4, ops[0])

    case .ret, .lret:
        let isFar: Bool
        if case .lret = op { isFar = true } else { isFar = false }
        if isFar && suffix == 8 { e.w = true }
        if ops.isEmpty { e.opcode = [isFar ? 0xcb : 0xc3] }
        else {
            try asmCount(inst, 1)
            guard case .imm(let v) = ops[0] else { throw AsmError("ret takes $imm16") }
            e.opcode = [isFar ? 0xca : 0xc2]; try e.imm(v, size: 2)
        }

    case .iret:
        try asmCount(inst, 0)
        if suffix == 8 { e.w = true }
        if suffix == 2 { e.opsize = true }
        e.opcode = [0xcf]

    case .sysret:
        try asmCount(inst, 0)
        if suffix == 8 { e.w = true }
        e.opcode = [0x0f, 0x07]

    case .setcc(let cc):
        try asmCount(inst, 1)
        if let r = ops[0].reg, r.size != 1 { throw AsmError("setcc needs an 8-bit register") }
        e.opcode = [0x0f, 0x90 + cc]
        try e.rm(0, ops[0])

    case .cmovcc(let cc):
        try asmCount(inst, 2)
        let r = try asmNeedReg(ops[1])
        let size = try asmOpSize(suffix, ops)
        if size == 1 { throw AsmError("cmov can't be 8-bit") }
        e.size(size)
        e.opcode = [0x0f, 0x40 + cc]
        try e.rm(e.regField(r), ops[0])

    case .fixed(let bytes):
        if !ops.isEmpty { throw AsmError("\(inst.mnemonic) takes no operands") }
        return .bytes(inst.prefixes + bytes, [])

    case .memGroup(let opc, let d, let rexW):
        try asmCount(inst, 1)
        guard ops[0].isMem else { throw AsmError("\(inst.mnemonic) needs a memory operand") }
        e.w = rexW
        e.opcode = opc
        try e.rm(d, ops[0])

    case .rmGroup(let opc, let d):
        try asmCount(inst, 1)
        if let r = ops[0].reg {
            guard r.isGPR && r.size >= 2 else { throw AsmError("bad register for \(inst.mnemonic)") }
            if r.size == 8 { e.w = true }
            if r.size == 2 && (opc[1] == 0xc7 || (d != 3 && d != 2 && d != 6)) { e.opsize = true }
        } else if opc[1] == 0xc7 { throw AsmError("\(inst.mnemonic) needs a register") }
        e.opcode = opc
        try e.rm(d, ops[0])

    case .fnstsw:
        try asmCount(inst, 1)
        if let r = ops[0].reg {
            guard r.kind == .gpr16 && r.num == 0 else { throw AsmError("fnstsw needs %ax or memory") }
            return .bytes(inst.prefixes + [0xdf, 0xe0], [])
        }
        e.opcode = [0xdd]
        try e.rm(7, ops[0])

    case .string(let opc):
        if !ops.isEmpty { throw AsmError("string instructions take no operands here") }
        guard let size = suffix else { throw AsmError("string instruction needs a size suffix") }
        e.size(size)
        e.opcode = [size == 1 ? opc : opc + 1]

    case .prefix(let p):
        if !ops.isEmpty { throw AsmError("prefix takes no operands") }
        return .bytes(inst.prefixes + [p], [])

    case .int:
        try asmCount(inst, 1)
        guard case .imm(let v) = ops[0] else { throw AsmError("int takes $imm8") }
        e.opcode = [0xcd]; try e.imm(v, size: 1)

    case .inPort, .outPort:
        try asmCount(inst, 2)
        let isIn: Bool
        if case .inPort = op { isIn = true } else { isIn = false }
        let port = isIn ? ops[0] : ops[1]
        guard let acc = (isIn ? ops[1] : ops[0]).reg, acc.isGPR, acc.num == 0, acc.size <= 4, acc.kind != .gpr8h else {
            throw AsmError("in/out need %al, %ax or %eax")
        }
        if let s = suffix, s != acc.size { throw AsmError("operand size mismatch") }
        e.size(acc.size)
        let wide: UInt8 = acc.size == 1 ? 0 : 1
        if case .imm(let v) = port {
            e.opcode = [(isIn ? 0xe4 : 0xe6) + wide]; try e.imm(v, size: 1)
        } else if let d = port.reg, d.kind == .gpr16, d.num == 2 {
            e.opcode = [(isIn ? 0xec : 0xee) + wide]
        } else { throw AsmError("port must be $imm8 or %dx") }

    case .nopRM:
        if ops.isEmpty { return .bytes(inst.prefixes + [0x90], []) }
        try asmCount(inst, 1)
        let size = try asmOpSize(suffix, ops)
        if size == 1 { throw AsmError("nop can't be 8-bit") }
        e.size(size)
        e.opcode = [0x0f, 0x1f]
        try e.rm(0, ops[0])

    case .sse(let pfx, let load, let store):
        try asmCount(inst, 2)
        e.mandatory = pfx
        if let d = ops[1].reg, d.kind == .xmm {
            if let s = ops[0].reg, s.kind != .xmm { throw AsmError("expected an %xmm register or memory") }
            if case .imm = ops[0] { throw AsmError("bad operands") }
            e.opcode = [0x0f, load]; try e.rm(d.num, ops[0])
        } else if store != 0, ops[1].isMem {
            let s = try asmNeedXmm(ops[0])
            e.opcode = [0x0f, store]; try e.rm(s.num, ops[1])
        } else { throw AsmError("bad operands for \(inst.mnemonic)") }

    case .sseRound(let opc):
        try asmCount(inst, 3)
        guard case .imm(let v) = ops[0] else { throw AsmError("\(inst.mnemonic) takes $imm8 first") }
        let d = try asmNeedXmm(ops[2])
        if let r = ops[1].reg, r.kind != .xmm { throw AsmError("expected an %xmm register or memory") }
        e.mandatory = 0x66
        e.opcode = [0x0f, 0x3a, opc]
        try e.rm(d.num, ops[1])
        try e.imm(v, size: 1)

    case .cvtToXmm(let pfx):
        try asmCount(inst, 2)
        let d = try asmNeedXmm(ops[1])
        var size = suffix ?? 0
        if let s = ops[0].reg {
            guard s.kind == .gpr32 || s.kind == .gpr64 else { throw AsmError("expected a 32- or 64-bit register") }
            if size != 0 && size != s.size { throw AsmError("operand size mismatch") }
            size = s.size
        }
        if size == 0 { size = 4 }
        if size == 8 { e.w = true }
        e.mandatory = pfx
        e.opcode = [0x0f, 0x2a]
        try e.rm(d.num, ops[0])

    case .cvtToGPR(let pfx, let opc):
        try asmCount(inst, 2)
        let d = try asmNeedReg(ops[1])
        guard d.kind == .gpr32 || d.kind == .gpr64 else { throw AsmError("expected a 32- or 64-bit register") }
        if let s = ops[0].reg, s.kind != .xmm { throw AsmError("expected an %xmm register or memory") }
        if d.kind == .gpr64 { e.w = true }
        e.mandatory = pfx
        e.opcode = [0x0f, opc]
        try e.rm(e.regField(d), ops[0])
    }
    return try e.finish()
}

private func asmEncodeMov(_ e: inout AsmBuilder, _ inst: AsmInst, _ suffix: Int?) throws(AsmError) -> AsmEncoded {
    let ops = inst.ops
    let s = ops[0], d = ops[1]
    // Segment, control and debug registers.
    if let sr = s.reg, sr.kind == .seg {
        if let dr = d.reg {
            guard dr.isGPR && dr.size >= 2 else { throw AsmError("bad destination for a segment register") }
            if dr.size == 2 { e.opsize = true }
            if dr.size == 8 { e.w = true }
        }
        e.opcode = [0x8c]; try e.rm(sr.num, d)
        return try e.finish()
    }
    if let dr = d.reg, dr.kind == .seg {
        if let sr = s.reg {
            guard sr.isGPR && sr.size >= 2 else { throw AsmError("bad source for a segment register") }
            if sr.size == 8 { e.w = true }
        }
        if case .imm = s { throw AsmError("can't load a segment register with an immediate") }
        e.opcode = [0x8e]; try e.rm(dr.num, s)
        return try e.finish()
    }
    if let sr = s.reg, sr.kind == .cr || sr.kind == .dr {
        guard let dr = d.reg, dr.kind == .gpr64 else { throw AsmError("control registers move to 64-bit registers") }
        e.opcode = [0x0f, sr.kind == .cr ? 0x20 : 0x21]; e.rmReg(sr.num, dr)
        return try e.finish()
    }
    if let dr = d.reg, dr.kind == .cr || dr.kind == .dr {
        guard let sr = s.reg, sr.kind == .gpr64 else { throw AsmError("control registers load from 64-bit registers") }
        e.opcode = [0x0f, dr.kind == .cr ? 0x22 : 0x23]; e.rmReg(dr.num, sr)
        return try e.finish()
    }
    let size = try asmOpSize(suffix, ops)
    switch (s, d) {
    case (.imm(let v), .reg(let r)):
        guard r.isGPR else { throw AsmError("bad destination") }
        e.note(r)
        if r.num >= 8 { e.b = true }
        switch size {
        case 1: e.opcode = [0xb0 + (r.num & 7)]; try e.imm(v, size: 1)
        case 2: e.opsize = true; e.opcode = [0xb8 + (r.num & 7)]; try e.imm(v, size: 2)
        case 4: e.opcode = [0xb8 + (r.num & 7)]; try e.imm(v, size: 4)
        default:
            e.w = true
            if let c = v.constant, c < -0x8000_0000 || c > 0x7fff_ffff {
                e.opcode = [0xb8 + (r.num & 7)]; try e.imm(v, size: 8)
            } else {
                e.b = false
                e.opcode = [0xc7]; e.rmReg(0, r); try e.imm(v, size: 4, kind4: .abs32s)
            }
        }
    case (.imm(let v), .mem):
        e.size(size)
        e.opcode = [size == 1 ? 0xc6 : 0xc7]
        try e.rm(0, d)
        try e.imm(v, size: min(size, 4), kind4: size == 8 ? .abs32s : .abs32)
    case (.reg(let r), _):
        guard r.isGPR else { throw AsmError("bad source register") }
        e.size(size)
        e.opcode = [size == 1 ? 0x88 : 0x89]
        try e.rm(e.regField(r), d)
    case (.mem, .reg(let r)):
        guard r.isGPR else { throw AsmError("bad destination register") }
        e.size(size)
        e.opcode = [size == 1 ? 0x8a : 0x8b]
        try e.rm(e.regField(r), s)
    default: throw AsmError("bad operands for mov")
    }
    return try e.finish()
}
