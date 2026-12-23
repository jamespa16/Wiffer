// Numbers as constant folding needs them: integers of up to 128 bits (and integer literals of
// any size), and the binary floating point formats of 16, 32, 64 and 80 bits.

/// Bits of a builtin integer type, zero-extended.
struct SoptWide: Equatable {
  let width: Int
  let bits: UInt128

  init(_ b: UInt128, _ width: Int) { self.width = width; bits = b & SoptWide.mask(width) }
  static func mask(_ w: Int) -> UInt128 { w >= 128 ? .max : (1 << UInt128(w)) - 1 }

  var isNegative: Bool { bits >> UInt128(width - 1) != 0 }
  var signed: Int128 { Int128(truncatingIfNeeded: bits << UInt128(128 - width)) >> Int128(128 - width) }
  /// Of the signed value.
  var magnitude: UInt128 { isNegative ? UInt128(truncatingIfNeeded: 0 &- signed) : bits }
  var isLargestSigned: Bool { bits == SoptWide.mask(width - 1) }

  /// The value of a sign and a magnitude, and whether it doesn't fit.
  static func number(_ isNegative: Bool, _ m: UInt128, _ width: Int, signed: Bool) -> (SoptWide, Bool) {
    let r = SoptWide(isNegative ? 0 &- m : m, width)
    if !signed { return (r, isNegative && m != 0 || m > mask(width)) }
    return (r, m > mask(width - 1) + (isNegative ? 1 : 0))
  }

  func adding(_ o: SoptWide, signed isSigned: Bool) -> (SoptWide, Bool) {
    let r = SoptWide(bits &+ o.bits, width)
    return (r, isSigned ? isNegative == o.isNegative && r.isNegative != isNegative : r.bits < bits)
  }
  func subtracting(_ o: SoptWide, signed isSigned: Bool) -> (SoptWide, Bool) {
    let r = SoptWide(bits &- o.bits, width)
    return (r, isSigned ? isNegative != o.isNegative && r.isNegative != isNegative : bits < o.bits)
  }
  func multiplied(_ o: SoptWide, signed isSigned: Bool) -> (SoptWide, Bool) {
    let (m, lost) = isSigned ? SoptWide.multiply(magnitude, o.magnitude) : SoptWide.multiply(bits, o.bits)
    let (r, overflow) = SoptWide.number(isSigned && isNegative != o.isNegative, m, width, signed: isSigned)
    return (r, lost || overflow)
  }
  /// `o` is not 0. The quotient and the remainder; true if the quotient doesn't fit.
  func divided(by o: SoptWide, signed isSigned: Bool) -> (SoptWide, SoptWide, Bool) {
    if !isSigned { let (q, r) = SoptWide.divide(bits, o.bits); return (SoptWide(q, width), SoptWide(r, width), false) }
    let (q, r) = SoptWide.divide(magnitude, o.magnitude)
    let (quotient, overflow) = SoptWide.number(isNegative != o.isNegative, q, width, signed: true)
    return (quotient, SoptWide(isNegative ? 0 &- r : r, width), overflow)
  }

  // Written out: these are calls of compiler-rt for 128 bits, which we don't have.

  private static func multiply(_ a: UInt128, _ b: UInt128) -> (UInt128, Bool) {
    let ah = UInt64(truncatingIfNeeded: a >> 64), al = UInt64(truncatingIfNeeded: a)
    let bh = UInt64(truncatingIfNeeded: b >> 64), bl = UInt64(truncatingIfNeeded: b)
    func product(_ x: UInt64, _ y: UInt64) -> UInt128 { let (h, l) = x.multipliedFullWidth(by: y); return UInt128(h) << 64 | UInt128(l) }
    let low = product(al, bl), left = product(ah, bl), right = product(al, bh)
    let r = low &+ (left &+ right) << 64
    // With both high halves not 0 there is an overflow anyway: so at most one of the products counts.
    return (r, ah != 0 && bh != 0 || (left | right) >> 64 != 0 || r < low)
  }
  static func divide(_ a: UInt128, _ b: UInt128) -> (UInt128, UInt128) {
    if a >> 64 == 0 && b >> 64 == 0 {
      let (q, r) = UInt64(truncatingIfNeeded: a).quotientAndRemainder(dividingBy: UInt64(truncatingIfNeeded: b))
      return (UInt128(q), UInt128(r))
    }
    var q: UInt128 = 0, r: UInt128 = 0
    for k in stride(from: UInt128(127), through: 0, by: -1) {
      let carry = r >> 127 != 0
      r = r << 1 | (a >> k & 1)
      if carry || r >= b { r = r &- b; q |= 1 << k }
    }
    return (q, r)
  }

  func text(signed isSigned: Bool) -> String {
    let m = isSigned ? magnitude : bits
    return soptDecimal([UInt(truncatingIfNeeded: m), UInt(truncatingIfNeeded: m >> 64)], isNegative: isSigned && isNegative)
  }
}

/// Of words, least significant first.
func soptDecimal(_ magnitude: [UInt], isNegative: Bool) -> String {
  var words = magnitude, digits: [UInt8] = []
  repeat {
    while words.last == 0 { words.removeLast() }
    var r: UInt = 0
    for k in words.indices.reversed() { (words[k], r) = UInt(10).dividingFullWidth((r, words[k])) }
    digits.append(UInt8(0x30 + r))
  } while words.contains { $0 != 0 }
  if isNegative { digits.append(0x2d) }
  return String(decoding: digits.reversed(), as: UTF8.self)
}

/// An integer literal of any size: words in two's complement.
struct SoptLiteral {
  var words: [UInt]
  var isNegative: Bool { Int(bitPattern: words[words.count - 1]) < 0 }
  var magnitude: [UInt] {
    if !isNegative { return words }
    var carry = true
    return words.map { w in
      let (r, o) = (~w).addingReportingOverflow(carry ? 1 : 0)
      carry = o
      return r
    }
  }
  var text: String { soptDecimal(magnitude, isNegative: isNegative) }
  /// How many bits the value takes with its sign (APInt's width for one).
  var width: Int {
    let m = magnitude
    guard let k = m.lastIndex(where: { $0 != 0 }) else { return 1 }
    let n = (k + 1) * UInt.bitWidth - m[k].leadingZeroBitCount
    let isPower = isNegative && m[k] & (m[k] - 1) == 0 && m[..<k].allSatisfy { $0 == 0 }
    return isPower ? n : n + 1
  }
  /// The low bits, and whether they are another number.
  func truncated(to width: Int, signed: Bool) -> (SoptWide, Bool) {
    let r = SoptWide(UInt128(words[0]) | UInt128(words.count > 1 ? words[1] : isNegative ? .max : 0) << 64, width)
    let fill: UInt = isNegative ? .max : 0
    // Of the rest nothing but the sign.
    let fits = words.dropFirst(2).allSatisfy { $0 == fill } && (words.count < 2 || (Int(bitPattern: words[1]) < 0) == isNegative)
    let wide = UInt128(words[0]) | UInt128(words.count > 1 ? words[1] : fill) << 64
    if signed { return (r, !fits || UInt128(truncatingIfNeeded: r.signed) != wide) }
    if isNegative { return (r, true) }
    // 128 bits without a sign may still fit.
    let isLarge = words.dropFirst(2).contains { $0 != 0 }
    return (r, isLarge || r.bits != wide)
  }
}

/// A number of IEEE 754, or of the x87 with its explicit integer bit.
struct SoptFloat {
  let width: Int
  var bits: UInt128

  init?(width: Int, _ bits: UInt128) {
    if width != 16 && width != 32 && width != 64 && width != 80 { return nil }
    self.width = width
    self.bits = bits & SoptWide.mask(width)
  }

  /// Bits of the significand with the integer bit.
  var precision: Int { width == 16 ? 11 : width == 32 ? 24 : width == 64 ? 53 : 64 }
  var maxExponent: Int { width == 16 ? 15 : width == 32 ? 127 : width == 64 ? 1023 : 16383 }
  var minExponent: Int { 1 - maxExponent }
  /// Bits below the exponent.
  private var stored: Int { width == 80 ? 64 : precision - 1 }

  var isNegative: Bool { bits >> UInt128(width - 1) != 0 }
  var pattern: UInt128 { bits & SoptWide.mask(width - 1) }
  private var exponentField: Int { Int(pattern >> UInt128(stored)) }
  /// Without the integer bit.
  var fraction: UInt64 { UInt64(truncatingIfNeeded: pattern & SoptWide.mask(precision - 1)) }
  private var isSpecial: Bool { exponentField == 2 * maxExponent + 1 }
  var isNaN: Bool { isSpecial && fraction != 0 }
  var isInfinite: Bool { isSpecial && fraction == 0 }
  var isZero: Bool { pattern == 0 }
  var isDenormal: Bool { exponentField == 0 && pattern != 0 }

  /// A finite value: the significand times two to the exponent.
  var parts: (significand: UInt64, exponent: Int) {
    let e = max(exponentField, 1) - maxExponent - (precision - 1)
    if width == 80 { return (UInt64(truncatingIfNeeded: pattern), e) }
    return (exponentField == 0 ? fraction : fraction | 1 << UInt64(precision - 1), e)
  }
  /// The power of two below a finite value that isn't 0.
  var logarithm: Int { let (s, e) = parts; return 63 - s.leadingZeroBitCount + e }

  static func infinity(width: Int, isNegative: Bool) -> SoptFloat {
    var r = SoptFloat(width: width, 0)!
    r.bits = UInt128(2 * r.maxExponent + 1) << UInt128(r.stored) | (width == 80 ? 1 << 63 : 0)
    return isNegative ? r.negated : r
  }
  var negated: SoptFloat { SoptFloat(width: width, bits ^ 1 << UInt128(width - 1))! }

  struct Status { var overflow = false, inexact = false, underflow = false }

  /// The nearest value, to even. `sticky`: there are more bits below, not all 0.
  static func rounding(_ s: UInt128, _ exponent: Int, sticky: Bool = false, isNegative: Bool, width: Int) -> (SoptFloat, Status) {
    var r = SoptFloat(width: width, 0)!, status = Status()
    if s != 0 {
      let p = r.precision, top = 127 - s.leadingZeroBitCount
      var e = top + exponent
      let drop = top - (p - 1) + max(0, r.minExponent - e)
      var kept: UInt128 = 0
      if drop <= 0 { kept = s << UInt128(-drop) } else {
        kept = drop > 127 ? 0 : s >> UInt128(drop)
        // The first bit that goes, and the rest.
        let half = drop > 128 ? false : s >> UInt128(drop - 1) & 1 != 0
        let rest = sticky || (drop > 128 ? true : s & SoptWide.mask(drop - 1) != 0)
        status.inexact = half || rest
        if half && (rest || kept & 1 != 0) { kept += 1 }
        if kept >> UInt128(p) != 0 { kept >>= 1; e += 1 }
      }
      let isNormal = kept >> UInt128(p - 1) != 0
      if isNormal && max(e, r.minExponent) > r.maxExponent {
        status.overflow = true
        status.inexact = true
        return (infinity(width: width, isNegative: isNegative), status)
      }
      status.underflow = !isNormal && status.inexact
      let field = isNormal ? max(e, r.minExponent) + r.maxExponent : 0
      r.bits = UInt128(field) << UInt128(r.stored) | (width == 80 ? kept : kept & SoptWide.mask(p - 1))
    }
    return (isNegative ? r.negated : r, status)
  }

  static func converting(_ l: SoptLiteral, width: Int) -> (SoptFloat, Status) {
    let m = l.magnitude, n = m.count
    var top = n - 1
    while top > 1 && m[top] == 0 { top -= 1 }
    if n == 1 { return rounding(UInt128(m[0]), 0, isNegative: l.isNegative, width: width) }
    if top < 2 { return rounding(UInt128(m[1]) << 64 | UInt128(m[0]), 0, isNegative: l.isNegative, width: width) }
    let sticky = m[..<(top - 1)].contains { $0 != 0 }
    return rounding(UInt128(m[top]) << 64 | UInt128(m[top - 1]), (top - 1) * 64, sticky: sticky, isNegative: l.isNegative, width: width)
  }

  func converted(to width: Int) -> (SoptFloat, Status) {
    if isNaN {
      var r = SoptFloat.infinity(width: width, isNegative: isNegative)
      let shift = r.precision - precision
      let f = shift >= 0 ? UInt128(fraction) << UInt128(shift) : UInt128(fraction) >> UInt128(-shift)
      r.bits |= f | 1 << UInt128(r.precision - 2)
      return (r, Status())
    }
    if isInfinite { return (SoptFloat.infinity(width: width, isNegative: isNegative), Status()) }
    let (s, e) = parts
    return SoptFloat.rounding(UInt128(s), e, isNegative: isNegative, width: width)
  }

  /// Towards zero; nil if the integer doesn't fit.
  func integer(width: Int, signed: Bool) -> SoptWide? {
    if isNaN || isInfinite { return nil }
    let (s, e) = parts
    if s == 0 || e <= -64 { return SoptWide(0, width) }
    if e > 0 && 64 - s.leadingZeroBitCount + e > 128 { return nil }
    let m = e >= 0 ? UInt128(s) << UInt128(e) : UInt128(s) >> UInt128(-e)
    let (r, overflow) = SoptWide.number(isNegative, m, width, signed: signed)
    return overflow ? nil : r
  }

  /// To an integral value, ties to even.
  var rounded: SoptFloat {
    if isNaN || isInfinite || isZero { return self }
    let (s, e) = parts
    if e >= 0 { return self }
    var m: UInt64 = 0
    if e >= -64 {
      let n = UInt64(-e)
      m = n == 64 ? 0 : s >> n
      let half = s >> (n - 1) & 1 != 0, rest = s & ((1 << (n - 1)) - 1) != 0
      if half && (rest || m & 1 != 0) { m += 1 }
    }
    return SoptFloat.rounding(UInt128(m), 0, isNegative: isNegative, width: width).0
  }

  enum Operation { case add, subtract, multiply, divide }
  /// Nil for the format of 80 bits.
  static func compute(_ op: Operation, _ a: SoptFloat, _ b: SoptFloat) -> SoptFloat? {
    let w = a.width
    if w == 80 || w != b.width { return nil }
    for x in [a, b] where x.isNaN { return SoptFloat(width: w, x.bits | 1 << UInt128(x.precision - 2)) }
    var r: SoptFloat
    if w == 64 {
      let x = Double(bitPattern: UInt64(a.bits)), y = Double(bitPattern: UInt64(b.bits))
      let z = op == .add ? x + y : op == .subtract ? x - y : op == .multiply ? x * y : x / y
      r = SoptFloat(width: 64, UInt128(z.bitPattern))!
    } else {
      // Float has more than twice the bits of 16-bit numbers: rounding twice changes nothing.
      let p = a.converted(to: 32).0, q = b.converted(to: 32).0
      let x = Float(bitPattern: UInt32(p.bits)), y = Float(bitPattern: UInt32(q.bits))
      let z = op == .add ? x + y : op == .subtract ? x - y : op == .multiply ? x * y : x / y
      r = SoptFloat(width: 32, UInt128(z.bitPattern))!
      if w == 16 { r = r.converted(to: 16).0 }
    }
    // Processors differ in the sign.
    if r.isNaN { r = infinity(width: w, isNegative: false); r.bits |= 1 << UInt128(r.precision - 2) }
    return r
  }

  /// Neither is a NaN.
  static func isLess(_ a: SoptFloat, _ b: SoptFloat) -> Bool {
    if a.isZero && b.isZero { return false }
    if a.isNegative != b.isNegative { return a.isNegative }
    return a.isNegative ? a.pattern > b.pattern : a.pattern < b.pattern
  }
  static func isEqual(_ a: SoptFloat, _ b: SoptFloat) -> Bool { a.bits == b.bits || a.isZero && b.isZero }

  /// APFloat::toString. `digits`: how many at most, 0 for as many as tell all values apart.
  func text(digits: Int = 0, padding: Int = 3) -> String {
    if isNaN { return "NaN" }
    if isInfinite { return isNegative ? "-Inf" : "+Inf" }
    if isZero { return isNegative ? "-0" : "0" }
    let limit = digits > 0 ? digits : 2 + precision * 59 / 196
    // The digits, last one first, times ten to the `exponent`.
    var (s, e) = parts
    let zeros = s.trailingZeroBitCount
    s >>= UInt64(zeros)
    e += zeros
    var limbs = [s % 1_000_000_000, s / 1_000_000_000 % 1_000_000_000, s / 1_000_000_000_000_000_000]
    func multiply(_ by: UInt64) {
      var carry: UInt64 = 0
      for k in limbs.indices { let v = limbs[k] * by + carry; limbs[k] = v % 1_000_000_000; carry = v / 1_000_000_000 }
      if carry != 0 { limbs.append(carry) }
    }
    var left = abs(e)
    while left > 0 {
      let n = min(left, 12)
      var by: UInt64 = 1
      for _ in 0 ..< n { by *= e > 0 ? 2 : 5 }
      multiply(by)
      left -= n
    }
    var exponent = min(e, 0), all: [UInt8] = []
    for l in limbs { var l = l; for _ in 0 ..< 9 { all.append(UInt8(l % 10)); l /= 10 } }
    while all.last == 0 { all.removeLast() }
    if all.count > limit {
      var first = all.count - limit
      if all[first - 1] >= 5 {
        while first < all.count && all[first] == 9 { first += 1 }
        if first == all.count { all.append(1) } else { all[first] += 1 }
      }
      exponent += first
      all.removeFirst(first)
    }
    let extra = all.prefix { $0 == 0 }.count
    exponent += extra
    all.removeFirst(extra)

    let n = all.count, leading = exponent + n - 1
    let isScientific = exponent >= 0 ? exponent > padding || n + exponent > limit : leading < 0 && -leading > padding
    let text = all.reversed().map { $0 + 0x30 }
    var out: [UInt8] = isNegative ? [0x2d] : []
    if isScientific {
      out += [text[0], 0x2e]
      out += n == 1 ? [0x30] : text[1...]
      return String(decoding: out, as: UTF8.self) + (leading < 0 ? "E-" : "E+") + String(abs(leading))
    }
    if exponent >= 0 { out += text; out += [UInt8](repeating: 0x30, count: exponent) }
    else if leading >= 0 { out += text[...leading]; out.append(0x2e); out += text[(leading + 1)...] }
    else { out += [0x30, 0x2e]; out += [UInt8](repeating: 0x30, count: -leading - 1); out += text }
    return String(decoding: out, as: UTF8.self)
  }
}
