// lib/wld: an x86-64 instruction-length decoder, for the entry-point SSE
// check (SELF_HOST_ROADMAP SH3). The kernel's entry points run before SSE
// is enabled, so no instruction in them may touch an XMM/YMM/ZMM register.
// build.sh used to grep llvm-objdump's disassembly for %xmm/%ymm; wld walks
// the instructions itself.
//
//   wldX86Length(code, at) -> WLDX86Insn?      nil: not decodable
//   wldFindSIMD(code) -> WLDSIMDScan            first SIMD instruction, or none
//
// "SIMD" here is conservative: SSE/SSE2+ (0F 10-17, 28-2F, 50-7F, C2,
// C4-C6, D0-FF, 0F 38 (but movbe/crc32), 0F 3A), MMX, VEX, EVEX and XOP.
// fxsave/ldmxcsr and the fences (0F AE) are not: they name no vector
// register.

struct WLDX86Insn {
    var length: Int
    var simd: Bool
}

enum WLDSIMDScan: Equatable {
    case clean
    case simd(offset: Int)
    case undecodable(offset: Int)
}

/// Operand-size immediate kinds.
private enum WLDImm { case none, b, w, z, v, wb }

private func wldModRMLength(_ c: [UInt8], _ at: Int) -> Int? {
    guard at < c.count else { return nil }
    let m = c[at]
    let mod = m >> 6, rm = m & 7
    if mod == 3 { return 1 }
    var n = 1
    if rm == 4 {
        guard at + 1 < c.count else { return nil }
        let sib = c[at + 1]
        n += 1
        if mod == 0 && sib & 7 == 5 { n += 4 }
    } else if mod == 0 && rm == 5 {
        n += 4
    }
    if mod == 1 { n += 1 } else if mod == 2 { n += 4 }
    return n
}

/// Decode the instruction at `at`; nil if it runs past the end or is not
/// valid in 64-bit mode.
func wldX86Length(_ c: [UInt8], _ start: Int) -> WLDX86Insn? {
    var i = start
    var opsize16 = false
    var addr32 = false
    var rexW = false
    var prefixes = 0
    // Legacy prefixes.
    while i < c.count {
        let p = c[i]
        if p == 0x66 { opsize16 = true }
        else if p == 0x67 { addr32 = true }
        else if p == 0xf2 || p == 0xf3 {}
        else if p == 0xf0 || p == 0x2e || p == 0x36 || p == 0x3e || p == 0x26 || p == 0x64 || p == 0x65 {}
        else { break }
        i += 1
        prefixes += 1
        if prefixes > 14 { return nil }
    }
    // REX.
    if i < c.count && c[i] & 0xf0 == 0x40 {
        rexW = c[i] & 8 != 0
        i += 1
    }
    guard i < c.count else { return nil }
    let op = c[i]
    i += 1
    var hasModRM = false
    var imm = WLDImm.none
    var simd = false
    switch op {
    case 0x0f:
        guard i < c.count else { return nil }
        let op2 = c[i]
        i += 1
        switch op2 {
        case 0x38:
            guard i < c.count else { return nil }
            let op3 = c[i]
            i += 1
            hasModRM = true
            simd = !(op3 == 0xf0 || op3 == 0xf1)
        case 0x3a:
            guard i < c.count else { return nil }
            i += 1
            hasModRM = true
            imm = .b
            simd = true
        case 0x05, 0x06, 0x07, 0x08, 0x09, 0x0b, 0x0e, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x37,
             0xa0, 0xa1, 0xa2, 0xa8, 0xa9, 0xaa, 0x77:
            simd = op2 == 0x77
        case 0x0f: hasModRM = true; imm = .b; simd = true      // 3DNow!
        case 0x00, 0x01, 0x02, 0x03, 0x0d, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f,
             0x20, 0x21, 0x22, 0x23, 0x78, 0x79,
             0xa3, 0xa5, 0xab, 0xad, 0xae, 0xaf, 0xb0, 0xb1, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7,
             0xb8, 0xb9, 0xbb, 0xbc, 0xbd, 0xbe, 0xbf, 0xc0, 0xc1, 0xc3, 0xc7, 0xff:
            hasModRM = true
        case 0x40...0x4f, 0x90...0x9f: hasModRM = true
        case 0x80...0x8f: imm = .z                              // jcc rel32
        case 0xa4, 0xac, 0xba: hasModRM = true; imm = .b
        case 0xc8...0xcf: break                                 // bswap
        case 0x10...0x17, 0x28...0x2f, 0x50...0x6f, 0x74...0x76, 0x7c...0x7f, 0xd0...0xfe:
            hasModRM = true; simd = true
        case 0x70...0x73, 0xc2, 0xc4, 0xc5, 0xc6:
            hasModRM = true; imm = .b; simd = true
        default:
            return nil
        }
    case 0xc4, 0xc5, 0x62:
        // VEX / EVEX: vector (or BMI) instructions. Not decoded further.
        return WLDX86Insn(length: i - start, simd: true)
    case 0x8f:
        guard i < c.count else { return nil }
        if c[i] & 0x38 != 0 { return WLDX86Insn(length: i - start, simd: true) }   // XOP
        hasModRM = true
    case 0x00...0x03, 0x08...0x0b, 0x10...0x13, 0x18...0x1b, 0x20...0x23, 0x28...0x2b,
         0x30...0x33, 0x38...0x3b, 0x63, 0x84...0x8e, 0xd0...0xd3, 0xd8...0xdf, 0xfe, 0xff:
        hasModRM = true
    case 0x04, 0x0c, 0x14, 0x1c, 0x24, 0x2c, 0x34, 0x3c, 0x6a, 0x70...0x7f, 0xa8, 0xb0...0xb7,
         0xcd, 0xe0...0xe7, 0xeb:
        imm = .b
    case 0x05, 0x0d, 0x15, 0x1d, 0x25, 0x2d, 0x35, 0x3d, 0x68, 0xa9, 0xe8, 0xe9:
        imm = .z
    case 0x50...0x5f, 0x6c...0x6f, 0x90...0x99, 0x9b...0x9f, 0xa4...0xa7, 0xaa...0xaf, 0xc3, 0xc9,
         0xcb, 0xcc, 0xcf, 0xd7, 0xec...0xef, 0xf1, 0xf4, 0xf5, 0xf8...0xfd:
        break
    case 0x69: hasModRM = true; imm = .z
    case 0x6b, 0x80, 0x83, 0xc0, 0xc1, 0xc6: hasModRM = true; imm = .b
    case 0x81, 0xc7: hasModRM = true; imm = .z
    case 0xb8...0xbf: imm = .v
    case 0xc2, 0xca: imm = .w
    case 0xc8: imm = .wb
    case 0xa0...0xa3:
        // moffs: 8 bytes (4 with 67).
        i += addr32 ? 4 : 8
        guard i <= c.count else { return nil }
        return WLDX86Insn(length: i - start, simd: false)
    case 0xf6, 0xf7:
        hasModRM = true
        guard i < c.count else { return nil }
        if (c[i] >> 3) & 7 < 2 { imm = op == 0xf6 ? .b : .z }
    default:
        return nil   // 06, 07, 0E, 16, 17, 1E, 1F, 27, 2F, 37, 3F, 60-62, 82, 9A, C4/C5 handled, CE, D4-D6, EA
    }
    if hasModRM {
        guard let n = wldModRMLength(c, i) else { return nil }
        i += n
    }
    switch imm {
    case .none: break
    case .b: i += 1
    case .w: i += 2
    case .z: i += opsize16 && op != 0xe8 && op != 0xe9 && op != 0x0f ? 2 : 4
    case .v: i += rexW ? 8 : (opsize16 ? 2 : 4)
    case .wb: i += 3
    }
    guard i <= c.count else { return nil }
    return WLDX86Insn(length: i - start, simd: simd)
}

/// Walk `code` from its start: the first SIMD instruction, the first byte
/// that does not decode, or clean.
func wldFindSIMD(_ code: [UInt8]) -> WLDSIMDScan {
    var at = 0
    while at < code.count {
        guard let insn = wldX86Length(code, at), insn.length > 0 else { return .undecodable(offset: at) }
        if insn.simd { return .simd(offset: at) }
        at += insn.length
    }
    return .clean
}
