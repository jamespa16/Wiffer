// Locale identifiers (JS_ROADMAP T12): ECMA-402 §6.2 and UTS 35.
//
//   JSLocaleID.parse(s)        IsStructurallyValidLanguageTag + the parts
//   id.canonicalized(data)     CanonicalizeUnicodeLocaleId: case, order, and
//                              CLDR alias replacement (languages, scripts,
//                              regions incl. complex ones, variants,
//                              -u- / -t- values, subdivisions)
//   id.maximized(data) / id.minimized(data)   Add/Remove Likely Subtags
//   jsIntlLookup(...)          LookupMatcher / BestAvailableLocale
//
// Aliases and likely subtags come from the Intl data file; without it only
// the syntax is canonicalized and likely subtags are left alone.

struct JSLocaleKeyword {
    var key: String
    var value: String      // "" for no value (e.g. "-u-kn")
}

struct JSLocaleID {
    var language = "und"
    var script = ""                  // Titlecase
    var region = ""                  // uppercase or 3 digits
    var variants: [String] = []      // lowercase
    var attributes: [String] = []    // -u- attributes
    var keywords: [JSLocaleKeyword] = []
    var hasU = false
    var tLang: JSLocaleIDBase? = nil // -t- tlang
    var tFields: [JSLocaleKeyword] = []
    var hasT = false
    var others: [(UInt8, [String])] = []   // other extensions: singleton, subtags
    var privateUse: [String] = []

    var base: JSLocaleIDBase {
        get { JSLocaleIDBase(language: language, script: script, region: region, variants: variants) }
        set { language = newValue.language; script = newValue.script; region = newValue.region; variants = newValue.variants }
    }
}

struct JSLocaleIDBase: Equatable {
    var language = "und"
    var script = ""
    var region = ""
    var variants: [String] = []

    var string: String {
        var s = language
        if !script.isEmpty { s += "-" + script }
        if !region.isEmpty { s += "-" + region }
        for v in variants { s += "-" + v }
        return s
    }
}

// MARK: Subtag classes

@inline(__always) func jsLocAlpha(_ c: UInt8) -> Bool { (c | 0x20) >= 0x61 && (c | 0x20) <= 0x7A }
@inline(__always) func jsLocDigit(_ c: UInt8) -> Bool { c >= 0x30 && c <= 0x39 }
@inline(__always) func jsLocAlnum(_ c: UInt8) -> Bool { jsLocAlpha(c) || jsLocDigit(c) }

func jsLocLower(_ s: String) -> String {
    String(decoding: s.utf8.map { $0 >= 0x41 && $0 <= 0x5A ? $0 + 32 : $0 }, as: UTF8.self)
}
func jsLocUpper(_ s: String) -> String {
    String(decoding: s.utf8.map { $0 >= 0x61 && $0 <= 0x7A ? $0 - 32 : $0 }, as: UTF8.self)
}
func jsLocTitle(_ s: String) -> String {
    var out: [UInt8] = []
    for (i, c) in s.utf8.enumerated() {
        out.append(i == 0 ? (c >= 0x61 && c <= 0x7A ? c - 32 : c) : (c >= 0x41 && c <= 0x5A ? c + 32 : c))
    }
    return String(decoding: out, as: UTF8.self)
}

func jsLocIsLanguage(_ s: [UInt8]) -> Bool {
    (s.count >= 2 && s.count <= 3 || s.count >= 5 && s.count <= 8) && s.allSatisfy(jsLocAlpha)
}
func jsLocIsScript(_ s: [UInt8]) -> Bool { s.count == 4 && s.allSatisfy(jsLocAlpha) }
func jsLocIsRegion(_ s: [UInt8]) -> Bool {
    (s.count == 2 && s.allSatisfy(jsLocAlpha)) || (s.count == 3 && s.allSatisfy(jsLocDigit))
}
func jsLocIsVariant(_ s: [UInt8]) -> Bool {
    guard s.allSatisfy(jsLocAlnum) else { return false }
    return (s.count >= 5 && s.count <= 8) || (s.count == 4 && jsLocDigit(s[0]))
}
/// A `type` / `uvalue`: one or more 3-8 alphanum subtags.
func jsLocIsType(_ s: String) -> Bool {
    let parts = s.split(separator: "-", omittingEmptySubsequences: false)
    if parts.isEmpty { return false }
    for p in parts {
        let b = Array(p.utf8)
        if b.count < 3 || b.count > 8 || !b.allSatisfy(jsLocAlnum) { return false }
    }
    return true
}

// MARK: Parsing

extension JSLocaleID {
    /// IsStructurallyValidLanguageTag; the parts, case-normalized but not
    /// canonicalized. nil when not structurally valid.
    static func parse(_ s: String) -> JSLocaleID? {
        let bytes = Array(s.utf8)
        if bytes.isEmpty || bytes.count > 1000 { return nil }
        var subs: [[UInt8]] = []
        var cur: [UInt8] = []
        for b in bytes {
            if b == 0x2D {
                if cur.isEmpty { return nil }
                subs.append(cur); cur = []
            } else if jsLocAlnum(b) {
                cur.append(b >= 0x41 && b <= 0x5A ? b + 32 : b)
            } else { return nil }
        }
        if cur.isEmpty { return nil }
        subs.append(cur)
        var id = JSLocaleID()
        var i = 0
        guard let b = parseBase(subs, &i) else { return nil }
        id.base = b
        // Extensions.
        var seen: [UInt8] = []
        while i < subs.count {
            let s0 = subs[i]
            guard s0.count == 1 else { return nil }
            let single = s0[0]
            if single == 0x78 {   // x: private use, to the end
                i += 1
                if i >= subs.count { return nil }
                while i < subs.count {
                    guard subs[i].count >= 1 && subs[i].count <= 8 else { return nil }
                    id.privateUse.append(String(decoding: subs[i], as: UTF8.self))
                    i += 1
                }
                break
            }
            if seen.contains(single) { return nil }
            seen.append(single)
            i += 1
            if single == 0x75 {   // u
                id.hasU = true
                var any = false
                while i < subs.count && subs[i].count >= 3 && subs[i].count <= 8 {
                    id.attributes.append(String(decoding: subs[i], as: UTF8.self)); i += 1; any = true
                }
                while i < subs.count && subs[i].count == 2 {
                    let k = subs[i]
                    guard jsLocAlnum(k[0]), jsLocAlpha(k[1]) else { return nil }
                    i += 1
                    var vals: [String] = []
                    while i < subs.count && subs[i].count >= 3 && subs[i].count <= 8 {
                        vals.append(String(decoding: subs[i], as: UTF8.self)); i += 1
                    }
                    id.keywords.append(JSLocaleKeyword(key: String(decoding: k, as: UTF8.self), value: vals.joined(separator: "-")))
                    any = true
                }
                if !any { return nil }
            } else if single == 0x74 {   // t
                id.hasT = true
                var any = false
                if i < subs.count && jsLocIsLanguage(subs[i]) {
                    guard let tb = parseBase(subs, &i) else { return nil }
                    id.tLang = tb
                    any = true
                }
                while i < subs.count && subs[i].count == 2 && jsLocAlpha(subs[i][0]) && jsLocDigit(subs[i][1]) {
                    let k = String(decoding: subs[i], as: UTF8.self)
                    i += 1
                    var vals: [String] = []
                    while i < subs.count && subs[i].count >= 3 && subs[i].count <= 8 {
                        vals.append(String(decoding: subs[i], as: UTF8.self)); i += 1
                    }
                    if vals.isEmpty { return nil }
                    id.tFields.append(JSLocaleKeyword(key: k, value: vals.joined(separator: "-")))
                    any = true
                }
                if !any { return nil }
            } else {
                var vals: [String] = []
                while i < subs.count && subs[i].count >= 2 && subs[i].count <= 8 {
                    vals.append(String(decoding: subs[i], as: UTF8.self)); i += 1
                }
                if vals.isEmpty { return nil }
                id.others.append((single, vals))
            }
        }
        return id
    }

    /// unicode_language_id (no "root", language required), lowercase input.
    static func parseBase(_ subs: [[UInt8]], _ i: inout Int) -> JSLocaleIDBase? {
        guard i < subs.count, jsLocIsLanguage(subs[i]) else { return nil }
        var b = JSLocaleIDBase()
        b.language = String(decoding: subs[i], as: UTF8.self)
        i += 1
        if i < subs.count && jsLocIsScript(subs[i]) { b.script = jsLocTitle(String(decoding: subs[i], as: UTF8.self)); i += 1 }
        if i < subs.count && jsLocIsRegion(subs[i]) { b.region = jsLocUpper(String(decoding: subs[i], as: UTF8.self)); i += 1 }
        while i < subs.count && jsLocIsVariant(subs[i]) {
            let v = String(decoding: subs[i], as: UTF8.self)
            if b.variants.contains(v) { return nil }
            b.variants.append(v)
            i += 1
        }
        return b
    }

    /// The tag in canonical syntax (no alias replacement): variants, keys
    /// and extensions sorted, "true" values dropped.
    var string: String {
        var s = base.string
        var exts: [(UInt8, String)] = []
        if hasT {
            var t = "t"
            if let l = tLang { t += "-" + jsLocLower(l.string) }
            for f in tFields { t += "-" + f.key + "-" + f.value }
            exts.append((0x74, t))
        }
        if hasU {
            var u = "u"
            for a in attributes { u += "-" + a }
            for k in keywords {
                u += "-" + k.key
                if !k.value.isEmpty { u += "-" + k.value }
            }
            exts.append((0x75, u))
        }
        for (c, v) in others { exts.append((c, String(decoding: [c], as: UTF8.self) + "-" + v.joined(separator: "-"))) }
        exts.sort { $0.0 < $1.0 }
        for e in exts { s += "-" + e.1 }
        if !privateUse.isEmpty { s += "-x-" + privateUse.joined(separator: "-") }
        return s
    }

    /// The tag without its -u- extension.
    var withoutUnicodeExtension: String {
        var c = self
        c.hasU = false; c.attributes = []; c.keywords = []
        return c.string
    }

    func keyword(_ key: String) -> String? {
        for k in keywords where k.key == key { return k.value }
        return nil
    }
}

// MARK: Canonicalization

extension JSLocaleIDBase {
    /// UTS 35 Annex C alias replacement on the language id.
    func canonicalized(_ data: JSIntlData?) -> JSLocaleIDBase {
        var b = self
        b.variants.sort { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
        guard let d = data else { return b }
        let lali = d.list("LALI"), sali = d.list("SALI"), rali = d.list("RALI"), vali = d.list("VALI")
        var rounds = 0
        while rounds < 16 {
            rounds += 1
            var changed = false
            // Language rules: the most specific matching type wins.
            if let (type, repl) = b.languageRule(lali) {
                b.apply(type, repl)
                changed = true
            }
            if !changed, !b.script.isEmpty, let r = sali.lookup(jsLocLower(b.script)) {
                b.script = jsLocTitle(r); changed = true
            }
            if !changed, !b.region.isEmpty, let r = rali.lookup(jsLocLower(b.region)) {
                let options = r.split(separator: " ").map { String($0) }
                var pick = options.first ?? b.region
                if options.count > 1 {
                    var probe = JSLocaleIDBase(language: b.language, script: b.script, region: "", variants: [])
                    probe = probe.maximized(d)
                    if options.contains(probe.region) { pick = probe.region }
                }
                if pick != b.region { b.region = pick; changed = true }
            }
            if !changed {
                for (i, v) in b.variants.enumerated() {
                    if let r = vali.lookup(v) {
                        b.variants[i] = r
                        changed = true
                        break
                    }
                }
                if changed {
                    var seen: [String] = []
                    for v in b.variants where !seen.contains(v) { seen.append(v) }
                    b.variants = seen.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
                }
            }
            if !changed { break }
        }
        return b
    }

    /// The best LALI rule for this id: (type, replacement).
    func languageRule(_ lali: JSIntlList) -> (JSLocaleIDBase, JSLocaleIDBase)? {
        // Variant subsets, largest first (rules use at most two).
        var subsets: [[String]] = []
        let vs = variants
        if vs.count >= 2 {
            for i in 0..<vs.count { for j in (i + 1)..<vs.count { subsets.append([vs[i], vs[j]]) } }
        }
        for v in vs { subsets.append([v]) }
        subsets.append([])
        for sub in subsets {
            for withRegion in [true, false] {
                if withRegion && region.isEmpty { continue }
                for lang in [language, "und"] {
                    if lang == "und" && sub.isEmpty && !withRegion { continue }
                    var key = lang
                    if withRegion { key += "-" + jsLocLower(region) }
                    for v in sub { key += "-" + v }
                    guard let r = lali.lookup(key), let repl = JSLocaleIDBase.parseLoose(r) else { continue }
                    let type = JSLocaleIDBase(language: lang, script: "", region: withRegion ? region : "", variants: sub)
                    return (type, repl)
                }
            }
        }
        return nil
    }

    /// Replacement ids ("sr-Latn", "und-AX", "en-GB-oxendict"); nil for
    /// ones that are not language ids (private use replacements).
    static func parseLoose(_ s: String) -> JSLocaleIDBase? {
        guard let id = JSLocaleID.parse(s), !id.hasU, !id.hasT, id.others.isEmpty, id.privateUse.isEmpty else { return nil }
        return id.base
    }

    mutating func apply(_ type: JSLocaleIDBase, _ repl: JSLocaleIDBase) {
        if type.language != "und" || repl.language != "und" {
            if !(type.language == "und" && repl.language == "und") { language = repl.language == "und" && type.language == "und" ? language : repl.language }
        }
        if script.isEmpty && !repl.script.isEmpty { script = repl.script }
        if !type.region.isEmpty { region = repl.region } else if region.isEmpty { region = repl.region }
        var vs = variants.filter { !type.variants.contains($0) }
        for v in repl.variants where !vs.contains(v) { vs.append(v) }
        variants = vs.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
    }

    // MARK: Likely subtags

    /// Add Likely Subtags (UTS 35): self unchanged when nothing matches.
    func maximized(_ data: JSIntlData?) -> JSLocaleIDBase {
        guard let d = data else { return self }
        let like = d.list("LIKE")
        let l = language, s = jsLocLower(script), r = jsLocLower(region)
        var keys: [String] = []
        if !s.isEmpty && !r.isEmpty { keys.append(l + "-" + s + "-" + r) }
        if !r.isEmpty { keys.append(l + "-" + r) }
        if !s.isEmpty { keys.append(l + "-" + s) }
        keys.append(l)
        if l != "und" && !s.isEmpty { keys.append("und-" + s) }
        for k in keys {
            guard let v = like.lookup(k), let m = JSLocaleIDBase.parseLoose(v) else { continue }
            var out = self
            if out.language == "und" { out.language = m.language }
            if out.script.isEmpty { out.script = m.script }
            if out.region.isEmpty { out.region = m.region }
            return out
        }
        return self
    }

    /// Remove Likely Subtags, favouring the region.
    func minimized(_ data: JSIntlData?) -> JSLocaleIDBase {
        let plain = JSLocaleIDBase(language: language, script: script, region: region, variants: [])
        let max = plain.maximized(data)
        if max == plain && data == nil { return self }
        for trial in [JSLocaleIDBase(language: max.language),
                      JSLocaleIDBase(language: max.language, script: "", region: max.region),
                      JSLocaleIDBase(language: max.language, script: max.script, region: "")] {
            if trial.maximized(data) == max {
                var t = trial
                t.variants = variants
                return t
            }
        }
        var m = max
        m.variants = variants
        return m
    }
}

extension JSLocaleID {
    /// CanonicalizeUnicodeLocaleId.
    func canonicalized(_ data: JSIntlData?) -> JSLocaleID {
        var id = self
        id.base = base.canonicalized(data)
        if hasU {
            var attrs: [String] = []
            for a in attributes where !attrs.contains(a) { attrs.append(a) }
            id.attributes = attrs.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
            var kws: [JSLocaleKeyword] = []
            for k in keywords where !kws.contains(where: { $0.key == k.key }) {
                kws.append(JSLocaleKeyword(key: k.key, value: jsIntlCanonicalUValue(k.key, k.value, data)))
            }
            id.keywords = kws.sorted { Array($0.key.utf8).lexicographicallyPrecedes(Array($1.key.utf8)) }
        }
        if hasT {
            if let l = tLang {
                var c = l.canonicalized(data)
                c.script = jsLocLower(c.script); c.region = jsLocLower(c.region)
                id.tLang = c
            }
            var fs: [JSLocaleKeyword] = []
            for f in tFields where !fs.contains(where: { $0.key == f.key }) {
                var v = f.value
                if let d = data, let r = d.list("UVAL").lookup(f.key + ":" + v) { v = r }
                fs.append(JSLocaleKeyword(key: f.key, value: v))
            }
            id.tFields = fs.sorted { Array($0.key.utf8).lexicographicallyPrecedes(Array($1.key.utf8)) }
        }
        return id
    }
}

/// CanonicalizeUValue: lowercase, CLDR value aliases, subdivision aliases
/// for rg/sd, and "true" -> "" (the bare key).
func jsIntlCanonicalUValue(_ key: String, _ value: String, _ data: JSIntlData?) -> String {
    var v = jsLocLower(value)
    if let d = data {
        if let r = d.list("UVAL").lookup(key + ":" + v) { v = r }
        if key == "rg" || key == "sd", let r = d.list("SDAL").lookup(v) {
            v = String(r.split(separator: " ").first ?? Substring(v))
        }
    }
    return v == "true" ? "" : v
}

// MARK: Negotiation (ECMA-402 §9.2)

/// BestAvailableLocale.
func jsIntlBestAvailable(_ locale: String, _ available: (String) -> Bool) -> String? {
    var candidate = Array(locale.utf8)
    while true {
        let s = String(decoding: candidate, as: UTF8.self)
        if available(s) { return s }
        guard var pos = candidate.lastIndex(of: 0x2D) else { return nil }
        if pos >= 2 && candidate[pos - 2] == 0x2D { pos -= 2 }
        candidate = Array(candidate[0..<pos])
    }
}

/// LookupMatcher: (locale, the requested -u- extension or nil).
func jsIntlLookup(_ requested: [String], _ available: (String) -> Bool) -> (String, JSLocaleID?) {
    for r in requested {
        guard let id = JSLocaleID.parse(r) else { continue }
        let noExt = id.withoutUnicodeExtension
        if let a = jsIntlBestAvailable(noExt, available) {
            return (a, id.hasU ? id : nil)
        }
    }
    return ("en-US", nil)
}

/// The engine's locale data: English, any script or region.
func jsIntlEnglishAvailable(_ tag: String) -> Bool {
    guard let id = JSLocaleID.parse(tag) else { return false }
    return id.language == "en" && id.variants.isEmpty && !id.hasU && !id.hasT && id.others.isEmpty && id.privateUse.isEmpty
}

/// One relevant extension key of a service: its supported values (the
/// first is the default; nil = the null default, e.g. Collator's "co")
/// and the option value (nil: absent; .some(nil): null).
struct JSIntlKeySpec {
    var key: String
    var values: [String?]
    var option: String?? = nil
}

struct JSIntlResolved {
    var locale: String
    var dataLocale: String
    var values: [String: String?] = [:]
}

extension JSRealm {
    /// ResolveLocale with LookupMatcher (BestFit is Lookup). `available`
    /// is the service's locale predicate (hook: services move from
    /// English-only to the data file's locales as their data lands).
    func intlResolveLocale(_ requested: [String], _ keys: [JSIntlKeySpec],
                           available: (String) -> Bool = jsIntlEnglishAvailable) -> JSIntlResolved {
        let (found, ext) = jsIntlLookup(requested, available)
        var result = JSIntlResolved(locale: found, dataLocale: found)
        var supported: [JSLocaleKeyword] = []
        for spec in keys {
            var value: String? = spec.values.first ?? nil
            var addition: JSLocaleKeyword? = nil
            if let e = ext, let req = e.keyword(spec.key) {
                if !req.isEmpty {
                    if spec.values.contains(where: { $0 == req }) {
                        value = req
                        addition = JSLocaleKeyword(key: spec.key, value: req)
                    }
                } else if spec.values.contains(where: { $0 == "true" }) {
                    value = "true"
                    addition = JSLocaleKeyword(key: spec.key, value: "")
                }
            }
            if case .some(let opt) = spec.option {
                var ov: String? = nil
                if let o = opt {
                    ov = jsIntlCanonicalUValue(spec.key, o, intlData)
                    if ov == "" { ov = "true" }
                }
                if ov != value && spec.values.contains(where: { $0 == ov }) {
                    value = ov
                    addition = nil
                }
            }
            if let a = addition { supported.append(a) }
            result.values.updateValue(value, forKey: spec.key)
        }
        if !supported.isEmpty, var id = JSLocaleID.parse(found) {
            id.hasU = true
            id.keywords = supported
            result.locale = id.canonicalized(intlData).string
        }
        return result
    }

    /// LookupSupportedLocales.
    func intlSupportedLocales(_ requested: [String], available: (String) -> Bool = jsIntlEnglishAvailable) -> [String] {
        var out: [String] = []
        for r in requested {
            guard let id = JSLocaleID.parse(r) else { continue }
            if jsIntlBestAvailable(id.withoutUnicodeExtension, available) != nil { out.append(r) }
        }
        return out
    }

    /// A tag from the user: validated and canonicalized (RangeError).
    func intlCanonTag(_ s: String) throws(JSThrow) -> String {
        guard let id = JSLocaleID.parse(s) else { throw throwRangeError("Incorrect locale information provided") }
        return id.canonicalized(intlData).string
    }
}
