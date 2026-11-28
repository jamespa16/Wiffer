// Intl.DateTimeFormat patterns (JS_ROADMAP T12, Intl part 2a): locale
// data, skeleton matching and pattern formatting, in plain Swift (no heap).
// jsintl_dtf.swift is the JS side.
//
// Data. A DateTimeFormat locale is a CLDR locale of the data file (the
// 21-locale set plus en-001); a requested tag maps to one through its
// subtags, likely subtags and LPXT (en-AU -> en-001). Values are read with
// JSIntlData.localeValue under "dates/calendars/gregorian/..." (CLDR's
// Gregorian calendar; iso8601 formats with it too). Without the data file
// a small built-in English table stands in (jsDTFBuiltinEn), so en-US
// formatting keeps working.
//
// Patterns. A format is a date pattern, a time pattern and the glue that
// joins them ("{1}, {0}"), chosen the way ICU's DateTimePatternGenerator
// does: the requested fields become a skeleton, the closest
// availableFormats skeleton wins (field widths then adjusted to the
// request), and a request with both date and time fields that no single
// skeleton covers is split and glued with dateTimeFormats(-atTime). Hour
// letters follow the resolved hour cycle (h11 K, h12 h, h23 H, h24 k).
// Ranges use intervalFormats (ICU's split at the first repeated field).
//
// Spaces: CLDR's U+202F (narrow no-break space) in patterns is written as
// an ASCII space, as Safari does, for compatibility with pages that split
// formatted times on " " (T12 decision; U+2009 in range separators stays).

// MARK: Fields

/// Pattern field slots (index into JSDTFSkel).
let jsDTFEra = 0, jsDTFYear = 1, jsDTFMonth = 2, jsDTFWeekday = 3, jsDTFDay = 4, jsDTFFlex = 5
let jsDTFAmPm = 6, jsDTFHour = 7, jsDTFMinute = 8, jsDTFSecond = 9, jsDTFFraction = 10, jsDTFZone = 11
let jsDTFFieldCount = 12

/// The field slot of a pattern letter; -1 for a letter we do not format
/// (quarters, weeks, ...); nil for a non-letter.
func jsDTFFieldIndex(_ c: UInt16) -> Int? {
    switch c {
    case 0x47: return jsDTFEra                                   // G
    case 0x79, 0x59, 0x75, 0x72: return jsDTFYear                // y Y u r
    case 0x4D, 0x4C: return jsDTFMonth                           // M L
    case 0x45, 0x63, 0x65: return jsDTFWeekday                   // E c e
    case 0x64: return jsDTFDay                                   // d
    case 0x42: return jsDTFFlex                                  // B
    case 0x61, 0x62: return jsDTFAmPm                            // a b
    case 0x68, 0x48, 0x4B, 0x6B, 0x6A: return jsDTFHour          // h H K k j
    case 0x6D: return jsDTFMinute                                // m
    case 0x73: return jsDTFSecond                                // s
    case 0x53: return jsDTFFraction                              // S
    case 0x7A, 0x5A, 0x4F, 0x76, 0x56, 0x78, 0x58: return jsDTFZone  // z Z O v V x X
    default:
        if (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) { return -1 }
        return nil
    }
}

/// A skeleton: per field slot the letter (0 = absent) and its count.
struct JSDTFSkel: Equatable {
    var ch: [UInt16] = [UInt16](repeating: 0, count: 12)
    var n: [Int] = [Int](repeating: 0, count: 12)

    func has(_ i: Int) -> Bool { n[i] > 0 }
    mutating func set(_ i: Int, _ c: UInt16, _ count: Int) { ch[i] = c; n[i] = count }
    mutating func clear(_ i: Int) { ch[i] = 0; n[i] = 0 }
    var isEmpty: Bool { !n.contains { $0 > 0 } }
    var hasDate: Bool { (0...4).contains { n[$0] > 0 } }
    var hasTime: Bool { (5...11).contains { n[$0] > 0 } }
    func only(_ r: ClosedRange<Int>) -> JSDTFSkel {
        var s = JSDTFSkel()
        for i in r { s.ch[i] = ch[i]; s.n[i] = n[i] }
        return s
    }
}

/// A pattern token: a field (letter, count) or literal text.
struct JSDTFTok {
    var ch: UInt16 = 0      // 0: literal
    var n = 0
    var lit: [UInt16] = []
}

/// Splits a CLDR pattern into tokens ('quoted' text, '' = a quote).
func jsDTFTokens(_ p: [UInt16]) -> [JSDTFTok] {
    var out: [JSDTFTok] = []
    var lit: [UInt16] = []
    var i = 0
    func flush() { if !lit.isEmpty { out.append(JSDTFTok(lit: lit)); lit = [] } }
    while i < p.count {
        let c = p[i]
        if c == 0x27 {
            if i + 1 < p.count && p[i + 1] == 0x27 { lit.append(0x27); i += 2; continue }
            i += 1
            while i < p.count {
                if p[i] == 0x27 {
                    if i + 1 < p.count && p[i + 1] == 0x27 { lit.append(0x27); i += 2; continue }
                    break
                }
                lit.append(p[i]); i += 1
            }
            i += 1
            continue
        }
        if jsDTFFieldIndex(c) != nil {
            flush()
            var j = i
            while j < p.count && p[j] == c { j += 1 }
            out.append(JSDTFTok(ch: c, n: j - i))
            i = j
            continue
        }
        lit.append(c == 0x202F ? 0x20 : c)
        i += 1
    }
    flush()
    return out
}

/// Tokens back to a pattern (literal letters and quotes quoted).
func jsDTFPattern(_ toks: [JSDTFTok]) -> [UInt16] {
    var out: [UInt16] = []
    for t in toks {
        if t.ch != 0 {
            for _ in 0..<t.n { out.append(t.ch) }
            continue
        }
        var quoted = false
        for c in t.lit {
            let letter = (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)
            if c == 0x27 {
                if quoted { out.append(0x27); quoted = false }
                out.append(0x27); out.append(0x27)
                continue
            }
            if letter && !quoted { out.append(0x27); quoted = true }
            if !letter && quoted { out.append(0x27); quoted = false }
            out.append(c)
        }
        if quoted { out.append(0x27) }
    }
    return out
}

func jsDTFSkelOf(_ toks: [JSDTFTok]) -> JSDTFSkel {
    var s = JSDTFSkel()
    for t in toks where t.ch != 0 {
        if let i = jsDTFFieldIndex(t.ch), i >= 0, !s.has(i) { s.set(i, t.ch, t.n) }
    }
    return s
}

/// An availableFormats / intervalFormats key; nil if it has letters we do
/// not format, or is an -alt- / -count- variant.
func jsDTFParseKey(_ key: String) -> JSDTFSkel? {
    let u = Array(key.utf16)
    var s = JSDTFSkel()
    var i = 0
    while i < u.count {
        let c = u[i]
        guard let f = jsDTFFieldIndex(c), f >= 0 else { return nil }
        var j = i
        while j < u.count && u[j] == c { j += 1 }
        if s.has(f) { return nil }
        s.set(f, c, j - i)
        i = j
    }
    return s
}

/// Width class of a field for matching: 1/2 numeric widths, 10 short,
/// 11 long, 12 narrow; zones by family (z 20+, v 30+, O 40+, other 50).
func jsDTFStyle(_ f: Int, _ c: UInt16, _ n: Int) -> Int {
    switch f {
    case jsDTFYear: return n == 2 ? 2 : 1
    case jsDTFMonth: return n <= 2 ? n : n == 3 ? 10 : n == 4 ? 11 : 12
    case jsDTFWeekday:
        if c != 0x45 && n <= 2 { return 1 }
        return n <= 3 || n == 6 ? 10 : n == 4 ? 11 : 12
    case jsDTFEra, jsDTFFlex, jsDTFAmPm: return n <= 3 ? 10 : n == 4 ? 11 : 12
    case jsDTFFraction: return n
    case jsDTFZone:
        switch c {
        case 0x7A: return n >= 4 ? 21 : 20
        case 0x76: return n >= 4 ? 31 : 30
        case 0x4F: return n >= 4 ? 41 : 40
        default: return 50
        }
    default: return n >= 2 ? 2 : 1
    }
}

let jsDTFExtra = 0x10000, jsDTFMissing = 0x1000

/// Distance of a candidate skeleton from the request (ICU-like): extra
/// fields cost most, then missing ones, then a different kind (numeric vs
/// text, h vs H, zone family), then width.
func jsDTFDistance(_ req: JSDTFSkel, _ c: JSDTFSkel) -> (Int, missing: Int, extra: Int) {
    var d = 0, missing = 0, extra = 0
    for i in 0..<jsDTFFieldCount {
        let r = req.has(i), h = c.has(i)
        if !r && !h { continue }
        if !r { d += jsDTFExtra; extra |= 1 << i; continue }
        if !h { d += jsDTFMissing; missing |= 1 << i; continue }
        if i == jsDTFHour {
            let rc = jsDTFHourBase(req.ch[i]), cc = jsDTFHourBase(c.ch[i])
            if rc != cc { d += 0x100 }
            d += abs(min(req.n[i], 2) - min(c.n[i], 2))
            continue
        }
        let a = jsDTFStyle(i, req.ch[i], req.n[i]), b = jsDTFStyle(i, c.ch[i], c.n[i])
        if a == b { continue }
        if a < 10 && b < 10 { d += abs(a - b); continue }
        if a >= 20 || b >= 20 { d += a / 10 == b / 10 ? 2 : 0x100; continue }
        if a >= 10 && b >= 10 { d += abs(a - b) + 1; continue }
        d += 0x100
    }
    return (d, missing, extra)
}

/// h/K -> h, H/k -> H (12- and 24-hour families); j stays j.
func jsDTFHourBase(_ c: UInt16) -> UInt16 {
    switch c {
    case 0x4B: return 0x68
    case 0x6B: return 0x48
    default: return c
    }
}

/// The hour letter of an hour cycle.
func jsDTFHourChar(_ hc: String) -> UInt16 {
    switch hc {
    case "h11": return 0x4B
    case "h23": return 0x48
    case "h24": return 0x6B
    default: return 0x68
    }
}

/// Adjusts a matched pattern's fields to the request (ICU's
/// adjustFieldTypes): text/numeric widths and letters as requested, the
/// hour letter and width as requested, minutes and seconds as the pattern
/// has them, fractional seconds appended to the seconds.
func jsDTFAdjust(_ toksIn: [JSDTFTok], _ req: JSDTFSkel, decimal: [UInt16], key: JSDTFSkel? = nil) -> [JSDTFTok] {
    var toks: [JSDTFTok] = []
    for var t in toksIn {
        guard t.ch != 0, let f = jsDTFFieldIndex(t.ch), f >= 0, req.has(f) else { toks.append(t); continue }
        let rc = req.ch[f], rn = req.n[f]
        // A locale that writes a text month (or weekday) of its skeleton as
        // a number in the pattern ("y年M月d日" for yMMMd) means it: keep it.
        if let k = key, k.has(f), f == jsDTFMonth || f == jsDTFWeekday,
           (jsDTFStyle(f, k.ch[f], k.n[f]) < 10) != (jsDTFStyle(f, t.ch, t.n) < 10) {
            toks.append(t)
            continue
        }
        switch f {
        case jsDTFHour:
            t.ch = rc == 0x6A ? t.ch : rc
            t.n = max(min(rn, 2), min(t.n, 2))
        case jsDTFMinute, jsDTFSecond:
            break
        case jsDTFZone:
            t.ch = rc; t.n = rn
        case jsDTFWeekday:
            if t.ch == 0x45 { t.n = rn } else { t.n = rn <= 3 ? max(3, rn) : rn }
        case jsDTFMonth, jsDTFYear, jsDTFDay, jsDTFEra, jsDTFFlex:
            t.n = rn
        default:
            break
        }
        toks.append(t)
    }
    // Fractional seconds: after the seconds, joined by the decimal sign.
    if req.has(jsDTFFraction) && !toks.contains(where: { $0.ch == 0x53 }) {
        if let si = toks.lastIndex(where: { $0.ch == 0x73 }) {
            toks.insert(JSDTFTok(ch: 0x53, n: req.n[jsDTFFraction]), at: si + 1)
            toks.insert(JSDTFTok(lit: decimal), at: si + 1)
        }
    }
    return toks
}

// MARK: Locale data

/// One DateTimeFormat locale: its availableFormats, parsed once.
final class JSDTFLocale {
    let loc: String                 // CLDR locale id ("" = built-in en)
    let data: JSIntlData?
    var skeletons: [(skel: JSDTFSkel, key: String, pattern: [UInt16])] = []
    var intervalKeys: [(skel: JSDTFSkel, key: String)] = []
    var valueCache: [String: String] = [:]
    var nu = "latn"

    init(loc: String, data: JSIntlData?) {
        self.loc = loc
        self.data = data
        let pre = "dates/calendars/gregorian/dateTimeFormats/availableFormats/"
        for k in keys(pre) {
            guard let s = jsDTFParseKey(k), let p = value("dateTimeFormats/availableFormats/" + k) else { continue }
            skeletons.append((s, k, Array(p.utf16)))
        }
        var seen: [String] = []
        for k in keys("dates/calendars/gregorian/dateTimeFormats/intervalFormats/") {
            guard let s = jsDTFParseKey(k), !seen.contains(k) else { continue }
            seen.append(k)
            intervalKeys.append((s, k))
        }
    }

    /// The child keys under a data path prefix ("a/b/" -> "c" for
    /// "a/b/c/..."), in path order, that this locale (or an ancestor) has.
    func keys(_ prefix: String) -> [String] {
        guard let d = data else { return jsDTFBuiltinKeys(prefix) }
        let paths = d.list("LPTH")
        let pb = Array(prefix.utf8)
        // Lower bound of the prefix.
        var lo = 0, hi = paths.count
        while lo < hi {
            let m = (lo + hi) / 2
            if paths.compare(m, pb) < 0 { lo = m + 1 } else { hi = m }
        }
        var out: [String] = []
        var i = lo
        while i < paths.count {
            let r = paths.range(i)
            guard r.count >= pb.count, Array(d.b[r.lowerBound..<(r.lowerBound + pb.count)]) == pb else { break }
            var e = r.lowerBound + pb.count
            while e < r.upperBound && d.b[e] != 0x2F { e += 1 }
            let k = d.string((r.lowerBound + pb.count)..<e)
            if out.last != k {
                let full = d.string(r)
                if d.localeValue(loc, full) != nil { out.append(k) }
            }
            i += 1
        }
        return out
    }

    /// A Gregorian calendar value ("months/format/wide/1").
    func value(_ path: String) -> String? {
        if let v = valueCache[path] { return v }
        let v: String?
        if let d = data { v = d.localeValue(loc, "dates/calendars/gregorian/" + path) }
        else { v = jsDTFBuiltinEn(path) }
        if let s = v, valueCache.count < 512 { valueCache[path] = s }
        return v
    }

    /// Any locale value (time zone names, number symbols, fields).
    func any(_ path: String) -> String? {
        if let d = data { return d.localeValue(loc, path) }
        return nil
    }
}

extension JSIntlData {
    /// The DateTimeFormat locale for a CLDR id (cached for the runtime).
    func dtfLocale(_ loc: String) -> JSDTFLocale {
        if let l = dtfLocales[loc] { return l }
        let l = JSDTFLocale(loc: loc, data: self)
        if dtfLocales.count < 64 { dtfLocales[loc] = l }
        return l
    }
}

/// The CLDR data locale for a tag (no -u-), or nil when the data file
/// has no locale for its language. Without data only English exists.
func jsDTFDataLocale(_ tag: String, _ data: JSIntlData?) -> String? {
    guard let id = JSLocaleID.parse(tag) else { return nil }
    guard let d = data else { return id.language == "en" ? "" : nil }
    let locs = d.list("LOCS")
    func has(_ s: String) -> Bool { s != "und" && locs.find(s) != nil }
    let b = id.base
    var cands: [String] = []
    let l = b.language
    if !b.script.isEmpty && !b.region.isEmpty { cands.append(l + "-" + b.script + "-" + b.region) }
    if !b.region.isEmpty { cands.append(l + "-" + b.region) }
    if !b.script.isEmpty { cands.append(l + "-" + b.script) }
    let m = b.maximized(d)
    let ml = JSLocaleIDBase(language: l).maximized(d)
    if !m.script.isEmpty && !m.region.isEmpty { cands.append(l + "-" + m.script + "-" + m.region) }
    if !m.region.isEmpty { cands.append(l + "-" + m.region) }
    // The script only matters when it is not the language's default.
    if !m.script.isEmpty && m.script != ml.script { cands.append(l + "-" + m.script) }
    let px = d.list("LPXT")
    for c in cands {
        if has(c) { return c }
        if let p = px.lookup(c), has(p) { return p }
    }
    if has(l) { return l }
    return nil
}

/// The locale predicate of DateTimeFormat (and the Date/Temporal
/// toLocaleString methods): any tag of a language with data.
func jsDTFAvailable(_ data: JSIntlData?) -> (String) -> Bool {
    return { (tag: String) -> Bool in
        guard let id = JSLocaleID.parse(tag), id.variants.isEmpty, !id.hasT, id.others.isEmpty, id.privateUse.isEmpty else { return false }
        return jsDTFDataLocale(tag, data) != nil
    }
}

/// The locale's hour cycles: (default, 12-hour, 24-hour) from CLDR
/// timeData (lang_REGION, REGION, 001).
func jsDTFHourCycles(_ tag: String, _ data: JSIntlData?) -> (String, String, String) {
    guard let d = data, let id = JSLocaleID.parse(tag) else { return ("h12", "h12", "h23") }
    var b = id.base
    var region = b.region
    if let rg = id.keyword("rg"), rg.utf8.count >= 3 { region = jsLocUpper(String(rg.prefix(2))) }
    if region.isEmpty { b = b.maximized(d); region = b.region }
    let hour = d.list("HOUR")
    let v = hour.lookup(b.language + "_" + region) ?? hour.lookup(region) ?? hour.lookup("001") ?? "h hb H hB"
    let f = v.split(separator: " ")
    func cycle(_ s: Substring) -> String? {
        guard let c = s.utf8.first else { return nil }
        switch c {
        case 0x68: return "h12"
        case 0x48: return "h23"
        case 0x4B: return "h11"
        case 0x6B: return "h24"
        default: return nil
        }
    }
    let dflt = f.first.flatMap(cycle) ?? "h12"
    var h12 = "h12"
    for s in f.dropFirst() {
        if let c = cycle(s), c == "h12" || c == "h11" { h12 = c; break }
    }
    if dflt == "h12" || dflt == "h11" { h12 = dflt }
    return (dflt, h12, "h23")
}

/// The locale's default numbering system (CLDR defaultNumberingSystem):
/// the requested tag's own CLDR locale first (ar-EG), then the data locale.
func jsDTFDefaultNumbering(_ tag: String, _ loc: String, _ data: JSIntlData?) -> String {
    guard let d = data else { return "latn" }
    if let b = JSLocaleID.parse(tag)?.base {
        var cands: [String] = []
        if !b.script.isEmpty && !b.region.isEmpty { cands.append(b.language + "-" + b.script + "-" + b.region) }
        if !b.region.isEmpty { cands.append(b.language + "-" + b.region) }
        for c in cands { if let v = d.list("DFNU").lookup(c) { return v } }
    }
    var l = loc
    var n = 0
    while n < 8 {
        if let v = d.list("DFNU").lookup(l) { return v }
        if l == "und" || l.isEmpty { break }
        l = d.list("LPAR").lookup(l) ?? "und"
        n += 1
    }
    return "latn"
}

/// The numbering systems DateTimeFormat accepts. Intl.supportedValuesOf
/// has one list for DateTimeFormat, NumberFormat and RelativeTimeFormat
/// (test262 checks each against it), so this is the shared
/// jsIntlNumberingSystems. MERGE POINT (T12 part 2b): when NumberFormat's
/// list grows to every simple-digit system, DateTimeFormat formats them
/// too (jsDTFDigits handles any numeric system of the data file);
/// jsDTFAllNumberingSystems is that list.
func jsDTFNumberingSystems(_ data: JSIntlData?) -> [String?] {
    return jsIntlNumberingSystems
}

/// Every numeric numbering system of the data file (latn first).
func jsDTFAllNumberingSystems(_ data: JSIntlData?) -> [String?] {
    var out: [String?] = ["latn"]
    if let d = data {
        let l = d.list("NUMS")
        var i = 0
        while i < l.count {
            let k = l.key(i)
            if k != "latn" { out.append(k) }
            i += 1
        }
    }
    return out
}

/// The ten digits of a numeric numbering system (nil for latn/unknown).
/// MERGE POINT (T12 part 2b): the minimum digit substitution DateTimeFormat
/// needs; NumberFormat's numbering systems may replace it.
func jsDTFDigits(_ nu: String, _ data: JSIntlData?) -> [[UInt16]]? {
    guard nu != "latn", let d = data, let s = d.list("NUMS").lookup(nu) else { return nil }
    var out: [[UInt16]] = []
    for ch in s.unicodeScalars { out.append(Array(String(ch).utf16)) }
    return out.count == 10 ? out : nil
}

// MARK: Formats

/// A chosen format: date pattern, time pattern and glue ("{1}, {0}"); a
/// side may be empty.
struct JSDTFFormat {
    var date: [UInt16] = []
    var time: [UInt16] = []
    var glue: [UInt16] = []

    var tokens: [JSDTFTok] {
        if date.isEmpty { return jsDTFTokens(time) }
        if time.isEmpty { return jsDTFTokens(date) }
        return jsDTFGlue(glue, jsDTFTokens(date), jsDTFTokens(time))
    }
    var skeleton: JSDTFSkel { jsDTFSkelOf(tokens) }

    /// "date\u{1}time\u{1}glue" (the stored form).
    var encoded: [UInt16] { date + [1] + time + [1] + glue }
    init() {}
    init(date: [UInt16], time: [UInt16], glue: [UInt16]) { self.date = date; self.time = time; self.glue = glue }
    init?(encoded e: [UInt16]) {
        let parts = e.split(separator: 1, omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        date = Array(parts[0]); time = Array(parts[1]); glue = Array(parts[2])
    }
}

/// Substitutes {1} = date and {0} = time into a glue pattern.
func jsDTFGlue(_ glue: [UInt16], _ date: [JSDTFTok], _ time: [JSDTFTok]) -> [JSDTFTok] {
    var out: [JSDTFTok] = []
    for t in jsDTFTokens(glue) {
        if t.ch != 0 { out.append(t); continue }
        var lit: [UInt16] = []
        var i = 0
        let u = t.lit
        while i < u.count {
            if u[i] == 0x7B && i + 2 < u.count && u[i + 2] == 0x7D && (u[i + 1] == 0x30 || u[i + 1] == 0x31) {
                if !lit.isEmpty { out.append(JSDTFTok(lit: lit)); lit = [] }
                out.append(contentsOf: u[i + 1] == 0x31 ? date : time)
                i += 3
                continue
            }
            lit.append(u[i]); i += 1
        }
        if !lit.isEmpty { out.append(JSDTFTok(lit: lit)) }
    }
    return out
}

extension JSDTFLocale {
    /// The decimal sign of the numbering system `nu` (set by the caller
    /// before choosing formats; only fractional seconds use it).
    var decimal: [UInt16] {
        if let v = any("numbers/symbols-numberSystem-" + nu + "/decimal") ?? any("numbers/symbols-numberSystem-latn/decimal") {
            return Array(v.utf16)
        }
        return [0x2E]
    }

    /// The best availableFormats pattern for a request (all fields), or
    /// one built by appending the missing fields (ICU getBestAppending).
    func bestAppending(_ req: JSDTFSkel) -> [JSDTFTok] {
        var best = -1, bestD = Int.max, bestMissing = 0
        for (i, s) in skeletons.enumerated() {
            let (d, missing, extra) = jsDTFDistance(req, s.skel)
            if extra != 0 { continue }
            if d < bestD { best = i; bestD = d; bestMissing = missing }
        }
        var toks: [JSDTFTok] = []
        var missing = 0
        if best >= 0 {
            toks = jsDTFAdjust(jsDTFTokens(skeletons[best].pattern), req, decimal: decimal, key: skeletons[best].skel)
            missing = bestMissing
        } else {
            for i in 0..<jsDTFFieldCount where req.has(i) { missing |= 1 << i }
        }
        if req.has(jsDTFFraction) && toks.contains(where: { $0.ch == 0x53 }) { missing &= ~(1 << jsDTFFraction) }
        // Append each missing field (in field order) with appendItems.
        for i in 0..<jsDTFFieldCount where missing & (1 << i) != 0 {
            var c = req.ch[i]
            if i == jsDTFHour && c == 0x6A { c = 0x68 }
            var field = [JSDTFTok(ch: c, n: req.n[i])]
            if i == jsDTFHour && (c == 0x68 || c == 0x4B) && !req.has(jsDTFFlex) {
                field += [JSDTFTok(lit: [0x20]), JSDTFTok(ch: 0x61, n: 1)]
            }
            if toks.isEmpty { toks = field; continue }
            let name = ["Era", "Year", "Month", "Day-Of-Week", "Day", "Hour", "Hour", "Hour", "Minute", "Second", "Second", "Timezone"][i]
            var ap = value("dateTimeFormats/appendItems/" + name) ?? (i == jsDTFZone || i == jsDTFEra ? "{0} {1}" : "{0} ({2}: {1})")
            if ap.components(separatedByString: "{2}").count > 1 {
                let fname = ["era", "year", "month", "weekday", "day", "dayperiod", "dayperiod", "hour", "minute", "second", "second", "zone"][i]
                let dn = any("dates/fields/" + fname + "/displayName") ?? fname
                ap = ap.replacingPlain("{2}", dn)
            }
            var out: [JSDTFTok] = []
            for t in jsDTFTokens(Array(ap.utf16)) {
                if t.ch != 0 { out.append(t); continue }
                var lit: [UInt16] = []
                var k = 0
                let u = t.lit
                while k < u.count {
                    if u[k] == 0x7B && k + 2 < u.count && u[k + 2] == 0x7D && (u[k + 1] == 0x30 || u[k + 1] == 0x31) {
                        if !lit.isEmpty { out.append(JSDTFTok(lit: lit)); lit = [] }
                        out.append(contentsOf: u[k + 1] == 0x30 ? toks : field)
                        k += 3
                        continue
                    }
                    lit.append(u[k]); k += 1
                }
                if !lit.isEmpty { out.append(JSDTFTok(lit: lit)) }
            }
            toks = out
        }
        return toks
    }

    /// The glue for a date + time pair (dateTimeFormats-atTime, chosen by
    /// the date's month and weekday widths as ICU does).
    func glue(_ style: String) -> [UInt16] {
        if let v = value("dateTimeFormats-atTime/standard/" + style) ?? value("dateTimeFormats/" + style) { return Array(v.utf16) }
        return Array("{1}, {0}".utf16)
    }

    /// The format for requested fields (the request's hour letter already
    /// follows the hour cycle).
    func format(_ req: JSDTFSkel) -> JSDTFFormat {
        var best = -1, bestD = Int.max
        for (i, s) in skeletons.enumerated() {
            let (d, missing, extra) = jsDTFDistance(req, s.skel)
            if missing != 0 || extra != 0 { continue }
            if d < bestD { best = i; bestD = d }
        }
        if best >= 0 && !(req.hasDate && req.hasTime) {
            let toks = jsDTFAdjust(jsDTFTokens(skeletons[best].pattern), req, decimal: decimal, key: skeletons[best].skel)
            let p = jsDTFPattern(toks)
            return req.hasDate ? JSDTFFormat(date: p, time: [], glue: []) : JSDTFFormat(date: [], time: p, glue: [])
        }
        let dreq = req.only(0...4), treq = req.only(5...11)
        if dreq.isEmpty { return JSDTFFormat(date: [], time: jsDTFPattern(bestAppending(treq)), glue: []) }
        if treq.isEmpty { return JSDTFFormat(date: jsDTFPattern(bestAppending(dreq)), time: [], glue: []) }
        let dp = jsDTFPattern(bestAppending(dreq)), tp = jsDTFPattern(bestAppending(treq))
        var style = "short"
        if dreq.n[jsDTFMonth] == 4 { style = dreq.has(jsDTFWeekday) ? "full" : "long" }
        else if dreq.n[jsDTFMonth] == 3 { style = "medium" }
        return JSDTFFormat(date: dp, time: tp, glue: glue(style))
    }

    /// dateStyle/timeStyle: the CLDR dateFormats/timeFormats, the time one
    /// regenerated when the hour cycle differs from its pattern's.
    func styleFormat(dateStyle: String?, timeStyle: String?, hc: String) -> JSDTFFormat {
        var f = JSDTFFormat()
        if let s = dateStyle { f.date = jsDTFPattern(jsDTFTokens(Array((value("dateFormats/" + s) ?? "M/d/yy").utf16))) }
        if let s = timeStyle {
            var toks = jsDTFTokens(Array((value("timeFormats/" + s) ?? "h:mm a").utf16))
            let want = jsDTFHourChar(hc)
            if let h = toks.first(where: { $0.ch != 0 && jsDTFFieldIndex($0.ch) == jsDTFHour }), h.ch != want {
                if jsDTFHourBase(h.ch) == jsDTFHourBase(want) {
                    for i in 0..<toks.count where toks[i].ch == h.ch { toks[i].ch = want }
                } else {
                    var req = jsDTFSkelOf(toks)
                    req.clear(jsDTFAmPm)
                    req.set(jsDTFHour, want, h.n)
                    toks = jsDTFTokens(format(req).time)
                }
            }
            f.time = jsDTFPattern(toks)
        }
        if dateStyle != nil && timeStyle != nil { f.glue = glue(dateStyle!) }
        return f
    }
}

// MARK: Formatting

/// The wall-clock fields of the value being formatted.
struct JSDTFLocal {
    var year = 1970, month = 1, day = 1, weekday = 4    // weekday 0 = Sunday
    var hour = 0, minute = 0, second = 0, ms = 0
    var utcSeconds = 0          // for zone names
    var offset = 0              // UTC offset, seconds
    var dst = false
    var zone: JSIntlTZ? = nil   // nil: plain (no zone)
}

/// Local fields of UTC seconds + milliseconds in a zone.
func jsDTFLocal(utcSeconds s: Int, ms: Int, tz: JSIntlTZ) -> JSDTFLocal {
    let (off, dst) = tz.offsetSeconds(s)
    var l = jsDTFLocal(localSeconds: s + off, ms: ms)
    l.utcSeconds = s; l.offset = off; l.dst = dst; l.zone = tz
    return l
}

/// Fields of wall-clock seconds since the epoch.
func jsDTFLocal(localSeconds ls: Int, ms: Int) -> JSDTFLocal {
    var l = JSDTFLocal()
    let days = jstFloorDiv(ls, 86400)
    let sod = ls - days * 86400
    let d = jstDateFromEpochDays(days)
    l.year = d.year; l.month = d.month; l.day = d.day
    l.weekday = jstMod(days + 4, 7)
    l.hour = sod / 3600; l.minute = (sod / 60) % 60; l.second = sod % 60
    l.ms = ms
    return l
}

let jsDTFDayKeys = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

extension JSDTFLocale {
    func widthName(_ n: Int, short: Bool = false) -> String {
        if short && n == 6 { return "short" }
        return n <= 3 ? "abbreviated" : n == 4 ? "wide" : n == 5 ? "narrow" : "abbreviated"
    }

    func monthName(_ m: Int, _ n: Int, standAlone: Bool) -> String {
        let w = widthName(n)
        if standAlone, let v = value("months/stand-alone/" + w + "/" + String(m)) { return v }
        return value("months/format/" + w + "/" + String(m)) ?? String(m)
    }

    func dayName(_ wd: Int, _ n: Int, standAlone: Bool) -> String {
        let w = widthName(n, short: true)
        let k = jsDTFDayKeys[wd]
        if standAlone, let v = value("days/stand-alone/" + w + "/" + k) { return v }
        return value("days/format/" + w + "/" + k) ?? value("days/format/abbreviated/" + k) ?? k
    }

    func eraName(_ e: Int, _ n: Int) -> String {
        let w = n <= 3 ? "eraAbbr" : n == 4 ? "eraNames" : "eraNarrow"
        return value("eras/" + w + "/" + String(e)) ?? value("eras/eraAbbr/" + String(e)) ?? (e == 1 ? "AD" : "BC")
    }

    func ampm(_ pm: Bool, _ n: Int) -> String {
        let w = widthName(n)
        let k = pm ? "pm" : "am"
        return value("dayPeriods/format/" + w + "/" + k) ?? value("dayPeriods/format/abbreviated/" + k) ?? (pm ? "PM" : "AM")
    }

    /// The flexible day period (B) of a time, from the DPRU rules.
    func flexPeriod(_ l: JSDTFLocal, _ n: Int) -> String {
        let lang = loc.isEmpty ? "en" : String(loc.split(separator: "-").first ?? "en")
        let rules: String? = data == nil ? jsDTFBuiltinDayPeriods : (data!.list("DPRU").lookup(loc) ?? data!.list("DPRU").lookup(lang))
        guard let r = rules else { return ampm(l.hour >= 12, n) }
        let mins = l.hour * 60 + l.minute
        var name: String? = nil
        for item in r.split(separator: ";") {
            if let at = item.firstIndex(of: "@") {
                let nm = String(item[item.startIndex..<at])
                guard nm == "noon", let v = Int(item[item.index(after: at)...]) else { continue }
                if mins == v && l.second == 0 { name = nm; break }
                continue
            }
            guard let colon = item.firstIndex(of: ":") else { continue }
            let nm = String(item[item.startIndex..<colon])
            let range = item[item.index(after: colon)...].split(separator: "-")
            guard range.count == 2, let a = Int(range[0]), let b = Int(range[1]) else { continue }
            let inside = a < b ? (mins >= a && mins < b) : (mins >= a || mins < b)
            if inside && name == nil { name = nm }
        }
        guard let nm = name else { return ampm(l.hour >= 12, n) }
        let w = widthName(n)
        return value("dayPeriods/format/" + w + "/" + nm) ?? value("dayPeriods/format/abbreviated/" + nm) ?? ampm(l.hour >= 12, n)
    }
}

/// Number text with the numbering system's digits.
struct JSDTFDigits {
    var digits: [[UInt16]]? = nil

    func num(_ v: Int, _ minDigits: Int) -> [UInt16] {
        var s = Array(String(v < 0 ? -v : v).utf16)
        while s.count < minDigits { s.insert(0x30, at: 0) }
        var out: [UInt16] = v < 0 ? [0x2D] : []
        for c in s {
            if let d = digits, c >= 0x30 && c <= 0x39 { out.append(contentsOf: d[Int(c - 0x30)]) } else { out.append(c) }
        }
        return out
    }
    func text(_ s: [UInt16]) -> [UInt16] {
        guard let d = digits else { return s }
        var out: [UInt16] = []
        for c in s {
            if c >= 0x30 && c <= 0x39 { out.append(contentsOf: d[Int(c - 0x30)]) } else { out.append(c) }
        }
        return out
    }
}

extension JSDTFLocale {
    /// The parts of a pattern for a value.
    func parts(_ toks: [JSDTFTok], _ l: JSDTFLocal, _ dg: JSDTFDigits) -> [JSIntlPart] {
        var out: [JSIntlPart] = []
        func add(_ type: String, _ text: [UInt16]) {
            if type == "literal", let last = out.last, last.type == "literal" {
                out[out.count - 1].text += text
                return
            }
            out.append(JSIntlPart(type: type, text: text))
        }
        func s(_ x: String) -> [UInt16] { Array(x.utf16) }
        let eraYear = l.year > 0 ? l.year : 1 - l.year
        for t in toks {
            if t.ch == 0 { add("literal", t.lit); continue }
            let n = t.n
            switch t.ch {
            case 0x47: add("era", s(eraName(l.year > 0 ? 1 : 0, n)))
            case 0x79, 0x59, 0x75, 0x72:
                let y = t.ch == 0x75 || t.ch == 0x72 ? l.year : eraYear
                if n == 2 { add("year", dg.num(jstMod(y, 100), 2)) } else { add("year", dg.num(y, n)) }
            case 0x4D, 0x4C:
                if n <= 2 { add("month", dg.num(l.month, n)) } else { add("month", s(monthName(l.month, n, standAlone: t.ch == 0x4C))) }
            case 0x45: add("weekday", s(dayName(l.weekday, n, standAlone: false)))
            case 0x63, 0x65:
                if n <= 2 { add("weekday", dg.num(l.weekday == 0 ? 7 : l.weekday, n)) }
                else { add("weekday", s(dayName(l.weekday, n, standAlone: t.ch == 0x63))) }
            case 0x64: add("day", dg.num(l.day, n))
            case 0x61, 0x62: add("dayPeriod", s(ampm(l.hour >= 12, n)))
            case 0x42: add("dayPeriod", s(flexPeriod(l, n)))
            case 0x68: add("hour", dg.num(l.hour % 12 == 0 ? 12 : l.hour % 12, n))
            case 0x48, 0x6A: add("hour", dg.num(l.hour, n))
            case 0x4B: add("hour", dg.num(l.hour % 12, n))
            case 0x6B: add("hour", dg.num(l.hour == 0 ? 24 : l.hour, n))
            case 0x6D: add("minute", dg.num(l.minute, n))
            case 0x73: add("second", dg.num(l.second, n))
            case 0x53:
                var f = l.ms
                var k = 3
                while k > n { f /= 10; k -= 1 }
                add("fractionalSecond", dg.num(f, n))
            case 0x7A, 0x5A, 0x4F, 0x76, 0x56, 0x78, 0x58:
                if l.zone != nil { add("timeZoneName", dg.text(zoneName(l, t.ch, n))) }
            default:
                break
            }
        }
        // Drop literals left dangling by an omitted zone.
        while let last = out.last, last.type == "literal", l.zone == nil, toks.contains(where: { jsDTFFieldIndex($0.ch) == jsDTFZone }) {
            out.removeLast()
        }
        return out
    }
}

// MARK: Time zone names

extension JSDTFLocale {
    /// Localized GMT format: "GMT-8" (short) / "GMT-08:00" (long).
    func gmt(_ seconds: Int, long: Bool) -> [UInt16] {
        let fmt = any("dates/timeZoneNames/gmtFormat") ?? "GMT{0}"
        if seconds == 0 { return Array(fmt.replacingPlain("{0}", "").utf16) }
        let hf = any("dates/timeZoneNames/hourFormat") ?? "+HH:mm;-HH:mm"
        let sides = hf.split(separator: ";")
        let side = String(seconds < 0 && sides.count > 1 ? sides[1] : sides[0])
        let a = seconds < 0 ? -seconds : seconds
        let h = a / 3600, m = (a / 60) % 60, sec = a % 60
        var out: [UInt16] = []
        var u = Array(side.utf16)
        if !long {
            // "+HH:mm" -> "+H", with ":mm" only when there are minutes.
            var v: [UInt16] = []
            var i = 0
            while i < u.count {
                if u[i] == 0x48 { v.append(0x48); while i < u.count && u[i] == 0x48 { i += 1 }; continue }
                if u[i] == 0x6D || ((u[i] == 0x3A || u[i] == 0x2E) && i + 1 < u.count && u[i + 1] == 0x6D) {
                    if m != 0 || sec != 0 { v.append(u[i]) }
                    i += 1
                    continue
                }
                v.append(u[i]); i += 1
            }
            u = v
        }
        var i = 0
        while i < u.count {
            let c = u[i]
            if c == 0x48 || c == 0x6D {
                var j = i
                while j < u.count && u[j] == c { j += 1 }
                let v = c == 0x48 ? h : m
                out.append(contentsOf: Array(jsIntlPad(v, j - i).utf16))
                i = j
                continue
            }
            out.append(c); i += 1
        }
        if sec != 0 { out.append(0x3A); out.append(contentsOf: Array(jsIntlPad(sec, 2).utf16)) }
        return Array(fmt.replacingPlain("{0}", String(decoding: out, as: UTF16.self)).utf16)
    }

    /// A zone name for a pattern letter (z zzzz O OOOO v vvvv; others as
    /// long GMT).
    func zoneName(_ l: JSDTFLocal, _ c: UInt16, _ n: Int) -> [UInt16] {
        guard let tz = l.zone else { return [] }
        let long = n >= 4
        switch c {
        case 0x4F: return gmt(l.offset, long: long)
        case 0x7A, 0x76:
            let generic = c == 0x76
            let named = tz.realm != nil ? tz.realm!.named : tz.zone
            if let z = named, !z.isOffset {
                if let v = namedZone(z, l, long: long, generic: generic) { return Array(v.utf16) }
                return gmt(l.offset, long: long)
            }
            if tz.realm != nil && named == nil {
                // An embedder zone without a name: its own name when long.
                if long, let r = tz.realm { return Array(String(decoding: r.offsetMinutes(utc: Double(l.utcSeconds) * 1000).1, as: UTF8.self).utf16) }
                return gmt(l.offset, long: long)
            }
            if l.offset == 0 && !(tz.zone?.isOffset ?? false) { return Array((long ? utcLong : "UTC").utf16) }
            return gmt(l.offset, long: long)
        default:
            return gmt(l.offset, long: true)
        }
    }

    var utcLong: String { any("dates/timeZoneNames/zone/Etc/UTC/long/standard") ?? "Coordinated Universal Time" }

    func namedZone(_ z: JSTZone, _ l: JSDTFLocal, long: Bool, generic: Bool) -> String? {
        guard let (_, primary) = jstAvailableNamedZone(Array(z.id.utf8), data) else { return nil }
        if primary == "UTC" { return long ? utcLong : "UTC" }
        guard let d = data else { return nil }
        let width = long ? "/long/" : "/short/"
        let cid = d.list("TZCL").lookup(primary) ?? primary
        let types = generic ? ["generic"] : [l.dst ? "daylight" : "standard"]
        for type in types {
            if let v = any("dates/timeZoneNames/zone/" + cid + width + type) { return v }
        }
        if let periods = d.list("MZZN").lookup(primary) {
            for p in periods.split(separator: ";") {
                let f = p.split(separator: ",", omittingEmptySubsequences: false)
                guard f.count == 3, let ix = Int(f[0]) else { continue }
                if let from = Int(f[1]), l.utcSeconds < from { continue }
                if let to = Int(f[2]), l.utcSeconds >= to { continue }
                let mz = d.list("MZNM").string(ix)
                if let v = any("dates/timeZoneNames/metazone/" + mz + width + (generic ? "generic" : (l.dst ? "daylight" : "standard"))) { return v }
                break
            }
        }
        if generic {
            // Location format: the country's name when it has one zone.
            let rg = d.list("TZRG")
            var i = 0
            while i < rg.count {
                let zones = rg.value(i).split(separator: " ")
                if zones.count == 1 && String(zones[0]) == primary {
                    if let country = any("localeDisplayNames/territories/" + rg.key(i)),
                       let f = any("dates/timeZoneNames/regionFormat") {
                        return f.replacingPlain("{0}", country)
                    }
                    break
                }
                i += 1
            }
        }
        return nil
    }
}

// MARK: Ranges

/// The interval pattern split into (pattern, source) pieces.
struct JSDTFRangePiece {
    var toks: [JSDTFTok]
    var source: Int     // 0 shared, 1 start, 2 end
}

extension JSDTFLocale {
    /// The intervalFormats pattern for a skeleton and differing field
    /// letter, adjusted to the request; nil when there is none.
    func interval(_ toks: [JSDTFTok], _ diff: UInt16) -> [JSDTFTok]? {
        var req = jsDTFSkelOf(toks)
        req.clear(jsDTFAmPm)
        var key: String? = nil
        var bestD = Int.max
        for k in intervalKeys {
            let (d, missing, extra) = jsDTFDistance(req, k.skel)
            if missing != 0 || extra != 0 { continue }
            if d < bestD { bestD = d; key = k.key }
        }
        guard let k = key else { return nil }
        var letter = diff
        // Hour letters: the key's own (h or H).
        if diff == 0x68 || diff == 0x48 {
            letter = (k.utf16.contains(0x48)) ? 0x48 : 0x68
        }
        guard let p = value("dateTimeFormats/intervalFormats/" + k + "/" + String(decoding: [letter], as: UTF16.self)) else { return nil }
        var adj = req
        adj.clear(jsDTFFraction)
        return jsDTFAdjust(jsDTFTokens(Array(p.utf16)), adj, decimal: decimal)
    }

    var fallback: [UInt16] {
        Array((value("dateTimeFormats/intervalFormats/intervalFormatFallback") ?? "{0}\u{2009}\u{2013}\u{2009}{1}").utf16)
    }
}

/// Splits an interval pattern at its first repeated field: the first part
/// formats the start, the second the end; fields of one part that the
/// other lacks are shared.
func jsDTFSplitInterval(_ toks: [JSDTFTok]) -> [JSDTFRangePiece]? {
    var seen: [Int] = []
    var split = -1
    for (i, t) in toks.enumerated() where t.ch != 0 {
        guard let f = jsDTFFieldIndex(t.ch) else { continue }
        if seen.contains(f) { split = i; break }
        seen.append(f)
    }
    guard split > 0 else { return nil }
    let first = Array(toks[0..<split]), second = Array(toks[split...])
    func fields(_ ts: [JSDTFTok]) -> [Int] { ts.compactMap { $0.ch != 0 ? jsDTFFieldIndex($0.ch) : nil } }
    let f2 = fields(second), f1 = fields(first)
    var out: [JSDTFRangePiece] = []
    // First part: [shared prefix of fields absent from the second part]
    // [start: from the first field the second part repeats to the last
    // field] [shared: trailing literal].
    let startAt = first.firstIndex { $0.ch != 0 && f2.contains(jsDTFFieldIndex($0.ch) ?? -9) } ?? 0
    let lastField = first.lastIndex { $0.ch != 0 } ?? (first.count - 1)
    if startAt > 0 { out.append(JSDTFRangePiece(toks: Array(first[0..<startAt]), source: 0)) }
    out.append(JSDTFRangePiece(toks: Array(first[startAt...lastField]), source: 1))
    if lastField + 1 < first.count { out.append(JSDTFRangePiece(toks: Array(first[(lastField + 1)...]), source: 0)) }
    // Second part: end fields while the first part has them, then shared.
    var endTo = second.count - 1
    if let k = second.firstIndex(where: { $0.ch != 0 && !f1.contains(jsDTFFieldIndex($0.ch) ?? -9) }) {
        endTo = k - 1
        while endTo >= 0 && second[endTo].ch == 0 { endTo -= 1 }
    }
    if endTo >= 0 { out.append(JSDTFRangePiece(toks: Array(second[0...endTo]), source: 2)) }
    if endTo + 1 < second.count { out.append(JSDTFRangePiece(toks: Array(second[(endTo + 1)...]), source: 0)) }
    return out
}

/// The fallback "{0} – {1}" with whole patterns.
func jsDTFFallbackPieces(_ fallback: [UInt16], _ a: [JSDTFTok], _ b: [JSDTFTok]) -> [JSDTFRangePiece] {
    var out: [JSDTFRangePiece] = []
    var lit: [UInt16] = []
    var i = 0
    let u = fallback
    while i < u.count {
        if u[i] == 0x7B && i + 2 < u.count && u[i + 2] == 0x7D && (u[i + 1] == 0x30 || u[i + 1] == 0x31) {
            if !lit.isEmpty { out.append(JSDTFRangePiece(toks: [JSDTFTok(lit: lit)], source: 0)); lit = [] }
            out.append(JSDTFRangePiece(toks: u[i + 1] == 0x30 ? a : b, source: u[i + 1] == 0x30 ? 1 : 2))
            i += 3
            continue
        }
        lit.append(u[i] == 0x202F ? 0x20 : u[i]); i += 1
    }
    if !lit.isEmpty { out.append(JSDTFRangePiece(toks: [JSDTFTok(lit: lit)], source: 0)) }
    return out
}

/// The largest field (pattern letter) in which two values differ, among
/// era, year, month, day, am/pm, hour, minute, second, fraction; 0 if none.
func jsDTFDiffField(_ a: JSDTFLocal, _ b: JSDTFLocal, fsd: Int, flex: Bool, _ loc: JSDTFLocale) -> UInt16 {
    if (a.year > 0) != (b.year > 0) { return 0x47 }
    if a.year != b.year { return 0x79 }
    if a.month != b.month { return 0x4D }
    if a.day != b.day { return 0x64 }
    if flex {
        if loc.flexPeriod(a, 4) != loc.flexPeriod(b, 4) { return 0x42 }
    } else if (a.hour >= 12) != (b.hour >= 12) { return 0x61 }
    if a.hour != b.hour { return 0x68 }
    if a.minute != b.minute { return 0x6D }
    if a.second != b.second { return 0x73 }
    if fsd > 0 {
        var x = a.ms, y = b.ms, k = 3
        while k > fsd { x /= 10; y /= 10; k -= 1 }
        if x != y { return 0x53 }
    }
    return 0
}

/// The pattern field slot a diff letter stands for.
func jsDTFDiffSlot(_ c: UInt16) -> Int {
    switch c {
    case 0x47: return jsDTFEra
    case 0x79: return jsDTFYear
    case 0x4D: return jsDTFMonth
    case 0x64: return jsDTFDay
    case 0x42: return jsDTFFlex
    case 0x61: return jsDTFAmPm
    case 0x68: return jsDTFHour
    case 0x6D: return jsDTFMinute
    case 0x73: return jsDTFSecond
    default: return jsDTFFraction
    }
}

extension JSDTFLocale {
    /// PartitionDateTimeRangePattern's pieces for a format and two values;
    /// nil means "the same": format once, all shared.
    func rangePieces(_ f: JSDTFFormat, _ a: JSDTFLocal, _ b: JSDTFLocal) -> [JSDTFRangePiece]? {
        let all = f.tokens
        let sk = jsDTFSkelOf(all)
        let diff = jsDTFDiffField(a, b, fsd: sk.n[jsDTFFraction], flex: sk.has(jsDTFFlex), self)
        if diff == 0 { return nil }
        let slot = jsDTFDiffSlot(diff)
        // Is any field of the pattern as small as the difference?
        let order = [jsDTFEra, jsDTFYear, jsDTFMonth, jsDTFDay, jsDTFFlex, jsDTFAmPm, jsDTFHour, jsDTFMinute, jsDTFSecond, jsDTFFraction]
        let rank = order.firstIndex(of: slot) ?? 0
        var shown = false
        for (i, s) in order.enumerated() where i >= rank && sk.has(s) { shown = true }
        if sk.has(jsDTFWeekday) && rank <= 3 { shown = true }
        if !shown { return nil }
        let dateToks = jsDTFTokens(f.date), timeToks = jsDTFTokens(f.time)
        let dateDiff = rank <= 3
        if !f.date.isEmpty && !f.time.isEmpty {
            if dateDiff { return jsDTFFallbackPieces(fallback, all, all) }
            let tp = timePieces(timeToks, diff)
            // Glue the time range to the (shared) date.
            var out: [JSDTFRangePiece] = []
            for t in jsDTFGlue(f.glue, [JSDTFTok(ch: 0xFFFF, n: 1)], [JSDTFTok(ch: 0xFFFE, n: 1)]) {
                if t.ch == 0xFFFF { out.append(JSDTFRangePiece(toks: dateToks, source: 0)) }
                else if t.ch == 0xFFFE { out.append(contentsOf: tp) }
                else { out.append(JSDTFRangePiece(toks: [t], source: 0)) }
            }
            return out
        }
        if !f.date.isEmpty { return timePieces(dateToks, diff) }
        return timePieces(timeToks, diff)
    }

    func timePieces(_ toks: [JSDTFTok], _ diff: UInt16) -> [JSDTFRangePiece] {
        let sk = jsDTFSkelOf(toks)
        // The largest letter the pattern shows at or below the difference.
        var letters: [UInt16] = [diff]
        switch diff {
        case 0x47: letters += [0x79, 0x4D, 0x64]
        case 0x79: letters += [0x4D, 0x64]
        case 0x4D: letters += [0x64]
        case 0x61, 0x42: letters += [0x68]
        default: break
        }
        if !sk.has(jsDTFFraction) && diff != 0x73 && diff != 0x53 {
            for c in letters where sk.has(jsDTFDiffSlot(c)) || ((c == 0x61 || c == 0x42) && sk.has(jsDTFHour)) {
                if let p = interval(toks, c), let pieces = jsDTFSplitInterval(p) { return pieces }
            }
        }
        return jsDTFFallbackPieces(fallback, toks, toks)
    }
}

// MARK: Built-in English (no data file)

/// The built-in en availableFormats keys and values (a subset of CLDR's).
let jsDTFBuiltinFormats: [(String, String)] = [
    ("Bh", "h B"), ("Bhm", "h:mm B"), ("Bhms", "h:mm:ss B"), ("d", "d"), ("E", "ccc"), ("Ed", "d E"),
    ("Ehm", "E h:mm a"), ("EHm", "E HH:mm"), ("Ehms", "E h:mm:ss a"), ("EHms", "E HH:mm:ss"),
    ("Gy", "y G"), ("GyMd", "M/d/y G"), ("GyMMM", "MMM y G"), ("GyMMMd", "MMM d, y G"), ("GyMMMEd", "E, MMM d, y G"),
    ("h", "h a"), ("H", "HH"), ("hm", "h:mm a"), ("Hm", "HH:mm"), ("hms", "h:mm:ss a"), ("Hms", "HH:mm:ss"),
    ("hmsv", "h:mm:ss a v"), ("Hmsv", "HH:mm:ss v"), ("hmv", "h:mm a v"), ("Hmv", "HH:mm v"),
    ("M", "L"), ("Md", "M/d"), ("MEd", "E, M/d"), ("MMM", "LLL"), ("MMMd", "MMM d"), ("MMMEd", "E, MMM d"),
    ("MMMMd", "MMMM d"), ("ms", "mm:ss"), ("y", "y"), ("yM", "M/y"), ("yMd", "M/d/y"), ("yMEd", "E, M/d/y"),
    ("yMMM", "MMM y"), ("yMMMd", "MMM d, y"), ("yMMMEd", "E, MMM d, y"), ("yMMMM", "MMMM y"),
]

let jsDTFBuiltinDayPeriods = "afternoon1:720-1080;evening1:1080-1260;midnight@0;morning1:0-720;night1:1260-1440;noon@720"

func jsDTFBuiltinKeys(_ prefix: String) -> [String] {
    if prefix.hasSuffix("availableFormats/") { return jsDTFBuiltinFormats.map { $0.0 } }
    return []
}

let jsDTFBuiltinMonths = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
let jsDTFBuiltinDays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

/// A Gregorian value of the built-in English data.
func jsDTFBuiltinEn(_ path: String) -> String? {
    let f = path.split(separator: "/").map { String($0) }
    guard let head = f.first else { return nil }
    switch head {
    case "dateTimeFormats":
        if f.count == 3 && f[1] == "availableFormats" {
            for (k, v) in jsDTFBuiltinFormats where k == f[2] { return v }
            return nil
        }
        if f.count == 2 { return "{1}, {0}" }
        if f.count == 3 && f[1] == "intervalFormats" && f[2] == "intervalFormatFallback" { return "{0}\u{2009}\u{2013}\u{2009}{1}" }
        if f.count == 3 && f[1] == "appendItems" {
            switch f[2] {
            case "Day-Of-Week", "Time-Day-Of-Week": return "{1}, {0}"
            case "Era", "Year", "Timezone": return "{0} {1}"
            default: return "{0} ({2}: {1})"
            }
        }
        return nil
    case "dateTimeFormats-atTime":
        guard f.count == 3 else { return nil }
        return f[2] == "full" || f[2] == "long" ? "{1} 'at' {0}" : "{1}, {0}"
    case "dateFormats":
        guard f.count == 2 else { return nil }
        switch f[1] {
        case "full": return "EEEE, MMMM d, y"
        case "long": return "MMMM d, y"
        case "medium": return "MMM d, y"
        default: return "M/d/yy"
        }
    case "timeFormats":
        guard f.count == 2 else { return nil }
        switch f[1] {
        case "full": return "h:mm:ss a zzzz"
        case "long": return "h:mm:ss a z"
        case "medium": return "h:mm:ss a"
        default: return "h:mm a"
        }
    case "months":
        guard f.count == 4, let m = Int(f[3]), m >= 1 && m <= 12 else { return nil }
        let name = jsDTFBuiltinMonths[m - 1]
        switch f[2] {
        case "wide": return name
        case "narrow": return String(name.prefix(1))
        default: return String(name.prefix(3))
        }
    case "days":
        guard f.count == 4, let i = jsDTFDayKeys.firstIndex(of: f[3]) else { return nil }
        let name = jsDTFBuiltinDays[i]
        switch f[2] {
        case "wide": return name
        case "narrow": return String(name.prefix(1))
        case "short": return String(name.prefix(2))
        default: return String(name.prefix(3))
        }
    case "eras":
        guard f.count == 3 else { return nil }
        let bc = f[2] == "0"
        switch f[1] {
        case "eraNames": return bc ? "Before Christ" : "Anno Domini"
        case "eraNarrow": return bc ? "B" : "A"
        default: return bc ? "BC" : "AD"
        }
    case "dayPeriods":
        guard f.count == 4 else { return nil }
        let narrow = f[2] == "narrow"
        switch f[3] {
        case "am": return narrow ? "a" : "AM"
        case "pm": return narrow ? "p" : "PM"
        case "noon": return narrow ? "n" : "noon"
        case "morning1": return "in the morning"
        case "afternoon1": return "in the afternoon"
        case "evening1": return "in the evening"
        case "night1": return "at night"
        default: return nil
        }
    default:
        return nil
    }
}
