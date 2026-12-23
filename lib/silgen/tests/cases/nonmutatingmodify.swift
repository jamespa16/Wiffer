final class Box { var n = 0; var s: String? = "a" }
struct R { let b: Box; var n: Int { get { b.n } nonmutating set { b.n = newValue } }; var s: String? { get { b.s } nonmutating set { b.s = newValue } }; subscript(i: Int) -> Int { get { b.n + i } nonmutating set { b.n = newValue } } }
protocol Q { var n: Int { get nonmutating set } }
extension R: Q {}
struct V: Q { var n: Int { get { 1 } nonmutating set {} } }
func f(_ r: R) { r.n += 1; r.s?.append("x"); r[2] += 3; g(&r.n) }
func g(_ i: inout Int) { i += 1 }
func h<T: Q>(_ q: T) { q.n += 1; g(&q.n) }
protocol Q2 { var n: Int { get nonmutating set }; var m: Int { get nonmutating set } }
func both(_ a: inout Int, _ b: inout Int) { a += 10; b += 20 }
func h2<T: Q2>(_ q: T) { var t = q; both(&t.n, &t.m); t = q }
