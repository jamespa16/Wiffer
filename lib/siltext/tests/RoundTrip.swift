// Prints every item of a printed SIL file from the model and compares it with
// the file, byte for byte, holding one item at a time.

struct RoundTripStats {
    var bytes = 0, items = 0, functions = 0, bodies = 0, blocks = 0, instructions = 0
    var differentItems = 0
    var customUseOrders = 0, customPredecessorOrders = 0, loopHeadersDiffer = 0
    var opcodes = [Int](repeating: 0, count: StxGrammar.rows.count)
    /// Swift declarations of the header: the one thing kept as text.
    var declarations = 0, declarationBytes = 0
    var error: StxError?
    /// The first few differences: line, expected and printed line.
    var differences: [(line: Int, want: String, got: String)] = []

    mutating func add(_ o: RoundTripStats) {
        bytes += o.bytes; items += o.items; functions += o.functions; bodies += o.bodies
        blocks += o.blocks; instructions += o.instructions; differentItems += o.differentItems
        customUseOrders += o.customUseOrders; customPredecessorOrders += o.customPredecessorOrders
        loopHeadersDiffer += o.loopHeadersDiffer
        declarations += o.declarations; declarationBytes += o.declarationBytes
        for i in opcodes.indices { opcodes[i] += o.opcodes[i] }
    }
}

func roundTrip(_ ctx: StxContext, keep: Int = 5, visit: ((StxItem) -> Void)? = nil,
               read: @escaping (UnsafeMutableBufferPointer<UInt8>) -> Int) -> RoundTripStats {
    var stats = RoundTripStats()
    final class Pending { var bytes: [UInt8] = []; var from = 0 }
    let input = Pending()
    let reader = StxReader(ctx, mode: .printed) { buffer in
        let n = read(buffer)
        if n > 0 { input.bytes.append(contentsOf: UnsafeMutableBufferPointer(rebasing: buffer[..<n])) }
        return n
    }
    let printer = StxPrinter(ctx)
    var consumed = 0, line = 1
    while true {
        let item: StxItem
        do {
            guard let i = try reader.next() else { break }
            item = i
        } catch { stats.error = error; return stats }
        visit?(item)
        stats.items += 1
        switch item {
        case .function(let f):
            stats.functions += 1
            if let b = f.body { count(b, &stats) }
        case .global(let g): if let b = g.initializer { count(b, &stats) }
        case .declaration(let text): stats.declarations += 1; stats.declarationBytes += text.count
        default: break
        }
        // What was read since the last item, and what is printed now. The blank
        // lines after an item are read with the next one, so printed text is
        // held back until its input has come.
        printer.print(item)
        let n = reader.offset - consumed
        consumed = reader.offset
        var want = input.from, wantEnd = want + n
        if case .end = item { wantEnd = input.bytes.count }
        let got = printer.out.bytes
        var g = 0, same = true
        while want < wantEnd {
            if g == got.count || got[g] != input.bytes[want] { same = false; break }
            if got[g] == 10 { line += 1 }
            want += 1; g += 1
        }
        if same, g < got.count {
            // Only line breaks may be ahead of the input.
            for k in g..<got.count where got[k] != 10 { same = false }
        }
        if same {
            printer.out.bytes.removeFirst(g)
        } else {
            stats.differentItems += 1
            if stats.differences.count < keep {
                func text(_ b: [UInt8], _ i: Int, _ end: Int) -> String {
                    var s = min(i, end), e = s
                    while s > 0 && b[s - 1] != 10 { s -= 1 }
                    while e < end && b[e] != 10 { e += 1 }
                    return String(decoding: b[s..<e], as: UTF8.self)
                }
                stats.differences.append((line, text(input.bytes, want, input.bytes.count), text(got, g, got.count)))
            }
            // Resynchronise: this item's trailing line breaks go with the next.
            var k = want
            while k < wantEnd { if input.bytes[k] == 10 { line += 1 }; k += 1 }
            var t = got.count
            while t > 0 && got[t - 1] == 10 { t -= 1 }
            var e = wantEnd
            while e > 0 && input.bytes[e - 1] == 10 { e -= 1; t += 1 }
            printer.out.bytes.removeFirst(min(t, got.count))
        }
        printer.out.lineStart = 0
        input.from = wantEnd
        if input.from > 1 << 20 { input.bytes.removeFirst(input.from); input.from = 0 }
    }
    stats.bytes = consumed
    if !printer.out.bytes.isEmpty { stats.differentItems += 1 }
    return stats
}

func count(_ b: StxBody, _ stats: inout RoundTripStats) {
    stats.bodies += 1
    stats.blocks += b.blocks.count
    stats.instructions += b.insts.count
    for i in b.insts { stats.opcodes[Int(i.op.rawValue)] += 1 }
    for i in b.transformInsts { stats.opcodes[Int(i.op.rawValue)] += 1 }
    stats.customUseOrders += b.useOrders.count
    stats.customPredecessorOrders += b.predecessorOrders.count
    for x in b.blocks where x.loopHeaderDiffers { stats.loopHeadersDiffer += 1 }
}

func roundTrip(_ ctx: StxContext, _ text: [UInt8]) -> RoundTripStats {
    var at = 0
    return roundTrip(ctx) { out in
        let n = min(out.count, text.count - at)
        for i in 0..<n { out[i] = text[at + i] }
        at += n
        return n
    }
}

/// A file, decompressed by zstd if its name says so.
func roundTrip(_ ctx: StxContext, path: String, keep: Int = 5, visit: ((StxItem) -> Void)? = nil) -> RoundTripStats? {
    guard let f = path.hasSuffix(".zst") ? host_popen("zstd -dc '\(path)'") : fopen(path, "rb") else { return nil }
    defer { if path.hasSuffix(".zst") { _ = host_pclose(f) } else { fclose(f) } }
    return roundTrip(ctx, keep: keep, visit: visit) { Int(fread($0.baseAddress, 1, $0.count, f)) }
}
