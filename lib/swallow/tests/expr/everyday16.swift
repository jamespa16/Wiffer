struct Matrix<T: Numeric>: Equatable { private(set) var rows: Int, cols: Int; var grid: [T]
  init(_ r: Int, _ c: Int, repeating v: T = 0) { rows = r; cols = c; grid = Array(repeating: v, count: r * c) }
  init?(_ lists: [[T]]) { guard let first = lists.first, lists.allSatisfy({ $0.count == first.count }) else { return nil }; self.init(lists.count, first.count); grid = lists.flatMap { $0 } }
  subscript(r: Int, c: Int) -> T { get { grid[r * cols + c] } set { grid[r * cols + c] = newValue } }
  subscript(row r: Int) -> ArraySlice<T> { grid[r * cols..<(r + 1) * cols] }
  static func * (a: Self, b: Self) -> Self? { guard a.cols == b.rows else { return nil }; var out = Matrix(a.rows, b.cols)
    for i in 0..<a.rows { for j in 0..<b.cols { out[i, j] = (0..<a.cols).reduce(into: 0) { $0 += a[i, $1] * b[$1, j] } } }; return out }
  var transposed: Self { var out = Self(cols, rows); for i in 0..<rows { for j in 0..<cols { out[j, i] = self[i, j] } }; return out }
  func map<U: Numeric>(_ f: (T) throws -> U) rethrows -> Matrix<U> { var out = Matrix<U>(rows, cols); out.grid = try grid.map(f); return out } }
extension Matrix: CustomStringConvertible where T: CustomStringConvertible { var description: String { (0..<rows).map { r in self[row: r].map(\.description).joined(separator: " ") }.joined(separator: "\n") } }
func identity<T>(_ n: Int, of: T.Type = T.self) -> Matrix<T> { var m = Matrix<T>(n, n); (0..<n).forEach { m[$0, $0] = 1 }; return m }
func power(_ m: Matrix<Int>, _ e: Int) -> Matrix<Int> { var (b, e, r) = (m, e, identity(m.rows) as Matrix<Int>); while e > 0 { if e & 1 == 1 { r = (r * b)! }; b = (b * b) ?? b; e >>= 1 }; return r }
indirect enum Expr { case num(Double), name(String), bin(Expr, Character, Expr), call(String, [Expr]), neg(Expr)
  func eval(_ env: [String: Double]) throws(EvalError) -> Double { switch self {
    case .num(let x): return x
    case .name(let n): guard let v = env[n] else { throw .unknown(n) }; return v
    case .neg(let e): return -(try e.eval(env))
    case .bin(let l, let op, let r): let (a, b) = (try l.eval(env), try r.eval(env))
      switch op { case "+": return a + b; case "-": return a - b; case "*": return a * b; case "/" where b != 0: return a / b; case "/": throw .zero; default: throw .op(op) }
    case .call("max", let list) where !list.isEmpty: var best = -Double.infinity; for e in list { best = Swift.max(best, try e.eval(env)) }; return best
    case .call(let f, _): throw EvalError.unknown(f) } }
  var depth: Int { switch self { case .num, .name: 1; case .neg(let e): 1 + e.depth; case .bin(let l, _, let r): 1 + max(l.depth, r.depth); case .call(_, let a): 1 + (a.map(\.depth).max() ?? 0) } } }
enum EvalError: Error, Equatable { case unknown(String), zero, op(Character) }
struct Parser { var rest: Substring; init(_ s: String) { rest = s[...] }
  mutating func skip() { rest = rest.drop { $0 == " " } }
  mutating func eat(_ c: Character) -> Bool { skip(); guard rest.first == c else { return false }; rest.removeFirst(); return true }
  mutating func number() -> Expr? { skip(); let digits = rest.prefix { $0.isNumber || $0 == "." }; guard !digits.isEmpty, let v = Double(String(digits)) else { return nil }; rest.removeFirst(digits.count); return .num(v) }
  mutating func primary() -> Expr? { if let n = number() { return n }; if eat("-") { return primary().map(Expr.neg) }
    if eat("(") { let e = sum(); return eat(")") ? e : nil }
    let word = rest.prefix(while: \.isLetter); guard !word.isEmpty else { return nil }; rest = rest[word.endIndex...]
    guard eat("(") else { return .name(String(word)) }; var args: [Expr] = []; repeat { guard let a = sum() else { return nil }; args.append(a) } while eat(","); return eat(")") ? .call(String(word), args) : nil }
  mutating func level(_ ops: Set<Character>, _ next: (inout Self) -> Expr?) -> Expr? { guard var left = next(&self) else { return nil }
    while true { skip(); guard let op = rest.first, ops.contains(op) else { return left }; rest.removeFirst(); guard let right = next(&self) else { return nil }; left = .bin(left, op, right) } }
  mutating func product() -> Expr? { level(["*", "/"]) { $0.primary() } }
  mutating func sum() -> Expr? { level(["+", "-"]) { $0.product() } } }
func calc(_ s: String, _ env: [String: Double] = [:]) -> Result<Double, EvalError> { var p = Parser(s); guard let e = p.sum(), p.rest.isEmpty else { return .failure(.op(p.rest.first ?? "?")) }; do { return .success(try e.eval(env)) } catch { return .failure(error) } }
final class Cache<K: Hashable, V> { private struct Entry { var value: V; var age = 0 }; private var items: [K: Entry] = [:]; let limit: Int; var hits = 0, misses = 0; var onEvict: ((K, V) -> Void)?
  init(limit: Int) { self.limit = limit }
  subscript(key: K, make: @autoclosure () throws -> V) -> V { get throws { if let e = items[key] { hits += 1; items[key]!.age = 0; return e.value }; misses += 1; let v = try make(); insert(key, v); return v } }
  private func insert(_ k: K, _ v: V) { for key in items.keys { items[key]?.age += 1 }
    if items.count >= limit, let (old, e) = items.max(by: { $0.value.age < $1.value.age }) { items[old] = nil; onEvict?(old, e.value) }; items[k] = .init(value: v) }
  var ratio: Double { hits + misses == 0 ? 0 : Double(hits) / Double(hits + misses) } }
func words(_ s: some StringProtocol) -> [(word: String, count: Int)] { var counts: [String: Int] = [:]; for w in s.split(whereSeparator: { !$0.isLetter }) { counts[w.lowercased(), default: 0] += 1 }
  return counts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { (word: $0, count: $1) } }
func groups<S: Sequence, K: Hashable>(_ s: S, by key: KeyPath<S.Element, K>) -> [K: [S.Element]] { s.reduce(into: [:]) { $0[$1[keyPath: key], default: []].append($1) } }
func pairs<A, B>(_ a: some Collection<A>, _ b: some Collection<B>) -> some Sequence { a.lazy.flatMap { x in b.lazy.map { (x, $0) } } }
struct Clamped { static func clamp<T: Comparable>(_ x: T, _ r: ClosedRange<T>) -> T { min(max(x, r.lowerBound), r.upperBound) } }
func demo() -> String { let m = Matrix([[1, 1], [1, 0]])!; let f = power(m, 10)[0, 1]; let c = Cache<String, Int>(limit: 2); var gone: [String] = []; c.onEvict = { k, _ in gone.append(k) }
  let a = (try? c["a", 1]) ?? 0, b = try! c["b", a + 1]; _ = try? c["c", { throw EvalError.zero }()]; let s = words("the cat and the hat and the bat").prefix(2).map { "\($0.word)=\($0.count)" }.joined(separator: ",")
  let r = calc("max(1, 2 * x) - -3", ["x": 4.5]); if case .success(let v) = r, v > 10 { gone += ["\(v)"] } else if case .failure(.unknown(let n)) = r { gone.append(n) }
  let g = groups(["ant", "bee", "crab"], by: \.count); let t = g.keys.sorted(by: >).map { "\($0): \(g[$0]!.count)" }; return [String(f), "\(a)\(b)", s, t.joined(separator: ";"), gone.reversed().joined(), "\(Clamped.clamp(5, 1...3))", "\(c.ratio > 0.5)"].filter { !$0.isEmpty }.joined(separator: "|") }

/// Closures and autoclosures in default arguments are made as escaping ones.
enum DefaultedClosures {
    struct Place { func at(_ i: Int) -> Bool { i > 0 }; func end() -> Bool { false }; var next: Int? }
    static func one(_ x: @autoclosure () -> Bool) -> Bool { x() }
    static func kept(_ x: @autoclosure @escaping () -> Bool) -> Bool { x() }
    static func called(_ x: () -> Bool) -> Bool { x() }
    static func until(_ p: Place, _ c: (Place) -> Bool = { $0.at(1) || $0.end() }) -> Bool { c(p) }
    static func value(_ x: Bool = Place().at(1) || Place().end(), _ y: Bool = one(true), _ z: Bool = kept(true)) -> Bool { x && y && z }
    static func inside(_ a: () -> Bool = { one(true) || (one(false) || true) }, _ b: () -> Int = { Place().next ?? 1 }) -> Bool { a() && b() > 0 }
    static func several(_ c: () -> Bool = { let x = one(true); if one(x) { return one(false) }; return x }) -> Bool { c() }
    static func nested(_ c: () -> Bool = { called { one(true) } }, _ d: Bool = called { one(true) }) -> Bool { c() && d }
    static func local(_ c: () -> Bool = { func q() -> Bool { one(true) }; return q() }) -> Bool { c() }
    static func generic<T>(_ t: T, _ c: () -> Bool = { one(true) }) -> Bool { c() }
    struct Holder {
        var a = one(true), b: () -> Bool = { one(true) }
        lazy var c = one(true)
        static let d = one(true)
        init(_ c: () -> Bool = { one(true) }) { }
        subscript(i: Int, c: () -> Bool = { one(true) }) -> Int { i }
    }
    enum Choice { case a(c: () -> Bool = { one(true) }) }
}

/// Which of two sets of overloads is looked at first when both have as many left.
protocol NodeLike: Hashable { init?(_ n: some NodeLike) }
extension NodeLike { func `as`<S: NodeLike>(_ t: S.Type) -> S? { S(self) } }
protocol TermLike: NodeLike { }
extension TermLike {
    func `as`<S: TermLike>(_ t: S.Type) -> S? { S(self) }
    @available(*, deprecated) func `as`(_ t: Self.Type) -> Self? { self }
}
struct Term: TermLike { init?(_ n: some NodeLike) { nil }; init(x: Int) { } }
struct MemberTerm: TermLike { init?(_ n: some NodeLike) { nil }; var base: Term? { Term(x: 1) } }
func hasBase(_ e: Term) -> Int {
    var s: Set<Int> = []
    if e.as(MemberTerm.self)?.base != nil { s.insert(1) }
    if nil == e.as(MemberTerm.self)?.base { s.insert(2) }
    return s.count
}
struct Edit { var bytes: [UInt8] = []
    func around(_ y: Edit, _ i: Int) -> [UInt8] { bytes.prefix(max(0, i - 1)) + y.bytes + bytes.suffix(max(0, i)) }
    func between(_ y: Edit, _ i: Int) -> [UInt8] { bytes.prefix(i - 1) + y.bytes + bytes.suffix(i + 1) }
    func after(_ y: Edit, _ i: Int) -> [UInt8] { bytes + y.bytes.prefix(min(i, 3)) + bytes }
}

/// Defaults of an initializer that is inherited.
class Based { init(w: Int? = nil, i: Int = 2, m: Int) { } ; func v(_ t: Int) -> Int { t } }
final class Derived: Based { let z = 1; override func v(_ t: Int) -> Int { 1 } }
func inheritedDefaults(_ t: [Int]) -> Int { t.map { Derived(m: 1).v($0) }.count + Derived(w: 1, m: 2).z }
