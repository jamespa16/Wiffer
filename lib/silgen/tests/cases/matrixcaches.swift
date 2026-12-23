indirect enum Expr { case num(Int), add(Expr, Expr), mul(Expr, Expr), neg(Expr), name(String, scope: Int?), call(f: Expr, args: [Expr]) }
extension Expr {
    static prefix func - (e: Expr) -> Expr { .neg(e) }
    static func + (a: Self, b: Self) -> Self { if case .num(0) = a { return b }; return .add(a, b) }
    func eval(_ env: [String: Int]) throws(Err) -> Int { switch self { case .num(let n): n; case .add(let a, let b): try a.eval(env) &+ b.eval(env); case .mul(.num(0), _), .mul(_, .num(0)): 0
        case let .mul(a, b): try a.eval(env) &* b.eval(env); case .neg(let e): try -e.eval(env); case .name(let n, scope: nil): try found(env[n], n); case .name(_, scope: let k?): k; case .call(f: _, let args): args.count } }
    var depth: Int { var work = [(self, 1)], best = 0; while let (e, d) = work.popLast() { best = max(best, d); switch e { case .add(let a, let b), .mul(let a, let b): work += [(a, d + 1), (b, d + 1)]; case .neg(let a): work.append((a, d + 1)); default: continue } }; return best }
}
func found(_ x: Int?, _ n: String) throws(Err) -> Int { guard let x else { throw .unknown(n) }; return x }
enum Err: Error, Equatable { case unknown(String), other }
struct Matrix<T: Numeric> { let rows: Int, cols: Int; private(set) var data: [T]; init(_ r: Int, _ c: Int, _ v: T = .zero) { (rows, cols) = (r, c); data = Array(repeating: v, count: r * c) }
    subscript(r: Int, c: Int) -> T { get { precondition(r < rows && c < cols, "range"); return data[r * cols + c] } set { data[r * cols + c] = newValue } _modify { yield &data[r * cols + c] } }
    subscript(row r: Int) -> ArraySlice<T> { data[r * cols ..< (r + 1) * cols] }
    static func * (a: Self, b: Self) -> Self? { guard a.cols == b.rows else { return nil }; var o = Self(a.rows, b.cols); for i in 0..<a.rows { for j in 0..<b.cols { for k in 0..<a.cols { o[i, j] += a[i, k] * b[k, j] } } }; return o }
    func map<U>(_ f: (T) throws -> U) rethrows -> Matrix<U> { var o = Matrix<U>(rows, cols); for i in data.indices { o.data[i] = try f(data[i]) }; return o } }
extension Matrix: Equatable where T: Equatable {}
extension Matrix where T == Int { var trace: Int { (0..<min(rows, cols)).reduce(0) { $0 + self[$1, $1] } } }
struct Bits: OptionSet { let rawValue: UInt8; static let a = Bits(rawValue: 1), b = Bits(rawValue: 1 << 1); static let all: Bits = [.a, .b] }
final class Cache<K: Hashable, V> { private var store: [K: (value: V, age: Int)] = [:]; private var clock = 0; let limit: Int; var onEvict: ((K, V) -> Void)?; init(limit: Int = 8) { self.limit = limit }
    func get(_ k: K, orMake f: () throws -> V) rethrows -> V { clock += 1; if let hit = store[k] { store[k]!.age = clock; return hit.value }; let v = try f(); if store.count >= limit, let old = store.min(by: { $0.value.age < $1.value.age }) { store[old.key] = nil; onEvict?(old.key, old.value.value) }; store[k] = (v, clock); return v }
    subscript(k: K) -> V? { _read { yield store[k]?.value } }
    deinit { for (k, v) in store { onEvict?(k, v.value) } } }
func flags(_ x: Bits) -> String { switch x { case []: "none"; case .all: "all"; case _ where x.contains(.a): "a"; default: "\(x.rawValue, default: 3)" } }
extension DefaultStringInterpolation { mutating func appendInterpolation(_ x: UInt8, default d: Int) { appendLiteral(x == 0 ? "z" : "n"); _ = d } }
func use() -> Bool { let c = Cache<String, Matrix<Int>>(limit: 2); c.onEvict = { k, m in _ = (k, m.trace) }; let m = c.get("a") { Matrix(2, 2, 1) }; var n = m; n[0, 1] -= 3; n[1, 1] = n[0, 0] &+ 1; return (m * n)?.map { $0 / 2 } == c["a"] || flags([.a]) != "a" }
