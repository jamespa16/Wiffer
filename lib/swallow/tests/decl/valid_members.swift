protocol P { associatedtype A; associatedtype B: P; func a() -> A; func b() -> B }
struct I: P { func a() -> Int { 1 }; func b() -> I { self } }
func f1<T: P, U>(_ t: T, _ u: U) where T.A == U { let x: T.A = u; let y: U = t.a(); let z: [T.A] = [x, y]; _ = z; let w: (T.A, U) = (y, x); _ = w }
func f2<T: P>(_ t: T) where T.B == I { let x: T.B = t.b(); _ = x.a() + 1; let y: T.B.A = 3; let z: T.B.B.A = y; _ = z; _ = T.B(); _ = T.B.self; let g = { (q: T.B.A) -> T.B in I() }; _ = g(2) }
func f3<T: P, U: P>(_ t: T, _ u: U) where T.A == U.B, U.B: P { let x: T.A = u.b(); let y: U.B = t.a(); let z: T.A.A = x.a(); let w: U.B.A = z; _ = (y, w) }
func f4<T, U>(_ t: T, _ u: U) where T == U { let x: T = u; let y: U = t; let z: [T] = [x, y]; let w: [U] = z; _ = w }
extension P where A == Int, B == Self { func g() -> A { let x: A = 1; let y: B = self; let z: Self = b(); let w: B.A = y.a() + z.a(); return x + w }; typealias Al = [A]; func h() -> Al { let x: Al = [1]; let y: Self.Al = x; let z: B.Al = y; return z } }
struct W<T> { typealias L = [T]; typealias M<X> = (T, X); struct N { var t: T }; enum E { case a(T) }; static func s(_ t: T) -> T { t } }
extension W where T == String { func g() -> L { let x: L = ["a"]; let y: M<Int> = ("b", 1); let z: N = N(t: "c"); let e: E = .a("d"); let e2 = E.a("x"); let v: W = W(); let w: Self = v; _ = (e, e2, w); return x + [y.0, z.t, Self.s("e"), W.s("f"), W<T>.s("g")] } }
class Q<T> { var t: T; required init(_ t: T) { self.t = t } }
extension Q where T == Int { func g() -> Self { let x: Self = self; let y: Q = x; let z: Q<T> = y; _ = z; return x }; func h() -> Int { let x: Q<T> = Self(3); let y: T = x.t; let c: (T) -> T = { $0 + 1 }; return c(y) } }
class R: Q<Int> { func k() -> Int { let x: Q<Int> = self; return x.h() + g().t } }
func f5<T>(_ x: T, _ y: Any) where T == Int { let a = y as? T; let b = y is [T]; switch y { case let z as T: _ = z + 1; case is T.Type: break; default: break }; for i: T in [1, 2] { _ = i + 1 }; _ = (a ?? 1, b); let (p, q): (T, T?) = (1, nil); _ = (p, q); lazy var l: T = 3; _ = l; var c: T { 4 }; _ = c; func lf(_ t: T) -> T { let u: T = t + 1; return u }; _ = lf(2) }
func f6<S: Sequence>(_ s: S) -> [S.Element] where S.Element == (Int, String) { var out: [S.Element] = []; for x: S.Element in s { out.append((x.0 + 1, x.1)) }; let c: S.Element = (1, "a"); out.append(c); return out }
func f7<E: Error, T>(_ f: () throws(E) -> T) -> T? where E == Never { let r: Result<T, E> = .success(f()); switch r { case .success(let t): return t } }
