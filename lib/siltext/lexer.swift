// The scanner under StxParser: bytes, words, numbers and quoted strings, with
// positions for errors. Nothing here recurses or indexes past `end`.

struct StxError: Error {
    var message: StaticString
    /// Byte offset in the file, and 1-based line and column (in bytes).
    var offset: Int
    var line: Int
    var column: Int
}

/// Limits on one top-level item. Reaching one is an error, not a trap.
struct StxLimits {
    var itemBytes = 256 << 20
    var typeDepth = 1000
    var instructions = 1 << 24
    var blocks = 1 << 22
    /// Names and types in the context, over all items.
    var names = 1 << 26
    var types = 1 << 26
}

enum StxMode {
    /// Upstream's printed output. The comments it derives from the program
    /// (users, predecessors, ...) are read back and checked against the model.
    case printed
    /// SIL as people write it, as in upstream's tests: free line breaks, any
    /// comments (skipped), named values and blocks.
    case source
}

/// Reads one item (or a few) from a buffer the caller keeps alive.
final class StxParser {
    let ctx: StxContext
    let mode: StxMode
    let printed: Bool
    let limits: StxLimits
    private(set) var p: UnsafePointer<UInt8>
    private(set) var end: Int
    var pos = 0
    /// Where the buffer starts in the file.
    private(set) var baseOffset: Int
    private(set) var baseLine: Int
    /// The last word was written in backticks.
    var wordEscaped = false
    /// In the payload of an enum case: `(String? = nil)`.
    var skipsDefaultValues = false
    /// Fills StxBody.lines.
    var recordsLines = false
    var declarationLines: [Int] = []
    var countedTo = (pos: 0, line: 0)

    // Reused storage (types.swift, parse.swift).
    var frames: [StxTypeFrame] = []
    var elemStack: [StxTypeElem] = []
    var requirements: [StxTypeElem] = []
    var scratch = StxFunctionScratch()

    init(_ ctx: StxContext, _ buffer: UnsafeBufferPointer<UInt8>, mode: StxMode, limits: StxLimits = StxLimits(),
         baseOffset: Int = 0, baseLine: Int = 1) {
        self.ctx = ctx; self.mode = mode; printed = mode == .printed; self.limits = limits
        p = buffer.baseAddress ?? Self.nothing
        end = buffer.count
        self.baseOffset = baseOffset; self.baseLine = baseLine
    }

    private static let nothing = UnsafePointer(UnsafeMutablePointer<UInt8>.allocate(capacity: 1))

    /// Another buffer of the same file (or another file, in the same context).
    func start(_ buffer: UnsafeBufferPointer<UInt8>, baseOffset: Int, baseLine: Int) {
        p = buffer.baseAddress ?? Self.nothing
        end = buffer.count
        pos = 0
        self.baseOffset = baseOffset; self.baseLine = baseLine
        frames.removeAll(keepingCapacity: true)
    }

    // MARK: errors

    func error(_ message: StaticString, at offset: Int? = nil) -> StxError {
        let at = min(offset ?? pos, end)
        var line = baseLine, start = 0, i = 0
        while i < at { if p[i] == 10 { line += 1; start = i + 1 }; i += 1 }
        return StxError(message: message, offset: baseOffset + at, line: line, column: at - start + 1)
    }

    // MARK: bytes

    @inline(__always) var c: UInt8 { pos < end ? p[pos] : 0 }
    @inline(__always) func at(_ i: Int) -> UInt8 { pos &+ i < end ? p[pos &+ i] : 0 }

    @inline(__always) static func isIdent(_ c: UInt8) -> Bool {
        (c >= 0x61 && c <= 0x7a) || (c >= 0x41 && c <= 0x5a) || (c >= 0x30 && c <= 0x39) || c == 0x5f || c >= 0x80 || c == 0x24
    }
    @inline(__always) static func isDigit(_ c: UInt8) -> Bool { c >= 0x30 && c <= 0x39 }
    @inline(__always) var atWord: Bool { let c = c; return Self.isIdent(c) && !Self.isDigit(c) && c != 0x24 || c == 0x60 }

    /// Skips spaces and tabs.
    @inline(__always) func blanks() { while pos < end && (p[pos] == 0x20 || p[pos] == 9) { pos &+= 1 } }

    /// The gap between two tokens. Printed SIL never breaks a line inside an
    /// instruction or a type, so there it is only blanks: looking for an
    /// optional part then never reads into the next line.
    @inline(__always) func gap() { if printed { blanks() } else { space() } }

    /// Skips spaces, line breaks and comments.
    func space() {
        while pos < end {
            let ch = p[pos]
            if ch == 0x20 || ch == 10 || ch == 9 || ch == 13 { pos &+= 1; continue }
            if ch == 0x2f && at(1) == 0x2f { line(); continue }
            if ch == 0x2f && at(1) == 0x2a { blockComment(); continue }
            return
        }
    }

    /// Moves to the end of the line (its newline, or the end).
    @inline(__always) func line() { while pos < end && p[pos] != 10 { pos &+= 1 } }

    /// At `/*`: skips the comment, nested ones included.
    func blockComment() {
        var depth = 0
        while pos < end {
            if p[pos] == 0x2f && at(1) == 0x2a { depth += 1; pos += 2 }
            else if p[pos] == 0x2a && at(1) == 0x2f { depth -= 1; pos += 2; if depth == 0 { return } }
            else { pos += 1 }
        }
    }

    // MARK: tokens

    /// Whether the text here is `s` (no word boundary check).
    @inline(__always) func looking(at s: StaticString) -> Bool {
        let n = s.utf8CodeUnitCount, q = s.utf8Start
        if pos &+ n > end { return false }
        var i = 0
        while i < n { if p[pos &+ i] != q[i] { return false }; i &+= 1 }
        return true
    }

    /// Whether the text here is the whole word `s`.
    @inline(__always) func looking(atWord s: StaticString) -> Bool {
        looking(at: s) && !Self.isIdent(at(s.utf8CodeUnitCount))
    }

    func accept(_ ch: UInt8) -> Bool {
        gap()
        if c == ch && pos < end { pos &+= 1; return true }
        return false
    }

    func accept(_ s: StaticString) -> Bool {
        gap()
        guard looking(at: s) else { return false }
        pos &+= s.utf8CodeUnitCount
        return true
    }

    func accept(word s: StaticString) -> Bool {
        gap()
        guard looking(atWord: s) else { return false }
        pos &+= s.utf8CodeUnitCount
        return true
    }

    func expect(_ ch: UInt8, _ message: StaticString) throws(StxError) {
        if !accept(ch) { throw error(message) }
    }

    func expect(_ s: StaticString, _ message: StaticString) throws(StxError) {
        if !accept(s) { throw error(message) }
    }

    func expect(word s: StaticString, _ message: StaticString) throws(StxError) {
        if !accept(word: s) { throw error(message) }
    }

    func name(_ from: Int, _ to: Int) throws(StxError) -> StxName {
        if ctx.nameCount >= limits.names { throw error("too many names") }
        return ctx.intern(UnsafeBufferPointer(start: p + from, count: to - from))
    }

    /// An identifier, `escaped` or plain. Sets wordEscaped.
    func word(_ message: StaticString = "expected a name") throws(StxError) -> StxName {
        gap()
        let start = pos
        if c == 0x60 {
            pos += 1
            while pos < end && p[pos] != 0x60 && p[pos] != 10 { pos += 1 }
            guard c == 0x60, pos > start + 1 else { throw error("unterminated `name`", at: start) }
            pos += 1
            wordEscaped = true
            return try name(start + 1, pos - 1)
        }
        while pos < end && Self.isIdent(p[pos]) { pos &+= 1 }
        if pos == start { throw error(message) }
        wordEscaped = false
        return try name(start, pos)
    }

    /// Decimal digits, as an unsigned integer.
    func number(_ message: StaticString = "expected a number") throws(StxError) -> UInt64 {
        gap()
        let start = pos
        var v: UInt64 = 0
        while pos < end && Self.isDigit(p[pos]) {
            let (m, o1) = v.multipliedReportingOverflow(by: 10)
            let (a, o2) = m.addingReportingOverflow(UInt64(p[pos] &- 0x30))
            if o1 || o2 { throw error("number too large", at: start) }
            v = a
            pos &+= 1
        }
        if pos == start { throw error(message) }
        return v
    }

    func index(_ message: StaticString = "expected a number") throws(StxError) -> UInt32 {
        let start = pos
        let v = try number(message)
        if v >= 1 << 30 { throw error("number too large", at: start) }
        return UInt32(v)
    }

    /// A quoted string with SIL's escapes, as the bytes it stands for.
    func string() throws(StxError) -> StxName {
        gap()
        let start = pos
        guard c == 0x22 else { throw error("expected a string") }
        if !printed && looking(at: "\"\"\"") {
            // Several lines, as they are.
            pos += 3
            let from = pos
            while pos < end && !looking(at: "\"\"\"") { pos += 1 }
            if pos >= end { throw error("unterminated string", at: start) }
            pos += 3
            return try name(from, pos - 3)
        }
        pos += 1
        let from = pos
        while pos < end && p[pos] != 0x22 && p[pos] != 0x5c && p[pos] != 10 { pos &+= 1 }
        if c == 0x22 { pos += 1; return try name(from, pos - 1) }
        var out = Array(UnsafeBufferPointer(start: p + from, count: pos - from))
        while true {
            guard pos < end, p[pos] != 10 else { throw error("unterminated string", at: start) }
            let ch = p[pos]
            pos += 1
            if ch == 0x22 { break }
            if ch != 0x5c { out.append(ch); continue }
            let e = c
            pos += 1
            switch e {
            case 0x6e: out.append(10)
            case 0x74: out.append(9)
            case 0x72: out.append(13)
            case 0x30: out.append(0)
            case 0x5c, 0x22, 0x27: out.append(e)
            case 0x75: // u{hex}
                guard c == 0x7b else { throw error("bad escape in a string") }
                pos += 1
                var v: UInt32 = 0, n = 0
                while let d = Self.hexDigit(c), n < 8 { v = v << 4 | UInt32(d); n += 1; pos += 1 }
                guard c == 0x7d, n > 0, let u = Unicode.Scalar(v) else { throw error("bad escape in a string") }
                pos += 1
                for b in String(Character(u)).utf8 { out.append(b) }
            default: throw error("bad escape in a string", at: pos - 1)
            }
        }
        if ctx.nameCount >= limits.names { throw error("too many names") }
        return ctx.intern(out)
    }

    @inline(__always) static func hexDigit(_ c: UInt8) -> UInt8? {
        switch c {
        case 0x30...0x39: return c - 0x30
        case 0x41...0x46: return c - 0x41 + 10
        case 0x61...0x66: return c - 0x61 + 10
        default: return nil
        }
    }
}
