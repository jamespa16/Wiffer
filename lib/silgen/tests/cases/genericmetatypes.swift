// Metatypes in generic types: thin where they are named, thick where they are stored.
struct S { var n = 1 }
class C { var n = 1 }
enum F: Error { case x }
struct G<T> { var v: T; init(_ v: T) { self.v = v } }
class Q<T> { var v: T; let w: T; init(_ v: T) { self.v = v; w = v } }
enum E<T> { case a(T), b(T, Int), c }
func same<T>(_ x: T) -> T { x }
func set<T>(_ x: inout T, _ y: T) { x = y }
func use(_ x: S.Type) {}
func pair<T, U>(_ x: T, _ y: U) -> (T, U) { (x, y) }
func a1(_ x: S.Type, _ g: G<S.Type>, _ q: Q<S.Type>, _ e: E<S.Type>) { _ = same(g.v); use(g.v); use(q.v); use(q.w); _ = same(q.w); let k = g.v; _ = k; q.v = x; var g = g; g.v = x; _ = g; switch e { case .a(let z): use(z); case .b(let z, _): use(z); case .c: break } }
func a2(_ x: @escaping (S.Type) -> Int, _ y: S.Type) { _ = same(x); _ = same(x)(y); _ = [x][0](y); _ = [y][0]; _ = pair(y, 1).0; _ = pair(y, x) }
func a3(_ y: C.Type, _ g: G<C.Type>) { _ = same(y); _ = g.v; _ = same(g.v) }
func a4(_ y: S.Type, _ g: G<S.Type?>, _ h: G<(S.Type, Int)>) { _ = same(y as S.Type?); _ = g.v; _ = same(g.v); _ = h.v; _ = h.v.0; use(h.v.0); _ = same(h.v) ; use(g.v!) }
func a5(_ y: S.Type) { var y = y; set(&y, y); _ = y; var z: (S.Type, Int) = (y, 1); set(&z, z); set(&z.0, y); _ = z; var w: S.Type? = y; set(&w, w); set(&w!, y); _ = w }
func a6(_ y: @escaping (S.Type) throws(F) -> S.Type, _ g: G<(S.Type) -> S.Type>) { _ = same(y); _ = same(g.v)(S.self); _ = g.v(S.self) }
