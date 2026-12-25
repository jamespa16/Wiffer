protocol Q {}; struct CT: Q {}; struct K<U> {}
struct S5<T, U: Q> { let t: T; let u: U; init(_ t: T, _ u: U) { self.t = t; self.u = u }; init(t: T, u: U) { self.t = t; self.u = u } }
struct S6<T: Collection> where T.Element: Q { init(_ t: T) {} }
struct S7<T, U> where T == U { let t: T; init(_ t: T, _ u: U) { self.t = t } }
struct S8<T> { struct In<U: Q> { let u: U }; let t: T }
class C1<T: Q> {}; class D1: C1<CT> {}
typealias R5<T: Q> = S5<Int, T>; typealias R6<T: Equatable> = [T]
func a1() { let x = S5<_, _>(1, CT()); let y: CT = x.u; _ = y }
func a2() { let x: S5<Int, _> = .init(1, CT()); _ = x.u }
func a3() { let x = S6<Array>([CT()]); _ = x }
func a4() { let x: S6<Array> = S6([CT()]); _ = x }
func a5() { let x = S7<_, String>("", ""); _ = x.t }
func a6() { let x: S5<S5<Int, CT>, _> = S5(S5(1, CT()), CT()); _ = x }
func a7() { let x: S5<S5<Int, _>, _> = S5(S5(1, CT()), CT()); _ = x }
func a8() { let x: [S5<Int, _>] = [S5(1, CT())]; _ = x }
func a9() { let x: S8<Int>.In<_> = S8<Int>.In(u: CT()); _ = x }
func b1() { let x: S8<_>.In<_> = S8<Int>.In(u: CT()); _ = x }
func b2(_ x: C1<CT>) { _ = x as? C1<_>; _ = x as! C1<_>; _ = x is C1<_> }
func b3() { let x = [1: "a"] as Dictionary<_, String>; _ = x }
func b4() { let x: [_: _] = [1: "a"]; _ = x }
func b5() { let x: [_] = [1, 2]; let y: _? = 1; _ = x; _ = y }
func b6() { let x: Dictionary<Int, _>.Element = (1, 2); _ = x }
func b7() { let x: R5<_> = S5(1, CT()); let y: R6<_> = [1]; _ = x; _ = y }
func b8() { let x: Result<_, _> = Result<Int, Er>.success(1); _ = x }
struct Er: Error {}
func b9() { let c = { (a: S5<_, _>) -> S5<_, CT> in a }; _ = c(S5(1, CT())) }  // ! pattern cannot match values of type '(<<error type>>) -> <<error type>>'
func c1() { let x: Set<_> = [1, 2]; let y = Set<_>([1, 2]); _ = x; _ = y }
func c2() { let x: (S5<_, _>, Int) = (S5(1, CT()), 1); _ = x }
func c3() { let x: D1 = D1(); let y: C1<_> = x; _ = y }
func c4() { let f: (_) -> _ = { (x: Int) in x + 1 }; _ = f }
func c5() { let x: S5<_, _>? = S5(1, CT()); _ = x }
