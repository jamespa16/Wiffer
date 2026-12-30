struct Wx: Error {}; struct Wy: Error {}
func e0() throws {}; func ex() throws(Wx) {}; func ey() throws(Wy) {}; func gi() throws -> Int { 1 }; func gx() throws(Wx) -> Int { 1 }
func tc(_ f: () throws(Wx) -> Void) {}; func ta(_ f: @autoclosure () throws(Wx) -> Int) {}; func tn(_ f: () -> Void) {}
func a1() { tc { try e0() } }  // ! no way to call this with arguments of type (() throws -> ())
func a2() { tc { throw Wy() } }  // ! no way to call this with arguments of type (() throws -> ())
func a3() { tc { _ = 1; try e0() } }  // ! no way to call this with arguments of type (() throws -> ())
func a4() { tc { () throws(Wx) in try ey() } }  // ! thrown expression type 'thrown.Wy' cannot be converted to error type 'thrown.Wx'
func a5() { let f = { () throws(Wx) -> Void in try e0() }; _ = f }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'thrown.Wx'
func a6() { let f = { () throws(Wx) -> Void in throw Wy() }; _ = f }  // ! this expression has no valid type
func a7() { ta(try gi()) }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'thrown.Wx'
func a8() throws(Wx) { try e0() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'thrown.Wx'
func a9() throws(Wx) { try ey() }  // ! thrown expression type 'thrown.Wy' cannot be converted to error type 'thrown.Wx'
func b1() throws(Wx) { do { try ex() } catch { throw Wy() } }  // ! cannot convert value of type 'thrown.Wy' to thrown error type 'thrown.Wx'
func b2() throws(Wx) { do { try ey() } catch let e as Wy { throw e } catch {} }  // ! cannot convert value of type 'thrown.Wy' to thrown error type 'thrown.Wx'
func b3() throws(Wx) { let f = { try e0() }; try f() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'thrown.Wx'
func b4() { do throws(Wx) { try e0() } catch {} }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'thrown.Wx'
func b5() { do throws(Wx) { try ex(); try ey() } catch {} }  // ! thrown expression type 'thrown.Wy' cannot be converted to error type 'thrown.Wx'
func b6() { do throws(Wx) { try e0() } catch { let x: Wx = error; _ = x } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'thrown.Wx'
func b7() { do { try ex() } catch { let x: Wy = error; _ = x } }  // ! cannot convert value of type 'thrown.Wx' to specified type 'thrown.Wy'
func b8() { do { try ex(); try ey() } catch { let x: Wx = error; _ = x } }  // ! cannot convert value of type 'Swift.Error' to specified type 'thrown.Wx'
func b9() { do throws(Wx) { throw Wy() } catch {} }  // ! cannot convert value of type 'thrown.Wy' to thrown error type 'thrown.Wx'
func c1() { do throws(Wx) { do { try e0() } } catch {} }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'thrown.Wx'
func c2() { do throws(Never) { try ex() } }  // ! a 'do' statement with a 'throws' clause must have at least one 'catch'
func c3() { do throws(Wx) { try ex() } }  // ! a 'do' statement with a 'throws' clause must have at least one 'catch'
func c4() { do throws(Wx) {} catch let e as Wy { _ = e } }
var c5: Int { get throws(Wx) { try gi() } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'thrown.Wx'
struct C6 { init() throws(Wx) { try e0() }; subscript(i: Int) -> Int { get throws(Wx) { throw Wy() } } }  // ! cannot convert value of type 'thrown.Wy' to thrown error type 'thrown.Wx' | thrown expression type 'Swift.Error' cannot be converted to error type 'thrown.Wx'
func c7<E: Error>(_ f: () throws(E) -> Void) throws(E) { try f(); throw Wx() }  // ! cannot convert value of type 'thrown.Wx' to thrown error type 'A'
func c8<E: Error>(_ f: () throws(E) -> Void) throws(E) { try e0() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'A'
func c9() { tn { try ex() } }  // ! no way to call this with arguments of type (() throws -> ())
func d1() { tn(ex); tc(e0); tc(ey) }  // ! no way to call this with arguments of type (() throws -> ()) | no way to call this with arguments of type (() throws(thrown.Wx) -> ()) | no way to call this with arguments of type (() throws(thrown.Wy) -> ())
func d2() { let f: () throws(Wx) -> Void = e0; _ = f }  // ! cannot convert value of type '() throws -> ()' to specified type '() throws(thrown.Wx) -> ()'
func d3() throws(Wx) { try [1].forEach { _ in throw Wy() } }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'thrown.Wx'
func d4() throws(Wx) { _ = try [1].map { (x) throws(Wy) in throw Wy() } }  // ! thrown expression type 'thrown.Wy' cannot be converted to error type 'thrown.Wx'
func d5() throws(Wx) { _ = try [1].map { (x) throws(Wx) -> Int in throw Wx() } }
func d6() throws(Wx) { for x in [1] { if x > 1 { throw Wy() } } }  // ! cannot convert value of type 'thrown.Wy' to thrown error type 'thrown.Wx'
func d7() throws(Wx) { defer { throw Wx() } }  // ! errors cannot be thrown out of a defer body
func d8() throws(Wx) { try c7(e0) }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'thrown.Wx'
func d9() throws(Wx) { try c7(ex); try c7(ey) }  // ! thrown expression type 'thrown.Wy' cannot be converted to error type 'thrown.Wx'
