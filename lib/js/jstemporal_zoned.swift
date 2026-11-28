// Temporal (JS_ROADMAP T11): Temporal.ZonedDateTime (proposal section 6).

extension JSRealm {
    /// ToTemporalZonedDateTime.
    func tToZoned(_ item: JSValue, _ options: JSValue = .undefined) throws(JSThrow) -> JSTZoned {
        var date: JSTDate
        var time: JSTTime?
        var tz: String
        var offsetString: [UInt8]?
        var cal: String
        var hasZ = false
        var matchMinutes = false
        var dis: JSTDisambiguation
        var opt: JSTOffsetOption
        if item.isObject {
            if tIs(item, .zonedDateTime) {
                let o = try tOptions(options)
                _ = try tDisambiguation(o)
                _ = try tOffsetOption(o, .reject)
                _ = try tOverflow(o)
                return tZoned(item)
            }
            cal = try tCalendarWithDefault(item)
            let f = try tPrepareFields(item, ["year", "month", "monthCode", "day", "hour", "minute", "second", "millisecond",
                                              "microsecond", "nanosecond", "offset", "timeZone"], required: ["timeZone"], cal: cal)
            tz = f.timeZone!
            offsetString = f.offset.map { Array($0.utf8) }
            let o = try tOptions(options)
            dis = try tDisambiguation(o)
            opt = try tOffsetOption(o, .reject)
            let constrain = try tOverflow(o)
            let r = try tDateTimeFromFields(f, constrain: constrain)
            date = r.date
            time = r.time
        } else {
            guard item.isString else { throw tType("zoned date-time must be a string or an object") }
            guard let b = tBytes(item), let r = jstParseISODateTime(b, [.zonedDateTime]) else { throw tRange("invalid zoned date-time string") }
            guard let a = r.annotation, let p = jstParseTimeZoneIdentifier(a), let id = jstTimeZoneIdentifier(p, intlData) else {
                throw tRange("invalid time zone")
            }
            tz = id
            offsetString = r.offset
            hasZ = r.z
            cal = try tCanonicalizeCalendar(r.calendar ?? Array("iso8601".utf8))
            matchMinutes = true
            if let os = offsetString, jstOffsetHasSeconds(os) { matchMinutes = false }
            let o = try tOptions(options)
            dis = try tDisambiguation(o)
            opt = try tOffsetOption(o, .reject)
            _ = try tOverflow(o)
            date = JSTDate(year: r.year ?? 0, month: r.month, day: r.day)
            time = r.time
        }
        var behaviour = 0
        if hasZ { behaviour = 1 } else if offsetString == nil { behaviour = 2 }
        var off = 0
        if behaviour == 0, let os = offsetString { off = jstParseOffset(os) ?? 0 }
        let ns = try tInterpretOffset(date, time, behaviour: behaviour, offsetNs: off, tz, dis, opt, matchMinutes: matchMinutes)
        return JSTZoned(ns: ns, tz: tz, cal: cal)
    }

    /// TemporalZonedDateTimeToString.
    func tZonedString(_ z: JSTZoned, _ precision: Int, _ showCal: JSTShowCalendar, _ showTZ: Int, _ showOffset: Bool,
                      _ inc: Int = 1, _ unit: JSTUnit = .nanosecond, _ mode: JSTRoundingMode = .trunc) -> String {
        let ns = jstRoundToIncrementAsIfPositive(z.ns, JSTI128(unit.nanoseconds) * inc, mode)
        let off = tOffsetNs(z.tz, ns)
        let dt = jstDateTimeFromEpochNs(ns + JSTI128(off))
        var s = jstDateTimeString(dt, "iso8601", precision, .never)
        if showOffset { s += jstFormatOffsetRounded(off) }
        if showTZ != 1 { s += "[" + (showTZ == 2 ? "!" : "") + z.tz + "]" }
        return s + jstCalendarAnnotation(z.cal, showCal)
    }
}

func jstInstallZonedDateTime(_ realm: JSRealm, _ temporal: JSValue) {
    let proto = jstMakePrototype(realm, .zonedDateTime)
    let ctor = jstMakeConstructor(realm, temporal, "ZonedDateTime", length: 2, proto) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.tType("Temporal.ZonedDateTime must be called with new") }
        let b = realm.tRoot(try realm.toBigInt(args[0]))
        guard let ns = realm.tFromBigInt(b), jstIsValidEpochNs(ns) else { throw realm.tRange("epochNanoseconds out of range") }
        guard args[1].isString else { throw realm.tType("time zone must be a string") }
        guard let tb = realm.tBytes(args[1]), let p = jstParseTimeZoneIdentifier(tb) else { throw realm.tRange("invalid time zone") }
        guard let tz = jstTimeZoneIdentifier(p, realm.intlData) else { throw realm.tRange("unknown time zone") }
        let cal = try realm.tCalendarArg(args[2])
        return try realm.tCreateZoned(ns, tz, cal, newTarget: args.newTarget)
    }
    jstMethod(realm, ctor, "from", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let z = try realm.tToZoned(args[0], args[1])
        return try realm.tCreateZoned(z.ns, z.tz, z.cal)
    }
    jstMethod(realm, ctor, "compare", 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let a = try realm.tToZoned(args[0]).ns
        let b = try realm.tToZoned(args[1]).ns
        return .number(b < a ? 1 : (a < b ? -1 : 0))
    }
    func local(_ realm: JSRealm, _ o: JSValue) -> JSTDateTime {
        let z = realm.tZoned(o)
        return realm.tDateTimeFor(z.tz, z.ns)
    }
    realm.tDefineDateGetters(proto, .zonedDateTime) { (realm: JSRealm, o: JSValue) -> JSTDate in local(realm, o).date }
    realm.defineGetter(proto, "timeZoneId") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        realm.heap.slot(try realm.tThis(args, .zonedDateTime, "timeZoneId"), 2)
    }
    let names = ["hour", "minute", "second", "millisecond", "microsecond", "nanosecond"]
    for (i, n) in names.enumerated() {
        realm.defineGetter(proto, n) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let t = local(realm, try realm.tThis(args, .zonedDateTime, n)).time
            return .number([t.hour, t.minute, t.second, t.millisecond, t.microsecond, t.nanosecond][i])
        }
    }
    realm.defineGetter(proto, "epochMilliseconds") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let ns = realm.tEpochNs(try realm.tThis(args, .zonedDateTime, "epochMilliseconds"))
        return .number(ns.floorDivMod(JSTI128(1_000_000)).0.double)
    }
    realm.defineGetter(proto, "epochNanoseconds") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.tBigInt(realm.tEpochNs(try realm.tThis(args, .zonedDateTime, "epochNanoseconds")))
    }
    realm.defineGetter(proto, "hoursInDay") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .zonedDateTime, "hoursInDay")
        let z = realm.tZoned(o)
        let today = realm.tDateTimeFor(z.tz, z.ns).date
        let a = try realm.tStartOfDay(z.tz, today)
        let b = try realm.tStartOfDay(z.tz, jstAddDays(today, 1))
        return .number(jstDivToDouble(b - a, JSTI128(3_600_000_000_000)))
    }
    realm.defineGetter(proto, "offsetNanoseconds") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let z = realm.tZoned(try realm.tThis(args, .zonedDateTime, "offsetNanoseconds"))
        return .number(realm.tOffsetNs(z.tz, z.ns))
    }
    realm.defineGetter(proto, "offset") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let z = realm.tZoned(try realm.tThis(args, .zonedDateTime, "offset"))
        return realm.tStr(jstFormatOffsetNs(realm.tOffsetNs(z.tz, z.ns)))
    }
    jstMethod(realm, proto, "with", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .zonedDateTime, "with")
        if !(try realm.tIsPartial(args[0])) { throw realm.tType("with() needs a partial object") }
        let z = realm.tZoned(o)
        let off = realm.tOffsetNs(z.tz, z.ns)
        let dt = realm.tDateTimeFor(z.tz, z.ns)
        var f = realm.tDateToFields(dt.date, cal: z.cal)
        f.hour = Double(dt.time.hour); f.minute = Double(dt.time.minute); f.second = Double(dt.time.second)
        f.millisecond = Double(dt.time.millisecond); f.microsecond = Double(dt.time.microsecond); f.nanosecond = Double(dt.time.nanosecond)
        f.offset = jstFormatOffsetNs(off)
        let p = try realm.tPrepareFields(args[0], ["year", "month", "monthCode", "day", "hour", "minute", "second",
                                                   "millisecond", "microsecond", "nanosecond", "offset"], required: nil, cal: z.cal)
        f = realm.tMergeFields(f, p)
        let opts = try realm.tOptions(args[1])
        let dis = try realm.tDisambiguation(opts)
        let opt = try realm.tOffsetOption(opts, .prefer)
        let constrain = try realm.tOverflow(opts)
        let r = try realm.tDateTimeFromFields(f, constrain: constrain)
        let newOff = jstParseOffset(Array(f.offset!.utf8)) ?? 0
        let ns = try realm.tInterpretOffset(r.date, r.time, behaviour: 0, offsetNs: newOff, z.tz, dis, opt, matchMinutes: false)
        return try realm.tCreateZoned(ns, z.tz, z.cal)
    }
    jstMethod(realm, proto, "withPlainTime", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let z = realm.tZoned(try realm.tThis(args, .zonedDateTime, "withPlainTime"))
        let dt = realm.tDateTimeFor(z.tz, z.ns)
        var ns: JSTI128
        if args[0].isUndefined {
            ns = try realm.tStartOfDay(z.tz, dt.date)
        } else {
            let t = try realm.tToTime(args[0])
            ns = try realm.tEpochNsFor(z.tz, JSTDateTime(date: dt.date, time: t), .compatible)
        }
        return try realm.tCreateZoned(ns, z.tz, z.cal)
    }
    jstMethod(realm, proto, "withTimeZone", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let z = realm.tZoned(try realm.tThis(args, .zonedDateTime, "withTimeZone"))
        let tz = try realm.tToTimeZone(args[0])
        return try realm.tCreateZoned(z.ns, tz, z.cal)
    }
    jstMethod(realm, proto, "withCalendar", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let z = realm.tZoned(try realm.tThis(args, .zonedDateTime, "withCalendar"))
        let c = try realm.tToCalendar(args[0])
        return try realm.tCreateZoned(z.ns, z.tz, c)
    }
    for (name, sub) in [("add", false), ("subtract", true)] {
        jstMethod(realm, proto, name, 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let z = realm.tZoned(try realm.tThis(args, .zonedDateTime, name))
            var d = try realm.tToDuration(args[0])
            if sub { d = d.negated }
            let constrain = try realm.tOverflow(try realm.tOptions(args[1]))
            let ns = try realm.tAddZoned(z.ns, z.tz, d.idur, constrain: constrain)
            return try realm.tCreateZoned(ns, z.tz, z.cal)
        }
    }
    for (name, since) in [("until", false), ("since", true)] {
        jstMethod(realm, proto, name, 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let z = realm.tZoned(try realm.tThis(args, .zonedDateTime, name))
            let other = try realm.tToZoned(args[0])
            try realm.tSameCalendar(z.cal, other.cal)
            let opts = try realm.tOptions(args[1])
            let s = try realm.tDifferenceSettings(since: since, opts, group: 2, disallowed: [], fallbackSmallest: .nanosecond, defaultLargest: .hour)
            var r: JSTDuration
            if !s.largest.isDate {
                let d = try realm.tDiffInstant(z.ns, other.ns, s.increment, s.smallest, s.mode)
                r = try realm.tDurationFromInternal(d, s.largest)
            } else {
                if !jstTimeZoneEquals(z.tz, other.tz, realm.intlData) { throw realm.tRange("time zones differ") }
                if z.ns == other.ns { return try realm.tCreateDuration(JSTDuration()) }
                let d = try realm.tDiffZonedRounding(z.ns, other.ns, z.tz, s.largest, s.increment, s.smallest, s.mode)
                r = try realm.tDurationFromInternal(d, .hour)
            }
            if since { r = r.negated }
            return try realm.tCreateDuration(r)
        }
    }
    jstMethod(realm, proto, "round", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let z = realm.tZoned(try realm.tThis(args, .zonedDateTime, "round"))
        let roundTo = try realm.tParamObject(args[0], "smallestUnit")
        let (inc, unit, mode) = try realm.tRoundOptions(roundTo, allowDay: true)
        if unit == .day { try realm.tValidateIncrement(inc, 1, inclusive: true) }
        else { try realm.tValidateIncrement(inc, unit.maximumIncrement ?? 1, inclusive: false) }
        if unit == .nanosecond && inc == 1 { return try realm.tCreateZoned(z.ns, z.tz, z.cal) }
        let dt = realm.tDateTimeFor(z.tz, z.ns)
        var ns: JSTI128
        if unit == .day {
            let start = try realm.tStartOfDay(z.tz, dt.date)
            let end = try realm.tStartOfDay(z.tz, jstAddDays(dt.date, 1))
            let rounded = try realm.tRoundTimeDurationToIncrement(z.ns - start, end - start, mode)
            ns = rounded + start
        } else {
            let r = realm.tRoundDateTime(dt, inc, unit, mode)
            let off = realm.tOffsetNs(z.tz, z.ns)
            ns = try realm.tInterpretOffset(r.date, r.time, behaviour: 0, offsetNs: off, z.tz, .compatible, .prefer, matchMinutes: false)
        }
        return try realm.tCreateZoned(ns, z.tz, z.cal)
    }
    jstMethod(realm, proto, "equals", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let z = realm.tZoned(try realm.tThis(args, .zonedDateTime, "equals"))
        let o = try realm.tToZoned(args[0])
        return .bool(z.ns == o.ns && jstTimeZoneEquals(z.tz, o.tz, realm.intlData) && z.cal == o.cal)
    }
    jstMethod(realm, proto, "toString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let z = realm.tZoned(try realm.tThis(args, .zonedDateTime, "toString"))
        let opts = try realm.tOptions(args[0])
        let showCal = try realm.tShowCalendar(opts)
        let digits = try realm.tFractionalDigits(opts)
        let showOffset = try realm.tShowOffset(opts)
        let mode = try realm.tRoundingMode(opts, .trunc)
        let sv = try realm.tUnitOption(opts, "smallestUnit")
        let showTZ = try realm.tShowTimeZone(opts)
        try realm.tValidateUnit(sv, 1)
        if sv == .unit(.hour) { throw realm.tRange("smallestUnit must not be hour") }
        let p = jstPrecision(sv, digits)
        return realm.tStr(realm.tZonedString(z, p.precision, showCal, showTZ, showOffset, p.increment, p.unit, mode))
    }
    for name in ["toJSON"] {
        jstMethod(realm, proto, name, 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let z = realm.tZoned(try realm.tThis(args, .zonedDateTime, name))
            return realm.tStr(realm.tZonedString(z, jstPrecisionAuto, .auto, 0, true))
        }
    }
    // T12 Intl part 2a: formatted by Intl.DateTimeFormat (jsintl_dtf.swift).
    jstMethod(realm, proto, "toLocaleString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.intlTemporalToLocaleString(try realm.tThis(args, .zonedDateTime, "toLocaleString"), args[0], args[1])
    }
    jstValueOf(realm, proto, "ZonedDateTime")
    jstMethod(realm, proto, "startOfDay", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let z = realm.tZoned(try realm.tThis(args, .zonedDateTime, "startOfDay"))
        let ns = try realm.tStartOfDay(z.tz, realm.tDateTimeFor(z.tz, z.ns).date)
        return try realm.tCreateZoned(ns, z.tz, z.cal)
    }
    jstMethod(realm, proto, "getTimeZoneTransition", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let z = realm.tZoned(try realm.tThis(args, .zonedDateTime, "getTimeZoneTransition"))
        let p = try realm.tParamObject(args[0], "direction")
        guard let dir = try realm.tStringOption(p, "direction", ["next", "previous"]) else { throw realm.tRange("direction is required") }
        let zone = realm.tZone(z.tz)
        if zone.isOffset { return .null }
        guard let t = zone.transition(z.ns, next: dir == "next") else { return .null }
        return try realm.tCreateZoned(t, z.tz, z.cal)
    }
    jstMethod(realm, proto, "toInstant", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.tCreateInstant(realm.tEpochNs(try realm.tThis(args, .zonedDateTime, "toInstant")))
    }
    jstMethod(realm, proto, "toPlainDate", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .zonedDateTime, "toPlainDate")
        return try realm.tCreateDate(local(realm, o).date, realm.tCalendarOf(o))
    }
    jstMethod(realm, proto, "toPlainTime", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.tCreateTime(local(realm, try realm.tThis(args, .zonedDateTime, "toPlainTime")).time)
    }
    jstMethod(realm, proto, "toPlainDateTime", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try realm.tThis(args, .zonedDateTime, "toPlainDateTime")
        return try realm.tCreateDateTime(local(realm, o), realm.tCalendarOf(o))
    }
}
