enum XE: Error { case a }
func thr() throws {}
func r3() rethrows {}  // ! 'rethrows' function must take a throwing function argument
func r4(_ f: () -> ()) rethrows { f() }  // ! 'rethrows' function must take a throwing function argument
func r5(_ f: () throws -> ()) rethrows { try thr() }  // ! call can throw, but the error is not handled; a function declared 'rethrows' may only throw if its parameter does
func r6(_ f: () throws -> ()) rethrows { throw XE.a }  // ! a function declared 'rethrows' may only throw if its parameter does
func r7(_ f: () throws -> ()) rethrows { try f() }
func r8(_ f: () throws -> ()) rethrows { try r7(thr) }  // ! call can throw, but the error is not handled; a function declared 'rethrows' may only throw if its parameter does
func r9(_ f: () throws -> ()) rethrows { do { try f() } catch { throw XE.a } }
func r10(_ f: () throws -> ()) rethrows { do { try thr() } catch { } }
func r11(_ f: () throws -> ()) rethrows { let g = f; try g() }  // ! call can throw, but the error is not handled; a function declared 'rethrows' may only throw if its parameter does
func r12(_ f: () throws -> (), _ h: (() throws -> ())?) rethrows { try h?() }
func r13(_ f: () throws -> ()) rethrows { try r7 { try f() } }
func r14(_ f: () throws -> ()) rethrows { try r7 { try thr() } }
struct R15 { init(_ f: () throws -> ()) rethrows { try thr() } }  // ! call can throw, but the error is not handled; a function declared 'rethrows' may only throw if its parameter does
struct NE16 {}
typealias T17 = () throws(NE16) -> Void  // ! thrown type 'rethrows.NE16' does not conform to the 'Error' protocol
func f18() throws(NE16) {}  // ! thrown type 'rethrows.NE16' does not conform to the 'Error' protocol
let c19: () throws(NE16) -> Void = { }  // ! thrown type 'rethrows.NE16' does not conform to the 'Error' protocol
func f20() { let _ = { () throws(NE16) in } }  // ? unable to infer closure type without a type annotation
func f21(_ g: () throws(NE16) -> Void) {}  // ! thrown type 'rethrows.NE16' does not conform to the 'Error' protocol
struct S22 { var p: Int { get throws(NE16) { 1 } } }  // ! thrown type 'rethrows.NE16' does not conform to the 'Error' protocol
func f23() { try thr() }  // ! errors thrown from here are not handled
func f24() throws { thr() }  // ! call can throw but is not marked with 'try'
func f25() { thr() }  // ! call can throw but is not marked with 'try'
func f26() { _ = "\(try! g27())" }  // ! cannot declare entity named '$interpolation'; the '$' prefix is reserved for implicitly-synthesized declarations
func g27() throws -> Int { 1 }
func f28() throws { _ = "\(g27())" }  // ! cannot declare entity named '$interpolation'; the '$' prefix is reserved for implicitly-synthesized declarations
func f29() { do { try thr() } catch XE.a { } }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func f30() throws(XE) { try thr() }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'rethrows.XE'
func f31() throws(XE) { throw XE.a }
func f32(_ f: (() throws -> ())?) rethrows { try f?() }
func f33(_ a: Int, _ f: () throws -> () = {}) rethrows { try f() }
func f34(_ f: @autoclosure () throws -> Int) rethrows -> Int { try f() }
func f35() { _ = f34(try g27()) }  // ! call can throw but is not marked with 'try'
func f36() throws { _ = f34(try g27()) }  // ! call can throw but is not marked with 'try'
func f37() throws { _ = try f34(g27()) }
func f38() throws { _ = f34(g27()) }  // ! call can throw but is not marked with 'try'
