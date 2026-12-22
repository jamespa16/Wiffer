// The value of a float_literal as upstream's comment gives it: LLVM's
// APFloat::toString with its default arguments.

struct StxFloatFormat {
    var precision = 53
    var exponentBits = 11
    /// The leading 1 is stored (x87).
    var hasIntegerBit = false

    init(_ ctx: StxContext, _ t: StxSILType) {
        let b = ctx.bytes(ctx[t.type].name)
        func ends(_ s: StaticString) -> Bool {
            b.count >= s.utf8CodeUnitCount && b.suffix(s.utf8CodeUnitCount)
                .elementsEqual(UnsafeBufferPointer(start: s.utf8Start, count: s.utf8CodeUnitCount))
        }
        if ends("E16") { precision = 11; exponentBits = 5 }
        else if ends("E32") { precision = 24; exponentBits = 8 }
        else if ends("E80") { precision = 64; exponentBits = 15; hasIntegerBit = true }
    }
}

/// A non-negative integer of any size, least significant word first.
private struct StxBig {
    var w: [UInt32]
    init(_ v: UInt64) { w = [UInt32(truncatingIfNeeded: v), UInt32(v >> 32)]; trim() }
    mutating func trim() { while w.last == 0 { w.removeLast() } }
    var isZero: Bool { w.isEmpty }
    var bits: Int { w.isEmpty ? 0 : w.count * 32 - w[w.count - 1].leadingZeroBitCount }
    mutating func multiply(_ m: UInt32) {
        var carry: UInt64 = 0
        for i in w.indices { let v = UInt64(w[i]) * UInt64(m) + carry; w[i] = UInt32(truncatingIfNeeded: v); carry = v >> 32 }
        if carry != 0 { w.append(UInt32(carry)) }
    }
    mutating func shiftLeft(_ n: Int) {
        var k = n % 32
        if k > 0 { multiply(1 << UInt32(k)) }
        k = n / 32
        if k > 0 && !w.isEmpty { w.insert(contentsOf: [UInt32](repeating: 0, count: k), at: 0) }
    }
    /// Divides, and returns the remainder.
    mutating func divide(_ d: UInt32) -> UInt32 {
        var r: UInt64 = 0
        for i in w.indices.reversed() { let v = r << 32 | UInt64(w[i]); w[i] = UInt32(v / UInt64(d)); r = v % UInt64(d) }
        trim()
        return UInt32(r)
    }
}

func stxFloatText(low: UInt64, high: UInt16, format f: StxFloatFormat, _ out: inout StxOutput) {
    let fraction = f.precision - 1
    let mantissa: UInt64, biased: Int, negative: Bool
    if f.hasIntegerBit {
        mantissa = low; biased = Int(high & 0x7fff); negative = high >> 15 != 0
    } else {
        mantissa = low & (1 << UInt64(fraction) - 1)
        biased = Int(low >> UInt64(fraction)) & (1 << f.exponentBits - 1)
        negative = low >> UInt64(fraction + f.exponentBits) & 1 != 0
    }
    let maximum = 1 << f.exponentBits - 1, bias = maximum >> 1
    if biased == maximum {
        if f.hasIntegerBit ? mantissa << 1 == 0 : mantissa == 0 { out.put(negative ? "-Inf" : "+Inf") } else { out.put("NaN") }
        return
    }
    if negative { out.put("-") }
    var significand = mantissa
    if biased != 0 && !f.hasIntegerBit { significand |= 1 << UInt64(fraction) }
    if significand == 0 { out.put("0"); return }
    var exp = max(biased, 1) - bias - fraction
    let zeros = significand.trailingZeroBitCount
    significand >>= UInt64(zeros)
    exp += zeros

    let wanted = 2 + f.precision * 59 / 196
    var big = StxBig(significand)
    if exp > 0 { big.shiftLeft(exp); exp = 0 }
    else if exp < 0 { for _ in 0..<(-exp) { big.multiply(5) } }
    // Drops digits that can't matter. (This truncates, as upstream does.)
    let needed = (wanted * 196 + 58) / 59
    if big.bits > needed {
        let removable = (big.bits - needed) * 59 / 196
        exp += removable
        for _ in 0..<removable { _ = big.divide(10) }
    }
    // Digits, least significant first, without trailing zeros.
    var digits: [UInt8] = []
    while !big.isZero {
        let d = UInt8(big.divide(10))
        if d == 0 && digits.isEmpty { exp += 1 } else { digits.append(d) }
    }
    if digits.count > wanted {
        var first = digits.count - wanted
        if digits[first - 1] < 5 {
            while first < digits.count && digits[first] == 0 { first += 1 }
        } else {
            while first < digits.count && digits[first] == 9 { first += 1 }
            if first < digits.count { digits[first] += 1 }
        }
        exp += first
        digits.removeSubrange(0..<first)
        if digits.isEmpty { digits = [1] }
    }
    let n = digits.count
    digits.reverse()
    func put(_ r: Range<Int>) { for i in r { out.put(byte: 0x30 + digits[i]) } }
    let top = exp + n - 1
    if exp >= 0 ? exp > 3 || n + exp > wanted : top < -3 {
        put(0..<1)
        out.put(".")
        if n == 1 { out.put("0") } else { put(1..<n) }
        out.put(top >= 0 ? "E+" : "E-")
        out.put(UInt32(top.magnitude))
    } else if exp >= 0 {
        put(0..<n)
        for _ in 0..<exp { out.put("0") }
    } else if top >= 0 {
        put(0..<top + 1); out.put("."); put(top + 1..<n)
    } else {
        out.put("0.")
        for _ in 0..<(-top - 1) { out.put("0") }
        put(0..<n)
    }
}
