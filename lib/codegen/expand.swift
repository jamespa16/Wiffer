// lib/codegen: operations the builder makes out of others: 128-bit
// arithmetic on pairs, small copies, division by constants, conversions
// x86-64 has no instruction for, and calls to library routines.

/// A 128-bit integer: two i64 values.
struct CgWide { var lo: Int32, hi: Int32 }

extension CgFunction {
    var features: CgFeatures { module.options.features }

    // MARK: 128-bit integers

    func wide(_ lo: Int32, _ hi: Int32) -> CgWide { CgWide(lo: lo, hi: hi) }
    func wideConst(_ lo: Int64, _ hi: Int64) -> CgWide { CgWide(lo: iconst(.i64, lo), hi: iconst(.i64, hi)) }
    func zextWide(_ v: Int32) -> CgWide {
        CgWide(lo: type(v) == .i64 ? v : conv(.zext, v, to: .i64), hi: iconst(.i64, 0))
    }
    func sextWide(_ v: Int32) -> CgWide {
        let lo = type(v) == .i64 ? v : conv(.sext, v, to: .i64)
        return CgWide(lo: lo, hi: bin(.ashr, lo, iconst(.i64, 63)))
    }
    func addWide(_ a: CgWide, _ b: CgWide) -> CgWide {
        let r = appendInst(CgInst(op: .add128, type: .i64, a: a.lo, b: a.hi, c: b.lo, d: b.hi), 2, .i64, .i64)
        return CgWide(lo: r, hi: r + 1)
    }
    func subWide(_ a: CgWide, _ b: CgWide) -> CgWide {
        let r = appendInst(CgInst(op: .sub128, type: .i64, a: a.lo, b: a.hi, c: b.lo, d: b.hi), 2, .i64, .i64)
        return CgWide(lo: r, hi: r + 1)
    }
    /// uadd128o, usub128o, sadd128o or ssub128o.
    func checkedWide(_ op: CgOp, _ a: CgWide, _ b: CgWide) -> (value: CgWide, overflow: Int32) {
        let r = appendInst(CgInst(op: op, type: .i64, a: a.lo, b: a.hi, c: b.lo, d: b.hi), 3, .i64, .i64, .i1)
        return (CgWide(lo: r, hi: r + 1), r + 2)
    }
    /// and, or, xor.
    func bitsWide(_ op: CgOp, _ a: CgWide, _ b: CgWide) -> CgWide { CgWide(lo: bin(op, a.lo, b.lo), hi: bin(op, a.hi, b.hi)) }
    func mulFull(_ a: Int32, _ b: Int32, signed: Bool = false) -> CgWide {
        let r = appendInst(CgInst(op: signed ? .smulwide : .umulwide, type: .i64, a: a, b: b), 2, .i64, .i64)
        return CgWide(lo: r, hi: r + 1)
    }
    func mulWide(_ a: CgWide, _ b: CgWide) -> CgWide {
        let p = mulFull(a.lo, b.lo)
        let cross = bin(.add, bin(.mul, a.lo, b.hi), bin(.mul, a.hi, b.lo))
        return CgWide(lo: p.lo, hi: bin(.add, p.hi, cross))
    }
    /// Builtin.umul_with_overflow_Int128.
    func umulWideChecked(_ a: CgWide, _ b: CgWide) -> (value: CgWide, overflow: Int32) {
        let zero = iconst(.i64, 0)
        let p = mulFull(a.lo, b.lo)
        let (x, ox) = checked(.umulo, a.lo, b.hi)
        let (y, oy) = checked(.umulo, a.hi, b.lo)
        let both = bin(.and, icmp(.ne, a.hi, zero), icmp(.ne, b.hi, zero))
        let (s, os) = checked(.uaddo, x, y)
        let (hi, oh) = checked(.uaddo, p.hi, s)
        let o = bin(.or, bin(.or, bin(.or, both, ox), oy), bin(.or, os, oh))
        return (CgWide(lo: p.lo, hi: hi), o)
    }
    /// Counts are an i64; the result for 128 or more is unspecified, as for
    /// the narrow types.
    func shiftWide(_ op: CgOp, _ a: CgWide, _ count: Int32) -> CgWide {
        let zero = iconst(.i64, 0)
        if let c = constant(count) {
            let n = c & 127, m = iconst(.i64, n & 63)
            switch (op, n) {
            case (_, 0): return a
            case (.shl, 64...): return CgWide(lo: zero, hi: n == 64 ? a.lo : bin(.shl, a.lo, m))
            case (.shl, _): return CgWide(lo: bin(.shl, a.lo, m), hi: funnel(.fshl, a.hi, a.lo, m))
            case (.lshr, 64...): return CgWide(lo: n == 64 ? a.hi : bin(.lshr, a.hi, m), hi: zero)
            case (.ashr, 64...): return CgWide(lo: n == 64 ? a.hi : bin(.ashr, a.hi, m), hi: bin(.ashr, a.hi, iconst(.i64, 63)))
            default: return CgWide(lo: funnel(.fshr, a.hi, a.lo, m), hi: bin(op, a.hi, m))
            }
        }
        let big = icmp(.ne, bin(.and, count, iconst(.i64, 64)), zero)
        if op == .shl {
            let hi = funnel(.fshl, a.hi, a.lo, count), lo = bin(.shl, a.lo, count)
            return CgWide(lo: select(big, zero, lo), hi: select(big, lo, hi))
        }
        let lo = funnel(.fshr, a.hi, a.lo, count), hi = bin(op, a.hi, count)
        let fill = op == .lshr ? zero : bin(.ashr, a.hi, iconst(.i64, 63))
        return CgWide(lo: select(big, hi, lo), hi: select(big, fill, hi))
    }
    func icmpWide(_ cc: CgCC, _ a: CgWide, _ b: CgWide) -> Int32 {
        switch cc {
        case .eq, .ne:
            return icmp(cc, bin(.or, bin(.xor, a.lo, b.lo), bin(.xor, a.hi, b.hi)), iconst(.i64, 0))
        case .ult: return checkedWide(.usub128o, a, b).overflow
        case .uge: return bin(.xor, checkedWide(.usub128o, a, b).overflow, iconst(.i1, 1))
        case .ugt: return icmpWide(.ult, b, a)
        case .ule: return icmpWide(.uge, b, a)
        case .slt:
            let lows = icmp(.ult, a.lo, b.lo)
            return select(icmp(.eq, a.hi, b.hi), lows, icmp(.slt, a.hi, b.hi))
        case .sge: return bin(.xor, icmpWide(.slt, a, b), iconst(.i1, 1))
        case .sgt: return icmpWide(.slt, b, a)
        case .sle: return icmpWide(.sge, b, a)
        }
    }
    /// udiv, urem, sdiv or srem, by a routine the module adds to itself.
    func divWide(_ op: CgOp, _ a: CgWide, _ b: CgWide) throws(CgError) -> CgWide {
        let (sym, sig) = try module.wideDivision()
        let rem = op == .urem || op == .srem
        if op == .udiv || op == .urem {
            let r = call(sym, sig, [a.lo, a.hi, b.lo, b.hi])
            return rem ? CgWide(lo: r + 2, hi: r + 3) : CgWide(lo: r, hi: r + 1)
        }
        // Divide the magnitudes: (x ^ s) - s negates if s is -1.
        func signed(_ x: CgWide, _ s: Int32) -> CgWide {
            subWide(CgWide(lo: bin(.xor, x.lo, s), hi: bin(.xor, x.hi, s)), CgWide(lo: s, hi: s))
        }
        let sa = bin(.ashr, a.hi, iconst(.i64, 63)), sb = bin(.ashr, b.hi, iconst(.i64, 63))
        let x = signed(a, sa), y = signed(b, sb)
        let r = call(sym, sig, [x.lo, x.hi, y.lo, y.hi])
        return rem ? signed(CgWide(lo: r + 2, hi: r + 3), sa) : signed(CgWide(lo: r, hi: r + 1), bin(.xor, sa, sb))
    }

    // MARK: Conversions and counts without an instruction

    /// uitofp from i64: halve big values (keeping the lost bit for
    /// rounding), convert signed, and double.
    func uitofp64(_ v: Int32, to t: CgType) -> Int32 {
        let one = iconst(.i64, 1)
        let half = bin(.or, bin(.lshr, v, one), bin(.and, v, one))
        let h = conv(.sitofp, half, to: t)
        return select(icmp(.sge, v, iconst(.i64, 0)), conv(.sitofp, v, to: t), bin(.fadd, h, h))
    }
    /// fptoui to i64. cvttsd2si gives 0x8000000000000000 when out of range;
    /// its sign bit then picks the conversion of v - 2^63.
    func fptoui64(_ v: Int32) -> Int32 {
        let t = type(v), limit = t == .f64 ? fconst(9223372036854775808.0) : fconst(Float(9223372036854775808.0))
        let small = conv(.fptosi, v, to: .i64)
        let big = conv(.fptosi, bin(.fsub, v, limit), to: .i64)
        return bin(.or, small, bin(.and, big, bin(.ashr, small, iconst(.i64, 63))))
    }
    /// Population count with baseline instructions.
    func popcount(_ v: Int32) -> Int32 {
        let t = type(v)
        if t == .i8 || t == .i16 { return conv(.trunc, popcount(conv(.zext, v, to: .i32)), to: t) }
        if features.popcnt { return appendInst(CgInst(op: .ctpop, type: t, a: v), 1, t) }
        func k(_ x: Int64) -> Int32 { iconst(t, x) }
        func sh(_ x: Int32, _ n: Int64) -> Int32 { bin(.lshr, x, k(n)) }
        let m1 = k(0x5555_5555_5555_5555), m2 = k(0x3333_3333_3333_3333), m4 = k(0x0f0f_0f0f_0f0f_0f0f)
        let a = bin(.sub, v, bin(.and, sh(v, 1), m1))
        let b = bin(.add, bin(.and, a, m2), bin(.and, sh(a, 2), m2))
        let c = bin(.and, bin(.add, b, sh(b, 4)), m4)
        return sh(bin(.mul, c, k(0x0101_0101_0101_0101)), t == .i64 ? 56 : 24)
    }

    // MARK: Division by constants

    /// Division or remainder with a constant divisor becomes multiplication
    /// (Hacker's Delight, chapter 10). Other operands: the plain operation.
    func divide(_ op: CgOp, _ a: Int32, _ b: Int32) -> Int32 {
        let t = type(a)
        guard t == .i32 || t == .i64, let raw = constant(b) else { return bin(op, a, b) }
        let bits = Int64(t.bits)
        let rem = op == .srem || op == .urem
        func back(_ q: Int32) -> Int32 { rem ? bin(.sub, a, bin(.mul, q, b)) : q }
        if op == .udiv || op == .urem {
            let d = UInt64(bitPattern: raw)
            if d == 0 || d & (d - 1) == 0 { return bin(op, a, b) }
            // The magic multiplier, with 2^bits left out if it needs one bit more.
            let (m, shift, add) = cgUnsignedMagic(d, bits: Int(bits))
            var q = bin(.umulhi, a, iconst(t, Int64(bitPattern: m)))
            if add {
                let x = bin(.lshr, bin(.sub, a, q), iconst(t, 1))
                q = bin(.lshr, bin(.add, x, q), iconst(t, Int64(shift - 1)))
            } else if shift > 0 { q = bin(.lshr, q, iconst(t, Int64(shift))) }
            return back(q)
        }
        let d = t == .i64 ? raw : Int64(Int32(truncatingIfNeeded: raw))
        if d == 0 || d == 1 || d == -1 || d == Int64.min || (t == .i32 && d == Int64(Int32.min)) { return bin(op, a, b) }
        let mag = d.magnitude
        var q: Int32
        if mag & (mag - 1) == 0 {
            let k = Int64(mag.trailingZeroBitCount)
            let bias = bin(.lshr, bin(.ashr, a, iconst(t, bits - 1)), iconst(t, bits - k))
            q = bin(.ashr, bin(.add, a, bias), iconst(t, k))
            if d < 0 { q = un(.neg, q) }
            return back(q)
        }
        let (m, shift) = cgSignedMagic(d, bits: Int(bits))
        q = bin(.smulhi, a, iconst(t, m))
        let negative = t == .i64 ? m < 0 : Int32(truncatingIfNeeded: m) < 0
        if d > 0 && negative { q = bin(.add, q, a) }
        if d < 0 && !negative { q = bin(.sub, q, a) }
        if shift > 0 { q = bin(.ashr, q, iconst(t, Int64(shift))) }
        q = bin(.add, q, bin(.lshr, q, iconst(t, bits - 1)))
        return back(q)
    }

    // MARK: Memory

    /// Copy `size` constant bytes. The regions may be the same but not
    /// otherwise overlap, unless `overlapping`.
    func copyMemory(_ dst: Int32, _ src: Int32, size: Int, overlapping: Bool = false) throws(CgError) {
        if size <= 0 { return }
        let step = noSSE ? 8 : 16
        if size > step * (overlapping ? 4 : 8) {
            try libcall(overlapping ? "memmove" : "memcpy", [dst, src, iconst(.i64, Int64(size))])
            return
        }
        // The tail overlaps the last whole piece rather than going byte by byte.
        var pieces: [(Int, CgType)] = []
        var at = 0
        while at < size {
            let left = size - at
            let t: CgType = left >= 16 && !noSSE ? .v128 : left >= 8 ? .i64 : left >= 4 ? .i32 : left >= 2 ? .i16 : .i8
            if left < 16 && left > t.size && size >= 2 * t.size && at > 0 {
                let w: CgType = left > 8 ? .i64 : left > 4 ? .i64 : left > 2 ? .i32 : .i16
                if size >= w.size && left <= w.size { pieces.append((size - w.size, w)); break }
            }
            pieces.append((at, t))
            at += t.size
        }
        if overlapping {
            var vals: [Int32] = []
            for (o, t) in pieces { vals.append(load(t, src, Int64(o))) }
            for (k, p) in pieces.enumerated() { store(vals[k], dst, Int64(p.0)) }
        } else {
            for (o, t) in pieces { store(load(t, src, Int64(o)), dst, Int64(o)) }
        }
    }
    /// Zero `size` constant bytes.
    func zeroMemory(_ dst: Int32, size: Int) throws(CgError) {
        if size > (noSSE ? 64 : 128) {
            try libcall("memset", [dst, iconst(.i64, 0), iconst(.i64, Int64(size))])
            return
        }
        var at = 0
        while at < size {
            let left = size - at
            if left >= 16 && !noSSE { store(vzero(), dst, Int64(at)); at += 16; continue }
            let t: CgType = left >= 8 ? .i64 : left >= 4 ? .i32 : left >= 2 ? .i16 : .i8
            store(iconst(t, 0), dst, Int64(at))
            at += t.size
        }
    }
    /// memcpy, memmove or memset with a size known only at run time (all
    /// arguments i64; the C symbols of the platform).
    func libcall(_ name: String, _ args: [Int32]) throws(CgError) {
        let sig = try module.libcallSignature([.i64, .i64, .i64], [.i64])
        call(module.symbol(name), sig, args)
    }
    /// ceil, floor, trunc, round, rint, fmod, fma and their f forms, by name
    /// for the type: Builtin.int_ceil_FPIEEE64 is math("ceil", [x]).
    func math(_ name: String, _ args: [Int32]) throws(CgError) -> Int32 {
        let t = type(args[0])
        if features.sse41 && args.count == 1 {
            let mode = name == "rint" ? 4 : name == "floor" ? 1 : name == "ceil" ? 2 : name == "trunc" ? 3 : -1
            if mode >= 0 { return appendInst(CgInst(op: .fround, type: t, aux: UInt8(mode & 3), a: args[0]), 1, t) }
        }
        let sig = try module.libcallSignature([CgType](repeating: t, count: args.count), [t])
        return call(module.symbol(t == .f32 ? name + "f" : name), sig, args)
    }
}

/// (multiplier, shift, needs the add fix-up) for unsigned division by d,
/// d not a power of two (Hacker's Delight, magicu).
func cgUnsignedMagic(_ d: UInt64, bits: Int) -> (UInt64, Int, Bool) {
    let mask: UInt64 = bits == 64 ? ~0 : (1 << UInt64(bits)) - 1
    let half: UInt64 = 1 << UInt64(bits - 1)
    var add = false
    let nc = mask &- ((mask &- d &+ 1) & mask) % d
    var p = bits - 1
    var q1 = half / nc, r1 = half &- q1 &* nc
    var q2 = (half - 1) / d, r2 = (half - 1) &- q2 &* d
    var delta: UInt64 = 0
    repeat {
        p += 1
        if r1 >= nc &- r1 { q1 = (q1 &* 2 &+ 1) & mask; r1 = (r1 &* 2 &- nc) & mask }
        else { q1 = (q1 &* 2) & mask; r1 = (r1 &* 2) & mask }
        if (r2 &+ 1) & mask >= d &- r2 {
            if q2 >= half - 1 { add = true }
            q2 = (q2 &* 2 &+ 1) & mask; r2 = (r2 &* 2 &+ 1 &- d) & mask
        } else {
            if q2 >= half { add = true }
            q2 = (q2 &* 2) & mask; r2 = (r2 &* 2 &+ 1) & mask
        }
        delta = (d &- 1 &- r2) & mask
    } while p < 2 * bits && (q1 < delta || (q1 == delta && r1 == 0))
    return ((q2 &+ 1) & mask, p - bits, add)
}

/// (multiplier, shift) for signed division by d, |d| >= 2 (Hacker's Delight, magic).
func cgSignedMagic(_ d: Int64, bits: Int) -> (Int64, Int) {
    let mask: UInt64 = bits == 64 ? ~0 : (1 << UInt64(bits)) - 1
    let half: UInt64 = 1 << UInt64(bits - 1)
    let ad = d.magnitude
    let t = half &+ (d < 0 ? 1 : 0)
    let anc = t &- 1 &- t % ad
    var p = bits - 1
    var q1 = half / anc, r1 = half &- q1 &* anc
    var q2 = half / ad, r2 = half &- q2 &* ad
    var delta: UInt64
    repeat {
        p += 1
        q1 = (q1 &* 2) & mask; r1 = (r1 &* 2) & mask
        if r1 >= anc { q1 = (q1 &+ 1) & mask; r1 = r1 &- anc }
        q2 = (q2 &* 2) & mask; r2 = (r2 &* 2) & mask
        if r2 >= ad { q2 = (q2 &+ 1) & mask; r2 = r2 &- ad }
        delta = ad &- r2
    } while q1 < delta || (q1 == delta && r1 == 0)
    var m = Int64(bitPattern: (q2 &+ 1) & mask)
    if bits == 32 { m = Int64(Int32(truncatingIfNeeded: m)) }
    if d < 0 { m = 0 &- m }
    return (m, p - bits)
}

/// The body of the 128-bit division routine: (n lo, hi, d lo, hi) ->
/// (quotient lo, hi, remainder lo, hi). Traps if d is 0.
func cgBuildWideDivision(_ f: CgFunction) {
    let n = CgWide(lo: f.arg(0), hi: f.arg(1)), d = CgWide(lo: f.arg(2), hi: f.arg(3)), zero = f.iconst(.i64, 0)
    let small = f.block(), long = f.block()
    f.br(f.icmp(.eq, d.hi, zero), small, [], long, [])
    // One digit of divisor: schoolbook, two divisions (one if n.hi < d.lo).
    f.start(small)
    let two = f.block(), one = f.block(), high = f.param(one, .i64), top = f.param(one, .i64)
    f.br(f.icmp(.ult, n.hi, d.lo), one, [n.hi, zero], two, [])
    f.start(two)
    let q1 = f.appendInst(CgInst(op: .udivwide, type: .i64, a: n.hi, b: f.iconst(.i64, 0), c: d.lo), 2, .i64, .i64)
    f.jump(one, [q1 + 1, q1])
    f.start(one)
    let q0 = f.appendInst(CgInst(op: .udivwide, type: .i64, a: n.lo, b: high, c: d.lo), 2, .i64, .i64)
    f.ret([q0, top, q0 + 1, f.iconst(.i64, 0)])
    // Two digits: the quotient fits one. Estimate it from the top 64 bits of
    // the divisor; the estimate is right or one too big, and is made one too
    // small, then corrected (Hacker's Delight, udivdi3 for two-word divisors).
    f.start(long)
    let s = f.un(.ctlz, d.hi), k1 = f.iconst(.i64, 1)
    let dtop = f.funnel(.fshl, d.hi, d.lo, s)
    let half = f.shiftWide(.lshr, n, k1)
    let e = f.appendInst(CgInst(op: .udivwide, type: .i64, a: half.lo, b: half.hi, c: dtop), 2, .i64, .i64)
    let q = f.bin(.lshr, e, f.bin(.sub, f.iconst(.i64, 63), s))
    let guess = f.select(f.icmp(.eq, q, zero), zero, f.bin(.sub, q, k1))
    let r = f.subWide(n, f.mulWide(CgWide(lo: guess, hi: zero), d))
    let less = f.subWide(r, d), more = f.icmpWide(.uge, r, d)
    let qq = f.bin(.add, guess, f.conv(.zext, more, to: .i64))
    f.ret([qq, f.iconst(.i64, 0), f.select(more, less.lo, r.lo), f.select(more, less.hi, r.hi)])
}
