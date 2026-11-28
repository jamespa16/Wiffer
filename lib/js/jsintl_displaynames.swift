// Intl.DisplayNames (ECMA-402 §12; T12 Intl part 2b) with CLDR names:
// "languages/<id>", "territories/<R>", "scripts/<Scrp>" (with "-alt-short"
// variants), "currencies/<C>/displayName" (short / narrow: the symbols),
// "localeDisplayNames/types/calendar/<cldr name>" and
// "dates/fields/<field>[-short|-narrow]/displayName". Language names
// compose like ICU's LocaleDisplayNames: the longest "dialect" name
// (language-script-region, language-region, language-script) and the
// remaining subtags in parentheses (localeDisplayNames/localeDisplayPattern).

let jsIntlDateTimeFields = ["era", "year", "quarter", "month", "weekOfYear", "weekday", "day", "dayPeriod", "hour",
                            "minute", "second", "timeZoneName"]

/// BCP 47 calendar id -> CLDR's calendar type name.
func jsIntlCLDRCalendarName(_ c: String) -> String {
    switch c {
    case "gregory": return "gregorian"
    case "ethioaa": return "ethiopic-amete-alem"
    case "islamicc": return "islamic-civil"
    default: return c
    }
}

extension JSRealm {
    /// The name of a language id (canonical), or nil.
    func intlLanguageDisplayName(_ code: String, _ loc: String, style: String, dialect: Bool) -> String? {
        guard let d = intlData, let id = JSLocaleID.parse(code) else { return nil }
        func name(_ k: String) -> String? {
            if style != "long", let v = d.localeValue(loc, "localeDisplayNames/languages/" + k + "-alt-short") { return v }
            return d.localeValue(loc, "localeDisplayNames/languages/" + k)
        }
        var lang: String? = nil
        var usedScript = false, usedRegion = false
        if dialect {
            let l = id.language
            if !id.script.isEmpty && !id.region.isEmpty, let v = name(l + "-" + id.script + "-" + id.region) {
                lang = v; usedScript = true; usedRegion = true
            } else if !id.region.isEmpty, let v = name(l + "-" + id.region) {
                lang = v; usedRegion = true
            } else if !id.script.isEmpty, let v = name(l + "-" + id.script) {
                lang = v; usedScript = true
            }
        }
        if lang == nil { lang = name(id.language) }
        guard let base = lang else { return nil }
        var extras: [String] = []
        if !id.script.isEmpty && !usedScript {
            guard let s = d.localeValue(loc, "localeDisplayNames/scripts/" + id.script) else { return nil }
            extras.append(s)
        }
        if !id.region.isEmpty && !usedRegion {
            guard let r = (style != "long" ? d.localeValue(loc, "localeDisplayNames/territories/" + id.region + "-alt-short") : nil)
                    ?? d.localeValue(loc, "localeDisplayNames/territories/" + id.region) else { return nil }
            extras.append(r)
        }
        for v in id.variants { extras.append(jsLocUpper(v)) }
        if extras.isEmpty { return base }
        let sep = d.localeValue(loc, "localeDisplayNames/localeDisplayPattern/localeSeparator") ?? "{0}, {1}"
        var tail = extras[0]
        for e in extras.dropFirst() { tail = sep.replacingPlain("{0}", tail).replacingPlain("{1}", e) }
        let pat = d.localeValue(loc, "localeDisplayNames/localeDisplayPattern/localePattern") ?? "{0} ({1})"
        return pat.replacingPlain("{0}", base).replacingPlain("{1}", tail)
    }

    func intlDisplayNameOf(_ res: JSValue, _ codeArg: String) throws(JSThrow) -> String? {
        let type = heap.intlRawString(res, "type")
        let style = heap.intlRawString(res, "style")
        let loc = intlDataLocale(heap.intlRawString(res, "locale", "en"))
        let d = intlData
        let b = Array(codeArg.utf8)
        func invalid() -> JSThrow { throwRangeError("invalid code for Intl.DisplayNames.prototype.of: " + codeArg) }
        switch type {
        case "language":
            // A unicode_language_id: no extensions, no "root", no "_".
            guard let id = JSLocaleID.parse(codeArg), !id.hasU, !id.hasT, id.others.isEmpty, id.privateUse.isEmpty,
                  !b.contains(0x5F), b.count >= 2, jsLocAlpha(b[0]) || id.language == "und" else { throw invalid() }
            if jsLocLower(codeArg) == "root" || (b.count >= 4 && jsLocLower(String(decoding: b[0..<4], as: UTF8.self)) == "root") {
                throw invalid()
            }
            let canon = id.canonicalized(d).string
            let found = intlLanguageDisplayName(canon, loc, style: style, dialect: heap.intlRawString(res, "languageDisplay") != "standard")
            return found ?? (heap.intlRawString(res, "fallback") == "code" ? canon : nil)
        case "region":
            guard jsLocIsRegion(b) else { throw invalid() }
            let r = jsLocUpper(codeArg)
            var v: String? = nil
            if style != "long" { v = d?.localeValue(loc, "localeDisplayNames/territories/" + r + "-alt-short") }
            if v == nil { v = d?.localeValue(loc, "localeDisplayNames/territories/" + r) }
            return v ?? (heap.intlRawString(res, "fallback") == "code" ? r : nil)
        case "script":
            guard jsLocIsScript(b) else { throw invalid() }
            let s = jsLocTitle(codeArg)
            var v: String? = nil
            if style != "long" { v = d?.localeValue(loc, "localeDisplayNames/scripts/" + s + "-alt-short") }
            if v == nil { v = d?.localeValue(loc, "localeDisplayNames/scripts/" + s) }
            return v ?? (heap.intlRawString(res, "fallback") == "code" ? s : nil)
        case "currency":
            guard b.count == 3, b.allSatisfy(jsLocAlpha) else { throw invalid() }
            let c = jsLocUpper(codeArg)
            let supported = jsIntlCurrencies(d).contains(c)
            var v: String? = nil
            if supported {
                switch style {
                case "short": v = d?.localeValue(loc, "numbers/currencies/" + c + "/symbol")
                case "narrow": v = d?.localeValue(loc, "numbers/currencies/" + c + "/symbol-alt-narrow") ?? d?.localeValue(loc, "numbers/currencies/" + c + "/symbol")
                default: v = d?.localeValue(loc, "numbers/currencies/" + c + "/displayName")
                }
                if v == nil && d == nil { v = style == "long" ? jsIntlBuiltinCurrencyName(c, false) : jsIntlCurrencySymbol(c, narrow: style == "narrow") }
                if v == nil { v = c }
            }
            return v ?? (heap.intlRawString(res, "fallback") == "code" ? c : nil)
        case "calendar":
            // The `type` production, without the "_" backwards-compatible syntax.
            guard jsLocIsType(codeArg), !b.contains(0x5F) else { throw invalid() }
            var c = jsLocLower(codeArg)
            if let r = d?.list("UVAL").lookup("ca:" + c) { c = r }
            let key = jsIntlCLDRCalendarName(c)
            var v = d?.localeValue(loc, "localeDisplayNames/types/calendar/" + key)
            if v == nil && d == nil && c == "gregory" { v = "Gregorian Calendar" }
            return v ?? (heap.intlRawString(res, "fallback") == "code" ? c : nil)
        default: // dateTimeField
            guard jsIntlDateTimeFields.contains(codeArg) else { throw invalid() }
            var f = codeArg
            switch codeArg {
            case "weekOfYear": f = "week"
            case "dayPeriod": f = "dayperiod"
            case "timeZoneName": f = "zone"
            default: break
            }
            var v: String? = nil
            if style != "long" { v = d?.localeValue(loc, "dates/fields/" + f + "-" + style + "/displayName") }
            if v == nil { v = d?.localeValue(loc, "dates/fields/" + f + "/displayName") }
            if v == nil && d == nil {
                let en = ["era": "era", "year": "year", "quarter": "quarter", "month": "month", "weekOfYear": "week",
                          "weekday": "day of the week", "day": "day", "dayPeriod": "AM/PM", "hour": "hour",
                          "minute": "minute", "second": "second", "timeZoneName": "time zone"]
                v = en[codeArg]
            }
            return v ?? (heap.intlRawString(res, "fallback") == "code" ? codeArg : nil)
        }
    }
}

func jsInstallIntlDisplayNames(_ realm: JSRealm, _ intl: JSValue) {
    let heap = realm.heap
    let dnp = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(dnp)
    realm.intlDefineClass(intl, "DisplayNames", length: 2, proto: dnp) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.throwTypeError("Constructor Intl.DisplayNames requires 'new'") }
        let proto = try realm.intlProto(args)
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        _ = realm.heap.root(proto)
        let requested = try realm.intlCanonicalizeLocales(args[0])
        if args[1].isUndefined { throw realm.throwTypeError("Intl.DisplayNames requires an options object") }
        let opts = try realm.intlGetOptionsObject(args[1])
        _ = realm.heap.root(opts)
        _ = try realm.intlGetString(opts, "localeMatcher", ["lookup", "best fit"])
        let r = realm.intlResolveLocale(requested, [], available: realm.intlAvailable)
        let style = try realm.intlGetString(opts, "style", ["narrow", "short", "long"]) ?? "long"
        guard let type = try realm.intlGetString(opts, "type", ["language", "region", "script", "currency", "calendar", "dateTimeField"]) else {
            throw realm.throwTypeError("Intl.DisplayNames requires a type option")
        }
        let fallback = try realm.intlGetString(opts, "fallback", ["code", "none"]) ?? "code"
        let languageDisplay = try realm.intlGetString(opts, "languageDisplay", ["dialect", "standard"]) ?? "dialect"
        let res = realm.heap.newObject(proto: realm.objectPrototype)
        _ = realm.heap.root(res)
        realm.intlDefine(res, "locale", r.locale)
        realm.intlDefine(res, "style", style)
        realm.intlDefine(res, "type", type)
        realm.intlDefine(res, "fallback", fallback)
        if type == "language" { realm.intlDefine(res, "languageDisplay", languageDisplay) }
        return realm.intlNew(proto: proto, kind: .displayNames, resolved: res)
    }
    realm.defineMethod(dnp, "of", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try realm.intlThis(args.this, .displayNames, "Intl.DisplayNames.prototype.of")
        let code = realm.heap.swiftString(try realm.toStringValue(args[0]))
        guard let s = try realm.intlDisplayNameOf(res, code) else { return .undefined }
        return realm.string(s)
    }
    realm.defineMethod(dnp, "resolvedOptions", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try realm.intlThis(args.this, .displayNames, "Intl.DisplayNames.prototype.resolvedOptions")
        return realm.intlCopyOptions(res)
    }
}
