// Temporal (JS_ROADMAP T11): the Temporal namespace, Temporal.Now,
// Date.prototype.toTemporalInstant, and the installation helpers shared by
// the per-type files. jsInstallTemporal is the one line in
// JSRealm.installBuiltins().

/// A prototype with its @@toStringTag, registered as the type's intrinsic.
func jstMakePrototype(_ realm: JSRealm, _ t: JSTType) -> JSValue {
    let heap = realm.heap
    let p = heap.newObject(proto: realm.objectPrototype)
    realm.setIntrinsic(t.prototype, p)
    let tag = heap.newString("Temporal." + t.name)
    let r = heap.root(tag)
    _ = heap.defineOwnProperty(p, .symbol(heap.symbolsWellKnown.toStringTag.handle), .data(tag, [.configurable]))
    heap.popRoots(to: r.slot)
    return p
}

/// A constructor stored as Temporal[name] (not a global).
@discardableResult
func jstMakeConstructor(_ realm: JSRealm, _ temporal: JSValue, _ name: String, length: Int, _ proto: JSValue,
                        _ fn: @escaping JSNativeFunction) -> JSValue {
    let heap = realm.heap
    let f = realm.newNativeFunction(realm.registerNative(name, length: length, b2Rooted(fn)), constructor: true)
    let r = heap.root(f)
    _ = heap.defineOwnProperty(f, heap.names.prototype, .data(proto, []))
    _ = heap.defineOwnProperty(proto, heap.names.constructor, .data(f, [.writable, .configurable]))
    realm.defineValue(temporal, name, f)
    heap.popRoots(to: r.slot)
    return f
}

func jstMethod(_ realm: JSRealm, _ obj: JSValue, _ name: String, _ length: Int, _ fn: @escaping JSNativeFunction) {
    realm.defineMethod(obj, name, length: length, b2Rooted(fn))
}

func jstValueOf(_ realm: JSRealm, _ proto: JSValue, _ name: String) {
    realm.defineMethod(proto, "valueOf", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        throw realm.throwTypeError("Temporal." + name + " cannot be converted to a primitive; use compare() or toString()")
    }
}

/// ToSecondsStringPrecisionRecord.
func jstPrecision(_ smallest: JSTUnitValue, _ digits: Int) -> (precision: Int, unit: JSTUnit, increment: Int) {
    switch smallest {
    case .unit(.minute): return (jstPrecisionMinute, .minute, 1)
    case .unit(.second): return (0, .second, 1)
    case .unit(.millisecond): return (3, .millisecond, 1)
    case .unit(.microsecond): return (6, .microsecond, 1)
    case .unit(.nanosecond): return (9, .nanosecond, 1)
    default: break
    }
    if digits == jstPrecisionAuto { return (jstPrecisionAuto, .nanosecond, 1) }
    if digits == 0 { return (0, .second, 1) }
    var pow = 1
    if digits <= 3 {
        for _ in 0..<(3 - digits) { pow *= 10 }
        return (digits, .millisecond, pow)
    }
    if digits <= 6 {
        for _ in 0..<(6 - digits) { pow *= 10 }
        return (digits, .microsecond, pow)
    }
    for _ in 0..<(9 - digits) { pow *= 10 }
    return (digits, .nanosecond, pow)
}

/// FormatCalendarAnnotation.
func jstCalendarAnnotation(_ id: String, _ show: JSTShowCalendar) -> String {
    if show == .never { return "" }
    if show == .auto && id == "iso8601" { return "" }
    return "[" + (show == .critical ? "!" : "") + "u-ca=" + id + "]"
}

/// ISODateTimeToString.
func jstDateTimeString(_ dt: JSTDateTime, _ cal: String, _ precision: Int, _ show: JSTShowCalendar) -> String {
    let t = dt.time
    return jstPadYear(dt.date.year) + "-" + jstPad(dt.date.month, 2) + "-" + jstPad(dt.date.day, 2) + "T" +
        jstFormatTime(t.hour, t.minute, t.second, t.subSecondNs, precision) + jstCalendarAnnotation(cal, show)
}

/// TemporalDateToString.
func jstDateString(_ d: JSTDate, _ cal: String, _ show: JSTShowCalendar) -> String {
    jstPadYear(d.year) + "-" + jstPad(d.month, 2) + "-" + jstPad(d.day, 2) + jstCalendarAnnotation(cal, show)
}

extension JSRealm {
    /// SystemDateTime.
    func tSystemDateTime(_ tzLike: JSValue) throws(JSThrow) -> JSTDateTime {
        let tz = tzLike.isUndefined ? tSystemTimeZone() : try tToTimeZone(tzLike)
        return tDateTimeFor(tz, tNowNs())
    }
}

func jsInstallTemporal(_ realm: JSRealm) {
    let heap = realm.heap
    let temporal = heap.newObject(proto: realm.objectPrototype)
    let rt = heap.root(temporal)
    let tagKey = JSPropertyKey.symbol(heap.symbolsWellKnown.toStringTag.handle)
    let tag = heap.newString("Temporal")
    _ = heap.root(tag)
    _ = heap.defineOwnProperty(temporal, tagKey, .data(tag, [.configurable]))
    realm.defineGlobal("Temporal", temporal)

    jstInstallInstant(realm, temporal)
    jstInstallZonedDateTime(realm, temporal)
    jstInstallPlainDateTime(realm, temporal)
    jstInstallPlainDate(realm, temporal)
    jstInstallPlainTime(realm, temporal)
    jstInstallPlainYearMonth(realm, temporal)
    jstInstallPlainMonthDay(realm, temporal)
    jstInstallDuration(realm, temporal)

    // Temporal.Now
    let now = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(now)
    let nowTag = heap.newString("Temporal.Now")
    _ = heap.root(nowTag)
    _ = heap.defineOwnProperty(now, tagKey, .data(nowTag, [.configurable]))
    realm.defineValue(temporal, "Now", now)
    jstMethod(realm, now, "timeZoneId", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        realm.tStr(realm.tSystemTimeZone())
    }
    jstMethod(realm, now, "instant", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.tCreateInstant(realm.tNowNs())
    }
    jstMethod(realm, now, "plainDateTimeISO", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.tCreateDateTime(try realm.tSystemDateTime(args[0]), "iso8601")
    }
    jstMethod(realm, now, "zonedDateTimeISO", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let tz = args[0].isUndefined ? realm.tSystemTimeZone() : try realm.tToTimeZone(args[0])
        return try realm.tCreateZoned(realm.tNowNs(), tz, "iso8601")
    }
    jstMethod(realm, now, "plainDateISO", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.tCreateDate(try realm.tSystemDateTime(args[0]).date, "iso8601")
    }
    jstMethod(realm, now, "plainTimeISO", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try realm.tCreateTime(try realm.tSystemDateTime(args[0]).time)
    }

    // Date.prototype.toTemporalInstant
    jstMethod(realm, realm.intrinsic(.datePrototype), "toTemporalInstant", 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let t = try realm.b2ThisTime(args.this)
        if !t.isFinite { throw realm.tRange("Invalid time value") }
        return try realm.tCreateInstant((JSTI128.exact(t) ?? .zero) * 1_000_000)
    }
    heap.popRoots(to: rt.slot)
}
