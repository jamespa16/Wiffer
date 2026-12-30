// A small x86-64 interpreter for the instructions the back end emits, plus
// what clang needs for the C programs that check the interpreter itself
// (fixtures/xcheck.c). It is stricter than a CPU:
//
// - reading a flag that the architecture leaves undefined is an error;
// - so is touching stack memory below rsp (there is no red zone);
// - so is a call with rsp not 16-byte aligned, and a misaligned movaps.

enum XStop: Equatable {
    case running, returned, trapped, stepLimit
    case error(String)
}

final class XMachine {
    let r = UnsafeMutablePointer<UInt64>.allocate(capacity: 16)
    let xl = UnsafeMutablePointer<UInt64>.allocate(capacity: 16)
    let xh = UnsafeMutablePointer<UInt64>.allocate(capacity: 16)
    var rip: UInt64 = 0
    var cf = false, zf = false, sf = false, of = false, pf = false
    var df = false
    /// What rdtsc returns: it goes up by the same every time.
    private var clock: UInt64 = 0
    /// Undefined flags: 1 cf, 2 zf, 4 sf, 8 of, 16 pf.
    var undef: UInt8 = 0
    let mem: UnsafeMutableRawPointer
    let base: UInt64, size: UInt64
    var stackLow: UInt64 = 0, stackHigh: UInt64 = 0
    /// Code from another compiler: it may use the 128 bytes below rsp, and it relies on
    /// bsf and bsr of 0 leaving their destination alone, as processors do.
    var foreign = false
    private var redZone: UInt64 { foreign ? 128 : 0 }
    var stop = XStop.running
    var steps = 0
    /// How often the instruction at base + k was executed, for k below profileSize.
    var profile: UnsafeMutablePointer<UInt32>? = nil
    var profileSize: UInt64 = 0
    /// Writes in this range are recorded as (offset, size, value, address of the instruction).
    var traceFrom: UInt64 = 0, traceTo: UInt64 = 0
    var trace: [(UInt64, Int, UInt64, UInt64)] = []
    private var at: UInt64 = 0
    var mxcsr: UInt32 = 0x1f80
    static let returnTo: UInt64 = 0xdead_0000

    /// Guest memory [base, base + size), the last `stack` bytes of it the stack.
    init(base: UInt64, size: Int, stack: Int) {
        self.base = base; self.size = UInt64(size)
        mem = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 4096)
        mem.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        for i in 0..<16 { r[i] = 0; xl[i] = 0; xh[i] = 0 }
        stackHigh = base + UInt64(size); stackLow = stackHigh - UInt64(stack)
    }
    deinit { mem.deallocate(); r.deallocate(); xl.deallocate(); xh.deallocate() }

    func fail(_ s: String) { if stop == .running { stop = .error("\(s) at \(hex64(rip))") } }

    // MARK: Memory

    @inline(__always) func check(_ a: UInt64, _ n: UInt64) -> Bool {
        if a < base || a &+ n > base &+ size || a &+ n < a { fail("bad address \(hex64(a))"); return false }
        if a >= stackLow && a &+ redZone < r[4] { fail("access below rsp: \(hex64(a))"); return false }
        return true
    }
    func read(_ a: UInt64, _ n: Int) -> UInt64 {
        if !check(a, UInt64(n)) { return 0 }
        let p = mem + Int(a - base)
        switch n {
        case 1: return UInt64(p.load(as: UInt8.self))
        case 2: return UInt64(p.loadUnaligned(as: UInt16.self))
        case 4: return UInt64(p.loadUnaligned(as: UInt32.self))
        default: return p.loadUnaligned(as: UInt64.self)
        }
    }
    func write(_ a: UInt64, _ n: Int, _ v: UInt64) {
        if !check(a, UInt64(n)) { return }
        if a >= traceFrom && a < traceTo { trace.append((a - traceFrom, n, v & mask(n), at)) }
        let p = mem + Int(a - base)
        switch n {
        case 1: p.storeBytes(of: UInt8(truncatingIfNeeded: v), as: UInt8.self)
        case 2: p.storeBytes(of: UInt16(truncatingIfNeeded: v), as: UInt16.self)
        case 4: p.storeBytes(of: UInt32(truncatingIfNeeded: v), as: UInt32.self)
        default: p.storeBytes(of: v, as: UInt64.self)
        }
    }
    func load(_ bytes: [UInt8], at a: UInt64) {
        if a < base || a + UInt64(bytes.count) > base + size { fail("image does not fit"); return }
        for (i, b) in bytes.enumerated() { (mem + Int(a - base) + i).storeBytes(of: b, as: UInt8.self) }
    }

    /// Map the PT_LOAD segments of a linked ELF. Returns false if it isn't one.
    func loadELF(_ f: [UInt8]) -> Bool {
        func u(_ at: Int, _ n: Int) -> UInt64 {
            var v: UInt64 = 0
            for k in 0..<n where at + k < f.count { v |= UInt64(f[at + k]) << UInt64(8 * k) }
            return v
        }
        if f.count < 64 || f[0] != 0x7f { return false }
        let ph = Int(u(32, 8)), n = Int(u(56, 2))
        for i in 0..<n where u(ph + 56 * i, 4) == 1 {
            let p = ph + 56 * i
            let off = Int(u(p + 8, 8)), va = u(p + 16, 8), fs = Int(u(p + 32, 8))
            load(Array(f[off..<(off + fs)]), at: va)
        }
        return stop == .running
    }

    // MARK: Registers

    @inline(__always) func getReg(_ i: Int, _ n: Int, rex: Bool) -> UInt64 {
        switch n {
        case 1: return !rex && i >= 4 && i < 8 ? (r[i - 4] >> 8) & 0xff : r[i] & 0xff
        case 2: return r[i] & 0xffff
        case 4: return r[i] & 0xffff_ffff
        default: return r[i]
        }
    }
    @inline(__always) func setReg(_ i: Int, _ n: Int, _ v: UInt64, rex: Bool) {
        switch n {
        case 1:
            if !rex && i >= 4 && i < 8 { r[i - 4] = r[i - 4] & ~0xff00 | (v & 0xff) << 8 } else { r[i] = r[i] & ~0xff | v & 0xff }
        case 2: r[i] = r[i] & ~0xffff | v & 0xffff
        case 4: r[i] = v & 0xffff_ffff
        default: r[i] = v
        }
    }

    // MARK: Decoding

    struct RM { var isReg = true; var reg = 0; var addr: UInt64 = 0 }
    private var rex: UInt8 = 0, hasRex = false, seg: UInt8 = 0
    private var regField = 0

    @inline(__always) private func fetch(_ n: Int) -> UInt64 {
        if rip < base || rip &+ UInt64(n) > base &+ size { fail("jump to nowhere"); return 0 }
        let p = mem + Int(rip - base)
        rip += UInt64(n)
        switch n {
        case 1: return UInt64(p.load(as: UInt8.self))
        case 2: return UInt64(p.loadUnaligned(as: UInt16.self))
        case 4: return UInt64(p.loadUnaligned(as: UInt32.self))
        default: return p.loadUnaligned(as: UInt64.self)
        }
    }
    private func imm(_ n: Int) -> UInt64 {
        switch n {
        case 1: return UInt64(bitPattern: Int64(Int8(truncatingIfNeeded: fetch(1))))
        case 2: return UInt64(bitPattern: Int64(Int16(truncatingIfNeeded: fetch(2))))
        default: return UInt64(bitPattern: Int64(Int32(truncatingIfNeeded: fetch(4))))
        }
    }
    private func modrm(tail: Int = 0) -> RM {
        let b = Int(fetch(1)), mod = b >> 6
        regField = (b >> 3) & 7 | (rex & 4 != 0 ? 8 : 0)
        var low = b & 7
        if mod == 3 { return RM(isReg: true, reg: low | (rex & 1 != 0 ? 8 : 0)) }
        var a: UInt64 = 0
        if low == 4 {
            let s = Int(fetch(1))
            let idx = (s >> 3) & 7 | (rex & 2 != 0 ? 8 : 0)
            if idx != 4 { a = r[idx] << UInt64(s >> 6) }
            low = s & 7
            if low == 5 && mod == 0 { a = a &+ imm(4) } else { a = a &+ r[low | (rex & 1 != 0 ? 8 : 0)] }
        } else if low == 5 && mod == 0 {
            let d = imm(4)
            a = rip &+ d &+ UInt64(tail)
        } else { a = r[low | (rex & 1 != 0 ? 8 : 0)] }
        if mod == 1 { a = a &+ imm(1) } else if mod == 2 { a = a &+ imm(4) }
        return RM(isReg: false, addr: a)
    }
    private func get(_ m: RM, _ n: Int) -> UInt64 { m.isReg ? getReg(m.reg, n, rex: hasRex) : read(m.addr, n) }
    private func set(_ m: RM, _ n: Int, _ v: UInt64) { if m.isReg { setReg(m.reg, n, v, rex: hasRex) } else { write(m.addr, n, v) } }

    // MARK: Flags

    private func mask(_ n: Int) -> UInt64 { n == 8 ? ~0 : (1 << UInt64(8 * n)) - 1 }
    private func sign(_ v: UInt64, _ n: Int) -> Bool { v >> UInt64(8 * n - 1) & 1 != 0 }
    private func szp(_ v: UInt64, _ n: Int) {
        let x = v & mask(n)
        zf = x == 0; sf = sign(x, n); pf = (x & 0xff).nonzeroBitCount & 1 == 0
        undef &= ~22
    }
    func condition(_ cc: UInt8) -> Bool {
        let needs: UInt8
        var v: Bool
        switch cc >> 1 {
        case 0: needs = 8; v = of
        case 1: needs = 1; v = cf
        case 2: needs = 2; v = zf
        case 3: needs = 3; v = cf || zf
        case 4: needs = 4; v = sf
        case 5: needs = 16; v = pf
        case 6: needs = 12; v = sf != of
        default: needs = 14; v = zf || sf != of
        }
        if undef & needs != 0 { fail("condition \(cc) reads undefined flags") }
        if cc & 1 != 0 { v.toggle() }
        return v
    }
    private func addFlags(_ a: UInt64, _ b: UInt64, _ c: UInt64, _ n: Int) -> UInt64 {
        let m = mask(n), x = a & m, y = b & m
        let s = (x &+ y &+ c) & m
        cf = n == 8 ? (s < x || (c == 1 && s == x)) : (x + y + c) > m
        of = sign((x ^ s) & (y ^ s), n)
        undef = 0
        szp(s, n)
        return s
    }
    private func subFlags(_ a: UInt64, _ b: UInt64, _ c: UInt64, _ n: Int) -> UInt64 {
        let m = mask(n), x = a & m, y = b & m
        let s = (x &- y &- c) & m
        cf = x < y || (c == 1 && x == y)
        of = sign((x ^ y) & (x ^ s), n)
        undef = 0
        szp(s, n)
        return s
    }
    private func logic(_ v: UInt64, _ n: Int) -> UInt64 {
        cf = false; of = false; undef = 0
        szp(v, n)
        return v & mask(n)
    }
    /// nil: no write-back (cmp).
    private func alu(_ op: Int, _ a: UInt64, _ b: UInt64, _ n: Int) -> UInt64? {
        switch op {
        case 0: return addFlags(a, b, 0, n)
        case 1: return logic(a | b, n)
        case 2: if undef & 1 != 0 { fail("adc reads undefined carry") }; return addFlags(a, b, cf ? 1 : 0, n)
        case 3: if undef & 1 != 0 { fail("sbb reads undefined carry") }; return subFlags(a, b, cf ? 1 : 0, n)
        case 4: return logic(a & b, n)
        case 5: return subFlags(a, b, 0, n)
        case 6: return logic(a ^ b, n)
        default: _ = subFlags(a, b, 0, n); return nil
        }
    }
    private func shift(_ op: Int, _ v0: UInt64, _ count: UInt64, _ n: Int) -> UInt64 {
        let bits = UInt64(8 * n), v = v0 & mask(n)
        let c = count & (n == 8 ? 63 : 31)
        if c == 0 { return v }
        switch op {
        case 0, 1:
            let k = op == 0 ? c % bits : (bits - c % bits) % bits
            let x = k == 0 ? v : (v << k | v >> (bits - k)) & mask(n)
            cf = op == 0 ? x & 1 != 0 : sign(x, n)
            undef = undef & ~1 | 8
            return x
        case 4, 6:
            let x = c >= 64 ? 0 : (v << c) & mask(n)
            cf = c <= bits && (v >> (bits - c)) & 1 != 0
            of = sign(x, n) != cf
            undef = c == 1 ? 0 : 8
            if c > bits { undef |= 1 }
            szp(x, n)
            return x
        case 5:
            let x = v >> c
            cf = (v >> (c - 1)) & 1 != 0
            of = sign(v, n)
            undef = c == 1 ? 0 : 8
            szp(x, n)
            return x
        case 7:
            let s = signExtend(v, n)
            let x = UInt64(bitPattern: s >> Int64(min(c, 63))) & mask(n)
            cf = (s >> Int64(c - 1)) & 1 != 0
            of = false
            undef = c == 1 ? 0 : 8
            szp(x, n)
            return x
        default: fail("rotate through carry"); return 0
        }
    }
    func signExtend(_ v: UInt64, _ n: Int) -> Int64 {
        switch n {
        case 1: return Int64(Int8(truncatingIfNeeded: v))
        case 2: return Int64(Int16(truncatingIfNeeded: v))
        case 4: return Int64(Int32(truncatingIfNeeded: v))
        default: return Int64(bitPattern: v)
        }
    }
    func pushValue(_ v: UInt64) { r[4] &-= 8; write(r[4], 8, v) }
    func popValue() -> UInt64 { let v = read(r[4], 8); r[4] &+= 8; return v }
    private func enter(_ to: UInt64) {
        if r[4] & 15 != 0 { fail("call with rsp misaligned") }
        pushValue(rip)
        rip = to
    }

    // MARK: Running

    /// Call a function: registers are already set up; stops when it returns.
    func call(_ address: UInt64, limit: Int) -> XStop {
        stop = .running
        steps = 0
        pushValue(XMachine.returnTo)
        return go(address, limit: limit)
    }
    /// The `syscall` instruction; nil: not known. A machine that stops sets `stop`.
    var onSyscall: ((XMachine) -> Void)? = nil
    /// Run from an address until something stops the machine; `stop` is `.running` before.
    func go(_ address: UInt64, limit: Int) -> XStop {
        rip = address
        undef = 31
        while stop == .running {
            if rip == XMachine.returnTo { stop = .returned; break }
            if let profile, rip &- base < profileSize { profile[Int(rip - base)] &+= 1 }
            step()
            steps += 1
            if steps > limit { stop = .stepLimit }
        }
        return stop
    }

    private func step() {
        let start = rip
        at = start
        var size = 4, rep: UInt8 = 0, op16 = false
        rex = 0; hasRex = false; seg = 0
        var b = UInt8(fetch(1))
        while true {
            if b == 0x66 { op16 = true } else if b == 0xf2 || b == 0xf3 { rep = b } else if b == 0xf0 || b == 0x2e {} else if b == 0x65 || b == 0x64 { seg = b } else { break }
            b = UInt8(fetch(1))
        }
        if b & 0xf0 == 0x40 { rex = b; hasRex = true; b = UInt8(fetch(1)) }
        if rex & 8 != 0 { size = 8 } else if op16 { size = 2 }
        if stop != .running { return }

        if b == 0x0f { twoByte(size, rep, op16, start); return }
        let wide = b & 1 != 0, n = wide ? size : 1
        switch b {
        case 0x00...0x3f where b & 7 < 6:
            let op = Int(b >> 3)
            switch b & 7 {
            case 0, 1:
                let m = modrm(), a = get(m, n)
                if let v = alu(op, a, getReg(regField, n, rex: hasRex), n) { set(m, n, v) }
            case 2, 3:
                let m = modrm(), x = get(m, n)
                if let v = alu(op, getReg(regField, n, rex: hasRex), x, n) { setReg(regField, n, v, rex: hasRex) }
            default:
                let i = imm(n == 8 ? 4 : n)
                if let v = alu(op, getReg(0, n, rex: true), i, n) { setReg(0, n, v, rex: true) }
            }
        case 0x50...0x57: pushValue(r[Int(b & 7) | (rex & 1 != 0 ? 8 : 0)])
        case 0x58...0x5f: let v = popValue(); r[Int(b & 7) | (rex & 1 != 0 ? 8 : 0)] = v
        case 0x63: let m = modrm(); setReg(regField, size, UInt64(bitPattern: signExtend(get(m, 4), 4)), rex: true)
        case 0x68: pushValue(imm(4))
        case 0x6a: pushValue(imm(1))
        case 0x69, 0x6b:
            let k = b == 0x6b ? 1 : size == 2 ? 2 : 4
            let m = modrm(tail: k), a = get(m, size), i = imm(k)
            setReg(regField, size, imul(a, i, size), rex: true)
        case 0x70...0x7f: let d = imm(1); if condition(b & 15) { rip = rip &+ d }
        case 0x80, 0x81, 0x83:
            let k = b == 0x81 ? min(size, 4) : 1
            let m = modrm(tail: k), a = get(m, n), i = imm(k)
            if let v = alu(regField & 7, a, i, n) { set(m, n, v) }
        case 0x84, 0x85: let m = modrm(); _ = logic(get(m, n) & getReg(regField, n, rex: hasRex), n)
        case 0x86, 0x87:
            let m = modrm(), a = get(m, n), c = getReg(regField, n, rex: hasRex)
            set(m, n, c); setReg(regField, n, a, rex: hasRex)
        case 0x88, 0x89: let m = modrm(); set(m, n, getReg(regField, n, rex: hasRex))
        case 0x8a, 0x8b: let m = modrm(); setReg(regField, n, get(m, n), rex: hasRex)
        case 0x8d: let m = modrm(); setReg(regField, size, m.addr, rex: true)
        case 0x8f:
            // The address is computed after rsp moves.
            r[4] &+= 8
            let m = modrm(), v: UInt64
            r[4] &-= 8; v = read(r[4], 8); r[4] &+= 8
            set(m, 8, v)
        case 0x90...0x97:
            let o = Int(b & 7) | (rex & 1 != 0 ? 8 : 0)
            if o == 0 { break }
            let a = getReg(0, size, rex: true), c = getReg(o, size, rex: true)
            setReg(0, size, c, rex: true); setReg(o, size, a, rex: true)
        case 0x98: setReg(0, size, UInt64(bitPattern: signExtend(r[0], size / 2)), rex: true)
        case 0x99: setReg(2, size, signExtend(r[0], size) < 0 ? ~0 : 0, rex: true)
        case 0xa4, 0xa5, 0xaa, 0xab:
            // movs and stos.
            let step = df ? 0 &- UInt64(n) : UInt64(n)
            var left = rep != 0 ? r[1] : 1
            while left > 0 && stop == .running {
                write(r[7], n, b < 0xa8 ? read(r[6], n) : r[0])
                r[7] &+= step; left -= 1
                if b < 0xa8 { r[6] &+= step }
            }
            if rep != 0 { r[1] = 0 }
        case 0xa6, 0xa7:
            // cmps; repe goes on as long as they are equal, repne until they are.
            let step = df ? 0 &- UInt64(n) : UInt64(n)
            while (rep == 0 || r[1] > 0) && stop == .running {
                _ = subFlags(read(r[6], n), read(r[7], n), 0, n)
                r[6] &+= step; r[7] &+= step
                if rep == 0 { break }
                r[1] &-= 1
                if zf != (rep == 0xf3) { break }
            }
        case 0xfc: df = false
        case 0xfd: df = true
        case 0xa8, 0xa9: let i = imm(n == 8 ? 4 : n); _ = logic(getReg(0, n, rex: true) & i, n)
        case 0xb0...0xb7: let v = fetch(1); setReg(Int(b & 7) | (rex & 1 != 0 ? 8 : 0), 1, v, rex: hasRex)
        case 0xb8...0xbf: let v = fetch(size); setReg(Int(b & 7) | (rex & 1 != 0 ? 8 : 0), size, v, rex: true)
        case 0xc0, 0xc1:
            let m = modrm(tail: 1), c = fetch(1)
            set(m, n, shift(regField & 7, get(m, n), c, n))
        case 0xd0, 0xd1: let m = modrm(); set(m, n, shift(regField & 7, get(m, n), 1, n))
        case 0xd2, 0xd3: let m = modrm(); set(m, n, shift(regField & 7, get(m, n), r[1] & 0xff, n))
        case 0xc3: rip = popValue()
        case 0xc6, 0xc7:
            let k = min(n, 4)
            let m = modrm(tail: k); set(m, n, imm(k))
        case 0xc9: r[4] = r[5]; r[5] = popValue()
        case 0xe8: let d = imm(4); enter(rip &+ d)
        case 0xe9: let d = imm(4); rip = rip &+ d
        case 0xeb: let d = imm(1); rip = rip &+ d
        case 0xf6, 0xf7:
            // test has an immediate; the others don't: peek at the digit.
            let digit = (mem + Int(rip - base)).load(as: UInt8.self) >> 3 & 7
            let m = modrm(tail: digit < 2 ? min(n, 4) : 0), a = get(m, n)
            switch digit {
            case 0, 1: _ = logic(a & imm(min(n, 4)), n)
            case 2: set(m, n, ~a)
            case 3: let v = subFlags(0, a, 0, n); set(m, n, v)
            case 4, 5: multiply(a, n, signed: digit == 5)
            default: divide(a, n, signed: digit == 7)
            }
        case 0xf8: cf = false; undef &= ~1
        case 0xf9: cf = true; undef &= ~1
        case 0xfe, 0xff:
            let digit = (mem + Int(rip - base)).load(as: UInt8.self) >> 3 & 7
            let m = modrm()
            switch digit {
            case 0, 1:
                let c = cf, u = undef & 1, a = get(m, n)
                let v = digit == 0 ? addFlags(a, 1, 0, n) : subFlags(a, 1, 0, n)
                cf = c; undef |= u
                set(m, n, v)
            case 2: let t = get(m, 8); enter(t)
            case 4: rip = get(m, 8)
            case 6: let v = get(m, 8); pushValue(v)
            default: fail("0xff /\(digit)")
            }
        default: rip = start; fail("unknown opcode \(hex64(UInt64(b)))")
        }
    }

    private func imul(_ a: UInt64, _ b: UInt64, _ n: Int) -> UInt64 {
        let p = signExtend(a, n).multipliedFullWidth(by: signExtend(b, n))
        let v = p.low & mask(n)
        let s = signExtend(v, n)
        cf = n == 8 ? p.high != s >> 63 : Int64(bitPattern: p.low) != s
        of = cf; undef = 22
        return v
    }
    private func multiply(_ a: UInt64, _ n: Int, signed: Bool) {
        let x = getReg(0, n, rex: true)
        let lo: UInt64, hi: UInt64
        if signed {
            let p = signExtend(x, n).multipliedFullWidth(by: signExtend(a, n))
            lo = p.low; hi = UInt64(bitPattern: p.high)
        } else {
            let p = x.multipliedFullWidth(by: a)
            lo = p.low; hi = p.high
        }
        let l = lo & mask(n), h = n == 8 ? hi : (lo >> UInt64(8 * n)) & mask(n)
        if n == 1 { setReg(0, 2, h << 8 | l, rex: true) } else { setReg(0, n, l, rex: true); setReg(2, n, h, rex: true) }
        cf = signed ? h != (sign(l, n) ? mask(n) : 0) : h != 0
        of = cf; undef = 22
    }
    private func divide(_ d: UInt64, _ n: Int, signed: Bool) {
        undef = 31
        if d == 0 { stop = .trapped; return }
        if n == 1 {
            // ax by an 8-bit divisor: al the quotient, ah the remainder.
            let ax = r[0] & 0xffff, q: UInt64, m: UInt64
            if signed {
                let num = signExtend(ax, 2), den = signExtend(d, 1), x = num / den
                if x < -128 || x > 127 { stop = .trapped; return }
                q = UInt64(bitPattern: x); m = UInt64(bitPattern: num % den)
            } else {
                q = ax / d; m = ax % d
                if q > 255 { stop = .trapped; return }
            }
            setReg(0, 2, (m & 255) << 8 | q & 255, rex: true)
            return
        }
        let lo = getReg(0, n, rex: true), hi = getReg(2, n, rex: true)
        if signed {
            let num = signExtend(lo, n), den = signExtend(d, n)
            if hi != (num < 0 ? mask(n) : 0) { fail("idiv without sign extension"); return }
            if den == -1 && num == signExtend(1 << UInt64(8 * n - 1), n) { stop = .trapped; return }
            setReg(0, n, UInt64(bitPattern: num / den), rex: true); setReg(2, n, UInt64(bitPattern: num % den), rex: true)
        } else {
            if hi >= d { stop = .trapped; return }
            if hi != 0 {
                if n != 8 { fail("div with edx != 0"); return }
                let r = d.dividingFullWidth((hi, lo))
                setReg(0, n, r.quotient, rex: true); setReg(2, n, r.remainder, rex: true)
                return
            }
            setReg(0, n, lo / d, rex: true); setReg(2, n, lo % d, rex: true)
        }
    }

    // MARK: 0F

    private func twoByte(_ size: Int, _ rep: UInt8, _ op16: Bool, _ start: UInt64) {
        let b = UInt8(fetch(1))
        let n = b & 1 != 0 ? size : 1
        switch b {
        case 0x0b: rip = start; stop = .trapped
        case 0x05:
            guard let f = onSyscall else { fail("syscall"); return }
            r[1] = rip; r[11] = 0x202
            f(self)
        case 0x18, 0x1f: _ = modrm()         // prefetch, nop
        case 0x31: clock &+= 1000; r[0] = clock & 0xffff_ffff; r[2] = clock >> 32
        case 0x40...0x4f:
            let m = modrm(), v = get(m, size)
            if condition(b & 15) { setReg(regField, size, v, rex: true) } else if size == 4 { r[regField] &= 0xffff_ffff }
        case 0x80...0x8f: let d = imm(4); if condition(b & 15) { rip = rip &+ d }
        case 0x90...0x9f: let m = modrm(); set(m, 1, condition(b & 15) ? 1 : 0)
        case 0xa3, 0xab, 0xb3, 0xbb, 0xba:
            let m = modrm(tail: b == 0xba ? 1 : 0)
            let op = b == 0xba ? regField & 7 : Int(b >> 3 & 7)      // 4 bt, 5 bts, 6 btr, 7 btc
            if op < 4 { fail("bt group"); return }
            let k = b == 0xba ? fetch(1) : getReg(regField, size, rex: true)
            if b != 0xba && !m.isReg { fail("bt mem, reg"); return }
            let old = get(m, size), bit = UInt64(1) << (k & UInt64(size * 8 - 1))
            cf = old & bit != 0
            if op > 4 { set(m, size, op == 5 ? old | bit : op == 6 ? old & ~bit : old ^ bit) }
            undef = undef & 2 | 28
        case 0xa4, 0xa5, 0xac, 0xad:
            let left = b < 0xa8, byImm = b & 1 == 0
            let m = modrm(tail: byImm ? 1 : 0)
            let c = (byImm ? fetch(1) : r[1]) & (size == 8 ? 63 : 31), bits = UInt64(8 * size)
            let d = get(m, size), s = getReg(regField, size, rex: true)
            if c == 0 { set(m, size, d); return }
            if c > bits { fail("shld count"); return }
            let v = left ? (d << c | s >> (bits - c)) & mask(size) : (d >> c | s << (bits - c)) & mask(size)
            cf = left ? d >> (bits - c) & 1 != 0 : d >> (c - 1) & 1 != 0
            undef = 8
            szp(v, size)
            set(m, size, v)
        case 0xa2: r[0] = 0; r[3] = 0; r[1] = 0; r[2] = 0
        case 0xae:
            let m = modrm()
            if m.isReg { return }          // fences
            if regField & 7 == 3 { write(m.addr, 4, UInt64(mxcsr)) } else if regField & 7 == 2 { mxcsr = UInt32(read(m.addr, 4)) }
            else { fail("0f ae") }
        case 0xaf: let m = modrm(); let v = imul(getReg(regField, size, rex: true), get(m, size), size); setReg(regField, size, v, rex: true)
        case 0xb0, 0xb1:
            let m = modrm(), old = get(m, n), new = getReg(regField, n, rex: hasRex)
            _ = subFlags(getReg(0, n, rex: true), old, 0, n)
            if zf { set(m, n, new) } else { setReg(0, n, old, rex: true) }
        case 0xb6, 0xb7: let m = modrm(); setReg(regField, size, get(m, b == 0xb6 ? 1 : 2), rex: true)
        case 0xbe, 0xbf: let m = modrm(), k = b == 0xbe ? 1 : 2; setReg(regField, size, UInt64(bitPattern: signExtend(get(m, k), k)), rex: true)
        case 0xb8:
            let m = modrm()
            let v = UInt64(get(m, size).nonzeroBitCount)
            _ = logic(v, size)
            setReg(regField, size, v, rex: true)
        case 0xbc, 0xbd:
            let m = modrm(), v = get(m, size), bits = UInt64(8 * size)
            if rep == 0xf3 {
                let c = v == 0 ? bits : b == 0xbc ? UInt64(v.trailingZeroBitCount) : UInt64(v.leadingZeroBitCount) - (64 - bits)
                cf = v == 0; zf = c == 0; undef = 28
                setReg(regField, size, c, rex: true)
            } else {
                zf = v == 0; undef = 29
                if v == 0 && foreign { return }
                // The destination is undefined for 0: make that visible.
                let c: UInt64 = v == 0 ? 0x5a5a_5a5a_5a5a_5a5a : b == 0xbc ? UInt64(v.trailingZeroBitCount) : 63 - UInt64(v.leadingZeroBitCount)
                setReg(regField, size, c, rex: true)
            }
        case 0xc0, 0xc1:
            let m = modrm(), old = get(m, n), a = getReg(regField, n, rex: hasRex)
            let v = addFlags(old, a, 0, n)
            setReg(regField, n, old, rex: hasRex)
            set(m, n, v)
        case 0xc8...0xcf:
            let i = Int(b & 7) | (rex & 1 != 0 ? 8 : 0)
            r[i] = size == 8 ? r[i].byteSwapped : UInt64(UInt32(truncatingIfNeeded: r[i]).byteSwapped)
        case 0x3a: round(op16)
        default: sse(b, size, rep, op16, start)
        }
    }

    // MARK: SSE

    private func d(_ v: UInt64) -> Double { Double(bitPattern: v) }
    private func s(_ v: UInt64) -> Float { Float(bitPattern: UInt32(truncatingIfNeeded: v)) }
    private func arith(_ op: UInt8, _ a: UInt64, _ b: UInt64, single: Bool) -> UInt64 {
        if single {
            let x = s(a), y = s(b)
            switch op {
            case 0x58: return UInt64((x + y).bitPattern)
            case 0x59: return UInt64((x * y).bitPattern)
            case 0x5c: return UInt64((x - y).bitPattern)
            case 0x5e: return UInt64((x / y).bitPattern)
            case 0x5d: return x < y ? a : b
            case 0x5f: return x > y ? a : b
            default: return UInt64(y.squareRoot().bitPattern)
            }
        }
        let x = d(a), y = d(b)
        switch op {
        case 0x58: return (x + y).bitPattern
        case 0x59: return (x * y).bitPattern
        case 0x5c: return (x - y).bitPattern
        case 0x5e: return (x / y).bitPattern
        case 0x5d: return x < y ? a : b
        case 0x5f: return x > y ? a : b
        default: return y.squareRoot().bitPattern
        }
    }
    private func xget(_ m: RM, _ n: Int, aligned: Bool = true) -> (UInt64, UInt64) {
        if m.isReg { return (n == 4 ? xl[m.reg] & 0xffff_ffff : xl[m.reg], xh[m.reg]) }
        if n == 16 {
            if aligned && m.addr & 15 != 0 { fail("misaligned 16-byte operand") }
            return (read(m.addr, 8), read(m.addr &+ 8, 8))
        }
        return (read(m.addr, n), 0)
    }
    private func setLow(_ x: Int, _ n: Int, _ v: UInt64) { xl[x] = n == 4 ? xl[x] & ~0xffff_ffff | v & 0xffff_ffff : v }
    private func toInt(_ v: Double, _ n: Int) -> UInt64 {
        // Out of range: the integer indefinite value.
        if n == 8 { return v >= -9223372036854775808.0 && v < 9223372036854775808.0 ? UInt64(bitPattern: Int64(v)) : 1 << 63 }
        return v > -2147483649.0 && v < 2147483648.0 ? UInt64(UInt32(bitPattern: Int32(v))) : 0x8000_0000
    }
    private func round(_ op16: Bool) {
        let op = fetch(1), m = modrm(tail: 1), single = op == 0x0a
        if op != 0x0a && op != 0x0b { fail("0f 3a"); return }
        let v = xget(m, single ? 4 : 8).0, mode = fetch(1) & 3
        let rule: FloatingPointRoundingRule = mode == 0 ? .toNearestOrEven : mode == 1 ? .down : mode == 2 ? .up : .towardZero
        setLow(regField, single ? 4 : 8, single ? UInt64(s(v).rounded(rule).bitPattern) : d(v).rounded(rule).bitPattern)
    }

    private func sse(_ b: UInt8, _ size: Int, _ rep: UInt8, _ op16: Bool, _ start: UInt64) {
        let n = rep == 0xf3 ? 4 : rep == 0xf2 ? 8 : 16
        func both(_ f: (UInt64, UInt64) -> UInt64) {
            let m = modrm(), v = xget(m, 16)
            xl[regField] = f(xl[regField], v.0); xh[regField] = f(xh[regField], v.1)
        }
        func pair32(_ a: UInt64, _ b: UInt64, _ f: (UInt32, UInt32) -> UInt32) -> UInt64 {
            UInt64(f(UInt32(truncatingIfNeeded: a), UInt32(truncatingIfNeeded: b)))
                | UInt64(f(UInt32(truncatingIfNeeded: a >> 32), UInt32(truncatingIfNeeded: b >> 32))) << 32
        }
        switch b {
        case 0x10, 0x28, 0x6f:
            let m = modrm(), v = xget(m, b == 0x10 ? n : 16, aligned: b == 0x28 || (b == 0x6f && op16)), x = regField
            if b == 0x10 && n < 16 {
                if m.isReg { setLow(x, n, v.0) } else { xl[x] = v.0; xh[x] = 0 }
            } else { xl[x] = v.0; xh[x] = v.1 }
        case 0x11, 0x29, 0x7f:
            let m = modrm(), x = regField, k = b == 0x11 ? n : 16
            if m.isReg {
                if k < 16 { setLow(m.reg, k, xl[x]) } else { xl[m.reg] = xl[x]; xh[m.reg] = xh[x] }
            } else {
                if (b == 0x29 || (b == 0x7f && op16)) && m.addr & 15 != 0 { fail("misaligned 16-byte store") }
                write(m.addr, min(k, 8), xl[x])
                if k == 16 { write(m.addr &+ 8, 8, xh[x]) }
            }
        case 0x12: let m = modrm(); xl[regField] = m.isReg ? xh[m.reg] : read(m.addr, 8)
        case 0x13: let m = modrm(); write(m.addr, 8, xl[regField])
        case 0x16: let m = modrm(); xh[regField] = m.isReg ? xl[m.reg] : read(m.addr, 8)
        case 0x17: let m = modrm(); write(m.addr, 8, xh[regField])
        case 0x14:
            let m = modrm(), v = xget(m, 16), x = regField
            if op16 { xh[x] = v.0 } else {
                let a = xl[x]
                xl[x] = a & 0xffff_ffff | v.0 << 32; xh[x] = a >> 32 | v.0 & ~0xffff_ffff
            }
        case 0x15:
            if !op16 { fail("unpckhps"); return }
            let m = modrm(), v = xget(m, 16); xl[regField] = xh[regField]; xh[regField] = v.1
        case 0x2a:
            if rep == 0 { fail("cvtpi2ps"); return }
            let m = modrm(), v = signExtend(get(m, size == 8 ? 8 : 4), size == 8 ? 8 : 4)
            setLow(regField, n, rep == 0xf3 ? UInt64(Float(v).bitPattern) : Double(v).bitPattern)
        case 0x2c:
            let m = modrm(), v = xget(m, n).0
            setReg(regField, size == 8 ? 8 : 4, toInt(rep == 0xf3 ? Double(s(v)) : d(v), size == 8 ? 8 : 4), rex: true)
        case 0x2e, 0x2f:
            let m = modrm(), v = xget(m, op16 ? 8 : 4).0
            let x = op16 ? d(xl[regField]) : Double(s(xl[regField])), y = op16 ? d(v) : Double(s(v))
            undef = 0; of = false; sf = false
            if x.isNaN || y.isNaN { zf = true; pf = true; cf = true } else { zf = x == y; pf = false; cf = x < y }
        case 0x51, 0x58, 0x59, 0x5c, 0x5d, 0x5e, 0x5f:
            let m = modrm(), v = xget(m, n), x = regField
            if n < 16 { setLow(x, n, arith(b, xl[x], v.0, single: n == 4)); return }
            if op16 { xl[x] = arith(b, xl[x], v.0, single: false); xh[x] = arith(b, xh[x], v.1, single: false); return }
            func four(_ a: UInt64, _ c: UInt64) -> UInt64 { arith(b, a, c, single: true) | arith(b, a >> 32, c >> 32, single: true) << 32 }
            xl[x] = four(xl[x], v.0); xh[x] = four(xh[x], v.1)
        case 0x5a:
            let m = modrm(), v = xget(m, n).0
            if rep == 0xf3 { xl[regField] = Double(s(v)).bitPattern } else if rep == 0xf2 { setLow(regField, 4, UInt64(Float(d(v)).bitPattern)) }
            else if !op16 { xl[regField] = Double(s(v)).bitPattern; xh[regField] = Double(s(v >> 32)).bitPattern } else { fail("cvtpd2ps") }
        case 0x54, 0xdb: both { $0 & $1 }
        case 0x55, 0xdf: both { ~$0 & $1 }
        case 0x56, 0xeb: both { $0 | $1 }
        case 0x57, 0xef: both { $0 ^ $1 }
        case 0xd4: both { $0 &+ $1 }
        case 0xfb: both { $0 &- $1 }
        case 0xfe: both { a, c in pair32(a, c) { $0 &+ $1 } }
        case 0xfa: both { a, c in pair32(a, c) { $0 &- $1 } }
        case 0x76: both { a, c in pair32(a, c) { $0 == $1 ? ~0 : 0 } }
        case 0x66: both { a, c in pair32(a, c) { Int32(bitPattern: $0) > Int32(bitPattern: $1) ? ~0 : 0 } }
        case 0xe6 where rep == 0xf3:
            let m = modrm(), v = m.isReg ? xl[m.reg] : read(m.addr, 8)
            xl[regField] = Double(Int32(truncatingIfNeeded: v)).bitPattern; xh[regField] = Double(Int32(truncatingIfNeeded: v >> 32)).bitPattern
        case 0xe6 where op16:
            let m = modrm(), v = xget(m, 16)
            xl[regField] = toInt(d(v.0), 4) | toInt(d(v.1), 4) << 32; xh[regField] = 0
        case 0x5b where rep == 0xf3:
            both { _, c in toInt(Double(s(c)), 4) | toInt(Double(s(c >> 32)), 4) << 32 }
        case 0x50 where op16:
            let m = modrm(); setReg(regField, 4, xl[m.reg] >> 63 | (xh[m.reg] >> 63) << 1, rex: true)
        case 0xd7:
            let m = modrm(); var k: UInt64 = 0
            for i in 0..<UInt64(8) { k |= (xl[m.reg] >> (8 * i + 7) & 1) << i | (xh[m.reg] >> (8 * i + 7) & 1) << (i + 8) }
            setReg(regField, 4, k, rex: true)
        case 0x63, 0x6b:
            // Signed numbers in half the bits, held at the limits: ours, then the other's
            let m = modrm(), v = xget(m, 16), w: UInt64 = b == 0x63 ? 8 : 16
            func half(_ p: (UInt64, UInt64)) -> UInt64 {
                var o: UInt64 = 0
                for i in 0..<(64 / w) {
                    let part = i < 32 / w ? p.0 : p.1, x = Int64(bitPattern: part << (64 - 2 * w * (i % (32 / w) + 1))) >> Int64(64 - 2 * w)
                    let top = Int64(1) << Int64(w - 1)
                    o |= (UInt64(bitPattern: max(-top, min(top - 1, x))) & ((1 << w) - 1)) << (w * i)
                }
                return o
            }
            let lo = half((xl[regField], xh[regField])); xh[regField] = half(v); xl[regField] = lo
        case 0x60 where op16, 0x61 where op16:
            // The low halves, a byte or a word of each in turn
            let m = modrm(), v = xget(m, 16).0, a = xl[regField], w: UInt64 = b == 0x60 ? 8 : 16
            func zip(_ at: UInt64) -> UInt64 {
                var o: UInt64 = 0
                for i in 0..<(32 / w) {
                    let k = at + i * w, mask = (UInt64(1) << w) - 1
                    o |= (a >> k & mask) << (2 * w * i) | (v >> k & mask) << (2 * w * i + w)
                }
                return o
            }
            xl[regField] = zip(0); xh[regField] = zip(32)
        case 0x62:
            let m = modrm(), v = xget(m, 16), a = xl[regField]
            xl[regField] = a & 0xffff_ffff | v.0 << 32; xh[regField] = a >> 32 | v.0 & ~0xffff_ffff
        case 0x6c: let m = modrm(), v = xget(m, 16); xh[regField] = v.0
        case 0x6d: let m = modrm(), v = xget(m, 16); xl[regField] = xh[regField]; xh[regField] = v.1
        case 0x70 where rep != 0:
            let m = modrm(tail: 1), v = xget(m, 16), k = fetch(1)
            func words(_ x: UInt64) -> UInt64 { var o: UInt64 = 0; for i in 0..<UInt64(4) { o |= (x >> (16 * (k >> (2 * i) & 3)) & 0xffff) << (16 * i) }; return o }
            xl[regField] = rep == 0xf2 ? words(v.0) : v.0; xh[regField] = rep == 0xf3 ? words(v.1) : v.1
        case 0x70:
            let m = modrm(tail: 1), v = xget(m, 16), k = fetch(1)
            func dw(_ i: UInt64) -> UInt64 { (i & 2 == 0 ? v.0 : v.1) >> (32 * (i & 1)) & 0xffff_ffff }
            xl[regField] = dw(k & 3) | dw(k >> 2 & 3) << 32
            xh[regField] = dw(k >> 4 & 3) | dw(k >> 6 & 3) << 32
        case 0x73 where op16:
            // Shifts by a constant: of each half by bits, or of the whole by bytes
            let m = modrm(tail: 1), k = fetch(1), lo = xl[m.reg], hi = xh[m.reg]
            func whole(_ n: UInt64, _ v: UInt64) -> UInt64 { n > 63 ? 0 : v << n }
            func down(_ n: UInt64, _ v: UInt64) -> UInt64 { n > 63 ? 0 : v >> n }
            switch regField & 7 {
            case 2: xl[m.reg] = down(k, lo); xh[m.reg] = down(k, hi)
            case 6: xl[m.reg] = whole(k, lo); xh[m.reg] = whole(k, hi)
            case 3: let n = 8 * k; xl[m.reg] = n >= 64 ? down(n - 64, hi) : lo >> n | whole(64 - n, hi); xh[m.reg] = down(n, hi)
            case 7: let n = 8 * k; xh[m.reg] = n >= 64 ? whole(n - 64, lo) : hi << n | down(64 - n, lo); xl[m.reg] = whole(n, lo)
            default: fail("0f 73 /\(regField & 7)")
            }
        case 0x72 where op16:
            let m = modrm(tail: 1), k = fetch(1), g = regField & 7
            func each(_ v: UInt64) -> UInt64 {
                pair32(v, 0) { x, _ in
                    g == 2 ? (k > 31 ? 0 : x >> UInt32(k)) : g == 6 ? (k > 31 ? 0 : x << UInt32(k)) : UInt32(bitPattern: Int32(bitPattern: x) >> Int32(min(k, 31)))
                }
            }
            if g != 2 && g != 4 && g != 6 { fail("0f 72 /\(g)"); return }
            xl[m.reg] = each(xl[m.reg]); xh[m.reg] = each(xh[m.reg])
        case 0x74 where op16:
            both { a, c in var o: UInt64 = 0; for i in 0..<UInt64(8) where (a ^ c) >> (8 * i) & 0xff == 0 { o |= 0xff << (8 * i) }; return o }
        case 0xc4:
            let m = modrm(tail: 1), v = get(m, m.isReg ? 4 : 2) & 0xffff, k = fetch(1) & 7, sh = 16 * (k & 3)
            if k < 4 { xl[regField] = xl[regField] & ~(0xffff << sh) | v << sh } else { xh[regField] = xh[regField] & ~(0xffff << sh) | v << sh }
        case 0xc5:
            let m = modrm(tail: 1), k = fetch(1) & 7
            setReg(regField, 4, (k < 4 ? xl[m.reg] : xh[m.reg]) >> (16 * (k & 3)) & 0xffff, rex: true)
        case 0xc2:
            let m = modrm(tail: 1), v = xget(m, n), k = fetch(1) & 7, x = regField
            func test(_ a: Double, _ c: Double) -> Bool {
                let p = k & 3 == 0 ? a == c : k & 3 == 1 ? a < c : k & 3 == 2 ? a <= c : a.isNaN || c.isNaN
                return p != (k > 3)
            }
            func two(_ a: UInt64, _ c: UInt64) -> UInt64 {
                (test(Double(s(a)), Double(s(c))) ? 0xffff_ffff : 0) | (test(Double(s(a >> 32)), Double(s(c >> 32))) ? ~0xffff_ffff : 0)
            }
            if n == 8 || (n == 16 && op16) {
                xl[x] = test(d(xl[x]), d(v.0)) ? ~0 : 0
                if n == 16 { xh[x] = test(d(xh[x]), d(v.1)) ? ~0 : 0 }
            } else if n == 4 { setLow(x, 4, two(xl[x], v.0)) } else { xl[x] = two(xl[x], v.0); xh[x] = two(xh[x], v.1) }
        case 0xc6:
            let m = modrm(tail: 1), v = xget(m, 16), k = fetch(1), x = regField
            if op16 {
                let lo = k & 1 == 0 ? xl[x] : xh[x]
                xh[x] = k & 2 == 0 ? v.0 : v.1; xl[x] = lo
            } else {
                func dw(_ p: (UInt64, UInt64), _ i: UInt64) -> UInt64 { (i & 2 == 0 ? p.0 : p.1) >> (32 * (i & 1)) & 0xffff_ffff }
                let a = (xl[x], xh[x])
                xl[x] = dw(a, k & 3) | dw(a, k >> 2 & 3) << 32
                xh[x] = dw(v, k >> 4 & 3) | dw(v, k >> 6 & 3) << 32
            }
        case 0x6e: let m = modrm(); xl[regField] = get(m, size == 8 ? 8 : 4); xh[regField] = 0
        case 0x7e:
            let m: RM
            if rep == 0xf3 { m = modrm(); xl[regField] = m.isReg ? xl[m.reg] : read(m.addr, 8); xh[regField] = 0 }
            else { m = modrm(); set(m, size == 8 ? 8 : 4, xl[regField]) }
        case 0xd6:
            let m = modrm()
            if m.isReg { xl[m.reg] = xl[regField]; xh[m.reg] = 0 } else { write(m.addr, 8, xl[regField]) }
        default: rip = start; fail("unknown opcode 0f \(hex64(UInt64(b)))")
        }
    }
}

func hex64(_ v: UInt64) -> String {
    var s = "", x = v
    if v == 0 { return "0" }
    let digits = Array("0123456789abcdef".utf8)
    while x != 0 { s = String(UnicodeScalar(digits[Int(x & 15)])) + s; x >>= 4 }
    return s
}
