struct S { var n = 1 }
struct G<T> { var v: T; init(_ v: T) { self.v = v } }
class R<T> { var v: T; let w: T; init(_ v: T) { self.v = v; w = v }; subscript(_ i: Int) -> T { get { v } set { v = newValue } } }
typealias H = (Int) -> Int
func same<T>(_ x: T) -> T { x }
func a1(_ r: R<H>) { _ = r.w(1) }
func a2(_ r: R<H>) { _ = r.v(1) }
func a3(_ r: R<H>) { _ = same(r).w(1) }
func a4(_ r: R<H>) { _ = same(r).v(1) }
func a5(_ r: R<R<H>>) { _ = r.w.w(1) }
func a6(_ r: R<R<H>>) { _ = r.v.w(1) }
func a7(_ r: R<R<H>>) { _ = r.w.v(1) }
func a8(_ x: G<R<H>>) { _ = x.v.w(1); _ = x.v.v(1) }
func a9(_ x: G<R<H>>) { var x = x; _ = x.v.w(1); _ = x.v.v(1); x = same(x) }
func b1(_ x: R<() -> S>) { let s = x.w(); _ = s }
func b2(_ x: R<G<H>>) { _ = x.w.v(1); _ = x.v.v(1) }
func c1(_ r: R<(Int, H)>) { r[2] = r.v }
func c2(_ r: R<(Int, H)>) { r[1] = r.w }
func c3(_ r: R<(Int, H)>) { r[1] = (1, { $0 }) }
func c4(_ r: R<(Int, H)>) { r.v = r[2] }
func c5(_ r: R<(Int, H)>) { r[1] = r[2] }

func c7(_ r: R<(Int, H)>, _ x: (Int, H)) { r[1] = x; r.v = x; var y = x; r[2] = y; y = x }
class K { var u: G<(Int, H)> { G((1, { $0 })) }; var o: G<H?> { G(nil) }; var m: G<S.Type> { G(S.self) }; var t: G<(H, S)> { get { G(({ $0 }, S())) } set { } } }
func d1(_ k: K) { _ = k.t.v }
func d2(_ k: K) { _ = k.t.v.0(1) }
func d3(_ k: K) { _ = k.t.v.0; _ = k.t.v.1; let a = k.t.v; _ = a }
func c6(_ r: R<(Int, H)>, _ k: K) { r.v = r.w; r[1] = same(r.v); r[1] = same(r)[1]; r.v = k.u.v; _ = k.o.v; _ = k.m.v; _ = k.u.v }
