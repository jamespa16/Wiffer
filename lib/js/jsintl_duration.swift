// Intl.DurationFormat (ECMA-402 §14; T12 Intl part 2b). Units are
// formatted with NumberFormat's unit style ("duration-hour" etc. in CLDR),
// numeric hours/minutes/seconds with the locale's time separator, and the
// pieces joined with ListFormat's unit list patterns, as the spec's
// PartitionDurationFormatPattern does. Sub-second values folded into a
// fractional seconds / milliseconds / microseconds value are exact decimal
// sums. Durations are records, Temporal.Duration objects (read from their
// slots) or ISO 8601 duration strings.

let jsIntlDurationUnits = ["years", "months", "weeks", "days", "hours", "minutes", "seconds", "milliseconds",
                           "microseconds", "nanoseconds"]

extension JSIntlDecimal {
    /// The exact value of a non-negative integral double.
    init(exactInteger x: Double) {
        self.init()
        if x == 0 || !x.isFinite { return }
        if x < 1.8e19 {
            self.init(asciiDigits: Array(String(UInt64(x)).utf8))
            return
        }
        let e = Int(x.exponent) - 52
        let m = (x.significandBitPattern | (1 << 52))
        self.init(asciiDigits: Array(String(m).utf8))
        var k = 0
        while k < e { self.addDecimal(self); k += 1 }
    }

    /// self += other (both magnitudes).
    mutating func addDecimal(_ o: JSIntlDecimal) {
        if o.isZero { return }
        if isZero { self = o; return }
        let lo = min(lowest, o.lowest), hi = max(exp, o.exp) + 1
        var out: [UInt8] = []
        out.reserveCapacity(hi - lo + 1)
        var carry = 0
        var p = lo
        while p <= hi {
            let s = digit(p) + o.digit(p) + carry
            out.append(UInt8(s % 10))
            carry = s / 10
            p += 1
        }
        out.reverse()
        digits = out
        exp = hi
        trimZeros()
    }
}

extension JSRealm {
    /// PartitionDurationFormatPattern for a DurationFormat object `df` (its
    /// resolved options `res`) and a duration record.
    func intlDurationFormatParts(_ df: JSValue, _ res: JSValue, _ f: [Double]) -> [JSIntlPart] {
        let styles2 = heap.slot(df, 3)
        // Merge the styles2 styles into a lookup view.
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        let view = intlCopyOptions(res)
        _ = heap.root(view)
        for u in jsIntlDurationUnits { intlDefine(view, "_" + u, heap.intlRaw(styles2, "_" + u)) }
        return intlDurationParts(view, f)
    }

    /// Temporal.Duration.prototype.toLocaleString (Temporal's ECMA-402
    /// integration): Construct(%Intl.DurationFormat%, « locales, options »)
    /// and format the duration. Without Intl, the ISO string.
    func intlDurationToLocaleString(_ dur: JSValue, _ locales: JSValue, _ options: JSValue) throws(JSThrow) -> JSValue {
        let ctor = intrinsic(.intlDurationFormatConstructor)
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        _ = heap.root(dur)
        guard ctor.isObject else { return heap.newString(tDurationString(tDurationOf(dur), jstPrecisionAuto)) }
        let df = try construct(ctor, args: [locales, options])
        _ = heap.root(df)
        let res = try intlThis(df, .durationFormat, "Temporal.Duration.prototype.toLocaleString")
        let f = try intlDurationRecord(dur)
        return heap.newString(utf16: intlPartsText(intlDurationFormatParts(df, res, f)))
    }

    /// The duration record of format()'s argument (ToDurationRecord).
    func intlDurationRecord(_ v: JSValue) throws(JSThrow) -> [Double] {
        if !v.isObject {
            if v.isString {
                guard let f = jstParseDuration(Array(heap.swiftString(v).utf8)), jstIsValidDuration(f) else {
                    throw throwRangeError("Invalid duration string")
                }
                return f
            }
            throw throwTypeError("Intl.DurationFormat: the duration must be an object")
        }
        if tTypeOf(v) == .duration { return tDurationOf(v).fields }
        var f = [Double](repeating: 0, count: 10)
        var any = false
        // Alphabetical order (ToTemporalPartialDurationRecord).
        let order = [3, 4, 8, 7, 5, 1, 9, 6, 2, 0]
        for k in order {
            let x = try getV(v, heap.key(jsIntlDurationUnits[k]))
            if x.isUndefined { continue }
            any = true
            let n = try toNumber(x)
            if !n.isFinite || n != jsTrunc(n) { throw throwRangeError("Intl.DurationFormat: " + jsIntlDurationUnits[k] + " must be an integer") }
            f[k] = n == 0 ? 0 : n
        }
        if !any { throw throwTypeError("Intl.DurationFormat: the duration has no fields") }
        if !jstIsValidDuration(f) { throw throwRangeError("Intl.DurationFormat: invalid duration") }
        return f
    }

    /// PartitionDurationFormatPattern.
    func intlDurationParts(_ res: JSValue, _ f: [Double]) -> [JSIntlPart] {
        let h = heap
        let locale = h.intlRawString(res, "locale", "en")
        let loc = intlDataLocale(locale)
        let nu = h.intlRawString(res, "numberingSystem", "latn")
        let fd = h.intlRaw(res, "fractionalDigits")
        var negative = false
        for v in f where v != 0 { negative = v < 0; break }
        var styles: [String] = []
        var displays: [String] = []
        for u in jsIntlDurationUnits {
            styles.append(h.intlRawString(res, "_" + u))
            displays.append(h.intlRawString(res, u + "Display"))
        }
        var groups: [[JSIntlPart]] = []
        var signShown = true
        let L = JSIntlNumberLocale(intlData, loc, nu)
        func base() -> JSIntlNumberOptions {
            var o = JSIntlNumberOptions()
            o.locale = locale
            o.dataLocale = loc
            o.numberingSystem = nu
            return o
        }
        func fraction(_ k: Int) -> JSIntlDecimal {
            // Value of unit k plus the smaller units as its fraction.
            var total = JSIntlDecimal()
            var shift = 0
            var j = 9
            while j >= k {
                var d = JSIntlDecimal(exactInteger: f[j].magnitude)
                d.shift(shift)
                total.addDecimal(d)
                shift += 3
                j -= 1
            }
            total.shift(-(3 * (9 - k)))
            return total
        }
        func fracOptions(_ o: inout JSIntlNumberOptions) {
            if fd.isNumber { o.minFrac = Int(fd.numberValue); o.maxFrac = Int(fd.numberValue) } else { o.minFrac = 0; o.maxFrac = 9 }
            o.roundingMode = JSIntlRounding.trunc
        }
        func value(_ d: JSIntlDecimal, _ forceNegZero: Bool) -> JSIntlValue {
            var v = JSIntlValue()
            v.dec = d
            v.negative = negative && (!d.isZero || forceNegZero)
            return v
        }
        func withUnit(_ ps: [JSIntlPart], _ unit: String) -> [JSIntlPart] { ps.map { var p = $0; p.unit = unit; return p } }
        var k = 0
        while k < 10 {
            let style = styles[k], display = displays[k]
            let unitName = String(jsIntlDurationUnits[k].dropLast())
            if style == "numeric" || style == "2-digit" {
                // FormatNumericUnits from hours, minutes or seconds.
                var hv = JSIntlDecimal(exactInteger: f[4].magnitude), mv = JSIntlDecimal(exactInteger: f[5].magnitude)
                var sv = JSIntlDecimal(exactInteger: f[6].magnitude)
                if styles[7] == "fractional" { sv = fraction(6) }
                let hoursFmt = k == 4 && (!hv.isZero || displays[4] == "always")
                let secondsFmt = !sv.isZero || displays[6] == "always"
                var minutesFmt = false
                if k == 4 || k == 5 {
                    if hoursFmt && secondsFmt { minutesFmt = true }
                    else if !mv.isZero || displays[5] == "always" { minutesFmt = true }
                }
                var list: [JSIntlPart] = []
                let sep = L.timeSeparator
                func numeric(_ d: JSIntlDecimal, _ st: String, _ unit: String, seconds: Bool) -> [JSIntlPart] {
                    var o = base()
                    o.grouping = 0
                    if st == "2-digit" { o.minInt = 2 }
                    if !signShown { o.signDisplay = 1 }
                    if seconds { fracOptions(&o) }
                    let v = value(d, signShown)
                    signShown = false
                    return withUnit(intlNumberParts(v, o), unit)
                }
                if hoursFmt { list += numeric(hv, styles[4], "hour", seconds: false); hv = JSIntlDecimal() }
                if minutesFmt {
                    if hoursFmt { list.append(JSIntlPart(type: "literal", text: sep)) }
                    list += numeric(mv, styles[5], "minute", seconds: false)
                    mv = JSIntlDecimal()
                }
                if secondsFmt {
                    if minutesFmt { list.append(JSIntlPart(type: "literal", text: sep)) }
                    list += numeric(sv, styles[6], "second", seconds: true)
                }
                if !list.isEmpty { groups.append(list) }
                break
            }
            var o = base()
            var d = JSIntlDecimal(exactInteger: f[k].magnitude)
            var done = false
            if k >= 6 && k <= 8 && styles[k + 1] == "fractional" {
                d = fraction(k)
                fracOptions(&o)
                done = true
            }
            if display == "always" || !d.isZero {
                let v = value(d, signShown)
                if signShown { signShown = false } else { o.signDisplay = 1 }
                o.style = 3
                o.unit = unitName
                o.unitDisplay = style == "long" ? 2 : (style == "narrow" ? 1 : 0)
                groups.append(withUnit(intlNumberParts(v, o), unitName))
            }
            if done { break }
            k += 1
        }
        // ListFormatParts.
        var listStyle = h.intlRawString(res, "style", "short")
        if listStyle == "digital" { listStyle = "short" }
        let p = intlListPatterns(locale, type: "unit", style: listStyle)
        let lang = JSLocaleID.parse(locale)?.language ?? "en"
        let parts = jsIntlListPartsWith(groups.map { intlPartsText($0) }, p, lang: lang)
        var out: [JSIntlPart] = []
        var gi = 0
        for part in parts {
            if part.type == "element" {
                if gi < groups.count { out += groups[gi] }
                gi += 1
            } else { out.append(part) }
        }
        return out
    }
}

func jsInstallIntlDurationFormat(_ realm: JSRealm, _ intl: JSValue) {
    let heap = realm.heap
    let dfp = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(dfp)
    realm.intlDefineClass(intl, "DurationFormat", length: 0, proto: dfp) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.throwTypeError("Constructor Intl.DurationFormat requires 'new'") }
        let proto = try realm.intlProto(args)
        let h = realm.heap
        let d = h.rootDepth
        defer { h.popRoots(to: d) }
        _ = h.root(proto)
        let requested = try realm.intlCanonicalizeLocales(args[0])
        let opts = try realm.intlGetOptionsObject(args[1])
        _ = h.root(opts)
        _ = try realm.intlGetString(opts, "localeMatcher", ["lookup", "best fit"])
        let numbering = try realm.intlGetString(opts, "numberingSystem", [])
        if let n = numbering, !jsLocIsType(n) { throw realm.throwRangeError("Invalid numberingSystem : " + n) }
        let r = realm.intlResolveLocale(requested, [
            JSIntlKeySpec(key: "nu", values: [nil] + jsIntlNumberingSystems, option: numbering.map { .some($0) } ?? nil),
        ], available: realm.intlAvailable)
        var nu = (r.values["nu"] ?? nil) ?? ""
        if nu.isEmpty { nu = realm.intlDefaultNumberingSystem(realm.intlDataLocale(r.locale)) }
        let style = try realm.intlGetString(opts, "style", ["long", "short", "narrow", "digital"]) ?? "short"
        var prevStyle = ""
        var resolved: [(String, String, String)] = []
        for (k, unit) in jsIntlDurationUnits.enumerated() {
            let values: [String]
            let digitalBase: String
            switch k {
            case 0...3: values = ["long", "short", "narrow"]; digitalBase = "short"
            case 4...6: values = ["long", "short", "narrow", "numeric", "2-digit"]; digitalBase = "numeric"
            default: values = ["long", "short", "narrow", "numeric"]; digitalBase = "numeric"
            }
            // GetDurationUnitOptions.
            var st = try realm.intlGetString(opts, unit, values)
            var displayDefault = "always"
            if st == nil {
                if style == "digital" {
                    st = digitalBase
                    if k < 4 || k > 6 { displayDefault = "auto" }
                } else if prevStyle == "fractional" || prevStyle == "numeric" || prevStyle == "2-digit" {
                    st = "numeric"
                    if k != 5 && k != 6 { displayDefault = "auto" }
                } else {
                    st = style
                    displayDefault = "auto"
                }
            }
            var s = st!
            if s == "numeric" && k >= 7 { s = "fractional"; displayDefault = "auto" }
            let display = try realm.intlGetString(opts, unit + "Display", ["auto", "always"]) ?? displayDefault
            if display == "always" && s == "fractional" {
                throw realm.throwRangeError("Intl.DurationFormat: " + unit + "Display \"always\" with a fractional style")
            }
            if prevStyle == "fractional" && s != "fractional" {
                throw realm.throwRangeError("Intl.DurationFormat: " + unit + " style conflicts with the previous unit")
            }
            if prevStyle == "numeric" || prevStyle == "2-digit" {
                if s != "fractional" && s != "numeric" && s != "2-digit" {
                    throw realm.throwRangeError("Intl.DurationFormat: " + unit + " style conflicts with the previous unit")
                }
                if k == 5 || k == 6 { s = "2-digit" }
            }
            resolved.append((unit, s, display))
            if k >= 4 && k <= 8 { prevStyle = s }
        }
        let fd = try realm.intlGetNumber(opts, "fractionalDigits", 0, 9)
        let res = h.newObject(proto: realm.objectPrototype)
        _ = h.root(res)
        realm.intlDefine(res, "locale", r.locale)
        realm.intlDefine(res, "numberingSystem", nu)
        realm.intlDefine(res, "style", style)
        for (unit, s, display) in resolved {
            realm.intlDefine(res, unit, s == "fractional" ? "numeric" : s)
            realm.intlDefine(res, unit + "Display", display)
        }
        if let n = fd { realm.intlDefine(res, "fractionalDigits", .int32(Int32(n))) }
        // The internal styles ("fractional" kept), not in resolvedOptions.
        let styles2 = h.newObject(proto: .null)
        _ = h.root(styles2)
        for (unit, s, _) in resolved { realm.intlDefine(styles2, "_" + unit, s) }
        let o = realm.intlNew(proto: proto, kind: .durationFormat, resolved: res)
        h.setSlot(o, 3, styles2)
        return o
    }
    func parts(_ realm: JSRealm, _ args: JSArgs, _ name: String) throws(JSThrow) -> [JSIntlPart] {
        let res = try realm.intlThis(args.this, .durationFormat, "Intl.DurationFormat.prototype." + name)
        let f = try realm.intlDurationRecord(args[0])
        return realm.intlDurationFormatParts(args.this, res, f)
    }
    realm.defineMethod(dfp, "format", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        return realm.heap.newString(utf16: intlPartsText(try parts(realm, args, "format")))
    }
    realm.defineMethod(dfp, "formatToParts", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        return realm.intlPartsArray(try parts(realm, args, "formatToParts"))
    }
    realm.defineMethod(dfp, "resolvedOptions", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try realm.intlThis(args.this, .durationFormat, "Intl.DurationFormat.prototype.resolvedOptions")
        return realm.intlCopyOptions(res)
    }
}
