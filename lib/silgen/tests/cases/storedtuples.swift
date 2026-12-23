// Tuples with functions in arrays, metatypes as optional results, and `x!` that is ignored.
struct S { var n = 1 }
class C { var n = 1 }
enum F: Error { case x }
protocol P {}
extension S: P {}
struct G<T> { var v: T; init(_ v: T) { self.v = v } }
typealias H = (Int) -> Int
func same<T>(_ x: T) -> T { x }
func f<T, U>(_ t: T, _ a: (T) -> T?, _ b: (U) -> G<T>, _ u: U) {}
func a1(_ y: (H, S), _ z: [(H, S)]) { var z = z; z[0] = (y.0, same(z[0].1)); z[0] = y; z[0] = (y.0, y.1); z = [(y, 1).0, same(z)[0]]; var k: [(H, S)?] = [y]; k[0] = y; k[0] = (y.0, y.1) }
func a2(_ x: S.Type, _ y: Int) { f(x, { p in x }, { p in G(x) }, 1); f(x, { p in (x, 1).0 }, { p in G(p) }, x); f(x, { p in same(x) }, { p in G(same(p)) }, x); f(x, { p in nil }, { p in G(S.self) }, x) }
func a3(_ z: [(any P) -> any P], _ w: [H]) { _ = [G(same(z)[0]).v]; _ = G(z[0]).v; _ = same(G(same(z)[0]).v); _ = same(G(w[0]).v); let k = G(w[0]).v; _ = k; let l = G(z[0]).v; _ = l }
func a4(_ y: S?, _ g: G<Int>?, _ h: G<C>?) { var g = g, h = h, y = y; _ = g!; _ = h!; _ = y!; _ = y!.n; _ = g!.v; _ = h!.v; _ = h!.v.n; g = nil; h = nil; y = nil }
