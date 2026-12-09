// Display scaling for high-DPI screens.
//
// The screen has a scale: device pixels per logical pixel, 1, 2 or 3. The
// compositor's back buffer is a Surface at that scale (surface.swift), so
// the desktop, the WM, the taskbar, kernel windows and the cursor are all
// laid out in logical pixels and drawn at full device resolution: at 2x a
// 1-px border is 2 device pixels and the 8x16 font is drawn 16x32 with each
// font pixel a 2x2 block. Integer scales only, so every logical pixel is a
// whole block of device pixels and nothing is blurred.
//
// Programs' windows: a buffer is 1x by default and the compositor enlarges
// it (blit across scales), so every program works unchanged at any scale.
// A program that can draw at full resolution asks for win_set_scale(fd,
// WinScaleMode.display) and gets a buffer at the display's scale
// (window_user.swift).
//
// Choosing the scale:
//   - `scale=1`, `scale=2`, `scale=3` or `scale=auto` on the kernel command
//     line (default auto), or the `scale` shell command at run time (the
//     desktop only: the full-screen console is a grid laid out at boot).
//   - auto: from the EDID's physical size and the mode's width, the DPI:
//     under 150 is 1x, under 250 is 2x, else 3x. No EDID (or no size in
//     it) is 1x. QEMU's EDID says 100 DPI, so QEMU boots at 1x unless told.
//   - Any scale is lowered until the logical screen is at least
//     minLogicalWidth x minLogicalHeight.
//   The boot console decides from the command line and Limine's EDID; the
//   desktop decides again when it starts, when the virtio-gpu's EDID is
//   known, and on every display resize.

/// The smallest logical screen a scale may leave.
let minLogicalWidth = 640
let minLogicalHeight = 400
/// The largest scale (the hardware cursor is 64x64: a 17-px arrow at 3x).
let maxDisplayScale = 3

/// The `scale` shell command's choice (0: auto), overriding the command line.
var displayScaleOverride: Int? = nil

/// Limine's EDID for the boot framebuffer (empty if it gave none).
var bootEDID: [UInt8] = []

/// The scale the command line asks for: 1...3, or 0 for auto (also for no
/// `scale=` word or a bad value).
func cmdlineScale() -> Int {
    let line = kernelCmdline()
    let key: [UInt8] = Array("scale=".utf8)
    for word in line.split(separator: 0x20) where word.starts(with: key) {
        let v = Array(word.dropFirst(key.count))
        if v.count == 1, v[0] >= 0x31, v[0] <= 0x30 + UInt8(maxDisplayScale) { return Int(v[0] - 0x30) }
        return 0
    }
    return 0
}

/// The scale setting now: the shell's, else the command line's (0: auto).
func displayScaleSetting() -> Int { displayScaleOverride ?? cmdlineScale() }

/// The screen's physical size in mm from an EDID: the preferred detailed
/// timing's image size, else the base block's (cm). Nil without a valid
/// EDID or a plausible size (projectors and TVs often give none).
func edidPhysicalSize(_ e: [UInt8]) -> (w: Int, h: Int)? {
    guard edidValid(e) else { return nil }
    let dtd = 54
    if e[dtd] != 0 || e[dtd + 1] != 0 {
        let w = Int(e[dtd + 12]) | Int(e[dtd + 14] >> 4) << 8
        let h = Int(e[dtd + 13]) | Int(e[dtd + 14] & 0x0F) << 8
        if w >= 50 && h >= 30 { return (w, h) }
    }
    let w = Int(e[21]) * 10, h = Int(e[22]) * 10
    return w >= 50 && h >= 30 ? (w, h) : nil
}

/// Horizontal dots per inch of a `width`-pixel mode on a screen `mm` wide.
func displayDPI(width: Int, mm: Int) -> Int { mm > 0 ? width * 254 / (mm * 10) : 0 }

/// The scale auto picks for a DPI.
func scaleForDPI(_ dpi: Int) -> Int { dpi >= 250 ? 3 : dpi >= 150 ? 2 : 1 }

/// `s` lowered until a `width` x `height` screen is still at least the
/// minimum logical size (and the font fits), and clamped to 1...max.
func fitScale(_ s: Int, width: Int, height: Int, font: PSFFont? = nil) -> Int {
    var s = max(1, min(s, maxDisplayScale))
    let fw = font?.width ?? 8, fh = font?.height ?? 16
    while s > 1 && (width / s < minLogicalWidth || height / s < minLogicalHeight || width / s < fw || height / s < fh) {
        s -= 1
    }
    return s
}

/// The EDID to judge the screen by: the virtio-gpu's when it has one,
/// else Limine's.
func currentEDID() -> [UInt8] {
    if let g = virtioGPU, !g.edid.isEmpty { return g.edid }
    return bootEDID
}

/// The scale for a `width` x `height` (device pixels) screen: the setting,
/// or auto from `edid` (default currentEDID()), fitted to the screen.
func displayScaleFor(width: Int, height: Int, edid: [UInt8]? = nil, font: PSFFont? = nil) -> Int {
    var s = displayScaleSetting()
    if s == 0 {
        s = 1
        if let mm = edidPhysicalSize(edid ?? currentEDID()) { s = scaleForDPI(displayDPI(width: width, mm: mm.w)) }
    }
    return fitScale(s, width: width, height: height, font: font)
}

/// The boot framebuffer's EDID from Limine (kept in bootEDID).
func limineEDID(_ f: limine_framebuffer) -> [UInt8] {
    guard f.edid_size >= 128, f.edid_size <= 32768, let p = f.edid else { return [] }
    let b = p.assumingMemoryBound(to: UInt8.self)
    bootEDID = Array(UnsafeBufferPointer(start: b, count: Int(f.edid_size)))
    return bootEDID
}

/// The screen's scale now (1 without a screen).
var displayScale: Int { compositor?.scale ?? 1 }

/// The compositor's screen in device pixels.
func displayDeviceSize() -> (w: Int, h: Int)? {
    guard let c = compositor else { return nil }
    return (c.back.memoryWidth, c.back.memoryHeight)
}

/// Switch the running screen to the scale the setting gives (after the
/// setting changed, or at desktop start). Everything that lays out on the
/// screen follows (screenResized). A line for the shell or the log.
@discardableResult
func applyDisplayScale() -> String {
    guard let comp = compositor, let dev = displayDeviceSize() else { return "scale: no screen" }
    let s = displayScaleFor(width: dev.w, height: dev.h, font: display?.font)
    let setting = displayScaleSetting()
    let how = setting == 0 ? "auto" : "set to \(setting)x"
    if s == comp.scale {
        return "scale: \(s)x (\(how)), screen \(comp.width)x\(comp.height) on \(dev.w)x\(dev.h)"
    }
    comp.setScale(s)
    screenResized()
    return "scale: now \(s)x (\(how)), screen \(comp.width)x\(comp.height) on \(dev.w)x\(dev.h)"
}

/// What the `scale` command shows without arguments.
func displayScaleInfo() -> String {
    guard let comp = compositor, let dev = displayDeviceSize() else { return "scale: no screen" }
    let setting = displayScaleSetting()
    var s = "scale: \(comp.scale)x (\(setting == 0 ? "auto" : "set to \(setting)x")), screen \(comp.width)x\(comp.height) logical on \(dev.w)x\(dev.h) device pixels"
    if let mm = edidPhysicalSize(currentEDID()) {
        s += ", EDID \(mm.w)x\(mm.h) mm, \(displayDPI(width: dev.w, mm: mm.w)) dpi"
    } else {
        s += ", no EDID size"
    }
    return s
}

extension Shell {
    static func scaleCommands() -> [Command<T>] {
        [
            Command(name: "scale", args: "[n|auto]", help: "show or set the display scale (1, 2, 3, auto)") { sh, args in
                guard let a = args.first else { sh.say(displayScaleInfo()); return }
                let v: Int
                switch a {
                case "auto": v = 0
                case "1", "2", "3": v = parseInt(a) ?? 1
                default: sh.say("usage: scale [1|2|3|auto]"); return
                }
                guard let wm = windowManager, let comp = compositor, wm.compositor === comp else {
                    sh.say("scale: the desktop isn't running (use scale= on the kernel command line)")
                    return
                }
                displayScaleOverride = v
                sh.say(applyDisplayScale())
            },
        ]
    }
}
