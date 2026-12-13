// CSS Grid layout (grid.swift): positions and sizes.

private func gridRect(_ e: LayoutEngine, _ id: String) -> LayoutRect {
    guard let n = e.document.getElementById(id), let r = e.rect(of: n) else { return LayoutRect(x: -1, y: -1, w: -1, h: -1) }
    return r
}

private func gridDesc(_ r: LayoutRect) -> String { "\(r.x),\(r.y) \(r.w)x\(r.h)" }

private func gridIs(_ r: LayoutRect, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Bool {
    abs(r.x - x) < 0.6 && abs(r.y - y) < 0.6 && abs(r.w - w) < 0.6 && abs(r.h - h) < 0.6
}

func layoutGridTests(_ t: Tests) {
    t.section("grid")
    func page(_ css: String, _ body: String, width: Int = 400) -> LayoutEngine {
        layoutPage(t, "<!DOCTYPE html><style>body { margin: 0 } \(css)</style><body>\(body)</body>", width: width, height: 300)
    }
    func check(_ e: LayoutEngine, _ id: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ what: String) {
        let r = gridRect(e, id)
        t.check(gridIs(r, x, y, w, h), what, "\(id): \(gridDesc(r)), want \(x),\(y) \(w)x\(h)")
    }

    // Fixed + fr columns, auto rows from content, gaps.
    var e = page("#g { display: grid; grid-template-columns: 100px 1fr 2fr; gap: 10px 20px } #g > div { height: 30px } #g > #d { height: 50px }",
                 "<div id=g><div id=a></div><div id=b></div><div id=c></div><div id=d></div></div>")
    check(e, "a", 0, 0, 100, 30, "fixed column")
    check(e, "b", 120, 0, 260.0 / 3, 30, "1fr column")
    check(e, "c", 140 + 260.0 / 3, 0, 520.0 / 3, 30, "2fr column")
    check(e, "d", 0, 40, 100, 50, "second row after row-gap")
    check(e, "g", 0, 0, 400, 90, "container height is the rows")

    // repeat(auto-fill, minmax(120px, 1fr)) with a 20px gap: three tracks fit in 400px.
    e = page("#g { display: grid; grid-template-columns: repeat(auto-fill, minmax(120px, 1fr)); column-gap: 20px } #g > div { height: 10px }",
             "<div id=g><div id=a></div><div id=b></div><div id=c></div><div id=d></div></div>")
    check(e, "a", 0, 0, 120, 10, "auto-fill: three 120px tracks fill 400px")
    check(e, "b", 140, 0, 120, 10, "auto-fill second")
    check(e, "d", 0, 10, 120, 10, "auto-fill wraps to a new row")
    e = page("#g { display: grid; grid-template-columns: repeat(auto-fit, minmax(100px, 1fr)) } #g > div { height: 10px }",
             "<div id=g><div id=a></div><div id=b></div></div>")
    check(e, "b", 200, 0, 200, 10, "auto-fit collapses empty tracks; fr fills")

    // Areas.
    e = page("""
        #g { display: grid; grid-template-areas: "head head" "nav main" "foot foot"; grid-template-columns: 100px 1fr;
             grid-template-rows: 40px 100px 20px }
        #h { grid-area: head } #n { grid-area: nav } #m { grid-area: main } #f { grid-area: foot }
        """, "<div id=g><div id=f></div><div id=m></div><div id=n></div><div id=h></div></div>")
    check(e, "h", 0, 0, 400, 40, "area head")
    check(e, "n", 0, 40, 100, 100, "area nav")
    check(e, "m", 100, 40, 300, 100, "area main")
    check(e, "f", 0, 140, 400, 20, "area foot")

    // Explicit lines, spans, negative lines, named lines.
    e = page("""
        #g { display: grid; grid-template-columns: [full-start] 50px [content-start] 1fr [content-end] 50px [full-end]; grid-auto-rows: 20px }
        #a { grid-column: content } #b { grid-column: 1 / -1 } #c { grid-column: span 2 } #d { grid-column: content-end / span 1; grid-row: 1 }
        #e { grid-column: -2; grid-row: span 2 }
        """, "<div id=g><div id=a></div><div id=b></div><div id=c></div><div id=d></div><div id=e></div></div>")
    check(e, "a", 50, 0, 300, 20, "named area from [content-start]/[content-end]")
    check(e, "d", 350, 0, 50, 20, "named line + span, definite row")
    check(e, "b", 0, 20, 400, 20, "1 / -1 spans the explicit grid")
    check(e, "c", 0, 40, 350, 20, "span 2 auto-placed")
    check(e, "e", 350, 40, 50, 40, "negative line, row span")

    // Auto-flow column (the Guardian carousel): items go across, one row.
    e = page("#g { display: grid; grid-auto-flow: column; grid-template-columns: repeat(4, 1fr); grid-template-rows: 1fr; gap: 20px } #g > div { height: 30px }",
             "<div id=g><div id=a></div><div id=b></div><div id=c></div><div id=d></div></div>")
    check(e, "a", 0, 0, 85, 30, "column flow first")
    check(e, "d", 315, 0, 85, 30, "column flow fourth on the same row")
    e = page("#g { display: grid; grid-auto-flow: column; grid-template-rows: 10px 10px; grid-auto-columns: 50px }",
             "<div id=g><div id=a></div><div id=b></div><div id=c></div></div>")
    check(e, "b", 0, 10, 50, 10, "column flow fills the column first")
    check(e, "c", 50, 0, 50, 10, "then an implicit column")

    // Dense packing fills the hole a wide item left.
    let denseBody = "<div id=g><div id=a></div><div id=w></div><div id=b></div></div>"
    let denseCSS = "#g { display: grid; grid-template-columns: repeat(3, 50px); grid-auto-rows: 10px } #w { grid-column: span 3 }"
    e = page(denseCSS, denseBody)
    check(e, "b", 0, 20, 50, 10, "sparse: after the wide item")
    e = page(denseCSS + " #g { grid-auto-flow: dense }", denseBody)
    check(e, "b", 50, 0, 50, 10, "dense: back-fills row 1")

    // Alignment.
    e = page("""
        #g { display: grid; grid-template-columns: 100px 100px; grid-template-rows: 60px; justify-content: center; align-items: center }
        #a { width: 40px; height: 20px; justify-self: end } #b { height: 20px; align-self: end }
        """, "<div id=g><div id=a></div><div id=b></div></div>")
    check(e, "a", 160, 20, 40, 20, "justify-content center, justify-self end, align-items center")
    check(e, "b", 200, 40, 100, 20, "align-self end, stretch width")
    e = page("#g { display: grid; grid-template-columns: 50px 50px; justify-content: space-between; height: 100px; align-content: end } #g > div { height: 10px }",
             "<div id=g><div id=a></div><div id=b></div></div>")
    check(e, "b", 350, 90, 50, 10, "space-between columns, align-content end")
    e = page("#g { display: grid; grid-template-columns: 1fr; height: 100px; grid-template-rows: auto auto } #a > div { height: 10px }",
             "<div id=g><div id=a><div></div></div><div id=b></div></div>")
    check(e, "a", 0, 0, 400, 55, "auto rows share the free space of a definite height; items stretch")
    check(e, "b", 0, 55, 400, 45, "second stretched row")
    e = page("#g { display: grid; grid-template-columns: 100px; } #a { margin: 0 auto; width: 20px; height: 5px }", "<div id=g><div id=a></div></div>")
    check(e, "a", 40, 0, 20, 5, "auto margins center in the area")

    // Intrinsic tracks: auto columns size to content; min/max-content.
    e = page("#g { display: grid; grid-template-columns: auto 1fr; justify-content: start } #a { width: 70px; height: 5px } #b { height: 5px }",
             "<div id=g><div id=a></div><div id=b></div></div>")
    check(e, "b", 70, 0, 330, 5, "auto column takes the item's width, fr the rest")
    e = page("#g { display: grid; grid-template-columns: max-content max-content; justify-content: start } #a, #b { height: 5px }",
             "<div id=g><div id=a><span style='display:inline-block;width:30px'></span></div><div id=b><span style='display:inline-block;width:45px'></span></div></div>")
    check(e, "b", 30, 0, 45, 5, "max-content columns")
    e = page("#g { display: grid; grid-template-columns: 60px 60px auto } #w { grid-column: 1 / 4; width: 300px; height: 5px } #x { height: 5px }",
             "<div id=g><div id=w></div><div id=x></div></div>")
    check(e, "w", 0, 0, 300, 5, "spanning item")
    e = page("#g { display: grid; grid-template-columns: 50% 1fr; } #a { height: 5px } #b { height: 5px }",
             "<div id=g><div id=a></div><div id=b></div></div>")
    check(e, "b", 200, 0, 200, 5, "percentage column")

    // Nested grid and inline-grid shrink-to-fit.
    e = page("""
        #g { display: grid; grid-template-columns: 1fr 1fr } #n { display: grid; grid-template-columns: 1fr 3fr }
        #n > div { height: 10px }
        """, "<div id=g><div></div><div id=n><div id=p></div><div id=q></div></div></div>")
    check(e, "q", 250, 0, 150, 10, "nested grid inside a grid area")
    e = page("#i { display: inline-grid; grid-template-columns: 20px 30px; column-gap: 5px } #i > div { height: 10px }",
             "<span id=i><div></div><div></div></span>")
    t.check(abs(gridRect(e, "i").w - 55) < 0.6, "inline-grid shrinks to its tracks", gridDesc(gridRect(e, "i")))
    e = page("#f { display: flex } #g { display: grid; grid-template-columns: 40px 40px; gap: 4px } #g > div { height: 5px }",
             "<div id=f><div id=g><div></div><div></div></div></div>")
    t.check(abs(gridRect(e, "g").w - 84) < 0.6, "grid as a flex item has its max-content width", gridDesc(gridRect(e, "g")))

    // Implicit lines before the explicit grid, abspos children.
    e = page("#g { display: grid; grid-template-columns: 100px; grid-auto-columns: 30px; position: relative } #a { grid-column: -3; height: 5px } #b { height: 5px }" +
             " #p { position: absolute; top: 0; right: 0; width: 7px; height: 7px }",
             "<div id=g><div id=a></div><div id=b></div><div id=p></div></div>")
    check(e, "a", 0, 0, 30, 5, "negative line past the start adds an implicit column")
    check(e, "b", 30, 0, 100, 5, "explicit column moves right")
    check(e, "p", 393, 0, 7, 7, "abspos child uses the grid as containing block")

    // Guardian highlights carousel (reduced from theguardian.com/international, 1024 wide):
    // six cards across one row instead of stacking.
    e = page("""
        .hl { display: grid; gap: 20px; padding: 0; grid-auto-columns: 1fr; grid-auto-flow: column; overflow-x: auto; overflow-y: hidden;
              position: relative; grid-template-columns: repeat( 6,max( 180px,calc( 100vw - ( 170px ) ) ) ) }
        @media (min-width: 740px) { .hl { grid-template-columns: repeat(6,1fr) } }
        .card { scroll-snap-align: start; grid-area: span 1; position: relative; display: flex; }
        .card > div { height: 120px; flex: 1 }
        """, "<ul class=hl>" + (1...6).map { "<li class=card id=c\($0)><div>card</div></li>" }.joined() + "</ul><nav id=nav>nav</nav>", width: 1024)
    let c1 = gridRect(e, "c1"), c6 = gridRect(e, "c6"), nav = gridRect(e, "nav")
    t.check(abs(c1.y - c6.y) < 0.6 && c6.x > 800 && abs(c1.w - (1024 - 100) / 6) < 1, "guardian: six highlight cards in one row",
            "\(gridDesc(c1)) / \(gridDesc(c6))")
    t.check(nav.y < 200, "guardian: content after the carousel stays near the top", gridDesc(nav))

    // Guardian masthead: named lines with 0px / minmax(0, 1fr) gutters.
    e = page("""
        .grid { display: grid; grid-template-columns: [viewport-start] minmax(0,1fr) [content-start main-column-start] repeat(12,60px) [content-end main-column-end] minmax(0,1fr) [viewport-end];
                column-gap: 20px }
        .nav { grid-column: content-start/content-end; height: 30px } .full { grid-column: viewport-start / viewport-end; height: 10px }
        """, "<div class=grid><div class=full id=full></div><div class=nav id=gnav></div></div>", width: 1024)
    check(e, "full", 0, 0, 1024, 10, "guardian: full-bleed row")
    // 12 x 60 + 11 x 20 = 940; 1024 - 940 - 2 x 20 gaps = 44 for the two gutters.
    check(e, "gnav", 42, 10, 940, 30, "guardian: content column centred")

    // BBC "NEWS" logo: an svg with height: 100% in a 26px-high single-row
    // grid resolves against the grid area, not its intrinsic 150px.
    e = page("#h { display: grid; place-items: center; height: 26px } #h svg { width: auto; height: 100%; display: block }",
             "<h1 id=h><svg id=s viewBox='0 0 100 26'></svg></h1><p id=after>x</p>")
    let s = gridRect(e, "s")
    t.check(abs(s.h - 26) < 0.6 && abs(s.w - 100) < 1, "bbc: percentage-height svg in a definite single-row grid", gridDesc(s))

    // MDN narrow header: 1fr min-content min-content; the fixed-width
    // search button sits right of the breadcrumbs, not over them.
    e = page("""
        .navigation { display: grid; grid-template-columns: 1fr min-content min-content; height: 2.9rem; justify-items: start; align-items: center }
        .search { display: flex; width: 5rem; height: 20px } .theme { white-space: nowrap }
        """, "<nav class=navigation><div id=crumbs>Web JavaScript</div><div id=sw><button class=search id=btn>S</button></div><div class=theme id=th>Theme</div></nav>",
        width: 400)
    let crumbs = gridRect(e, "crumbs"), btn = gridRect(e, "btn"), th = gridRect(e, "th")
    t.check(btn.w >= 80 && btn.x >= crumbs.x + crumbs.w - 0.5 && th.x >= btn.x + btn.w - 0.5 && th.x + th.w <= 400.5,
            "mdn: min-content columns hold the search button and theme", "\(gridDesc(crumbs)) / \(gridDesc(btn)) / \(gridDesc(th))")

    // Hostile: huge spans and line numbers stay capped and fast.
    e = page("#g { display: grid; grid-template-columns: repeat(1000, 1px) } #a { grid-column: 9999 / span 9999; grid-row: -9999 } #b { grid-row: span 5000 }",
             "<div id=g><div id=a></div><div id=b></div>" + String(repeating: "<div></div>", count: 300) + "</div>")
    t.check(gridRect(e, "a").w >= 0, "huge grid lines do not trap")
}
