// libm's `fma` and `fmod` and their `f` forms (runtime.swift gives them those names): x * y + z with
// one rounding, to nearest and to even, and the exact remainder. The compiler asks for the first by
// `addingProduct`, which `Double("2.5")`, `Float("2.5")` and `stride` over floating-point numbers
// use, and for the second by `truncatingRemainder`. In integers, so that they need no instruction
// that some x86_64 lacks. lib/libm tests this file against the host's.

/// 128 bits, unsigned.
private struct FMAWide {
    var hi: UInt64, lo: UInt64

    /// By 0...127.
    func shiftedLeft(_ n: Int) -> FMAWide {
        if n == 0 { return self }
        if n >= 64 { return FMAWide(hi: lo &<< UInt64(n - 64), lo: 0) }
        return FMAWide(hi: hi &<< UInt64(n) | lo &>> UInt64(64 - n), lo: lo &<< UInt64(n))
    }
    /// By 0 or more. If a bit that is set falls out, the lowest one is set for it.
    func shiftedRight(_ n: Int) -> FMAWide {
        if n == 0 { return self }
        if n >= 128 { return FMAWide(hi: 0, lo: hi | lo != 0 ? 1 : 0) }
        if n == 64 { return FMAWide(hi: 0, lo: hi | (lo != 0 ? 1 : 0)) }
        if n > 64 {
            let k = UInt64(n - 64)
            return FMAWide(hi: 0, lo: hi &>> k | (lo | hi &<< (64 - k) != 0 ? 1 : 0))
        }
        let k = UInt64(n)
        return FMAWide(hi: hi &>> k, lo: lo &>> k | hi &<< (64 - k) | (lo &<< (64 - k) != 0 ? 1 : 0))
    }
    func isLess(than o: FMAWide) -> Bool { hi != o.hi ? hi < o.hi : lo < o.lo }
    func plus(_ o: FMAWide) -> FMAWide {
        let (sum, carry) = lo.addingReportingOverflow(o.lo)
        return FMAWide(hi: hi &+ o.hi &+ (carry ? 1 : 0), lo: sum)
    }
    func minus(_ o: FMAWide) -> FMAWide {
        let (rest, borrow) = lo.subtractingReportingOverflow(o.lo)
        return FMAWide(hi: hi &- o.hi &- (borrow ? 1 : 0), lo: rest)
    }
}

/// The magnitude of a finite number that isn't 0, as `bits * 2^exponent` with bit 52 the highest.
private func fmaParts(_ x: Double) -> (bits: UInt64, exponent: Int) {
    let raw = x.bitPattern & 0x7FFF_FFFF_FFFF_FFFF, field = Int(raw >> 52), fraction = raw & 0xF_FFFF_FFFF_FFFF
    if field != 0 { return (fraction | 1 << 52, field - 1075) }
    let shift = fraction.leadingZeroBitCount - 11
    return (fraction &<< UInt64(shift), -1074 - shift)
}

func wifferFMA(_ x: Double, _ y: Double, _ z: Double) -> Double {
    // With a 0 the product is exact; and with `z` 0 the product's own rounding is the only one.
    if !x.isFinite || !y.isFinite || x == 0 || y == 0 { return x * y + z }
    if !z.isFinite { return z + z }
    if z == 0 { return x * y }
    let a = fmaParts(x), b = fmaParts(y), c = fmaParts(z)
    // Both with their highest bit at 124 or 125. The product has 20 free bits below it and `z` 73:
    // if one loses bits by being moved further, the other is so much larger that their difference
    // keeps more than 100 bits, and the lowest one only has to say that there was something.
    let full = a.bits.multipliedFullWidth(by: b.bits)
    var product = FMAWide(hi: full.high, lo: full.low).shiftedLeft(20), other = FMAWide(hi: 0, lo: c.bits).shiftedLeft(73)
    let productAt = a.exponent + b.exponent - 20, otherAt = c.exponent - 73, exponent = max(productAt, otherAt)
    product = product.shiftedRight(exponent - productAt)
    other = other.shiftedRight(exponent - otherAt)

    var isNegative = (x.sign == .minus) != (y.sign == .minus), sum: FMAWide
    if isNegative == (z.sign == .minus) { sum = product.plus(other) }
    else if product.isLess(than: other) { sum = other.minus(product); isNegative = !isNegative }
    else { sum = product.minus(other) }
    if sum.hi | sum.lo == 0 { return 0 }
    let sign: UInt64 = isNegative ? 1 << 63 : 0

    // The highest bit is worth 2^magnitude. 53 bits stay, or fewer if the number is subnormal,
    // and two more that say how to round.
    let top = sum.hi != 0 ? 127 - sum.hi.leadingZeroBitCount : 63 - sum.lo.leadingZeroBitCount
    let magnitude = top + exponent
    if magnitude > 1023 { return Double(bitPattern: sign | 0x7FF0_0000_0000_0000) }
    let drop = top - 54 + max(0, -1022 - magnitude)
    sum = drop < 0 ? sum.shiftedLeft(-drop) : sum.shiftedRight(drop)
    var bits = sum.lo >> 2
    let rest = sum.lo & 3
    if rest == 3 || rest == 2 && bits & 1 != 0 { bits += 1 }
    // Bit 52 is set unless the number is subnormal, and adds 1 to the exponent; so does a carry,
    // which can make it infinity.
    if magnitude >= -1022 { bits += UInt64(magnitude + 1022) << 52 }
    return Double(bitPattern: sign | bits)
}

/// The product of two `Float`s is exact as a `Double`. The sum is made odd if it isn't exact, and
/// then a second rounding, to less than half of the bits, gives what one would.
func wifferFMAf(_ x: Float, _ y: Float, _ z: Float) -> Float {
    let p = Double(x) * Double(y), z = Double(z), s = p + z
    if !s.isFinite { return Float(s) }
    let part = s - p, error = (p - (s - part)) + (z - part)
    if error == 0 || s.bitPattern & 1 != 0 { return Float(s) }
    return Float(Double(bitPattern: (error > 0) == (s > 0) ? s.bitPattern + 1 : s.bitPattern - 1))
}

/// What is left of `x` after taking away `y` as often as it fits, with the sign of `x`. It is always
/// a number of the format: nothing is rounded.
func wifferFmod(_ x: Double, _ y: Double) -> Double {
    if !x.isFinite || y.isNaN || y == 0 { return .nan }
    if y.isInfinite || x.magnitude < y.magnitude { return x }
    let sign = x.bitPattern & 1 << 63
    // Now x isn't 0, and its exponent isn't the smaller one.
    let a = fmaParts(x), b = fmaParts(y)
    var rest = a.bits % b.bits, left = a.exponent - b.exponent
    // The bits below, as many at a time as there is room for over 53.
    while left > 0, rest != 0 {
        let n = min(left, 11)
        rest = (rest &<< UInt64(n)) % b.bits
        left -= n
    }
    if rest == 0 { return Double(bitPattern: sign) }
    let shift = rest.leadingZeroBitCount - 11, field = b.exponent - shift + 1075
    rest = rest &<< UInt64(shift)
    // Bit 52 adds 1 to the exponent. A subnormal's bits that go are 0, since `y` had none there.
    rest = field > 0 ? rest + UInt64(field - 1) << 52 : rest &>> UInt64(1 - field)
    return Double(bitPattern: sign | rest)
}
