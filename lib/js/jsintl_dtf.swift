// Intl.DateTimeFormat (ECMA-402 §11 with the Temporal proposal's changes;
// JS_ROADMAP T12, Intl part 2a), Date.prototype.toLocale*String and the
// Temporal objects' toLocaleString. Patterns come from jsintl_dtf_data.swift.
//
// Object: an Intl object (jsintl.swift) with slots [tag, resolved options,
// bound format, internal]. The internal string holds, separated by U+0002:
// the data locale, "1" if the realm's embedder zone is used, then seven
// formats (JSDTFFormat.encoded, U+0003 for null): [[DateTimeFormat]] and
// [[TemporalPlainDateFormat]], -YearMonth-, -MonthDay-, -Time-,
// -DateTime- and [[TemporalInstantFormat]]. Strings only, so the object
// needs no side table and nothing to free.
//
// Calendars: gregory and iso8601 (formatted with the Gregorian data).
// Other calendars resolve to the locale default (they are out of scope:
// JS_ROADMAP T12). Numbering systems: every numeric one in the data file.

extension JSIntlTZ {
    /// (offset seconds, DST) at UTC seconds s.
    func offsetSeconds(_ s: Int) -> (Int, Bool) {
        if let z = realm {
            if let n = z.named { return n.offsetSeconds(utc: s) }
            return (z.offsetMinutes(utc: Double(s) * 1000).0 * 60, false)
        }
        if let z = zone { return z.offsetSeconds(utc: s) }
        return (0, false)
    }
}

/// The calendars DateTimeFormat supports (HOOK: non-Gregorian calendars).
let jsIntlDateCalendars: [String?] = ["gregory", "iso8601"]

/// Option values of Table 16, in table order: weekday, era, year, month,
/// day, dayPeriod, hour, minute, second, fractionalSecondDigits ("1".."3"),
/// timeZoneName.
struct JSDTFOpts {
    var v: [String?] = [String?](repeating: nil, count: 11)
    static let names = ["weekday", "era", "year", "month", "day", "dayPeriod", "hour", "minute", "second",
                        "fractionalSecondDigits", "timeZoneName"]
}
let jsDTFOptWeekday = 0, jsDTFOptEra = 1, jsDTFOptYear = 2, jsDTFOptMonth = 3, jsDTFOptDay = 4, jsDTFOptDayPeriod = 5
let jsDTFOptHour = 6, jsDTFOptMinute = 7, jsDTFOptSecond = 8, jsDTFOptFsd = 9, jsDTFOptTzName = 10

enum JSDTFRequired { case date, time, yearMonth, monthDay, any }
enum JSDTFDefaults { case date, time, yearMonth, monthDay, zoned, all }

/// The skeleton for option values (hour letter from the hour cycle).
func jsDTFSkeleton(_ o: JSDTFOpts, hc: String) -> JSDTFSkel {
    var s = JSDTFSkel()
    func text(_ x: String, short: Int) -> Int { x == "narrow" ? 5 : x == "long" ? 4 : short }
    if let x = o.v[jsDTFOptEra] { s.set(jsDTFEra, 0x47, text(x, short: 1)) }
    if let x = o.v[jsDTFOptYear] { s.set(jsDTFYear, 0x79, x == "2-digit" ? 2 : 1) }
    if let x = o.v[jsDTFOptMonth] { s.set(jsDTFMonth, 0x4D, x == "numeric" ? 1 : x == "2-digit" ? 2 : text(x, short: 3)) }
    if let x = o.v[jsDTFOptWeekday] { s.set(jsDTFWeekday, 0x45, text(x, short: 3)) }
    if let x = o.v[jsDTFOptDay] { s.set(jsDTFDay, 0x64, x == "2-digit" ? 2 : 1) }
    let twelve = hc == "h11" || hc == "h12"
    if let x = o.v[jsDTFOptHour] { s.set(jsDTFHour, jsDTFHourChar(hc), x == "2-digit" ? 2 : 1) }
    if let x = o.v[jsDTFOptDayPeriod], o.v[jsDTFOptHour] == nil || twelve { s.set(jsDTFFlex, 0x42, text(x, short: 1)) }
    if let x = o.v[jsDTFOptMinute] { s.set(jsDTFMinute, 0x6D, x == "2-digit" ? 2 : 1) }
    if let x = o.v[jsDTFOptSecond] { s.set(jsDTFSecond, 0x73, x == "2-digit" ? 2 : 1) }
    if let x = o.v[jsDTFOptFsd], let n = Int(x) { s.set(jsDTFFraction, 0x53, n) }
    if let x = o.v[jsDTFOptTzName] {
        switch x {
        case "short": s.set(jsDTFZone, 0x7A, 1)
        case "long": s.set(jsDTFZone, 0x7A, 4)
        case "shortOffset": s.set(jsDTFZone, 0x4F, 1)
        case "longOffset": s.set(jsDTFZone, 0x4F, 4)
        case "shortGeneric": s.set(jsDTFZone, 0x76, 1)
        default: s.set(jsDTFZone, 0x76, 4)
        }
    }
    return s
}

/// GetDateTimeFormat (Temporal proposal, ECMA-402 integration).
func jsDTFGetFormat(_ L: JSDTFLocale, _ opts: JSDTFOpts, _ req: JSDTFRequired, _ dflt: JSDTFDefaults,
                    inheritAll: Bool, hc: String) -> JSDTFFormat? {
    let requiredOptions: [Int]
    switch req {
    case .date: requiredOptions = [jsDTFOptWeekday, jsDTFOptYear, jsDTFOptMonth, jsDTFOptDay]
    case .time: requiredOptions = [jsDTFOptDayPeriod, jsDTFOptHour, jsDTFOptMinute, jsDTFOptSecond, jsDTFOptFsd]
    case .yearMonth: requiredOptions = [jsDTFOptYear, jsDTFOptMonth]
    case .monthDay: requiredOptions = [jsDTFOptMonth, jsDTFOptDay]
    case .any: requiredOptions = [jsDTFOptWeekday, jsDTFOptYear, jsDTFOptMonth, jsDTFOptDay, jsDTFOptDayPeriod,
                                  jsDTFOptHour, jsDTFOptMinute, jsDTFOptSecond, jsDTFOptFsd]
    }
    let defaultOptions: [Int]
    switch dflt {
    case .date: defaultOptions = [jsDTFOptYear, jsDTFOptMonth, jsDTFOptDay]
    case .time: defaultOptions = [jsDTFOptHour, jsDTFOptMinute, jsDTFOptSecond]
    case .yearMonth: defaultOptions = [jsDTFOptYear, jsDTFOptMonth]
    case .monthDay: defaultOptions = [jsDTFOptMonth, jsDTFOptDay]
    case .zoned, .all: defaultOptions = [jsDTFOptYear, jsDTFOptMonth, jsDTFOptDay, jsDTFOptHour, jsDTFOptMinute, jsDTFOptSecond]
    }
    var fo = JSDTFOpts()
    if inheritAll { fo = opts } else if req == .date || req == .yearMonth || req == .any { fo.v[jsDTFOptEra] = opts.v[jsDTFOptEra] }
    // (era does not count: it implies date fields in many locales.)
    let anyPresent = [jsDTFOptWeekday, jsDTFOptYear, jsDTFOptMonth, jsDTFOptDay, jsDTFOptDayPeriod, jsDTFOptHour,
                      jsDTFOptMinute, jsDTFOptSecond, jsDTFOptFsd].contains { opts.v[$0] != nil }
    var needDefaults = true
    for p in requiredOptions where opts.v[p] != nil {
        fo.v[p] = opts.v[p]
        needDefaults = false
    }
    if needDefaults {
        if anyPresent && !inheritAll { return nil }
        for p in defaultOptions { fo.v[p] = "numeric" }
        if dflt == .zoned && fo.v[jsDTFOptTzName] == nil { fo.v[jsDTFOptTzName] = "short" }
    }
    return L.format(jsDTFSkeleton(fo, hc: hc))
}

/// AdjustDateTimeStyleFormat: the style format restricted to some fields.
/// A side of the style format that has only allowed fields is kept as it
/// is (proposal-temporal#3062); others are matched again.
func jsDTFAdjustStyle(_ L: JSDTFLocale, _ base: JSDTFFormat, _ allowed: [Int]) -> JSDTFFormat {
    func fits(_ p: [UInt16]) -> Bool {
        let s = jsDTFSkelOf(jsDTFTokens(p))
        for i in 0..<jsDTFFieldCount where s.has(i) && i != jsDTFAmPm && !allowed.contains(i) { return false }
        return true
    }
    func any(_ p: [UInt16]) -> Bool {
        let s = jsDTFSkelOf(jsDTFTokens(p))
        return allowed.contains { s.has($0) }
    }
    let dOK = base.date.isEmpty || fits(base.date), tOK = base.time.isEmpty || fits(base.time)
    if dOK && tOK {
        let keepD = !base.date.isEmpty && any(base.date), keepT = !base.time.isEmpty && any(base.time)
        if keepD && keepT { return base }
        if keepD { return JSDTFFormat(date: base.date, time: [], glue: []) }
        if keepT { return JSDTFFormat(date: [], time: base.time, glue: []) }
    }
    if dOK && !base.date.isEmpty && any(base.date) && (base.time.isEmpty || !any(base.time)) {
        return JSDTFFormat(date: base.date, time: [], glue: [])
    }
    let sk = base.skeleton
    var req = JSDTFSkel()
    for i in allowed where sk.has(i) {
        var c = sk.ch[i], n = sk.n[i]
        switch i {
        case jsDTFMonth: c = 0x4D
        case jsDTFWeekday: if c != 0x45 { c = 0x45; n = max(n, 3) }
        case jsDTFYear: c = 0x79
        default: break
        }
        req.set(i, c, n)
    }
    return L.format(req)
}

let jsDTFDateSlots = [jsDTFWeekday, jsDTFEra, jsDTFYear, jsDTFMonth, jsDTFDay]
let jsDTFTimeSlots = [jsDTFFlex, jsDTFHour, jsDTFMinute, jsDTFSecond, jsDTFFraction]

/// The decoded internal state of a DateTimeFormat.
struct JSDTFState {
    var dataLoc = ""
    var realmZone = false
    var formats: [JSDTFFormat?] = []

    init() {}
    init(units u: [UInt16]) {
        let parts = u.split(separator: 2, omittingEmptySubsequences: false)
        if parts.count >= 2 {
            dataLoc = String(decoding: parts[0], as: UTF16.self)
            realmZone = Array(parts[1]) == [0x31]
        }
        for p in parts.dropFirst(2) {
            formats.append(Array(p) == [3] ? nil : JSDTFFormat(encoded: Array(p)))
        }
        while formats.count < 7 { formats.append(nil) }
    }
    var encoded: [UInt16] {
        var out = Array(dataLoc.utf16) + [2] + (realmZone ? [0x31] : [])
        for f in formats { out += [2] + (f.map { $0.encoded } ?? [3]) }
        return out
    }
}

/// The resolved option value of a pattern field.
func jsDTFResolvedValue(_ f: Int, _ c: UInt16, _ n: Int) -> String {
    switch f {
    case jsDTFEra, jsDTFFlex: return n == 4 ? "long" : n == 5 ? "narrow" : "short"
    case jsDTFMonth: return n == 1 ? "numeric" : n == 2 ? "2-digit" : n == 3 ? "short" : n == 4 ? "long" : "narrow"
    case jsDTFWeekday: return n == 4 ? "long" : n == 5 ? "narrow" : "short"
    case jsDTFZone:
        switch c {
        case 0x4F: return n >= 4 ? "longOffset" : "shortOffset"
        case 0x76: return n >= 4 ? "longGeneric" : "shortGeneric"
        default: return n >= 4 ? "long" : "short"
        }
    default: return n == 2 ? "2-digit" : "numeric"
    }
}

extension JSRealm {
    /// The DateTimeFormat locale object for a data locale id ("" = built-in).
    func dtfLocale(_ loc: String) -> JSDTFLocale {
        if let d = intlData, !loc.isEmpty { return d.dtfLocale(loc) }
        return JSDTFLocale(loc: "", data: nil)
    }

    /// CreateDateTimeFormat: (resolved options, internal state).
    func intlDTFCreate(_ locales: JSValue, _ options: JSValue, _ required: JSDTFRequired, _ defaults: JSDTFDefaults,
                       toLocaleStringTimeZone: String? = nil) throws(JSThrow) -> (JSValue, JSValue) {
        let requested = try intlCanonicalizeLocales(locales)
        let opts = try intlOptions(options)
        let d0 = heap.rootDepth
        defer { heap.popRoots(to: d0) }
        _ = heap.root(opts)
        _ = try intlGetString(opts, "localeMatcher", ["lookup", "best fit"])
        let calendar = try intlGetString(opts, "calendar", [])
        if let c = calendar, !jsLocIsType(c) { throw throwRangeError("Invalid calendar : " + c) }
        let numbering = try intlGetString(opts, "numberingSystem", [])
        if let n = numbering, !jsLocIsType(n) { throw throwRangeError("Invalid numberingSystem : " + n) }
        let hour12 = try intlGetBool(opts, "hour12")
        let hourCycle = try intlGetString(opts, "hourCycle", ["h11", "h12", "h23", "h24"])
        let hcOption: String?? = hour12 != nil ? .some(nil) : (hourCycle.map { .some($0) } ?? nil)
        let data = intlData
        let r = intlResolveLocale(requested, [
            JSIntlKeySpec(key: "ca", values: jsIntlDateCalendars, option: calendar.map { .some($0) } ?? nil),
            JSIntlKeySpec(key: "hc", values: [nil, "h11", "h12", "h23", "h24"], option: hcOption),
            JSIntlKeySpec(key: "nu", values: [nil] + jsDTFNumberingSystems(data), option: numbering.map { .some($0) } ?? nil),
        ], available: jsDTFAvailable(data))
        let dataLoc = jsDTFDataLocale(JSLocaleID.parse(r.dataLocale)?.withoutUnicodeExtension ?? "en", data) ?? (data == nil ? "" : "en")
        // The time zone.
        var tzId = "UTC"
        var useRealmZone = false
        let tzv = try getV(opts, heap.key("timeZone"))
        if let t = toLocaleStringTimeZone {
            if !tzv.isUndefined { throw throwTypeError("time zone option is not allowed with a ZonedDateTime") }
            tzId = t
        } else if !tzv.isUndefined {
            let name = heap.swiftString(try toStringValue(tzv))
            if let z = jsIntlOffsetZone(name) { tzId = z }
            else if let (z, _) = jstAvailableNamedZone(Array(name.utf8), data) { tzId = z }
            else { throw throwRangeError("Invalid time zone specified: " + name) }
        } else if let n = dateZone.named {
            tzId = n.id
        } else if dateZone.baseOffsetMinutes != 0 || !dateZone.transitions.isEmpty {
            let off = dateZone.baseOffsetMinutes
            let a = off < 0 ? -off : off
            tzId = (off < 0 ? "-" : "+") + jsIntlPad(a / 60, 2) + ":" + jsIntlPad(a % 60, 2)
            useRealmZone = !dateZone.transitions.isEmpty
        }
        // Table 16 options, then formatMatcher, dateStyle, timeStyle.
        var o = JSDTFOpts()
        o.v[jsDTFOptWeekday] = try intlGetString(opts, "weekday", ["narrow", "short", "long"])
        o.v[jsDTFOptEra] = try intlGetString(opts, "era", ["narrow", "short", "long"])
        o.v[jsDTFOptYear] = try intlGetString(opts, "year", ["2-digit", "numeric"])
        o.v[jsDTFOptMonth] = try intlGetString(opts, "month", ["2-digit", "numeric", "narrow", "short", "long"])
        o.v[jsDTFOptDay] = try intlGetString(opts, "day", ["2-digit", "numeric"])
        o.v[jsDTFOptDayPeriod] = try intlGetString(opts, "dayPeriod", ["narrow", "short", "long"])
        o.v[jsDTFOptHour] = try intlGetString(opts, "hour", ["2-digit", "numeric"])
        o.v[jsDTFOptMinute] = try intlGetString(opts, "minute", ["2-digit", "numeric"])
        o.v[jsDTFOptSecond] = try intlGetString(opts, "second", ["2-digit", "numeric"])
        o.v[jsDTFOptFsd] = try intlGetNumber(opts, "fractionalSecondDigits", 1, 3).map { String($0) }
        o.v[jsDTFOptTzName] = try intlGetString(opts, "timeZoneName", ["short", "long", "shortOffset", "longOffset", "shortGeneric", "longGeneric"])
        _ = try intlGetString(opts, "formatMatcher", ["basic", "best fit"])
        let dateStyle = try intlGetString(opts, "dateStyle", ["full", "long", "medium", "short"])
        let timeStyle = try intlGetString(opts, "timeStyle", ["full", "long", "medium", "short"])
        // The hour cycle.
        let (hcDefault, hc12, hc24) = jsDTFHourCycles(r.dataLocale, data)
        var hc: String
        if let h = hour12 { hc = h ? hc12 : hc24 }
        else if let c = r.values["hc"] ?? nil { hc = c }
        else { hc = hcDefault }
        let L = dtfLocale(dataLoc)
        let nu = (r.values["nu"] ?? nil) ?? jsDTFDefaultNumbering(r.dataLocale, dataLoc, data)
        L.nu = nu
        var st = JSDTFState()
        st.dataLoc = dataLoc
        st.realmZone = useRealmZone
        if dateStyle != nil || timeStyle != nil {
            if let i = o.v.firstIndex(where: { $0 != nil }) {
                throw throwTypeError("Can't set option " + JSDTFOpts.names[i] + " when " + (dateStyle != nil ? "dateStyle" : "timeStyle") + " is used")
            }
            if required == .date && timeStyle != nil { throw throwTypeError("Invalid option : timeStyle") }
            if required == .time && dateStyle != nil { throw throwTypeError("Invalid option : dateStyle") }
            let best = L.styleFormat(dateStyle: dateStyle, timeStyle: timeStyle, hc: hc)
            st.formats = [best,
                          dateStyle != nil ? jsDTFAdjustStyle(L, best, jsDTFDateSlots) : nil,
                          dateStyle != nil ? jsDTFAdjustStyle(L, best, [jsDTFEra, jsDTFYear, jsDTFMonth]) : nil,
                          dateStyle != nil ? jsDTFAdjustStyle(L, best, [jsDTFMonth, jsDTFDay]) : nil,
                          timeStyle != nil ? jsDTFAdjustStyle(L, best, jsDTFTimeSlots) : nil,
                          jsDTFAdjustStyle(L, best, jsDTFDateSlots + jsDTFTimeSlots),
                          best]
        } else {
            let best = jsDTFGetFormat(L, o, required == .yearMonth || required == .monthDay ? .date : required, defaults, inheritAll: true, hc: hc)!
            st.formats = [best,
                          jsDTFGetFormat(L, o, .date, .date, inheritAll: false, hc: hc),
                          jsDTFGetFormat(L, o, .yearMonth, .yearMonth, inheritAll: false, hc: hc),
                          jsDTFGetFormat(L, o, .monthDay, .monthDay, inheritAll: false, hc: hc),
                          jsDTFGetFormat(L, o, .time, .time, inheritAll: false, hc: hc),
                          jsDTFGetFormat(L, o, .any, .all, inheritAll: false, hc: hc),
                          jsDTFGetFormat(L, o, .any, toLocaleStringTimeZone != nil ? .zoned : .all, inheritAll: true, hc: hc)]
        }
        // The resolved options (resolvedOptions() order).
        let res = heap.newObject(proto: objectPrototype)
        _ = heap.root(res)
        intlDefine(res, "locale", r.locale)
        intlDefine(res, "calendar", (r.values["ca"] ?? nil) ?? "gregory")
        intlDefine(res, "numberingSystem", nu)
        intlDefine(res, "timeZone", tzId)
        let sk = st.formats[0]!.skeleton
        if sk.has(jsDTFHour) {
            intlDefine(res, "hourCycle", hc)
            intlDefine(res, "hour12", .bool(hc == "h11" || hc == "h12"))
        }
        if dateStyle == nil && timeStyle == nil {
            let order = [(jsDTFWeekday, "weekday"), (jsDTFEra, "era"), (jsDTFYear, "year"), (jsDTFMonth, "month"),
                         (jsDTFDay, "day"), (jsDTFFlex, "dayPeriod"), (jsDTFHour, "hour"), (jsDTFMinute, "minute"),
                         (jsDTFSecond, "second")]
            for (slot, name) in order where sk.has(slot) {
                intlDefine(res, name, jsDTFResolvedValue(slot, sk.ch[slot], sk.n[slot]))
            }
            if sk.has(jsDTFFraction) { intlDefine(res, "fractionalSecondDigits", .int32(Int32(sk.n[jsDTFFraction]))) }
            if sk.has(jsDTFZone) { intlDefine(res, "timeZoneName", jsDTFResolvedValue(jsDTFZone, sk.ch[jsDTFZone], sk.n[jsDTFZone])) }
        }
        if let v = dateStyle { intlDefine(res, "dateStyle", v) }
        if let v = timeStyle { intlDefine(res, "timeStyle", v) }
        let inner = heap.newString(utf16: st.encoded)
        return (res, inner)
    }

    /// A new DateTimeFormat object.
    func intlDTFNew(proto: JSValue, _ locales: JSValue, _ options: JSValue, _ required: JSDTFRequired, _ defaults: JSDTFDefaults,
                    toLocaleStringTimeZone: String? = nil) throws(JSThrow) -> JSValue {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(proto)
        let (res, inner) = try intlDTFCreate(locales, options, required, defaults, toLocaleStringTimeZone: toLocaleStringTimeZone)
        _ = heap.root(res); _ = heap.root(inner)
        let o = heap.newObject(proto: proto)
        heap.setSlots(o, [.int32(JSIntlKind.dateTimeFormat.rawValue), res, .undefined, inner])
        return o
    }

    func intlIsDTF(_ v: JSValue) -> Bool {
        v.isObject && heap.kind(v) == .ordinary && heap.slotCount(v) >= 4 && heap.slot(v, 0) == .int32(JSIntlKind.dateTimeFormat.rawValue)
    }

    /// UnwrapDateTimeFormat (with the normative-optional fallback symbol).
    func intlUnwrapDTF(_ v: JSValue, _ method: String) throws(JSThrow) -> JSValue {
        guard v.isObject else { throw throwTypeError("Method " + method + " called on incompatible receiver " + describeForError(v)) }
        if !intlIsDTF(v), try ordinaryHasInstance(intrinsic(.intlDateTimeFormatConstructor), v) {
            let f = try getV(v, try toPropertyKey(intlFallbackSymbol()))
            if intlIsDTF(f) { return f }
        }
        guard intlIsDTF(v) else { throw throwTypeError("Method " + method + " called on incompatible receiver " + describeForError(v)) }
        return v
    }

    /// %Intl%.[[FallbackSymbol]] (one per realm). MERGE POINT (T12 part
    /// 2b): NumberFormat's legacy constructor uses the same symbol.
    func intlFallbackSymbol() -> JSValue {
        let s = intrinsic(.intlFallbackSymbol)
        if s.isSymbol { return s }
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        let desc = heap.newString("IntlLegacyConstructedSymbol")
        _ = heap.root(desc)
        let sym = heap.newSymbol(description: desc)
        setIntrinsic(.intlFallbackSymbol, sym)
        return sym
    }

    func intlDTFState(_ dtf: JSValue) -> JSDTFState {
        JSDTFState(units: heap.stringUnits(heap.slot(dtf, 3)))
    }

    func intlDTFZone(_ res: JSValue, _ st: JSDTFState) -> JSIntlTZ {
        var tz = JSIntlTZ(id: heap.intlRawString(res, "timeZone", "UTC"), data: intlData)
        if st.realmZone { tz.realm = dateZone }
        return tz
    }

    // MARK: Values

    /// A value to format: its format slot, wall-clock fields, and whether
    /// it is a plain (zone-less) Temporal value.
    struct JSDTFValue {
        var slot = 0
        var local = JSDTFLocal()
        var kind: JSTType? = nil
    }

    /// ToDateTimeFormattable.
    func intlDTFFormattable(_ v: JSValue) throws(JSThrow) -> JSValue {
        if tTypeOf(v) != nil { return v }
        return .number(try toNumber(v))
    }

    /// HandleDateTimeValue: the format slot and fields of x (a Number or a
    /// Temporal object), with the calendar and format checks.
    func intlDTFValue(_ dtf: JSValue, _ st: JSDTFState, _ x: JSValue) throws(JSThrow) -> JSDTFValue {
        let res = heap.slot(dtf, 1)
        let cal = heap.intlRawString(res, "calendar", "gregory")
        var out = JSDTFValue()
        if let t = tTypeOf(x) {
            out.kind = t
            func calCheck(_ isoOK: Bool) throws(JSThrow) {
                let c = tCalendarOf(x)
                if c != cal && !(isoOK && c == "iso8601") {
                    throw throwRangeError("calendar " + c + " does not match the DateTimeFormat's calendar " + cal)
                }
            }
            switch t {
            case .plainDate:
                try calCheck(true)
                let d = tDateOf(x)
                out.local = jsDTFLocal(localSeconds: jstEpochDays(d) * 86400 + 43200, ms: 0)
                out.slot = 1
            case .plainYearMonth, .plainMonthDay:
                try calCheck(false)
                let d = tDateOf(x)
                out.local = jsDTFLocal(localSeconds: jstEpochDays(d) * 86400 + 43200, ms: 0)
                out.slot = t == .plainYearMonth ? 2 : 3
            case .plainTime:
                let tm = tTimeOf(x)
                out.local = jsDTFLocal(localSeconds: tm.hour * 3600 + tm.minute * 60 + tm.second, ms: tm.millisecond)
                out.slot = 4
            case .plainDateTime:
                try calCheck(true)
                let dt = tDateTimeOf(x)
                out.local = jsDTFLocal(localSeconds: jstEpochDays(dt.date) * 86400 + dt.time.hour * 3600 + dt.time.minute * 60 + dt.time.second,
                                       ms: dt.time.millisecond)
                out.slot = 5
            case .instant:
                let (s, r) = tEpochNs(x).floorDivMod(1_000_000_000)
                out.local = jsDTFLocal(utcSeconds: s.clampedInt, ms: r / 1_000_000, tz: intlDTFZone(res, st))
                out.slot = 6
            case .zonedDateTime:
                throw throwTypeError("Temporal.ZonedDateTime is not supported by DateTimeFormat; use toLocaleString")
            case .duration:
                throw throwTypeError("Temporal.Duration cannot be formatted by DateTimeFormat")
            }
            if st.formats[out.slot] == nil {
                throw throwTypeError("Temporal." + t.name + " has no fields in common with the DateTimeFormat's options")
            }
            return out
        }
        let c = jsDateTimeClip(x.numberValue)
        if c.isNaN { throw throwRangeError("Invalid time value") }
        let secs = jsFloor(c / 1000)
        out.local = jsDTFLocal(utcSeconds: Int(secs), ms: Int(c - secs * 1000), tz: intlDTFZone(res, st))
        return out
    }

    func intlDTFDigits(_ dtf: JSValue) -> JSDTFDigits {
        JSDTFDigits(digits: jsDTFDigits(heap.intlRawString(heap.slot(dtf, 1), "numberingSystem", "latn"), intlData))
    }

    /// FormatDateTime's parts.
    func intlDTFParts(_ dtf: JSValue, _ x: JSValue) throws(JSThrow) -> [JSIntlPart] {
        let st = intlDTFState(dtf)
        let v = try intlDTFValue(dtf, st, x)
        let L = dtfLocale(st.dataLoc)
        return L.parts(st.formats[v.slot]!.tokens, v.local, intlDTFDigits(dtf))
    }

    /// PartitionDateTimeRangePattern.
    func intlDTFRangeParts(_ dtf: JSValue, _ a0: JSValue, _ b0: JSValue) throws(JSThrow) -> [JSIntlPart] {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        let a = try intlDTFFormattable(a0)
        _ = heap.root(a)
        let b = try intlDTFFormattable(b0)
        _ = heap.root(b)
        let ta = tTypeOf(a), tb = tTypeOf(b)
        if (ta != nil || tb != nil) && ta != tb { throw throwTypeError("formatRange arguments must be of the same type") }
        let st = intlDTFState(dtf)
        let va = try intlDTFValue(dtf, st, a)
        let vb = try intlDTFValue(dtf, st, b)
        let L = dtfLocale(st.dataLoc)
        let f = st.formats[va.slot]!
        let dg = intlDTFDigits(dtf)
        guard let pieces = L.rangePieces(f, va.local, vb.local) else {
            var p = L.parts(f.tokens, va.local, dg)
            for i in 0..<p.count { p[i].source = "shared" }
            return p
        }
        var out: [JSIntlPart] = []
        for piece in pieces {
            var p = L.parts(piece.toks, piece.source == 2 ? vb.local : va.local, dg)
            let src = piece.source == 0 ? "shared" : piece.source == 1 ? "startRange" : "endRange"
            for i in 0..<p.count { p[i].source = src }
            for q in p {
                if q.type == "literal", let last = out.last, last.type == "literal", last.source == q.source {
                    out[out.count - 1].text += q.text
                } else {
                    out.append(q)
                }
            }
        }
        return out
    }

    // MARK: toLocaleString

    /// Date.prototype.toLocale*String.
    func intlToLocaleDate(_ t: Double, _ locales: JSValue, _ options: JSValue, _ required: JSDTFRequired, _ defaults: JSDTFDefaults) throws(JSThrow) -> JSValue {
        if t.isNaN { return string("Invalid Date") }
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        let dtf = try intlDTFNew(proto: intrinsic(.intlDateTimeFormatPrototype), locales, options, required, defaults)
        _ = heap.root(dtf)
        return heap.newString(utf16: intlPartsText(try intlDTFParts(dtf, .number(t))))
    }

    /// Temporal.X.prototype.toLocaleString (Temporal proposal §15).
    func intlTemporalToLocaleString(_ o: JSValue, _ locales: JSValue, _ options: JSValue) throws(JSThrow) -> JSValue {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(o)
        guard let t = tTypeOf(o) else { throw throwTypeError("not a Temporal object") }
        let proto = intrinsic(.intlDateTimeFormatPrototype)
        if t == .zonedDateTime {
            let z = tZoned(o)
            var tz = z.tz
            if !JSTZone(id: tz, data: intlData).isOffset, let (_, primary) = jstAvailableNamedZone(Array(tz.utf8), intlData) { tz = primary }
            let dtf = try intlDTFNew(proto: proto, locales, options, .any, .all, toLocaleStringTimeZone: tz)
            _ = heap.root(dtf)
            let cal = heap.intlRawString(heap.slot(dtf, 1), "calendar", "gregory")
            if z.cal != "iso8601" && z.cal != cal {
                throw throwRangeError("calendar " + z.cal + " does not match the DateTimeFormat's calendar " + cal)
            }
            let inst = try tCreateInstant(z.ns)
            _ = heap.root(inst)
            return heap.newString(utf16: intlPartsText(try intlDTFParts(dtf, inst)))
        }
        let req: JSDTFRequired, dflt: JSDTFDefaults
        switch t {
        case .plainDate, .plainYearMonth, .plainMonthDay: req = .date; dflt = .date
        case .plainTime: req = .time; dflt = .time
        default: req = .any; dflt = .all
        }
        let dtf = try intlDTFNew(proto: proto, locales, options, req, dflt)
        _ = heap.root(dtf)
        return heap.newString(utf16: intlPartsText(try intlDTFParts(dtf, o)))
    }
}

// MARK: Install

func jsInstallIntlDateTimeFormat(_ realm: JSRealm, _ intl: JSValue) {
    let heap = realm.heap
    let dfp = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(dfp)
    realm.setIntrinsic(.intlDateTimeFormatPrototype, dfp)
    let ctor = realm.intlDefineClass(intl, "DateTimeFormat", length: 0, proto: dfp, supportedLocalesOf: false) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let nt = args.isConstruct ? args.newTarget : args.callee
        let proto = try realm.prototype(forNewTarget: nt, default: .intlDateTimeFormatPrototype)
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        _ = realm.heap.root(proto)
        let dtf = try realm.intlDTFNew(proto: proto, args[0], args[1], .any, .date)
        _ = realm.heap.root(dtf)
        // ChainDateTimeFormat (normative optional).
        let this = args.this
        if !args.isConstruct && this.isObject, try realm.ordinaryHasInstance(realm.intrinsic(.intlDateTimeFormatConstructor), this) {
            let key = try realm.toPropertyKey(realm.intlFallbackSymbol())
            if !realm.heap.defineOwnProperty(this, key, .data(dtf, [])) {
                throw realm.throwTypeError("Cannot redefine the DateTimeFormat fallback property")
            }
            return this
        }
        return dtf
    }
    realm.setIntrinsic(.intlDateTimeFormatConstructor, ctor)
    _ = heap.root(ctor)
    realm.defineMethod(ctor, "supportedLocalesOf", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let tags = try realm.intlCanonicalizeLocales(args[0])
        if !args[1].isUndefined {
            let o = try realm.intlOptions(args[1])
            _ = try realm.intlGetString(o, "localeMatcher", ["lookup", "best fit"])
        }
        return realm.intlStringArray(realm.intlSupportedLocales(tags, available: jsDTFAvailable(realm.intlData)))
    }
    let boundFormat = realm.registerNative("", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let dtf = realm.heap.slot(args.callee, 0)
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        let x = args[0].isUndefined ? JSValue.number(realm.b2DateNow()) : try realm.intlDTFFormattable(args[0])
        _ = realm.heap.root(x)
        return realm.heap.newString(utf16: intlPartsText(try realm.intlDTFParts(dtf, x)))
    }
    realm.defineGetter(dfp, "format") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let dtf = try realm.intlUnwrapDTF(args.this, "get Intl.DateTimeFormat.prototype.format")
        let cached = realm.heap.slot(dtf, 2)
        if cached.isObject { return cached }
        let f = realm.nativeClosure(boundFormat, [dtf])
        realm.heap.setSlot(dtf, 2, f)
        return f
    }
    realm.defineMethod(dfp, "formatToParts", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        guard realm.intlIsDTF(args.this) else {
            throw realm.throwTypeError("Method Intl.DateTimeFormat.prototype.formatToParts called on incompatible receiver " + realm.describeForError(args.this))
        }
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        let x = args[0].isUndefined ? JSValue.number(realm.b2DateNow()) : try realm.intlDTFFormattable(args[0])
        _ = realm.heap.root(x)
        return realm.intlPartsArray(try realm.intlDTFParts(args.this, x))
    }
    func rangeParts(_ realm: JSRealm, _ args: JSArgs, _ name: String) throws(JSThrow) -> [JSIntlPart] {
        guard realm.intlIsDTF(args.this) else {
            throw realm.throwTypeError("Method Intl.DateTimeFormat.prototype." + name + " called on incompatible receiver " + realm.describeForError(args.this))
        }
        if args[0].isUndefined || args[1].isUndefined { throw realm.throwTypeError("startDate and endDate are required") }
        return try realm.intlDTFRangeParts(args.this, args[0], args[1])
    }
    realm.defineMethod(dfp, "formatRange", length: 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        return realm.heap.newString(utf16: intlPartsText(try rangeParts(realm, args, "formatRange")))
    }
    realm.defineMethod(dfp, "formatRangeToParts", length: 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        return realm.intlPartsArray(try rangeParts(realm, args, "formatRangeToParts"))
    }
    realm.defineMethod(dfp, "resolvedOptions", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let dtf = try realm.intlUnwrapDTF(args.this, "Intl.DateTimeFormat.prototype.resolvedOptions")
        return realm.intlCopyOptions(realm.heap.slot(dtf, 1))
    }
    // Date.prototype.toLocale*String.
    let dp = realm.intrinsic(.datePrototype)
    func dateMethod(_ name: String, _ required: JSDTFRequired, _ defaults: JSDTFDefaults) {
        realm.defineMethod(dp, name, length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let t = try realm.b2ThisTime(args.this)
            return try realm.intlToLocaleDate(t, args[0], args[1], required, defaults)
        }
    }
    dateMethod("toLocaleString", .any, .all)
    dateMethod("toLocaleDateString", .date, .date)
    dateMethod("toLocaleTimeString", .time, .time)
}
