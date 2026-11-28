// Temporal (JS_ROADMAP T11): Temporal.PlainYearMonth and
// Temporal.PlainMonthDay (proposal sections 9 and 10).

extension JSRealm {
    /// ToTemporalYearMonth.
    func tToYearMonth(_ item: JSValue, _ options: JSValue = .undefined) throws(JSThrow) -> (JSTDate, String) {
        if item.isObject {
            if tIs(item, .plainYearMonth) {
                _ = try tOverflow(try tOptions(options))
                return (tDateOf(item), tCalendarOf(item))
            }
            let cal = try tCalendarWithDefault(item)
            let f = try tPrepareFields(item, ["year", "month", "monthCode"], required: [], cal: cal)
            let constrain = try tOverflow(try tOptions(options))
            return (try tYearMonthFromFields(f, constrain: constrain), cal)
        }
        guard item.isString else { throw tType("year-month must be a string or an object") }
        guard let b = tBytes(item), let r = jstParseISODateTime(b, [.yearMonth]) else { throw tRange("invalid year-month string") }
        let cal = try tCanonicalizeCalendar(r.calendar ?? Array("iso8601".utf8))
        _ = try tOverflow(try tOptions(options))
        let d = JSTDate(year: r.year ?? 0, month: r.month, day: r.day)
        guard jstISOYearMonthWithinLimits(d.year, d.month) else { throw tRange("year-month outside the representable range") }
        return (try tYearMonthFromFields(tDateToFields(d, day: false), constrain: true), cal)
    }

    /// ToTemporalMonthDay.
    func tToMonthDay(_ item: JSValue, _ options: JSValue = .undefined) throws(JSThrow) -> (JSTDate, String) {
        if item.isObject {
            if tIs(item, .plainMonthDay) {
                _ = try tOverflow(try tOptions(options))
                return (tDateOf(item), tCalendarOf(item))
            }
            let cal = try tCalendarWithDefault(item)
            let f = try tPrepareFields(item, ["year", "month", "monthCode", "day"], required: [], cal: cal)
            let constrain = try tOverflow(try tOptions(options))
            return (try tMonthDayFromFields(f, constrain: constrain), cal)
        }
        guard item.isString else { throw tType("month-day must be a string or an object") }
        guard let b = tBytes(item), let r = jstParseISODateTime(b, [.monthDay]) else { throw tRange("invalid month-day string") }
        let cal = try tCanonicalizeCalendar(r.calendar ?? Array("iso8601".utf8))
        _ = try tOverflow(try tOptions(options))
        if cal != "iso8601" {
            // Other calendars (gregory) need the year, within the ISO limits.
            guard let y = r.year else { throw tRange("a month-day string in this calendar needs a year") }
            let d = JSTDate(year: y, month: r.month, day: r.day)
            guard jstISODateWithinLimits(d) else { throw tRange("date outside the representable range") }
            return (try tMonthDayFromFields(tDateToFields(d, cal: cal), constrain: true), cal)
        }
        return (JSTDate(year: 1972, month: r.month, day: r.day), cal)
    }

    func tYearMonthString(_ d: JSTDate, _ cal: String, _ show: JSTShowCalendar) -> String {
        var s = jstPadYear(d.year) + "-" + jstPad(d.month, 2)
        if show == .always || show == .critical || cal != "iso8601" { s += "-" + jstPad(d.day, 2) }
        return s + jstCalendarAnnotation(cal, show)
    }

    func tMonthDayString(_ d: JSTDate, _ cal: String, _ show: JSTShowCalendar) -> String {
        var s = jstPad(d.month, 2) + "-" + jstPad(d.day, 2)
        if show == .always || show == .critical || cal != "iso8601" { s = jstPadYear(d.year) + "-" + s }
        return s + jstCalendarAnnotation(cal, show)
    }

    func tCalendarArg(_ v: JSValue) throws(JSThrow) -> String {
        if v.isUndefined { return "iso8601" }
        guard v.isString else { throw tType("calendar must be a string") }
        return try tCanonicalizeCalendar(tBytes(v) ?? [])
    }
}

func jstInstallPlainYearMonth(_ realm: JSRealm, _ temporal: JSValue) {
    let proto = jstMakePrototype(realm, .plainYearMonth)
    let ctor = jstMakeConstructor(realm, temporal, "PlainYearMonth", length: 2, proto) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.tType("Temporal.PlainYearMonth must be called with new") }
        let y = jstYearInt(try realm.tToIntegerWithTruncation(args[0]))
        let m = jstInt(try realm.tToIntegerWithTruncation(args[1]))
        let cal = try realm.tCalendarArg(args[2])
        let ref = args[3].isUndefined ? 1 : jstInt(try realm.tToIntegerWithTruncation(args[3]))
        guard jstIsValidISODate(y, m, ref) else { throw realm.tRange("invalid year-month") }
        return try realm.tCreateYearMonth(JSTDate(year: y, month: m, day: ref), cal, newTarget: args.newTarget)
    }
    jstMethod(realm, ctor, "from", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let (d, c) = try realm.tToYearMonth(args[0], args[1])
        return try realm.tCreateYearMonth(d, c)
    }
    jstMethod(realm, ctor, "compare", 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let a = try realm.tToYearMonth(args[0]).0
        let b = try realm.tToYearMonth(args[1]).0
        return .number(jstCompareDate(a, b))
    }
    realm.tDefineDateGetters(proto, .plainYearMonth, yearMonth: true) { (realm: JSRealm, o: JSValue) -> JSTDate in realm.tDateOf(o) }
    jstMethod(realm, proto, "with", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainYearMonth, "with")
        if !(try realm.tIsPartial(args[0])) { throw realm.tType("with() needs a partial year-month object") }
        var f = realm.tDateToFields(realm.tDateOf(o), day: false, cal: realm.tCalendarOf(o))
        let p = try realm.tPrepareFields(args[0], ["year", "month", "monthCode"], required: nil, cal: realm.tCalendarOf(o))
        f = realm.tMergeFields(f, p)
        let constrain = try realm.tOverflow(try realm.tOptions(args[1]))
        return try realm.tCreateYearMonth(try realm.tYearMonthFromFields(f, constrain: constrain), realm.tCalendarOf(o))
    }
    for (name, sub) in [("add", false), ("subtract", true)] {
        jstMethod(realm, proto, name, 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let o = try realm.tThis(args, .plainYearMonth, name)
            var d = try realm.tToDuration(args[0])
            if sub { d = d.negated }
            let idur = d.idur
            let constrain = try realm.tOverflow(try realm.tOptions(args[1]))
            if idur.date.weeks != 0 || idur.date.days != 0 || !idur.time.isZero {
                throw realm.tRange("only years and months can be added to a PlainYearMonth")
            }
            var f = realm.tDateToFields(realm.tDateOf(o), day: false)
            f.day = 1
            let date = try realm.tDateFromFields(f, constrain: true)
            let added = try realm.tCalendarDateAdd(date, idur.date, constrain: constrain)
            let r = try realm.tYearMonthFromFields(realm.tDateToFields(added, day: false), constrain: constrain)
            return try realm.tCreateYearMonth(r, realm.tCalendarOf(o))
        }
    }
    for (name, since) in [("until", false), ("since", true)] {
        jstMethod(realm, proto, name, 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let o = try realm.tThis(args, .plainYearMonth, name)
            let (other, oc) = try realm.tToYearMonth(args[0])
            let cal = realm.tCalendarOf(o)
            try realm.tSameCalendar(cal, oc)
            let opts = try realm.tOptions(args[1])
            let s = try realm.tDifferenceSettings(since: since, opts, group: 0, disallowed: [.week, .day], fallbackSmallest: .month, defaultLargest: .year)
            let me = realm.tDateOf(o)
            if jstCompareDate(me, other) == 0 { return try realm.tCreateDuration(JSTDuration()) }
            var tf = realm.tDateToFields(me, day: false); tf.day = 1
            let thisDate = try realm.tDateFromFields(tf, constrain: true)
            var of = realm.tDateToFields(other, day: false); of.day = 1
            let otherDate = try realm.tDateFromFields(of, constrain: true)
            var dd = realm.tCalendarDateUntil(thisDate, otherDate, s.largest)
            dd.weeks = 0; dd.days = 0
            var d = JSTInternalDuration(date: try realm.tDateDuration(dd.years, dd.months, 0, 0), time: .zero)
            if s.smallest != .month || s.increment != 1 {
                let a = JSTDateTime(date: thisDate, time: .midnight), b = JSTDateTime(date: otherDate, time: .midnight)
                d = try realm.tRoundRelative(d, jstUTCEpochNs(a), jstUTCEpochNs(b), a, nil, s.largest, s.increment, s.smallest, s.mode)
            }
            var r = try realm.tDurationFromInternal(d, .day)
            if since { r = r.negated }
            return try realm.tCreateDuration(r)
        }
    }
    jstMethod(realm, proto, "equals", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainYearMonth, "equals")
        let (other, oc) = try realm.tToYearMonth(args[0])
        return .bool(jstCompareDate(realm.tDateOf(o), other) == 0 && realm.tCalendarOf(o) == oc)
    }
    jstMethod(realm, proto, "toString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainYearMonth, "toString")
        let show = try realm.tShowCalendar(try realm.tOptions(args[0]))
        return realm.tStr(realm.tYearMonthString(realm.tDateOf(o), realm.tCalendarOf(o), show))
    }
    for name in ["toJSON"] {
        jstMethod(realm, proto, name, 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let o = try realm.tThis(args, .plainYearMonth, name)
            return realm.tStr(realm.tYearMonthString(realm.tDateOf(o), realm.tCalendarOf(o), .auto))
        }
    }
    // T12 Intl part 2a: formatted by Intl.DateTimeFormat (jsintl_dtf.swift).
    jstMethod(realm, proto, "toLocaleString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.intlTemporalToLocaleString(try realm.tThis(args, .plainYearMonth, "toLocaleString"), args[0], args[1])
    }
    jstValueOf(realm, proto, "PlainYearMonth")
    jstMethod(realm, proto, "toPlainDate", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainYearMonth, "toPlainDate")
        guard args[0].isObject else { throw realm.tType("toPlainDate needs an object with a day") }
        let f = realm.tDateToFields(realm.tDateOf(o), day: false, cal: realm.tCalendarOf(o))
        let input = try realm.tPrepareFields(args[0], ["day"], required: [], cal: realm.tCalendarOf(o))
        let d = try realm.tDateFromFields(realm.tMergeFields(f, input), constrain: true)
        return try realm.tCreateDate(d, realm.tCalendarOf(o))
    }
}

func jstInstallPlainMonthDay(_ realm: JSRealm, _ temporal: JSValue) {
    let proto = jstMakePrototype(realm, .plainMonthDay)
    let ctor = jstMakeConstructor(realm, temporal, "PlainMonthDay", length: 2, proto) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.tType("Temporal.PlainMonthDay must be called with new") }
        let m = jstInt(try realm.tToIntegerWithTruncation(args[0]))
        let d = jstInt(try realm.tToIntegerWithTruncation(args[1]))
        let cal = try realm.tCalendarArg(args[2])
        let y = args[3].isUndefined ? 1972 : jstYearInt(try realm.tToIntegerWithTruncation(args[3]))
        guard jstIsValidISODate(y, m, d) else { throw realm.tRange("invalid month-day") }
        return try realm.tCreateMonthDay(JSTDate(year: y, month: m, day: d), cal, newTarget: args.newTarget)
    }
    jstMethod(realm, ctor, "from", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let (d, c) = try realm.tToMonthDay(args[0], args[1])
        return try realm.tCreateMonthDay(d, c)
    }
    realm.defineGetter(proto, "calendarId") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        realm.tStr(realm.tCalendarOf(try realm.tThis(args, .plainMonthDay, "calendarId")))
    }
    realm.defineGetter(proto, "monthCode") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        realm.tStr("M" + jstPad(realm.tDateOf(try realm.tThis(args, .plainMonthDay, "monthCode")).month, 2))
    }
    realm.defineGetter(proto, "day") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        .number(realm.tDateOf(try realm.tThis(args, .plainMonthDay, "day")).day)
    }
    jstMethod(realm, proto, "with", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainMonthDay, "with")
        if !(try realm.tIsPartial(args[0])) { throw realm.tType("with() needs a partial month-day object") }
        var f = realm.tDateToFields(realm.tDateOf(o), year: false, cal: realm.tCalendarOf(o))
        let p = try realm.tPrepareFields(args[0], ["year", "month", "monthCode", "day"], required: nil, cal: realm.tCalendarOf(o))
        f = realm.tMergeFields(f, p)
        let constrain = try realm.tOverflow(try realm.tOptions(args[1]))
        return try realm.tCreateMonthDay(try realm.tMonthDayFromFields(f, constrain: constrain), realm.tCalendarOf(o))
    }
    jstMethod(realm, proto, "equals", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainMonthDay, "equals")
        let (other, oc) = try realm.tToMonthDay(args[0])
        return .bool(jstCompareDate(realm.tDateOf(o), other) == 0 && realm.tCalendarOf(o) == oc)
    }
    jstMethod(realm, proto, "toString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainMonthDay, "toString")
        let show = try realm.tShowCalendar(try realm.tOptions(args[0]))
        return realm.tStr(realm.tMonthDayString(realm.tDateOf(o), realm.tCalendarOf(o), show))
    }
    for name in ["toJSON"] {
        jstMethod(realm, proto, name, 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let o = try realm.tThis(args, .plainMonthDay, name)
            return realm.tStr(realm.tMonthDayString(realm.tDateOf(o), realm.tCalendarOf(o), .auto))
        }
    }
    // T12 Intl part 2a: formatted by Intl.DateTimeFormat (jsintl_dtf.swift).
    jstMethod(realm, proto, "toLocaleString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.intlTemporalToLocaleString(try realm.tThis(args, .plainMonthDay, "toLocaleString"), args[0], args[1])
    }
    jstValueOf(realm, proto, "PlainMonthDay")
    jstMethod(realm, proto, "toPlainDate", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .plainMonthDay, "toPlainDate")
        guard args[0].isObject else { throw realm.tType("toPlainDate needs an object with a year") }
        let f = realm.tDateToFields(realm.tDateOf(o), year: false, cal: realm.tCalendarOf(o))
        let input = try realm.tPrepareFields(args[0], ["year"], required: [], cal: realm.tCalendarOf(o))
        let d = try realm.tDateFromFields(realm.tMergeFields(f, input), constrain: true)
        return try realm.tCreateDate(d, realm.tCalendarOf(o))
    }
}
