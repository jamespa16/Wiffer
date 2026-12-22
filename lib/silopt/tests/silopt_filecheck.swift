// What LLVM's FileCheck does, for the runner of upstream's tests: CHECK, -NEXT, -SAME, -NOT,
// -LABEL, -DAG, -EMPTY, -COUNT-n, {{regular expressions}}, [[VARIABLES]] and the [[#numbers]]
// that swiftc's tests use. Works on bytes; a pattern never matches across a line's end.

/// A POSIX extended regular expression. The longest match at a position wins, as in LLVM's
/// matcher, and of several longest ones the first by the order of alternatives.
struct StRegex {
    enum Op {
        case byte(UInt8), any, set(Int), split(Int, Int), jump(Int), save(Int), start, end, back(Int), accept
    }
    private(set) var ops: [Op] = []
    private var sets: [[Bool]] = []
    private(set) var groups = 0
    private var hasBackReferences = false
    /// The bytes that every match starts with.
    private var prefix: [UInt8] = []

    /// Pieces of a pattern: text, regular expressions, captures, uses of captures.
    enum Piece { case text([UInt8]), regex([UInt8]), capture([UInt8]), back(Int) }

    /// Nil: not a regular expression that this can do.
    init?(_ pieces: [Piece]) {
        var onlyText = true
        for p in pieces {
            switch p {
            case .text(let t):
                for c in t { ops.append(.byte(c)) }
                if onlyText { prefix += t }
            case .regex(let r):
                onlyText = false
                var at = 0
                if !alternatives(r, &at, 0) || at != r.count { return nil }
            case .capture(let r):
                onlyText = false
                let n = groups
                groups += 1
                ops.append(.save(2 * n))
                var at = 0
                if !alternatives(r, &at, 0) || at != r.count { return nil }
                ops.append(.save(2 * n + 1))
            case .back(let n):
                onlyText = false
                hasBackReferences = true
                ops.append(.back(n))
            }
        }
        ops.append(.accept)
        if ops.count > 50_000 { return nil }
    }

    private mutating func alternatives(_ r: [UInt8], _ at: inout Int, _ depth: Int) -> Bool {
        if depth > 40 { return false }
        var ends: [Int] = []
        var start = ops.count
        while true {
            while at < r.count && r[at] != UInt8(ascii: "|") && !(r[at] == UInt8(ascii: ")") && depth > 0) {
                if !item(r, &at, depth) { return false }
            }
            if at < r.count && r[at] == UInt8(ascii: "|") {
                at += 1
                insert(.split(1, 0), at: start)
                ends.append(ops.count)
                ops.append(.jump(0))
                ops[start] = .split(1, ops.count - start)
                start = ops.count
                continue
            }
            break
        }
        for e in ends { ops[e] = .jump(ops.count - e) }
        return true
    }

    /// Jumps are relative, so that code can move.
    private mutating func insert(_ op: Op, at i: Int) { ops.insert(op, at: i) }

    private mutating func item(_ r: [UInt8], _ at: inout Int, _ depth: Int) -> Bool {
        let start = ops.count
        let c = r[at]
        at += 1
        switch c {
        case UInt8(ascii: "("):
            if at + 1 < r.count && r[at] == UInt8(ascii: "?") { return false }
            if !alternatives(r, &at, depth + 1) || at >= r.count { return false }
            at += 1
        case UInt8(ascii: "["): if !bracket(r, &at) { return false }
        case UInt8(ascii: "."): ops.append(.any)
        case UInt8(ascii: "^"): ops.append(.start)
        case UInt8(ascii: "$"): ops.append(.end)
        case UInt8(ascii: "\\"):
            if at >= r.count { return false }
            ops.append(.byte(r[at]))
            at += 1
        case UInt8(ascii: "*"), UInt8(ascii: "+"), UInt8(ascii: "?"): return false
        default: ops.append(.byte(c))
        }
        while at < r.count {
            var low = 0, high = -1
            switch r[at] {
            case UInt8(ascii: "*"): break
            case UInt8(ascii: "+"): low = 1
            case UInt8(ascii: "?"): high = 1
            case UInt8(ascii: "{") where at + 1 < r.count && r[at + 1] >= 48 && r[at + 1] <= 57:
                at += 1
                func number() -> Int? {
                    var n = 0, any = false
                    while at < r.count, r[at] >= 48, r[at] <= 57, n < 10_000 { n = n * 10 + Int(r[at] - 48); at += 1; any = true }
                    return any ? n : nil
                }
                low = number()!
                high = low
                if at < r.count && r[at] == UInt8(ascii: ",") { at += 1; high = number() ?? -1 }
                if at >= r.count || r[at] != UInt8(ascii: "}") || low > 1000 || high > 1000 || (high >= 0 && high < low) { return false }
            default: return true
            }
            at += 1
            let body = Array(ops[start...])
            ops.removeSubrange(start...)
            for _ in 0 ..< low { ops += body }
            if high < 0 {
                ops.append(.split(1, body.count + 2))
                ops += body
                ops.append(.jump(-body.count - 1))
            } else {
                for i in low ..< high { ops.append(.split(1, (high - i) * (body.count + 1))); ops += body }
            }
            if ops.count > 50_000 { return false }
        }
        return true
    }

    private mutating func bracket(_ r: [UInt8], _ at: inout Int) -> Bool {
        var s = [Bool](repeating: false, count: 256), negated = false, first = true
        if at < r.count && r[at] == UInt8(ascii: "^") { negated = true; at += 1 }
        while true {
            if at >= r.count { return false }
            let c = r[at]
            if c == UInt8(ascii: "]") && !first { at += 1; break }
            first = false
            if c == UInt8(ascii: "["), at + 1 < r.count, r[at + 1] == UInt8(ascii: ":") {
                var e = at + 2
                while e + 1 < r.count && !(r[e] == UInt8(ascii: ":") && r[e + 1] == UInt8(ascii: "]")) { e += 1 }
                if e + 1 >= r.count { return false }
                let name = stString(r[(at + 2) ..< e])
                for b in 0 ..< 256 {
                    let u = UInt8(b)
                    let digit = u >= 48 && u <= 57, upper = u >= 65 && u <= 90, lower = u >= 97 && u <= 122
                    switch name {
                    case "digit": if digit { s[b] = true }
                    case "alpha": if upper || lower { s[b] = true }
                    case "alnum": if digit || upper || lower { s[b] = true }
                    case "upper": if upper { s[b] = true }
                    case "lower": if lower { s[b] = true }
                    case "xdigit": if digit || u >= 65 && u <= 70 || u >= 97 && u <= 102 { s[b] = true }
                    case "space": if u == 32 || u >= 9 && u <= 13 { s[b] = true }
                    case "blank": if u == 32 || u == 9 { s[b] = true }
                    case "punct": if u > 32 && u < 127 && !digit && !upper && !lower { s[b] = true }
                    default: return false
                    }
                }
                at = e + 2
                continue
            }
            at += 1
            if at + 1 < r.count && r[at] == UInt8(ascii: "-") && r[at + 1] != UInt8(ascii: "]") {
                let to = r[at + 1]
                if to < c { return false }
                for b in c ... to { s[Int(b)] = true }
                at += 2
            } else { s[Int(c)] = true }
        }
        if negated { for b in 0 ..< 256 { s[b].toggle() } }
        s[10] = false
        sets.append(s)
        ops.append(.set(sets.count - 1))
        return true
    }

    /// The first match in `line[from...]`: where it is, and the captures.
    func search(_ line: ArraySlice<UInt8>, from: Int) -> (range: Range<Int>, captures: [Int])? {
        var seen = [UInt64]()
        var at = from
        while at <= line.endIndex {
            if let p = prefix.first {
                while at < line.endIndex && line[at] != p { at += 1 }
                if at >= line.endIndex { return nil }
                if at + prefix.count > line.endIndex { return nil }
                var k = 1
                while k < prefix.count && line[at + k] == prefix[k] { k += 1 }
                if k < prefix.count { at += 1; continue }
            }
            if let m = match(line, at, &seen) { return m }
            at += 1
        }
        return nil
    }

    private func match(_ line: ArraySlice<UInt8>, _ start: Int, _ seen: inout [UInt64]) -> (Range<Int>, [Int])? {
        // Each instruction is tried once at each position, so the time is their product;
        // with back references that would be wrong, so there steps are counted.
        let width = line.endIndex - start + 1
        if !hasBackReferences {
            let words = (ops.count * width + 63) / 64
            if seen.count < words { seen = [UInt64](repeating: 0, count: words) } else { for i in 0 ..< words { seen[i] = 0 } }
        }
        var steps = 0, best: (Range<Int>, [Int])? = nil
        var work: [(pc: Int, at: Int, captures: [Int])] = [(0, start, [Int](repeating: -1, count: 2 * groups))]
        while var (pc, at, captures) = work.popLast() {
            run: while true {
                if hasBackReferences {
                    steps += 1
                    if steps > 1_000_000 { return best }
                } else {
                    let i = pc * width + (at - start)
                    if seen[i >> 6] >> UInt64(i & 63) & 1 != 0 { break run }
                    seen[i >> 6] |= 1 << UInt64(i & 63)
                }
                switch ops[pc] {
                case .byte(let b): if at < line.endIndex && line[at] == b { at += 1; pc += 1 } else { break run }
                case .any: if at < line.endIndex && line[at] != 10 { at += 1; pc += 1 } else { break run }
                case .set(let s): if at < line.endIndex && sets[s][Int(line[at])] { at += 1; pc += 1 } else { break run }
                case .split(let a, let b): work.append((pc + b, at, captures)); pc += a
                case .jump(let d): pc += d
                case .save(let n): captures[n] = at; pc += 1
                case .start: if at == line.startIndex { pc += 1 } else { break run }
                case .end: if at == line.endIndex { pc += 1 } else { break run }
                case .back(let g):
                    let a = captures[2 * g], b = captures[2 * g + 1]
                    if a < 0 || b < a || at + (b - a) > line.endIndex { break run }
                    for k in 0 ..< b - a where line[a + k] != line[at + k] { break run }
                    at += b - a
                    pc += 1
                case .accept:
                    if best == nil || at > best!.0.upperBound { best = (start ..< at, captures) }
                    break run
                }
            }
        }
        return best
    }
}

func stString(_ b: ArraySlice<UInt8>) -> String { String(decoding: b, as: UTF8.self) }
func stFind(_ part: [UInt8], in s: [UInt8], from: Int = 0) -> Int? {
    if part.isEmpty { return from }
    if s.count < part.count { return nil }
    var i = from
    while i <= s.count - part.count {
        if s[i] == part[0] {
            var k = 1
            while k < part.count && s[i + k] == part[k] { k += 1 }
            if k == part.count { return i }
        }
        i += 1
    }
    return nil
}

struct StFileCheck {
    enum Kind { case plain, next, same, not, label, dag, empty }
    struct Options {
        var prefixes = ["CHECK"]
        var implicitNot: [String] = []
        var allowEmpty = false
        var varScope = false
        var matchFullLines = false
        var strictWhitespace = false
        var defines: [(String, String)] = []
    }
    /// A pattern before its variables are known.
    fileprivate enum Part {
        case text([UInt8]), regex([UInt8]), define(String, [UInt8]), use(String), number(String, Int)
    }
    struct Check {
        let kind: Kind
        let line: Int
        let source: String
        fileprivate let parts: [Part]
    }

    private(set) var checks: [Check] = []
    private(set) var problem: String? = nil
    let options: Options

    init(_ file: [UInt8], _ options: Options) {
        self.options = options
        var number = 0, at = 0
        while at < file.count {
            var end = at
            while end < file.count && file[end] != 10 { end += 1 }
            number += 1
            let line = Array(file[at ..< end])
            at = end + 1
            if let (kind, count, rest) = directive(line) {
                let text = trim(rest)
                if kind == .empty { checks.append(Check(kind: kind, line: number, source: "", parts: [])); continue }
                guard let p = StFileCheck.parse(text, number, options) else {
                    problem = "line \(number): can't read the pattern \(stString(text[...]))"
                    return
                }
                for _ in 0 ..< count { checks.append(Check(kind: kind, line: number, source: stString(text[...]), parts: p)) }
            }
        }
        if checks.isEmpty { problem = "no check lines with this prefix" }
    }

    private func trim(_ s: ArraySlice<UInt8>) -> [UInt8] {
        var a = s.startIndex, b = s.endIndex
        func blank(_ c: UInt8) -> Bool { c == 32 || c == 9 || c == 13 }
        if !(options.strictWhitespace && options.matchFullLines) {
            while a < b && blank(s[a]) { a += 1 }
            while b > a && blank(s[b - 1]) { b -= 1 }
        }
        return Array(s[a ..< b])
    }

    /// The first directive in a line.
    private func directive(_ line: [UInt8]) -> (Kind, Int, ArraySlice<UInt8>)? {
        var best: (at: Int, Kind, Int, Int)? = nil
        for p in options.prefixes {
            let prefix = Array(p.utf8)
            var from = 0
            while let i = stFind(prefix, in: line, from: from) {
                from = i + 1
                if i > 0 {
                    let c = line[i - 1]
                    if c >= 48 && c <= 57 || c >= 65 && c <= 90 || c >= 97 && c <= 122 || c == 45 || c == 95 { continue }
                }
                var j = i + prefix.count, kind = Kind.plain, count = 1
                func skip(_ s: String) -> Bool {
                    let b = Array(s.utf8)
                    if j + b.count <= line.count && line[j ..< j + b.count].elementsEqual(b) { j += b.count; return true }
                    return false
                }
                if !skip(":") {
                    if skip("-NEXT:") { kind = .next } else if skip("-SAME:") { kind = .same } else if skip("-NOT:") { kind = .not }
                    else if skip("-LABEL:") { kind = .label } else if skip("-DAG:") { kind = .dag } else if skip("-EMPTY:") { kind = .empty }
                    else if skip("-COUNT-") {
                        count = 0
                        while j < line.count, line[j] >= 48, line[j] <= 57, count < 10_000 { count = count * 10 + Int(line[j] - 48); j += 1 }
                        if !skip(":") { continue }
                    } else { continue }
                }
                if best == nil || i < best!.at { best = (i, kind, count, j) }
                break
            }
        }
        return best.map { ($0.1, $0.2, line[$0.3...]) }
    }

    private static func parse(_ text: [UInt8], _ line: Int, _ options: Options) -> [Part]? {
        var parts: [Part] = [], plain: [UInt8] = [], i = 0
        func has(_ s: String, _ at: Int) -> Bool {
            let b = Array(s.utf8)
            return at + b.count <= text.count && text[at ..< at + b.count].elementsEqual(b)
        }
        while i < text.count {
            if has("{{", i) {
                var e = i + 2
                while e < text.count && !has("}}", e) { e += 1 }
                if e >= text.count { return nil }
                while has("}}}", e) { e += 1 }          // `{{x{2}}}`
                if !plain.isEmpty { parts.append(.text(plain)); plain = [] }
                parts.append(.regex(Array(text[(i + 2) ..< e])))
                i = e + 2
            } else if has("[[", i) && i + 2 < text.count && isVariableStart(text[i + 2]) {
                // The end: `]]` outside of brackets, as in [[X:[0-9]+]].
                var e = i + 2, depth = 0
                while e < text.count {
                    if text[e] == UInt8(ascii: "\\") { e += 2; continue }
                    if depth == 0 && has("]]", e) { break }
                    if text[e] == UInt8(ascii: "[") { depth += 1 }
                    if text[e] == UInt8(ascii: "]") { if depth == 0 { return nil }; depth -= 1 }
                    e += 1
                }
                if e >= text.count { return nil }
                if !plain.isEmpty { parts.append(.text(plain)); plain = [] }
                let inner = Array(text[(i + 2) ..< e])
                i = e + 2
                if inner[0] == UInt8(ascii: "#") {
                    guard let p = numeric(Array(inner[1...]), line) else { return nil }
                    parts.append(p)
                } else if inner[0] == UInt8(ascii: "@") {
                    guard let p = numeric(inner, line) else { return nil }
                    parts.append(p)
                } else {
                    var n = 0
                    while n < inner.count && inner[n] != UInt8(ascii: ":") { n += 1 }
                    let name = stString(inner[..<n])
                    parts.append(n == inner.count ? .use(name) : .define(name, Array(inner[(n + 1)...])))
                }
            } else {
                let c = text[i]
                i += 1
                if (c == 32 || c == 9) && !options.strictWhitespace {
                    if plain.last != 32 { plain.append(32) }
                } else { plain.append(c) }
            }
        }
        if !plain.isEmpty { parts.append(.text(plain)) }
        return parts
    }
    private static func isVariableStart(_ c: UInt8) -> Bool {
        c >= 65 && c <= 90 || c >= 97 && c <= 122 || c == 95 || c == UInt8(ascii: "$") || c == UInt8(ascii: "#") || c == UInt8(ascii: "@")
    }
    /// `` (any number), `X:`, `X`, `X + 1`, `@LINE - 1`.
    private static func numeric(_ s: [UInt8], _ line: Int) -> Part? {
        let t = s.filter { $0 != 32 && $0 != 9 }
        if t.isEmpty { return .regex(Array("[0-9]+".utf8)) }
        if t.last == UInt8(ascii: ":") { return .define("#" + stString(t[..<(t.count - 1)]), Array("[0-9]+".utf8)) }
        var n = 0
        while n < t.count && t[n] != UInt8(ascii: "+") && t[n] != UInt8(ascii: "-") { n += 1 }
        var offset = 0
        if n < t.count {
            for c in t[(n + 1)...] { if c < 48 || c > 57 || offset > 1_000_000 { return nil }; offset = offset * 10 + Int(c - 48) }
            if t[n] == UInt8(ascii: "-") { offset = -offset }
        }
        let name = stString(t[..<n])
        if name == "@LINE" { return .text(Array(String(line + offset).utf8)) }
        return .number("#" + name, offset)
    }

    // MARK: Matching

    /// The input, with runs of blanks as one space.
    private struct Input {
        var bytes: [UInt8] = []
        var lineStarts: [Int] = [0]
        init(_ s: [UInt8], strict: Bool) {
            bytes.reserveCapacity(s.count)
            for c in s {
                if c == 13 { continue }
                if (c == 32 || c == 9) && !strict { if bytes.last != 32 { bytes.append(32) }; continue }
                bytes.append(c)
                if c == 10 { lineStarts.append(bytes.count) }
            }
        }
        func line(_ at: Int) -> Int {
            var lo = 0, hi = lineStarts.count
            while hi - lo > 1 { let m = (lo + hi) / 2; if lineStarts[m] <= at { lo = m } else { hi = m } }
            return lo
        }
        /// Without the line's end.
        func range(_ line: Int) -> Range<Int> {
            lineStarts[line] ..< (line + 1 < lineStarts.count ? lineStarts[line + 1] - 1 : bytes.count)
        }
    }

    private func compile(_ parts: [Part], _ variables: [String: [UInt8]]) -> (StRegex, [String])? {
        var pieces: [StRegex.Piece] = [], names: [String] = []
        for p in parts {
            switch p {
            case .text(let t): pieces.append(.text(t))
            case .regex(let r): pieces.append(.regex(r))
            case .define(let n, let r):
                names.append(n)
                pieces.append(.capture(r))
            case .use(let n):
                if let i = names.firstIndex(of: n) { pieces.append(.back(i)) } else {
                    guard let v = variables[n] else { return nil }
                    pieces.append(.text(v))
                }
            case .number(let n, let offset):
                if offset == 0, let i = names.firstIndex(of: n) { pieces.append(.back(i)); continue }
                guard let v = variables[n], let x = Int(stString(v[...])) else { return nil }
                pieces.append(.text(Array(String(x + offset).utf8)))
            }
        }
        if options.matchFullLines { pieces = [.regex([94, 32, 42])] + pieces + [.regex([32, 42, 36])] }
        return StRegex(pieces).map { ($0, names) }
    }

    private func search(_ c: [Part], _ input: Input, _ range: Range<Int>, _ variables: [String: [UInt8]])
        -> (Range<Int>, [(String, [UInt8])])? {
        guard let (r, names) = compile(c, variables) else { return nil }
        var l = input.line(range.lowerBound), from = range.lowerBound
        while l < input.lineStarts.count {
            let line = input.range(l)
            if line.lowerBound > range.upperBound || (line.lowerBound == range.upperBound && from != line.lowerBound) { return nil }
            let end = min(line.upperBound, range.upperBound)
            if from <= end, let m = r.search(input.bytes[line.lowerBound ..< end], from: from) {
                var found: [(String, [UInt8])] = []
                for (i, n) in names.enumerated() { found.append((n, Array(input.bytes[m.captures[2 * i] ..< m.captures[2 * i + 1]]))) }
                return (m.range, found)
            }
            l += 1
            if l < input.lineStarts.count { from = input.lineStarts[l] }
        }
        return nil
    }

    private func explain(_ c: Check, _ what: String, _ input: Input, _ at: Int) -> String {
        let l = input.line(min(at, input.bytes.count))
        var near = stString(input.bytes[input.range(l)])
        if near.utf8.count > 160 { near = stString(Array(near.utf8)[..<160]) + "..." }
        return "line \(c.line): \(what): \(c.source) (from output line \(l + 1): \(near))"
    }

    /// Nil if the output is as expected, or the first failure.
    func run(_ output: [UInt8]) -> String? {
        if let problem { return problem }
        if output.isEmpty && !options.allowEmpty { return "the output is empty" }
        let input = Input(output, strict: options.strictWhitespace)
        var variables: [String: [UInt8]] = [:]
        for (n, v) in options.defines { variables[n] = Array(v.utf8) }
        let implicit = options.implicitNot.compactMap { s in
            StFileCheck.parse(Array(s.utf8), 0, options).map { Check(kind: .not, line: 0, source: s, parts: $0) }
        }

        // The labels divide the output; they are found first, one after the other.
        var blocks: [(checks: Range<Int>, output: Range<Int>)] = []
        var at = 0, first = 0
        for (i, c) in checks.enumerated() where c.kind == .label {
            guard let (m, _) = search(c.parts, input, at ..< input.bytes.count, [:]) else { return explain(c, "label not found", input, at) }
            let start = input.lineStarts[input.line(m.lowerBound)]
            blocks.append((first ..< i, (blocks.last?.output.upperBound ?? 0) ..< start))
            first = i
            at = m.upperBound
            // The next block begins with the label's own line.
        }
        blocks.append((first ..< checks.count, (blocks.last?.output.upperBound ?? 0) ..< input.bytes.count))

        for b in blocks {
            if options.varScope && !b.checks.isEmpty && checks[b.checks.lowerBound].kind == .label {
                variables = variables.filter { $0.key.utf8.first == UInt8(ascii: "$") }
            }
            if let e = runBlock(b.checks, input, b.output, &variables, implicit) { return e }
        }
        return nil
    }

    private func runBlock(_ range: Range<Int>, _ input: Input, _ block: Range<Int>, _ variables: inout [String: [UInt8]],
                          _ implicit: [Check]) -> String? {
        var last = block.lowerBound, nots: [Check] = implicit
        var i = range.lowerBound
        func absent(_ r: Range<Int>) -> String? {
            for n in nots {
                if r.isEmpty { continue }
                if let (m, _) = search(n.parts, input, r, variables) { return explain(n, "found what must not be there", input, m.lowerBound) }
            }
            return nil
        }
        while i < range.upperBound {
            let c = checks[i]
            if c.kind == .not { nots.append(c); i += 1; continue }
            if c.kind == .dag {
                // A group: in any order, but not overlapping. Those before a -NOT come before
                // the ones after it.
                var taken: [Range<Int>] = [], start = last
                while i < range.upperBound && checks[i].kind == .dag {
                    var from = start
                    while true {
                        guard let (m, found) = search(checks[i].parts, input, from ..< block.upperBound, variables) else {
                            return explain(checks[i], "not found", input, start)
                        }
                        if let o = taken.first(where: { $0.overlaps(m) }) { from = o.upperBound; continue }
                        taken.append(m)
                        for (n, v) in found { variables[n] = v }
                        break
                    }
                    i += 1
                }
                let low = taken.map { $0.lowerBound }.min()!, high = taken.map { $0.upperBound }.max()!
                if let e = absent(last ..< low) { return e }
                nots = implicit
                start = high
                last = high
                continue
            }
            if c.kind == .empty {
                let l = input.line(last)
                if l + 1 >= input.lineStarts.count || !input.range(l + 1).isEmpty { return explain(c, "the next line is not empty", input, last) }
                if let e = absent(last ..< input.range(l + 1).lowerBound) { return e }
                nots = implicit
                last = input.range(l + 1).lowerBound
                i += 1
                continue
            }
            guard let (m, found) = search(c.parts, input, last ..< block.upperBound, variables) else {
                return explain(c, "not found", input, last)
            }
            let lines = input.line(m.lowerBound) - input.line(last)
            if c.kind == .next && lines != 1 {
                return explain(c, lines == 0 ? "is on the same line" : "is not on the next line", input, last)
            }
            if c.kind == .same && lines != 0 { return explain(c, "is not on the same line", input, last) }
            if let e = absent(last ..< m.lowerBound) { return e }
            nots = implicit
            for (n, v) in found { variables[n] = v }
            last = m.upperBound
            i += 1
        }
        return absent(last ..< block.upperBound)
    }
}
