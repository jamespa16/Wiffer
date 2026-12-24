struct Slab<T: ~Copyable>: ~Copyable { private var base: UnsafeMutablePointer<T>; private(set) var count = 0; let cap: Int
  init(capacity n: Int) { base = .allocate(capacity: n); cap = n }
  deinit { (base + 0).deinitialize(count: count); base.deallocate() }
  mutating func push(_ x: consuming T) -> Int { precondition(count < cap, "full"); (base + count).initialize(to: x); defer { count += 1 }; return count }
  mutating func pop() -> T? { if count == 0 { return nil }; count -= 1; return (base + count).move() }
  subscript(_ i: Int) -> T { _read { yield base[i] } _modify { yield &base[i] } }
  borrowing func each<E: Error>(_ f: (borrowing T) throws(E) -> Void) throws(E) { for i in 0..<count { try f(base[i]) } } }
enum Fault: Error, Equatable { case eof(at: Int), bad(UInt8, at: Int), nested([Fault]); var at: Int { switch self { case .eof(let at), .bad(_, let at): at; case .nested(let all): all.lazy.map(\.at).min() ?? -1 } } }
final class Box<Value> { var value: Value; unowned(unsafe) var up: Box?; init(_ v: Value, up: Box? = nil) { value = v; self.up = up }; var depth: Int { var n = 0, at = up; while let next = at { n += 1; at = next.up }; return n } }
struct Reader { var bytes: ArraySlice<UInt8>; var pos: Int { bytes.startIndex }
  mutating func u8() throws(Fault) -> UInt8 { guard let b = bytes.popFirst() else { throw .eof(at: pos) }; return b }
  mutating func int<I: FixedWidthInteger>(_: I.Type = I.self) throws(Fault) -> I { var x: I = 0; for i in stride(from: 0, to: I.bitWidth, by: 8) { x |= I(truncatingIfNeeded: try u8()) &<< I(i) }; return x }
  mutating func many<T>(_ n: Int, _ f: (inout Reader) throws(Fault) -> T) throws(Fault) -> [T] { var out: [T] = []; out.reserveCapacity(n); for _ in 0..<n { out.append(try f(&self)) }; return out }
  mutating func attempt<T>(_ f: (inout Self) throws(Fault) -> T) -> Result<T, Fault> { let old = self; do { return .success(try f(&self)) } catch { self = old; return .failure(error) } } }
func use(_ b: [UInt8]) -> (Int, String) { var r = Reader(bytes: b[...]); var log = ""
  do { let n: UInt16 = try r.int(); let xs = try r.many(Int(n)) { r throws(Fault) in try r.int(Int32.self) }; log += "\(xs.map(String.init).joined(separator: ",")) \(n, radix: 16)" }
  catch .eof(let at) where at > 3 { log = "eof \(at)" } catch let e { log = e == .bad(0, at: 1) ? "bad" : "other \(e.at)" }
  switch r.attempt({ (r: inout Reader) throws(Fault) -> UInt8 in try r.u8() }) { case .success(let v) where v > 1: return (Int(v), log); case .success: return (0, log); case .failure(.nested(let all)): return (all.count, log); case .failure(let f): return (f.at, log) } }
extension String.StringInterpolation { mutating func appendInterpolation<I: BinaryInteger>(_ i: I, radix: Int) { appendLiteral(String(i, radix: radix)) } }
extension Dictionary where Value: RangeReplaceableCollection { mutating func add(_ v: Value.Element, to k: Key) { self[k, default: Value()].append(v) }; func flat() -> [(Key, Value.Element)] { flatMap { k, vs in vs.map { (k, $0) } } } }
func group<S: Sequence, K: Hashable>(_ s: S, by f: (S.Element) -> K) -> [K: [S.Element]] { s.reduce(into: [:]) { $0.add($1, to: f($1)) } }
struct Matrix<let r: Int, let c: Int> { var m: InlineArray<r, InlineArray<c, Double>>; init() { m = .init(repeating: .init(repeating: 0)) }
  subscript(i: Int, j: Int) -> Double { get { m[i][j] } set { m[i][j] = newValue } }
  static func * <let k: Int>(a: Self, b: Matrix<c, k>) -> Matrix<r, k> { var o = Matrix<r, k>(); for i in 0..<r { for j in 0..<k { o[i, j] = (0..<c).reduce(0.0) { $0 + a[i, $1] * b[$1, j] } } }; return o } }
func misc(_ t: (a: Int, b: [String?]), _ k: KeyPath<Fault, Int>, _ f: Fault?) -> some Sequence<String> { let (a, b) = t; let n = f?[keyPath: k] ?? f.map(\.at) ?? a
  outer: for case let s? in b where !s.isEmpty { for (i, ch) in s.unicodeScalars.enumerated() { switch (i, ch) { case (0, "a"..."z"): continue outer; case (_, let c) where c.value > 127: break outer; case (1..., _): fallthrough; default: continue } } }
  return zip(b.compactMap { $0 }, 1...).filter { $1 % 2 == n & 1 }.map { "\($1): \($0.uppercased())" } }
func own() { var s = Slab<Slab<Int>>(capacity: 4); var i = Slab<Int>(capacity: 2); _ = i.push(3); let at = s.push(i); _ = s[at].push(4); if var got = s.pop() { while let x = got.pop() { _ = x } }; s.each { x in x.each { _ = $0 &* 2 } } }
