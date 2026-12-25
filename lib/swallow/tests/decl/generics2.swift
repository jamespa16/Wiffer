protocol P { associatedtype A; var a: A { get }; func f(_ x: A); static func s() -> Self; init() }
extension P { func ext() -> A { a }; static func st() -> Self { Self() }; func opt() -> Self? { self } }
struct X: P { var a: Int { 1 }; func f(_ x: Int) {}; static func s() -> X { X() }; init() {} }
struct Y: P { var a: String { "" }; func f(_ x: String) {}; static func s() -> Y { Y() }; init() {} }
struct G<T: P> { var t: T; init(_ t: T) { self.t = t }; func m<U>(_ u: U) -> (T, U) where U: P, U.A == T.A { (t, u) } }
extension G where T.A == Int { func only() -> Int { t.a } ; init(int: T) { t = int } }
class Ba { required init() {}; func m() -> Self { self }; class func cm() -> Self { Self() } }
class De: Ba { var z = 1; override func m() -> Self { self } }
func a1<T: P>(_ t: T) { t.f(1) }  // ! no way to call this with arguments of type (Swift.Int)
func a2<T: P>(_ t: T) { t.f(t.a); let _: Int = t.a }  // ! cannot convert value of type 'A.A' to specified type 'Swift.Int'
func a3<T: P, U: P>(_ t: T, _ u: U) { t.f(u.a) }  // ! no way to call this with arguments of type (B.A)
func a4<T: P, U: P>(_ t: T, _ u: U) where T.A == U.A { t.f(u.a); u.f(t.a); _ = G(t).m(u) }
func a5() { _ = G(X()).m(Y()) }  // ! no way to call this with arguments of type (generics2.Y)
func a6() { _ = G(X()).only(); _ = G(Y()).only() }  // ! value of type 'generics2.G<generics2.Y>' has no member 'only'
func a7() { _ = G(int: X()); _ = G(int: Y()) }  // ! cannot call value of non-function type '_'
func a8<T: P>(_ t: T) { _ = G(t).only() }  // ! value of type 'generics2.G<A>' has no member 'only'
func a9<T: P>(_ t: T) -> G<T> { G(int: t) }  // ! cannot call value of non-function type '_'
func b1<T>(_ t: T) { _ = G(t) }  // ! cannot call value of non-function type '_'
func b2(_ p: any P) { p.f(1) }  // ! value of type 'generics2.P' has no member 'f'
func b3(_ p: any P) { let x = p.a; p.f(x) }  // ! value of type 'generics2.P' has no member 'f'
func b4(_ p: any P) { let _: Int = p.a; let _: any P = p.opt()! }  // ! cannot convert value of type 'Any' to specified type 'Swift.Int'
func b5(_ p: any P) { _ = G(p) }  // ! cannot call value of non-function type '_'
func b6(_ p: (any P).Type) { _ = p.s() }  // ! type 'generics2.P' has no member 's'
func b7(_ p: any P.Type) { let x = p.s(); let y = p.init(); let _: X = x; _ = y }  // ! cannot convert value of type 'generics2.P' to specified type 'generics2.X'
func b8() { let x: X = .st(); let y: Y = X.st(); _ = (x, y) }  // ! cannot convert value of type 'generics2.X' to specified type 'generics2.Y'
func b9<T: P>(_: T.Type) -> T { T.st() }
func c1() { let _: X = b9(Y.self); let _: X = b9(X.self) }  // ! cannot convert value of type 'generics2.Y' to specified type 'generics2.X'
func c2<T: P>(_: T.Type) -> T { X() }  // ! cannot convert value of type 'generics2.X' to return type 'A'
func c3<T>(_ t: T) -> T { let u: T = t; return u as! X }  // ! cannot convert value of type '<<error type>>' to return type 'A'
func c4<T: P>() -> T.A { T().a }  // ! generic parameter 'T' is not used in function signature
func c5() { let _: Int = c4(); _ = c4() }  // ! cannot convert value of type '<<error type>>' to specified type 'Swift.Int' | failed to produce a type for this expression
func c6<T: P>(_ x: T.A) -> T { T() }
func c7() { let _ = c6(1); let _: X = c6(1); let _: X = c6("") }  // ! cannot convert value of type '<<error type>>' to specified type 'generics2.X' | pattern cannot match values of type '<<error type>>'
func c8(_ b: Ba) { let _: De = b.m(); let _: De = De.cm(); let _: De = type(of: b).cm() }  // ! cannot convert value of type 'generics2.Ba' to specified type 'generics2.De' | cannot convert value of type 'generics2.Ba' to specified type 'generics2.De'
func c9(_ d: De) { let b: Ba = d; b.z = 1; (b as! De).z = 2; (b as De).z = 3 }  // ! cannot convert value of type 'generics2.Ba' to type 'generics2.De' in coercion | value of type 'generics2.Ba' has no member 'z'
func d1(_ d: [De]) { let b: [Ba] = d; let e: [De] = b; _ = e }  // ! cannot convert value of type '[generics2.Ba]' to specified type '[generics2.De]'
func d2(_ f: (Ba) -> De) { let g: (De) -> Ba = f; let h: (Ba) -> De = g; _ = h }  // ! using non-escaping function in a context expecting an '@escaping' closure
func d3<T: Ba>(_ t: T) -> T { let u: T = t.m(); let v: T = Ba(); _ = v; return u }  // ! cannot convert value of type 'generics2.Ba' to specified type 'A'
func d4<T: Ba>(_ t: T.Type) -> T { t.init() }
func d5() { let _: De = d4(Ba.self); let _: Ba = d4(De.self) }  // ! cannot convert value of type 'generics2.Ba' to specified type 'generics2.De'
func d6<T, U>(_ t: T, _ u: U) { let _: U = t; let _ = t as! U; let _ = t as U }  // ! cannot convert value of type 'A' to specified type 'B' | pattern cannot match values of type '<<error type>>'
func d7<T: Equatable>(_ t: T, _ u: T) -> Bool { t == u && t == 1 }  // ! operator '==' cannot be applied to operands of type 'A' and 'Swift.Int'
func d8<T: Equatable, U: Equatable>(_ t: T, _ u: U) -> Bool { t == u }  // ! operator '==' cannot be applied to operands of type 'A' and 'B'
func d9(_ x: any Equatable, _ y: any Equatable) -> Bool { x == y }  // ! operator '==' cannot be applied to operands of type 'Swift.Equatable' and 'Swift.Equatable'
func e1<T: Comparable>(_ x: [T]) -> [T] { x.sorted() }
func e2() { _ = e1([X()]); _ = [X()].sorted(); _ = [1, 2].contains("a") }  // ! no way to call this with arguments of type () | no way to call this with arguments of type (Swift.String) | no way to call this with arguments of type ([generics2.X])
extension Array where Element: P { func ps() -> [Element.A] { map(\.a) } }
func e3() { let _: [Int] = [X()].ps(); let _: [Int] = [Y()].ps(); _ = [1].ps() }  // ! cannot convert value of type '[Swift.String]' to specified type '[Swift.Int]' | value of type '[Swift.Int]' has no member 'ps'
func e4<S: Sequence>(_ s: S) -> S.Element? where S.Element == X { for x in s { return x }; return nil }
func e5() { _ = e4([X()]); _ = e4([Y()]); _ = e4([]) }  // ! no way to call this with arguments of type ([generics2.Y])
