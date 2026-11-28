// Intl.NumberFormat and the Number / BigInt toLocaleString routes (ECMA-402
// §16, NumberFormat v3), with CLDR data for the data file's locales (T12
// Intl part 2b). See jsintl.swift for the overall design.
//
// Values. Numbers are formatted from their shortest decimal digits (what
// ICU does: 1.005 with two fraction digits gives "1.01"); BigInts and
// numeric strings (ToIntlMathematicalValue) keep their exact digits.
// JSIntlDecimal holds a magnitude as decimal digits; every rounding mode,
// roundingIncrement, roundingPriority and trailingZeroDisplay is exact
// decimal arithmetic on it.
//
// Locale data (JSIntlNumberLocale): symbols, patterns (decimal, percent,
// currency, accounting, the alphaNextToNumber variants, compact short /
// long), minimumGroupingDigits, currency symbols and names, unit patterns
// and the range / approximately patterns of the locale's numbering system
// (falling back to latn's), digits from the NUMS section (every simple
// digit numbering system). Without a data file the built-in en values are
// used.
//
// Parts follow ICU's types: integer, group, decimal, fraction, minusSign,
// plusSign, percentSign, currency, unit, compact, exponentSeparator,
// exponentMinusSign, exponentInteger, nan, infinity, literal,
// approximatelySign; ranges add `source`.

/// Decimal digits of a non-negative value: digits[i] sits at position
/// exp - i (so 123.4 is [1,2,3,4] with exp 2). Zero has no digits.
struct JSIntlDecimal {
    var digits: [UInt8] = []
    var exp = 0

    var isZero: Bool { digits.isEmpty }

    init() {}
    init(double m: Double) {
        if m == 0 || !m.isFinite { return }
        let (d, e10) = jsShortestDigits(m)
        var ds: [UInt8] = []
        var v = d
        while v > 0 { ds.append(UInt8(v % 10)); v /= 10 }
        ds.reverse()
        digits = ds
        exp = ds.count - 1 + e10
        trimZeros()
    }
    init(asciiDigits a: [UInt8]) {
        var ds = a.map { $0 &- 0x30 }
        var lead = 0
        while lead < ds.count && ds[lead] == 0 { lead += 1 }
        ds.removeFirst(lead)
        digits = ds
        exp = ds.count - 1
        trimZeros()
    }

    mutating func trimZeros() {
        var lead = 0
        while lead < digits.count && digits[lead] == 0 { lead += 1 }
        if lead > 0 { digits.removeFirst(lead); exp -= lead }
        while let l = digits.last, l == 0 { digits.removeLast() }
        if digits.isEmpty { exp = 0 }
    }

    /// The lowest position with a digit (nonzero values).
    var lowest: Int { exp - digits.count + 1 }
    var isInteger: Bool { digits.isEmpty || lowest >= 0 }

    @inline(__always) func digit(_ p: Int) -> Int {
        let i = exp - p
        return i >= 0 && i < digits.count ? Int(digits[i]) : 0
    }

    func nonzeroBelow(_ p: Int) -> Bool { !digits.isEmpty && lowest < p }

    /// Set the digit at position p (extending the array as needed).
    mutating func setDigit(_ p: Int, _ v: Int) {
        if digits.isEmpty {
            if v == 0 { return }
            digits = [UInt8(v)]; exp = p
            return
        }
        if p > exp {
            digits.insert(contentsOf: [UInt8](repeating: 0, count: p - exp), at: 0)
            exp = p
        }
        let i = exp - p
        if i >= digits.count { digits.append(contentsOf: [UInt8](repeating: 0, count: i - digits.count + 1)) }
        digits[i] = UInt8(v)
    }

    /// Drop every digit below position p.
    mutating func truncate(_ p: Int) {
        if digits.isEmpty { return }
        let keep = exp - p + 1
        if keep <= 0 { digits = []; exp = 0; return }
        if keep < digits.count { digits.removeSubrange(keep...) }
        trimZeros()
    }

    /// Add k (0 <= k < 10^6) times 10^p.
    mutating func add(_ k: Int, at p: Int) {
        var carry = k
        var q = p
        while carry > 0 {
            let s = digit(q) + carry % 10
            carry /= 10
            setDigit(q, s % 10)
            carry += s / 10
            q += 1
        }
        trimZeros()
    }

    /// Multiply by 10^n.
    mutating func shift(_ n: Int) { if !digits.isEmpty { exp += n } }

    /// Round to a multiple of increment x 10^p (increment divides 10^4).
    /// `mode` is a JSIntlRounding raw value; `negative` the sign.
    mutating func round(at p: Int, increment inc: Int = 1, mode: Int, negative: Bool) {
        if digits.isEmpty { return }
        let low4 = digit(p) + 10 * digit(p + 1) + 100 * digit(p + 2) + 1000 * digit(p + 3)
        let r = low4 % inc
        let rest = nonzeroBelow(p)
        if r == 0 && !rest { return }
        var cmp: Int
        if !rest { cmp = 2 * r < inc ? -1 : (2 * r == inc ? 0 : 1) }
        else if 2 * r >= inc { cmp = 1 }
        else if 2 * r + 2 <= inc { cmp = -1 }
        else {
            let d1 = digit(p - 1)
            let more = nonzeroBelow(p - 1)
            cmp = d1 > 5 || (d1 == 5 && more) ? 1 : (d1 == 5 ? 0 : -1)
        }
        let lowerEven = (low4 % (2 * inc)) < inc
        var up: Bool
        switch mode {
        case JSIntlRounding.ceil: up = !negative
        case JSIntlRounding.floor: up = negative
        case JSIntlRounding.expand: up = true
        case JSIntlRounding.trunc: up = false
        case JSIntlRounding.halfCeil: up = cmp > 0 || (cmp == 0 && !negative)
        case JSIntlRounding.halfFloor: up = cmp > 0 || (cmp == 0 && negative)
        case JSIntlRounding.halfTrunc: up = cmp > 0
        case JSIntlRounding.halfEven: up = cmp > 0 || (cmp == 0 && !lowerEven)
        default: up = cmp >= 0
        }
        truncate(p)
        // Clear the remainder r from the low four digits.
        var v = low4 - r
        for k in 0..<4 { setDigit(p + k, v % 10); v /= 10 }
        trimZeros()
        if up { add(inc, at: p) }
    }
}

/// Rounding modes (resolved "roundingMode").
enum JSIntlRounding {
    static let ceil = 0, floor = 1, expand = 2, trunc = 3, halfCeil = 4, halfFloor = 5, halfExpand = 6, halfTrunc = 7, halfEven = 8
    static let names = ["ceil", "floor", "expand", "trunc", "halfCeil", "halfFloor", "halfExpand", "halfTrunc", "halfEven"]
    static func of(_ s: String) -> Int {
        var i = 0
        while i < names.count { if names[i] == s { return i }; i += 1 }
        return halfExpand
    }
}

/// An Intl mathematical value (ToIntlMathematicalValue).
struct JSIntlValue {
    var dec = JSIntlDecimal()
    var negative = false
    var nan = false
    var infinite = false
}

struct JSIntlNumberOptions {
    var style = 0               // 0 decimal, 1 percent, 2 currency, 3 unit
    var currency = ""
    var currencyDisplay = 0     // 0 symbol, 1 narrowSymbol, 2 code, 3 name
    var accounting = false
    var unit = ""
    var unitDisplay = 0         // 0 short, 1 narrow, 2 long
    var minInt = 1
    var minFrac = 0
    var maxFrac = 3
    var minSig = 1
    var maxSig = 21
    var roundingType = 0        // 0 fraction digits, 1 significant, 2 morePrecision, 3 lessPrecision
    var increment = 1
    var roundingMode = JSIntlRounding.halfExpand
    var stripIfInteger = false
    var grouping = 1            // 0 false, 1 auto, 2 always, 3 min2
    var notation = 0            // 0 standard, 1 scientific, 2 engineering, 3 compact
    var compactLong = false
    var signDisplay = 0         // 0 auto, 1 never, 2 always, 3 exceptZero, 4 negative
    var locale = "en-US"
    var numberingSystem = "latn"
    var dataLocale = "en"

    init() {}
    init(resolved o: JSValue, heap: JSHeap, dataLocale dl: String) {
        dataLocale = dl
        locale = heap.intlRawString(o, "locale", "en-US")
        numberingSystem = heap.intlRawString(o, "numberingSystem", "latn")
        switch heap.intlRawString(o, "style") {
        case "percent": style = 1
        case "currency": style = 2
        case "unit": style = 3
        default: style = 0
        }
        currency = heap.intlRawString(o, "currency")
        switch heap.intlRawString(o, "currencyDisplay") {
        case "narrowSymbol": currencyDisplay = 1
        case "code": currencyDisplay = 2
        case "name": currencyDisplay = 3
        default: currencyDisplay = 0
        }
        accounting = heap.intlRawString(o, "currencySign") == "accounting"
        unit = heap.intlRawString(o, "unit")
        switch heap.intlRawString(o, "unitDisplay") {
        case "narrow": unitDisplay = 1
        case "long": unitDisplay = 2
        default: unitDisplay = 0
        }
        decodeDigits(o, heap)
        let g = heap.intlRaw(o, "useGrouping")
        if g.isString {
            switch heap.swiftString(g) {
            case "always": grouping = 2
            case "min2": grouping = 3
            default: grouping = 1
            }
        } else if g.isBool { grouping = g.boolValue ? 1 : 0 }
        switch heap.intlRawString(o, "notation") {
        case "scientific": notation = 1
        case "engineering": notation = 2
        case "compact": notation = 3
        default: notation = 0
        }
        compactLong = heap.intlRawString(o, "compactDisplay") == "long"
        switch heap.intlRawString(o, "signDisplay") {
        case "never": signDisplay = 1
        case "always": signDisplay = 2
        case "exceptZero": signDisplay = 3
        case "negative": signDisplay = 4
        default: signDisplay = 0
        }
    }

    /// The digit options of a resolved NumberFormat / PluralRules object.
    mutating func decodeDigits(_ o: JSValue, _ heap: JSHeap) {
        minInt = heap.intlRawInt(o, "minimumIntegerDigits", 1)
        let hasFd = heap.intlRaw(o, "minimumFractionDigits").isNumber
        let hasSd = heap.intlRaw(o, "minimumSignificantDigits").isNumber
        minFrac = heap.intlRawInt(o, "minimumFractionDigits", 0)
        maxFrac = heap.intlRawInt(o, "maximumFractionDigits", 0)
        minSig = heap.intlRawInt(o, "minimumSignificantDigits", 1)
        maxSig = heap.intlRawInt(o, "maximumSignificantDigits", 21)
        increment = heap.intlRawInt(o, "roundingIncrement", 1)
        roundingMode = JSIntlRounding.of(heap.intlRawString(o, "roundingMode", "halfExpand"))
        stripIfInteger = heap.intlRawString(o, "trailingZeroDisplay") == "stripIfInteger"
        switch heap.intlRawString(o, "roundingPriority", "auto") {
        case "morePrecision": roundingType = 2
        case "lessPrecision": roundingType = 3
        default: roundingType = hasSd && !hasFd ? 1 : 0
        }
    }
}

// MARK: Currency and unit data

func jsIntlCurrencyDigits(_ c: String, _ data: JSIntlData?) -> Int {
    if let d = data, d.section("CURD") != nil {
        if let v = d.list("CURD").lookup(c), let n = Int(v) { return n }
        return 2
    }
    switch c {
    case "JPY", "KRW", "VND", "CLP", "ISK", "UGX", "XAF", "XOF", "PYG", "RWF": return 0
    case "BHD", "KWD", "OMR", "JOD", "TND": return 3
    default: return 2
    }
}

/// en-US symbols for the common currencies (no data file).
func jsIntlCurrencySymbol(_ c: String, narrow: Bool) -> String? {
    switch c {
    case "USD": return "$"
    case "EUR": return "\u{20AC}"
    case "GBP": return "\u{00A3}"
    case "JPY": return "\u{00A5}"
    case "INR": return "\u{20B9}"
    case "KRW": return "\u{20A9}"
    case "CNY": return narrow ? "\u{00A5}" : "CN\u{00A5}"
    case "CAD": return narrow ? "$" : "CA$"
    case "AUD": return narrow ? "$" : "A$"
    case "MXN": return narrow ? "$" : "MX$"
    case "BRL": return "R$"
    default: return nil
    }
}

/// The CLDR category prefix of each sanctioned unit.
func jsIntlUnitCategory(_ u: String) -> String? {
    switch u {
    case "acre", "hectare": return "area"
    case "bit", "byte", "gigabit", "gigabyte", "kilobit", "kilobyte", "megabit", "megabyte", "petabyte", "terabit", "terabyte": return "digital"
    case "celsius", "fahrenheit": return "temperature"
    case "centimeter", "foot", "inch", "kilometer", "meter", "mile", "mile-scandinavian", "millimeter", "yard": return "length"
    case "day", "hour", "microsecond", "millisecond", "minute", "month", "nanosecond", "second", "week", "year": return "duration"
    case "degree": return "angle"
    case "fluid-ounce", "gallon", "liter", "milliliter": return "volume"
    case "gram", "kilogram", "ounce", "pound", "stone": return "mass"
    case "percent": return "concentr"
    default: return nil
    }
}

/// en unit names (short, narrow, long singular, long plural): no data file.
func jsIntlSimpleUnit(_ u: String) -> (String, String, String, String)? {
    switch u {
    case "acre": return ("ac", "ac", "acre", "acres")
    case "bit": return ("bit", "bit", "bit", "bits")
    case "byte": return ("byte", "B", "byte", "bytes")
    case "celsius": return ("\u{00B0}C", "\u{00B0}C", "degree Celsius", "degrees Celsius")
    case "centimeter": return ("cm", "cm", "centimeter", "centimeters")
    case "day": return ("day", "d", "day", "days")
    case "degree": return ("deg", "\u{00B0}", "degree", "degrees")
    case "fahrenheit": return ("\u{00B0}F", "\u{00B0}", "degree Fahrenheit", "degrees Fahrenheit")
    case "fluid-ounce": return ("fl oz", "fl oz", "fluid ounce", "fluid ounces")
    case "foot": return ("ft", "\u{2032}", "foot", "feet")
    case "gallon": return ("gal", "gal", "gallon", "gallons")
    case "gigabit": return ("Gb", "Gb", "gigabit", "gigabits")
    case "gigabyte": return ("GB", "GB", "gigabyte", "gigabytes")
    case "gram": return ("g", "g", "gram", "grams")
    case "hectare": return ("ha", "ha", "hectare", "hectares")
    case "hour": return ("hr", "h", "hour", "hours")
    case "inch": return ("in", "\u{2033}", "inch", "inches")
    case "kilobit": return ("kb", "kb", "kilobit", "kilobits")
    case "kilobyte": return ("kB", "kB", "kilobyte", "kilobytes")
    case "kilogram": return ("kg", "kg", "kilogram", "kilograms")
    case "kilometer": return ("km", "km", "kilometer", "kilometers")
    case "liter": return ("L", "L", "liter", "liters")
    case "megabit": return ("Mb", "Mb", "megabit", "megabits")
    case "megabyte": return ("MB", "MB", "megabyte", "megabytes")
    case "meter": return ("m", "m", "meter", "meters")
    case "microsecond": return ("\u{03BC}s", "\u{03BC}s", "microsecond", "microseconds")
    case "mile": return ("mi", "mi", "mile", "miles")
    case "mile-scandinavian": return ("smi", "smi", "mile-scandinavian", "miles-scandinavian")
    case "milliliter": return ("mL", "mL", "milliliter", "milliliters")
    case "millimeter": return ("mm", "mm", "millimeter", "millimeters")
    case "millisecond": return ("ms", "ms", "millisecond", "milliseconds")
    case "minute": return ("min", "m", "minute", "minutes")
    case "month": return ("mth", "m", "month", "months")
    case "nanosecond": return ("ns", "ns", "nanosecond", "nanoseconds")
    case "ounce": return ("oz", "oz", "ounce", "ounces")
    case "percent": return ("%", "%", "percent", "percent")
    case "petabyte": return ("PB", "PB", "petabyte", "petabytes")
    case "pound": return ("lb", "#", "pound", "pounds")
    case "second": return ("sec", "s", "second", "seconds")
    case "stone": return ("st", "st", "stone", "stone")
    case "terabit": return ("Tb", "Tb", "terabit", "terabits")
    case "terabyte": return ("TB", "TB", "terabyte", "terabytes")
    case "week": return ("wk", "w", "week", "weeks")
    case "yard": return ("yd", "yd", "yard", "yards")
    case "year": return ("yr", "y", "year", "years")
    default: return nil
    }
}

func jsIntlUnitNames() -> [String] {
    ["acre", "bit", "byte", "celsius", "centimeter", "day", "degree", "fahrenheit", "fluid-ounce", "foot", "gallon",
     "gigabit", "gigabyte", "gram", "hectare", "hour", "inch", "kilobit", "kilobyte", "kilogram", "kilometer",
     "liter", "megabit", "megabyte", "meter", "microsecond", "mile", "mile-scandinavian", "milliliter",
     "millimeter", "millisecond", "minute", "month", "nanosecond", "ounce", "percent", "petabyte", "pound",
     "second", "stone", "terabit", "terabyte", "week", "yard", "year"]
}

/// IsWellFormedUnitIdentifier: "x" or "x-per-y" with sanctioned parts.
func jsIntlValidUnit(_ u: String) -> Bool {
    if jsIntlUnitCategory(u) != nil { return true }
    let parts = u.components(separatedByString: "-per-")
    return parts.count == 2 && jsIntlUnitCategory(parts[0]) != nil && jsIntlUnitCategory(parts[1]) != nil
}

extension String {
    /// Split on a separator string (no Foundation).
    func components(separatedByString sep: String) -> [String] {
        let s = Array(self.utf8), p = Array(sep.utf8)
        var out: [String] = []
        var start = 0, i = 0
        while i + p.count <= s.count {
            if Array(s[i..<(i + p.count)]) == p {
                out.append(String(decoding: s[start..<i], as: UTF8.self))
                i += p.count; start = i
            } else { i += 1 }
        }
        out.append(String(decoding: s[start...], as: UTF8.self))
        return out
    }
}

/// The numbering systems with simple digit mappings (CLDR 49's numeric
/// systems; ECMA-402 Table 14). Digits come from the data file's NUMS.
let jsIntlNumberingSystems: [String?] = [
    "adlm", "ahom", "arab", "arabext", "bali", "beng", "bhks", "brah", "cakm", "cham", "deva", "diak", "fullwide",
    "gara", "gong", "gonm", "gujr", "gukh", "guru", "hanidec", "hmng", "hmnp", "java", "kali", "kawi", "khmr", "knda",
    "krai", "lana", "lanatham", "laoo", "latn", "lepc", "limb", "mathbold", "mathdbl", "mathmono", "mathsanb",
    "mathsans", "mlym", "modi", "mong", "mroo", "mtei", "mymr", "mymrepka", "mymrpao", "mymrshan", "mymrtlng", "nagm",
    "newa", "nkoo", "olck", "onao", "orya", "osma", "outlined", "rohg", "saur", "segment", "shrd", "sind", "sinh",
    "sora", "sund", "sunu", "takr", "talu", "tamldec", "telu", "thai", "tibt", "tirh", "tnsa", "tols", "vaii", "wara",
    "wcho",
]

/// The ten digits of a numbering system (nil: ASCII).
func jsIntlDigits(_ nu: String, _ data: JSIntlData?) -> [[UInt16]]? {
    if nu == "latn" { return nil }
    guard let d = data, let s = d.list("NUMS").lookup(nu) else { return nil }
    var out: [[UInt16]] = []
    for ch in s.unicodeScalars { out.append(Array(String(ch).utf16)) }
    return out.count == 10 ? out : nil
}

/// General_Category is a symbol (S*) or separator (Z*) (currency spacing).
func jsIntlIsSymbolOrSeparator(_ c: UInt32, _ data: JSIntlData? = nil) -> Bool {
    if c < 0x80 {
        switch c {
        case 0x20, 0x24, 0x2B, 0x3C, 0x3D, 0x3E, 0x5E, 0x60, 0x7C, 0x7E: return true
        default: return false
        }
    }
    if let d = data, let v = d.cache2b.symbolOrSeparator[c] { return v }
    let r = jsIntlGCSymbolOrSeparator(c)
    if let d = data { d.cache2b.bound(); d.cache2b.symbolOrSeparator[c] = r }
    return r
}

func jsIntlGCSymbolOrSeparator(_ c: UInt32) -> Bool {
    var v = JSReVarints(jsReGCRuns)
    var pos: UInt32 = 0
    while !v.atEnd && pos <= 0x10FFFF {
        let len = v.next() + 1
        let val = v.next()
        if c < pos + len { return val >= 19 && val <= 25 }
        pos += len
    }
    return false
}

// MARK: Locale number data

/// A parsed CLDR number pattern: affixes around the number, grouping.
struct JSIntlAffix {
    enum Tok { case lit([UInt16]), minus, plus, percent, permille, currency }
    var prefix: [Tok] = []
    var suffix: [Tok] = []
    var primary = 3
    var secondary = 3
    var grouping = true
    var zeros = 1          // '0's in the number part (compact patterns)

    static func parse(_ p: String) -> (JSIntlAffix, JSIntlAffix?) {
        let u = Array(p.utf16)
        var semi = -1
        var q = false
        var i = 0
        while i < u.count {
            if u[i] == 0x27 { q = !q } else if u[i] == 0x3B && !q { semi = i; break }
            i += 1
        }
        if semi < 0 { return (one(u[...]), nil) }
        return (one(u[..<semi]), one(u[(semi + 1)...]))
    }

    static func one(_ u: ArraySlice<UInt16>) -> JSIntlAffix {
        var a = JSIntlAffix()
        var toks: [Tok] = []
        var lit: [UInt16] = []
        var inNumber = false, doneNumber = false
        var numberChars: [UInt16] = []
        var q = false
        func flush() { if !lit.isEmpty { toks.append(.lit(lit)); lit = [] } }
        var i = u.startIndex
        while i < u.endIndex {
            let c = u[i]
            if q {
                if c == 0x27 {
                    if i + 1 < u.endIndex && u[i + 1] == 0x27 { lit.append(0x27); i += 1 } else { q = false }
                } else { lit.append(c) }
                i += 1
                continue
            }
            let isNum = c == 0x23 || c == 0x2C || c == 0x2E || c == 0x40 || (c >= 0x30 && c <= 0x39)
                || (inNumber && c == 0x45)
            if isNum && !doneNumber {
                if !inNumber { flush(); a.prefix = toks; toks = []; inNumber = true }
                numberChars.append(c)
                i += 1
                continue
            }
            if inNumber { inNumber = false; doneNumber = true }
            switch c {
            case 0x27:
                if i + 1 < u.endIndex && u[i + 1] == 0x27 { lit.append(0x27); i += 1 } else { q = true }
            case 0x2D: flush(); toks.append(.minus)
            case 0x2B: flush(); toks.append(.plus)
            case 0x25: flush(); toks.append(.percent)
            case 0x2030: flush(); toks.append(.permille)
            case 0xA4:
                flush(); toks.append(.currency)
                while i + 1 < u.endIndex && u[i + 1] == 0xA4 { i += 1 }
            case 0x5B, 0x5D: break    // "[#E0]"
            default: lit.append(c)
            }
            i += 1
        }
        flush()
        if inNumber || doneNumber { a.suffix = toks } else { a.prefix = toks }
        // Grouping sizes from the integer part.
        var intPart = numberChars
        if let dot = intPart.firstIndex(of: 0x2E) { intPart = Array(intPart[..<dot]) }
        if let e = intPart.firstIndex(of: 0x45) { intPart = Array(intPart[..<e]) }
        a.zeros = numberChars.filter { $0 == 0x30 }.count
        if let last = intPart.lastIndex(of: 0x2C) {
            a.primary = intPart.count - last - 1
            let before = intPart[..<last]
            if let prev = before.lastIndex(of: 0x2C) { a.secondary = last - prev - 1 } else { a.secondary = a.primary }
            a.grouping = a.primary > 0
        } else { a.grouping = false }
        return a
    }

    /// The negative (or explicit-plus) pattern derived from a positive one.
    func signed(_ t: Tok) -> JSIntlAffix {
        var a = self
        a.prefix.insert(t, at: 0)
        return a
    }

    func hasCurrency() -> Bool {
        for t in prefix + suffix { if case .currency = t { return true } }
        return false
    }
}

struct JSIntlNumberLocale {
    var data: JSIntlData?
    var loc = "en"
    var nu = "latn"
    var decimal: [UInt16] = [0x2E]
    var group: [UInt16] = [0x2C]
    var minus: [UInt16] = [0x2D]
    var plus: [UInt16] = [0x2B]
    var percent: [UInt16] = [0x25]
    var exponential: [UInt16] = [0x45]
    var nan: [UInt16] = Array("NaN".utf16)
    var infinity: [UInt16] = [0x221E]
    var approx: [UInt16] = [0x7E]
    var timeSeparator: [UInt16] = [0x3A]
    var digits: [[UInt16]]? = nil
    var minGrouping = 1

    init(_ data: JSIntlData?, _ loc: String, _ nu: String) {
        self.data = data
        self.loc = loc
        self.nu = nu
        digits = jsIntlDigits(nu, data)
        guard data != nil else { return }
        func sym(_ k: String) -> [UInt16]? { value("symbols", k).map { Array($0.utf16) } }
        if let v = sym("decimal") { decimal = v }
        if let v = sym("group") { group = v }
        if let v = sym("minusSign") { minus = v }
        if let v = sym("plusSign") { plus = v }
        if let v = sym("percentSign") { percent = v }
        if let v = sym("exponential") { exponential = v }
        if let v = sym("nan") { nan = v }
        if let v = sym("infinity") { infinity = v }
        if let v = sym("approximatelySign") { approx = v }
        if let v = sym("timeSeparator") { timeSeparator = v }
        if let v = data!.localeValue(loc, "numbers/minimumGroupingDigits"), let n = Int(v) { minGrouping = n }
        decimalPattern = value("decimalFormats", "standard") ?? decimalPattern
        percentPattern = value("percentFormats", "standard") ?? percentPattern
        rangePattern = value("miscPatterns", "range") ?? rangePattern
        approxPattern = value("miscPatterns", "approximately") ?? approxPattern
        currencyPatterns = [value("currencyFormats", "standard"), value("currencyFormats", "accounting"),
                            value("currencyFormats", "standard-alphaNextToNumber"), value("currencyFormats", "accounting-alphaNextToNumber")]
        spacing = value("currencyFormats", "currencySpacing/beforeCurrency/insertBetween").map { Array($0.utf16) } ?? spacing
        decimalAffix = JSIntlAffix.parse(decimalPattern).0
    }

    /// numbers/<kind>-numberSystem-<nu>/<rest>, falling back to latn.
    func value(_ kind: String, _ rest: String) -> String? {
        guard let d = data else { return nil }
        if nu != "latn", let v = d.localeValue(loc, "numbers/" + kind + "-numberSystem-" + nu + "/" + rest) { return v }
        return d.localeValue(loc, "numbers/" + kind + "-numberSystem-latn/" + rest)
    }

    func any(_ path: String) -> String? { data?.localeValue(loc, path) }

    // Patterns, read once (the struct is cached per locale and numbering system).
    var decimalPattern = "#,##0.###"
    var percentPattern = "#,##0%"
    var rangePattern = "{0}\u{2013}{1}"
    var approxPattern = "~{0}"
    var currencyPatterns: [String?] = [nil, nil, nil, nil]
    var spacing: [UInt16] = [0xA0]
    var decimalAffix = JSIntlAffix.parse("#,##0.###").0
    func currencyPattern(accounting: Bool, alpha: Bool) -> String {
        let k = accounting ? 1 : 0
        if alpha, let v = currencyPatterns[k + 2] { return v }
        return currencyPatterns[k] ?? (accounting ? "\u{00A4}#,##0.00;(\u{00A4}#,##0.00)" : "\u{00A4}#,##0.00")
    }

    /// Transliterate ASCII digits.
    func digitsText(_ ascii: [UInt8]) -> [UInt16] {
        guard let ds = digits else { return ascii.map { UInt16($0) } }
        var out: [UInt16] = []
        for c in ascii {
            if c >= 0x30 && c <= 0x39 { out.append(contentsOf: ds[Int(c - 0x30)]) } else { out.append(UInt16(c)) }
        }
        return out
    }
}

// MARK: Formatting

/// FormatNumericToString's result: the rounded value and how many
/// fraction digits to show.
struct JSIntlRaw {
    var value = JSIntlDecimal()
    var frac = 0
    var magnitude = 0
}

func jsIntlToRawPrecision(_ x: JSIntlDecimal, _ minP: Int, _ maxP: Int, _ mode: Int, _ neg: Bool) -> JSIntlRaw {
    var r = JSIntlRaw()
    if x.isZero {
        r.magnitude = 1 - maxP
        r.frac = max(0, minP - 1)
        return r
    }
    var e = x.exp
    var v = x
    v.round(at: e - maxP + 1, mode: mode, negative: neg)
    if !v.isZero && v.exp > e { e = v.exp }
    r.value = v
    r.magnitude = e - maxP + 1
    let lowestShown = min(v.isZero ? e : v.lowest, e - minP + 1)
    r.frac = max(0, -lowestShown)
    return r
}

func jsIntlToRawFixed(_ x: JSIntlDecimal, _ minF: Int, _ maxF: Int, _ inc: Int, _ mode: Int, _ neg: Bool) -> JSIntlRaw {
    var r = JSIntlRaw()
    var v = x
    v.round(at: -maxF, increment: inc, mode: mode, negative: neg)
    r.value = v
    r.magnitude = -maxF
    let low = v.isZero ? 0 : min(v.lowest, 0)
    r.frac = max(minF, -low)
    return r
}

/// FormatNumericToString's rounding (no padding of integer digits).
func jsIntlRoundValue(_ x: JSIntlDecimal, _ o: JSIntlNumberOptions, negative: Bool) -> JSIntlRaw {
    var r: JSIntlRaw
    switch o.roundingType {
    case 1: r = jsIntlToRawPrecision(x, o.minSig, o.maxSig, o.roundingMode, negative)
    case 2, 3:
        let s = jsIntlToRawPrecision(x, o.minSig, o.maxSig, o.roundingMode, negative)
        let f = jsIntlToRawFixed(x, o.minFrac, o.maxFrac, o.increment, o.roundingMode, negative)
        let fixedMore = f.magnitude < s.magnitude
        if o.roundingType == 2 { r = fixedMore ? f : s } else { r = fixedMore ? s : f }
    default: r = jsIntlToRawFixed(x, o.minFrac, o.maxFrac, o.increment, o.roundingMode, negative)
    }
    if o.stripIfInteger && r.value.isInteger { r.frac = 0 }
    return r
}

/// (integer digits, fraction digits) as ASCII.
func jsIntlRawDigits(_ r: JSIntlRaw, minInt: Int) -> ([UInt8], [UInt8]) {
    let d = r.value
    var intPart: [UInt8] = []
    if d.isZero || d.exp < 0 { intPart = [0x30] } else {
        var p = d.exp
        while p >= 0 { intPart.append(UInt8(0x30 + d.digit(p))); p -= 1 }
    }
    while intPart.count < minInt { intPart.insert(0x30, at: 0) }
    var frac: [UInt8] = []
    var p = -1
    while frac.count < r.frac { frac.append(UInt8(0x30 + d.digit(p))); p -= 1 }
    return (intPart, frac)
}

extension JSIntlNumberLocale {
    /// The compact pattern for 10^mag ("0K", "00 Mio.", "0" = none) and the
    /// count of the number shown; nil without one.
    func compactPattern(_ mag: Int, long: Bool, currency: Bool, count: String) -> String? {
        if mag < 3 { return nil }
        var type = "1"
        for _ in 0..<min(mag, 14) { type += "0" }
        let base = currency ? "short/standard/" : (long ? "long/decimalFormat/" : "short/decimalFormat/")
        let kind = currency ? "currencyFormats" : "decimalFormats"
        if let v = value(kind, base + type + "-count-" + count) { return v }
        if let v = value(kind, base + type + "-count-other") { return v }
        if data == nil && !currency {
            let k = min(mag, 14) / 3
            let zeros = min(mag, 14) % 3 + 1
            var z = ""
            for _ in 0..<zeros { z += "0" }
            let short = ["", "K", "M", "B", "T"], longs = ["", " thousand", " million", " billion", " trillion"]
            return k < 5 ? z + (long ? longs[k] : short[k]) : nil
        }
        return nil
    }

    /// ComputeExponentForMagnitude for compact notation: a pattern without
    /// a compact affix ("0", "¤0") means no compacting.
    func compactExponent(_ mag: Int, long: Bool, currency: Bool) -> Int {
        guard let p = compactPattern(mag, long: long, currency: currency, count: "other") else { return 0 }
        let a = JSIntlAffix.parse(p).0
        var affix = false
        for t in a.prefix + a.suffix {
            if case .lit(let s) = t, s.contains(where: { !jsIntlIsSpace($0) }) { affix = true }
        }
        if a.zeros == 0 || !affix { return 0 }
        return min(mag, 14) - (a.zeros - 1)
    }
}

/// The plural category of a formatted number (raw rounded result).
func jsIntlPluralOfRaw(_ r: JSIntlRaw, exponent: Int, _ data: JSIntlData?, _ loc: String, ordinal: Bool = false) -> String {
    let (ip, fp) = jsIntlRawDigits(r, minInt: 1)
    return jsIntlPluralSelect(jsIntlPluralOperands(ip, fp, exponent), data, loc, ordinal: ordinal)
}

/// One formatted number's pieces before assembly.
struct JSIntlNumberPieces {
    var parts: [JSIntlPart] = []
    var raw = JSIntlRaw()
    var exponent = 0
    var isZero = false
    var negative = false
}

/// Integer digits with group separators as parts.
func jsIntlGroupParts(_ ascii: [UInt8], _ a: JSIntlAffix, _ grouping: Int, _ L: JSIntlNumberLocale, into parts: inout [JSIntlPart]) {
    let n = ascii.count
    var minG = L.minGrouping
    if grouping == 2 { minG = 1 } else if grouping == 3 { minG = max(2, L.minGrouping) }
    let on = grouping != 0 && a.grouping && n >= a.primary + minG
    if !on {
        parts.append(JSIntlPart(type: "integer", text: L.digitsText(ascii)))
        return
    }
    // Group boundaries from the right: primary, then secondary.
    var sizes: [Int] = []
    var left = n
    var first = true
    while left > 0 {
        let s = first ? a.primary : a.secondary
        first = false
        if left <= s { sizes.append(left); break }
        sizes.append(s)
        left -= s
    }
    sizes.reverse()
    var i = 0
    for (k, s) in sizes.enumerated() {
        if k > 0 { parts.append(JSIntlPart(type: "group", text: L.group)) }
        parts.append(JSIntlPart(type: "integer", text: L.digitsText(Array(ascii[i..<(i + s)]))))
        i += s
    }
}

extension JSRealm {
    /// The data locale and numbering system's number data.
    func intlNumberLocale(_ o: JSIntlNumberOptions) -> JSIntlNumberLocale {
        guard let d = intlData else { return JSIntlNumberLocale(nil, o.dataLocale, o.numberingSystem) }
        let key = o.dataLocale + "/" + o.numberingSystem
        if var c = d.cache2b.numberLocales[key] { c.data = d; return c }
        var L = JSIntlNumberLocale(d, o.dataLocale, o.numberingSystem)
        L.data = nil       // no cycle through the cache
        d.cache2b.bound()
        d.cache2b.numberLocales[key] = L
        L.data = d
        return L
    }
}

/// The number body (digits, separators, exponent; no sign or affixes).
func jsIntlNumberBody(_ v: JSIntlValue, _ o: JSIntlNumberOptions, _ L: JSIntlNumberLocale) -> JSIntlNumberPieces {
    var out = JSIntlNumberPieces()
    out.negative = v.negative
    if v.nan { out.parts = [JSIntlPart(type: "nan", text: L.nan)]; return out }
    if v.infinite { out.parts = [JSIntlPart(type: "infinity", text: L.infinity)]; return out }
    var x = v.dec
    if o.style == 1 { x.shift(2) }
    // ComputeExponent.
    var exponent = 0
    func exponentFor(_ mag: Int) -> Int {
        switch o.notation {
        case 1: return mag
        case 2: return Int(jsFloor(Double(mag) / 3)) * 3
        case 3: return L.compactExponent(mag, long: o.compactLong, currency: o.style == 2 && !o.compactLong && o.currencyDisplay != 3)
        default: return 0
        }
    }
    if o.notation != 0 && !x.isZero {
        let mag = x.exp
        exponent = exponentFor(mag)
        var y = x
        y.shift(-exponent)
        let r = jsIntlRoundValue(y, o, negative: v.negative)
        if !r.value.isZero && r.value.exp != mag - exponent {
            exponent = exponentFor(mag + 1)
        }
    }
    x.shift(-exponent)
    let raw = jsIntlRoundValue(x, o, negative: v.negative)
    out.raw = raw
    out.exponent = exponent
    out.isZero = raw.value.isZero
    let (ip, fp) = jsIntlRawDigits(raw, minInt: o.minInt)
    let pattern = L.decimalAffix
    jsIntlGroupParts(ip, pattern, o.notation == 1 || o.notation == 2 ? 0 : o.grouping, L, into: &out.parts)
    if !fp.isEmpty {
        out.parts.append(JSIntlPart(type: "decimal", text: L.decimal))
        out.parts.append(JSIntlPart(type: "fraction", text: L.digitsText(fp)))
    }
    if o.notation == 1 || o.notation == 2 {
        out.parts.append(JSIntlPart(type: "exponentSeparator", text: L.exponential))
        if exponent < 0 { out.parts.append(JSIntlPart(type: "exponentMinusSign", text: L.minus)) }
        out.parts.append(JSIntlPart(type: "exponentInteger", text: L.digitsText(Array(String(exponent < 0 ? -exponent : exponent).utf8))))
    }
    return out
}

/// Text parts of a unit/currency-name pattern piece: whitespace at either
/// end is "literal", the rest is `type`.
func jsIntlSplitAffixText(_ t: [UInt16], _ type: String) -> [JSIntlPart] {
    var lo = 0, hi = t.count
    while lo < hi && jsIntlIsSpace(t[lo]) { lo += 1 }
    while hi > lo && jsIntlIsSpace(t[hi - 1]) { hi -= 1 }
    var out: [JSIntlPart] = []
    if lo > 0 { out.append(JSIntlPart(type: "literal", text: Array(t[0..<lo]))) }
    if hi > lo { out.append(JSIntlPart(type: type, text: Array(t[lo..<hi]))) }
    if hi < t.count { out.append(JSIntlPart(type: "literal", text: Array(t[hi...]))) }
    return out
}

/// A formatted number in three layers (ICU's modifiers): inner = body +
/// compact affix, middle = sign / currency / percent affixes, outer = unit
/// or currency-name pattern. Ranges compare and collapse the layers.
struct JSIntlNumberLayers {
    var innerPre: [JSIntlPart] = []
    var body: [JSIntlPart] = []
    var innerPost: [JSIntlPart] = []
    var midPre: [JSIntlPart] = []
    var midPost: [JSIntlPart] = []
    var outerPre: [JSIntlPart] = []
    var outerPost: [JSIntlPart] = []
    var pieces = JSIntlNumberPieces()

    var all: [JSIntlPart] { outerPre + midPre + innerPre + body + innerPost + midPost + outerPost }
}

extension JSRealm {
    func intlCurrencyText(_ o: JSIntlNumberOptions, _ L: JSIntlNumberLocale) -> [UInt16] {
        let c = o.currency
        switch o.currencyDisplay {
        case 2: return Array(c.utf16)
        case 1:
            if let v = L.any("numbers/currencies/" + c + "/symbol-alt-narrow") ?? L.any("numbers/currencies/" + c + "/symbol") { return Array(v.utf16) }
        default:
            if let v = L.any("numbers/currencies/" + c + "/symbol") { return Array(v.utf16) }
        }
        if L.data == nil, let s = jsIntlCurrencySymbol(c, narrow: o.currencyDisplay == 1) { return Array(s.utf16) }
        return Array(c.utf16)
    }

    /// The unit pattern ("{0} km/h") for a unit and plural count.
    func intlUnitPattern(_ o: JSIntlNumberOptions, _ L: JSIntlNumberLocale, _ count: String) -> String {
        let width = o.unitDisplay == 2 ? "long" : (o.unitDisplay == 1 ? "narrow" : "short")
        func simple(_ u: String, _ cnt: String) -> String? {
            guard let cat = jsIntlUnitCategory(u) else { return nil }
            let base = "units/" + width + "/" + cat + "-" + u + "/unitPattern-count-"
            return L.any(base + cnt) ?? L.any(base + "other")
        }
        if L.data == nil {
            guard let n = jsIntlSimpleUnit(o.unit) else {
                let xy = o.unit.components(separatedByString: "-per-")
                if xy.count == 2, let a = jsIntlSimpleUnit(xy[0]), let b = jsIntlSimpleUnit(xy[1]) {
                    if o.unitDisplay == 2 { return "{0} " + (count == "one" ? a.2 : a.3) + " per " + b.2 }
                    if xy[0] == "kilometer" && xy[1] == "hour" { return o.unitDisplay == 1 ? "{0}km/h" : "{0} km/h" }
                    if xy[0] == "mile" && xy[1] == "hour" { return o.unitDisplay == 1 ? "{0}mph" : "{0} mph" }
                    return "{0} " + (o.unitDisplay == 1 ? a.1 : a.0) + "/" + (o.unitDisplay == 1 ? b.1 : b.0)
                }
                return "{0} " + o.unit
            }
            switch o.unitDisplay {
            case 2: return "{0} " + (count == "one" ? n.2 : n.3)
            case 1: return "{0}" + n.1
            default: return "{0} " + n.0
            }
        }
        if let p = simple(o.unit, count) { return p }
        let xy = o.unit.components(separatedByString: "-per-")
        if xy.count == 2 {
            for cat in ["speed", "consumption"] {
                let base = "units/" + width + "/" + cat + "-" + o.unit + "/unitPattern-count-"
                if let v = L.any(base + count) ?? L.any(base + "other") { return v }
            }
            let num = simple(xy[0], count) ?? "{0} " + xy[0]
            if let cat = jsIntlUnitCategory(xy[1]), let per = L.any("units/" + width + "/" + cat + "-" + xy[1] + "/perUnitPattern") {
                return per.replacingPlain("{0}", num)
            }
            let comp = L.any("units/" + width + "/per/compoundUnitPattern") ?? "{0}/{1}"
            var den = simple(xy[1], "one") ?? xy[1]
            den = den.replacingPlain("{0}", "")
            var du = Array(den.utf16)
            while let f = du.first, jsIntlIsSpace(f) { du.removeFirst() }
            while let l = du.last, jsIntlIsSpace(l) { du.removeLast() }
            return comp.replacingPlain("{0}", num).replacingPlain("{1}", String(decoding: du, as: UTF16.self))
        }
        return "{0} " + o.unit
    }

    /// PartitionNumberPattern, as layers.
    func intlNumberLayers(_ v: JSIntlValue, _ o: JSIntlNumberOptions) -> JSIntlNumberLayers {
        let L = intlNumberLocale(o)
        var lay = JSIntlNumberLayers()
        let pieces = jsIntlNumberBody(v, o, L)
        lay.pieces = pieces
        lay.body = pieces.parts
        let exactZero = !v.nan && !v.infinite && pieces.isZero
        // Sign.
        var sign = 0   // 0 none, -1 minus, 1 plus
        let neg = v.negative && !v.nan
        switch o.signDisplay {
        case 1: sign = 0
        case 2: sign = neg ? -1 : 1
        case 3: sign = exactZero || v.nan ? 0 : (neg ? -1 : 1)
        case 4: sign = neg && !exactZero ? -1 : 0
        default: sign = neg ? -1 : 0
        }
        let count: String = v.nan || v.infinite ? "other"
            : jsIntlPluralOfRaw(pieces.raw, exponent: pieces.exponent, intlData, o.dataLocale)
        // Compact affix (inner).
        var compactCurrency = false
        var affix: JSIntlAffix
        var negAffix: JSIntlAffix? = nil
        let curName = o.style == 2 && o.currencyDisplay == 3
        var currencyText: [UInt16] = []
        if o.style == 2 && !curName { currencyText = intlCurrencyText(o, L) }
        // alphaNextToNumber: the currency's character next to the number is
        // not a symbol (the last one for a prefix currency, else the first).
        let alpha: Bool = {
            guard let c = currencyText.first, let l = currencyText.last else { return false }
            let std = JSIntlAffix.parse(L.currencyPattern(accounting: false, alpha: false)).0
            var before = false
            for t in std.prefix { if case .currency = t { before = true } }
            return !jsIntlIsSymbolOrSeparator(UInt32(before ? l : c), L.data)
        }()
        affix = JSIntlAffix()
        if o.notation == 3 && pieces.exponent > 0 && !v.nan && !v.infinite {
            let useCur = o.style == 2 && !o.compactLong && !curName
            // The pattern of the shown value's magnitude.
            let mag = pieces.raw.value.isZero ? pieces.exponent : pieces.raw.value.exp + pieces.exponent
            var p = L.compactPattern(mag, long: o.compactLong, currency: useCur, count: count)
            if useCur && alpha {
                var type = "1"
                for _ in 0..<min(mag, 14) { type += "0" }
                if let alt = L.value("currencyFormats", "short/standard/" + type + "-count-" + count + "-alt-alphaNextToNumber")
                    ?? L.value("currencyFormats", "short/standard/" + type + "-count-other-alt-alphaNextToNumber") { p = alt }
            }
            if let pat = p {
                let a = JSIntlAffix.parse(pat).0
                if a.hasCurrency() {
                    compactCurrency = true
                    affix = a
                } else {
                    for t in a.prefix { if case .lit(let s) = t { lay.innerPre += jsIntlSplitAffixText(s, "compact") } }
                    for t in a.suffix { if case .lit(let s) = t { lay.innerPost += jsIntlSplitAffixText(s, "compact") } }
                }
            }
        }
        // Style pattern (middle).
        if !compactCurrency {
            let pat: String
            switch o.style {
            case 1: pat = L.percentPattern
            case 2: pat = curName ? L.decimalPattern : L.currencyPattern(accounting: o.accounting, alpha: alpha)
            default: pat = L.decimalPattern
            }
            let (pos, ng) = JSIntlAffix.parse(pat)
            affix = pos
            negAffix = ng
        }
        var chosen = affix
        if sign == -1 { chosen = negAffix ?? affix.signed(.minus) }
        else if sign == 1 {
            if let n = negAffix {
                // Replace the minus of the negative pattern by a plus sign.
                var p = n
                p.prefix = p.prefix.map { if case .minus = $0 { return .plus }; return $0 }
                p.suffix = p.suffix.map { if case .minus = $0 { return .plus }; return $0 }
                var hasPlus = false
                for t in p.prefix + p.suffix { if case .plus = t { hasPlus = true } }
                chosen = hasPlus ? p : affix.signed(.plus)
            } else { chosen = affix.signed(.plus) }
        }
        let spacing = L.spacing
        func render(_ toks: [JSIntlAffix.Tok], prefix: Bool) -> [JSIntlPart] {
            var out: [JSIntlPart] = []
            for (k, t) in toks.enumerated() {
                switch t {
                case .lit(let s):
                    if compactCurrency { out += jsIntlSplitAffixText(s, "compact") }
                    else { out.append(JSIntlPart(type: "literal", text: s)) }
                case .minus: out.append(JSIntlPart(type: "minusSign", text: L.minus))
                case .plus: out.append(JSIntlPart(type: "plusSign", text: L.plus))
                case .percent: out.append(JSIntlPart(type: "percentSign", text: L.percent))
                case .permille: out.append(JSIntlPart(type: "literal", text: [0x2030]))
                case .currency:
                    let adjacent = prefix ? k == toks.count - 1 : k == 0
                    if !prefix && adjacent, let f = currencyText.first, !jsIntlIsSymbolOrSeparator(UInt32(f), L.data) {
                        out.append(JSIntlPart(type: "literal", text: spacing))
                    }
                    out.append(JSIntlPart(type: "currency", text: currencyText))
                    if prefix && adjacent, let l = currencyText.last, !jsIntlIsSymbolOrSeparator(UInt32(l), L.data) {
                        out.append(JSIntlPart(type: "literal", text: spacing))
                    }
                }
            }
            return out
        }
        lay.midPre = render(chosen.prefix, prefix: true)
        lay.midPost = render(chosen.suffix, prefix: false)
        // Outer: unit or currency name pattern.
        if o.style == 3 {
            let up = intlUnitPattern(o, L, count)
            var seen = false
            for piece in jsIntlPatternPieces(up) {
                switch piece {
                case .literal(let t): if seen { lay.outerPost += jsIntlSplitAffixText(t, "unit") } else { lay.outerPre += jsIntlSplitAffixText(t, "unit") }
                case .placeholder: seen = true
                }
            }
        } else if curName {
            let name = L.any("numbers/currencies/" + o.currency + "/displayName-count-" + count)
                ?? L.any("numbers/currencies/" + o.currency + "/displayName")
                ?? (L.data == nil ? jsIntlBuiltinCurrencyName(o.currency, count != "one") : o.currency)
            let pat = L.value("currencyFormats", "unitPattern-count-" + count) ?? L.value("currencyFormats", "unitPattern-count-other") ?? "{0} {1}"
            var seen = false
            for piece in jsIntlPatternPieces(pat) {
                switch piece {
                case .literal(let t): if seen { lay.outerPost.append(JSIntlPart(type: "literal", text: t)) } else { lay.outerPre.append(JSIntlPart(type: "literal", text: t)) }
                case .placeholder(let n):
                    if n == 0 { seen = true } else {
                        let part = JSIntlPart(type: "currency", text: Array(name.utf16))
                        if seen { lay.outerPost.append(part) } else { lay.outerPre.append(part) }
                    }
                }
            }
        }
        return lay
    }

    func intlNumberParts(_ v: JSIntlValue, _ o: JSIntlNumberOptions) -> [JSIntlPart] {
        intlNumberLayers(v, o).all
    }
}

/// en currency names (no data file).
func jsIntlBuiltinCurrencyName(_ c: String, _ plural: Bool) -> String {
    switch c {
    case "USD": return plural ? "US dollars" : "US dollar"
    case "EUR": return plural ? "euros" : "euro"
    case "GBP": return plural ? "British pounds" : "British pound"
    case "JPY": return "Japanese yen"
    default: return c
    }
}

// MARK: Ranges (PartitionNumberRangePattern, ICU's collapse heuristics)

func jsIntlPartsCodePoints(_ ps: [JSIntlPart]) -> Int {
    var n = 0
    for p in ps { for u in p.text where u < 0xDC00 || u > 0xDFFF { n += 1 } }
    return n
}

func jsIntlSameParts(_ a: [JSIntlPart], _ b: [JSIntlPart]) -> Bool {
    if a.count != b.count { return false }
    for i in 0..<a.count where a[i].type != b[i].type || a[i].text != b[i].text { return false }
    return true
}

extension JSRealm {
    func intlNumberRangeParts(_ x: JSIntlValue, _ y: JSIntlValue, _ o: JSIntlNumberOptions) -> [JSIntlPart] {
        let L = intlNumberLocale(o)
        let a = intlNumberLayers(x, o), b = intlNumberLayers(y, o)
        func src(_ ps: [JSIntlPart], _ s: String) -> [JSIntlPart] { ps.map { var p = $0; p.source = s; return p } }
        if intlPartsText(a.all) == intlPartsText(b.all) {
            // FormatApproximately: the sign goes right before the middle layer.
            let ap = L.approxPattern
            var out: [JSIntlPart] = a.outerPre
            var mid = a.midPre + a.innerPre + a.body + a.innerPost + a.midPost
            var approx: [UInt16] = L.approx
            for piece in jsIntlPatternPieces(ap) { if case .literal(let t) = piece { approx = t; break } }
            // Put it after a leading sign of the middle layer? ICU puts it first.
            mid.insert(JSIntlPart(type: "approximatelySign", text: approx), at: 0)
            out += mid
            out += a.outerPost
            return src(out, "shared")
        }
        let collapseOuter = jsIntlSameParts(a.outerPre, b.outerPre) && jsIntlSameParts(a.outerPost, b.outerPost)
        var collapseMiddle = collapseOuter && jsIntlSameParts(a.midPre, b.midPre) && jsIntlSameParts(a.midPost, b.midPost)
        if collapseMiddle && jsIntlPartsCodePoints(a.midPre + a.midPost) <= 1 { collapseMiddle = false }
        let collapseInner = false
        let repeatInner = !collapseInner && jsIntlPartsCodePoints(a.innerPre + a.innerPost) > 0
        let repeatMiddle = !collapseMiddle && jsIntlPartsCodePoints(a.midPre + a.midPost) > 0
        let repeatOuter = !collapseOuter && jsIntlPartsCodePoints(a.outerPre + a.outerPost) > 0
        var sep: [UInt16] = [0x2013]
        let pieces = jsIntlPatternPieces(L.rangePattern)
        for piece in pieces { if case .literal(let t) = piece { sep = t } }
        if repeatInner || repeatMiddle || repeatOuter {
            if let f = sep.first, !jsIntlIsSpace(f) { sep.insert(0x20, at: 0) }
            if let l = sep.last, !jsIntlIsSpace(l) { sep.append(0x20) }
        }
        var out: [JSIntlPart] = []
        if collapseOuter { out += src(a.outerPre, "shared") }
        if collapseMiddle { out += src(a.midPre, "shared") }
        var first: [JSIntlPart] = []
        if !collapseOuter { first += a.outerPre }
        if !collapseMiddle { first += a.midPre }
        first += a.innerPre + a.body + a.innerPost
        if !collapseMiddle { first += a.midPost }
        if !collapseOuter { first += a.outerPost }
        out += src(first, "startRange")
        out.append(JSIntlPart(type: "literal", text: sep, source: "shared"))
        var second: [JSIntlPart] = []
        if !collapseOuter { second += b.outerPre }
        if !collapseMiddle { second += b.midPre }
        second += b.innerPre + b.body + b.innerPost
        if !collapseMiddle { second += b.midPost }
        if !collapseOuter { second += b.outerPost }
        out += src(second, "endRange")
        if collapseMiddle { out += src(a.midPost, "shared") }
        if collapseOuter { out += src(a.outerPost, "shared") }
        return out
    }
}

// MARK: ToIntlMathematicalValue

extension JSRealm {
    func intlMathValue(_ arg: JSValue) throws(JSThrow) -> JSIntlValue {
        var v = JSIntlValue()
        if arg.isNumber { return jsIntlValueOfDouble(arg.numberValue) }
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        let prim = try toPrimitive(arg, hint: .number)
        _ = heap.root(prim)
        if prim.isBigInt {
            let b = heap.bigintValue(prim)
            v.dec = JSIntlDecimal(asciiDigits: jsBNMagToDigits(b.mag, radix: 10))
            v.negative = b.negative
            return v
        }
        if prim.isString {
            let u = heap.stringUnits(prim)
            if let r = jsIntlParseDecimalString(u) { return r }
            // Non-decimal integer literals (0x, 0o, 0b): exact via BigInt.
            if let b = try stringToBigInt(prim), b.isBigInt {
                let bv = heap.bigintValue(b)
                v.dec = JSIntlDecimal(asciiDigits: jsBNMagToDigits(bv.mag, radix: 10))
                return v
            }
            v.nan = true
            return v
        }
        return jsIntlValueOfDouble(try toNumber(prim))
    }
}

func jsIntlValueOfDouble(_ x: Double) -> JSIntlValue {
    var v = JSIntlValue()
    if x.isNaN { v.nan = true; return v }
    v.negative = x < 0 || (x == 0 && x.sign == .minus)
    if x.isInfinite { v.infinite = true; return v }
    v.dec = JSIntlDecimal(double: x.magnitude)
    return v
}

/// StrDecimalLiteral with whitespace trimmed (exact digits); nil when it
/// is not one (the caller tries the non-decimal forms, then NaN).
func jsIntlParseDecimalString(_ s: [UInt16]) -> JSIntlValue? {
    var lo = 0, hi = s.count
    while lo < hi && jsIsStrWhiteSpace(UInt32(s[lo])) { lo += 1 }
    while hi > lo && jsIsStrWhiteSpace(UInt32(s[hi - 1])) { hi -= 1 }
    var v = JSIntlValue()
    if lo == hi { return v }
    var i = lo
    if s[i] == 0x2D { v.negative = true; i += 1 } else if s[i] == 0x2B { i += 1 }
    let inf: [UInt16] = Array("Infinity".utf16)
    if hi - i == inf.count && Array(s[i..<hi]) == inf { v.infinite = true; return v }
    var ascii: [UInt8] = []
    var pointAt = -1
    var any = false
    while i < hi && ((s[i] >= 0x30 && s[i] <= 0x39) || s[i] == 0x2E) {
        if s[i] == 0x2E {
            if pointAt >= 0 { return nil }
            pointAt = ascii.count
        } else { ascii.append(UInt8(s[i])); any = true }
        i += 1
    }
    if !any { return nil }
    var e = 0
    if i < hi && (s[i] == 0x65 || s[i] == 0x45) {
        i += 1
        var eneg = false
        if i < hi && (s[i] == 0x2D || s[i] == 0x2B) { eneg = s[i] == 0x2D; i += 1 }
        var anyE = false
        while i < hi && s[i] >= 0x30 && s[i] <= 0x39 {
            if e < 100_000_000 { e = e * 10 + Int(s[i] - 0x30) }
            anyE = true
            i += 1
        }
        if !anyE { return nil }
        if eneg { e = -e }
    }
    if i != hi { return nil }
    if ascii.count > 1 && ascii.first == 0x30 && pointAt != 1 && pointAt != 0 && (s[lo] == 0x30 || s[lo] == 0x2D || s[lo] == 0x2B) {
        // "0x.." never gets here; a leading-zero decimal ("007") is fine.
    }
    let intCount = pointAt < 0 ? ascii.count : pointAt
    var d = JSIntlDecimal(asciiDigits: ascii)
    if !d.isZero { d.shift(intCount - ascii.count + e) }
    if !d.isZero && (d.exp > 100_000 || d.exp < -100_000) {
        // Out of any representable range: as the Number would be.
        if d.exp > 0 { v.infinite = true } else { v.dec = JSIntlDecimal() }
        return v
    }
    v.dec = d
    return v
}

// MARK: InitializeNumberFormat

extension JSRealm {
    /// SetNumberFormatDigitOptions: defines the digit options on `res`
    /// (in resolvedOptions order, after the caller's earlier keys).
    func intlSetDigitOptions(_ opts: JSValue, _ res: JSValue, mnfdDefault: Int, mxfdDefault mxIn: Int, notation: String) throws(JSThrow) -> [(String, JSValue)] {
        let mnid = try intlGetNumber(opts, "minimumIntegerDigits", 1, 21) ?? 1
        let mnfdRaw = try getV(opts, heap.key("minimumFractionDigits"))
        _ = heap.root(mnfdRaw)
        let mxfdRaw = try getV(opts, heap.key("maximumFractionDigits"))
        _ = heap.root(mxfdRaw)
        let mnsdRaw = try getV(opts, heap.key("minimumSignificantDigits"))
        _ = heap.root(mnsdRaw)
        let mxsdRaw = try getV(opts, heap.key("maximumSignificantDigits"))
        _ = heap.root(mxsdRaw)
        let inc = try intlGetNumber(opts, "roundingIncrement", 1, 5000) ?? 1
        if ![1, 2, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 2500, 5000].contains(inc) {
            throw throwRangeError("roundingIncrement value is out of range.")
        }
        let mode = try intlGetString(opts, "roundingMode", JSIntlRounding.names) ?? "halfExpand"
        let priority = try intlGetString(opts, "roundingPriority", ["auto", "morePrecision", "lessPrecision"]) ?? "auto"
        let tzd = try intlGetString(opts, "trailingZeroDisplay", ["auto", "stripIfInteger"]) ?? "auto"
        var mxfdDefault = mxIn
        if inc != 1 { mxfdDefault = mnfdDefault }
        let hasSd = !mnsdRaw.isUndefined || !mxsdRaw.isUndefined
        let hasFd = !mnfdRaw.isUndefined || !mxfdRaw.isUndefined
        var needSd = true, needFd = true
        if priority == "auto" {
            needSd = hasSd
            if needSd || (!hasFd && notation == "compact") { needFd = false }
        }
        func dno(_ v: JSValue, _ name: String, _ lo: Int, _ hi: Int, _ fb: Int?) throws(JSThrow) -> Int? {
            if v.isUndefined { return fb }
            let d = try toNumber(v)
            if d.isNaN || d < Double(lo) || d > Double(hi) { throw throwRangeError(name + " value is out of range.") }
            return Int(jsFloor(d))
        }
        var mnsd: Int? = nil, mxsd: Int? = nil, mnfd: Int? = nil, mxfd: Int? = nil
        if needSd {
            if hasSd {
                mnsd = try dno(mnsdRaw, "minimumSignificantDigits", 1, 21, 1)
                mxsd = try dno(mxsdRaw, "maximumSignificantDigits", mnsd!, 21, 21)
            } else { mnsd = 1; mxsd = 21 }
        }
        if needFd {
            if hasFd {
                mnfd = try dno(mnfdRaw, "minimumFractionDigits", 0, 100, nil)
                mxfd = try dno(mxfdRaw, "maximumFractionDigits", 0, 100, nil)
                if mnfd == nil { mnfd = min(mnfdDefault, mxfd!) }
                else if mxfd == nil { mxfd = max(mxfdDefault, mnfd!) }
                else if mnfd! > mxfd! { throw throwRangeError("maximumFractionDigits value is out of range.") }
            } else { mnfd = mnfdDefault; mxfd = mxfdDefault }
        }
        var computedPriority = priority
        var roundingType = "fractionDigits"
        if !needSd && !needFd {
            mnfd = 0; mxfd = 0; mnsd = 1; mxsd = 2
            roundingType = "morePrecision"
            computedPriority = "morePrecision"
        } else if priority == "auto" {
            roundingType = hasSd ? "significantDigits" : "fractionDigits"
        } else { roundingType = priority }
        if inc != 1 {
            if roundingType != "fractionDigits" { throw throwTypeError("roundingIncrement requires fraction digit rounding") }
            if mxfd != mnfd { throw throwRangeError("roundingIncrement requires maximumFractionDigits equal to minimumFractionDigits") }
        }
        var out: [(String, JSValue)] = [("minimumIntegerDigits", .int32(Int32(mnid)))]
        if let a = mnfd, let b = mxfd {
            out.append(("minimumFractionDigits", .int32(Int32(a))))
            out.append(("maximumFractionDigits", .int32(Int32(b))))
        }
        if let a = mnsd, let b = mxsd {
            out.append(("minimumSignificantDigits", .int32(Int32(a))))
            out.append(("maximumSignificantDigits", .int32(Int32(b))))
        }
        // Tail keys (after useGrouping/notation/... in resolvedOptions order).
        out.append(("|roundingIncrement", .int32(Int32(inc))))
        out.append(("|roundingMode", heap.newString(mode)))
        _ = heap.root(out.last!.1)
        out.append(("|roundingPriority", heap.newString(computedPriority)))
        _ = heap.root(out.last!.1)
        out.append(("|trailingZeroDisplay", heap.newString(tzd)))
        _ = heap.root(out.last!.1)
        return out
    }

    /// InitializeNumberFormat: the resolved options object.
    func intlNumberResolve(_ locales: JSValue, _ options: JSValue) throws(JSThrow) -> JSValue {
        let requested = try intlCanonicalizeLocales(locales)
        let opts = try intlOptions(options)
        let d0 = heap.rootDepth
        defer { heap.popRoots(to: d0) }
        _ = heap.root(opts)
        _ = try intlGetString(opts, "localeMatcher", ["lookup", "best fit"])
        let numbering = try intlGetString(opts, "numberingSystem", [])
        if let n = numbering, !jsLocIsType(n) { throw throwRangeError("Invalid numberingSystem : " + n) }
        let r = intlResolveLocale(requested, [
            JSIntlKeySpec(key: "nu", values: [nil] + jsIntlNumberingSystems, option: numbering.map { .some($0) } ?? nil),
        ], available: intlAvailable)
        let loc = r.locale
        let dataLoc = intlDataLocale(loc)
        var nu = (r.values["nu"] ?? nil) ?? ""
        if nu.isEmpty { nu = intlDefaultNumberingSystem(dataLoc) }
        // SetNumberFormatUnitOptions.
        let style = try intlGetString(opts, "style", ["decimal", "percent", "currency", "unit"]) ?? "decimal"
        var currency = try intlGetString(opts, "currency", [])
        if let c = currency {
            let u = Array(c.utf8)
            guard u.count == 3 && u.allSatisfy({ ($0 | 0x20) >= 0x61 && ($0 | 0x20) <= 0x7A }) else {
                throw throwRangeError("Invalid currency code : " + c)
            }
            currency = String(decoding: u.map { $0 >= 0x61 ? $0 - 32 : $0 }, as: UTF8.self)
        } else if style == "currency" { throw throwTypeError("Currency code is required with currency style.") }
        let currencyDisplay = try intlGetString(opts, "currencyDisplay", ["code", "symbol", "narrowSymbol", "name"]) ?? "symbol"
        let currencySign = try intlGetString(opts, "currencySign", ["standard", "accounting"]) ?? "standard"
        let unit = try intlGetString(opts, "unit", [])
        if let u = unit { if !jsIntlValidUnit(u) { throw throwRangeError("Invalid unit argument for Intl.NumberFormat() '" + u + "'") } }
        else if style == "unit" { throw throwTypeError("Unit is required with unit style.") }
        let unitDisplay = try intlGetString(opts, "unitDisplay", ["short", "narrow", "long"]) ?? "short"
        let notation = try intlGetString(opts, "notation", ["standard", "scientific", "engineering", "compact"]) ?? "standard"
        var mnfdDefault = 0, mxfdDefault = 3
        if style == "currency" && notation == "standard" {
            let c = jsIntlCurrencyDigits(currency ?? "USD", intlData)
            mnfdDefault = c; mxfdDefault = c
        } else if style == "percent" { mxfdDefault = 0 }
        let res = heap.newObject(proto: objectPrototype)
        _ = heap.root(res)
        let digitKeys = try intlSetDigitOptions(opts, res, mnfdDefault: mnfdDefault, mxfdDefault: mxfdDefault, notation: notation)
        let compactDisplay = try intlGetString(opts, "compactDisplay", ["short", "long"]) ?? "short"
        let defaultGrouping = notation == "compact" ? "min2" : "auto"
        let grouping = try intlGroupingOption(opts, defaultGrouping)
        _ = heap.root(grouping)
        let signDisplay = try intlGetString(opts, "signDisplay", ["auto", "never", "always", "exceptZero", "negative"]) ?? "auto"
        // Resolved options object, in the spec's order.
        intlDefine(res, "locale", loc)
        intlDefine(res, "numberingSystem", nu)
        intlDefine(res, "style", style)
        if style == "currency" {
            intlDefine(res, "currency", currency ?? "USD")
            intlDefine(res, "currencyDisplay", currencyDisplay)
            intlDefine(res, "currencySign", currencySign)
        }
        if style == "unit" {
            intlDefine(res, "unit", unit ?? "")
            intlDefine(res, "unitDisplay", unitDisplay)
        }
        for (k, v) in digitKeys where !k.hasPrefix("|") { intlDefine(res, k, v) }
        intlDefine(res, "useGrouping", grouping)
        intlDefine(res, "notation", notation)
        if notation == "compact" { intlDefine(res, "compactDisplay", compactDisplay) }
        intlDefine(res, "signDisplay", signDisplay)
        for (k, v) in digitKeys where k.hasPrefix("|") { intlDefine(res, String(k.dropFirst()), v) }
        return res
    }

    /// GetBooleanOrStringNumberFormatOption for useGrouping.
    func intlGroupingOption(_ opts: JSValue, _ fallback: String) throws(JSThrow) -> JSValue {
        let v = try getV(opts, heap.key("useGrouping"))
        if v.isUndefined { return heap.newString(fallback) }
        if v.isBool && v.boolValue { return heap.newString("always") }
        if !heap.toBoolean(v) { return .false }
        let s = heap.swiftString(try toStringValue(v))
        if s == "true" || s == "false" { return heap.newString(fallback) }
        if s == "min2" || s == "auto" || s == "always" { return heap.newString(s) }
        throw throwRangeError("Value " + s + " out of range for Intl.NumberFormat options property useGrouping")
    }

    /// The locale's default numbering system (CLDR defaultNumberingSystem).
    func intlDefaultNumberingSystem(_ dataLoc: String) -> String {
        guard let d = intlData, let v = d.localeValue(dataLoc, "numbers/defaultNumberingSystem") else { return "latn" }
        return jsIntlNumberingSystems.contains(where: { $0 == v }) ? v : "latn"
    }

    func intlNumberOptions(_ res: JSValue) -> JSIntlNumberOptions {
        JSIntlNumberOptions(resolved: res, heap: heap, dataLocale: intlDataLocale(heap.intlRawString(res, "locale", "en-US")))
    }

    func intlFormatNumeric(_ v: JSIntlValue, _ res: JSValue) -> [UInt16] {
        intlPartsText(intlNumberParts(v, intlNumberOptions(res)))
    }

    /// The text of x formatted with default options for the locale.
    func intlFormatValue(_ v: JSValue, _ res: JSValue) -> [UInt16] {
        let x: JSIntlValue
        if v.isBigInt {
            let b = heap.bigintValue(v)
            var y = JSIntlValue()
            y.dec = JSIntlDecimal(asciiDigits: jsBNMagToDigits(b.mag, radix: 10))
            y.negative = b.negative
            x = y
        } else { x = jsIntlValueOfDouble(v.numberValue) }
        return intlFormatNumeric(x, res)
    }

    /// Number.prototype.toLocaleString / BigInt.prototype.toLocaleString.
    func intlToLocaleNumber(_ v: JSValue, _ locales: JSValue, _ options: JSValue) throws(JSThrow) -> JSValue {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        var res: JSValue
        if locales.isUndefined && options.isUndefined {
            // The default formatter's options, resolved once per realm.
            res = intrinsic(.intlDefaultNumberFormat)
            if !res.isObject {
                res = try intlNumberResolve(locales, options)
                setIntrinsic(.intlDefaultNumberFormat, res)
            }
        } else { res = try intlNumberResolve(locales, options) }
        _ = heap.root(res)
        return heap.newString(utf16: intlFormatValue(v, res))
    }
}

func jsInstallIntlNumber(_ realm: JSRealm, _ intl: JSValue) {
    let heap = realm.heap
    let nfp = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(nfp)
    realm.intlDefineClass(intl, "NumberFormat", length: 0, proto: nfp) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let proto = try realm.intlProto(args)
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        _ = realm.heap.root(proto)
        let res = try realm.intlNumberResolve(args[0], args[1])
        let nf = realm.intlNew(proto: proto, kind: .numberFormat, resolved: res)
        return try realm.intlLegacyChain(args, nf, .intlNumberFormatConstructor)
    }
    let boundFormat = realm.registerNative("", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let nf = realm.heap.slot(args.callee, 0)
        let res = realm.heap.slot(nf, 1)
        let v = try realm.intlMathValue(args[0])
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        return realm.heap.newString(utf16: realm.intlFormatNumeric(v, res))
    }
    realm.defineGetter(nfp, "format") { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let (nf, _) = try realm.intlUnwrap(args.this, .numberFormat, .intlNumberFormatConstructor, "get Intl.NumberFormat.prototype.format")
        let cached = realm.heap.slot(nf, 2)
        if cached.isObject { return cached }
        let f = realm.nativeClosure(boundFormat, [nf])
        realm.heap.setSlot(nf, 2, f)
        return f
    }
    realm.defineMethod(nfp, "formatToParts", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try realm.intlThis(args.this, .numberFormat, "Intl.NumberFormat.prototype.formatToParts")
        let v = try realm.intlMathValue(args[0])
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        return realm.intlPartsArray(realm.intlNumberParts(v, realm.intlNumberOptions(res)))
    }
    func rangeParts(_ realm: JSRealm, _ args: JSArgs, _ name: String) throws(JSThrow) -> [JSIntlPart] {
        let res = try realm.intlThis(args.this, .numberFormat, "Intl.NumberFormat.prototype." + name)
        if args[0].isUndefined || args[1].isUndefined { throw realm.throwTypeError("start and end are required") }
        let a = try realm.intlMathValue(args[0])
        let b = try realm.intlMathValue(args[1])
        if a.nan || b.nan { throw realm.throwRangeError("Invalid range: NaN") }
        return realm.intlNumberRangeParts(a, b, realm.intlNumberOptions(res))
    }
    realm.defineMethod(nfp, "formatRange", length: 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        return realm.heap.newString(utf16: intlPartsText(try rangeParts(realm, args, "formatRange")))
    }
    realm.defineMethod(nfp, "formatRangeToParts", length: 2) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        return realm.intlPartsArray(try rangeParts(realm, args, "formatRangeToParts"))
    }
    realm.defineMethod(nfp, "resolvedOptions", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let (_, res) = try realm.intlUnwrap(args.this, .numberFormat, .intlNumberFormatConstructor, "Intl.NumberFormat.prototype.resolvedOptions")
        return realm.intlCopyOptions(res)
    }
    // Number / BigInt toLocaleString.
    let np = realm.intrinsic(.numberPrototype)
    realm.defineMethod(np, "toLocaleString", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let x = try realm.thisNumber(args.this)
        return try realm.intlToLocaleNumber(x, args[0], args[1])
    }
    let bp = realm.intrinsic(.bigintPrototype)
    realm.defineMethod(bp, "toLocaleString", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let b = try realm.thisBigInt(args.this)
        return try realm.intlToLocaleNumber(b, args[0], args[1])
    }
    jsInstallIntlPluralRules(realm, intl)
}
