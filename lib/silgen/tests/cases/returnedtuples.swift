// Tuples that closures return, whose elements are wanted in another abstraction.
struct S { var n = 1 }
class C { var n = 1 }
enum F: Error { case x }
func same<T>(_ x: T) -> T { x }
func f1<T, U>(_ x: () -> (T, U)) -> T { x().0 }
func f2<T>(_ x: (T) throws(F) -> (T, Int)) {}
func f3<T, U>(_ x: () -> ((T, U), Int)) {}
func f4<T>(_ x: () -> T) {}
func a1(_ x: @escaping (S) -> S, _ y: Int, _ q: Bool) { _ = f1 { (x, y) }; _ = f1 { (x, x) }; _ = f1 { (same(x), y) }; _ = f1 { ({ (p: S) -> S in p }, y) }; _ = f1 { (q ? x : x, y) } }
func a2(_ x: @escaping () -> (S) -> S, _ z: S.Type) { f3 { ((x, 1), 2) }; f3 { ((z, x), 2) }; f3 { ((x, x), 2) }; f4 { (x, 1) }; f4 { ((x, z), 1) } }
func a3(_ x: @escaping (S) -> S, _ t: ((S) -> S, Int), _ u: (((S) -> S)?, S.Type)) { _ = f1 { t }; _ = f1 { u }; f3 { (t, 1) }; f3 { (u, 1) }; f4 { t }; f4 { u }; _ = f1 { (t.0, u.0) }; _ = f1 { (x, nil as Int?) as (((S) -> S)?, Int?) } }
func a4(_ x: @escaping (S) throws -> S, _ g: @escaping () throws -> (S) -> S) throws { _ = f1 { () -> ((S) throws -> S, Int) in (x, 1) }; let k = { () throws -> ((S) -> S, C) in (try g(), C()) }; _ = same(k); _ = try same(k)() }
