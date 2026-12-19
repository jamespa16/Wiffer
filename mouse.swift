// Phase F2: PS/2 mouse packets, the pointer state, and the cursor sprite
// (since Phase J, the top layer of the compositor).

/// A decoded movement packet. dy is in PS/2 convention: positive = up.
struct MousePacket: Equatable {
    var dx: Int
    var dy: Int
    var buttons: UInt8 // bit 0 left, 1 right, 2 middle
    /// IntelliMouse wheel (Phase 8H): PS/2 convention, negative = wheel up.
    var dz = 0
}

/// Assembles the standard 3-byte packets (4 bytes in IntelliMouse mode,
/// `packetSize` = 4: byte 3 is the signed wheel movement):
///   byte 0: Yovf Xovf Ysign Xsign 1 Middle Right Left
///   byte 1: dx (low 8 bits), byte 2: dy (low 8 bits)
/// Bit 3 of byte 0 is always set, so a byte without it can't start a packet:
/// skipping such bytes re-synchronises after a lost byte.
struct MousePacketParser {
    var bytes = InlineArray<4, UInt8>(repeating: 0)
    var count = 0
    /// 3, or 4 once ps2Init has switched the mouse to IntelliMouse mode.
    var packetSize = 3
    /// Bytes skipped while re-syncing, and packets discarded for overflow.
    var resyncs = 0
    var overflows = 0

    mutating func feed(_ byte: UInt8) -> MousePacket? {
        if count == 0 && byte & 0x08 == 0 { resyncs += 1; return nil }
        bytes[count] = byte
        count += 1
        guard count >= packetSize else { return nil }
        count = 0
        let flags = bytes[0]
        if flags & 0xC0 != 0 { overflows += 1; return nil }
        var dx = Int(bytes[1]), dy = Int(bytes[2])
        if flags & 0x10 != 0 { dx -= 256 }
        if flags & 0x20 != 0 { dy -= 256 }
        var dz = 0
        if packetSize == 4 { dz = max(-8, min(7, Int(Int8(bitPattern: bytes[3])))) }
        return MousePacket(dx: dx, dy: dy, buttons: flags & 0x07, dz: dz)
    }
}

/// Pointer position in logical screen pixels (the compositor's coordinates,
/// clamped to the screen; display scaling makes them device pixels / scale),
/// buttons, and a count of the packets applied.
struct MouseState {
    var x = 0
    var y = 0
    var buttons: UInt8 = 0
    var packets = 0
    var width = 0
    var height = 0
    /// The display scale the position is in (screenResized converts).
    var scale = 1

    mutating func reset(toCentreOf fb: RawFramebuffer?) {
        // The compositor's logical screen when there is one (display scaling).
        width = compositor?.width ?? fb?.width ?? 0
        height = compositor?.height ?? fb?.height ?? 0
        scale = compositor?.scale ?? 1
        x = width / 2
        y = height / 2
    }

    mutating func apply(_ p: MousePacket) {
        x = max(0, min(width - 1, x + p.dx))
        y = max(0, min(height - 1, y - p.dy)) // screen y grows downwards
        buttons = p.buttons
        packets += 1
    }
}

var mouse = MouseState()
var mouseParser = MousePacketParser()
/// Set when a packet changed the state; cleared when the cursor is redrawn.
var mouseMoved = false

/// Apply queued mouse bytes, then move the cursor sprite if anything changed.
/// Each packet is also posted as an event, so the main loop (the WM) misses
/// nothing when a command reads the mouse directly.
func pollMouse() {
    while let byte = mouseRing.pop() {
        if let packet = mouseParser.feed(byte) {
            mouse.apply(packet)
            mouseMoved = true
            if packet.dx != 0 || packet.dy != 0 { pointerLastMoved = .ps2 } // USB4
            events.postMouse(x: mouse.x, y: mouse.y, buttons: mouse.buttons)
            if packet.dz != 0 { events.post(.wheel(x: mouse.x, y: mouse.y, delta: -packet.dz)) }
        }
    }
    if mouseMoved {
        mouseMoved = false
        cursorMove(x: mouse.x, y: mouse.y)
    }
}

// MARK: Raw framebuffer

/// The Limine framebuffer as 32-bit pixels (the mouse clamps to its size;
/// drawing goes through the compositor).
struct RawFramebuffer {
    var pixels: UnsafeMutablePointer<UInt32>
    var stride: Int // in pixels
    var width: Int
    var height: Int

    static var primary: RawFramebuffer? {
        guard let resp = framebuffer_request.response, resp.pointee.framebuffer_count > 0,
              let fb = resp.pointee.framebuffers[0], fb.pointee.bpp == 32,
              let base = fb.pointee.address else { return nil }
        return RawFramebuffer(pixels: base.assumingMemoryBound(to: UInt32.self),
                              stride: Int(fb.pointee.pitch / 4),
                              width: Int(fb.pointee.width), height: Int(fb.pointee.height))
    }
}

// MARK: Cursor sprite

/// Arrow pointer, hot spot top-left. X = outline, o = fill, space = clear.
let cursorArt: StaticString = """
X
XX
XoX
XooX
XoooX
XooooX
XoooooX
XooooooX
XoooooooX
XooooooooX
XoooooooooX
XooooooXXXX
XoooXooX
XooXXooX
XoX  XooX
XX   XooX
      XX
"""


/// The cursor: the compositor's top layer (Phase J), created by the first
/// cursorDraw. Moving it damages only its old and new rects; the pixels reach
/// the screen at the next composite (consoleFlush, from the idle loop).
var cursorLayer: SpriteLayer? = nil

/// Show the sprite with its hot spot (top left) at (x, y). Without a
/// compositor (no usable framebuffer) there is nowhere to draw it. With a
/// hardware cursor (VK2c, virtio-gpu) the device draws it instead.
func cursorDraw(x: Int, y: Int) {
    if let hc = hardwareCursor { hc.move(x: x, y: y); return } // VK2c: on the GPU's cursor plane
    guard let comp = compositor else { return }
    if let layer = cursorLayer {
        comp.move(layer, to: Point(x, y))
        comp.setVisible(layer, true)
    } else {
        // X = ink = black outline, o = paper = white fill.
        let layer = SpriteLayer(sprite: Sprite(art: cursorArt), at: Point(x, y), ink: 0x00_0000, paper: 0xFF_FFFF)
        cursorLayer = layer
        comp.add(layer)
    }
}

/// Hide the sprite (what's underneath is repainted from the layers below).
func cursorErase() {
    if let hc = hardwareCursor { hc.hide(); return }
    if let comp = compositor, let layer = cursorLayer { comp.setVisible(layer, false) }
}

func cursorMove(x: Int, y: Int) {
    cursorDraw(x: x, y: y)
}
