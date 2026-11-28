// Intl.PluralRules and CLDR plural rules (ECMA-402 §17; T12 Intl part 2b).
//
// Rules are the data file's "plurals/cardinal/<category>" and
// "plurals/ordinal/<category>" strings (CLDR syntax: "v = 0 and i % 10 =
// 2..4 and i % 100 != 12..14 @integer ..."), evaluated from the operands of
// the formatted number (UTS 35: n i v w f t c/e). Rules are parsed on each
// use: they are a few dozen bytes. PluralRules.selectRange uses the
// "pluralRanges/<start>-<end>" data. Without a data file: en's rules.

/// A non-negative integer operand: its last nine digits, and whether it
/// has more.
struct JSIntlPluralInt {
    var low = 0
    var big = false
}

struct JSIntlPluralOperands {
    var i = JSIntlPluralInt()     // integer digits
    var nIsInt = true             // n has no nonzero fraction
    var v = 0, w = 0              // visible fraction digits, without trailing zeros
    var f = JSIntlPluralInt()     // visible fraction digits as an integer
    var t = JSIntlPluralInt()     // same without trailing zeros
    var e = 0                     // compact exponent
}

func jsIntlPluralIntOf(_ ascii: ArraySlice<UInt8>) -> JSIntlPluralInt {
    var r = JSIntlPluralInt()
    var lead = ascii.startIndex
    while lead < ascii.endIndex && ascii[lead] == 0x30 { lead += 1 }
    let s = ascii[lead...]
    if s.count > 9 { r.big = true }
    var n = 0
    for c in s.suffix(9) { n = n * 10 + Int(c - 0x30) }
    r.low = n
    return r
}

/// Operands of a number shown as intDigits.fracDigits with compact
/// exponent e (the value is that times 10^e).
func jsIntlPluralOperands(_ intDigits: [UInt8], _ fracDigits: [UInt8], _ e: Int) -> JSIntlPluralOperands {
    var ip = intDigits, fp = fracDigits
    if e > 0 {
        // Shift the fraction into the integer part.
        for k in 0..<e { ip.append(k < fp.count ? fp[k] : 0x30) }
        fp = fp.count > e ? Array(fp[e...]) : []
    }
    var o = JSIntlPluralOperands()
    o.i = jsIntlPluralIntOf(ip[...])
    o.e = e
    o.v = fp.count
    var tw = fp
    while let l = tw.last, l == 0x30 { tw.removeLast() }
    o.w = tw.count
    o.f = jsIntlPluralIntOf(fp[...])
    o.t = jsIntlPluralIntOf(tw[...])
    o.nIsInt = tw.isEmpty
    return o
}

/// Evaluates one CLDR rule condition (samples after '@' ignored).
func jsIntlPluralMatches(_ rule: String, _ op: JSIntlPluralOperands) -> Bool {
    var toks: [[UInt8]] = []
    var cur: [UInt8] = []
    for c in rule.utf8 {
        if c == 0x40 { break }
        if c == 0x20 || c == 0x09 {
            if !cur.isEmpty { toks.append(cur); cur = [] }
            continue
        }
        if c == 0x3D || c == 0x25 || c == 0x2C {    // = % ,
            if !cur.isEmpty {
                if c == 0x3D && cur == [0x21] { toks.append([0x21, 0x3D]); cur = []; continue }
                toks.append(cur); cur = []
            }
            toks.append([c])
            continue
        }
        cur.append(c)
    }
    if !cur.isEmpty { toks.append(cur) }
    if toks.isEmpty { return true }
    var k = 0
    func num(_ t: [UInt8]) -> Int? {
        var n = 0
        if t.isEmpty { return nil }
        for c in t { guard c >= 0x30 && c <= 0x39 else { return nil }; n = n * 10 + Int(c - 0x30); if n > 1_000_000_000 { return nil } }
        return n
    }
    func relation() -> Bool {
        guard k < toks.count else { return false }
        let name = toks[k]; k += 1
        var mod: Int? = nil
        if k < toks.count && toks[k] == [0x25] { k += 1; if k < toks.count { mod = num(toks[k]); k += 1 } }
        var negate = false
        if k < toks.count && toks[k] == [0x21, 0x3D] { negate = true; k += 1 }
        else if k < toks.count && toks[k] == [0x3D] { k += 1 }
        // Value of the operand (as an integer when possible).
        var value = 0
        var valid = true
        switch name.first ?? 0 {
        case 0x6E:   // n
            valid = op.nIsInt && !op.i.big
            value = op.i.low
            if op.i.big, let m = mod, op.nIsInt { value = op.i.low; valid = 1_000_000_000 % m == 0 }
        case 0x69:   // i
            valid = !op.i.big
            value = op.i.low
            if op.i.big, let m = mod { valid = 1_000_000_000 % m == 0 }
        case 0x76: value = op.v
        case 0x77: value = op.w
        case 0x66:   // f
            valid = !op.f.big; value = op.f.low
            if op.f.big, let m = mod { valid = 1_000_000_000 % m == 0 }
        case 0x74:
            valid = !op.t.big; value = op.t.low
            if op.t.big, let m = mod { valid = 1_000_000_000 % m == 0 }
        case 0x63, 0x65: value = op.e
        default: valid = false
        }
        if let m = mod, m > 0 { value %= m }
        // Range list.
        var hit = false
        while k < toks.count {
            let t = toks[k]
            if let dots = t.firstIndex(of: 0x2E), dots + 1 < t.count, t[dots + 1] == 0x2E {
                let lo = num(Array(t[..<dots])) ?? 0, hi = num(Array(t[(dots + 2)...])) ?? 0
                if valid && value >= lo && value <= hi { hit = true }
            } else if let n = num(t) {
                if valid && value == n { hit = true }
            } else { break }
            k += 1
            if k < toks.count && toks[k] == [0x2C] { k += 1 } else { break }
        }
        return negate ? !hit : hit
    }
    // or-list of and-lists.
    var result = false
    var andAcc = true
    while k < toks.count {
        let r = relation()
        andAcc = andAcc && r
        if k < toks.count && toks[k] == Array("and".utf8) { k += 1; continue }
        if k < toks.count && toks[k] == Array("or".utf8) { k += 1; result = result || andAcc; andAcc = true; continue }
        break
    }
    return result || andAcc
}

let jsIntlPluralOrder = ["zero", "one", "two", "few", "many"]

/// A locale's rules from the PLRL section (every CLDR language): the
/// locale's own entry ("pt-PT"), else its language's; nil without one.
func jsIntlPluralRuleList(_ d: JSIntlData, _ loc: String, ordinal: Bool) -> [(String, String)]? {
    let t = d.list("PLRL")
    if t.count == 0 { return nil }
    let suffix = ordinal ? ":o" : ":c"
    var keys = [loc + suffix]
    if let id = JSLocaleID.parse(loc) { keys.append(id.language + suffix) }
    for k in keys {
        guard let v = t.lookup(k) else { continue }
        var out: [(String, String)] = []
        if v.isEmpty { return out }
        for item in v.components(separatedByString: "\u{3}") {
            let kv = item.components(separatedByString: "\u{2}")
            if kv.count == 2 { out.append((kv[0], kv[1])) }
        }
        return out
    }
    return loc == "und" ? [] : nil
}

/// Whether PluralRules has rules for a tag's language.
func jsIntlPluralHasRules(_ tag: String, _ data: JSIntlData?) -> Bool {
    guard let d = data, let id = JSLocaleID.parse(tag) else { return false }
    return d.list("PLRL").find(id.language + ":c") != nil
}

/// The categories a locale has (ECMA-402 order: zero one two few many other).
func jsIntlPluralCategories(_ data: JSIntlData?, _ loc: String, ordinal: Bool) -> [String] {
    guard let d = data else { return ordinal ? ["one", "two", "few", "other"] : ["one", "other"] }
    var out: [String] = []
    if let rules = jsIntlPluralRuleList(d, loc, ordinal: ordinal) {
        for c in jsIntlPluralOrder where rules.contains(where: { $0.0 == c }) { out.append(c) }
        out.append("other")
        return out
    }
    let base = ordinal ? "plurals/ordinal/" : "plurals/cardinal/"
    for c in jsIntlPluralOrder where d.localeValue(loc, base + c) != nil { out.append(c) }
    out.append("other")
    return out
}

/// PluralRuleSelect.
func jsIntlPluralSelect(_ op: JSIntlPluralOperands, _ data: JSIntlData?, _ loc: String, ordinal: Bool = false) -> String {
    guard let d = data else {
        // en built in.
        if ordinal {
            if op.v != 0 || op.i.big { return "other" }
            let n10 = op.i.low % 10, n100 = op.i.low % 100
            if n10 == 1 && n100 != 11 { return "one" }
            if n10 == 2 && n100 != 12 { return "two" }
            if n10 == 3 && n100 != 13 { return "few" }
            return "other"
        }
        return !op.i.big && op.i.low == 1 && op.v == 0 ? "one" : "other"
    }
    if let rules = jsIntlPluralRuleList(d, loc, ordinal: ordinal) {
        for c in jsIntlPluralOrder {
            for (k, r) in rules where k == c && jsIntlPluralMatches(r, op) { return c }
        }
        return "other"
    }
    let base = ordinal ? "plurals/ordinal/" : "plurals/cardinal/"
    for c in jsIntlPluralOrder {
        if let r = d.localeValue(loc, base + c), jsIntlPluralMatches(r, op) { return c }
    }
    return "other"
}

// MARK: Intl.PluralRules

extension JSRealm {
    /// PluralRules' locales: the data file's, and every language CLDR has
    /// plural rules for.
    var intlPluralAvailable: (String) -> Bool {
        let base = intlAvailable
        guard let d = intlData else { return base }
        return { (t: String) -> Bool in
            if base(t) { return true }
            guard let id = JSLocaleID.parse(t), !id.hasT, id.others.isEmpty, id.privateUse.isEmpty, id.variants.isEmpty else { return false }
            return jsIntlPluralHasRules(t, d)
        }
    }

    /// The key for a locale's plural rules: its data locale, else the tag.
    func intlPluralLocale(_ locale: String) -> String {
        let dl = intlDataLocale(locale)
        if dl != "und" { return dl }
        return JSLocaleID.parse(locale)?.withoutUnicodeExtension ?? locale
    }

    func intlPluralResolve(_ locales: JSValue, _ options: JSValue) throws(JSThrow) -> JSValue {
        let requested = try intlCanonicalizeLocales(locales)
        let opts = try intlOptions(options)
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(opts)
        _ = try intlGetString(opts, "localeMatcher", ["lookup", "best fit"])
        let type = try intlGetString(opts, "type", ["cardinal", "ordinal"]) ?? "cardinal"
        let notation = try intlGetString(opts, "notation", ["standard", "scientific", "engineering", "compact"]) ?? "standard"
        let compactDisplay = try intlGetString(opts, "compactDisplay", ["short", "long"]) ?? "short"
        let res = heap.newObject(proto: objectPrototype)
        _ = heap.root(res)
        let digitKeys = try intlSetDigitOptions(opts, res, mnfdDefault: 0, mxfdDefault: 3, notation: notation)
        let r = intlResolveLocale(requested, [], available: intlPluralAvailable)
        intlDefine(res, "locale", r.locale)
        intlDefine(res, "type", type)
        intlDefine(res, "notation", notation)
        if notation == "compact" { intlDefine(res, "compactDisplay", compactDisplay) }
        for (k, v) in digitKeys where !k.hasPrefix("|") { intlDefine(res, k, v) }
        let cats = jsIntlPluralCategories(intlData, intlPluralLocale(r.locale), ordinal: type == "ordinal")
        let arr = intlStringArray(cats)
        _ = heap.root(arr)
        _ = heap.createDataProperty(res, heap.key("pluralCategories"), arr)
        for (k, v) in digitKeys where k.hasPrefix("|") { intlDefine(res, String(k.dropFirst()), v) }
        return res
    }

    /// ResolvePlural: (category, formatted string).
    func intlPluralResolveValue(_ res: JSValue, _ x: Double) -> (String, [UInt16]) {
        if !x.isFinite { return ("other", []) }
        var o = JSIntlNumberOptions()
        o.decodeDigits(res, heap)
        o.dataLocale = intlPluralLocale(heap.intlRawString(res, "locale", "en"))
        switch heap.intlRawString(res, "notation") {
        case "scientific": o.notation = 1
        case "engineering": o.notation = 2
        case "compact": o.notation = 3
        default: o.notation = 0
        }
        o.compactLong = heap.intlRawString(res, "compactDisplay") == "long"
        o.grouping = 0
        let v = jsIntlValueOfDouble(x)
        let pieces = jsIntlNumberBody(v, o, intlNumberLocale(o))
        let (ip, fp) = jsIntlRawDigits(pieces.raw, minInt: 1)
        // e is the compact exponent only.
        let e = o.notation == 3 ? pieces.exponent : 0
        let ops = jsIntlPluralOperands(ip, fp, e)
        let cat = jsIntlPluralSelect(ops, intlData, o.dataLocale, ordinal: heap.intlRawString(res, "type") == "ordinal")
        var text = (ip + [0x2E] + fp).map { UInt16($0) }
        text.append(0x65)
        text += Array(String(pieces.exponent).utf16)
        if v.negative { text.insert(0x2D, at: 0) }
        return (cat, text)
    }
}

func jsInstallIntlPluralRules(_ realm: JSRealm, _ intl: JSValue) {
    let heap = realm.heap
    let prp = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(prp)
    realm.intlDefineClass(intl, "PluralRules", length: 0, proto: prp) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.throwTypeError("Constructor Intl.PluralRules requires 'new'") }
        let proto = try realm.intlProto(args)
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        _ = realm.heap.root(proto)
        let res = try realm.intlPluralResolve(args[0], args[1])
        return realm.intlNew(proto: proto, kind: .pluralRules, resolved: res)
    }
    realm.defineMethod(realm.intrinsic(.intlPluralRulesConstructor), "supportedLocalesOf", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let tags = try realm.intlCanonicalizeLocales(args[0])
        if !args[1].isUndefined {
            let o = try realm.intlOptions(args[1])
            let d = realm.heap.rootDepth
            defer { realm.heap.popRoots(to: d) }
            _ = realm.heap.root(o)
            _ = try realm.intlGetString(o, "localeMatcher", ["lookup", "best fit"])
        }
        return realm.intlStringArray(realm.intlSupportedLocales(tags, available: realm.intlPluralAvailable))
    }
    realm.defineMethod(prp, "select", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try realm.intlThis(args.this, .pluralRules, "Intl.PluralRules.prototype.select")
        let x = try realm.toNumber(args[0])
        return realm.string(realm.intlPluralResolveValue(res, x).0)
    }
    realm.defineMethod(prp, "selectRange", length: 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try realm.intlThis(args.this, .pluralRules, "Intl.PluralRules.prototype.selectRange")
        if args[0].isUndefined || args[1].isUndefined { throw realm.throwTypeError("start and end are required") }
        let x = try realm.toNumber(args[0])
        let y = try realm.toNumber(args[1])
        if x.isNaN || y.isNaN { throw realm.throwRangeError("Invalid range: NaN") }
        let a = realm.intlPluralResolveValue(res, x), b = realm.intlPluralResolveValue(res, y)
        if a.1 == b.1 { return realm.string(a.0) }
        var cat = b.0
        if let d = realm.intlData, realm.heap.intlRawString(res, "type") != "ordinal" {
            let loc = realm.intlPluralLocale(realm.heap.intlRawString(res, "locale", "en"))
            if let v = d.localeValue(loc, "pluralRanges/" + a.0 + "-" + b.0) { cat = v }
        }
        return realm.string(cat)
    }
    realm.defineMethod(prp, "resolvedOptions", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try realm.intlThis(args.this, .pluralRules, "Intl.PluralRules.prototype.resolvedOptions")
        let copy = realm.intlCopyOptions(res)
        // pluralCategories is a fresh array each time.
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        _ = realm.heap.root(copy)
        let cats = realm.heap.intlRaw(res, "pluralCategories")
        var items: [String] = []
        if cats.isObject, let els = realm.heap.plainDenseElements(cats) {
            for e in els where e.isString { items.append(realm.heap.swiftString(e)) }
        }
        let arr = realm.intlStringArray(items)
        _ = realm.heap.root(arr)
        _ = realm.heap.createDataProperty(copy, realm.heap.key("pluralCategories"), arr)
        return copy
    }
}
