// Wrong lines among classes with generic and inherited initializers.
class A<T> { var t: T; init(_ t: T) { self.t = t }; init<U: Collection>(u: U, f: (U.Element) -> T) where U.Element: Equatable { t = f(u.first!) } }
class B: A<Int> { }
class C: A<Int> { let k: Int; init(k: Int) { self.k = k; super.init(k) } }
class D: C { }
class E<V>: A<[V]> { var v: V? }
func w1() { _ = B(u: 1, f: { $0 }) }  // ! no way to call this with arguments of type (Swift.Int, (_) -> _)
func w2() { _ = B(u: [1], f: { "\($0)" }) }  // ! no way to call this with arguments of type ([Swift.Int], (_) -> Swift.String)
func w3() { _ = C(u: [1], f: { $0 }) }  // ! no way to call this with arguments of type ([Swift.Int], (_) -> _)
func w4() { _ = D(u: [1], f: { $0 }) }  // ! no way to call this with arguments of type ([Swift.Int], (_) -> _)
func w5() { _ = E<Int>(u: [1], f: { $0 }) }  // ! no way to call this with arguments of type ([Swift.Int], (_) -> _)
func w6() { _ = E(u: [1], f: { [$0] }) }
func w7() { _ = E<Int>([[1]]) }  // ! no way to call this with arguments of type ([[Swift.Int]])
struct NoEq {}
func w8() { _ = B(u: [NoEq()], f: { _ in 1 }) }  // ! no way to call this with arguments of type ([inheriting3.NoEq], (_) -> Swift.Int)
func w9() { let _: E<String> = E(u: [1], f: { [$0] }) }  // ! cannot convert value of type 'inheriting3.E<Swift.Int>' to specified type 'inheriting3.E<Swift.String>'
class F: B { override init<U: Collection>(u: U, f: (U.Element) -> Int) where U.Element: Hashable { super.init(u: u, f: f) } }  // ! 'init(u:f:)' does not override any member of its superclass
class G: B { init<U: Collection>(u: U, f: (U.Element) -> Int) where U.Element: Equatable { super.init(1) } }  // ! overriding declaration requires an 'override' keyword
class H: B { override init<U: Collection>(u: U, f: (U.Element) -> Int) { super.init(1) } }
class I: B { convenience init(z: Int) { self.init(u: [z], f: { $0 + 1 }); t += 1 } }
class J: B { convenience init(z: Int) { self.init(u: z, f: { $0 }) } }  // ! no way to call this with arguments of type (Swift.Int, (_) -> _)
struct S { func callAsFunction(_ x: Int) -> Int { x }; mutating func callAsFunction(add: Int) { } }
func x1() { let s = S(); s(add: 1) }  // ! no way to call this with arguments of type (Swift.Int)
func x2() { var s = S(); s(add: 1); _ = s(1); s(1); s = S() }
func x3() { S()(add: 1) }  // ! no way to call this with arguments of type (Swift.Int)
func x4(_ s: S) { s(add: 1); _ = s(2) }  // ! no way to call this with arguments of type (Swift.Int)
func x5(_ s: inout S) { s(add: 1); let f = { s(add: 2) }; f() }
struct Q { var s = S(); func m() { s(add: 1) }; mutating func n() { s(add: 1); self.s(add: 2) }; let k = S(); mutating func o() { k(add: 1) } }  // ! no way to call this with arguments of type (Swift.Int) | no way to call this with arguments of type (Swift.Int)
func y1<T: Collection>(_ p: T = [1], _ q: (T.Element) -> Void = { _ in }) {}
func y2<T: Collection>(_ p: T = 1) {}  // ! cannot convert value of type 'Swift.Int' to default argument type 'A'
func y3<T>(_ p: T = 1, _ q: T) {}  // ! cannot convert value of type 'Swift.Int' to default argument type 'A'
func y4<T>(_ p: T = 1, _ q: [T] = []) {}  // ! cannot convert value of type 'Swift.Int' to default argument type 'A'
