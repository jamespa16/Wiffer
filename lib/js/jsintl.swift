// A minimal `Intl` (ROADMAP Phase 9E item 6): libraries call it unguarded,
// so it has to exist and behave for en-US. Files:
//   jsintl.swift          this file: the Intl namespace, option reading,
//                         Intl.ListFormat
//   jsintl_locale.swift   language tags: parsing, canonicalization, likely
//                         subtags, ResolveLocale / LookupMatcher (T12)
//   jsintl_localeinfo.swift  Intl.Locale (T12)
//   jsintl_data.swift     the Intl data file (CLDR + tzdata, T12)
//   jsintl_number.swift   Intl.NumberFormat, Intl.PluralRules,
//                         Number/BigInt toLocaleString
//   jsintl_date.swift     time zones, Intl.RelativeTimeFormat
//   jsintl_dtf.swift      Intl.DateTimeFormat, Date and Temporal
//                         toLocale*String (T12 part 2a)
//   jsintl_dtf_data.swift DateTimeFormat patterns from CLDR (T12 part 2a)
//   jsintl_collator.swift Intl.Collator, String.prototype.localeCompare
//
// Scope. The formatters have English data only: a requested locale whose
// language is "en" resolves to itself (the formatting is en-US), anything
// else falls back to "en-US" (supportedLocalesOf lists only the English
// ones); later T12 parts move each service to the data file's locales
// (the `available` hook of intlResolveLocale). Time zones: everything in
// IANA tzdata with the data file (jstemporal_tz.swift). No calendars other
// than gregory, no numbering systems other than latn.
//
// Objects. An Intl object is an ordinary object whose slots are
// [tag (int32, JSIntlKind), resolved options object, ...]. The resolved
// options object is exactly what resolvedOptions() returns (a copy); the
// format code decodes it into a Swift struct on every call (cheap) so
// there is no side table to free. Native code reads it with
// `heap.intlRaw`, which never runs JS.
//
// API (JSRealm): intlNumberFormatString(x, locales, options) and friends
// are used by the toLocale* methods; jsInstallIntl installs everything
// (one line in installBuiltins).

enum JSIntlKind: Int32 {
    case numberFormat = 0x1A01, dateTimeFormat, pluralRules, collator, relativeTimeFormat, listFormat, locale
}

/// A formatted piece: type ("integer", "literal", ...) and text.
struct JSIntlPart {
    var type: String
    var text: [UInt16]
    /// RelativeTimeFormat number parts carry their unit.
    var unit: String = ""
    /// Range parts (formatRangeToParts) carry their source. T12 part 2a.
    var source: String = ""
}

@inline(__always) func intlU16(_ s: String) -> [UInt16] { Array(s.utf16) }

func intlPartsText(_ parts: [JSIntlPart]) -> [UInt16] {
    var out: [UInt16] = []
    for p in parts { out.append(contentsOf: p.text) }
    return out
}

extension JSHeap {
    /// An own data property of one of our resolved-options objects (no JS).
    func intlRaw(_ o: JSValue, _ name: String) -> JSValue {
        if case .value(let v) = getProperty(o, key(name)) { return v }
        return .undefined
    }
    func intlRawString(_ o: JSValue, _ name: String, _ dflt: String = "") -> String {
        let v = intlRaw(o, name)
        return v.isString ? swiftString(v) : dflt
    }
    func intlRawInt(_ o: JSValue, _ name: String, _ dflt: Int = 0) -> Int {
        let v = intlRaw(o, name)
        return v.isNumber ? Int(v.numberValue) : dflt
    }
    func intlRawBool(_ o: JSValue, _ name: String, _ dflt: Bool = false) -> Bool {
        let v = intlRaw(o, name)
        return v.isBool ? v.boolValue : dflt
    }
}

extension JSRealm {
    // MARK: Objects

    func intlNew(proto: JSValue, kind: JSIntlKind, resolved: JSValue) -> JSValue {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(proto); _ = heap.root(resolved)
        let o = heap.newObject(proto: proto)
        heap.setSlots(o, [.int32(kind.rawValue), resolved, .undefined, .undefined])
        return o
    }

    /// `this` check: returns the resolved options object.
    func intlThis(_ v: JSValue, _ kind: JSIntlKind, _ method: String) throws(JSThrow) -> JSValue {
        if v.isObject, heap.kind(v) == .ordinary, heap.slotCount(v) >= 2,
           heap.slot(v, 0) == .int32(kind.rawValue) {
            return heap.slot(v, 1)
        }
        throw throwTypeError("Method " + method + " called on incompatible receiver " + describeForError(v))
    }

    /// The prototype for `new Intl.X` (honours new.target).
    func intlProto(_ args: JSArgs) throws(JSThrow) -> JSValue {
        let nt = args.isConstruct ? args.newTarget : args.callee
        let p = try getV(nt, heap.names.prototype)
        if p.isObject { return p }
        return try getV(args.callee, heap.names.prototype)
    }

    // MARK: Options

    func intlOptions(_ v: JSValue) throws(JSThrow) -> JSValue {
        if v.isUndefined { return heap.newObject(proto: .null) }
        if v.isNull { throw throwTypeError("Cannot convert undefined or null to object") }
        return try toObject(v)
    }

    /// GetOption for strings: nil when absent; RangeError when not allowed.
    func intlGetString(_ o: JSValue, _ name: String, _ allowed: [String]) throws(JSThrow) -> String? {
        let v = try getV(o, heap.key(name))
        if v.isUndefined { return nil }
        let s = heap.swiftString(try toStringValue(v))
        if !allowed.isEmpty && !allowed.contains(s) {
            throw throwRangeError("Value " + s + " out of range for Intl options property " + name)
        }
        return s
    }

    func intlGetBool(_ o: JSValue, _ name: String) throws(JSThrow) -> Bool? {
        let v = try getV(o, heap.key(name))
        if v.isUndefined { return nil }
        return heap.toBoolean(v)
    }

    /// GetNumberOption: nil when absent; RangeError outside min...max.
    func intlGetNumber(_ o: JSValue, _ name: String, _ lo: Int, _ hi: Int) throws(JSThrow) -> Int? {
        let v = try getV(o, heap.key(name))
        if v.isUndefined { return nil }
        let d = try toNumber(v)
        if d.isNaN || d < Double(lo) || d > Double(hi) { throw throwRangeError(name + " value is out of range.") }
        return Int(jsFloor(d))
    }

    func intlDefine(_ o: JSValue, _ name: String, _ v: JSValue) {
        _ = heap.createDataProperty(o, heap.key(name), v)
    }
    func intlDefine(_ o: JSValue, _ name: String, _ s: String) {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(o)
        let v = heap.newString(s)
        _ = heap.root(v)
        _ = heap.createDataProperty(o, heap.key(name), v)
    }

    // MARK: Locales

    /// CanonicalizeLocaleList (strings or an array-like of them).
    func intlCanonicalizeLocales(_ v: JSValue) throws(JSThrow) -> [String] {
        if v.isUndefined { return [] }
        var tags: [String] = []
        if v.isString {
            tags.append(try intlCanonTag(heap.swiftString(v)))
            return tags
        }
        if v.isNull { throw throwTypeError("Cannot convert undefined or null to object") }
        let o = try toObject(v)
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(o)
        if heap.kind(o) == .ordinary && heap.slotCount(o) >= 2 && heap.slot(o, 0) == .int32(JSIntlKind.locale.rawValue) {
            return [heap.swiftString(heap.intlRaw(heap.slot(o, 1), "tag"))]
        }
        let n = try toLength(try getV(o, heap.names.length))
        var i = 0
        while i < n && i < 1000 {
            let k = try toPropertyKey(.number(i))
            if try objHas(o, k) {
                let e = try getV(o, k)
                guard e.isString || e.isObject else { throw throwTypeError("Language ID should be string or object.") }
                if e.isObject && heap.kind(e) == .ordinary && heap.slotCount(e) >= 2 && heap.slot(e, 0) == .int32(JSIntlKind.locale.rawValue) {
                    let t = heap.swiftString(heap.intlRaw(heap.slot(e, 1), "tag"))
                    if !tags.contains(t) { tags.append(t) }
                    i += 1
                    continue
                }
                let s = e.isString ? e : try toStringValue(e)
                _ = heap.root(s)
                let t = try intlCanonTag(heap.swiftString(s))
                if !tags.contains(t) { tags.append(t) }
            }
            i += 1
        }
        return tags
    }

    /// The resolved locale of a service with no extension keys (ResolveLocale
    /// over English, the engine's built-in data).
    func intlLocale(_ locales: JSValue) throws(JSThrow) -> String {
        intlResolveLocale(try intlCanonicalizeLocales(locales), []).locale
    }

    func intlSupportedLocalesOf(_ locales: JSValue, _ options: JSValue) throws(JSThrow) -> JSValue {
        let tags = try intlCanonicalizeLocales(locales)
        if !options.isUndefined {
            let o = try intlOptions(options)
            _ = try intlGetString(o, "localeMatcher", ["lookup", "best fit"])
        }
        return intlStringArray(intlSupportedLocales(tags))
    }

    /// Install `Intl.<name>` as a constructor with `prototype`; the prototype
    /// gets @@toStringTag "Intl.<name>" and supportedLocalesOf is a static.
    @discardableResult
    func intlDefineClass(_ intl: JSValue, _ name: String, length: Int, proto: JSValue, supportedLocalesOf: Bool = true,
                         _ fn: @escaping JSNativeFunction) -> JSValue {
        let r = heap.root(intl)
        _ = heap.root(proto)
        let f = newNativeFunction(registerNative(name, length: length, fn), constructor: true)
        _ = heap.root(f)
        _ = heap.defineOwnProperty(f, heap.names.prototype, .data(proto, []))
        _ = heap.defineOwnProperty(proto, heap.names.constructor, .data(f, [.writable, .configurable]))
        _ = heap.defineOwnProperty(proto, .symbol(heap.symbolsWellKnown.toStringTag.handle),
                                   .data(string("Intl." + name), [.configurable]))
        _ = heap.defineOwnProperty(intl, heap.key(name), .data(f, [.writable, .configurable]))
        if supportedLocalesOf {
            defineMethod(f, "supportedLocalesOf", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
                try realm.intlSupportedLocalesOf(args[0], args[1])
            }
        }
        heap.popRoots(to: r.slot)
        return f
    }
}

// MARK: Install

func jsInstallIntl(_ realm: JSRealm) {
    let heap = realm.heap
    let intl = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(intl)
    _ = heap.defineOwnProperty(intl, .symbol(heap.symbolsWellKnown.toStringTag.handle),
                               .data(realm.string("Intl"), [.configurable]))
    realm.defineGlobal("Intl", intl)
    realm.defineMethod(intl, "getCanonicalLocales", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        realm.intlStringArray(try realm.intlCanonicalizeLocales(args[0]))
    }
    realm.defineMethod(intl, "supportedValuesOf", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let k = realm.heap.swiftString(try realm.toStringValue(args[0]))
        // What the services accept (each service's list is its hook).
        var items: [String]
        switch k {
        case "calendar": items = jsIntlDateCalendars.compactMap { $0 }
        case "collation": items = jsIntlCollatorCollations
        case "currency": items = jsIntlCurrencies(realm.intlData)
        case "numberingSystem": items = jsIntlNumberingSystems.compactMap { $0 }
        case "timeZone": items = jstPrimaryZones(realm.intlData)
        case "unit": items = jsIntlUnitNames()
        default: throw realm.throwRangeError("Invalid key : " + k)
        }
        return realm.intlStringArray(items)
    }
    jsInstallIntlNumber(realm, intl)
    jsInstallIntlDateTimeFormat(realm, intl)   // T12 Intl part 2a (jsintl_dtf.swift)
    jsInstallIntlDate(realm, intl)
    jsInstallIntlCollator(realm, intl)
    jsInstallIntlMisc(realm, intl)
    jsInstallIntlLocale(realm, intl)
}

/// ISO 4217 codes (the data file's list; a short built-in one without it).
func jsIntlCurrencies(_ data: JSIntlData?) -> [String] {
    if let d = data {
        let l = d.list("CURR")
        if l.count > 0 {
            var out: [String] = []
            var i = 0
            while i < l.count { out.append(l.string(i)); i += 1 }
            return out
        }
    }
    return ["AUD", "BRL", "CAD", "CHF", "CNY", "EUR", "GBP", "INR", "JPY", "KRW", "MXN", "USD"]
}

// MARK: ListFormat

extension JSRealm {
    /// Strings of an iterable (ListFormat): TypeError for non-strings.
    func intlStringList(_ v: JSValue) throws(JSThrow) -> [JSValue] {
        if v.isUndefined { return [] }
        let d = heap.rootDepth
        var out: [JSValue] = []
        let (it, next) = try getIterator(v)
        _ = heap.root(it); _ = heap.root(next)
        while true {
            let (done, x) = try iteratorStep(it, next)
            if done { break }
            _ = heap.root(x)
            if !x.isString {
                heap.popRoots(to: d)
                throw throwTypeError("Iterable yielded " + describeForError(x) + " which is not a string")
            }
            out.append(x)
            if out.count > 100_000 { heap.popRoots(to: d); throw throwRangeError("Invalid list length") }
        }
        // The elements stay rooted until the caller's scope ends.
        return out
    }
}

func jsInstallIntlMisc(_ realm: JSRealm, _ intl: JSValue) {
    let heap = realm.heap
    // ---------------------------------------------------------- ListFormat
    let lfp = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(lfp)
    realm.intlDefineClass(intl, "ListFormat", length: 0, proto: lfp) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.throwTypeError("Constructor Intl.ListFormat requires 'new'") }
        let proto = try realm.intlProto(args)
        let loc = try realm.intlLocale(args[0])
        let opts = try realm.intlOptions(args[1])
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        _ = realm.heap.root(opts)
        let type = try realm.intlGetString(opts, "type", ["conjunction", "disjunction", "unit"]) ?? "conjunction"
        let style = try realm.intlGetString(opts, "style", ["long", "short", "narrow"]) ?? "long"
        let res = realm.heap.newObject(proto: realm.objectPrototype)
        _ = realm.heap.root(res)
        realm.intlDefine(res, "locale", loc)
        realm.intlDefine(res, "type", type)
        realm.intlDefine(res, "style", style)
        return realm.intlNew(proto: proto, kind: .listFormat, resolved: res)
    }
    func listParts(_ realm: JSRealm, _ this: JSValue, _ list: JSValue, _ method: String) throws(JSThrow) -> [JSIntlPart] {
        let res = try realm.intlThis(this, .listFormat, method)
        let items = try realm.intlStringList(list)
        let type = realm.heap.intlRawString(res, "type")
        let style = realm.heap.intlRawString(res, "style")
        return jsIntlListParts(items.map { realm.heap.stringUnits($0) }, type: type, style: style)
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

/// en list patterns.
func jsIntlListParts(_ items: [[UInt16]], type: String, style: String) -> [JSIntlPart] {
    var parts: [JSIntlPart] = []
    let n = items.count
    for (i, it) in items.enumerated() {
        if i > 0 {
            var sep: String
            if i == n - 1 {
                switch type {
                case "conjunction":
                    sep = style == "long" ? (n == 2 ? " and " : ", and ") : style == "short" ? (n == 2 ? " & " : ", & ") : (n == 2 ? ", " : ", ")
                case "disjunction": sep = n == 2 ? " or " : ", or "
                default: sep = style == "narrow" ? " " : ", "
                }
            } else {
                sep = type == "unit" && style == "narrow" ? " " : ", "
            }
            parts.append(JSIntlPart(type: "literal", text: intlU16(sep)))
        }
        parts.append(JSIntlPart(type: "element", text: it))
    }
    return parts
}

extension JSRealm {
    /// [{type, value}, ...] as a JS array.
    func intlPartsArray(_ parts: [JSIntlPart]) -> JSValue {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        var objs: [JSValue] = []
        for p in parts {
            let o = heap.newObject(proto: objectPrototype)
            _ = heap.root(o)
            let t = heap.newString(p.type)
            _ = heap.root(t)
            let v = heap.newString(utf16: p.text)
            _ = heap.root(v)
            _ = heap.createDataProperty(o, heap.key("type"), t)
            _ = heap.createDataProperty(o, heap.key("value"), v)
            if !p.unit.isEmpty {
                let u = heap.newString(p.unit)
                _ = heap.root(u)
                _ = heap.createDataProperty(o, heap.key("unit"), u)
            }
            if !p.source.isEmpty {
                let s = heap.newString(p.source)
                _ = heap.root(s)
                _ = heap.createDataProperty(o, heap.key("source"), s)
            }
            objs.append(o)
        }
        return heap.newArray(proto: arrayPrototype, elements: objs)
    }

    /// A fresh plain copy of a resolved-options object (resolvedOptions()).
    func intlCopyOptions(_ res: JSValue) -> JSValue {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        let o = heap.newObject(proto: objectPrototype)
        _ = heap.root(o)
        for k in heap.ownKeys(res) {
            if case .value(let v) = heap.getProperty(res, k) { _ = heap.createDataProperty(o, k, v) }
        }
        return o
    }
}
