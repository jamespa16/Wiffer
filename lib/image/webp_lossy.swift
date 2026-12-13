// WebP lossy: a VP8 key-frame decoder written from RFC 6386. Boolean entropy
// decoder, frame header (segmentation, loop-filter deltas, quantizer deltas,
// coefficient probability updates), per-macroblock modes (16x16, B_PRED 4x4
// with contexts, chroma), token partitions, dequantization, inverse WHT and
// DCT, intra prediction with the RFC's edge rules, the normal and simple loop
// filters, then YUV 4:2:0 -> RGB with "fancy" (triangle-filter) chroma
// upsampling. Inter frames never occur in WebP and are .unsupported.
//
// The reconstruction (prediction, transforms, loop filter) follows the RFC's
// integer arithmetic exactly, so the YUV planes match any conforming decoder;
// only the final RGB conversion and upsampling may round differently from
// libwebp (by a level or so).
//
// Hostile input: the bool decoder reads zeros past the end of a partition
// (like libvpx), every table index is bounded by construction, and
// coefficient arithmetic is done in Int so absurd values cannot overflow.

// Intra modes. 16x16 / chroma: DC, V, H, TM, and B (luma only).
private let vp8DC = 0, vp8V = 1, vp8H = 2, vp8TM = 3, vp8B = 4
// Subblock modes, RFC 6386 section 11.2 order.
private let vp8BDC = 0, vp8BTM = 1, vp8BVE = 2, vp8BHE = 3, vp8BLD = 4,
            vp8BRD = 5, vp8BVR = 6, vp8BVL = 7, vp8BHD = 8, vp8BHU = 9

private let vp8BModeTree: [Int8] = [
    -0, 2, -1, 4, -2, 6, 8, 12, -3, 10, -5, -6, -4, 14, -7, 16, -8, -9,
]
private let vp8Zigzag: [Int] = [0, 1, 4, 8, 5, 2, 3, 6, 9, 12, 13, 10, 7, 11, 14, 15]
private let vp8Bands: [Int] = [0, 1, 2, 3, 6, 4, 5, 6, 6, 6, 6, 6, 6, 6, 6, 7, 0]
private let vp8Cat3: [Int] = [173, 148, 140]
private let vp8Cat4: [Int] = [176, 155, 140, 135]
private let vp8Cat5: [Int] = [180, 157, 141, 134, 130]
private let vp8Cat6: [Int] = [254, 254, 243, 230, 196, 177, 153, 140, 133, 130, 129]

/// The boolean entropy decoder (RFC 6386 section 7), zeros past the end.
struct VP8BoolDecoder {
    let data: [UInt8]
    var pos: Int
    let end: Int
    var value: UInt32 = 0
    var range: UInt32 = 255
    var bitCount = 0

    init(_ d: [UInt8], _ start: Int, _ end: Int) {
        data = d; pos = start; self.end = min(end, d.count)
        value = nextByte() << 8
        value |= nextByte()
    }

    @inline(__always)
    mutating func nextByte() -> UInt32 {
        if pos < end { let b = data[pos]; pos += 1; return UInt32(b) }
        return 0
    }

    @inline(__always)
    mutating func bool(_ prob: Int) -> Bool {
        let split = 1 + (((range - 1) * UInt32(truncatingIfNeeded: prob)) >> 8)
        let big = split << 8
        let r: Bool
        if value >= big { r = true; range -= split; value -= big } else { r = false; range = split }
        if range < 128 {
            let shift = range.leadingZeroBitCount - 24
            range <<= UInt32(shift)
            value <<= UInt32(shift)
            bitCount += shift
            if bitCount >= 8 {
                bitCount -= 8
                value |= nextByte() << UInt32(bitCount)
            }
        }
        return r
    }

    @inline(__always)
    mutating func bit(_ prob: Int) -> Int { bool(prob) ? 1 : 0 }

    mutating func literal(_ n: Int) -> Int {
        var v = 0
        for _ in 0..<n { v = (v << 1) | bit(128) }
        return v
    }

    /// A flag, then (if set) an n-bit magnitude and a sign.
    mutating func maybeSigned(_ n: Int) -> Int {
        if !bool(128) { return 0 }
        let m = literal(n)
        return bool(128) ? -m : m
    }
}

private struct VP8Header {
    var segEnabled = false, segUpdateMap = false, segAbs = false
    var segQ = [Int](repeating: 0, count: 4)
    var segLF = [Int](repeating: 0, count: 4)
    var segProbs = [Int](repeating: 255, count: 3)
    var simple = false
    var level = 0, sharpness = 0
    var lfDelta = false
    var refDelta = [Int](repeating: 0, count: 4)
    var modeDelta = [Int](repeating: 0, count: 4)
    var partitions = 1
    var qIndex = 0
    var qDelta = [Int](repeating: 0, count: 5)   // y1dc, y2dc, y2ac, uvdc, uvac
    var skipEnabled = false, skipProb = 0
}

/// Dequantization factors of one segment.
private struct VP8Quant {
    var y1dc = 0, y1ac = 0, y2dc = 0, y2ac = 0, uvdc = 0, uvac = 0
}

@inline(__always) private func vp8Clamp255(_ v: Int) -> UInt8 { UInt8(v < 0 ? 0 : (v > 255 ? 255 : v)) }
@inline(__always) private func vp8Avg3(_ x: Int, _ y: Int, _ z: Int) -> UInt8 { UInt8(truncatingIfNeeded: (x + y + y + z + 2) >> 2) }
@inline(__always) private func vp8Avg2(_ x: Int, _ y: Int) -> UInt8 { UInt8(truncatingIfNeeded: (x + y + 1) >> 1) }
@inline(__always) private func vp8S8(_ v: Int) -> Int { v < -128 ? -128 : (v > 127 ? 127 : v) }

/// Read one block's tokens (RFC 6386 section 13) into out (zigzag undone,
/// dequantized). Returns whether any token other than an immediate EOB was read.
@inline(__always)
private func vp8ReadCoeffs(_ bd: inout VP8BoolDecoder, _ probs: UnsafePointer<UInt8>, _ type: Int, _ ctx: Int,
                           _ first: Int, _ dcq: Int, _ acq: Int, _ out: UnsafeMutablePointer<Int32>) -> Bool {
    var c = first
    var p = probs + ((type * 8 + vp8Bands[c]) * 3 + ctx) * 11
    if !bd.bool(Int(p[0])) { return false }
    while true {
        while !bd.bool(Int(p[1])) {             // DCT_0
            c += 1
            if c == 16 { return true }
            p = probs + ((type * 8 + vp8Bands[c]) * 3) * 11
        }
        var v: Int
        var nctx = 2
        if !bd.bool(Int(p[2])) { v = 1; nctx = 1 }
        else if !bd.bool(Int(p[3])) {
            if !bd.bool(Int(p[4])) { v = 2 } else { v = 3 + bd.bit(Int(p[5])) }
        } else if !bd.bool(Int(p[6])) {
            if !bd.bool(Int(p[7])) { v = 5 + bd.bit(159) }
            else { v = 7 + 2 * bd.bit(165); v += bd.bit(145) }
        } else {
            let cat: [Int], base: Int
            if !bd.bool(Int(p[8])) {
                if !bd.bool(Int(p[9])) { cat = vp8Cat3; base = 11 } else { cat = vp8Cat4; base = 19 }
            } else {
                if !bd.bool(Int(p[10])) { cat = vp8Cat5; base = 35 } else { cat = vp8Cat6; base = 67 }
            }
            var e = 0
            for pr in cat { e = (e << 1) | bd.bit(pr) }
            v = base + e
        }
        if bd.bool(128) { v = -v }
        out[vp8Zigzag[c]] = Int32(truncatingIfNeeded: v * (c > 0 ? acq : dcq))
        c += 1
        if c == 16 { return true }
        p = probs + ((type * 8 + vp8Bands[c]) * 3 + nctx) * 11
        if !bd.bool(Int(p[0])) { return true }    // EOB
    }
}

/// Inverse DCT of one 4x4 block added to the prediction at dst (stride s).
@inline(__always)
private func vp8IDCTAdd(_ inp: UnsafeMutablePointer<Int32>, _ dst: UnsafeMutablePointer<UInt8>, _ s: Int) {
    var acOnly = false
    for k in 1..<16 where inp[k] != 0 { acOnly = true; break }
    if !acOnly {
        let dc = (Int(inp[0]) + 4) >> 3
        if dc == 0 { return }
        for r in 0..<4 { for c in 0..<4 { dst[r * s + c] = vp8Clamp255(Int(dst[r * s + c]) + dc) } }
        return
    }
    let c1 = 20091, c2 = 35468
    var tmp = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    withUnsafeMutableBytes(of: &tmp) { raw in
        let t = raw.baseAddress!.assumingMemoryBound(to: Int.self)
        for i in 0..<4 {
            let i0 = Int(inp[i]), i4 = Int(inp[4 + i]), i8 = Int(inp[8 + i]), i12 = Int(inp[12 + i])
            let a1 = i0 + i8
            let b1 = i0 - i8
            var t1 = (i4 * c2) >> 16
            var t2 = i12 + ((i12 * c1) >> 16)
            let cc = t1 - t2
            t1 = i4 + ((i4 * c1) >> 16)
            t2 = (i12 * c2) >> 16
            let d1 = t1 + t2
            t[i] = a1 + d1
            t[12 + i] = a1 - d1
            t[4 + i] = b1 + cc
            t[8 + i] = b1 - cc
        }
        for r in 0..<4 {
            let i0 = t[r * 4], i1 = t[r * 4 + 1], i2 = t[r * 4 + 2], i3 = t[r * 4 + 3]
            let a1 = i0 + i2
            let b1 = i0 - i2
            var t1 = (i1 * c2) >> 16
            var t2 = i3 + ((i3 * c1) >> 16)
            let cc = t1 - t2
            t1 = i1 + ((i1 * c1) >> 16)
            t2 = (i3 * c2) >> 16
            let d1 = t1 + t2
            let row = dst + r * s
            row[0] = vp8Clamp255(Int(row[0]) + ((a1 + d1 + 4) >> 3))
            row[3] = vp8Clamp255(Int(row[3]) + ((a1 - d1 + 4) >> 3))
            row[1] = vp8Clamp255(Int(row[1]) + ((b1 + cc + 4) >> 3))
            row[2] = vp8Clamp255(Int(row[2]) + ((b1 - cc + 4) >> 3))
        }
    }
}

/// Inverse WHT of the Y2 block; output k becomes the DC of Y block k.
private func vp8IWHT(_ inp: UnsafeMutablePointer<Int32>, _ coeffs: UnsafeMutablePointer<Int32>) {
    var o = [Int](repeating: 0, count: 16)
    for i in 0..<4 {
        let a1 = Int(inp[i]) + Int(inp[12 + i])
        let b1 = Int(inp[4 + i]) + Int(inp[8 + i])
        let c1 = Int(inp[4 + i]) - Int(inp[8 + i])
        let d1 = Int(inp[i]) - Int(inp[12 + i])
        o[i] = a1 + b1
        o[4 + i] = c1 + d1
        o[8 + i] = a1 - b1
        o[12 + i] = d1 - c1
    }
    for r in 0..<4 {
        let a1 = o[r * 4] + o[r * 4 + 3]
        let b1 = o[r * 4 + 1] + o[r * 4 + 2]
        let c1 = o[r * 4 + 1] - o[r * 4 + 2]
        let d1 = o[r * 4] - o[r * 4 + 3]
        coeffs[(r * 4) * 16] = Int32(truncatingIfNeeded: (a1 + b1 + 3) >> 3)
        coeffs[(r * 4 + 1) * 16] = Int32(truncatingIfNeeded: (c1 + d1 + 3) >> 3)
        coeffs[(r * 4 + 2) * 16] = Int32(truncatingIfNeeded: (a1 - b1 + 3) >> 3)
        coeffs[(r * 4 + 3) * 16] = Int32(truncatingIfNeeded: (d1 - c1 + 3) >> 3)
    }
}

/// Predict one 4x4 subblock at w (stride s) from its edges in the buffer:
/// the row above (with 4 above-right pixels) and the column to the left.
private func vp8PredictSub(_ w: UnsafeMutablePointer<UInt8>, _ s: Int, _ mode: Int) {
    let top = w - s
    let p = Int(top[-1])
    let a0 = Int(top[0]), a1 = Int(top[1]), a2 = Int(top[2]), a3 = Int(top[3])
    let a4 = Int(top[4]), a5 = Int(top[5]), a6 = Int(top[6]), a7 = Int(top[7])
    let l0 = Int(w[-1]), l1 = Int(w[s - 1]), l2 = Int(w[2 * s - 1]), l3 = Int(w[3 * s - 1])
    @inline(__always) func put(_ r: Int, _ c: Int, _ v: UInt8) { w[r * s + c] = v }
    switch mode {
    case vp8BDC:
        let v = UInt8(truncatingIfNeeded: (a0 + a1 + a2 + a3 + l0 + l1 + l2 + l3 + 4) >> 3)
        for r in 0..<4 { for c in 0..<4 { put(r, c, v) } }
    case vp8BTM:
        for r in 0..<4 {
            let l = Int(w[r * s - 1]) - p
            for c in 0..<4 { put(r, c, vp8Clamp255(l + Int(top[c]))) }
        }
    case vp8BVE:
        let v0 = vp8Avg3(p, a0, a1), v1 = vp8Avg3(a0, a1, a2), v2 = vp8Avg3(a1, a2, a3), v3 = vp8Avg3(a2, a3, a4)
        for r in 0..<4 { put(r, 0, v0); put(r, 1, v1); put(r, 2, v2); put(r, 3, v3) }
    case vp8BHE:
        let h0 = vp8Avg3(p, l0, l1), h1 = vp8Avg3(l0, l1, l2), h2 = vp8Avg3(l1, l2, l3), h3 = vp8Avg3(l2, l3, l3)
        for c in 0..<4 { put(0, c, h0); put(1, c, h1); put(2, c, h2); put(3, c, h3) }
    case vp8BLD:
        put(0, 0, vp8Avg3(a0, a1, a2))
        let x1 = vp8Avg3(a1, a2, a3); put(0, 1, x1); put(1, 0, x1)
        let x2 = vp8Avg3(a2, a3, a4); put(0, 2, x2); put(1, 1, x2); put(2, 0, x2)
        let x3 = vp8Avg3(a3, a4, a5); put(0, 3, x3); put(1, 2, x3); put(2, 1, x3); put(3, 0, x3)
        let x4 = vp8Avg3(a4, a5, a6); put(1, 3, x4); put(2, 2, x4); put(3, 1, x4)
        let x5 = vp8Avg3(a5, a6, a7); put(2, 3, x5); put(3, 2, x5)
        put(3, 3, vp8Avg3(a6, a7, a7))
    case vp8BRD:
        put(3, 0, vp8Avg3(l3, l2, l1))
        let x1 = vp8Avg3(l2, l1, l0); put(3, 1, x1); put(2, 0, x1)
        let x2 = vp8Avg3(l1, l0, p); put(3, 2, x2); put(2, 1, x2); put(1, 0, x2)
        let x3 = vp8Avg3(l0, p, a0); put(3, 3, x3); put(2, 2, x3); put(1, 1, x3); put(0, 0, x3)
        let x4 = vp8Avg3(p, a0, a1); put(2, 3, x4); put(1, 2, x4); put(0, 1, x4)
        let x5 = vp8Avg3(a0, a1, a2); put(1, 3, x5); put(0, 2, x5)
        put(0, 3, vp8Avg3(a1, a2, a3))
    case vp8BVR:
        put(3, 0, vp8Avg3(l2, l1, l0))
        put(2, 0, vp8Avg3(l1, l0, p))
        let x1 = vp8Avg3(l0, p, a0); put(3, 1, x1); put(1, 0, x1)
        let x2 = vp8Avg2(p, a0); put(2, 1, x2); put(0, 0, x2)
        let x3 = vp8Avg3(p, a0, a1); put(3, 2, x3); put(1, 1, x3)
        let x4 = vp8Avg2(a0, a1); put(2, 2, x4); put(0, 1, x4)
        let x5 = vp8Avg3(a0, a1, a2); put(3, 3, x5); put(1, 2, x5)
        let x6 = vp8Avg2(a1, a2); put(2, 3, x6); put(0, 2, x6)
        put(1, 3, vp8Avg3(a1, a2, a3))
        put(0, 3, vp8Avg2(a2, a3))
    case vp8BVL:
        put(0, 0, vp8Avg2(a0, a1))
        put(1, 0, vp8Avg3(a0, a1, a2))
        let x1 = vp8Avg2(a1, a2); put(2, 0, x1); put(0, 1, x1)
        let x2 = vp8Avg3(a1, a2, a3); put(1, 1, x2); put(3, 0, x2)
        let x3 = vp8Avg2(a2, a3); put(2, 1, x3); put(0, 2, x3)
        let x4 = vp8Avg3(a2, a3, a4); put(3, 1, x4); put(1, 2, x4)
        let x5 = vp8Avg2(a3, a4); put(2, 2, x5); put(0, 3, x5)
        let x6 = vp8Avg3(a3, a4, a5); put(3, 2, x6); put(1, 3, x6)
        put(2, 3, vp8Avg3(a4, a5, a6))
        put(3, 3, vp8Avg3(a5, a6, a7))
    case vp8BHD:
        put(3, 0, vp8Avg2(l3, l2))
        put(3, 1, vp8Avg3(l3, l2, l1))
        let x1 = vp8Avg2(l2, l1); put(2, 0, x1); put(3, 2, x1)
        let x2 = vp8Avg3(l2, l1, l0); put(2, 1, x2); put(3, 3, x2)
        let x3 = vp8Avg2(l1, l0); put(2, 2, x3); put(1, 0, x3)
        let x4 = vp8Avg3(l1, l0, p); put(2, 3, x4); put(1, 1, x4)
        let x5 = vp8Avg2(l0, p); put(1, 2, x5); put(0, 0, x5)
        let x6 = vp8Avg3(l0, p, a0); put(1, 3, x6); put(0, 1, x6)
        put(0, 2, vp8Avg3(p, a0, a1))
        put(0, 3, vp8Avg3(a0, a1, a2))
    default:    // B_HU_PRED
        put(0, 0, vp8Avg2(l0, l1))
        put(0, 1, vp8Avg3(l0, l1, l2))
        let x1 = vp8Avg2(l1, l2); put(0, 2, x1); put(1, 0, x1)
        let x2 = vp8Avg3(l1, l2, l3); put(0, 3, x2); put(1, 1, x2)
        let x3 = vp8Avg2(l2, l3); put(1, 2, x3); put(2, 0, x3)
        let x4 = vp8Avg3(l2, l3, l3); put(1, 3, x4); put(2, 1, x4)
        let v = UInt8(truncatingIfNeeded: l3)
        put(2, 2, v); put(2, 3, v); put(3, 0, v); put(3, 1, v); put(3, 2, v); put(3, 3, v)
    }
}

/// 16x16 or 8x8 whole-block prediction (DC, V, H, TM) at w with stride s;
/// the edge row/column are already in the buffer. DC uses only the edges
/// inside the frame (haveAbove/haveLeft), per RFC 6386 section 12.2.
private func vp8PredictBlock(_ w: UnsafeMutablePointer<UInt8>, _ s: Int, _ n: Int, _ mode: Int,
                             _ haveAbove: Bool, _ haveLeft: Bool) {
    let top = w - s
    switch mode {
    case vp8V:
        for r in 0..<n { for c in 0..<n { w[r * s + c] = top[c] } }
    case vp8H:
        for r in 0..<n { let v = w[r * s - 1]; for c in 0..<n { w[r * s + c] = v } }
    case vp8TM:
        let p = Int(top[-1])
        for r in 0..<n {
            let l = Int(w[r * s - 1]) - p
            for c in 0..<n { w[r * s + c] = vp8Clamp255(l + Int(top[c])) }
        }
    default:
        let shift = n == 16 ? 4 : 3
        var v = 128
        if haveAbove || haveLeft {
            var sum = 0
            if haveAbove { for c in 0..<n { sum += Int(top[c]) } }
            if haveLeft { for r in 0..<n { sum += Int(w[r * s - 1]) } }
            let sh = shift + (haveAbove && haveLeft ? 1 : 0)
            v = (sum + (1 << (sh - 1))) >> sh
        }
        let b = UInt8(truncatingIfNeeded: v)
        for r in 0..<n { for c in 0..<n { w[r * s + c] = b } }
    }
}

// MARK: loop filter (RFC 6386 section 15; arithmetic as in the reference decoder)

@inline(__always)
private func vp8FilterCommon(_ p: UnsafeMutablePointer<UInt8>, _ st: Int, _ outer: Bool) {
    let p1 = Int(p[-2 * st]), p0 = Int(p[-st]), q0 = Int(p[0]), q1 = Int(p[st])
    var a = 3 * (q0 - p0)
    if outer { a += vp8S8(p1 - q1) }
    a = vp8S8(a)
    let f1 = min(a + 4, 127) >> 3
    let f2 = min(a + 3, 127) >> 3
    p[-st] = vp8Clamp255(p0 + f2)
    p[0] = vp8Clamp255(q0 - f1)
    if !outer {
        let a2 = (f1 + 1) >> 1
        p[-2 * st] = vp8Clamp255(p1 + a2)
        p[st] = vp8Clamp255(q1 - a2)
    }
}

@inline(__always)
private func vp8SimpleThreshold(_ p: UnsafeMutablePointer<UInt8>, _ st: Int, _ limit: Int) -> Bool {
    abs(Int(p[-st]) - Int(p[0])) * 2 + (abs(Int(p[-2 * st]) - Int(p[st])) >> 1) <= limit
}

@inline(__always)
private func vp8NormalThreshold(_ p: UnsafeMutablePointer<UInt8>, _ st: Int, _ e: Int, _ i: Int) -> Bool {
    if !vp8SimpleThreshold(p, st, 2 * e + i) { return false }
    let p3 = Int(p[-4 * st]), p2 = Int(p[-3 * st]), p1 = Int(p[-2 * st]), p0 = Int(p[-st])
    let q0 = Int(p[0]), q1 = Int(p[st]), q2 = Int(p[2 * st]), q3 = Int(p[3 * st])
    return abs(p3 - p2) <= i && abs(p2 - p1) <= i && abs(p1 - p0) <= i
        && abs(q3 - q2) <= i && abs(q2 - q1) <= i && abs(q1 - q0) <= i
}

@inline(__always)
private func vp8HEV(_ p: UnsafeMutablePointer<UInt8>, _ st: Int, _ t: Int) -> Bool {
    abs(Int(p[-2 * st]) - Int(p[-st])) > t || abs(Int(p[st]) - Int(p[0])) > t
}

/// Filter `count` segments across an edge: st steps across the edge, along
/// steps between segments.
private func vp8FilterMBEdge(_ p: UnsafeMutablePointer<UInt8>, _ st: Int, _ along: Int, _ count: Int,
                             _ e: Int, _ i: Int, _ hev: Int) {
    for k in 0..<count {
        let q = p + k * along
        if !vp8NormalThreshold(q, st, e, i) { continue }
        if vp8HEV(q, st, hev) { vp8FilterCommon(q, st, true); continue }
        let p2 = Int(q[-3 * st]), p1 = Int(q[-2 * st]), p0 = Int(q[-st])
        let q0 = Int(q[0]), q1 = Int(q[st]), q2 = Int(q[2 * st])
        let w = vp8S8(vp8S8(p1 - q1) + 3 * (q0 - p0))
        var a = vp8S8((27 * w + 63) >> 7)
        q[-st] = vp8Clamp255(p0 + a); q[0] = vp8Clamp255(q0 - a)
        a = vp8S8((18 * w + 63) >> 7)
        q[-2 * st] = vp8Clamp255(p1 + a); q[st] = vp8Clamp255(q1 - a)
        a = vp8S8((9 * w + 63) >> 7)
        q[-3 * st] = vp8Clamp255(p2 + a); q[2 * st] = vp8Clamp255(q2 - a)
    }
}

private func vp8FilterSubEdge(_ p: UnsafeMutablePointer<UInt8>, _ st: Int, _ along: Int, _ count: Int,
                              _ e: Int, _ i: Int, _ hev: Int) {
    for k in 0..<count {
        let q = p + k * along
        if vp8NormalThreshold(q, st, e, i) { vp8FilterCommon(q, st, vp8HEV(q, st, hev)) }
    }
}

private func vp8FilterSimple(_ p: UnsafeMutablePointer<UInt8>, _ st: Int, _ along: Int, _ limit: Int) {
    for k in 0..<16 {
        let q = p + k * along
        if vp8SimpleThreshold(q, st, limit) { vp8FilterCommon(q, st, true) }
    }
}

struct VP8Decoder {
    /// Decode a VP8 key frame (a 'VP8 ' chunk payload) to opaque pixels.
    static func decode(_ d: [UInt8], _ start: Int, _ end0: Int, maxBytes: Int) throws(ImageError) -> ImageBitmap {
        let end = min(end0, d.count)
        guard end - start >= 10 else { throw ImageError.truncated }
        let raw = Int(d[start]) | Int(d[start + 1]) << 8 | Int(d[start + 2]) << 16
        if raw & 1 != 0 { throw ImageError.unsupported }            // inter frame
        let part0Size = raw >> 5
        guard d[start + 3] == 0x9d, d[start + 4] == 0x01, d[start + 5] == 0x2a else { throw ImageError.malformed }
        let width = (Int(d[start + 6]) | Int(d[start + 7]) << 8) & 0x3fff
        let height = (Int(d[start + 8]) | Int(d[start + 9]) << 8) & 0x3fff
        guard width > 0, height > 0 else { throw ImageError.malformed }
        guard imageSizeOK(width, height, maxBytes) else { throw ImageError.tooLarge }
        let p0Start = start + 10
        guard part0Size <= end - p0Start else { throw ImageError.truncated }
        var bd = VP8BoolDecoder(d, p0Start, p0Start + part0Size)

        // Frame header (RFC 6386 sections 9.2-9.11, 19.2).
        var hd = VP8Header()
        _ = bd.literal(2)          // color space, clamping type
        hd.segEnabled = bd.bool(128)
        if hd.segEnabled {
            hd.segUpdateMap = bd.bool(128)
            let updateData = bd.bool(128)
            if updateData {
                hd.segAbs = bd.bool(128)
                for i in 0..<4 { hd.segQ[i] = bd.maybeSigned(7) }
                for i in 0..<4 { hd.segLF[i] = bd.maybeSigned(6) }
            }
            if hd.segUpdateMap {
                for i in 0..<3 { hd.segProbs[i] = bd.bool(128) ? bd.literal(8) : 255 }
            }
        }
        hd.simple = bd.bool(128)
        hd.level = bd.literal(6)
        hd.sharpness = bd.literal(3)
        hd.lfDelta = bd.bool(128)
        if hd.lfDelta && bd.bool(128) {
            for i in 0..<4 { hd.refDelta[i] = bd.maybeSigned(6) }
            for i in 0..<4 { hd.modeDelta[i] = bd.maybeSigned(6) }
        }
        hd.partitions = 1 << bd.literal(2)
        hd.qIndex = bd.literal(7)
        for i in 0..<5 { hd.qDelta[i] = bd.maybeSigned(4) }
        _ = bd.bool(128)           // refresh_entropy_probs: irrelevant for one frame
        var probs = webpVP8DefaultCoeffProbs
        for i in 0..<probs.count where bd.bool(Int(webpVP8CoeffUpdateProbs[i])) {
            probs[i] = UInt8(bd.literal(8))
        }
        hd.skipEnabled = bd.bool(128)
        if hd.skipEnabled { hd.skipProb = bd.literal(8) }

        // Token partitions: 3-byte sizes, then the data (sizes clamped to
        // what is there; a short partition decodes as zeros).
        var pstart = p0Start + part0Size
        let sizesLen = 3 * (hd.partitions - 1)
        guard end - pstart >= sizesLen else { throw ImageError.truncated }
        var parts: [VP8BoolDecoder] = []
        var dataPos = pstart + sizesLen
        for i in 0..<hd.partitions {
            var sz: Int
            if i < hd.partitions - 1 {
                sz = Int(d[pstart]) | Int(d[pstart + 1]) << 8 | Int(d[pstart + 2]) << 16
                pstart += 3
            } else { sz = end - dataPos }
            sz = max(0, min(sz, end - dataPos))
            parts.append(VP8BoolDecoder(d, dataPos, dataPos + sz))
            dataPos += sz
        }

        // Dequantization factors per segment (RFC 6386 section 14.1, 20.4).
        var quants: [VP8Quant] = []
        for s in 0..<4 {
            var q = hd.qIndex
            if hd.segEnabled { q = hd.segAbs ? hd.segQ[s] : q + hd.segQ[s] }
            func dcq(_ v: Int) -> Int { Int(webpVP8DcQ[max(0, min(127, v))]) }
            func acq(_ v: Int) -> Int { Int(webpVP8AcQ[max(0, min(127, v))]) }
            var f = VP8Quant()
            f.y1dc = dcq(q + hd.qDelta[0])
            f.y1ac = acq(q)
            f.y2dc = dcq(q + hd.qDelta[1]) * 2
            f.y2ac = max(8, acq(q + hd.qDelta[2]) * 155 / 100)
            f.uvdc = min(132, dcq(q + hd.qDelta[3]))
            f.uvac = acq(q + hd.qDelta[4])
            quants.append(f)
        }

        let mbw = (width + 15) >> 4, mbh = (height + 15) >> 4
        let ys = mbw * 16, cs = mbw * 8
        var yPlane = [UInt8](repeating: 0, count: ys * mbh * 16)
        var uPlane = [UInt8](repeating: 0, count: cs * mbh * 8)
        var vPlane = [UInt8](repeating: 0, count: cs * mbh * 8)
        var mbLevel = [UInt8](repeating: 0, count: mbw * mbh)
        var mbInner = [Bool](repeating: false, count: mbw * mbh)
        var aboveB = [UInt8](repeating: 0, count: mbw * 4)
        var aboveNz = [UInt8](repeating: 0, count: mbw * 9)
        var leftB = [UInt8](repeating: 0, count: 4)
        var leftNz = [UInt8](repeating: 0, count: 9)
        var bmodes = [Int](repeating: 0, count: 16)
        var coeffs = [Int32](repeating: 0, count: 25 * 16)
        // Work buffers with a one-pixel top/left border: Y is 1+16+4 wide
        // (above-right pixels), chroma 1+8.
        let WS = 32, CS = 16
        var yw = [UInt8](repeating: 0, count: WS * 17)
        var uw = [UInt8](repeating: 0, count: CS * 9)
        var vw = [UInt8](repeating: 0, count: CS * 9)
        let implied: [UInt8] = [UInt8(vp8BDC), UInt8(vp8BVE), UInt8(vp8BHE), UInt8(vp8BTM)]

        probs.withUnsafeBufferPointer { pb in
        coeffs.withUnsafeMutableBufferPointer { cfb in
        yw.withUnsafeMutableBufferPointer { ywb in
        uw.withUnsafeMutableBufferPointer { uwb in
        vw.withUnsafeMutableBufferPointer { vwb in
        yPlane.withUnsafeMutableBufferPointer { ypb in
        uPlane.withUnsafeMutableBufferPointer { upb in
        vPlane.withUnsafeMutableBufferPointer { vpb in
            let pr = pb.baseAddress!, cf = cfb.baseAddress!
            let Y = ypb.baseAddress!, U = upb.baseAddress!, V = vpb.baseAddress!
            let yo = ywb.baseAddress! + WS + 1, uo = uwb.baseAddress! + CS + 1, vo = vwb.baseAddress! + CS + 1
            for mby in 0..<mbh {
                for k in 0..<4 { leftB[k] = 0 }
                for k in 0..<9 { leftNz[k] = 0 }
                let pi = mby & (hd.partitions - 1)
                for mbx in 0..<mbw {
                    // Macroblock header (first partition).
                    var seg = 0
                    if hd.segUpdateMap {
                        seg = bd.bool(hd.segProbs[0]) ? 2 + bd.bit(hd.segProbs[2]) : bd.bit(hd.segProbs[1])
                    }
                    let skip = hd.skipEnabled ? bd.bool(hd.skipProb) : false
                    var ymode: Int
                    if !bd.bool(145) { ymode = vp8B }
                    else if !bd.bool(156) { ymode = bd.bool(163) ? vp8V : vp8DC }
                    else { ymode = bd.bool(128) ? vp8TM : vp8H }
                    if ymode == vp8B {
                        for sb in 0..<16 {
                            let a = sb < 4 ? Int(aboveB[mbx * 4 + sb]) : bmodes[sb - 4]
                            let l = (sb & 3) == 0 ? Int(leftB[sb >> 2]) : bmodes[sb - 1]
                            let base = (a * 10 + l) * 9
                            var i = 0
                            repeat {
                                i = Int(vp8BModeTree[i + bd.bit(Int(webpVP8KfBModeProbs[base + (i >> 1)]))])
                            } while i > 0
                            bmodes[sb] = -i
                        }
                        for k in 0..<4 {
                            aboveB[mbx * 4 + k] = UInt8(bmodes[12 + k])
                            leftB[k] = UInt8(bmodes[k * 4 + 3])
                        }
                    } else {
                        for k in 0..<4 { aboveB[mbx * 4 + k] = implied[ymode]; leftB[k] = implied[ymode] }
                    }
                    let uvmode = !bd.bool(142) ? vp8DC : (!bd.bool(114) ? vp8V : (!bd.bool(183) ? vp8H : vp8TM))

                    // Residual tokens.
                    for k in 0..<(25 * 16) { cf[k] = 0 }
                    var nonzero = false
                    let q = quants[hd.segEnabled ? seg : 0]
                    let an = mbx * 9
                    if !skip {
                        var firstY = 0, ytype = 3
                        if ymode != vp8B {
                            let ctx = Int(leftNz[8]) + Int(aboveNz[an + 8])
                            let nz = vp8ReadCoeffs(&parts[pi], pr, 1, ctx, 0, q.y2dc, q.y2ac, cf + 384)
                            leftNz[8] = nz ? 1 : 0; aboveNz[an + 8] = leftNz[8]
                            if nz { nonzero = true; vp8IWHT(cf + 384, cf) }
                            firstY = 1; ytype = 0
                        }
                        for sb in 0..<16 {
                            let ctx = Int(leftNz[sb >> 2]) + Int(aboveNz[an + (sb & 3)])
                            let nz = vp8ReadCoeffs(&parts[pi], pr, ytype, ctx, firstY, q.y1dc, q.y1ac, cf + sb * 16)
                            let v: UInt8 = nz ? 1 : 0
                            leftNz[sb >> 2] = v; aboveNz[an + (sb & 3)] = v
                            if nz { nonzero = true }
                        }
                        for b in 0..<8 {
                            let base = b < 4 ? 4 : 6
                            let i = b & 3
                            let ctx = Int(leftNz[base + (i >> 1)]) + Int(aboveNz[an + base + (i & 1)])
                            let nz = vp8ReadCoeffs(&parts[pi], pr, 2, ctx, 0, q.uvdc, q.uvac, cf + (16 + b) * 16)
                            let v: UInt8 = nz ? 1 : 0
                            leftNz[base + (i >> 1)] = v; aboveNz[an + base + (i & 1)] = v
                            if nz { nonzero = true }
                        }
                    } else {
                        for k in 0..<8 { leftNz[k] = 0; aboveNz[an + k] = 0 }
                        if ymode != vp8B { leftNz[8] = 0; aboveNz[an + 8] = 0 }
                    }

                    // Loop filter strength (RFC 6386 section 20.6).
                    var lvl = hd.level
                    if hd.segEnabled { lvl = hd.segAbs ? hd.segLF[seg] : lvl + hd.segLF[seg] }
                    lvl = max(0, min(63, lvl))
                    if hd.lfDelta {
                        lvl += hd.refDelta[0]
                        if ymode == vp8B { lvl += hd.modeDelta[0] }
                        lvl = max(0, min(63, lvl))
                    }
                    mbLevel[mby * mbw + mbx] = UInt8(lvl)
                    mbInner[mby * mbw + mbx] = ymode == vp8B || nonzero

                    // Edges into the work buffers (RFC 6386 section 12).
                    let x0 = mbx * 16, y0 = mby * 16
                    if mby == 0 {
                        for c in -1..<20 { yo[-WS + c] = 127 }
                        for c in -1..<8 { uo[-CS + c] = 127; vo[-CS + c] = 127 }
                    } else {
                        let ya = Y + (y0 - 1) * ys + x0
                        for c in 0..<16 { yo[-WS + c] = ya[c] }
                        let last = mbx == mbw - 1
                        for c in 16..<20 { yo[-WS + c] = last ? ya[15] : ya[c] }
                        yo[-WS - 1] = mbx == 0 ? 129 : ya[-1]
                        let ua = U + (mby * 8 - 1) * cs + mbx * 8, va = V + (mby * 8 - 1) * cs + mbx * 8
                        for c in 0..<8 { uo[-CS + c] = ua[c]; vo[-CS + c] = va[c] }
                        uo[-CS - 1] = mbx == 0 ? 129 : ua[-1]
                        vo[-CS - 1] = mbx == 0 ? 129 : va[-1]
                    }
                    if mbx == 0 {
                        for r in 0..<16 { yo[r * WS - 1] = 129 }
                        for r in 0..<8 { uo[r * CS - 1] = 129; vo[r * CS - 1] = 129 }
                    } else {
                        for r in 0..<16 { yo[r * WS - 1] = Y[(y0 + r) * ys + x0 - 1] }
                        for r in 0..<8 {
                            uo[r * CS - 1] = U[(mby * 8 + r) * cs + mbx * 8 - 1]
                            vo[r * CS - 1] = V[(mby * 8 + r) * cs + mbx * 8 - 1]
                        }
                    }

                    // Prediction and residue.
                    if ymode == vp8B {
                        for r in stride(from: 3, to: 12, by: 4) { for c in 16..<20 { yo[r * WS + c] = yo[-WS + c] } }
                        for sb in 0..<16 {
                            let w = yo + (sb >> 2) * 4 * WS + (sb & 3) * 4
                            vp8PredictSub(w, WS, bmodes[sb])
                            if nonzero { vp8IDCTAdd(cf + sb * 16, w, WS) }
                        }
                    } else {
                        vp8PredictBlock(yo, WS, 16, ymode, mby > 0, mbx > 0)
                        if nonzero {
                            for sb in 0..<16 { vp8IDCTAdd(cf + sb * 16, yo + (sb >> 2) * 4 * WS + (sb & 3) * 4, WS) }
                        }
                    }
                    vp8PredictBlock(uo, CS, 8, uvmode, mby > 0, mbx > 0)
                    vp8PredictBlock(vo, CS, 8, uvmode, mby > 0, mbx > 0)
                    if nonzero {
                        for b in 0..<4 {
                            let off = (b >> 1) * 4 * CS + (b & 1) * 4
                            vp8IDCTAdd(cf + (16 + b) * 16, uo + off, CS)
                            vp8IDCTAdd(cf + (20 + b) * 16, vo + off, CS)
                        }
                    }
                    for r in 0..<16 { for c in 0..<16 { Y[(y0 + r) * ys + x0 + c] = yo[r * WS + c] } }
                    for r in 0..<8 {
                        for c in 0..<8 {
                            U[(mby * 8 + r) * cs + mbx * 8 + c] = uo[r * CS + c]
                            V[(mby * 8 + r) * cs + mbx * 8 + c] = vo[r * CS + c]
                        }
                    }
                }
            }

            // Loop filter, macroblocks in raster order.
            if hd.level != 0 {
                for mby in 0..<mbh {
                    for mbx in 0..<mbw {
                        let lvl = Int(mbLevel[mby * mbw + mbx])
                        if lvl == 0 { continue }
                        var il = lvl
                        if hd.sharpness > 0 {
                            il >>= hd.sharpness > 4 ? 2 : 1
                            if il > 9 - hd.sharpness { il = 9 - hd.sharpness }
                        }
                        if il < 1 { il = 1 }
                        let hev = lvl >= 40 ? 2 : (lvl >= 15 ? 1 : 0)
                        let inner = mbInner[mby * mbw + mbx]
                        let yp = Y + mby * 16 * ys + mbx * 16
                        if hd.simple {
                            let mbLimit = (lvl + 2) * 2 + il, bLimit = lvl * 2 + il
                            if mbx > 0 { vp8FilterSimple(yp, 1, ys, mbLimit) }
                            if inner { for k in stride(from: 4, to: 16, by: 4) { vp8FilterSimple(yp + k, 1, ys, bLimit) } }
                            if mby > 0 { vp8FilterSimple(yp, ys, 1, mbLimit) }
                            if inner { for k in stride(from: 4, to: 16, by: 4) { vp8FilterSimple(yp + k * ys, ys, 1, bLimit) } }
                            continue
                        }
                        let up = U + mby * 8 * cs + mbx * 8, vp = V + mby * 8 * cs + mbx * 8
                        if mbx > 0 {
                            vp8FilterMBEdge(yp, 1, ys, 16, lvl + 2, il, hev)
                            vp8FilterMBEdge(up, 1, cs, 8, lvl + 2, il, hev)
                            vp8FilterMBEdge(vp, 1, cs, 8, lvl + 2, il, hev)
                        }
                        if inner {
                            for k in stride(from: 4, to: 16, by: 4) { vp8FilterSubEdge(yp + k, 1, ys, 16, lvl, il, hev) }
                            vp8FilterSubEdge(up + 4, 1, cs, 8, lvl, il, hev)
                            vp8FilterSubEdge(vp + 4, 1, cs, 8, lvl, il, hev)
                        }
                        if mby > 0 {
                            vp8FilterMBEdge(yp, ys, 1, 16, lvl + 2, il, hev)
                            vp8FilterMBEdge(up, cs, 1, 8, lvl + 2, il, hev)
                            vp8FilterMBEdge(vp, cs, 1, 8, lvl + 2, il, hev)
                        }
                        if inner {
                            for k in stride(from: 4, to: 16, by: 4) { vp8FilterSubEdge(yp + k * ys, ys, 1, 16, lvl, il, hev) }
                            vp8FilterSubEdge(up + 4 * cs, cs, 1, 8, lvl, il, hev)
                            vp8FilterSubEdge(vp + 4 * cs, cs, 1, 8, lvl, il, hev)
                        }
                    }
                }
            }
        }}}}}}}}

        let px = vp8ToRGB(yPlane, ys, uPlane, vPlane, cs, width, height)
        return ImageBitmap(width: width, height: height, pixels: px, opaque: true)
    }
}

/// YUV 4:2:0 (BT.601, studio range) to 0xFFRRGGBB, chroma upsampled with
/// the 9-3-3-1 triangle filter (each chroma sample centered between two luma
/// samples; edges replicated).
func vp8ToRGB(_ yp: [UInt8], _ ys: Int, _ up: [UInt8], _ vp: [UInt8], _ cs: Int, _ w: Int, _ h: Int) -> [UInt32] {
    var out = [UInt32](repeating: 0, count: w * h)
    let cw = (w + 1) >> 1, ch = (h + 1) >> 1
    var uRow = [Int](repeating: 0, count: w)
    var vRow = [Int](repeating: 0, count: w)
    for y in 0..<h {
        let cy0 = y >> 1
        let cy1 = (y & 1) == 0 ? max(0, cy0 - 1) : min(ch - 1, cy0 + 1)
        let r0 = cy0 * cs, r1 = cy1 * cs
        for x in 0..<w {
            let cx0 = x >> 1
            let cx1 = (x & 1) == 0 ? max(0, cx0 - 1) : min(cw - 1, cx0 + 1)
            uRow[x] = (9 * Int(up[r0 + cx0]) + 3 * Int(up[r0 + cx1]) + 3 * Int(up[r1 + cx0]) + Int(up[r1 + cx1]) + 8) >> 4
            vRow[x] = (9 * Int(vp[r0 + cx0]) + 3 * Int(vp[r0 + cx1]) + 3 * Int(vp[r1 + cx0]) + Int(vp[r1 + cx1]) + 8) >> 4
        }
        let yr = y * ys, o = y * w
        for x in 0..<w {
            let c = 76309 * (Int(yp[yr + x]) - 16) + 32768
            let u = uRow[x] - 128, v = vRow[x] - 128
            let r = (c + 104597 * v) >> 16
            let g = (c - 25675 * u - 53279 * v) >> 16
            let b = (c + 132201 * u) >> 16
            out[o + x] = 0xff00_0000 | UInt32(vp8Clamp255(r)) << 16 | UInt32(vp8Clamp255(g)) << 8 | UInt32(vp8Clamp255(b))
        }
    }
    return out
}
