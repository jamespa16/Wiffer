final class C { var n = 0; var f: (Int) -> Int { { $0 } }; func g(_ x: Int) -> Int { x }; init(_ n: Int) { self.n = n }; weak var k: C? }
func a(_ c: C?, _ i: Int) -> (Int) -> Int { (c ?? C(i)).g }
func b(_ c: C?, _ i: Int, _ d: C) -> (Int) -> Int { let h: ((Int) -> Int)? = nil; return h ?? { [n = i, weak d] y in n + y + (d?.n ?? 0) } }
func c(_ c: C?, _ i: Int, _ d: C) -> (Int) -> Int { { [weak d, n = i] y in n + y + (d?.n ?? 0) } }
func d(_ c: C?, _ i: Int, _ d: C) -> () -> (Int) -> Int { { { [n = i, weak d] y in n + y + (d?.n ?? 0) } } }
func e(_ c: C?, _ i: Int, _ d: C, _ s: String) -> () -> (Int) -> Int { { { [n = i, weak d] y in n + y + (d?.n ?? s.utf8.count) } } }
func f(_ c: C?, _ i: Int, _ d: C, _ s: String) -> () -> (Int) -> Int { { { [n = i, d, s] y in n + y + (d.n) } } }
func g(_ c: C?, _ i: Int) -> Int { [1].map((c ?? C(i)).g)[0] + (c?.k ?? C(i)).g((c ?? C(2)).n) }
func h(_ i: Int, _ k: Int) -> (Int) -> Int { let h: ((Int) -> Int)? = nil; return h ?? { [n = i] y in n + y + k } }
func pick(_ a: Int, _ b: @autoclosure () -> Int) -> Int { b() + a }
func j(_ i: Int, _ k: Int) -> (Int) -> Int { { [n = pick(i, k)] y in n + pick(y, i) + k } }
func k(_ i: Int, _ k: Int, _ c: C) -> (Int) -> Int { let z = c.n; return { [n = [1].map { $0 + i }, weak c] y in n[0] + pick(y, i) + k + z + [2].map { $0 + (c?.n ?? 0) }[0] } }
func l(_ i: Int, _ c: C) -> [Int] { [i].map((c.k ?? C(i)).g).map(C([1].map { $0 + i }[0]).g).map { pick($0, i) } }
struct T { var n: Int; func f(_ x: Int) -> Int { x + n }; init(_ n: @autoclosure () -> Int) { self.n = n() }; func h() -> (Int) -> Int { [1].contains(n) ? f : T(n).f } }
func m(_ i: Int) -> [Int] { [i].map(T(i).f).map(T(pick(i, 2)).f) }
