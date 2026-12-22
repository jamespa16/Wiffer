// Swift's name mangling: the buffer, identifiers, substitutions and operators.
//
// Ported from Swift's lib/Basic/Mangler.cpp and lib/Demangling/ManglingUtils (Apache
// License 2.0 with Runtime Library Exception; swift.org). What is mangled is in
// sgn_mangle_decls.swift (declarations and their types) and sgn_mangle_sil.swift (SIL's
// types, for thunks). docs/ABI/Mangling.rst describes the format.
//
// Symbols of Embedded Swift start with `$e`.

/// What a substitution (`AA`, `AB`, ...) stands for.
enum SgnMangleKey: Hashable {
    case decl(Int32)
    case type(Int32)
    /// A type of SIL, by the identity of its node.
    case sil(Int)
    case text([UInt8])
}

struct SgnMangler {
    private struct Word { var start: Int; var length: Int }
    private struct Replacement { var position: Int; var word: Int }

    private(set) var buffer: [UInt8] = []
    private var substitutions: [SgnMangleKey: Int] = [:]
    private var nextSubstitution = 0
    private var words: [Word] = []
    static let maxWords = 26

    // The last substitution written, which another one may be merged with.
    private var lastPosition = 0, lastSize = 0, lastCount = 0
    private var lastIsStandard = false

    /// Where declarations are looked up.
    unowned(unsafe) let names: SgnNames
    /// Which of `Copyable` (1) and `Escapable` (2) may be mangled as missing.
    var inverses: UInt8 = 255

    init(_ names: SgnNames, prefix: StaticString = "$e") {
        self.names = names
        prefix.withUTF8Buffer { buffer.append(contentsOf: $0) }
    }

    var text: String { String(decoding: buffer, as: UTF8.self) }

    // MARK: Operators

    mutating func op(_ s: StaticString) { s.withUTF8Buffer { buffer.append(contentsOf: $0) } }
    mutating func op(_ s: StaticString, _ letters: [UInt8]) { op(s); buffer.append(contentsOf: letters) }
    mutating func op(_ s: StaticString, index: Int) { op(s); self.index(index) }
    mutating func number(_ n: Int) { buffer.append(contentsOf: String(n).utf8) }
    /// `_` is 0, `0_` is 1, and so on.
    mutating func index(_ n: Int) {
        if n != 0 { number(n - 1) }
        buffer.append(UInt8(ascii: "_"))
    }
    mutating func separator(_ isFirst: inout Bool) {
        if isFirst { op("_"); isFirst = false }
    }

    // MARK: Substitutions

    mutating func substitute(_ key: SgnMangleKey) -> Bool {
        guard let index = substitutions[key] else { return false }
        write(substitution: index)
        return true
    }
    mutating func add(_ key: SgnMangleKey) {
        substitutions[key] = nextSubstitution
        nextSubstitution += 1
    }
    private mutating func write(substitution index: Int) {
        if index >= 26 { op("A", index: index - 26); return }
        let letter = UInt8(ascii: "A") + UInt8(index)
        if !merge([letter], standard: false) { op("A", [letter]) }
    }
    /// A type of the standard library with a letter of its own.
    mutating func standard(_ letters: [UInt8]) {
        if !merge(letters, standard: true) { op("S", letters) }
    }

    /// `AB` after `AA` becomes `AaB`, `Si` after `Si` becomes `S2i`.
    private mutating func merge(_ letters: [UInt8], standard: Bool) -> Bool {
        if lastCount > 0, lastCount < 2048, buffer.count == lastPosition + lastSize, lastIsStandard == standard {
            var last = Array(buffer[lastPosition...])
            while let c = last.first, SgnMangler.isDigit(c) { last.removeFirst() }
            if last != letters, !standard {
                lastPosition = buffer.count
                lastCount = 1
                buffer.removeLast()
                buffer.append(last[last.count - 1] + 32)
                buffer.append(contentsOf: letters)
                lastSize = 1
                return true
            }
            if last == letters {
                lastCount += 1
                buffer.removeSubrange(lastPosition...)
                number(lastCount)
                buffer.append(contentsOf: letters)
                lastSize = buffer.count - lastPosition
                return true
            }
        }
        lastPosition = buffer.count + 1
        lastSize = letters.count
        lastCount = 1
        lastIsStandard = standard
        return false
    }

    // MARK: Identifiers

    private static func isDigit(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }
    private static func isUpper(_ c: UInt8) -> Bool { c >= 65 && c <= 90 }
    private static func isSymbol(_ c: UInt8, first: Bool = false) -> Bool {
        isUpper(c) || c >= 97 && c <= 122 || c == UInt8(ascii: "_") || c == UInt8(ascii: "$") || !first && isDigit(c)
    }

    mutating func identifier(_ s: String) { identifier(Array(s.utf8)) }

    mutating func identifier(_ s: [UInt8]) {
        if substitute(.text(s)) { return }
        add(.text(s))
        if s.isEmpty { op("0"); return }
        if !SgnMangler.isSymbol(s[0], first: true) || s.contains(where: { !SgnMangler.isSymbol($0) }) {
            let code = sgnPunycode(s)
            op("00")
            number(code.count)
            if let c = code.first, SgnMangler.isDigit(c) || c == UInt8(ascii: "_") { op("_") }
            buffer.append(contentsOf: code)
            return
        }
        let known = words.count
        var found: [Replacement] = []
        var start = -1
        for at in 0...s.count {
            let c = at < s.count ? s[at] : 0
            if start >= 0, c == UInt8(ascii: "_") || c == 0 || !SgnMangler.isUpper(s[at - 1]) && SgnMangler.isUpper(c) {
                let length = at - start
                var index = -1
                for i in 0..<words.count where words[i].length == length && index < 0 {
                    let w = words[i]
                    let isSame = i < known ? buffer[w.start..<w.start + length] == s[start..<at] : s[w.start..<w.start + length] == s[start..<at]
                    if isSame { index = i }
                }
                if index >= 0 { found.append(Replacement(position: start, word: index)) }
                else if length >= 2, words.count < SgnMangler.maxWords { words.append(Word(start: start, length: length)) }
                start = -1
            }
            if start < 0, c != 0, c != UInt8(ascii: "_"), !SgnMangler.isDigit(c) { start = at }
        }
        if !found.isEmpty { op("0") }
        var settled = known, at = 0
        for i in 0...found.count {
            let next = i < found.count ? found[i].position : s.count
            if at < next {
                number(next - at)
                var isFirst = true
                while at < next {
                    if settled < words.count, words[settled].start == at { words[settled].start = buffer.count; settled += 1 }
                    buffer.append(isFirst && SgnMangler.isDigit(s[at]) ? UInt8(ascii: "X") : s[at])
                    at += 1
                    isFirst = false
                }
            }
            if i < found.count {
                at += words[found[i].word].length
                if i < found.count - 1 { buffer.append(UInt8(ascii: "a") + UInt8(found[i].word)) }
                else {
                    buffer.append(UInt8(ascii: "A") + UInt8(found[i].word))
                    if at == s.count { op("0") }
                }
            }
        }
    }

    /// An operator's name in letters: `==` is `ee`.
    static func operatorName(_ s: String) -> [UInt8]? {
        var out: [UInt8] = []
        for c in s.utf8 {
            switch c {
            case UInt8(ascii: "&"): out.append(UInt8(ascii: "a"))
            case UInt8(ascii: "@"): out.append(UInt8(ascii: "c"))
            case UInt8(ascii: "/"): out.append(UInt8(ascii: "d"))
            case UInt8(ascii: "="): out.append(UInt8(ascii: "e"))
            case UInt8(ascii: ">"): out.append(UInt8(ascii: "g"))
            case UInt8(ascii: "<"): out.append(UInt8(ascii: "l"))
            case UInt8(ascii: "*"): out.append(UInt8(ascii: "m"))
            case UInt8(ascii: "!"): out.append(UInt8(ascii: "n"))
            case UInt8(ascii: "|"): out.append(UInt8(ascii: "o"))
            case UInt8(ascii: "+"): out.append(UInt8(ascii: "p"))
            case UInt8(ascii: "?"): out.append(UInt8(ascii: "q"))
            case UInt8(ascii: "%"): out.append(UInt8(ascii: "r"))
            case UInt8(ascii: "-"): out.append(UInt8(ascii: "s"))
            case UInt8(ascii: "~"): out.append(UInt8(ascii: "t"))
            case UInt8(ascii: "^"): out.append(UInt8(ascii: "x"))
            case UInt8(ascii: "."): out.append(UInt8(ascii: "z"))
            default:
                if c < 128 { return nil }
                out.append(c)
            }
        }
        return out
    }
}

/// Swift's variant of Punycode (RFC 3492): the delimiter is `_`, digits are `a`-`z` and
/// `A`-`J`, and ASCII that may not be in a symbol counts as non-ASCII, moved to U+D800.
func sgnPunycode(_ utf8: [UInt8]) -> [UInt8] {
    var input: [UInt32] = []
    for scalar in String(decoding: utf8, as: UTF8.self).unicodeScalars {
        let v = scalar.value
        let isSymbol = v >= 48 && v <= 57 || v >= 65 && v <= 90 || v >= 97 && v <= 122 || v == 95 || v == 36
        input.append(v < 128 && !isSymbol ? v + 0xD800 : v)
    }
    var out: [UInt8] = []
    for v in input where v < 128 { out.append(UInt8(v)) }
    let basic = out.count
    var handled = basic
    if basic > 0 { out.append(UInt8(ascii: "_")) }
    func digit(_ d: Int) -> UInt8 { d < 26 ? UInt8(97 + d) : UInt8(65 + d - 26) }
    func adapt(_ delta: Int, _ count: Int, _ first: Bool) -> Int {
        var delta = first ? delta / 700 : delta / 2, k = 0
        delta += delta / count
        while delta > (36 - 1) * 26 / 2 { delta /= 36 - 1; k += 36 }
        return k + (36 - 1 + 1) * delta / (delta + 38)
    }
    var n = UInt32(128), delta = 0, bias = 72
    while handled < input.count {
        var m = UInt32.max
        for v in input where v >= n && v < m { m = v }
        delta += Int(m - n) * (handled + 1)
        n = m
        for v in input {
            if v < n { delta += 1 }
            if v == n {
                var q = delta, k = 36
                while true {
                    let t = k <= bias ? 1 : k >= bias + 26 ? 26 : k - bias
                    if q < t { break }
                    out.append(digit(t + (q - t) % (36 - t)))
                    q = (q - t) / (36 - t)
                    k += 36
                }
                out.append(digit(q))
                bias = adapt(delta, handled + 1, handled == basic)
                delta = 0
                handled += 1
            }
        }
        delta += 1
        n += 1
    }
    return out
}

/// MD5 (RFC 1321), which file-private names are told apart by.
func sgnMD5(_ message: [UInt8]) -> [UInt8] {
    let shifts: [UInt32] = [7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21]
    // floor(2^32 * abs(sin(i + 1)))
    let k: [UInt32] = [
        0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
        0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, 0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
        0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
        0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
        0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c, 0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
        0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
        0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
        0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, 0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391]
    var data = message
    data.append(0x80)
    while data.count % 64 != 56 { data.append(0) }
    let bits = UInt64(message.count) * 8
    for i in 0..<8 { data.append(UInt8(truncatingIfNeeded: bits >> UInt64(8 * i))) }
    var state: [UInt32] = [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476]
    var words = [UInt32](repeating: 0, count: 16)
    for block in stride(from: 0, to: data.count, by: 64) {
        for i in 0..<16 {
            let at = block + i * 4
            words[i] = UInt32(data[at]) | UInt32(data[at + 1]) << 8 | UInt32(data[at + 2]) << 16 | UInt32(data[at + 3]) << 24
        }
        var (a, b, c, d) = (state[0], state[1], state[2], state[3])
        for i in 0..<64 {
            let f: UInt32, g: Int
            switch i / 16 {
            case 0: f = b & c | ~b & d; g = i
            case 1: f = d & b | ~d & c; g = (5 * i + 1) % 16
            case 2: f = b ^ c ^ d; g = (3 * i + 5) % 16
            default: f = c ^ (b | ~d); g = 7 * i % 16
            }
            let sum = a &+ f &+ k[i] &+ words[g], s = shifts[i / 16 * 4 + i % 4]
            (a, d, c, b) = (d, c, b, b &+ (sum << s | sum >> (32 - s)))
        }
        state[0] = state[0] &+ a; state[1] = state[1] &+ b; state[2] = state[2] &+ c; state[3] = state[3] &+ d
    }
    var out: [UInt8] = []
    for v in state { for i in 0..<4 { out.append(UInt8(truncatingIfNeeded: v >> UInt32(8 * i))) } }
    return out
}
