// Upstream's hand-written SIL (vendor/swift-tests/SILOptimizer): it must parse,
// and printing it, reading that back and printing again must change nothing.

struct UpstreamResult {
    var files = 0, parsed = 0, stable = 0
    var stats = RoundTripStats()
    /// Files that don't parse, by the error's message.
    var failures: [(cause: String, files: [String])] = []
    mutating func fail(_ cause: String, _ file: String) {
        for i in failures.indices where failures[i].cause == cause { failures[i].files.append(file); return }
        failures.append((cause, [file]))
    }
}

func hostLines(_ command: String) -> [String] {
    guard let f = host_popen(command) else { return [] }
    defer { _ = host_pclose(f) }
    var out: [UInt8] = []
    var buf = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = buf.withUnsafeMutableBytes { fread($0.baseAddress, 1, 65536, f) }
        if n <= 0 { break }
        out.append(contentsOf: buf[0..<n])
    }
    return out.split(separator: 10).map { String(decoding: $0, as: UTF8.self) }
}

/// Everything a file says, printed.
func printAll(_ text: [UInt8], mode: StxMode, _ stats: inout RoundTripStats) throws(StxError) -> [UInt8] {
    let ctx = StxContext()
    let reader = StxReader(ctx, text, mode: mode)
    let printer = StxPrinter(ctx)
    while let i = try reader.next() {
        stats.items += 1
        if case .function(let f) = i, let b = f.body { count(b, &stats) }
        printer.print(i)
    }
    return printer.out.bytes
}

func upstream(_ t: Tests, _ files: [String]) -> UpstreamResult {
    var r = UpstreamResult()
    for path in files {
        guard let text = hostReadFile(path) else { continue }
        r.files += 1
        let name = String(path.split(separator: "/").last ?? "")
        host_guard_label("siltext: \(name)")
        var ignored = RoundTripStats()
        let first: [UInt8]
        do { first = try printAll(text, mode: .source, &r.stats) } catch {
            r.fail("\(error.message)", "\(name):\(error.line):\(error.column)")
            continue
        }
        r.parsed += 1
        if let d = getenv("SILTEXT_KEEP") { _ = hostWriteFile(String(cString: d) + "/" + name, first) }
        do {
            let second = try printAll(first, mode: .printed, &ignored)
            // The second reading ends the module (two line breaks).
            if second.count == first.count + 2 && second.starts(with: first) { r.stable += 1; continue }
            var i = 0, line = 1
            while i < min(first.count, second.count) && first[i] == second[i] { if first[i] == 10 { line += 1 }; i += 1 }
            r.fail("not stable", "\(name) (printed line \(line))")
        } catch {
            r.fail("printed SIL doesn't parse: \(error.message)", "\(name) (printed line \(error.line):\(error.column))")
        }
    }
    return r
}
