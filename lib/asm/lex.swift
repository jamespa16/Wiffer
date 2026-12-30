// lib/asm: tokens for the AT&T reader (SELF_HOST_ROADMAP.md SH2).
//
// One statement at a time: comments are already gone (asmStripComments) and
// statements are already split at `;`. Hostile input: never traps, every
// token is bounded by the statement's length.

/// An assembler diagnostic: the source line (1-based, 0 when unknown) and a
/// message.
struct AsmError: Error {
    var line: Int
    var message: String
    init(_ message: String, line: Int = 0) { self.message = message; self.line = line }
}

enum AsmTokKind: Equatable {
    case ident      // foo, .text, isr_stub_0
    case number     // 42, 0x2a, 'a' (value in num)
    case numRef     // 1f / 1b (num = label number, text = "f" or "b")
    case string     // "..." with escapes decoded (bytes in text)
    case reg        // %rax (text = "rax", lowercased)
    case punct      // operators and punctuation (text = the operator)
}

struct AsmTok {
    var kind: AsmTokKind
    var text: [UInt8]
    var num: Int64 = 0

    func isPunct(_ s: String) -> Bool { kind == .punct && asmBytesEqual(text, s) }
    var string: String { asmString(text) }
}

func asmBytesEqual(_ a: [UInt8], _ s: String) -> Bool {
    var i = 0
    for c in s.utf8 {
        if i >= a.count || a[i] != c { return false }
        i += 1
    }
    return i == a.count
}

func asmString(_ b: [UInt8]) -> String {
    var s = ""
    for c in b { s.unicodeScalars.append(Unicode.Scalar(c)) }
    return s
}

@inline(__always) func asmIsIdentStart(_ c: UInt8) -> Bool {
    (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a) || c == 0x5f || c == 0x2e
}
@inline(__always) func asmIsDigit(_ c: UInt8) -> Bool { c >= 0x30 && c <= 0x39 }
@inline(__always) func asmIsIdentChar(_ c: UInt8) -> Bool {
    asmIsIdentStart(c) || asmIsDigit(c) || c == 0x24
}
@inline(__always) func asmIsSpace(_ c: UInt8) -> Bool { c == 0x20 || c == 0x09 || c == 0x0d || c == 0x0b || c == 0x0c }

func asmHexVal(_ c: UInt8) -> Int64? {
    switch c {
    case 0x30...0x39: return Int64(c - 0x30)
    case 0x61...0x66: return Int64(c - 0x61 + 10)
    case 0x41...0x46: return Int64(c - 0x41 + 10)
    default: return nil
    }
}

/// Maximum tokens in one statement (statements are also length-limited).
let asmMaxTokens = 4096

/// Tokenize one statement. Errors (bad characters, unterminated strings)
/// are reported, never trapped on.
func asmTokenize(_ s: [UInt8], line: Int) throws(AsmError) -> [AsmTok] {
    var out: [AsmTok] = []
    var i = 0
    let n = s.count
    while i < n {
        if out.count >= asmMaxTokens { throw AsmError("statement too long", line: line) }
        let c = s[i]
        if asmIsSpace(c) { i += 1; continue }
        if asmIsIdentStart(c) {
            let st = i
            while i < n && asmIsIdentChar(s[i]) { i += 1 }
            out.append(AsmTok(kind: .ident, text: Array(s[st..<i])))
            continue
        }
        if asmIsDigit(c) {
            // Numeric label reference: digits then f/b not followed by an identifier char.
            var j = i
            while j < n && asmIsDigit(s[j]) { j += 1 }
            if j < n && (s[j] == 0x66 || s[j] == 0x62) && (j + 1 >= n || !asmIsIdentChar(s[j + 1]))
                && !(s[i] == 0x30 && j == i + 1 && s[j] == 0x62 && j + 1 < n && (s[j + 1] == 0x30 || s[j + 1] == 0x31)) {
                var v: Int64 = 0
                for k in i..<j { v = v &* 10 &+ Int64(s[k] - 0x30); if v > 1_000_000_000 { throw AsmError("label number too large", line: line) } }
                out.append(AsmTok(kind: .numRef, text: [s[j]], num: v))
                i = j + 1
                continue
            }
            var v: Int64 = 0
            if c == 0x30 && i + 1 < n && (s[i + 1] == 0x78 || s[i + 1] == 0x58) {
                i += 2
                var any = false
                while i < n, let h = asmHexVal(s[i]) { v = v &* 16 &+ h; i += 1; any = true }
                if !any { throw AsmError("bad hex number", line: line) }
            } else if c == 0x30 && i + 1 < n && (s[i + 1] == 0x62 || s[i + 1] == 0x42) {
                i += 2
                var any = false
                while i < n && (s[i] == 0x30 || s[i] == 0x31) { v = v &* 2 &+ Int64(s[i] - 0x30); i += 1; any = true }
                if !any { throw AsmError("bad binary number", line: line) }
            } else if c == 0x30 {
                while i < n && s[i] >= 0x30 && s[i] <= 0x37 { v = v &* 8 &+ Int64(s[i] - 0x30); i += 1 }
            } else {
                while i < n && asmIsDigit(s[i]) { v = v &* 10 &+ Int64(s[i] - 0x30); i += 1 }
            }
            if i < n && asmIsIdentChar(s[i]) { throw AsmError("bad number", line: line) }
            out.append(AsmTok(kind: .number, text: [], num: v))
            continue
        }
        if c == 0x22 { // "string"
            i += 1
            var b: [UInt8] = []
            var closed = false
            while i < n {
                let d = s[i]
                if d == 0x22 { closed = true; i += 1; break }
                if d == 0x5c && i + 1 < n {
                    i += 1
                    let e = s[i]
                    switch e {
                    case 0x6e: b.append(10); i += 1
                    case 0x74: b.append(9); i += 1
                    case 0x72: b.append(13); i += 1
                    case 0x62: b.append(8); i += 1
                    case 0x66: b.append(12); i += 1
                    case 0x78, 0x58:
                        i += 1
                        var v = 0
                        var k = 0
                        while i < n, k < 2, let h = asmHexVal(s[i]) { v = v * 16 + Int(h); i += 1; k += 1 }
                        b.append(UInt8(truncatingIfNeeded: v))
                    case 0x30...0x37:
                        var v = 0
                        var k = 0
                        while i < n && k < 3 && s[i] >= 0x30 && s[i] <= 0x37 { v = v * 8 + Int(s[i] - 0x30); i += 1; k += 1 }
                        b.append(UInt8(truncatingIfNeeded: v))
                    default: b.append(e); i += 1
                    }
                    continue
                }
                b.append(d); i += 1
            }
            if !closed { throw AsmError("unterminated string", line: line) }
            out.append(AsmTok(kind: .string, text: b))
            continue
        }
        if c == 0x27 { // 'c' character constant ('c or 'c')
            if i + 1 < n {
                var v = Int64(s[i + 1])
                var adv = 2
                if s[i + 1] == 0x5c && i + 2 < n {
                    switch s[i + 2] {
                    case 0x6e: v = 10
                    case 0x74: v = 9
                    case 0x30: v = 0
                    default: v = Int64(s[i + 2])
                    }
                    adv = 3
                }
                i += adv
                if i < n && s[i] == 0x27 { i += 1 }
                out.append(AsmTok(kind: .number, text: [], num: v))
                continue
            }
            throw AsmError("bad character constant", line: line)
        }
        if c == 0x25 { // %reg, or the % operator
            if i + 1 < n && asmIsIdentStart(s[i + 1]) {
                let st = i + 1
                i += 1
                while i < n && asmIsIdentChar(s[i]) { i += 1 }
                var name = Array(s[st..<i])
                for k in 0..<name.count where name[k] >= 0x41 && name[k] <= 0x5a { name[k] += 0x20 }
                out.append(AsmTok(kind: .reg, text: name))
                continue
            }
            out.append(AsmTok(kind: .punct, text: [c])); i += 1
            continue
        }
        // Two-character operators.
        if i + 1 < n {
            let d = s[i + 1]
            let two: Bool =
                (c == 0x3c && (d == 0x3c || d == 0x3d || d == 0x3e)) ||  // << <= <>
                (c == 0x3e && (d == 0x3e || d == 0x3d)) ||               // >> >=
                (c == 0x3d && d == 0x3d) || (c == 0x21 && d == 0x3d) ||  // == !=
                (c == 0x26 && d == 0x26) || (c == 0x7c && d == 0x7c)     // && ||
            if two { out.append(AsmTok(kind: .punct, text: [c, d])); i += 2; continue }
        }
        switch c {
        case 0x28, 0x29, 0x2c, 0x3a, 0x24, 0x2a, 0x2b, 0x2d, 0x2f, 0x7e, 0x21, 0x26, 0x7c, 0x5e,
             0x3c, 0x3e, 0x3d, 0x40, 0x5c:
            out.append(AsmTok(kind: .punct, text: [c])); i += 1
        default:
            throw AsmError("unexpected character 0x\(asmHex2(c))", line: line)
        }
    }
    return out
}

func asmHex2(_ c: UInt8) -> String {
    let d: [Character] = ["0","1","2","3","4","5","6","7","8","9","a","b","c","d","e","f"]
    var s = ""
    s.append(d[Int(c >> 4)]); s.append(d[Int(c & 15)])
    return s
}

/// Replace comments with spaces (newlines kept so line numbers stay right):
/// `/* ... */`, `// ...`, and `# ...` (the GNU as x86 comment character; a
/// C preprocessor line such as `#include` is an error instead, since there
/// is no preprocessor). Strings are left alone.
func asmStripComments(_ src: [UInt8]) throws(AsmError) -> [UInt8] {
    var out = src
    var i = 0
    let n = src.count
    var line = 1
    var atLineStart = true
    while i < n {
        let c = src[i]
        if c == 0x0a { line += 1; atLineStart = true; i += 1; continue }
        if c == 0x22 { // skip a string
            atLineStart = false
            i += 1
            while i < n && src[i] != 0x22 && src[i] != 0x0a {
                if src[i] == 0x5c && i + 1 < n && src[i + 1] != 0x0a { i += 1 }
                i += 1
            }
            if i < n && src[i] == 0x22 { i += 1 }
            continue
        }
        if c == 0x2f && i + 1 < n && src[i + 1] == 0x2a {
            out[i] = 0x20; out[i + 1] = 0x20
            i += 2
            var closed = false
            while i < n {
                if src[i] == 0x2a && i + 1 < n && src[i + 1] == 0x2f { out[i] = 0x20; out[i + 1] = 0x20; i += 2; closed = true; break }
                if src[i] == 0x0a { line += 1 } else { out[i] = 0x20 }
                i += 1
            }
            if !closed { throw AsmError("unterminated /* comment", line: line) }
            continue
        }
        if (c == 0x2f && i + 1 < n && src[i + 1] == 0x2f) || c == 0x23 {
            if c == 0x23 && atLineStart {
                // A C preprocessor directive? (#include, #define, #if...)
                var j = i + 1
                while j < n && asmIsSpace(src[j]) { j += 1 }
                let st = j
                while j < n && asmIsIdentChar(src[j]) { j += 1 }
                let w = asmString(Array(src[st..<j]))
                switch w {
                case "include", "define", "undef", "if", "ifdef", "ifndef", "elif", "else", "endif",
                     "error", "pragma", "line":
                    throw AsmError("C preprocessor directive #\(w) is not supported", line: line)
                default: break
                }
            }
            while i < n && src[i] != 0x0a { out[i] = 0x20; i += 1 }
            continue
        }
        if !asmIsSpace(c) { atLineStart = false }
        i += 1
    }
    return out
}

/// One logical statement of source: its bytes and line number.
struct AsmLine {
    var text: [UInt8]
    var line: Int
}

/// Split comment-free text into statements at newlines and `;` (outside
/// strings). Empty statements are dropped.
func asmSplitStatements(_ src: [UInt8], firstLine: Int, into out: inout [AsmLine]) {
    var line = firstLine
    var cur: [UInt8] = []
    var inString = false
    var i = 0
    func flush(_ cur: inout [UInt8], _ line: Int, _ out: inout [AsmLine]) {
        var blank = true
        for c in cur where !asmIsSpace(c) { blank = false; break }
        if !blank { out.append(AsmLine(text: cur, line: line)) }
        cur.removeAll(keepingCapacity: true)
    }
    while i < src.count {
        let c = src[i]
        if c == 0x0a {
            flush(&cur, line, &out); line += 1; inString = false; i += 1; continue
        }
        if inString {
            cur.append(c)
            if c == 0x5c && i + 1 < src.count && src[i + 1] != 0x0a { cur.append(src[i + 1]); i += 2; continue }
            if c == 0x22 { inString = false }
            i += 1
            continue
        }
        if c == 0x22 { inString = true; cur.append(c); i += 1; continue }
        if c == 0x3b { flush(&cur, line, &out); i += 1; continue }
        cur.append(c)
        i += 1
    }
    flush(&cur, line, &out)
}
