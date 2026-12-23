struct G<T> { var v: T; var w: T?; init(_ v: T) { self.v = v } }
func same<T>(_ x: T) -> T { x }; func pick<T>(_ a: T, _ b: @autoclosure () -> T, _ q: Bool = true) -> T { q ? a : b() }; func call<A, B>(_ x: A, _ f: (A) -> B) -> B { f(x) }
func fails<T>(_ x: T) throws -> T { x }; func change<T>(_ x: inout T, _ y: T) -> Bool { x = y; return true }
final class D { var hook: ((Int) -> Int)? = nil }
func a(_ f: @escaping (Int) -> Int) -> (Int) -> Int { same(f) }
func b(_ f: @escaping (Int) -> Int, _ g: @escaping (Int) -> Int) -> (Int) -> Int { pick(f, g) }
func c(_ f: @escaping (Int) -> Int) -> (Int) -> Int { G(f).v }
func d(_ f: @escaping (Int) -> Int) -> ((Int) -> Int)? { G(f).w }
func e(_ f: @escaping (Int) -> Int) -> (Int) -> Int { var f = f; f = same(f); f = { $0 }; return f }
func g(_ f: @escaping (Int) -> Int, _ q: Bool) -> (Int) -> Int { q ? same(f) : f }
func h(_ d: D, _ f: @escaping (Int) -> Int) -> (Int) -> Int { d.hook ?? f }
func i(_ d: D, _ f: @escaping (Int) -> Int) { d.hook = same(f) }
func j(_ x: Int, _ f: @escaping (Int) -> Int) -> (Int) -> Int { call(x) { _ in f } }
func k(_ f: @escaping (Int) -> Int) -> (Int) -> Int { (try? fails(f))! }
func l(_ f: @escaping (Int) -> Int) -> (Int) -> Int { (try? fails(f)) ?? f }
func m(_ f: @escaping (Int) -> Int) -> Bool { var f = f; return change(&f, { $0 + 1 }) }
func n(_ f: @escaping (Int) -> Int) -> Bool { var g = G(f); return change(&g.v, { $0 + 1 }) }
func o(_ f: @escaping (Int) -> Int) -> (Int) -> Int { same { $0 + 1 } }
func p<X>(_ f: @escaping (X) -> X) -> (X) -> X { pick(f, same(f)) }
func q(_ f: @escaping (Int) -> Int, _ q: Bool) -> (Int) -> Int { same(q ? f : same) }
func r(_ f: @escaping (Int) -> Int) -> (Int) -> Int { var f = f; f = G(f).v; let g = same(f); return g }
func s(_ f: @escaping (Int) -> Int) -> (Int) -> Int { func l() -> (Int) -> Int { same(f) }; return l() }
func t(_ f: @escaping (Int) -> Int) -> Int { same(f)(2) + G(f).v(3) }
func u(_ f: @escaping (Int) -> Int) throws -> (Int) -> Int { try fails(f) }
func v(_ f: @escaping (Int) -> Int) -> (Int) -> Int { call(f) { (l: @escaping (Int) -> Int) -> (Int) -> Int in l } }
func w(_ f: @escaping (Int) -> Int) -> (Int) -> Int { let g: (Int) -> Int = same; return g }
struct M { var o: ((Int) -> Int)?; var f: (Int) -> Int; func call() -> Int { f(1) } }
func x1(_ f: @escaping (Int) -> Int) -> (Int) -> Int { same(G(f).v) }
func x2(_ f: @escaping (Int) -> Int) -> G<(Int) -> Int> { G(G(f).v) }
func x3(_ f: @escaping (Int) -> Int) -> (Int) -> Int { let g = G(f); return g.v }
func x4(_ g: G<(Int) -> Int>) -> (Int) -> Int { g.v }
func x5(_ g: G<(Int) -> Int>) -> Int { g.v(2) + (g.w?(3) ?? 0) + g.w!(4) }
func x6(_ g: G<(Int) -> Int>) -> M { M(o: g.w, f: g.v) }
func x7(_ g: G<(Int) -> Int>) -> (Int) -> Int { same(g.v) }
func x8(_ g: inout G<(Int) -> Int>, _ f: @escaping (Int) -> Int) -> Int { g.v = f; g.w = f; g.w = g.v; g.v = g.w!; return g.v(1) }
func x9(_ m: M) -> G<(Int) -> Int> { var g = G(m.f); g.w = m.o; return g }
func y1(_ m: M) -> (Int) -> Int { m.o ?? same(m.f) }
func y2(_ g: G<(Int) -> Int>) -> (Int, (Int) -> Int) { (1, g.v) }
func y3(_ g: G<(Int) -> Int>) -> ((Int) -> Int)? { g.v }
func y4(_ g: G<(Int, (Int) -> Int)>) -> (Int, (Int) -> Int) { g.v }
func y5(_ g: G<(Int, (Int) -> Int)>) -> Int { g.v.1(g.v.0) }
func y6(_ a: [(Int) -> Int]) -> Int { a[0](1) + a.map { $0(2) }.reduce(0, +) }
func y7(_ a: [(Int) -> Int]) -> [(Int) -> Int] { a + [a[0], { $0 }] }
