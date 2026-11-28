// Temporal (JS_ROADMAP T11): object layout, branding, and the shared
// abstract operations that touch the heap (option bags, property bags,
// conversions).
//
// Every Temporal object is kind .temporal with internalInt = its JSTType
// and number/string slots:
//   Instant        [epochSeconds, nanosecondInSecond]
//   ZonedDateTime  [epochSeconds, nanosecondInSecond, timeZoneId, calendar]
//   PlainDateTime  [year, month, day, hour, minute, second, ms, us, ns, calendar]
//   PlainDate / PlainYearMonth / PlainMonthDay   [year, month, day, calendar]
//   PlainTime      [hour, minute, second, ms, us, ns]
//   Duration       the ten fields
// Epoch nanoseconds are split as floor(ns / 1e9) and the remainder, both
// exact Numbers. Computation happens on Swift values (jstemporal_math.swift);
// objects are made only for results, so the heap holds no partial state.
//
// GC: natives are wrapped in b2Rooted; every value read from a property
// (tGet) or produced by a conversion is rooted until the native returns.

final class JSTemporalState {
    var keys: [String: JSPropertyKey] = [:]
}

enum JSTType: Int64 {
    case instant = 1, zonedDateTime, plainDateTime, plainDate, plainTime, plainYearMonth, plainMonthDay, duration

    var name: String {
        switch self {
        case .instant: return "Instant"
        case .zonedDateTime: return "ZonedDateTime"
        case .plainDateTime: return "PlainDateTime"
        case .plainDate: return "PlainDate"
        case .plainTime: return "PlainTime"
        case .plainYearMonth: return "PlainYearMonth"
        case .plainMonthDay: return "PlainMonthDay"
        case .duration: return "Duration"
        }
    }
    var prototype: JSIntrinsic {
        switch self {
        case .instant: return .temporalInstantPrototype
        case .zonedDateTime: return .temporalZonedDateTimePrototype
        case .plainDateTime: return .temporalPlainDateTimePrototype
        case .plainDate: return .temporalPlainDatePrototype
        case .plainTime: return .temporalPlainTimePrototype
        case .plainYearMonth: return .temporalPlainYearMonthPrototype
        case .plainMonthDay: return .temporalPlainMonthDayPrototype
        case .duration: return .temporalDurationPrototype
        }
    }
}

struct JSTZoned {
    var ns: JSTI128
    var tz: String
    var cal: String
}

enum JSTDisambiguation { case compatible, earlier, later, reject }
enum JSTOffsetOption { case prefer, use, ignore, reject }
enum JSTShowCalendar { case auto, always, never, critical }
enum JSTUnitValue: Equatable { case unset, auto, unit(JSTUnit) }

/// A Calendar Fields Record (Table 19); nil = unset.
struct JSTFields {
    var year: Double? = nil
    var month: Double? = nil
    var monthCode: String? = nil
    var day: Double? = nil
    var hour: Double? = nil, minute: Double? = nil, second: Double? = nil
    var millisecond: Double? = nil, microsecond: Double? = nil, nanosecond: Double? = nil
    var offset: String? = nil
    var timeZone: String? = nil
    // T12 Intl part 2a: era fields (calendars with eras: gregory).
    var era: String? = nil
    var eraYear: Double? = nil
    var eras = false
}

/// Whether a calendar has era and eraYear fields (CalendarSupportsEra).
func jstCalendarHasEras(_ cal: String) -> Bool { cal == "gregory" }

/// An integral double as an Int, clamped far outside every valid range.
/// Years keep their value modulo 400 so leap-year rules still hold.
func jstInt(_ d: Double) -> Int {
    if d.magnitude < 4.0e18 { return Int(d) }
    return d < 0 ? -4_000_000_000_000_000_000 : 4_000_000_000_000_000_000
}
func jstYearInt(_ d: Double) -> Int {
    if d.magnitude < 4.0e18 { return Int(d) }
    let r = Int(d.truncatingRemainder(dividingBy: 400))
    return d < 0 ? -4_000_000_000_000_000_000 + r : 4_000_000_000_000_000_000 + r
}

extension JSRealm {
    // MARK: Keys, strings, roots

    func tk(_ s: String) -> JSPropertyKey {
        if let k = temporal.keys[s] { return k }
        let k = JSPropertyKey.atom(heap.pinAtom(heap.newString(s)).handle)
        temporal.keys[s] = k
        return k
    }

    @discardableResult
    func tRoot(_ v: JSValue) -> JSValue {
        _ = heap.root(v)
        return v
    }

    /// Get(o, name), rooted.
    func tGet(_ o: JSValue, _ name: String) throws(JSThrow) -> JSValue {
        tRoot(try getV(o, tk(name)))
    }

    func tStr(_ s: String) -> JSValue { tRoot(heap.newString(s)) }

    /// ASCII bytes of a string value (nil if any unit is not ASCII).
    func tBytes(_ v: JSValue) -> [UInt8]? { jstASCII(heap.stringUnits(v)) }

    func tRange(_ m: String) -> JSThrow { throwRangeError(m) }
    func tType(_ m: String) -> JSThrow { throwTypeError(m) }

    // MARK: Branding and slots

    func tIs(_ v: JSValue, _ t: JSTType) -> Bool {
        v.isObject && heap.kind(v) == .temporal && heap.internalInt(v) == t.rawValue
    }
    func tTypeOf(_ v: JSValue) -> JSTType? {
        guard v.isObject, heap.kind(v) == .temporal else { return nil }
        return JSTType(rawValue: heap.internalInt(v))
    }

    func tThis(_ args: JSArgs, _ t: JSTType, _ method: String) throws(JSThrow) -> JSValue {
        let v = args.this
        guard tIs(v, t) else {
            throw throwTypeError("Temporal." + t.name + ".prototype." + method + " called on an incompatible receiver")
        }
        return v
    }

    func tNum(_ o: JSValue, _ i: Int) -> Int { Int(heap.slot(o, i).numberValue) }

    func tEpochNs(_ o: JSValue) -> JSTI128 {
        let s = heap.slot(o, 0).numberValue, n = heap.slot(o, 1).numberValue
        return JSTI128(Int(s)) * 1_000_000_000 + JSTI128(Int(n))
    }
    func tZoned(_ o: JSValue) -> JSTZoned {
        JSTZoned(ns: tEpochNs(o), tz: heap.swiftString(heap.slot(o, 2)), cal: heap.swiftString(heap.slot(o, 3)))
    }
    func tDateTimeOf(_ o: JSValue) -> JSTDateTime {
        JSTDateTime(date: JSTDate(year: tNum(o, 0), month: tNum(o, 1), day: tNum(o, 2)),
                    time: JSTTime(hour: tNum(o, 3), minute: tNum(o, 4), second: tNum(o, 5),
                                  millisecond: tNum(o, 6), microsecond: tNum(o, 7), nanosecond: tNum(o, 8)))
    }
    func tDateOf(_ o: JSValue) -> JSTDate { JSTDate(year: tNum(o, 0), month: tNum(o, 1), day: tNum(o, 2)) }
    func tTimeOf(_ o: JSValue) -> JSTTime {
        JSTTime(hour: tNum(o, 0), minute: tNum(o, 1), second: tNum(o, 2), millisecond: tNum(o, 3),
                microsecond: tNum(o, 4), nanosecond: tNum(o, 5))
    }
    func tDurationOf(_ o: JSValue) -> JSTDuration {
        var f: [Double] = []
        for i in 0..<10 { f.append(heap.slot(o, i).numberValue) }
        return JSTDuration(f)
    }
    /// The [[Calendar]] of a dated Temporal object.
    func tCalendarOf(_ o: JSValue) -> String {
        switch tTypeOf(o) {
        case .zonedDateTime: return heap.swiftString(heap.slot(o, 3))
        case .plainDateTime: return heap.swiftString(heap.slot(o, 9))
        case .plainDate, .plainYearMonth, .plainMonthDay: return heap.swiftString(heap.slot(o, 3))
        default: return "iso8601"
        }
    }

    // MARK: Creation

    func tNew(_ t: JSTType, _ slots: [JSValue], newTarget: JSValue) throws(JSThrow) -> JSValue {
        let rd = heap.rootDepth
        defer { heap.popRoots(to: rd) }
        for s in slots { _ = heap.root(s) }
        let proto = try prototype(forNewTarget: newTarget, default: t.prototype)
        _ = heap.root(proto)
        let o = heap.newObject(proto: proto, kind: .temporal)
        heap.setInternalInt(o, t.rawValue)
        heap.setSlots(o, slots)
        return o
    }

    func tNsSlots(_ ns: JSTI128) -> [JSValue] {
        let (q, r) = ns.floorDivMod(1_000_000_000)
        return [.number(q.double), .number(r)]
    }

    func tCreateInstant(_ ns: JSTI128, newTarget: JSValue = .undefined) throws(JSThrow) -> JSValue {
        try tNew(.instant, tNsSlots(ns), newTarget: newTarget)
    }
    func tCreateZoned(_ ns: JSTI128, _ tz: String, _ cal: String, newTarget: JSValue = .undefined) throws(JSThrow) -> JSValue {
        let a = tStr(tz), b = tStr(cal)
        return try tNew(.zonedDateTime, tNsSlots(ns) + [a, b], newTarget: newTarget)
    }
    func tCreateDateTime(_ dt: JSTDateTime, _ cal: String, newTarget: JSValue = .undefined) throws(JSThrow) -> JSValue {
        guard jstISODateTimeWithinLimits(dt) else { throw tRange("date-time outside the representable range") }
        let t = dt.time
        let c = tStr(cal)
        return try tNew(.plainDateTime, [.number(dt.date.year), .number(dt.date.month), .number(dt.date.day),
                                         .number(t.hour), .number(t.minute), .number(t.second),
                                         .number(t.millisecond), .number(t.microsecond), .number(t.nanosecond), c],
                        newTarget: newTarget)
    }
    func tCreateDate(_ d: JSTDate, _ cal: String, newTarget: JSValue = .undefined) throws(JSThrow) -> JSValue {
        guard jstISODateWithinLimits(d) else { throw tRange("date outside the representable range") }
        let c = tStr(cal)
        return try tNew(.plainDate, [.number(d.year), .number(d.month), .number(d.day), c], newTarget: newTarget)
    }
    func tCreateTime(_ t: JSTTime, newTarget: JSValue = .undefined) throws(JSThrow) -> JSValue {
        try tNew(.plainTime, [.number(t.hour), .number(t.minute), .number(t.second),
                              .number(t.millisecond), .number(t.microsecond), .number(t.nanosecond)], newTarget: newTarget)
    }
    func tCreateYearMonth(_ d: JSTDate, _ cal: String, newTarget: JSValue = .undefined) throws(JSThrow) -> JSValue {
        guard jstISOYearMonthWithinLimits(d.year, d.month) else { throw tRange("year-month outside the representable range") }
        let c = tStr(cal)
        return try tNew(.plainYearMonth, [.number(d.year), .number(d.month), .number(d.day), c], newTarget: newTarget)
    }
    func tCreateMonthDay(_ d: JSTDate, _ cal: String, newTarget: JSValue = .undefined) throws(JSThrow) -> JSValue {
        guard jstISODateWithinLimits(d) else { throw tRange("month-day outside the representable range") }
        let c = tStr(cal)
        return try tNew(.plainMonthDay, [.number(d.year), .number(d.month), .number(d.day), c], newTarget: newTarget)
    }
    /// CreateTemporalDuration (validates).
    func tCreateDuration(_ f: [Double], newTarget: JSValue = .undefined) throws(JSThrow) -> JSValue {
        guard jstIsValidDuration(f) else { throw tRange("invalid duration") }
        return try tNew(.duration, f.map { JSValue.number($0 == 0 ? 0 : $0) }, newTarget: newTarget)
    }
    func tCreateDuration(_ d: JSTDuration) throws(JSThrow) -> JSValue { try tCreateDuration(d.fields) }

    /// TemporalDurationFromInternal.
    func tDurationFromInternal(_ d: JSTInternalDuration, _ largest: JSTUnit) throws(JSThrow) -> JSTDuration {
        let f = jstDurationFieldsFromInternal(d, largest)
        guard jstIsValidDuration(f) else { throw tRange("duration out of range") }
        return JSTDuration(f)
    }

    /// CreateDateDurationRecord.
    func tDateDuration(_ y: Double, _ m: Double, _ w: Double, _ d: Double) throws(JSThrow) -> JSTDateDuration {
        guard jstIsValidDuration([y, m, w, d, 0, 0, 0, 0, 0, 0]) else { throw tRange("date duration out of range") }
        return JSTDateDuration(years: y, months: m, weeks: w, days: d)
    }

    func tBigInt(_ ns: JSTI128) throws(JSThrow) -> JSValue {
        let m = ns.magnitude
        var limbs: [UInt32] = [UInt32(truncatingIfNeeded: m.lo), UInt32(truncatingIfNeeded: m.lo >> 32),
                               UInt32(truncatingIfNeeded: m.hi), UInt32(truncatingIfNeeded: m.hi >> 32)]
        jsBNTrim(&limbs)
        return try makeBigInt(JSBigInt(negative: ns.isNegative, mag: limbs))
    }

    /// A BigInt value as JSTI128 (nil when far outside any valid range).
    func tFromBigInt(_ v: JSValue) -> JSTI128? {
        let b = heap.bigintValue(v)
        if b.mag.count > 4 { return nil }
        var m = JSTU128.zero
        for (i, l) in b.mag.enumerated() {
            let x = UInt64(l)
            if i == 0 { m.lo |= x } else if i == 1 { m.lo |= x << 32 } else if i == 2 { m.hi |= x } else { m.hi |= x << 32 }
        }
        if m.hi >> 63 != 0 { return nil }
        return JSTI128(magnitude: m, negative: b.negative)
    }

    // MARK: Number conversions

    /// ToIntegerWithTruncation.
    func tToIntegerWithTruncation(_ v: JSValue) throws(JSThrow) -> Double {
        let n = try toNumber(v)
        if !n.isFinite { throw tRange("value must be a finite number") }
        let t = n.rounded(.towardZero)
        return t == 0 ? 0 : t
    }
    /// ToPositiveIntegerWithTruncation.
    func tToPositiveInteger(_ v: JSValue) throws(JSThrow) -> Double {
        let i = try tToIntegerWithTruncation(v)
        if i <= 0 { throw tRange("value must be positive") }
        return i
    }
    /// ToIntegerIfIntegral.
    func tToIntegerIfIntegral(_ v: JSValue) throws(JSThrow) -> Double {
        let n = try toNumber(v)
        if !n.isFinite || n != n.rounded(.towardZero) { throw tRange("value must be an integer") }
        return n == 0 ? 0 : n
    }

    // MARK: Options

    /// GetOptionsObject.
    func tOptions(_ v: JSValue) throws(JSThrow) -> JSValue {
        if v.isUndefined { return tRoot(heap.newObject(proto: .null)) }
        if v.isObject { return v }
        throw tType("options must be an object or undefined")
    }

    /// GetOption(options, property, string, values, default): nil = undefined.
    func tStringOption(_ o: JSValue, _ name: String, _ allowed: [String]) throws(JSThrow) -> String? {
        let v = try tGet(o, name)
        if v.isUndefined { return nil }
        let s = heap.swiftString(tRoot(try toStringValue(v)))
        if !allowed.isEmpty && !allowed.contains(s) { throw tRange(s + " is not a valid value for " + name) }
        return s
    }

    /// GetTemporalOverflowOption: true = constrain.
    func tOverflow(_ o: JSValue) throws(JSThrow) -> Bool {
        (try tStringOption(o, "overflow", ["constrain", "reject"]) ?? "constrain") == "constrain"
    }
    func tDisambiguation(_ o: JSValue) throws(JSThrow) -> JSTDisambiguation {
        switch try tStringOption(o, "disambiguation", ["compatible", "earlier", "later", "reject"]) {
        case "earlier": return .earlier
        case "later": return .later
        case "reject": return .reject
        default: return .compatible
        }
    }
    func tOffsetOption(_ o: JSValue, _ fallback: JSTOffsetOption) throws(JSThrow) -> JSTOffsetOption {
        switch try tStringOption(o, "offset", ["prefer", "use", "ignore", "reject"]) {
        case "prefer": return .prefer
        case "use": return .use
        case "ignore": return .ignore
        case "reject": return .reject
        default: return fallback
        }
    }
    func tShowCalendar(_ o: JSValue) throws(JSThrow) -> JSTShowCalendar {
        switch try tStringOption(o, "calendarName", ["auto", "always", "never", "critical"]) {
        case "always": return .always
        case "never": return .never
        case "critical": return .critical
        default: return .auto
        }
    }
    /// GetTemporalShowTimeZoneNameOption: 0 auto, 1 never, 2 critical.
    func tShowTimeZone(_ o: JSValue) throws(JSThrow) -> Int {
        switch try tStringOption(o, "timeZoneName", ["auto", "never", "critical"]) {
        case "never": return 1
        case "critical": return 2
        default: return 0
        }
    }
    /// GetTemporalShowOffsetOption: true = auto.
    func tShowOffset(_ o: JSValue) throws(JSThrow) -> Bool {
        (try tStringOption(o, "offset", ["auto", "never"]) ?? "auto") == "auto"
    }
    func tRoundingMode(_ o: JSValue, _ fallback: JSTRoundingMode) throws(JSThrow) -> JSTRoundingMode {
        let names = ["ceil", "floor", "expand", "trunc", "halfCeil", "halfFloor", "halfExpand", "halfTrunc", "halfEven"]
        guard let s = try tStringOption(o, "roundingMode", names) else { return fallback }
        switch s {
        case "ceil": return .ceil
        case "floor": return .floor
        case "expand": return .expand
        case "trunc": return .trunc
        case "halfCeil": return .halfCeil
        case "halfFloor": return .halfFloor
        case "halfExpand": return .halfExpand
        case "halfTrunc": return .halfTrunc
        default: return .halfEven
        }
    }
    /// GetRoundingIncrementOption.
    func tRoundingIncrement(_ o: JSValue) throws(JSThrow) -> Int {
        let v = try tGet(o, "roundingIncrement")
        if v.isUndefined { return 1 }
        let i = try tToIntegerWithTruncation(v)
        if i < 1 || i > 1e9 { throw tRange("roundingIncrement out of range") }
        return Int(i)
    }
    /// GetTemporalFractionalSecondDigitsOption: -1 = auto.
    func tFractionalDigits(_ o: JSValue) throws(JSThrow) -> Int {
        let v = try tGet(o, "fractionalSecondDigits")
        if v.isUndefined { return jstPrecisionAuto }
        if !v.isNumber {
            let s = heap.swiftString(tRoot(try toStringValue(v)))
            if s != "auto" { throw tRange("fractionalSecondDigits must be auto or 0-9") }
            return jstPrecisionAuto
        }
        let n = v.numberValue
        if !n.isFinite { throw tRange("fractionalSecondDigits must be finite") }
        let d = n.rounded(.down)
        if d < 0 || d > 9 { throw tRange("fractionalSecondDigits out of range") }
        return Int(d)
    }
    /// GetTemporalUnitValuedOption.
    func tUnitOption(_ o: JSValue, _ key: String, required: Bool = false) throws(JSThrow) -> JSTUnitValue {
        let allowed = ["year", "month", "week", "day", "hour", "minute", "second", "millisecond", "microsecond", "nanosecond",
                       "years", "months", "weeks", "days", "hours", "minutes", "seconds", "milliseconds", "microseconds",
                       "nanoseconds", "auto"]
        guard let s = try tStringOption(o, key, allowed) else {
            if required { throw tRange(key + " is required") }
            return .unset
        }
        if s == "auto" { return .auto }
        var b = Array(s.utf8)
        if b.last == 115 { b.removeLast() }
        let sing = String(decoding: b, as: UTF8.self)
        for u in 0...9 where JSTUnit(rawValue: u)!.singular == sing { return .unit(JSTUnit(rawValue: u)!) }
        return .unset
    }
    /// ValidateTemporalUnitValue: group 0 date, 1 time, 2 datetime.
    func tValidateUnit(_ v: JSTUnitValue, _ group: Int, _ extra: [JSTUnitValue] = []) throws(JSThrow) {
        if v == .unset { return }
        if extra.contains(v) { return }
        guard case .unit(let u) = v else { throw tRange("auto is not allowed here") }
        if u.isDate && (group == 0 || group == 2) { return }
        if !u.isDate && (group == 1 || group == 2) { return }
        throw tRange(u.singular + " is not allowed here")
    }
    /// ValidateTemporalRoundingIncrement.
    func tValidateIncrement(_ inc: Int, _ dividend: Int, inclusive: Bool) throws(JSThrow) {
        let maximum = inclusive ? dividend : dividend - 1
        if inc > maximum { throw tRange("roundingIncrement out of range") }
        if dividend % inc != 0 { throw tRange("roundingIncrement must divide evenly") }
    }

    struct JSTDiffSettings {
        var smallest: JSTUnit
        var largest: JSTUnit
        var mode: JSTRoundingMode
        var increment: Int
    }

    /// GetDifferenceSettings.
    func tDifferenceSettings(since: Bool, _ o: JSValue, group: Int, disallowed: [JSTUnit],
                             fallbackSmallest: JSTUnit, defaultLargest: JSTUnit) throws(JSThrow) -> JSTDiffSettings {
        var largestV = try tUnitOption(o, "largestUnit")
        let inc = try tRoundingIncrement(o)
        var mode = try tRoundingMode(o, .trunc)
        let smallestV = try tUnitOption(o, "smallestUnit")
        try tValidateUnit(largestV, group, [.auto])
        if largestV == .unset { largestV = .auto }
        if case .unit(let u) = largestV, disallowed.contains(u) { throw tRange(u.singular + " is not allowed") }
        try tValidateUnit(smallestV, group)
        var smallest = fallbackSmallest
        if case .unit(let u) = smallestV { smallest = u }
        if disallowed.contains(smallest) { throw tRange(smallest.singular + " is not allowed") }
        let dflt = JSTUnit.larger(defaultLargest, smallest)
        var largest = dflt
        if case .unit(let u) = largestV { largest = u }
        if JSTUnit.larger(largest, smallest) != largest { throw tRange("largestUnit must be larger than smallestUnit") }
        if let m = smallest.maximumIncrement { try tValidateIncrement(inc, m, inclusive: false) }
        if since { mode = mode.negated }
        return JSTDiffSettings(smallest: smallest, largest: largest, mode: mode, increment: inc)
    }

    // MARK: Calendars and time zones

    /// CanonicalizeCalendar: iso8601 and (T12 Intl part 2a) gregory, which
    /// is ISO arithmetic with the eras ce and bce. Other calendars are out
    /// of scope (JS_ROADMAP T12).
    func tCanonicalizeCalendar(_ id: [UInt8]) throws(JSThrow) -> String {
        let l = jstLower(id)
        if l == Array("iso8601".utf8) { return "iso8601" }
        if l == Array("gregory".utf8) { return "gregory" }
        throw tRange("unknown calendar " + String(decoding: id, as: UTF8.self))
    }

    /// ToTemporalCalendarIdentifier.
    func tToCalendar(_ v: JSValue) throws(JSThrow) -> String {
        if let t = tTypeOf(v), t != .instant && t != .plainTime && t != .duration { return tCalendarOf(v) }
        guard v.isString else { throw tType("calendar must be a string") }
        guard let b = tBytes(v), let id = jstParseCalendarString(b) else { throw tRange("invalid calendar") }
        return try tCanonicalizeCalendar(id)
    }

    /// GetTemporalCalendarIdentifierWithISODefault.
    func tCalendarWithDefault(_ item: JSValue) throws(JSThrow) -> String {
        if let t = tTypeOf(item), t != .instant && t != .plainTime && t != .duration { return tCalendarOf(item) }
        let c = try tGet(item, "calendar")
        if c.isUndefined { return "iso8601" }
        return try tToCalendar(c)
    }

    /// ToTemporalTimeZoneIdentifier.
    func tToTimeZone(_ v: JSValue) throws(JSThrow) -> String {
        if tIs(v, .zonedDateTime) { return heap.swiftString(heap.slot(v, 2)) }
        guard v.isString else { throw tType("time zone must be a string") }
        guard let b = tBytes(v), let p = jstParseTimeZoneString(b) else { throw tRange("invalid time zone") }
        guard let id = jstTimeZoneIdentifier(p, intlData) else { throw tRange("unknown time zone " + heap.swiftString(v)) }
        return id
    }

    /// SystemTimeZoneIdentifier.
    func tSystemTimeZone() -> String {
        if let n = dateZone.named { return n.id }
        if dateZone.transitions.isEmpty {
            if dateZone.baseOffsetMinutes == 0 { return "UTC" }
            return jstFormatOffsetMinutes(dateZone.baseOffsetMinutes)
        }
        let now = nowMs?() ?? 0
        return jstFormatOffsetMinutes(dateZone.offsetMinutes(utc: now).0)
    }

    /// SystemUTCEpochNanoseconds.
    func tNowNs() -> JSTI128 {
        let ms = (nowMs?() ?? 0).rounded(.down)
        var ns = (JSTI128.exact(ms) ?? .zero) * 1_000_000
        if ns < jstNsMinInstant { ns = jstNsMinInstant }
        if jstNsMaxInstant < ns { ns = jstNsMaxInstant }
        return ns
    }

    // MARK: Time zone operations

    func tOffsetNs(_ tz: String, _ ns: JSTI128) -> Int { tZone(tz).offsetNs(ns) }

    /// GetISODateTimeFor.
    func tDateTimeFor(_ tz: String, _ ns: JSTI128) -> JSTDateTime {
        jstDateTimeFromEpochNs(ns + JSTI128(tOffsetNs(tz, ns)))
    }

    /// GetPossibleEpochNanoseconds.
    func tPossibleEpochNs(_ tz: String, _ dt: JSTDateTime) throws(JSThrow) -> [JSTI128] {
        let z = tZone(tz)
        if z.isOffset {
            guard case .fixed(let o) = z.rules else { return [] }
            let bal = jstBalanceDateTime(dt, addingNs: JSTI128(-o))
            guard jstCheckISODaysRange(bal.date) else { throw tRange("date outside the representable range") }
        } else if case .data = z.rules {
            // T12: an IANA zone's wall clock at the instant limits can be a
            // day past CheckISODaysRange (LMT offsets such as -8:12:28 at
            // -271821-04-20T00:00Z). Like the reference implementation,
            // allow that day; the instant check below still applies.
            guard Swift.abs(jstEpochDays(dt.date)) <= 100_000_001, dt.date.year > -300_000, dt.date.year < 300_000 else {
                throw tRange("date outside the representable range")
            }
        } else {
            guard jstCheckISODaysRange(dt.date) else { throw tRange("date outside the representable range") }
        }
        let list = z.possibleEpochNs(dt)
        for n in list where !jstIsValidEpochNs(n) { throw tRange("instant outside the representable range") }
        return list
    }

    /// DisambiguatePossibleEpochNanoseconds.
    func tDisambiguate(_ possible: [JSTI128], _ tz: String, _ dt: JSTDateTime, _ d: JSTDisambiguation) throws(JSThrow) -> JSTI128 {
        let n = possible.count
        if n == 1 { return possible[0] }
        if n != 0 {
            switch d {
            case .earlier, .compatible: return possible[0]
            case .later: return possible[n - 1]
            case .reject: throw tRange("ambiguous wall-clock time")
            }
        }
        if d == .reject { throw tRange("wall-clock time does not exist in this time zone") }
        let local = jstUTCEpochNs(dt)
        let z = tZone(tz)
        let before = z.offsetNs(local - jstNsPerDay)
        let after = z.offsetNs(local + jstNsPerDay)
        let nanoseconds = after - before
        if d == .earlier {
            let e = jstBalanceDateTime(dt, addingNs: JSTI128(-nanoseconds))
            let p = try tPossibleEpochNs(tz, e)
            guard let f = p.first else { throw tRange("no possible instant") }
            return f
        }
        let l = jstBalanceDateTime(dt, addingNs: JSTI128(nanoseconds))
        let p = try tPossibleEpochNs(tz, l)
        guard let f = p.last else { throw tRange("no possible instant") }
        return f
    }

    /// GetEpochNanosecondsFor.
    func tEpochNsFor(_ tz: String, _ dt: JSTDateTime, _ d: JSTDisambiguation) throws(JSThrow) -> JSTI128 {
        try tDisambiguate(try tPossibleEpochNs(tz, dt), tz, dt, d)
    }

    /// GetStartOfDay.
    func tStartOfDay(_ tz: String, _ date: JSTDate) throws(JSThrow) -> JSTI128 {
        let dt = JSTDateTime(date: date, time: .midnight)
        let p = try tPossibleEpochNs(tz, dt)
        if let f = p.first { return f }
        // A transition skipped midnight: the first instant after it.
        let z = tZone(tz)
        let local = jstUTCEpochNs(dt)
        let guess = local - JSTI128(z.offsetNs(local - jstNsPerDay))
        if let t = z.transition(guess - jstNsPerDay, next: true) { return t }
        return guess
    }

    /// InterpretISODateTimeOffset. time nil = start-of-day; behaviour:
    /// 0 option, 1 exact, 2 wall.
    func tInterpretOffset(_ date: JSTDate, _ time: JSTTime?, behaviour: Int, offsetNs: Int, _ tz: String,
                          _ dis: JSTDisambiguation, _ opt: JSTOffsetOption, matchMinutes: Bool) throws(JSThrow) -> JSTI128 {
        guard let t = time else { return try tStartOfDay(tz, date) }
        let dt = JSTDateTime(date: date, time: t)
        if behaviour == 2 || (behaviour == 0 && opt == .ignore) { return try tEpochNsFor(tz, dt, dis) }
        if behaviour == 1 || (behaviour == 0 && opt == .use) {
            let bal = jstBalanceDateTime(dt, addingNs: JSTI128(-offsetNs))
            guard jstCheckISODaysRange(bal.date) else { throw tRange("date outside the representable range") }
            let ns = jstUTCEpochNs(bal)
            guard jstIsValidEpochNs(ns) else { throw tRange("instant outside the representable range") }
            return ns
        }
        guard jstCheckISODaysRange(date) else { throw tRange("date outside the representable range") }
        let utc = jstUTCEpochNs(dt)
        let possible = try tPossibleEpochNs(tz, dt)
        for c in possible {
            let co = (utc - c).clampedInt
            if co == offsetNs { return c }
            if matchMinutes {
                let r = jstRoundToIncrement(JSTI128(co), JSTI128(60_000_000_000), .halfExpand).clampedInt
                if r == offsetNs { return c }
            }
        }
        if opt == .reject { throw tRange("offset does not match the time zone") }
        return try tDisambiguate(possible, tz, dt, dis)
    }

    // MARK: Property bags

    /// ParseMonthCode + CreateMonthCode.
    func tMonthCode(_ v: JSValue) throws(JSThrow) -> String {
        let p = tRoot(try toPrimitive(v, hint: .string))
        guard p.isString else { throw tType("monthCode must be a string") }
        guard let b = tBytes(p) else { throw tRange("invalid monthCode") }
        // MonthCode ::: M00L | M0 NonZeroDigit L? | M NonZeroDigit DecimalDigit L?
        func dig(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }
        guard (b.count == 3 || b.count == 4), b[0] == 77, dig(b[1]), dig(b[2]) else { throw tRange("invalid monthCode") }
        let leap = b.count == 4
        if leap && b[3] != 76 { throw tRange("invalid monthCode") }
        let n = Int(b[1] - 48) * 10 + Int(b[2] - 48)
        if n == 0 && !leap { throw tRange("invalid monthCode") }
        return "M" + jstPad(n, 2) + (leap ? "L" : "")
    }

    /// ToOffsetString.
    func tOffsetString(_ v: JSValue) throws(JSThrow) -> String {
        let p = tRoot(try toPrimitive(v, hint: .string))
        guard p.isString else { throw tType("offset must be a string") }
        guard let b = tBytes(p), jstParseOffset(b) != nil else { throw tRange("invalid offset string") }
        return heap.swiftString(p)
    }

    /// PrepareCalendarFields for the iso8601 calendar. `names` are property
    /// names; required: nil = partial.
    func tPrepareFields(_ obj: JSValue, _ names: [String], required: [String]?, cal: String = "iso8601") throws(JSThrow) -> JSTFields {
        var r = JSTFields()
        r.eras = jstCalendarHasEras(cal)
        var any = false
        // CalendarExtraFields: era and eraYear go with year.
        let all = r.eras && names.contains("year") ? names + ["era", "eraYear"] : names
        let sorted = all.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
        for p in sorted {
            let v = try tGet(obj, p)
            if v.isUndefined {
                if let req = required {
                    if req.contains(p) { throw tType("missing required property " + p) }
                    switch p {
                    case "hour": r.hour = 0
                    case "minute": r.minute = 0
                    case "second": r.second = 0
                    case "millisecond": r.millisecond = 0
                    case "microsecond": r.microsecond = 0
                    case "nanosecond": r.nanosecond = 0
                    default: break
                    }
                }
                continue
            }
            any = true
            switch p {
            case "year": r.year = try tToIntegerWithTruncation(v)
            case "era": r.era = heap.swiftString(try toStringValue(v))
            case "eraYear": r.eraYear = try tToIntegerWithTruncation(v)
            case "month": r.month = try tToPositiveInteger(v)
            case "day": r.day = try tToPositiveInteger(v)
            case "monthCode": r.monthCode = try tMonthCode(v)
            case "hour": r.hour = try tToIntegerWithTruncation(v)
            case "minute": r.minute = try tToIntegerWithTruncation(v)
            case "second": r.second = try tToIntegerWithTruncation(v)
            case "millisecond": r.millisecond = try tToIntegerWithTruncation(v)
            case "microsecond": r.microsecond = try tToIntegerWithTruncation(v)
            case "nanosecond": r.nanosecond = try tToIntegerWithTruncation(v)
            case "offset": r.offset = try tOffsetString(v)
            case "timeZone": r.timeZone = try tToTimeZone(v)
            default: break
            }
        }
        if required == nil && !any { throw tType("no recognized properties") }
        return r
    }

    /// CalendarMergeFields (iso8601).
    func tMergeFields(_ f: JSTFields, _ add: JSTFields) -> JSTFields {
        var m = f
        if add.month != nil || add.monthCode != nil { m.month = add.month; m.monthCode = add.monthCode }
        // CalendarFieldKeysToIgnore: year, era and eraYear exclude each other.
        if (f.eras || add.eras) && (add.year != nil || add.era != nil || add.eraYear != nil) {
            m.year = add.year; m.era = add.era; m.eraYear = add.eraYear
        }
        if let v = add.year { m.year = v }
        if let v = add.day { m.day = v }
        if let v = add.hour { m.hour = v }
        if let v = add.minute { m.minute = v }
        if let v = add.second { m.second = v }
        if let v = add.millisecond { m.millisecond = v }
        if let v = add.microsecond { m.microsecond = v }
        if let v = add.nanosecond { m.nanosecond = v }
        if let v = add.offset { m.offset = v }
        if let v = add.timeZone { m.timeZone = v }
        return m
    }

    /// ISODateToFields.
    func tDateToFields(_ d: JSTDate, year: Bool = true, day: Bool = true, cal: String = "iso8601") -> JSTFields {
        var f = JSTFields()
        f.eras = jstCalendarHasEras(cal)
        f.monthCode = "M" + jstPad(d.month, 2)
        if day { f.day = Double(d.day) }
        if year { f.year = Double(d.year) }
        return f
    }

    /// CalendarResolveFields (iso8601). type: 0 date, 1 year-month, 2 month-day.
    func tResolveFields(_ f: inout JSTFields, _ type: Int) throws(JSThrow) {
        if f.eras {
            // Calendars with eras (gregory): era and eraYear come together;
            // a month-day needs monthCode or a year.
            if (f.era == nil) != (f.eraYear == nil) { throw tType("era and eraYear must be given together") }
            if (type == 0 || type == 1) && f.year == nil && f.era == nil { throw tType("year or era and eraYear are required") }
            if type == 2 && f.monthCode == nil && f.year == nil && f.era == nil {
                throw tType("monthCode or a year is required for a month-day in this calendar")
            }
        }
        if (type == 0 || type == 1) && f.year == nil && !(f.eras && f.era != nil) { throw tType("year is required") }
        if (type == 0 || type == 2) && f.day == nil { throw tType("day is required") }
        if f.month == nil && f.monthCode == nil { throw tType("month or monthCode is required") }
        if f.eras, let e = f.era, let ey = f.eraYear {
            let y: Double
            switch e {
            case "ce", "ad": y = ey
            case "bce", "bc": y = 1 - ey
            default: throw tRange("invalid era " + e)
            }
            if let fy = f.year, fy != y { throw tRange("year and era/eraYear disagree") }
            f.year = y
        }
        if let mc = f.monthCode {
            let b = Array(mc.utf8)
            if b.count == 4 { throw tRange("leap months do not exist in the ISO calendar") }
            let m = Double(Int(b[1] - 48) * 10 + Int(b[2] - 48))
            if m > 12 { throw tRange("invalid monthCode for the ISO calendar") }
            if let fm = f.month, fm != m { throw tRange("month and monthCode disagree") }
            f.month = m
        }
    }

    /// CalendarDateFromFields.
    func tDateFromFields(_ fIn: JSTFields, constrain: Bool) throws(JSThrow) -> JSTDate {
        var f = fIn
        try tResolveFields(&f, 0)
        guard let d = jstRegulateDate(jstYearInt(f.year!), jstInt(f.month!), jstInt(f.day!), constrain: constrain) else {
            throw tRange("invalid date")
        }
        guard jstISODateWithinLimits(d) else { throw tRange("date outside the representable range") }
        return d
    }

    /// CalendarYearMonthFromFields.
    func tYearMonthFromFields(_ fIn: JSTFields, constrain: Bool) throws(JSThrow) -> JSTDate {
        var f = fIn
        f.day = 1
        try tResolveFields(&f, 1)
        guard let d = jstRegulateDate(jstYearInt(f.year!), jstInt(f.month!), 1, constrain: constrain) else {
            throw tRange("invalid year-month")
        }
        guard jstISOYearMonthWithinLimits(d.year, d.month) else { throw tRange("year-month outside the representable range") }
        return d
    }

    /// CalendarMonthDayFromFields.
    func tMonthDayFromFields(_ fIn: JSTFields, constrain: Bool) throws(JSThrow) -> JSTDate {
        var f = fIn
        try tResolveFields(&f, 2)
        let year = f.year.map { jstYearInt($0) } ?? 1972
        guard let d = jstRegulateDate(year, jstInt(f.month!), jstInt(f.day!), constrain: constrain) else {
            throw tRange("invalid month-day")
        }
        // Non-ISO calendars convert the given year's date (gregory: ISO
        // limits apply to it).
        if f.eras && f.year != nil && !jstISODateWithinLimits(d) { throw tRange("month-day year outside the representable range") }
        return JSTDate(year: 1972, month: d.month, day: d.day)
    }

    /// RegulateTime of the fields' time part.
    func tTimeFromFields(_ f: JSTFields, constrain: Bool) throws(JSThrow) -> JSTTime {
        guard let t = jstRegulateTime(jstInt(f.hour ?? 0), jstInt(f.minute ?? 0), jstInt(f.second ?? 0),
                                      jstInt(f.millisecond ?? 0), jstInt(f.microsecond ?? 0), jstInt(f.nanosecond ?? 0),
                                      constrain: constrain) else { throw tRange("invalid time") }
        return t
    }

    /// InterpretTemporalDateTimeFields.
    func tDateTimeFromFields(_ f: JSTFields, constrain: Bool) throws(JSThrow) -> JSTDateTime {
        let d = try tDateFromFields(f, constrain: constrain)
        let t = try tTimeFromFields(f, constrain: constrain)
        return JSTDateTime(date: d, time: t)
    }

    /// IsPartialTemporalObject.
    func tIsPartial(_ v: JSValue) throws(JSThrow) -> Bool {
        guard v.isObject else { return false }
        if let t = tTypeOf(v), t != .instant && t != .duration { return false }
        if !(try tGet(v, "calendar")).isUndefined { return false }
        if !(try tGet(v, "timeZone")).isUndefined { return false }
        return true
    }

    /// ToTemporalTimeRecord: (fields, any) with nil for absent values.
    func tTimeRecord(_ v: JSValue, partial: Bool) throws(JSThrow) -> [Double?] {
        var r: [Double?] = partial ? [nil, nil, nil, nil, nil, nil] : [0, 0, 0, 0, 0, 0]
        var any = false
        // hour, microsecond, millisecond, minute, nanosecond, second
        let order: [(String, Int)] = [("hour", 0), ("microsecond", 4), ("millisecond", 3), ("minute", 1), ("nanosecond", 5), ("second", 2)]
        for (name, idx) in order {
            let x = try tGet(v, name)
            if !x.isUndefined {
                r[idx] = try tToIntegerWithTruncation(x)
                any = true
            }
        }
        if !any { throw tType("no time properties") }
        return r
    }

    // MARK: Calendar arithmetic (iso8601)

    /// CalendarDateAdd.
    func tCalendarDateAdd(_ d: JSTDate, _ dur: JSTDateDuration, constrain: Bool) throws(JSThrow) -> JSTDate {
        let (y, m) = jstBalanceYearMonth(d.year + Int(dur.years), d.month + Int(dur.months))
        guard let inter = jstRegulateDate(y, m, d.day, constrain: constrain) else { throw tRange("invalid date after adding") }
        let days = Int(dur.days) + 7 * Int(dur.weeks)
        let r = jstAddDays(inter, days)
        guard jstISODateWithinLimits(r) else { throw tRange("date outside the representable range") }
        return r
    }

    /// CompareSurpasses with an integer month.
    func jstSurpasses(_ sign: Int, _ y: Int, _ m: Int, _ d: Int, _ t: JSTDate) -> Bool {
        if y != t.year { return sign * (y - t.year) > 0 }
        if m != t.month { return sign * (m - t.month) > 0 }
        if d != t.day { return sign * (d - t.day) > 0 }
        return false
    }

    /// ISODateSurpasses.
    func tISODateSurpasses(_ sign: Int, _ base: JSTDate, _ d2: JSTDate, _ years: Int, _ months: Int, _ weeks: Int, _ days: Int) -> Bool {
        let y0 = base.year + years
        if jstSurpasses(sign, y0, base.month, base.day, d2) { return true }
        // (The draft's "If months = 0, return false" would never end the
        // week and day loops of CalendarDateUntil; the month step is
        // skipped instead, as in the reference implementation.)
        let (y1, m1) = jstBalanceYearMonth(y0, base.month + months)
        if months != 0 && jstSurpasses(sign, y1, m1, base.day, d2) { return true }
        if weeks == 0 && days == 0 { return false }
        let reg = jstRegulateDate(y1, m1, base.day, constrain: true)!
        let bal = jstAddDays(reg, 7 * weeks + days)
        return jstSurpasses(sign, bal.year, bal.month, bal.day, d2)
    }

    /// CalendarDateUntil (iso8601).
    func tCalendarDateUntil(_ one: JSTDate, _ two: JSTDate, _ largest: JSTUnit) -> JSTDateDuration {
        var sign = jstCompareDate(one, two)
        if sign == 0 { return JSTDateDuration() }
        sign = -sign
        var years = 0
        if largest == .year {
            // Start near the answer, then step as the spec does.
            var cand = sign
            let est = (two.year - one.year) - sign
            if est * sign > 1 { years = est; cand = est + sign }
            while !tISODateSurpasses(sign, one, two, cand, 0, 0, 0) { years = cand; cand += sign }
        }
        var months = 0
        if largest == .year || largest == .month {
            var cand = sign
            let est = ((two.year - one.year - years) * 12 + (two.month - one.month)) - sign
            if est * sign > 1 { months = est; cand = est + sign }
            while !tISODateSurpasses(sign, one, two, years, cand, 0, 0) { months = cand; cand += sign }
        }
        var weeks = 0
        if largest == .week {
            var cand = sign
            let est = (jstEpochDays(two) - jstEpochDays(one)) / 7 - sign
            if est * sign > 1 { weeks = est; cand = est + sign }
            while !tISODateSurpasses(sign, one, two, years, months, cand, 0) { weeks = cand; cand += sign }
        }
        // Days: the remaining distance after the larger units.
        let (y1, m1) = jstBalanceYearMonth(one.year + years, one.month + months)
        let reg = jstRegulateDate(y1, m1, one.day, constrain: true)!
        let start = jstAddDays(reg, 7 * weeks)
        var days = jstEpochDays(two) - jstEpochDays(start)
        // ISODateSurpasses with candidate days compares the date reached
        // from the regulated year-month; the count above is exact except
        // when the year-month step itself overshoots (then 0).
        if days * sign < 0 { days = 0 }
        return JSTDateDuration(years: Double(years), months: Double(months), weeks: Double(weeks), days: Double(days))
    }
}
