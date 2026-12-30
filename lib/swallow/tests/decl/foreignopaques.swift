protocol PA { associatedtype A; func f() -> A }
struct SA: PA { func f() -> some Any { return 123 } }
func b4() { let x: SA.A = "hello"; _ = x }  // ! cannot convert value of type 'Swift.String' to specified type '<<opaque return type of foreignopaques.SA.f>>.0'
func a1() -> some Any { return 1 }
func a2() { var x = a1(); x = "a" }  // ! cannot assign value of type 'Swift.String' to type '<<opaque return type of foreignopaques.a1>>.0'
func a3() -> some Equatable { return 1 }
func a4() { var x = a3(); x = 1 }  // ! cannot assign value of type 'Swift.Int' to type '<<opaque return type of foreignopaques.a3>>.0'
func a5(_ x: SA.A) {}
func a6() { a5(1) }  // ! no way to call this with arguments of type (Swift.Int)
func a7() { a5(SA().f()) }
func a8() { let y: Any = SA().f(); a5(y) }  // ! no way to call this with arguments of type (Any)
func a9() { let x: SA.A = SA().f(); let y: Any = x; _ = y }
protocol PB { associatedtype B: AnyObject; func g() -> B }
class CO {}
struct SB: PB { func g() -> some CO { return CO() } }
func b1() { let x: SB.B = CO(); _ = x }  // ! cannot convert value of type 'foreignopaques.CO' to specified type '<<opaque return type of foreignopaques.SB.g>>.0'
func b2() { let x: CO = SB().g(); _ = x }
