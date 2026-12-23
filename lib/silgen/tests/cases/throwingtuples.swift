// Elements of tuples whose other elements throw: what is alive by then is destroyed.
enum F: Error { case x }
struct S { var s = "", c = C(); init() {} }
class C { var s = "", k: C? = nil; var l: [S] = []; var u: S? = nil }
func tf<T: ~Copyable>(_ x: consuming T) throws(F) -> T { x }
func th<T: ~Copyable>(_ x: consuming T) throws -> T { x }
func two<T, U>(_ x: T, _ y: U) -> T { x }
func id<T>(_ x: T) -> T { x }
func many<T>(_ x: T..., y: C) -> T { x[0] }
struct K<T> { var v: T; init(_ x: T) { v = x } }
struct W<T> { var v: T, w: (T, String) }
typealias H = () throws -> S
func ra<X>(_ x: X, _ s: String) throws(F) -> X { (x, try tf(s)).0 }
func rb<X>(_ x: X, _ s: String) throws -> String { (x, try tf(s)).1 }
func rc<X>(_ x: X, _ s: String) throws -> X { (try th(x), try th(s), try th(x)).2 }
func rd<X>(_ x: X, _ s: String) throws -> (X, String) { ((x, s), try th(1)).0 }
func re<X>(_ x: X, _ s: String) throws -> X { ((x, s), try th(1)).0.0 }
func rf<X>(_ x: X, _ s: any Error) throws -> W<X> { W(v: x, w: (try th(x), try th("a"))) }
func rg<X>(_ x: X, _ s: any Error) throws -> any Error { (s, try th(x)).0 }
func rh(_ s: String) throws -> String { (s, try th(s)).0 }
func ri<X>(_ x: X, _ s: String) throws -> [(X, String)] { [(x, try th(s)), (try th(x), s)] }
func rj<X>(_ x: X, _ s: String) throws -> [String: X] { [s: x, try th(s): try th(x)] }
func rk<X>(_ x: X, _ y: X?) throws -> X { (y ?? x, try th(1)).0 }
func rl<X>(_ x: X, _ y: X?) throws -> X { let (a, _) = (x, try th(1)); return a }
func rm<X>(_ x: X, _ y: X?) throws { var a = x, n = 1; (a, n) = (x, try th(1)); _ = (a, try th(n)); _ = n }
func n1<X>(_ x: X, _ s: S, _ c: C, _ q: Bool) throws(F) {
  let a: X? = (x, try tf(c)).0; _ = a
  let b: X?? = (x, try tf(c)).0; _ = b
  let d: [X?] = [(x, try tf(c)).0, x]; _ = d
  switch ((x, try tf(c)).0 as X?, q) { case (let z?, true): _ = z; case (_, false): return; default: break }
  _ = two((x, try tf(c)).0 as X?, 1)
  var e: X? = nil; e = (x, try tf(c)).0; _ = e
}
func n2(_ s: S, _ c: C, _ q: Bool) throws { let h: () throws -> S = { S() }; _ = try tf({ try h() } as () throws -> S)(); let g: () throws -> S = try th(h); _ = g; var k = h; k = try th(h); _ = k }
func n3(_ s: S, _ c: C, _ q: Bool) throws { _ = (s, c).0; _ = (s.s, try th(c)).1; _ = ((s, c), q).0.0; _ = (c.l, q).0 }
func a1(_ h: @escaping H, _ q: Bool) throws { _ = try th((try th(h), q).0) }
func a2(_ h: @escaping H, _ q: Bool) throws { _ = id((id(h), q).0) }
func a3(_ h: @escaping H, _ q: Bool) throws { _ = id((h, q).0) }
func a4(_ h: @escaping H, _ q: Bool) throws { _ = K((id(h), q).0); _ = K((q, K(h).v).1) }
func a5(_ h: @escaping H, _ q: Bool) throws { let g: H = (id(h), q).0; _ = g; let k: H? = (id(h), q).0; _ = k; _ = [(id(h), q).0] }
func a6(_ h: @escaping H, _ q: Bool) throws -> H { (id(h), q).0 }
func b1(_ s: S, _ x: X1) throws { _ = [(s, try th(1)).0, s]; _ = many(s, (s, try th(1)).0, y: s.c) }
func b2(_ s: S, _ x: X1) throws { _ = ["a": (s, try th(1)).0]; _ = [(s.s, try th(1)).0: s] }
func b3<X>(_ s: S, _ x: X) throws { _ = [(x, try th(1)).0, x]; _ = many(x, (x, try th(1)).0, y: s.c); _ = ["a": (x, try th(1)).0] }
struct X1 { var k: any Error; init(_ e: any Error, _ s: S) throws { k = (e, try th(1)).0 } }
struct X2<X> { var k: X, l: X?; init(_ e: X, _ s: S) throws { k = (e, try th(1)).0; l = (e, try th(1)).0 } }
func c1<X>(_ x: X, _ q: Bool) throws { let a = (x, try th(1)).0; _ = a }
func c3<X>(_ x: X, _ q: Bool) throws { _ = id((x, try th(1)).0) }
func c4<X>(_ x: X, _ q: Bool) throws { _ = K((x, try th(1)).0) }
func c6<X>(_ x: X, _ q: Bool) throws { var c = x; c = (x, try th(1)).0; _ = c }
func c7<X>(_ x: X, _ q: Bool) throws { let f = { () throws -> X in (x, try th(1)).0 }; _ = f }
func c8<X>(_ x: X, _ q: Bool) throws { var c: X; c = (x, try th(1)).0; _ = c }
enum E<X> { case a(S), b(C, String), c(X), d((S, C)), e(X, C), f(() -> Int), g(Int)
  init(_ s: S, _ c: C, _ x: X, _ q: Bool) throws {
    self = .b((s, (try th(c))).1, "a"); self = .b(((c, (try th(s))).0, q).0, s.s); self = .a((s, 1).0); self = .a((c, (s, x)).1.0)
    self = .c((s, x).1); self = .d(((s, c), q).0); self = .e((x, try th(1)).0, (x, try th(c)).1); self = .f(({ 1 }, q).0); self = .g((1, s).0)
    var s = s, c = c, x = x; self = .d(((s, c), try th(x)).0); self = .b((s, c).1, (s.s, x).0); self = .e((s, x).1, (x, c).1); s = S(); c = C(); x = (x, x).1
  } }
