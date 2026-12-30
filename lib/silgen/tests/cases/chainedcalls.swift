struct S { var n = 1 }
class C { var n = 1 }
struct G<T> { var v: T; init(_ v: T) { self.v = v } }
class R<T> { var v: T; let w: T; init(_ v: T) { self.v = v; w = v }; subscript(_ i: Int) -> T { get { v } set { v = newValue } } }
struct X { var c: C; var p: any P }
protocol P {}
enum E<T> { case a(T), b(T, Int), c; }
enum D { case d(C?), e(Int) }
typealias H = (Int) -> Int
func same<T>(_ x: T) -> T { x }
func set<T>(_ x: inout T, _ y: T) { x = y }
func a1(_ x: G<H>, _ r: R<H>, _ q: R<G<H>>, _ g: G<G<H>>, _ o: H?) { _ = x.v(1); _ = r.w(1); _ = r.v(1); _ = q[1].v(1); _ = q.w.v(1); _ = g.v.v(1); _ = same(x).v(1); _ = same(r).w(1); _ = o?(1); var y = x; _ = y.v(1); y = x; _ = q.v.v(1) }
func a2(_ r: R<(Int, H)>, _ x: S.Type) { var n = 1, v = (1, 2); set(&n, r.w.0); set(&v.1, r.w.0); r[2] = r.v; r[1] = r.w; r[1] = (1, { $0 }); r.v = r[2]; let e: E<S.Type> = E.a(same(x)); _ = e; let f = E.b(same(x), 1); _ = f; let h: H = r.w.1; _ = h }
func a3(_ x: X, _ c: C, _ p: any P) { let a = D.d((x, c).1), b = D.d((p, c).1); let k = D.e((p, 1).1); _ = (a, b, k) }
func a4(_ q: R<G<(H?, S)>>) { _ = q[1].v.0; _ = q[1].v.0?(1); _ = q.w.v.0!(1); let (a, b) = q.w.v; _ = (a, b) }
