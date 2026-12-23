// Results that stay as they are stored, and where they go before their accesses end.
enum F: Error { case x }
struct S { var n = 1 }
class C { var n = 1 }
class Q<T> { var v: T; init(_ v: T) { self.v = v }; var c: T { get { v } set { v = newValue } }; subscript(_ i: Int) -> T { v } }
func same<T>(_ x: T) -> T { x }
func f<T, U>(_ t: T, _ u: (U) -> T) {}
func g<T, U>(_ t: T, _ u: (U?) -> T) {}
typealias H = (Int) -> Int
func b1(_ x: H?) { f(nil, { (p: S) -> H? in x! }) }
func b2(_ x: H?) { f(x, { (p: S) in x! }) }
func b3(_ x: H?) { f(nil, { (p: S) in x }) }
func b4(_ x: H?) { f(nil, { (p: S) in nil as H? }) }
func b5(_ x: H?) { f(x, { (p: S) -> H? in x }) }
func b6(_ x: @escaping H) { f(x, { (p: S) in x }) }
func b7(_ x: Int?) { f(nil, { (p: S) in x! }) }
func c1(_ q: Q<(Int, H)>, _ r: Q<H>, _ m: Q<(S.Type, Int)>) { _ = same(q.c); _ = same(q[1]); _ = same(r.c); _ = same(r[1]); _ = same((r.c, 1).0); _ = same((q.c, 1).0); _ = same(q.v); _ = Q(q.c); _ = Q(r.c); _ = same(m.c); _ = same((m.v, 1).0) }
func c2(_ y: (H, S), _ q: Q<(Int, H)>) { _ = same((y, 1).0); let k = (y, 1).0; _ = same((k, 2).0); _ = same((same(y), 1).0); _ = same((same(q).c, 1).0); _ = same((q.v.1, 1).0); q.c = (q[1], 1).0; q.v = (q.c, 2).0 }
