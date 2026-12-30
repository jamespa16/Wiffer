// A file of SIL text as a stream of top-level items.

/// Reads printed SIL in pieces, so that no more than one item (and a read
/// buffer) is in memory; hand-written SIL whole.
final class StxReader {
    let ctx: StxContext
    let mode: StxMode
    let limits: StxLimits
    private let read: (UnsafeMutableBufferPointer<UInt8>) -> Int
    private let parser: StxParser
    private var buffer: UnsafeMutableBufferPointer<UInt8>
    private var from = 0, to = 0
    private var atEnd = false, isDone = false
    /// Upstream prints nothing, and its two line breaks, for some
    /// declarations: how many of those come next.
    private var emptyDeclarations = 0
    private var afterDeclaration = false
    /// Position of `from` in the file.
    private(set) var offset = 0, line = 1
    /// Fill StxBody.lines, for diagnostics about hand-written SIL.
    var recordsLines: Bool { get { parser.recordsLines } set { parser.recordsLines = newValue } }
    /// The first line of each `.declaration`, if `recordsLines`; for StxTypeTable.add.
    var declarationLines: [Int] { parser.declarationLines }

    /// `read` fills the buffer it is given and returns how much it wrote, 0 at
    /// the end.
    init(_ ctx: StxContext, mode: StxMode, limits: StxLimits = StxLimits(),
         read: @escaping (UnsafeMutableBufferPointer<UInt8>) -> Int) {
        self.ctx = ctx; self.mode = mode; self.limits = limits; self.read = read
        buffer = .allocate(capacity: 1 << 16)
        parser = StxParser(ctx, UnsafeBufferPointer(start: nil, count: 0), mode: mode, limits: limits)
    }

    convenience init(_ ctx: StxContext, _ text: [UInt8], mode: StxMode, limits: StxLimits = StxLimits()) {
        var at = 0
        self.init(ctx, mode: mode, limits: limits) { out in
            let n = min(out.count, text.count - at)
            for i in 0..<n { out[i] = text[at + i] }
            at += n
            return n
        }
    }

    deinit { buffer.deallocate() }

    /// Reads more. False at the end of the file.
    private func fill() throws(StxError) -> Bool {
        if atEnd { return false }
        if from > 0 {
            let n = to - from
            if n > 0 { buffer.baseAddress!.update(from: buffer.baseAddress! + from, count: n) }
            from = 0
            to = n
        }
        if to == buffer.count {
            if to >= limits.itemBytes { throw StxError(message: "item too long", offset: offset, line: line, column: 1) }
            let bigger = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: buffer.count * 2)
            bigger.baseAddress!.update(from: buffer.baseAddress!, count: to)
            buffer.deallocate()
            buffer = bigger
        }
        let n = read(UnsafeMutableBufferPointer(rebasing: buffer[to...]))
        if n <= 0 { atEnd = true; return false }
        to += min(n, buffer.count - to)
        return true
    }

    /// The next item; nil after the last one. Printed SIL ends with `.end`.
    func next() throws(StxError) -> StxItem? {
        if isDone { return nil }
        if mode == .source {
            if !atEnd { while try fill() {}; parser.start(UnsafeBufferPointer(rebasing: buffer[..<to]), baseOffset: 0, baseLine: 1) }
            if let i = try parser.item() { return i }
            isDone = true
            return nil
        }
        if emptyDeclarations > 0 { emptyDeclarations -= 1; return .declaration([]) }
        // Blank lines.
        var blank = 0
        while true {
            while from < to && buffer[from] == 10 { from += 1; offset += 1; line += 1; blank += 1 }
            if from < to { break }
            if !(try fill()) { isDone = true; return .end }
        }
        if afterDeclaration && blank > 2 {
            // The file mappings have two line breaks of their own.
            while to - from < 12, try fill() {}
            let mappings: StaticString = "// Mappings "
            if to - from >= 12, (0..<12).allSatisfy({ buffer[from + $0] == mappings.utf8Start[$0] }) { blank -= 2 }
        }
        if afterDeclaration && blank > 2 {
            afterDeclaration = false
            emptyDeclarations = (blank - 1) / 2 - 1
            return .declaration([])
        }
        let (n, lines) = try itemLength()
        parser.start(UnsafeBufferPointer(rebasing: buffer[from..<from + n]), baseOffset: offset, baseLine: line)
        let item = try parser.item()
        if parser.pos < parser.end {
            parser.blanks()
            while parser.c == 10 && parser.pos < parser.end { parser.pos += 1 }
            if parser.pos < parser.end { throw parser.error("unexpected text after an item") }
        }
        from += n
        offset += n
        line += lines
        guard let item else { throw parser.error("a comment without an item") }
        switch item {
        case .declaration, .imports: afterDeclaration = true
        default: afterDeclaration = false
        }
        return item
    }

    /// The extent of the item at `from`: its comments, its first line, and if
    /// that opens a brace everything up to a line that starts with `}`.
    private func itemLength() throws(StxError) -> (Int, Int) {
        var i = 0, lines = 0        // relative to `from`, which fill() moves
        /// The end of the line at `i`: after its newline, or the file's end.
        func lineEnd() throws(StxError) -> Int {
            var e = i
            while true {
                let b = buffer.baseAddress! + from
                let n = to - from
                while e < n && b[e] != 10 { e &+= 1 }
                if e < n { return e + 1 }
                if !(try fill()) { return e }
            }
        }
        func byte(_ k: Int) -> UInt8 { from + k < to ? buffer[from + k] : 0 }
        var last = i
        while true {
            let e = try lineEnd()
            lines += 1
            let isComment = byte(i) == 0x2f && byte(i + 1) == 0x2f
            let isBlock = byte(i) == 0x2f && byte(i + 1) == 0x2a
            last = i
            i = e
            if isBlock {
                while byte(last) != 0x2a {
                    if from + i >= to && atEnd { return (i, lines) }
                    last = i
                    i = try lineEnd()
                    lines += 1
                }
                return (i, lines)
            }
            // A declaration's attributes may have lines of their own.
            if isComment || byte(last) == 0x40 && byte(i - 2) != 0x7b {
                // Make the next line's first byte visible.
                if from + i >= to, !(try fill()) { return (i, lines) }
                if byte(i) == 10 { return (i, lines) }
                continue
            }
            break
        }
        // `class X`, `{` on the next line: not upstream's style, but the text
        // of a declaration is kept as it was written.
        if from + i >= to { _ = try fill() }
        if byte(i) == 0x7b {
            last = i
            i = try lineEnd()
            lines += 1
        }
        var t = i - 1
        while t > last && (byte(t) == 10 || byte(t) == 0x20) { t -= 1 }
        // `sil_coverage_map ... {`, tab, `// name`
        let opens = byte(t) == 0x7b || byte(last) == 0x73 && byte(last + 4) == 0x63 && byte(last + 5) == 0x6f
        guard opens else {
            // Imports are one item.
            while byte(last) == 0x69 && byte(last + 1) == 0x6d && byte(last + 2) == 0x70 {
                if from + i >= to, !(try fill()) { break }
                guard byte(i) == 0x69 else { break }
                i = try lineEnd()
                lines += 1
            }
            return (i, lines)
        }
        while true {
            if from + i >= to, !(try fill()) { return (i, lines) }
            let close = byte(i) == 0x7d
            i = try lineEnd()
            lines += 1
            if close { return (i, lines) }
        }
    }
}
