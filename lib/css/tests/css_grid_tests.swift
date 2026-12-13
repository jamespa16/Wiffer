// Grid property parsing and computed values (gridprops.swift).

private func gridDesc(_ l: CSSGridTrackList) -> String {
    func br(_ b: CSSGridBreadth) -> String {
        switch b.kind {
        case .length: return b.lp.pct != 0 ? "\(Int(b.lp.pct))%" : "\(Int(b.lp.px))"
        case .flex: return "\(b.fr)fr"
        case .auto: return "auto"
        case .minContent: return "min"
        case .maxContent: return "max"
        }
    }
    func tr(_ t: CSSGridTrackSize) -> String {
        if t.fitContent { return "fit(\(Int(t.limit.px)))" }
        let a = br(t.min), b = br(t.max)
        return a == b ? a : "mm(\(a),\(b))"
    }
    func nm(_ a: [[String]], _ i: Int) -> String {
        i < a.count && !a[i].isEmpty ? "[" + a[i].joined(separator: " ") + "] " : ""
    }
    var s = ""
    for (i, t) in l.tracks.enumerated() {
        if i == l.autoRepeatAt {
            s += nm(l.names, i) + (l.autoRepeatFit ? "fit{" : "fill{")
            for (j, r) in l.autoRepeatTracks.enumerated() { s += nm(l.autoRepeatNames, j) + tr(r) + " " }
            s += nm(l.autoRepeatNames, l.autoRepeatTracks.count) + "} "
            if !l.autoRepeatAfter.isEmpty { s += "[" + l.autoRepeatAfter.joined(separator: " ") + "] " }
        } else { s += nm(l.names, i) }
        s += tr(t) + " "
    }
    if l.autoRepeatAt == l.tracks.count && l.autoRepeatAt >= 0 {
        s += nm(l.names, l.tracks.count) + (l.autoRepeatFit ? "fit{" : "fill{")
        for (j, r) in l.autoRepeatTracks.enumerated() { s += nm(l.autoRepeatNames, j) + tr(r) + " " }
        s += nm(l.autoRepeatNames, l.autoRepeatTracks.count) + "}"
        if !l.autoRepeatAfter.isEmpty { s += " [" + l.autoRepeatAfter.joined(separator: " ") + "]" }
    } else { s += nm(l.names, l.tracks.count) }
    while s.hasSuffix(" ") { s.removeLast() }
    return s
}

private func lineDesc(_ g: CSSGridLine) -> String {
    if g.isAuto { return "auto" }
    var s = g.span ? "span " : ""
    if g.n != 0 { s += "\(g.n)" }
    if !g.name.isEmpty { s += (g.n != 0 ? " " : "") + g.name }
    return s
}

func cssGridTests(_ t: Tests) {
    t.section("grid properties")
    let span = TestEl("div")
    let root = TestEl("html", [TestEl("body", [span])])
    func s(_ css: String) -> CSSComputedStyle { styled(root, span, ["div { \(css) }"]) }

    var st = s("display: grid")
    t.check(st.display == .grid, "display: grid")
    st = s("display: inline-grid")
    t.check(st.display == .inlineGrid && st.display.isInlineLevel, "display: inline-grid")
    st = s("display: inline-grid; position: absolute")
    t.check(st.display == .grid, "inline-grid blockifies")

    st = s("grid-template-columns: 100px 1fr 20%")
    t.equal(gridDesc(st.grid.templateColumns), "100 mm(auto,1.0fr) 20%", "fixed, fr, percent")
    st = s("grid-template-columns: repeat(3, 1fr 10px)")
    t.equal(gridDesc(st.grid.templateColumns), "mm(auto,1.0fr) 10 mm(auto,1.0fr) 10 mm(auto,1.0fr) 10", "repeat(N) expands")
    st = s("grid-template-columns: minmax(0, 1fr) [a b] repeat(2, [c] 60px) [d] fit-content(40px) min-content max-content auto")
    t.equal(gridDesc(st.grid.templateColumns), "mm(0,1.0fr) [a b c] 60 [c] 60 [d] fit(40) min max auto", "names, minmax, fit-content, keywords")
    st = s("grid-template-columns: [full-start] repeat(auto-fill, minmax(200px, 1fr)) [full-end]")
    t.equal(gridDesc(st.grid.templateColumns), "[full-start] fill{mm(200,1.0fr) } [full-end]", "auto-fill")
    st = s("grid-template-columns: 10px repeat(auto-fit, 50px) 20px")
    t.equal(gridDesc(st.grid.templateColumns), "10 fit{50 } 20", "auto-fit between tracks")
    st = s("grid-template-columns: repeat(auto-fill, 1fr)")
    t.check(st.grid.templateColumns.isNone, "auto-fill with only an fr track is invalid")
    st = s("grid-template-columns: repeat(2, 10px) repeat(auto-fill, 10px) repeat(auto-fit, 10px)")
    t.check(st.grid.templateColumns.isNone, "two auto repeats are invalid")
    st = s("grid-template-columns: 10px; grid-template-columns: 1fr -5px")
    t.equal(gridDesc(st.grid.templateColumns), "10", "negative track is invalid")
    st = s("grid-template-columns: minmax(1fr, 10px)")
    t.check(st.grid.templateColumns.isNone, "fr minimum is invalid")
    st = s("grid-template-columns: repeat(1000000000, 1px)")
    t.check(st.grid.templateColumns.tracks.count == cssGridMaxTracks, "repeat() count is capped", "\(st.grid.templateColumns.tracks.count)")
    st = s("grid-template-columns: repeat( 6,max( 180px,calc( 100vw - ( 170px ) ) ) )")
    t.check(st.grid.templateColumns.tracks.count == 6 && st.grid.templateColumns.tracks[0].min.lp.resolve(0) == 854,
            "repeat with max()/calc() (Guardian)", gridDesc(st.grid.templateColumns))
    st = s("grid-template-rows: none")
    t.check(st.grid.templateRows.isNone, "none")

    st = s("grid-template-areas: 'a a b' \"c . b\"")
    t.check(st.grid.areaRows == 2 && st.grid.areaColumns == 3 && st.grid.areas.count == 3, "areas parsed")
    if st.grid.areas.count == 3 {
        let b = st.grid.areas[1]
        t.check(b.name == "b" && b.rowStart == 0 && b.rowEnd == 2 && b.colStart == 2 && b.colEnd == 3, "area b rectangle")
    }
    st = s("grid-template-areas: 'a b' 'a b a'")
    t.check(st.grid.areas.isEmpty, "ragged areas are invalid")
    st = s("grid-template-areas: 'a b a'")
    t.check(st.grid.areas.isEmpty, "non-rectangular area is invalid")
    st = s("grid-template-areas: 'a ...b'")
    t.check(st.grid.areaColumns == 3, "dots form one null cell")

    st = s("grid-column: 1 / -1; grid-row: span 2 / foo 3")
    t.equal(lineDesc(st.grid.columnStart) + "|" + lineDesc(st.grid.columnEnd) + "|" + lineDesc(st.grid.rowStart) + "|" + lineDesc(st.grid.rowEnd),
            "1|-1|span 2|3 foo", "grid-column / grid-row")
    st = s("grid-column: content")
    t.equal(lineDesc(st.grid.columnStart) + "|" + lineDesc(st.grid.columnEnd), "content|content", "lone ident copies to the end")
    st = s("grid-column: 2")
    t.equal(lineDesc(st.grid.columnEnd), "auto", "lone number leaves the end auto")
    st = s("grid-area: signup")
    t.equal(lineDesc(st.grid.rowStart) + "|" + lineDesc(st.grid.columnStart) + "|" + lineDesc(st.grid.rowEnd) + "|" + lineDesc(st.grid.columnEnd),
            "signup|signup|signup|signup", "grid-area name")
    st = s("grid-area: 1 / 2 / 3")
    t.equal(lineDesc(st.grid.columnEnd), "auto", "grid-area 3 values")
    st = s("grid-area: span 1")
    t.check(st.grid.rowStart.span && st.grid.rowStart.n == 1 && st.grid.columnStart.isAuto, "grid-area: span 1")
    st = s("grid-column-start: 0")
    t.check(st.grid.columnStart.isAuto, "line 0 is invalid")
    st = s("grid-column-start: span -1")
    t.check(st.grid.columnStart.isAuto, "negative span is invalid")
    st = s("grid-row-start: 99999999")
    t.check(st.grid.rowStart.n == cssGridMaxLine, "line numbers are capped")

    st = s("grid-auto-flow: column dense")
    t.check(st.grid.flowColumn && st.grid.flowDense, "auto-flow column dense")
    st = s("grid-auto-flow: dense")
    t.check(!st.grid.flowColumn && st.grid.flowDense, "auto-flow dense")
    st = s("grid-auto-rows: min-content 20px")
    t.check(st.grid.autoRows.count == 2 && st.grid.autoRows[0].max.kind == .minContent, "auto-rows list")

    st = s("grid-template: 'a b' 40px [x] 'c d' / 1fr 2fr")
    t.equal(gridDesc(st.grid.templateRows), "40 [x] auto", "grid-template rows from areas")
    t.equal(gridDesc(st.grid.templateColumns), "mm(auto,1.0fr) mm(auto,2.0fr)", "grid-template columns")
    t.check(st.grid.areas.count == 4, "grid-template areas")
    st = s("grid-template: 100px / auto 1fr")
    t.equal(gridDesc(st.grid.templateRows) + "|" + gridDesc(st.grid.templateColumns), "100|auto mm(auto,1.0fr)", "grid-template rows / columns")
    st = s("grid: auto-flow dense 50px / 1fr 1fr")
    t.check(!st.grid.flowColumn && st.grid.flowDense && st.grid.autoRows.first?.min.lp.px == 50
            && st.grid.templateColumns.tracks.count == 2 && st.grid.templateRows.isNone, "grid: auto-flow rows")
    st = s("grid: 30px / auto-flow 1fr")
    t.check(st.grid.flowColumn && st.grid.autoColumns.first?.max.kind == .flex && st.grid.templateRows.tracks.count == 1, "grid: auto-flow columns")

    st = s("justify-items: center; justify-self: end; align-content: space-between; justify-content: stretch")
    t.check(st.grid.justifyItems == .center && st.grid.justifySelf == .flexEnd && st.grid.alignContent == .spaceBetween
            && st.justifyContent == .normal, "alignment keywords")
    st = s("place-items: end center; place-content: center")
    t.check(st.alignItems == .flexEnd && st.grid.justifyItems == .center && st.grid.alignContent == .center
            && st.justifyContent == .center, "place-* shorthands")
    st = s("justify-content: start")
    t.check(st.justifyContent == .flexStart, "justify-content: start is not normal")
    st = s("--cols: 3; grid-template-columns: repeat(var(--cols), 10px)")
    t.check(st.grid.templateColumns.tracks.count == 3, "var() in repeat()")

    // Hostile input: nothing traps.
    let junk = ["repeat(", "repeat(0, 1px)", "repeat(auto-fill)", "[a", "[span] 1px", "minmax(1px)", "1fr / / 2fr",
                "'a' 'b' / / x", "span span 1", "1 2", "fit-content()", "repeat(2, repeat(2, 1px))", "'\u{1F600}'",
                "auto-flow auto-flow / 1px", "repeat(-3, 1px)", "minmax(auto, auto, auto)"]
    for j in junk {
        for p in ["grid-template-columns", "grid-template", "grid", "grid-area", "grid-row", "grid-template-areas", "grid-auto-rows"] {
            _ = s("\(p): \(j)")
        }
    }
    t.check(true, "junk grid values do not trap")
}
