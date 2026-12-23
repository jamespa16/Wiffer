// Bases of members, unsafe accesses, and the names of deinitialisers.
struct G<T> { var v: T; init(_ v: T) { self.v = v }; func m() {} }
enum E<T> { case a(T), c; var some: T? { nil }; func f() {} }
final class H<T: ~Copyable> { var v: T; init(_ v: consuming T) { self.v = v } }
class C { var s = "", n = 1 }
struct S { var s = "", n = 1 }
struct N: ~Copyable { var n = C() }
func same<T>(_ x: T) -> T { x }
func a1<T>(_ a: (E<T>, T?)) { _ = a.0.some }
func a2<T>(_ a: (G<T>, T?)) { _ = a.0.v }
func a3<T>(_ a: (G<T>, T?)) { a.0.m() }
func a4<T>(_ a: ((G<T>, Int), T?)) { _ = a.0.0.v; _ = a.0.1; _ = same(a.0.0) }
func a5<T>(_ a: (G<T>, C)) { _ = a.1.s; _ = a.0.v }
func a6<T>(_ a: ((Int) -> T, G<T>)) { _ = same(a.1.v); _ = same(a.0) }
func a7<T>(_ b: (G<T>, T?)) { let a = b; _ = same(a.0.v); a.0.m() }
func a8<T>(_ b: (G<T>, T?)) { var a = b; _ = same(a.0.v); a.0.m(); a = b }
func a9<T>(_ b: G<(T, G<T>)>) { _ = same(b.v.1.v); b.v.1.m() }
func b1(_ h: H<C>, _ g: H<S>, _ k: H<N>, _ l: H<(Int, S)>) { h.v = C(); g.v = S(); k.v = N(); l.v = (1, S()); h.v.n = 1; g.v.n = 2; k.v.n = C(); l.v.1 = S(); _ = h.v; _ = g.v }
func b2<X>(_ h: H<X>, _ x: X) { h.v = x; _ = h.v }
func b3<X: ~Copyable>(_ h: H<X>, _ x: consuming X) { h.v = x }
