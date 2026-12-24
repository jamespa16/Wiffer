struct S5 { init(name: String) {} }
enum E5 { case foo(S5)
  static func foo(_ name: String) -> E5 { return .foo(S5(name: name)) } }
func tf() throws {}
func ta<T>(_ value: T, body: () throws -> Void) rethrows {}
func tt() { ta(tf) { } }
func fn1(_ fn: (((inout Int)), Int) -> ()) { var value = 0; fn(&value, 0) }
func vv() { let (a): Int = 3; _ = a }
var (g3): Int = 4
struct MyType<A, B> { init(a: A, b: B) {} }
class GC<T> { typealias TA<U> = MyType<T, U>
  func t1(t: T) { _ = TA<Int>(a: t, b: 1); _ = TA(a: t, b: 2) } }
struct Claws<P> { struct Fangs<Q> { init() {} } }
struct Puppy {}
struct Kitten {}
func pets<T>(fur: T) -> Claws<Kitten>.Fangs<T> { Claws<Kitten>.Fangs<T>() }
func requiresError<E: Error>(_ e: E.Type) {}
struct HS { subscript<E>(_: E.Type) -> Int { get throws(E) { requiresError(E.self); return 0 } } }
func inf<E>(_ b: () throws(E) -> Void) { requiresError(E.self) }
class BA { init() {}; @available(*, unavailable) func bad() {}; @available(*, unavailable) var p: Int { 1 } }
class SA: BA { func bad() {}; var p: Int { 2 } }
struct Bar {}
struct Foo { func reg(_ c: @escaping ([Bar]) -> Void) {} }
protocol BaseProtocol { typealias Closure = () -> Void; init(closure: @escaping Closure) }
struct Bs<V>: BaseProtocol { private let closure: Closure; init(closure: @escaping Closure) { self.closure = closure } }
class Base {}
protocol P8 {}
protocol Q8 {}
class D8: Base, P8, Q8 {}
func f(_: Base & P8) {}
func g(_: Base) {}
func h(_: P8 & Q8) {}
func t() { f(D8()); g(D8()); h(D8()) }
typealias BP = Base & P8
class D9: BP {}
func i(_ x: D9) { f(x); let y: any Base & P8 = x; g(y) }
protocol FactoryPattern { init(factory: @autoclosure () -> Self) }
extension FactoryPattern { init(factory: @autoclosure () -> Self) { self = factory() } }
extension FactoryPattern { init(other: Self) { self = other } }
final class FinalFactory: FactoryPattern {
  init(_string: String) {}
  convenience init(string: String) { self.init(factory: FinalFactory(_string: string)) }
  convenience init(s: String) { self.init(other: FinalFactory(_string: s)) }
}
class FF: FactoryPattern {
  required init(_string: String) {}
  convenience init(string: String) { self.init(factory: Self(_string: string)) }
}
class C1 { func a() -> Self { [self][0] } }
class C2 { func a() -> Self { let q = [self]; return q[0] } }
class C3 { func a(_ i: Int) -> Self { let q: [Self] = [self]; return q[i] } }
class C4 { func a() -> Self? { let q: [Self] = [self]; return q.first } }
class C5 { func a() -> Self { func l(_ z: Self) -> [Self] { [z] }; return l(self)[0] } }
class C6 { func a() -> Self { func l(_ z: Self) -> [Self] { [z] }; let u = l(self); return u[0] } }
class C9 { func a() -> Self { let q: (Self, Int) = (self, 1); return q.0 } }
class C10 { func a() -> Self { let q: [Int: Self] = [1: self]; return q[1]! } }
class C11 { func a() -> Self { func l(_ z: Self) -> Self { z }; return l(self) } }
