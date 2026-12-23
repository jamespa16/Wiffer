// main
// observers of globals and statics, properties that share a pattern
struct A { static var n: Int = 1 { didSet { print1(oldValue) } }; static var m = "a" { willSet { print1(newValue.utf8.count) } }
  static var (a, b) = (1, 2) }
func print1(_ n: Int) {}
var gl = 3 { didSet { print1(gl) } }
final class K { static var q: [Int] = [] { didSet { print1(q.count) } }; class var z: Int { 3 } }
func f() { A.n += 1; A.m = "b"; A.a = 3; gl += 2; K.q.append(1); print1(A.b + K.z) }
struct P { var (x, y) = (1, 2); var k = 2 }
class Q { var (x, y) = (1, 2); let (u, v): (Int, String) = (3, "a"); init() {} }
func g() -> Int { let p = P(), q = Q(); return p.x + p.y + q.x + q.u + q.v.utf8.count + p.k }
struct P2 { var (x, y) = (1, 2.0 as Float); var k = 2; init(a: Int) { k = a } ; init() {} }
class Q2<T> { var (x, (y, _)): (Int, (T?, Int)) = (1, (nil, 4)); init() {}; init(z: Int) { x = z } }
func h() -> Int { P2().x + P2(a: 3).k + Q2<Int>().x }
struct G<T> { static var c: Int { 1 }; var (q, r): (T?, [T]) = (nil, []) }
func hh() -> Int { G<Int>().r.count }
func setall(_ v: Int) { A.n = v; gl = v; K.q = [v]; A.m += "a" }
