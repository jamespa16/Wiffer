// Display scaling selftests (display_scale.swift): the scale policy (EDID
// size, DPI, fitting), the compositor at 2x on a test front (1x and 2x
// layers, switching scale), the WM at 2x (logical geometry, chrome in device
// pixels, rescaling windows, shrinking ones that no longer fit), and ring-3
// windows on a 2x off-screen WM: a 1x buffer enlarged, and `wintest hidpi`
// with a 2x buffer, logical mouse events and a scale change it adopts.
// Called from runSelfTests.

func displayScaleTests(_ t: inout SelfTest) {
    scalePolicyTests(&t)
    compositorScaleTests(&t)
    guard let font = PSFFont(font_data(), size: Int(font_psf_size)) else {
        t.check("scale: font", false)
        return
    }
    withExtendedLifetime(font) {
        wmScaleTests(&t, font)
        if let me = scheduler.current, (try? vfs.lookup("/bin/wintest")) != nil {
            let frames = pmm.freeFrames, splits = splitPages
            userWindowScaleTests(&t, me, font)
            let leaked = frames - pmm.freeFrames - (splitPages - splits)
            t.check("scale: no frames leaked by scaled windows", leaked <= 0 && userWindowFrames == 0)
        } else {
            t.check("scale: /bin/wintest", false)
        }
    }
}

/// A valid 128-byte EDID whose preferred timing says `wmm` x `hmm`.
func testEDID(wmm: Int, hmm: Int, wcm: UInt8 = 0, hcm: UInt8 = 0) -> [UInt8] {
    var e = [UInt8](repeating: 0, count: 128)
    for i in 1...6 { e[i] = 0xFF }
    e[21] = wcm
    e[22] = hcm
    e[54] = 1 // a pixel clock: the detailed timing is present
    e[66] = UInt8(wmm & 0xFF)
    e[67] = UInt8(hmm & 0xFF)
    e[68] = UInt8((wmm >> 8) << 4 | (hmm >> 8) & 0x0F)
    var sum = 0
    for i in 0..<127 { sum += Int(e[i]) }
    e[127] = UInt8((256 - sum % 256) % 256)
    return e
}

@inline(never)
func scalePolicyTests(_ t: inout SelfTest) {
    let mac = testEDID(wmm: 286, hmm: 179)
    t.check("scale: EDID physical size from the detailed timing",
            edidPhysicalSize(mac).map { $0.w == 286 && $0.h == 179 } == true)
    t.check("scale: else from the base block (cm)",
            edidPhysicalSize(testEDID(wmm: 0, hmm: 0, wcm: 60, hcm: 34)).map { $0.w == 600 && $0.h == 340 } == true)
    var broken = mac
    broken[127] &+= 1
    t.check("scale: no size from a bad checksum, a too-short or a sizeless EDID",
            edidPhysicalSize(broken) == nil && edidPhysicalSize([0, 0xFF]) == nil
            && edidPhysicalSize(testEDID(wmm: 0, hmm: 0)) == nil)
    t.check("scale: DPI from width and mm", displayDPI(width: 2560, mm: 286) == 227
            && displayDPI(width: 1920, mm: 527) == 92 && displayDPI(width: 100, mm: 0) == 0)
    t.check("scale: DPI to scale", scaleForDPI(96) == 1 && scaleForDPI(149) == 1 && scaleForDPI(163) == 2
            && scaleForDPI(227) == 2 && scaleForDPI(300) == 3)
    t.check("scale: fitted to the screen", fitScale(2, width: 2560, height: 1600) == 2
            && fitScale(2, width: 1024, height: 768) == 1 && fitScale(3, width: 1920, height: 1080) == 2
            && fitScale(3, width: 2560, height: 1600) == 3
            && fitScale(9, width: 4000, height: 3000) == maxDisplayScale && fitScale(0, width: 10, height: 10) == 1)
    let saved = displayScaleOverride
    displayScaleOverride = 0
    t.check("scale: auto uses the EDID", displayScaleFor(width: 2560, height: 1600, edid: mac) == 2
            && displayScaleFor(width: 1280, height: 800, edid: mac) == 1
            && displayScaleFor(width: 2560, height: 1600, edid: []) == 1)
    displayScaleOverride = 3
    t.check("scale: a set scale wins over the EDID, still fitted",
            displayScaleFor(width: 3840, height: 2160, edid: []) == 3
            && displayScaleFor(width: 1920, height: 1080, edid: []) == 2)
    displayScaleOverride = saved
}

/// Every device pixel of `s` is `want(x, y)`.
func devicePixelsAre(_ s: Surface, _ want: (Int, Int) -> UInt32) -> Bool {
    for y in 0..<s.pixelHeight {
        for x in 0..<s.pixelWidth where s.devicePixel(x, y) != want(x, y) { return false }
    }
    return true
}

@inline(never)
func compositorScaleTests(_ t: inout SelfTest) {
    let dev = Surface(width: 32, height: 24, color: 0xDEAD)
    dev.setScale(2)
    let comp = Compositor(front: dev)
    t.check("scale: a 2x compositor is logical over device pixels", comp.scale == 2 && comp.width == 16
            && comp.height == 12 && comp.back.pixelWidth == 32 && pendingDamage(comp) == [Rect(0, 0, 16, 12)])
    let desktop = CountingLayer(frame: comp.bounds, color: 0x10, opaque: true, band: .desktop)
    let one = Surface(width: 3, height: 2)
    pattern(one, 0x1000)
    let two = Surface(width: 2, height: 2, scale: 2)
    for i in 0..<16 { two.pixels[i] = 0x2000 + UInt32(i) }
    let l1 = SurfaceLayer(surface: one, at: Point(1, 1), band: .windows)
    let l2 = SurfaceLayer(surface: two, at: Point(10, 5), band: .windows)
    comp.add(desktop)
    comp.add(l1)
    comp.add(l2)
    comp.composite()
    t.check("scale: a 1x layer is enlarged, a 2x layer copied at full resolution", devicePixelsAre(dev) { x, y in
        let lx = x / 2, ly = y / 2
        if l2.frame.contains(Point(lx, ly)) { return two.devicePixel(x - 20, y - 10)! }
        if l1.frame.contains(Point(lx, ly)) { return one.pixel(lx - 1, ly - 1)! }
        return 0x10
    })
    dev.fill(0xDEAD)
    comp.damage(Rect(1, 1, 1, 1))
    comp.composite()
    t.check("scale: damage is logical, presented as its device pixels",
            devicePixelsAre(dev) { x, y in x >= 2 && x < 4 && y >= 2 && y < 4 ? 0x1000 : 0xDEAD })
    comp.setScale(1)
    t.check("scale: setScale(1): the same memory at 1x, all damaged", comp.scale == 1 && comp.width == 32
            && dev.width == 32 && dev.scale == 1 && pendingDamage(comp) == [Rect(0, 0, 32, 24)])
    comp.composite()
    t.check("scale: at 1x the 2x layer is sampled down, the 1x one copied",
            dev.pixel(10, 5) == two.devicePixel(0, 0) && dev.pixel(11, 6) == two.devicePixel(2, 2)
            && dev.pixel(1, 1) == 0x1000 && dev.pixel(3, 2) == 0x1000 + 102 && dev.pixel(0, 0) == 0x10)
    t.check("scale: compositorInfo names the scale", has(compositorInfo(), " at ") || compositor == nil)
}

@inline(never)
func wmScaleTests(_ t: inout SelfTest, _ font: PSFFont) {
    let dev = Surface(width: 1280, height: 800, color: 0xDEAD)
    dev.setScale(2)
    let comp = Compositor(front: dev)
    comp.add(PatternLayer(frame: comp.bounds, color: 0x102030))
    let theme = WindowTheme(font: font)
    let wm = WindowManager(compositor: comp, theme: theme)
    defer { wm.shutdown() }
    t.check("scale: the WM lays out the logical screen", wm.scale == 2 && wm.screen == Rect(0, 0, 640, 400)
            && wm.taskbar?.frame == Rect(0, 380, 640, 20))
    let a = TestWindow("A", 200, 100, color: 0xA0)
    wm.add(a, at: Point(20, 20))
    t.check("scale: a window's content is at the display's scale, logical size kept",
            a.content.scale == 2 && a.content.width == 200 && a.content.pixelWidth == 400
            && a.contentRect == Rect(22, 42, 200, 100))
    wm.render()
    comp.composite()
    t.check("scale: content fills its device pixels", dev.devicePixel(44, 84) == 0xA0
            && dev.devicePixel(443, 283) == 0xA0 && dev.devicePixel(444, 84) != 0xA0)
    t.check("scale: the 2-px border is 4 device pixels", dev.devicePixel(40, 40) == theme.borderFocused
            && dev.devicePixel(43, 43) == theme.borderFocused && dev.devicePixel(44, 44) != theme.borderFocused)
    t.check("scale: hit testing is logical", wm.hitTest(Point(30, 50))?.part == .content
            && wm.hitTest(Point(30, 30))?.part == .title && a.local(Point(32, 47)) == Point(10, 5))

    // To 1x: the window gets a 1x surface of the same size and a .resize.
    a.events.removeAll()
    comp.setScale(1)
    wm.setScale(1)
    wm.setScreen(comp.bounds)
    t.check("scale: back to 1x, windows rescaled and told", a.content.scale == 1 && a.content.width == 200
            && a.got(.resize(width: 200, height: 100)) && wm.screen == Rect(0, 0, 1280, 800)
            && wm.taskbar?.frame.y == 780)
    wm.render()
    comp.composite()
    t.check("scale: and drawn at 1x", dev.pixel(22, 42) == 0xA0 && dev.pixel(221, 141) == 0xA0)

    // To 3x: the logical screen is 426x266; a big window shrinks to fit.
    let big = TestWindow("big", 600, 300, color: 0xB0)
    wm.add(big, at: Point(10, 10))
    comp.setScale(3)
    wm.setScale(3)
    wm.setScreen(comp.bounds)
    let maxContent = Window.contentSize(frameWidth: wm.workArea.w, frameHeight: wm.workArea.h)
    t.check("scale: a window too big for the new screen shrinks", big.content.scale == 3
            && big.content.width <= maxContent.w && big.content.height <= maxContent.h
            && wm.workArea.contains(big.frame) && wm.workArea.contains(a.frame))
}

@inline(never)
func userWindowScaleTests(_ t: inout SelfTest, _ me: Task, _ font: PSFFont) {
    let dev = Surface(width: 1280, height: 800, color: 0)
    dev.setScale(2)
    let comp = Compositor(front: dev)
    comp.add(PatternLayer(frame: comp.bounds, color: 0x102030))
    let wm = WindowManager(compositor: comp, theme: WindowTheme(font: font))
    testWindowManager = wm
    defer {
        testWindowManager = nil
        wm.shutdown()
    }
    func start(_ args: [String]) -> Process? {
        try? spawnProcess(path: "/bin/wintest", argv: args, output: ConsoleChannel(reader: me), waiter: me)
    }
    func setScale(_ s: Int) {
        comp.setScale(s)
        wm.setScale(s)
        wm.setScreen(comp.bounds)
    }

    // A program that knows nothing about scaling: a 1x buffer, enlarged.
    guard let r = start(["wintest", "noread"]), waitFor(5000, { wm.windows.count == 1 }),
          let legacy = wm.windows.last as? UserWindow else {
        t.check("scale: wintest noread", false)
        return
    }
    t.check("scale: a program's window is 1x by default", legacy.info.scale == 1 && legacy.bufferWidth == 220
            && legacy.content.scale == 1 && legacy.contentIsBuffer)
    _ = waitFor(3000) { legacy.presents > 0 }
    wm.render()
    comp.composite()
    let lc = legacy.contentRect
    t.check("scale: and the compositor shows it twice the size",
            dev.devicePixel(2 * lc.x, 2 * lc.y) == 0x2040C0 && dev.devicePixel(2 * lc.maxX - 1, 2 * lc.maxY - 1) == 0x2040C0
            && dev.devicePixel(2 * lc.maxX, 2 * lc.y) != 0x2040C0)
    killProcess(r.pid)
    _ = waitProcess(r)

    // A program that asks for the display's scale.
    guard let p = start(["wintest", "hidpi"]), waitFor(5000, { wm.windows.count == 1 }),
          let win = wm.windows.last as? UserWindow else {
        t.check("scale: wintest hidpi", false)
        return
    }
    t.check("scale: win_set_scale gives a 2x buffer of the same logical size",
            waitFor(5000) { debugHas(p, "hidpi: scale 2 size 100x60 pixels 200x120") }
            && win.info.scale == 2 && win.bufferWidth == 200 && win.bufferHeight == 120 && win.content.scale == 2
            && win.content.width == 100 && win.contentIsBuffer && win.followsDisplayScale)
    _ = waitFor(3000) { win.presents > 0 }
    wm.render()
    comp.composite()
    let c = win.contentRect
    t.check("scale: its device pixels reach the screen 1:1", dev.devicePixel(2 * c.x + 1, 2 * c.y + 1) == 0xFF0000
            && dev.devicePixel(2 * c.x, 2 * c.y) == 0x000080 && dev.devicePixel(2 * c.x + 2, 2 * c.y + 1) == 0x000080)
    wm.mouse(Point(c.x + 10, c.y + 5), 0)
    t.check("scale: mouse events arrive in buffer pixels (libwiffer makes them logical)",
            waitFor(3000) { debugHas(p, "hidpi: mouse 10 5 b=0") } && win.channel.posted > 0)

    // The display goes to 1x: a resize event, adopted as a 1x buffer.
    setScale(1)
    t.check("scale: a scale change is a resize the program adopts",
            waitFor(5000) { debugHas(p, "hidpi: scale 1 size 100x60 pixels 100x60") && win.contentIsBuffer }
            && debugHas(p, "hidpi: resize 100 60") && win.bufferScale == 1 && win.bufferWidth == 100)
    setScale(2)
    t.check("scale: and back to 2x", waitFor(5000) { win.bufferScale == 2 && win.bufferWidth == 200 && win.contentIsBuffer })

    wm.requestClose(win)
    t.check("scale: the hidpi program exits on close", waitProcess(p) == .exited(0) && wm.windows.isEmpty
            && userWindowFrames == 0)
}
