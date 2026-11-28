// Temporal (JS_ROADMAP T11): Temporal.PlainDate, Temporal.PlainTime and
// Temporal.PlainDateTime (proposal sections 3, 4 and 5).

extension JSRealm {
    /// ToTemporalDate: (date, calendar).
    func tToDate(_ item: JSValue, _ options: JSValue = .undefined) throws(JSThrow) -> (JSTDate, String) {
        if item.isObject {
            switch tTypeOf(item) {
            case .plainDate:
                _ = try tOverflow(try tOptions(options))
                return (tDateOf(item), tCalendarOf(item))
            case .zonedDateTime:
                let z = tZoned(item)
                let dt = tDateTimeFor(z.tz, z.ns)
                _ = try tOverflow(try tOptions(options))
                return (dt.date, z.cal)
            case .plainDateTime:
                _ = try tOverflow(try tOptions(options))
                return (tDateTimeOf(item).date, tCalendarOf(item))
            default: break
            }
            let cal = try tCalendarWithDefault(item)
            let f = try tPrepareFields(item, ["year", "month", "monthCode", "day"], required: [], cal: cal)
            let constrain = try tOverflow(try tOptions(options))
            return (try tDateFromFields(f, constrain: constrain), cal)
        }
        guard item.isString else { throw tType("date must be a string or an object") }
        guard let b = tBytes(item), let r = jstParseISODateTime(b, [.dateTime]) else { throw tRange("invalid date string") }
        let cal = try tCanonicalizeCalendar(r.calendar ?? Array("iso8601".utf8))
        _ = try tOverflow(try tOptions(options))
        let d = JSTDate(year: r.year ?? 0, month: r.month, day: r.day)
        guard jstISODateWithinLimits(d) else { throw tRange("date outside the representable range") }
        return (d, cal)
    }

    /// ToTemporalTime.
    func tToTime(_ item: JSValue, _ options: JSValue = .undefined) throws(JSThrow) -> JSTTime {
        if item.isObject {
            switch tTypeOf(item) {
            case .plainTime:
                _ = try tOverflow(try tOptions(options))
                return tTimeOf(item)
            case .plainDateTime:
                _ = try tOverflow(try tOptions(options))
                return tDateTimeOf(item).time
            case .zonedDateTime:
                let z = tZoned(item)
                let dt = tDateTimeFor(z.tz, z.ns)
                _ = try tOverflow(try tOptions(options))
                return dt.time
            default: break
            }
            let r = try tTimeRecord(item, partial: false)
            let constrain = try tOverflow(try tOptions(options))
            guard let t = jstRegulateTime(jstInt(r[0]!), jstInt(r[1]!), jstInt(r[2]!), jstInt(r[3]!), jstInt(r[4]!), jstInt(r[5]!),
                                          constrain: constrain) else { throw tRange("invalid time") }
            return t
        }
        guard item.isString else { throw tType("time must be a string or an object") }
        guard let b = tBytes(item), let r = jstParseISODateTime(b, [.time]), let t = r.time else { throw tRange("invalid time string") }
        _ = try tOverflow(try tOptions(options))
        return t
    }

    /// ToTimeRecordOrMidnight.
    func tTimeOrMidnight(_ v: JSValue) throws(JSThrow) -> JSTTime {
        v.isUndefined ? .midnight : try tToTime(v)
    }

    /// ToTemporalDateTime.
    func tToDateTime(_ item: JSValue, _ options: JSValue = .undefined) throws(JSThrow) -> (JSTDateTime, String) {
        if item.isObject {
            switch tTypeOf(item) {
            case .plainDateTime:
                _ = try tOverflow(try tOptions(options))
                return (tDateTimeOf(item), tCalendarOf(item))
            case .zonedDateTime:
                let z = tZoned(item)
                let dt = tDateTimeFor(z.tz, z.ns)
                _ = try tOverflow(try tOptions(options))
                return (dt, z.cal)
            case .plainDate:
                _ = try tOverflow(try tOptions(options))
                let dt = JSTDateTime(date: tDateOf(item), time: .midnight)
                guard jstISODateTimeWithinLimits(dt) else { throw tRange("date-time outside the representable range") }
                return (dt, tCalendarOf(item))
            default: break
            }
            let cal = try tCalendarWithDefault(item)
            let f = try tPrepareFields(item, ["year", "month", "monthCode", "day", "hour", "minute", "second",
                                              "millisecond", "microsecond", "nanosecond"], required: [], cal: cal)
            let constrain = try tOverflow(try tOptions(options))
            let dt = try tDateTimeFromFields(f, constrain: constrain)
            guard jstISODateTimeWithinLimits(dt) else { throw tRange("date-time outside the representable range") }
            return (dt, cal)
        }
        guard item.isString else { throw tType("date-time must be a string or an object") }
        guard let b = tBytes(item), let r = jstParseISODateTime(b, [.dateTime]) else { throw tRange("invalid date-time string") }
        let cal = try tCanonicalizeCalendar(r.calendar ?? Array("iso8601".utf8))
        _ = try tOverflow(try tOptions(options))
        let dt = JSTDateTime(date: JSTDate(year: r.year ?? 0, month: r.month, day: r.day), time: r.time ?? .midnight)
        guard jstISODateTimeWithinLimits(dt) else { throw tRange("date-time outside the representable range") }
        return (dt, cal)
    }

    /// The calendar check of the difference operations (CalendarEquals).
    func tSameCalendar(_ a: String, _ b: String) throws(JSThrow) {
        if a != b { throw tRange("calendars differ") }
    }

    /// Calendar date fields shared by PlainDate, PlainDateTime and
    /// ZonedDateTime getters; `get` returns the ISO date of `this`.
    func tDefineDateGetters(_ proto: JSValue, _ t: JSTType, yearMonth: Bool = false,
                            _ get: @escaping (JSRealm, JSValue) -> JSTDate) {
        func g(_ name: String, _ f: @escaping (JSRealm, JSTDate) -> JSValue) {
            defineGetter(proto, name) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
                let o = try realm.tThis(args, t, name)
                return f(realm, get(realm, o))
            }
        }
        defineGetter(proto, "calendarId") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            realm.tStr(realm.tCalendarOf(try realm.tThis(args, t, "calendarId")))
        }
        // T12 Intl part 2a: the gregory calendar's eras (ce / bce).
        func eraG(_ name: String, _ f: @escaping (JSRealm, JSTDate) -> JSValue) {
            defineGetter(proto, name) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
                let o = try realm.tThis(args, t, name)
                if !jstCalendarHasEras(realm.tCalendarOf(o)) { return .undefined }
                return f(realm, get(realm, o))
            }
        }
        eraG("era") { realm, d in realm.tStr(d.year > 0 ? "ce" : "bce") }
        eraG("eraYear") { _, d in .number(d.year > 0 ? d.year : 1 - d.year) }
        g("year") { _, d in .number(d.year) }
        g("month") { _, d in .number(d.month) }
        g("monthCode") { realm, d in realm.tStr("M" + jstPad(d.month, 2)) }
        if !yearMonth {
            g("day") { _, d in .number(d.day) }
            g("dayOfWeek") { _, d in .number(jstDayOfWeek(d)) }
            g("dayOfYear") { _, d in .number(jstDayOfYear(d)) }
            // ISO weeks only: other calendars have no week numbers.
            func weekG(_ name: String, _ f: @escaping (JSTDate) -> Int) {
                defineGetter(proto, name) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
                    let o = try realm.tThis(args, t, name)
                    if realm.tCalendarOf(o) != "iso8601" { return .undefined }
                    return .number(f(get(realm, o)))
                }
            }
            weekG("weekOfYear") { d in jstWeekOfYear(d).0 }
            weekG("yearOfWeek") { d in jstWeekOfYear(d).1 }
            g("daysInWeek") { _, _ in .number(7) }
        }
        g("daysInMonth") { _, d in .number(jstDaysInMonth(d.year, d.month)) }
        g("daysInYear") { _, d in .number(jstDaysInYear(d.year)) }
        g("monthsInYear") { _, _ in .number(12) }
        g("inLeapYear") { _, d in .bool(jstIsLeapYear(d.year)) }
    }

    /// ToSecondsStringPrecisionRecord options for toString (date-times).
    func tToStringOptions(_ opts: JSValue, calendar: Bool) throws(JSThrow) -> (JSTShowCalendar, Int, JSTRoundingMode, JSTUnitValue) {
        let show = calendar ? try tShowCalendar(opts) : .auto
        let digits = try tFractionalDigits(opts)
        let mode = try tRoundingMode(opts, .trunc)
        let sv = try tUnitOption(opts, "smallestUnit")
        try tValidateUnit(sv, 1)
        if sv == .unit(.hour) { throw tRange("smallestUnit must not be hour") }
        return (show, digits, mode, sv)
    }
}

// MARK: - PlainDate

func jstInstallPlainDate(_ realm: JSRealm, _ temporal: JSValue) {
    let proto = jstMakePrototype(realm, .plainDate)
    let ctor = jstMakeConstructor(realm, temporal, "PlainDate", length: 3, proto) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.tType("Temporal.PlainDate must be called with new") }
        let y = try realm.tToIntegerWithTruncation(args[0])
        let m = try realm.tToIntegerWithTruncation(args[1])
        let d = try realm.tToIntegerWithTruncation(args[2])
        var cal = "iso8601"
        if !args[3].isUndefined {
            guard args[3].isString else { throw realm.tType("calendar must be a string") }
            cal = try realm.tCanonicalizeCalendar(realm.tBytes(args[3]) ?? [])
        }
        let yi = jstYearInt(y), mi = jstInt(m), di = jstInt(d)
        guard jstIsValidISODate(yi, mi, di) else { throw realm.tRange("invalid date") }
        return try realm.tCreateDate(JSTDate(year: yi, month: mi, day: di), cal, newTarget: args.newTarget)
    }
    jstMethod(realm, ctor, "from", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let (d, c) = try realm.tToDate(args[0], args[1])
        return try realm.tCreateDate(d, c)
    }
    jstMethod(realm, ctor, "compare", 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let a = try realm.tToDate(args[0]).0
        let b = try realm.tToDate(args[1]).0
        return .number(jstCompareDate(a, b))
    }
    realm.tDefineDateGetters(proto, .plainDate) { (realm: JSRealm, o: JSValue) -> JSTDate in realm.tDateOf(o) }
    jstMethod(realm, proto, "toPlainYearMonth", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDate, "toPlainYearMonth")
        let d = try realm.tYearMonthFromFields(realm.tDateToFields(realm.tDateOf(o), cal: realm.tCalendarOf(o)), constrain: true)
        return try realm.tCreateYearMonth(d, realm.tCalendarOf(o))
    }
    jstMethod(realm, proto, "toPlainMonthDay", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDate, "toPlainMonthDay")
        let d = try realm.tMonthDayFromFields(realm.tDateToFields(realm.tDateOf(o), cal: realm.tCalendarOf(o)), constrain: true)
        return try realm.tCreateMonthDay(d, realm.tCalendarOf(o))
    }
    for (name, sub) in [("add", false), ("subtract", true)] {
        jstMethod(realm, proto, name, 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let o = try realm.tThis(args, .plainDate, name)
            var d = try realm.tToDuration(args[0])
            if sub { d = d.negated }
            let i24 = d.idur24
            let days = i24.time.quotientAndRemainder(dividingBy: jstNsPerDay).0.double
            let dd = JSTDateDuration(years: d.years, months: d.months, weeks: d.weeks, days: days)
            let constrain = try realm.tOverflow(try realm.tOptions(args[1]))
            let r = try realm.tCalendarDateAdd(realm.tDateOf(o), dd, constrain: constrain)
            return try realm.tCreateDate(r, realm.tCalendarOf(o))
        }
    }
    jstMethod(realm, proto, "with", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDate, "with")
        if !(try realm.tIsPartial(args[0])) { throw realm.tType("with() needs a partial date object") }
        var f = realm.tDateToFields(realm.tDateOf(o), cal: realm.tCalendarOf(o))
        let p = try realm.tPrepareFields(args[0], ["year", "month", "monthCode", "day"], required: nil, cal: realm.tCalendarOf(o))
        f = realm.tMergeFields(f, p)
        let constrain = try realm.tOverflow(try realm.tOptions(args[1]))
        return try realm.tCreateDate(try realm.tDateFromFields(f, constrain: constrain), realm.tCalendarOf(o))
    }
    jstMethod(realm, proto, "withCalendar", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDate, "withCalendar")
        let c = try realm.tToCalendar(args[0])
        return try realm.tCreateDate(realm.tDateOf(o), c)
    }
    for (name, since) in [("until", false), ("since", true)] {
        jstMethod(realm, proto, name, 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let o = try realm.tThis(args, .plainDate, name)
            let (other, oc) = try realm.tToDate(args[0])
            try realm.tSameCalendar(realm.tCalendarOf(o), oc)
            let opts = try realm.tOptions(args[1])
            let s = try realm.tDifferenceSettings(since: since, opts, group: 0, disallowed: [], fallbackSmallest: .day, defaultLargest: .day)
            let me = realm.tDateOf(o)
            if jstCompareDate(me, other) == 0 { return try realm.tCreateDuration(JSTDuration()) }
            var d = JSTInternalDuration(date: realm.tCalendarDateUntil(me, other, s.largest), time: .zero)
            if s.smallest != .day || s.increment != 1 {
                let a = JSTDateTime(date: me, time: .midnight), b = JSTDateTime(date: other, time: .midnight)
                d = try realm.tRoundRelative(d, jstUTCEpochNs(a), jstUTCEpochNs(b), a, nil, s.largest, s.increment, s.smallest, s.mode)
            }
            var r = try realm.tDurationFromInternal(d, .day)
            if since { r = r.negated }
            return try realm.tCreateDuration(r)
        }
    }
    jstMethod(realm, proto, "equals", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDate, "equals")
        let (other, oc) = try realm.tToDate(args[0])
        return .bool(jstCompareDate(realm.tDateOf(o), other) == 0 && realm.tCalendarOf(o) == oc)
    }
    jstMethod(realm, proto, "toPlainDateTime", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDate, "toPlainDateTime")
        let t = try realm.tTimeOrMidnight(args[0])
        return try realm.tCreateDateTime(JSTDateTime(date: realm.tDateOf(o), time: t), realm.tCalendarOf(o))
    }
    jstMethod(realm, proto, "toZonedDateTime", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDate, "toZonedDateTime")
        let item = args[0]
        var tz: String
        var tt: JSValue = .undefined
        if item.isObject {
            let tzl = try realm.tGet(item, "timeZone")
            if tzl.isUndefined {
                tz = try realm.tToTimeZone(item)
            } else {
                tz = try realm.tToTimeZone(tzl)
                tt = try realm.tGet(item, "plainTime")
            }
        } else {
            tz = try realm.tToTimeZone(item)
        }
        let date = realm.tDateOf(o)
        var ns: JSTI128
        if tt.isUndefined {
            ns = try realm.tStartOfDay(tz, date)
        } else {
            let t = try realm.tToTime(tt)
            let dt = JSTDateTime(date: date, time: t)
            guard jstISODateTimeWithinLimits(dt) else { throw realm.tRange("date-time outside the representable range") }
            ns = try realm.tEpochNsFor(tz, dt, .compatible)
        }
        return try realm.tCreateZoned(ns, tz, realm.tCalendarOf(o))
    }
    jstMethod(realm, proto, "toString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDate, "toString")
        let show = try realm.tShowCalendar(try realm.tOptions(args[0]))
        return realm.tStr(jstDateString(realm.tDateOf(o), realm.tCalendarOf(o), show))
    }
    for name in ["toJSON"] {
        jstMethod(realm, proto, name, 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let o = try realm.tThis(args, .plainDate, name)
            return realm.tStr(jstDateString(realm.tDateOf(o), realm.tCalendarOf(o), .auto))
        }
    }
    // T12 Intl part 2a: formatted by Intl.DateTimeFormat (jsintl_dtf.swift).
    jstMethod(realm, proto, "toLocaleString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.intlTemporalToLocaleString(try realm.tThis(args, .plainDate, "toLocaleString"), args[0], args[1])
    }
    jstValueOf(realm, proto, "PlainDate")
}

// MARK: - PlainTime

func jstInstallPlainTime(_ realm: JSRealm, _ temporal: JSValue) {
    let proto = jstMakePrototype(realm, .plainTime)
    let ctor = jstMakeConstructor(realm, temporal, "PlainTime", length: 0, proto) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.tType("Temporal.PlainTime must be called with new") }
        var v: [Int] = []
        for i in 0..<6 { v.append(args[i].isUndefined ? 0 : jstInt(try realm.tToIntegerWithTruncation(args[i]))) }
        guard jstIsValidTime(v[0], v[1], v[2], v[3], v[4], v[5]) else { throw realm.tRange("invalid time") }
        return try realm.tCreateTime(JSTTime(hour: v[0], minute: v[1], second: v[2], millisecond: v[3], microsecond: v[4], nanosecond: v[5]),
                                     newTarget: args.newTarget)
    }
    jstMethod(realm, ctor, "from", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.tCreateTime(try realm.tToTime(args[0], args[1]))
    }
    jstMethod(realm, ctor, "compare", 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let a = try realm.tToTime(args[0])
        let b = try realm.tToTime(args[1])
        return .number(jstCompareTime(a, b))
    }
    let names = ["hour", "minute", "second", "millisecond", "microsecond", "nanosecond"]
    for (i, n) in names.enumerated() {
        realm.defineGetter(proto, n) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            realm.heap.slot(try realm.tThis(args, .plainTime, n), i)
        }
    }
    for (name, sub) in [("add", false), ("subtract", true)] {
        jstMethod(realm, proto, name, 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let o = try realm.tThis(args, .plainTime, name)
            var d = try realm.tToDuration(args[0])
            if sub { d = d.negated }
            var t = jstAddTime(realm.tTimeOf(o), d.idur.time)
            t.days = 0
            return try realm.tCreateTime(t)
        }
    }
    jstMethod(realm, proto, "with", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainTime, "with")
        if !(try realm.tIsPartial(args[0])) { throw realm.tType("with() needs a partial time object") }
        let p = try realm.tTimeRecord(args[0], partial: true)
        let t = realm.tTimeOf(o)
        let cur = [t.hour, t.minute, t.second, t.millisecond, t.microsecond, t.nanosecond]
        var v: [Int] = []
        for i in 0..<6 { v.append(p[i].map { jstInt($0) } ?? cur[i]) }
        let constrain = try realm.tOverflow(try realm.tOptions(args[1]))
        guard let r = jstRegulateTime(v[0], v[1], v[2], v[3], v[4], v[5], constrain: constrain) else { throw realm.tRange("invalid time") }
        return try realm.tCreateTime(r)
    }
    for (name, since) in [("until", false), ("since", true)] {
        jstMethod(realm, proto, name, 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let o = try realm.tThis(args, .plainTime, name)
            let other = try realm.tToTime(args[0])
            let opts = try realm.tOptions(args[1])
            let s = try realm.tDifferenceSettings(since: since, opts, group: 1, disallowed: [], fallbackSmallest: .nanosecond, defaultLargest: .hour)
            var td = JSTI128(other.nsOfDay - realm.tTimeOf(o).nsOfDay)
            td = try realm.tRoundTimeDuration(td, s.increment, s.smallest, s.mode)
            var r = try realm.tDurationFromInternal(JSTInternalDuration(date: JSTDateDuration(), time: td), s.largest)
            if since { r = r.negated }
            return try realm.tCreateDuration(r)
        }
    }
    jstMethod(realm, proto, "round", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainTime, "round")
        let roundTo = try realm.tParamObject(args[0], "smallestUnit")
        let (inc, unit, mode) = try realm.tRoundOptions(roundTo, allowDay: false)
        try realm.tValidateIncrement(inc, unit.maximumIncrement ?? 1, inclusive: false)
        var t = realm.tRoundTime(realm.tTimeOf(o), inc, unit, mode)
        t.days = 0
        return try realm.tCreateTime(t)
    }
    jstMethod(realm, proto, "equals", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainTime, "equals")
        return .bool(jstCompareTime(realm.tTimeOf(o), try realm.tToTime(args[0])) == 0)
    }
    jstMethod(realm, proto, "toString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainTime, "toString")
        let (_, digits, mode, sv) = try realm.tToStringOptions(try realm.tOptions(args[0]), calendar: false)
        let p = jstPrecision(sv, digits)
        let t = realm.tRoundTime(realm.tTimeOf(o), p.increment, p.unit, mode)
        return realm.tStr(jstFormatTime(t.hour, t.minute, t.second, t.subSecondNs, p.precision))
    }
    for name in ["toJSON"] {
        jstMethod(realm, proto, name, 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let t = realm.tTimeOf(try realm.tThis(args, .plainTime, name))
            return realm.tStr(jstFormatTime(t.hour, t.minute, t.second, t.subSecondNs, jstPrecisionAuto))
        }
    }
    // T12 Intl part 2a: formatted by Intl.DateTimeFormat (jsintl_dtf.swift).
    jstMethod(realm, proto, "toLocaleString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.intlTemporalToLocaleString(try realm.tThis(args, .plainTime, "toLocaleString"), args[0], args[1])
    }
    jstValueOf(realm, proto, "PlainTime")
}

// MARK: - PlainDateTime

func jstInstallPlainDateTime(_ realm: JSRealm, _ temporal: JSValue) {
    let proto = jstMakePrototype(realm, .plainDateTime)
    let ctor = jstMakeConstructor(realm, temporal, "PlainDateTime", length: 3, proto) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.tType("Temporal.PlainDateTime must be called with new") }
        let y = jstYearInt(try realm.tToIntegerWithTruncation(args[0]))
        let m = jstInt(try realm.tToIntegerWithTruncation(args[1]))
        let d = jstInt(try realm.tToIntegerWithTruncation(args[2]))
        var v: [Int] = []
        for i in 3..<9 { v.append(args[i].isUndefined ? 0 : jstInt(try realm.tToIntegerWithTruncation(args[i]))) }
        var cal = "iso8601"
        if !args[9].isUndefined {
            guard args[9].isString else { throw realm.tType("calendar must be a string") }
            cal = try realm.tCanonicalizeCalendar(realm.tBytes(args[9]) ?? [])
        }
        guard jstIsValidISODate(y, m, d) else { throw realm.tRange("invalid date") }
        guard jstIsValidTime(v[0], v[1], v[2], v[3], v[4], v[5]) else { throw realm.tRange("invalid time") }
        let dt = JSTDateTime(date: JSTDate(year: y, month: m, day: d),
                             time: JSTTime(hour: v[0], minute: v[1], second: v[2], millisecond: v[3], microsecond: v[4], nanosecond: v[5]))
        return try realm.tCreateDateTime(dt, cal, newTarget: args.newTarget)
    }
    jstMethod(realm, ctor, "from", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let (dt, c) = try realm.tToDateTime(args[0], args[1])
        return try realm.tCreateDateTime(dt, c)
    }
    jstMethod(realm, ctor, "compare", 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let a = try realm.tToDateTime(args[0]).0
        let b = try realm.tToDateTime(args[1]).0
        return .number(jstCompareDateTime(a, b))
    }
    realm.tDefineDateGetters(proto, .plainDateTime) { (realm: JSRealm, o: JSValue) -> JSTDate in realm.tDateOf(o) }
    let names = ["hour", "minute", "second", "millisecond", "microsecond", "nanosecond"]
    for (i, n) in names.enumerated() {
        realm.defineGetter(proto, n) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            realm.heap.slot(try realm.tThis(args, .plainDateTime, n), 3 + i)
        }
    }
    jstMethod(realm, proto, "with", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDateTime, "with")
        if !(try realm.tIsPartial(args[0])) { throw realm.tType("with() needs a partial date-time object") }
        let dt = realm.tDateTimeOf(o)
        var f = realm.tDateToFields(dt.date, cal: realm.tCalendarOf(o))
        f.hour = Double(dt.time.hour); f.minute = Double(dt.time.minute); f.second = Double(dt.time.second)
        f.millisecond = Double(dt.time.millisecond); f.microsecond = Double(dt.time.microsecond); f.nanosecond = Double(dt.time.nanosecond)
        let p = try realm.tPrepareFields(args[0], ["year", "month", "monthCode", "day", "hour", "minute", "second",
                                                   "millisecond", "microsecond", "nanosecond"], required: nil, cal: realm.tCalendarOf(o))
        f = realm.tMergeFields(f, p)
        let constrain = try realm.tOverflow(try realm.tOptions(args[1]))
        return try realm.tCreateDateTime(try realm.tDateTimeFromFields(f, constrain: constrain), realm.tCalendarOf(o))
    }
    jstMethod(realm, proto, "withPlainTime", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDateTime, "withPlainTime")
        let t = try realm.tTimeOrMidnight(args[0])
        return try realm.tCreateDateTime(JSTDateTime(date: realm.tDateOf(o), time: t), realm.tCalendarOf(o))
    }
    jstMethod(realm, proto, "withCalendar", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDateTime, "withCalendar")
        let c = try realm.tToCalendar(args[0])
        return try realm.tCreateDateTime(realm.tDateTimeOf(o), c)
    }
    for (name, sub) in [("add", false), ("subtract", true)] {
        jstMethod(realm, proto, name, 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let o = try realm.tThis(args, .plainDateTime, name)
            var d = try realm.tToDuration(args[0])
            if sub { d = d.negated }
            let constrain = try realm.tOverflow(try realm.tOptions(args[1]))
            let i24 = d.idur24
            let dt = realm.tDateTimeOf(o)
            var t = jstAddTime(dt.time, i24.time)
            let dd = try realm.tDateDuration(i24.date.years, i24.date.months, i24.date.weeks, Double(t.days))
            t.days = 0
            let added = try realm.tCalendarDateAdd(dt.date, dd, constrain: constrain)
            return try realm.tCreateDateTime(JSTDateTime(date: added, time: t), realm.tCalendarOf(o))
        }
    }
    for (name, since) in [("until", false), ("since", true)] {
        jstMethod(realm, proto, name, 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let o = try realm.tThis(args, .plainDateTime, name)
            let (other, oc) = try realm.tToDateTime(args[0])
            try realm.tSameCalendar(realm.tCalendarOf(o), oc)
            let opts = try realm.tOptions(args[1])
            let s = try realm.tDifferenceSettings(since: since, opts, group: 2, disallowed: [], fallbackSmallest: .nanosecond, defaultLargest: .day)
            let me = realm.tDateTimeOf(o)
            if jstCompareDateTime(me, other) == 0 { return try realm.tCreateDuration(JSTDuration()) }
            let d = try realm.tDiffDateTimeRounding(me, other, s.largest, s.increment, s.smallest, s.mode)
            var r = try realm.tDurationFromInternal(d, s.largest)
            if since { r = r.negated }
            return try realm.tCreateDuration(r)
        }
    }
    jstMethod(realm, proto, "round", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDateTime, "round")
        let roundTo = try realm.tParamObject(args[0], "smallestUnit")
        let (inc, unit, mode) = try realm.tRoundOptions(roundTo, allowDay: true)
        if unit == .day { try realm.tValidateIncrement(inc, 1, inclusive: true) }
        else { try realm.tValidateIncrement(inc, unit.maximumIncrement ?? 1, inclusive: false) }
        let dt = realm.tDateTimeOf(o)
        if unit == .nanosecond && inc == 1 { return try realm.tCreateDateTime(dt, realm.tCalendarOf(o)) }
        return try realm.tCreateDateTime(realm.tRoundDateTime(dt, inc, unit, mode), realm.tCalendarOf(o))
    }
    jstMethod(realm, proto, "equals", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDateTime, "equals")
        let (other, oc) = try realm.tToDateTime(args[0])
        return .bool(jstCompareDateTime(realm.tDateTimeOf(o), other) == 0 && realm.tCalendarOf(o) == oc)
    }
    jstMethod(realm, proto, "toString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDateTime, "toString")
        let (show, digits, mode, sv) = try realm.tToStringOptions(try realm.tOptions(args[0]), calendar: true)
        let p = jstPrecision(sv, digits)
        let r = realm.tRoundDateTime(realm.tDateTimeOf(o), p.increment, p.unit, mode)
        guard jstISODateTimeWithinLimits(r) else { throw realm.tRange("date-time outside the representable range") }
        return realm.tStr(jstDateTimeString(r, realm.tCalendarOf(o), p.precision, show))
    }
    for name in ["toJSON"] {
        jstMethod(realm, proto, name, 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let o = try realm.tThis(args, .plainDateTime, name)
            return realm.tStr(jstDateTimeString(realm.tDateTimeOf(o), realm.tCalendarOf(o), jstPrecisionAuto, .auto))
        }
    }
    // T12 Intl part 2a: formatted by Intl.DateTimeFormat (jsintl_dtf.swift).
    jstMethod(realm, proto, "toLocaleString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.intlTemporalToLocaleString(try realm.tThis(args, .plainDateTime, "toLocaleString"), args[0], args[1])
    }
    jstValueOf(realm, proto, "PlainDateTime")
    jstMethod(realm, proto, "toZonedDateTime", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDateTime, "toZonedDateTime")
        let tz = try realm.tToTimeZone(args[0])
        let dis = try realm.tDisambiguation(try realm.tOptions(args[1]))
        let ns = try realm.tEpochNsFor(tz, realm.tDateTimeOf(o), dis)
        return try realm.tCreateZoned(ns, tz, realm.tCalendarOf(o))
    }
    jstMethod(realm, proto, "toPlainDate", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDateTime, "toPlainDate")
        return try realm.tCreateDate(realm.tDateOf(o), realm.tCalendarOf(o))
    }
    jstMethod(realm, proto, "toPlainTime", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainDateTime, "toPlainTime")
        return try realm.tCreateTime(realm.tDateTimeOf(o).time)
    }
}
