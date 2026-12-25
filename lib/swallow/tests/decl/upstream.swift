struct K<U> {}; protocol Q {}; struct CT: Q {}
struct S1<T: Q>: ExpressibleByArrayLiteral { init(_ x: T) {}; init(arrayLiteral: T...) {} }
typealias R1<T: Q> = S1<T>
func a1(_ x: K<Int>) { let _ = [x] as S1<K> }  // ! pattern cannot match values of type '<<error type>>'
func a2(_ x: K<Int>) { let _: R1<K> = [x] }  // ! cannot convert value of type '[upstream.K<Swift.Int>]' to specified type 'upstream.S1<upstream.K<$0>>'
protocol P2 { associatedtype A }
struct S2<A: Q>: P2 {}; struct S3<A>: P2 {}; typealias R3<A: Q> = S3<A>
func foo<T: P2>(_ y: T.A.Type) -> T { fatalError() }
func foo2<T: P2>(_ x: T.Type, _ y: T.A.Type) {}
func a3() { let _ = foo(K<Int>.self) as S2<K> }  // ! pattern cannot match values of type '<<error type>>'
func a4() { let _: R3<K> = foo(K<Int>.self) }  // ? generic type alias 'R3' requires that 'K<Int>' conform to 'Q'
func a5() { foo2(S2<_>.self, K<Int>.self) }  // ! no way to call this with arguments of type (_, upstream.K<Swift.Int>.Type)
struct S4<T: Q> { init(_ x: T) {} }
func a6() { _ = S4<_>(0) }  // ! cannot call value of non-function type '_'
func a7<T>(_ x: T) { typealias X<U: Q> = (T, U); let _: X<_> = (x, "") }  // ! cannot convert value of type '(A, Swift.String)' to specified type '($0, $1)'
class SB {}; protocol CB: SB {}
struct RD<E> {}; extension RD where E: SB { func ds() {}; static func ss() {} }
func b1(_ x: RD<any CB>) { x.ds() }  // ! value of type 'upstream.RD<upstream.CB>' has no member 'ds'
func b2(_ x: RD<any CB>) { RD<any CB>.ss() }  // ! type 'upstream.RD<upstream.CB>' has no member 'ss'
func b3(_ x: RD<SB & CB>) { x.ds() }  // ! value of type 'upstream.RD<upstream.SB & upstream.CB>' has no member 'ds'
protocol PA { associatedtype A; func f() -> A }
struct SA: PA { func f() -> some Any { return 123 } }
func b4() { let x: SA.A = "hello"; _ = x }  // ! cannot convert value of type 'Swift.String' to specified type '<<opaque return type of upstream.SA.f>>.0'
func b5() { let x: SA.A = { return "hello" }(); _ = x }  // ! cannot convert value of type 'Swift.String' to specified type '<<opaque return type of upstream.SA.f>>.0'
func b6() -> Int { return if .random() { return 0 } else { return 1 } }  // ! cannot use 'return' to transfer control out of 'if' expression | cannot use 'return' to transfer control out of 'if' expression | non-expression branch of 'if' expression may only end with a 'throw' | non-expression branch of 'if' expression may only end with a 'throw'
func b7() throws { switch Bool.random() { case true: let _ = if .random() { if .random() { fallthrough }; throw Er() } else { 1 }; case false: break } }  // ! cannot use 'fallthrough' to transfer control out of 'if' expression
struct Er: Error {}
func b8(_ x: Int?) -> Int { if let x = if .random() { 0 } else { Int?.none } { x } else { 0 } }  // ! 'if' may only be used as expression in return, throw, or as the source of an assignment
func pr<T>(_ f: (String) -> T) -> T { fatalError() }
func b9() -> some BinaryInteger { return pr { s in if s == "1" { return }; return s.count } }  // ! this expression has no valid type
protocol CO<Element>: Collection {}; extension Array: CO {}
func rv<T>(_ c: some CO<T>) -> some CO<T> { [c.first!] }
func c1(_ c: any CO) { _ = rv(c) }  // ? type 'any CO' cannot conform to 'CO' [#ProtocolTypeNonConformance]
protocol PB { associatedtype B: CO; func gc() -> some CO }  // ! 'some' type cannot be the return type of a protocol requirement; did you mean to add an associated type?
func gcp<T: PA>(_ t: T) -> some CO<T.A> { [t.f()] }
func c2(_ p: any PA) { _ = gcp(p) }  // ! no way to call this with arguments of type (upstream.PA)
func tb<T: PA>(body: (T) -> Void, _ t: T) {}
func c3(_ p: any PA) { tb(body: { x in _ = x as Int }, p) }  // ! no way to call this with arguments of type ((Swift.Int) -> (), upstream.PA)
func c4() { _ = { x in let _ = type(of: x) } }  // ! failed to produce a type for this expression
func c5() { let _: Int = type(of: { (); return 0 }()) }  // ! cannot convert value of type 'Swift.Int.Type' to specified type 'Swift.Int'
class Ba<T>: PP {}; protocol PP {}
func ac<T>(_: Ba<T>) {}
func ac<T>(_: Ba<T> & PP) {}  // ! invalid redeclaration of 'ac(_:)'
func am<T>(_: Ba<T>.Type) {}
func am<T>(_: (Ba<T> & PP).Type) {}  // ? invalid redeclaration of 'am'
protocol P5 where Self: Ot {}; protocol P6 {}; class Ot {}
func iv(_: P5 & P6 & Ot) {}
func iv(_: P5 & P6) {}  // ! invalid redeclaration of 'iv(_:)'
class CS { func im() {}; static func sm() {} }; protocol PS { func ip() }
func c6(_ m: (CS & PS).Type) { _ = m.ip }  // ! value of type 'upstream.CS & upstream.PS.Type' has no member 'ip'
func c7(_ m: (CS & PS).Type) { _ = m.im }  // ! value of type 'upstream.CS & upstream.PS.Type' has no member 'im'
protocol Pm { func bar(); static func tum() }
func c8(_ p: any Pm.Type) { _ = p.bar }  // ! value of type 'upstream.Pm.Type' has no member 'bar'
func t4() throws -> Int { 1 }
func c9() throws -> Int { let x = try do { t4() } catch { t4() }; return x }  // ! expected an expression | expected expression after 'try'
func d1() throws -> Int { let x = do { t4() } catch { 1 }; return x }  // ! expected an expression | expected expression in variable
extension Optional where Wrapped == CS { func foo() {}; func d2() { _ = { [weak self] in foo() } } }  // ? call to method 'foo' in closure requires explicit use of 'self' to make capture semantics explicit
struct US { func makeIterator() -> AnyIterator<Int> { AnyIterator { nil } } }
@available(*, unavailable) extension US: Sequence {}
func d3(_ s: US) { for x in s { _ = x } }  // ! for-in loop requires 'upstream.US' to conform to 'Sequence', which is unavailable
func tf(_ f: (@escaping () -> Int) -> Void) {}
func d4() { tf { (fn: @autoclosure @escaping () -> Int, x: Int) in } }  // ! no way to call this with arguments of type ((() -> Swift.Int, Swift.Int) -> ())
func fg<T>(closure1: T, closure2: () -> Int = { 5 }) {}
func d5(_ i: Int) { fg { i } }  // ! no way to call this with arguments of type (() -> Swift.Int)
enum E2 { case hello(Int); case hello(String) }  // ! invalid redeclaration of 'hello(_:)'
func d6(_ e: E2) { switch e { case .hello(_): break } }  // ! switch must be exhaustive: add missing case '.hello(_)'
class Me { func method() {}; func go() { _ = { [weak self] in guard let self else { return }; method(); class In { init() { method() } }; _ = self } } }  // ! no way to call this with arguments of type ()
struct Fx { var w = 1 }; func d7() { let foo = Fx.self; _ = foo.w }  // ! instance member 'w' cannot be used on type 'upstream.Fx'
func d8() { let _ = { [v = 1] (v: Int) in v } }
