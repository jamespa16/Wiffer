// Reductions of layout bugs seen on live sites (BROWSER_ISSUES.md #6).
// Each case is the smallest page that showed the bug, with the geometry a
// spec-following browser gives it.

private func reproRect(_ e: LayoutEngine, _ id: String) -> LayoutRect {
    guard let n = e.document.getElementById(id), let r = e.rect(of: n) else { return LayoutRect(x: -1, y: -1, w: -1, h: -1) }
    return r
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
}
