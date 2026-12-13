// Reductions of layout bugs seen on live sites (BROWSER_ISSUES.md #6).
// Each case is the smallest page that showed the bug, with the geometry a
// spec-following browser gives it.

private func reproRect(_ e: LayoutEngine, _ id: String) -> LayoutRect {
    guard let n = e.document.getElementById(id), let r = e.rect(of: n) else { return LayoutRect(x: -1, y: -1, w: -1, h: -1) }
    return r
}

private func reproPixel(_ e: LayoutEngine, _ x: Int, _ y: Int, width: Int = 400, height: Int = 300) -> UInt32 {
    var px = [UInt32](repeating: 0, count: width * height)
    px.withUnsafeMutableBufferPointer { p in
        e.paint(into: p.baseAddress!, stride: width, width: width, height: height, scrollX: 0, scrollY: 0)
    }
    return px[y * width + x] & 0xffffff
}

private func reproDesc(_ r: LayoutRect) -> String { "\(r.x),\(r.y) \(r.w)x\(r.h)" }

func layoutReproTests(_ t: Tests) {
    t.section("site reductions")

    // rust-lang.org: body is a min-height: 100vh column flexbox, main is
    // `flex: 1` (basis 0%) and itself a column whose last section is flex: 1.
    // 0% of the body's indefinite height must act as `content`, not 0px
    // (main got no height and the footer covered it), and the column must
    // grow its items into the min-height (the sticky footer).
    var e = layoutPage(t, """
        <!DOCTYPE html><style>
        body { margin: 0; min-height: 100vh; display: flex; flex-direction: column }
        main { flex: 1; display: flex; flex-direction: column }
        main > section:last-child { flex: 1 }
        header { height: 50px } section { height: 30px } footer { height: 20px }
        </style><body><main id=m><header id=h>h</header><section id=s>s</section></main><footer id=f>f</footer></body>
        """, width: 400, height: 300)
    var m = reproRect(e, "m"), s = reproRect(e, "s"), f = reproRect(e, "f")
    t.check(m.y == 0 && m.h == 280, "rust: flex: 1 main fills the min-height column", reproDesc(m))
    t.check(s.y == 50 && s.h == 230, "rust: nested flex: 1 section grows into main's flexed height", reproDesc(s))
    t.check(f.y == 280 && f.h == 20, "rust: footer below main", reproDesc(f))

    // Same, content taller than the viewport: nothing overlaps.
    e = layoutPage(t, """
        <!DOCTYPE html><style>
        body { margin: 0; min-height: 100vh; display: flex; flex-direction: column }
        main { flex: 1 } div { height: 400px }
        </style><body><main id=m><div>tall</div></main><footer id=f>f</footer></body>
        """, width: 400, height: 300)
    m = reproRect(e, "m"); f = reproRect(e, "f")
    t.check(m.h == 400 && f.y == 400, "rust: flex: 1 column item keeps its content height", "\(reproDesc(m)) / \(reproDesc(f))")

    // A column item's automatic minimum height is its content: flex-basis 0
    // in a short fixed-height column does not crush it.
    e = layoutPage(t, """
        <!DOCTYPE html><style>
        body { margin: 0 } #c { display: flex; flex-direction: column; height: 50px } #c > div { flex: 1 1 0px }
        </style><div id=c><div id=a><div style="height:40px"></div></div><div id=b><div style="height:40px"></div></div></div>
        """, width: 400, height: 300)
    let a = reproRect(e, "a"), b = reproRect(e, "b")
    t.check(a.h == 40 && b.y == 40 && b.h == 40, "column item min-height: auto is its content height", "\(reproDesc(a)) / \(reproDesc(b))")

    // apple.com: the hero copy is `position: relative; z-index: 2` inside a
    // `position: relative` (z-index auto) flex item; the hero image is a later
    // absolutely positioned sibling. z-index auto makes no stacking context,
    // so the z-index: 2 copy paints above the image (it was hidden under it:
    // "iPhone" clipped to "iPh").
    e = layoutPage(t, """
        <!DOCTYPE html><style>
        body { margin: 0 } #w { position: relative; height: 100px }
        #content { position: relative } #copy { position: relative; z-index: 2; height: 50px; background: #ff0000 }
        #img { position: absolute; top: 0; left: 0; width: 200px; height: 100px; background: #00ff00 }
        </style><div id=w><div id=content><div id=copy></div></div><div id=img></div></div>
        """, width: 400, height: 300)
    t.check(reproPixel(e, 10, 10) == 0xff0000, "apple: z-index 2 inside a z-index auto layer paints over a later positioned sibling",
            hex([UInt8(reproPixel(e, 10, 10) >> 16 & 255), UInt8(reproPixel(e, 10, 10) >> 8 & 255), UInt8(reproPixel(e, 10, 10) & 255)]))
    t.check(reproPixel(e, 10, 70) == 0x00ff00, "apple: the positioned sibling still paints over the auto layer's own area")
    // A real stacking context (z-index: 0) still contains its children's z-index.
    e = layoutPage(t, """
        <!DOCTYPE html><style>
        body { margin: 0 } #w { position: relative; height: 100px }
        #content { position: relative; z-index: 0 } #copy { position: relative; z-index: 2; height: 50px; background: #ff0000 }
        #img { position: absolute; top: 0; left: 0; width: 200px; height: 100px; background: #00ff00 }
        </style><div id=w><div id=content><div id=copy></div></div><div id=img></div></div>
        """, width: 400, height: 300)
    t.check(reproPixel(e, 10, 10) == 0x00ff00, "z-index inside a z-index: 0 stacking context stays inside it")

    // apple.com hero image and the Guardian's ad placeholder: `left: 50%;
    // transform: translateX(-50%)` centres an absolutely positioned box.
    e = layoutPage(t, """
        <!DOCTYPE html><style>
        body { margin: 0 } #w { position: relative; height: 100px }
        #c { position: absolute; left: 50%; top: 10px; width: 100px; height: 20px; transform: translate(-50%, -50%) }
        #s { width: 40px; height: 10px; transform: translateY(5px) }
        </style><div id=w><div id=c></div></div><div id=s></div>
        """, width: 400, height: 300)
    let c = reproRect(e, "c"), sb = reproRect(e, "s")
    t.check(c.x == 150 && c.y == 0, "translate(-50%, -50%) centres on left: 50%", reproDesc(c))
    t.check(sb.y == 105, "translateY on a static block", reproDesc(sb))

    // apple.com: the hero buttons are a static flex item with z-index: 3;
    // z-index applies to flex items, so they paint over the later
    // absolutely positioned image.
    e = layoutPage(t, """
        <!DOCTYPE html><style>
        body { margin: 0 } #w { position: relative; height: 100px }
        #content { display: flex; flex-direction: column; position: relative }
        #ctas { z-index: 3; height: 50px; background: #ff0000 }
        #img { position: absolute; top: 0; left: 0; width: 200px; height: 100px; background: #00ff00 }
        </style><div id=w><div id=content><div id=ctas></div></div><div id=img></div></div>
        """, width: 400, height: 300)
    t.check(reproPixel(e, 10, 10) == 0xff0000, "apple: a static flex item with z-index paints over a later positioned box")
    e = layoutPage(t, """
        <!DOCTYPE html><style>
        body { margin: 0 } #w { position: relative; height: 100px }
        #ctas { z-index: 3; height: 50px; background: #ff0000 }
        #img { position: absolute; top: 0; left: 0; width: 200px; height: 100px; background: #00ff00 }
        </style><div id=w><div id=ctas></div><div id=img></div></div>
        """, width: 400, height: 300)
    t.check(reproPixel(e, 10, 10) == 0x00ff00, "z-index on a static block (not a flex item) does nothing")
}
