func libTests(_ t: Tests) {
    if let p = getenv("SILTEXT_FILES") { files(t, String(cString: p)) }
}

func describe(_ s: RoundTripStats, _ ms: Int) -> String {
    "\(s.bytes) bytes, \(s.items) items, \(s.bodies) bodies, \(s.blocks) blocks, \(s.instructions) instructions, \(ms) ms, \(ms > 0 ? s.bytes / 1000 / ms : 0) MB/s"
        + "; \(s.differentItems) items differ; orders kept: uses \(s.customUseOrders), predecessors \(s.customPredecessorOrders); loop headers \(s.loopHeadersDiffer)"
}

/// SILTEXT_FILES=a,b: round-trips these files (each in its own context).
func files(_ t: Tests, _ list: String) {
    for path in list.split(separator: ",") {
        let start = hostMillis()
        let ctx = StxContext()
        guard let s = roundTrip(ctx, path: String(path), keep: 12) else { t.check(false, "read \(path)"); continue }
        print("  \(path): \(describe(s, hostMillis() - start)); names \(ctx.nameCount), types \(ctx.typeCount)")
        for d in s.differences { print("    line \(d.line)\n      want \(d.want)\n      got  \(d.got)") }
        if let e = s.error { print("    error at \(e.line):\(e.column): \(e.message)") }
        t.check(s.error == nil && s.differentItems == 0, "round trip \(path)")
    }
}
