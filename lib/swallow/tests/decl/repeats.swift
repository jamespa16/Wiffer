enum En { case bar(foo: Int, foo: Int); case baz(a: Int) }  // ! invalid redeclaration of 'foo'
struct SS { init(a: Int, a b: Int) {}; func m(x: Int, x y: Int) {}; subscript(a a: Int, a b: Int) -> Int { 1 } }
func a1() { let _: En = .bar(foo: 1, foo: 2) }  // ? cannot create a tuple with a duplicate element label
func a2() { _ = En.bar(foo: 1, foo: 2) }  // ? cannot create a tuple with a duplicate element label
func a3() { _ = SS(a: 1, a: 2) }
func a4(_ s: SS) { s.m(x: 1, x: 2); _ = s[a: 1, a: 2] }
func a5() { _ = (a: 1, a: 2) }  // ! cannot create a tuple with a duplicate element label
func a6() { let _: (a: Int, a: Int) }  // ! cannot create a tuple with a duplicate element label
func b1(_ f: @escaping (()) -> Void) { let g: () -> Void = f; _ = g }  // ! cannot convert value of type '(()) -> ()' to specified type '() -> ()'
func b2(_ f: @escaping () -> Void) { let g: (()) -> Void = f; _ = g }  // ! cannot convert value of type '() -> ()' to specified type '(()) -> ()'
func b3(_ f: (()) -> Void) { b4(f) }  // ! no way to call this with arguments of type ((()) -> ())
func b4(_ f: () -> Void) { f() }
func b5(_ f: (()) -> Void) { f(()) }
func b6(_ f: (()) -> Void) { f() }  // ! no way to call this with arguments of type ()
func b7<T>(_ f: (T) -> Void, _ t: T) { f(t) }
func b8() { b7({ }, ()); b7(b9, ()) }
func b9() {}
func c1(_ x: Int?) { if case let y?? = Optional(x) { _ = y } }
func c2(_ f: @escaping ((Int, Int)) -> Void) { let g: (Int, Int) -> Void = f; _ = g }  // ! cannot convert value of type '((Swift.Int, Swift.Int)) -> ()' to specified type '(Swift.Int, Swift.Int) -> ()'
func c3(_ f: @escaping (Int, Int) -> Void) { let g: ((Int, Int)) -> Void = f; _ = g }  // ! cannot convert value of type '(Swift.Int, Swift.Int) -> ()' to specified type '((Swift.Int, Swift.Int)) -> ()'
