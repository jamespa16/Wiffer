// Closures for types that split a tuple only partly, such as `() -> (T, Int)` for a pair T, and tuples of nothing.
final class R { var n = 1 }
struct S { var r: R }
struct F: Error {}
func t1<T>(_ f: () throws -> (T, Int)) rethrows -> T { try f().0 }
func t5<T, U>(_ f: () -> (T, U)) -> (T, U) { f() }
func t7<T>(_ f: () -> (T, (Int, T))) -> T { f().0 }
func t8<T>(_ f: () -> (Int, T, R)) -> T { f().1 }
func t9<T, U>(_ t: T, _ u: U, _ f: ((T, U), (U, T)) -> T) -> T { f((t, u), (u, t)) }
func u1<T>(_ t: T, _ f: @escaping ((T, Int)) -> (Int, T)) -> (Int, T) { let g = f; return g((t, 1)) }
func u2<T>(_ f: () -> ((), T)) { f() ; _ = f }
func u3<T>(_ t: T, _ f: (inout (T, Int)) -> (T, T)) -> (T, T) { var v = (t, 1); return f(&v) }
func t2<T>(_ t: T, _ f: ((T, T)) -> Int) -> Int { f((t, t)) }
func t3<T>(_ t: T, _ f: (T, (Int, T)) -> Int) -> Int { f(t, (1, t)) }
func t4<T>(_ f: () -> (Int, (T, Int))) -> T { f().1.0 }
func t6<T>(_ f: (T) -> (T, Int), _ t: T) -> T { f(t).0 }
func mk(_ i: Int) throws -> (Int, S) { if i > 3 { throw F() }; return (i, S(r: R())) }
func a1(_ x: (Int, S)) -> (Int, S) { t1({ (x, x.0) }) }
func a2(_ x: (Int, S)) -> Int { t2(x, { p in p.0.0 }) }
func a3(_ x: (Int, S)) -> Int { t2(x, { (p: ((Int, S), (Int, S))) -> Int in let q = p; return q.1.0 }) }
func a4(_ x: (Int, S)) -> Int { t3(x, { p, q in p.0 + q.1.0 }) }
func a5(_ x: (Int, S)) -> (Int, S) { t4({ (1, (x, x.0)) }) }
func a6(_ x: (Int, S)) -> ((Int, S), ()) { t5({ (x, ()) }) }
func a7(_ x: ((), Int)) -> ((), Int) { t1({ (x, 2) }) }
func a8(_ x: (Int, S)) -> (Int, S) { t6({ p in (p, 1) }, x) }
func a9(_ x: (Int, S)) -> (Int, S) { t6({ p in let q = (p, 1); return q }, x) }
func b1<V>(_ x: (Int, V)) -> (Int, V) { t1({ (x, 1) }) }
func b2(_ x: Int, _ y: ()) { t1({ (y, x) }) }
func b3(_ x: (Int, () -> Int), _ g: @escaping () -> Int) -> Int { t2((1, g), { $0.1.1() }) }
func b4(_ x: (Int, S), _ b: Bool) -> (Int, S) { t1({ if b { return (x, 3) }; return ((4, x.1), 5) }) }
func b5(_ x: Int?) -> Int? { t1({ (x, 1) }) }
func c1(_ i: Int) throws -> (Int, S) { try t1({ (try mk(i), try mk(i + 1).0) }) }
func c2(_ x: (Int, S)) -> ((Int, S), (S, Int)) { t5({ (x, (x.1, x.0)) }) }
func c3(_ x: (Int, S)) -> (Int, S) { t7({ (x, (2, x)) }) }
func c4(_ x: (Int, S), _ r: R) -> (Int, S) { t8({ (x.0, x, r) }) }
func c5(_ x: (Int, S), _ y: (R, (Int, Int))) -> (Int, S) { t9(x, y, { a, b in var c = a; c.0.0 = b.0.1.1; return c.0 }) }
func c6(_ x: (Int, S)) -> (Int, (Int, S)) { u1(x, { ($0.1, $0.0) }) }
func c7(_ x: (Int, Int)) -> (Int, (Int, Int)) { u1(x, { p in (p.0.0 + p.1, (p.0.1, 2)) }) }
func c8(_ x: (Int, S)) { u2({ ((), x) }) }
func c9() { u2({ ((), ()) }) }
func d1(_ x: (Int, S)) -> ((Int, S), (Int, S)) { u3(x, { p in p.0.0 += p.1; return (p.0, p.0) }) }
func d2(_ f: @escaping (Int) -> Int) -> (Int, (Int) -> Int) { t1({ ((1, f), 2) }) }
func d3(_ f: @escaping (Int) -> Int) -> (Int) -> Int { t5({ ((f, f), (1, f)) }).1.1 }
func d4<V>(_ v: V, _ b: Bool) -> (V, V) { t1({ if b { return ((v, v), 1) } else { return ((v, v), 2) } }) }
func d5(_ x: (a: Int, b: S)) -> (a: Int, b: S) { t1({ ((a: x.a, b: x.b), 4) }) }
func d6(_ x: (Int, S)?) -> (Int, S)? { t1({ (x, 1) }) }
func d7(_ x: [(Int, S)]) -> [(Int, Int)] { x.map { p in (p.0, p.0) } }
func d8(_ x: ((Int, Int), (Int, Int))) -> (Int, Int) { t9(x.0, x.1, { a, b in (a.0.0, b.0.1) }) }
func d9(_ x: (Int, S)) -> (Int, S) { func g() -> ((Int, S), Int) { (x, 3) }; return t1(g) }
func e1(_ x: ((), ())) -> ((), ()) { t1({ (x, 3) }) }
func vv() -> ((), ()) { let v: () = (); return (v, v) }
func sink<T>(_ t: T) {}
func id<T>(_ t: T) -> T { t }
struct W { var e: ((), ()) = vv(); var n = 1 }
func z1(_ x: ((), ())) { var y = x; y = id(x); sink(y); let z = y; sink(z) }
func z2(_ x: ((), ())) -> ((), ()) { let f = { x }; return f() }
func z3(_ x: ((), ((), ()))) -> ((), ((), ())) { let y = x; let f = { y.1 }; return ((), f()) }
func z4(_ w: inout W) -> ((), ()) { w.e = vv(); sink(w.e); return w.e }
func z5(_ x: ((), ())?) -> Bool { if let x { sink(x); return true }; return x == nil }
func z6(_ x: ()) { let f = { x }; f(); var y: ((), ()) = (x, x); y.0 = x; sink(y) }
func z7(_ x: ((), Int)) -> ((), Int) { var y = x; y.1 += 1; let f = { y }; return f() }
