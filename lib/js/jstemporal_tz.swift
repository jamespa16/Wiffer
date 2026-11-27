// Temporal (JS_ROADMAP T11): the time zone layer, behind one interface.
//
//   JSTZone(id:)                 an available time zone identifier (offset
//                                "+05:30" or a named zone) -> its rules
//   zone.offsetNs(epochNs)       GetOffsetNanosecondsFor
//   zone.possibleEpochNs(dt)     GetPossibleEpochNanoseconds (no range check)
//   zone.transition(epochNs, next:)  GetNamedTimeZoneNext/PreviousTransition
//   jstAvailableNamedZone(name)  GetAvailableNamedTimeZoneIdentifier:
//                                (identifier, primary identifier)
//
// Named zones: UTC and its links, Etc/GMT±N, and the 9E "common zones"
// table of jsintl_date.swift (fixed offsets plus modern US / EU /
// Australian / New Zealand DST rules, applied to every year). Full tzdata
// is T12's; it plugs in here.

enum JSTZoneRules {
    case fixed(Int)          // offset in nanoseconds
    case table(JSIntlTZ)     // jsIntlZoneLookup rules
}

struct JSTZone {
    let id: String
    let rules: JSTZoneRules

    init(id: String) {
        self.id = id
        let b = Array(id.utf8)
        if let c = b.first, c == 43 || c == 45, let ns = jstParseOffset(b, subMinute: false) {
            rules = .fixed(ns)
            return
        }
        if let (_, primary) = jstAvailableNamedZone(Array(id.utf8)) {
            if let off = jstEtcGMTOffset(primary) { rules = .fixed(off); return }
            if let t = jsIntlZoneLookup(primary), t.rule != 0 { rules = .table(t); return }
            if let t = jsIntlZoneLookup(primary) { rules = .fixed(t.std * 60_000_000_000); return }
        }
        rules = .fixed(0)
    }

    var isOffset: Bool {
        guard let c = id.utf8.first else { return false }
        return c == 43 || c == 45
    }

    func offsetNs(_ epochNs: JSTI128) -> Int {
        switch rules {
        case .fixed(let o): return o
        case .table(let t):
            let (ms, _) = epochNs.floorDivMod(1_000_000)
            return t.offset(ms.double).0 * 60_000_000_000
        }
    }

    /// The candidate exact times for a wall-clock time (sorted).
    func possibleEpochNs(_ dt: JSTDateTime) -> [JSTI128] {
        let local = jstUTCEpochNs(dt)
        switch rules {
        case .fixed(let o): return [local - JSTI128(o)]
        case .table:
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
    /// strictly before (previous) epochNs at which the offset changes.
    func transition(_ epochNs: JSTI128, next: Bool) -> JSTI128? {
        guard case .table = rules else { return nil }
        let msPerDay = 86_400_000
        let (ms0, _) = epochNs.floorDivMod(1_000_000)
        var lo = ms0.clampedInt
        if !next && epochNs.floorDivMod(1_000_000).1 == 0 { lo -= 1 }
        let start = offsetNs(JSTI128(lo) * 1_000_000)
        // Scan by days (rules change at most twice a year) then bisect.
        var hi = lo
        var found = false
        for _ in 0..<400 {
            hi = next ? lo + msPerDay : lo - msPerDay
            if offsetNs(JSTI128(hi) * 1_000_000) != start { found = true; break }
            lo = hi
            let limit = 8_640_000_000_000_000
            if lo > limit || lo < -limit { return nil }
        }
        if !found { return nil }
        // Invariant: offset(lo) == start, offset(hi) != start.
        var a = lo, b = hi
        while (b - a).magnitude > 1 {
            let m = a + (b - a) / 2
            if offsetNs(JSTI128(m) * 1_000_000) == start { a = m } else { b = m }
        }
        // next: the first ms with the new offset is b; previous: the first
        // ms of the current offset is a.
        let t = JSTI128(next ? b : a) * 1_000_000
        guard jstIsValidEpochNs(t) else { return nil }
        if next && !(epochNs < t) { return nil }
        if !next && !(t < epochNs) { return nil }
        return t
    }
}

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

/// The available named zones: (identifier, primary identifier).
func jstNamedZoneList() -> [(String, String)] {
    var out: [(String, String)] = []
    for n in jsIntlTimeZoneNames() { out.append((n, n)) }
    for l in ["Etc/UTC", "Etc/GMT", "GMT", "Etc/Universal", "Universal", "Etc/Zulu", "Zulu", "Etc/UCT", "UCT",
              "Etc/Greenwich", "Greenwich", "GMT0", "GMT+0", "GMT-0", "Etc/GMT0", "Etc/GMT+0", "Etc/GMT-0"] {
        out.append((l, "UTC"))
    }
    for i in 1...14 {
        out.append(("Etc/GMT-" + String(i), "Etc/GMT-" + String(i)))
        if i <= 12 { out.append(("Etc/GMT+" + String(i), "Etc/GMT+" + String(i))) }
    }
    out.append(("US/Eastern", "America/New_York"))
    out.append(("US/Central", "America/Chicago"))
    out.append(("US/Mountain", "America/Denver"))
    out.append(("US/Pacific", "America/Los_Angeles"))
    out.append(("Asia/Kolkata", "Asia/Calcutta"))
    out.append(("Europe/Kyiv", "Europe/Kiev"))
    out.append(("America/Buenos_Aires", "America/Argentina/Buenos_Aires"))
    return out
}

/// GetAvailableNamedTimeZoneIdentifier (ASCII case-insensitive).
func jstAvailableNamedZone(_ name: [UInt8]) -> (String, String)? {
    let l = jstLower(name)
    for (id, primary) in jstNamedZoneList() where jstLower(Array(id.utf8)) == l { return (id, primary) }
    return nil
}

/// TimeZoneEquals.
func jstTimeZoneEquals(_ a: String, _ b: String) -> Bool {
    if a == b { return true }
    let ao = a.utf8.first == 43 || a.utf8.first == 45
    let bo = b.utf8.first == 43 || b.utf8.first == 45
    if !ao && !bo {
        if let ra = jstAvailableNamedZone(Array(a.utf8)), let rb = jstAvailableNamedZone(Array(b.utf8)) {
            return ra.1 == rb.1
        }
    }
    return false
}

/// The identifier for a parsed time zone (ToTemporalTimeZoneIdentifier
/// after the parse): nil = RangeError (unknown name).
func jstTimeZoneIdentifier(_ parsed: (name: [UInt8]?, offsetMinutes: Int?)) -> String? {
    if let m = parsed.offsetMinutes { return jstFormatOffsetMinutes(m) }
    guard let n = parsed.name, let (id, _) = jstAvailableNamedZone(n) else { return nil }
    return id
}
