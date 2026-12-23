struct S { var n = 1 }
struct G<T> { var v: T; init(_ v: T) { self.v = v } }
class R<T> { var v: T; let w: T; init(_ v: T) { self.v = v; w = v }; subscript(_ i: Int) -> T { get { v } set { v = newValue } } }
typealias H = (Int) -> Int
typealias J = () -> S
func same<T>(_ x: T) -> T { x }
func a1(_ x: G<H>) { _ = x.v(1) }
func a2(_ q: R<G<H>>) { _ = q[1].v(1) }
func a3(_ q: R<G<H>>) { _ = q.w.v(1) }
func a4(_ x: G<H>) { _ = same(x).v(1) }
func a5(_ g: G<G<H>>) { _ = g.v.v(1) }
func a6(_ x: G<H>) { var y = x; _ = y.v(1); y = x }
func a7(_ q: R<G<H>>) { _ = q.v.v(1) }
func b1(_ x: G<J>) { _ = x.v() }
func b2(_ q: R<G<J>>) { _ = q[1].v() }
func b3(_ q: R<G<J>>) { _ = q.w.v() }
func b4(_ x: G<J>) { _ = same(x).v() }
func b5(_ q: R<G<J>>) { let s: S? = q[1].v(); _ = s }
func b6(_ q: R<G<J>>) { var q = q; let s: S? = q[1].v(); _ = s; q = same(q) }
struct W { var g: G<J> { G({ S() }) }; subscript(_ i: Int) -> G<H> { G({ $0 }) }; var s: G<J> { get { G({ S() }) } set { } } }
class K { var g: G<J> { G({ S() }) }; var s: G<J> { get { G({ S() }) } set { } }; var o: G<J?> { get { G({ S() }) } set { } }; var t: G<(H, S)> { get { G(({ $0 }, S())) } set { } } }
func c1(_ w: W) { _ = w.g.v(); _ = w[1].v(1); _ = w.s.v() }
func c2(_ w: W) { var w = w; _ = w.g.v(); _ = w[1].v(1); _ = w.s.v(); w = same(w) }
func c3(_ k: K) { _ = k.g.v(); _ = k.s.v(); _ = same(k).g.v(); _ = same(k).s.v(); _ = k.o.v?(); _ = k.o.v!(); _ = k.t.v.0(1); _ = k.t.v }
func c4(_ k: K, _ q: R<G<G<H>>>) { let f = k.g.v; let g = k.s.v; _ = (f, g); let h = q[1].v.v; _ = h; _ = q[1].v.v(1); k.s = q[1].v.v(1) == 1 ? k.s : k.g }
