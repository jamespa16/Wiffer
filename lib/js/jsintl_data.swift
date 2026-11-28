// The Intl data file (JS_ROADMAP T12): CLDR + IANA tzdata compiled by
// lib/js/tools/gen_js_intl_data.py into rootfs/share/intl.dat (the format
// is described there). en-US formatting is built into lib/js; everything
// else (aliases, likely subtags, locale info, time zones, other locales)
// comes from this file, which the embedder supplies on demand:
//
//   runtime.intlDataLoader = { readFile("/share/intl.dat") }
//
// The loader runs at most once per runtime, the first time Intl, Temporal
// or Date needs data; realms share the result. Without a loader (or with a
// bad file) the engine keeps working: locales canonicalize structurally,
// only "en" is available, and the only named time zones are UTC and the
// Etc/GMT±N family.
//
// The bytes are read in place. The file is trusted (it ships on the
// rootfs) but every read is still bounds-checked: a truncated or corrupt
// file gives missing data, never a trap.

public final class JSIntlData {
    let b: [UInt8]
    /// DateTimeFormat locales, parsed on first use (jsintl_dtf_data.swift).
    var dtfLocales: [String: JSDTFLocale] = [:]
    private var dir: [(tag: UInt32, off: Int, len: Int)] = []
    /// T12 part 2b: per-runtime caches of decoded data (jsintl_support.swift).
    let cache2b = JSIntlCache2b()

    /// nil when the bytes are not a version-1 Intl data file.
    public init?(bytes: [UInt8]) {
        b = bytes
        guard b.count >= 16, b[0] == 0x57, b[1] == 0x4A, b[2] == 0x53, b[3] == 0x49,
              u16(4) == 1, u32(8) == b.count else { return nil }
        let n = u16(6)
        guard 16 + n * 12 <= b.count else { return nil }
        for i in 0..<n {
            let p = 16 + i * 12
            let off = u32(p + 4), len = u32(p + 8)
            guard off <= b.count, len <= b.count - off else { return nil }
            dir.append((UInt32(truncatingIfNeeded: u32(p)), off, len))
        }
    }

    // MARK: Raw reads (out of range reads give 0)

    @inline(__always) func u8(_ p: Int) -> Int { p >= 0 && p < b.count ? Int(b[p]) : 0 }
    func u16(_ p: Int) -> Int { u8(p) | u8(p + 1) << 8 }
    func u32(_ p: Int) -> Int { u16(p) | u16(p + 2) << 16 }
    func i32(_ p: Int) -> Int { Int(Int32(truncatingIfNeeded: u32(p))) }
    func i64(_ p: Int) -> Int { u32(p) | u32(p + 4) << 32 }

    /// A section by its four-character tag.
    func section(_ tag: StaticString) -> (off: Int, len: Int)? {
        let t = tag.utf8Start
        let want = UInt32(t[0]) | UInt32(t[1]) << 8 | UInt32(t[2]) << 16 | UInt32(t[3]) << 24
        for d in dir where d.tag == want { return (d.off, d.len) }
        return nil
    }

    func list(_ tag: StaticString) -> JSIntlList {
        guard let s = section(tag) else { return JSIntlList(d: self, count: 0, ends: 0, bytes: 0, limit: 0) }
        let n = u32(s.off)
        let ends = s.off + 4
        let bytes = ends + 4 * n
        guard n <= s.len / 4, bytes <= s.off + s.len else { return JSIntlList(d: self, count: 0, ends: 0, bytes: 0, limit: 0) }
        return JSIntlList(d: self, count: n, ends: ends, bytes: bytes, limit: s.off + s.len)
    }

    /// u16 array section entry i (0 when out of range).
    func u16At(_ tag: StaticString, _ i: Int) -> Int {
        guard let s = section(tag), i >= 0, i < u32(s.off), 4 + 2 * i + 2 <= s.len else { return 0 }
        return u16(s.off + 4 + 2 * i)
    }

    func string(_ r: Range<Int>) -> String {
        let lo = max(0, min(r.lowerBound, b.count)), hi = max(lo, min(r.upperBound, b.count))
        return String(decoding: b[lo..<hi], as: UTF8.self)
    }

    /// The VERS strings ("cldr 49.0.0", "tzdata 2026f", ...).
    public var versions: [String] {
        let l = list("VERS")
        var out: [String] = []
        var i = 0
        while i < l.count { out.append(l.string(i)); i += 1 }
        return out
    }
}

/// A list (or map) section: entries are byte ranges of the data.
struct JSIntlList {
    let d: JSIntlData
    let count: Int
    let ends: Int
    let bytes: Int
    let limit: Int

    func range(_ i: Int) -> Range<Int> {
        guard i >= 0 && i < count else { return 0..<0 }
        let s = i == 0 ? 0 : d.u32(ends + 4 * (i - 1))
        let e = d.u32(ends + 4 * i)
        let lo = bytes + s, hi = bytes + e
        guard s <= e, hi <= limit else { return 0..<0 }
        return lo..<hi
    }

    func string(_ i: Int) -> String { d.string(range(i)) }

    /// Compares entry i's key (up to its NUL, or the whole entry) with key.
    func compare(_ i: Int, _ key: [UInt8]) -> Int {
        let r = range(i)
        var p = r.lowerBound
        var k = 0
        while true {
            let atEnd = p >= r.upperBound || d.b[p] == 0
            if atEnd { return k == key.count ? 0 : -1 }
            if k == key.count { return 1 }
            let a = d.b[p], c = key[k]
            if a != c { return a < c ? -1 : 1 }
            p += 1; k += 1
        }
    }

    /// Binary search of a sorted list or map: the entry index of key.
    func find(_ key: [UInt8]) -> Int? {
        var lo = 0, hi = count
        while lo < hi {
            let m = (lo + hi) / 2
            let c = compare(m, key)
            if c == 0 { return m }
            if c < 0 { lo = m + 1 } else { hi = m }
        }
        return nil
    }

    func find(_ key: String) -> Int? { find(Array(key.utf8)) }

    /// A map entry's value range (after the NUL).
    func valueRange(_ i: Int) -> Range<Int> {
        let r = range(i)
        var p = r.lowerBound
        while p < r.upperBound && d.b[p] != 0 { p += 1 }
        return p < r.upperBound ? (p + 1)..<r.upperBound : r.upperBound..<r.upperBound
    }

    func value(_ i: Int) -> String { d.string(valueRange(i)) }
    func key(_ i: Int) -> String {
        let r = range(i)
        var p = r.lowerBound
        while p < r.upperBound && d.b[p] != 0 { p += 1 }
        return d.string(r.lowerBound..<p)
    }

    /// map lookup: the value for key.
    func lookup(_ key: String) -> String? {
        guard let i = find(key) else { return nil }
        return value(i)
    }
}

// MARK: Locale data (LOCS / LPAR / LPTH / LVAL / LENT)

extension JSIntlData {
    /// A CLDR locale's own data value for a path, without inheritance.
    func ownLocaleValue(_ loc: String, _ path: String) -> String? {
        let locs = list("LOCS")
        guard let li = locs.find(loc), let pi = list("LPTH").find(path), let s = section("LENT") else { return nil }
        let n = u32(s.off)
        guard li < n else { return nil }
        let start = li == 0 ? 0 : u32(s.off + 4 + 4 * (li - 1))
        let end = u32(s.off + 4 + 4 * li)
        let base = s.off + 4 + 4 * n
        var lo = start, hi = end
        while lo < hi {
            let m = (lo + hi) / 2
            let p = base + 6 * m
            guard p + 6 <= s.off + s.len else { return nil }
            let mp = u16(p)
            if mp == pi { return list("LVAL").string(u32(p + 2)) }
            if mp < pi { lo = m + 1 } else { hi = m }
        }
        return nil
    }

    /// A data value for a CLDR locale id, inherited through LPAR down to
    /// root ("und").
    public func localeValue(_ loc: String, _ path: String) -> String? {
        var l = loc
        var guardCount = 0
        while guardCount < 16 {
            if let v = ownLocaleValue(l, path) { return v }
            if l == "und" { return nil }
            l = list("LPAR").lookup(l) ?? "und"
            guardCount += 1
        }
        return nil
    }

    /// The CLDR locales that have data (sorted; "und" is root).
    public var dataLocales: [String] {
        let l = list("LOCS")
        var out: [String] = []
        var i = 0
        while i < l.count { out.append(l.string(i)); i += 1 }
        return out
    }
}

// MARK: The runtime hook

extension JSRuntime {
    /// The loaded Intl data (nil without a loader or with a bad file).
    public var intlData: JSIntlData? {
        if !intlDataState.tried {
            intlDataState.tried = true
            if let f = intlDataLoader, let bytes = f() { intlDataState.data = JSIntlData(bytes: bytes) }
        }
        return intlDataState.data
    }
}

final class JSIntlDataState {
    var tried = false
    var data: JSIntlData? = nil
}

extension JSRealm {
    var intlData: JSIntlData? { runtime.intlData }
}
