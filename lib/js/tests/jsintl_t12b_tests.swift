// T12 Intl part 2b: NumberFormat, PluralRules, ListFormat,
// RelativeTimeFormat, DisplayNames, DurationFormat, Segmenter, Collator and
// the locale-sensitive String case mappings with the data file
// (rootfs/share/intl.dat). Scripts run plain and under gcEveryAllocation,
// and are 9J gc-stress fuzz seeds; UAX #29 and UCA spot checks, large
// inputs under the interrupt budget, a scrambled data file and the no-data
// fallbacks follow.

let jsIntlT12bCases: [(String, String)] = [
    ("[new Intl.NumberFormat('de').format(1234567.891), new Intl.NumberFormat('fr').format(1234567.891), new Intl.NumberFormat('en-IN').format(1234567.891), new Intl.NumberFormat('es').format(1234), new Intl.NumberFormat('ar').format(1234.5), new Intl.NumberFormat('en-u-nu-thai').format(42)].join('|')",
     "1.234.567,891|1 234 567,891|12,34,567.891|1234|1,234.5|๔๒"),
    ("[new Intl.NumberFormat('de', {style: 'currency', currency: 'EUR'}).format(-1234.5), new Intl.NumberFormat('en', {style: 'currency', currency: 'CHF'}).format(5), new Intl.NumberFormat('ja', {style: 'currency', currency: 'JPY'}).format(1234), new Intl.NumberFormat('en', {style: 'currency', currency: 'USD', currencySign: 'accounting'}).format(-3), new Intl.NumberFormat('en', {style: 'currency', currency: 'EUR', currencyDisplay: 'name'}).format(2)].join('|')",
     "-1.234,50 €|CHF 5.00|￥1,234|($3.00)|2.00 euros"),
    ("[new Intl.NumberFormat('en', {notation: 'compact'}).format(1234567), new Intl.NumberFormat('en', {notation: 'compact', compactDisplay: 'long'}).format(1234567), new Intl.NumberFormat('de', {notation: 'compact'}).format(1234567), new Intl.NumberFormat('ja', {notation: 'compact'}).format(123456789), new Intl.NumberFormat('en', {notation: 'scientific'}).format(123456), new Intl.NumberFormat('en', {notation: 'engineering'}).format(0.000123)].join('|')",
     "1.2M|1.2 million|1,2 Mio.|1.2億|1.235E5|123E-6"),
    ("[new Intl.NumberFormat('en', {maximumFractionDigits: 2, minimumFractionDigits: 2, roundingIncrement: 5}).format(1.234), new Intl.NumberFormat('en', {maximumSignificantDigits: 2, roundingMode: 'floor'}).format(-1.15), new Intl.NumberFormat('en', {roundingMode: 'halfEven', maximumFractionDigits: 0}).format(2.5), new Intl.NumberFormat('en', {minimumFractionDigits: 2, trailingZeroDisplay: 'stripIfInteger'}).format(3), new Intl.NumberFormat('en', {maximumSignificantDigits: 2, maximumFractionDigits: 2, roundingPriority: 'lessPrecision'}).format(1.234), new Intl.NumberFormat('en').format('1234567890123456789.25')].join('|')",
     "1.25|-1.2|2|3|1.2|1,234,567,890,123,456,789.25"),
    ("[new Intl.NumberFormat('en', {style: 'unit', unit: 'kilometer-per-hour', unitDisplay: 'long'}).format(50), new Intl.NumberFormat('de', {style: 'unit', unit: 'liter'}).format(1.5), new Intl.NumberFormat('en', {style: 'percent'}).format(0.256), new Intl.NumberFormat('de', {style: 'percent'}).format(0.256), new Intl.NumberFormat('en', {style: 'currency', currency: 'USD'}).formatRange(3, 5), new Intl.NumberFormat('en').formatRange(1, 1)].join('|')",
     "50 kilometers per hour|1,5 l|26%|26 %|$3.00 – $5.00|~1"),
    ("JSON.stringify(new Intl.NumberFormat('en', {style: 'currency', currency: 'USD', maximumFractionDigits: 0}).formatRangeToParts(3, 5))",
     "[{\"type\":\"currency\",\"value\":\"$\",\"source\":\"startRange\"},{\"type\":\"integer\",\"value\":\"3\",\"source\":\"startRange\"},{\"type\":\"literal\",\"value\":\" – \",\"source\":\"shared\"},{\"type\":\"currency\",\"value\":\"$\",\"source\":\"endRange\"},{\"type\":\"integer\",\"value\":\"5\",\"source\":\"endRange\"}]"),
    ("[new Intl.PluralRules('ar').resolvedOptions().pluralCategories, new Intl.PluralRules('ru').select(21), new Intl.PluralRules('ru').select(5), new Intl.PluralRules('en', {type: 'ordinal'}).select(22), new Intl.PluralRules('fr').select(1000000), new Intl.PluralRules('fr', {notation: 'compact'}).select(1000000), new Intl.PluralRules('en').selectRange(1, 2), new Intl.PluralRules('sl').resolvedOptions().pluralCategories, new Intl.PluralRules('pt-PT').select(0)].join('|')",
     "zero,one,two,few,many,other|one|many|two|many|many|other|one,two,few,other|other"),
    ("[new Intl.ListFormat('de').format(['a', 'b', 'c']), new Intl.ListFormat('es').format(['agua', 'hielo']), new Intl.ListFormat('es', {type: 'disjunction'}).format(['siete', 'ocho']), new Intl.ListFormat('ja', {type: 'disjunction'}).format(['a', 'b']), new Intl.ListFormat('en', {type: 'unit', style: 'narrow'}).format(['1', '2', '3'])].join('|')",
     "a, b und c|agua y hielo|siete u ocho|aまたはb|1 2 3"),
    ("[new Intl.RelativeTimeFormat('pl').format(5, 'day'), new Intl.RelativeTimeFormat('de', {numeric: 'auto'}).format(-1, 'day'), new Intl.RelativeTimeFormat('fr', {style: 'short'}).format(-3, 'hour'), new Intl.RelativeTimeFormat('ja').format(2, 'year'), new Intl.RelativeTimeFormat('en', {numeric: 'auto'}).format(0, 'second')].join('|')",
     "za 5 dni|gestern|il y a 3 h|2 年後|now"),
    ("[new Intl.DisplayNames('en', {type: 'language'}).of('de-AT'), new Intl.DisplayNames('de', {type: 'region'}).of('US'), new Intl.DisplayNames('fr', {type: 'script'}).of('Cyrl'), new Intl.DisplayNames('en', {type: 'currency'}).of('jpy'), new Intl.DisplayNames('en', {type: 'calendar'}).of('gregory'), new Intl.DisplayNames('ja', {type: 'dateTimeField'}).of('month'), String(new Intl.DisplayNames('en', {type: 'region', fallback: 'none'}).of('ZZ')), new Intl.DisplayNames('en', {type: 'language', languageDisplay: 'standard'}).of('en-GB')].join('|')",
     "Austrian German|Vereinigte Staaten|cyrillique|Japanese Yen|Gregorian Calendar|月|Unknown Region|English (United Kingdom)"),
    ("[new Intl.DurationFormat('en').format({hours: 1, minutes: 2, seconds: 3}), new Intl.DurationFormat('en', {style: 'long'}).format({days: 1, hours: 2}), new Intl.DurationFormat('en', {style: 'digital'}).format({hours: 1, minutes: 2, seconds: 3, milliseconds: 456}), new Intl.DurationFormat('de', {style: 'narrow'}).format({minutes: 5, seconds: 30}), new Intl.DurationFormat('fr').format('PT1H30M'), new Intl.DurationFormat('en', {style: 'digital', fractionalDigits: 2}).format({seconds: 1, milliseconds: 999})].join('|')",
     "1 hr, 2 min, 3 sec|1 day, 2 hours|1:02:03.456|5 Min., 30 Sek.|1 h et 30 min|0:00:01.99"),
    ("JSON.stringify(new Intl.DurationFormat('en', {style: 'digital'}).formatToParts({minutes: 1, seconds: 5}))",
     "[{\"type\":\"integer\",\"value\":\"0\",\"unit\":\"hour\"},{\"type\":\"literal\",\"value\":\":\"},{\"type\":\"integer\",\"value\":\"01\",\"unit\":\"minute\"},{\"type\":\"literal\",\"value\":\":\"},{\"type\":\"integer\",\"value\":\"05\",\"unit\":\"second\"}]"),
    ("[Array.from(new Intl.Segmenter('en', {granularity: 'word'}).segment('Hello, world! 3.14'), s => s.segment + (s.isWordLike ? '*' : '')).join('/'), Array.from(new Intl.Segmenter().segment('e\\u0301🇺🇸👨‍👩‍👧'), s => s.segment.length).join(), Array.from(new Intl.Segmenter('en', {granularity: 'sentence'}).segment('Mr. Smith left. He said: \"Hi!\" Then...'), s => s.segment).join('|')]",
     "Hello*/,/ /world*/!/ /3.14*,2,4,8,Mr. |Smith left. |He said: \"Hi!\" |Then..."),
    ("[new Intl.Segmenter('en', {granularity: 'word'}).segment('one two three').containing(5).segment, String(new Intl.Segmenter().segment('ab').containing(9)), [...new Intl.Segmenter('ja', {granularity: 'word'}).segment('日本語です')].length, Object.prototype.toString.call(new Intl.Segmenter().segment('x')[Symbol.iterator]())].join('|')",
     "two|undefined|5|[object Segmenter String Iterator]"),
    ("['Äpfel', 'Apfel', 'Bär', 'Affe'].sort(new Intl.Collator('de').compare).join() + '|' + ['Äpfel', 'Aeffchen', 'Affe'].sort(new Intl.Collator('de-u-co-phonebk').compare).join() + '|' + ['ö', 'z', 'å', 'ä', 'o'].sort(new Intl.Collator('sv').compare).join() + '|' + ['ñu', 'nube', 'oso'].sort(new Intl.Collator('es').compare).join() + '|' + ['a10', 'a2', 'a1'].sort(new Intl.Collator('en', {numeric: true}).compare).join() + '|' + ['b', 'A', 'a', 'B'].sort(new Intl.Collator('en', {caseFirst: 'upper'}).compare).join()",
     "Affe,Apfel,Äpfel,Bär|Aeffchen,Äpfel,Affe|o,z,å,ä,ö|nube,ñu,oso|a1,a2,a10|A,a,B,b"),
    ("[new Intl.Collator('en', {sensitivity: 'base'}).compare('a', 'Á'), new Intl.Collator('en', {sensitivity: 'accent'}).compare('a', 'á'), new Intl.Collator('en', {ignorePunctuation: true}).compare('a-b', 'ab'), 'résumé'.localeCompare('resume'), 'a'.localeCompare('B'), new Intl.Collator('th').resolvedOptions().ignorePunctuation, ['я', 'a', 'а', 'b'].sort(new Intl.Collator('ru').compare).join(), new Intl.Locale('es').getCollations().join()].join('|')",
     "0|-1|0|1|-1|true|а,я,a,b|emoji,eor,trad"),
    ("['I', 'i', 'İ', 'ı'].map(c => c.toLocaleLowerCase('tr') + c.toLocaleUpperCase('tr')).join() + '|' + 'I\\u0300'.toLocaleLowerCase('lt').length + '|' + (() => { try { 'a'.toLocaleUpperCase('x-'); return 'ok' } catch (e) { return e.name } })()",
     "ıI,iİ,iİ,ıI|3|RangeError"),
    ("var o = Object.create(Intl.NumberFormat.prototype); var r = Intl.NumberFormat.call(o); [r === o, Object.getOwnPropertySymbols(o)[0].description, Intl.NumberFormat.prototype.resolvedOptions.call(o).locale, [1234.5, 0].toLocaleString('de', {minimumFractionDigits: 2})].join('|')",
     "true|IntlLegacyConstructedSymbol|en-US|1.234,50,0,00"),
]

/// Without the data file: the built-in en behaviour.
let jsIntlT12bNoDataCases: [(String, String)] = [
    ("[new Intl.NumberFormat().format(1234.5), new Intl.NumberFormat('de').resolvedOptions().locale, new Intl.NumberFormat('en', {notation: 'compact'}).format(1234567), new Intl.PluralRules('en', {type: 'ordinal'}).select(3)].join('|')",
     "1,234.5|en-US|1.2M|few"),
    ("[new Intl.ListFormat('en').format(['a', 'b', 'c']), new Intl.RelativeTimeFormat('en').format(-2, 'day'), ['b', 'a', 'C'].sort(new Intl.Collator('en').compare).join(), Array.from(new Intl.Segmenter().segment('ab'), s => s.segment).join()].join('|')",
     "a, b, and c|2 days ago|a,b,C|a,b"),
]

func jsIntlT12bTests(_ t: Tests) {
    t.section("T12 Intl part 2b (formatters, segmenter, collator)")
    let rt = JSRuntime()
    rt.intlDataLoader = { hostReadFile("rootfs/share/intl.dat") }
    guard rt.intlData != nil else {
        t.check(false, "rootfs/share/intl.dat loads")
        return
    }
    for stress in [false, true] {
        for (src, want) in jsIntlT12bCases {
            let realm = rt.makeRealm()
            realm.heap.gcEveryAllocation = stress
            t.equal(realm.evaluateToString(src), want, (stress ? "[gc] " : "") + src)
        }
    }
    // UAX #29 rules (GB9c conjuncts, RI pairs, CR LF, WB6/7, WB11/12, SB8)
    // and UCA contractions (contiguous and discontiguous), implicit weights
    // and the shifted option.
    let realm = rt.makeRealm()
    t.equal(realm.evaluateToString("""
        var g = s => Array.from(new Intl.Segmenter().segment(s), x => x.segment.length).join();
        var w = s => Array.from(new Intl.Segmenter('en', {granularity: 'word'}).segment(s), x => x.segment).join('|');
        var se = s => Array.from(new Intl.Segmenter('en', {granularity: 'sentence'}).segment(s), x => x.segment).join('|');
        [g('\\u0915\\u094D\\u0937a'), g('\\u{1F1E6}\\u{1F1E8}\\u{1F1E6}'), g('\\r\\nx'), w("can't 1,000.5 a.b"), se('etc. are fine. Next')].join('/')
        """), "3,1/4,2/2,1/can't| |1,000.5| |a.b/etc. are fine. |Next", "UAX #29 spot checks")
    t.equal(realm.evaluateToString("""
        var c = new Intl.Collator('en').compare;
        [c('\\u0438\\u0306', '\\u0439'), c('\\u4E00', '\\u4E01'), c('\\u{20000}', '\\u4E00'), c('\\u0627\\u0334\\u0653', '\\u0622\\u0334'), new Intl.Collator('en', {ignorePunctuation: true}).compare('de-luge', 'deluge'), c('a', 'a\\u0301') < 0].join()
        """), "0,-1,1,0,0,true", "UCA spot checks")
    // Large inputs stay linear and under the interrupt budget.
    let big = rt.makeRealm()
    let t0 = hostMillis()
    t.equal(big.evaluateToString("""
        var s = 'Ab cd. '.repeat(50000); var n = 0; for (var x of new Intl.Segmenter('en', {granularity: 'word'}).segment(s)) n++;
        var m = 0; for (var y of new Intl.Segmenter('en', {granularity: 'sentence'}).segment(s)) m++;
        [n, m, new Intl.Segmenter().segment(s).containing(349999).segment, new Intl.Collator('en').compare(s + 'a', s + 'b')].join()
        """), "250000,50000, ,-1", "large segmenter / collator inputs")
    if hostMillis() - t0 > 20000 { print("js T12b: large inputs slow (\(hostMillis() - t0) ms)") }
    var polls = 0
    let irt = JSRuntime(limits: JSLimits())
    irt.intlDataLoader = { hostReadFile("rootfs/share/intl.dat") }
    irt.interruptHandler = { _ in polls += 1; return polls > 3 }
    _ = irt.makeRealm().evaluateToString("var s = 'x '.repeat(2000000); for (var q of new Intl.Segmenter('en', {granularity: 'word'}).segment(s)) {}")
    t.check(polls > 3, "segmenter iteration polls the interrupt handler")
    var polls2 = 0
    let irt2 = JSRuntime(limits: JSLimits())
    irt2.intlDataLoader = { hostReadFile("rootfs/share/intl.dat") }
    irt2.interruptHandler = { _ in polls2 += 1; return false }
    _ = irt2.makeRealm().evaluateToString("var s = 'ab'.repeat(500000); new Intl.Collator('de').compare(s, s + 'c'); new Intl.Segmenter().segment(s).containing(999999)")
    t.check(polls2 > 0, "collation and containing() poll the interrupt handler")
    // A scrambled data file: no trap.
    var bad = hostReadFile("rootfs/share/intl.dat") ?? []
    if bad.count > 4096 { for i in stride(from: 300, to: bad.count, by: 89) { bad[i] = UInt8(truncatingIfNeeded: i * 17) } }
    let brt = JSRuntime()
    brt.intlDataLoader = { bad }
    _ = brt.makeRealm().evaluateToString("""
        [new Intl.NumberFormat('de', {style: 'currency', currency: 'EUR', notation: 'compact'}).format(12345), new Intl.PluralRules('ar').select(3), ['b', 'ä', 'a'].sort(new Intl.Collator('sv').compare), new Intl.DisplayNames('fr', {type: 'language'}).of('en-GB'), new Intl.DurationFormat('ja').format({hours: 2}), new Intl.ListFormat('he').format(['a', 'b']), new Intl.RelativeTimeFormat('ru').format(3, 'week'), [...new Intl.Segmenter().segment('a\\u0301b')].length].join()
        """)
    t.check(true, "scrambled data file: no trap (part 2b)")
    let nrt = JSRuntime()
    for (src, want) in jsIntlT12bNoDataCases {
        t.equal(nrt.makeRealm().evaluateToString(src), want, "[no data] " + src)
    }
}
