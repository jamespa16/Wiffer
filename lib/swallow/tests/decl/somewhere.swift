protocol P {}
extension Int: P {}
protocol P4<T> { associatedtype T }
struct Y: P4 { typealias T = Int }
typealias FN<T> = (T) -> ()
typealias FM<T> = () -> T
typealias FO<T> = ((T) -> ()) -> ()
struct G<T> { typealias H = (T) -> (); typealias I = T }
func a1(_ x: some P4<some P>) {}
func a2() -> FN<some P> { { (x: Int) in } }  // ! 'some' cannot appear in parameter position in 'FN'
func a3() -> FM<some P> { fatalError() }  // ! cannot convert value of type 'Swift.Never' to return type '() -> <<opaque return type of somewhere.a3>>.0'
func a4(_ x: FM<some P>) {}
func a5(_ x: FO<some P>) {}  // ! 'some' cannot appear in parameter position in 'FO' | generic parameter 'some' is not used in function signature
func a6(_ x: G<some P>.H) {}  // ! 'some' cannot appear in parameter position in 'H' | generic parameter 'some' is not used in function signature
func a7(_ x: G<some P>.I) {}
func a8(_ x: [FN<some P>]) {}  // ! 'some' cannot appear in parameter position in 'FN' | generic parameter 'some' is not used in function signature
func a9(_ x: [(some P) -> ()]) {}  // ! 'some' cannot appear in parameter position in a function type | generic parameter 'some' is not used in function signature
func b1() -> some P4<some P> { Y() }  // ! 'some' types are only permitted in parameters, results and variables
var b2: some P4<some P> { Y() }  // ! 'some' types are only permitted in parameters, results and variables
func b3() -> some P4<any P4<some P>> { Y() }  // ! 'some' types cannot be used in constraints on existential types
func b4(_ x: any P4<any P4<some P>>) {}  // ! 'some' types cannot be used in constraints on existential types | generic parameter 'some' is not used in function signature
func b5(_ x: [any P4<some P>]) {}  // ! 'some' types cannot be used in constraints on existential types | generic parameter 'some' is not used in function signature
func b6() -> [any P4<some P>] { [] }  // ! 'some' types cannot be used in constraints on existential types
func b7(_ x: some P4<any P4<Int>>) {}
func b8(_ x: any P4<some P>.Type) {}  // ! 'some' types cannot be used in constraints on existential types | generic parameter 'some' is not used in function signature
func b9(_ x: some P4<[some P]>) {}
let c1: any P4<some P> = Y()  // ! 'some' types cannot be used in constraints on existential types
struct Z { let c2: any P4<some P> = Y(); func c3<T: P4<some P>>(_ t: T) {} }  // ! 'some' types are only permitted in parameters, results and variables | 'some' types cannot be used in constraints on existential types
func c4<T>(_ t: T) where T: P4<some P> {}  // ! 'some' types are only permitted in parameters, results and variables
func c5() { let x: some P4<some P> = Y(); _ = x }  // ! 'some' types are only permitted in parameters, results and variables
func c6(_ f: (Int) -> some P) {}
func c7(_ f: () -> (some P) -> Int) {}  // ! 'some' cannot appear in parameter position in a function type | generic parameter 'some' is not used in function signature
func c8(_ x: some P...) {}  // ! 'some' types are only permitted in properties, subscripts, and functions | generic parameter 'some' is not used in function signature
func c9(_ x: inout some P) {}
func d1() -> (Int) -> some P { fatalError() }  // ! cannot convert value of type 'Swift.Never' to return type '(Swift.Int) -> <<opaque return type of somewhere.d1>>.0'
func d2() -> ((some P) -> Int) { fatalError() }  // ! 'some' cannot appear in parameter position in a function type
func d3() -> ((Int) -> some P) -> Int { fatalError() }  // ! 'some' cannot appear in parameter position in a function type
