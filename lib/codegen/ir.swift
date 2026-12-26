// lib/codegen: Swallow's back end, below SIL (SELF_HOST_ROADMAP.md SH6).
//
//   module.swift    CgModule: symbols, signatures, static data, the object
//   ir.swift        CgFunction: one function in the machine-level IR, and
//                   its builder
//   expand.swift    builder operations made of several: 128-bit integers,
//                   division by constants, memory copies, some conversions
//   builtins.swift  Swift's Builtin operations, by name, as IR
//   abi.swift       registers and calling conventions
//   verify.swift    cgVerify checks a function; cgDump prints it
//   select.swift    IR -> x86-64 instructions on virtual registers (mir.swift)
//   regalloc.swift  linear scan (cfg.swift: block order and loops);
//                   checker.swift checks its result
//   cgemit.swift    moves (moves.swift), frames, bytes (lib/asm's AsmEmitter)
//
// # The IR
//
// A function is a list of blocks in SSA form. Blocks take parameters, as SIL
// blocks do; there are no phis. Every instruction is 40 bytes in one flat
// array, and its results are consecutive value numbers. Values have one of
// these types:
//
//   i1                 0 or 1. Always exactly that, in the low 8 bits.
//   i8 i16 i32 i64     integers; pointers are i64. Bits above the width are
//                      unspecified, in registers and in calls.
//   f32 f64            scalar floats
//   v128               16 raw bytes (moves, zero, and/or/xor)
//
// Aggregates don't exist: the lowering explodes them into scalars or keeps
// them in memory. Widths such as Int5, Int14 and Int24 live zero-extended in
// the next bigger type. Float16 is an i16, converted by calls. A 128-bit
// integer is a pair of i64, low half first (add128 and the CgWide helpers).
//
// Instructions of a block are contiguous: start(block), append, end with one
// terminator. Blocks may be created at any time and started in any order. A
// value may be used wherever its definition dominates.
//
// Semantics: arithmetic wraps. Shift counts are taken modulo the width for
// i32/i64 and must be below it for i8/i16. Division traps in hardware on a
// zero divisor or overflow (SIL has its own checks first). ctlz/cttz of 0 is
// the width. fptosi/fptoui out of range is unspecified. Memory accesses may
// be unaligned, except atomics. Loads and stores are not moved across stores,
// calls, atomics, barriers or machine operations; `volatile` ones are done
// exactly once at exactly that width. A load whose result is unused goes away
// unless it is volatile.

typealias CgVec = AsmVec

enum CgType: UInt8 {
    case void, i1, i8, i16, i32, i64, f32, f64, v128

    var size: Int {
        switch self {
        case .void: return 0
        case .i1, .i8: return 1
        case .i16: return 2
        case .i32, .f32: return 4
        case .i64, .f64: return 8
        case .v128: return 16
        }
    }
    @inline(__always) var bits: Int { self == .i1 ? 1 : size * 8 }
    @inline(__always) var isInt: Bool { rawValue >= CgType.i1.rawValue && rawValue <= CgType.i64.rawValue }
    @inline(__always) var isFloat: Bool { self == .f32 || self == .f64 }
    /// Lives in an %xmm register.
    @inline(__always) var isSSE: Bool { rawValue >= CgType.f32.rawValue }
    var name: String {
        switch self {
        case .void: return "void"
        case .i1: return "i1"
        case .i8: return "i8"
        case .i16: return "i16"
        case .i32: return "i32"
        case .i64: return "i64"
        case .f32: return "f32"
        case .f64: return "f64"
        case .v128: return "v128"
        }
    }
}

enum CgOp: UInt8 {
    // Constants: rematerialised wherever they are needed, never spilled.
    case iconst      // imm
    case fconst      // imm: the bits
    case vzero
    case symaddr     // sym + imm, %rip-relative (32-bit imm)
    case symabs      // sym + imm as a 64-bit absolute value (any imm: tagged and aliased addresses)
    case slotaddr    // the address of stack slot a, + imm
    // Integers, (a, b) -> r
    case add, sub, mul, and, or, xor, shl, lshr, ashr
    case sdiv, udiv, srem, urem
    case umulhi, smulhi
    case rotl
    case fshl, fshr  // (hi, lo, count): the high (low) half of hi:lo shifted left (right) by count mod width
    // (a, b) -> (r, overflow i1)
    case saddo, uaddo, ssubo, usubo, smulo, umulo
    // (lo, hi, lo, hi) -> (lo, hi [, overflow])
    case add128, sub128, uadd128o, usub128o, sadd128o, ssub128o
    case umulwide, smulwide   // (a, b) -> (lo, hi)
    case udivwide    // (lo, hi, d) -> (quotient, remainder); hi < d, or it traps
    // Unary
    case neg, not, bswap, ctlz, cttz, ctpop
    // Conversions; `aux` is the source type
    case zext, sext, trunc, bitcast, sitofp, uitofp, fptosi, fptoui, fpext, fptrunc
    // Comparisons -> i1; type is the operands' type, aux the condition
    case icmp, fcmp
    case select      // (cond, a, b): cond ? a : b
    // Floats
    case fadd, fsub, fmul, fdiv, fneg, fabs, fsqrt, fcopysign
    case fround      // aux 0 even, 1 floor, 2 ceil, 3 trunc; needs CgFeatures.sse41
    // Memory. Addresses are i64
    case load        // [a + imm]
    case store       // [a + imm] = b
    case fill        // [a...] = c values of the type, one after the other (c has no sign). b is an i64: the value, repeated
    case lea         // a + b * aux + imm (aux 1, 2, 4, 8; b may be -1)
    // Atomics; aux is the order
    case atomicload, atomicstore
    case atomicrmw   // [a] op= b -> old; imm is the CgRMW
    case cmpxchg     // (addr a, expected b, new c) -> (old, success i1)
    case fence       // aux: order; seqcst is an mfence
    case barrier     // compiler only: no memory access moves across it
    // Stack
    case alloca      // a: size (multiple of 16) -> pointer; imm: alignment
    case stacksave, stackrestore
    // Calls: b signature, sym callee (or a: address), arguments in the pool
    case call, callind
    case cobegin, cobeginind   // -> yields..., token0, token1
    case coend       // (token0 a, token1 b), imm: 1 to unwind; c the signature
    case machine     // aux: CgMachine; operands a, b, c
    case trapif      // traps if a
    // Terminators
    case jump        // pool: [block, n, args...]
    case br          // a ? first : second; pool: two of the above
    case switch_     // a; pool: [default, count, blocks...]; cases at imm in the 64-bit pool. No arguments
    case ret         // pool args
    case yield       // pool args; b resume block, c unwind block
    case tailcall, tailcallind
    case trap        // ud2: also what `unreachable` becomes

    var isTerminator: Bool { rawValue >= CgOp.jump.rawValue }
}

/// Integer conditions, numbered as x86 condition codes.
enum CgCC: UInt8 {
    case ult = 2, uge = 3, eq = 4, ne = 5, ule = 6, ugt = 7, slt = 12, sge = 13, sle = 14, sgt = 15
    var inverted: CgCC { CgCC(rawValue: rawValue ^ 1)! }
    /// The same for operands that aren't negative.
    var unsigned: CgCC {
        switch self {
        case .slt: return .ult
        case .sge: return .uge
        case .sle: return .ule
        case .sgt: return .ugt
        default: return self
        }
    }
    /// The condition for swapped operands.
    var swapped: CgCC {
        switch self {
        case .eq, .ne: return self
        case .ult: return .ugt
        case .ugt: return .ult
        case .ule: return .uge
        case .uge: return .ule
        case .slt: return .sgt
        case .sgt: return .slt
        case .sle: return .sge
        case .sge: return .sle
        }
    }
    var name: String {
        switch self {
        case .eq: return "eq"
        case .ne: return "ne"
        case .ult: return "ult"
        case .ugt: return "ugt"
        case .ule: return "ule"
        case .uge: return "uge"
        case .slt: return "slt"
        case .sgt: return "sgt"
        case .sle: return "sle"
        case .sge: return "sge"
        }
    }
}

/// LLVM's float conditions: o = false if either is NaN, u = true.
enum CgFCC: UInt8 {
    case oeq, ogt, oge, olt, ole, one, ord, uno, ueq, ugt, uge, ult, ule, une
}

enum CgOrder: UInt8 { case monotonic, acquire, release, acqrel, seqcst }
enum CgRMW: UInt8 { case add, sub, and, or, xor, xchg, nand, smax, smin, umax, umin }

/// The `Machine` namespace's operations (machine.swift, bridge.h): each is
/// the instructions named, in order, with nothing moved across it.
enum CgMachine: UInt8 {
    case outb, outw, outl              // (port i16, value)
    case inb, inw, inl                 // (port i16) -> value
    case sti, cli, hlt, stihlt, pause, wbinvd, fninit, stac, clac, mfence, swapgs
    case invlpg                        // (address)
    case lidt, lgdt, sidt, sgdt        // (address of the 10-byte operand)
    case ltr, loadss                   // (i16)
    case readtr, readcs, readss        // -> i16
    case readcr0, readcr2, readcr3, readcr4   // -> i64
    case writecr0, writecr3, writecr4  // (i64)
    case readflags                     // -> i64
    case readmxcsr                     // -> i32
    case writemxcsr                    // (i32)
    case rdtsc                         // -> i64
    case rdmsr                         // (i32) -> i64
    case wrmsr                         // (i32, i64)
    case readgs                        // imm: offset -> i64
    case cpuid                         // (leaf i32, subleaf i32) -> 4 x i32 (eax ebx ecx edx)
    case rdrand, rdseed                // -> (i64, success i1)
    case switchstack                   // (top i64, function i64, argument i64): never returns; follow with trap
    case syscall                       // (number, a1...a6 through the pool) -> i64: x86_64-linux-raw and libwiffer

    struct Shape { var params: [CgType]; var results: [CgType] }
    var shape: Shape {
        switch self {
        case .outb: return Shape(params: [.i16, .i8], results: [])
        case .outw: return Shape(params: [.i16, .i16], results: [])
        case .outl: return Shape(params: [.i16, .i32], results: [])
        case .inb: return Shape(params: [.i16], results: [.i8])
        case .inw: return Shape(params: [.i16], results: [.i16])
        case .inl: return Shape(params: [.i16], results: [.i32])
        case .sti, .cli, .hlt, .stihlt, .pause, .wbinvd, .fninit, .stac, .clac, .mfence, .swapgs:
            return Shape(params: [], results: [])
        case .invlpg, .lidt, .lgdt, .sidt, .sgdt, .writecr0, .writecr3, .writecr4: return Shape(params: [.i64], results: [])
        case .ltr, .loadss: return Shape(params: [.i16], results: [])
        case .readtr, .readcs, .readss: return Shape(params: [], results: [.i16])
        case .readcr0, .readcr2, .readcr3, .readcr4, .readflags, .rdtsc, .readgs: return Shape(params: [], results: [.i64])
        case .readmxcsr: return Shape(params: [], results: [.i32])
        case .writemxcsr: return Shape(params: [.i32], results: [])
        case .rdmsr: return Shape(params: [.i32], results: [.i64])
        case .wrmsr: return Shape(params: [.i32, .i64], results: [])
        case .cpuid: return Shape(params: [.i32, .i32], results: [.i32, .i32, .i32, .i32])
        case .rdrand, .rdseed: return Shape(params: [], results: [.i64, .i1])
        case .switchstack: return Shape(params: [.i64, .i64, .i64], results: [])
        case .syscall: return Shape(params: [.i64, .i64, .i64, .i64, .i64, .i64, .i64], results: [.i64])
        }
    }
}

struct CgInst {
    var op: CgOp
    var type: CgType
    var aux: UInt8 = 0
    var volatile = false
    var resultCount: UInt8 = 0
    /// Value operands; -1 none. Calls and terminators: see CgOp.
    var a: Int32 = -1, b: Int32 = -1, c: Int32 = -1, d: Int32 = -1
    /// First result value.
    var result: Int32 = -1
    var sym: Int32 = -1
    var imm: Int64 = 0
    /// Range in CgFunction.pool.
    var poolStart: Int32 = 0, poolCount: Int32 = 0
}

struct CgBlock {
    var first: Int32 = -1
    var count: Int32 = 0
    var paramStart: Int32 = 0     // value numbers, consecutive
    var paramCount: Int32 = 0
    var cold = false              // error paths: laid out after everything else
}

struct CgSlot {
    var size: Int32, align: Int32
    /// It may share its memory (slots.swift).
    var temporary = false
}

struct CgValue {
    var type: CgType
    /// Defining instruction, or -1 - block for a parameter.
    var def: Int32
}

typealias CgBlockID = Int32

/// One function: storage and builder. Reuse it with reset(): nothing is
/// freed between functions.
final class CgFunction {
    unowned(unsafe) let module: CgModule
    private(set) var symbol: Int32 = -1
    private(set) var sig: Int32 = -1

    let insts: CgVec<CgInst>
    let blocks: CgVec<CgBlock>
    let values: CgVec<CgValue>
    let pool: CgVec<Int32>
    let cases = CgVec<Int64>()
    let slots = CgVec<CgSlot>(capacity: 4)

    /// No %xmm register anywhere (code that runs before SSE is on), and no
    /// jump tables, so that wld's SIMD check can walk the function.
    var noSSE = false
    /// Where to put it; nil: .text.<name>.
    var section: String? = nil
    var align = 16
    /// @used: --gc-sections keeps it.
    var retain = false
    /// For a `.swallow` function that doesn't throw: return with carry clear all the same,
    /// so that its address can be used as that of one that does.
    var clearsCarry = false
    /// The inliner leaves calls of it alone.
    var noInline = false

    private(set) var current: CgBlockID = -1
    let verifierBlockOf = CgVec<Int32>()

    init(_ module: CgModule, capacity: Int = 1024) {
        self.module = module
        insts = CgVec(capacity: capacity); values = CgVec(capacity: capacity); pool = CgVec(capacity: capacity)
        blocks = CgVec(capacity: min(64, capacity))
    }

    /// Start a function. Its entry block is block 0, already started, with
    /// one parameter per signature parameter.
    func begin(symbol: Int32, sig: Int32) {
        self.symbol = symbol
        self.sig = sig
        insts.removeAll(); blocks.removeAll(); values.removeAll(); pool.removeAll(); cases.removeAll(); slots.removeAll(); verifierBlockOf.removeAll()
        noSSE = false; section = nil; align = 16; retain = false; clearsCarry = false; noInline = false
        current = -1
        let s = module.signatures[Int(sig)]
        let entry = block()
        for p in s.params { _ = param(entry, p.type) }
        start(entry)
    }

    /// Nothing but what `o` is called and how it is compiled.
    func begin(like o: CgFunction) {
        symbol = o.symbol; sig = o.sig
        noSSE = o.noSSE; section = o.section; align = o.align; retain = o.retain; clearsCarry = o.clearsCarry; noInline = o.noInline
        current = -1
        insts.removeAll(); blocks.removeAll(); values.removeAll(); pool.removeAll(); cases.removeAll(); slots.removeAll(); verifierBlockOf.removeAll()
    }
    /// Become a copy of `o`.
    func copy(_ o: CgFunction) {
        begin(like: o)
        current = o.current
        insts.removeAll(); insts.append(o.insts.base, o.insts.count)
        blocks.removeAll(); blocks.append(o.blocks.base, o.blocks.count)
        values.removeAll(); values.append(o.values.base, o.values.count)
        pool.removeAll(); pool.append(o.pool.base, o.pool.count)
        cases.removeAll(); cases.append(o.cases.base, o.cases.count)
        slots.removeAll(); slots.append(o.slots.base, o.slots.count)
    }

    var signature: CgSignature { module.signatures[Int(sig)] }
    func type(_ v: Int32) -> CgType { values[v].type }

    // MARK: Blocks

    func block(cold: Bool = false) -> CgBlockID {
        var b = CgBlock()
        b.cold = cold
        blocks.append(b)
        return Int32(blocks.count - 1)
    }
    /// Add a parameter. All of a block's parameters are added together,
    /// before anything else creates a value.
    func param(_ b: CgBlockID, _ type: CgType) -> Int32 {
        let v = Int32(values.count)
        if blocks[b].paramCount == 0 { blocks[b].paramStart = v }
        precondition(blocks[b].paramStart + blocks[b].paramCount == v, "block parameters must be added together")
        blocks[b].paramCount += 1
        values.append(CgValue(type: type, def: -1 - b))
        return v
    }
    func param(_ b: CgBlockID, at i: Int) -> Int32 { blocks[b].paramStart + Int32(i) }
    func start(_ b: CgBlockID) {
        precondition(current < 0, "the current block has no terminator")
        precondition(blocks[b].first < 0, "block started twice")
        blocks[b].first = Int32(insts.count)
        current = b
    }
    var isOpen: Bool { current >= 0 }
    /// The value parameter `i` of the function.
    func arg(_ i: Int) -> Int32 { param(0, at: i) }

    // MARK: Appending

    @discardableResult
    func add(_ inst: CgInst, _ results: CgType...) -> Int32 {
        appendInst(inst, results.count, results.count > 0 ? results[0] : .void, results.count > 1 ? results[1] : .void,
                   results.count > 2 ? results[2] : .void)
    }
    @inline(__always) @discardableResult
    func appendInst(_ inst: CgInst, _ n: Int, _ r0: CgType, _ r1: CgType = .void, _ r2: CgType = .void) -> Int32 {
        precondition(current >= 0, "no open block")
        var i = inst
        let index = Int32(insts.count)
        i.resultCount = UInt8(n)
        if n > 0 {
            i.result = Int32(values.count)
            values.append(CgValue(type: r0, def: index))
            if n > 1 { values.append(CgValue(type: r1, def: index)) }
            if n > 2 { values.append(CgValue(type: r2, def: index)) }
        }
        insts.append(i)
        blocks[current].count += 1
        if inst.op.isTerminator { current = -1 }
        return i.result
    }

    // MARK: Constants

    func iconst(_ type: CgType, _ v: Int64) -> Int32 {
        var x = v
        switch type {
        case .i1: x &= 1
        case .i8: x = Int64(UInt8(truncatingIfNeeded: v))
        case .i16: x = Int64(UInt16(truncatingIfNeeded: v))
        case .i32: x = Int64(UInt32(truncatingIfNeeded: v))
        default: break
        }
        return appendInst(CgInst(op: .iconst, type: type, imm: x), 1, type)
    }
    func fconst(_ v: Double) -> Int32 {
        appendInst(CgInst(op: .fconst, type: .f64, imm: Int64(bitPattern: v.bitPattern)), 1, .f64)
    }
    func fconst(_ v: Float) -> Int32 {
        appendInst(CgInst(op: .fconst, type: .f32, imm: Int64(v.bitPattern)), 1, .f32)
    }
    func vzero() -> Int32 { appendInst(CgInst(op: .vzero, type: .v128), 1, .v128) }
    func symaddr(_ sym: Int32, _ offset: Int64 = 0) -> Int32 {
        let small = offset >= -0x4000_0000 && offset <= 0x4000_0000
        return appendInst(CgInst(op: small ? .symaddr : .symabs, type: .i64, sym: sym, imm: offset), 1, .i64)
    }
    func symabs(_ sym: Int32, _ addend: Int64) -> Int32 {
        appendInst(CgInst(op: .symabs, type: .i64, sym: sym, imm: addend), 1, .i64)
    }
    /// A fixed stack slot (alloc_stack); align is a power of two.
    /// `temporary`: what is in it means nothing until its slotaddr, there is only one, was
    /// executed, each time that it is; and no call keeps the address.
    func slot(size: Int, align: Int, temporary: Bool = false) -> Int32 {
        slots.append(CgSlot(size: Int32(max(size, 1)), align: Int32(max(align, 1)), temporary: temporary))
        return Int32(slots.count - 1)
    }
    func slotaddr(_ slot: Int32, _ offset: Int64 = 0) -> Int32 {
        appendInst(CgInst(op: .slotaddr, type: .i64, a: slot, imm: offset), 1, .i64)
    }

    /// The constant's value (zero-extended), if `v` is one.
    @inline(__always) func constant(_ v: Int32) -> Int64? {
        let d = values[v].def
        if d < 0 { return nil }
        let i = insts[d]
        return i.op == .iconst ? i.imm : nil
    }

    // MARK: Plain operations

    /// Integer or float (a, b) -> r of the operands' type.
    func bin(_ op: CgOp, _ a: Int32, _ b: Int32) -> Int32 {
        let t = values[a].type
        return appendInst(CgInst(op: op, type: t, a: a, b: b), 1, t)
    }
    func un(_ op: CgOp, _ a: Int32) -> Int32 {
        let t = values[a].type
        if op == .ctpop { return popcount(a) }
        return appendInst(CgInst(op: op, type: t, a: a), 1, t)
    }
    /// saddo and the others: returns the value; the overflow bit is the next.
    func checked(_ op: CgOp, _ a: Int32, _ b: Int32) -> (value: Int32, overflow: Int32) {
        let t = values[a].type
        let r = appendInst(CgInst(op: op, type: t, a: a, b: b), 2, t, .i1)
        return (r, r + 1)
    }
    func conv(_ op: CgOp, _ a: Int32, to t: CgType) -> Int32 {
        if op == .uitofp && values[a].type == .i64 { return uitofp64(a, to: t) }
        if op == .fptoui && t == .i64 { return fptoui64(a) }
        return appendInst(CgInst(op: op, type: t, aux: values[a].type.rawValue, a: a), 1, t)
    }
    func icmp(_ cc: CgCC, _ a: Int32, _ b: Int32) -> Int32 {
        appendInst(CgInst(op: .icmp, type: values[a].type, aux: cc.rawValue, a: a, b: b), 1, .i1)
    }
    func fcmp(_ cc: CgFCC, _ a: Int32, _ b: Int32) -> Int32 {
        appendInst(CgInst(op: .fcmp, type: values[a].type, aux: cc.rawValue, a: a, b: b), 1, .i1)
    }
    func select(_ cond: Int32, _ a: Int32, _ b: Int32) -> Int32 {
        let t = values[a].type
        return appendInst(CgInst(op: .select, type: t, a: cond, b: a, c: b), 1, t)
    }
    func funnel(_ op: CgOp, _ hi: Int32, _ lo: Int32, _ count: Int32) -> Int32 {
        let t = values[hi].type
        return appendInst(CgInst(op: op, type: t, a: hi, b: lo, c: count), 1, t)
    }

    // MARK: Memory

    func load(_ type: CgType, _ addr: Int32, _ offset: Int64 = 0, volatile: Bool = false) -> Int32 {
        appendInst(CgInst(op: .load, type: type, volatile: volatile, a: addr, imm: offset), 1, type)
    }
    /// `v` isn't negative here. Remembered (in `aux`) of a load that nothing with an effect
    /// comes after, so that wherever the load is executed, this is, too.
    func assumeNonNegative(_ v: Int32) {
        let d = values[v].def
        guard current >= 0, d >= blocks[current].first, d < insts.count, insts.count - Int(d) <= 32, insts[d].op == .load, insts[d].type.isInt else { return }
        for k in Int(d) + 1 ..< max(Int(d) + 1, insts.count) {
            let x = insts[k]
            if x.resultCount == 0 || CgSelector.hasEffect(x) { return }
        }
        insts[d].aux = 1
    }
    /// `padding`: so many bytes after it belong to nothing: they may be written, too.
    func store(_ v: Int32, _ addr: Int32, _ offset: Int64 = 0, volatile: Bool = false, padding: Int = 0) {
        appendInst(CgInst(op: .store, type: values[v].type, aux: UInt8(max(0, min(padding, 15))), volatile: volatile, a: addr, b: v, imm: offset), 0, .void)
    }
    /// base + index * scale + offset. Scales other than 1, 2, 4, 8 multiply.
    func ptradd(_ base: Int32, _ index: Int32 = -1, scale: Int64 = 1, _ offset: Int64 = 0) -> Int32 {
        var idx = index, s = scale
        if idx >= 0, let c = constant(idx) {
            return ptradd(base, offset &+ c &* scale)
        }
        if idx >= 0 && !(s == 1 || s == 2 || s == 4 || s == 8) {
            idx = bin(.mul, idx, iconst(.i64, s)); s = 1
        }
        return appendInst(CgInst(op: .lea, type: .i64, aux: idx < 0 ? 1 : UInt8(s), a: base, b: idx, imm: offset), 1, .i64)
    }
    func ptradd(_ base: Int32, _ offset: Int64) -> Int32 {
        offset == 0 ? base : appendInst(CgInst(op: .lea, type: .i64, aux: 1, a: base, imm: offset), 1, .i64)
    }
    func atomicLoad(_ type: CgType, _ addr: Int32, _ order: CgOrder) -> Int32 {
        appendInst(CgInst(op: .atomicload, type: type, aux: order.rawValue, volatile: true, a: addr), 1, type)
    }
    func atomicStore(_ v: Int32, _ addr: Int32, _ order: CgOrder) {
        appendInst(CgInst(op: .atomicstore, type: values[v].type, aux: order.rawValue, volatile: true, a: addr, b: v), 0, .void)
    }
    /// Returns the old value.
    @discardableResult
    func atomicRMW(_ op: CgRMW, _ addr: Int32, _ v: Int32, _ order: CgOrder = .seqcst) -> Int32 {
        let t = values[v].type
        return appendInst(CgInst(op: .atomicrmw, type: t, aux: order.rawValue, a: addr, b: v, imm: Int64(op.rawValue)), 1, t)
    }
    func cmpxchg(_ addr: Int32, expected: Int32, new: Int32, _ order: CgOrder = .seqcst) -> (old: Int32, ok: Int32) {
        let t = values[new].type
        let r = appendInst(CgInst(op: .cmpxchg, type: t, aux: order.rawValue, a: addr, b: expected, c: new), 2, t, .i1)
        return (r, r + 1)
    }
    func fence(_ order: CgOrder) { appendInst(CgInst(op: .fence, type: .void, aux: order.rawValue), 0, .void) }
    func barrier() { appendInst(CgInst(op: .barrier, type: .void), 0, .void) }

    /// Dynamic stack memory (Builtin.stackAlloc). Pair with stacksave and
    /// stackrestore, innermost first.
    func alloca(_ size: Int32, align: Int) -> Int32 {
        let n = constant(size) != nil ? iconst(.i64, (constant(size)! &+ 15) & ~15)
            : bin(.and, ptradd(size, 15), iconst(.i64, -16))
        return appendInst(CgInst(op: .alloca, type: .i64, a: n, imm: Int64(max(align, 16))), 1, .i64)
    }
    func stacksave() -> Int32 { appendInst(CgInst(op: .stacksave, type: .i64), 1, .i64) }
    func stackrestore(_ v: Int32) { appendInst(CgInst(op: .stackrestore, type: .i64, a: v), 0, .void) }

    // MARK: Calls

    private func poolAppend(_ args: [Int32]) -> Int32 {
        let at = Int32(pool.count)
        for a in args { pool.append(a) }
        return at
    }
    /// The signature's results in order, then for a throwing signature an i1
    /// that is 1 if the callee threw, then a coroutine's two tokens.
    private func appendCall(_ inst: CgInst, _ sig: CgSignature, coroutine: Bool) -> Int32 {
        precondition(current >= 0, "no open block")
        var i = inst
        let index = Int32(insts.count), first = Int32(values.count)
        for t in sig.results { values.append(CgValue(type: t, def: index)) }
        if sig.canThrow { values.append(CgValue(type: .i1, def: index)) }
        if coroutine { values.append(CgValue(type: .i64, def: index)); values.append(CgValue(type: .i64, def: index)) }
        i.resultCount = UInt8(values.count - Int(first))
        i.result = i.resultCount == 0 ? -1 : first
        insts.append(i)
        blocks[current].count += 1
        return i.result
    }
    /// Returns the first result value (the others follow it), or -1.
    @discardableResult
    func call(_ callee: Int32, _ sig: Int32, _ args: [Int32]) -> Int32 {
        let at = poolAppend(args)
        return appendCall(CgInst(op: .call, type: .void, b: sig, sym: callee, poolStart: at, poolCount: Int32(args.count)),
                          module.signatures[Int(sig)], coroutine: false)
    }
    @discardableResult
    func call(indirect target: Int32, _ sig: Int32, _ args: [Int32]) -> Int32 {
        let at = poolAppend(args)
        return appendCall(CgInst(op: .callind, type: .void, a: target, b: sig, poolStart: at, poolCount: Int32(args.count)),
                          module.signatures[Int(sig)], coroutine: false)
    }
    /// begin_apply: the yielded values, then two tokens for end(). Between
    /// the two, the coroutine's frame stays on this function's stack, so
    /// begins and ends nest, and with allocas too.
    func beginCoroutine(_ callee: Int32, _ sig: Int32, _ args: [Int32]) -> Int32 {
        let at = poolAppend(args)
        return appendCall(CgInst(op: .cobegin, type: .void, b: sig, sym: callee, poolStart: at, poolCount: Int32(args.count)),
                          module.signatures[Int(sig)], coroutine: true)
    }
    func beginCoroutine(indirect target: Int32, _ sig: Int32, _ args: [Int32]) -> Int32 {
        let at = poolAppend(args)
        return appendCall(CgInst(op: .cobeginind, type: .void, a: target, b: sig, poolStart: at, poolCount: Int32(args.count)),
                          module.signatures[Int(sig)], coroutine: true)
    }
    /// end_apply, or abort_apply with unwind.
    func endCoroutine(_ token0: Int32, _ token1: Int32, _ sig: Int32, unwind: Bool) {
        appendInst(CgInst(op: .coend, type: .void, a: token0, b: token1, c: sig, imm: unwind ? 1 : 0), 0, .void)
    }

    @discardableResult
    func machine(_ m: CgMachine, _ a: Int32 = -1, _ b: Int32 = -1, _ c: Int32 = -1, offset: Int64 = 0) -> Int32 {
        precondition(current >= 0, "no open block")
        let shape = m.shape
        var i = CgInst(op: .machine, type: .void, aux: m.rawValue, a: a, b: b, c: c, imm: offset)
        let index = Int32(insts.count), first = Int32(values.count)
        for t in shape.results { values.append(CgValue(type: t, def: index)) }
        i.resultCount = UInt8(shape.results.count)
        i.result = shape.results.isEmpty ? -1 : first
        insts.append(i)
        blocks[current].count += 1
        return i.result
    }
    /// The `syscall` instruction: number, then up to 6 arguments.
    func syscall(_ args: [Int32]) -> Int32 {
        let at = poolAppend(args)
        return appendInst(CgInst(op: .machine, type: .i64, aux: CgMachine.syscall.rawValue, poolStart: at,
                                 poolCount: Int32(args.count)), 1, .i64)
    }

    // MARK: Traps and terminators

    /// cond_fail.
    func trapif(_ cond: Int32) { appendInst(CgInst(op: .trapif, type: .void, a: cond), 0, .void) }
    func trap() { appendInst(CgInst(op: .trap, type: .void), 0, .void) }
    func jump(_ b: CgBlockID, _ args: [Int32] = []) {
        let at = Int32(pool.count)
        pool.append(b); pool.append(Int32(args.count))
        for a in args { pool.append(a) }
        appendInst(CgInst(op: .jump, type: .void, poolStart: at, poolCount: Int32(pool.count) - at), 0, .void)
    }
    func br(_ cond: Int32, _ t: CgBlockID, _ targs: [Int32] = [], _ f: CgBlockID, _ fargs: [Int32] = []) {
        let at = Int32(pool.count)
        pool.append(t); pool.append(Int32(targs.count))
        for a in targs { pool.append(a) }
        pool.append(f); pool.append(Int32(fargs.count))
        for a in fargs { pool.append(a) }
        appendInst(CgInst(op: .br, type: .void, a: cond, poolStart: at, poolCount: Int32(pool.count) - at), 0, .void)
    }
    /// Blocks reached from here take no parameters: use an extra block that
    /// jumps where one does.
    func switch_(_ v: Int32, _ list: [(Int64, CgBlockID)], default d: CgBlockID) {
        let at = Int32(pool.count), cat = Int64(cases.count)
        pool.append(d); pool.append(Int32(list.count))
        for (_, b) in list { pool.append(b) }
        for (c, _) in list { cases.append(c) }
        appendInst(CgInst(op: .switch_, type: values[v].type, a: v, imm: cat, poolStart: at,
                          poolCount: Int32(pool.count) - at), 0, .void)
    }
    /// The signature's results; with a throwing one, `threw` is the i1.
    func ret(_ vals: [Int32] = [], threw: Int32 = -1) {
        let at = poolAppend(vals)
        appendInst(CgInst(op: .ret, type: .void, a: threw, poolStart: at, poolCount: Int32(vals.count)), 0, .void)
    }
    func yield(_ vals: [Int32], resume: CgBlockID, unwind: CgBlockID) {
        let at = poolAppend(vals)
        appendInst(CgInst(op: .yield, type: .void, b: resume, c: unwind, poolStart: at, poolCount: Int32(vals.count)), 0, .void)
    }
    /// Call and return its results. Becomes a real tail call when the
    /// callee's stack arguments fit this function's and self is unchanged;
    /// otherwise a call and a return.
    func tailcall(_ callee: Int32, _ sig: Int32, _ args: [Int32]) {
        let at = poolAppend(args)
        appendInst(CgInst(op: .tailcall, type: .void, b: sig, sym: callee, poolStart: at, poolCount: Int32(args.count)), 0, .void)
    }
    func tailcall(indirect target: Int32, _ sig: Int32, _ args: [Int32]) {
        let at = poolAppend(args)
        appendInst(CgInst(op: .tailcallind, type: .void, a: target, b: sig, poolStart: at, poolCount: Int32(args.count)), 0, .void)
    }

    // MARK: Reading

    /// Call `body` with each successor block of a terminator.
    @inline(__always)
    func forEachSuccessor(_ i: CgInst, _ body: (CgBlockID) -> Void) {
        switch i.op {
        case .jump: body(pool[i.poolStart])
        case .br:
            body(pool[i.poolStart])
            body(pool[i.poolStart + 2 + pool[i.poolStart + 1]])
        case .switch_:
            body(pool[i.poolStart])
            for k in 0..<pool[i.poolStart + 1] { body(pool[i.poolStart + 2 + k]) }
        case .yield: body(i.b); body(i.c)
        default: break
        }
    }
    /// Call `body` with each value an instruction uses.
    @inline(__always)
    func forEachUse(_ i: CgInst, _ body: (Int32) -> Void) {
        switch i.op {
        case .slotaddr: break
        case .call, .cobegin, .callind, .cobeginind, .tailcall, .tailcallind, .ret, .yield:
            if i.op != .yield && i.a >= 0 { body(i.a) }
            for k in 0..<i.poolCount { body(pool[i.poolStart + k]) }
        case .coend: body(i.a); body(i.b)
        case .jump: for k in 0..<pool[i.poolStart + 1] { body(pool[i.poolStart + 2 + k]) }
        case .br:
            body(i.a)
            let n = pool[i.poolStart + 1]
            for k in 0..<n { body(pool[i.poolStart + 2 + k]) }
            let f = i.poolStart + 2 + n
            for k in 0..<pool[f + 1] { body(pool[f + 2 + k]) }
        case .switch_: body(i.a)
        case .machine where i.poolCount > 0: for k in 0..<i.poolCount { body(pool[i.poolStart + k]) }
        default:
            if i.a >= 0 { body(i.a) }
            if i.b >= 0 { body(i.b) }
            if i.c >= 0 { body(i.c) }
            if i.d >= 0 { body(i.d) }
        }
    }
    func terminator(_ b: CgBlockID) -> CgInst {
        let x = blocks[b]
        return insts[x.first + x.count - 1]
    }
}
