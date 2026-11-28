// T12 Intl part 2a: Intl.DateTimeFormat from CLDR for the locale set,
// ranges, day periods, hour cycles, zone names, Temporal formatting and
// the gregory calendar. Scripts run plain and under gcEveryAllocation
// (with the data file) and are 9J gc-stress fuzz seeds; a few run without
// the data file (the built-in English table).

let jsIntlDTFCases: [(String, String)] = [
    ("var d = Date.UTC(2024, 6, 2, 15, 4, 5, 678); ['en-US','en-GB','de','fr','es','it','pt','pt-PT','nl','sv','pl','ru','uk','tr','ar','he','hi','ja','ko','zh','zh-Hant'].map(l => new Intl.DateTimeFormat(l, {dateStyle: 'medium', timeStyle: 'short', timeZone: 'UTC'}).format(d)).join('|')",
     "Jul 2, 2024, 3:04 PM|2 Jul 2024, 15:04|02.07.2024, 15:04|2 juil. 2024, 15:04|2 jul 2024, 15:04|2 lug 2024, 15:04|2 de jul. de 2024, 15:04|02/07/2024, 15:04|2 jul 2024, 15:04|2 juli 2024 15:04|2 lip 2024, 15:04|2 июл. 2024 г., 15:04|2 лип. 2024 р., 15:04|2 Tem 2024 15:04|02\u{200F}/07\u{200F}/2024، 3:04 م|2 ביולי 2024, 15:04|2 जुल॰ 2024, 3:04 pm|2024/07/02 15:04|2024. 7. 2. 오후 3:04|2024年7月2日 15:04|2024年7月2日 下午3:04"),
    ("var d = Date.UTC(2024, 6, 2, 15, 4); ['en','de','ja','ar-EG','en-AU'].map(l => new Intl.DateTimeFormat(l, {year: 'numeric', month: 'long', day: 'numeric', weekday: 'long', timeZone: 'UTC'}).format(d)).join('|')",
     "Tuesday, July 2, 2024|Dienstag, 2. Juli 2024|2024年7月2日火曜日|الثلاثاء، ٢ يوليو ٢٠٢٤|Tuesday, 2 July 2024"),
    ("[0, 6, 12, 15, 19, 23].map(h => new Intl.DateTimeFormat('en', {hour: 'numeric', dayPeriod: 'long', timeZone: 'UTC'}).format(Date.UTC(2024, 0, 1, h))).join('|')",
     "12 in the morning|6 in the morning|12 noon|3 in the afternoon|7 in the evening|11 at night"),
    ("new Intl.DateTimeFormat('en', {minute: 'numeric', second: 'numeric', fractionalSecondDigits: 2, timeZone: 'UTC'}).formatToParts(Date.UTC(2024, 0, 1, 0, 4, 5, 678)).map(p => p.type + ':' + p.value).join()",
     "minute:04,literal::,second:05,literal:.,fractionalSecond:67"),
    ("new Intl.DateTimeFormat('en', {year: 'numeric', month: 'short', day: 'numeric', timeZone: 'UTC'}).formatRangeToParts(Date.UTC(2024, 0, 3), Date.UTC(2024, 0, 5)).map(p => p.source[0] + ':' + p.value).join('|')",
     "s:Jan|s: |s:3|s:\u{2009}\u{2013}\u{2009}|e:5|s:, |s:2024"),
    ("[new Intl.DateTimeFormat('en', {hour: 'numeric', minute: 'numeric', timeZone: 'UTC'}).formatRange(Date.UTC(2024, 0, 3, 10), Date.UTC(2024, 0, 3, 11, 30)), new Intl.DateTimeFormat('de', {dateStyle: 'long', timeZone: 'UTC'}).formatRange(Date.UTC(2024, 0, 3), Date.UTC(2024, 2, 5))].join('|')",
     "10:00\u{2009}\u{2013}\u{2009}11:30 AM|3. Januar\u{2009}\u{2013}\u{2009}5. März 2024"),
    ("['h11','h12','h23','h24'].map(hc => new Intl.DateTimeFormat('en', {hour: 'numeric', minute: 'numeric', hourCycle: hc, timeZone: 'UTC'}).format(Date.UTC(2024, 0, 1, 0, 5))).join('|') + '|' + [new Intl.DateTimeFormat('ja', {hour: 'numeric', hour12: true}).resolvedOptions().hourCycle, new Intl.DateTimeFormat('de', {hour: 'numeric'}).resolvedOptions().hourCycle, new Intl.DateTimeFormat('en-u-hc-h23', {timeStyle: 'short', timeZone: 'UTC'}).format(0)].join('|')",
     "0:05 AM|12:05 AM|00:05|24:05|h11|h23|00:00"),
    ("['short','long','shortOffset','longOffset','shortGeneric','longGeneric'].map(k => new Intl.DateTimeFormat('en-US', {timeZoneName: k, timeZone: 'America/Los_Angeles'}).format(Date.UTC(2024, 6, 2, 15))).join('|') + '|' + ['de','fr','ja'].map(l => new Intl.DateTimeFormat(l, {timeZoneName: 'long', timeZone: 'Europe/Paris', hour: 'numeric'}).format(Date.UTC(2024, 6, 2, 15))).join('|')",
     "7/2/2024, PDT|7/2/2024, Pacific Daylight Time|7/2/2024, GMT-7|7/2/2024, GMT-07:00|7/2/2024, PT|7/2/2024, Pacific Time|17 Uhr Mitteleuropäische Sommerzeit|17 heure d’été d’Europe centrale|17時 中央ヨーロッパ夏時間"),
    ("new Intl.DateTimeFormat('en', {era: 'short', year: 'numeric', timeZone: 'UTC'}).format(Date.UTC(-100, 5, 1))", "101 BC"),
    ("[new Temporal.PlainDate(2024, 12, 26).toLocaleString('en'), new Temporal.PlainTime(14, 5).toLocaleString('en'), new Temporal.PlainDateTime(2024, 12, 26, 9, 30).toLocaleString('de'), new Temporal.PlainYearMonth(2024, 12, 'gregory').toLocaleString('en'), new Temporal.PlainMonthDay(12, 26, 'gregory').toLocaleString('fr'), new Temporal.ZonedDateTime(0n, 'Asia/Tokyo').toLocaleString('ja'), Temporal.Instant.from('2024-01-01T00:00Z').toLocaleString('en', {timeZone: 'UTC'})].join('|')",
     "12/26/2024|2:05:00 PM|26.12.2024, 09:30:00|12/2024|26/12|1970/1/1 9:00:00 JST|1/1/2024, 12:00:00 AM"),
    ("[new Temporal.PlainDate(275760, 9, 13).toLocaleString('en', {dateStyle: 'full'}), new Intl.DateTimeFormat('en', {dateStyle: 'short'}).format(new Temporal.PlainDate(-271821, 4, 19))].join('|')",
     "Saturday, September 13, 275760|4/19/22"),
    ("[() => new Intl.DateTimeFormat('en').format(new Temporal.ZonedDateTime(0n, 'UTC')), () => new Intl.DateTimeFormat('en', {hour: 'numeric'}).format(new Temporal.PlainDate(2024, 1, 1)), () => new Intl.DateTimeFormat('en').format(new Temporal.PlainYearMonth(2024, 1)), () => new Intl.DateTimeFormat('en').formatRange(new Temporal.PlainDate(2024, 1, 1), 0), () => new Temporal.ZonedDateTime(0n, 'UTC').toLocaleString('en', {timeZone: 'UTC'})].map(f => { try { f(); return 'ok' } catch (e) { return e.name } }).join()",
     "TypeError,TypeError,RangeError,TypeError,TypeError"),
    ("var g = Temporal.PlainDate.from({calendar: 'gregory', era: 'bce', eraYear: 44, month: 3, day: 15}); [g.year, g.era, g.eraYear, g.toString(), g.weekOfYear, g.with({eraYear: 10, era: 'ce'}).year, g.add({years: 50}).era].join()",
     "-43,bce,44,-000043-03-15[u-ca=gregory],,10,ce"),
    ("[() => Temporal.PlainDate.from({calendar: 'gregory', era: 'ce', month: 1, day: 1}), () => Temporal.PlainDate.from({calendar: 'gregory', era: 'xx', eraYear: 1, month: 1, day: 1}), () => Temporal.PlainDate.from({calendar: 'gregory', year: 5, era: 'ce', eraYear: 6, month: 1, day: 1}), () => Temporal.PlainMonthDay.from({calendar: 'gregory', month: 1, day: 1})].map(f => { try { f(); return 'ok' } catch (e) { return e.name } }).join()",
     "TypeError,RangeError,RangeError,TypeError"),
    ("var d = Date.UTC(2024, 6, 2, 15, 4); ['ar-EG', 'en-US-u-nu-latn', 'hi'].map(l => new Intl.DateTimeFormat(l, {timeZone: 'UTC'}).resolvedOptions().numberingSystem + ':' + new Intl.DateTimeFormat(l, {timeZone: 'UTC'}).format(d)).join('|')",
     "arab:٢\u{200F}/٧\u{200F}/٢٠٢٤|latn:7/2/2024|latn:2/7/2024"),
    ("var o = Intl.DateTimeFormat.call(Object.create(Intl.DateTimeFormat.prototype), 'de'); [Intl.DateTimeFormat.prototype.resolvedOptions.call(o).locale, Object.getOwnPropertySymbols(o)[0].description, Intl.DateTimeFormat.supportedLocalesOf(['de-AT', 'xx', 'zh-TW', 'en-AU']).join()].join('|')",
     "de|IntlLegacyConstructedSymbol|de-AT,zh-TW,en-AU"),
    ("new Date(0).toLocaleDateString('he', {timeZone: 'UTC', dateStyle: 'full'}) + '|' + new Date(0).toLocaleTimeString('ru', {timeZone: 'UTC'})",
     "יום חמישי, 1 בינואר 1970|00:00:00"),
    // Merge of parts 2a/2b: the shared numbering-system list and digits, the
    // full locale set (en-IN), and supportedValuesOf agreeing with the services.
    ("var o = {timeZone: 'UTC', year: 'numeric'}; [new Intl.DateTimeFormat('en-u-nu-deva', o).format(0), new Intl.DateTimeFormat('en', Object.assign({numberingSystem: 'thai'}, o)).resolvedOptions().numberingSystem, Intl.DateTimeFormat.supportedLocalesOf(['en-IN']).join(), new Intl.DateTimeFormat('en-IN').resolvedOptions().locale, Intl.supportedValuesOf('numberingSystem').every(n => new Intl.DateTimeFormat('en', {numberingSystem: n}).resolvedOptions().numberingSystem === n && new Intl.NumberFormat('en', {numberingSystem: n}).resolvedOptions().numberingSystem === n), Intl.supportedValuesOf('calendar').every(c => new Intl.DateTimeFormat('en', {calendar: c}).resolvedOptions().calendar === c)].join('|')",
     "१९७०|thai|en-IN|en-IN|true|true"),
    ("var o = {timeZone: 'UTC', second: 'numeric', fractionalSecondDigits: 3}; [new Intl.DateTimeFormat('en', o).format(6789), new Intl.DateTimeFormat('en-u-nu-arab', o).format(6789), new Intl.NumberFormat('en-u-nu-arab').format(1.5), new Temporal.Duration(1, 0, 0, 0, 2).toLocaleString('en'), Temporal.Duration.from('PT1M').toLocaleString('de', {style: 'long'})].join('|')",
     "6.789|٦٫٧٨٩|١٫٥|1 yr, 2 hr|1 Minute"),
]

/// Without the data file: the built-in English table.
let jsIntlDTFNoDataCases: [(String, String)] = [
    ("new Intl.DateTimeFormat('en', {dateStyle: 'full', timeStyle: 'long', timeZone: 'UTC'}).format(0)", "Thursday, January 1, 1970 at 12:00:00 AM UTC"),
    ("[new Intl.DateTimeFormat('de').resolvedOptions().locale, new Intl.DateTimeFormat('en', {hour: 'numeric', dayPeriod: 'short', timeZone: 'UTC'}).format(Date.UTC(2024, 0, 1, 15)), new Intl.DateTimeFormat('en', {timeZone: 'UTC'}).formatRange(0, 86400000)].join('|')",
     "en-US|3 in the afternoon|1/1/1970\u{2009}\u{2013}\u{2009}1/2/1970"),
]

func jsIntlDTFTests(_ t: Tests) {
    t.section("T12 Intl part 2a (DateTimeFormat, Temporal formatting)")
    let rt = JSRuntime()
    rt.intlDataLoader = { hostReadFile("rootfs/share/intl.dat") }
    for stress in [false, true] {
        for (src, want) in jsIntlDTFCases {
            let realm = rt.makeRealm()
            realm.heap.gcEveryAllocation = stress
            t.equal(realm.evaluateToString(src), want, (stress ? "[gc] " : "") + src)
        }
    }
    let nrt = JSRuntime()
    for (src, want) in jsIntlDTFNoDataCases {
        t.equal(nrt.makeRealm().evaluateToString(src), want, "[no data] " + src)
    }
}
