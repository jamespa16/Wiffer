// Temporal (JS_ROADMAP T11): Temporal.Duration (proposal section 7) and
// the relativeTo option (13.19).

enum JSTRelativeTo {
    case none
    case plain(JSTDate, String)
    case zoned(JSTZoned)
}

extension JSRealm {
    /// ToTemporalPartialDurationRecord.
    func tPartialDuration(_ v: JSValue) throws(JSThrow) -> [Double?] {
        guard v.isObject else { throw tType("duration-like must be an object") }
        var r = [Double?](repeating: nil, count: 10)
        // days hours microseconds milliseconds minutes months nanoseconds seconds weeks years
        let order: [(String, Int)] = [("days", 3), ("hours", 4), ("microseconds", 8), ("milliseconds", 7), ("minutes", 5),
                                      ("months", 1), ("nanoseconds", 9), ("seconds", 6), ("weeks", 2), ("years", 0)]
        var any = false
        for (name, idx) in order {
            let x = try tGet(v, name)
            if !x.isUndefined {
                r[idx] = try tToIntegerIfIntegral(x)
                any = true
            }
        }
        if !any { throw tType("duration-like object has no duration properties") }
        return r
    }

    /// ToTemporalDuration (as a record; validated).
    func tToDuration(_ v: JSValue) throws(JSThrow) -> JSTDuration {
        if tIs(v, .duration) { return tDurationOf(v) }
        if !v.isObject {
            guard v.isString else { throw tType("duration must be a string or an object") }
            guard let b = tBytes(v), let f = jstParseDuration(b) else { throw tRange("invalid duration string") }
            guard jstIsValidDuration(f) else { throw tRange("duration out of range") }
            return JSTDuration(f)
        }
        let p = try tPartialDuration(v)
        let f = p.map { $0 ?? 0 }
        guard jstIsValidDuration(f) else { throw tRange("duration out of range") }
        return JSTDuration(f)
    }

    /// GetTemporalRelativeToOption.
    func tRelativeTo(_ o: JSValue) throws(JSThrow) -> JSTRelativeTo {
        let value = try tGet(o, "relativeTo")
        if value.isUndefined { return .none }
        var behaviour = 0   // option
        var matchMinutes = false
        var date: JSTDate
        var time: JSTTime?
        var timeZone: String?
        var offsetString: [UInt8]?
        var calendar: String
        if value.isObject {
            switch tTypeOf(value) {
            case .zonedDateTime: return .zoned(tZoned(value))
            case .plainDate: return .plain(tDateOf(value), tCalendarOf(value))
            case .plainDateTime: return .plain(tDateTimeOf(value).date, tCalendarOf(value))
            default: break
            }
            calendar = try tCalendarWithDefault(value)
            let f = try tPrepareFields(value, ["year", "month", "monthCode", "day", "hour", "minute", "second", "millisecond",
                                               "microsecond", "nanosecond", "offset", "timeZone"], required: [], cal: calendar)
            let r = try tDateTimeFromFields(f, constrain: true)
            timeZone = f.timeZone
            offsetString = f.offset.map { Array($0.utf8) }
            if offsetString == nil { behaviour = 2 }
            date = r.date
            time = r.time
        } else {
            guard value.isString else { throw tType("relativeTo must be a string or an object") }
            guard let b = tBytes(value), let r = jstParseISODateTime(b, [.zonedDateTime, .dateTime]) else {
                throw tRange("invalid relativeTo string")
            }
            offsetString = r.offset
            if let a = r.annotation {
                guard let p = jstParseTimeZoneIdentifier(a), let id = jstTimeZoneIdentifier(p, intlData) else { throw tRange("invalid time zone") }
                timeZone = id
            }
            if r.z {
                behaviour = 1
            } else if offsetString == nil {
                behaviour = 2
            }
            matchMinutes = true
            if let os = offsetString, jstOffsetHasSeconds(os) { matchMinutes = false }
            calendar = try tCanonicalizeCalendar(r.calendar ?? Array("iso8601".utf8))
            date = JSTDate(year: r.year ?? 0, month: r.month, day: r.day)
            time = r.time
        }
        guard let tz = timeZone else {
            guard jstISODateWithinLimits(date) else { throw tRange("relativeTo outside the representable range") }
            return .plain(date, calendar)
        }
        var offNs = 0
        if behaviour == 0, let os = offsetString { offNs = jstParseOffset(os) ?? 0 }
        let ns = try tInterpretOffset(date, time, behaviour: behaviour, offsetNs: offNs, tz, .compatible, .reject,
                                      matchMinutes: matchMinutes)
        return .zoned(JSTZoned(ns: ns, tz: tz, cal: calendar))
    }

    /// TemporalDurationToString.
    func tDurationString(_ d: JSTDuration, _ precision: Int) -> String {
        var date = ""
        if d.years != 0 { date += jstIntegerString(Swift.abs(d.years)) + "Y" }
        if d.months != 0 { date += jstIntegerString(Swift.abs(d.months)) + "M" }
        if d.weeks != 0 { date += jstIntegerString(Swift.abs(d.weeks)) + "W" }
        if d.days != 0 { date += jstIntegerString(Swift.abs(d.days)) + "D" }
        var time = ""
        if d.hours != 0 { time += jstIntegerString(Swift.abs(d.hours)) + "H" }
        if d.minutes != 0 { time += jstIntegerString(Swift.abs(d.minutes)) + "M" }
        let lu = d.defaultLargestUnit
        let zeroMinutesAndHigher = lu == .second || lu == .millisecond || lu == .microsecond || lu == .nanosecond
        let secs = jstTimeDuration(0, 0, d.seconds, d.milliseconds, d.microseconds, d.nanoseconds)
        if !secs.isZero || zeroMinutesAndHigher || precision != jstPrecisionAuto {
            let (q, r) = secs.abs.quotientAndRemainder(dividingBy: JSTI128(1_000_000_000))
            time += q.decimal + jstFormatFraction(r.clampedInt, precision) + "S"
        }
        var s = d.sign < 0 ? "-P" : "P"
        s += date
        if !time.isEmpty { s += "T" + time }
        return s
    }

    /// Duration round / total roundTo-style argument (a string becomes {key: s}).
    func tParamObject(_ v: JSValue, _ key: String) throws(JSThrow) -> JSValue {
        if v.isUndefined { throw tType("options are required") }
        if v.isString {
            let o = tRoot(heap.newObject(proto: .null))
            _ = heap.createDataProperty(o, tk(key), v)
            return o
        }
        return try tOptions(v)
    }

    /// The idur date and target time for a plainRelativeTo round/total.
    func tPlainTarget(_ d: JSTDuration, _ rel: JSTDate) throws(JSThrow) -> (JSTDateTime, JSTDateTime) {
        let idur = d.idur24
        let targetTime = jstAddTime(.midnight, idur.time)
        let dd = try tDateDuration(idur.date.years, idur.date.months, idur.date.weeks, Double(targetTime.days))
        let targetDate = try tCalendarDateAdd(rel, dd, constrain: true)
        var tt = targetTime
        tt.days = 0
        return (JSTDateTime(date: rel, time: .midnight), JSTDateTime(date: targetDate, time: tt))
    }
}

func jstInstallDuration(_ realm: JSRealm, _ temporal: JSValue) {
    let proto = jstMakePrototype(realm, .duration)
    let ctor = jstMakeConstructor(realm, temporal, "Duration", length: 0, proto) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.tType("Temporal.Duration must be called with new") }
        var f: [Double] = []
        for i in 0..<10 {
            let v = args[i]
            f.append(v.isUndefined ? 0 : try realm.tToIntegerIfIntegral(v))
        }
        return try realm.tCreateDuration(f, newTarget: args.newTarget)
    }
    jstMethod(realm, ctor, "from", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.tCreateDuration(try realm.tToDuration(args[0]))
    }
    jstMethod(realm, ctor, "compare", 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let one = try realm.tToDuration(args[0])
        let two = try realm.tToDuration(args[1])
        let opts = try realm.tOptions(args[2])
        let rel = try realm.tRelativeTo(opts)
        if one == two { return .number(0) }
        let lu1 = one.defaultLargestUnit, lu2 = two.defaultLargestUnit
        let d1 = one.idur, d2 = two.idur
        if case .zoned(let z) = rel, lu1.isDate || lu2.isDate {
            let a1 = try realm.tAddZoned(z.ns, z.tz, d1, constrain: true)
            let a2 = try realm.tAddZoned(z.ns, z.tz, d2, constrain: true)
            return .number(a2 < a1 ? 1 : (a1 < a2 ? -1 : 0))
        }
        var days1 = one.days, days2 = two.days
        if lu1.isCalendar || lu2.isCalendar {
            guard case .plain(let pd, _) = rel else { throw realm.tRange("a relativeTo date is required to compare calendar units") }
            days1 = try realm.tDateDurationDays(d1.date, pd)
            days2 = try realm.tDateDurationDays(d2.date, pd)
        }
        let t1 = try realm.tAdd24HourDays(d1.time, days1)
        let t2 = try realm.tAdd24HourDays(d2.time, days2)
        return .number(t2 < t1 ? 1 : (t1 < t2 ? -1 : 0))
    }

    let fieldNames = ["years", "months", "weeks", "days", "hours", "minutes", "seconds", "milliseconds", "microseconds", "nanoseconds"]
    for (i, n) in fieldNames.enumerated() {
        realm.defineGetter(proto, n) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let o = try realm.tThis(args, .duration, n)
            return realm.heap.slot(o, i)
        }
    }
    realm.defineGetter(proto, "sign") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        .number(realm.tDurationOf(try realm.tThis(args, .duration, "sign")).sign)
    }
    realm.defineGetter(proto, "blank") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        .bool(realm.tDurationOf(try realm.tThis(args, .duration, "blank")).sign == 0)
    }
    jstMethod(realm, proto, "with", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let d = realm.tDurationOf(try realm.tThis(args, .duration, "with"))
        let p = try realm.tPartialDuration(args[0])
        var f = d.fields
        for i in 0..<10 { if let v = p[i] { f[i] = v } }
        return try realm.tCreateDuration(f)
    }
    jstMethod(realm, proto, "negated", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.tCreateDuration(realm.tDurationOf(try realm.tThis(args, .duration, "negated")).negated)
    }
    jstMethod(realm, proto, "abs", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let d = realm.tDurationOf(try realm.tThis(args, .duration, "abs"))
        return try realm.tCreateDuration(d.fields.map { Swift.abs($0) })
    }
    for (name, sub) in [("add", false), ("subtract", true)] {
        jstMethod(realm, proto, name, 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let d = realm.tDurationOf(try realm.tThis(args, .duration, name))
            var other = try realm.tToDuration(args[0])
            if sub { other = other.negated }
            let largest = JSTUnit.larger(d.defaultLargestUnit, other.defaultLargestUnit)
            if largest.isCalendar { throw realm.tRange("cannot add durations with calendar units without relativeTo") }
            let t = d.idur24.time + other.idur24.time
            guard jstTimeDurationValid(t) else { throw realm.tRange("duration out of range") }
            let r = try realm.tDurationFromInternal(JSTInternalDuration(date: JSTDateDuration(), time: t), largest)
            return try realm.tCreateDuration(r)
        }
    }
    jstMethod(realm, proto, "round", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let duration = realm.tDurationOf(try realm.tThis(args, .duration, "round"))
        let roundTo = try realm.tParamObject(args[0], "smallestUnit")
        var smallestPresent = true, largestPresent = true
        let largestV = try realm.tUnitOption(roundTo, "largestUnit")
        let rel = try realm.tRelativeTo(roundTo)
        let inc = try realm.tRoundingIncrement(roundTo)
        let mode = try realm.tRoundingMode(roundTo, .halfExpand)
        let smallestV = try realm.tUnitOption(roundTo, "smallestUnit")
        try realm.tValidateUnit(smallestV, 2)
        var smallest = JSTUnit.nanosecond
        if case .unit(let u) = smallestV { smallest = u } else { smallestPresent = false }
        let existing = duration.defaultLargestUnit
        let dflt = JSTUnit.larger(existing, smallest)
        var largest = dflt
        switch largestV {
        case .unset: largestPresent = false
        case .auto: break
        case .unit(let u): largest = u
        }
        if !smallestPresent && !largestPresent { throw realm.tRange("smallestUnit or largestUnit is required") }
        if JSTUnit.larger(largest, smallest) != largest { throw realm.tRange("largestUnit must be larger than smallestUnit") }
        if let m = smallest.maximumIncrement { try realm.tValidateIncrement(inc, m, inclusive: false) }
        if inc > 1 && largest != smallest && smallest.isDate { throw realm.tRange("roundingIncrement must be 1 for this unit") }
        switch rel {
        case .zoned(let z):
            let idur = duration.idur
            let target = try realm.tAddZoned(z.ns, z.tz, idur, constrain: true)
            let r = try realm.tDiffZonedRounding(z.ns, target, z.tz, largest, inc, smallest, mode)
            let lu = largest.isDate ? JSTUnit.hour : largest
            return try realm.tCreateDuration(try realm.tDurationFromInternal(r, lu))
        case .plain(let pd, _):
            let (a, b) = try realm.tPlainTarget(duration, pd)
            let r = try realm.tDiffDateTimeRounding(a, b, largest, inc, smallest, mode)
            return try realm.tCreateDuration(try realm.tDurationFromInternal(r, largest))
        case .none:
            break
        }
        if existing.isCalendar || largest.isCalendar { throw realm.tRange("a relativeTo date is required to round calendar units") }
        let idur = duration.idur24
        var r: JSTInternalDuration
        if smallest == .day {
            let t = jstRoundToIncrement(idur.time, jstNsPerDay * inc, mode)
            let days = t.quotientAndRemainder(dividingBy: jstNsPerDay).0.double
            let dd = try realm.tDateDuration(0, 0, 0, days)
            r = JSTInternalDuration(date: dd, time: .zero)
        } else {
            let t = try realm.tRoundTimeDuration(idur.time, inc, smallest, mode)
            r = JSTInternalDuration(date: JSTDateDuration(), time: t)
        }
        return try realm.tCreateDuration(try realm.tDurationFromInternal(r, largest))
    }
    jstMethod(realm, proto, "total", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let duration = realm.tDurationOf(try realm.tThis(args, .duration, "total"))
        let totalOf = try realm.tParamObject(args[0], "unit")
        let rel = try realm.tRelativeTo(totalOf)
        let unitV = try realm.tUnitOption(totalOf, "unit", required: true)
        try realm.tValidateUnit(unitV, 2)
        guard case .unit(let unit) = unitV else { throw realm.tRange("invalid unit") }
        switch rel {
        case .zoned(let z):
            let target = try realm.tAddZoned(z.ns, z.tz, duration.idur, constrain: true)
            return .number(try realm.tDiffZonedTotal(z.ns, target, z.tz, unit))
        case .plain(let pd, _):
            let (a, b) = try realm.tPlainTarget(duration, pd)
            return .number(try realm.tDiffDateTimeTotal(a, b, unit))
        case .none:
            if duration.defaultLargestUnit.isCalendar || unit.isCalendar {
                throw realm.tRange("a relativeTo date is required to total calendar units")
            }
            return .number(jstDivToDouble(duration.idur24.time, JSTI128(unit.nanoseconds)))
        }
    }
    jstMethod(realm, proto, "toString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let d = realm.tDurationOf(try realm.tThis(args, .duration, "toString"))
        let opts = try realm.tOptions(args[0])
        let digits = try realm.tFractionalDigits(opts)
        let mode = try realm.tRoundingMode(opts, .trunc)
        let smallestV = try realm.tUnitOption(opts, "smallestUnit")
        try realm.tValidateUnit(smallestV, 1)
        if smallestV == .unit(.hour) || smallestV == .unit(.minute) { throw realm.tRange("smallestUnit must be seconds or smaller") }
        let p = jstPrecision(smallestV, digits)
        if p.unit == .nanosecond && p.increment == 1 { return realm.tStr(realm.tDurationString(d, p.precision)) }
        let largest = d.defaultLargestUnit
        var idur = d.idur
        idur.time = try realm.tRoundTimeDuration(idur.time, p.increment, p.unit, mode)
        let rounded = try realm.tDurationFromInternal(idur, JSTUnit.larger(largest, .second))
        return realm.tStr(realm.tDurationString(rounded, p.precision))
    }
    jstMethod(realm, proto, "toJSON", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        realm.tStr(realm.tDurationString(realm.tDurationOf(try realm.tThis(args, .duration, "toJSON")), jstPrecisionAuto))
    }
    jstMethod(realm, proto, "toLocaleString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        realm.tStr(realm.tDurationString(realm.tDurationOf(try realm.tThis(args, .duration, "toLocaleString")), jstPrecisionAuto))
    }
    jstValueOf(realm, proto, "Duration")
}
