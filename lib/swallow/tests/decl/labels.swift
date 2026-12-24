protocol P {}
protocol P4<A> { associatedtype A }
struct Y: P4, P { typealias A = Int }
extension Int: P {}
struct G<T> {}
func a1() -> some P4<some P> { Y() }  // ! 'some' types are only permitted in parameters, results and variables
func a2(_ x: some P4<some P>) {}
func a3(_ x: any P4<G<some P>>) {}  // ! 'some' types cannot be used in constraints on existential types | generic parameter 'some' is not used in function signature
func a4() -> any P4<some P> { Y() }  // ! 'some' types cannot be used in constraints on existential types
func a5(_ x: some P4<any P4<some P>>) {}  // ! 'some' types cannot be used in constraints on existential types | generic parameter 'some' is not used in function signature
func a6(_ x: any P4<any P>) {}
func a7() -> some P4<G<some P>> { Y() }  // ! 'some' types are only permitted in parameters, results and variables
struct V { var x: some P4<some P> { Y() }; var y: any P4<some P> { Y() } }  // ! 'some' types are only permitted in parameters, results and variables | 'some' types cannot be used in constraints on existential types
func a8(_ x: some P4<G<some P>>) {}
func a9(_ x: P4<some P>) {}
func b1(_ x: (some P)?) {}
func b2(_ x: some P & P4<some P>) {}
func b3(_ x: any P & P4<some P>) {}
typealias FN<T> = (T) -> ()
typealias FG<T> = () -> T
typealias FF<T> = ((T) -> ()) -> ()
func c1(_ x: FG<some P>) {}
func c2() -> FG<some P> { { 1 } }  // ! a closure without a result type cannot be returned as '() -> <<opaque return type of labels.c2>>.0'
func c3(_ x: G<FN<some P>>) {}  // ! 'some' cannot appear in parameter position in 'FN' | generic parameter 'some' is not used in function signature
func c4(_ x: some P4<FN<some P>>) {}
func c5(_ x: FF<some P>) {}  // ! 'some' cannot appear in parameter position in 'FF' | generic parameter 'some' is not used in function signature
let c6: FN<some P> = { (x: Int) in }  // ! 'some' cannot appear in parameter position in 'FN' | a closure without a result type cannot be returned as '(<<opaque return type of labels.c6>>.0) -> ()'
