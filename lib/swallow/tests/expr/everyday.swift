// Ordinary Swift: what programs are made of, a line or a few for each thing. (compare.sh everyday)
struct Matrix<Scalar: Numeric> {
    var rows: Int, cols: Int
    private(set) var grid: [Scalar]
    init(rows: Int, cols: Int, repeating v: Scalar) { self.rows = rows; self.cols = cols; grid = Array(repeating: v, count: rows * cols) }
    subscript(r: Int, c: Int) -> Scalar { get { grid[r * cols + c] } set { grid[r * cols + c] = newValue } }
    static func * (a: Matrix, b: Matrix) -> Matrix? {
        guard a.cols == b.rows else { return nil }
        var out = Matrix(rows: a.rows, cols: b.cols, repeating: 0)
        for i in 0..<a.rows { for j in 0..<b.cols { for k in 0..<a.cols { out[i, j] += a[i, k] * b[k, j] } } }
        return out
    }
}
extension Matrix: Equatable where Scalar: Equatable {}
enum Tok: Equatable { case num(Double), op(Character), open, close
    var isOp: Bool { if case .op = self { true } else { false } } }
func lex(_ s: String) -> [Tok] {
    var out: [Tok] = [], at = s.startIndex
    while at < s.endIndex {
        let c = s[at]
        switch c {
        case " ": break
        case "0"..."9": var v = 0.0
            while at < s.endIndex, let d = s[at].wholeNumberValue { v = v * 10 + Double(d); at = s.index(after: at) }
            out.append(.num(v)); continue
        case "(": out.append(.open)
        case ")": out.append(.close)
        case let o where "+-*/".contains(o): out.append(.op(o))
        default: return []
        }
        at = s.index(after: at)
    }
    return out
}
struct Stack<E>: Sequence, IteratorProtocol, ExpressibleByArrayLiteral {
    private var a: [E] = []
    init(arrayLiteral e: E...) { a = e }
    mutating func next() -> E? { a.popLast() }
    mutating func push(_ e: E) { a.append(e) }
}
func eval(_ t: [Tok]) -> Double? {
    var nums: Stack<Double> = [], ops = [Character]()
    let prec: (Character) -> Int = { $0 == "+" || $0 == "-" ? 1 : 2 }
    func apply() -> Bool {
        guard let o = ops.popLast(), let b = nums.next(), let a = nums.next() else { return false }
        nums.push(o == "+" ? a + b : o == "-" ? a - b : o == "*" ? a * b : a / b)
        return true
    }
    for x in t {
        switch x {
        case .num(let v): nums.push(v)
        case .op(let o): while let l = ops.last, l != "(", prec(l) >= prec(o) { if !apply() { return nil } }; ops.append(o)
        case .open: ops.append("(")
        case .close: while ops.last != "(" { guard apply() else { return nil } }; _ = ops.removeLast()
        }
    }
    while !ops.isEmpty { guard apply() else { return nil } }
    return nums.next()
}
final class Node<K: Comparable, V> { let key: K; var value: V; var left: Node?, right: Node?
    init(_ k: K, _ v: V) { key = k; value = v } }
struct Tree<K: Comparable, V> {
    var root: Node<K, V>?; private(set) var count = 0
    mutating func insert(_ k: K, _ v: V) {
        guard var at = root else { root = Node(k, v); count = 1; return }
        while true {
            if k == at.key { at.value = v; return }
            if let next = k < at.key ? at.left : at.right { at = next; continue }
            let n = Node(k, v)
            if k < at.key { at.left = n } else { at.right = n }
            count += 1
            return
        }
    }
    func forEach(_ body: (K, V) throws -> Void) rethrows {
        func walk(_ n: Node<K, V>?) throws { guard let n else { return }; try walk(n.left); try body(n.key, n.value); try walk(n.right) }
        do { try walk(root) } catch { }
    }
    subscript(k: K) -> V? { var at = root; while let n = at { if n.key == k { return n.value }; at = k < n.key ? n.left : n.right }; return nil }
    subscript(k: K, default d: @autoclosure () -> V) -> V { self[k] ?? d() }
}
func words(_ s: String) -> [(String, Int)] {
    var t = Tree<String, Int>()
    for w in s.split(separator: " ").map(String.init) { t.insert(w, t[w, default: 0] + 1) }
    var out: [(String, Int)] = []
    t.forEach { out.append(($0, $1)) }
    return out.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
}
protocol Shape { var area: Double { get }; func scaled(by k: Double) -> Self }
extension Shape { func doubled() -> Self { scaled(by: 2) } }
struct Circle: Shape { var r: Double; var area: Double { 3.14 * r * r }; func scaled(by k: Double) -> Circle { Circle(r: r * k) } }
struct Sq: Shape { var s: Double; var area: Double { s * s }; func scaled(by k: Double) -> Sq { .init(s: s * k) } }
func biggest(_ l: [any Shape]) -> (any Shape)? { l.max { $0.area < $1.area } }
func total(_ l: any Shape...) -> Double { l.reduce(into: 0) { $0 += $1.area } }
func use() -> Double { let a: [any Shape] = [Circle(r: 1), Sq(s: 2)]; return total(Circle(r: 1), Sq(s: 2)) + (biggest(a)?.doubled().area ?? 0) }
enum IOError: Error { case closed, code(Int) }
struct Rd: ~Copyable { var fd: Int; deinit {} ; mutating func read(_ n: Int) throws(IOError) -> [UInt8] { guard fd >= 0 else { throw .closed }; return .init(repeating: 0, count: n) }; consuming func close() -> Int { let f = fd; discard self; return f } }
func readAll() throws(IOError) -> Int { var r = Rd(fd: 3); var n = 0; do { while try r.read(16).count > 0, n < 100 { n += 16 } } catch .code(let c) where c > 3 { n = c } catch { throw error }; return n + r.close() }
struct OptS: OptionSet { let rawValue: UInt8; static let a = OptS(rawValue: 1 << 0), b = OptS(rawValue: 1 << 1); static let all: OptS = [.a, .b] }
func opt(_ o: OptS) -> Bool { o.contains(.a) || !o.isDisjoint(with: [.b]) || o == .all || o.union(.b).isEmpty }
class Obs { private var fs: [(Int) -> Void] = []; func on(_ f: @escaping (Int) -> Void) { fs.append(f) }; func fire(_ v: Int) { for f in fs { f(v) } } }
final class Ctl { let o = Obs(); var n = 0 { didSet { if n != oldValue { m += 1 } } }; var m = 0; lazy var d: [Int] = (0..<4).map { $0 * m }
  init() { o.on { [unowned self] in n += $0 }; o.on { [weak o] _ in guard let o else { return }; _ = o } } }
func swp<T>(_ a: inout T, _ b: inout T) { (a, b) = (b, a) }
func dict() -> [String: [Int]] { var d: [String: [Int]] = [:]; for (i, k) in ["a", "b", "a"].enumerated() { d[k, default: []].append(i) }; for (k, v) in d where v.count > 1 { d[k] = v.reversed() }; d["c"]?.removeAll(); d.removeValue(forKey: "b"); return d.filter { !$0.value.isEmpty }.mapValues { $0.map { $0 + 1 } } }
func bits(_ x: UInt32) -> (Int, UInt8, [UInt8]) { let y = x.byteSwapped; return (x.nonzeroBitCount + Int(truncatingIfNeeded: x >> 3), UInt8(truncatingIfNeeded: y & 0xff), withUnsafeBytes(of: x) { Array($0) }) }
func ptr(_ n: Int) -> Int { let p = UnsafeMutablePointer<Int>.allocate(capacity: n); defer { p.deallocate() }; p.initialize(repeating: 0, count: n); for i in 0..<n { p[i] = i; (p + i).pointee += 1 }; return UnsafeBufferPointer(start: p, count: n).reduce(0, +) }
func strs(_ s: String, _ n: Int?) -> String { var o = "\(s.count):\(n.map(String.init) ?? "nil")"; o += s.utf8.first == UInt8(ascii: "x") ? "x" : "\u{1F600}"; for u in s.unicodeScalars where u.value < 128 { o.unicodeScalars.append(u) }; return o.lowercased() + (n != nil ? String(n!, radix: 16) : "") }
func lbl(_ g: [[Int]]) -> (Int, Int)? { outer: for (i, r) in g.enumerated() { for (j, v) in r.enumerated() { if v < 0 { continue outer }; if v == 7 { return (i, j) } } }; return nil }
func gen<S: Sequence>(_ s: S) -> [S.Element: Int] where S.Element: Hashable { s.reduce(into: [:]) { $0[$1, default: 0] += 1 } }
func seqs() -> [Int] { let a = sequence(first: 1) { $0 < 100 ? $0 * 2 : nil }; let z = zip(a, stride(from: 0, to: 10, by: 3)); return z.map { $0 + $1 } + Array(a.prefix(2)) }
func sw(_ x: Any?, _ p: (Int, Int?)) -> Int { switch p { case (0, _): 0; case (1..., let y?): y; case (let x, nil) where x < 0: -x; default: 9 } }
infix operator |>: AdditionPrecedence
func |> <A, B>(a: A, f: (A) -> B) -> B { f(a) }
func pipe() -> String { [3, 1, 2] |> { $0.sorted() } |> { $0.map { "\($0)" }.joined(separator: ",") } }
struct Cache<K: Hashable, V> { private var m: [K: V] = [:]; mutating func get(_ k: K, make: (K) throws -> V) rethrows -> V { if let v = m[k] { return v }; let v = try make(k); m[k] = v; return v } }
func ca() -> Int { var c = Cache<Int, Int>(); return c.get(3) { $0 * $0 } + (try! c.get(4) { if $0 > 9 { throw IOError.closed }; return $0 }) }
struct V2 { var x = 0.0, y = 0.0
  static func + (a: V2, b: V2) -> V2 { V2(x: a.x + b.x, y: a.y + b.y) }
  static func * (a: V2, k: Double) -> V2 { V2(x: a.x * k, y: a.y * k) }
  static func += (a: inout V2, b: V2) { a = a + b }
  static prefix func - (a: V2) -> V2 { a * -1 }
  var len: Double { (x * x + y * y).squareRoot() } }
func avg(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.reduce(0, +) / Double(a.count) }
func dev(_ a: [Double]) -> Double { let m = avg(a); return (a.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(a.count)).squareRoot() }
func sums(_ a: [V2]) -> V2 { a.reduce(V2()) { $0 + $1 } }
func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
func clamp<T: Comparable>(_ v: T, _ lo: T, _ hi: T) -> T { min(max(v, lo), hi) }
func f1(_ x: Double) -> Int { Int(clamp(x * 255, 0, 255).rounded()) }
func f2(_ x: Float) -> Float { let k: Float = 1.5; return x > 0 ? x * k : -x / 2 }
func f3(_ w: Int, _ h: Int) -> Double { Double(w) / Double(h) * 0.5 + 1 }
func f4(_ a: [Int]) -> Double { var t = 0.0; for (i, v) in a.enumerated() { t += Double(v) * (i % 2 == 0 ? 1 : -1) }; return t }
func f5(_ a: [(String, Double)]) -> [String: Double] { Dictionary(a, uniquingKeysWith: +) }
func f6(_ a: [(String, Double)]) -> [String: Double] { Dictionary(uniqueKeysWithValues: a.map { ($0.0, $0.1 * 2) }) }
func f7(_ a: [Double]) -> (min: Double, max: Double)? { guard var lo = a.first else { return nil }; var hi = lo; for v in a.dropFirst() { lo = min(lo, v); hi = max(hi, v) }; return (lo, hi) }
func f8() -> [V2] { (0..<8).map { i in V2(x: Double(i) * 0.25, y: -Double(i)) }.filter { $0.len > 1 } }
func f9(_ p: V2?) -> Double { p?.len ?? .infinity }
func f10(_ a: [V2]) -> V2? { a.min { $0.len < $1.len } }
func f11(_ a: [V2]) -> [Double] { a.map(\.x) + a.map { $0.y } }
func f12(_ a: [Double]) -> Double { var s = 0.0; for i in stride(from: 0, to: a.count, by: 2) { s += a[i] }; return s }
func f13(_ a: Double) -> String { a < 0 ? "-\(-a)" : a == 0 ? "0" : "\(a)" }
func f14(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).map(*).reduce(0, +) }
func f15(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }
func f16(_ m: [[Double]]) -> [[Double]] { m.indices.map { r in m[r].indices.map { m[$0][r] } } }
func f17(_ n: Int) -> [Double] { var a = [Double](repeating: 0, count: n); a[0] = 1; for i in 1..<n { a[i] = a[i - 1] * 2 + Double(i) }; return a }
func f18(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 || a.isNaN && b.isNaN }
func f19(_ t: Double) -> Double { let c1 = 1.70158, c3 = c1 + 1; return 1 + c3 * (t - 1) * (t - 1) * (t - 1) + c1 * (t - 1) * (t - 1) }
func f20(_ a: [Double]) -> [Double] { a.sorted().reversed().prefix(3).map { $0 / 2 } }
func f21(_ a: inout [Double]) { a.sort(by: >); a.removeAll { $0 < 0 }; a.append(contentsOf: [1, 2.5]); a += [3]; a[0] *= 2; a.swapAt(0, 1) }
func f22(_ d: [String: Double]) -> Double { d.values.reduce(0, +) + (d["a"] ?? 0) + d.reduce(0) { $0 + $1.value } }
func f23(_ d: inout [String: Double], _ k: String) { d[k, default: 0] += 1.5; d[k]? -= 1; d[k]! *= 2 }
func f24(_ r: ClosedRange<Double>, _ v: Double) -> Double { r.contains(v) ? (v - r.lowerBound) / (r.upperBound - r.lowerBound) : v < r.lowerBound ? 0 : 1 }
func f25(_ a: UInt8, _ b: UInt8, _ t: Double) -> UInt8 { UInt8(Double(a) + (Double(b) - Double(a)) * t) }
let table: [Double] = (0..<16).map { Double($0) / 15 }
let names: [(name: String, v: Double)] = [("a", 1), ("b", 2.5)]
func f26() -> Double { names.first { $0.name == "b" }?.v ?? names.last!.v }
func f27(_ x: Double) -> Double { var y = x; repeat { y = (y + x / y) / 2 } while abs(y * y - x) > 0.001; return y }
func f28(_ x: Double, _ f: (Double) -> Double) -> Double { (f(x + 0.5) - f(x - 0.5)) / 1 }
func f29() -> Double { f28(2) { $0 * $0 } + f28(3, { v in let w = v * 2; return w + 1 }) }
func f30(_ a: [Double]) -> Double { a.max() ?? 0 - (a.min() ?? 0) }
enum JSON { case null, bool(Bool), num(Double), str(String), arr([JSON]), obj([(String, JSON)])
  subscript(k: String) -> JSON? { if case .obj(let o) = self { return o.first { $0.0 == k }?.1 }; return nil }
  subscript(i: Int) -> JSON? { guard case let .arr(a) = self, a.indices.contains(i) else { return nil }; return a[i] }
  var text: String { switch self { case .null: "null"; case .bool(let b): b ? "true" : "false"; case .num(let d): "\(d)"; case .str(let s): "\"" + s + "\""; case .arr(let a): "[" + a.map(\.text).joined(separator: ",") + "]"; case .obj(let o): "{" + o.map { "\"\($0.0)\":\($0.1.text)" }.joined(separator: ",") + "}" } } }
extension JSON: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral, ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral, ExpressibleByNilLiteral {
  init(stringLiteral s: String) { self = .str(s) }; init(integerLiteral i: Int) { self = .num(Double(i)) }; init(floatLiteral d: Double) { self = .num(d) }; init(booleanLiteral b: Bool) { self = .bool(b) }
  init(arrayLiteral a: JSON...) { self = .arr(a) }; init(dictionaryLiteral a: (String, JSON)...) { self = .obj(a) }; init(nilLiteral: ()) { self = .null } }
let doc: JSON = ["a": 1, "b": [true, nil, 2.5, "x"], "c": ["d": []]]
func j1() -> String { doc["b"]?[2]?.text ?? doc["c"]!["d"]!.text }
struct P { var s: [UInt8], i = 0
  enum E: Error { case eof, bad(Int) }
  mutating func ws() { while i < s.count, s[i] == 32 || s[i] == 10 { i += 1 } }
  mutating func value() throws(E) -> JSON { ws(); guard i < s.count else { throw .eof }
    switch s[i] { case UInt8(ascii: "["): i += 1; var out: [JSON] = []; while true { ws(); if i < s.count, s[i] == UInt8(ascii: "]") { i += 1; return .arr(out) }; if !out.isEmpty { guard s[i] == UInt8(ascii: ",") else { throw E.bad(i) }; i += 1 }; out.append(try value()) }
      case 0x30...0x39: var n = 0; while i < s.count, case let d = Int(s[i]) - 48, (0...9).contains(d) { n = n * 10 + d; i += 1 }; return .num(Double(n))
      case let c where c == UInt8(ascii: "t"): i += 4; return true
      default: throw .bad(i) } } }
func j2(_ t: String) -> JSON? { var p = P(s: Array(t.utf8)); return try? p.value() }
func j3(_ t: String) -> Result<JSON, P.E> { var p = P(s: [UInt8](t.utf8)); do { return .success(try p.value()) } catch { return .failure(error) } }
func j4(_ r: Result<JSON, P.E>) -> Int { switch r { case .success(.num(let n)) where n > 0: Int(n); case .success: 0; case .failure(.bad(let i)): -i; case .failure(.eof): -1 } }
protocol Visitor { associatedtype R; mutating func visit(_ j: JSON) -> R }
struct Depth: Visitor { mutating func visit(_ j: JSON) -> Int { switch j { case .arr(let a): return 1 + (a.map { visit($0) }.max() ?? 0); case let .obj(o): var m = 0; for (_, v) in o { m = max(m, visit(v)) }; return m + 1; default: return 0 } } }
func run<V: Visitor>(_ v: V, _ j: JSON) -> V.R { var v = v; return v.visit(j) }
let dd = run(Depth(), [1, [2, [3]]])
class Animal { let name: String; init(name: String) { self.name = name }; func speak() -> String { "..." }; var legs: Int { 4 }; class func make() -> Animal { Animal(name: "x") } }
class Dog: Animal { var tricks: [String] = []; override func speak() -> String { super.speak() + "Woof" }; override class func make() -> Animal { Dog(name: "d") }; convenience init() { self.init(name: "Rex"); tricks += ["sit"] } }
final class Bird: Animal { override var legs: Int { super.legs / 2 }; required init?(code: Int) { if code < 0 { return nil }; super.init(name: "b\(code)") } }
func zoo() -> [String] { let all: [Animal] = [Dog(), Bird(code: 3)!, Animal.make()]; return all.map { a in switch a { case let d as Dog where !d.tricks.isEmpty: return d.tricks[0]; case is Bird: return "bird \(a.legs)"; default: return a.name + a.speak() } } }
func opt1(_ a: Int?, _ b: Int?) -> Int? { guard let a, let b, a != b else { return a ?? b }; return a > b ? a : b }
func opt2(_ s: String?) -> Int { s.flatMap { Int($0) }.map { $0 + 1 } ?? { () -> Int in 7 }() }
func opt3(_ d: [String: [Int]?]) -> Int { if let x = d["a"], let y = x, let z = y.first { return z }; return d["b"]??.count ?? 0 }
func tup() -> (a: Int, b: (String, Bool)) { let (x, (y, z)) = (1, ("s", true)); let t = (a: x, b: (y, z)); return z ? t : (0, ("", false)) }
func cl(_ n: Int) -> [() -> Int] { var out: [() -> Int] = []; for i in 0..<n { var c = i; out.append { c += 1; return c * i } }; return out }
func ret(_ f: Bool) -> (Int) -> Int { f ? { $0 + 1 } : { -$0 } }
func esc(_ a: [Int], _ p: @escaping (Int) -> Bool) -> () -> Int? { { a.first(where: p) } }
func defs(_ a: Int = 1, _ b: String = "\(#line)", c: [Int] = [], d: (Int) -> Int = { $0 }) -> Int { d(a) + b.count + c.count }
let dv = defs() + defs(2, c: [1]) + defs { $0 * 2 } + defs(3, "x") { -$0 }
func vari(_ a: Int..., b: String...) -> Int { a.count + b.count }
let vv = vari() + vari(1, 2, b: "x") + vari(b: "a", "b")
func l1(_ a: [Int]) -> Int { a.lazy.map { $0 * 2 }.filter { $0 > 3 }.reduce(0, +) }
func l2(_ a: [Int]) -> Int? { a.lazy.filter { $0 > 3 }.first }
func l3(_ s: String) -> [Substring] { s.split { $0 == "," || $0 == ";" } }
func l4(_ s: String) -> [Int] { s.split(separator: ",").compactMap { Int($0) } }
func l5(_ s: String) -> String { String(s.reversed()) + s.prefix(2) + s.suffix(1).uppercased() }
func l6(_ s: String) -> Bool { s.hasPrefix("a") && !s.isEmpty && s.contains { $0.isNumber } && s.first!.isLetter }
func l7(_ s: Substring) -> Int { var n = 0; for (i, c) in s.enumerated() where c == "x" { n += i }; return n + s.distance(from: s.startIndex, to: s.endIndex) }
func l8(_ s: String) -> [Character: Int] { s.reduce(into: [Character: Int]()) { d, c in d[c, default: 0] += 1 } }
func l9(_ a: [[Int]]) -> [Int] { a.flatMap { $0 }.sorted(by: >) + a.joined() + Array(a.joined().dropLast()) }
func l10(_ a: ArraySlice<UInt8>) -> UInt32 { a.prefix(4).reduce(0) { $0 << 8 | UInt32($1) } }
func l11(_ a: [UInt8]) -> UInt16 { UInt16(a[0]) << 8 | UInt16(a[1]) }
func l12(_ x: UInt64) -> [UInt8] { (0..<8).map { UInt8(truncatingIfNeeded: x >> (56 - 8 * $0)) } }
func l13(_ x: UInt32) -> String { let h = Array("0123456789abcdef"); return String((0..<8).map { h[Int(x >> UInt32(28 - 4 * $0) & 15)] }) }
func l14(_ a: UInt32, _ b: UInt32) -> UInt32 { (a << 7 | a >> 25) ^ (b &+ 0x9e3779b9) & ~a }
func l15(_ a: Set<Int>, _ b: [Int]) -> Set<Int> { a.union(b).subtracting([1, 2]).intersection(a).filter { $0 != 0 } }
func l16(_ a: [Int]) -> [(Int, Int)] { a.indices.dropLast().map { (a[$0], a[$0 + 1]) } }
func l17(_ a: [String]) -> [String] { a.map { $0.count > 3 ? String($0.prefix(3)) + "…" : $0 } }
func l18(_ a: [Int]) -> ([Int], [Int]) { var x = a; let p = x.partition { $0 % 2 == 0 }; return (Array(x[..<p]), Array(x[p...])) }
func l19(_ p: UnsafeRawPointer, _ n: Int) -> UInt32 { var h: UInt32 = 0; for i in 0..<n { h = h &* 31 &+ UInt32(p.load(fromByteOffset: i, as: UInt8.self)) }; return h }
func l20(_ a: [UInt8]) -> UInt32 { a.withUnsafeBytes { l19($0.baseAddress!, $0.count) } }
func l21(_ a: inout [UInt8]) { a.withUnsafeMutableBufferPointer { b in for i in b.indices { b[i] ^= 0xff }; b.baseAddress?.pointee = 1 } }
func l22(_ n: Int) -> [Int] { [Int](unsafeUninitializedCapacity: n) { b, c in for i in 0..<n { b.initializeElement(at: i, to: i * i) }; c = n } }
func l23() -> Int { var x = 5; return withUnsafeMutablePointer(to: &x) { $0.pointee += 1; return $0.pointee } + withUnsafePointer(to: x) { $0[0] } }
func l24(_ a: [Int], _ k: Int) -> Int? { var lo = 0, hi = a.count; while lo < hi { let m = lo + (hi - lo) / 2; if a[m] == k { return m }; if a[m] < k { lo = m + 1 } else { hi = m } }; return nil }
func l25(_ a: [Int]) -> [Int] { guard a.count > 1 else { return a }; let p = a[a.count / 2]; return l25(a.filter { $0 < p }) + a.filter { $0 == p } + l25(a.filter { $0 > p }) }
func l26(_ n: Int) -> [Int] { var s = [Bool](repeating: true, count: n + 1); return (2...n).filter { i in guard s[i] else { return false }; for j in stride(from: i * i, through: n, by: i) { s[j] = false }; return true } }
func l27(_ d: [String: Int]) -> [String] { d.sorted { ($0.value, $0.key) > ($1.value, $1.key) }.map(\.key) }
func l28(_ d: [String: Int]) -> String? { d.max { $0.value < $1.value }?.key }
func l29<T: Hashable>(_ a: [T]) -> [T] { var seen = Set<T>(); return a.filter { seen.insert($0).inserted } }
func l30<C: Collection>(_ c: C) -> [C.SubSequence] where C.Element: Equatable { var out: [C.SubSequence] = [], i = c.startIndex; while i != c.endIndex { var j = c.index(after: i); while j != c.endIndex, c[j] == c[i] { c.formIndex(after: &j) }; out.append(c[i..<j]); i = j }; return out }
func l31<K, V>(_ a: [V], by f: (V) -> K) -> [K: [V]] where K: Hashable { Dictionary(grouping: a, by: f) }
func l32(_ s: StaticString) -> Int { s.utf8CodeUnitCount + s.withUTF8Buffer { $0.count } }
func l33(_ c: Character) -> UInt8? { c.asciiValue.map { $0 &- 48 } ?? (c.isWhitespace ? 0 : nil) }
func l34(_ a: [Int?]) -> Int { a.compactMap { $0 }.count + a.compactMap(\.self).reduce(0) { $0 + $1 } + (a.first ?? 3)! }
func l35(_ s: String) -> String { var o = ""; for c in s { switch c { case "a"..."z": o.append(c); case "\n", "\t": o += " "; case _ where c.isUppercase: o += c.lowercased(); default: continue } }; return o }
func l36(_ x: Int) -> String { switch x { case ..<0: "neg"; case 0: "zero"; case 1...9: "digit"; case let n where n.isMultiple(of: 2): "even"; case _: "odd" } }
func l37(_ a: [Int]) -> Bool { a.allSatisfy { $0 > 0 } && a.contains(3) && a == a.reversed().reversed() && !a.elementsEqual([1, 2]) && a.starts(with: [1]) }
func l38(_ a: [Int]) -> [Int] { var a = a; a.insert(3, at: 0); a.remove(at: 1); a.removeSubrange(0..<1); a.replaceSubrange(..<0, with: [4, 5]); a.reserveCapacity(4); return a + [a.capacity] }
func l39(_ b: Bool, _ x: Int) -> Int { let v = if b { x } else if x > 3 { 2 * x } else { -1 }; let w: Int? = switch x { case 0: nil; default: v }; return w ?? v }
func l41(_ s: String, _ i: Int) -> Character { s[s.index(s.startIndex, offsetBy: i)] }
func l42(_ s: String) -> UInt64 { var h: UInt64 = 0xcbf29ce484222325; for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }; return h }
func l43(_ v: Int) -> [Int] { Array(sequence(state: v) { (s: inout Int) -> Int? in guard s > 0 else { return nil }; defer { s /= 10 }; return s % 10 }) }
func l44(_ a: Int, _ b: Int) -> (Int, Bool) { let (r, o) = a.multipliedReportingOverflow(by: b); let q = a.quotientAndRemainder(dividingBy: max(b, 1)); return (r + q.quotient, o || q.remainder != 0) }
struct Ring<T> { private var b: [T?]; private var h = 0, n = 0
  init(_ c: Int) { b = .init(repeating: nil, count: c) }
  var isFull: Bool { n == b.count }
  mutating func push(_ v: T) -> Bool { guard !isFull else { return false }; b[(h + n) % b.count] = v; n += 1; return true }
  mutating func pop() -> T? { guard n > 0 else { return nil }; defer { b[h] = nil; h = (h + 1) % b.count; n -= 1 }; return b[h] } }
extension Ring: Sequence { struct It: IteratorProtocol { var r: Ring; mutating func next() -> T? { r.pop() } }; func makeIterator() -> It { It(r: self) } }
extension Ring where T: Numeric { var sum: T { reduce(.zero, +) } }
func r1() -> Int { var r = Ring<Int>(4); _ = r.push(1); r.push(2) ? () : (); return r.sum + (r.pop() ?? 0) + r.map { $0 }.count }
protocol Plugin: AnyObject { var id: Int { get }; var on: Bool { get set }; func go(_ x: Int) throws -> String }
extension Plugin { func go(_ x: Int) throws -> String { "\(id):\(x)" }; func flip() { on.toggle() } }
final class PA: Plugin { let id = 1; var on = false }
final class PB: Plugin { let id: Int; var on: Bool { didSet { log.append(on) } }; private(set) var log: [Bool] = []; init(_ i: Int) { id = i; on = true }; func go(_ x: Int) throws -> String { if x < 0 { throw Bad.neg(x) }; return "b" } }
enum Bad: Error, Equatable { case neg(Int); case other }
struct Host { var ps: [any Plugin] = []
  func all(_ x: Int) -> [String] { ps.filter(\.on).map { (try? $0.go(x)) ?? "?" } }
  func strict(_ x: Int) throws -> [String] { try ps.map { try $0.go(x) } }
  subscript(id: Int) -> (any Plugin)? { ps.first { $0.id == id } }
  mutating func add(_ p: some Plugin) { ps.append(p); if let q = self[p.id] { q.flip() } } }
func h1() -> String { var h = Host(); h.add(PA()); h.add(PB(2)); do { return try h.strict(-1).joined() } catch let e as Bad where e == .neg(-1) { return "neg" } catch Bad.other { return "o" } catch { return "e" } }
func h2(_ h: Host) -> Int { h[1]?.id ?? (h[2].map { $0.id * 2 }) ?? -1 }
struct Lens<A, B> { let get: (A) -> B; let set: (inout A, B) -> Void
  func then<C>(_ o: Lens<B, C>) -> Lens<A, C> { Lens<A, C>(get: { o.get(self.get($0)) }, set: { a, c in var b = self.get(a); o.set(&b, c); self.set(&a, b) }) } }
extension Lens { init(_ k: WritableKeyPath<A, B>) { self.init(get: { $0[keyPath: k] }, set: { $0[keyPath: k] = $1 }) } }
struct In { var v = 1 }; struct Out { var i = In(); var l = [In(), In()] }
func k1() -> Int { var o = Out(); let l = Lens(\Out.i).then(Lens(\.v)); l.set(&o, 5); o[keyPath: \.l[1].v] += 2; return l.get(o) + o.l.map(\.v).reduce(0, +) + o[keyPath: \.l.count] }
struct Parser<O> { let run: (inout Substring) -> O?
  func map<P>(_ f: @escaping (O) -> P) -> Parser<P> { .init { s in run(&s).map(f) } }
  func many() -> Parser<[O]> { Parser<[O]> { s in var out: [O] = []; while let v = run(&s) { out.append(v) }; return out } }
  static func | (a: Parser, b: Parser) -> Parser { Parser { a.run(&$0) ?? b.run(&$0) } }
  func then<P>(_ o: Parser<P>) -> Parser<(O, P)> { Parser<(O, P)> { s in let t = s; if let a = run(&s), let b = o.run(&s) { return (a, b) }; s = t; return nil } } }
func char(_ p: @escaping (Character) -> Bool) -> Parser<Character> { Parser { s in guard let c = s.first, p(c) else { return nil }; s.removeFirst(); return c } }
let digit = char { "0"..."9" ~= $0 }
let number = digit.many().map { $0.isEmpty ? nil : Int(String($0)) }
let word = (char(\.isLetter) | char { $0 == "_" }).many().map { String($0) }
func p1(_ s: String) -> (Int?, String)? { var s = s[...]; return number.then(word).run(&s) }
class Timer { var cb: (() -> Void)?; var n = 0; func start() { cb = { [weak self] in guard let self else { return }; n += 1; if n < 3 { self.start() } else { cb = nil } } } }
extension Array where Element == UInt8 { var hex: String { map { b in let s = String(b, radix: 16); return b < 16 ? "0" + s : s }.joined() }; init?(hex: String) { guard hex.count % 2 == 0 else { return nil }; let c = Array<Character>(hex); self = []; for i in stride(from: 0, to: c.count, by: 2) { guard let b = UInt8(String(c[i...i + 1]), radix: 16) else { return nil }; append(b) } } }
extension Optional where Wrapped: Collection { var isBlank: Bool { self?.isEmpty ?? true } }
extension Collection { subscript(safe i: Index) -> Element? { indices.contains(i) ? self[i] : nil } }
func e1(_ a: [Int]?, _ b: [UInt8]) -> Int { (a.isBlank ? 1 : a![safe: 2] ?? 0) + (b.hex == "00ff" ? 2 : [UInt8](hex: "0a")?.count ?? 0) }
struct Ver: Comparable, Hashable, CustomStringConvertible { let a: Int, b: Int; static func < (l: Ver, r: Ver) -> Bool { (l.a, l.b) < (r.a, r.b) }; var description: String { "\(a).\(b)" } }
func v1() -> String { let l = [Ver(a: 1, b: 2), .init(a: 0, b: 9)]; return "\(l.max()!) \(Set(l).count) \(l.sorted().map(String.init(describing:)).joined(separator: ">"))" }
@inline(__always) func swapIf<T: Comparable>(_ a: inout T, _ b: inout T) { if b < a { swap(&a, &b) } }
func sort3(_ a: inout (Int, Int, Int)) { swapIf(&a.0, &a.1); swapIf(&a.1, &a.2); swapIf(&a.0, &a.1) }
struct Mat { var m: (SIMD4<Float>, SIMD4<Float>); static let id = Mat(m: (SIMD4(1, 0, 0, 0), .init(0, 1, 0, 0))); func dot(_ v: SIMD4<Float>) -> Float { (m.0 * v).sum() + (m.1 * v * 2).max() } }
extension Collection where Element == Int { func w1() -> Int { var n = 0; for (i, x) in self.enumerated() where i % 2 == 0 { n += x }; for x in self.dropLast(2) { n += x }; for x in self.prefix(3) { n += x }; for x in reversed() { n += x }; return n } }
func w2() { func foo() -> any Sequence<Int> { [0] }; func foo() -> [Int] { [0] }; for _ in foo() {} }
func w3(_ a: Matrix<Int>?) { func some<R>(_ body: () -> R) -> R { body() }; let e = { (n: Int?) -> ()? in if n == 1 { return }; _ = a }; _ = e(1); a.map { _ in if a!.rows > 0 { return }; _ = 1 } }
func w5(_ l: [any Shape]) -> Double { l.reduce(into: 0) { $0 += $1.area } }
func w6(_ l: [Double]) -> Double { l.reduce(into: 0) { $0 += $1 } + l.reduce(into: 1) { $0 *= $1 } }
func w7(_ l: [Double]) -> (Double, Int) { l.reduce(into: (0, 0)) { $0.0 += $1; $0.1 += 1 } }
func w8(_ x: Int) -> Int { x }
func w9(_ f: @convention(c) (Int) -> Int) {}
func w10(_ b: Bool) { w9(b ? w8 : w8); let f: @convention(c) (Int) -> Int = b ? w8 : { $0 }; w9(f) }
func w11(_ s: String) -> Bool { func p(_ q: UnsafePointer<Void>) -> Bool { true }; return p(s) }
class WB<T> { func t() -> T { fatalError() } }
class WD: WB<Int> {}
func w12<T, U>(_ t: T, _ u: U) -> Int where U: WB<T>, U: WD { let i: Int = t; return i + u.t() }
func w13(_ x: @escaping (@autoclosure () -> Int) -> Void) {}
func w13(_ x: @escaping (() -> Int) -> Void) {}
func w14(_ x: @autoclosure () -> Int) {}
func w15() { w13(w14) }
func w16(_ a: [Int]) -> [Double] { a.map { x in let d = Double(x); return d * 0.5 }.map { $0 + 1 }.filter { $0 > 2 && $0 < 9.5 } }
func w17(_ a: [(id: Int, w: Double)]) -> Double { var best = -Double.infinity; a.forEach { best = max(best, $0.w * Double($0.id)) }; return best }
func w18(_ v: Double?) -> String { v.map { $0 > 1 ? "big" : "small" } ?? "none" }
func w19(_ a: [Double]) -> [Int: Double] { a.enumerated().reduce(into: [:]) { $0[$1.offset % 2, default: 0] += $1.element } }
func w20(_ a: inout [Double], _ f: (inout Double) -> Void) { for i in a.indices { f(&a[i]) } }
func w21(_ a: inout [Double]) { w20(&a) { $0 += 1 }; w20(&a) { $0 = $0 * 2 + 0.5 }; w20(&a) { v in v -= 1; v.negate() } }
func w22(_ b: Bool, _ i: Int) -> Int { (i, ([]).reduce(0) { w22gap($1) { _ in i } }).0 + ((b ? ([0x1f]) : nil) ?? []).reduce(0, +) }
func w23(_ b: Bool) -> Int { ((b ? ["a": [1]] : nil) ?? [:]).values.reduce(0) { $0 + $1.count } }
func w24(_ o: Int?, _ m: Int?) -> Int? { o.flatMap { x in w22gap(x) { _ in m } }.flatMap { $0 } }
func w25(_ o: Double?, _ d: Double) -> Bool { o == w25gid(abs(d)) }
func w25gid<T>(_ x: T) -> T { x }
func w26(_ a: [Int], _ i: Int) -> Bool { a.first { $0 > i } == i && a.first { $0 < i } == i && a.first == i }
infix operator <+++>
prefix operator <!!>
func <+++> <T: Shape>(_ a: T, _ b: Int) -> T { a }
func <+++> (_ a: Int, _ b: some Shape) -> Double { b.area }
prefix func <!!> <T: Shape>(_ a: T) -> [T] { [a] }
struct Rack { subscript<T: Shape>(_ s: T) -> T { s }; subscript<T: Shape>(kind s: T) -> Int { get { 1 } set { } }; static subscript(_ s: some Shape) -> Double { s.area } }
func w27(_ s: any Shape, _ r: inout Rack) -> Double { let t = s <+++> 1; let u: Double = 1 <+++> s; let l = <!!>s; r[kind: s] = 2; r[kind: s] += r[kind: l[0]]; return t.area + u + r[s].area }
func w28raw(_ p: UnsafeRawPointer) {}
func w28mut(_ p: UnsafeMutableRawPointer?) {}
func w28int(_ p: UnsafePointer<Int>) {}
func w28arr(_ p: UnsafeMutablePointer<[Int]>) {}
func w28any<T>(_ p: UnsafeMutablePointer<T>, _ t: T) {}
func w28() { var a = [1, 2], i = 3; w28raw(&a); w28raw(a); w28raw([]); w28raw(&i); w28raw([1, 2]); w28raw("x"); w28mut(&a); w28mut(&i); w28int(&a); w28int(&i); w28int(a); w28int([]); w28arr(&a); w28any(&a, 1); w28any(&a, [1]); w28any(&i, 1) }
func w29(_ p: (x: Int, y: Int?), _ l: [(x: Int, y: Int?)]) -> Int { let f = { switch p { case (let a, nil): return a; case (x: let a, y: let b?): return a + b } }; return f() + l.map { switch $0 { case (0, _): 0; case let (a, b): a + (b ?? 0) } }.reduce(0, +) }
struct Both { let f: (String) -> Int; func f(_ s: String) -> Int { 1 }; let g: (Int, Int) -> Int; func g(_ a: Int, _ b: some Equatable) -> Int { 1 }; var h: (Int) -> Int; func h(_ a: Int) -> Int { 1 } }
func w30(_ b: Both, _ c: Both) -> Int { var c = c; c.h = { $0 }; return b.f("x") + b.g(1, 2) + b.h(1) + c.h(2) + c.f("y") }
func w31(_ c: Bool) -> Int { let d: Double? = c ? (c ? 0.5 : 1) : nil; return (.max ?? 0, 2).1 + (d == nil ? 0 : 1) }
func w22gap<A, B>(_ x: A, _ f: (A) -> B) -> B { f(x) }
final class W32q {
    func call<R>(_ n: UInt32, build: (Int) -> Int, read: (Int, Int) -> R) throws -> R { read(Int(n), build(1)) }
    func call(_ n: UInt32, build: (Int) -> Int) throws { _ = build(1) }
}
struct W32i { var id: UInt32 }
/// Two functions of one name: what the closure gives decides, not the optional around it.
func w32(_ q: W32q) -> UInt32 { let i = try? q.call(1, build: { n in n + 1 }) { r, _ in W32i(id: UInt32(r)) }; if let i { return i.id }; return 0 }
struct W33f: OptionSet { let rawValue: Int; static let a = W33f(rawValue: 1), b = W33f(rawValue: 2) }
struct W33t: Equatable { var n: Int }
struct W33p { var type: W33t; var flags: W33f }
func w33less(_ a: W33t, _ b: W33t) -> Bool { a.n < b.n }
/// The parameters' types are known before any of the operators is looked at.
func w33(_ x: [W33p], _ y: [W33p]) -> Bool {
    x.count == y.count && zip(x, y).allSatisfy { p, q in
        p.flags.contains(.a) == q.flags.contains(.a) && p.flags.contains(.b) == q.flags.contains(.b)
            && (p.flags.contains(.b) ? p.type == q.type : w33less(q.type, p.type))
    } && !x.isEmpty
}
func w34<T>(_ a: T, _ b: T) -> T { b }
/// What `{ }` gives is known at once.
func w34(_ c: Bool, _ f: @escaping () throws -> Int, _ o: Int??) { _ = c ? { } : f; _ = w34({ }, o); _ = ["a": { }, "b": { 1 }] }
class W35: Hashable { static func == (a: W35, b: W35) -> Bool { a === b }; func hash(into h: inout Hasher) { } }
protocol W35q { }
func w35same<T: Equatable>(_ a: T, _ b: T) -> Bool { a == b }
/// `any W35 & W35q` isn't `Hashable`, but `W35` is.
func w35(_ k: any W35 & W35q, _ o: W35) -> Int { _ = w35same(k, o); let d = [k: 1]; let a: Set = [k]; return d.count + a.count }
enum W36 { static let `deinit` = 1; static func `subscript`() -> Int { 3 } }
func w36() -> Int { W36.deinit + W36.`deinit` + W36.subscript() }
