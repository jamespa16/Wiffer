// WebP lossless (VP8L) decoder, written from RFC 9649 section 3: prefix codes
// (simple and normal code-length codes), the color cache, LZ77 backward
// references with the 120-entry distance map, meta prefix codes (entropy
// image), and the four transforms (predictor, color, subtract-green and
// color-indexing with pixel bundling). Output is ARGB, which is exactly the
// ImageBitmap pixel layout.
//
// Hostile input: every symbol, length and distance is range-checked; the
// bit reader returns zero bits past the end and records the overrun, which
// the pixel loop turns into .truncated. Sub-images (transform data, the
// entropy image) are never larger than the main image, whose size the caller
// has already checked against maxBytes. Prefix-code groups are only built for
// the meta codes the entropy image actually uses (a stream may name up to
// 65536), and at most webpLMaxGroups of them.

private let webpLMaxGroups = 4096

/// LSB-first bit reader over data[start..<end].
struct WebPLBits {
    let data: [UInt8]
    var pos: Int
    let end: Int
    var buf: UInt64 = 0
    var cnt = 0
    var pad = 0             // zero bits appended past the end (the top of buf)
    var overrun = false     // a read consumed padding

    init(_ d: [UInt8], _ start: Int, _ end: Int) {
        data = d; pos = start; self.end = min(end, d.count)
    }

    @inline(__always)
    mutating func fill() {
        while cnt <= 56 {
            var b: UInt64 = 0
            if pos < end { b = UInt64(data[pos]); pos += 1 } else { pad += 8 }
            buf |= b << UInt64(cnt)
            cnt += 8
        }
    }

    @inline(__always)
    mutating func skip(_ n: Int) {
        buf >>= UInt64(n)
        cnt -= n
        if cnt < pad { overrun = true }
    }

    /// n <= 32 bits.
    @inline(__always)
    mutating func read(_ n: Int) -> Int {
        if n == 0 { return 0 }
        if cnt < n { fill() }
        let v = Int(truncatingIfNeeded: buf & ((UInt64(1) << UInt64(n)) - 1))
        skip(n)
        return v
    }
}

/// A canonical prefix code: an 8-bit first-level table for short codes, and
/// the counts/sorted symbols for longer ones (decoded bit by bit).
struct WebPLHuff {
    var single = -1                 // the one symbol of a zero-bit code
    var table = [UInt16]()          // 256 entries: len << 12 | symbol, 0 = slow path
    var counts = [Int](repeating: 0, count: 16)
    var symbols = [UInt16]()

    init() {}

    /// Build from code lengths (0...15). nil if over-subscribed.
    init?(_ lengths: [UInt8]) {
        var nonzero = 0, last = 0
        for (s, l) in lengths.enumerated() where l != 0 {
            if l > 15 { return nil }
            counts[Int(l)] += 1; nonzero += 1; last = s
        }
        if nonzero <= 1 { single = nonzero == 1 ? last : 0; return }
        // Kraft check: left must not go negative (over-subscribed).
        var left = 1
        for len in 1...15 {
            left <<= 1
            left -= counts[len]
            if left < 0 { return nil }
        }
        var offs = [Int](repeating: 0, count: 16)
        for len in 1..<15 { offs[len + 1] = offs[len] + counts[len] }
        symbols = [UInt16](repeating: 0, count: nonzero)
        var nextCode = [Int](repeating: 0, count: 16)
        var code = 0
        for len in 1...15 { code = (code + counts[len - 1]) << 1; nextCode[len] = code }
        table = [UInt16](repeating: 0, count: 256)
        var fill = offs
        for (s, l8) in lengths.enumerated() where l8 != 0 {
            let l = Int(l8)
            symbols[fill[l]] = UInt16(s); fill[l] += 1
            let c = nextCode[l]; nextCode[l] += 1
            if l <= 8 {
                var r = 0, cc = c
                for _ in 0..<l { r = (r << 1) | (cc & 1); cc >>= 1 }
                let e = UInt16(l << 12 | s)
                var k = r
                while k < 256 { table[k] = e; k += 1 << l }
            }
        }
    }

    /// The next symbol, or -1 for a code the table does not contain.
    @inline(__always)
    func decode(_ br: inout WebPLBits) -> Int {
        if single >= 0 { return single }
        if br.cnt < 15 { br.fill() }
        let e = table[Int(truncatingIfNeeded: br.buf & 0xff)]
        if e != 0 { br.skip(Int(e >> 12)); return Int(e & 0xfff) }
        var code = 0, first = 0, index = 0
        var bits = br.buf
        for len in 1...15 {
            code |= Int(bits & 1); bits >>= 1
            let count = counts[len]
            if code - first < count {
                br.skip(len)
                return Int(symbols[index + code - first])
            }
            index += count; first += count
            first <<= 1; code <<= 1
        }
        return -1
    }
}

private struct WebPLGroup {
    var g = WebPLHuff(), r = WebPLHuff(), b = WebPLHuff(), a = WebPLHuff(), d = WebPLHuff()
}

private struct WebPLTransform {
    let type: Int
    let bits: Int
    let width: Int          // image width this transform's inverse produces
    let data: [UInt32]      // sub-image or color table
}

private let webpLCodeLengthOrder: [Int] = [17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]

/// (xi, yi) pairs for distance codes 1...120 (RFC 9649 section 3.6.2.2.1).
private let webpLDistanceMap: [Int8] = [
    0, 1, 1, 0, 1, 1, -1, 1, 0, 2, 2, 0, 1, 2,
    -1, 2, 2, 1, -2, 1, 2, 2, -2, 2, 0, 3, 3, 0,
    1, 3, -1, 3, 3, 1, -3, 1, 2, 3, -2, 3, 3, 2,
    -3, 2, 0, 4, 4, 0, 1, 4, -1, 4, 4, 1, -4, 1,
    3, 3, -3, 3, 2, 4, -2, 4, 4, 2, -4, 2, 0, 5,
    3, 4, -3, 4, 4, 3, -4, 3, 5, 0, 1, 5, -1, 5,
    5, 1, -5, 1, 2, 5, -2, 5, 5, 2, -5, 2, 4, 4,
    -4, 4, 3, 5, -3, 5, 5, 3, -5, 3, 0, 6, 6, 0,
    1, 6, -1, 6, 6, 1, -6, 1, 2, 6, -2, 6, 6, 2,
    -6, 2, 4, 5, -4, 5, 5, 4, -5, 4, 3, 6, -3, 6,
    6, 3, -6, 3, 0, 7, 7, 0, 1, 7, -1, 7, 5, 5,
    -5, 5, 7, 1, -7, 1, 4, 6, -4, 6, 6, 4, -6, 4,
    2, 7, -2, 7, 7, 2, -7, 2, 3, 7, -3, 7, 7, 3,
    -7, 3, 5, 6, -5, 6, 6, 5, -6, 5, 8, 0, 4, 7,
    -4, 7, 7, 4, -7, 4, 8, 1, 8, 2, 6, 6, -6, 6,
    8, 3, 5, 7, -5, 7, 7, 5, -7, 5, 8, 4, 6, 7,
    -6, 7, 7, 6, -7, 6, 8, 5, 7, 7, -7, 7, 8, 6,
    8, 7,
]

@inline(__always)
private func webpLDivUp(_ v: Int, _ bits: Int) -> Int { (v + (1 << bits) - 1) >> bits }

/// Per-channel (mod 256) sum of two ARGB pixels.
@inline(__always)
func webpLAdd(_ a: UInt32, _ b: UInt32) -> UInt32 {
    let ag = (a & 0xff00_ff00) &+ (b & 0xff00_ff00)
    let rb = (a & 0x00ff_00ff) &+ (b & 0x00ff_00ff)
    return (ag & 0xff00_ff00) | (rb & 0x00ff_00ff)
}

@inline(__always)
private func webpLAvg(_ a: UInt32, _ b: UInt32) -> UInt32 {
    (((a ^ b) & 0xfefe_fefe) >> 1) &+ (a & b)
}

@inline(__always)
private func webpLSelect(_ l: UInt32, _ t: UInt32, _ tl: UInt32) -> UInt32 {
    var pl = 0, pt = 0
    var s: UInt32 = 0
    while s < 32 {
        let lc = Int((l >> s) & 0xff), tc = Int((t >> s) & 0xff), tlc = Int((tl >> s) & 0xff)
        let p = lc + tc - tlc
        pl += abs(p - lc); pt += abs(p - tc)
        s += 8
    }
    return pl < pt ? l : t
}

@inline(__always)
private func webpLClamp(_ v: Int) -> UInt32 { UInt32(v < 0 ? 0 : (v > 255 ? 255 : v)) }

@inline(__always)
private func webpLClampFull(_ a: UInt32, _ b: UInt32, _ c: UInt32) -> UInt32 {
    var out: UInt32 = 0
    var s: UInt32 = 0
    while s < 32 {
        let v = Int((a >> s) & 0xff) + Int((b >> s) & 0xff) - Int((c >> s) & 0xff)
        out |= webpLClamp(v) << s
        s += 8
    }
    return out
}

@inline(__always)
private func webpLClampHalf(_ a: UInt32, _ b: UInt32) -> UInt32 {
    var out: UInt32 = 0
    var s: UInt32 = 0
    while s < 32 {
        let av = Int((a >> s) & 0xff), bv = Int((b >> s) & 0xff)
        out |= webpLClamp(av + (av - bv) / 2) << s
        s += 8
    }
    return out
}

struct WebPLossless {
    /// Decode a complete VP8L chunk payload (signature, header, stream).
    static func decode(_ d: [UInt8], _ start: Int, _ end: Int, maxBytes: Int) throws(ImageError) -> ImageBitmap {
        guard end - start >= 5, d[start] == 0x2f else { throw ImageError.malformed }
        var br = WebPLBits(d, start + 1, end)
        let w = br.read(14) + 1
        let h = br.read(14) + 1
        _ = br.read(1)                       // alpha_is_used: a hint only
        if br.read(3) != 0 { throw ImageError.unsupported }
        guard imageSizeOK(w, h, maxBytes) else { throw ImageError.tooLarge }
        let px = try decodeStream(&br, w, h, true)
        var opaque = true
        for p in px where p < 0xff00_0000 { opaque = false; break }
        return ImageBitmap(width: w, height: h, pixels: px, opaque: opaque)
    }

    /// The ALPH chunk's lossless form: a headerless stream of w x h whose
    /// green channel is the alpha.
    static func decodeAlpha(_ d: [UInt8], _ start: Int, _ end: Int, _ w: Int, _ h: Int) throws(ImageError) -> [UInt8] {
        var br = WebPLBits(d, start, end)
        let px = try decodeStream(&br, w, h, true)
        var out = [UInt8](repeating: 0, count: px.count)
        for i in 0..<px.count { out[i] = UInt8(truncatingIfNeeded: px[i] >> 8) }
        return out
    }

    private static func readCode(_ br: inout WebPLBits, _ alphabet: Int) throws(ImageError) -> WebPLHuff {
        var lengths = [UInt8](repeating: 0, count: alphabet)
        if br.read(1) == 1 {
            let n = br.read(1) + 1
            let first8 = br.read(1)
            let s0 = br.read(1 + 7 * first8)
            guard s0 < alphabet else { throw ImageError.malformed }
            lengths[s0] = 1
            if n == 2 {
                let s1 = br.read(8)
                guard s1 < alphabet else { throw ImageError.malformed }
                lengths[s1] = 1
            }
        } else {
            var clLens = [UInt8](repeating: 0, count: 19)
            let numCL = 4 + br.read(4)
            for i in 0..<numCL { clLens[webpLCodeLengthOrder[i]] = UInt8(br.read(3)) }
            guard let cl = WebPLHuff(clLens) else { throw ImageError.malformed }
            var maxSymbol = alphabet
            if br.read(1) == 1 {
                let nbits = 2 + 2 * br.read(3)
                maxSymbol = 2 + br.read(nbits)
                guard maxSymbol <= alphabet else { throw ImageError.malformed }
            }
            var prev: UInt8 = 8
            var sym = 0
            while sym < alphabet {
                if maxSymbol == 0 { break }
                maxSymbol -= 1
                let c = cl.decode(&br)
                if c < 0 { throw ImageError.malformed }
                if br.overrun { throw ImageError.truncated }
                if c < 16 {
                    lengths[sym] = UInt8(c); sym += 1
                    if c != 0 { prev = UInt8(c) }
                } else {
                    var rep: Int
                    var v: UInt8 = 0
                    switch c {
                    case 16: rep = 3 + br.read(2); v = prev
                    case 17: rep = 3 + br.read(3)
                    default: rep = 11 + br.read(7)
                    }
                    guard sym + rep <= alphabet else { throw ImageError.malformed }
                    while rep > 0 { lengths[sym] = v; sym += 1; rep -= 1 }
                }
            }
        }
        if br.overrun { throw ImageError.truncated }
        guard let h = WebPLHuff(lengths) else { throw ImageError.malformed }
        return h
    }

    /// One image stream. `top` is the ARGB image role (transforms and meta
    /// prefix codes allowed); sub-images pass false and never recurse.
    private static func decodeStream(_ br: inout WebPLBits, _ xsize: Int, _ ysize: Int, _ top: Bool) throws(ImageError) -> [UInt32] {
        var transforms: [WebPLTransform] = []
        var w = xsize
        if top {
            var seen = 0
            while br.read(1) == 1 {
                let type = br.read(2)
                if seen & (1 << type) != 0 { throw ImageError.malformed }
                seen |= 1 << type
                switch type {
                case 0, 1:
                    let bits = br.read(3) + 2
                    let sub = try decodeStream(&br, webpLDivUp(w, bits), webpLDivUp(ysize, bits), false)
                    transforms.append(WebPLTransform(type: type, bits: bits, width: w, data: sub))
                case 2:
                    transforms.append(WebPLTransform(type: 2, bits: 0, width: w, data: []))
                default:
                    let size = br.read(8) + 1
                    var table = try decodeStream(&br, size, 1, false)
                    if table.count > 1 { for i in 1..<table.count { table[i] = webpLAdd(table[i], table[i - 1]) } }
                    let bits = size <= 2 ? 3 : (size <= 4 ? 2 : (size <= 16 ? 1 : 0))
                    transforms.append(WebPLTransform(type: 3, bits: bits, width: w, data: table))
                    w = webpLDivUp(w, bits)
                }
                if br.overrun { throw ImageError.truncated }
            }
        }
        var cacheBits = 0
        if br.read(1) == 1 {
            cacheBits = br.read(4)
            guard cacheBits >= 1 && cacheBits <= 11 else { throw ImageError.malformed }
        }
        var metaBits = 0, metaW = 0
        var meta: [UInt32] = []
        if top && br.read(1) == 1 {
            metaBits = br.read(3) + 2
            metaW = webpLDivUp(w, metaBits)
            meta = try decodeStream(&br, metaW, webpLDivUp(ysize, metaBits), false)
        }
        if br.overrun { throw ImageError.truncated }

        // Prefix code groups: dense indices for the meta codes in use.
        var groupMap = [Int32](repeating: 0, count: 1)
        var numGroups = 1
        if !meta.isEmpty {
            var maxCode = 0
            for p in meta { let m = Int((p >> 8) & 0xffff); if m > maxCode { maxCode = m } }
            numGroups = maxCode + 1
            groupMap = [Int32](repeating: -1, count: numGroups)
            var used = 0
            for p in meta {
                let m = Int((p >> 8) & 0xffff)
                if groupMap[m] < 0 {
                    groupMap[m] = Int32(used); used += 1
                    if used > webpLMaxGroups { throw ImageError.unsupported }
                }
            }
        }
        let cacheSize = cacheBits > 0 ? 1 << cacheBits : 0
        var groups: [WebPLGroup] = []
        for gi in 0..<numGroups {
            var g = WebPLGroup()
            g.g = try readCode(&br, 256 + 24 + cacheSize)
            g.r = try readCode(&br, 256)
            g.b = try readCode(&br, 256)
            g.a = try readCode(&br, 256)
            g.d = try readCode(&br, 40)
            if groupMap[gi] >= 0 { groups.append(g) }
        }

        var px = try decodePixels(&br, w, ysize, groups, groupMap, meta, metaBits, metaW, cacheBits)

        // Inverse transforms, last read first.
        var ti = transforms.count - 1
        while ti >= 0 {
            let t = transforms[ti]
            switch t.type {
            case 0: inversePredictor(&px, t, ysize)
            case 1: inverseColor(&px, t, ysize)
            case 2:
                for i in 0..<px.count {
                    let p = px[i]
                    let g = (p >> 8) & 0xff
                    px[i] = webpLAdd(p, g << 16 | g)
                }
            default: px = inverseIndexing(px, t, w, ysize)
            }
            w = t.width
            ti -= 1
        }
        return px
    }

    @inline(__always)
    private static func prefixValue(_ br: inout WebPLBits, _ code: Int) -> Int {
        if code < 4 { return code + 1 }
        let extra = (code - 2) >> 1
        let offset = (2 + (code & 1)) << extra
        return offset + br.read(extra) + 1
    }

    private static func decodePixels(_ br: inout WebPLBits, _ w: Int, _ h: Int, _ groups: [WebPLGroup],
                                     _ groupMap: [Int32], _ meta: [UInt32], _ metaBits: Int, _ metaW: Int,
                                     _ cacheBits: Int) throws(ImageError) -> [UInt32] {
        let total = w * h
        var px = [UInt32](repeating: 0, count: total)
        var cache = [UInt32](repeating: 0, count: cacheBits > 0 ? 1 << cacheBits : 1)
        let cacheShift = UInt32(32 - cacheBits)
        let useCache = cacheBits > 0
        let mask = metaBits > 0 ? (1 << metaBits) - 1 : 0
        var gi = 0
        var x = 0, y = 0, i = 0
        func groupAt(_ x: Int, _ y: Int) -> Int {
            Int(groupMap[Int((meta[(y >> metaBits) * metaW + (x >> metaBits)] >> 8) & 0xffff)])
        }
        try px.withUnsafeMutableBufferPointer { (out: inout UnsafeMutableBufferPointer<UInt32>) throws(ImageError) in
            try cache.withUnsafeMutableBufferPointer { (cp: inout UnsafeMutableBufferPointer<UInt32>) throws(ImageError) in
                if metaBits > 0 { gi = groupAt(0, 0) }
                while i < total {
                    if metaBits > 0 && (x & mask) == 0 { gi = groupAt(x, y) }
                    let s = groups[gi].g.decode(&br)
                    if s < 0 { throw ImageError.malformed }
                    if s < 256 {
                        let r = groups[gi].r.decode(&br)
                        let b = groups[gi].b.decode(&br)
                        let a = groups[gi].a.decode(&br)
                        if r < 0 || b < 0 || a < 0 { throw ImageError.malformed }
                        let p = UInt32(a) << 24 | UInt32(r) << 16 | UInt32(s) << 8 | UInt32(b)
                        out[i] = p
                        if useCache { cp[Int((0x1e35_a7bd &* p) >> cacheShift)] = p }
                        i += 1; x += 1
                        if x == w { x = 0; y += 1 }
                    } else if s < 280 {
                        let len = prefixValue(&br, s - 256)
                        let ds = groups[gi].d.decode(&br)
                        if ds < 0 { throw ImageError.malformed }
                        let dcode = prefixValue(&br, ds)
                        var dist: Int
                        if dcode > 120 { dist = dcode - 120 } else {
                            dist = Int(webpLDistanceMap[2 * (dcode - 1)]) + Int(webpLDistanceMap[2 * (dcode - 1) + 1]) * w
                            if dist < 1 { dist = 1 }
                        }
                        if br.overrun { throw ImageError.truncated }
                        guard dist <= i, len <= total - i else { throw ImageError.malformed }
                        for k in 0..<len {
                            let p = out[i + k - dist]
                            out[i + k] = p
                            if useCache { cp[Int((0x1e35_a7bd &* p) >> cacheShift)] = p }
                        }
                        i += len; x += len
                        while x >= w { x -= w; y += 1 }
                        if metaBits > 0 && i < total { gi = groupAt(x, y) }
                    } else {
                        let idx = s - 280
                        guard useCache, idx < cp.count else { throw ImageError.malformed }
                        let p = cp[idx]
                        out[i] = p
                        cp[Int((0x1e35_a7bd &* p) >> cacheShift)] = p
                        i += 1; x += 1
                        if x == w { x = 0; y += 1 }
                    }
                    if br.overrun { throw ImageError.truncated }
                }
            }
        }
        return px
    }

    private static func inversePredictor(_ px: inout [UInt32], _ t: WebPLTransform, _ h: Int) {
        let w = t.width
        guard w > 0, h > 0, px.count >= w * h else { return }
        let bw = webpLDivUp(w, t.bits)
        px.withUnsafeMutableBufferPointer { p in
            p[0] = webpLAdd(p[0], 0xff00_0000)
            for x in 1..<max(1, w) { p[x] = webpLAdd(p[x], p[x - 1]) }
            if h < 2 { return }
            for y in 1..<h {
                let row = y * w
                p[row] = webpLAdd(p[row], p[row - w])
                if w < 2 { continue }
                let subRow = (y >> t.bits) * bw
                for x in 1..<w {
                    let i = row + x
                    let mode = Int((t.data[subRow + (x >> t.bits)] >> 8) & 0xf)
                    let l = p[i - 1], tp = p[i - w], tr = p[i - w + 1], tl = p[i - w - 1]
                    let pred: UInt32
                    switch mode {
                    case 1: pred = l
                    case 2: pred = tp
                    case 3: pred = tr
                    case 4: pred = tl
                    case 5: pred = webpLAvg(webpLAvg(l, tr), tp)
                    case 6: pred = webpLAvg(l, tl)
                    case 7: pred = webpLAvg(l, tp)
                    case 8: pred = webpLAvg(tl, tp)
                    case 9: pred = webpLAvg(tp, tr)
                    case 10: pred = webpLAvg(webpLAvg(l, tl), webpLAvg(tp, tr))
                    case 11: pred = webpLSelect(l, tp, tl)
                    case 12: pred = webpLClampFull(l, tp, tl)
                    case 13: pred = webpLClampHalf(webpLAvg(l, tp), tl)
                    default: pred = 0xff00_0000     // 0, and the unused 14 and 15
                    }
                    p[i] = webpLAdd(p[i], pred)
                }
            }
        }
    }

    private static func inverseColor(_ px: inout [UInt32], _ t: WebPLTransform, _ h: Int) {
        let w = t.width
        guard px.count >= w * h else { return }
        let bw = webpLDivUp(w, t.bits)
        @inline(__always) func delta(_ t: UInt32, _ c: UInt32) -> Int {
            (Int(Int8(truncatingIfNeeded: t)) * Int(Int8(truncatingIfNeeded: c))) >> 5
        }
        for y in 0..<h {
            for x in 0..<w {
                let cte = t.data[(y >> t.bits) * bw + (x >> t.bits)]
                let i = y * w + x
                let p = px[i]
                let g = p >> 8
                let r = Int((p >> 16) & 0xff) + delta(cte, g)
                let b = Int(p & 0xff) + delta(cte >> 8, g) + delta(cte >> 16, UInt32(r & 0xff))
                px[i] = (p & 0xff00_ff00) | UInt32(r & 0xff) << 16 | UInt32(b & 0xff)
            }
        }
    }

    /// Color indexing: `px` is the bundled image (codedW wide); returns the
    /// t.width-wide image of palette colors.
    private static func inverseIndexing(_ px: [UInt32], _ t: WebPLTransform, _ codedW: Int, _ h: Int) -> [UInt32] {
        let w = t.width
        var out = [UInt32](repeating: 0, count: w * h)
        let table = t.data
        let perPixel = 1 << t.bits
        let bitsPer = 8 >> t.bits
        let m = (1 << bitsPer) - 1
        for y in 0..<h {
            for x in 0..<w {
                let packed = px[y * codedW + (x >> t.bits)]
                let idx = Int((packed >> 8) & 0xff) >> ((x & (perPixel - 1)) * bitsPer) & m
                out[y * w + x] = idx < table.count ? table[idx] : 0
            }
        }
        return out
    }
}
