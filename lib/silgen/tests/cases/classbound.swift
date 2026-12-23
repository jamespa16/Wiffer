// Functions over parameters with a superclass, a class protocol, AnyObject.
class V { var n = 0 }; final class L: V {}
protocol P: AnyObject { var k: Int { get } }; extension L: P { var k: Int { 1 } }
func a<T: V>(_ v: T, _ f: (T) -> Int) -> Int { f(v) }
func b<T: P>(_ v: T, _ f: (T) -> Int) -> Int { f(v) }
func c<T: AnyObject>(_ v: T, _ f: (T) -> T) -> T { f(v) }
func d(_ g: (V) -> Int, _ h: (L) -> Int, _ i: @escaping (L) -> L) -> Int { a(V(), g) + a(L(), h) + b(L(), h) + c(L(), i).n }
func e<T: V, U>(_ v: T, _ u: U, _ f: @escaping (T, U) -> U) -> [(T) -> U] { [{ f($0, u) }] }
func f(_ g: @escaping (V, Int) -> Int) -> Int { e(V(), 1, g)[0](V()) }
struct S<T: V> { var f: (T) -> T; func g() -> (T) -> T { f } }
func h(_ s: S<L>) -> L { s.f(L()) }
func i(_ k: @escaping (L) -> L) -> S<L> { S(f: k) }
func j<T: V>(_ x: [T]) -> [Int] { x.map { $0.n } }
func l<T: V & P>(_ x: T, _ f: (T) -> Int) -> Int { f(x) }
func m(_ h: (L) -> Int) -> Int { l(L(), h) }
