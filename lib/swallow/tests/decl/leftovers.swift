enum F { case Foo, Bar }
func a1(_ a: F) { switch a { case .Foo: break; case .Bar where 1 != 100: break } }  // ! switch must be exhaustive: add missing case '.Bar'
func a2(_ a: F) { switch a { case .Foo, .Bar where 1 != 100: break } }  // ! switch must be exhaustive: add missing case '.Bar'
func a3(_ x: Int?) { switch x { case .some(42): break; case nil: break } }  // ! switch must be exhaustive: add missing case '.some(_)'
func a4(_ c: Bool) { switch c { case true: break } }  // ! switch must be exhaustive: add missing case 'false'
enum HE: Error { case dog, forgot }; enum ME: Error { case failed, epic }
func ds() throws(ME) {}; func dh() throws(HE) {}
func b1() throws(HE) { try dh(); try ds() }  // ! thrown expression type 'leftovers.ME' cannot be converted to error type 'leftovers.HE'
func b2(_ c: Bool) throws(HE) { do { if c { throw ME.failed } else { try ds() } } catch let error as Never { throw .forgot } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'leftovers.HE'
struct GE<T>: Error {}
func gi() throws(GE<Int>) {}
func b3() throws(GE<String>) { try gi() }  // ! thrown expression type 'leftovers.GE<Swift.Int>' cannot be converted to error type 'leftovers.GE<Swift.String>'
func b4() throws(GE<String>) { throw GE<Int>() }  // ! cannot convert value of type 'leftovers.GE<Swift.Int>' to thrown error type 'leftovers.GE<Swift.String>'
func getI() throws -> Int { 0 }
func ta<E: Error>(_ x: @autoclosure () throws(ME) -> Int, _ y: E.Type) {}
func tb(_ x: @autoclosure () throws(ME) -> Int) {}
func tn(_ x: @autoclosure () throws(Never) -> Int) {}
func b5() { tb(try getI()) }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'leftovers.ME'
func b6() { tn(try getI()) }  // ! call can throw, but it is executed in a non-throwing autoclosure
func b7() throws(Never) { throw ME.failed }  // ! errors thrown from here are not handled
func b8() throws(Never) { try ds() }  // ! thrown expression type 'leftovers.ME' cannot be converted to error type 'Swift.Never'
func b9() { do throws(HE) { } }  // ! a 'do' statement with a 'throws' clause must have at least one 'catch'
func getB() throws -> Bool { true }
func c1() { try _ = getB() ? try! getI() : getI() }  // ! errors thrown from here are not handled | errors thrown from here are not handled
func c2() { do { try ds() } catch .failed { } catch .epic { } }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func c3() { do { try ds() } catch .failed { } }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func c4() { do { try ds() } catch let e as ME { _ = e } }
func c5() { do { try ds() } catch is HE { } }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func c6(_ f: () throws -> Int) rethrows -> Int { do { let x = do { try f() } catch { throw ME.failed }; return x } catch { throw error } }  // ! expected an expression | expected expression in variable
func c7(_ f: () throws -> Int) rethrows -> Int { do { let x = do { try f() }; return x } catch { throw error } }  // ! expected an expression | expected expression in variable
func c8(_ f: () throws -> Int) rethrows -> Int { do { let x = do { try f() } catch { throw error }; return x } catch { throw error } }  // ! expected an expression | expected expression in variable
func c9(_ f: () throws -> Int) rethrows -> Int { do { return try f() } catch { throw ME.failed } }
func d1(_ f: () throws -> Int) rethrows -> Int { do { return try f() } catch { throw error } }
func d2(_ f: () throws -> Int) rethrows -> Int { do { _ = try getI(); return try f() } catch { throw error } }  // ! a function declared 'rethrows' may only throw if its parameter does
func d3(_ f: () throws -> Int) rethrows -> Int { do { throw ME.failed } catch { return try f() } }
func rth(_ f: () throws -> Void) rethrows {}
func d4() { rth { try ds() } }  // ! call can throw but is not marked with 'try'
func d5() { do { rth { try ds() } } catch {} }  // ! call can throw but is not marked with 'try'
protocol P4<A> { associatedtype A }; protocol PP4<A>: P4 {}
func e1(_ a: (any P4<Int>).Type) { let x: any P4<Int>.Type = a; _ = x }  // ! cannot convert value of type '(any leftovers.P4<Self.A == Swift.Int>).Type' to specified type 'any leftovers.P4<Self.A == Swift.Int>.Type'
func e2(_ a: any P4<Int>.Type) { let x: (any P4<Int>).Type = a; _ = x }  // ! cannot convert value of type 'any leftovers.P4<Self.A == Swift.Int>.Type' to specified type '(any leftovers.P4<Self.A == Swift.Int>).Type'
func e3(_ a: (any PP4<Int>).Type) { let x: (any P4<Int>).Type = a; _ = x }  // ! cannot convert value of type '(any leftovers.PP4<Self.A == Swift.Int>).Type' to specified type '(any leftovers.P4<Self.A == Swift.Int>).Type'
func e4(_ a: any PP4<Int>.Type) { let x: any P4<Int>.Type = a; _ = x }
struct NH {}; struct Pr { subscript(_ n: NH) -> Int { 1 }; subscript(_ n: Int) -> Int { 1 }; subscript<T>(g g: T) -> Int { 1 } }
func f1() { _ = \Pr.[NH()] }  // ! subscript index of type 'leftovers.NH' in a key path must be Hashable
func f2() { _ = \Pr.[1]; _ = \Pr.[g: NH()] }  // ! subscript index of type 'leftovers.NH' in a key path must be Hashable
func f3<X>(_ x: X) { _ = \Pr.[g: x] }  // ! subscript index of type 'A' in a key path must be Hashable
func f4<X: Hashable>(_ x: X) { _ = \Pr.[g: x] }
protocol XM {}; struct Fo { var foo = 1 }
extension XM { mutating func mu() {}; var mg: Fo { mutating get { Fo() } set {} }; var mp: Fo { get { Fo() } set {} } }
class CX: XM {}; class CY: CX {}
func g1(_ c: CX) { c.mu() }  // ! cannot use mutating member on immutable value: 'c' is a 'let' constant
func g2(_ c: CX) { _ = c.mg }  // ! value of type 'leftovers.CX' has no member 'mg'
func g3(_ c: CX) { _ = c.mg.foo }  // ! value of type 'leftovers.CX' has no member 'mg'
func g4(_ c: CY) { c.mu(); _ = c.mg }  // ! cannot use mutating member on immutable value: 'c' is a 'let' constant | value of type 'leftovers.CY' has no member 'mg'
func g5(_ c: CX) { c.mp.foo = 1 }  // ! cannot assign value of type 'Swift.Int' to type 'Swift.Int'
