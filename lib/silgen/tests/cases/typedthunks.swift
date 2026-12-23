// Functions with typed errors as witnesses and as arguments of another abstraction.
protocol P { associatedtype X: Error; associatedtype V; func f<E: Error>(_ g: (V) throws(E) -> Void) throws(E); func h(_ v: V) throws(X) }
struct A: P { func hh() {}; func f<E: Error>(_ g: (Int) throws(E) -> Void) throws(E) { try g(1) }; func h(_ v: Int) throws(Er) { throw .a } }
struct B<XX: Error, V>: P { let x: XX; let v: V; func f<E: Error>(_ g: (V) throws(E) -> Void) throws(E) { try g(v) }; func h(_ v: V) throws(XX) { throw x } }
enum Er: Error { case a, b(String) }
class C<T, X: Error> { func f(_ t: T) throws(X) -> T { t }; func g<E: Error>(_ t: T, _ k: (T) throws(E) -> T) throws(E) -> T { try k(t) } }
class D: C<Int, Er> { override func f(_ t: Int) throws(Er) -> Int { throw .b("x") } }
func u<Q: P>(_ q: Q, _ v: Q.V) throws(Q.X) { try q.f { (x) throws(Q.X) in try q.h(x) }; try q.h(v) }
func m() -> Int { do { try u(A(), 1) } catch { switch error { case .a: return 1; case .b(let s): return s.count } }; do { try u(B(x: Er.a, v: "s"), "") } catch { return 2 }; let c: C<Int, Er> = D(); do { return try c.f(1) + c.g(2) { (x) throws(Er) in x } } catch { return 3 } }
func w<T, E: Error>(_ t: T, _ f: (T) throws(E) -> T) throws(E) -> T { try f(t) }
func z() throws -> Int { try w(1) { if $0 > 1 { throw Er.a }; return $0 } + w(2) { $0 } }
protocol PP { associatedtype X: Error; func k(_ s: String) throws(X) -> String }
struct AA: PP { func k(_ s: String) throws(Er) -> String { throw .b(s) } }
struct AB: PP { func k(_ s: String) -> String { s } }
struct AC: PP { func k(_ s: String) throws -> String { s } }
func pp<Q: PP>(_ q: Q) throws(Q.X) -> String { try q.k("a") }
func ppp() -> Int { ((try? pp(AA())) ?? "").count + pp(AB()).count + ((try? pp(AC())) ?? "").count }
