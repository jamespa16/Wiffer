// Intl.Segmenter (ECMA-402 §19; T12 Intl part 2b): UAX #29 extended
// grapheme clusters, words and sentences (Unicode 17.0), with the break
// properties of jssegmenttables.swift (lib/js/tools/gen_js_segment_tables.py).
//
// Breaking. jsSegNext(units, start, granularity) is a forward state machine
// from a known boundary to the next one; every rule's look-behind state
// (RI parity, GB9c conjuncts, GB11 emoji, WB6/7 and WB11/12 pairs, the
// SB8-SB11 terminator phase) restarts at a boundary because no rule's
// pattern spans one, so the iterator is linear in the string. Look-ahead
// (WB6, WB7b, WB12, SB8) scans forward once per decision. containing(n)
// walks boundaries from the start (or from the Segments object's cached
// last boundary when that is not past n). Both loops poll the interrupt
// budget, so a huge string cannot hang the VM. Dictionary-based word
// breaking (CJK, Thai) is not done: those scripts break per UAX #29.
//
// Objects. Segmenter: the usual Intl object (resolved {locale,
// granularity}). Segments: [tag, segmenter's resolved options, string,
// cached boundary (int32)]. Segment iterator: [tag, resolved options,
// string, position].

// MARK: Break properties

@inline(__always) func jsSegB64(_ c: UInt8) -> Int {
    if c >= 0x41 && c <= 0x5A { return Int(c - 0x41) }
    if c >= 0x61 && c <= 0x7A { return Int(c - 0x61 + 26) }
    if c >= 0x30 && c <= 0x39 { return Int(c - 0x30 + 52) }
    return c == 0x2B ? 62 : 63
}

/// The class of a code point (an index into jsSegClasses).
func jsSegClass(_ c: UInt32) -> Int {
    if c < 0x80 {
        let p = jsSegASCII.utf8Start
        let k = Int(c) * 2
        return jsSegB64(p[k]) | jsSegB64(p[k + 1]) << 6
    }
    let p = jsSegRuns.utf8Start
    func rec(_ i: Int) -> Int {
        let k = i * 5
        return jsSegB64(p[k]) | jsSegB64(p[k + 1]) << 6 | jsSegB64(p[k + 2]) << 12 | jsSegB64(p[k + 3]) << 18 | jsSegB64(p[k + 4]) << 24
    }
    var lo = 0, hi = jsSegRunCount - 1
    while lo < hi {
        let m = (lo + hi + 1) / 2
        if UInt32(rec(m) & 0x1FFFFF) <= c { lo = m } else { hi = m - 1 }
    }
    return rec(lo) >> 21
}

/// The properties of a class.
struct JSSegProps {
    var gb: Int
    var wb: Int
    var sb: Int
    var extPict: Bool
    var letterNumber: Bool
    var incb: Int
}

func jsSegProps(_ c: UInt32) -> JSSegProps {
    let k = jsSegClass(c)
    let p = jsSegClasses.utf8Start
    let f = jsSegB64(p[k * 4 + 3])
    return JSSegProps(gb: jsSegB64(p[k * 4]), wb: jsSegB64(p[k * 4 + 1]), sb: jsSegB64(p[k * 4 + 2]),
                      extPict: f & 1 != 0, letterNumber: f & 2 != 0, incb: f >> 2)
}

// Property values (the order of the lists in gen_js_segment_tables.py).
enum JSGB { static let other = 0, cr = 1, lf = 2, control = 3, extend = 4, zwj = 5, ri = 6, prepend = 7, spacingMark = 8, l = 9, v = 10, t = 11, lv = 12, lvt = 13 }
enum JSWB { static let other = 0, cr = 1, lf = 2, newline = 3, extend = 4, zwj = 5, ri = 6, format = 7, katakana = 8, hebrew = 9, aletter = 10, squote = 11, dquote = 12, midNumLet = 13, midLetter = 14, midNum = 15, numeric = 16, extendNumLet = 17, wsegSpace = 18 }
enum JSSB { static let other = 0, cr = 1, lf = 2, extend = 3, sep = 4, format = 5, sp = 6, lower = 7, upper = 8, oletter = 9, numeric = 10, aterm = 11, scontinue = 12, sterm = 13, close = 14 }

/// A string's code units without copying them (the heap cell's Latin-1 or
/// UTF-16 array, shared copy-on-write).
struct JSSegText {
    let latin1: [UInt8]?
    let wide: [UInt16]
    let count: Int

    init(_ heap: JSHeap, _ s: JSValue) {
        if let l = heap.latin1Bytes(s) { latin1 = l; wide = []; count = l.count }
        else { latin1 = nil; wide = heap.stringUnits(s); count = wide.count }
    }
    init(_ units: [UInt16]) { latin1 = nil; wide = units; count = units.count }

    @inline(__always) subscript(_ i: Int) -> UInt16 {
        if let l = latin1 { return UInt16(l[i]) }
        return wide[i]
    }
}

/// The code point at i (lone surrogates as themselves) and its length.
@inline(__always) func jsSegCodePoint(_ s: JSSegText, _ i: Int) -> (UInt32, Int) {
    let u = s[i]
    if u >= 0xD800 && u < 0xDC00 && i + 1 < s.count {
        let l = s[i + 1]
        if l >= 0xDC00 && l < 0xE000 { return (0x10000 + ((UInt32(u) - 0xD800) << 10) + (UInt32(l) - 0xDC00), 2) }
    }
    return (UInt32(u), 1)
}

// MARK: Boundaries

/// The next boundary after the boundary `start` (granularity 0 grapheme,
/// 1 word, 2 sentence); `s.count` at the end.
func jsSegNext(_ s: JSSegText, _ start: Int, _ granularity: Int) -> Int {
    switch granularity {
    case 1: return jsSegNextWord(s, start)
    case 2: return jsSegNextSentence(s, start)
    default: return jsSegNextGrapheme(s, start)
    }
}

func jsSegNextGrapheme(_ s: JSSegText, _ start: Int) -> Int {
    let n = s.count
    if start >= n { return n }
    var (c, len) = jsSegCodePoint(s, start)
    var prev = jsSegProps(c)
    var ri = prev.gb == JSGB.ri ? 1 : 0
    var emoji = prev.extPict ? 1 : 0           // 1: ExtPict Extend*, 2: ... ZWJ
    var conj = prev.incb == 2 ? 1 : 0          // 1: Consonant [Ext|Lnk]*, 2: with a Linker
    var i = start + len
    while i < n {
        (c, len) = jsSegCodePoint(s, i)
        let cur = jsSegProps(c)
        var join: Bool
        let p = prev.gb, q = cur.gb
        if p == JSGB.cr && q == JSGB.lf { join = true }
        else if p == JSGB.control || p == JSGB.cr || p == JSGB.lf { join = false }
        else if q == JSGB.control || q == JSGB.cr || q == JSGB.lf { join = false }
        else if p == JSGB.l && (q == JSGB.l || q == JSGB.v || q == JSGB.lv || q == JSGB.lvt) { join = true }
        else if (p == JSGB.lv || p == JSGB.v) && (q == JSGB.v || q == JSGB.t) { join = true }
        else if (p == JSGB.lvt || p == JSGB.t) && q == JSGB.t { join = true }
        else if q == JSGB.extend || q == JSGB.zwj || q == JSGB.spacingMark { join = true }
        else if p == JSGB.prepend { join = true }
        else if conj == 2 && cur.incb == 2 { join = true }
        else if emoji == 2 && cur.extPict { join = true }
        else if p == JSGB.ri && q == JSGB.ri && ri % 2 == 1 { join = true }
        else { join = false }
        if !join { return i }
        // Update the look-behind state.
        ri = q == JSGB.ri ? ri + 1 : 0
        if cur.extPict { emoji = 1 }
        else if emoji >= 1 && q == JSGB.extend { emoji = 1 }
        else if emoji == 1 && q == JSGB.zwj { emoji = 2 }
        else { emoji = 0 }
        if cur.incb == 2 { conj = 1 }
        else if conj >= 1 && cur.incb == 1 { conj = 2 }
        else if conj >= 1 && cur.incb == 3 { }
        else { conj = 0 }
        prev = cur
        i += len
    }
    return n
}

@inline(__always) func jsWBIgnorable(_ w: Int) -> Bool { w == JSWB.extend || w == JSWB.format || w == JSWB.zwj }
@inline(__always) func jsWBAH(_ w: Int) -> Bool { w == JSWB.aletter || w == JSWB.hebrew }
@inline(__always) func jsWBMidLetterQ(_ w: Int) -> Bool { w == JSWB.midLetter || w == JSWB.midNumLet || w == JSWB.squote }
@inline(__always) func jsWBMidNumQ(_ w: Int) -> Bool { w == JSWB.midNum || w == JSWB.midNumLet || w == JSWB.squote }

/// The Word_Break value of the next non-ignorable code point at or after i (-1: none).
func jsWBNextEffective(_ s: JSSegText, _ from: Int) -> Int {
    var i = from
    while i < s.count {
        let (c, len) = jsSegCodePoint(s, i)
        let w = jsSegProps(c).wb
        if !jsWBIgnorable(w) { return w }
        i += len
    }
    return -1
}

func jsSegNextWord(_ s: JSSegText, _ start: Int) -> Int {
    let n = s.count
    if start >= n { return n }
    var (c, len) = jsSegCodePoint(s, start)
    var raw = jsSegProps(c).wb          // the actual previous code point
    var prev = raw                      // the previous one with WB4 applied
    var prev2 = -1
    var rawExtPict = false
    var ri = prev == JSWB.ri ? 1 : 0
    _ = rawExtPict
    var i = start + len
    while i < n {
        (c, len) = jsSegCodePoint(s, i)
        let props = jsSegProps(c)
        let cur = props.wb
        var join: Bool
        var ignored = false
        if raw == JSWB.cr && cur == JSWB.lf { join = true }
        else if raw == JSWB.newline || raw == JSWB.cr || raw == JSWB.lf { join = false }
        else if cur == JSWB.newline || cur == JSWB.cr || cur == JSWB.lf { join = false }
        else if raw == JSWB.zwj && props.extPict { join = true }
        else if raw == JSWB.wsegSpace && cur == JSWB.wsegSpace { join = true }
        else if jsWBIgnorable(cur) { join = true; ignored = true }
        else if jsWBAH(prev) && jsWBAH(cur) { join = true }
        else if jsWBAH(prev) && jsWBMidLetterQ(cur) && jsWBAH(jsWBNextEffective(s, i + len)) { join = true }
        else if prev2 >= 0 && jsWBAH(prev2) && jsWBMidLetterQ(prev) && jsWBAH(cur) { join = true }
        else if prev == JSWB.hebrew && cur == JSWB.squote { join = true }
        else if prev == JSWB.hebrew && cur == JSWB.dquote && jsWBNextEffective(s, i + len) == JSWB.hebrew { join = true }
        else if prev2 == JSWB.hebrew && prev == JSWB.dquote && cur == JSWB.hebrew { join = true }
        else if prev == JSWB.numeric && cur == JSWB.numeric { join = true }
        else if jsWBAH(prev) && cur == JSWB.numeric { join = true }
        else if prev == JSWB.numeric && jsWBAH(cur) { join = true }
        else if prev2 == JSWB.numeric && jsWBMidNumQ(prev) && cur == JSWB.numeric { join = true }
        else if prev == JSWB.numeric && jsWBMidNumQ(cur) && jsWBNextEffective(s, i + len) == JSWB.numeric { join = true }
        else if prev == JSWB.katakana && cur == JSWB.katakana { join = true }
        else if (jsWBAH(prev) || prev == JSWB.numeric || prev == JSWB.katakana || prev == JSWB.extendNumLet) && cur == JSWB.extendNumLet { join = true }
        else if prev == JSWB.extendNumLet && (jsWBAH(cur) || cur == JSWB.numeric || cur == JSWB.katakana) { join = true }
        else if prev == JSWB.ri && cur == JSWB.ri && ri % 2 == 1 { join = true }
        else { join = false }
        if !join { return i }
        raw = cur
        if !ignored {
            prev2 = prev
            prev = cur
            ri = cur == JSWB.ri ? ri + 1 : 0
        }
        i += len
    }
    return n
}

@inline(__always) func jsSBParaSep(_ v: Int) -> Bool { v == JSSB.sep || v == JSSB.cr || v == JSSB.lf }
@inline(__always) func jsSBSATerm(_ v: Int) -> Bool { v == JSSB.aterm || v == JSSB.sterm }

func jsSegNextSentence(_ s: JSSegText, _ start: Int) -> Int {
    let n = s.count
    if start >= n { return n }
    var (c, len) = jsSegCodePoint(s, start)
    var raw = jsSegProps(c).sb
    var prev = raw
    var beforeATerm = -1                // SB7: the class before the ATerm
    // Terminator phase: 0 none; 1 SATerm Close*; 2 SATerm Close* Sp*; 3 ... ParaSep.
    var phase = jsSBSATerm(prev) ? 1 : 0
    var termIsA = prev == JSSB.aterm
    var i = start + len
    while i < n {
        (c, len) = jsSegCodePoint(s, i)
        let cur = jsSegProps(c).sb
        var join: Bool
        var ignored = false
        if raw == JSSB.cr && cur == JSSB.lf { join = true }
        else if jsSBParaSep(raw) { join = false }
        else if cur == JSSB.extend || cur == JSSB.format { join = true; ignored = true }
        else if prev == JSSB.aterm && cur == JSSB.numeric { join = true }
        else if prev == JSSB.aterm && (beforeATerm == JSSB.upper || beforeATerm == JSSB.lower) && cur == JSSB.upper { join = true }
        else if phase >= 1 && phase <= 2 && termIsA && jsSBLowerAhead(s, i) { join = true }
        else if phase >= 1 && phase <= 2 && (cur == JSSB.scontinue || jsSBSATerm(cur)) { join = true }
        else if phase == 1 && (cur == JSSB.close || cur == JSSB.sp || jsSBParaSep(cur)) { join = true }
        else if phase == 2 && (cur == JSSB.sp || jsSBParaSep(cur)) { join = true }
        else if phase >= 1 { join = false }
        else { join = true }
        if !join { return i }
        raw = cur
        if !ignored {
            // Advance the terminator phase.
            if jsSBSATerm(cur) {
                if cur == JSSB.aterm { beforeATerm = prev }
                phase = 1
                termIsA = cur == JSSB.aterm
            } else if phase == 1 && cur == JSSB.close { phase = 1 }
            else if (phase == 1 || phase == 2) && cur == JSSB.sp { phase = 2 }
            else if (phase == 1 || phase == 2) && jsSBParaSep(cur) { phase = 3 }
            else { phase = 0 }
            prev = cur
        }
        i += len
    }
    return n
}

/// SB8: ( ¬(OLetter | Upper | Lower | ParaSep | SATerm) )* Lower ahead,
/// starting at i.
func jsSBLowerAhead(_ s: JSSegText, _ from: Int) -> Bool {
    var i = from
    while i < s.count {
        let (c, len) = jsSegCodePoint(s, i)
        let v = jsSegProps(c).sb
        if v == JSSB.lower { return true }
        if v == JSSB.oletter || v == JSSB.upper || jsSBParaSep(v) || jsSBSATerm(v) { return false }
        i += len
    }
    return false
}

/// isWordLike: a letter, number or a word-forming Word_Break value.
func jsSegIsWordLike(_ s: JSSegText, _ a: Int, _ b: Int) -> Bool {
    var i = a
    while i < b {
        let (c, len) = jsSegCodePoint(s, i)
        let p = jsSegProps(c)
        if p.letterNumber || jsWBAH(p.wb) || p.wb == JSWB.numeric || p.wb == JSWB.katakana { return true }
        i += len
    }
    return false
}

// MARK: Intl.Segmenter

extension JSRealm {
    /// Segmenter's locales: UAX #29 is locale-independent here, so every
    /// language CLDR knows (likely subtags) is available.
    var intlSegmenterAvailable: (String) -> Bool {
        guard let d = intlData, d.list("LIKE").count > 0 else { return jsIntlEnglishAvailable }
        return { (t: String) -> Bool in
            guard let id = JSLocaleID.parse(t), !id.hasT, id.others.isEmpty, id.privateUse.isEmpty else { return false }
            return d.list("LIKE").find(id.language) != nil || jsIntlDataLocale(t, d) != nil
        }
    }

    func intlSegGranularity(_ res: JSValue) -> Int {
        switch heap.intlRawString(res, "granularity") {
        case "word": return 1
        case "sentence": return 2
        default: return 0
        }
    }

    /// CreateSegmentDataObject.
    func intlSegmentData(_ res: JSValue, _ str: JSValue, _ s: JSSegText, _ a: Int, _ b: Int) -> JSValue {
        let d = heap.rootDepth
        defer { heap.popRoots(to: d) }
        let o = heap.newObject(proto: objectPrototype)
        _ = heap.root(o)
        let seg = heap.substring(str, a, b)
        _ = heap.root(seg)
        _ = heap.createDataProperty(o, heap.key("segment"), seg)
        _ = heap.createDataProperty(o, heap.key("index"), .int32(Int32(a)))
        _ = heap.createDataProperty(o, heap.key("input"), str)
        if intlSegGranularity(res) == 1 {
            _ = heap.createDataProperty(o, heap.key("isWordLike"), .bool(jsSegIsWordLike(s, a, b)))
        }
        return o
    }

    /// The boundary after `from` (a boundary), polling the interrupt budget
    /// per segment.
    func intlSegNext(_ s: JSSegText, _ from: Int, _ g: Int, _ steps: inout Int) throws(JSThrow) -> Int {
        steps += 1
        if steps & 255 == 0 { try checkInterrupt() }
        return jsSegNext(s, from, g)
    }
}

func jsInstallIntlSegmenter(_ realm: JSRealm, _ intl: JSValue) {
    let heap = realm.heap
    let sgp = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(sgp)
    realm.intlDefineClass(intl, "Segmenter", length: 0, proto: sgp, supportedLocalesOf: false) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        if !args.isConstruct { throw realm.throwTypeError("Constructor Intl.Segmenter requires 'new'") }
        let proto = try realm.intlProto(args)
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        _ = realm.heap.root(proto)
        let requested = try realm.intlCanonicalizeLocales(args[0])
        let opts = try realm.intlGetOptionsObject(args[1])
        _ = realm.heap.root(opts)
        _ = try realm.intlGetString(opts, "localeMatcher", ["lookup", "best fit"])
        let r = realm.intlResolveLocale(requested, [], available: realm.intlSegmenterAvailable)
        let g = try realm.intlGetString(opts, "granularity", ["grapheme", "word", "sentence"]) ?? "grapheme"
        let res = realm.heap.newObject(proto: realm.objectPrototype)
        _ = realm.heap.root(res)
        realm.intlDefine(res, "locale", r.locale)
        realm.intlDefine(res, "granularity", g)
        return realm.intlNew(proto: proto, kind: .segmenter, resolved: res)
    }
    realm.defineMethod(realm.intrinsic(.intlSegmenterConstructor), "supportedLocalesOf", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let tags = try realm.intlCanonicalizeLocales(args[0])
        if !args[1].isUndefined {
            let o = try realm.intlOptions(args[1])
            let d = realm.heap.rootDepth
            defer { realm.heap.popRoots(to: d) }
            _ = realm.heap.root(o)
            _ = try realm.intlGetString(o, "localeMatcher", ["lookup", "best fit"])
        }
        return realm.intlStringArray(realm.intlSupportedLocales(tags, available: realm.intlSegmenterAvailable))
    }
    // %SegmentsPrototype% and %SegmentIteratorPrototype%.
    let segsProto = heap.newObject(proto: realm.objectPrototype)
    _ = heap.root(segsProto)
    realm.setIntrinsic(.intlSegmentsPrototype, segsProto)
    let iterProto = heap.newObject(proto: realm.intrinsic(.iteratorPrototype))
    _ = heap.root(iterProto)
    realm.setIntrinsic(.intlSegmentIteratorPrototype, iterProto)
    _ = heap.defineOwnProperty(iterProto, .symbol(heap.symbolsWellKnown.toStringTag.handle),
                               .data(realm.string("Segmenter String Iterator"), [.configurable]))
    realm.defineMethod(sgp, "segment", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try realm.intlThis(args.this, .segmenter, "Intl.Segmenter.prototype.segment")
        let d = realm.heap.rootDepth
        defer { realm.heap.popRoots(to: d) }
        _ = realm.heap.root(res)
        let str = try realm.toStringValue(args[0])
        _ = realm.heap.root(str)
        let o = realm.heap.newObject(proto: realm.intrinsic(.intlSegmentsPrototype))
        realm.heap.setSlots(o, [.int32(JSIntlKind.segments.rawValue), res, str, .int32(0)])
        return o
    }
    realm.defineMethod(sgp, "resolvedOptions", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let res = try realm.intlThis(args.this, .segmenter, "Intl.Segmenter.prototype.resolvedOptions")
        return realm.intlCopyOptions(res)
    }
    func segments(_ realm: JSRealm, _ v: JSValue, _ name: String) throws(JSThrow) -> JSValue {
        if v.isObject, realm.heap.kind(v) == .ordinary, realm.heap.slotCount(v) >= 4,
           realm.heap.slot(v, 0) == .int32(JSIntlKind.segments.rawValue) { return v }
        throw realm.throwTypeError("Method %Segments.prototype%." + name + " called on incompatible receiver " + realm.describeForError(v))
    }
    realm.defineMethod(segsProto, "containing", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try segments(realm, args.this, "containing")
        let n = jsToIntegerOrInfinity(try realm.toNumber(args[0]))
        let h = realm.heap
        let res = h.slot(o, 1), str = h.slot(o, 2)
        let s = JSSegText(h, str)
        if n < 0 || n >= Double(s.count) { return .undefined }
        let idx = Int(n)
        let g = realm.intlSegGranularity(res)
        // Walk from the cached boundary when it is not past idx.
        var start = 0
        let cached = h.slot(o, 3)
        if cached.isInt32, Int(cached.asInt32) <= idx { start = Int(cached.asInt32) }
        var steps = 0
        var end = try realm.intlSegNext(s, start, g, &steps)
        while end <= idx {
            start = end
            end = try realm.intlSegNext(s, start, g, &steps)
        }
        h.setSlot(o, 3, .int32(Int32(start)))
        return realm.intlSegmentData(res, str, s, start, end)
    }
    realm.defineMethod(segsProto, "[Symbol.iterator]", length: 0, key: .symbol(heap.symbolsWellKnown.iterator.handle)) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let o = try segments(realm, args.this, "[Symbol.iterator]")
        let h = realm.heap
        let it = h.newObject(proto: realm.intrinsic(.intlSegmentIteratorPrototype))
        let d = h.rootDepth
        defer { h.popRoots(to: d) }
        _ = h.root(it)
        h.setSlots(it, [.int32(JSIntlKind.segmentIterator.rawValue), h.slot(o, 1), h.slot(o, 2), .int32(0)])
        return it
    }
    realm.defineMethod(iterProto, "next", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
        let v = args.this
        let h = realm.heap
        guard v.isObject, h.kind(v) == .ordinary, h.slotCount(v) >= 4, h.slot(v, 0) == .int32(JSIntlKind.segmentIterator.rawValue) else {
            throw realm.throwTypeError("Method %SegmentIterator.prototype%.next called on incompatible receiver " + realm.describeForError(v))
        }
        let res = h.slot(v, 1), str = h.slot(v, 2)
        let s = JSSegText(h, str)
        let pos = Int(h.slot(v, 3).asInt32)
        if pos >= s.count { return try realm.iterResult(.undefined, done: true) }
        var steps = 0
        let end = try realm.intlSegNext(s, pos, realm.intlSegGranularity(res), &steps)
        h.setSlot(v, 3, .int32(Int32(end)))
        let d = h.rootDepth
        defer { h.popRoots(to: d) }
        let data = realm.intlSegmentData(res, str, s, pos, end)
        _ = h.root(data)
        return try realm.iterResult(data, done: false)
    }
}
