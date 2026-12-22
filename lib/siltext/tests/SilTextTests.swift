func libTests(_ t: Tests) {
    if let p = getenv("SILTEXT_FILES") { files(t, String(cString: p)); return }
    let files = hostLines("find vendor/swift-tests/SILOptimizer -name '*.sil' | sort")
    let r = upstream(t, files)
    print("  upstream: \(r.files) files, \(r.parsed) parse, \(r.stable) stable; \(r.stats.items) items, \(r.stats.instructions) instructions; never seen: \(unseen(r.stats))")
    for f in r.failures {
        print("    \(f.files.count) \(f.cause)")
        for x in f.files.prefix(getenv("SILTEXT_ALL") != nil ? 1000 : 6) { print("        \(x)") }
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
