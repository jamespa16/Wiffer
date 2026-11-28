// String.prototype.toLocaleLowerCase / toLocaleUpperCase (ECMA-402 §20.1;
// T12 Intl part 2b): TransformCase with the language-sensitive mappings of
// SpecialCasing.txt for Turkish and Azeri (dotted / dotless i) and
// Lithuanian (combining dot above). Other locales use the default case
// mapping. The locales argument is validated (CanonicalizeLocaleList).

/// Soft_Dotted (Unicode 17.0 PropList.txt).
func jsIntlSoftDotted(_ c: UInt32) -> Bool {
    switch c {
    case 0x69, 0x6A, 0x12F, 0x249, 0x268, 0x29D, 0x2B2, 0x3F3, 0x456, 0x458, 0x1D62, 0x1D96, 0x1DA4, 0x1DA8,
         0x1E2D, 0x1ECB, 0x2071, 0x2148, 0x2149, 0x2C7C, 0x1DF1A, 0x1E04C, 0x1E04D, 0x1E068: return true
    default:
        if c >= 0x1D422 && c <= 0x1D693 {
            let pairs: [UInt32] = [0x1D422, 0x1D456, 0x1D48A, 0x1D4BE, 0x1D4F2, 0x1D526, 0x1D55A, 0x1D58E, 0x1D5C2,
                                   0x1D5F6, 0x1D62A, 0x1D65E, 0x1D692]
            for p in pairs where c == p || c == p + 1 { return true }
        }
        return false
    }
}

/// Code points of UTF-16 (lone surrogates kept).
func jsIntlCodePoints(_ s: [UInt16]) -> [UInt32] {
    var out: [UInt32] = []
    out.reserveCapacity(s.count)
    var i = 0
    while i < s.count {
        let u = s[i]
        if u >= 0xD800 && u < 0xDC00 && i + 1 < s.count && s[i + 1] >= 0xDC00 && s[i + 1] < 0xE000 {
            out.append(0x10000 + ((UInt32(u) - 0xD800) << 10) + (UInt32(s[i + 1]) - 0xDC00))
            i += 2
        } else { out.append(UInt32(u)); i += 1 }
    }
    return out
}

func jsIntlUnitsOf(_ cps: [UInt32]) -> [UInt16] {
    var out: [UInt16] = []
    out.reserveCapacity(cps.count)
    for c in cps {
        if c >= 0x10000 {
            let v = c - 0x10000
            out.append(UInt16(0xD800 + (v >> 10)))
            out.append(UInt16(0xDC00 + (v & 0x3FF)))
        } else { out.append(UInt16(c)) }
    }
    return out
}

/// Language-sensitive case mapping (lang: "tr", "az", "lt", or other).
func jsIntlTransformCase(_ s: [UInt16], upper: Bool, lang: String) -> [UInt16] {
    if lang != "tr" && lang != "az" && lang != "lt" { return upper ? jsStringToUpper(s) : jsStringToLower(s) }
    let cps = jsIntlCodePoints(s)
    var out: [UInt32] = []
    out.reserveCapacity(cps.count)
    let n = cps.count
    func ccc(_ c: UInt32) -> UInt8 { jsCombiningClass(c) }
    // Before_Dot: followed by U+0307 with only non-0, non-230 marks between.
    func beforeDot(_ i: Int) -> Bool {
        var j = i + 1
        while j < n {
            if cps[j] == 0x307 { return true }
            let k = ccc(cps[j])
            if k == 0 || k == 230 { return false }
            j += 1
        }
        return false
    }
    // More_Above: followed by a class-230 mark with no class 0 / 230 between.
    func moreAbove(_ i: Int) -> Bool {
        var j = i + 1
        while j < n {
            let k = ccc(cps[j])
            if k == 230 { return true }
            if k == 0 { return false }
            j += 1
        }
        return false
    }
    // After_I / After_Soft_Dotted: the preceding base (no class 0 / 230 between).
    func after(_ i: Int, _ test: (UInt32) -> Bool) -> Bool {
        var j = i - 1
        while j >= 0 {
            if test(cps[j]) { return true }
            let k = ccc(cps[j])
            if k == 0 || k == 230 { return false }
            j -= 1
        }
        return false
    }
    for i in 0..<n {
        let c = cps[i]
        if lang == "lt" {
            if upper {
                if c == 0x307 && after(i, jsIntlSoftDotted) { continue }
                out.append(c)
            } else {
                switch c {
                case 0x49, 0x4A, 0x12E:
                    if moreAbove(i) { out.append(c == 0x49 ? 0x69 : (c == 0x4A ? 0x6A : 0x12F)); out.append(0x307) } else { out.append(c) }
                case 0xCC: out += [0x69, 0x307, 0x300]
                case 0xCD: out += [0x69, 0x307, 0x301]
                case 0x128: out += [0x69, 0x307, 0x303]
                default: out.append(c)
                }
            }
            continue
        }
        // tr / az
        if upper {
            out.append(c == 0x69 ? 0x130 : c)
        } else {
            switch c {
            case 0x130: out.append(0x69)
            case 0x307: if !after(i, { $0 == 0x49 }) { out.append(c) }
            case 0x49: out.append(beforeDot(i) ? 0x69 : 0x131)
            default: out.append(c)
            }
        }
    }
    let u = jsIntlUnitsOf(out)
    return upper ? jsStringToUpper(u) : jsStringToLower(u)
}

func jsInstallIntlCase(_ realm: JSRealm) {
    let sp = realm.intrinsic(.stringPrototype)
    func method(_ name: String, _ upper: Bool) {
        realm.defineMethod(sp, name, length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            if args.this.isNullish { throw realm.throwTypeError("String.prototype." + name + " called on null or undefined") }
            let d = realm.heap.rootDepth
            defer { realm.heap.popRoots(to: d) }
            let s = try realm.toStringValue(args.this)
            _ = realm.heap.root(s)
            let tags = try realm.intlCanonicalizeLocales(args[0])
            var lang = "en"
            if let first = tags.first, let id = JSLocaleID.parse(first) {
                let l = id.language
                if l == "tr" || l == "az" || l == "lt" { lang = l }
            }
            let u = realm.heap.stringUnits(s)
            let r = jsIntlTransformCase(u, upper: upper, lang: lang)
            if r.count > realm.limits.maxStringLength { throw realm.throwRangeError("Invalid string length") }
            if r == u { return s }
            return realm.heap.newString(utf16: r)
        }
    }
    method("toLocaleLowerCase", false)
    method("toLocaleUpperCase", true)
}
