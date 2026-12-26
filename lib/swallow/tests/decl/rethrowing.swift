struct E1: Error {}
func g1(_ x: @autoclosure () throws -> Int = 1) rethrows -> Int { try x() }
func g2(_ x: Int, _ y: @autoclosure () throws -> Int = 1, _ f: () throws -> Void) rethrows { try f() }
func g3(_ x: (() throws -> Void)? = .none) rethrows { try x?() }
func g4(_ x: (() throws -> Void)? = (nil)) rethrows { try x?() }
func g5(_ x: (() throws(Never) -> Void) = {}) rethrows { x() }  // ! 'rethrows' function must take a throwing function argument
func g6(_ x: (() throws(E1) -> Void) = {}) rethrows { try x() }
class B { init(_ f: () throws -> Void = {}) rethrows { try f() }; init(n: (() throws -> Void)? = nil) rethrows { try n?() } }
class C: B {}
enum En { case a(f: () throws -> Void = {}) }
func b1() { _ = g1()  // ? call can throw, but it is not marked with 'try' and the error is not handled
g2(1) { }  // ? call can throw, but it is not marked with 'try' and the error is not handled
g2(1, 2) { }
g3()  // ? call can throw, but it is not marked with 'try' and the error is not handled
g4()  // ? call can throw, but it is not marked with 'try' and the error is not handled
g5()
g6()  // ? call can throw, but it is not marked with 'try' and the error is not handled
_ = C()  // ! ambiguous use of 'init(_:)'
_ = C(n: nil)
_ = B()  // ! ambiguous use of 'init(_:)'
_ = En.a() }
func b2(_ f: (() throws -> Void)? = nil) rethrows { try g3(f)
 try g3() }  // ! call can throw, but the error is not handled; a function declared 'rethrows' may only throw if its parameter does
func b3(_ f: () throws -> Void) rethrows { try g4()  // ? call can throw, but the error is not handled; a function declared 'rethrows' may only throw if its parameter does
 try g2(1, f)   // ! no way to call this with arguments of type (Swift.Int, () throws -> ())
 try g2(1, 2, f)
}
