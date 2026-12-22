struct P { var x: Int; var y: Int; let z: Int
  init(a: Int) { x = a; y = a; z = 3 }
  mutating func bump(_ n: Int) { x += n; y = x }
  var sum: Int { x + y }
  var both: Int { get { x } set { x = newValue; y = newValue } }
}
final class C { var p = P(a: 1); var name: [Int] = []; let k: Int
  init(k: Int) { self.k = k }
  func f() -> Int { p.bump(2); p.both = 4; name.append(3); return p.sum + k }
}
class D { var v = 1; init() {} ; func g() -> Int { v } }
class E: D { var w = 2; override init() { super.init(); w = 5 }; override func g() -> Int { super.g() + w } }
enum Shape { case circle(Int), square(Int, Int), none }
func area(_ s: Shape) -> Int {
  switch s { case .circle(let r) where r > 3: return r * r
  case .circle: return 1
  case let .square(a, b): return a * b
  case .none: return 0 }
}
func opt(_ a: Int?, _ b: [Int]) -> Int {
  guard let a else { return -1 }
  var t = 0
  for x in b { if x == a { continue }; t += x }
  while t > 100 { t -= 10 }
  let r = b.first ?? 7
  return t + r + (b.isEmpty ? 1 : 2)
}
func clos(_ n: Int) -> () -> Int { var c = n; let f = { () -> Int in c += 1; return c }; _ = f(); return f }
func arr(_ a: inout [Int]) { a[0] += 1; a[1] = 3; let s = a.map { $0 + 1 }; a = s }
enum Err: Error { case bad(Int), worse }
func thrower(_ n: Int) throws(Err) -> Int { if n > 3 { throw .bad(n) }; return n }
func catcher() -> Int { do { return try thrower(4) } catch { switch error { case .bad(let n): return n; default: return 0 } } }
protocol Q { associatedtype A; var a: A { get set }; func m(_ x: A) -> Int; init() }
struct QI: Q { var a = 1; func m(_ x: Int) -> Int { x + a } }
func gen<T: Q>(_ t: T) -> Int { var u = t; u.a = T().a; return u.m(t.a) }
func lit() -> [String] { let s = "ab"; defer { _ = s }; return [s, "c"] }
var glob = [1, 2]
let gl = 5
func useg() -> Int { glob[0] = gl; return glob.count }
let total = area(.circle(3)) + opt(3, [1, 2]) + clos(1)() + C(k: 1).f() + E().g() + catcher() + gen(QI())
