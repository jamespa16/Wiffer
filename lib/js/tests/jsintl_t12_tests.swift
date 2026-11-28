// T12 Intl part 1: the Intl data file, IANA time zones, language tags,
// Intl.Locale. Scripts run plain and under gcEveryAllocation (with the data
// file, rootfs/share/intl.dat) and are 9J gc-stress fuzz seeds; a few run
// without the data file to check the fallbacks.

let jsIntlT12Cases: [(String, String)] = [
    // Canonicalization with CLDR aliases.
    ("Intl.getCanonicalLocales(['EN-us', 'iw', 'sh', 'ru-SU', 'und-Armn-SU', 'ja-latn-hepburn-heploc', 'art-lojban', 'cmn-Hans', 'mo']).join()",
     "en-US,he,sr-Latn,ru-RU,und-Armn-AM,ja-Latn-alalc97,jbo,zh-Hans,ro"),
    ("Intl.getCanonicalLocales(['und-u-ca-ethiopic-amete-alem', 'en-u-ca-islamicc-kn-true', 'und-u-tz-eire', 'und-NO-u-sd-no23', 'DE-T-M0-DIN-K0-QWERTZ', 'en-t-iw', 'it-u-nu-latn-ca-gregory']).join()",
     "und-u-ca-ethioaa,en-u-ca-islamic-civil-kn,und-u-tz-iedub,und-NO-u-sd-no50,de-t-k0-qwertz-m0-din,en-t-he,it-u-ca-gregory-nu-latn"),
    ("['en-t', 'en-u', 'de_DE', 'en-a-x-1', 'cmn-hans-cn-u-u', 'en-u-0a-x', 'no-bok', 'x-private', 'en-US-u-ca-gregory-u-nu-latn', 'en-latn-latn'].map(t => { try { Intl.getCanonicalLocales(t); return 'ok' } catch (e) { return e.name } }).join()",
     "RangeError,RangeError,RangeError,RangeError,RangeError,RangeError,RangeError,RangeError,RangeError,RangeError"),
    ("['en-x-u-foo', 'en-a-bar-u-baz-x-u-foo', 'hi-direct', 'aar-x-private'].map(t => Intl.getCanonicalLocales(t)[0]).join()",
     "en-x-u-foo,en-a-bar-u-baz-x-u-foo,hi-direct,aa-x-private"),
    // Intl.Locale.
    ("var l = new Intl.Locale('en-latn-us-u-ca-gregory-co-phonebk-hc-h12-kf-upper-kn-false-nu-latn'); [l.toString(), l.baseName, l.language, l.script, l.region, l.calendar, l.collation, l.hourCycle, l.caseFirst, l.numeric, l.numberingSystem].join()",
     "en-Latn-US-u-ca-gregory-co-phonebk-hc-h12-kf-upper-kn-false-nu-latn,en-Latn-US,en,Latn,US,gregory,phonebk,h12,upper,false,latn"),
    ("var l = new Intl.Locale('und-Armn-SU', {language: 'ru', calendar: 'islamicc', numeric: true, firstDayOfWeek: 0, variants: 'fonipa'}); [l.toString(), l.firstDayOfWeek, l.numeric, l.variants].join()",
     "ru-Armn-AM-fonipa-u-ca-islamic-civil-fw-sun-kn,sun,true,fonipa"),
    ("[new Intl.Locale('en').maximize(), new Intl.Locale('zh-TW').maximize(), new Intl.Locale('und-BD').maximize(), new Intl.Locale('en-Latn-US-u-nu-latn').minimize(), new Intl.Locale('zh-Hant-TW').minimize(), new Intl.Locale('sr-Cyrl-RS').minimize()].join()",
     "en-Latn-US,zh-Hant-TW,bn-Beng-BD,en-u-nu-latn,zh-TW,sr"),
    ("['x', {}, 'en-US-u'].map(v => { try { new Intl.Locale(v); return 'ok' } catch (e) { return e.name } }).concat([1, null].map(v => { try { new Intl.Locale(v); return 'ok' } catch (e) { return e.name } }), (() => { try { Intl.Locale('en'); return 'ok' } catch (e) { return e.name } })()).join()",
     "RangeError,RangeError,RangeError,TypeError,TypeError,TypeError"),
    ("var w = new Intl.Locale('en-US').getWeekInfo(); var a = new Intl.Locale('ar-AE').getWeekInfo(); [w.firstDay, w.weekend, a.firstDay, a.weekend, new Intl.Locale('en', {firstDayOfWeek: 'wed'}).getWeekInfo().firstDay].join('|')",
     "7|6,7|1|6,7|3"),
    ("[new Intl.Locale('en').getCalendars(), new Intl.Locale('th').getCalendars(), new Intl.Locale('fa-JP-u-rg-thzzzz').getCalendars(), new Intl.Locale('en-u-ca-roc').getCalendars()].join('|')",
     "gregory|buddhist,gregory|buddhist,gregory|roc"),
    ("[new Intl.Locale('en-US').getHourCycles(), new Intl.Locale('fr-CA').getHourCycles(), new Intl.Locale('de').getHourCycles(), new Intl.Locale('ar-SA').getNumberingSystems(), new Intl.Locale('und').getCollations(), new Intl.Locale('en-u-co').getCollations().length].join('|')",
     "h12|h23|h23|arab|emoji,eor|1"),
    ("[new Intl.Locale('ar').getTextInfo().direction, new Intl.Locale('he-IL').getTextInfo().direction, new Intl.Locale('en').getTextInfo().direction, String(new Intl.Locale('en-Zyyy').getTextInfo().direction), String(new Intl.Locale('en').getTimeZones()), new Intl.Locale('NZ' === 'NZ' ? 'en-NZ' : '').getTimeZones()].join('|')",
     "rtl|rtl|ltr|undefined|undefined|Pacific/Auckland,Pacific/Chatham"),
    ("[Intl.getCanonicalLocales(new Intl.Locale('jp', {calendar: 'gregory'}))[0], Intl.getCanonicalLocales([new Intl.Locale('fr-CA'), 'fr-ca'])].join('|')", "jp-u-ca-gregory|fr-CA"),
    // Negotiation and extension keys.
    ("[new Intl.DateTimeFormat('en-u-hc-h23', {hour: 'numeric'}).resolvedOptions().locale, new Intl.DateTimeFormat('en-u-hc-h23', {hour: 'numeric', hour12: true}).resolvedOptions().locale, new Intl.DateTimeFormat('en-u-hc-h23', {hour: 'numeric'}).resolvedOptions().hourCycle, new Intl.DateTimeFormat('de-u-ca-gregory').resolvedOptions().locale, new Intl.Collator('en-u-kn-co-emoji').resolvedOptions().locale, new Intl.Collator('en-u-kn').resolvedOptions().numeric, Intl.NumberFormat.supportedLocalesOf(['en-GB-u-nu-latn', 'de', 'en-x-y']).join()].join('|')",
     "en-u-hc-h23|en|h23|de-u-ca-gregory|en-u-co-emoji-kn|true|en-GB-u-nu-latn,de,en-x-y"),
    ("[Intl.supportedValuesOf('calendar'), Intl.supportedValuesOf('collation'), Intl.supportedValuesOf('timeZone').length > 400, Intl.supportedValuesOf('timeZone').includes('Etc/GMT+5'), Intl.supportedValuesOf('timeZone').includes('Asia/Calcutta'), Intl.supportedValuesOf('currency').includes('EUR')].join('|')",
     "gregory,iso8601|emoji,eor,phonebk,trad|true|true|false|true"),
    // Time zones: tzdata transitions, the POSIX footer, case and links.
    ("var f = (z, t) => new Intl.DateTimeFormat('en-US', {timeZone: z, timeStyle: 'long'}).format(t); [f('America/New_York', Date.UTC(2024, 6, 2, 15, 4)), f('america/new_york', Date.UTC(2024, 0, 2, 15, 4)), f('Europe/London', Date.UTC(2024, 6, 1, 12)), f('Asia/Kolkata', 0), f('Australia/Lord_Howe', Date.UTC(2100, 0, 1)), f('Etc/GMT+5', 0)].join('|')",
     "11:04:00 AM EDT|10:04:00 AM EST|1:00:00 PM GMT+1|5:30:00 AM GMT+5:30|11:00:00 AM GMT+11|7:00:00 PM GMT-5"),
    ("[new Intl.DateTimeFormat('en', {timeZone: 'ASIA/CALCUTTA'}).resolvedOptions().timeZone, new Intl.DateTimeFormat('en', {timeZone: 'etc/utc'}).resolvedOptions().timeZone, new Intl.DateTimeFormat('en', {timeZone: 'europe/kyiv', timeZoneName: 'long'}).format(0)].join('|')",
     "Asia/Calcutta|Etc/UTC|1/1/1970, Moscow Standard Time"),
    ("var z = new Temporal.ZonedDateTime(0n, 'Asia/Calcutta'); var k = new Temporal.ZonedDateTime(0n, 'asia/kolkata'); [z.timeZoneId, k.timeZoneId, z.equals(k), z.offset, new Temporal.ZonedDateTime(-3000000000000000000n, 'America/Vancouver').offset].join()",
     "Asia/Calcutta,Asia/Kolkata,true,+05:30,-08:12:28"),
    ("var z = Temporal.ZonedDateTime.from('2024-03-10T01:30[America/New_York]'); var n = z.getTimeZoneTransition('next'); var p = z.getTimeZoneTransition('previous'); var far = Temporal.ZonedDateTime.from('2300-06-01T00:00[America/New_York]'); [n.toString(), p.toString(), z.add({hours: 1}).toString(), far.offset, far.getTimeZoneTransition('next').toString()].join('|')",
     "2024-03-10T03:00:00-04:00[America/New_York]|2023-11-05T01:00:00-05:00[America/New_York]|2024-03-10T03:30:00-04:00[America/New_York]|-04:00|2300-11-04T01:00:00-05:00[America/New_York]"),
    ("['Mars/Phobos', 'Etc/GMT+15'].map(z => { try { new Temporal.ZonedDateTime(0n, z); return 'ok' } catch (e) { return e.name } }).join()", "RangeError,RangeError"),
]

/// Without the data file: structural canonicalization, UTC zones only.
let jsIntlT12NoDataCases: [(String, String)] = [
    ("Intl.getCanonicalLocales(['EN-us', 'iw', 'en-u-kn-true']).join()", "en-US,iw,en-u-kn"),
    ("[Intl.supportedValuesOf('timeZone').includes('UTC'), (() => { try { new Intl.DateTimeFormat('en', {timeZone: 'America/New_York'}); return 'ok' } catch (e) { return e.name } })(), new Intl.DateTimeFormat('en', {timeZone: 'etc/gmt-2'}).resolvedOptions().timeZone].join()",
     "true,RangeError,Etc/GMT-2"),
    ("[new Intl.Locale('en').maximize().toString(), new Intl.Locale('en-US').getWeekInfo().firstDay].join()", "en,7"),
]

func jsIntlT12Tests(_ t: Tests) {
    t.section("T12 Intl part 1 (data file, time zones, locales)")
    let rt = JSRuntime()
    rt.intlDataLoader = { hostReadFile("rootfs/share/intl.dat") }
    guard let data = rt.intlData else {
        t.check(false, "rootfs/share/intl.dat loads")
        return
    }
    t.check(data.versions.first == "cldr 49.0.0" && data.versions.count >= 2 && data.versions[1] == "tzdata 2026f",
            "data file versions: " + data.versions.joined(separator: ", "))
    for stress in [false, true] {
        for (src, want) in jsIntlT12Cases {
            let realm = rt.makeRealm()
            realm.heap.gcEveryAllocation = stress
            t.equal(realm.evaluateToString(src), want, (stress ? "[gc] " : "") + src)
        }
    }
    // Date's local zone by name.
    let realm = rt.makeRealm()
    t.check(realm.setLocalTimeZone("Europe/Berlin"), "setLocalTimeZone")
    t.check(!realm.setLocalTimeZone("Nowhere/Land"), "setLocalTimeZone unknown")
    t.equal(realm.evaluateToString("var d = new Date(Date.UTC(2024, 6, 1, 12)); [d.getHours(), d.getTimezoneOffset(), d.toString(), new Date(2024, 2, 31, 2, 30).getHours(), new Date(2024, 9, 27, 2, 30).getTime() - Date.UTC(2024, 9, 27, 0, 30), Temporal.Now.timeZoneId(), new Intl.DateTimeFormat().resolvedOptions().timeZone].join('|')"),
            "14|-120|Mon Jul 01 2024 14:00:00 GMT+0200 (Central European Summer Time)|3|0|Europe/Berlin|Europe/Berlin",
            "Date in a named local zone")
    // A corrupt or truncated file is ignored, never a trap.
    for bytes in [[UInt8](), Array("WJSI".utf8), Array(hostReadFile("rootfs/share/intl.dat")?.prefix(5000) ?? [])] {
        t.check(JSIntlData(bytes: bytes) == nil, "bad data file rejected (\(bytes.count) bytes)")
    }
    var bad = hostReadFile("rootfs/share/intl.dat") ?? []
    if bad.count > 4096 { for i in stride(from: 200, to: bad.count, by: 97) { bad[i] = UInt8(truncatingIfNeeded: i * 31) } }
    let brt = JSRuntime()
    brt.intlDataLoader = { bad }
    let br = brt.makeRealm()
    _ = br.evaluateToString("[Intl.getCanonicalLocales('sh-SU'), new Intl.Locale('und-Arab').maximize(), Intl.supportedValuesOf('timeZone').length, new Intl.DateTimeFormat('en', {timeZone: 'America/New_York', timeZoneName: 'long'}).format(0), new Temporal.ZonedDateTime(0n, 'Europe/Paris').getTimeZoneTransition('next')].join()")
    t.check(true, "scrambled data file: no trap")
    let nrt = JSRuntime()
    for (src, want) in jsIntlT12NoDataCases {
        t.equal(nrt.makeRealm().evaluateToString(src), want, "[no data] " + src)
    }
}
