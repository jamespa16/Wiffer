func libTests(_ t: Tests) {
    if let p = getenv("SILTEXT_FILES") { files(t, String(cString: p)); return }
    if let p = getenv("SILTEXT_DECLS") { typeTables(t, String(cString: p)); return }
    let dir = "lib/siltext/fixtures/"
    let printed = ["onone.sil", "osize.sil", "raw.sil", "upstream.sil", "upstream-loc.sil", "width.sil"]
    var all = RoundTripStats(), texts: [[UInt8]] = []

    t.section("fixtures")
    for name in printed {
        guard let text = t.readFile(dir + name) else { continue }
        texts.append(text)
        let s = roundTrip(StxContext(), text)
        all.add(s)
        for d in s.differences { print("    \(name):\(d.line)\n      want \(d.want)\n      got  \(d.got)") }
        t.check(s.error == nil && s.differentItems == 0, name, s.error.map { "\($0.line):\($0.column): \($0.message)" } ?? "\(s.differentItems) items differ")
    }
    let hand = upstream(t, [dir + "handwritten.sil"])
    t.check(hand.stable == 1, "handwritten.sil", hand.failures.first.map { "\($0.cause): \($0.files)" } ?? "")
    all.add(hand.stats)
    print("  \(all.items) items, \(all.instructions) instructions; \(all.declarations) declarations kept as text (\(all.declarationBytes) bytes)")
    t.equal(unseen(all), "", "every opcode occurs in a fixture")

    errorCases(t)
    commentCases(t)
    functionTypes(t)
    typeTableCases(t)
    declarationCases(t)
    sourceDeclarationCases(t)
    shadowCases(t)
    upstreamTests(t)
    fuzz(t, texts)
    if let p = getenv("SILTEXT_CORPUS") { corpus(t, String(cString: p)) }
}

/// Upstream's own tests that can't be read, and why. Anything else failing fails.
let upstreamSkips: [(file: String, why: String)] = [
    ("constant_propagation_castopt_analysis_invalidation.sil", "a function type without parentheses, which swiftc rejects too"),
    ("keypath-folding-crash.sil", "a split-file bundle with a module map and a C header, not SIL"),
]

func upstreamTests(_ t: Tests) {
    t.section("vendor/swift-tests/SILOptimizer")
    let files = hostLines("find vendor/swift-tests/SILOptimizer -name '*.sil' | sort")
    let r = upstream(t, files)
    print("  \(r.files) files, \(r.parsed) parse, \(r.stable) stable; \(r.stats.items) items, \(r.stats.instructions) instructions; \(upstreamSkips.count) skips:")
    for s in upstreamSkips { print("    skip \(s.file): \(s.why)") }
    t.check(r.files >= 714, "all 714 files are there", "\(r.files)")
    var skipped = 0
    for f in r.failures {
        for x in f.files {
            if upstreamSkips.contains(where: { x.hasPrefix($0.file) }) { skipped += 1; continue }
            t.check(false, x, f.cause)
        }
    }
    t.equal(skipped, upstreamSkips.count, "skips still needed")
    t.equal(r.stable + skipped, r.files, "stable")
}

/// SILTEXT_CORPUS=build/silcorpus: every file that corpus.sh and upstream.sh wrote.
func corpus(_ t: Tests, _ dir: String) {
    t.section("type tables")
    let library = "\(dir)/Stdlib/Swift.sil.zst"
    if hostReadFile(library) != nil {
        typeTables(t, "\(library),\(dir)/Osize/hello.sil.zst,\(dir)/Onone/hello.sil.zst", complete: true)
    } else { print("  no \(library): run tools/swallow/silcorpus/stdlib.sh") }
    t.section("corpus")
    for form in ["Stdlib", "Onone", "Osize", "Raw", "Upstream", "UpstreamLoc", "Parser", "ParserLoc"] {
        let paths = hostLines("find '\(dir)/\(form)' -name '*.sil.zst' 2>/dev/null | sort")
        if paths.isEmpty { print("  \(form): no files"); continue }
        var sum = RoundTripStats(), ms = 0
        for path in paths {
            host_guard_label("siltext: \(path)")
            let start = hostMillis()
            guard let s = roundTrip(StxContext(), path: path) else { t.check(false, "read \(path)"); continue }
            let took = hostMillis() - start
            ms += took; sum.add(s)
            if form == "Onone" || form == "Osize" || form == "Stdlib" || form == "Raw" { print("  \(path.dropFirst(dir.utf8.count + 1)): \(describe(s, took))") }
            for d in s.differences { print("    line \(d.line)\n      want \(d.want)\n      got  \(d.got)") }
            t.check(s.error == nil && s.differentItems == 0 && s.items > 1, path, s.error.map { "\($0.line):\($0.column): \($0.message)" } ?? "\(s.differentItems) of \(s.items) items differ")
        }
        print("  \(form): \(paths.count) files, \(describe(sum, ms)); \(sum.declarations) declarations as text (\(sum.declarationBytes) bytes); peak \(host_peak_rss_mb()) MiB")
    }
}

func unseen(_ s: RoundTripStats) -> String {
    var out = ""
    for (i, n) in s.opcodes.enumerated() where n == 0 { out += " \(StxGrammar.rows[i].name)" }
    return out
}

func describe(_ s: RoundTripStats, _ ms: Int) -> String {
    "\(s.bytes) bytes, \(s.items) items, \(s.bodies) bodies, \(s.blocks) blocks, \(s.instructions) instructions, \(ms) ms, \(ms > 0 ? s.bytes / 1000 / ms : 0) MB/s"
        + "; \(s.differentItems) items differ; orders kept: uses \(s.customUseOrders), predecessors \(s.customPredecessorOrders); loop headers \(s.loopHeadersDiffer)"
}

/// SILTEXT_FILES=a,b: round-trips these files (each in its own context).
func files(_ t: Tests, _ list: String) {
    var all = RoundTripStats()
    defer { print("  never seen: \(unseen(all))") }
    for path in list.split(separator: ",") {
        let start = hostMillis()
        let ctx = StxContext()
        guard let s = roundTrip(ctx, path: String(path), keep: 12) else { t.check(false, "read \(path)"); continue }
        print("  \(path): \(describe(s, hostMillis() - start)); names \(ctx.nameCount), types \(ctx.typeCount)")
        all.add(s)
        for d in s.differences { print("    line \(d.line)\n      want \(d.want)\n      got  \(d.got)") }
        if let e = s.error { print("    error at \(e.line):\(e.column): \(e.message)") }
        t.check(s.error == nil && s.differentItems == 0, "round trip \(path)")
    }
}
