protocol V { func visit<T: V>(_ x: T, _ n: Int) -> T; func gen<S: Sequence>(_ s: S) where S.Element == Int; associatedtype E; func e<U>(_ e: E, _ u: U) -> U }
struct A: V { func visit<T: V>(_ x: T, _ n: Int) -> T { x }; func gen<S: Sequence>(_ s: S) where S.Element == Int {}; func e<U>(_ e: Int, _ u: U) -> U { u } }
struct B<X>: V { var x: X; func visit<T: V>(_ x: T, _ n: Int) -> T { x }; func gen<S: Sequence>(_ s: S) where S.Element == Int {}; func e<U>(_ e: X, _ u: U) -> U { u } }
class C { func f(_ x: C) -> C? { nil }; func g(_ x: D) {}; init(a: Int) {}; func h() -> C { self } }
class D: C { override func f(_ x: C) -> C { x }; override func g(_ x: C) {}; init?(b: Int) { super.init(a: b) }; override func h() -> D { self } }
class G<T> { func t(_ x: T) -> T { x }; var p: T; init(p: T) { self.p = p } }
class H: G<Int> { override func t(_ x: Int) -> Int { x + 1 } }
func use(_ g: G<Int>) -> Int { g.t(2) }
