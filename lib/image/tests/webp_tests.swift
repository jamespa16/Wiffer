// WebP: fixtures from tests/gen_webp.py, compared with libwebp's decode
// (through Pillow). Lossless and the lossless animation must match exactly
// (webps.txt hashes); lossy ones are within a small tolerance of the .pam
// reference (RGB conversion and upsampling rounding only: the YUV
// reconstruction is the RFC's integer arithmetic).

private let wfx = "lib/image/fixtures/"

private func wdecode(_ d: [UInt8], _ max: Int = 1 << 26) -> (ImageBitmap?, ImageError?) {
    do throws(ImageError) { return (try imageDecode(d, maxBytes: max), nil) }
    catch { return (nil, error) }
}

private func wwords(_ bytes: [UInt8]) -> [[String]] {
    var out: [[String]] = [], cur: [String] = [], word = ""
    for c in bytes + [10] {
        if c == 10 { if !word.isEmpty { cur.append(word); word = "" }; if !cur.isEmpty { out.append(cur) }; cur = [] }
        else if c == 32 { if !word.isEmpty { cur.append(word); word = "" } }
        else { word.append(Character(UnicodeScalar(c))) }
    }
    return out
}

private func wnum(_ s: String) -> Int {
    var v = 0
    for c in s.utf8 where c >= 48 && c <= 57 { v = v * 10 + Int(c - 48) }
    return v
}

private func whex(_ v: UInt64) -> String {
    let digits: [Character] = ["0","1","2","3","4","5","6","7","8","9","a","b","c","d","e","f"]
    var s = "", i = 60
    while i >= 0 { s.append(digits[Int((v >> UInt64(i)) & 15)]); i -= 4 }
    return s
}

/// A P7 RGB_ALPHA PAM: (width, height, RGBA bytes).
private func readPAM(_ d: [UInt8]) -> (Int, Int, [UInt8])? {
    var i = 0, w = 0, h = 0
    while i < d.count {
        var line: [UInt8] = []
        while i < d.count && d[i] != 10 { line.append(d[i]); i += 1 }
        i += 1
        let s = String(decoding: line, as: UTF8.self)
        if s.hasPrefix("WIDTH ") { w = wnum(s) }
        if s.hasPrefix("HEIGHT ") { h = wnum(s) }
        if s == "ENDHDR" { break }
    }
    guard w > 0, h > 0, d.count - i >= w * h * 4 else { return nil }
    return (w, h, Array(d[i..<(i + w * h * 4)]))
}

func runWebPTests(_ t: Tests) {
    t.section("WebP sniff")
    let hdr: [UInt8] = Array("RIFF".utf8) + [0, 0, 0, 0] + Array("WEBPVP8 ".utf8)
    t.check(imageSniff(hdr) == .webp, "RIFF....WEBP")
    t.check(imageSniff(Array("RIFF\0\0\0\0WAVEfmt ".utf8)) == .unknown, "RIFF WAVE is not WebP")
    t.check(wdecode(hdr).1 != nil, "header only fails cleanly")

    t.section("WebP lossless")
    var llOK = 0, llTotal = 0
    if let m = t.readFile(wfx + "webps.txt") {
        for l in wwords(m) where l.count == 4 {
            llTotal += 1
            guard let d = t.readFile(wfx + l[0]) else { continue }
            let (bm, e) = wdecode(d)
            guard let bm = bm else { t.check(false, "\(l[0]) failed: \(e.map { "\($0)" } ?? "?")"); continue }
            let ok = bm.width == wnum(l[1]) && bm.height == wnum(l[2]) && whex(fnv1a64(bm.rgbaBytes())) == l[3]
            t.check(ok, "\(l[0]) pixels differ from libwebp")
            if ok { llOK += 1 }
        }
    }
    t.check(llTotal >= 11 && llOK == llTotal, "lossless fixtures: \(llOK) of \(llTotal) exact")

    t.section("WebP lossy")
    let lossy = ["64x48", "odd", "simple", "strong", "sharp", "nofilter", "seg1", "seg4", "parts", "q5", "q99", "parts2", "flat",
                 "tiny", "17", "alpha_raw", "alpha_ll", "alpha_filt", "alpha_fast", "alpha_grad", "anim_lossy"]
    var worst = 0, worstName = "", lyOK = 0
    for n in lossy {
        let base = wfx + (n == "anim_lossy" ? "w_" : "w_ly_") + n
        guard let d = t.readFile(base + ".webp"), let p = t.readFile(base + ".pam"),
              let (rw, rh, ref) = readPAM(p) else { continue }
        let (bm, e) = wdecode(d)
        guard let bm = bm else { t.check(false, "\(n) failed: \(e.map { "\($0)" } ?? "?")"); continue }
        guard bm.width == rw && bm.height == rh else { t.check(false, "\(n) size \(bm.width)x\(bm.height) vs \(rw)x\(rh)"); continue }
        let got = bm.rgbaBytes()
        var maxd = 0, sum = 0, alphaExact = true
        for i in 0..<(rw * rh) {
            for k in 0..<3 {
                let dd = abs(Int(got[4 * i + k]) - Int(ref[4 * i + k]))
                if dd > maxd { maxd = dd }
                sum += dd
            }
            if got[4 * i + 3] != ref[4 * i + 3] { alphaExact = false }
        }
        let mean = Double(sum) / Double(rw * rh * 3)
        t.check(alphaExact, "\(n) alpha must be exact")
        t.check(maxd <= 3 && mean < 0.6, "\(n) max error \(maxd), mean \(Int(mean * 1000)) milli-levels")
        if maxd <= 3 && mean < 0.6 && alphaExact { lyOK += 1 }
        if maxd > worst { worst = maxd; worstName = n }
    }
    t.equal(lyOK, lossy.count, "lossy fixtures within tolerance")
    print("WebP: \(llOK)/\(llTotal) lossless exact, \(lyOK)/\(lossy.count) lossy within tolerance (worst max error \(worst), \(worstName))")

    t.section("WebP limits and robustness")
    if let d = t.readFile(wfx + "w_ll_photo.webp") {       // 61x47
        t.check(wdecode(d, 61 * 47 * 4).0 != nil, "lossless exactly at the cap")
        t.check(wdecode(d, 61 * 47 * 4 - 1).1 == .tooLarge, "lossless one byte over the cap")
    }
    if let d = t.readFile(wfx + "w_ly_odd.webp") {
        t.check(wdecode(d, 61 * 47 * 4 - 1).1 == .tooLarge, "lossy one byte over the cap")
        var big = d                                      // VP8 frame header: 14-bit dimensions at +26..29
        big[26] = 0xff; big[27] = 0x3f; big[28] = 0xff; big[29] = 0x3f
        t.check(wdecode(big, 1 << 26).1 == .tooLarge, "16383x16383 VP8 rejected before allocating")
    }
    if let d = t.readFile(wfx + "w_anim.webp") {
        var big = d                                      // VP8X canvas: 24-bit dimensions at +24..29
        for i in 24..<30 { big[i] = 0xff }
        t.check(wdecode(big, 1 << 26).1 == .tooLarge, "2^24 square canvas rejected before allocating")
    }
    var seeds: [[UInt8]] = []
    for n in ["w_ll_photo", "w_ll_alpha", "w_ll_pal2", "w_ll_pal4", "w_ll_pal11", "w_ly_odd", "w_ly_parts", "w_ly_simple",
              "w_ly_alpha_ll", "w_ly_alpha_grad", "w_anim", "w_ll_exif", "w_ly_seg4"] {
        if let d = t.readFile(wfx + n + ".webp") { seeds.append(d) }
    }
    // Every truncation decodes or fails cleanly.
    for d in seeds {
        var n = 0
        while n < d.count { _ = wdecode(Array(d[0..<n]), 1 << 22); n += max(1, d.count / 120) }
    }
    // Bit flips in the entropy-coded data (past the headers) never trap.
    var rng = TestRandom(seed: 0x77eb_b0)
    for d in seeds where d.count > 40 {
        for _ in 0..<150 {
            var m = d
            for _ in 0..<(1 + rng.below(3)) { m[30 + rng.below(m.count - 30)] ^= UInt8(1 << rng.below(8)) }
            _ = wdecode(m, 1 << 22)
        }
    }
    t.check(true, "truncations and bit flips handled")
    t.fuzz("webp", seeds: seeds, iterations: 3000) { data in _ = wdecode(data, 1 << 22) }

    t.section("WebP speed")
    if let d = t.readFile(wfx + "w_ll_big.webp"), let e = t.readFile(wfx + "w_ly_parts.webp") {
        for (name, data) in [("lossless 200x150", d), ("lossy 128x96", e)] {
            var mp = 0, runs = 0
            let t0 = hostMillis()
            while hostMillis() - t0 < 400 || runs < 3 {
                if let b = wdecode(data).0 { mp += b.width * b.height }
                runs += 1
            }
            print("WebP \(name) decode speed: \(Double(mp) / 1000.0 / Double(max(1, hostMillis() - t0))) MP/s (\(runs) runs)")
        }
    }
}
