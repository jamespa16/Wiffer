// lib/vk on Wiffer windows (user programs only, through lib/vk/USERSRCS;
// VENUS_ROADMAP.md VK9): the window side of VKWindowPresenter, and
// VKAppRenderer, which runs a render loop inside libwiffer's App loop.
//
//   let app = App(title: "spin", width: 480, height: 360, hiDPI: true)!
//   let p = try VKWindowPresenter(device: dev, width: app.window.pixelWidth, height: app.window.pixelHeight)
//   let r = VKAppRenderer(app: app, presenter: p, maxFPS: 60)
//   r.render = { (f: VKPresentFrame<VKWiffer>) throws(VKError) in ... record into f.cmd ... }
//   let code = app.run()                // events, frames and resizes in one `wait` loop
//   p.destroy(); ...
//
// The loop never spins: App's `wait` covers the window fd and the GPU fd
// (readable when a frame's armed kernel fence signals), with a timeout for
// the next frame when one is free. Each finished frame is copied into the
// window buffer and presented (win_present); a resize event adopts the new
// buffer (App), then resizes the presenter.
//
// Display scaling: the presenter works in the window buffer's device
// pixels (pixelWidth x pixelHeight), so a window made with `hiDPI: true`
// renders at the display's full resolution.

extension VKWindowPresenter where T == VKWiffer {
    /// The GPU fd (for `wait`): readable once an armed frame fence signals.
    var waitFD: Int { device.context.transport.gpu.fd }

    /// Copy every finished frame into `window` and present it (oldest
    /// first; non-blocking). Returns how many were shown.
    @discardableResult
    func show(in window: AppWindow) throws(VKError) -> Int {
        try collect { img in
            let s = window.surface
            let w = min(img.width, window.pixelWidth), h = min(img.height, window.pixelHeight)
            vkCopyPixels(img.pixels, srcRowBytes: img.rowBytes, rgba: img.rgba, width: w, height: h,
                         to: s.pixels, dstStride: s.stride)
            window.presentPixels(Rect(0, 0, w, h))
        }
    }
}

/// Drives a VKWindowPresenter from an App: frames at up to `maxFPS`, shown
/// as they finish, resized with the window. Takes over the App's `onIdle`,
/// `nextTimeout` and `onResize` (use this class's `onResize` instead).
final class VKAppRenderer {
    let app: App
    let presenter: VKWindowPresenter<VKWiffer>
    /// Frame rate cap (frames are started at most this often).
    var maxFPS: Int { didSet { maxFPS = max(1, min(maxFPS, 1000)) } }
    /// Record one frame into `frame.cmd` (it is presented afterwards).
    var render: ((VKPresentFrame<VKWiffer>) throws(VKError) -> Void)?
    /// After the presenter took the window's new size (device pixels).
    var onResize: ((Int, Int) -> Void)?
    /// Once a second: frames shown in that second.
    var onSecond: ((Int) -> Void)?
    /// A Vulkan error (default: print it and quit with status 1).
    var onError: ((VKError) -> Void)?
    /// No new frames while paused (frames in flight still show).
    var paused = false
    private(set) var framesShown = 0
    /// Frames shown in the last whole second.
    private(set) var fps = 0
    private var nextFrameAt: UInt64 = 0
    private var secondStart: UInt64 = 0
    private var shownThisSecond = 0

    init(app: App, presenter: VKWindowPresenter<VKWiffer>, maxFPS: Int = 60) {
        self.app = app
        self.presenter = presenter
        self.maxFPS = max(1, min(maxFPS, 1000))
        app.watch(fd: presenter.waitFD, events: WaitEvent.readable) { _ in }   // just wakes the loop
        app.onIdle = { self.step() }
        app.nextTimeout = { self.timeoutMs() }
        app.onResize = { _, _ in
            let w = app.window.pixelWidth, h = app.window.pixelHeight
            do throws(VKError) {
                try self.presenter.resize(width: w, height: h)
            } catch {
                self.fail(error)
                return
            }
            self.nextFrameAt = 0
            self.onResize?(w, h)
        }
    }

    private var period: UInt64 { 1_000_000_000 / UInt64(maxFPS) }

    /// ms until the loop must run again: the next frame's time when a frame
    /// is free, a short poll when a fence can't wake us, else none (the
    /// GPU fd or a window event wakes it).
    private func timeoutMs() -> Int? {
        if presenter.destroyed { return nil }
        if presenter.needsPolling { return 10 }
        if paused || render == nil || !presenter.canAcquire { return nil }
        let now = Time.nanoseconds
        if now >= nextFrameAt { return 0 }
        return Int((nextFrameAt - now + 999_999) / 1_000_000)
    }

    private func fail(_ e: VKError) {
        if let onError { onError(e) } else {
            print("vk: \(e)")
            app.quit(1)
        }
    }

    /// Show finished frames; start the next one when it is due.
    func step() {
        if presenter.destroyed { return }
        do throws(VKError) {
            let n = try presenter.show(in: app.window)
            framesShown += n
            shownThisSecond += n
            let now = Time.nanoseconds
            if secondStart == 0 { secondStart = now }
            if now - secondStart >= 1_000_000_000 {
                fps = shownThisSecond
                shownThisSecond = 0
                secondStart = now
                onSecond?(fps)
            }
            guard !paused, let render, now >= nextFrameAt, let f = try presenter.acquire() else { return }
            do throws(VKError) {
                try render(f)
            } catch {
                presenter.abandon(f)
                throw error
            }
            try presenter.present(f)
            // Steady pacing: the next slot, but never more than one frame behind.
            let target = nextFrameAt + period
            nextFrameAt = target < now ? now : min(target, now + period)
        } catch {
            fail(error)
        }
    }
}

/// A window showing `lines` (scrollable: wheel, arrows, Page Up/Down) until
/// it is closed or Escape is pressed: for programs started from the
/// launcher, which have no terminal (vkinfo's report, an error). nil when
/// no window can be opened (no desktop); else App.run's exit code.
func vkTextWindow(title: String, lines: [String], width: Int = 640, height: Int = 400) -> Int32? {
    guard let app = App(title: title, width: width, height: height) else { return nil }
    let font = app.theme.font
    var widest = 0
    for l in lines { widest = max(widest, font.textWidth(l)) }
    let sv = app.ui.add(ScrollView(frame: Rect(0, 0, app.window.width, app.window.height),
                                   contentWidth: widest + 16, contentHeight: lines.count * font.height + 8))
    sv.drawContent = { s, view, origin in
        let first = max(0, (view.y - origin.y - 4) / font.height)
        var i = first
        while i < lines.count {
            let y = origin.y + 4 + i * font.height
            if y > view.maxY { break }
            _ = s.drawText(lines[i], font: font, at: Point(origin.x + 8, y), fg: app.theme.text, bg: nil)
            i += 1
        }
    }
    app.ui.setFocus(sv)
    app.onResize = { w, h in sv.frame = Rect(0, 0, w, h) }
    app.onEvent = { e in
        if case .key(let k) = e, k.code == GUIKeyEvent.escape { app.quit(); return true }
        return false
    }
    return app.run()
}
