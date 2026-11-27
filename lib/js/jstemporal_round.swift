// Temporal (JS_ROADMAP T11): differences, relative rounding and totals of
// durations (proposal 5.5.12-5.5.14, 6.5.5-6.5.8, 7.5.29-7.5.39), written
// step by step from the spec. A time zone of nil is the spec's "unset"
// (plain date-time arithmetic in UTC).

struct JSTNudge {
    var duration: JSTInternalDuration
    var nudgedNs: JSTI128
    var expanded: Bool
}

/// An exact rational total (num / den), converted once at the end.
struct JSTRational {
    var num: JSTI128
    var den: JSTI128
    var double: Double { jstDivToDouble(num, den) }
}

extension JSRealm {
    /// RoundTimeDurationToIncrement.
    func tRoundTimeDurationToIncrement(_ d: JSTI128, _ inc: JSTI128, _ mode: JSTRoundingMode) throws(JSThrow) -> JSTI128 {
        let r = jstRoundToIncrement(d, inc, mode)
        guard jstTimeDurationValid(r) else { throw tRange("rounded duration out of range") }
        return r
    }

    /// RoundTimeDuration.
    func tRoundTimeDuration(_ d: JSTI128, _ inc: Int, _ unit: JSTUnit, _ mode: JSTRoundingMode) throws(JSThrow) -> JSTI128 {
        try tRoundTimeDurationToIncrement(d, JSTI128(unit.nanoseconds) * inc, mode)
    }

    /// Add24HourDaysToTimeDuration.
    func tAdd24HourDays(_ d: JSTI128, _ days: Double) throws(JSThrow) -> JSTI128 {
        let r = d + jstExactTimes(days, 86_400_000_000_000)
        guard jstTimeDurationValid(r) else { throw tRange("duration out of range") }
        return r
    }

    /// The epoch ns of a date-time in a zone (or UTC when tz is nil).
    func tEpochNsOf(_ dt: JSTDateTime, _ tz: String?) throws(JSThrow) -> JSTI128 {
        guard let z = tz else { return jstUTCEpochNs(dt) }
        return try tEpochNsFor(z, dt, .compatible)
    }

    /// AddInstant.
    func tAddInstant(_ ns: JSTI128, _ d: JSTI128) throws(JSThrow) -> JSTI128 {
        let r = ns + d
        guard jstIsValidEpochNs(r) else { throw tRange("instant outside the representable range") }
        return r
    }

    /// AddZonedDateTime.
    func tAddZoned(_ ns: JSTI128, _ tz: String, _ d: JSTInternalDuration, constrain: Bool) throws(JSThrow) -> JSTI128 {
        if d.date.sign == 0 { return try tAddInstant(ns, d.time) }
        let dt = tDateTimeFor(tz, ns)
        let added = try tCalendarDateAdd(dt.date, d.date, constrain: constrain)
        let inter = JSTDateTime(date: added, time: dt.time)
        guard jstISODateTimeWithinLimits(inter) else { throw tRange("date-time outside the representable range") }
        let interNs = try tEpochNsFor(tz, inter, .compatible)
        return try tAddInstant(interNs, d.time)
    }

    /// DifferenceISODateTime.
    func tDifferenceISODateTime(_ a: JSTDateTime, _ b: JSTDateTime, _ largest: JSTUnit) -> JSTInternalDuration {
        var td = JSTI128(b.time.nsOfDay - a.time.nsOfDay)
        let timeSign = td.signum
        let dateSign = jstCompareDate(a.date, b.date)
        var adjusted = b.date
        if timeSign == dateSign {
            adjusted = jstAddDays(adjusted, timeSign)
            td = td - jstNsPerDay * timeSign
        }
        let dateLargest = JSTUnit.larger(.day, largest)
        var dd = tCalendarDateUntil(a.date, adjusted, dateLargest)
        if largest != dateLargest {
            td = td + jstExactTimes(dd.days, 86_400_000_000_000)
            dd.days = 0
        }
        return JSTInternalDuration(date: dd, time: td)
    }

    /// DifferenceZonedDateTime.
    func tDifferenceZoned(_ ns1: JSTI128, _ ns2: JSTI128, _ tz: String, _ largest: JSTUnit) throws(JSThrow) -> JSTInternalDuration {
        if ns1 == ns2 { return JSTInternalDuration(date: JSTDateDuration(), time: .zero) }
        let start = tDateTimeFor(tz, ns1)
        let end = tDateTimeFor(tz, ns2)
        if jstCompareDate(start.date, end.date) == 0 {
            return JSTInternalDuration(date: JSTDateDuration(), time: ns2 - ns1)
        }
        let sign = (ns2 - ns1).isNegative ? 1 : -1
        let maxCorrection = sign == -1 ? 2 : 1
        var correction = 0
        var td = JSTI128(end.time.nsOfDay - start.time.nsOfDay)
        if td.signum == sign { correction += 1 }
        var success = false
        var interDate = end.date
        while correction <= maxCorrection && !success {
            interDate = jstAddDays(end.date, correction * sign)
            let inter = JSTDateTime(date: interDate, time: start.time)
            let interNs = try tEpochNsFor(tz, inter, .compatible)
            td = ns2 - interNs
            if sign != td.signum { success = true }
            correction += 1
        }
        let dateLargest = JSTUnit.larger(largest, .day)
        let dd = tCalendarDateUntil(start.date, interDate, dateLargest)
        return JSTInternalDuration(date: dd, time: td)
    }

    /// ComputeNudgeWindow.
    func tNudgeWindow(_ sign: Int, _ d: JSTInternalDuration, _ origin: JSTI128, _ dt: JSTDateTime, _ tz: String?,
                      _ inc: Int, _ unit: JSTUnit, shift: Bool) throws(JSThrow)
        -> (r1: Int, r2: Int, start: JSTI128, end: JSTI128, startD: JSTDateDuration, endD: JSTDateDuration) {
        var r1 = 0, r2 = 0
        var sd = JSTDateDuration(), ed = JSTDateDuration()
        switch unit {
        case .year:
            let y = jstRoundIntToIncrement(Int(d.date.years), inc, .trunc)
            r1 = shift ? y + inc * sign : y
            r2 = r1 + inc * sign
            sd = try tDateDuration(Double(r1), 0, 0, 0)
            ed = try tDateDuration(Double(r2), 0, 0, 0)
        case .month:
            let m = jstRoundIntToIncrement(Int(d.date.months), inc, .trunc)
            r1 = shift ? m + inc * sign : m
            r2 = r1 + inc * sign
            sd = try tDateDuration(d.date.years, Double(r1), 0, 0)
            ed = try tDateDuration(d.date.years, Double(r2), 0, 0)
        case .week:
            let ym = JSTDateDuration(years: d.date.years, months: d.date.months, weeks: 0, days: 0)
            let ws = try tCalendarDateAdd(dt.date, ym, constrain: true)
            let we = jstAddDays(ws, Int(d.date.days))
            let until = tCalendarDateUntil(ws, we, .week)
            let w = jstRoundIntToIncrement(Int(d.date.weeks + until.weeks), inc, .trunc)
            r1 = w
            r2 = w + inc * sign
            sd = try tDateDuration(d.date.years, d.date.months, Double(r1), 0)
            ed = try tDateDuration(d.date.years, d.date.months, Double(r2), 0)
        default:
            let dd = jstRoundIntToIncrement(Int(d.date.days), inc, .trunc)
            r1 = dd
            r2 = dd + inc * sign
            sd = try tDateDuration(d.date.years, d.date.months, d.date.weeks, Double(r1))
            ed = try tDateDuration(d.date.years, d.date.months, d.date.weeks, Double(r2))
        }
        // The draft tests r1 = 0; the start is the origin only when the
        // whole start duration is zero (otherwise an exact multiple of a
        // larger unit would round as if it were inside the window).
        var startNs = origin
        if sd.sign != 0 {
            let s = try tCalendarDateAdd(dt.date, sd, constrain: true)
            startNs = try tEpochNsOf(JSTDateTime(date: s, time: dt.time), tz)
        }
        let e = try tCalendarDateAdd(dt.date, ed, constrain: true)
        let endNs = try tEpochNsOf(JSTDateTime(date: e, time: dt.time), tz)
        return (r1, r2, startNs, endNs, sd, ed)
    }

    /// NudgeToCalendarUnit: (nudge, total).
    func tNudgeToCalendarUnit(_ sign: Int, _ d: JSTInternalDuration, _ origin: JSTI128, _ dest: JSTI128, _ dt: JSTDateTime,
                              _ tz: String?, _ inc: Int, _ unit: JSTUnit, _ mode: JSTRoundingMode) throws(JSThrow) -> (JSTNudge, JSTRational) {
        var expanded = false
        var w = try tNudgeWindow(sign, d, origin, dt, tz, inc, unit, shift: false)
        let inside = sign == 1 ? !(dest < w.start) && !(w.end < dest) : !(dest < w.end) && !(w.start < dest)
        if !inside {
            w = try tNudgeWindow(sign, d, origin, dt, tz, inc, unit, shift: true)
            expanded = true
        }
        let den = w.end - w.start
        let num = dest - w.start
        guard !den.isZero else { throw tRange("empty rounding window") }
        // total = r1 + (num / den) * inc * sign
        let total = JSTRational(num: JSTI128(w.r1) * den + num * (inc * sign), den: den)
        let un = jstUnsignedRounding(mode, negative: sign < 0)
        var up: Bool
        if num == den {
            up = true
        } else if num.isZero {
            up = false
        } else {
            let twice = num.abs + num.abs
            let cmp = twice < den.abs ? -1 : (den.abs < twice ? 1 : 0)
            let even = (Swift.abs(w.r1) / inc) % 2 == 0
            up = jstRoundUp(un, cmpHalf: cmp, r1Even: even)
        }
        let nudge: JSTNudge
        if up {
            expanded = true
            nudge = JSTNudge(duration: JSTInternalDuration(date: w.endD, time: .zero), nudgedNs: w.end, expanded: expanded)
        } else {
            nudge = JSTNudge(duration: JSTInternalDuration(date: w.startD, time: .zero), nudgedNs: w.start, expanded: expanded)
        }
        return (nudge, total)
    }

    /// NudgeToZonedTime.
    func tNudgeToZonedTime(_ sign: Int, _ d: JSTInternalDuration, _ dt: JSTDateTime, _ tz: String, _ inc: Int,
                           _ unit: JSTUnit, _ mode: JSTRoundingMode) throws(JSThrow) -> JSTNudge {
        let start = try tCalendarDateAdd(dt.date, d.date, constrain: true)
        let endDate = jstAddDays(start, sign)
        let startNs = try tEpochNsFor(tz, JSTDateTime(date: start, time: dt.time), .compatible)
        let endNs = try tEpochNsFor(tz, JSTDateTime(date: endDate, time: dt.time), .compatible)
        let daySpan = endNs - startNs
        let unitInc = JSTI128(unit.nanoseconds) * inc
        var rounded = try tRoundTimeDurationToIncrement(d.time, unitInc, mode)
        let beyond = rounded - daySpan
        var dayDelta = 0
        var nudged: JSTI128
        var beyondDay = false
        if beyond.signum != -sign {
            beyondDay = true
            dayDelta = sign
            rounded = try tRoundTimeDurationToIncrement(beyond, unitInc, mode)
            nudged = rounded + endNs
        } else {
            nudged = rounded + startNs
        }
        var dd = d.date
        dd.days += Double(dayDelta)
        dd = try tDateDuration(dd.years, dd.months, dd.weeks, dd.days)
        return JSTNudge(duration: JSTInternalDuration(date: dd, time: rounded), nudgedNs: nudged, expanded: beyondDay)
    }

    /// NudgeToDayOrTime.
    func tNudgeToDayOrTime(_ d: JSTInternalDuration, _ dest: JSTI128, _ largest: JSTUnit, _ inc: Int,
                           _ smallest: JSTUnit, _ mode: JSTRoundingMode) throws(JSThrow) -> JSTNudge {
        let td = try tAdd24HourDays(d.time, d.date.days)
        let rounded = try tRoundTimeDurationToIncrement(td, JSTI128(smallest.nanoseconds) * inc, mode)
        let diff = rounded - td
        let whole = td.quotientAndRemainder(dividingBy: jstNsPerDay).0
        let roundedWhole = rounded.quotientAndRemainder(dividingBy: jstNsPerDay).0
        let delta = roundedWhole - whole
        let expanded = delta.signum == td.signum
        let nudged = diff + dest
        var days = 0.0
        var remainder = rounded
        if largest.isDate {
            days = roundedWhole.double
            remainder = rounded - roundedWhole * jstNsPerDay
        }
        let dd = try tDateDuration(d.date.years, d.date.months, d.date.weeks, days)
        return JSTNudge(duration: JSTInternalDuration(date: dd, time: remainder), nudgedNs: nudged, expanded: expanded)
    }

    /// BubbleRelativeDuration.
    func tBubble(_ sign: Int, _ dIn: JSTInternalDuration, _ nudged: JSTI128, _ dt: JSTDateTime, _ tz: String?,
                 _ largest: JSTUnit, _ smallest: JSTUnit) throws(JSThrow) -> JSTInternalDuration {
        var d = dIn
        if smallest == largest { return d }
        var idx = smallest.rawValue - 1
        while idx >= largest.rawValue {
            let unit = JSTUnit(rawValue: idx)!
            if unit != .week || largest == .week {
                var endD: JSTDateDuration
                if unit == .year {
                    endD = try tDateDuration(d.date.years + Double(sign), 0, 0, 0)
                } else if unit == .month {
                    endD = try tDateDuration(d.date.years, d.date.months + Double(sign), 0, 0)
                } else {
                    endD = try tDateDuration(d.date.years, d.date.months, d.date.weeks + Double(sign), 0)
                }
                let end = try tCalendarDateAdd(dt.date, endD, constrain: true)
                let endNs = try tEpochNsOf(JSTDateTime(date: end, time: dt.time), tz)
                let beyond = nudged - endNs
                if beyond.signum != -sign {
                    d = JSTInternalDuration(date: endD, time: .zero)
                } else {
                    break
                }
            }
            idx -= 1
        }
        return d
    }

    /// RoundRelativeDuration.
    func tRoundRelative(_ dIn: JSTInternalDuration, _ origin: JSTI128, _ dest: JSTI128, _ dt: JSTDateTime, _ tz: String?,
                        _ largest: JSTUnit, _ inc: Int, _ smallest: JSTUnit, _ mode: JSTRoundingMode) throws(JSThrow) -> JSTInternalDuration {
        var irregular = smallest.isCalendar
        if tz != nil && smallest == .day { irregular = true }
        let sign = dIn.sign < 0 ? -1 : 1
        var nudge: JSTNudge
        if irregular {
            nudge = try tNudgeToCalendarUnit(sign, dIn, origin, dest, dt, tz, inc, smallest, mode).0
        } else if let z = tz {
            nudge = try tNudgeToZonedTime(sign, dIn, dt, z, inc, smallest, mode)
        } else {
            nudge = try tNudgeToDayOrTime(dIn, dest, largest, inc, smallest, mode)
        }
        var d = nudge.duration
        if nudge.expanded && smallest != .week {
            let startUnit = JSTUnit.larger(smallest, .day)
            d = try tBubble(sign, d, nudge.nudgedNs, dt, tz, largest, startUnit)
        }
        return d
    }

    /// TotalRelativeDuration.
    func tTotalRelative(_ d: JSTInternalDuration, _ origin: JSTI128, _ dest: JSTI128, _ dt: JSTDateTime, _ tz: String?,
                        _ unit: JSTUnit) throws(JSThrow) -> Double {
        if unit.isCalendar || (tz != nil && unit == .day) {
            let sign = d.sign < 0 ? -1 : 1
            return try tNudgeToCalendarUnit(sign, d, origin, dest, dt, tz, 1, unit, .trunc).1.double
        }
        let td = try tAdd24HourDays(d.time, d.date.days)
        return jstDivToDouble(td, JSTI128(unit.nanoseconds))
    }

    /// DifferencePlainDateTimeWithRounding.
    func tDiffDateTimeRounding(_ a: JSTDateTime, _ b: JSTDateTime, _ largest: JSTUnit, _ inc: Int, _ smallest: JSTUnit,
                               _ mode: JSTRoundingMode) throws(JSThrow) -> JSTInternalDuration {
        if jstCompareDateTime(a, b) == 0 { return JSTInternalDuration(date: JSTDateDuration(), time: .zero) }
        guard jstISODateTimeWithinLimits(a) && jstISODateTimeWithinLimits(b) else { throw tRange("date-time outside the representable range") }
        let diff = tDifferenceISODateTime(a, b, largest)
        if smallest == .nanosecond && inc == 1 { return diff }
        return try tRoundRelative(diff, jstUTCEpochNs(a), jstUTCEpochNs(b), a, nil, largest, inc, smallest, mode)
    }

    /// DifferencePlainDateTimeWithTotal.
    func tDiffDateTimeTotal(_ a: JSTDateTime, _ b: JSTDateTime, _ unit: JSTUnit) throws(JSThrow) -> Double {
        if jstCompareDateTime(a, b) == 0 { return 0 }
        guard jstISODateTimeWithinLimits(a) && jstISODateTimeWithinLimits(b) else { throw tRange("date-time outside the representable range") }
        let diff = tDifferenceISODateTime(a, b, unit)
        if unit == .nanosecond { return diff.time.double }
        return try tTotalRelative(diff, jstUTCEpochNs(a), jstUTCEpochNs(b), a, nil, unit)
    }

    /// DifferenceInstant.
    func tDiffInstant(_ ns1: JSTI128, _ ns2: JSTI128, _ inc: Int, _ smallest: JSTUnit, _ mode: JSTRoundingMode) throws(JSThrow) -> JSTInternalDuration {
        let t = try tRoundTimeDuration(ns2 - ns1, inc, smallest, mode)
        return JSTInternalDuration(date: JSTDateDuration(), time: t)
    }

    /// DifferenceZonedDateTimeWithRounding.
    func tDiffZonedRounding(_ ns1: JSTI128, _ ns2: JSTI128, _ tz: String, _ largest: JSTUnit, _ inc: Int,
                            _ smallest: JSTUnit, _ mode: JSTRoundingMode) throws(JSThrow) -> JSTInternalDuration {
        if !largest.isDate { return try tDiffInstant(ns1, ns2, inc, smallest, mode) }
        let diff = try tDifferenceZoned(ns1, ns2, tz, largest)
        if smallest == .nanosecond && inc == 1 { return diff }
        let dt = tDateTimeFor(tz, ns1)
        return try tRoundRelative(diff, ns1, ns2, dt, tz, largest, inc, smallest, mode)
    }

    /// DifferenceZonedDateTimeWithTotal.
    func tDiffZonedTotal(_ ns1: JSTI128, _ ns2: JSTI128, _ tz: String, _ unit: JSTUnit) throws(JSThrow) -> Double {
        if !unit.isDate { return jstDivToDouble(ns2 - ns1, JSTI128(unit.nanoseconds)) }
        let diff = try tDifferenceZoned(ns1, ns2, tz, unit)
        let dt = tDateTimeFor(tz, ns1)
        return try tTotalRelative(diff, ns1, ns2, dt, tz, unit)
    }

    /// DateDurationDays.
    func tDateDurationDays(_ d: JSTDateDuration, _ rel: JSTDate) throws(JSThrow) -> Double {
        let ymw = JSTDateDuration(years: d.years, months: d.months, weeks: d.weeks, days: 0)
        if ymw.sign == 0 { return d.days }
        let later = try tCalendarDateAdd(rel, ymw, constrain: true)
        return d.days + Double(jstEpochDays(later) - jstEpochDays(rel))
    }

    /// RoundTime.
    func tRoundTime(_ t: JSTTime, _ inc: Int, _ unit: JSTUnit, _ mode: JSTRoundingMode) -> JSTTime {
        var quantity: Int
        switch unit {
        case .day, .hour: quantity = t.nsOfDay
        case .minute: quantity = t.nsOfDay - t.hour * 3_600_000_000_000
        case .second: quantity = t.nsOfDay - t.hour * 3_600_000_000_000 - t.minute * 60_000_000_000
        case .millisecond: quantity = t.subSecondNs
        case .microsecond: quantity = t.microsecond * 1000 + t.nanosecond
        default: quantity = t.nanosecond
        }
        let len = unit.nanoseconds
        let result = jstRoundToIncrement(JSTI128(quantity), JSTI128(len) * inc, mode).clampedInt / len
        func bal(_ h: Int, _ mi: Int, _ s: Int, _ ms: Int, _ us: Int, _ ns: Int) -> JSTTime {
            let total = JSTI128(h) * 3_600_000_000_000 + JSTI128(mi) * 60_000_000_000 + JSTI128(s) * 1_000_000_000 +
                JSTI128(ms) * 1_000_000 + JSTI128(us) * 1000 + JSTI128(ns)
            return jstAddTime(.midnight, total)
        }
        switch unit {
        case .day: return JSTTime(days: result)
        case .hour: return bal(result, 0, 0, 0, 0, 0)
        case .minute: return bal(t.hour, result, 0, 0, 0, 0)
        case .second: return bal(t.hour, t.minute, result, 0, 0, 0)
        case .millisecond: return bal(t.hour, t.minute, t.second, result, 0, 0)
        case .microsecond: return bal(t.hour, t.minute, t.second, t.millisecond, result, 0)
        default: return bal(t.hour, t.minute, t.second, t.millisecond, t.microsecond, result)
        }
    }

    /// RoundISODateTime.
    func tRoundDateTime(_ dt: JSTDateTime, _ inc: Int, _ unit: JSTUnit, _ mode: JSTRoundingMode) -> JSTDateTime {
        var t = tRoundTime(dt.time, inc, unit, mode)
        let d = jstAddDays(dt.date, t.days)
        t.days = 0
        return JSTDateTime(date: d, time: t)
    }
}
