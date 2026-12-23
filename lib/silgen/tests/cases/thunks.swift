protocol H { func st(_ s: String) -> K?; func rd(_ s: String) -> [UInt8]? }
struct K { var kind: E; var target: String?; var mode = 1 }
enum E { case file, directory, other }
func walk(_ s: String, _ f: (String) -> Void) { f(s) }
func t1<X: H>(_ host: X, _ p: String, _ o: inout [Int]) { walk(p) { path in
  switch host.st(path)?.kind { case .file?: o.append(1); case .directory?: o.append(2); default: o.append(3) }; o.append(0) } }
func t2(_ k: K?, _ o: inout [Int]) { let l = k; if let t = l?.target { o.append(t.utf8.count) }; if let m = l { o.append(m.mode) }; o.append(4) }
func pr(_ p: String, _ f: ([UInt8]) -> String?) {}
func kp(_ x: [UInt8]) -> String? { nil }
struct I { func a() { pr("a", kp) }; func b(_ p: ([UInt8]) -> String?) { pr("a", p) }; static func k(_ x: [UInt8]) -> String? { nil }; func c() { pr("b", I.k); pr("b", Self.k) } }
class W { var need = true; var kids: [W] = []; init() {} }
class Sub: W { override init() { super.init() } }
class Con: W { override init() { super.init() }
  @discardableResult func add<T: W>(_ w: T) -> T { kids.append(w); w.need = true; return w } 
  func add2<T: W>(_ w: T) -> Bool { let b: W = w; return w.need && b.need && kids.isEmpty } }
func mk(_ c: Con) -> Sub { c.add(Sub()) }
class F { var onC: (() -> Void)?; var onV: ((Int) -> Void)?; var onS: (() -> String)?; func go() { onC?(); onV?(3); _ = onS?(); if let v = onC { v() }; guard let w = onV else { return }; w(2) } }
struct FS { var onC: (() -> Void)?; func go() { onC?() }; mutating func set() { onC = nil; onC = { print1(1) }; onC?() } }
enum Drag { case none, v(grab: Int), h(grab: Int), two(a: Int, b: String) }
func dr(_ d: Drag, _ x: Int) -> Int { switch d { case .none: return 0; case .v(let grab): return grab; case .h(let g): if x > g { return x - g }; return g; case .two(let a, _): return a } }
func dq(_ d: Drag) -> Int { if case .v(let g) = d { return g }; if case .h(grab: let g) = d { return g }; if case let .two(a, b) = d { return a + b.utf8.count }; guard case .v(let q) = d else { return 1 }; return q }
class Cl { var c = 1; func with<R>(_ r: Int, _ f: () -> R) -> R { let o = c; c = r; defer { c = o }; return f() }; func u() { with(3) { print1(c) }; let z = with(2) { "a" }; print1(z.utf8.count) } }
func big(_ x: Int) { func r(_ i: Int32) -> Int { Int(i) + x }; print1(r(2)); func rL(_ i: Int32) -> Int { r(i) + rL(i - 1) }; print1(rL(3)) }
func print1(_ x: Int) {}
func kp2(_ x: [UInt8]) -> String? { nil }
struct GI<Q: H> { let h: Q; private func prod(_ p: String, _ m: [Int]?, _ f: ([UInt8]) -> String?) throws(EE) -> (a: Int, b: Int) { throw .x }
  func ins() throws(EE) { let k = try prod("a", nil, kp2); print1(k.a) } ; private func pro2(_ f: ([UInt8]) -> String?) {}; func in2() { pro2(kp2) }; static func sp(_ f: ([UInt8]) -> String?) {}; func in3() { Self.sp(kp2) } }
enum EE: Error { case x }
struct NG { func prod(_ f: ([UInt8]) -> String?) throws(EE) {}; func ins() throws(EE) { try prod(kp2) } }
func gf<A>(_ x: A, _ f: ([UInt8]) -> String?) {}
func gu() { gf(1, kp2) }
extension F { func e1() -> Bool { onC != nil }; func e2() -> Bool { onC == nil || onV != nil }; func e3() -> Bool { guard onC != nil else { return false }; onC?(); return true } }
func e4(_ f: (() -> Void)?) -> Bool { f != nil }
func e5(_ f: [() -> Void]) -> Bool { f.first != nil && f.count > 1 }
func uu(_ x: Int) { func un(_ i: Int32) -> Int { Int(i) + x }; func um() {} }
final class Un { var d: Int = 1; var cb: (() -> Void)?; func ob() { cb = { [unowned(unsafe) self] in self.d += 1 }; cb = { [unowned self] in self.d += 1 }; cb = { [weak self] in self?.d += 1 } } }
