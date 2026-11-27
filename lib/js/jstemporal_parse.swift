// Temporal (JS_ROADMAP T11): the RFC 9557 / ISO 8601 grammar of the
// Temporal proposal (13.31), ParseISODateTime (13.35), the duration grammar
// (13.37), UTC offsets (ParseDateTimeUTCOffset) and time zone identifiers
// (ParseTimeZoneIdentifier). Pure Swift: strings are ASCII byte arrays (any
// code unit above 0x7F fails every production).
//
// Each production is a function from a start index to an end index (or
// nil). The grammar is prefix-free enough that greedy longest matches
// decide every goal, except the AnnotatedTime early errors (13.31.3),
// which are checked explicitly.

enum JSTGoal { case dateTime, zonedDateTime, instant, time, monthDay, yearMonth }

struct JSTParsed {
    var year: Int? = nil
    var month = 1
    var day = 1
    var hasDay = false
    /// nil: start-of-day (no time in the string).
    var time: JSTTime? = nil
    var z = false
    var offset: [UInt8]? = nil
    var annotation: [UInt8]? = nil
    var calendar: [UInt8]? = nil
}

struct JSTParser {
    let s: [UInt8]
    // Results of the last successful production.
    var year = 0, month = 0, day = 0
    var hasYear = false, hasDay = false
    var time: JSTTime? = nil
    var z = false
    var offset: [UInt8]? = nil
    var annotation: [UInt8]? = nil
    var calendar: [UInt8]? = nil
    var calendarCritical = false
    var failed = false   // a semantic RangeError in annotations

    init(_ s: [UInt8]) { self.s = s }

    @inline(__always) func at(_ i: Int) -> UInt8 { i < s.count ? s[i] : 0 }
    @inline(__always) func isDigit(_ i: Int) -> Bool { let c = at(i); return c >= 48 && c <= 57 }
    @inline(__always) func digit(_ i: Int) -> Int { Int(at(i)) - 48 }
    func num(_ i: Int, _ n: Int) -> Int {
        var v = 0
        for k in 0..<n { v = v * 10 + digit(i + k) }
        return v
    }

    // DateYear: 4 digits, or a sign and 6 digits (not -000000).
    mutating func dateYear(_ i: Int) -> Int? {
        let c = at(i)
        if c == 43 || c == 45 {
            for k in 1...6 where !isDigit(i + k) { return nil }
            let v = num(i + 1, 6)
            if c == 45 && v == 0 { return nil }
            year = c == 45 ? -v : v
            return i + 7
        }
        for k in 0..<4 where !isDigit(i + k) { return nil }
        year = num(i, 4)
        return i + 4
    }
    func dateMonth(_ i: Int) -> Int? {
        guard isDigit(i) && isDigit(i + 1) else { return nil }
        let v = num(i, 2)
        return v >= 1 && v <= 12 ? v : nil
    }
    func dateDay(_ i: Int) -> Int? {
        guard isDigit(i) && isDigit(i + 1) else { return nil }
        let v = num(i, 2)
        return v >= 1 && v <= 31 ? v : nil
    }
    static func validMonthDay(_ m: Int, _ d: Int) -> Bool {
        if d == 31 && (m == 2 || m == 4 || m == 6 || m == 9 || m == 11) { return false }
        if m == 2 && d == 30 { return false }
        return true
    }

    /// Date: DateSpec[+Extended] | DateSpec[~Extended], with IsValidDate.
    mutating func date(_ i: Int) -> Int? {
        guard var p = dateYear(i) else { return nil }
        let ext = at(p) == 45
        if ext { p += 1 }
        guard let m = dateMonth(p) else { return nil }
        p += 2
        if ext {
            guard at(p) == 45 else { return nil }
            p += 1
        } else if at(p) == 45 { return nil }
        guard let d = dateDay(p) else { return nil }
        p += 2
        guard JSTParser.validMonthDay(m, d) else { return nil }
        if m == 2 && d == 29 && !jstIsLeapYear(year) { return nil }
        month = m; day = d; hasYear = true; hasDay = true
        return p
    }

    /// TemporalDecimalFraction: (. or ,) 1-9 digits. Returns (end, digits).
    func fraction(_ i: Int) -> (Int, Int, Int)? {
        let c = at(i)
        guard c == 46 || c == 44 else { return nil }
        var p = i + 1
        var v = 0, n = 0
        while isDigit(p) && n < 9 { v = v * 10 + digit(p); p += 1; n += 1 }
        if n == 0 || isDigit(p) { return nil }
        return (p, v, n)
    }
    func hour(_ i: Int) -> Int? {
        guard isDigit(i) && isDigit(i + 1) else { return nil }
        let v = num(i, 2)
        return v <= 23 ? v : nil
    }
    func minuteSecond(_ i: Int) -> Int? {
        guard isDigit(i) && isDigit(i + 1) && at(i) <= 53 else { return nil }
        return num(i, 2)
    }

    /// Time: TimeSpec[+Extended] | TimeSpec[~Extended] (greedy).
    mutating func timeSpec(_ i: Int) -> Int? {
        guard let h = hour(i) else { return nil }
        var t = JSTTime(hour: h)
        var p = i + 2
        let ext = at(p) == 58
        let q = ext ? p + 1 : p
        if let mi = minuteSecond(q) {
            t.minute = mi
            p = q + 2
            let ext2 = at(p) == 58
            if ext2 == ext {
                let q2 = ext ? p + 1 : p
                var sec: Int? = nil
                if isDigit(q2) && isDigit(q2 + 1) {
                    let v = num(q2, 2)
                    if v <= 59 || v == 60 { sec = v }
                }
                if let sv = sec {
                    t.second = sv == 60 ? 59 : sv
                    p = q2 + 2
                    if let (e, v, n) = fraction(p) {
                        var ns = v
                        for _ in n..<9 { ns *= 10 }
                        t.millisecond = ns / 1_000_000
                        t.microsecond = (ns / 1000) % 1000
                        t.nanosecond = ns % 1000
                        p = e
                    }
                } else if ext2 { return nil }
            } else if ext2 { return nil }
        } else if ext { return nil }
        time = t
        return p
    }

    /// UTCOffset[SubMinutePrecision]; returns the end.
    func utcOffset(_ i: Int, subMinute: Bool) -> Int? {
        let c = at(i)
        guard c == 43 || c == 45, hour(i + 1) != nil else { return nil }
        var p = i + 3
        let ext = at(p) == 58
        let q = ext ? p + 1 : p
        guard minuteSecond(q) != nil else { return ext ? nil : p }
        p = q + 2
        if !subMinute { return p }
        let ext2 = at(p) == 58
        if ext2 != ext { return ext2 ? nil : p }
        let q2 = ext ? p + 1 : p
        guard minuteSecond(q2) != nil else { return ext ? nil : p }
        p = q2 + 2
        if let (e, _, _) = fraction(p) { p = e }
        return p
    }

    /// DateTimeUTCOffset[Z]?: sets z / offset.
    mutating func dateTimeOffset(_ i: Int, allowZ: Bool) -> Int {
        let c = at(i)
        if allowZ && (c == 90 || c == 122) { z = true; return i + 1 }
        if let e = utcOffset(i, subMinute: true) {
            offset = Array(s[i..<e])
            return e
        }
        return i
    }

    /// TimeZoneIANAName.
    func ianaName(_ i: Int) -> Int? {
        var p = i
        while true {
            let c = at(p)
            let lead = (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 46 || c == 95
            if !lead { return nil }
            p += 1
            while true {
                let d = at(p)
                let ok = (d >= 65 && d <= 90) || (d >= 97 && d <= 122) || d == 46 || d == 95 || (d >= 48 && d <= 57) || d == 45 || d == 43
                if !ok { break }
                p += 1
            }
            if at(p) == 47 { p += 1; continue }
            return p
        }
    }

    /// TimeZoneIdentifier: UTCOffset[~SubMinutePrecision] | TimeZoneIANAName.
    func timeZoneIdentifier(_ i: Int) -> Int? {
        if let e = utcOffset(i, subMinute: false) { return e }
        return ianaName(i)
    }

    /// TimeZoneAnnotation? Annotations? up to the end of the string.
    mutating func annotations(_ i: Int, requireTZ: Bool) -> Int? {
        var p = i
        var first = true
        while at(p) == 91 {
            var q = p + 1
            let critical = at(q) == 33
            if critical { q += 1 }
            // A time zone annotation (only first).
            if first, let e = timeZoneIdentifier(q), at(e) == 93 {
                annotation = Array(s[q..<e])
                p = e + 1
                first = false
                continue
            }
            first = false
            // AnnotationKey = AnnotationValue.
            let k0 = q
            let c = at(q)
            guard (c >= 97 && c <= 122) || c == 95 else { return nil }
            q += 1
            while true {
                let d = at(q)
                if (d >= 97 && d <= 122) || d == 95 || (d >= 48 && d <= 57) || d == 45 { q += 1 } else { break }
            }
            let key = Array(s[k0..<q])
            guard at(q) == 61 else { return nil }
            q += 1
            let v0 = q
            while true {
                var n = 0
                while true {
                    let d = at(q)
                    if (d >= 65 && d <= 90) || (d >= 97 && d <= 122) || (d >= 48 && d <= 57) { q += 1; n += 1 } else { break }
                }
                if n == 0 { return nil }
                if at(q) == 45 { q += 1; continue }
                break
            }
            let value = Array(s[v0..<q])
            guard at(q) == 93 else { return nil }
            p = q + 1
            if key == Array("u-ca".utf8) {
                if calendar == nil {
                    calendar = value
                    calendarCritical = critical
                } else if critical || calendarCritical {
                    failed = true
                }
            } else if critical {
                failed = true
            }
        }
        if requireTZ && annotation == nil { return nil }
        return p
    }

    mutating func reset() {
        year = 0; month = 0; day = 0; hasYear = false; hasDay = false; time = nil
        z = false; offset = nil; annotation = nil; calendar = nil; calendarCritical = false; failed = false
    }

    /// AnnotatedDateTime[Zoned, TimeRequired] matching the whole string.
    mutating func annotatedDateTime(zoned: Bool, timeRequired: Bool) -> Bool {
        reset()
        guard var p = date(0) else { return false }
        let c = at(p)
        if c == 32 || c == 84 || c == 116 {
            guard let e = timeSpec(p + 1) else { return false }
            p = dateTimeOffset(e, allowZ: zoned)
        } else if timeRequired {
            return false
        }
        guard let e = annotations(p, requireTZ: zoned), e == s.count else { return false }
        return true
    }

    /// TemporalInstantString.
    mutating func instantString() -> Bool {
        reset()
        guard var p = date(0) else { return false }
        let c = at(p)
        guard c == 32 || c == 84 || c == 116, let e = timeSpec(p + 1) else { return false }
        p = dateTimeOffset(e, allowZ: true)
        guard z || offset != nil else { return false }
        guard let e2 = annotations(p, requireTZ: false), e2 == s.count else { return false }
        return true
    }

    /// DateSpecYearMonth (whole prefix up to annotations).
    mutating func yearMonthSpec(_ i: Int) -> Int? {
        guard var p = dateYear(i) else { return nil }
        if at(p) == 45 { p += 1 }
        guard let m = dateMonth(p) else { return nil }
        month = m
        hasYear = true
        return p + 2
    }

    /// DateSpecMonthDay.
    mutating func monthDaySpec(_ i: Int) -> Int? {
        var p = i
        if at(p) == 45 && at(p + 1) == 45 { p += 2 }
        guard let m = dateMonth(p) else { return nil }
        p += 2
        if at(p) == 45 { p += 1 }
        guard let d = dateDay(p) else { return nil }
        guard JSTParser.validMonthDay(m, d) else { return nil }
        month = m; day = d; hasDay = true
        return p + 2
    }

    mutating func annotatedYearMonth() -> Bool {
        reset()
        guard let p = yearMonthSpec(0), let e = annotations(p, requireTZ: false), e == s.count else { return false }
        return true
    }

    mutating func annotatedMonthDay() -> Bool {
        reset()
        guard let p = monthDaySpec(0), let e = annotations(p, requireTZ: false), e == s.count else { return false }
        return true
    }

    /// AnnotatedTime.
    mutating func annotatedTime() -> Bool {
        reset()
        var p = 0
        let designator = at(0) == 84 || at(0) == 116
        if designator { p = 1 }
        guard let e = timeSpec(p) else { return false }
        let e2 = dateTimeOffset(e, allowZ: false)
        guard let e3 = annotations(e2, requireTZ: false), e3 == s.count else { return false }
        if !designator {
            // Early errors: the Time and offset text must not be a month-day
            // or year-month.
            let sub = Array(s[0..<e2])
            var m = JSTParser(sub)
            if let x = m.monthDaySpec(0), x == sub.count { return false }
            var y = JSTParser(sub)
            if let x = y.yearMonthSpec(0), x == sub.count { return false }
        }
        return true
    }

    mutating func match(_ goal: JSTGoal) -> Bool {
        switch goal {
        case .dateTime: return annotatedDateTime(zoned: false, timeRequired: false)
        case .zonedDateTime: return annotatedDateTime(zoned: true, timeRequired: false)
        case .instant: return instantString()
        case .time: return annotatedTime() || annotatedDateTime(zoned: false, timeRequired: true)
        case .monthDay:
            if annotatedMonthDay() { return true }
            return annotatedDateTime(zoned: false, timeRequired: false)
        case .yearMonth:
            if annotatedYearMonth() { return true }
            return annotatedDateTime(zoned: false, timeRequired: false)
        }
    }
}

func jstASCII(_ units: [UInt16]) -> [UInt8]? {
    var out: [UInt8] = []
    out.reserveCapacity(units.count)
    for u in units {
        if u > 0x7F { return nil }
        out.append(UInt8(u))
    }
    return out
}

func jstLower(_ b: [UInt8]) -> [UInt8] { b.map { $0 >= 65 && $0 <= 90 ? $0 + 32 : $0 } }

/// ParseISODateTime: nil = RangeError.
func jstParseISODateTime(_ s: [UInt8], _ goals: [JSTGoal]) -> JSTParsed? {
    var p = JSTParser(s)
    for g in goals {
        if !p.match(g) { continue }
        if p.failed { return nil }
        var r = JSTParsed()
        let iso = Array("iso8601".utf8)
        if g == .yearMonth && !p.hasDay {
            if let c = p.calendar, jstLower(c) != iso { return nil }
        }
        if g == .monthDay && !p.hasYear {
            if let c = p.calendar, jstLower(c) != iso { return nil }
        }
        r.year = p.hasYear ? p.year : nil
        r.month = p.month
        r.day = p.hasDay ? p.day : 1
        r.hasDay = p.hasDay
        r.time = p.time
        r.z = p.z
        r.offset = p.offset
        r.annotation = p.annotation
        r.calendar = p.calendar
        return r
    }
    return nil
}

let jstAllGoals: [JSTGoal] = [.zonedDateTime, .dateTime, .instant, .time, .monthDay, .yearMonth]

/// ParseDateTimeUTCOffset: offset nanoseconds, or nil if s is not a
/// UTCOffset[+SubMinutePrecision].
func jstParseOffset(_ s: [UInt8], subMinute: Bool = true) -> Int? {
    let p = JSTParser(s)
    guard let e = p.utcOffset(0, subMinute: subMinute), e == s.count else { return nil }
    let sign = s[0] == 45 ? -1 : 1
    let h = p.num(1, 2)
    var i = 3
    var m = 0, sec = 0, ns = 0
    if i < s.count {
        if s[i] == 58 { i += 1 }
        m = p.num(i, 2)
        i += 2
        if i < s.count {
            if s[i] == 58 { i += 1 }
            sec = p.num(i, 2)
            i += 2
            if i < s.count, let (_, v, n) = p.fraction(i) {
                ns = v
                for _ in n..<9 { ns *= 10 }
            }
        }
    }
    return sign * (((h * 60 + m) * 60 + sec) * 1_000_000_000 + ns)
}

/// Whether an offset string has seconds (more than one MinuteSecond).
func jstOffsetHasSeconds(_ s: [UInt8]) -> Bool {
    var digits = 0
    for c in s where c >= 48 && c <= 57 { digits += 1 }
    return digits > 4
}

/// ParseTimeZoneIdentifier: (name, offsetMinutes); nil = syntax error.
func jstParseTimeZoneIdentifier(_ s: [UInt8]) -> (name: [UInt8]?, offsetMinutes: Int?)? {
    let p = JSTParser(s)
    if let e = p.utcOffset(0, subMinute: false), e == s.count {
        guard let ns = jstParseOffset(s, subMinute: false) else { return nil }
        return (nil, ns / 60_000_000_000)
    }
    if let e = p.ianaName(0), e == s.count { return (s, nil) }
    return nil
}

/// ParseTemporalTimeZoneString.
func jstParseTimeZoneString(_ s: [UInt8]) -> (name: [UInt8]?, offsetMinutes: Int?)? {
    if let r = jstParseTimeZoneIdentifier(s) { return r }
    guard let r = jstParseISODateTime(s, jstAllGoals) else { return nil }
    if let a = r.annotation { return jstParseTimeZoneIdentifier(a) }
    if r.z { return (Array("UTC".utf8), nil) }
    if let o = r.offset {
        // ParseTimeZoneIdentifier of an offset with seconds is a RangeError.
        return jstParseTimeZoneIdentifier(o)
    }
    return nil
}

/// AnnotationValue (for bare calendar names).
func jstIsAnnotationValue(_ s: [UInt8]) -> Bool {
    var i = 0
    if s.isEmpty { return false }
    while true {
        var n = 0
        while i < s.count {
            let d = s[i]
            if (d >= 65 && d <= 90) || (d >= 97 && d <= 122) || (d >= 48 && d <= 57) { i += 1; n += 1 } else { break }
        }
        if n == 0 { return false }
        if i == s.count { return true }
        if s[i] != 45 { return false }
        i += 1
    }
}

/// ParseTemporalCalendarString: the calendar text (nil = RangeError).
func jstParseCalendarString(_ s: [UInt8]) -> [UInt8]? {
    if let r = jstParseISODateTime(s, jstAllGoals) {
        return r.calendar ?? Array("iso8601".utf8)
    }
    return jstIsAnnotationValue(s) ? s : nil
}

/// ParseTemporalDurationString without CreateTemporalDuration: the ten
/// field values (nil = RangeError).
func jstParseDuration(_ s: [UInt8]) -> [Double]? {
    var i = 0
    var negative = false
    if i < s.count && (s[i] == 43 || s[i] == 45) { negative = s[i] == 45; i += 1 }
    guard i < s.count && (s[i] == 80 || s[i] == 112) else { return nil }
    i += 1
    func isD(_ k: Int) -> Bool { k < s.count && s[k] >= 48 && s[k] <= 57 }
    func upper(_ k: Int) -> UInt8 { k < s.count ? (s[k] >= 97 && s[k] <= 122 ? s[k] - 32 : s[k]) : 0 }
    // Parses DecimalDigits at i: (end, digit bytes).
    func digits(_ k: Int) -> (Int, [UInt8])? {
        var e = k
        while isD(e) { e += 1 }
        return e > k ? (e, Array(s[k..<e])) : nil
    }
    func value(_ d: [UInt8]) -> Double { jsStringToNumber(d) }
    var f = [Double](repeating: 0, count: 10)
    var any = false
    // Date part: Y M W D in order.
    let dateDesignators: [UInt8] = [89, 77, 87, 68]
    var next = 0
    while next < 4, let (e, d) = digits(i) {
        let u = upper(e)
        var idx = -1
        for k in next..<4 where dateDesignators[k] == u { idx = k; break }
        if idx < 0 { break }
        f[idx] = value(d)
        next = idx + 1
        i = e + 1
        any = true
    }
    if i < s.count {
        guard upper(i) == 84 else { return nil }
        i += 1
        var anyTime = false
        let timeDesignators: [UInt8] = [72, 77, 83]
        var tnext = 0
        var fractionNs = -1
        var fracUnit = -1
        while tnext < 3, let (e, d) = digits(i) {
            var e2 = e
            var frac: (Int, Int, Int)? = nil
            if e2 < s.count && (s[e2] == 46 || s[e2] == 44) {
                var q = e2 + 1
                var v = 0, n = 0
                while isD(q) && n < 9 { v = v * 10 + Int(s[q] - 48); q += 1; n += 1 }
                if n == 0 || isD(q) { return nil }
                frac = (q, v, n)
                e2 = q
            }
            let u = upper(e2)
            var idx = -1
            for k in tnext..<3 where timeDesignators[k] == u { idx = k; break }
            if idx < 0 { return nil }
            f[4 + idx] = value(d)
            tnext = idx + 1
            i = e2 + 1
            anyTime = true
            if let (_, v, n) = frac {
                var scale = 1
                for _ in 0..<n { scale *= 10 }
                let unitNs = idx == 0 ? 3_600_000_000_000 : (idx == 1 ? 60_000_000_000 : 1_000_000_000)
                fractionNs = v * (unitNs / scale)
                fracUnit = idx
                break
            }
        }
        if !anyTime || i != s.count { return nil }
        any = true
        if fracUnit >= 0 {
            var r = fractionNs
            if fracUnit == 0 { f[5] = Double(r / 60_000_000_000); r %= 60_000_000_000 }
            if fracUnit <= 1 { f[6] = Double(r / 1_000_000_000); r %= 1_000_000_000 }
            f[7] = Double(r / 1_000_000); r %= 1_000_000
            f[8] = Double(r / 1000)
            f[9] = Double(r % 1000)
        }
    }
    if !any || i != s.count { return nil }
    if negative { f = f.map { $0 == 0 ? 0 : -$0 } }
    return f
}
