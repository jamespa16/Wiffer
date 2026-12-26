struct K<U> {}; protocol Q {}; struct CT: Q {}
struct S1<T: Q>: ExpressibleByArrayLiteral { init(_ x: T) {}; init(arrayLiteral: T...) {} }
typealias R1<T: Q> = S1<T>
struct S5<T, U: Q> { init(_ t: T, _ u: U) {}; static func mk(_ t: T) -> S5 { fatalError() } }
class C1<T: Q> {}; class D1: C1<CT> {}
struct S6<T: Collection> where T.Element: Q { init(_ t: T) {} }
struct S7<T, U> where T == U { init(_ t: T, _ u: U) {} }
func a1(_ x: K<Int>) { let _: S1<K> = S1(x) }  // ! cannot call value of non-function type '_'
func a2(_ x: K<Int>) { let _: S1 = [x] }  // ! cannot convert value of type '[placeholderneeds.K<Swift.Int>]' to specified type 'placeholderneeds.S1<$0>'
func a3(_ x: K<Int>) { _ = S1(x) }  // ! cannot call value of non-function type '_'
func a4() { _ = S5(1, 2) }  // ! cannot call value of non-function type '_'
func a5() { let _: S5 = S5(1, CT()) }
func a6() { _ = S5<_, _>(1, 2) }  // ! cannot call value of non-function type '_'
func a7() { _ = S6([1]) }  // ! cannot call value of non-function type '_'
func a8() { _ = S6<Array>([1]) }  // ! cannot call value of non-function type '_'
func a9() { _ = S7<_, String>(1, "") }  // ! no way to call this with arguments of type (Swift.Int, Swift.String)
func b1() { let _: S6<Array> = .init([1]) }  // ! cannot convert value of type '<<error type>>' to specified type 'placeholderneeds.S6<[$0]>'
func b2() { let _: S6<Array> = .init([CT()]) }
func b3(_ x: Any) { _ = x as? S1<_> }  // ! failed to produce a type for this expression
func b4(_ x: C1<CT>) { _ = x as? C1<_> }
func b5() { _ = [K<Int>]() as [S1<K<Int>>] }  // ! cannot convert value of type '[placeholderneeds.K<Swift.Int>]' to type '[placeholderneeds.S1<placeholderneeds.K<Swift.Int>>]' in coercion | type 'placeholderneeds.K<Swift.Int>' does not conform to protocol 'Q'
func b6() { let _: Set = [CT()] }  // ! cannot convert value of type '[placeholderneeds.CT]' to specified type 'Swift.Set<$0>'
func b7() { let _: Dictionary<_, Int> = [CT(): 1] }  // ! this expression has no valid type
func b8() { let _: Dictionary = [1: 1] }
func b9(_ x: K<Int>) { let _: R1 = [x] }  // ! cannot convert value of type '[placeholderneeds.K<Swift.Int>]' to specified type 'placeholderneeds.S1<$0>'
func c1() { _ = R1<_>(CT()) }
func c2() { _ = R1(1) }  // ! cannot call value of non-function type '_'
