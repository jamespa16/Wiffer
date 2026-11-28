// Shared Intl helpers added by T12 Intl part 2b (JS_ROADMAP): locale
// availability against the data file, the data locale of a resolved
// locale, the Intl class intrinsics (cross-realm prototypes), the legacy
// constructed-object protocol (%Intl%.[[FallbackSymbol]]), option getters
// with ECMA-402's exact semantics and the CLDR pattern helpers.

/// (name, constructor intrinsic, prototype intrinsic) of every Intl class:
/// intlDefineClass records them, intlProto uses them for
/// GetPrototypeFromConstructor's realm-correct default.
let jsIntlClassIntrinsics: [(String, JSIntrinsic, JSIntrinsic)] = [
    ("Collator", .intlCollatorConstructor, .intlCollatorPrototype),
    ("DateTimeFormat", .intlDateTimeFormatConstructor, .intlDateTimeFormatPrototype),
    ("DisplayNames", .intlDisplayNamesConstructor, .intlDisplayNamesPrototype),
    ("DurationFormat", .intlDurationFormatConstructor, .intlDurationFormatPrototype),
    ("ListFormat", .intlListFormatConstructor, .intlListFormatPrototype),
    ("Locale", .intlLocaleConstructor, .intlLocalePrototype),
    ("NumberFormat", .intlNumberFormatConstructor, .intlNumberFormatPrototype),
    ("PluralRules", .intlPluralRulesConstructor, .intlPluralRulesPrototype),
    ("RelativeTimeFormat", .intlRelativeTimeFormatConstructor, .intlRelativeTimeFormatPrototype),
    ("Segmenter", .intlSegmenterConstructor, .intlSegmenterPrototype),
]

/// Decoded-data caches, one per loaded data file (JSIntlData.cache2b). Each
/// map is bounded: past 512 entries it starts over.
final class JSIntlCache2b {
    var numberLocales: [String: JSIntlNumberLocale] = [:]
    var symbolOrSeparator: [UInt32: Bool] = [:]
    var dataLocales: [String: String] = [:]

    func bound() {
        if numberLocales.count > 512 { numberLocales = [:] }
        if symbolOrSeparator.count > 512 { symbolOrSeparator = [:] }
        if dataLocales.count > 512 { dataLocales = [:] }
    }
}

// MARK: Locale availability

/// The CLDR locale of the data file that holds a tag's data (nil when the
/// set has none): the tag's language with its script (explicit, or the
/// likely one when it differs from the language's default, so zh-TW is
/// zh-Hant) and region, then less specific. Unicode extensions, variants
/// and private use are ignored.
func jsIntlDataLocale(_ tag: String, _ data: JSIntlData?) -> String? {
    guard let d = data else { return nil }
    if let v = d.cache2b.dataLocales[tag] { return v.isEmpty ? nil : v }
    let r = jsIntlDataLocaleUncached(tag, d)
    d.cache2b.bound()
    d.cache2b.dataLocales[tag] = r ?? ""
    return r
}

func jsIntlDataLocaleUncached(_ tag: String, _ data: JSIntlData?) -> String? {
    guard let d = data, let id = JSLocaleID.parse(tag) else { return nil }
    let lang = id.language
    if lang == "und" || lang.isEmpty { return nil }
    let locs = d.list("LOCS")
    if locs.count == 0 { return nil }
    let base = JSLocaleIDBase(language: lang, script: id.script, region: id.region, variants: [])
    let maxed = base.maximized(d)
    let langDefault = JSLocaleIDBase(language: lang, script: "", region: "", variants: []).maximized(d).script
    let script = id.script.isEmpty ? maxed.script : id.script
    let region = id.region
    var cands: [String] = []
    if !script.isEmpty && script != langDefault {
        if !region.isEmpty { cands.append(lang + "-" + script + "-" + region) }
        cands.append(lang + "-" + script)
    } else {
        if !script.isEmpty && !region.isEmpty { cands.append(lang + "-" + script + "-" + region) }
        if !region.isEmpty { cands.append(lang + "-" + region) }
        if !script.isEmpty { cands.append(lang + "-" + script) }
        cands.append(lang)
    }
    for c in cands where locs.find(c) != nil { return c }
    return nil
}

extension JSRealm {
    /// The services' available-locale predicate: the data file's locale
    /// set (English only without data, as before).
    var intlAvailable: (String) -> Bool {
        guard let d = intlData, d.list("LOCS").count > 0 else { return jsIntlEnglishAvailable }
        return { (t: String) -> Bool in
            guard let id = JSLocaleID.parse(t), id.variants.isEmpty, !id.hasT, id.others.isEmpty, id.privateUse.isEmpty
            else { return false }
            return jsIntlDataLocale(t, d) != nil
        }
    }

    /// The data locale for a resolved locale string ("und" = root/en data
    /// built in when there is no data file).
    func intlDataLocale(_ locale: String) -> String {
        jsIntlDataLocale(locale, intlData) ?? (intlData == nil ? "en" : "und")
    }

    /// supportedLocalesOf over the data file's locales.
    func intlSupportedLocalesOfData(_ locales: JSValue, _ options: JSValue) throws(JSThrow) -> JSValue {
        let tags = try intlCanonicalizeLocales(locales)
        if !options.isUndefined {
            let o = try intlOptions(options)
            let d = heap.rootDepth
            defer { heap.popRoots(to: d) }
            _ = heap.root(o)
            _ = try intlGetString(o, "localeMatcher", ["lookup", "best fit"])
        }
        return intlStringArray(intlSupportedLocales(tags, available: intlAvailable))
    }

    /// A locale data value (nil without data).
    func intlLocaleValue(_ dataLocale: String, _ path: String) -> String? {
        intlData?.localeValue(dataLocale, path)
    }

    // MARK: Options (ECMA-402 GetOption family)

    /// GetOptionsObject: undefined -> null-prototype object; non-object -> TypeError.
    func intlGetOptionsObject(_ v: JSValue) throws(JSThrow) -> JSValue {
        if v.isUndefined { return heap.newObject(proto: .null) }
        if v.isObject { return v }
        throw throwTypeError("Options must be an object")
    }

    /// GetOption(options, name, string, allowed, undefined) where `allowed`
    /// empty means any string.
    func intlStringOption(_ o: JSValue, _ name: String, _ allowed: [String], _ dflt: String?) throws(JSThrow) -> String? {
        try intlGetString(o, name, allowed) ?? dflt
    }

    // MARK: Legacy constructed objects (ECMA-402 Normative Optional)

    /// ChainNumberFormat / ChainDateTimeFormat: a call (no new.target) on an
    /// object that inherits from the constructor's prototype stores the new
    /// formatter under %Intl%.[[FallbackSymbol]] and returns `this`.
    func intlLegacyChain(_ args: JSArgs, _ obj: JSValue, _ ctor: JSIntrinsic) throws(JSThrow) -> JSValue {
        if args.isConstruct { return obj }
        let this = args.this
        guard this.isObject else { return obj }
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(obj)
        if try ordinaryHasInstance(intrinsic(ctor), this) {
            let sym = intrinsic(.intlFallbackSymbol)
            if !heap.defineOwnProperty(this, .symbol(sym.handle), .data(obj, [])) {
                throw throwTypeError("Cannot redefine the Intl fallback property")
            }
            return this
        }
        return obj
    }

    /// UnwrapNumberFormat / UnwrapDateTimeFormat: the resolved options of
    /// `v`, or of v[[FallbackSymbol]] when v inherits from the prototype.
    func intlUnwrap(_ v: JSValue, _ kind: JSIntlKind, _ ctor: JSIntrinsic, _ method: String) throws(JSThrow) -> (JSValue, JSValue) {
        if v.isObject, heap.kind(v) == .ordinary, heap.slotCount(v) >= 2, heap.slot(v, 0) == .int32(kind.rawValue) {
            return (v, heap.slot(v, 1))
        }
        if v.isObject, try ordinaryHasInstance(intrinsic(ctor), v) {
            let sym = intrinsic(.intlFallbackSymbol)
            let f = try getV(v, .symbol(sym.handle))
            if f.isObject, heap.kind(f) == .ordinary, heap.slotCount(f) >= 2, heap.slot(f, 0) == .int32(kind.rawValue) {
                return (f, heap.slot(f, 1))
            }
        }
        throw throwTypeError("Method " + method + " called on incompatible receiver " + describeForError(v))
    }

    /// A this-check that returns the object itself (slot access) as well.
    func intlThisObject(_ v: JSValue, _ kind: JSIntlKind, _ method: String) throws(JSThrow) -> (JSValue, JSValue) {
        let r = try intlThis(v, kind, method)
        return (v, r)
    }
}

// MARK: CLDR "{0} ... {1}" patterns

/// Splits a CLDR message pattern into literal runs and placeholders:
/// (.literal text) / (.placeholder n). Apostrophe quoting is not used in
/// these patterns except "''", which becomes "'".
enum JSIntlPatternPiece {
    case literal([UInt16])
    case placeholder(Int)
}

func jsIntlPatternPieces(_ p: String) -> [JSIntlPatternPiece] {
    let u = Array(p.utf16)
    var out: [JSIntlPatternPiece] = []
    var lit: [UInt16] = []
    var i = 0
    while i < u.count {
        if u[i] == 0x7B, i + 2 < u.count, u[i + 1] >= 0x30, u[i + 1] <= 0x39, u[i + 2] == 0x7D {
            if !lit.isEmpty { out.append(.literal(lit)); lit = [] }
            out.append(.placeholder(Int(u[i + 1] - 0x30)))
            i += 3
            continue
        }
        lit.append(u[i])
        i += 1
    }
    if !lit.isEmpty { out.append(.literal(lit)) }
    return out
}

/// Substitute parts lists into a CLDR pattern; literal runs become parts of
/// `literalType`.
func jsIntlApplyPattern(_ p: String, _ args: [[JSIntlPart]], literalType: String = "literal") -> [JSIntlPart] {
    var out: [JSIntlPart] = []
    for piece in jsIntlPatternPieces(p) {
        switch piece {
        case .literal(let t): out.append(JSIntlPart(type: literalType, text: t))
        case .placeholder(let n): if n < args.count { out.append(contentsOf: args[n]) }
        }
    }
    return out
}

/// Whitespace for pattern trimming (space, NBSP, NNBSP, thin spaces).
@inline(__always) func jsIntlIsSpace(_ c: UInt16) -> Bool {
    c == 0x20 || c == 0xA0 || c == 0x202F || (c >= 0x2000 && c <= 0x200A) || c == 0x3000
}
