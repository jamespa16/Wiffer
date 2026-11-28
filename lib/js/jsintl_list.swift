// Intl.ListFormat (ECMA-402 §13) with CLDR list patterns (T12 Intl part
// 2b; moved here from jsintl.swift). Patterns are
// "listPatterns/listPattern-type-<standard|or|unit>[-short|-narrow]/
// <start|middle|end|2>"; without a data file, en's.
//
// ICU's contextual conjunctions are applied for Spanish ("y" becomes "e"
// before an i-sound, "o" becomes "u" before an o-sound) and Hebrew ("ו"
// gets a hyphen before a non-Hebrew word).

extension JSRealm {
    /// StringListFromIterable: TypeError (after closing the iterator) for
    /// a non-string.
    func intlStringList(_ v: JSValue) throws(JSThrow) -> [JSValue] {
        if v.isUndefined { return [] }
        var out: [JSValue] = []
        let (it, next) = try getIterator(v)
        _ = heap.root(it); _ = heap.root(next)
        while true {
            let (done, x) = try iteratorStep(it, next)
            if done { break }
            _ = heap.root(x)
            if !x.isString {
                let err = throwTypeError("Iterable yielded " + describeForError(x) + " which is not a string")
                try iteratorCloseForThrow(it)
                throw err
            }
            out.append(x)
            if out.count > 100_000 { throw throwRangeError("Invalid list length") }
            try jsTick(out.count)
        }
        // The elements stay rooted until the caller's scope ends.
        return out
    }

    /// The four list patterns for a locale / type / style.
    func intlListPatterns(_ locale: String, type: String, style: String) -> (start: String, middle: String, end: String, two: String) {
        let t = type == "conjunction" ? "standard" : (type == "disjunction" ? "or" : "unit")
        if let d = intlData {
            let loc = intlDataLocale(locale)
            let base = "listPatterns/listPattern-type-" + t + (style == "long" ? "" : "-" + style) + "/"
            let longBase = "listPatterns/listPattern-type-" + t + "/"
            func get(_ k: String) -> String? { d.localeValue(loc, base + k) ?? d.localeValue(loc, longBase + k) }
            if let s = get("start"), let m = get("middle"), let e = get("end"), let two = get("2") { return (s, m, e, two) }
        }
        switch (t, style) {
        case ("standard", "long"): return ("{0}, {1}", "{0}, {1}", "{0}, and {1}", "{0} and {1}")
        case ("standard", "short"): return ("{0}, {1}", "{0}, {1}", "{0}, & {1}", "{0} & {1}")
        case ("standard", _): return ("{0}, {1}", "{0}, {1}", "{0}, {1}", "{0}, {1}")
        case ("or", _): return ("{0}, {1}", "{0}, {1}", "{0}, or {1}", "{0} or {1}")
        case ("unit", "narrow"): return ("{0} {1}", "{0} {1}", "{0} {1}", "{0} {1}")
        default: return ("{0}, {1}", "{0}, {1}", "{0}, {1}", "{0}, {1}")
        }
    }
}

/// Spanish / Hebrew contextual forms of the conjunction before `next`.
func jsIntlListContextual(_ pattern: String, _ lang: String, _ next: [UInt16]) -> String {
    func lower(_ u: UInt16) -> UInt16 { u >= 0x41 && u <= 0x5A ? u + 32 : u }
    if lang == "es" {
        let w = next.map(lower)
        func starts(_ s: String) -> Bool { let p = Array(s.utf16); return w.count >= p.count && Array(w[0..<p.count]) == p }
        if pattern.utf8.contains(0x79) && pattern.components(separatedByString: " y ").count == 2 {
            // "y" -> "e" before i / hi (not hia, hie, hio, hiu).
            let iSound = starts("i") || starts("\u{00ED}") || (starts("hi") && !(starts("hia") || starts("hie") || starts("hio") || starts("hiu")))
                || starts("h\u{00ED}")
            if iSound { return pattern.replacingPlain(" y ", " e ") }
        }
        if pattern.components(separatedByString: " o ").count == 2 {
            let oSound = starts("o") || starts("\u{00F3}") || starts("ho") || starts("h\u{00F3}") || starts("8")
                || (starts("11") && (w.count == 2 || (w.count > 2 && (w[2] == 0x20 || w[2] == 0x2E || w[2] == 0x2C))))
            if oSound { return pattern.replacingPlain(" o ", " u ") }
        }
    }
    if lang == "he", let f = next.first, !(f >= 0x05D0 && f <= 0x05EA) {
        return pattern.replacingPlain("\u{05D5}{1}", "\u{05D5}-{1}")
    }
    return pattern
}

/// CreatePartsFromList.
func jsIntlListPartsWith(_ items: [[UInt16]], _ p: (start: String, middle: String, end: String, two: String), lang: String) -> [JSIntlPart] {
    let n = items.count
    if n == 0 { return [] }
    let elems = items.map { [JSIntlPart(type: "element", text: $0)] }
    if n == 1 { return elems[0] }
    if n == 2 { return jsIntlApplyPattern(jsIntlListContextual(p.two, lang, items[1]), [elems[0], elems[1]]) }
    var acc = jsIntlApplyPattern(jsIntlListContextual(p.end, lang, items[n - 1]), [elems[n - 2], elems[n - 1]])
    var i = n - 3
    while i >= 0 {
        let pat = i == 0 ? p.start : p.middle
        acc = jsIntlApplyPattern(pat, [elems[i], acc])
        i -= 1
    }
    return acc
}

/// en list patterns (kept for callers without a locale).
func jsIntlListParts(_ items: [[UInt16]], type: String, style: String) -> [JSIntlPart] {
    let t = type == "conjunction" ? "standard" : (type == "disjunction" ? "or" : "unit")
    let p: (String, String, String, String)
    switch (t, style) {
    case ("standard", "long"): p = ("{0}, {1}", "{0}, {1}", "{0}, and {1}", "{0} and {1}")
    case ("standard", "short"): p = ("{0}, {1}", "{0}, {1}", "{0}, & {1}", "{0} & {1}")
    case ("or", _): p = ("{0}, {1}", "{0}, {1}", "{0}, or {1}", "{0} or {1}")
    case ("unit", "narrow"): p = ("{0} {1}", "{0} {1}", "{0} {1}", "{0} {1}")
    default: p = ("{0}, {1}", "{0}, {1}", "{0}, {1}", "{0}, {1}")
    }
    return jsIntlListPartsWith(items, p, lang: "en")
}

func jsInstallIntlList(_ realm: JSRealm, _ intl: JSValue) {
    let heap = realm.heap
    let lfp = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(lfp)
    realm.intlDefineClass(intl, "ListFormat", length: 0, proto: lfp) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.throwTypeError("Constructor Intl.ListFormat requires 'new'") }
        let proto = try realm.intlProto(args)
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        _ = realm.heap.root(proto)
        let requested = try realm.intlCanonicalizeLocales(args[0])
        let opts = try realm.intlGetOptionsObject(args[1])
        _ = realm.heap.root(opts)
        _ = try realm.intlGetString(opts, "localeMatcher", ["lookup", "best fit"])
        let r = realm.intlResolveLocale(requested, [], available: realm.intlAvailable)
        let type = try realm.intlGetString(opts, "type", ["conjunction", "disjunction", "unit"]) ?? "conjunction"
        let style = try realm.intlGetString(opts, "style", ["long", "short", "narrow"]) ?? "long"
        let res = realm.heap.newObject(proto: realm.objectPrototype)
        _ = realm.heap.root(res)
        realm.intlDefine(res, "locale", r.locale)
        realm.intlDefine(res, "type", type)
        realm.intlDefine(res, "style", style)
        return realm.intlNew(proto: proto, kind: .listFormat, resolved: res)
    }
    func listParts(_ realm: JSRealm, _ this: JSValue, _ list: JSValue, _ method: String) throws(JSThrow) -> [JSIntlPart] {
        let res = try realm.intlThis(this, .listFormat, method)
        let items = try realm.intlStringList(list)
        let locale = realm.heap.intlRawString(res, "locale", "en")
        let p = realm.intlListPatterns(locale, type: realm.heap.intlRawString(res, "type"), style: realm.heap.intlRawString(res, "style"))
        let lang = JSLocaleID.parse(locale)?.language ?? "en"
        return jsIntlListPartsWith(items.map { realm.heap.stringUnits($0) }, p, lang: lang)
    }
    realm.defineMethod(lfp, "format", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        let parts = try listParts(realm, args.this, args[0], "Intl.ListFormat.prototype.format")
        return realm.heap.newString(utf16: intlPartsText(parts))
    }
    realm.defineMethod(lfp, "formatToParts", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        let parts = try listParts(realm, args.this, args[0], "Intl.ListFormat.prototype.formatToParts")
        return realm.intlPartsArray(parts)
    }
    realm.defineMethod(lfp, "resolvedOptions", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try realm.intlThis(args.this, .listFormat, "Intl.ListFormat.prototype.resolvedOptions")
        return realm.intlCopyOptions(res)
    }
}
