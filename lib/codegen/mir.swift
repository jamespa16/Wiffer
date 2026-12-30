// lib/codegen: machine instructions on virtual registers: what selection
// writes, the allocator completes and emission encodes.
//
// Operands carry constraints. Each instruction i has four points, and a
// value is live over a range of them:
//
//   4i     B  before: the state the moves placed before i read
//   4i+1   E  early: ordinary uses are read here; early definitions start
//   4i+2   L  late: definitions are written here; clobbers take effect
//   4i+3   A  after: fixed definitions have been moved to their homes
//
// Moves go between B and E ("pre") and between L and A ("post").

enum CgCons: UInt8 {
    case use          // a register, at E
    case useAny       // a register or a spill slot, at E
    case useLate      // a register, not reused for any definition
    case useAnyLate
    case useFixed     // copied to `reg` before the instruction
    case useGap       // the operand a defReuse starts from, copied before the instruction
    case def          // a register, at L
    case defEarly     // a register distinct from every use
    case defFixed     // in `reg` at L, moved to its home after
    case defFixedEarly // the same, but `reg` is also distinct from every use
    case defReuse     // the same register as the next operand (a useGap) is copied to

    var isDef: Bool { rawValue >= CgCons.def.rawValue }
    var isLate: Bool { self == .useLate || self == .useAnyLate }
}

struct CgOperand {
    var vreg: Int32
    /// Set by the allocator: 0...31 a register, >= cgSlotBase a spill slot.
    var loc: Int32 = -1
    var cons: CgCons
    var reg: UInt8 = 0
}
let cgSlotBase: Int32 = 64

enum CgMOp: UInt8 {
    case head         // first in every block; block parameters exist from here
    case entry        // defFixed: the function's register arguments
    case copy         // def, useAny
    case movzx        // def, useAny | mem; size 1, 2; 4 and 8 are plain moves
    case movsx        // def, useAny | mem; size -> sub
    case store        // use, mem
    case storeImm     // mem, imm
    case lea
    case aluRR        // defReuse, useGap, useAny; sub: the digit
    case aluRI        // defReuse, useGap; imm
    case aluRM        // defReuse, useGap, mem
    case aluSelf      // defReuse, useGap: op d, d
    case aluMR        // use, mem: op [mem], reg
    case aluMI
    case cmpRR        // useAny, use
    case cmpRI        // useAny; imm
    case cmpRM        // use, mem
    case cmpMR        // use, mem (reversed)
    case cmpMI
    case testRR       // useAny, use
    case testRI       // useAny; imm
    case btRI         // useAny; imm
    case bitRI        // defReuse, useGap; imm; sub 5 bts, 6 btr, 7 btc
    case unary        // defReuse, useGap; sub: 2 not, 3 neg, 8 bswap, 9 rol16 by 8
    case imulRR       // defReuse, useGap, useAny
    case imulRM
    case imulRI       // def, useAny; imm
    case imulSelf
    case mulWide      // defFixed rax [, defFixed rdx], useFixed rax, useAny; sub 4 mul, 5 imul
    case div          // defFixed rax, defFixedEarly rdx, useFixed rax, useAnyLate; sub 6 div, 7 idiv.
                      // cc 1: the high half is given, as a useFixed rdx at the end
    case shiftRI      // defReuse, useGap; imm
    case shiftRC      // defReuse, useGap, useFixed rcx
    case shldRI       // defReuse, useGap, use; imm; sub 1 left
    case shldRC       // defReuse, useGap, use, useFixed rcx
    case setcc        // def
    case cmov         // defReuse, useGap, useAny (reads flags)
    case fcmov        // defReuse, useGap, useAny: a jump around a move
    case bitscan      // def, useAny; sub: opcode, cc: prefix
    case jcc          // cc; imm: target block
    case jmp          // imm: target block
    case trapcc
    case trap
    case switchTable  // useLate, defEarly, defEarly
    case switchTree   // useLate, defEarly
    case call         // sym
    case callR        // useAny target
    case callM        // mem target
    case tail, tailR  // useFixed r11
    case ret          // cc: 0, 1 no carry, 2 stc, 3 from r11
    case fload        // def, mem (4, 8, 16)
    case fstore       // use, mem
    case farith       // defReuse, useGap, useAny; sub: opcode
    case farithM
    case flogic       // defReuse, useGap, use; sub: opcode
    case flogicM      // the memory operand is a 16-byte aligned constant
    case fsqrt        // def, useAny
    case fround       // def, useAny; imm: mode
    case ucomis       // use, useAny
    case ucomisM      // use, mem
    case cvtIF        // def x, useAny g; size: integer's, sub: float's
    case cvtFI        // def g, useAny x; size: integer's, sub: float's
    case cvtFF        // def, useAny; size: source's
    case cvtFFM
    case movGX, movXG // def, useAny
    case lockAluR     // use, mem
    case lockAluI
    case xadd         // defReuse, useGap, mem
    case xchg         // defReuse, useGap, mem
    case cmpxchg      // defFixed rax, useFixed rax, use, mem
    case rmwLoop      // defFixedEarly rax, useLate, defEarly, mem (late); sub: CgRMW
    case fill         // useFixed rdi, useFixed rax; clobbers rdi, rcx. 8 bytes: useFixed rcx, the count; else useLate
    case mfence
    case adjustSP     // imm; only in functions whose rsp moves
    case alloca       // def, useAny; imm: alignment
    case saveSP, restoreSP
    case machine      // sub: CgMachine
    case yield        // useFixed..., defFixed rax
    case coend        // useFixed r11, useAnyLate; imm: unwind
}

enum CgMemKind: UInt8 { case none, reg, slot, sym, outArg, inArg }

struct CgMInst {
    var op: CgMOp
    var size: UInt8 = 0
    var cc: UInt8 = 0
    var sub: UInt8 = 0
    var opCount: UInt8 = 0
    /// Flags written here are read by the next instruction.
    var keepFlags = false
    var memKind = CgMemKind.none
    var scale: UInt8 = 0
    /// Operand numbers of the memory operand's registers, -1 none.
    var memBase: Int8 = -1, memIndex: Int8 = -1
    var disp: Int32 = 0
    /// The symbol, stack slot, or switch table of the operand.
    var ref: Int32 = -1
    var opStart: Int32 = 0
    var clobbers: UInt32 = 0
    var imm: Int64 = 0

    init(_ op: CgMOp, size: Int = 0, sub: Int = 0, cc: Int = 0, imm: Int64 = 0) {
        self.op = op
        self.size = UInt8(truncatingIfNeeded: size)
        self.sub = UInt8(truncatingIfNeeded: sub)
        self.cc = UInt8(truncatingIfNeeded: cc)
        self.imm = imm
    }
    var readsFlags: Bool {
        switch op {
        case .setcc, .cmov, .fcmov, .jcc, .trapcc: return true
        case .aluRR, .aluRI: return sub == 2 || sub == 3
        default: return false
        }
    }
}

struct CgRemat {
    enum Kind: UInt8 { case int, float, zero, symaddr, symabs, slot }
    var kind: Kind
    var sym: Int32 = -1
    var value: Int64 = 0
    var size: UInt8 = 8
}

struct CgVReg {
    var type: CgType
    /// Bits above the type's width matter (a zero-extension was folded away).
    var wide = false
    /// Index into CgMIR.remats: the value is a constant with no definition.
    var remat: Int32 = -1
    var isSSE: Bool { type.isSSE }
}

struct CgMBlock {
    var first: Int32 = 0, count: Int32 = 0
    /// Range in CgMIR.edgeArgs of (parameter, argument) pairs passed to the
    /// only successor.
    var argStart: Int32 = 0, argCount: Int32 = 0
    var succStart: Int32 = 0, succCount: Int32 = 0
    var predStart: Int32 = 0, predCount: Int32 = 0
    var depth: Int32 = 0
    /// Last block (in layout order) of the loop this block heads, or -1.
    var loopEnd: Int32 = -1
    /// Error paths, placed at the end.
    var cold = false
    /// A loop's test that only the rounds come to (turn.swift): it goes behind the block that jumps to it.
    var isTurned = false
    /// IR block, or -1 for a block made for an edge.
    var ir: Int32 = -1
}

struct CgSwitchCase { var value: Int64; var target: Int32 }
struct CgSwitch { var first: Int32; var count: Int32; var defaultTarget: Int32; var low: Int64; var high: Int64 }

/// A function in machine form. Blocks are in layout order.
final class CgMIR {
    let insts = CgVec<CgMInst>(capacity: 1024)
    let operands = CgVec<CgOperand>(capacity: 2048)
    let blocks = CgVec<CgMBlock>()
    let succs = CgVec<Int32>(), preds = CgVec<Int32>()
    let edgeArgs = CgVec<Int32>()
    let vregs = CgVec<CgVReg>(capacity: 1024)
    let remats = CgVec<CgRemat>()
    /// Parameters of each block, as (block, vreg) in block order.
    let params = CgVec<Int32>()
    let paramStart = CgVec<Int32>()      // per block, count + 1 entries
    let switches = CgVec<CgSwitch>()
    let switchCases = CgVec<CgSwitchCase>()
    /// rsp moves in the body (allocas, coroutines): rbp frame.
    var dynamicStack = false
    var isCoroutine = false
    var outgoingBytes: Int32 = 0
    /// The vreg of the self parameter, which arrives in r13.
    var selfVReg: Int32 = -1

    func reset() {
        insts.removeAll(); operands.removeAll(); blocks.removeAll(); succs.removeAll(); preds.removeAll()
        edgeArgs.removeAll(); vregs.removeAll(); remats.removeAll(); params.removeAll(); paramStart.removeAll()
        switches.removeAll(); switchCases.removeAll()
        dynamicStack = false; isCoroutine = false; outgoingBytes = 0; selfVReg = -1
    }
    var bytesReserved: Int {
        insts.bytesReserved + operands.bytesReserved + blocks.bytesReserved + succs.bytesReserved + preds.bytesReserved
            + edgeArgs.bytesReserved + vregs.bytesReserved + remats.bytesReserved + params.bytesReserved
    }
    func buildPreds() {
        let n = blocks.count
        preds.fill(0, succs.count)
        for b in 0..<n { blocks[b].predCount = 0 }
        for k in 0..<succs.count { blocks[succs[k]].predCount += 1 }
        var t: Int32 = 0
        for b in 0..<n { blocks[b].predStart = t; t += blocks[b].predCount; blocks[b].predCount = 0 }
        for b in 0..<n {
            let x = blocks[b]
            for k in x.succStart..<(x.succStart + x.succCount) {
                let s = succs[k]
                preds[blocks[s].predStart + blocks[s].predCount] = Int32(b)
                blocks[s].predCount += 1
            }
        }
    }
}
