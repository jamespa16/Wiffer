// lib/asm: the binary encoder for compiler back ends (SELF_HOST_ROADMAP SH6).
//
// asmEncode (encode.swift) takes parsed text operands and compares mnemonic
// strings; that is right for a reader and far too slow for millions of
// instructions. AsmEmitter writes the same bytes straight into a buffer:
// one call per instruction, registers as numbers 0...15, memory operands as
// AsmRM. The host tests check every form here against asmEncode, which is
// itself checked against clang.
//
// Branches go to labels and are relaxed: finish() starts every branch short
// and grows the ones that don't reach. Branch bytes are not in the buffer
// while code is being added; a label is a buffer offset plus the number of
// branches before it, so growing a branch moves nothing until the end.

/// A growable array of trivial elements, for the back end's hot paths: no
/// uniqueness checks, and `removeAll` keeps the storage for the next function.
final class AsmVec<T> {
    private(set) var base: UnsafeMutablePointer<T>
    private(set) var count = 0
    private var capacity: Int

    init(capacity: Int = 16) {
        self.capacity = capacity < 4 ? 4 : capacity
        base = UnsafeMutablePointer<T>.allocate(capacity: self.capacity)
    }
    deinit { base.deallocate() }

    @inline(never) private func grow(_ need: Int) {
        var c = capacity * 2
        while c < need { c *= 2 }
        let p = UnsafeMutablePointer<T>.allocate(capacity: c)
        p.update(from: base, count: count)
        base.deallocate()
        base = p
        capacity = c
    }

    @inline(__always) func append(_ v: T) {
        if count == capacity { grow(count + 1) }
        base[count] = v
        count += 1
    }
    @inline(__always) subscript(_ i: Int) -> T {
        get { precondition(i >= 0 && i < count); return base[i] }
        set { precondition(i >= 0 && i < count); base[i] = newValue }
    }
    @inline(__always) subscript(_ i: Int32) -> T {
        get { self[Int(i)] }
        set { self[Int(i)] = newValue }
    }
    func removeAll() { count = 0 }
    func removeLast() { precondition(count > 0); count -= 1 }
    func truncate(_ n: Int) { precondition(n >= 0 && n <= count); count = n }
    /// `n` copies of `v`, whatever was there before.
    func fill(_ v: T, _ n: Int) {
        if n > capacity { count = 0; grow(n) }
        for i in 0..<n { base[i] = v }
        count = n
    }
    func append(copies n: Int, of v: T) {
        if count + n > capacity { grow(count + n) }
        for i in 0..<n { base[count + i] = v }
        count += n
    }
    func append(_ p: UnsafePointer<T>, _ n: Int) {
        if n <= 0 { return }
        if count + n > capacity { grow(count + n) }
        (base + count).update(from: p, count: n)
        count += n
    }
    var bytesReserved: Int { capacity * MemoryLayout<T>.stride }
}

/// The r/m operand: a register or a memory reference.
struct AsmRM {
    /// Register number, or the memory base (-1 none, -2 %rip).
    var base: Int8
    var index: Int8 = -1
    var scale: UInt8 = 0          // log2
    var isReg: Bool
    var seg: UInt8 = 0            // 0x64 %fs, 0x65 %gs
    var disp: Int32 = 0
    /// With base -2: the symbol (AsmEmitter reloc symbol) or a local label.
    var symbol: Int32 = -1
    var label: Int32 = -1

    @inline(__always) static func reg(_ r: Int) -> AsmRM { AsmRM(base: Int8(truncatingIfNeeded: r), isReg: true) }
    @inline(__always) static func mem(_ base: Int, _ disp: Int32 = 0) -> AsmRM {
        AsmRM(base: Int8(truncatingIfNeeded: base), isReg: false, disp: disp)
    }
    static func mem(_ base: Int, index: Int, scale: UInt8, _ disp: Int32 = 0) -> AsmRM {
        AsmRM(base: Int8(truncatingIfNeeded: base), index: Int8(truncatingIfNeeded: index), scale: scale, isReg: false, disp: disp)
    }
    static func sym(_ s: Int32, _ addend: Int32 = 0) -> AsmRM { AsmRM(base: -2, isReg: false, disp: addend, symbol: s) }
    static func label(_ l: Int32) -> AsmRM { AsmRM(base: -2, isReg: false, label: l) }
}

/// A relocation in emitted code; `symbol` is whatever number the caller used.
struct AsmEmitReloc {
    var offset: Int32
    var type: UInt32
    var symbol: Int32
    var addend: Int64
}

let asmR_X86_64_64: UInt32 = 1, asmR_X86_64_PC32: UInt32 = 2, asmR_X86_64_PLT32: UInt32 = 4
let asmR_X86_64_32: UInt32 = 10, asmR_X86_64_32S: UInt32 = 11

final class AsmEmitter {
    struct Branch {
        var raw: Int32       // buffer offset it goes before
        var target: Int32
        var cc: Int8         // -1 jmp
        var size: UInt8
        var growth: Int32    // bytes of branches before this one
    }
    struct Label { var raw: Int32; var branches: Int32 }
    struct LabelRef { var raw: Int32; var branches: Int32; var label: Int32; var adjust: Int32 }

    /// Bytes so far, without branches. After finish(): the final code.
    let code = AsmVec<UInt8>(capacity: 4096)
    /// Relocations; offsets are final only after finish().
    let relocs = AsmVec<AsmEmitReloc>()
    let relocBranches = AsmVec<Int32>()
    let branches = AsmVec<Branch>()
    let labels = AsmVec<Label>()
    let labelRefs = AsmVec<LabelRef>()
    private let tables = AsmVec<Int32>()        // jump tables: [label, count, targets...]
    private let out = AsmVec<UInt8>(capacity: 4096)

    init() {}

    func reset() {
        code.removeAll(); relocs.removeAll(); relocBranches.removeAll(); branches.removeAll()
        labels.removeAll(); labelRefs.removeAll(); tables.removeAll(); out.removeAll()
        marks.removeAll(); ends.removeAll(); isClosed = false
    }

    // MARK: For mergeTails (tails.swift)

    let marks = AsmVec<AsmMark>(), ends = AsmVec<AsmEnd>()
    /// The last thing was an end that nothing falls through.
    private var isClosed = false

    /// An instruction begins here.
    @inline(__always) func mark() {
        marks.append(AsmMark(raw: Int32(code.count), branches: Int32(branches.count), isAfterEnd: isClosed)); isClosed = false
    }
    /// The last instruction leaves the function, or traps.
    func end() {
        marks.append(AsmMark(raw: Int32(code.count), branches: Int32(branches.count)))
        ends.append(AsmEnd(mark: Int32(marks.count - 1), target: -1, branch: -1, isFree: false))
        isClosed = true
    }
    /// jmp, at the end of a block; `isNext`: what is there comes next.
    func endWithJump(_ target: Int32, isNext: Bool) {
        marks.append(AsmMark(raw: Int32(code.count), branches: Int32(branches.count)))
        ends.append(AsmEnd(mark: Int32(marks.count - 1), target: target, branch: Int32(branches.count), isFree: isNext))
        jmp(target)
        isClosed = true
    }

    // MARK: Bytes

    @inline(__always) func byte(_ b: UInt8) { code.append(b) }
    @inline(__always) func bytes(_ a: UInt8, _ b: UInt8) { code.append(a); code.append(b) }
    @inline(__always) func bytes(_ a: UInt8, _ b: UInt8, _ c: UInt8) { code.append(a); code.append(b); code.append(c) }
    func int32(_ v: Int32) {
        let u = UInt32(bitPattern: v)
        for k in 0..<4 { code.append(UInt8(truncatingIfNeeded: u >> UInt32(8 * k))) }
    }
    func int64(_ v: Int64) {
        let u = UInt64(bitPattern: v)
        for k in 0..<8 { code.append(UInt8(truncatingIfNeeded: u >> UInt64(8 * k))) }
    }
    private func reloc(_ type: UInt32, _ symbol: Int32, _ addend: Int64) {
        relocs.append(AsmEmitReloc(offset: Int32(code.count), type: type, symbol: symbol, addend: addend))
        relocBranches.append(Int32(branches.count))
    }

    // MARK: Labels and branches

    func newLabel() -> Int32 { labels.append(Label(raw: -1, branches: 0)); return Int32(labels.count - 1) }
    func newLabels(_ n: Int) { labels.append(copies: n, of: Label(raw: -1, branches: 0)) }
    func bind(_ l: Int32) {
        labels[l] = Label(raw: Int32(code.count), branches: Int32(branches.count))
        marks.append(AsmMark(raw: Int32(code.count), branches: Int32(branches.count), label: l, isAfterEnd: isClosed)); isClosed = false
    }
    func jmp(_ l: Int32) { branches.append(Branch(raw: Int32(code.count), target: l, cc: -1, size: 2, growth: 0)) }
    func jcc(_ cc: UInt8, _ l: Int32) {
        branches.append(Branch(raw: Int32(code.count), target: l, cc: Int8(truncatingIfNeeded: cc), size: 2, growth: 0))
    }
    /// A table of 32-bit offsets from its own start, placed after the code
    /// and named by `label`.
    func jumpTable(_ label: Int32, count: Int) {
        labels[label].raw = -2
        tables.append(label); tables.append(Int32(count))
    }
    func jumpTableEntry(_ target: Int32) { tables.append(target) }

    /// Final offset of a label (after finish()).
    func offset(of l: Int32) -> Int {
        let x = labels[l]
        return Int(x.raw) + growth(before: x.branches)
    }
    private func growth(before k: Int32) -> Int {
        if k <= 0 { return 0 }
        let b = branches[k - 1]
        return Int(b.growth) + Int(b.size)
    }

    /// Relax the branches and build the final bytes. False if a label was
    /// never bound (a bug in the caller) or the code is over 1 GiB.
    func finish() -> Bool {
        for i in 0..<labels.count where labels.base[i].raw == -1 { return false }
        guard code.count < 1 << 30 else { return false }
        let n = branches.count
        let b = branches.base
        // A branch to the very next instruction goes away.
        for i in 0..<n {
            let l = labels[b[i].target]
            if l.raw == b[i].raw && Int(l.branches) == i + 1 { b[i].size = 0 }
        }
        var round = 0
        while true {
            var total: Int32 = 0
            for i in 0..<n { b[i].growth = total; total += Int32(b[i].size) }
            var changed = false
            for i in 0..<n where b[i].size == 2 {
                let l = labels[b[i].target]
                let to = Int(l.raw) + growth(before: l.branches)
                let from = Int(b[i].raw) + Int(b[i].growth) + 2
                let d = to - from
                // Growth is monotone, so this ends; after a few rounds take a
                // margin so that long cascades don't cost a pass each.
                let slack = round < 6 ? 0 : 48
                if d < -128 + slack || d > 127 - slack {
                    b[i].size = b[i].cc < 0 ? 5 : 6
                    changed = true
                }
            }
            if !changed { break }
            round += 1
        }
        // Lay the bytes out with the branches in place.
        out.removeAll()
        var at = 0
        for i in 0..<n {
            let br = b[i]
            out.append(code.base + at, Int(br.raw) - at)
            at = Int(br.raw)
            if br.size == 0 { continue }
            let to = offset(of: br.target)
            let d = Int32(truncatingIfNeeded: to - (out.count + Int(br.size)))
            if br.size == 2 {
                out.append(br.cc < 0 ? 0xeb : 0x70 + UInt8(br.cc))
                out.append(UInt8(truncatingIfNeeded: d))
            } else {
                if br.cc < 0 { out.append(0xe9) } else { out.append(0x0f); out.append(0x80 + UInt8(br.cc)) }
                put32(d)
            }
        }
        out.append(code.base + at, code.count - at)
        for i in 0..<relocs.count {
            relocs.base[i].offset += Int32(growth(before: relocBranches[i]))
        }
        // Jump tables.
        var t = 0
        while t < tables.count {
            let label = tables[t], cnt = Int(tables[t + 1])
            while out.count & 3 != 0 { out.append(0xcc) }
            let start = out.count
            labels[label] = Label(raw: Int32(start), branches: 0)
            for k in 0..<cnt { put32(Int32(offset(of: tables[t + 2 + k]) - start)) }
            t += 2 + cnt
        }
        for i in 0..<labelRefs.count {
            let r = labelRefs[i]
            let p = Int(r.raw) + growth(before: r.branches)
            let v = UInt32(bitPattern: Int32(offset(of: r.label) - p) - r.adjust)
            for k in 0..<4 { out[p + k] = UInt8(truncatingIfNeeded: v >> UInt32(8 * k)) }
        }
        code.removeAll()
        code.append(out.base, out.count)
        return true
    }
    private func put32(_ v: Int32) {
        let u = UInt32(bitPattern: v)
        for k in 0..<4 { out.append(UInt8(truncatingIfNeeded: u >> UInt32(8 * k))) }
    }

    // MARK: The general form

    /// [prefix] [REX] [0F [38|3A]] opcode ModRM [SIB] [disp]. `size` is the
    /// operand size (2 adds 0x66, 8 adds REX.W, 1 checks for %spl and co.);
    /// `tail` is how many immediate bytes follow (for %rip-relative operands).
    @inline(__always)
    func form(size: Int, prefix: UInt8 = 0, map: UInt8 = 0, _ opcode: UInt8, reg: Int, _ rm: AsmRM,
              tail: Int = 0, regIsByte: Bool = false, rmIsByte: Bool = false) {
        if rm.seg != 0 { code.append(rm.seg) }
        if size == 2 { code.append(0x66) }
        if prefix != 0 { code.append(prefix) }
        var rex: UInt8 = size == 8 ? 8 : 0
        if reg & 8 != 0 { rex |= 4 }
        if rm.base > 7 { rex |= 1 }
        if rm.index > 7 { rex |= 2 }
        if rex != 0 || (regIsByte && reg > 3) || (rmIsByte && rm.isReg && rm.base > 3) { code.append(0x40 | rex) }
        if map != 0 { code.append(0x0f); if map == 2 { code.append(0x38) } else if map == 3 { code.append(0x3a) } }
        code.append(opcode)
        let r = UInt8(truncatingIfNeeded: reg & 7) << 3
        if rm.isReg { code.append(0xc0 | r | (UInt8(bitPattern: rm.base) & 7)); return }
        memory(r, rm, tail)
    }

    private func memory(_ r: UInt8, _ rm: AsmRM, _ tail: Int) {
        if rm.base == -2 {
            code.append(r | 5)
            if rm.label >= 0 {
                labelRefs.append(LabelRef(raw: Int32(code.count), branches: Int32(branches.count), label: rm.label,
                                          adjust: Int32(4 + tail)))
            } else if rm.symbol >= 0 {
                reloc(asmR_X86_64_PC32, rm.symbol, Int64(rm.disp) - 4 - Int64(tail))
            }
            int32(0)
            return
        }
        if rm.base == -1 {
            code.append(r | 4)
            let idx: UInt8 = rm.index < 0 ? 4 : UInt8(bitPattern: rm.index) & 7
            code.append((rm.index < 0 ? 0 : rm.scale << 6) | (idx << 3) | 5)
            int32(rm.disp)
            return
        }
        let b = UInt8(bitPattern: rm.base) & 7
        let mod: UInt8 = rm.disp == 0 && b != 5 ? 0 : (rm.disp >= -128 && rm.disp <= 127 ? 0x40 : 0x80)
        if rm.index >= 0 || b == 4 {
            code.append(mod | r | 4)
            let idx: UInt8 = rm.index < 0 ? 4 : UInt8(bitPattern: rm.index) & 7
            code.append((rm.index < 0 ? 0 : rm.scale << 6) | (idx << 3) | b)
        } else {
            code.append(mod | r | b)
        }
        if mod == 0x40 { code.append(UInt8(truncatingIfNeeded: rm.disp)) } else if mod == 0x80 { int32(rm.disp) }
    }

    // MARK: Integer instructions
    // Sizes are 1, 2, 4 or 8 bytes. `op` digits: add 0, or 1, adc 2, sbb 3,
    // and 4, sub 5, xor 6, cmp 7.

    /// `op src, dst` with the register as the source.
    func alu(_ op: UInt8, _ size: Int, _ dst: AsmRM, _ src: Int) {
        form(size: size, (size == 1 ? 0 : 1) + op * 8, reg: src, dst, regIsByte: size == 1, rmIsByte: size == 1)
    }
    /// `op src, dst` with a register destination.
    func aluLoad(_ op: UInt8, _ size: Int, _ dst: Int, _ src: AsmRM) {
        form(size: size, (size == 1 ? 2 : 3) + op * 8, reg: dst, src, regIsByte: size == 1, rmIsByte: size == 1)
    }
    /// `op $imm, dst`; the immediate is sign-extended for size 8.
    func aluImm(_ op: UInt8, _ size: Int, _ dst: AsmRM, _ imm: Int32) {
        if size == 1 {
            if dst.isReg && dst.base == 0 { bytes(4 + op * 8, UInt8(truncatingIfNeeded: imm)); return }
            form(size: 1, 0x80, reg: Int(op), dst, tail: 1, rmIsByte: true)
            byte(UInt8(truncatingIfNeeded: imm))
            return
        }
        let v = size == 2 ? Int32(Int16(truncatingIfNeeded: imm)) : imm
        if v >= -128 && v <= 127 {
            form(size: size, 0x83, reg: Int(op), dst, tail: 1)
            byte(UInt8(truncatingIfNeeded: v))
            return
        }
        if dst.isReg && dst.base == 0 {
            if size == 2 { byte(0x66) } else if size == 8 { byte(0x48) }
            byte(5 + op * 8)
        } else {
            form(size: size, 0x81, reg: Int(op), dst, tail: size == 2 ? 2 : 4)
        }
        if size == 2 { bytes(UInt8(truncatingIfNeeded: v), UInt8(truncatingIfNeeded: v >> 8)) } else { int32(v) }
    }
    func test(_ size: Int, _ a: AsmRM, _ b: Int) {
        form(size: size, size == 1 ? 0x84 : 0x85, reg: b, a, regIsByte: size == 1, rmIsByte: size == 1)
    }
    func testImm(_ size: Int, _ a: AsmRM, _ imm: Int32) {
        if a.isReg && a.base == 0 {
            if size == 2 { byte(0x66) } else if size == 8 { byte(0x48) }
            byte(size == 1 ? 0xa8 : 0xa9)
        } else {
            form(size: size, size == 1 ? 0xf6 : 0xf7, reg: 0, a, tail: min(size, 4), rmIsByte: size == 1)
        }
        if size == 1 { byte(UInt8(truncatingIfNeeded: imm)) }
        else if size == 2 { bytes(UInt8(truncatingIfNeeded: imm), UInt8(truncatingIfNeeded: imm >> 8)) }
        else { int32(imm) }
    }
    func mov(_ size: Int, _ dst: AsmRM, _ src: Int) {
        form(size: size, size == 1 ? 0x88 : 0x89, reg: src, dst, regIsByte: size == 1, rmIsByte: size == 1)
    }
    func movLoad(_ size: Int, _ dst: Int, _ src: AsmRM) {
        form(size: size, size == 1 ? 0x8a : 0x8b, reg: dst, src, regIsByte: size == 1, rmIsByte: size == 1)
    }
    /// `mov $imm, mem`, sign-extended for size 8.
    func movImm(_ size: Int, _ dst: AsmRM, _ imm: Int32) {
        form(size: size, size == 1 ? 0xc6 : 0xc7, reg: 0, dst, tail: min(size, 4), rmIsByte: size == 1)
        if size == 1 { byte(UInt8(truncatingIfNeeded: imm)) }
        else if size == 2 { bytes(UInt8(truncatingIfNeeded: imm), UInt8(truncatingIfNeeded: imm >> 8)) }
        else { int32(imm) }
    }
    /// The shortest mov of a 64-bit constant into a register (flags kept).
    func movConst(_ dst: Int, _ v: Int64) {
        if v >= 0 && v <= 0xffff_ffff {
            if dst > 7 { byte(0x41) }
            byte(0xb8 + UInt8(dst & 7))
            int32(Int32(truncatingIfNeeded: v))
        } else if v >= -0x8000_0000 && v < 0 {
            movImm(8, .reg(dst), Int32(truncatingIfNeeded: v))
        } else {
            movAbs(dst, v)
        }
    }
    func movAbs(_ dst: Int, _ v: Int64) {
        bytes(dst > 7 ? 0x49 : 0x48, 0xb8 + UInt8(dst & 7))
        int64(v)
    }
    /// `movabs $symbol + addend, dst`.
    func movAbs(_ dst: Int, symbol: Int32, _ addend: Int64) {
        bytes(dst > 7 ? 0x49 : 0x48, 0xb8 + UInt8(dst & 7))
        reloc(asmR_X86_64_64, symbol, addend)
        int64(0)
    }
    /// movzx to 32 bits (which clears the upper half too).
    func movzx(from size: Int, _ dst: Int, _ src: AsmRM) {
        if size >= 4 { movLoad(size, dst, src); return }
        form(size: 4, map: 1, size == 1 ? 0xb6 : 0xb7, reg: dst, src, rmIsByte: size == 1)
    }
    /// movsx from 1, 2 or 4 bytes to `to` (4 or 8).
    func movsx(from size: Int, to: Int, _ dst: Int, _ src: AsmRM) {
        if size >= to { movLoad(to, dst, src); return }
        if size == 4 { form(size: 8, 0x63, reg: dst, src); return }
        form(size: to, map: 1, size == 1 ? 0xbe : 0xbf, reg: dst, src, rmIsByte: size == 1)
    }
    func lea(_ size: Int, _ dst: Int, _ src: AsmRM) { form(size: size, 0x8d, reg: dst, src) }
    /// not 2, neg 3, mul 4, imul 5, div 6, idiv 7.
    func unary(_ op: UInt8, _ size: Int, _ rm: AsmRM) {
        form(size: size, size == 1 ? 0xf6 : 0xf7, reg: Int(op), rm, rmIsByte: size == 1)
    }
    func incdec(dec: Bool, _ size: Int, _ rm: AsmRM) {
        form(size: size, size == 1 ? 0xfe : 0xff, reg: dec ? 1 : 0, rm, rmIsByte: size == 1)
    }
    func imul(_ size: Int, _ dst: Int, _ src: AsmRM) { form(size: size, map: 1, 0xaf, reg: dst, src) }
    func imulImm(_ size: Int, _ dst: Int, _ src: AsmRM, _ imm: Int32) {
        if imm >= -128 && imm <= 127 {
            form(size: size, 0x6b, reg: dst, src, tail: 1); byte(UInt8(truncatingIfNeeded: imm))
        } else {
            form(size: size, 0x69, reg: dst, src, tail: size == 2 ? 2 : 4)
            if size == 2 { bytes(UInt8(truncatingIfNeeded: imm), UInt8(truncatingIfNeeded: imm >> 8)) } else { int32(imm) }
        }
    }
    /// rol 0, ror 1, rcl 2, rcr 3, shl 4, shr 5, sar 7.
    func shiftImm(_ op: UInt8, _ size: Int, _ rm: AsmRM, _ n: UInt8) {
        if n == 1 { form(size: size, size == 1 ? 0xd0 : 0xd1, reg: Int(op), rm, rmIsByte: size == 1); return }
        form(size: size, size == 1 ? 0xc0 : 0xc1, reg: Int(op), rm, tail: 1, rmIsByte: size == 1)
        byte(n)
    }
    func shiftCL(_ op: UInt8, _ size: Int, _ rm: AsmRM) {
        form(size: size, size == 1 ? 0xd2 : 0xd3, reg: Int(op), rm, rmIsByte: size == 1)
    }
    func shiftDouble(left: Bool, _ size: Int, _ dst: AsmRM, _ src: Int, imm: UInt8?) {
        if let n = imm {
            form(size: size, map: 1, left ? 0xa4 : 0xac, reg: src, dst, tail: 1); byte(n)
        } else {
            form(size: size, map: 1, left ? 0xa5 : 0xad, reg: src, dst)
        }
    }
    func bswap(_ size: Int, _ r: Int) {
        let rex: UInt8 = (size == 8 ? 8 : 0) | (r > 7 ? 1 : 0)
        if rex != 0 { byte(0x40 | rex) }
        bytes(0x0f, 0xc8 + UInt8(r & 7))
    }
    /// bsf 0xbc / bsr 0xbd with prefix 0; tzcnt, lzcnt and popcnt (0xb8) with 0xf3.
    func bitScan(_ opcode: UInt8, prefix: UInt8, _ size: Int, _ dst: Int, _ src: AsmRM) {
        form(size: size, prefix: prefix, map: 1, opcode, reg: dst, src)
    }
    func bt(_ size: Int, _ rm: AsmRM, _ bit: Int) { form(size: size, map: 1, 0xa3, reg: bit, rm) }
    /// bt; `digit` 5: bts, 6: btr, 7: btc.
    func btImm(_ size: Int, _ rm: AsmRM, _ bit: UInt8, digit: Int = 4) { form(size: size, map: 1, 0xba, reg: digit, rm, tail: 1); byte(bit) }
    func setcc(_ cc: UInt8, _ rm: AsmRM) { form(size: 4, map: 1, 0x90 + cc, reg: 0, rm, rmIsByte: true) }
    func cmov(_ cc: UInt8, _ size: Int, _ dst: Int, _ src: AsmRM) { form(size: size, map: 1, 0x40 + cc, reg: dst, src) }
    /// cdq (4) or cqo (8).
    func signExtendAcc(_ size: Int) { if size == 8 { byte(0x48) }; byte(0x99) }
    func push(_ r: Int) { if r > 7 { byte(0x41) }; byte(0x50 + UInt8(r & 7)) }
    func pop(_ r: Int) { if r > 7 { byte(0x41) }; byte(0x58 + UInt8(r & 7)) }
    func push(_ m: AsmRM) { form(size: 4, 0xff, reg: 6, m) }
    func pop(_ m: AsmRM) { form(size: 4, 0x8f, reg: 0, m) }
    func pushImm(_ v: Int32) {
        if v >= -128 && v <= 127 { bytes(0x6a, UInt8(truncatingIfNeeded: v)) } else { byte(0x68); int32(v) }
    }
    func xchg(_ size: Int, _ rm: AsmRM, _ r: Int) {
        if size > 1 && rm.isReg && (rm.base == 0 || r == 0) && !(size == 4 && rm.base == 0 && r == 0) {
            let o = rm.base == 0 ? r : Int(rm.base)
            let rex: UInt8 = (size == 8 ? 8 : 0) | (o > 7 ? 1 : 0)
            if size == 2 { byte(0x66) }
            if rex != 0 { byte(0x40 | rex) }
            byte(0x90 + UInt8(o & 7))
            return
        }
        form(size: size, size == 1 ? 0x86 : 0x87, reg: r, rm, regIsByte: size == 1, rmIsByte: size == 1)
    }
    func cmpxchg(_ size: Int, _ rm: AsmRM, _ r: Int) {
        form(size: size, map: 1, size == 1 ? 0xb0 : 0xb1, reg: r, rm, regIsByte: size == 1, rmIsByte: size == 1)
    }
    func xadd(_ size: Int, _ rm: AsmRM, _ r: Int) {
        form(size: size, map: 1, size == 1 ? 0xc0 : 0xc1, reg: r, rm, regIsByte: size == 1, rmIsByte: size == 1)
    }
    func lock() { byte(0xf0) }
    func ret() { byte(0xc3) }
    func ud2() { bytes(0x0f, 0x0b) }
    func call(symbol: Int32) { byte(0xe8); reloc(asmR_X86_64_PLT32, symbol, -4); int32(0) }
    func jmp(symbol: Int32) { byte(0xe9); reloc(asmR_X86_64_PLT32, symbol, -4); int32(0) }
    func jcc(_ cc: UInt8, symbol: Int32) { bytes(0x0f, 0x80 + cc); reloc(asmR_X86_64_PLT32, symbol, -4); int32(0) }
    func call(_ rm: AsmRM) { form(size: 4, 0xff, reg: 2, rm) }
    func jmp(_ rm: AsmRM) { form(size: 4, 0xff, reg: 4, rm) }

    // MARK: SSE

    /// Any `prefix 0F opcode` SSE instruction, register destination (or the
    /// store forms, with the register as the source).
    func sse(_ prefix: UInt8, _ opcode: UInt8, _ reg: Int, _ rm: AsmRM, wide: Bool = false, tail: Int = 0) {
        form(size: wide ? 8 : 4, prefix: prefix, map: 1, opcode, reg: reg, rm, tail: tail)
    }
    /// roundss/roundsd (SSE4.1): mode 0 nearest even, 1 floor, 2 ceil, 3 trunc.
    func round(_ size: Int, _ dst: Int, _ src: AsmRM, mode: UInt8) {
        form(size: 4, prefix: 0x66, map: 3, size == 4 ? 0x0a : 0x0b, reg: dst, src, tail: 1)
        byte(mode | 8)
    }
    /// movd/movq between a general register (or memory) and %xmm.
    func movGX(_ size: Int, _ x: Int, _ g: AsmRM) {
        if size == 8 && !g.isReg { sse(0xf3, 0x7e, x, g) } else { sse(0x66, 0x6e, x, g, wide: size == 8) }
    }
    func movXG(_ size: Int, _ g: AsmRM, _ x: Int) {
        if size == 8 && !g.isReg { sse(0x66, 0xd6, x, g) } else { sse(0x66, 0x7e, x, g, wide: size == 8) }
    }
}
