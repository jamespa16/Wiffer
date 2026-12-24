protocol P4<T> { associatedtype T }
func a1(_ x: (any P4<Int>).Type, _ y: any P4<Int>.Type) { var a = x; a = y; _ = a }  // ! cannot assign value of type 'any hidden.P4<Self.T == Swift.Int>.Type' to type '(any hidden.P4<Self.T == Swift.Int>).Type'
func a2(_ x: (any P4<Int>).Type, _ y: any P4<Int>.Type) { var a = y; a = x; _ = a }  // ! cannot assign value of type '(any hidden.P4<Self.T == Swift.Int>).Type' to type 'any hidden.P4<Self.T == Swift.Int>.Type'
protocol PP4<U>: P4<Self.U.T> { associatedtype U: P4<U> }
func a3(_ x: (any PP4<Int>).Type) { let _: (any P4<Int>).Type = x }  // ! cannot convert value of type '(any hidden.PP4<Self.U == Swift.Int>).Type' to specified type '(any hidden.P4<Self.T == Swift.Int>).Type'
func a4(_ x: any PP4<Int>.Type) { let _: any P4<Int>.Type = x }  // ! cannot convert value of type 'any hidden.PP4<Self.U == Swift.Int>.Type' to specified type 'any hidden.P4<Self.T == Swift.Int>.Type'
protocol P {}
protocol C2 { associatedtype E; var bar: Int { get }; func gc() -> [Self]; static var foo: Int { get } }
func rev<T: C2>(_ t: T) -> T.E { fatalError() }
func gcp<T: P>(_ t: T) -> [T] { [t] }
func a5(_ c: any C2) { _ = rev(c); }
func a6(_ p: any P) { _ = gcp(p) }
func a7(_ c: any C2) { _ = c.gc() }
func a8<T>(_ v: Int, body: (any P) -> T) {}
func a9() { a8(1, body: { x in x as Int }) }  // ! no way to call this with arguments of type (Swift.Int, (Swift.Int) -> Swift.Int)
func b1() { _ = C2.foo; let _: KeyPath<C2.Type, Int> = \.foo }  // ! type 'hidden.C2' has no member 'foo'
func b2() { let _: (Int) -> Int = { (x: Int) -> String in 1 } }  // ! this expression has no valid type
func b3(_ p: C2.Type) { _ = p.bar }  // ! value of type 'hidden.C2.Type' has no member 'bar'
func tk(_ f: @escaping (Int, Int) -> Void) {}
func b4() { tk { (fn: @autoclosure @escaping () -> Int, x: Int) in } }  // ! no way to call this with arguments of type ((() -> Swift.Int, Swift.Int) -> ())
class B<T> {}
protocol P1 {}
func ac<T>(_: Base<T>) {}
class Base<T>: P1 {}
func ac<T>(_: Base<T> & P1) {}  // ! invalid redeclaration of 'ac(_:)'
func ac<T>(_: Base<T> & AnyObject) {}  // ! invalid redeclaration of 'ac(_:)'
func ad(_: P3) {}
protocol P3: AnyObject {}
func ad(_: P3 & AnyObject) {}  // ! invalid redeclaration of 'ad(_:)'
protocol P5: P1 {}
func ae(_: P5) {}
func ae(_: P5 & P1) {}  // ! invalid redeclaration of 'ae(_:)'
func fc(_ f: ((()) -> Void)?) {}
func fd(_ f: (() -> Void)?) {}
func b5(_ g: ((()) -> Void)?) { fd(g) }  // ! no way to call this with arguments of type (((()) -> ())?)
func b6(_ g: @escaping (()) -> Void) { fd(g) }  // ! no way to call this with arguments of type ((()) -> ())
func b7() -> Int { for i in 0..<3 { } ; return i }  // ! cannot find 'i' in scope
func b8(_ x: Int) -> Int { return if x == 1 { 2 } else { print("") ; 3; } }  // ! non-expression branch of 'if' expression may only end with a 'throw'
struct Fw { func callAsFunction(_ x: Int) {} }
func b9() { let c = { x in }; _ = c }  // ! failed to produce a type for this expression
func c1(_ x: [Int: Int]) { for (k, i, v) in x { print(k, i, v) } }  // ! tuple pattern has the wrong length for tuple type '(key: Swift.Int, value: Swift.Int)'
func c2(_ x: any P<Int>) {}  // ! protocol type 'P' specialized with too many type arguments (got 1, but expected 0)
func c3() -> any P4<some P> { fatalError() }  // ! 'some' types cannot be used in constraints on existential types
func c4(_ x: any P4<some P>) {}  // ! 'some' types cannot be used in constraints on existential types | generic parameter 'some' is not used in function signature
func c5<T>(_ x: [T]) -> some P4<some P> { fatalError() }  // ! 'some' types are only permitted in parameters, results and variables
struct T3: Equatable { var a, b: Int }
func c6(_ e: T3) { switch e { case T3(a: 1, b: 2): break } }  // ! switch must be exhaustive: add missing case '_'
func c7(a: Int, a: Int) {}  // ! invalid redeclaration of 'a'
func c8() { c7(a: 1, a: 2) }
func c9(_ x: (a: Int, Int)) {}
