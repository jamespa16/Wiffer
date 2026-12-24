enum E: Error { case a, b(Int) }
class C { var n = 1; func m() {}; deinit {} }
struct T { var n = 1; mutating func mu() {}; func non() { n = 2 }; init() {}; init?(x: Int) { return nil }; init(y: Int) { return nil } }  // ! 'nil' is the only return value permitted in an initializer | cannot assign to property: 'self' is immutable
func a1() { return 1 }  // ! cannot convert value of type 'Swift.Int' to return type '()'
func a2() -> Int { return }  // ! non-void function should return a value
func a3() -> Int { }
func a4() -> Int { if true { return 1 } }
func a5() { break }  // ! unlabeled 'break' is only allowed inside a loop or switch, a labeled break is required to exit an if or do
func a6() { continue }  // ! 'continue' is only allowed inside a loop
func a7() { while true { func g() { break } } }  // ! unlabeled 'break' is only allowed inside a loop or switch, a labeled break is required to exit an if or do
func a8() { fallthrough }  // ! 'fallthrough' is only allowed inside a switch
func a9(_ x: Int) { switch x { case 1: break } }  // ! switch must be exhaustive: add missing case '_'
func b1(_ x: Int) { switch x { case 1: default: break } }  // ! 'case' label in a 'switch' must have at least one executable statement
func b2(_ x: Int) { switch x { } }  // ! 'switch' statement body must have at least one 'case' or 'default' block; do you want to add a default case?
func b3(_ x: E) { switch x { case .a: break } }  // ! switch must be exhaustive: add missing case '.b(_)'
func b4(_ x: Int?) { guard let y = x else { }; _ = y }
func b5(_ x: Int?) { guard let y = x else { _ = y; return }; _ = y }  // ! cannot find 'y' in scope
func b6() { let x = 1; x = 2; _ = x }  // ! cannot assign to value: 'x' is a 'let' constant
func b7() { let x: Int; x = 1; x = 2; _ = x }
func b8() { let x = 1; let x = 2; _ = x }  // ! invalid redeclaration of 'x'
func b9() { _ = x9; let x9 = 1 }  // ! cannot find 'x9' in scope
func c1(_ f: () -> Void) { let g = f; g() }
func c2(_ f: () -> Void) { _ = { f() } as () -> Void }
func c3(_ f: () -> Void) -> () -> Void { return f }  // ! using non-escaping function in a context expecting an '@escaping' closure
func c4(_ x: inout Int) { let g = { x += 1 }; g() }
func c5(_ x: inout Int) -> () -> Void { return { x += 1 } }
func c6(_ x: inout Int) { func h() { x += 1 }; let k = h; k() }
func c7(_ x: Int) { x += 1 }  // ! left side of mutating operator isn't mutable: 'x' is a 'let' constant
func c8() { T().mu() }  // ! cannot use mutating member on immutable value
func c9() { let t = T(); t.mu(); t.n = 3 }  // ! cannot assign to property: 't' is a 'let' constant | cannot use mutating member on immutable value: 't' is a 'let' constant
func d1() { var t = T(); a9(&t.n) }  // ! no way to call this with arguments of type (Swift.Int)
func d2() { var x = 1; foo(x) ; func foo(_ y: inout Int) {}; x = 2 }  // ! no way to call this with arguments of type (Swift.Int)
func d3() { foo(&1); func foo(_ y: inout Int) {} }  // ! cannot pass immutable value as inout argument
func d4() { let x = &1 }  // ! '&' may only be used to pass an argument to an inout parameter
func d5() { throw 1 }  // ! cannot convert value of type 'Swift.Int' to thrown error type 'Swift.Error'
func d6() throws { throw 1 }  // ! cannot convert value of type 'Swift.Int' to thrown error type 'Swift.Error'
func d7() { do { try a5() } catch { } }
func d8() { do { throw E.a } catch E.a { } }  // ! errors thrown from here are not handled because the enclosing catch is not exhaustive
func d9() throws { do { throw E.a } catch let e as Int { } }
func e1() { for i in 1 { } }  // ! for-in loop requires 'Swift.Int' to conform to 'Sequence'
func e2() { for i in [1] { i = 2 } }  // ! cannot assign to value: 'i' is a 'let' constant
func e3() { if 1 { } }  // ! cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool'
func e4() { if let x = 1 { _ = x } }
func e5() { while let x = Optional(1), x { } }  // ! cannot convert value of type 'Swift.Int' to condition type 'Swift.Bool'
func e6() { let (a, b) = (1, 2, 3) }  // ! tuple pattern has the wrong length for tuple type '(Swift.Int, Swift.Int, Swift.Int)'
func e7() { let (a, a) = (1, 2) }  // ! invalid redeclaration of 'a'
func e8() { switch 1 { case let x, let y: break } }  // ! 'x' must be bound in every pattern | 'y' must be bound in every pattern
func e9() { switch (1, 2) { case (let x, 1), (1, let y): break; default: break } }  // ! 'x' must be bound in every pattern | 'y' must be bound in every pattern
func f1() { switch 1 { case let x: _ = x; case 2: break; default: break; default: break } }  // ! additional 'case' blocks cannot appear after the 'default' block of a 'switch'
func f2() { switch E.a { case .b(let x, let y): break; default: break } }  // ! tuple pattern has the wrong length for enum element 'b'
func f3() { switch E.a { case .c: break; default: break } }  // ! type 'statements.E' has no member 'c'
func f4() { switch E.a { case .a(1): break; default: break } }  // ! enum element 'a' has no associated values
func f5() { defer { return } }  // ! 'return' cannot transfer control out of a defer statement
func f6() { while true { defer { break } } }  // ! unlabeled 'break' is only allowed inside a loop or switch, a labeled break is required to exit an if or do
func f7() { l: do { l: do { } } }  // ! label 'l' cannot be reused on an inner statement
func f8() { do { break } }  // ! unlabeled 'break' is only allowed inside a loop or switch, a labeled break is required to exit an if or do
func f9() { l: do { continue l } }  // ! 'continue' cannot be used with a label that is not a loop's
func g1() { m: while true { break n } }  // ! cannot find label 'n' in scope
func g2() { _ = { return 1; return "a" } }  // ! this expression has no valid type
func g3() -> Int { { 1 } }  // ! cannot convert value of type '() -> Swift.Int' to return type 'Swift.Int'
func g4() { let c = C(); c.deinit() }  // ? deinitializers cannot be accessed
func g5() { let c = C(); c.init() }  // ! value of type 'statements.C' has no member 'init'
func g6() { C.m() }  // ! no way to call this with arguments of type ()
func g7() { let f = T.mu; _ = f }  // ! cannot reference 'mutating' method as function value
func g8() { var t = T(); let f = t.mu; _ = f }  // ! cannot reference 'mutating' method as function value
func g9() { let x = nil }  // ! 'nil' requires a contextual type
func h1() { let x = [] }  // ! empty collection literal requires an explicit type
func h2() { let x: Int }
func h3() { let x }  // ! type annotation missing in pattern
func h4() { var x; x = 1 }  // ! type annotation missing in pattern
func h5() { let _: Int }
func h6() { _ }  // ! '_' can only appear in a pattern or on the left side of an assignment
func h7() { let y = _ }  // ! '_' can only appear in a pattern or on the left side of an assignment
func h8() { (_, _) }  // ! '_' can only appear in a pattern or on the left side of an assignment | '_' can only appear in a pattern or on the left side of an assignment
func h9() { 1 + 1; "a"; C }  // ! expected member name or initializer call after type name
func i1() { C.self; Int }  // ! expected member name or initializer call after type name
func i2() { let i = Int; _ = i }  // ! expected member name or initializer call after type name
func i3(_ x: Int) { x() }  // ! cannot call value of non-function type 'Swift.Int'
func i4(_ x: Int) { x[0] }  // ! no subscript of 'Swift.Int' takes arguments of type (Swift.Int)
func i5(_ x: Int?) { x + 1 }  // ! operator '+' cannot be applied to operands of type 'Swift.Int?' and 'Swift.Int'
func i6(_ x: Int?) -> Int { x }  // ! cannot convert value of type 'Swift.Int?' to return type 'Swift.Int'
func i7(_ x: C?) { x.m() }  // ! value of type 'statements.C?' has no member 'm'
func i8(_ x: C) { x?.m(); x!.m() }  // ! cannot unwrap a value of non-optional type 'statements.C' | cannot unwrap a value of non-optional type 'statements.C'
func i9(_ x: Int) { x.foo = 1; Int.foo() }  // ! type 'Swift.Int' has no member 'foo' | value of type 'Swift.Int' has no member 'foo'
