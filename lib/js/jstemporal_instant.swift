// Temporal (JS_ROADMAP T11): Temporal.Instant (proposal section 8).

extension JSRealm {
    /// ToTemporalInstant: the epoch nanoseconds.
    func tToInstant(_ itemIn: JSValue) throws(JSThrow) -> JSTI128 {
        var item = itemIn
        if item.isObject {
            if tIs(item, .instant) || tIs(item, .zonedDateTime) { return tEpochNs(item) }
            item = tRoot(try toPrimitive(item, hint: .string))
        }
        guard item.isString else { throw tType("instant must be a string or a Temporal object") }
        guard let b = tBytes(item), let p = jstParseISODateTime(b, [.instant]) else { throw tRange("invalid instant string") }
        var off = 0
        if !p.z, let o = p.offset { off = jstParseOffset(o) ?? 0 }
        let dt = JSTDateTime(date: JSTDate(year: p.year ?? 0, month: p.month, day: p.day), time: p.time ?? .midnight)
        let bal = jstBalanceDateTime(dt, addingNs: JSTI128(-off))
        guard jstCheckISODaysRange(bal.date) else { throw tRange("instant outside the representable range") }
        let ns = jstUTCEpochNs(bal)
        guard jstIsValidEpochNs(ns) else { throw tRange("instant outside the representable range") }
        return ns
    }

    /// TemporalInstantToString.
    func tInstantString(_ ns: JSTI128, _ tz: String?, _ precision: Int) -> String {
        let out = tz ?? "UTC"
        let dt = tDateTimeFor(out, ns)
        let s = jstDateTimeString(dt, "iso8601", precision, .never)
        guard let z = tz else { return s + "Z" }
        return s + jstFormatOffsetRounded(tOffsetNs(z, ns))
    }

    /// The common part of round() for Instant and friends: (increment, unit, mode).
    func tRoundOptions(_ roundTo: JSValue, allowDay: Bool) throws(JSThrow) -> (Int, JSTUnit, JSTRoundingMode) {
        let inc = try tRoundingIncrement(roundTo)
        let mode = try tRoundingMode(roundTo, .halfExpand)
        let sv = try tUnitOption(roundTo, "smallestUnit", required: true)
        try tValidateUnit(sv, 1, allowDay ? [.unit(.day)] : [])
        guard case .unit(let u) = sv else { throw tRange("smallestUnit is required") }
        return (inc, u, mode)
    }
}

func jstInstallInstant(_ realm: JSRealm, _ temporal: JSValue) {
    let proto = jstMakePrototype(realm, .instant)
    let ctor = jstMakeConstructor(realm, temporal, "Instant", length: 1, proto) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.tType("Temporal.Instant must be called with new") }
        let b = realm.tRoot(try realm.toBigInt(args[0]))
        guard let ns = realm.tFromBigInt(b), jstIsValidEpochNs(ns) else { throw realm.tRange("epochNanoseconds out of range") }
        return try realm.tCreateInstant(ns, newTarget: args.newTarget)
    }
    jstMethod(realm, ctor, "from", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.tCreateInstant(try realm.tToInstant(args[0]))
    }
    jstMethod(realm, ctor, "fromEpochMilliseconds", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let n = try realm.toNumber(args[0])
        if !n.isFinite || n != n.rounded(.towardZero) { throw realm.tRange("epochMilliseconds must be an integer") }
        guard let ms = JSTI128.exact(n) else { throw realm.tRange("epochMilliseconds out of range") }
        let ns = ms * 1_000_000
        guard Swift.abs(n) < 1e17, jstIsValidEpochNs(ns) else { throw realm.tRange("epochMilliseconds out of range") }
        return try realm.tCreateInstant(ns)
    }
    jstMethod(realm, ctor, "fromEpochNanoseconds", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let b = realm.tRoot(try realm.toBigInt(args[0]))
        guard let ns = realm.tFromBigInt(b), jstIsValidEpochNs(ns) else { throw realm.tRange("epochNanoseconds out of range") }
        return try realm.tCreateInstant(ns)
    }
    jstMethod(realm, ctor, "compare", 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let a = try realm.tToInstant(args[0])
        let b = try realm.tToInstant(args[1])
        return .number(b < a ? 1 : (a < b ? -1 : 0))
    }
    realm.defineGetter(proto, "epochMilliseconds") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let ns = realm.tEpochNs(try realm.tThis(args, .instant, "epochMilliseconds"))
        return .number(ns.floorDivMod(JSTI128(1_000_000)).0.double)
    }
    realm.defineGetter(proto, "epochNanoseconds") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.tBigInt(realm.tEpochNs(try realm.tThis(args, .instant, "epochNanoseconds")))
    }
    for (name, sub) in [("add", false), ("subtract", true)] {
        jstMethod(realm, proto, name, 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let ns = realm.tEpochNs(try realm.tThis(args, .instant, name))
            var d = try realm.tToDuration(args[0])
            if sub { d = d.negated }
            if d.defaultLargestUnit.isDate { throw realm.tRange("cannot add date units to an Instant") }
            return try realm.tCreateInstant(try realm.tAddInstant(ns, d.idur24.time))
        }
    }
    for (name, since) in [("until", false), ("since", true)] {
        jstMethod(realm, proto, name, 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let ns = realm.tEpochNs(try realm.tThis(args, .instant, name))
            let other = try realm.tToInstant(args[0])
            let opts = try realm.tOptions(args[1])
            let s = try realm.tDifferenceSettings(since: since, opts, group: 1, disallowed: [], fallbackSmallest: .nanosecond, defaultLargest: .second)
            let d = try realm.tDiffInstant(ns, other, s.increment, s.smallest, s.mode)
            var r = try realm.tDurationFromInternal(d, s.largest)
            if since { r = r.negated }
            return try realm.tCreateDuration(r)
        }
    }
    jstMethod(realm, proto, "round", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let ns = realm.tEpochNs(try realm.tThis(args, .instant, "round"))
        let roundTo = try realm.tParamObject(args[0], "smallestUnit")
        let (inc, unit, mode) = try realm.tRoundOptions(roundTo, allowDay: false)
        let maximum = 86_400_000_000_000 / unit.nanoseconds
        try realm.tValidateIncrement(inc, maximum, inclusive: true)
        let r = jstRoundToIncrementAsIfPositive(ns, JSTI128(unit.nanoseconds) * inc, mode)
        return try realm.tCreateInstant(r)
    }
    jstMethod(realm, proto, "equals", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let ns = realm.tEpochNs(try realm.tThis(args, .instant, "equals"))
        return .bool(try realm.tToInstant(args[0]) == ns)
    }
    jstMethod(realm, proto, "toString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let ns = realm.tEpochNs(try realm.tThis(args, .instant, "toString"))
        let opts = try realm.tOptions(args[0])
        let digits = try realm.tFractionalDigits(opts)
        let mode = try realm.tRoundingMode(opts, .trunc)
        let sv = try realm.tUnitOption(opts, "smallestUnit")
        let tzv = try realm.tGet(opts, "timeZone")
        try realm.tValidateUnit(sv, 1)
        if sv == .unit(.hour) { throw realm.tRange("smallestUnit must not be hour") }
        var tz: String? = nil
        if !tzv.isUndefined { tz = try realm.tToTimeZone(tzv) }
        let p = jstPrecision(sv, digits)
        let r = jstRoundToIncrementAsIfPositive(ns, JSTI128(p.unit.nanoseconds) * p.increment, mode)
        return realm.tStr(realm.tInstantString(r, tz, p.precision))
    }
    for name in ["toJSON"] {
        jstMethod(realm, proto, name, 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let ns = realm.tEpochNs(try realm.tThis(args, .instant, name))
            return realm.tStr(realm.tInstantString(ns, nil, jstPrecisionAuto))
        }
    }
    // T12 Intl part 2a: formatted by Intl.DateTimeFormat (jsintl_dtf.swift).
    jstMethod(realm, proto, "toLocaleString", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.intlTemporalToLocaleString(try realm.tThis(args, .instant, "toLocaleString"), args[0], args[1])
    }
    jstValueOf(realm, proto, "Instant")
    jstMethod(realm, proto, "toZonedDateTimeISO", 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let ns = realm.tEpochNs(try realm.tThis(args, .instant, "toZonedDateTimeISO"))
        let tz = try realm.tToTimeZone(args[0])
        return try realm.tCreateZoned(ns, tz, "iso8601")
    }
}
