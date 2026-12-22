// Integers of every width, floats, and conversions between them. Trivial types only.

@inline(never) func say(_ label: StaticString, _ v: UInt64) { puts(label); puts(" "); printHex(v); newline() }
@inline(never) func say(_ label: StaticString, _ v: Int) { say(label, UInt64(bitPattern: Int64(v))) }
@inline(never) func say(_ label: StaticString, _ v: Double) { say(label, v.bitPattern) }
@inline(never) func say(_ label: StaticString, _ v: Bool) { say(label, v ? 1 : 0) }

/// A generator, so that nothing is known when the program is compiled.
struct Dice {
    var state: UInt64
    @inline(never) mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    /// Small and extreme numbers more often than others.
    @inline(never) mutating func interesting() -> UInt64 {
        let v = next()
        switch v & 7 {
        case 0: return v >> 61
        case 1: return ~(v >> 61)
        case 2: return 0x8000_0000_0000_0000 &+ (v >> 62)
        case 3: return 1 << (v >> 58)
        case 4: return v >> (v >> 59)
        default: return v
        }
    }
}

struct Mix {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    mutating func add(_ v: UInt64) { h = (h ^ v) &* 0x100_0000_01b3; h ^= h >> 29 }
    mutating func add(_ v: Bool) { add(v ? 1 : 2) }
}

@inline(never) func integers<T: FixedWidthInteger & BinaryInteger>(_ label: StaticString, _ type: T.Type, _ dice: inout Dice) {
    var m = Mix()
    for _ in 0 ..< 200 {
        let a = T(truncatingIfNeeded: dice.interesting()), b = T(truncatingIfNeeded: dice.interesting())
        func put(_ x: T) { m.add(UInt64(truncatingIfNeeded: x)) }
        m.add(UInt64(truncatingIfNeeded: a &+ b)); m.add(UInt64(truncatingIfNeeded: a &- b)); m.add(UInt64(truncatingIfNeeded: a &* b))
        m.add(UInt64(truncatingIfNeeded: a & b)); m.add(UInt64(truncatingIfNeeded: a | b)); m.add(UInt64(truncatingIfNeeded: a ^ ~b))
        m.add(UInt64(truncatingIfNeeded: a &<< b)); m.add(UInt64(truncatingIfNeeded: a &>> b))
        m.add(UInt64(truncatingIfNeeded: a << (b & 31))); m.add(UInt64(truncatingIfNeeded: a >> (b & 31)))
        let s = a.addingReportingOverflow(b), d = a.subtractingReportingOverflow(b), p = a.multipliedReportingOverflow(by: b)
        m.add(UInt64(truncatingIfNeeded: s.partialValue)); m.add(s.overflow)
        m.add(UInt64(truncatingIfNeeded: d.partialValue)); m.add(d.overflow)
        m.add(UInt64(truncatingIfNeeded: p.partialValue)); m.add(p.overflow)
        let q = a.dividedReportingOverflow(by: b), r = a.remainderReportingOverflow(dividingBy: b)
        m.add(UInt64(truncatingIfNeeded: q.partialValue)); m.add(q.overflow)
        m.add(UInt64(truncatingIfNeeded: r.partialValue)); m.add(r.overflow)
        m.add(a < b); m.add(a <= b); m.add(a == b)
        m.add(UInt64(a.leadingZeroBitCount)); m.add(UInt64(a.trailingZeroBitCount)); m.add(UInt64(a.nonzeroBitCount))
        m.add(UInt64(truncatingIfNeeded: a.byteSwapped))
    }
    say(label, m.h)
}

@inline(never) func narrowing(_ dice: inout Dice) {
    var m = Mix()
    for _ in 0 ..< 400 {
        let u = dice.interesting(), i = Int64(bitPattern: u)
        if let x = Int8(exactly: i) { m.add(UInt64(truncatingIfNeeded: x)) } else { m.add(3) }
        if let x = UInt8(exactly: i) { m.add(UInt64(x)) } else { m.add(4) }
        if let x = Int16(exactly: u) { m.add(UInt64(truncatingIfNeeded: x)) } else { m.add(5) }
        if let x = UInt32(exactly: u) { m.add(UInt64(x)) } else { m.add(6) }
        if let x = Int32(exactly: i) { m.add(UInt64(truncatingIfNeeded: x)) } else { m.add(7) }
        if let x = Int64(exactly: u) { m.add(UInt64(truncatingIfNeeded: x)) } else { m.add(8) }
        m.add(UInt64(UInt8(clamping: i))); m.add(UInt64(bitPattern: Int64(Int16(clamping: i))))
    }
    say("narrowing", m.h)
}

@inline(never) func floats(_ dice: inout Dice) {
    var m = Mix()
    for _ in 0 ..< 300 {
        let a = Double(Int64(truncatingIfNeeded: dice.interesting()) >> 20) / 1024, b = Double(dice.next() & 0xffff) / 7 - 300
        m.add((a + b).bitPattern); m.add((a - b).bitPattern); m.add((a * b).bitPattern); m.add((a / b).bitPattern)
        m.add(a.magnitude.squareRoot().bitPattern); m.add((-a).bitPattern)
        m.add(a < b); m.add(a <= b); m.add(a == b); m.add(a != a)
        let f = Float(a), g = Float(b)
        m.add(UInt64((f * g).bitPattern)); m.add(UInt64((f + g).bitPattern)); m.add(Double(f).bitPattern)
        m.add(UInt64(bitPattern: Int64(b))); m.add(UInt64(bitPattern: Int64(Int32(b))))
        m.add(Double(dice.next()).bitPattern); m.add(UInt64(Float(dice.next()).bitPattern))
        m.add(Double(Int32(truncatingIfNeeded: dice.next())).bitPattern)
        m.add(UInt64(b.magnitude)); m.add(UInt64(a.exponent.magnitude)); m.add(a.significandBitPattern); m.add(a.sign == .minus)
        if let x = Int(exactly: a) { m.add(UInt64(bitPattern: Int64(x))) } else { m.add(9) }
        m.add(Double.maximum(a, b).bitPattern); m.add(a.isFinite && !b.isNaN)
    }
    say("floats", m.h)
}

@inline(never) func wide(_ dice: inout Dice) {
    var m = Mix()
    for _ in 0 ..< 200 {
        let a = dice.interesting(), b = dice.interesting() | 1
        let p = a.multipliedFullWidth(by: b)
        m.add(p.high); m.add(p.low)
        let q = b.dividingFullWidth((a % b, dice.next()))
        m.add(q.quotient); m.add(q.remainder)
        let s = Int64(bitPattern: a).multipliedFullWidth(by: Int64(bitPattern: b))
        m.add(UInt64(bitPattern: s.high)); m.add(s.low)
        let x = UInt128(a) << 64 | UInt128(b), y = UInt128(dice.next())
        let z = x &* y &+ (x >> 13)
        m.add(UInt64(truncatingIfNeeded: z)); m.add(UInt64(truncatingIfNeeded: z >> 64)); m.add(x < y)
    }
    say("wide", m.h)
}

@inline(never) func trapsOn(_ a: Int8, _ b: Int8) -> Int8 { a + b }

var dice = Dice(state: UInt64(wifferArgc))
integers("Int8", Int8.self, &dice)
integers("UInt8", UInt8.self, &dice)
integers("Int16", Int16.self, &dice)
integers("UInt16", UInt16.self, &dice)
integers("Int32", Int32.self, &dice)
integers("UInt32", UInt32.self, &dice)
integers("Int64", Int64.self, &dice)
integers("UInt64", UInt64.self, &dice)
integers("Int", Int.self, &dice)
narrowing(&dice)
floats(&dice)
wide(&dice)
say("before", Int(trapsOn(100, 27)))
// The last line is a trap: an addition that overflows.
say("after", Int(trapsOn(100, Int8(27 + wifferArgc))))
