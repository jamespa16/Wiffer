// Time zones for Intl and Date (JSIntlTZ, zone names for Date's toString,
// offset zone identifiers, JSRealm.setLocalTimeZone) and
// Intl.RelativeTimeFormat (en-US). See jsintl.swift for the overall design.
// Intl.DateTimeFormat and Date's toLocale*String are in jsintl_dtf.swift
// (T12 Intl part 2a). Time zones: "UTC", fixed offsets ("+05:30") and,
// with the Intl data file, every IANA zone (T12, jstemporal_tz.swift); the
// default zone is the realm's `dateZone` (UTC unless the embedder set one).

struct JSIntlTZ {
    var id = "UTC"
    var zone: JSTZone? = nil        // nil: UTC
    var data: JSIntlData? = nil
    var realm: JSDateZone? = nil    // the embedder's zone (default)
}

/// Whole UTC seconds of a time value (0 for NaN).
func jsIntlSeconds(_ t: Double) -> Int {
    guard t.isFinite else { return 0 }
    return Int(jsFloor(t / 1000))
}

extension JSIntlTZ {
    init(id: String, data: JSIntlData?) {
        self.id = id
        self.data = data
        zone = JSTZone(id: id, data: data)
    }

    /// (offset seconds, in DST) at UTC time t.
    func offset(_ t: Double) -> (Int, Bool) {
        if let z = realm {
            if let n = z.named { return n.offsetSeconds(utc: jsIntlSeconds(t)) }
            return (z.offsetMinutes(utc: t.isNaN ? 0 : t).0 * 60, false)
        }
        if let z = zone { return z.offsetSeconds(utc: jsIntlSeconds(t)) }
        return (0, false)
    }

    func gmtOffsetText(_ seconds: Int, long: Bool) -> String {
        if seconds == 0 { return "GMT" }
        let a = seconds < 0 ? -seconds : seconds
        let h = a / 3600, m = (a / 60) % 60, sec = a % 60
        var s = "GMT" + (seconds < 0 ? "-" : "+")
        if long {
            s += jsIntlPad(h, 2) + ":" + jsIntlPad(m, 2)
        } else {
            s += String(h)
            if m != 0 || sec != 0 { s += ":" + jsIntlPad(m, 2) }
        }
        if sec != 0 { s += ":" + jsIntlPad(sec, 2) }
        return s
    }

    /// timeZoneName text: kind 1 short, 2 long, 3 shortOffset, 4 longOffset,
    /// 5 shortGeneric, 6 longGeneric.
    func displayName(_ t: Double, kind: Int) -> String {
        let (off, dst) = offset(t)
        if kind == 3 { return gmtOffsetText(off, long: false) }
        if kind == 4 { return gmtOffsetText(off, long: true) }
        let long = kind == 2 || kind == 6
        let named = realm != nil ? realm!.named : zone
        if let z = named {
            if let n = jsIntlZoneName(z, t, dst: dst, kind: kind, data: data ?? z.data) { return n }
            if kind >= 5, let n = jsIntlZoneName(z, t, dst: dst, kind: kind - 4, data: data ?? z.data) { return n }
            return gmtOffsetText(off, long: long)
        }
        if off == 0 { return long ? "Coordinated Universal Time" : "UTC" }
        return gmtOffsetText(off, long: long)
    }
}

extension JSTZone {
    /// The data file the zone's rules came from (nil for fixed rules).
    var data: JSIntlData? {
        if case .data(let t) = rules { return t.d }
        return nil
    }
}

/// The en name of a named zone at time t (ms) from CLDR: the zone's own
/// name, else its metazone's (timeZoneName kinds as in displayName). nil:
/// no name (offset zones, no data, no metazone).
func jsIntlZoneName(_ z: JSTZone, _ t: Double, dst: Bool, kind: Int, data: JSIntlData?) -> String? {
    if z.isOffset { return nil }
    guard let (_, primary) = jstAvailableNamedZone(Array(z.id.utf8), data) else { return nil }
    let long = kind == 2 || kind == 6
    if primary == "UTC" { return long ? "Coordinated Universal Time" : "UTC" }
    guard let d = data else { return nil }
    let width = long ? "/long/" : "/short/"
    let type = kind >= 5 ? "generic" : (dst ? "daylight" : "standard")
    let cid = d.list("TZCL").lookup(primary) ?? primary
    if let v = d.localeValue("en", "dates/timeZoneNames/zone/" + cid + width + type) { return v }
    guard let periods = d.list("MZZN").lookup(primary) else { return nil }
    let s = jsIntlSeconds(t)
    for p in periods.split(separator: ";") {
        let f = p.split(separator: ",", omittingEmptySubsequences: false)
        guard f.count == 3, let ix = Int(f[0]) else { continue }
        if let from = Int(f[1]), s < from { continue }
        if let to = Int(f[2]), s >= to { continue }
        let mz = d.list("MZNM").string(ix)
        return d.localeValue("en", "dates/timeZoneNames/metazone/" + mz + width + type)
    }
    return nil
}

/// "+05:30", "-0800", "+01": a fixed offset zone's identifier.
func jsIntlOffsetZone(_ s: String) -> String? {
    let b = Array(s.utf8)
    guard b.count >= 3, b[0] == 0x2B || b[0] == 0x2D else { return nil }
    func dig(_ i: Int) -> Int? { i < b.count && b[i] >= 0x30 && b[i] <= 0x39 ? Int(b[i] - 0x30) : nil }
    guard let h1 = dig(1), let h2 = dig(2) else { return nil }
    var m = 0
    if b.count == 5, let m1 = dig(3), let m2 = dig(4) { m = m1 * 10 + m2 }
    else if b.count == 6, b[3] == 0x3A, let m1 = dig(4), let m2 = dig(5) { m = m1 * 10 + m2 }
    else if b.count != 3 { return nil }
    let h = h1 * 10 + h2
    guard h < 24, m < 60 else { return nil }
    let total = (b[0] == 0x2D ? -1 : 1) * (h * 60 + m)
    let a = total < 0 ? -total : total
    return (total < 0 ? "-" : "+") + jsIntlPad(a / 60, 2) + ":" + jsIntlPad(a % 60, 2)
}

extension JSRealm {
    /// T12: makes a named IANA zone (or an offset such as "+05:30") the
    /// local time zone of Date, Intl.DateTimeFormat's default and
    /// Temporal.Now. false when the zone is unknown (anything but UTC and
    /// Etc/GMT±N needs the Intl data file).
    public func setLocalTimeZone(_ name: String) -> Bool {
        var id: String
        if let o = jsIntlOffsetZone(name) { id = o }
        else if let (i, _) = jstAvailableNamedZone(Array(name.utf8), intlData) { id = i }
        else { return false }
        var z = JSDateZone.utc
        z.named = JSTZone(id: id, data: intlData)
        dateZone = z
        return true
    }
}

func jsIntlPad(_ v: Int, _ w: Int) -> String {
    var s = String(v < 0 ? -v : v)
    while s.utf8.count < w { s = "0" + s }
    return v < 0 ? "-" + s : s
}

// MARK: RelativeTimeFormat

func jsIntlRelativeUnit(_ s: String) -> Int? {
    switch s {
    case "second", "seconds": return 0
    case "minute", "minutes": return 1
    case "hour", "hours": return 2
    case "day", "days": return 3
    case "week", "weeks": return 4
    case "month", "months": return 5
    case "quarter", "quarters": return 6
    case "year", "years": return 7
    default: return nil
    }
}

func jsInstallIntlDate(_ realm: JSRealm, _ intl: JSValue) {
    let heap = realm.heap
    // ------------------------------------------------- RelativeTimeFormat
    let rtp = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(rtp)
    realm.intlDefineClass(intl, "RelativeTimeFormat", length: 0, proto: rtp) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.throwTypeError("Constructor Intl.RelativeTimeFormat requires 'new'") }
        let proto = try realm.intlProto(args)
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        _ = realm.heap.root(proto)
        let requested = try realm.intlCanonicalizeLocales(args[0])
        let opts = try realm.intlOptions(args[1])
        _ = realm.heap.root(opts)
        _ = try realm.intlGetString(opts, "localeMatcher", ["lookup", "best fit"])
        let numbering = try realm.intlGetString(opts, "numberingSystem", [])
        if let n = numbering, !jsLocIsType(n) { throw realm.throwRangeError("Invalid numberingSystem : " + n) }
        let r = realm.intlResolveLocale(requested, [
            JSIntlKeySpec(key: "nu", values: jsIntlNumberingSystems, option: numbering.map { .some($0) } ?? nil),
        ])
        let style = try realm.intlGetString(opts, "style", ["long", "short", "narrow"]) ?? "long"
        let numeric = try realm.intlGetString(opts, "numeric", ["always", "auto"]) ?? "always"
        let res = realm.heap.newObject(proto: realm.objectPrototype)
        _ = realm.heap.root(res)
        realm.intlDefine(res, "locale", r.locale)
        realm.intlDefine(res, "style", style)
        realm.intlDefine(res, "numeric", numeric)
        realm.intlDefine(res, "numberingSystem", (r.values["nu"] ?? nil) ?? "latn")
        return realm.intlNew(proto: proto, kind: .relativeTimeFormat, resolved: res)
    }
    func relParts(_ realm: JSRealm, _ args: JSArgs, _ name: String) throws(JSThrow) -> [JSIntlPart] {
        let res = try realm.intlThis(args.this, .relativeTimeFormat, "Intl.RelativeTimeFormat.prototype." + name)
        let value = try realm.toNumber(args[0])
        let unitStr = realm.heap.swiftString(try realm.toStringValue(args[1]))
        guard value.isFinite else { throw realm.throwRangeError("Value need to be finite number for Intl.RelativeTimeFormat.prototype." + name + "()") }
        guard let u = jsIntlRelativeUnit(unitStr) else { throw realm.throwRangeError("Invalid unit argument for " + name + "() '" + unitStr + "'") }
        let style = realm.heap.intlRawString(res, "style")
        let auto = realm.heap.intlRawString(res, "numeric") == "auto"
        let unitName = ["second", "minute", "hour", "day", "week", "month", "quarter", "year"][u]
        func lit(_ s: String) -> JSIntlPart { JSIntlPart(type: "literal", text: intlU16(s)) }
        if auto {
            let special: [Int: [String]] = [
                3: ["yesterday", "today", "tomorrow"], 7: ["last year", "this year", "next year"],
                5: ["last month", "this month", "next month"], 4: ["last week", "this week", "next week"],
                6: ["last quarter", "this quarter", "next quarter"],
            ]
            if u == 0 && value == 0 { return [lit("now")] }
            if u == 1 && value == 0 { return [lit("this minute")] }
            if u == 2 && value == 0 { return [lit("this hour")] }
            if let names = special[u], value == -1 || value == 0 || value == 1 {
                var s = names[Int(value) + 1]
                if style != "long" {
                    s = s.replacingPlain("quarter", "qtr.").replacingPlain("month", "mo.").replacingPlain("week", "wk.").replacingPlain("year", "yr.")
                }
                return [lit(s)]
            }
        }
        let neg = value < 0 || (value == 0 && value.sign == .minus)
        var o = JSIntlNumberOptions()
        o.signDisplay = 1
        var numParts = jsIntlFormatParts(JSIntlDecimal(double: value.magnitude), negative: false, nan: false, infinite: false, o)
        for i in 0..<numParts.count where numParts[i].type == "integer" || numParts[i].type == "fraction" || numParts[i].type == "decimal" || numParts[i].type == "group" {
            numParts[i].unit = unitName
        }
        let plural = !(value.magnitude == 1)
        var label: String
        if style == "long" {
            label = unitName + (plural ? "s" : "")
        } else {
            switch u {
            case 0: label = "sec."
            case 1: label = "min."
            case 2: label = "hr."
            case 3: label = plural ? "days" : "day"
            case 4: label = "wk."
            case 5: label = "mo."
            case 6: label = plural ? "qtrs." : "qtr."
            default: label = "yr."
            }
        }
        var out: [JSIntlPart] = []
        if !neg { out.append(lit("in ")) }
        out.append(contentsOf: numParts)
        out.append(lit(" " + label + (neg ? " ago" : "")))
        return out
    }
    realm.defineMethod(rtp, "format", length: 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        return realm.heap.newString(utf16: intlPartsText(try relParts(realm, args, "format")))
    }
    realm.defineMethod(rtp, "formatToParts", length: 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        return realm.intlPartsArray(try relParts(realm, args, "formatToParts"))
    }
    realm.defineMethod(rtp, "resolvedOptions", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try realm.intlThis(args.this, .relativeTimeFormat, "Intl.RelativeTimeFormat.prototype.resolvedOptions")
        return realm.intlCopyOptions(res)
    }
}

extension String {
    /// Replace every occurrence of `a` by `b` (plain text, no Foundation).
    func replacingPlain(_ a: String, _ b: String) -> String {
        let parts = self.components(separatedByString: a)
        var out = parts[0]
        for p in parts.dropFirst() { out += b + p }
        return out
    }
}
