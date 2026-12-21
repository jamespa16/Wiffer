// lib/wld: the linker-script subset that linker.ld and user/user.ld use
// (SELF_HOST_ROADMAP SH3):
//
//   ENTRY(sym)   OUTPUT_FORMAT(...)   OUTPUT_ARCH(...)
//   PHDRS { name PT_LOAD [FILEHDR] [PHDRS] [FLAGS(n)] ; ... }
//   SECTIONS {
//     . = expr ;                       sym = expr ;   PROVIDE(sym = expr) ;
//     .out [addr] : [ALIGN(a)] { [KEEP(] filepat(secpat ...) [)] ... sym = expr ; } [:phdr ...]
//     /DISCARD/ : { *(.eh_frame*) ... }
//   }
//
// Expressions: numbers (0x.., decimal, K/M suffix), `.`, symbols,
// + - * / % << >> & | ~, unary -, ALIGN(a), ALIGN(x, a), MAX, MIN,
// ABSOLUTE, CONSTANT(MAXPAGESIZE|COMMONPAGESIZE), SIZEOF_HEADERS. They are
// kept in postfix form (no recursion on nesting depth).
//
//   wldParseScript(bytes) throws(WLDError) -> WLDScript

enum WLDExprOp {
    case num(UInt64)
    case dot
    case symbol(String)
    case constant(String)
    case sizeofHeaders
    case binary(UInt8)       // one of + - * / % < (<<) > (>>) & |
    case negate
    case bitNot
    case call(String, Int)   // ALIGN/MAX/MIN/ABSOLUTE, argument count
}

/// A script expression in postfix order.
struct WLDExpr {
    var ops: [WLDExprOp] = []

    static func number(_ v: UInt64) -> WLDExpr { WLDExpr(ops: [.num(v)]) }
}

/// Values an expression may read.
struct WLDExprContext {
    var dot: UInt64 = 0
    var maxPageSize: UInt64 = 0x1000
    var commonPageSize: UInt64 = 0x1000
    var sizeofHeaders: UInt64 = 0
    var symbols: [String: UInt64] = [:]
}

func wldAlignUp(_ v: UInt64, _ a: UInt64) -> UInt64 {
    guard a > 1 else { return v }
    let (s, o) = v.addingReportingOverflow(a - 1)
    if o { return 0 }
    return s / a * a
}

extension WLDExpr {
    /// Evaluate (wrapping 64-bit arithmetic, as ld does).
    func evaluate(_ c: WLDExprContext) throws(WLDError) -> UInt64 {
        var st: [UInt64] = []
        for op in ops {
            switch op {
            case .num(let v): st.append(v)
            case .dot: st.append(c.dot)
            case .symbol(let s):
                guard let v = c.symbols[s] else { throw WLDError("linker script: undefined symbol \(s) in expression") }
                st.append(v)
            case .constant(let s):
                if s == "MAXPAGESIZE" { st.append(c.maxPageSize) }
                else if s == "COMMONPAGESIZE" { st.append(c.commonPageSize) }
                else { throw WLDError("linker script: unknown constant \(s)") }
            case .sizeofHeaders: st.append(c.sizeofHeaders)
            case .negate, .bitNot:
                guard let a = st.popLast() else { throw WLDError("linker script: bad expression") }
                if case .negate = op { st.append(0 &- a) } else { st.append(~a) }
            case .binary(let o):
                guard let b = st.popLast(), let a = st.popLast() else { throw WLDError("linker script: bad expression") }
                switch o {
                case 0x2b: st.append(a &+ b)
                case 0x2d: st.append(a &- b)
                case 0x2a: st.append(a &* b)
                case 0x2f:
                    guard b != 0 else { throw WLDError("linker script: division by zero") }
                    st.append(a / b)
                case 0x25:
                    guard b != 0 else { throw WLDError("linker script: division by zero") }
                    st.append(a % b)
                case 0x3c: st.append(b >= 64 ? 0 : a << b)
                case 0x3e: st.append(b >= 64 ? 0 : a >> b)
                case 0x26: st.append(a & b)
                default: st.append(a | b)
                }
            case .call(let f, let n):
                guard st.count >= n else { throw WLDError("linker script: bad expression") }
                let args = Array(st[(st.count - n)...])
                st.removeLast(n)
                switch (f, n) {
                case ("ALIGN", 1):
                    guard args[0] == 0 || args[0] & (args[0] - 1) == 0 else { throw WLDError("linker script: ALIGN(\(args[0])) is not a power of two") }
                    st.append(wldAlignUp(c.dot, args[0]))
                case ("ALIGN", 2):
                    guard args[1] == 0 || args[1] & (args[1] - 1) == 0 else { throw WLDError("linker script: ALIGN alignment is not a power of two") }
                    st.append(wldAlignUp(args[0], args[1]))
                case ("MAX", 2): st.append(max(args[0], args[1]))
                case ("MIN", 2): st.append(min(args[0], args[1]))
                case ("ABSOLUTE", 1): st.append(args[0])
                default: throw WLDError("linker script: unsupported function \(f) with \(n) arguments")
                }
            }
        }
        guard st.count == 1 else { throw WLDError("linker script: bad expression") }
        return st[0]
    }
}

struct WLDInputSpec {
    var keep: Bool
    var filePattern: String
    var sectionPatterns: [String]
}

enum WLDSectionItem {
    case input(WLDInputSpec)
    case assign(String, WLDExpr)     // "." or a symbol
}

struct WLDOutputDesc {
    var name: String
    var address: WLDExpr?
    var align: WLDExpr?
    var items: [WLDSectionItem] = []
    var phdrs: [String] = []
}

enum WLDCommand {
    case assign(String, WLDExpr, provide: Bool)   // "." or a symbol
    case output(WLDOutputDesc)
}

struct WLDPhdr {
    var name: String
    var type: UInt32
    var flags: UInt32?
}

struct WLDScript {
    var entry: String?
    var phdrs: [WLDPhdr] = []
    var commands: [WLDCommand] = []
    var hasSections = false
}

// MARK: Parser

private struct WLDScriptParser {
    let b: [UInt8]
    var i = 0
    init(_ b: [UInt8]) { self.b = b }

    func err(_ m: String) -> WLDError {
        var line = 1
        var k = 0
        while k < i && k < b.count { if b[k] == 0x0a { line += 1 }; k += 1 }
        return WLDError("linker script:\(line): \(m)")
    }

    mutating func skipSpace() throws(WLDError) {
        while i < b.count {
            let c = b[i]
            if c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0d { i += 1; continue }
            if c == 0x2f && i + 1 < b.count && b[i + 1] == 0x2a {
                i += 2
                while i + 1 < b.count && !(b[i] == 0x2a && b[i + 1] == 0x2f) { i += 1 }
                guard i + 1 < b.count else { throw err("unterminated comment") }
                i += 2
                continue
            }
            if c == 0x23 { while i < b.count && b[i] != 0x0a { i += 1 }; continue }
            break
        }
    }

    mutating func peek() throws(WLDError) -> UInt8? {
        try skipSpace()
        return i < b.count ? b[i] : nil
    }

    mutating func expect(_ c: UInt8) throws(WLDError) {
        guard try peek() == c else { throw err("expected '\(String(decoding: [c], as: UTF8.self))'") }
        i += 1
    }

    mutating func accept(_ c: UInt8) throws(WLDError) -> Bool {
        if try peek() == c { i += 1; return true }
        return false
    }

    static func isWordByte(_ c: UInt8) -> Bool {
        switch c {
        case 0x20, 0x09, 0x0a, 0x0d, 0x28, 0x29, 0x7b, 0x7d, 0x3b, 0x2c, 0x3d, 0x3a, 0x22: return false
        default: return true
        }
    }

    /// A name or pattern: anything up to whitespace or ( ) { } ; , = : "
    mutating func word() throws(WLDError) -> String {
        try skipSpace()
        if i < b.count && b[i] == 0x22 {   // "quoted"
            i += 1
            let s = i
            while i < b.count && b[i] != 0x22 { i += 1 }
            guard i < b.count else { throw err("unterminated string") }
            i += 1
            return String(decoding: b[s..<(i - 1)], as: UTF8.self)
        }
        let s = i
        while i < b.count && WLDScriptParser.isWordByte(b[i]) && i - s < WLDLimits.maxNameBytes { i += 1 }
        guard i > s else { throw err("expected a name") }
        return String(decoding: b[s..<i], as: UTF8.self)
    }

    // Expression tokens.
    static func isIdentStart(_ c: UInt8) -> Bool {
        (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a) || c == 0x5f || c == 0x2e || c == 0x24
    }
    static func isIdent(_ c: UInt8) -> Bool { isIdentStart(c) || (c >= 0x30 && c <= 0x39) }

    mutating func number() throws(WLDError) -> UInt64 {
        var v: UInt64 = 0
        var base: UInt64 = 10
        if i + 1 < b.count && b[i] == 0x30 && (b[i + 1] == 0x78 || b[i + 1] == 0x58) { base = 16; i += 2 }
        let s = i
        while i < b.count {
            let c = b[i]
            var d: UInt64
            if c >= 0x30 && c <= 0x39 { d = UInt64(c - 0x30) }
            else if base == 16 && c >= 0x61 && c <= 0x66 { d = UInt64(c - 0x61 + 10) }
            else if base == 16 && c >= 0x41 && c <= 0x46 { d = UInt64(c - 0x41 + 10) }
            else { break }
            let (m, o1) = v.multipliedReportingOverflow(by: base)
            let (a, o2) = m.addingReportingOverflow(d)
            guard !o1 && !o2 else { throw err("number too large") }
            v = a
            i += 1
            d = 0
        }
        guard i > s else { throw err("bad number") }
        if i < b.count && (b[i] == 0x4b || b[i] == 0x4d) {
            let shift: UInt64 = b[i] == 0x4b ? 10 : 20
            guard v >> (64 - shift) == 0 else { throw err("number too large") }
            v <<= shift
            i += 1
        }
        return v
    }

    /// Shunting-yard: stops before `;`, `:`, `{`, or an unmatched `)` / `,`.
    mutating func expression() throws(WLDError) -> WLDExpr {
        enum Op { case bin(UInt8, Int), neg, not, paren, fn(String) }
        var out: [WLDExprOp] = []
        var ops: [Op] = []
        var argc: [Int] = []
        var expectOperand = true
        var depth = 0
        var count = 0
        func flush(_ o: Op, _ out: inout [WLDExprOp]) {
            switch o {
            case .bin(let c, _): out.append(.binary(c))
            case .neg: out.append(.negate)
            case .not: out.append(.bitNot)
            default: break
            }
        }
        while true {
            count += 1
            guard count < 4096 else { throw err("expression too long") }
            guard let c = try peek() else { throw err("unexpected end of script in expression") }
            if expectOperand {
                if c == 0x28 { i += 1; ops.append(.paren); depth += 1; continue }
                if c == 0x2d { i += 1; ops.append(.neg); continue }
                if c == 0x7e { i += 1; ops.append(.not); continue }
                if c == 0x2b { i += 1; continue }
                if c >= 0x30 && c <= 0x39 { out.append(.num(try number())); expectOperand = false; continue }
                guard WLDScriptParser.isIdentStart(c) else { throw err("expected an operand") }
                let s = i
                while i < b.count && WLDScriptParser.isIdent(b[i]) && i - s < 256 { i += 1 }
                let id = String(decoding: b[s..<i], as: UTF8.self)
                if id == "." { out.append(.dot); expectOperand = false; continue }
                if id == "SIZEOF_HEADERS" { out.append(.sizeofHeaders); expectOperand = false; continue }
                if id == "CONSTANT" {
                    try expect(0x28)
                    let name = try word()
                    try expect(0x29)
                    out.append(.constant(name))
                    expectOperand = false
                    continue
                }
                if try peek() == 0x28 {
                    i += 1
                    ops.append(.fn(id))
                    ops.append(.paren)
                    depth += 1
                    argc.append(1)
                    if try peek() == 0x29 { argc[argc.count - 1] = 0 }
                    continue
                }
                out.append(.symbol(id))
                expectOperand = false
                continue
            }
            // An operator, `)`, `,` or the end.
            var op: UInt8 = 0
            var prec = 0
            switch c {
            case 0x2a, 0x2f, 0x25: op = c; prec = 5
            case 0x2b, 0x2d: op = c; prec = 4
            case 0x3c, 0x3e:
                guard i + 1 < b.count, b[i + 1] == c else { throw err("unsupported operator") }
                op = c; prec = 3
            case 0x26: op = c; prec = 2
            case 0x7c: op = c; prec = 1
            default: break
            }
            if prec > 0 {
                i += (op == 0x3c || op == 0x3e) ? 2 : 1
                while let top = ops.last {
                    var p = 0
                    switch top {
                    case .bin(_, let q): p = q
                    case .neg, .not: p = 6
                    default: p = 0
                    }
                    if p >= prec { flush(top, &out); ops.removeLast() } else { break }
                }
                ops.append(.bin(op, prec))
                expectOperand = true
                continue
            }
            if (c == 0x29 || c == 0x2c) && depth > 0 {
                i += 1
                while let top = ops.last {
                    if case .paren = top { break }
                    flush(top, &out); ops.removeLast()
                }
                if c == 0x2c {
                    guard case .fn = ops.count >= 2 ? ops[ops.count - 2] : .paren, !argc.isEmpty
                    else { throw err("unexpected ','") }
                    argc[argc.count - 1] += 1
                    expectOperand = true
                    continue
                }
                ops.removeLast() // the paren
                depth -= 1
                if let top = ops.last, case .fn(let name) = top {
                    ops.removeLast()
                    out.append(.call(name, argc.removeLast()))
                }
                continue
            }
            break
        }
        guard depth == 0 else { throw err("unbalanced parentheses") }
        while let top = ops.popLast() { flush(top, &out) }
        // Validate the stack shape so evaluation cannot underflow.
        var h = 0
        for o in out {
            switch o {
            case .num, .dot, .symbol, .constant, .sizeofHeaders: h += 1
            case .negate, .bitNot: guard h >= 1 else { throw err("bad expression") }
            case .binary: guard h >= 2 else { throw err("bad expression") }; h -= 1
            case .call(_, let n): guard h >= n else { throw err("bad expression") }; h = h - n + 1
            }
        }
        guard h == 1 else { throw err("bad expression") }
        return WLDExpr(ops: out)
    }

    mutating func parenArgs() throws(WLDError) -> [String] {
        try expect(0x28)
        var out: [String] = []
        while try peek() != 0x29 {
            out.append(try word())
            _ = try accept(0x2c)
            guard out.count < 64 else { throw err("too many arguments") }
        }
        i += 1
        return out
    }

    mutating func phdrs(_ s: inout WLDScript) throws(WLDError) {
        try expect(0x7b)
        while try peek() != 0x7d {
            let name = try word()
            let t = try word()
            var type: UInt32
            switch t {
            case "PT_NULL": type = 0
            case "PT_LOAD": type = 1
            case "PT_DYNAMIC": type = 2
            case "PT_INTERP": type = 3
            case "PT_NOTE": type = 4
            case "PT_PHDR": type = 6
            case "PT_TLS": type = 7
            case "PT_GNU_STACK": type = WLDELF.ptGNUStack
            default: throw err("unsupported program header type \(t)")
            }
            var flags: UInt32? = nil
            while try peek() != 0x3b {
                let k = try word()
                if k == "FLAGS" {
                    try expect(0x28)
                    let e = try expression()
                    try expect(0x29)
                    flags = UInt32(truncatingIfNeeded: try e.evaluate(WLDExprContext()))
                } else if k == "FILEHDR" || k == "PHDRS" {
                    throw err("\(k) in PHDRS is not supported")
                } else {
                    throw err("unexpected \(k) in PHDRS")
                }
            }
            i += 1
            guard s.phdrs.count < 64 else { throw err("too many program headers") }
            s.phdrs.append(WLDPhdr(name: name, type: type, flags: flags))
        }
        i += 1
    }

    mutating func inputSpec(keep: Bool, file: String) throws(WLDError) -> WLDInputSpec {
        try expect(0x28)
        var pats: [String] = []
        while try peek() != 0x29 {
            let p = try word()
            if p == "SORT" || p == "SORT_BY_NAME" || p == "SORT_BY_ALIGNMENT" || p == "EXCLUDE_FILE" || p == "SORT_BY_INIT_PRIORITY" {
                throw err("\(p) is not supported")
            }
            pats.append(p)
            guard pats.count < 256 else { throw err("too many section patterns") }
        }
        i += 1
        return WLDInputSpec(keep: keep, filePattern: file, sectionPatterns: pats)
    }

    mutating func outputSection(name: String) throws(WLDError) -> WLDOutputDesc {
        var d = WLDOutputDesc(name: name)
        if try peek() != 0x3a { d.address = try expression() }
        try expect(0x3a)
        if try peek() != 0x7b {
            let k = try word()
            guard k == "ALIGN" else { throw err("unsupported output section attribute \(k)") }
            try expect(0x28)
            d.align = try expression()
            try expect(0x29)
        }
        try expect(0x7b)
        while try peek() != 0x7d {
            let w = try word()
            if try peek() == 0x3d {
                i += 1
                let e = try expression()
                try expect(0x3b)
                d.items.append(.assign(w, e))
            } else if w == "KEEP" {
                try expect(0x28)
                let f = try word()
                let spec = try inputSpec(keep: true, file: f)
                try expect(0x29)
                d.items.append(.input(spec))
            } else if try peek() == 0x28 {
                d.items.append(.input(try inputSpec(keep: false, file: w)))
            } else {
                // A bare file pattern: every section of the file.
                d.items.append(.input(WLDInputSpec(keep: false, filePattern: w, sectionPatterns: ["*"])))
            }
            guard d.items.count < 1024 else { throw err("too many items in \(name)") }
        }
        i += 1
        while try peek() == 0x3a {
            i += 1
            d.phdrs.append(try word())
            guard d.phdrs.count < 16 else { throw err("too many program headers for \(name)") }
        }
        if try peek() == 0x3d { throw err("output section fill is not supported") }
        _ = try accept(0x3b)
        return d
    }

    mutating func sections(_ s: inout WLDScript) throws(WLDError) {
        s.hasSections = true
        try expect(0x7b)
        while try peek() != 0x7d {
            let w = try word()
            if w == "PROVIDE" || w == "PROVIDE_HIDDEN" || w == "HIDDEN" {
                try expect(0x28)
                let sym = try word()
                try expect(0x3d)
                let e = try expression()
                try expect(0x29)
                try expect(0x3b)
                s.commands.append(.assign(sym, e, provide: w != "HIDDEN"))
            } else if try peek() == 0x3d {
                i += 1
                let e = try expression()
                try expect(0x3b)
                s.commands.append(.assign(w, e, provide: false))
            } else {
                s.commands.append(.output(try outputSection(name: w)))
            }
            guard s.commands.count < 4096 else { throw err("too many SECTIONS commands") }
        }
        i += 1
    }

    mutating func script() throws(WLDError) -> WLDScript {
        var s = WLDScript()
        while try peek() != nil {
            if try accept(0x3b) { continue }
            let w = try word()
            switch w {
            case "ENTRY":
                let a = try parenArgs()
                guard a.count == 1 else { throw err("ENTRY takes one symbol") }
                s.entry = a[0]
            case "OUTPUT_FORMAT", "OUTPUT_ARCH", "TARGET":
                _ = try parenArgs()
            case "PHDRS": try phdrs(&s)
            case "SECTIONS": try sections(&s)
            default:
                if try peek() == 0x3d {
                    i += 1
                    let e = try expression()
                    try expect(0x3b)
                    s.commands.append(.assign(w, e, provide: false))
                } else {
                    throw err("unsupported command \(w)")
                }
            }
        }
        return s
    }
}

func wldParseScript(_ bytes: [UInt8]) throws(WLDError) -> WLDScript {
    guard bytes.count <= WLDLimits.maxScriptBytes else { throw WLDError("linker script too large") }
    var p = WLDScriptParser(bytes)
    return try p.script()
}

/// Glob match with `*`, `?` and `[...]` (iterative, no recursion).
func wldGlob(_ pattern: String, _ text: String) -> Bool {
    let p = Array(pattern.utf8), t = Array(text.utf8)
    var pi = 0, ti = 0
    var starP = -1, starT = 0
    while ti < t.count {
        if pi < p.count {
            let c = p[pi]
            if c == 0x2a { starP = pi; starT = ti; pi += 1; continue }
            if c == 0x3f { pi += 1; ti += 1; continue }
            if c == 0x5b {
                var j = pi + 1
                var neg = false
                if j < p.count && (p[j] == 0x21 || p[j] == 0x5e) { neg = true; j += 1 }
                var matched = false
                var first = true
                while j < p.count && (first || p[j] != 0x5d) {
                    first = false
                    if j + 2 < p.count && p[j + 1] == 0x2d && p[j + 2] != 0x5d {
                        if t[ti] >= p[j] && t[ti] <= p[j + 2] { matched = true }
                        j += 3
                    } else {
                        if t[ti] == p[j] { matched = true }
                        j += 1
                    }
                }
                if j < p.count && matched != neg { pi = j + 1; ti += 1; continue }
            } else if c == t[ti] { pi += 1; ti += 1; continue }
        }
        if starP >= 0 { starT += 1; ti = starT; pi = starP + 1; continue }
        return false
    }
    while pi < p.count && p[pi] == 0x2a { pi += 1 }
    return pi == p.count
}
