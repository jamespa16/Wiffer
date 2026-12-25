enum Tok: Equatable { case num(Double), op(Character), word(Substring), paren(open: Bool), end }
struct LexErr: Error, CustomStringConvertible { var at: Int; var why: String; var description: String { "\(at): \(why)" } }
struct Lexer<S: StringProtocol> {
    var rest: S.SubSequence
    var pos = 0
    init(_ s: S) { rest = s[...] }
    mutating func next() throws(LexErr) -> Tok {
        while let c = rest.first, c == " " || c == "\t" { rest.removeFirst(); pos += 1 }
        guard let c = rest.first else { return .end }
        switch c {
        case "0"..."9":
            var v = 0.0, scale: Double? = nil
            scan: while let d = rest.first {
                switch (d.wholeNumberValue, d, scale) {
                case (let n?, _, nil): v = v * 10 + Double(n)
                case (let n?, _, let s?): v += Double(n) * s; scale = s / 10
                case (_, ".", nil): scale = 0.1
                default: break scan
                }
                rest = rest.dropFirst(); pos += 1
            }
            return .num(v)
        case "+", "-", "*", "/", "^": rest.removeFirst(); pos += 1; return .op(c)
        case "(", ")": rest.removeFirst(); pos += 1; return .paren(open: c == "(")
        case _ where c.isLetter:
            let w = rest.prefix { $0.isLetter || $0.isNumber }
            defer { rest = rest[w.endIndex...]; pos += w.count }
            return .word(Substring(w))
        default: throw LexErr(at: pos, why: "unexpected '\(c)'")
        }
    }
}
protocol Monoid { static var zero: Self { get }; static func <> (a: Self, b: Self) -> Self }
infix operator <>: AdditionPrecedence
extension Int: Monoid { static var zero: Int { 0 }; static func <> (a: Int, b: Int) -> Int { a + b } }
extension Array: Monoid { static var zero: [Element] { [] }; static func <> (a: [Element], b: [Element]) -> [Element] { a + b } }
extension Sequence where Element: Monoid { func folded() -> Element { reduce(.zero, <>) } }
struct Stats {
    private(set) var n = 0, mean = 0.0, m2 = 0.0
    var variance: Double? { n > 1 ? m2 / Double(n - 1) : nil }
    mutating func add(_ xs: Double...) { for x in xs { n += 1; let d = x - mean; mean += d / Double(n); m2 += d * (x - mean) } }
    static func + (a: Stats, b: Stats) -> Stats {
        guard a.n > 0, b.n > 0 else { return a.n > 0 ? a : b }
        let n = a.n + b.n, d = b.mean - a.mean
        return Stats(n: n, mean: a.mean + d * Double(b.n) / Double(n), m2: a.m2 + b.m2 + d * d * Double(a.n) * Double(b.n) / Double(n))
    }
}
final class Cache<Key: Hashable, Value> {
    private var store: [Key: (value: Value, used: Int)] = [:]
    private var clock = 0
    let limit: Int
    var onEvict: ((Key, Value) -> Void)?
    init(limit: Int, onEvict: ((Key, Value) -> Void)? = nil) { self.limit = max(1, limit); self.onEvict = onEvict }
    subscript(key: Key, orMake make: @autoclosure () throws -> Value) -> Value {
        get throws {
            clock &+= 1
            if let hit = store[key] { store[key]!.used = clock; return hit.value }
            let v = try make()
            if store.count >= limit, let old = store.min(by: { $0.value.used < $1.value.used }) {
                store.removeValue(forKey: old.key)
                onEvict?(old.key, old.value.value)
            }
            store[key] = (v, clock)
            return v
        }
    }
    var keysByUse: [Key] { store.sorted { $0.value.used > $1.value.used }.map(\.key) }
}
struct Grid<Cell> {
    let w: Int, h: Int
    private var cells: [Cell]
    init(_ w: Int, _ h: Int, fill: (_ x: Int, _ y: Int) -> Cell) { (self.w, self.h) = (w, h); cells = (0..<w * h).map { fill($0 % w, $0 / w) } }
    subscript(x: Int, y: Int) -> Cell { get { cells[y * w + x] } set { cells[y * w + x] = newValue } }
    func around(_ x: Int, _ y: Int) -> some Sequence<Cell> {
        (-1...1).lazy.flatMap { dy in (-1...1).map { dx in (x + dx, y + dy) } }.filter { ($0, $1) != (x, y) && (0..<self.w).contains($0) && 0..<self.h ~= $1 }.map { self[$0, $1] }
    }
}
extension Grid where Cell == Bool {
    func stepped() -> Self { Grid(w, h) { x, y in let n = around(x, y).reduce(0) { $0 + ($1 ? 1 : 0) }; return n == 3 || (self[x, y] && n == 2) } }
    var text: String { (0..<h).map { y in String((0..<w).map { x in self[x, y] ? "#" : "." as Character }) }.joined(separator: "\n") }
}
func words(_ s: String) -> [(word: String, n: Int)] {
    Dictionary(grouping: s.lowercased().split(whereSeparator: { !$0.isLetter }), by: { String($0) })
        .mapValues(\.count).filter { $0.value > 1 }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { ($0, $1) }
}
func parse(_ s: String) -> Result<Double, LexErr> {
    var lex = Lexer(s), tok = Tok.end
    func advance() throws(LexErr) { tok = try lex.next() }
    func level(_ c: Character) -> (left: Int, right: Int)? { switch c { case "+", "-": (1, 2); case "*", "/": (3, 4); case "^": (6, 5); default: nil } }
    func expr(_ low: Int) throws(LexErr) -> Double {
        var a: Double
        switch tok {
        case .num(let v): a = v; try advance()
        case .op("-"): try advance(); a = -(try expr(5))
        case .paren(open: true): try advance(); a = try expr(0); guard tok == .paren(open: false) else { throw LexErr(at: lex.pos, why: "')'") }; try advance()
        case .word("pi"): a = .pi; try advance()
        case .word(let w): throw LexErr(at: lex.pos, why: "unknown \(w)")
        default: throw LexErr(at: lex.pos, why: "value")
        }
        while case .op(let c) = tok, let (l, r) = level(c), l >= low {
            try advance()
            let b = try expr(r)
            a = switch c { case "+": a + b; case "-": a - b; case "*": a * b; case "/": a / b; default: (0..<Int(b)).reduce(1.0) { x, _ in x * a } }
        }
        return a
    }
    do throws(LexErr) { try advance(); let v = try expr(0); return tok == .end ? .success(v) : .failure(LexErr(at: lex.pos, why: "end")) } catch { return .failure(error) }
}
func demo() {
    for s in ["1 + 2 * 3", "2 ^ 3 ^ 2", "(1 + pi", "4 / (2 - 2)"] {
        switch parse(s) { case .success(let v) where v.isFinite: print("\(s) = \(v)"); case .success: print("inf"); case .failure(let e): print(e) }
    }
    var a = Stats(), b = Stats(); a.add(1, 2, 3); b.add(4, 5.5)
    print((a + b).variance.map { "\($0)" } ?? "none")
    var out: [String] = []
    let c = Cache<String, Int>(limit: 2) { k, v in out.append("\(k)=\(v)") }
    _ = [("a", 1), ("b", 2), ("a", 3), ("c", 4)].map { k, v in (try? c[k, orMake: v * 10]) ?? -1 }
    print(out.joined()); print(c.keysByUse.joined()); _ = ([[1, 2], [3]].folded(), [1, 2, 3].folded())
    var g = Grid(5, 5) { x, y in y == 2 && 1...3 ~= x }
    g = g.stepped(); g[0, 0].toggle()
    print(g.text)
    let bits = stride(from: 28, through: 0, by: -4).map { (0xDEAD_BEEF as UInt32) >> $0 & 0xF }.map { String($0, radix: 16, uppercase: true) }.joined()
    print(bits); _ = (zip(1..., "abc").map { "\($0)\($1)" }, words("the cat the dog a cat").first.map(\.word) ?? "")
    outer: for (i, row) in [[1, 2], [3, 4]].enumerated() { for v in row where v % 2 == 0 { if i > 0 { break outer }; continue outer } }
}
