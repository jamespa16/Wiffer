// Time zones (JS_ROADMAP T11 interface, T12 data), shared by Temporal,
// Intl.DateTimeFormat and Date:
//
//   JSTZone(id:data:)            an available time zone identifier (offset
//                                "+05:30" or a named zone) -> its rules
//   zone.offsetNs(epochNs)       GetOffsetNanosecondsFor
//   zone.offsetSeconds(utc:)     the same in seconds, with the DST flag
//   zone.possibleEpochNs(dt)     GetPossibleEpochNanoseconds (no range check)
//   zone.transition(epochNs, next:)  GetNamedTimeZoneNext/PreviousTransition
//   jstAvailableNamedZone(name, data)  GetAvailableNamedTimeZoneIdentifier:
//                                (identifier, primary identifier)
//
// Named zones come from full IANA tzdata in the Intl data file (TZNM /
// TZPR / TZRX / TZRU, see gen_js_intl_data.py): every Zone and Link,
// matched ASCII-case-insensitively, with the identifier's own case kept
// (canonical-tz) and Links resolved to their primary identifier for
// equality. A zone's rules are its transitions (UTC seconds) plus the
// POSIX TZ footer for instants after the last one. Without the data file
// only UTC (and its Etc links) and Etc/GMT±N exist.

enum JSTZoneRules {
    case fixed(Int)          // offset in nanoseconds
    case data(JSTZoneTable)
}

struct JSTZone {
    let id: String
    let rules: JSTZoneRules

    init(id: String, data: JSIntlData?) {
        self.id = id
        let b = Array(id.utf8)
        if let c = b.first, c == 43 || c == 45, let ns = jstParseOffset(b, subMinute: false) {
            rules = .fixed(ns)
            return
        }
        if let (_, primary, rx) = jstNamedZoneEntry(b, data) {
            if primary == "UTC" { rules = .fixed(0); return }
            if let off = jstEtcGMTOffset(primary) { rules = .fixed(off); return }
            if let d = data, let t = JSTZoneTable(d, rx) { rules = .data(t); return }
        }
        rules = .fixed(0)
    }

    var isOffset: Bool {
        guard let c = id.utf8.first else { return false }
        return c == 43 || c == 45
    }

    /// (UTC offset in seconds, in DST) at a UTC instant in seconds.
    func offsetSeconds(utc s: Int) -> (Int, Bool) {
        switch rules {
        case .fixed(let o): return (o / 1_000_000_000, false)
        case .data(let t): return t.offset(s)
        }
    }

    func offsetNs(_ epochNs: JSTI128) -> Int {
        switch rules {
        case .fixed(let o): return o
        case .data(let t):
            let (s, _) = epochNs.floorDivMod(1_000_000_000)
            return t.offset(s.clampedInt).0 * 1_000_000_000
        }
    }

    /// The candidate exact times for a wall-clock time (sorted).
    func possibleEpochNs(_ dt: JSTDateTime) -> [JSTI128] {
        let local = jstUTCEpochNs(dt)
        switch rules {
        case .fixed(let o): return [local - JSTI128(o)]
        case .data:
            let day = jstNsPerDay
            let o1 = offsetNs(local - day), o2 = offsetNs(local + day)
            var out: [JSTI128] = []
            for o in [o1, o2] {
                let cand = local - JSTI128(o)
                if offsetNs(cand) == o && !out.contains(cand) { out.append(cand) }
            }
            if out.count == 2 && out[1] < out[0] { out.swapAt(0, 1) }
            return out
        }
    }

    /// The first instant strictly after (next) or the last transition
    /// strictly before (previous) epochNs at which the UTC offset changes.
    func transition(_ epochNs: JSTI128, next: Bool) -> JSTI128? {
        guard case .data(let t) = rules else { return nil }
        let (s, r) = epochNs.floorDivMod(1_000_000_000)
        let sec = s.clampedInt
        let found: Int?
        if next { found = t.next(after: sec) } else { found = t.previous(before: r == 0 ? sec : sec + 1) }
        guard let f = found else { return nil }
        let ns = JSTI128(f) * 1_000_000_000
        return jstIsValidEpochNs(ns) ? ns : nil
    }
}

// MARK: Rules from the data file

/// One TZRU rules blob, read in place.
struct JSTZoneTable {
    let d: JSIntlData
    let base: Int
    let ntypes: Int
    let ntrans: Int
    let footer: JSTPosixTZ?

    init?(_ d: JSIntlData, _ index: Int) {
        let l = d.list("TZRU")
        let r = l.range(index)
        guard r.count >= 4 else { return nil }
        self.d = d
        base = r.lowerBound
        ntypes = d.u8(base)
        ntrans = d.u16(base + 2)
        let fstart = base + 4 + 5 * ntypes + 9 * ntrans
        guard ntypes > 0, fstart <= r.upperBound else { return nil }
        footer = fstart < r.upperBound ? JSTPosixTZ(Array(d.b[fstart..<r.upperBound])) : nil
    }

    func type(_ i: Int) -> (Int, Bool) {
        let p = base + 4 + 5 * i
        return (d.i32(p), d.u8(p + 4) != 0)
    }
    func time(_ i: Int) -> Int { d.i64(base + 4 + 5 * ntypes + 8 * i) }
    func typeIndex(_ i: Int) -> Int { d.u8(base + 4 + 5 * ntypes + 8 * ntrans + i) }

    /// The number of transitions at or before s.
    func count(atOrBefore s: Int) -> Int {
        var lo = 0, hi = ntrans
        while lo < hi {
            let m = (lo + hi) / 2
            if time(m) <= s { lo = m + 1 } else { hi = m }
        }
        return lo
    }

    func offset(_ s: Int) -> (Int, Bool) {
        let n = count(atOrBefore: s)
        if n == ntrans, let f = footer, ntrans == 0 || s >= time(ntrans - 1) { return f.offset(s) }
        return n == 0 ? type(0) : type(typeIndex(n - 1))
    }

    func next(after s: Int) -> Int? {
        var i = count(atOrBefore: s)
        while i < ntrans {
            let before = i == 0 ? type(0).0 : type(typeIndex(i - 1)).0
            if type(typeIndex(i)).0 != before { return time(i) }
            i += 1
        }
        guard let f = footer else { return nil }
        let from = ntrans > 0 ? max(s, time(ntrans - 1)) : s
        var t = from
        // The footer's transitions, skipping any that keep the offset of
        // the last table entry.
        for _ in 0..<4 {
            guard let n = f.next(after: t) else { return nil }
            let prev = offset(n - 1).0
            if f.offset(n).0 != prev { return n }
            t = n
        }
        return nil
    }

    func previous(before s: Int) -> Int? {
        if let f = footer, ntrans == 0 || s > time(ntrans - 1) + 1 {
            let last = ntrans > 0 ? time(ntrans - 1) : Int.min
            var t = s
            for _ in 0..<4 {
                guard let p = f.previous(before: t), p > last else { break }
                if f.offset(p).0 != offset(p - 1).0 { return p }
                t = p
            }
        }
        var i = count(atOrBefore: s - 1)
        while i > 0 {
            let at = i - 1
            let before = at == 0 ? type(0).0 : type(typeIndex(at - 1)).0
            if type(typeIndex(at)).0 != before { return time(at) }
            i -= 1
        }
        return nil
    }
}

/// A POSIX TZ string (the TZif footer), e.g. "EST5EDT,M3.2.0,M11.1.0" or
/// "<+1030>-10:30<+11>-11,M10.1.0,M4.1.0".
struct JSTPosixTZ {
    var std = 0             // UTC offset, seconds east
    var dst: Int? = nil
    // rule: kind 0 Jn, 1 n, 2 Mm.w.d; a, b, c; time (seconds)
    var start = (0, 0, 0, 0, 0)
    var end = (0, 0, 0, 0, 0)

    init?(_ s: [UInt8]) {
        var p = 0
        func name() -> Bool {
            if p < s.count && s[p] == 60 {   // <...>
                while p < s.count && s[p] != 62 { p += 1 }
                if p >= s.count { return false }
                p += 1
                return true
            }
            let q = p
            while p < s.count && ((s[p] | 0x20) >= 97 && (s[p] | 0x20) <= 122) { p += 1 }
            return p - q >= 3
        }
        func num() -> Int? {
            var n = 0, k = 0
            while p < s.count && s[p] >= 48 && s[p] <= 57 && k < 4 { n = n * 10 + Int(s[p] - 48); p += 1; k += 1 }
            return k > 0 ? n : nil
        }
        func hms() -> Int? {   // [+-]h[h][:mm[:ss]] in seconds
            var sign = 1
            if p < s.count && (s[p] == 43 || s[p] == 45) { if s[p] == 45 { sign = -1 }; p += 1 }
            guard let h = num() else { return nil }
            var t = h * 3600
            if p < s.count && s[p] == 58 { p += 1; guard let m = num() else { return nil }; t += m * 60 }
            if p < s.count && s[p] == 58 { p += 1; guard let x = num() else { return nil }; t += x }
            return sign * t
        }
        func rule() -> (Int, Int, Int, Int, Int)? {
            var r = (0, 0, 0, 0, 7200)
            if p < s.count && s[p] == 74 { p += 1; guard let n = num() else { return nil }; r.0 = 0; r.1 = n }
            else if p < s.count && s[p] == 77 {
                p += 1
                guard let m = num(), p < s.count, s[p] == 46 else { return nil }
                p += 1
                guard let w = num(), p < s.count, s[p] == 46 else { return nil }
                p += 1
                guard let wd = num() else { return nil }
                r = (2, m, w, wd, 7200)
            } else { guard let n = num() else { return nil }; r.0 = 1; r.1 = n }
            if p < s.count && s[p] == 47 { p += 1; guard let t = hms() else { return nil }; r.4 = t }
            return r
        }
        guard name(), let o = hms() else { return nil }
        std = -o
        if p >= s.count { return }
        guard name() else { return nil }
        if p < s.count && s[p] != 44 { guard let d = hms() else { return nil }; dst = -d } else { dst = std + 3600 }
        if p >= s.count {
            start = (2, 3, 2, 0, 7200); end = (2, 11, 1, 0, 7200)
            return
        }
        guard s[p] == 44 else { return nil }
        p += 1
        guard let a = rule(), p < s.count, s[p] == 44 else { return nil }
        p += 1
        guard let e = rule() else { return nil }
        start = a; end = e
    }

    static func dayOf(_ r: (Int, Int, Int, Int, Int), _ y: Int) -> Int {
        let jan1 = jsDateDaysFromCivil(y, 1, 1)
        switch r.0 {
        case 0:
            var d = jan1 + r.1 - 1
            if jsDateIsLeap(y) && r.1 >= 60 { d += 1 }
            return d
        case 1: return jan1 + r.1
        default:
            let m = max(1, min(12, r.1))
            let first = jsDateDaysFromCivil(y, m, 1)
            let wd = jsDateModFloor(first + 4, 7)
            var d = first + jsDateModFloor(r.3 - wd, 7) + 7 * (max(1, min(5, r.2)) - 1)
            let dim = jsDateDaysInMonth(y, m - 1)
            while d >= first + dim { d -= 7 }
            return d
        }
    }

    /// (DST start, DST end) in UTC seconds for year y.
    func bounds(_ y: Int) -> (Int, Int) {
        let d = dst ?? std
        let s = JSTPosixTZ.dayOf(start, y) * 86_400 + start.4 - std
        let e = JSTPosixTZ.dayOf(end, y) * 86_400 + end.4 - d
        return (s, e)
    }

    static func year(_ s: Int) -> Int { jsDateCivilFromDays(jsDateDivFloor(s, 86_400)).0 }

    func offset(_ s: Int) -> (Int, Bool) {
        guard let d = dst else { return (std, false) }
        let (a, b) = bounds(JSTPosixTZ.year(s + std))
        let inDST = a < b ? (s >= a && s < b) : !(s >= b && s < a)
        return inDST ? (d, true) : (std, false)
    }

    func next(after s: Int) -> Int? {
        guard dst != nil else { return nil }
        let y = JSTPosixTZ.year(s)
        var best: Int? = nil
        for yy in (y - 1)...(y + 1) {
            let (a, b) = bounds(yy)
            for t in [a, b] where t > s { if best == nil || t < best! { best = t } }
        }
        return best
    }

    func previous(before s: Int) -> Int? {
        guard dst != nil else { return nil }
        let y = JSTPosixTZ.year(s)
        var best: Int? = nil
        for yy in (y - 1)...(y + 1) {
            let (a, b) = bounds(yy)
            for t in [a, b] where t < s { if best == nil || t > best! { best = t } }
        }
        return best
    }
}

// MARK: Identifiers

/// Etc/GMT±N offsets (POSIX sign: Etc/GMT+5 is UTC-05:00).
func jstEtcGMTOffset(_ id: String) -> Int? {
    let b = Array(id.utf8)
    let p = Array("Etc/GMT".utf8)
    guard b.count > p.count + 1, Array(b[0..<p.count]) == p else { return nil }
    let sign = b[p.count]
    guard sign == 43 || sign == 45 else { return nil }
    var n = 0
    for c in b[(p.count + 1)...] {
        guard c >= 48 && c <= 57 else { return nil }
        n = n * 10 + Int(c - 48)
    }
    return (sign == 43 ? -n : n) * 3_600_000_000_000
}

/// Without the data file: UTC, its Etc links and Etc/GMT±N.
func jstBuiltinZoneList() -> [(String, String)] {
    var out: [(String, String)] = [("UTC", "UTC")]
    for l in ["Etc/UTC", "Etc/GMT", "GMT", "Etc/Universal", "Universal", "Etc/Zulu", "Zulu", "Etc/UCT", "UCT",
              "Etc/Greenwich", "Greenwich", "GMT0", "GMT+0", "GMT-0", "Etc/GMT0", "Etc/GMT+0", "Etc/GMT-0"] {
        out.append((l, "UTC"))
    }
    for i in 1...14 {
        out.append(("Etc/GMT-" + String(i), "Etc/GMT-" + String(i)))
        if i <= 12 { out.append(("Etc/GMT+" + String(i), "Etc/GMT+" + String(i))) }
    }
    return out
}

/// (identifier, primary identifier, rules index) of a named zone.
func jstNamedZoneEntry(_ name: [UInt8], _ data: JSIntlData?) -> (String, String, Int)? {
    let l = jstLower(name)
    if let d = data {
        let nm = d.list("TZNM")
        if nm.count > 0 {
            guard let i = nm.find(l) else { return nil }
            let p = d.u16At("TZPR", i)
            return (nm.value(i), nm.value(p), d.u16At("TZRX", i))
        }
    }
    for (id, primary) in jstBuiltinZoneList() where jstLower(Array(id.utf8)) == l { return (id, primary, 0) }
    return nil
}

/// GetAvailableNamedTimeZoneIdentifier (ASCII case-insensitive).
func jstAvailableNamedZone(_ name: [UInt8], _ data: JSIntlData?) -> (String, String)? {
    guard let (id, primary, _) = jstNamedZoneEntry(name, data) else { return nil }
    return (id, primary)
}

/// AvailablePrimaryTimeZoneIdentifiers, sorted.
func jstPrimaryZones(_ data: JSIntlData?) -> [String] {
    if let d = data {
        let l = d.list("TZPL")
        if l.count > 0 {
            var out: [String] = []
            var i = 0
            while i < l.count { out.append(l.string(i)); i += 1 }
            return out
        }
    }
    var out: [String] = []
    for (id, p) in jstBuiltinZoneList() where id == p { out.append(id) }
    return out.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
}

/// TimeZoneEquals.
func jstTimeZoneEquals(_ a: String, _ b: String, _ data: JSIntlData?) -> Bool {
    if a == b { return true }
    let ao = a.utf8.first == 43 || a.utf8.first == 45
    let bo = b.utf8.first == 43 || b.utf8.first == 45
    if !ao && !bo {
        if let ra = jstAvailableNamedZone(Array(a.utf8), data), let rb = jstAvailableNamedZone(Array(b.utf8), data) {
            return ra.1 == rb.1
        }
    }
    return false
}

/// The identifier for a parsed time zone (ToTemporalTimeZoneIdentifier
/// after the parse): nil = RangeError (unknown name).
func jstTimeZoneIdentifier(_ parsed: (name: [UInt8]?, offsetMinutes: Int?), _ data: JSIntlData?) -> String? {
    if let m = parsed.offsetMinutes { return jstFormatOffsetMinutes(m) }
    guard let n = parsed.name, let (id, _) = jstAvailableNamedZone(n, data) else { return nil }
    return id
}

extension JSRealm {
    func tZone(_ tz: String) -> JSTZone { JSTZone(id: tz, data: intlData) }
}
