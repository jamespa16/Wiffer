func a1() { let _: () -> some Equatable = { 1 } }  // ! 'some' types are only permitted in parameters, results and variables
func a2() { let _: () -> some Equatable = { () -> Int in 1 } }  // ! 'some' types are only permitted in parameters, results and variables
func i() -> Int { 1 }
func a3() { let _: () -> some Equatable = i }  // ! 'some' types are only permitted in parameters, results and variables
func a4() { let _: (Int) -> some Equatable = { $0 } }  // ! 'some' types are only permitted in parameters, results and variables
func a5() { let _: () -> some Equatable = { let x = 1; return x } }  // ! 'some' types are only permitted in parameters, results and variables
func a6() { let _: () -> some Equatable = { fatalError() } }  // ! 'some' types are only permitted in parameters, results and variables
func a7() -> (Int) -> some Equatable { { $0 } }  // ! a closure without a result type cannot be returned as '(Swift.Int) -> <<opaque return type of hiding.a7>>.0'
func a8() -> (() -> some Equatable, Int) { ({ 1 }, 2) }
func a9() -> [() -> some Equatable] { [{ 1 }] }
func b1() -> [() -> some Equatable] { [i] }
func b2() -> () -> [some Equatable] { { [1] } }  // ! a closure without a result type cannot be returned as '() -> [<<opaque return type of hiding.b2>>.0]'
func b3(_ c: () -> some Equatable) {}
func b4() { b3 { 1 } }
func b5() -> (() -> some Equatable)? { { 1 } }
func b6() -> (() -> some Equatable)? { i }
func b7() -> () -> some Equatable { { i() } }  // ! a closure without a result type cannot be returned as '() -> <<opaque return type of hiding.b7>>.0'
func b8() -> () -> some Equatable { let c = { 1 }; return c }
func b9() -> () -> some Equatable { id({ 1 }) }
func id<T>(_ t: T) -> T { t }
func c1() -> () -> some Equatable { { () -> Int in let x = 2; return x } }
func c2(_ x: (()) -> Void, _ y: @escaping () -> Void) { c3(y); c4(x) }  // ! no way to call this with arguments of type ((()) -> ())
func c3(_ x: (()) -> Void) {}
func c4(_ x: () -> Void) {}
func c5(_ x: (()) -> Void, _ y: @escaping () -> Void) { let _: (()) -> Void = y }  // ! cannot convert value of type '() -> ()' to specified type '(()) -> ()'
func c6(_ x: @escaping (()) -> Void) { let _: () -> Void = x }  // ! cannot convert value of type '(()) -> ()' to specified type '() -> ()'
func c7(_ x: @escaping (()) -> Void) { let _: (() -> Void)? = x }  // ! cannot convert value of type '(()) -> ()' to specified type '(() -> ())?'
func c8(_ x: ((()) -> Void)?) { let _: (() -> Void)? = x }  // ! cannot convert value of type '((()) -> ())?' to specified type '(() -> ())?'
func c9(_ x: [() -> Void]) { let _: [(()) -> Void] = x }  // ! cannot convert value of type '[() -> ()]' to specified type '[(()) -> ()]'
func d1(_ x: @escaping ((Int, Int)) -> Void) { let _: (Int, Int) -> Void = x; let y: (Int, Int) -> Void = { _, _ in }; d2(y) }  // ! cannot convert value of type '((Swift.Int, Swift.Int)) -> ()' to specified type '(Swift.Int, Swift.Int) -> ()'
func d2(_ x: ((Int, Int)) -> Void) {}
func d3(_ x: (Int, Int) -> Void) {}
func d4(_ x: ((Int, Int)) -> Void) { d3(x) }  // ! no way to call this with arguments of type (((Swift.Int, Swift.Int)) -> ())
func d5(_ x: () -> Void) { d2(x) }  // ! no way to call this with arguments of type (() -> ())
func d6<T>(_ x: (T) -> Void, _ t: T) {}
func d7(_ x: () -> Void) { d6(x, ()) }
func d8(_ x: (Int, Int) -> Void) { d6(x, (1, 2)) }
