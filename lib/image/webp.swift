// WebP container (RFC 9649 section 2): the RIFF header and the simple lossy
// ('VP8 '), simple lossless ('VP8L') and extended ('VP8X') layouts. In the
// extended layout an 'ALPH' chunk gives a lossy image its alpha (raw or
// VP8L-compressed, with the horizontal/vertical/gradient filters undone);
// ICCP, EXIF, XMP and unknown chunks are skipped. Animated files
// ('ANIM'/'ANMF') decode to their FIRST FRAME only, placed at its offset on
// a transparent canvas of the VP8X size (no animation, no background color).
//
// The codecs are in webp_lossless.swift (VP8L) and webp_lossy.swift (VP8).

private func webpLE32(_ d: [UInt8], _ i: Int) -> Int {
    Int(d[i]) | Int(d[i + 1]) << 8 | Int(d[i + 2]) << 16 | Int(d[i + 3]) << 24
}

private func webpLE24(_ d: [UInt8], _ i: Int) -> Int {
    Int(d[i]) | Int(d[i + 1]) << 8 | Int(d[i + 2]) << 16
}

private func webpTag(_ s: StaticString) -> Int {
    let p = s.utf8Start
    return Int(p[0]) | Int(p[1]) << 8 | Int(p[2]) << 16 | Int(p[3]) << 24
}

private struct WebPChunk {
    let tag: Int
    let start: Int      // payload
    let end: Int        // payload end (clamped to the data)
}

/// The chunks in d[from..<to]; a chunk running past `to` is clamped (and
/// is the last one).
private func webpChunks(_ d: [UInt8], _ from: Int, _ to: Int) -> [WebPChunk] {
    var out: [WebPChunk] = []
    var p = from
    while p + 8 <= to && out.count < 4096 {
        let tag = webpLE32(d, p)
        let size = webpLE32(d, p + 4)
        let s = p + 8
        let e = size > to - s ? to : s + size
        out.append(WebPChunk(tag: tag, start: s, end: e))
        if e >= to { break }
        p = e + (size & 1)
    }
    return out
}

struct WebPDecoder {
    static func decode(_ d: [UInt8], maxBytes: Int) throws(ImageError) -> ImageBitmap {
        guard imageSniff(d) == .webp else { throw ImageError.unknownFormat }
        let riffSize = webpLE32(d, 4)
        let end = riffSize >= 4 && riffSize <= d.count - 8 ? 8 + riffSize : d.count
        let chunks = webpChunks(d, 12, end)
        guard let first = chunks.first else { throw ImageError.truncated }
        if first.tag == webpTag("VP8 ") { return try VP8Decoder.decode(d, first.start, first.end, maxBytes: maxBytes) }
        if first.tag == webpTag("VP8L") { return try WebPLossless.decode(d, first.start, first.end, maxBytes: maxBytes) }
        guard first.tag == webpTag("VP8X") else { throw ImageError.malformed }
        guard first.end - first.start >= 10 else { throw ImageError.truncated }
        let flags = d[first.start]
        let canvasW = webpLE24(d, first.start + 4) + 1
        let canvasH = webpLE24(d, first.start + 7) + 1
        if flags & 0x02 != 0 {
            // Animated: the first ANMF frame on a transparent canvas.
            guard imageSizeOK(canvasW, canvasH, maxBytes) else { throw ImageError.tooLarge }
            for c in chunks where c.tag == webpTag("ANMF") {
                guard c.end - c.start >= 16 else { throw ImageError.truncated }
                let fx = webpLE24(d, c.start) * 2, fy = webpLE24(d, c.start + 3) * 2
                let frame = try decodeFrame(d, webpChunks(d, c.start + 16, c.end), maxBytes: maxBytes)
                var px = [UInt32](repeating: 0, count: canvasW * canvasH)
                let x1 = min(canvasW, fx + frame.width), y1 = min(canvasH, fy + frame.height)
                if fx < x1 && fy < y1 {
                    for y in fy..<y1 {
                        for x in fx..<x1 { px[y * canvasW + x] = frame.pixels[(y - fy) * frame.width + (x - fx)] }
                    }
                }
                let opaque = frame.opaque && fx == 0 && fy == 0 && frame.width >= canvasW && frame.height >= canvasH
                return ImageBitmap(width: canvasW, height: canvasH, pixels: px, opaque: opaque)
            }
            throw ImageError.malformed
        }
        return try decodeFrame(d, Array(chunks.dropFirst()), maxBytes: maxBytes)
    }

    /// An optional ALPH chunk followed by a VP8 or VP8L bitstream chunk.
    private static func decodeFrame(_ d: [UInt8], _ chunks: [WebPChunk], maxBytes: Int) throws(ImageError) -> ImageBitmap {
        var alph: WebPChunk? = nil
        for c in chunks {
            if c.tag == webpTag("ALPH") && alph == nil { alph = c }
            else if c.tag == webpTag("VP8L") {
                return try WebPLossless.decode(d, c.start, c.end, maxBytes: maxBytes)
            } else if c.tag == webpTag("VP8 ") {
                var bm = try VP8Decoder.decode(d, c.start, c.end, maxBytes: maxBytes)
                if let a = alph {
                    let alpha = try decodeAlpha(d, a.start, a.end, bm.width, bm.height)
                    var opaque = true
                    for i in 0..<bm.pixels.count {
                        let av = alpha[i]
                        if av != 255 { opaque = false }
                        bm.pixels[i] = (bm.pixels[i] & 0x00ff_ffff) | UInt32(av) << 24
                    }
                    bm.opaque = opaque
                }
                return bm
            }
        }
        throw ImageError.malformed
    }

    /// An ALPH payload to w * h alpha values (RFC 9649 section 2.7.1.2).
    static func decodeAlpha(_ d: [UInt8], _ start: Int, _ end: Int, _ w: Int, _ h: Int) throws(ImageError) -> [UInt8] {
        guard end > start else { throw ImageError.truncated }
        let hdr = d[start]
        let method = Int(hdr & 3), filter = Int((hdr >> 2) & 3)
        var a: [UInt8]
        switch method {
        case 0:
            guard end - start - 1 >= w * h else { throw ImageError.truncated }
            a = Array(d[(start + 1)..<(start + 1 + w * h)])
        case 1:
            a = try WebPLossless.decodeAlpha(d, start + 1, end, w, h)
        default:
            throw ImageError.malformed
        }
        if filter == 0 { return a }
        a.withUnsafeMutableBufferPointer { p in
            for x in 1..<max(1, w) { p[x] = p[x] &+ p[x - 1] }       // top row: from the left
            if h < 2 { return }
            for y in 1..<h {
                let r = y * w
                p[r] = p[r] &+ p[r - w]                              // left column: from above
                if w < 2 { continue }
                for x in 1..<w {
                    let pred: UInt8
                    switch filter {
                    case 1: pred = p[r + x - 1]
                    case 2: pred = p[r + x - w]
                    default:
                        let g = Int(p[r + x - 1]) + Int(p[r + x - w]) - Int(p[r + x - w - 1])
                        pred = UInt8(g < 0 ? 0 : (g > 255 ? 255 : g))
                    }
                    p[r + x] = p[r + x] &+ pred
                }
            }
        }
        return a
    }
}
