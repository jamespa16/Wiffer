// libwiffer, Phase 6F: windows (compiled into programs that list `gui` in
// user/<prog>/LIBS; see lib/gui).
//
//   AppWindow.create(title:width:height:)  open a window (nil on failure)
//   .surface        a Surface over the pixel buffer (0x00RRGGBB): draw on it
//   .present(rect)  tell the compositor what changed (nil: everything)
//   .setTitle(_:)   .adoptResize() after a resize event   .close()
//   .fd             the window's descriptor, for wait()
//   .readEvents()   decoded events that are waiting (never blocks)
//   GUIFont.spleen  the 8x16 console font (embedded in every program)
//
// Display scaling: `width`, `height`, `surface` drawing, present rects and
// decoded events are logical pixels. A window made with `hiDPI: true` (or
// setHiDPI) has a buffer at the display's scale: `scale` device pixels per
// logical pixel, `pixelWidth` x `pixelHeight` of them, which `surface`
// draws into at full resolution (its `pixels`/`stride` are device pixels);
// its scale follows the display (resize events, adoptResize). Without it
// the buffer is 1x and the compositor enlarges it on a high-DPI screen.

/// The Spleen 8x16 font, from the copy libwiffer links in (font.S).
enum GUIFont {
    static var spleen: PSFFont? = {
        guard let p = wiffer_font_data() else { return nil }
        return PSFFont(p, size: Int(wiffer_font_size()))
    }()
}

final class AppWindow {
    let fd: Int
    private(set) var surface: Surface
    private(set) var info: WinInfo

    /// Logical size.
    var width: Int { surface.width }
    var height: Int { surface.height }
    /// The buffer's device pixels per logical pixel (1 unless hiDPI).
    var scale: Int { surface.scale }
    /// The buffer's size in device pixels.
    var pixelWidth: Int { Int(info.width) }
    var pixelHeight: Int { Int(info.height) }

    private init(fd: Int, info: WinInfo) {
        self.fd = fd
        self.info = info
        surface = AppWindow.wrap(info)
    }

    private static func wrap(_ info: WinInfo) -> Surface {
        Surface(wrapping: UnsafeMutablePointer<UInt32>(bitPattern: UInt(info.address))!, pixelWidth: Int(info.width),
                pixelHeight: Int(info.height), stride: Int(info.stride), scale: max(Int(info.scale), 1))
    }

    /// Open a window with a `width` x `height` (logical) content area (the
    /// kernel may make it smaller to fit the screen: see `width`/`height`).
    /// `hiDPI`: a buffer at the display's scale (see the top of the file);
    /// if the kernel refuses, the window stays 1x.
    static func create(title: String, width: Int, height: Int, hiDPI: Bool = false) -> AppWindow? {
        var info = WinInfo()
        var t = title
        let fd = t.withUTF8 { b in
            withUnsafeMutablePointer(to: &info) { out in
                syscall(SyscallNumber.winCreate, UInt64(width), UInt64(height),
                        UInt64(UInt(bitPattern: b.baseAddress)), UInt64(b.count), UInt64(UInt(bitPattern: out)))
            }
        }
        guard fd >= 0, info.address != 0 else { return nil }
        let w = AppWindow(fd: fd, info: info)
        if hiDPI { w.setHiDPI(true) }
        return w
    }

    /// Ask for a buffer at the display's scale (true) or a 1x one (false).
    /// `surface` is replaced (and blank): repaint. False if the kernel
    /// refused (nothing changed).
    @discardableResult
    func setHiDPI(_ on: Bool) -> Bool {
        var out = WinInfo()
        let r = withUnsafeMutablePointer(to: &out) {
            syscall(SyscallNumber.winSetScale, UInt64(fd), on ? WinScaleMode.display : WinScaleMode.fixed1,
                    UInt64(UInt(bitPattern: $0)))
        }
        guard r == 0, out.address != 0 else { return false }
        info = out
        surface = AppWindow.wrap(out)
        return true
    }

    /// Show the logical rect `r` (nil: everything).
    func present(_ r: Rect? = nil) {
        guard let r, !r.isEmpty else { presentPixels(nil); return }
        presentPixels(surface.deviceRect(r))
    }

    /// Show `r` in buffer (device) pixels (nil: everything).
    func presentPixels(_ r: Rect?) {
        let r = r ?? Rect(0, 0, 0, 0)
        _ = syscall(SyscallNumber.winPresent, UInt64(fd), UInt64(bitPattern: Int64(r.x)), UInt64(bitPattern: Int64(r.y)),
                    UInt64(bitPattern: Int64(r.w)), UInt64(bitPattern: Int64(r.h)))
    }

    func setTitle(_ title: String) {
        var t = title
        t.withUTF8 { b in
            _ = syscall(SyscallNumber.winSetTitle, UInt64(fd), UInt64(UInt(bitPattern: b.baseAddress)), UInt64(b.count))
        }
    }

    /// After a resize event: map a buffer of the window's current size (the
    /// old pixels are copied into its corner). `surface` is replaced.
    @discardableResult
    func adoptResize() -> Bool { resize(width: 0, height: 0) }

    /// Ask for a logical content size (0, 0: just adopt the current one).
    @discardableResult
    func resize(width: Int, height: Int) -> Bool {
        var out = WinInfo()
        let k = UInt64(scale)
        let r = withUnsafeMutablePointer(to: &out) {
            syscall(SyscallNumber.winResize, UInt64(fd), UInt64(width) * k, UInt64(height) * k,
                    UInt64(UInt(bitPattern: $0)))
        }
        guard r == 0, out.address != 0 else { return false }
        info = out
        surface = AppWindow.wrap(out)
        return true
    }

    /// Events already queued (no blocking), in logical pixels. Use wait() on
    /// `fd` to sleep.
    func readEvents(max: Int = 64) -> [GUIEvent] {
        var ready = [WaitFD(fd: Int32(fd), events: WaitEvent.readable, revents: 0)]
        guard wait(&ready, timeoutMs: 0) > 0 else { return [] }
        var records = [UInt8](repeating: 0, count: max * WinEvent.size)
        let n = records.withUnsafeMutableBytes { b in
            syscall(SyscallNumber.read, UInt64(fd), UInt64(UInt(bitPattern: b.baseAddress)), UInt64(b.count))
        }
        guard n > 0 else { return [] }
        var out: [GUIEvent] = []
        for r in guiDecodeRecords(Array(records[0..<n])) {
            // A resize carries its own scale (the display's may have changed).
            let k = r.kind == WinEventKind.resize && r.c > 0 ? Int(r.c) : scale
            if let e = guiDecode(r) { out.append(guiLogical(e, scale: k)) }
        }
        return out
    }

    func close() { _ = syscall(SyscallNumber.close, UInt64(fd)) }
}

/// Counters for monitors (the sysinfo syscall).
func systemInfo() -> SysInfo {
    var s = SysInfo()
    _ = withUnsafeMutablePointer(to: &s) { syscall(SyscallNumber.sysinfo, UInt64(UInt(bitPattern: $0))) }
    return s
}
