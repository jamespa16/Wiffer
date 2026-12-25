// `.self` on places and in chains, and local functions that hide others of the same name.
struct P { var a: Int; var b: P2; var c: Int { get { a } set { a = newValue } }; subscript(i: Int) -> Int { get { a + i } set { a = newValue + i } }
  mutating func bump() { self.self.a += 1; a.self = 3 }; func read() -> Int { self.self.b.self.x } }
struct P2 { var x: Int; var r: R }
final class R { var n: Int; var p: P?; init(_ n: Int) { self.n = n } }
func inc(_ x: inout Int) { x += 1 }
func use<T>(_ t: T) {}
var global = 1
func s1() { var v = 1; v.self = 2; use(v.self); v.self.self = 3; v.self += 4; inc(&v.self); inc(&(v.self)); (v.self) = 5; use(v) }
func s2(_ p: inout P) { p.self.a = 2; p.a.self = 3; p.self.b.self.x.self += 1; p.self.c = 4; p.c.self += 1; p.self[1] = 2; p[1].self += 2; inc(&p.self.c); inc(&p.self[2].self) }
func s3(_ p: inout P) -> Int { p.self.bump(); let q = p.self; use(q.self.b.self); return p.self.b.r.self.n.self + p.self.read() }
func s4(_ r: R) { r.self.n = 1; r.n.self += 1; r.self.p.self?.a = 2; r.p.self!.b.self.x.self = 3; inc(&r.self.n); use(r.self.p?.self.a) }
func s5() { global.self = 2; global.self += 1; inc(&global.self); use(global.self) }
func s6(_ p: inout P, _ q: inout P) { swap(&p.self, &q.self); (p.self.a, q.a.self) = (q.self.a, p.a.self); let f = { p2(global.self) }; f() }
func p2(_ i: Int) {}
func s7(_ a: inout [Int], _ i: Int) { a.self[i] = 1; a[i].self += 1; a.self.append(a.self[0].self); for x in a.self { use(x.self) } }
func h1(_ b: Int) -> Int { func g(_ x: Int) -> Int { x + b }
  if b > 1 { func g(_ x: Int) -> Int { x * b }; return g(1) }
  do { func g(_ x: Int) -> Int { x - b }; use(g(2)) }
  return g(3) }
func h2(_ b: Int) -> Int { func g(_ x: Int) -> Int { func g(_ x: Int) -> Int { x &+ b }; return g(x) }; return g(4) }
func h3(_ b: Int) -> Int { func g() -> Int { 1 }; let c = { () -> Int in func g() -> Int { b }; return g() }; return c() + g() }
func h4<T>(_ t: T) -> T { func g(_ x: T) -> T { x }; if true { func g<U>(_ x: U) -> (U, T) { (x, t) }; use(g(1)) }; return g(t) }
func c1(_ c: R?) -> Int? { c?.self.n }
func c2(_ c: R?) -> Int? { c?.self.m() }
func c3(_ c: R?) { c?.self.p = nil; if let x = c?.self.m() { use(x) }; c.self?.n.self = 4 }
extension R { func m() -> Int { n } }
