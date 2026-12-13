// CSS Grid properties (CSS Grid Level 1): track lists with line names,
// repeat() (integer, auto-fill, auto-fit), minmax(), fit-content(), fr;
// grid-template-areas; grid-auto-*; line-based placement; and the
// grid-template / grid / grid-row / grid-column / grid-area / place-*
// shorthands. Layout is lib/layout/grid.swift.
//
// Specified values are encoded in `CSSValue`:
//   track list   .ident("none") or .list(items), where an item is
//                .string(name)                       a line name at the current line
//                .list([.keyword(0), min, max])      a track (breadths below)
//                .list([.keyword(1), .dimension])    fit-content(<length-percentage>)
//                .list([.keyword(2 | 3), items...])  repeat(auto-fill | auto-fit, items)
//   breadth      .dimension(calc), .number(fr, false), .ident(auto | min-content | max-content)
//   line         .ident("auto") or .list([.number(n), .string(name), .number(span ? 1 : 0)])
//   areas        .ident("none") or .list([.string(row), ...])
//   auto-flow    .number(bits): 1 column, 2 dense
//
// Hostile input: integer repeat() expansion, line numbers, area sizes and
// name counts are all capped.

let cssGridMaxTracks = 1000
let cssGridMaxLine = 10_000
private let cssGridMaxAreaCells = 10_000
private let cssGridMaxNamesPerLine = 32

// MARK: - Computed types

enum CSSGridBreadthKind: UInt8 { case length, flex, auto, minContent, maxContent }

struct CSSGridBreadth {
    var kind = CSSGridBreadthKind.auto
    var lp = CSSLP()
    var fr = 0.0
    init() {}
    init(kind: CSSGridBreadthKind) { self.kind = kind }
}

struct CSSGridTrackSize {
    var min = CSSGridBreadth()
    var max = CSSGridBreadth()
    /// fit-content(limit): min auto, max max-content clamped to `limit`.
    var fitContent = false
    var limit = CSSLP()
    init() {}
}

struct CSSGridTrackList {
    var tracks: [CSSGridTrackSize] = []
    /// tracks.count + 1 entries (empty for `none`).
    var names: [[String]] = []
    /// Index in `tracks` where the auto repetition goes; -1: none.
    var autoRepeatAt = -1
    var autoRepeatFit = false
    var autoRepeatTracks: [CSSGridTrackSize] = []
    /// autoRepeatTracks.count + 1 entries.
    var autoRepeatNames: [[String]] = []
    /// Names written right after the repeat(): on the line after the last repetition.
    var autoRepeatAfter: [String] = []
    init() {}
    var isNone: Bool { tracks.isEmpty && autoRepeatAt < 0 }
}

struct CSSGridArea {
    var name: String
    /// 0-based lines: rows [rowStart, rowEnd), columns [colStart, colEnd).
    var rowStart: Int, rowEnd: Int, colStart: Int, colEnd: Int
}

struct CSSGridLine {
    var span = false
    /// The integer (0 when absent).
    var n = 0
    var name = ""
    init() {}
    var isAuto: Bool { !span && n == 0 && name.isEmpty }
}

struct CSSGridStyle {
    var templateColumns = CSSGridTrackList()
    var templateRows = CSSGridTrackList()
    var autoColumns: [CSSGridTrackSize] = [CSSGridTrackSize()]
    var autoRows: [CSSGridTrackSize] = [CSSGridTrackSize()]
    var areas: [CSSGridArea] = []
    var areaRows = 0, areaColumns = 0
    var flowColumn = false, flowDense = false
    var columnStart = CSSGridLine(), columnEnd = CSSGridLine()
    var rowStart = CSSGridLine(), rowEnd = CSSGridLine()
    /// .auto = normal (stretch for grid items).
    var justifyItems = CSSAlign.auto
    var justifySelf = CSSAlign.auto
    var alignContent = CSSJustifyContent.normal
    init() {}
}

/// Immutable storage for a non-default CSSGridStyle (every write makes a new box).
final class CSSGridStyleBox {
    let value: CSSGridStyle
    init(_ v: CSSGridStyle) { value = v }
}

private let cssGridDefaultStyle = CSSGridStyle()

extension CSSComputedStyle {
    var grid: CSSGridStyle {
        get { gridBox?.value ?? cssGridDefaultStyle }
        set { gridBox = CSSGridStyleBox(newValue) }
    }
}

/// True if two computed styles' grid properties lay out the same.
func cssGridStylesEqual(_ a: CSSComputedStyle, _ b: CSSComputedStyle) -> Bool {
    if a.gridBox === b.gridBox { return true }
    return cssGridStyleEqual(a.grid, b.grid)
}

// MARK: - Equality (restyle: does a change need relayout?)

private func cssGridEqLP(_ a: CSSLP, _ b: CSSLP) -> Bool {
    a.px == b.px && a.pct == b.pct && a.pctRef == b.pctRef && a.lo == b.lo && a.hi == b.hi
}
private func cssGridEqBreadth(_ a: CSSGridBreadth, _ b: CSSGridBreadth) -> Bool {
    a.kind == b.kind && a.fr == b.fr && cssGridEqLP(a.lp, b.lp)
}
private func cssGridEqTracks(_ a: [CSSGridTrackSize], _ b: [CSSGridTrackSize]) -> Bool {
    if a.count != b.count { return false }
    for k in 0..<a.count {
        let x = a[k], y = b[k]
        if !cssGridEqBreadth(x.min, y.min) || !cssGridEqBreadth(x.max, y.max) || x.fitContent != y.fitContent
            || !cssGridEqLP(x.limit, y.limit) { return false }
    }
    return true
}
private func cssGridEqList(_ a: CSSGridTrackList, _ b: CSSGridTrackList) -> Bool {
    cssGridEqTracks(a.tracks, b.tracks) && a.names == b.names && a.autoRepeatAt == b.autoRepeatAt
        && a.autoRepeatFit == b.autoRepeatFit && cssGridEqTracks(a.autoRepeatTracks, b.autoRepeatTracks)
        && a.autoRepeatNames == b.autoRepeatNames && a.autoRepeatAfter == b.autoRepeatAfter
}
private func cssGridEqLine(_ a: CSSGridLine, _ b: CSSGridLine) -> Bool { a.span == b.span && a.n == b.n && a.name == b.name }

/// True if two grid styles lay out the same.
func cssGridStyleEqual(_ a: CSSGridStyle, _ b: CSSGridStyle) -> Bool {
    if a.flowColumn != b.flowColumn || a.flowDense != b.flowDense || a.justifyItems != b.justifyItems
        || a.justifySelf != b.justifySelf || a.alignContent != b.alignContent { return false }
    if !cssGridEqLine(a.columnStart, b.columnStart) || !cssGridEqLine(a.columnEnd, b.columnEnd)
        || !cssGridEqLine(a.rowStart, b.rowStart) || !cssGridEqLine(a.rowEnd, b.rowEnd) { return false }
    if a.areaRows != b.areaRows || a.areaColumns != b.areaColumns || a.areas.count != b.areas.count { return false }
    for k in 0..<a.areas.count {
        let x = a.areas[k], y = b.areas[k]
        if x.name != y.name || x.rowStart != y.rowStart || x.rowEnd != y.rowEnd || x.colStart != y.colStart || x.colEnd != y.colEnd { return false }
    }
    return cssGridEqList(a.templateColumns, b.templateColumns) && cssGridEqList(a.templateRows, b.templateRows)
        && cssGridEqTracks(a.autoColumns, b.autoColumns) && cssGridEqTracks(a.autoRows, b.autoRows)
}

// MARK: - Parsing helpers

private func cssGridIdent(_ c: CSSComponent) -> String? {
    if case .token(.ident(let s)) = c { return s }
    return nil
}

/// A <custom-ident> usable as a grid line name (case-sensitive).
private func cssGridCustomIdent(_ c: CSSComponent) -> String? {
    guard let s = cssGridIdent(c) else { return nil }
    switch cssLower(s) {
    case "span", "auto", "inherit", "initial", "unset", "default", "revert", "revert-layer": return nil
    default: return s
    }
}

private func cssGridIsSlash(_ c: CSSComponent) -> Bool {
    if case .token(.delim(0x2f)) = c { return true }
    return false
}

private func cssGridSplitSlash(_ c: [CSSComponent]) -> [[CSSComponent]] {
    var out: [[CSSComponent]] = [[]]
    for x in c { if cssGridIsSlash(x) { out.append([]) } else { out[out.count - 1].append(x) } }
    return out
}

private func cssGridSplitComma(_ c: [CSSComponent]) -> [[CSSComponent]] {
    var out: [[CSSComponent]] = [[]]
    for x in c { if case .token(.comma) = x { out.append([]) } else { out[out.count - 1].append(x) } }
    return out
}

/// <track-breadth> (flex allowed only when `flex`).
private func cssGridBreadth(_ c: CSSComponent, flex: Bool) -> CSSValue? {
    if let id = cssGridIdent(c) {
        switch cssLower(id) {
        case "auto": return .ident("auto")
        case "min-content", "-webkit-min-content", "-moz-min-content": return .ident("min-content")
        case "max-content", "-webkit-max-content", "-moz-max-content": return .ident("max-content")
        default: return nil
        }
    }
    if case .token(.dimension(let v, let unit, _)) = c, cssLower(unit) == "fr" {
        guard flex, v >= 0, v.isFinite else { return nil }
        return .number(min(v, 1e6), false)
    }
    guard let v = cssParseLengthPercentage(c), !v.isNegativeLiteral else { return nil }
    return .dimension(v)
}

/// <track-size>: a breadth, minmax(), fit-content().
private func cssGridTrackSize(_ c: CSSComponent) -> CSSValue? {
    if case .function(let n, let args) = c {
        switch cssLower(n) {
        case "minmax":
            let parts = cssGridSplitComma(args)
            guard parts.count == 2, parts[0].count == 1, parts[1].count == 1,
                  let lo = cssGridBreadth(parts[0][0], flex: false),
                  let hi = cssGridBreadth(parts[1][0], flex: true) else { return nil }
            return .list([.keyword(0), lo, hi])
        case "fit-content":
            guard args.count == 1, let v = cssParseLengthPercentage(args[0]), !v.isNegativeLiteral else { return nil }
            return .list([.keyword(1), .dimension(v)])
        default: break
        }
    }
    guard let b = cssGridBreadth(c, flex: true) else { return nil }
    if case .number = b { return .list([.keyword(0), .ident("auto"), b]) }
    return .list([.keyword(0), b, b])
}

private func cssGridIsFixedTrack(_ v: CSSValue) -> Bool {
    guard case .list(let l) = v, l.count >= 2 else { return false }
    if case .keyword(1) = l[0] { return false }
    if case .dimension = l[1] { return true }
    if l.count > 2, case .dimension = l[2] { if case .number = l[1] { return false }; return true }
    return false
}

/// Line names in a `[...]` block.
private func cssGridNames(_ inner: [CSSComponent], into out: inout [CSSValue]) -> Bool {
    for x in inner {
        guard let s = cssGridCustomIdent(x) else { return false }
        out.append(.string(s))
    }
    return true
}

/// The items of repeat(): names and track sizes.
private func cssGridRepeatBody(_ c: [CSSComponent], fixedOnly: Bool) -> [CSSValue]? {
    var out: [CSSValue] = []
    var tracks = 0
    for x in c {
        if case .block(0x5b, let inner) = x {
            if !cssGridNames(inner, into: &out) { return nil }
            continue
        }
        guard let t = cssGridTrackSize(x) else { return nil }
        if fixedOnly && !cssGridIsFixedTrack(t) { return nil }
        out.append(t)
        tracks += 1
    }
    return tracks > 0 ? out : nil
}

/// <track-list> | <auto-track-list> (`names` and `repeats` false: <track-size>+ for grid-auto-*).
func cssGridParseTrackList(_ c: [CSSComponent], names: Bool = true, repeats: Bool = true) -> CSSValue? {
    if c.count == 1, let id = cssGridIdent(c[0]), cssLower(id) == "none" {
        return names ? .ident("none") : nil
    }
    guard !c.isEmpty, c.count <= 4096 else { return nil }
    var out: [CSSValue] = []
    var tracks = 0
    var sawAuto = false
    for x in c {
        if case .block(0x5b, let inner) = x {
            guard names, cssGridNames(inner, into: &out) else { return nil }
            continue
        }
        if case .function(let n, let args) = x, cssLower(n) == "repeat" {
            guard repeats else { return nil }
            var parts = cssGridSplitComma(args)
            guard parts.count == 2, parts[0].count == 1 else { return nil }
            if let id = cssGridIdent(parts[0][0]) {
                let l = cssLower(id)
                guard l == "auto-fill" || l == "auto-fit", !sawAuto else { return nil }
                guard let body = cssGridRepeatBody(parts[1], fixedOnly: true) else { return nil }
                sawAuto = true
                out.append(.list([.keyword(l == "auto-fill" ? 2 : 3)] + body))
                continue
            }
            guard case .token(.number(let nv, true)) = parts[0][0], nv >= 1 else { return nil }
            guard let body = cssGridRepeatBody(parts[1], fixedOnly: false) else { return nil }
            parts = []
            var bodyTracks = 0
            for b in body { if case .list = b { bodyTracks += 1 } }
            // Expand, capped at cssGridMaxTracks tracks in all.
            var times = Int(min(nv, Double(cssGridMaxTracks)))
            let room = max(0, cssGridMaxTracks - tracks)
            if bodyTracks * times > room { times = max(room / max(bodyTracks, 1), 0) }
            for _ in 0..<times { out.append(contentsOf: body) }
            tracks += bodyTracks * times
            continue
        }
        guard let t = cssGridTrackSize(x) else { return nil }
        if tracks < cssGridMaxTracks { out.append(t); tracks += 1 }
    }
    if tracks == 0 && !sawAuto { return nil }
    return .list(out)
}

/// <grid-line>.
func cssGridParseLine(_ c: [CSSComponent]) -> CSSValue? {
    guard !c.isEmpty, c.count <= 3 else { return nil }
    if c.count == 1, let id = cssGridIdent(c[0]), cssLower(id) == "auto" { return .ident("auto") }
    var span = false, num: Int? = nil, name: String? = nil
    for x in c {
        if let id = cssGridIdent(x), cssLower(id) == "span" {
            if span { return nil }
            span = true; continue
        }
        if case .token(.number(let v, true)) = x {
            if num != nil { return nil }
            let n = Int(max(Double(-cssGridMaxLine), min(Double(cssGridMaxLine), v)))
            if n == 0 { return nil }
            num = n; continue
        }
        if let s = cssGridCustomIdent(x) {
            if name != nil { return nil }
            name = s; continue
        }
        return nil
    }
    // `span` must come first or last, never between the number and the name.
    if span, c.count == 3 {
        if let id = cssGridIdent(c[1]), cssLower(id) == "span" { return nil }
    }
    if span {
        if let n = num, n < 0 { return nil }
        if num == nil && name == nil { return nil }
    } else if num == nil && name == nil { return nil }
    return .list([.number(Double(num ?? 0), true), .string(name ?? ""), .number(span ? 1 : 0, true)])
}

/// The cells of one grid-template-areas row: names, "" for `.` cells; nil if invalid.
private func cssGridAreaRow(_ s: String) -> [String]? {
    var out: [String] = []
    var cur: [UInt8] = []
    var dots = false
    func flush() {
        if dots { out.append("") }
        else if !cur.isEmpty { out.append(String(decoding: cur, as: UTF8.self)) }
        cur = []; dots = false
    }
    for b in s.utf8 {
        let c = Int(b)
        if cssIsWS(c) { flush(); continue }
        if c == 0x2e {
            if !cur.isEmpty { flush() }
            dots = true; continue
        }
        if cssIsNameChar(c) {
            if dots { flush() }
            cur.append(b)
            if cur.count > 256 { return nil }
            continue
        }
        return nil
    }
    flush()
    return out
}

/// Parse area rows into (rows, columns, areas); nil if not rectangular.
func cssGridParseAreas(_ rows: [String]) -> (Int, Int, [CSSGridArea])? {
    guard !rows.isEmpty else { return nil }
    var cols = -1
    var areas: [CSSGridArea] = []
    var index: [String: Int] = [:]
    for (r, s) in rows.enumerated() {
        guard let cells = cssGridAreaRow(s), !cells.isEmpty else { return nil }
        if cols < 0 { cols = cells.count } else if cols != cells.count { return nil }
        if rows.count * cols > cssGridMaxAreaCells { return nil }
        var c = 0
        while c < cells.count {
            let name = cells[c]
            if name.isEmpty { c += 1; continue }
            var e = c + 1
            while e < cells.count && cells[e] == name { e += 1 }
            if let k = index[name] {
                // Must continue the same rectangle on the next row.
                let a = areas[k]
                guard a.colStart == c, a.colEnd == e, a.rowEnd == r else { return nil }
                areas[k].rowEnd = r + 1
            } else {
                index[name] = areas.count
                areas.append(CSSGridArea(name: name, rowStart: r, rowEnd: r + 1, colStart: c, colEnd: e))
            }
            c = e
        }
        // A name used on this row must form its rectangle (no gaps between runs).
        for a in areas where a.rowEnd == r + 1 {
            var hits = 0
            for x in cells where x == a.name { hits += 1 }
            if hits != a.colEnd - a.colStart { return nil }
        }
    }
    return (rows.count, cols, areas)
}

func cssGridParseAreasValue(_ c: [CSSComponent]) -> CSSValue? {
    if c.count == 1, let id = cssGridIdent(c[0]) { return cssLower(id) == "none" ? .ident("none") : nil }
    var rows: [String] = []
    for x in c {
        guard case .token(.string(let s)) = x else { return nil }
        rows.append(s)
    }
    guard cssGridParseAreas(rows) != nil else { return nil }
    return .list(rows.map { .string($0) })
}

private func cssGridAutoFlow(_ c: [CSSComponent]) -> CSSValue? {
    guard !c.isEmpty, c.count <= 2 else { return nil }
    var bits = 0, dir = false, dense = false
    for x in c {
        guard let id = cssGridIdent(x) else { return nil }
        switch cssLower(id) {
        case "row": if dir { return nil }; dir = true
        case "column": if dir { return nil }; dir = true; bits |= 1
        case "dense": if dense { return nil }; dense = true; bits |= 2
        default: return nil
        }
    }
    return .number(Double(bits), true)
}

/// Longhands defined here.
func cssIsGridProp(_ p: CSSProp) -> Bool {
    switch p {
    case .gridTemplateColumns, .gridTemplateRows, .gridTemplateAreas, .gridAutoColumns, .gridAutoRows,
         .gridAutoFlow, .gridColumnStart, .gridColumnEnd, .gridRowStart, .gridRowEnd:
        return true
    default: return false
    }
}

func cssParseGridLonghand(_ p: CSSProp, _ c: [CSSComponent]) -> CSSValue? {
    switch p {
    case .gridTemplateColumns, .gridTemplateRows: return cssGridParseTrackList(c)
    case .gridAutoColumns, .gridAutoRows: return cssGridParseTrackList(c, names: false, repeats: false)
    case .gridTemplateAreas: return cssGridParseAreasValue(c)
    case .gridAutoFlow: return cssGridAutoFlow(c)
    case .gridColumnStart, .gridColumnEnd, .gridRowStart, .gridRowEnd: return cssGridParseLine(c)
    default: return nil
    }
}

// MARK: - Shorthands

private func cssGridDecl(_ p: CSSProp, _ v: CSSValue?) -> CSSDeclaration {
    v.map { CSSDeclaration(prop: p, kind: .value, value: $0) } ?? CSSDeclaration(prop: p, kind: .initial)
}

/// A lone custom ident (`grid-row: foo` copies it to the end line).
private func cssGridIsLoneIdent(_ c: [CSSComponent]) -> Bool {
    c.count == 1 && cssGridCustomIdent(c[0]) != nil
}

/// grid-row / grid-column.
private func cssGridLinePair(_ start: CSSProp, _ end: CSSProp, _ c: [CSSComponent]) -> [CSSDeclaration]? {
    let parts = cssGridSplitSlash(c)
    guard parts.count <= 2, let s = cssGridParseLine(parts[0]) else { return nil }
    var e: CSSValue = .ident("auto")
    if parts.count == 2 { guard let v = cssGridParseLine(parts[1]) else { return nil }; e = v }
    else if cssGridIsLoneIdent(parts[0]) { e = s }
    return [cssGridDecl(start, s), cssGridDecl(end, e)]
}

/// grid-area: row-start / column-start / row-end / column-end.
private func cssGridAreaShorthand(_ c: [CSSComponent]) -> [CSSDeclaration]? {
    let parts = cssGridSplitSlash(c)
    guard parts.count <= 4 else { return nil }
    var vals: [CSSValue] = []
    for p in parts { guard let v = cssGridParseLine(p) else { return nil }; vals.append(v) }
    func copyOrAuto(_ k: Int) -> CSSValue { cssGridIsLoneIdent(parts[k]) ? vals[k] : .ident("auto") }
    let rs = vals[0]
    let cs = vals.count > 1 ? vals[1] : copyOrAuto(0)
    let re = vals.count > 2 ? vals[2] : copyOrAuto(0)
    let ce = vals.count > 3 ? vals[3] : (vals.count > 1 ? copyOrAuto(1) : copyOrAuto(0))
    return [cssGridDecl(.gridRowStart, rs), cssGridDecl(.gridColumnStart, cs),
            cssGridDecl(.gridRowEnd, re), cssGridDecl(.gridColumnEnd, ce)]
}

/// grid-template: none | <rows> / <columns> | [ <names>? <string> <track-size>? <names>? ]+ [ / <columns> ]?
/// Returns (rows, columns, areas).
private func cssGridTemplate(_ c: [CSSComponent]) -> (CSSValue, CSSValue, CSSValue)? {
    if c.count == 1, let id = cssGridIdent(c[0]), cssLower(id) == "none" {
        return (.ident("none"), .ident("none"), .ident("none"))
    }
    let parts = cssGridSplitSlash(c)
    guard parts.count <= 2, !parts[0].isEmpty else { return nil }
    var hasString = false
    for x in parts[0] { if case .token(.string) = x { hasString = true; break } }
    if !hasString {
        guard parts.count == 2, let r = cssGridParseTrackList(parts[0]), let col = cssGridParseTrackList(parts[1]) else { return nil }
        return (r, col, .ident("none"))
    }
    // The areas form.
    var rows: [String] = []
    var rowItems: [CSSValue] = []
    var pendingTrack = false
    for x in parts[0] {
        switch x {
        case .token(.string(let s)):
            if pendingTrack { rowItems.append(.list([.keyword(0), .ident("auto"), .ident("auto")])) }
            rows.append(s); pendingTrack = true
        case .block(0x5b, let inner):
            if pendingTrack { rowItems.append(.list([.keyword(0), .ident("auto"), .ident("auto")])); pendingTrack = false }
            if !cssGridNames(inner, into: &rowItems) { return nil }
        default:
            guard pendingTrack, let t = cssGridTrackSize(x) else { return nil }
            rowItems.append(t); pendingTrack = false
        }
    }
    if pendingTrack { rowItems.append(.list([.keyword(0), .ident("auto"), .ident("auto")])) }
    guard let areas = cssGridParseAreasValue(rows.map { .token(.string($0)) }) else { return nil }
    var cols: CSSValue = .ident("none")
    if parts.count == 2 {
        // <explicit-track-list>: no auto repeat.
        guard let v = cssGridParseTrackList(parts[1]) else { return nil }
        if case .list(let l) = v {
            for i in l { if case .list(let t) = i, let f = t.first, case .keyword(let k) = f, k >= 2 { return nil } }
        }
        cols = v
    }
    return (.list(rowItems), cols, areas)
}

/// The `grid` shorthand.
private func cssGridShorthand(_ c: [CSSComponent]) -> [CSSDeclaration]? {
    func isAutoFlow(_ x: CSSComponent) -> Bool { cssGridIdent(x).map { cssLower($0) == "auto-flow" } ?? false }
    func isDense(_ x: CSSComponent) -> Bool { cssGridIdent(x).map { cssLower($0) == "dense" } ?? false }
    let parts = cssGridSplitSlash(c)
    var flowSide = -1
    if parts.count == 2 {
        for (k, p) in parts.enumerated() { for x in p where isAutoFlow(x) { flowSide = k } }
    }
    if flowSide < 0 {
        guard let (r, col, a) = cssGridTemplate(c) else { return nil }
        return [cssGridDecl(.gridTemplateRows, r), cssGridDecl(.gridTemplateColumns, col), cssGridDecl(.gridTemplateAreas, a),
                cssGridDecl(.gridAutoFlow, nil), cssGridDecl(.gridAutoRows, nil), cssGridDecl(.gridAutoColumns, nil)]
    }
    // auto-flow && dense? <track-size>*
    var dense = false, sawFlow = false
    var sizes: [CSSComponent] = []
    for x in parts[flowSide] {
        if isAutoFlow(x) { if sawFlow || !sizes.isEmpty { return nil }; sawFlow = true; continue }
        if isDense(x) { if dense || !sizes.isEmpty { return nil }; dense = true; continue }
        sizes.append(x)
    }
    var autoSizes: CSSValue? = nil
    if !sizes.isEmpty { guard let v = cssGridParseTrackList(sizes, names: false, repeats: false) else { return nil }; autoSizes = v }
    guard let other = cssGridParseTrackList(parts[1 - flowSide]) else { return nil }
    let column = flowSide == 1
    let flow = CSSValue.number(Double((column ? 1 : 0) | (dense ? 2 : 0)), true)
    return [cssGridDecl(.gridTemplateRows, column ? other : .ident("none")),
            cssGridDecl(.gridTemplateColumns, column ? .ident("none") : other),
            cssGridDecl(.gridTemplateAreas, .ident("none")),
            cssGridDecl(.gridAutoFlow, flow),
            cssGridDecl(.gridAutoRows, column ? nil : autoSizes),
            cssGridDecl(.gridAutoColumns, column ? autoSizes : nil)]
}

/// place-items / place-self / place-content: <align> <justify>?
private func cssGridPlace(_ a: CSSProp, _ j: CSSProp, _ c: [CSSComponent], _ url: ((String) -> String)?) -> [CSSDeclaration]? {
    guard c.count == 1 || c.count == 2 else { return nil }
    guard let av = cssParseLonghand(a, [c[0]], resolveURL: url),
          let jv = cssParseLonghand(j, [c[c.count - 1]], resolveURL: url) else { return nil }
    return [cssGridDecl(a, av), cssGridDecl(j, jv)]
}

/// Grid shorthands: the longhands they set.
let cssGridShorthands: [String: [CSSProp]] = [
    "grid-row": [.gridRowStart, .gridRowEnd],
    "grid-column": [.gridColumnStart, .gridColumnEnd],
    "grid-area": [.gridRowStart, .gridColumnStart, .gridRowEnd, .gridColumnEnd],
    "grid-template": [.gridTemplateRows, .gridTemplateColumns, .gridTemplateAreas],
    "grid": [.gridTemplateRows, .gridTemplateColumns, .gridTemplateAreas, .gridAutoFlow, .gridAutoRows, .gridAutoColumns],
    "place-items": [.alignItems, .justifyItems],
    "place-self": [.alignSelf, .justifySelf],
    "place-content": [.alignContent, .justifyContent],
]

func cssExpandGridShorthand(_ name: String, _ c: [CSSComponent], _ url: ((String) -> String)?) -> [CSSDeclaration]? {
    switch name {
    case "grid-row": return cssGridLinePair(.gridRowStart, .gridRowEnd, c)
    case "grid-column": return cssGridLinePair(.gridColumnStart, .gridColumnEnd, c)
    case "grid-area": return cssGridAreaShorthand(c)
    case "grid-template":
        guard let (r, col, a) = cssGridTemplate(c) else { return nil }
        return [cssGridDecl(.gridTemplateRows, r), cssGridDecl(.gridTemplateColumns, col), cssGridDecl(.gridTemplateAreas, a)]
    case "grid": return cssGridShorthand(c)
    case "place-items": return cssGridPlace(.alignItems, .justifyItems, c, url)
    case "place-self": return cssGridPlace(.alignSelf, .justifySelf, c, url)
    case "place-content": return cssGridPlace(.alignContent, .justifyContent, c, url)
    default: return nil
    }
}

// MARK: - Computed values

extension CSSComputedStyle {
    private func gridBreadth(_ v: CSSValue, _ ctx: CSSContext) -> CSSGridBreadth {
        switch v {
        case .dimension(let c):
            var b = CSSGridBreadth(kind: .length)
            b.lp = cssResolveCalc(c, fontSize: fontSize, ctx: ctx)
            return b
        case .number(let n, _):
            var b = CSSGridBreadth(kind: .flex)
            b.fr = n
            return b
        case .ident(let s):
            if s == "min-content" { return CSSGridBreadth(kind: .minContent) }
            if s == "max-content" { return CSSGridBreadth(kind: .maxContent) }
            return CSSGridBreadth(kind: .auto)
        default: return CSSGridBreadth(kind: .auto)
        }
    }

    private func gridTrack(_ l: [CSSValue], _ ctx: CSSContext) -> CSSGridTrackSize? {
        guard let f = l.first, case .keyword(let k) = f else { return nil }
        var t = CSSGridTrackSize()
        if k == 0, l.count == 3 {
            t.min = gridBreadth(l[1], ctx); t.max = gridBreadth(l[2], ctx)
            return t
        }
        if k == 1, l.count == 2, case .dimension(let c) = l[1] {
            t.min = CSSGridBreadth(kind: .auto); t.max = CSSGridBreadth(kind: .maxContent)
            t.fitContent = true; t.limit = cssResolveCalc(c, fontSize: fontSize, ctx: ctx)
            return t
        }
        return nil
    }

    private func gridTrackList(_ v: CSSValue, _ ctx: CSSContext) -> CSSGridTrackList {
        var out = CSSGridTrackList()
        guard case .list(let items) = v else { return out }
        func addName(_ names: inout [[String]], _ s: String) {
            if names[names.count - 1].count < cssGridMaxNamesPerLine { names[names.count - 1].append(s) }
        }
        out.names = [[]]
        var afterRepeat = false
        for i in items {
            switch i {
            case .string(let s):
                if afterRepeat { if out.autoRepeatAfter.count < cssGridMaxNamesPerLine { out.autoRepeatAfter.append(s) } }
                else { addName(&out.names, s) }
            case .list(let l):
                guard let f = l.first, case .keyword(let k) = f else { continue }
                if k >= 2 {
                    afterRepeat = true
                    out.autoRepeatAt = out.tracks.count
                    out.autoRepeatFit = k == 3
                    out.autoRepeatNames = [[]]
                    for j in l.dropFirst() {
                        switch j {
                        case .string(let s): addName(&out.autoRepeatNames, s)
                        case .list(let tl):
                            if let t = gridTrack(tl, ctx) { out.autoRepeatTracks.append(t); out.autoRepeatNames.append([]) }
                        default: break
                        }
                    }
                } else if let t = gridTrack(l, ctx), out.tracks.count < cssGridMaxTracks {
                    afterRepeat = false
                    out.tracks.append(t)
                    out.names.append([])
                }
            default: break
            }
        }
        if out.tracks.isEmpty && out.autoRepeatAt < 0 { out.names = [] }
        return out
    }

    private func gridLine(_ v: CSSValue) -> CSSGridLine {
        var g = CSSGridLine()
        guard case .list(let l) = v, l.count == 3, case .number(let n, _) = l[0], case .string(let s) = l[1],
              case .number(let sp, _) = l[2] else { return g }
        g.n = Int(max(Double(-cssGridMaxLine), min(Double(cssGridMaxLine), n)))
        g.name = s
        g.span = sp != 0
        if g.span && g.n == 0 { g.n = 1 }
        return g
    }

    mutating func applyGrid(_ prop: CSSProp, _ v: CSSValue, ctx: CSSContext) {
        switch prop {
        case .gridTemplateColumns: grid.templateColumns = gridTrackList(v, ctx)
        case .gridTemplateRows: grid.templateRows = gridTrackList(v, ctx)
        case .gridAutoColumns, .gridAutoRows:
            var l = gridTrackList(v, ctx).tracks
            if l.isEmpty { l = [CSSGridTrackSize()] }
            if prop == .gridAutoColumns { grid.autoColumns = l } else { grid.autoRows = l }
        case .gridTemplateAreas:
            grid.areas = []; grid.areaRows = 0; grid.areaColumns = 0
            if case .list(let l) = v {
                var rows: [String] = []
                for i in l { if case .string(let s) = i { rows.append(s) } }
                if let (r, c, a) = cssGridParseAreas(rows) { grid.areaRows = r; grid.areaColumns = c; grid.areas = a }
            }
        case .gridAutoFlow:
            if case .number(let n, _) = v { let b = Int(n); grid.flowColumn = b & 1 != 0; grid.flowDense = b & 2 != 0 }
            else { grid.flowColumn = false; grid.flowDense = false }
        case .gridColumnStart: grid.columnStart = gridLine(v)
        case .gridColumnEnd: grid.columnEnd = gridLine(v)
        case .gridRowStart: grid.rowStart = gridLine(v)
        case .gridRowEnd: grid.rowEnd = gridLine(v)
        case .justifyItems: if case .keyword(let k) = v { grid.justifyItems = CSSAlign(cssIndex: k) }
        case .justifySelf: if case .keyword(let k) = v { grid.justifySelf = CSSAlign(cssIndex: k) }
        case .alignContent: if case .keyword(let k) = v { grid.alignContent = CSSJustifyContent(cssIndex: k) }
        default: break
        }
    }

    mutating func copyGridProperty(_ prop: CSSProp, from s: CSSComputedStyle) {
        if gridBox == nil && s.gridBox == nil { return }
        switch prop {
        case .gridTemplateColumns: grid.templateColumns = s.grid.templateColumns
        case .gridTemplateRows: grid.templateRows = s.grid.templateRows
        case .gridAutoColumns: grid.autoColumns = s.grid.autoColumns
        case .gridAutoRows: grid.autoRows = s.grid.autoRows
        case .gridTemplateAreas: grid.areas = s.grid.areas; grid.areaRows = s.grid.areaRows; grid.areaColumns = s.grid.areaColumns
        case .gridAutoFlow: grid.flowColumn = s.grid.flowColumn; grid.flowDense = s.grid.flowDense
        case .gridColumnStart: grid.columnStart = s.grid.columnStart
        case .gridColumnEnd: grid.columnEnd = s.grid.columnEnd
        case .gridRowStart: grid.rowStart = s.grid.rowStart
        case .gridRowEnd: grid.rowEnd = s.grid.rowEnd
        case .justifyItems: grid.justifyItems = s.grid.justifyItems
        case .justifySelf: grid.justifySelf = s.grid.justifySelf
        case .alignContent: grid.alignContent = s.grid.alignContent
        default: break
        }
    }
}
