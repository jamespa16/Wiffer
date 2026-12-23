// lib/codegen: registers, calling conventions and signatures.
//
// Registers are numbered 0...15 (rax rcx rdx rbx rsp rbp rsi rdi r8...r15)
// and 16...31 (xmm0...xmm15); a set of them is a UInt32.
//
// # The internal convention (CgConv.swallow)
//
//   integer arguments   rdi rsi rdx rcx r8 r9 rax r10
//   float arguments     xmm0...xmm7
//   self / context      r13, and the callee gives it back unchanged
//   the rest            the stack, 8 bytes each (v128: 16, aligned)
//   integer results     rax rdx rcx rsi rdi r8 r9
//   float results       xmm0...xmm7
//   threw               the carry flag, set if the callee threw
//   callee-saved        rbx rbp r12 r13 r14 r15 (as SysV)
//
// - A typed throw needs no register: the error's scalars use the same
//   result registers as the normal results (the lowering makes one result
//   list that fits both), `call; jc` is the whole test, and `test; ret` or
//   `stc; ret` the whole cost in the callee.
// - self in a callee-saved register survives the call, so a run of method
//   calls on one object moves it once. The same register carries a
//   closure's context, so a thin function can be called as a thick one: it
//   ignores r13, and the other arguments are where it expects them.
// - More results than fit are the lowering's to return through memory (a
//   pointer argument); signature() refuses them.
// - A coroutine (yield_once) returns its yields like results, plus the
//   resume address in r10 and its frame pointer in r11, and leaves its
//   frame on the stack below the caller's. end/abort call the resume
//   address with r11 = the frame pointer and eax = 1 to unwind; that call
//   returns with the frame gone. No heap, no size to agree on, and it works
//   through a function pointer. Callers and callees of coroutines have rbp
//   frames, because rsp moves.
//
// # The C convention (CgConv.c)
//
// SysV: rdi rsi rdx rcx r8 r9, xmm0...7, results rax rdx and xmm0 xmm1.
// Narrow integer arguments are extended to 32 bits by the caller, as clang
// expects. cgClassifyC splits a struct into registers or says "memory":
// then pass its address with `byval`, or return through a pointer first
// argument that is also the result.

enum CgReg {
    static let rax = 0, rcx = 1, rdx = 2, rbx = 3, rsp = 4, rbp = 5, rsi = 6, rdi = 7
    static let r8 = 8, r9 = 9, r10 = 10, r11 = 11, r12 = 12, r13 = 13, r14 = 14, r15 = 15
    static let xmm0 = 16

    static let calleeSaved: UInt32 = 1 << 3 | 1 << 5 | 1 << 12 | 1 << 13 | 1 << 14 | 1 << 15
    static let allGPR: UInt32 = 0xffff & ~(1 << 4)
    static let allXMM: UInt32 = 0xffff_0000
    static let callerSaved: UInt32 = (allGPR & ~calleeSaved) | allXMM

    static func name(_ r: Int) -> String {
        if r >= 16 { return "xmm\(r - 16)" }
        switch r {
        case 0: return "rax"
        case 1: return "rcx"
        case 2: return "rdx"
        case 3: return "rbx"
        case 4: return "rsp"
        case 5: return "rbp"
        case 6: return "rsi"
        case 7: return "rdi"
        default: return "r\(r)"
        }
    }
}

enum CgConv: UInt8 { case swallow, c }

struct CgParam {
    enum Kind: UInt8 { case plain, selfContext, byval }
    var type: CgType
    var kind: Kind = .plain
    /// C convention: sign- rather than zero-extend a narrow integer.
    var signed = false
    /// byval: the struct's size and alignment (type is i64, its address).
    var size: Int32 = 0, align: Int32 = 8

    init(_ type: CgType, _ kind: Kind = .plain, signed: Bool = false) {
        self.type = type; self.kind = kind; self.signed = signed
    }
    static func byval(size: Int, align: Int) -> CgParam {
        var p = CgParam(.i64, .byval)
        p.size = Int32(size); p.align = Int32(max(8, align))
        return p
    }
}

/// Where an argument or result travels: a register, or a stack offset.
struct CgArgLoc {
    var reg: Int8          // -1: the stack
    var offset: Int32 = 0
}

final class CgSignature {
    let conv: CgConv
    let params: [CgParam]
    let results: [CgType]
    let canThrow: Bool
    /// What a coroutine yields is in `results`; it returns nothing.
    let isCoroutine: Bool
    private(set) var argLocs: [CgArgLoc] = []
    private(set) var resultLocs: [CgArgLoc] = []
    /// Bytes of stack arguments, a multiple of 16.
    private(set) var stackBytes: Int32 = 0
    /// False if the results don't fit the result registers.
    private(set) var valid = true

    static let intArgs: [Int8] = [7, 6, 2, 1, 8, 9, 0, 10]
    static let intResults: [Int8] = [0, 2, 1, 6, 7, 8, 9]

    init(_ conv: CgConv, _ params: [CgParam], _ results: [CgType], canThrow: Bool = false, isCoroutine: Bool = false) {
        self.conv = conv; self.params = params; self.results = results
        self.canThrow = canThrow; self.isCoroutine = isCoroutine
        let maxInt = conv == .c ? 6 : 8, maxIntResult = conv == .c ? 2 : 7, maxFloatResult = conv == .c ? 2 : 8
        if conv == .c && (canThrow || isCoroutine) { valid = false }
        if canThrow && isCoroutine { valid = false }
        var ni = 0, nf = 0, stack: Int32 = 0, selfUsed = false
        for p in params {
            if p.kind == .byval {
                if conv != .c || p.type != .i64 { valid = false }
                let a = max(8, p.align)
                stack = (stack + a - 1) & ~(a - 1)
                argLocs.append(CgArgLoc(reg: -1, offset: stack))
                stack += (p.size + 7) & ~7
            } else if p.kind == .selfContext {
                if conv == .c || p.type.isSSE || selfUsed { valid = false }
                selfUsed = true
                argLocs.append(CgArgLoc(reg: 13))
            } else if p.type.isSSE && nf < 8 {
                argLocs.append(CgArgLoc(reg: Int8(16 + nf))); nf += 1
            } else if !p.type.isSSE && ni < maxInt {
                argLocs.append(CgArgLoc(reg: CgSignature.intArgs[ni])); ni += 1
            } else {
                if p.type == .v128 { stack = (stack + 15) & ~15 }
                argLocs.append(CgArgLoc(reg: -1, offset: stack))
                stack += p.type == .v128 ? 16 : 8
            }
            if p.type == .void { valid = false }
        }
        stackBytes = (stack + 15) & ~15
        ni = 0; nf = 0
        for t in results {
            if t.isSSE {
                if nf >= maxFloatResult { valid = false; continue }
                resultLocs.append(CgArgLoc(reg: Int8(16 + nf))); nf += 1
            } else {
                if ni >= maxIntResult || t == .void { valid = false; continue }
                resultLocs.append(CgArgLoc(reg: CgSignature.intResults[ni])); ni += 1
            }
        }
    }

    /// Whether these results can be returned directly.
    static func fits(_ results: [CgType], _ conv: CgConv = .swallow) -> Bool {
        CgSignature(conv, [], results).valid
    }
}

/// One register's worth of a C struct.
struct CgCPiece: Equatable {
    var offset: Int
    var size: Int        // 1...8; sizes that aren't a type's need a copy through a slot
    var isFloat: Bool
    /// The type to load and pass, if `size` is a whole one.
    var type: CgType? {
        if isFloat { return size <= 4 ? .f32 : .f64 }
        switch size {
        case 1: return .i8
        case 2: return .i16
        case 4: return .i32
        case 8: return .i64
        default: return nil
        }
    }
}

/// SysV classification of a struct from its scalar leaves (offset, type).
/// Nil: it goes in memory (over 16 bytes, or a misaligned field).
func cgClassifyC(_ fields: [(Int, CgType)], size: Int) -> [CgCPiece]? {
    if size == 0 { return [] }
    if size > 16 { return nil }
    var isInt = [false, false], isFloat = [false, false]
    for (off, t) in fields {
        let n = t.size
        guard n > 0, n <= 8, off >= 0, off + n <= size, off % n == 0 else { return nil }
        if t.isFloat { isFloat[off / 8] = true } else { isInt[off / 8] = true }
    }
    var out = [CgCPiece(offset: 0, size: min(size, 8), isFloat: isFloat[0] && !isInt[0])]
    if size > 8 { out.append(CgCPiece(offset: 8, size: size - 8, isFloat: isFloat[1] && !isInt[1])) }
    return out
}
