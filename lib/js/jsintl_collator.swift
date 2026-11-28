// Intl.Collator and String.prototype.localeCompare (ECMA-402 §10; T12 Intl
// part 2b): the Unicode Collation Algorithm with the DUCET of Unicode 17.0
// as the root and CLDR 49's tailorings, compiled by gen_js_intl_data.py
// into the data file's COL* sections (the format is described there).
//
// Keys. A string is NFD-normalized, mapped to collation elements (longest
// contraction from the tailoring, then the root; single code points from
// the tailoring, the root runs, or the implicit weights for Han and
// unassigned code points), the tailoring's [reorder] applied to primaries,
// and compared level by level: sensitivity "base" (primary), "accent"
// (+ secondary), "case" (+ case level), "variant" (+ tertiary);
// ignorePunctuation is UCA "shifted" (variable elements and the
// ignorables after them drop out); numeric (-u-kn) gives digit runs one
// primary sequence ordered by value; caseFirst (-u-kf) orders case first
// at the tertiary level. Not done: discontiguous contractions, the
// quaternary level, root's "search" rules (a language's search
// collation keeps its own rules), and the Han reorderings of zh, ja and ko.
// Building the elements polls the interrupt budget on long strings.
//
// Without a data file a small built-in ordering is used (the 9E one).

struct JSIntlCollation {
    var sensitivity = 3         // 0 base, 1 accent, 2 case, 3 variant
    var numeric = false
    var ignorePunctuation = false
    var upperFirst = false
    var tailoring = ""          // "de/phonebk"; empty = root
    var backwardsSecondary = false
    var reorder: [(Int, Int, Int)] = []
    var maxLen = 3
}

/// An expanded collation element.
struct JSCollCE {
    var p: UInt32
    var s: UInt32
    var t: UInt32               // bit 31 variable, bit 30 second implicit CE, bits 0-23 weight
}

final class JSIntlCollData {
    let d: JSIntlData
    let runs: (off: Int, n: Int)
    let multi: (off: Int, n: Int)
    let ces: (off: Int, n: Int)
    let starters: (off: Int, n: Int)
    let unified: (off: Int, n: Int)
    let implicit: (off: Int, n: Int)

    init?(_ d: JSIntlData) {
        self.d = d
        func sec(_ t: StaticString, _ rec: Int) -> (Int, Int)? {
            guard let s = d.section(t) else { return nil }
            let n = d.u32(s.off)
            guard 4 + n * rec <= s.len else { return nil }
            return (s.off + 4, n)
        }
        guard let r = sec("COLR", 12), let m = sec("COLM", 8), let c = sec("COLC", 4), let st = sec("COLS", 4),
              let u = sec("COLI", 8), let w = sec("COLW", 12) else { return nil }
        runs = r; multi = m; ces = c; starters = st; unified = u; implicit = w
    }

    static func expand(_ x: Int, k: Int = 0) -> JSCollCE {
        let p = UInt32((x & 0xFFFF) + k), s = UInt32((x >> 16) & 0x1FF), t = UInt32((x >> 25) & 0x1F)
        return JSCollCE(p: p << 16, s: s << 8, t: (t << 8) | (x & 0x40000000 != 0 ? 0x80000000 : 0))
    }

    /// Root CEs of one code point.
    func root(_ c: UInt32, into out: inout [JSCollCE]) {
        // Single-CE runs.
        var lo = 0, hi = runs.n - 1
        let cc = Int(c)
        while lo <= hi {
            let m = (lo + hi) / 2
            let p = runs.off + 12 * m
            let start = d.u32(p), count = d.u32(p + 4)
            if cc < start { hi = m - 1 } else if cc >= start + count { lo = m + 1 } else {
                out.append(JSIntlCollData.expand(d.u32(p + 8), k: d.u32(p + 8) & 0xFFFF == 0 ? 0 : cc - start))
                return
            }
        }
        lo = 0; hi = multi.n - 1
        while lo <= hi {
            let m = (lo + hi) / 2
            let p = multi.off + 8 * m
            let cp = d.u32(p)
            if cc < cp { hi = m - 1 } else if cc > cp { lo = m + 1 } else {
                let v = d.u32(p + 4)
                let ix = v & 0xFFFFFF, n = v >> 24
                for k in 0..<n where ix + k < ces.n { out.append(JSIntlCollData.expand(d.u32(ces.off + 4 * (ix + k)))) }
                return
            }
        }
        // Implicit weights (UCA 10.1.3).
        for i in 0..<implicit.n {
            let p = implicit.off + 12 * i
            if cc >= d.u32(p) && cc <= d.u32(p + 4) {
                let base = d.u32(p + 8)
                // The offset counts from the first range with this base
                // (Tangut and its supplement share FB00).
                var first = d.u32(p)
                for j in 0..<implicit.n where d.u32(implicit.off + 12 * j + 8) == base {
                    first = min(first, d.u32(implicit.off + 12 * j))
                }
                out.append(JSCollCE(p: UInt32(base) << 16, s: 0x20 << 8, t: 2 << 8))
                out.append(JSCollCE(p: UInt32((cc - first) | 0x8000) << 16, s: 0, t: 0x40000000))
                return
            }
        }
        var uni = false
        for i in 0..<unified.n {
            let p = unified.off + 8 * i
            if cc >= d.u32(p) && cc <= d.u32(p + 4) { uni = true; break }
        }
        let core = (cc >= 0x4E00 && cc <= 0x9FFF) || (cc >= 0xF900 && cc <= 0xFAFF)
        let base = uni && core ? 0xFB40 : (uni ? 0xFB80 : 0xFBC0)
        out.append(JSCollCE(p: UInt32(base + (cc >> 15)) << 16, s: 0x20 << 8, t: 2 << 8))
        out.append(JSCollCE(p: UInt32((cc & 0x7FFF) | 0x8000) << 16, s: 0, t: 0x40000000))
    }

    func isStarter(_ c: UInt32) -> Bool {
        var lo = 0, hi = starters.n - 1
        let cc = Int(c)
        while lo <= hi {
            let m = (lo + hi) / 2
            let v = d.u32(starters.off + 4 * m)
            if cc < v { hi = m - 1 } else if cc > v { lo = m + 1 } else { return true }
        }
        return false
    }

    /// COLX entry for "<name>\x01<sequence>".
    func lookup(_ name: [UInt8], _ seq: ArraySlice<UInt32>, into out: inout [JSCollCE]) -> Bool {
        var key = name
        key.append(1)
        for c in seq { jsIntlAppendUTF8(&key, c) }
        let l = d.list("COLX")
        guard let i = l.find(key) else { return false }
        let r = l.valueRange(i)
        var p = r.lowerBound
        while p + 12 <= r.upperBound {
            out.append(JSCollCE(p: UInt32(truncatingIfNeeded: d.u32(p)), s: UInt32(truncatingIfNeeded: d.u32(p + 4)),
                                t: UInt32(truncatingIfNeeded: d.u32(p + 8))))
            p += 12
        }
        return true
    }
}

func jsIntlAppendUTF8(_ out: inout [UInt8], _ c: UInt32) {
    if c < 0x80 { out.append(UInt8(c)) }
    else if c < 0x800 { out.append(UInt8(0xC0 | (c >> 6))); out.append(UInt8(0x80 | (c & 0x3F))) }
    else if c < 0x10000 {
        out.append(UInt8(0xE0 | (c >> 12))); out.append(UInt8(0x80 | ((c >> 6) & 0x3F))); out.append(UInt8(0x80 | (c & 0x3F)))
    } else {
        out.append(UInt8(0xF0 | (c >> 18))); out.append(UInt8(0x80 | ((c >> 12) & 0x3F)))
        out.append(UInt8(0x80 | ((c >> 6) & 0x3F))); out.append(UInt8(0x80 | (c & 0x3F)))
    }
}

/// Tertiary weights of uppercase forms in the DUCET (case level / caseFirst).
@inline(__always) func jsCollIsUpper(_ t: UInt32) -> Bool {
    switch (t & 0xFFFFFF) >> 8 {
    case 0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0E, 0x11, 0x12, 0x1D: return true
    default: return false
    }
}

extension JSRealm {
    /// The collation elements of a string.
    func intlCollElements(_ units: [UInt16], _ opt: JSIntlCollation, _ cd: JSIntlCollData) throws(JSThrow) -> [JSCollCE] {
        var cps = jsIntlCodePoints(jsStringNormalize(units, .nfd))
        var out: [JSCollCE] = []
        out.reserveCapacity(cps.count + 4)
        let tname = Array(opt.tailoring.utf8)
        let rootName: [UInt8] = Array("root".utf8)
        let digit0: UInt32 = 0x21E6 << 16
        var i = 0
        var n = cps.count
        var budget = 0
        while i < n {
            budget += 1
            if budget & 4095 == 0 { try checkInterrupt() }
            let c = cps[i]
            // Contractions (tailoring first), contiguous then discontiguous
            // (UCA S2.1: unblocked non-starters after the match).
            if i + 1 < cps.count && cd.isStarter(c) {
                var tmp: [JSCollCE] = []
                var end = i + 1
                var matched = false
                var L = min(max(opt.maxLen, 3), cps.count - i)
                while L >= 2 && !matched {
                    let seq = cps[i..<(i + L)]
                    if (!tname.isEmpty && cd.lookup(tname, seq, into: &tmp)) || cd.lookup(rootName, seq, into: &tmp) {
                        matched = true
                        end = i + L
                    } else { L -= 1 }
                }
                var seq = Array(cps[i..<end])
                var k = end
                var lastSkipped: UInt8 = 0
                while k < cps.count {
                    let cc = jsCombiningClass(cps[k])
                    if cc == 0 { break }
                    if lastSkipped == 0 || cc > lastSkipped {
                        var t2: [JSCollCE] = []
                        let s2 = seq + [cps[k]]
                        if (!tname.isEmpty && cd.lookup(tname, s2[...], into: &t2)) || cd.lookup(rootName, s2[...], into: &t2) {
                            tmp = t2
                            seq = s2
                            matched = true
                            cps.remove(at: k)
                            n -= 1
                            continue
                        }
                    }
                    lastSkipped = max(lastSkipped, cc)
                    k += 1
                }
                if matched {
                    out += tmp
                    i = end
                    continue
                }
            }
            let mark = out.count
            if tname.isEmpty || !cd.lookup(tname, cps[i...i], into: &out) { cd.root(c, into: &out) }
            i += 1
            // Numeric: a run of digits is one value.
            if opt.numeric && out.count == mark + 1 && out[mark].p >= digit0 && out[mark].p <= digit0 + (9 << 16)
                && out[mark].p & 0xFFFF == 0 {
                var digits: [UInt32] = [(out[mark].p - digit0) >> 16]
                out.removeLast()
                while i < n {
                    var tmp: [JSCollCE] = []
                    cd.root(cps[i], into: &tmp)
                    guard tmp.count == 1, tmp[0].p >= digit0, tmp[0].p <= digit0 + (9 << 16), tmp[0].p & 0xFFFF == 0 else { break }
                    digits.append((tmp[0].p - digit0) >> 16)
                    i += 1
                }
                var lead = 0
                while lead < digits.count - 1 && digits[lead] == 0 { lead += 1 }
                let sig = digits[lead...]
                out.append(JSCollCE(p: digit0 | UInt32(min(sig.count, 0xFFFF)), s: 0x20 << 8, t: 2 << 8))
                for dgt in sig { out.append(JSCollCE(p: digit0 + (dgt << 16), s: 0x20 << 8, t: 2 << 8)) }
            }
        }
        // Reorder primaries.
        if !opt.reorder.isEmpty {
            for k in 0..<out.count where out[k].p != 0 && out[k].t & 0x40000000 == 0 {
                let top = Int(out[k].p >> 16)
                for (lo, hi, nlo) in opt.reorder where top >= lo && top <= hi {
                    out[k].p = UInt32(top - lo + nlo) << 16 | (out[k].p & 0xFFFF)
                    break
                }
            }
        }
        // Shifted: variable elements and the ignorables after them drop out.
        if opt.ignorePunctuation {
            var after = false
            for k in 0..<out.count {
                if out[k].t & 0x80000000 != 0 { out[k] = JSCollCE(p: 0, s: 0, t: 0); after = true }
                else if out[k].p == 0 && after { out[k] = JSCollCE(p: 0, s: 0, t: 0) }
                else if out[k].p != 0 { after = false }
            }
        }
        return out
    }

    /// Three-way comparison (-1, 0, 1).
    func intlCollate(_ a: [UInt16], _ b: [UInt16], _ opt: JSIntlCollation) throws(JSThrow) -> Int {
        if a == b { return 0 }
        guard let d = intlData, let cd = JSIntlCollData(d) else { return jsIntlCollateBuiltin(a, b, opt) }
        let x = try intlCollElements(a, opt, cd), y = try intlCollElements(b, opt, cd)
        func level(_ f: (JSCollCE) -> UInt32?, backwards: Bool = false) -> Int {
            var u: [UInt32] = [], v: [UInt32] = []
            for e in x { if let w = f(e) { u.append(w) } }
            for e in y { if let w = f(e) { v.append(w) } }
            if backwards { u.reverse(); v.reverse() }
            let m = min(u.count, v.count)
            var k = 0
            while k < m { if u[k] != v[k] { return u[k] < v[k] ? -1 : 1 }; k += 1 }
            return u.count == v.count ? 0 : (u.count < v.count ? -1 : 1)
        }
        let p = level { $0.p != 0 ? $0.p : nil }
        if p != 0 || opt.sensitivity == 0 { return p }
        if opt.sensitivity == 1 || opt.sensitivity == 3 {
            let s = level({ $0.s != 0 ? $0.s : nil }, backwards: opt.backwardsSecondary)
            if s != 0 { return s }
        }
        if opt.sensitivity == 2 {
            // Case level: the case of each primary element.
            return level { e in
                guard e.p != 0 else { return nil }
                let up = jsCollIsUpper(e.t)
                return opt.upperFirst ? (up ? 0 : 1) : (up ? 1 : 0)
            }
        }
        if opt.sensitivity == 3 {
            return level { e in
                let t = e.t & 0xFFFFFF
                guard t != 0 else { return nil }
                if opt.upperFirst { return (jsCollIsUpper(e.t) ? 0 : 0x1000000) | t }
                return t
            }
        }
        return 0
    }
}

// MARK: Built-in ordering (no data file)

private struct JSCollElem {
    var primary: UInt32 = 0
    var accent: UInt32 = 0
    var upper = false
    var digitRun: [UInt8] = []
}

private func jsCollIsPunct(_ c: UInt32) -> Bool {
    if c < 0x80 { return !((c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)) }
    return (c >= 0x2000 && c <= 0x206F) || (c >= 0xA0 && c <= 0xBF) || c == 0xD7 || c == 0xF7 || (c >= 0x20A0 && c <= 0x20CF)
}

private func jsCollElements(_ units: [UInt16], _ opt: JSIntlCollation) -> [JSCollElem] {
    let nfd = jsIntlCodePoints(jsStringNormalize(units, .nfd))
    var out: [JSCollElem] = []
    var i = 0
    while i < nfd.count {
        let c = nfd[i]
        i += 1
        if (c >= 0x300 && c <= 0x36F) || (c >= 0x1AB0 && c <= 0x1AFF) || (c >= 0x20D0 && c <= 0x20FF) {
            if !out.isEmpty { out[out.count - 1].accent = out[out.count - 1].accent &* 31 &+ c }
            continue
        }
        var e = JSCollElem()
        if c >= 0x30 && c <= 0x39 {
            if opt.numeric {
                var run: [UInt8] = [UInt8(c - 0x30)]
                while i < nfd.count && nfd[i] >= 0x30 && nfd[i] <= 0x39 { run.append(UInt8(nfd[i] - 0x30)); i += 1 }
                var lead = 0
                while lead < run.count - 1 && run[lead] == 0 { lead += 1 }
                run.removeFirst(lead)
                e.primary = (2 << 24) | UInt32(run.count)
                e.digitRun = run
            } else { e.primary = (2 << 24) | (c - 0x30) }
        } else if jsCollIsPunct(c) {
            if opt.ignorePunctuation { continue }
            e.primary = ((c == 0x20 || c == 0xA0 || (c >= 0x2000 && c <= 0x200A) || c < 0x20) ? 0 : 1) << 24 | c
        } else {
            var base = c
            if c >= 0x41 && c <= 0x5A { base = c + 32; e.upper = true }
            else if c >= 0x80 && c < 0x10000 {
                let low = jsStringToLower([UInt16(truncatingIfNeeded: c)])
                if low.count == 1, UInt32(low[0]) != c { base = UInt32(low[0]); e.upper = true }
            }
            e.primary = (3 << 24) | base
        }
        out.append(e)
    }
    return out
}

func jsIntlCollateBuiltin(_ a: [UInt16], _ b: [UInt16], _ opt: JSIntlCollation) -> Int {
    let x = jsCollElements(a, opt), y = jsCollElements(b, opt)
    let n = min(x.count, y.count)
    var i = 0
    while i < n {
        if x[i].primary != y[i].primary { return x[i].primary < y[i].primary ? -1 : 1 }
        if opt.numeric && !x[i].digitRun.isEmpty {
            for k in 0..<x[i].digitRun.count where k < y[i].digitRun.count && x[i].digitRun[k] != y[i].digitRun[k] {
                return x[i].digitRun[k] < y[i].digitRun[k] ? -1 : 1
            }
        }
        i += 1
    }
    if x.count != y.count { return x.count < y.count ? -1 : 1 }
    if opt.sensitivity == 1 || opt.sensitivity == 3 {
        for k in 0..<n where x[k].accent != y[k].accent {
            if x[k].accent == 0 { return -1 }
            if y[k].accent == 0 { return 1 }
            return x[k].accent < y[k].accent ? -1 : 1
        }
    }
    if opt.sensitivity == 2 || opt.sensitivity == 3 {
        for k in 0..<n where x[k].upper != y[k].upper { return (x[k].upper == opt.upperFirst) ? -1 : 1 }
    }
    return 0
}

// MARK: Collation types and resolution

/// The collations every locale accepts besides its own tailorings.
let jsIntlCollatorCollations = ["emoji", "eor"]

/// BCP 47 collation types the data file has (supportedValuesOf).
func jsIntlCollationTypes(_ data: JSIntlData?) -> [String] {
    var set = jsIntlCollatorCollations
    if let d = data {
        let t = d.list("COLT")
        var i = 0
        while i < t.count {
            let k = t.key(i)
            if let slash = k.utf8.firstIndex(of: 0x2F) {
                let typ = String(k[k.index(after: slash)...])
                if typ != "standard" && typ != "search" && !set.contains(typ) { set.append(typ) }
            }
            i += 1
        }
    }
    return set.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
}

/// The tailoring key prefix of a locale ("sr_Latn", "de") or nil.
func jsIntlCollationLang(_ locale: String, _ data: JSIntlData?) -> String? {
    guard let d = data, let id = JSLocaleID.parse(locale) else { return nil }
    let t = d.list("COLT")
    var cands: [String] = []
    if !id.script.isEmpty { cands.append(id.language + "_" + id.script) }
    if id.language == "zh" { return nil }
    cands.append(id.language)
    for c in cands where t.find(c + "/standard") != nil { return c }
    return nil
}

/// The -u-co- values a locale supports (its tailorings plus emoji, eor).
func jsIntlCollationsFor(_ locale: String, _ data: JSIntlData?) -> [String] {
    var out: [String] = []
    if let d = data, let lang = jsIntlCollationLang(locale, d) {
        let t = d.list("COLT")
        let prefix = Array((lang + "/").utf8)
        var i = 0
        while i < t.count {
            let k = Array(t.key(i).utf8)
            if k.count > prefix.count && Array(k[0..<prefix.count]) == prefix {
                let typ = String(decoding: k[prefix.count...], as: UTF8.self)
                if typ != "standard" && typ != "search" { out.append(typ) }
            }
            i += 1
        }
    }
    for c in jsIntlCollatorCollations where !out.contains(c) { out.append(c) }
    return out.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
}

extension JSRealm {
    /// Collator's locales: the root collation serves every language, so
    /// every language CLDR knows is available.
    var intlCollatorAvailable: (String) -> Bool { intlSegmenterAvailable }

    func intlCollationSettings(_ name: String) -> String? {
        intlData?.list("COLT").lookup(name)
    }

    func intlCollatorResolve(_ locales: JSValue, _ options: JSValue) throws(JSThrow) -> JSValue {
        let requested = try intlCanonicalizeLocales(locales)
        let opts = try intlOptions(options)
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(opts)
        let usage = try intlGetString(opts, "usage", ["sort", "search"]) ?? "sort"
        _ = try intlGetString(opts, "localeMatcher", ["lookup", "best fit"])
        let collation = try intlGetString(opts, "collation", [])
        if let c = collation, !jsLocIsType(c) { throw throwRangeError("Invalid collation : " + c) }
        let numericOpt = try intlGetBool(opts, "numeric")
        let caseFirstOpt = try intlGetString(opts, "caseFirst", ["upper", "lower", "false"])
        let base = intlResolveLocale(requested, [], available: intlCollatorAvailable)
        let cos = jsIntlCollationsFor(base.dataLocale, intlData)
        let r = intlResolveLocale(requested, [
            JSIntlKeySpec(key: "co", values: [nil] + cos.map { .some($0) }, option: collation.map { .some($0) } ?? nil),
            JSIntlKeySpec(key: "kf", values: ["false", "lower", "upper"], option: caseFirstOpt.map { .some($0) } ?? nil),
            JSIntlKeySpec(key: "kn", values: ["false", "true"], option: numericOpt.map { .some($0 ? "true" : "false") } ?? nil),
        ], available: intlCollatorAvailable)
        let loc = r.locale
        let lang = jsIntlCollationLang(loc, intlData)
        let settings = lang.flatMap { intlCollationSettings($0 + "/standard") } ?? ""
        let numeric = (r.values["kn"] ?? nil) == "true"
        var caseFirst = (r.values["kf"] ?? nil) ?? "false"
        if caseFirstOpt == nil && (r.values["kf"] ?? nil) == nil && settings.utf8.count > 0
            && settings.components(separatedByString: "caseFirst=upper").count > 1 { caseFirst = "upper" }
        let sensitivity = try intlGetString(opts, "sensitivity", ["base", "accent", "case", "variant"]) ?? "variant"
        let defaultIgnore = settings.components(separatedByString: "alternate=shifted").count > 1
        let ignore = try intlGetBool(opts, "ignorePunctuation") ?? defaultIgnore
        let res = heap.newObject(proto: objectPrototype)
        _ = heap.root(res)
        intlDefine(res, "locale", loc)
        intlDefine(res, "usage", usage)
        intlDefine(res, "sensitivity", sensitivity)
        intlDefine(res, "ignorePunctuation", .bool(ignore))
        intlDefine(res, "collation", (r.values["co"] ?? nil) ?? "default")
        intlDefine(res, "numeric", .bool(numeric))
        intlDefine(res, "caseFirst", caseFirst)
        return res
    }

    func intlCollation(_ res: JSValue) -> JSIntlCollation {
        var c = JSIntlCollation()
        switch heap.intlRawString(res, "sensitivity") {
        case "base": c.sensitivity = 0
        case "accent": c.sensitivity = 1
        case "case": c.sensitivity = 2
        default: c.sensitivity = 3
        }
        c.numeric = heap.intlRawBool(res, "numeric")
        c.ignorePunctuation = heap.intlRawBool(res, "ignorePunctuation")
        c.upperFirst = heap.intlRawString(res, "caseFirst") == "upper"
        let loc = heap.intlRawString(res, "locale", "en")
        guard let d = intlData, let lang = jsIntlCollationLang(loc, d) else { return c }
        let co = heap.intlRawString(res, "collation")
        var name = lang + "/standard"
        if heap.intlRawString(res, "usage") == "search", intlCollationSettings(lang + "/search") != nil { name = lang + "/search" }
        else if co != "default", intlCollationSettings(lang + "/" + co) != nil { name = lang + "/" + co }
        guard let st = intlCollationSettings(name) else { return c }
        c.tailoring = name
        for item in st.components(separatedByString: ";") {
            let kv = item.components(separatedByString: "=")
            guard kv.count == 2 else { continue }
            switch kv[0] {
            case "maxlen": c.maxLen = Int(kv[1]) ?? 3
            case "n": if kv[1] == "0" { c.tailoring = "" }
            case "backwards": c.backwardsSecondary = kv[1] == "2"
            case "reorder":
                for m in kv[1].components(separatedByString: ",") {
                    let f = m.components(separatedByString: ":")
                    if f.count == 3, let a = Int(f[0]), let b = Int(f[1]), let n = Int(f[2]) { c.reorder.append((a, b, n)) }
                }
            default: break
            }
        }
        return c
    }
}

func jsInstallIntlCollator(_ realm: JSRealm, _ intl: JSValue) {
    let heap = realm.heap
    let cp = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(cp)
    realm.intlDefineClass(intl, "Collator", length: 0, proto: cp, supportedLocalesOf: false) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let proto = try realm.intlProto(args)
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        _ = realm.heap.root(proto)
        let res = try realm.intlCollatorResolve(args[0], args[1])
        return realm.intlNew(proto: proto, kind: .collator, resolved: res)
    }
    realm.defineMethod(realm.intrinsic(.intlCollatorConstructor), "supportedLocalesOf", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let tags = try realm.intlCanonicalizeLocales(args[0])
        if !args[1].isUndefined {
            let o = try realm.intlOptions(args[1])
            let d = realm.heap.rootDepth
            defer { realm.heap.popRoots(to: d) }
            _ = realm.heap.root(o)
            _ = try realm.intlGetString(o, "localeMatcher", ["lookup", "best fit"])
        }
        return realm.intlStringArray(realm.intlSupportedLocales(tags, available: realm.intlCollatorAvailable))
    }
    let boundCompare = realm.registerNative("", length: 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let c = realm.heap.slot(args.callee, 0)
        let res = realm.heap.slot(c, 1)
        let a = try realm.toStringValue(args[0])
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        _ = realm.heap.root(a)
        let b = try realm.toStringValue(args[1])
        _ = realm.heap.root(b)
        return .int32(Int32(try realm.intlCollate(realm.heap.stringUnits(a), realm.heap.stringUnits(b), realm.intlCollation(res))))
    }
    realm.defineGetter(cp, "compare") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        _ = try realm.intlThis(args.this, .collator, "get Intl.Collator.prototype.compare")
        let cached = realm.heap.slot(args.this, 2)
        if cached.isObject { return cached }
        let f = realm.nativeClosure(boundCompare, [args.this])
        realm.heap.setSlot(args.this, 2, f)
        return f
    }
    realm.defineMethod(cp, "resolvedOptions", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try realm.intlThis(args.this, .collator, "Intl.Collator.prototype.resolvedOptions")
        return realm.intlCopyOptions(res)
    }
    // String.prototype.localeCompare.
    let sp = realm.intrinsic(.stringPrototype)
    realm.defineMethod(sp, "localeCompare", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let this = args.this
        if this.isNullish { throw realm.throwTypeError("String.prototype.localeCompare called on null or undefined") }
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        let s = try realm.toStringValue(this)
        _ = realm.heap.root(s)
        let that = try realm.toStringValue(args[0])
        _ = realm.heap.root(that)
        var res: JSValue
        if args[1].isUndefined && args[2].isUndefined {
            // The default collator's options, resolved once per realm.
            res = realm.intrinsic(.intlDefaultCollator)
            if !res.isObject {
                res = try realm.intlCollatorResolve(.undefined, .undefined)
                realm.setIntrinsic(.intlDefaultCollator, res)
            }
        } else { res = try realm.intlCollatorResolve(args[1], args[2]) }
        _ = realm.heap.root(res)
        return .int32(Int32(try realm.intlCollate(realm.heap.stringUnits(s), realm.heap.stringUnits(that), realm.intlCollation(res))))
    }
}
