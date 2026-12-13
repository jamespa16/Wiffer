// CSS Grid layout (CSS Grid Level 1, a practical subset).
//
// - Explicit grid from grid-template-columns/rows (repeat(auto-fill |
//   auto-fit) expanded against the content box; auto-fit collapses empty
//   repeated tracks) and grid-template-areas (implicit `name-start` /
//   `name-end` lines).
// - Placement: line numbers (negative from the end), named lines, `span`,
//   area names; then auto-placement (row or column flow, sparse or dense)
//   with implicit tracks sized by grid-auto-rows/columns, before and after
//   the explicit grid.
// - Track sizing (CSS Grid 11.3-11.8): fixed sizes, intrinsic
//   contributions of single-span items, then spanning items in order of
//   span, flexible tracks crossed by items, maximize, fr expansion (the
//   hypothetical fr size with the inflexible-track loop; content-based fr
//   for an indefinite size), stretch of auto tracks.
// - Alignment: justify/align-content (start, end, center, space-*, normal
//   = stretch), justify/align-items and -self (stretch, start, end,
//   center), auto margins.
// - Absolutely positioned children are ordinary abspos boxes (their static
//   position is the content box's top left); `order` is not supported.
//
// Hostile input: tracks per axis are capped (layoutGridMaxTracks), placement
// has a cell-check budget, and every loop is bounded; nothing recurses.

private let layoutGridMaxTracks = 2000
private let layoutGridPlaceBudget = 4_000_000

private struct LayoutGridTrack {
    var minK = CSSGridBreadthKind.auto, maxK = CSSGridBreadthKind.auto
    var minV = 0.0, maxV = 0.0, fr = 0.0
    /// fit-content() limit in px; -1: not fit-content.
    var fit = -1.0
    var base = 0.0, limit = 0.0
    var grown = false
    var collapsed = false
    /// Start offset from the content edge, after content alignment.
    var pos = 0.0
    var isFlex: Bool { maxK == .flex }
    var intrinsicMin: Bool { minK != .length }
    var intrinsicMax: Bool { maxK == .auto || maxK == .minContent || maxK == .maxContent }
}

private struct LayoutGridItem {
    unowned(unsafe) var box: LayoutBox
    /// Track ranges [c0, c1) and [r0, r1).
    var c0 = 0, c1 = 1, r0 = 0, r1 = 1
    /// Contributions in the axis being sized (outer sizes).
    var minC = 0.0, maxC = 0.0, minimum = 0.0
    init(box: LayoutBox) { self.box = box }
}

/// One axis of the explicit grid.
private struct LayoutGridAxis {
    var sizes: [CSSGridTrackSize] = []
    /// Explicit track count (template, or areas if larger).
    var count = 0
    var named: [String: [Int]] = [:]
    /// auto-fit repetitions (tracks that collapse when empty).
    var fitRange = 0..<0

    func nth(_ name: String, _ n: Int) -> Int {
        let l = named[name] ?? []
        if n > 0 { return n <= l.count ? l[n - 1] : count + (n - l.count) }
        let m = -n
        return m <= l.count ? l[l.count - m] : -(m - l.count)
    }

    /// A definite line (0-based, may be negative or past the explicit grid), or nil.
    func line(_ g: CSSGridLine, start: Bool) -> Int? {
        if g.span || g.isAuto { return nil }
        if g.name.isEmpty { return g.n > 0 ? g.n - 1 : count + 1 + g.n }
        if g.n == 0 {
            if let l = named[g.name + (start ? "-start" : "-end")], let f = l.first { return f }
            return nth(g.name, 1)
        }
        return nth(g.name, g.n)
    }

    func spanNamed(_ name: String, _ n: Int, from: Int, forward: Bool) -> Int {
        let l = named[name] ?? []
        var found = 0
        if forward {
            for x in l where x > from { found += 1; if found == n { return x } }
            return max(count, from) + (n - found)
        }
        var k = l.count - 1
        while k >= 0 {
            if l[k] < from { found += 1; if found == n { return l[k] } }
            k -= 1
        }
        return min(0, from) - (n - found)
    }

    /// (definite start or nil, span) for a start/end pair.
    func resolve(_ s: CSSGridLine, _ e: CSSGridLine) -> (Int?, Int) {
        let a = line(s, start: true), b = line(e, start: false)
        if let x = a, let y = b {
            if x == y { return (x, 1) }
            return (min(x, y), abs(y - x))
        }
        if let x = a {
            if e.span {
                if e.name.isEmpty { return (x, e.n) }
                return (x, max(1, spanNamed(e.name, e.n, from: x, forward: true) - x))
            }
            return (x, 1)
        }
        if let y = b {
            if s.span {
                if s.name.isEmpty { return (y - s.n, s.n) }
                let x = spanNamed(s.name, s.n, from: y, forward: false)
                return (x, max(1, y - x))
            }
            return (y - 1, 1)
        }
        if s.span { return (nil, s.name.isEmpty ? s.n : 1) }
        if e.span { return (nil, e.name.isEmpty ? e.n : 1) }
        return (nil, 1)
    }
}

/// A fixed size for auto-repeat counting: the max breadth if definite, else the min.
private func layoutGridFixed(_ t: CSSGridTrackSize, _ base: Double?) -> Double? {
    func len(_ b: CSSGridBreadth) -> Double? {
        guard b.kind == .length, !(b.lp.hasPercent && base == nil) else { return nil }
        return layoutPos(b.lp.resolve(base ?? 0))
    }
    let mn = len(t.min)
    if !t.fitContent, let mx = len(t.max) { return max(mx, mn ?? 0) }
    return mn
}

private func layoutGridAxis(_ l: CSSGridTrackList, areaCount: Int, areas: [CSSGridArea], rows: Bool,
                            space: Double?, pctBase: Double?, gap: Double) -> LayoutGridAxis {
    var ax = LayoutGridAxis()
    var names: [[String]] = []
    if l.autoRepeatAt >= 0 && !l.autoRepeatTracks.isEmpty && l.autoRepeatAt <= l.tracks.count {
        let k = l.autoRepeatTracks.count
        var reps = 1
        if let sp = space {
            var s0 = 0.0, r = 0.0
            for t in l.tracks { s0 += layoutGridFixed(t, pctBase) ?? 0 }
            for t in l.autoRepeatTracks { r += layoutGridFixed(t, pctBase) ?? 0 }
            let per = r + gap * Double(k)
            if per > 0.0001 {
                let n = ((sp - s0 - gap * Double(l.tracks.count - 1)) / per).rounded(.down)
                if n.isFinite && n > 1 { reps = Int(min(n, Double(layoutGridMaxTracks))) }
            }
        }
        reps = max(1, min(reps, (layoutGridMaxTracks - l.tracks.count) / k))
        func nm(_ a: [[String]], _ i: Int) -> [String] { i < a.count ? a[i] : [] }
        for i in 0..<l.autoRepeatAt { ax.sizes.append(l.tracks[i]); names.append(nm(l.names, i)) }
        let fitStart = ax.sizes.count
        var pending = nm(l.names, l.autoRepeatAt)
        for _ in 0..<reps {
            for j in 0..<k {
                names.append(pending + (j == 0 ? nm(l.autoRepeatNames, 0) : []))
                pending = j == k - 1 ? nm(l.autoRepeatNames, k) : nm(l.autoRepeatNames, j + 1)
                ax.sizes.append(l.autoRepeatTracks[j])
            }
            // The next repetition's first line merges the last names (handled by `pending`).
        }
        if l.autoRepeatFit { ax.fitRange = fitStart..<ax.sizes.count }
        pending += l.autoRepeatAfter
        for i in l.autoRepeatAt..<l.tracks.count {
            names.append(pending)
            pending = nm(l.names, i + 1)
            ax.sizes.append(l.tracks[i])
        }
        names.append(pending)
    } else {
        ax.sizes = l.tracks
        names = l.names
    }
    if ax.sizes.count > layoutGridMaxTracks { ax.sizes.removeLast(ax.sizes.count - layoutGridMaxTracks) }
    ax.count = max(ax.sizes.count, min(areaCount, layoutGridMaxTracks))
    while names.count < ax.count + 1 { names.append([]) }
    for (i, list) in names.enumerated() where i <= ax.count {
        for n in list { ax.named[n, default: []].append(i) }
    }
    for a in areas {
        let s = rows ? a.rowStart : a.colStart, e = rows ? a.rowEnd : a.colEnd
        guard s <= ax.count, e <= ax.count else { continue }
        ax.named[a.name + "-start", default: []].append(s)
        ax.named[a.name + "-end", default: []].append(e)
    }
    for (k, v) in ax.named where v.count > 1 { ax.named[k] = v.sorted() }
    return ax
}

/// Occupied cells, rows of bit words along the minor axis.
private struct LayoutGridOccupancy {
    var words: Int
    var rows: [[UInt64]] = []
    var budget = layoutGridPlaceBudget
    init(minor: Int) { words = max(1, (minor + 63) / 64) }

    mutating func free(_ m0: Int, _ m1: Int, _ n0: Int, _ n1: Int) -> Bool {
        if budget <= 0 { return true }
        var m = m0
        while m < m1 {
            if m < rows.count {
                var n = n0
                while n < n1 {
                    budget -= 1
                    if n / 64 < words && rows[m][n / 64] & (UInt64(1) << UInt64(n % 64)) != 0 { return false }
                    n += 1
                }
            }
            m += 1
        }
        return true
    }

    mutating func mark(_ m0: Int, _ m1: Int, _ n0: Int, _ n1: Int) {
        while rows.count < m1 { rows.append([UInt64](repeating: 0, count: words)) }
        for m in m0..<m1 {
            var n = n0
            while n < n1 && n / 64 < words { rows[m][n / 64] |= UInt64(1) << UInt64(n % 64); n += 1 }
        }
    }
}

private struct LayoutGridSetup {
    var items: [LayoutGridItem] = []
    var cols: [LayoutGridTrack] = []
    var rows: [LayoutGridTrack] = []
}

extension LayoutContext {
    /// Lay out a grid container's children; returns the content height.
    func layoutGrid(_ b: LayoutBox, contentW: Double, contentH: Double?, cbH: Double?) -> Double {
        let cl = b.border.l + b.padding.l, ct = b.border.t + b.padding.t
        for c in b.children where c.isAbs { c.staticParent = b; c.staticX = cl; c.staticY = ct }
        let colGap = layoutPos(b.style.columnGap.resolve(contentW))
        let rowGap = layoutPos(b.style.rowGap.resolve(contentH ?? 0))
        var maxH: Double? = nil
        if contentH == nil, b.style.maxHeight.kind == .length, !(b.style.maxHeight.hasPercent && cbH == nil) {
            maxH = clampHeight(b, layoutMaxCoord, cbH)
        }
        var g = gridSetup(b, colSpace: contentW, colPct: contentW, rowSpace: contentH ?? maxH, rowPct: contentH,
                          colGap: colGap, rowGap: rowGap)
        if g.items.isEmpty && g.cols.isEmpty && g.rows.isEmpty { return contentH ?? 0 }

        // Columns.
        for i in 0..<g.items.count { gridColumnContributions(&g.items[i], g.cols) }
        let stretchCols = b.style.justifyContent == .normal
        gridSizeTracks(&g.cols, g.items, cols: true, gap: colGap, avail: contentW, mode: 0, stretch: stretchCols)
        gridPositions(&g.cols, gap: colGap, avail: contentW, align: b.style.justifyContent)

        // Rows: lay each item out at its column area's width.
        for i in 0..<g.items.count {
            let it = g.items[i]
            let w = gridSpan(g.cols, it.c0, it.c1)
            gridLayoutItemWidth(it.box, b, areaW: w, cbH: gridKnownHeight(g.rows, it, gap: rowGap, contentH: contentH))
            let c = it.box
            let outer = c.h + c.margin.vertical
            g.items[i].minC = outer; g.items[i].maxC = outer
            let auto = c.style.minHeight.isAuto && c.style.overflowX == .visible && c.style.overflowY == .visible
            g.items[i].minimum = auto || !c.style.height.isAuto ? outer : c.margin.vertical + c.border.vertical + c.padding.vertical
        }
        let stretchRows = b.style.grid.alignContent == .normal
        var rowsCopy = g.rows
        gridSizeTracks(&rowsCopy, g.items, cols: false, gap: rowGap, avail: contentH, mode: 0, stretch: stretchRows)
        var height = contentH ?? gridTotal(rowsCopy, gap: rowGap)
        if contentH == nil {
            // min-height / max-height make the height definite for fr rows and stretch.
            let clamped = clampHeight(b, height, cbH)
            if abs(clamped - height) > 0.01 {
                rowsCopy = g.rows
                gridSizeTracks(&rowsCopy, g.items, cols: false, gap: rowGap, avail: clamped, mode: 0, stretch: stretchRows)
                height = clamped
            }
        }
        g.rows = rowsCopy
        gridPositions(&g.rows, gap: rowGap, avail: height, align: b.style.grid.alignContent)

        // Place.
        for it in g.items {
            let c = it.box
            let x0 = g.cols.isEmpty ? 0 : g.cols[min(it.c0, g.cols.count - 1)].pos
            let y0 = g.rows.isEmpty ? 0 : g.rows[min(it.r0, g.rows.count - 1)].pos
            let aw = gridSpan(g.cols, it.c0, it.c1), ah = gridSpan(g.rows, it.r0, it.r1)
            // Block axis: stretch, or re-lay out against the area's height.
            var al = c.style.alignSelf == .auto ? b.style.alignItems : c.style.alignSelf
            if al == .auto { al = .stretch }
            let mtAuto = c.style.marginTop.isAuto, mbAuto = c.style.marginBottom.isAuto
            let stretchH = al == .stretch && c.style.height.isAuto && !mtAuto && !mbAuto && c.kind != .replaced
            var target: Double? = nil
            if stretchH {
                let inner = max(0, ah - c.margin.vertical - c.border.vertical - c.padding.vertical)
                target = clampHeight(c, inner, ah) + c.border.vertical + c.padding.vertical
            }
            let needsRelayout = c.style.height.hasPercent || c.style.minHeight.hasPercent || c.style.maxHeight.hasPercent
                || (target != nil && abs((target ?? 0) - c.h) > 0.01 && (c.kind == .flex || c.kind == .grid))
            if needsRelayout {
                gridLayoutItemWidth(c, b, areaW: aw, cbH: ah, forceH: target)
            } else if let t = target, t > c.h {
                c.h = t
            }
            // Inline axis offset.
            var offX = 0.0
            let outerW = c.w + c.margin.horizontal
            let mlAuto = c.style.marginLeft.isAuto, mrAuto = c.style.marginRight.isAuto
            if mlAuto || mrAuto {
                let free = max(0, aw - outerW)
                if mlAuto && mrAuto { c.margin.l += free / 2; c.margin.r += free / 2 }
                else if mlAuto { c.margin.l += free } else { c.margin.r += free }
            } else {
                switch gridJustify(c, b) {
                case .flexEnd: offX = aw - outerW
                case .center: offX = (aw - outerW) / 2
                default: break
                }
            }
            var offY = 0.0
            let outerH = c.h + c.margin.vertical
            if mtAuto || mbAuto {
                let free = max(0, ah - outerH)
                if mtAuto && mbAuto { c.margin.t += free / 2; c.margin.b += free / 2 }
                else if mtAuto { c.margin.t += free } else { c.margin.b += free }
            } else {
                switch al {
                case .flexEnd: offY = ah - outerH
                case .center: offY = (ah - outerH) / 2
                default: break
                }
            }
            c.x = cl + x0 + offX + c.margin.l
            c.y = ct + y0 + offY + c.margin.t
        }
        return contentH ?? height
    }

    /// Intrinsic (min-content, max-content) content-box widths of a grid container.
    func gridIntrinsic(_ b: LayoutBox) -> (Double, Double) {
        let colGap = layoutPos(b.style.columnGap.px)
        var g = gridSetup(b, colSpace: nil, colPct: nil, rowSpace: nil, rowPct: nil, colGap: colGap, rowGap: 0)
        for i in 0..<g.items.count { gridColumnContributions(&g.items[i], g.cols) }
        var mnT = g.cols, mxT = g.cols
        gridSizeTracks(&mnT, g.items, cols: true, gap: colGap, avail: nil, mode: 1, stretch: false)
        gridSizeTracks(&mxT, g.items, cols: true, gap: colGap, avail: nil, mode: 2, stretch: false)
        let mn = gridTotal(mnT, gap: colGap), mx = gridTotal(mxT, gap: colGap)
        return (mn, max(mn, mx))
    }

    // MARK: Setup and placement

    private func gridSetup(_ b: LayoutBox, colSpace: Double?, colPct: Double?, rowSpace: Double?, rowPct: Double?,
                           colGap: Double, rowGap: Double) -> LayoutGridSetup {
        let gs = b.style.grid
        let colAxis = layoutGridAxis(gs.templateColumns, areaCount: gs.areaColumns, areas: gs.areas, rows: false,
                                     space: colSpace, pctBase: colPct, gap: colGap)
        let rowAxis = layoutGridAxis(gs.templateRows, areaCount: gs.areaRows, areas: gs.areas, rows: true,
                                     space: rowSpace, pctBase: rowPct, gap: rowGap)
        var out = LayoutGridSetup()
        // Resolve definite positions (explicit-grid coordinates).
        var cs: [Int?] = [], csp: [Int] = [], rs: [Int?] = [], rsp: [Int] = []
        let cap = layoutGridMaxTracks / 2
        func clampLine(_ v: Int?) -> Int? { v.map { max(-cap, min(cap, $0)) } }
        for c in b.children where !c.isAbs {
            resolveEdges(c, colPct ?? 0)
            out.items.append(LayoutGridItem(box: c))
            let st = c.style.grid
            let (a, asp) = colAxis.resolve(st.columnStart, st.columnEnd)
            let (r, rsp0) = rowAxis.resolve(st.rowStart, st.rowEnd)
            cs.append(clampLine(a)); csp.append(max(1, min(cap, asp)))
            rs.append(clampLine(r)); rsp.append(max(1, min(cap, rsp0)))
        }
        // Implicit tracks before the explicit grid.
        var offC = 0, offR = 0
        for i in 0..<out.items.count {
            if let a = cs[i] { offC = max(offC, -a) }
            if let r = rs[i] { offR = max(offR, -r) }
        }
        let column = gs.flowColumn, dense = gs.flowDense
        // major: the axis auto-placement grows; minor: the other.
        var majS = column ? cs : rs, majSp = column ? csp : rsp
        var minS = column ? rs : cs
        let minSp = column ? rsp : csp
        let offMaj = column ? offC : offR, offMin = column ? offR : offC
        let explicitMin = column ? rowAxis.count : colAxis.count
        let limit = layoutGridMaxTracks
        for i in 0..<out.items.count {
            if let m = majS[i] { majS[i] = min(m + offMaj, limit - 1) }
            if let m = minS[i] { minS[i] = min(m + offMin, limit - 1) }
            majSp[i] = min(majSp[i], limit - (majS[i] ?? 0))
        }
        // Minor-axis track count.
        var minorCount = offMin + explicitMin
        for i in 0..<out.items.count {
            if let m = minS[i] { minorCount = max(minorCount, m + minSp[i]) } else { minorCount = max(minorCount, minSp[i]) }
        }
        minorCount = max(1, min(minorCount, limit))
        var occ = LayoutGridOccupancy(minor: minorCount)
        var placedMaj = [Int](repeating: -1, count: out.items.count)
        var placedMin = [Int](repeating: -1, count: out.items.count)
        func spanMin(_ i: Int) -> Int { min(minSp[i], minorCount) }
        func place(_ i: Int, _ m: Int, _ n: Int) {
            let m0 = max(0, min(m, limit - 1)), n0 = max(0, min(n, minorCount - 1))
            placedMaj[i] = m0; placedMin[i] = n0
            occ.mark(m0, min(limit, m0 + majSp[i]), n0, min(minorCount, n0 + spanMin(i)))
        }
        // 1. Fully definite items.
        for i in 0..<out.items.count {
            if let m = majS[i], let n = minS[i] { place(i, m, n) }
        }
        // 2. Items locked to a major track.
        var cursorFor: [Int: Int] = [:]
        for i in 0..<out.items.count {
            guard let m = majS[i], minS[i] == nil else { continue }
            var n = dense ? 0 : (cursorFor[m] ?? 0)
            let sp = spanMin(i)
            while n + sp <= minorCount && !occ.free(m, m + majSp[i], n, n + sp) { n += 1 }
            if n + sp > minorCount { n = max(0, minorCount - sp) }
            place(i, m, n)
            cursorFor[m] = n + sp
        }
        // 3. The rest, in order.
        var curM = 0, curN = 0
        for i in 0..<out.items.count where placedMaj[i] < 0 {
            let sp = spanMin(i), msp = majSp[i]
            if let n = minS[i] {
                if dense { curM = 0 } else if n < curN { curM += 1 }
                curN = n
                while curM < limit - 1 && !occ.free(curM, curM + msp, n, n + sp) { curM += 1 }
                place(i, curM, n)
            } else {
                if dense { curM = 0; curN = 0 }
                var found = false
                while !found && curM < limit - 1 {
                    while curN + sp <= minorCount {
                        if occ.free(curM, curM + msp, curN, curN + sp) { found = true; break }
                        curN += 1
                    }
                    if !found { curM += 1; curN = 0 }
                }
                place(i, curM, curN)
            }
        }
        // Grid size.
        var majorCount = offMaj + (column ? colAxis.count : rowAxis.count)
        for i in 0..<out.items.count { majorCount = max(majorCount, placedMaj[i] + majSp[i]) }
        majorCount = min(majorCount, limit)
        for i in 0..<out.items.count {
            let m0 = placedMaj[i], m1 = min(majorCount, m0 + majSp[i])
            let n0 = placedMin[i], n1 = min(minorCount, n0 + spanMin(i))
            if column { out.items[i].c0 = m0; out.items[i].c1 = max(m0 + 1, m1); out.items[i].r0 = n0; out.items[i].r1 = max(n0 + 1, n1) }
            else { out.items[i].r0 = m0; out.items[i].r1 = max(m0 + 1, m1); out.items[i].c0 = n0; out.items[i].c1 = max(n0 + 1, n1) }
        }
        let nCols = column ? majorCount : minorCount, nRows = column ? minorCount : majorCount
        out.cols = gridTracks(colAxis, gs.autoColumns, offset: offC, total: nCols, pct: colPct)
        out.rows = gridTracks(rowAxis, gs.autoRows, offset: offR, total: nRows, pct: rowPct)
        // auto-fit: empty repeated tracks collapse.
        if !colAxis.fitRange.isEmpty || !rowAxis.fitRange.isEmpty {
            var usedC = [Bool](repeating: false, count: out.cols.count), usedR = [Bool](repeating: false, count: out.rows.count)
            for it in out.items {
                for k in it.c0..<min(it.c1, usedC.count) { usedC[k] = true }
                for k in it.r0..<min(it.r1, usedR.count) { usedR[k] = true }
            }
            for k in colAxis.fitRange where k + offC < out.cols.count && !usedC[k + offC] { out.cols[k + offC].collapsed = true }
            for k in rowAxis.fitRange where k + offR < out.rows.count && !usedR[k + offR] { out.rows[k + offR].collapsed = true }
        }
        return out
    }

    private func gridTracks(_ ax: LayoutGridAxis, _ auto: [CSSGridTrackSize], offset: Int, total: Int, pct: Double?) -> [LayoutGridTrack] {
        var out: [LayoutGridTrack] = []
        out.reserveCapacity(total)
        let pat = auto.isEmpty ? [CSSGridTrackSize()] : auto
        for i in 0..<total {
            let e = i - offset
            let size: CSSGridTrackSize
            if e >= 0 && e < ax.sizes.count { size = ax.sizes[e] }
            else if e >= ax.sizes.count { size = pat[(e - ax.sizes.count) % pat.count] }
            else {
                // Before the explicit grid: the pattern runs backwards.
                let k = (-e - 1) % pat.count
                size = pat[pat.count - 1 - k]
            }
            out.append(gridTrack(size, pct))
        }
        return out
    }

    private func gridTrack(_ s: CSSGridTrackSize, _ pct: Double?) -> LayoutGridTrack {
        var t = LayoutGridTrack()
        func br(_ b: CSSGridBreadth) -> (CSSGridBreadthKind, Double) {
            if b.kind == .length {
                if b.lp.hasPercent && pct == nil { return (.auto, 0) }
                return (.length, layoutPos(b.lp.resolve(pct ?? 0)))
            }
            return (b.kind, 0)
        }
        (t.minK, t.minV) = br(s.min)
        if t.minK == .flex { t.minK = .auto }
        (t.maxK, t.maxV) = br(s.max)
        if t.maxK == .flex { t.fr = layoutPos(s.max.fr) }
        if s.fitContent {
            t.minK = .auto; t.maxK = .maxContent
            if !(s.limit.hasPercent && pct == nil) { t.fit = layoutPos(s.limit.resolve(pct ?? 0)) }
        }
        return t
    }

    // MARK: Item sizing

    private func gridColumnContributions(_ it: inout LayoutGridItem, _ cols: [LayoutGridTrack]) {
        let c = it.box
        let (mn, mx) = contribution(c)
        it.minC = mn; it.maxC = mx
        if c.style.overflowX != .visible && c.style.width.isAuto && c.style.minWidth.isAuto {
            it.minimum = c.margin.horizontal + c.border.horizontal + c.padding.horizontal
        } else {
            it.minimum = mn
        }
    }

    private func gridJustify(_ c: LayoutBox, _ b: LayoutBox) -> CSSAlign {
        var j = c.style.grid.justifySelf == .auto ? b.style.grid.justifyItems : c.style.grid.justifySelf
        if j == .auto { j = c.kind == .replaced ? .flexStart : .stretch }
        return j
    }

    /// Lay out an item in a grid area `areaW` wide (stretch or shrink-to-fit).
    private func gridLayoutItemWidth(_ c: LayoutBox, _ b: LayoutBox, areaW: Double, cbH: Double?, forceH: Double? = nil) {
        resolveEdges(c, areaW)
        let stretch = gridJustify(c, b) == .stretch && c.style.width.isAuto
            && !c.style.marginLeft.isAuto && !c.style.marginRight.isAuto && c.kind != .replaced
        if stretch {
            let w = clampWidth(c, max(0, areaW - c.margin.horizontal - c.border.horizontal - c.padding.horizontal), areaW)
            layoutBlock(c, cbW: areaW, cbH: cbH, floats: LayoutFloats(cap: 1), cbOX: 0, oy: 0,
                        forceW: w + c.border.horizontal + c.padding.horizontal, forceH: forceH)
        } else {
            layoutBlock(c, cbW: areaW, cbH: cbH, floats: LayoutFloats(cap: 1), cbOX: 0, oy: 0, avail: areaW, shrink: true,
                        forceH: forceH)
        }
        resolveEdges(c, areaW)
        if c.style.marginLeft.isAuto { c.margin.l = 0 }
        if c.style.marginRight.isAuto { c.margin.r = 0 }
        if c.style.marginTop.isAuto { c.margin.t = 0 }
        if c.style.marginBottom.isAuto { c.margin.b = 0 }
    }

    // MARK: Track sizing

    /// mode 0: normal; 1: min-content constraint; 2: max-content constraint.
    private func gridSizeTracks(_ tr: inout [LayoutGridTrack], _ items: [LayoutGridItem], cols: Bool, gap: Double,
                                avail: Double?, mode: Int, stretch: Bool) {
        let n = tr.count
        if n == 0 { return }
        let inf = Double.infinity
        for i in 0..<n {
            var t = tr[i]
            t.base = t.minK == .length ? t.minV : 0
            t.limit = t.maxK == .length ? t.maxV : inf
            t.grown = false
            if t.limit < t.base { t.limit = t.base }
            if t.collapsed { t.base = 0; t.limit = 0 }
            tr[i] = t
        }
        func range(_ it: LayoutGridItem) -> (Int, Int) {
            cols ? (min(it.c0, n), min(it.c1, n)) : (min(it.r0, n), min(it.r1, n))
        }
        func gaps(_ a: Int, _ b: Int) -> Double {
            var k = 0
            for i in a..<b where !tr[i].collapsed { k += 1 }
            return gap * Double(max(0, k - 1))
        }
        func crossesFlex(_ a: Int, _ b: Int) -> Bool {
            for i in a..<b where tr[i].isFlex && !tr[i].collapsed { return true }
            return false
        }
        func minContribution(_ it: LayoutGridItem) -> Double { mode == 2 ? it.maxC : (mode == 1 ? it.minC : it.minimum) }

        // 1. Single-span items in non-flexible tracks.
        for it in items {
            let (a, b) = range(it)
            guard b - a == 1, !tr[a].isFlex, !tr[a].collapsed else { continue }
            var t = tr[a]
            switch t.minK {
            case .minContent: t.base = max(t.base, it.minC)
            case .maxContent: t.base = max(t.base, it.maxC)
            case .auto: t.base = max(t.base, minContribution(it))
            default: break
            }
            if t.intrinsicMax {
                var lim = t.maxK == .minContent ? it.minC : it.maxC
                if t.fit >= 0 { lim = max(it.minimum, min(lim, t.fit)) }
                t.limit = t.grown ? max(t.limit, lim) : lim
                t.grown = true
            }
            if t.limit < t.base { t.limit = t.base }
            tr[a] = t
        }
        // 2. Spanning items not crossing flexible tracks, by span; 3. items crossing flexible tracks.
        var order: [Int] = []
        for (k, it) in items.enumerated() {
            let (a, b) = range(it)
            if b - a > 1 || (b - a == 1 && crossesFlex(a, b)) { order.append(k) }
        }
        order.sort { (x, y) in
            let rx = range(items[x]), ry = range(items[y])
            let sx = rx.1 - rx.0, sy = ry.1 - ry.0
            return sx != sy ? sx < sy : x < y
        }
        for pass in 0..<2 {
            for k in order {
                let it = items[k]
                let (a, b) = range(it)
                let flex = crossesFlex(a, b)
                if (pass == 0) == flex { continue }
                var sumBase = 0.0, sumLim = 0.0
                for i in a..<b where !tr[i].collapsed {
                    sumBase += tr[i].base
                    sumLim += tr[i].limit.isInfinite ? tr[i].base : tr[i].limit
                }
                let g = gaps(a, b)
                if flex {
                    // Flexible tracks with an intrinsic minimum take the item's
                    // minimum contribution, in proportion to their fr.
                    if b - a > 1 && mode == 0 { continue }
                    let extra = minContribution(it) - sumBase - g
                    if extra <= 0 { continue }
                    var sumFr = 0.0, cnt = 0
                    for i in a..<b where tr[i].isFlex && tr[i].intrinsicMin && !tr[i].collapsed { sumFr += tr[i].fr; cnt += 1 }
                    if cnt == 0 { continue }
                    for i in a..<b where tr[i].isFlex && tr[i].intrinsicMin && !tr[i].collapsed {
                        tr[i].base += sumFr > 0 ? extra * tr[i].fr / sumFr : extra / Double(cnt)
                        if tr[i].limit < tr[i].base { tr[i].limit = tr[i].base }
                    }
                    continue
                }
                var targets: [Int] = []
                for i in a..<b where tr[i].intrinsicMin && !tr[i].collapsed { targets.append(i) }
                gridDistribute(&tr, targets, minContribution(it) - sumBase - g, toLimit: false)
                for i in a..<b where tr[i].limit < tr[i].base { tr[i].limit = tr[i].base }
                targets = []
                for i in a..<b where tr[i].intrinsicMax && !tr[i].collapsed { targets.append(i) }
                let extraL = it.maxC - sumLim - g
                if extraL > 0 && !targets.isEmpty {
                    for i in targets where tr[i].limit.isInfinite { tr[i].limit = tr[i].base }
                    let share = extraL / Double(targets.count)
                    for i in targets { tr[i].limit += share; tr[i].grown = true }
                }
            }
        }
        for i in 0..<n where tr[i].limit.isInfinite { tr[i].limit = tr[i].base }

        // 4. Maximize tracks.
        if mode == 2 || (avail == nil && mode == 0) {
            for i in 0..<n where !tr[i].isFlex { tr[i].base = max(tr[i].base, tr[i].limit) }
        } else if mode == 0, let av = avail {
            var free = av - gridTotal(tr, gap: gap)
            var guardN = 0
            while free > 0.01 && guardN < 8 {
                guardN += 1
                var open: [Int] = []
                for i in 0..<n where !tr[i].isFlex && !tr[i].collapsed && tr[i].limit > tr[i].base + 0.001 { open.append(i) }
                if open.isEmpty { break }
                let share = free / Double(open.count)
                for i in open {
                    let add = min(share, tr[i].limit - tr[i].base)
                    tr[i].base += add; free -= add
                }
            }
        }

        // 5. Flexible tracks.
        var anyFlex = false
        for t in tr where t.isFlex && !t.collapsed { anyFlex = true; break }
        if anyFlex && mode != 1 {
            var frSize = 0.0
            if let av = avail, mode == 0 {
                var inflexible = [Bool](repeating: false, count: n)
                var iter = 0
                while iter <= n {
                    iter += 1
                    var used = 0.0, sumFr = 0.0
                    for i in 0..<n where !tr[i].collapsed {
                        if tr[i].isFlex && !inflexible[i] { sumFr += tr[i].fr } else { used += tr[i].base }
                    }
                    let leftover = av - used - gaps(0, n)
                    frSize = max(0, leftover) / max(1, sumFr)
                    var changed = false
                    for i in 0..<n where tr[i].isFlex && !inflexible[i] && !tr[i].collapsed && frSize * tr[i].fr < tr[i].base {
                        inflexible[i] = true; changed = true
                    }
                    if !changed { break }
                }
                for i in 0..<n where tr[i].isFlex && !inflexible[i] && !tr[i].collapsed {
                    tr[i].base = max(tr[i].base, frSize * tr[i].fr)
                }
            } else {
                for t in tr where t.isFlex && !t.collapsed { frSize = max(frSize, t.fr > 1 ? t.base / t.fr : t.base) }
                for it in items {
                    let (a, b) = range(it)
                    guard crossesFlex(a, b) else { continue }
                    var used = 0.0, sumFr = 0.0
                    for i in a..<b where !tr[i].collapsed {
                        if tr[i].isFlex { sumFr += tr[i].fr } else { used += tr[i].base }
                    }
                    frSize = max(frSize, (it.maxC - used - gaps(a, b)) / max(1, sumFr))
                }
                for i in 0..<n where tr[i].isFlex && !tr[i].collapsed { tr[i].base = max(tr[i].base, frSize * tr[i].fr) }
            }
        }

        // 6. Stretch auto tracks.
        if stretch && mode == 0, let av = avail {
            let free = av - gridTotal(tr, gap: gap)
            if free > 0.01 {
                var autos: [Int] = []
                for i in 0..<n where tr[i].maxK == .auto && !tr[i].collapsed { autos.append(i) }
                if !autos.isEmpty { for i in autos { tr[i].base += free / Double(autos.count) } }
            }
        }
        for i in 0..<n { tr[i].base = layoutPos(tr[i].base) }
    }

    /// Grow base sizes of `targets` by `extra`, equally, up to their limits first.
    private func gridDistribute(_ tr: inout [LayoutGridTrack], _ targets: [Int], _ extra: Double, toLimit: Bool) {
        guard extra > 0.0001, !targets.isEmpty else { return }
        var left = extra
        var iter = 0
        while left > 0.0001 && iter < 8 {
            iter += 1
            var open: [Int] = []
            for i in targets where tr[i].limit.isInfinite || tr[i].limit > tr[i].base + 0.0001 { open.append(i) }
            if open.isEmpty { break }
            let share = left / Double(open.count)
            for i in open {
                let add = tr[i].limit.isInfinite ? share : min(share, tr[i].limit - tr[i].base)
                tr[i].base += add; left -= add
            }
        }
        if left > 0.0001 {
            let share = left / Double(targets.count)
            for i in targets { tr[i].base += share }
        }
    }

    /// Sum of the tracks and the gaps between non-collapsed ones.
    private func gridTotal(_ tr: [LayoutGridTrack], gap: Double) -> Double {
        var s = 0.0, k = 0
        for t in tr where !t.collapsed { s += t.base; k += 1 }
        return s + gap * Double(max(0, k - 1))
    }

    /// Track start positions, with justify/align-content distributing free space.
    private func gridPositions(_ tr: inout [LayoutGridTrack], gap: Double, avail: Double, align: CSSJustifyContent) {
        let total = gridTotal(tr, gap: gap)
        let free = avail - total
        var k = 0
        for t in tr where !t.collapsed { k += 1 }
        var start = 0.0, between = 0.0
        switch align {
        case .flexEnd: start = free
        case .center: start = free / 2
        case .spaceBetween: if free > 0 && k > 1 { between = free / Double(k - 1) }
        case .spaceAround: if free > 0 && k > 0 { between = free / Double(k); start = between / 2 }
        case .spaceEvenly: if free > 0 && k > 0 { between = free / Double(k + 1); start = between }
        default: break
        }
        var pos = start
        for i in 0..<tr.count {
            tr[i].pos = pos
            if !tr[i].collapsed { pos += tr[i].base + gap + between }
        }
    }

    /// An item's grid area height before row sizing, when it is already known:
    /// every spanned row has a fixed size, or the grid has a single row and
    /// a definite height (BBC's `svg { height: 100% }` logo in a 26px grid).
    /// nil: percentages in the item act as auto while rows are measured.
    private func gridKnownHeight(_ rows: [LayoutGridTrack], _ it: LayoutGridItem, gap: Double, contentH: Double?) -> Double? {
        let n = rows.count
        if n == 1, let h = contentH { return h }
        guard it.r0 < it.r1, it.r1 <= n else { return nil }
        var s = 0.0, k = 0
        for i in it.r0..<it.r1 where !rows[i].collapsed {
            let t = rows[i]
            guard t.minK == .length, t.maxK == .length, t.minV == t.maxV else { return nil }
            s += t.minV; k += 1
        }
        return s + gap * Double(max(0, k - 1))
    }

    /// The size of tracks [a, b), with the gaps between them.
    private func gridSpan(_ tr: [LayoutGridTrack], _ a: Int, _ b: Int) -> Double {
        let n = tr.count
        if n == 0 { return 0 }
        let s = min(max(0, a), n - 1), e = min(max(s + 1, b), n)
        var last = e - 1
        while last > s && tr[last].collapsed { last -= 1 }
        return max(0, tr[last].pos + (tr[last].collapsed ? 0 : tr[last].base) - tr[s].pos)
    }
}
