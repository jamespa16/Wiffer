// Intl.Locale (ECMA-402 §14 and the Intl Locale Info proposal), JS_ROADMAP
// T12. A Locale object is an Intl object (jsintl.swift) whose resolved
// record holds "tag" ([[Locale]]) and the keyword slots ("calendar",
// "collation", "firstDayOfWeek", "hourCycle", "caseFirst", "numeric",
// "numberingSystem"); the base name parts are reparsed from the tag.
// The locale info methods read CLDR supplemental data from the Intl data
// file (CALP, HOUR, WEEK, TZRG, DFNU, RTLS/LTRS, LIKE).

/// %Intl.Locale%.[[LocaleExtensionKeys]], with the option that sets each.
let jsIntlLocaleKeys: [(key: String, slot: String)] = [
    ("ca", "calendar"), ("co", "collation"), ("fw", "firstDayOfWeek"), ("hc", "hourCycle"),
    ("kf", "caseFirst"), ("kn", "numeric"), ("nu", "numberingSystem"),
]

/// WeekdayToString.
func jsIntlWeekdayToString(_ s: String) -> String {
    switch s {
    case "0", "7": return "sun"
    case "1": return "mon"
    case "2": return "tue"
    case "3": return "wed"
    case "4": return "thu"
    case "5": return "fri"
    case "6": return "sat"
    default: return s
    }
}

/// Weekday names (mon...sun) to 1...7.
func jsIntlWeekdayNumber(_ s: String) -> Int? {
    switch s {
    case "mon": return 1
    case "tue": return 2
    case "wed": return 3
    case "thu": return 4
    case "fri": return 5
    case "sat": return 6
    case "sun": return 7
    default: return nil
    }
}

extension JSRealm {
    /// The parsed [[Locale]] of a Locale object's record.
    func intlLocaleID(_ res: JSValue) -> JSLocaleID {
        JSLocaleID.parse(heap.intlRawString(res, "tag")) ?? JSLocaleID()
    }

    /// The Intl.Locale constructor's steps 7-end for an already chosen
    /// prototype.
    func intlMakeLocale(proto: JSValue, tag tagArg: JSValue, options: JSValue) throws(JSThrow) -> JSValue {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(proto)
        guard tagArg.isString || tagArg.isObject else {
            throw throwTypeError("First argument to Intl.Locale constructor can't be empty or missing")
        }
        var tag: String
        if tagArg.isObject, heap.kind(tagArg) == .ordinary, heap.slotCount(tagArg) >= 2,
           heap.slot(tagArg, 0) == .int32(JSIntlKind.locale.rawValue) {
            tag = heap.intlRawString(heap.slot(tagArg, 1), "tag")
        } else {
            tag = heap.swiftString(try toStringValue(tagArg))
        }
        // CoerceOptionsToObject.
        let opts: JSValue = options.isUndefined ? heap.newObject(proto: .null) : try toObject(options)
        _ = heap.root(opts)
        guard let parsed = JSLocaleID.parse(tag) else { throw throwRangeError("Incorrect locale information provided") }
        var id = parsed.canonicalized(intlData)
        // UpdateLanguageId.
        func invalid(_ what: String) -> JSThrow { throwRangeError("Incorrect locale information provided (" + what + ")") }
        if let l = try intlGetString(opts, "language", []) {
            guard jsLocIsLanguage(Array(l.utf8)) else { throw invalid("language") }
            id.language = jsLocLower(l)
        }
        if let s = try intlGetString(opts, "script", []) {
            guard jsLocIsScript(Array(s.utf8)) else { throw invalid("script") }
            id.script = jsLocTitle(s)
        }
        if let r = try intlGetString(opts, "region", []) {
            guard jsLocIsRegion(Array(r.utf8)) else { throw invalid("region") }
            id.region = jsLocUpper(r)
        }
        if let v = try intlGetString(opts, "variants", []) {
            if v.isEmpty { throw invalid("variants") }
            var vs: [String] = []
            for p in jsLocLower(v).split(separator: "-", omittingEmptySubsequences: false) {
                let s = String(p)
                guard jsLocIsVariant(Array(s.utf8)), !vs.contains(s) else { throw invalid("variants") }
                vs.append(s)
            }
            id.variants = vs
        }
        // Option overrides of the keywords, in the specified order.
        var over: [String: String] = [:]
        if let c = try intlGetString(opts, "calendar", []) {
            guard jsLocIsType(c) else { throw invalid("calendar") }
            over["ca"] = c
        }
        if let c = try intlGetString(opts, "collation", []) {
            guard jsLocIsType(c) else { throw invalid("collation") }
            over["co"] = c
        }
        if let f = try intlGetString(opts, "firstDayOfWeek", []) {
            let w = jsIntlWeekdayToString(f)
            guard jsLocIsType(w) else { throw invalid("firstDayOfWeek") }
            over["fw"] = w
        }
        if let h = try intlGetString(opts, "hourCycle", ["h11", "h12", "h23", "h24"]) { over["hc"] = h }
        if let k = try intlGetString(opts, "caseFirst", ["upper", "lower", "false"]) { over["kf"] = k }
        if let n = try intlGetBool(opts, "numeric") { over["kn"] = n ? "true" : "false" }
        if let n = try intlGetString(opts, "numberingSystem", []) {
            guard jsLocIsType(n) else { throw invalid("numberingSystem") }
            over["nu"] = n
        }
        // MakeLocaleRecord.
        var values: [String: String] = [:]
        for (key, _) in jsIntlLocaleKeys {
            var value = id.keyword(key)
            if let o = over[key] {
                let v = jsIntlCanonicalUValue(key, o, intlData)
                value = v
                if let i = id.keywords.firstIndex(where: { $0.key == key }) { id.keywords[i].value = v }
                else { id.keywords.append(JSLocaleKeyword(key: key, value: v)); id.hasU = true }
            }
            if let v = value { values[key] = v }
        }
        // The base name must still be a valid id (e.g. options never make
        // the language 4 letters); canonicalize the whole tag once more.
        guard JSLocaleID.parse(id.string) != nil else { throw invalid("tag") }
        id = id.canonicalized(intlData)
        let res = heap.newObject(proto: .null)
        _ = heap.root(res)
        intlDefine(res, "tag", id.string)
        for (key, slot) in jsIntlLocaleKeys {
            if key == "kn" {
                let v = values[key]
                intlDefine(res, slot, .bool(v == "true" || v == ""))
                continue
            }
            guard let v = values[key] else { continue }
            intlDefine(res, slot, v)
        }
        return intlNew(proto: proto, kind: .locale, resolved: res)
    }

    /// RegionPreference: rg override (when `table` has data for it), the
    /// region subtag, the sd subdivision's region, the likely region, "001".
    func intlRegionPreference(_ id: JSLocaleID, _ table: JSIntlList?) -> String {
        func regionOf(_ v: String) -> String? {
            let b = Array(v.utf8)
            if b.count >= 3 && jsLocDigit(b[0]) && jsLocDigit(b[1]) && jsLocDigit(b[2]) { return String(decoding: b[0..<3], as: UTF8.self) }
            if b.count >= 2 && jsLocAlpha(b[0]) && jsLocAlpha(b[1]) { return jsLocUpper(String(decoding: b[0..<2], as: UTF8.self)) }
            return nil
        }
        if let rg = id.keyword("rg"), let r = regionOf(rg) {
            if table == nil || table!.find(r) != nil { return r }
        }
        if !id.region.isEmpty { return id.region }
        if let sd = id.keyword("sd"), let r = regionOf(sd) { return r }
        let m = id.base.maximized(intlData)
        if !m.region.isEmpty { return m.region }
        return "001"
    }

    func intlStringArray(_ items: [String]) -> JSValue {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        var vals: [JSValue] = []
        for t in items { let v = heap.newString(t); _ = heap.root(v); vals.append(v) }
        return heap.newArray(proto: arrayPrototype, elements: vals)
    }
}

func jsInstallIntlLocale(_ realm: JSRealm, _ intl: JSValue) {
    let heap = realm.heap
    let lop = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(lop)
    realm.intlDefineClass(intl, "Locale", length: 1, proto: lop, supportedLocalesOf: false) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.throwTypeError("Constructor Intl.Locale requires 'new'") }
        let proto = try realm.intlProto(args)
        return try realm.intlMakeLocale(proto: proto, tag: args[0], options: args[1])
    }
    func this(_ realm: JSRealm, _ args: JSArgs, _ name: String) throws(JSThrow) -> JSValue {
        try realm.intlThis(args.this, .locale, "Intl.Locale.prototype." + name)
    }
    realm.defineGetter(lop, "baseName") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try this(realm, args, "baseName")
        return realm.string(realm.intlLocaleID(res).base.string)
    }
    for (_, slot) in jsIntlLocaleKeys {
        realm.defineGetter(lop, slot) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let res = try this(realm, args, slot)
            return realm.heap.intlRaw(res, slot)
        }
    }
    realm.defineGetter(lop, "language") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try this(realm, args, "language")
        return realm.string(realm.intlLocaleID(res).language)
    }
    realm.defineGetter(lop, "script") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let s = realm.intlLocaleID(try this(realm, args, "script")).script
        return s.isEmpty ? .undefined : realm.string(s)
    }
    realm.defineGetter(lop, "region") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let r = realm.intlLocaleID(try this(realm, args, "region")).region
        return r.isEmpty ? .undefined : realm.string(r)
    }
    realm.defineGetter(lop, "variants") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let v = realm.intlLocaleID(try this(realm, args, "variants")).variants
        return v.isEmpty ? .undefined : realm.string(v.joined(separator: "-"))
    }
    realm.defineMethod(lop, "toString", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        realm.heap.intlRaw(try this(realm, args, "toString"), "tag")
    }
    func reshaped(_ realm: JSRealm, _ args: JSArgs, _ name: String, _ f: (JSLocaleIDBase, JSIntlData?) -> JSLocaleIDBase) throws(JSThrow) -> JSValue {
        let res = try this(realm, args, name)
        var id = realm.intlLocaleID(res)
        id.base = f(id.base, realm.intlData)
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        let s = realm.heap.newString(id.string)
        _ = realm.heap.root(s)
        return try realm.intlMakeLocale(proto: lop, tag: s, options: .undefined)
    }
    realm.defineMethod(lop, "maximize", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try reshaped(realm, args, "maximize") { b, d in b.maximized(d) }
    }
    realm.defineMethod(lop, "minimize", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        try reshaped(realm, args, "minimize") { b, d in b.minimized(d) }
    }
    // ------------------------------------------------------ locale info
    realm.defineMethod(lop, "getCalendars", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try this(realm, args, "getCalendars")
        let c = realm.heap.intlRaw(res, "calendar")
        if c.isString { return realm.intlStringArray([realm.heap.swiftString(c)]) }
        let id = realm.intlLocaleID(res)
        guard let d = realm.intlData else { return realm.intlStringArray(["gregory"]) }
        let t = d.list("CALP")
        let r = realm.intlRegionPreference(id, t)
        let v = t.lookup(r) ?? t.lookup("001") ?? "gregory"
        return realm.intlStringArray(v.split(separator: " ").map { String($0) })
    }
    realm.defineMethod(lop, "getCollations", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try this(realm, args, "getCollations")
        let c = realm.heap.intlRaw(res, "collation")
        if c.isString { return realm.intlStringArray([realm.heap.swiftString(c)]) }
        // T12 part 2b: the language's tailorings plus emoji and eor.
        return realm.intlStringArray(jsIntlCollationsFor(realm.intlLocaleID(res).base.string, realm.intlData))
    }
    realm.defineMethod(lop, "getHourCycles", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try this(realm, args, "getHourCycles")
        let c = realm.heap.intlRaw(res, "hourCycle")
        if c.isString { return realm.intlStringArray([realm.heap.swiftString(c)]) }
        let id = realm.intlLocaleID(res)
        guard let d = realm.intlData else { return realm.intlStringArray(["h12"]) }
        let t = d.list("HOUR")
        let r = realm.intlRegionPreference(id, t)
        let v = t.lookup(id.language + "-" + r) ?? t.lookup(r) ?? t.lookup("001") ?? "h"
        var hc = "h12"
        switch v.utf8.first {
        case 0x48: hc = "h23"   // H
        case 0x4B: hc = "h11"   // K
        case 0x6B: hc = "h24"   // k
        default: hc = "h12"
        }
        return realm.intlStringArray([hc])
    }
    realm.defineMethod(lop, "getNumberingSystems", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try this(realm, args, "getNumberingSystems")
        let c = realm.heap.intlRaw(res, "numberingSystem")
        if c.isString { return realm.intlStringArray([realm.heap.swiftString(c)]) }
        let id = realm.intlLocaleID(res)
        var nu = "latn"
        if let d = realm.intlData {
            let t = d.list("DFNU")
            let base = JSLocaleIDBase(language: id.language, script: id.script, region: id.region, variants: [])
            if let found = jsIntlBestAvailable(base.string, { t.find($0) != nil }), let v = t.lookup(found) { nu = v }
        }
        return realm.intlStringArray([nu])
    }
    realm.defineMethod(lop, "getTimeZones", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try this(realm, args, "getTimeZones")
        let id = realm.intlLocaleID(res)
        if id.region.isEmpty { return .undefined }
        guard let d = realm.intlData else { return realm.intlStringArray([]) }
        let zones = d.list("TZRG").lookup(id.region) ?? ""
        return realm.intlStringArray(zones.split(separator: " ").map { String($0) })
    }
    realm.defineMethod(lop, "getTextInfo", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try this(realm, args, "getTextInfo")
        let id = realm.intlLocaleID(res)
        var script = id.script
        if script.isEmpty { script = id.base.maximized(realm.intlData).script }
        var dir: JSValue = .undefined
        if let d = realm.intlData, !script.isEmpty {
            if d.list("RTLS").find(script) != nil { dir = realm.string("rtl") }
            else if d.list("LTRS").find(script) != nil { dir = realm.string("ltr") }
        } else if realm.intlData == nil {
            dir = realm.string("ltr")
        }
        let dd = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: dd) }
        _ = realm.heap.root(dir)
        let o = realm.heap.newObject(proto: realm.objectPrototype)
        _ = realm.heap.root(o)
        realm.intlDefine(o, "direction", dir)
        return o
    }
    realm.defineMethod(lop, "getWeekInfo", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try this(realm, args, "getWeekInfo")
        let id = realm.intlLocaleID(res)
        var fields = ["sun", "1", "sat", "sun"]
        if let d = realm.intlData {
            let t = d.list("WEEK")
            let r = realm.intlRegionPreference(id, t)
            if let v = t.lookup(r) ?? t.lookup("001") { fields = v.split(separator: " ").map { String($0) } }
        }
        guard fields.count == 4 else { throw realm.throwTypeError("bad week data") }
        var first = jsIntlWeekdayNumber(fields[0]) ?? 7
        let fw = realm.heap.intlRaw(res, "firstDayOfWeek")
        if fw.isString, let n = jsIntlWeekdayNumber(realm.heap.swiftString(fw)) { first = n }
        var weekend: [Int] = []
        if let a = jsIntlWeekdayNumber(fields[2]), let b = jsIntlWeekdayNumber(fields[3]) {
            var x = a
            for _ in 0..<7 {
                weekend.append(x)
                if x == b { break }
                x = x % 7 + 1
            }
        }
        weekend.sort()
        let dd = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: dd) }
        let o = realm.heap.newObject(proto: realm.objectPrototype)
        _ = realm.heap.root(o)
        realm.intlDefine(o, "firstDay", .int32(Int32(first)))
        let arr = realm.heap.newArray(proto: realm.arrayPrototype, elements: weekend.map { .int32(Int32($0)) })
        _ = realm.heap.root(arr)
        realm.intlDefine(o, "weekend", arr)
        return o
    }
}
