// Temporal (JS_ROADMAP T11): exact arithmetic and the ISO 8601 calendar.
//
// Everything here is pure Swift with no heap access:
//   JSTI128              a signed 128-bit integer (two's complement hi/lo),
//                        for epoch nanoseconds (|ns| <= 8.64e21) and time
//                        durations (|d| <= 2^53 * 1e9). No compiler-rt
//                        helpers: division is shift-subtract on 64-bit
//                        halves, so it builds for the freestanding target.
//   jstDivToDouble       a correctly rounded quotient of two JSTI128s (the
//                        spec's "total" values are exact rationals).
//   JSTDate, JSTTime, JSTDateTime   ISO Date / Time / Date-Time Records.
//   JSTUnit, JSTRoundingMode         Table 21 units and rounding modes.
//   JSTDuration, JSTDateDuration, JSTInternalDuration
//                        Duration slots (float64 integers), Date Duration
//                        Records and Internal Duration Records.
// The algorithms follow the Temporal proposal text step by step (section
// numbers in the comments are those of tc39.es/proposal-temporal).

// MARK: - 128-bit integers

struct JSTU128: Equatable {
    var hi: UInt64
    var lo: UInt64

    static let zero = JSTU128(hi: 0, lo: 0)
    var isZero: Bool { hi == 0 && lo == 0 }
    var bitLength: Int { hi != 0 ? 128 - hi.leadingZeroBitCount : 64 - lo.leadingZeroBitCount }

    static func < (a: JSTU128, b: JSTU128) -> Bool { a.hi != b.hi ? a.hi < b.hi : a.lo < b.lo }
    static func >= (a: JSTU128, b: JSTU128) -> Bool { !(a < b) }

    static func + (a: JSTU128, b: JSTU128) -> JSTU128 {
        let (l, c) = a.lo.addingReportingOverflow(b.lo)
        return JSTU128(hi: a.hi &+ b.hi &+ (c ? 1 : 0), lo: l)
    }
    static func - (a: JSTU128, b: JSTU128) -> JSTU128 {
        let (l, c) = a.lo.subtractingReportingOverflow(b.lo)
        return JSTU128(hi: a.hi &- b.hi &- (c ? 1 : 0), lo: l)
    }
    func shl(_ n: Int) -> JSTU128 {
        if n == 0 { return self }
        if n >= 128 { return .zero }
        if n >= 64 { return JSTU128(hi: lo << UInt64(n - 64), lo: 0) }
        return JSTU128(hi: (hi << UInt64(n)) | (lo >> UInt64(64 - n)), lo: lo << UInt64(n))
    }
    func shr(_ n: Int) -> JSTU128 {
        if n == 0 { return self }
        if n >= 128 { return .zero }
        if n >= 64 { return JSTU128(hi: 0, lo: hi >> UInt64(n - 64)) }
        return JSTU128(hi: hi >> UInt64(n), lo: (lo >> UInt64(n)) | (hi << UInt64(64 - n)))
    }
    /// Low 128 bits of self * m.
    func mul(_ m: UInt64) -> JSTU128 {
        let p = lo.multipliedFullWidth(by: m)
        return JSTU128(hi: hi &* m &+ p.high, lo: p.low)
    }
    /// (quotient, remainder); d must not be zero.
    func divMod(_ d: JSTU128) -> (JSTU128, JSTU128) {
        if hi == 0 && d.hi == 0 { return (JSTU128(hi: 0, lo: lo / d.lo), JSTU128(hi: 0, lo: lo % d.lo)) }
        if self < d { return (.zero, self) }
        if d.hi == 0 && d.lo <= 0xFFFF_FFFF {
            // Four 32-bit digits, each step fits in 64 bits.
            let dv = d.lo
            var r: UInt64 = 0
            var q = JSTU128.zero
            let digits: [UInt64] = [hi >> 32, hi & 0xFFFF_FFFF, lo >> 32, lo & 0xFFFF_FFFF]
            for dig in digits {
                let cur = (r << 32) | dig
                q = q.shl(32) + JSTU128(hi: 0, lo: cur / dv)
                r = cur % dv
            }
            return (q, JSTU128(hi: 0, lo: r))
        }
        var q = JSTU128.zero
        var r = JSTU128.zero
        var i = bitLength - 1
        while i >= 0 {
            r = r.shl(1)
            let bit = i >= 64 ? (hi >> UInt64(i - 64)) & 1 : (lo >> UInt64(i)) & 1
            r.lo |= bit
            if r >= d {
                r = r - d
                if i >= 64 { q.hi |= 1 << UInt64(i - 64) } else { q.lo |= 1 << UInt64(i) }
            }
            i -= 1
        }
        return (q, r)
    }
}

/// Correctly rounded (half to even) double of magnitude u, plus a sticky
/// bit for nonzero bits below u's last bit, times 2^exp2.
func jstRoundToDouble(_ u: JSTU128, sticky stickyIn: Bool, exp2: Int, negative: Bool) -> Double {
    if u.isZero { return negative ? -0.0 : 0.0 }
    var sticky = stickyIn
    let n = u.bitLength
    var m: UInt64
    var e = exp2
    if n > 64 {
        let s = n - 64
        let dropped = u.shl(128 - s)
        if !dropped.isZero { sticky = true }
        m = u.shr(s).lo
        e += s
    } else {
        m = u.lo << UInt64(64 - n)
        e -= 64 - n
    }
    // m has bit 63 set: keep 53 bits.
    let low = m & 0x7FF
    var top = m >> 11
    e += 11
    let half: UInt64 = 0x400
    if low > half || (low == half && (sticky || top & 1 == 1)) {
        top += 1
        if top == 1 << 53 { top >>= 1; e += 1 }
    }
    let v = Double(sign: negative ? .minus : .plus, exponent: e, significand: Double(top))
    return v
}

struct JSTI128: Equatable, Comparable {
    var hi: Int64
    var lo: UInt64

    init(hi: Int64, lo: UInt64) { self.hi = hi; self.lo = lo }
    init(_ v: Int) { hi = v < 0 ? -1 : 0; lo = UInt64(bitPattern: Int64(v)) }

    static let zero = JSTI128(0)
    var isNegative: Bool { hi < 0 }
    var isZero: Bool { hi == 0 && lo == 0 }
    var signum: Int { hi < 0 ? -1 : (isZero ? 0 : 1) }

    static func < (a: JSTI128, b: JSTI128) -> Bool { a.hi != b.hi ? a.hi < b.hi : a.lo < b.lo }

    static func + (a: JSTI128, b: JSTI128) -> JSTI128 {
        let (l, c) = a.lo.addingReportingOverflow(b.lo)
        return JSTI128(hi: a.hi &+ b.hi &+ (c ? 1 : 0), lo: l)
    }
    static prefix func - (a: JSTI128) -> JSTI128 {
        let l = ~a.lo &+ 1
        return JSTI128(hi: ~a.hi &+ (l == 0 ? 1 : 0), lo: l)
    }
    static func - (a: JSTI128, b: JSTI128) -> JSTI128 { a + (-b) }
    static func += (a: inout JSTI128, b: JSTI128) { a = a + b }

    var magnitude: JSTU128 {
        let v = isNegative ? -self : self
        return JSTU128(hi: UInt64(bitPattern: v.hi), lo: v.lo)
    }
    init(magnitude m: JSTU128, negative: Bool) {
        let v = JSTI128(hi: Int64(bitPattern: m.hi), lo: m.lo)
        self = negative ? -v : v
    }
    var abs: JSTI128 { isNegative ? -self : self }

    static func * (a: JSTI128, m: Int) -> JSTI128 {
        let neg = a.isNegative != (m < 0)
        let p = a.magnitude.mul(m.magnitude == 0 ? 0 : UInt64(m.magnitude))
        return JSTI128(magnitude: p, negative: neg && !p.isZero)
    }
    static func * (a: JSTI128, b: JSTI128) -> JSTI128 {
        // Only used where the product fits; low 128 bits.
        let am = a.magnitude, bm = b.magnitude
        let p1 = am.mul(bm.lo)
        let p2 = JSTU128(hi: am.lo &* bm.hi, lo: 0)
        let p = p1 + p2
        return JSTI128(magnitude: p, negative: (a.isNegative != b.isNegative) && !p.isZero)
    }

    /// Truncating division: (q, r) with r having the sign of self.
    func quotientAndRemainder(dividingBy d: JSTI128) -> (JSTI128, JSTI128) {
        let (q, r) = magnitude.divMod(d.magnitude)
        return (JSTI128(magnitude: q, negative: isNegative != d.isNegative && !q.isZero),
                JSTI128(magnitude: r, negative: isNegative && !r.isZero))
    }
    /// Floor division; the remainder has the sign of d (d > 0: 0 <= r < d).
    func floorDivMod(_ d: JSTI128) -> (JSTI128, JSTI128) {
        var (q, r) = quotientAndRemainder(dividingBy: d)
        if !r.isZero && (r.isNegative != d.isNegative) {
            q = q - JSTI128(1)
            r = r + d
        }
        return (q, r)
    }
    func floorDivMod(_ d: Int) -> (JSTI128, Int) {
        let (q, r) = floorDivMod(JSTI128(d))
        return (q, Int(truncatingIfNeeded: Int64(bitPattern: r.lo)))
    }

    /// The value as an Int when it fits in 64 bits.
    var int: Int? {
        if hi == 0 && lo <= UInt64(Int64.max) { return Int(Int64(bitPattern: lo)) }
        if hi == -1 && lo >= UInt64(1) << 63 { return Int(Int64(bitPattern: lo)) }
        return nil
    }
    /// Clamped to Int (for values known to be small).
    var clampedInt: Int { int ?? (isNegative ? Int.min : Int.max) }

    /// 𝔽(x): the nearest double (ties to even).
    var double: Double {
        if let i = int, i.magnitude < (1 << 53) { return Double(i) }
        return jstRoundToDouble(magnitude, sticky: false, exp2: 0, negative: isNegative)
    }

    /// An integral double as an exact JSTI128 (nil when not integral or too big).
    static func exact(_ d: Double) -> JSTI128? {
        guard d.isFinite, d == d.rounded(.towardZero) else { return nil }
        let a = Swift.abs(d)
        if a < 9.0e15 { return JSTI128(Int(d)) }
        if a >= 1.0e38 { return nil }
        let e = Int(a.exponent)
        let sig = (UInt64(1) << 52) | a.significandBitPattern
        let m = JSTU128(hi: 0, lo: sig)
        let u = e >= 52 ? m.shl(e - 52) : m.shr(52 - e)
        return JSTI128(magnitude: u, negative: d < 0)
    }

    /// Decimal digits (with a leading "-" when negative).
    var decimal: String {
        if let i = int { return String(i) }
        var m = magnitude
        var digits: [UInt8] = []
        let ten18 = JSTU128(hi: 0, lo: 1_000_000_000_000_000_000)
        while !m.isZero {
            let (q, r) = m.divMod(ten18)
            var chunk = r.lo
            let last = q.isZero
            var n = 0
            while (last && chunk > 0) || (!last && n < 18) {
                digits.append(UInt8(48 + chunk % 10))
                chunk /= 10
                n += 1
            }
            m = q
        }
        if digits.isEmpty { digits = [48] }
        if isNegative { digits.append(45) }
        return String(decoding: digits.reversed(), as: UTF8.self)
    }
}

/// n / d as a correctly rounded double (d != 0).
func jstDivToDouble(_ n: JSTI128, _ d: JSTI128) -> Double {
    let neg = n.isNegative != d.isNegative
    if n.isZero { return 0 }
    let dm = d.magnitude
    var (q, r) = n.magnitude.divMod(dm)
    var e = 0
    while q.bitLength < 66 {
        r = r.shl(1)
        q = q.shl(1)
        if r >= dm { r = r - dm; q.lo |= 1 }
        e -= 1
    }
    return jstRoundToDouble(q, sticky: !r.isZero, exp2: e, negative: neg)
}

let jstNsPerDay = JSTI128(86_400_000_000_000)
/// nsMaxInstant = 10^8 days.
let jstNsMaxInstant = JSTI128(hi: 468, lo: 6_923_773_503_929_843_712)
let jstNsMinInstant = JSTI128(hi: -469, lo: 11_522_970_569_779_707_904)
/// maxTimeDuration = 2^53 * 10^9 - 1.
let jstMaxTimeDurationExact = JSTI128(hi: 488_281, lo: 4_611_686_018_427_387_903)

func jstIsValidEpochNs(_ ns: JSTI128) -> Bool { !(ns < jstNsMinInstant) && !(jstNsMaxInstant < ns) }

// MARK: - ISO calendar

struct JSTDate: Equatable {
    var year: Int
    var month: Int
    var day: Int
}

struct JSTTime: Equatable {
    var hour = 0, minute = 0, second = 0, millisecond = 0, microsecond = 0, nanosecond = 0
    var days = 0
    static let midnight = JSTTime()
    static let noon = JSTTime(hour: 12)
    /// Nanoseconds since midnight.
    var nsOfDay: Int {
        ((((hour * 60 + minute) * 60 + second) * 1000 + millisecond) * 1000 + microsecond) * 1000 + nanosecond
    }
    var subSecondNs: Int { millisecond * 1_000_000 + microsecond * 1000 + nanosecond }
    static func fromNsOfDay(_ n: Int, days: Int = 0) -> JSTTime {
        var t = JSTTime()
        t.nanosecond = n % 1000
        t.microsecond = (n / 1000) % 1000
        t.millisecond = (n / 1_000_000) % 1000
        t.second = (n / 1_000_000_000) % 60
        t.minute = (n / 60_000_000_000) % 60
        t.hour = n / 3_600_000_000_000
        t.days = days
        return t
    }
}

struct JSTDateTime: Equatable {
    var date: JSTDate
    var time: JSTTime
}

@inline(__always) func jstFloorDiv(_ a: Int, _ b: Int) -> Int {
    let q = a / b
    return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
}
@inline(__always) func jstMod(_ a: Int, _ b: Int) -> Int { a - jstFloorDiv(a, b) * b }

func jstIsLeapYear(_ y: Int) -> Bool { jstMod(y, 4) == 0 && (jstMod(y, 100) != 0 || jstMod(y, 400) == 0) }

func jstDaysInMonth(_ y: Int, _ m: Int) -> Int {
    switch m {
    case 1, 3, 5, 7, 8, 10, 12: return 31
    case 4, 6, 9, 11: return 30
    default: return jstIsLeapYear(y) ? 29 : 28
    }
}

func jstDaysInYear(_ y: Int) -> Int { jstIsLeapYear(y) ? 366 : 365 }

/// ISODateToEpochDays with a 1-based month in 1...12.
func jstEpochDays(_ y0: Int, _ m: Int, _ d: Int) -> Int {
    let y = m <= 2 ? y0 - 1 : y0
    let era = jstFloorDiv(y, 400)
    let yoe = y - era * 400
    let mp = m > 2 ? m - 3 : m + 9
    let doy = (153 * mp + 2) / 5 + d - 1
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
    return era * 146097 + doe - 719468
}

func jstEpochDays(_ d: JSTDate) -> Int { jstEpochDays(d.year, d.month, d.day) }

func jstDateFromEpochDays(_ z0: Int) -> JSTDate {
    let z = z0 + 719468
    let era = jstFloorDiv(z, 146097)
    let doe = z - era * 146097
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
    let y = yoe + era * 400
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
    let mp = (5 * doy + 2) / 153
    let d = doy - (153 * mp + 2) / 5 + 1
    let m = mp < 10 ? mp + 3 : mp - 9
    return JSTDate(year: m <= 2 ? y + 1 : y, month: m, day: d)
}

func jstIsValidISODate(_ y: Int, _ m: Int, _ d: Int) -> Bool {
    if m < 1 || m > 12 { return false }
    return d >= 1 && d <= jstDaysInMonth(y, m)
}

func jstIsValidTime(_ h: Int, _ mi: Int, _ s: Int, _ ms: Int, _ us: Int, _ ns: Int) -> Bool {
    h >= 0 && h <= 23 && mi >= 0 && mi <= 59 && s >= 0 && s <= 59 &&
        ms >= 0 && ms <= 999 && us >= 0 && us <= 999 && ns >= 0 && ns <= 999
}

func jstAddDays(_ d: JSTDate, _ days: Int) -> JSTDate { jstDateFromEpochDays(jstEpochDays(d) + days) }

/// BalanceISOYearMonth.
func jstBalanceYearMonth(_ y: Int, _ m: Int) -> (Int, Int) {
    (y + jstFloorDiv(m - 1, 12), jstMod(m - 1, 12) + 1)
}

func jstCompareDate(_ a: JSTDate, _ b: JSTDate) -> Int {
    if a.year != b.year { return a.year > b.year ? 1 : -1 }
    if a.month != b.month { return a.month > b.month ? 1 : -1 }
    if a.day != b.day { return a.day > b.day ? 1 : -1 }
    return 0
}

func jstCompareTime(_ a: JSTTime, _ b: JSTTime) -> Int {
    let x = a.nsOfDay, y = b.nsOfDay
    return x > y ? 1 : (x < y ? -1 : 0)
}

func jstCompareDateTime(_ a: JSTDateTime, _ b: JSTDateTime) -> Int {
    let c = jstCompareDate(a.date, b.date)
    return c != 0 ? c : jstCompareTime(a.time, b.time)
}

/// ISODayOfWeek: 1 = Monday ... 7 = Sunday.
func jstDayOfWeek(_ d: JSTDate) -> Int {
    let w = jstMod(jstEpochDays(d) + 4, 7)
    return w == 0 ? 7 : w
}

func jstDayOfYear(_ d: JSTDate) -> Int { jstEpochDays(d) - jstEpochDays(d.year, 1, 1) + 1 }

/// ISOWeekOfYear: (week, year).
func jstWeekOfYear(_ d: JSTDate) -> (Int, Int) {
    let year = d.year
    let doy = jstDayOfYear(d)
    let dow = jstDayOfWeek(d)
    let week = jstFloorDiv(doy + 7 - dow + 3, 7)
    if week < 1 {
        let jan1 = jstDayOfWeek(JSTDate(year: year, month: 1, day: 1))
        if jan1 == 5 { return (53, year - 1) }
        if jan1 == 6 && jstIsLeapYear(year - 1) { return (53, year - 1) }
        return (52, year - 1)
    }
    if week == 53 {
        if jstDaysInYear(year) - doy < 4 - dow { return (1, year + 1) }
    }
    return (week, year)
}

/// RegulateISODate; nil = reject failed.
func jstRegulateDate(_ y: Int, _ m: Int, _ d: Int, constrain: Bool) -> JSTDate? {
    if constrain {
        let mm = max(1, min(12, m))
        let dd = max(1, min(jstDaysInMonth(y, mm), d))
        return JSTDate(year: y, month: mm, day: dd)
    }
    guard jstIsValidISODate(y, m, d) else { return nil }
    return JSTDate(year: y, month: m, day: d)
}

func jstRegulateTime(_ h: Int, _ mi: Int, _ s: Int, _ ms: Int, _ us: Int, _ ns: Int, constrain: Bool) -> JSTTime? {
    if constrain {
        return JSTTime(hour: max(0, min(23, h)), minute: max(0, min(59, mi)), second: max(0, min(59, s)),
                       millisecond: max(0, min(999, ms)), microsecond: max(0, min(999, us)), nanosecond: max(0, min(999, ns)))
    }
    guard jstIsValidTime(h, mi, s, ms, us, ns) else { return nil }
    return JSTTime(hour: h, minute: mi, second: s, millisecond: ms, microsecond: us, nanosecond: ns)
}

/// AddTime: time + a time duration, balanced, with overflow days.
func jstAddTime(_ t: JSTTime, _ d: JSTI128) -> JSTTime {
    let total = JSTI128(t.nsOfDay) + d
    let (q, r) = total.floorDivMod(jstNsPerDay)
    return JSTTime.fromNsOfDay(r.clampedInt, days: q.clampedInt)
}

/// BalanceISODateTime for a date-time whose time is shifted by `ns`.
func jstBalanceDateTime(_ dt: JSTDateTime, addingNs ns: JSTI128) -> JSTDateTime {
    let t = jstAddTime(dt.time, ns)
    var t2 = t
    t2.days = 0
    return JSTDateTime(date: jstAddDays(dt.date, t.days), time: t2)
}

/// GetUTCEpochNanoseconds.
func jstUTCEpochNs(_ dt: JSTDateTime) -> JSTI128 {
    JSTI128(jstEpochDays(dt.date)) * jstNsPerDay + JSTI128(dt.time.nsOfDay)
}

/// GetISOPartsFromEpoch (any epoch ns; the result may be out of range).
func jstDateTimeFromEpochNs(_ ns: JSTI128) -> JSTDateTime {
    let (q, r) = ns.floorDivMod(jstNsPerDay)
    return JSTDateTime(date: jstDateFromEpochDays(q.clampedInt), time: JSTTime.fromNsOfDay(r.clampedInt))
}

func jstISODateTimeWithinLimits(_ dt: JSTDateTime) -> Bool {
    let days = jstEpochDays(dt.date)
    if Swift.abs(days) > 100_000_001 { return false }
    let ns = jstUTCEpochNs(dt)
    if !(jstNsMinInstant - jstNsPerDay < ns) { return false }
    if !(ns < jstNsMaxInstant + jstNsPerDay) { return false }
    return true
}

func jstISODateWithinLimits(_ d: JSTDate) -> Bool {
    // Guard huge years before epoch-day arithmetic.
    if d.year < -300_000 || d.year > 300_000 { return false }
    return jstISODateTimeWithinLimits(JSTDateTime(date: d, time: .noon))
}

func jstISOYearMonthWithinLimits(_ y: Int, _ m: Int) -> Bool {
    if y < -271821 || y > 275760 { return false }
    if y == -271821 && m < 4 { return false }
    if y == 275760 && m > 9 { return false }
    return true
}

/// CheckISODaysRange: false = RangeError.
func jstCheckISODaysRange(_ d: JSTDate) -> Bool {
    if d.year < -300_000 || d.year > 300_000 { return false }
    return Swift.abs(jstEpochDays(d)) <= 100_000_000
}

// MARK: - Units and rounding

enum JSTUnit: Int, Comparable {
    case year = 0, month, week, day, hour, minute, second, millisecond, microsecond, nanosecond

    static func < (a: JSTUnit, b: JSTUnit) -> Bool { a.rawValue < b.rawValue }

    var isCalendar: Bool { self == .year || self == .month || self == .week }
    var isDate: Bool { rawValue <= JSTUnit.day.rawValue }
    var singular: String {
        switch self {
        case .year: return "year"
        case .month: return "month"
        case .week: return "week"
        case .day: return "day"
        case .hour: return "hour"
        case .minute: return "minute"
        case .second: return "second"
        case .millisecond: return "millisecond"
        case .microsecond: return "microsecond"
        case .nanosecond: return "nanosecond"
        }
    }
    /// Length in nanoseconds (day and time units).
    var nanoseconds: Int {
        switch self {
        case .day: return 86_400_000_000_000
        case .hour: return 3_600_000_000_000
        case .minute: return 60_000_000_000
        case .second: return 1_000_000_000
        case .millisecond: return 1_000_000
        case .microsecond: return 1000
        default: return 1
        }
    }
    /// MaximumTemporalDurationRoundingIncrement (nil = unset).
    var maximumIncrement: Int? {
        switch self {
        case .hour: return 24
        case .minute, .second: return 60
        case .millisecond, .microsecond, .nanosecond: return 1000
        default: return nil
        }
    }
    /// LargerOfTwoTemporalUnits.
    static func larger(_ a: JSTUnit, _ b: JSTUnit) -> JSTUnit { a.rawValue <= b.rawValue ? a : b }
}

enum JSTRoundingMode {
    case ceil, floor, expand, trunc, halfCeil, halfFloor, halfExpand, halfTrunc, halfEven

    var negated: JSTRoundingMode {
        switch self {
        case .ceil: return .floor
        case .floor: return .ceil
        case .halfCeil: return .halfFloor
        case .halfFloor: return .halfCeil
        default: return self
        }
    }
}

enum JSTUnsignedRounding { case zero, infinity, halfZero, halfInfinity, halfEven }

func jstUnsignedRounding(_ m: JSTRoundingMode, negative: Bool) -> JSTUnsignedRounding {
    switch m {
    case .ceil: return negative ? .zero : .infinity
    case .floor: return negative ? .infinity : .zero
    case .expand: return .infinity
    case .trunc: return .zero
    case .halfCeil: return negative ? .halfZero : .halfInfinity
    case .halfFloor: return negative ? .halfInfinity : .halfZero
    case .halfExpand: return .halfInfinity
    case .halfTrunc: return .halfZero
    case .halfEven: return .halfEven
    }
}

/// ApplyUnsignedRoundingMode for x strictly between r1 and r1 + 1 (in units
/// of the increment): cmpHalf is the sign of (x - r1) - (r2 - x); r1Even
/// whether r1 (in increments) is even. Returns true to choose r2.
func jstRoundUp(_ u: JSTUnsignedRounding, cmpHalf: Int, r1Even: Bool) -> Bool {
    switch u {
    case .zero: return false
    case .infinity: return true
    default:
        if cmpHalf < 0 { return false }
        if cmpHalf > 0 { return true }
        switch u {
        case .halfZero: return false
        case .halfInfinity: return true
        default: return !r1Even
        }
    }
}

/// RoundNumberToIncrement on an exact integer.
func jstRoundToIncrement(_ x: JSTI128, _ inc: JSTI128, _ mode: JSTRoundingMode) -> JSTI128 {
    let neg = x.isNegative
    let (q, r) = x.abs.quotientAndRemainder(dividingBy: inc)
    if r.isZero { return x }
    let twice = r + r
    let cmp = twice < inc ? -1 : (inc < twice ? 1 : 0)
    let even = q.lo & 1 == 0
    let up = jstRoundUp(jstUnsignedRounding(mode, negative: neg), cmpHalf: cmp, r1Even: even)
    let rounded = up ? q + JSTI128(1) : q
    let v = rounded * inc
    return neg ? -v : v
}

/// RoundNumberToIncrementAsIfPositive.
func jstRoundToIncrementAsIfPositive(_ x: JSTI128, _ inc: JSTI128, _ mode: JSTRoundingMode) -> JSTI128 {
    let (q, r) = x.floorDivMod(inc)
    if r.isZero { return x }
    let twice = r + r
    let cmp = twice < inc ? -1 : (inc < twice ? 1 : 0)
    let even = q.lo & 1 == 0
    let up = jstRoundUp(jstUnsignedRounding(mode, negative: false), cmpHalf: cmp, r1Even: even)
    return (up ? q + JSTI128(1) : q) * inc
}

/// RoundNumberToIncrement on small integers.
func jstRoundIntToIncrement(_ x: Int, _ inc: Int, _ mode: JSTRoundingMode) -> Int {
    jstRoundToIncrement(JSTI128(x), JSTI128(inc), mode).clampedInt
}

// MARK: - Durations

struct JSTDateDuration: Equatable {
    var years: Double = 0, months: Double = 0, weeks: Double = 0, days: Double = 0
    var sign: Int {
        for v in [years, months, weeks, days] {
            if v < 0 { return -1 }
            if v > 0 { return 1 }
        }
        return 0
    }
}

struct JSTDuration: Equatable {
    var years: Double = 0, months: Double = 0, weeks: Double = 0, days: Double = 0
    var hours: Double = 0, minutes: Double = 0, seconds: Double = 0
    var milliseconds: Double = 0, microseconds: Double = 0, nanoseconds: Double = 0

    init() {}
    init(_ f: [Double]) {
        years = f[0]; months = f[1]; weeks = f[2]; days = f[3]; hours = f[4]
        minutes = f[5]; seconds = f[6]; milliseconds = f[7]; microseconds = f[8]; nanoseconds = f[9]
    }
    var fields: [Double] { [years, months, weeks, days, hours, minutes, seconds, milliseconds, microseconds, nanoseconds] }

    var sign: Int {
        for v in fields {
            if v < 0 { return -1 }
            if v > 0 { return 1 }
        }
        return 0
    }
    var negated: JSTDuration { JSTDuration(fields.map { $0 == 0 ? 0 : -$0 }) }

    /// DefaultTemporalLargestUnit.
    var defaultLargestUnit: JSTUnit {
        let f = fields
        for i in 0..<9 where f[i] != 0 { return JSTUnit(rawValue: i)! }
        return .nanosecond
    }

    var dateDuration: JSTDateDuration { JSTDateDuration(years: years, months: months, weeks: weeks, days: days) }
}

/// Exact nanoseconds of v units of `unitNs` (v integral and not huge).
func jstExactTimes(_ v: Double, _ unitNs: Int) -> JSTI128 {
    (JSTI128.exact(v) ?? .zero) * unitNs
}

/// IsValidDuration.
func jstIsValidDuration(_ f: [Double]) -> Bool {
    var sign = 0
    for v in f {
        if !v.isFinite { return false }
        if v < 0 {
            if sign > 0 { return false }
            sign = -1
        } else if v > 0 {
            if sign < 0 { return false }
            sign = 1
        }
    }
    let lim32 = 4294967296.0
    if Swift.abs(f[0]) >= lim32 || Swift.abs(f[1]) >= lim32 || Swift.abs(f[2]) >= lim32 { return false }
    // Each of days...nanoseconds alone may already exceed 2^53 seconds.
    let units = [86_400_000_000_000, 3_600_000_000_000, 60_000_000_000, 1_000_000_000, 1_000_000, 1000, 1]
    let maxNs = 9.007199254740992e24
    var total = JSTI128.zero
    for i in 0..<7 {
        let v = Swift.abs(f[3 + i])
        if v * Double(units[i]) >= maxNs * 2 { return false }
        total += jstExactTimes(v, units[i])
    }
    return total < jstMaxTimeDurationExact + JSTI128(1)
}

/// TimeDurationFromComponents (exact).
func jstTimeDuration(_ h: Double, _ mi: Double, _ s: Double, _ ms: Double, _ us: Double, _ ns: Double) -> JSTI128 {
    jstExactTimes(h, 3_600_000_000_000) + jstExactTimes(mi, 60_000_000_000) + jstExactTimes(s, 1_000_000_000) +
        jstExactTimes(ms, 1_000_000) + jstExactTimes(us, 1000) + jstExactTimes(ns, 1)
}

func jstTimeDurationValid(_ d: JSTI128) -> Bool { !(jstMaxTimeDurationExact < d.abs) }

struct JSTInternalDuration {
    var date: JSTDateDuration
    var time: JSTI128
    var sign: Int {
        let s = date.sign
        return s != 0 ? s : time.signum
    }
}

extension JSTDuration {
    /// ToInternalDurationRecord.
    var idur: JSTInternalDuration {
        JSTInternalDuration(date: dateDuration, time: jstTimeDuration(hours, minutes, seconds, milliseconds, microseconds, nanoseconds))
    }
    /// ToInternalDurationRecordWith24HourDays.
    var idur24: JSTInternalDuration {
        let t = jstTimeDuration(hours, minutes, seconds, milliseconds, microseconds, nanoseconds) + jstExactTimes(days, 86_400_000_000_000)
        return JSTInternalDuration(date: JSTDateDuration(years: years, months: months, weeks: weeks, days: 0), time: t)
    }
}

/// TemporalDurationFromInternal before validation: the ten fields.
func jstDurationFieldsFromInternal(_ d: JSTInternalDuration, _ largest: JSTUnit) -> [Double] {
    let sign = d.time.signum
    var ns = d.time.abs
    var us = JSTI128.zero, ms = JSTI128.zero, s = JSTI128.zero, mi = JSTI128.zero, h = JSTI128.zero, days = JSTI128.zero
    func split(_ x: inout JSTI128, _ by: Int) -> JSTI128 {
        let (q, r) = x.quotientAndRemainder(dividingBy: JSTI128(by))
        x = r
        return q
    }
    if largest <= .millisecond {
        us = split(&ns, 1000)
        if largest <= .millisecond { ms = split(&us, 1000) }
        if largest <= .second { s = split(&ms, 1000) }
        if largest <= .minute { mi = split(&s, 60) }
        if largest <= .hour { h = split(&mi, 60) }
        if largest <= .day { days = split(&h, 24) }
    } else if largest == .microsecond {
        us = split(&ns, 1000)
    }
    func f(_ x: JSTI128) -> Double {
        let v = x.double
        return sign < 0 ? (v == 0 ? 0 : -v) : v
    }
    let dd = d.date.days + f(days)
    return [d.date.years, d.date.months, d.date.weeks, dd == 0 ? 0 : dd, f(h), f(mi), f(s), f(ms), f(us), f(ns)]
}

// MARK: - Formatting helpers

func jstPad(_ v: Int, _ n: Int) -> String {
    var s = String(v)
    while s.utf8.count < n { s = "0" + s }
    return s
}

/// PadISOYear.
func jstPadYear(_ y: Int) -> String {
    if y >= 0 && y <= 9999 { return jstPad(y, 4) }
    return (y > 0 ? "+" : "-") + jstPad(Swift.abs(y), 6)
}

/// Precision: -1 = auto, -2 = minute, else 0...9 digits.
let jstPrecisionAuto = -1
let jstPrecisionMinute = -2

/// FormatFractionalSeconds.
func jstFormatFraction(_ sub: Int, _ precision: Int) -> String {
    if precision == 0 { return "" }
    var digits = Array(jstPad(sub, 9).utf8)
    if precision == jstPrecisionAuto {
        if sub == 0 { return "" }
        while let l = digits.last, l == 48 { digits.removeLast() }
    } else {
        digits = Array(digits[0..<precision])
    }
    return "." + String(decoding: digits, as: UTF8.self)
}

/// FormatTimeString.
func jstFormatTime(_ h: Int, _ m: Int, _ s: Int, _ sub: Int, _ precision: Int, separated: Bool = true) -> String {
    let sep = separated ? ":" : ""
    if precision == jstPrecisionMinute { return jstPad(h, 2) + sep + jstPad(m, 2) }
    return jstPad(h, 2) + sep + jstPad(m, 2) + sep + jstPad(s, 2) + jstFormatFraction(sub, precision)
}

/// FormatOffsetTimeZoneIdentifier.
func jstFormatOffsetMinutes(_ minutes: Int, separated: Bool = true) -> String {
    let sign = minutes >= 0 ? "+" : "-"
    let a = Swift.abs(minutes)
    return sign + jstFormatTime(a / 60, a % 60, 0, 0, jstPrecisionMinute, separated: separated)
}

/// FormatUTCOffsetNanoseconds.
func jstFormatOffsetNs(_ off: Int) -> String {
    let sign = off >= 0 ? "+" : "-"
    let a = Swift.abs(off)
    let h = a / 3_600_000_000_000
    let m = (a / 60_000_000_000) % 60
    let s = (a / 1_000_000_000) % 60
    let sub = a % 1_000_000_000
    return sign + jstFormatTime(h, m, s, sub, (s == 0 && sub == 0) ? jstPrecisionMinute : jstPrecisionAuto)
}

/// FormatDateTimeUTCOffsetRounded.
func jstFormatOffsetRounded(_ off: Int) -> String {
    let r = jstRoundToIncrement(JSTI128(off), JSTI128(60_000_000_000), .halfExpand).clampedInt
    return jstFormatOffsetMinutes(r / 60_000_000_000)
}

/// Decimal text of an integral double (no exponent form).
func jstIntegerString(_ v: Double) -> String {
    if let x = JSTI128.exact(v) { return x.decimal }
    // Larger than 1e38: digits of the exact binary value.
    var m = v
    var digits: [UInt8] = []
    let neg = m < 0
    if neg { m = -m }
    // Exact: repeated division by 10 on a JSBigInt-free path.
    var big = jsBNFromDouble(m)
    while !big.mag.isEmpty {
        let (q, r) = jsBNDivModSmall(big.mag, 10)
        digits.append(UInt8(48 + r))
        big = JSBigInt(negative: false, mag: q)
    }
    if digits.isEmpty { digits = [48] }
    if neg { digits.append(45) }
    return String(decoding: digits.reversed(), as: UTF8.self)
}
