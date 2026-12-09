// Phase I: pixel surfaces and drawing.
//
// - Point, Rect: signed integer geometry. Coordinates may be negative or run
//   off any edge; every primitive clips.
// - Surface: a width x height grid of UInt32 pixels, with a clip rect. It
//   either owns its pixels (heap; a 640x480 surface is a 1.2 MiB large-block
//   allocation) or wraps memory it doesn't own (the framebuffer).
// - Sprite: a 1-bit image plus a 1-bit mask (the mouse cursor).
// - ConsoleView (console_view.swift) renders a Console into a Surface.
//
// Pixels are whatever format the caller uses (the console uses the
// framebuffer's, so a surface can be copied straight out). Drawing never reads
// the destination, so a Surface wrapping the framebuffer is write-only in
// practice; never call pixel(x, y) on one.
//
// No primitive allocates: they are safe on the exception-report path.

struct Point: Equatable {
    var x: Int
    var y: Int

    init(_ x: Int, _ y: Int) { self.x = x; self.y = y }
    init(x: Int, y: Int) { self.x = x; self.y = y }

    static let zero = Point(0, 0)
}

/// An axis-aligned rectangle: x in [x, x + w), y in [y, y + h). A rect with
/// w <= 0 or h <= 0 is empty; all empty rects behave alike.
struct Rect: Equatable {
    var x: Int
    var y: Int
    var w: Int
    var h: Int

    init(_ x: Int, _ y: Int, _ w: Int, _ h: Int) { self.x = x; self.y = y; self.w = w; self.h = h }
    init(x: Int, y: Int, w: Int, h: Int) { self.x = x; self.y = y; self.w = w; self.h = h }
    init(origin: Point, w: Int, h: Int) { x = origin.x; y = origin.y; self.w = w; self.h = h }

    static let empty = Rect(0, 0, 0, 0)

    var isEmpty: Bool { w <= 0 || h <= 0 }
    var maxX: Int { x + w }
    var maxY: Int { y + h }
    var origin: Point { Point(x, y) }
    var area: Int { isEmpty ? 0 : w * h }

    func contains(_ p: Point) -> Bool {
        p.x >= x && p.x < x + w && p.y >= y && p.y < y + h
    }

    /// True if `r` lies entirely inside (an empty `r` is inside anything).
    func contains(_ r: Rect) -> Bool {
        r.isEmpty || (!isEmpty && r.x >= x && r.y >= y && r.maxX <= maxX && r.maxY <= maxY)
    }

    func intersects(_ r: Rect) -> Bool { !intersection(r).isEmpty }

    /// The overlap, or `Rect.empty`.
    func intersection(_ r: Rect) -> Rect {
        let x0 = max(x, r.x), y0 = max(y, r.y)
        let x1 = min(maxX, r.maxX), y1 = min(maxY, r.maxY)
        return x1 > x0 && y1 > y0 ? Rect(x0, y0, x1 - x0, y1 - y0) : .empty
    }

    /// The bounding box of both. Empty rects are ignored.
    func union(_ r: Rect) -> Rect {
        if isEmpty { return r.isEmpty ? .empty : r }
        if r.isEmpty { return self }
        let x0 = min(x, r.x), y0 = min(y, r.y)
        return Rect(x0, y0, max(maxX, r.maxX) - x0, max(maxY, r.maxY) - y0)
    }

    func offsetBy(dx: Int, dy: Int) -> Rect { Rect(x + dx, y + dy, w, h) }
    func offsetBy(_ p: Point) -> Rect { Rect(x + p.x, y + p.y, w, h) }
}

// MARK: Sprite

/// A 1-bit image with a 1-bit mask, both packed MSB-first, `bytesPerRow`
/// bytes per row (the PSF glyph layout). Mask 0 = transparent; else image
/// bit 1 = ink, 0 = paper.
struct Sprite {
    let width: Int
    let height: Int
    let bytesPerRow: Int
    var image: [UInt8]
    var mask: [UInt8]

    /// Parse ASCII art: one text line per row, `ink` and `paper` characters
    /// are opaque, anything else is transparent. Allocates (call once).
    init(art: StaticString, ink: UInt8 = 0x58 /* X */, paper: UInt8 = 0x6F /* o */) {
        var w = 0, h = 0
        art.withUTF8Buffer { buf in
            var col = 0
            for c in buf {
                if c == 0x0A { h += 1; w = max(w, col); col = 0 } else { col += 1 }
            }
            if col > 0 { h += 1; w = max(w, col) }
        }
        width = w
        height = h
        bytesPerRow = (w + 7) / 8
        image = Array(repeating: 0, count: bytesPerRow * h)
        mask = Array(repeating: 0, count: bytesPerRow * h)
        let stride = bytesPerRow
        art.withUTF8Buffer { buf in
            var row = 0, col = 0
            for c in buf {
                if c == 0x0A { row += 1; col = 0; continue }
                let i = row * stride + col / 8, bit = UInt8(0x80) >> UInt8(col & 7)
                if c == ink { image[i] |= bit; mask[i] |= bit }
                else if c == paper { mask[i] |= bit }
                col += 1
            }
        }
    }

    /// 0 transparent, 1 ink, 2 paper.
    func at(_ x: Int, _ y: Int) -> Int {
        guard x >= 0, x < width, y >= 0, y < height else { return 0 }
        let i = y * bytesPerRow + x / 8, bit = UInt8(0x80) >> UInt8(x & 7)
        return mask[i] & bit == 0 ? 0 : image[i] & bit != 0 ? 1 : 2
    }
}

// MARK: Surface

/// A grid of UInt32 pixels with a clip rect.
///
/// Display scaling: a surface has a `scale`, the device pixels per logical
/// pixel (1 by default). Everything in its API is logical: `width`,
/// `height`, `bounds`, `clip` and every coordinate a primitive takes. The
/// memory underneath is `pixelWidth` x `pixelHeight` device pixels, `stride`
/// device pixels per row. At scale 2 a 1-px line is 2 device pixels thick
/// and a glyph is drawn with each font pixel as a 2x2 block. blit(from:)
/// converts between scales (nearest neighbour), so a scale-1 surface (an
/// app that knows nothing about scaling) blitted into a scale-2 one comes
/// out twice the size, and a scale-2 surface into a scale-2 one is a plain
/// copy at full resolution. Code that writes `pixels` directly works in
/// device pixels.
final class Surface {
    /// Logical size.
    private(set) var width: Int
    private(set) var height: Int
    /// Device pixels per logical pixel (1...Surface.maxScale).
    private(set) var scale: Int
    /// Device pixels per row in memory (>= pixelWidth; only wrapped memory
    /// has padding).
    let stride: Int
    let pixels: UnsafeMutablePointer<UInt32>
    let owned: Bool
    /// Drawing is limited to this (logical); always inside `bounds`.
    private(set) var clip: Rect
    /// The memory's extent in device pixels (setScale keeps it; at a scale
    /// that doesn't divide it the last few rows/columns are never drawn).
    let memoryWidth: Int
    let memoryHeight: Int

    static let maxScale = 4

    var bounds: Rect { Rect(0, 0, width, height) }
    /// The drawn area in device pixels.
    var pixelWidth: Int { width * scale }
    var pixelHeight: Int { height * scale }

    /// A heap surface of `width` x `height` logical pixels at `scale`,
    /// filled with `color`.
    init(width: Int, height: Int, color: UInt32 = 0, scale: Int = 1) {
        let s = max(1, min(scale, Surface.maxScale))
        self.width = max(width, 0)
        self.height = max(height, 0)
        self.scale = s
        memoryWidth = self.width * s
        memoryHeight = self.height * s
        stride = memoryWidth
        let count = max(memoryWidth * memoryHeight, 1)
        pixels = UnsafeMutablePointer<UInt32>.allocate(capacity: count)
        pixels.initialize(repeating: color, count: count)
        owned = true
        clip = Rect(0, 0, self.width, self.height)
    }

    /// Wrap memory owned elsewhere (e.g. the framebuffer, at an HHDM address:
    /// only the raw pointer is kept). `width` and `height` are logical; the
    /// memory must hold `width * scale` x `height * scale` device pixels,
    /// `stride` of them per row.
    convenience init(wrapping pixels: UnsafeMutablePointer<UInt32>, width: Int, height: Int, stride: Int,
                     scale: Int = 1) {
        let s = max(1, min(scale, Surface.maxScale))
        self.init(wrapping: pixels, pixelWidth: max(width, 0) * s, pixelHeight: max(height, 0) * s, stride: stride,
                  scale: s)
    }

    /// Wrap `pixelWidth` x `pixelHeight` device pixels; the logical size is
    /// that divided by `scale` (rounded down).
    init(wrapping pixels: UnsafeMutablePointer<UInt32>, pixelWidth: Int, pixelHeight: Int, stride: Int, scale: Int) {
        let s = max(1, min(scale, Surface.maxScale))
        memoryWidth = max(pixelWidth, 0)
        memoryHeight = max(pixelHeight, 0)
        self.scale = s
        width = memoryWidth / s
        height = memoryHeight / s
        self.stride = max(stride, memoryWidth)
        self.pixels = pixels
        owned = false
        clip = Rect(0, 0, width, height)
    }

    deinit {
        if owned { pixels.deallocate() }
    }

    /// Reinterpret the same memory at another scale: the logical size
    /// becomes the memory's size divided by `s`, and the clip is reset. The
    /// pixels are left as they are (repaint everything afterwards).
    func setScale(_ s: Int) {
        let s = max(1, min(s, Surface.maxScale))
        scale = s
        width = memoryWidth / s
        height = memoryHeight / s
        clip = bounds
    }

    /// Set the clip rect (limited to the surface). nil = the whole surface.
    func setClip(_ r: Rect?) {
        clip = r.map { $0.intersection(bounds) } ?? bounds
    }

    /// Run `body` with the clip narrowed to `r` (within the current clip),
    /// then restore it.
    func withClip<R>(_ r: Rect, _ body: () -> R) -> R {
        let saved = clip
        clip = clip.intersection(r)
        defer { clip = saved }
        return body()
    }

    /// Read a pixel (nil outside the surface): the top-left device pixel of
    /// logical pixel (x, y). Not for wrapped framebuffers.
    func pixel(_ x: Int, _ y: Int) -> UInt32? {
        guard x >= 0, x < width, y >= 0, y < height else { return nil }
        return pixels[y * scale * stride + x * scale]
    }

    /// Read device pixel (x, y) (nil outside the drawn area).
    func devicePixel(_ x: Int, _ y: Int) -> UInt32? {
        guard x >= 0, x < pixelWidth, y >= 0, y < pixelHeight else { return nil }
        return pixels[y * stride + x]
    }

    /// `r` (logical) in device pixels.
    func deviceRect(_ r: Rect) -> Rect {
        Rect(r.x * scale, r.y * scale, r.w * scale, r.h * scale)
    }

    // MARK: Primitives

    /// Fill device-pixel rect `d` (already clipped).
    private func fillDevice(_ d: Rect, _ color: UInt32) {
        var row = pixels + d.y * stride + d.x
        for _ in 0..<d.h {
            row.update(repeating: color, count: d.w)
            row += stride
        }
    }

    func plot(_ x: Int, _ y: Int, _ color: UInt32) {
        guard clip.contains(Point(x, y)) else { return }
        if scale == 1 { pixels[y * stride + x] = color; return }
        fillDevice(Rect(x * scale, y * scale, scale, scale), color)
    }

    func fill(_ r: Rect, _ color: UInt32) {
        let c = r.intersection(clip)
        guard !c.isEmpty else { return }
        fillDevice(scale == 1 ? c : deviceRect(c), color)
    }

    /// Fill the whole clip rect.
    func fill(_ color: UInt32) { fill(clip, color) }

    func hline(x: Int, y: Int, w: Int, _ color: UInt32) { fill(Rect(x, y, w, 1), color) }
    func vline(x: Int, y: Int, h: Int, _ color: UInt32) { fill(Rect(x, y, 1, h), color) }

    /// A 1-pixel outline just inside `r`.
    func frame(_ r: Rect, _ color: UInt32) {
        guard !r.isEmpty else { return }
        hline(x: r.x, y: r.y, w: r.w, color)
        if r.h > 1 { hline(x: r.x, y: r.maxY - 1, w: r.w, color) }
        if r.h > 2 {
            vline(x: r.x, y: r.y + 1, h: r.h - 2, color)
            if r.w > 1 { vline(x: r.maxX - 1, y: r.y + 1, h: r.h - 2, color) }
        }
    }

    /// Copy `src` (in `from`'s coordinates) so its top-left lands at `to`.
    /// Clipped against both surfaces. `from` may be `self` (overlap is fine).
    /// Surfaces of different scales are resampled (nearest neighbour).
    func blit(from: Surface, src: Rect, to: Point) {
        // Clip the source to its surface, moving the destination with it.
        let s = src.intersection(from.bounds)
        guard !s.isEmpty else { return }
        let dx = to.x - src.x, dy = to.y - src.y
        let d = s.offsetBy(dx: dx, dy: dy).intersection(clip)
        guard !d.isEmpty else { return }
        let sx = d.x - dx, sy = d.y - dy
        let ds = scale, ss = from.scale
        if ds == ss {
            copyDevice(from: from, sx: sx * ss, sy: sy * ss, to: deviceRect(d))
        } else if ds % ss == 0 {
            upscale(from: from, sx: sx * ss, sy: sy * ss, w: d.w * ss, h: d.h * ss, by: ds / ss,
                    dx: d.x * ds, dy: d.y * ds)
        } else {
            resample(from: from, sx: sx * ss, sy: sy * ss, to: deviceRect(d), num: ss, den: ds)
        }
    }

    /// Same scale: copy device pixels from (sx, sy) of `from` into `d`.
    private func copyDevice(from: Surface, sx: Int, sy: Int, to d: Rect) {
        let overlapping = from === self && d.intersects(Rect(sx, sy, d.w, d.h))
        if overlapping && (d.y > sy || (d.y == sy && d.x > sx)) {
            // Copy backwards (bottom-up, right-to-left) so source pixels are
            // read before they're overwritten.
            var r = d.h - 1
            while r >= 0 {
                let dst = pixels + (d.y + r) * stride + d.x
                let sp = from.pixels + (sy + r) * from.stride + sx
                var i = d.w - 1
                while i >= 0 { dst[i] = sp[i]; i -= 1 }
                r -= 1
            }
        } else {
            for r in 0..<d.h {
                let dst = pixels + (d.y + r) * stride + d.x
                dst.update(from: from.pixels + (sy + r) * from.stride + sx, count: d.w)
            }
        }
    }

    /// Integer upscale: each source device pixel of the `w` x `h` block at
    /// (sx, sy) becomes a k x k block at (dx, dy). Never `self` (the scales
    /// differ).
    private func upscale(from: Surface, sx: Int, sy: Int, w: Int, h: Int, by k: Int, dx: Int, dy: Int) {
        for r in 0..<h {
            let sp = from.pixels + (sy + r) * from.stride + sx
            let first = pixels + (dy + r * k) * stride + dx
            var o = 0
            for i in 0..<w {
                let v = sp[i]
                for _ in 0..<k { first[o] = v; o += 1 }
            }
            for j in 1..<k { (first + j * stride).update(from: first, count: w * k) }
        }
    }

    /// Any ratio: device pixel i of `d` takes source pixel i * num / den.
    private func resample(from: Surface, sx: Int, sy: Int, to d: Rect, num: Int, den: Int) {
        for r in 0..<d.h {
            let sp = from.pixels + (sy + r * num / den) * from.stride + sx
            let dst = pixels + (d.y + r) * stride + d.x
            for i in 0..<d.w { dst[i] = sp[i * num / den] }
        }
    }

    /// Draw a `w` x `h` 1-bit image at `at`, packed MSB-first in rows of
    /// `bytesPerRow` bytes. Set bits get `fg`; clear bits get `bg`, or are
    /// left alone if `bg` is nil. With a mask (same layout), pixels whose
    /// mask bit is clear are left alone. Each bit is one logical pixel.
    func drawBits(_ bits: UnsafePointer<UInt8>, mask: UnsafePointer<UInt8>?, bytesPerRow: Int,
                  w: Int, h: Int, at p: Point, fg: UInt32, bg: UInt32?) {
        let c = Rect(p.x, p.y, w, h).intersection(clip)
        guard !c.isEmpty else { return }
        let x0 = c.x - p.x
        let k = scale
        for y in c.y..<c.maxY {
            let srcRow = (y - p.y) * bytesPerRow
            let row = bits + srcRow
            var dst = pixels + y * k * stride + c.x * k
            for sx in x0..<(x0 + c.w) {
                let byte = sx >> 3, bit = UInt8(0x80) >> UInt8(sx & 7)
                var color: UInt32? = nil
                if mask == nil || mask![srcRow + byte] & bit != 0 { color = row[byte] & bit != 0 ? fg : bg }
                if let color {
                    if k == 1 { dst.pointee = color } else {
                        var q = dst
                        for _ in 0..<k { q.update(repeating: color, count: k); q += stride }
                    }
                }
                dst += k
            }
        }
    }

    /// A masked sprite: ink pixels get `ink`, paper pixels get `paper`.
    func drawSprite(_ s: Sprite, at p: Point, ink: UInt32, paper: UInt32) {
        s.image.withUnsafeBufferPointer { image in
            s.mask.withUnsafeBufferPointer { mask in
                guard let i = image.baseAddress, let m = mask.baseAddress else { return }
                drawBits(i, mask: m, bytesPerRow: s.bytesPerRow, w: s.width, h: s.height,
                         at: p, fg: ink, bg: paper)
            }
        }
    }

    /// Draw glyph number `glyph` of `font` with its top-left at `p`. A nil
    /// `bg` leaves the background pixels alone.
    func drawGlyph(_ glyph: Int, font: PSFFont, at p: Point, fg: UInt32, bg: UInt32?) {
        let c = Rect(p.x, p.y, font.width, font.height)
        if font.width == 8, scale == 1, let bg, clip.contains(c) {
            // Fast path (every console cell): unclipped, opaque, 8 wide.
            var src = font.bitmap(glyph)
            var dst = pixels + p.y * stride + p.x
            for _ in 0..<font.height {
                let bits = src.pointee
                dst[0] = bits & 0x80 != 0 ? fg : bg
                dst[1] = bits & 0x40 != 0 ? fg : bg
                dst[2] = bits & 0x20 != 0 ? fg : bg
                dst[3] = bits & 0x10 != 0 ? fg : bg
                dst[4] = bits & 0x08 != 0 ? fg : bg
                dst[5] = bits & 0x04 != 0 ? fg : bg
                dst[6] = bits & 0x02 != 0 ? fg : bg
                dst[7] = bits & 0x01 != 0 ? fg : bg
                src += 1
                dst += stride
            }
            return
        }
        drawBits(font.bitmap(glyph), mask: nil, bytesPerRow: (font.width + 7) / 8,
                 w: font.width, h: font.height, at: p, fg: fg, bg: bg)
    }

    /// Draw the glyph for Unicode scalar `cp`.
    func drawGlyph(codepoint cp: UInt32, font: PSFFont, at p: Point, fg: UInt32, bg: UInt32?) {
        drawGlyph(font.glyph(cp), font: font, at: p, fg: fg, bg: bg)
    }

    /// Draw `text` left to right, one cell per Unicode scalar (no control
    /// characters are interpreted). Returns the pen position after the text.
    @discardableResult
    func drawText(_ text: String, font: PSFFont, at p: Point, fg: UInt32, bg: UInt32?) -> Point {
        var x = p.x
        for s in text.unicodeScalars {
            if x >= clip.maxX { x += font.width; continue } // keep measuring
            drawGlyph(font.glyph(s.value), font: font, at: Point(x, p.y), fg: fg, bg: bg)
            x += font.width
        }
        return Point(x, p.y)
    }
}

/// Width of `text` in cells (the font is monospace: one cell per scalar).
func textCells(_ text: String) -> Int {
    var n = 0
    for _ in text.unicodeScalars { n += 1 }
    return n
}

extension PSFFont {
    /// Width of `text` in pixels.
    func textWidth(_ text: String) -> Int { textCells(text) * width }
}
