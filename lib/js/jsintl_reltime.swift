// Intl.RelativeTimeFormat (ECMA-402 §18) with CLDR date fields (T12 Intl
// part 2b; moved here from jsintl_date.swift). Patterns are
// "dates/fields/<unit>[-short|-narrow]/relativeTime-type-<future|past>/
// relativeTimePattern-count-<plural>" and, for numeric "auto",
// "dates/fields/<unit>/relative-type-<n>"; numbers go through
// NumberFormat with the locale's numbering system. Without a data file,
// en's patterns.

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

let jsIntlRelativeUnitNames = ["second", "minute", "hour", "day", "week", "month", "quarter", "year"]

extension JSRealm {
    /// en patterns without data: (future, past) for a unit and style.
    func intlRelativeBuiltin(_ u: Int, _ style: String, plural: Bool) -> (String, String) {
        let unit = jsIntlRelativeUnitNames[u]
        var label: String
        if style == "long" { label = unit + (plural ? "s" : "") } else {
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
        return ("in {0} " + label, "{0} " + label + " ago")
    }

    func intlRelativeParts(_ res: JSValue, _ value: Double, _ u: Int) -> [JSIntlPart] {
        let style = heap.intlRawString(res, "style")
        let auto = heap.intlRawString(res, "numeric") == "auto"
        let locale = heap.intlRawString(res, "locale", "en")
        let loc = intlDataLocale(locale)
        let unitName = jsIntlRelativeUnitNames[u]
        let field = "dates/fields/" + unitName + (style == "long" ? "" : "-" + style) + "/"
        let longField = "dates/fields/" + unitName + "/"
        let data = intlData
        func get(_ k: String) -> String? { data?.localeValue(loc, field + k) ?? data?.localeValue(loc, longField + k) }
        if auto {
            // ToString(value) names the relative-type entry ("-1", "0", "1", ...).
            let key: String? = value == jsFloor(value) && value.magnitude <= 3 ? String(Int(value)) : nil
            if let k = key {
                if data != nil, let s = get("relative-type-" + k) { return [JSIntlPart(type: "literal", text: intlU16(s))] }
                if data == nil, let s = jsIntlRelativeBuiltinAuto(u, Int(value), style) { return [JSIntlPart(type: "literal", text: intlU16(s))] }
            }
        }
        let past = value < 0 || (value == 0 && value.sign == .minus)
        var o = JSIntlNumberOptions()
        o.locale = locale
        o.dataLocale = loc
        o.numberingSystem = heap.intlRawString(res, "numberingSystem", "latn")
        var v = jsIntlValueOfDouble(value.magnitude)
        v.negative = false
        var numParts = intlNumberParts(v, o)
        for i in 0..<numParts.count { numParts[i].unit = unitName }
        let pieces = jsIntlNumberBody(v, o, intlNumberLocale(o))
        let (ip, fp) = jsIntlRawDigits(pieces.raw, minInt: 1)
        let cat = jsIntlPluralSelect(jsIntlPluralOperands(ip, fp, 0), data, loc)
        var pattern: String
        if data != nil {
            let tl = past ? "relativeTime-type-past/relativeTimePattern-count-" : "relativeTime-type-future/relativeTimePattern-count-"
            pattern = get(tl + cat) ?? get(tl + "other") ?? "{0}"
        } else {
            let b = intlRelativeBuiltin(u, style, plural: value.magnitude != 1)
            pattern = past ? b.1 : b.0
        }
        return jsIntlApplyPattern(pattern, [numParts])
    }
}

/// en "auto" phrases without data.
func jsIntlRelativeBuiltinAuto(_ u: Int, _ v: Int, _ style: String) -> String? {
    if v == 0 {
        switch u {
        case 0: return "now"
        case 1: return "this minute"
        case 2: return "this hour"
        default: break
        }
    }
    let special: [Int: [String]] = [
        3: ["yesterday", "today", "tomorrow"], 7: ["last year", "this year", "next year"],
        5: ["last month", "this month", "next month"], 4: ["last week", "this week", "next week"],
        6: ["last quarter", "this quarter", "next quarter"],
    ]
    guard let names = special[u], v >= -1 && v <= 1 else { return nil }
    var s = names[v + 1]
    if style != "long" {
        s = s.replacingPlain("quarter", "qtr.").replacingPlain("month", "mo.").replacingPlain("week", "wk.").replacingPlain("year", "yr.")
    }
    return s
}

func jsInstallIntlRelativeTime(_ realm: JSRealm, _ intl: JSValue) {
    let heap = realm.heap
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
            JSIntlKeySpec(key: "nu", values: [nil] + jsIntlNumberingSystems, option: numbering.map { .some($0) } ?? nil),
        ], available: realm.intlAvailable)
        let style = try realm.intlGetString(opts, "style", ["long", "short", "narrow"]) ?? "long"
        let numeric = try realm.intlGetString(opts, "numeric", ["always", "auto"]) ?? "always"
        var nu = (r.values["nu"] ?? nil) ?? ""
        if nu.isEmpty { nu = realm.intlDefaultNumberingSystem(realm.intlDataLocale(r.locale)) }
        let res = realm.heap.newObject(proto: realm.objectPrototype)
        _ = realm.heap.root(res)
        realm.intlDefine(res, "locale", r.locale)
        realm.intlDefine(res, "style", style)
        realm.intlDefine(res, "numeric", numeric)
        realm.intlDefine(res, "numberingSystem", nu)
        return realm.intlNew(proto: proto, kind: .relativeTimeFormat, resolved: res)
    }
    func relParts(_ realm: JSRealm, _ args: JSArgs, _ name: String) throws(JSThrow) -> [JSIntlPart] {
        let res = try realm.intlThis(args.this, .relativeTimeFormat, "Intl.RelativeTimeFormat.prototype." + name)
        let value = try realm.toNumber(args[0])
        let unitStr = realm.heap.swiftString(try realm.toStringValue(args[1]))
        guard value.isFinite else { throw realm.throwRangeError("Value need to be finite number for Intl.RelativeTimeFormat.prototype." + name + "()") }
        guard let u = jsIntlRelativeUnit(unitStr) else { throw realm.throwRangeError("Invalid unit argument for " + name + "() '" + unitStr + "'") }
        return realm.intlRelativeParts(res, value, u)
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
