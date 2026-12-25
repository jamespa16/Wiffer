struct N: ~Copyable { var x = 1 }
func op() -> some Equatable { 1 }
let g1 = op()  // ! property definition has inferred type '<<opaque return type of escapes.op>>.0', involving the 'some' return type of another declaration
struct A { let a = op(); var b = [op()]; static let c = op() }  // ! property definition has inferred type '<<opaque return type of escapes.op>>.0', involving the 'some' return type of another declaration | property definition has inferred type '<<opaque return type of escapes.op>>.0', involving the 'some' return type of another declaration | property definition has inferred type '[<<opaque return type of escapes.op>>.0]', involving the 'some' return type of another declaration
class Cx { var a = op(); lazy var l = op() }  // ! property definition has inferred type '<<opaque return type of escapes.op>>.0', involving the 'some' return type of another declaration | property definition has inferred type '<<opaque return type of escapes.op>>.0', involving the 'some' return type of another declaration
struct B { var n: N { get throws { N() } } }  // ! getter of noncopyable type cannot be 'throws'
protocol P { var a: Int { mutating get nonmutating set }; var b: Int { nonmutating get mutating set } }
struct C { var a: Int { mutating get { 1 } nonmutating set { } }; var b: Int { mutating get { 1 } _modify { fatalError() } }; subscript(i: Int) -> Int { nonmutating _read { yield 1 } mutating set { } } }
struct D { var a: Int { mutating _read { yield 1 } nonmutating _modify { fatalError() } }; let (x, y) = (1, 2); let (z, w): (Int, Int); var _ = 1; var (_, _) = (1, 2) }  // ! binding multiple 'let' stored properties from a single initializer expression in a struct is unsupported | property declaration does not bind any variables | property declaration does not bind any variables
let _ = 1  // ! global variable declaration does not bind any variables
var _: Int { 1 }  // ! global variable declaration does not bind any variables
func f1(_ x: inout Int) { let c = { x += 1 }; c(); let d: () -> Void = { x = 1 }; d(); func l() { x = 2 }; l(); let e = l; e(); esc { x = 1 }; esc(l); noesc { x = 1 }; noesc(l) }
func esc(_ f: @escaping () -> Void) { }
func noesc(_ f: () -> Void) { f() }
func f2(_ f: () -> Void) { esc(f); let g = f; g(); esc { f() }; noesc { f() }; noesc(f); let h = { f() }; h(); func l() { f() }; l(); esc(l); _ = [f]; _ = (f, 1); var k = f; k = f; _ = k }  // ! no way to call this with arguments of type (() -> ()) | this expression has no valid type
func f3(_ f: () -> Void) -> () -> Void { f }  // ! using non-escaping function in a context expecting an '@escaping' closure
func f4(_ f: (() -> Void)?) { esc(f!); if let f { esc(f) } }
func f5(_ a: @autoclosure () -> Int) { esc { _ = a() }; let b = a; _ = b; f5(a()) }
struct E { mutating func m() { esc { self.x = 1 }; noesc { self.x = 1 }; let c = { self.x }; _ = c }; var x = 1; init() { esc { self.x = 2 } } }
func f6() { typealias T = Int; struct L<U> { var t: T; func g() -> U { fatalError() } }; let v = 1; struct M { func g() -> Int { v } }; enum O { static let q = v } }  // ! cannot find 'v' in scope | struct declaration cannot close over value 'v' defined in outer scope
func f7<T>(_ t: T) { struct L { var t: T }; class K { func g(_ x: T) { } }; func l(_ x: T) { }; let c = { (x: T) in }; _ = c; enum I<U> { case a(T, U) }; protocol Q { func h(_ x: T) }; extension Int { } }  // ! an extension is only valid at file scope | protocol 'Q' cannot be nested in a generic context | this declaration is only valid at file scope | type 'I' cannot be nested in generic function 'f7' | type 'K' cannot be nested in generic function 'f7' | type 'L' cannot be nested in generic function 'f7'
func f8() { let n = N(); esc { _ = n.x }; esc { _ = consume n }; func l() { _ = n.x }; l() }
func f9(_ n: borrowing N) { esc { _ = n.x }; noesc { _ = n.x } }
func g2(_ n: consuming N) { esc { _ = n.x }; noesc { _ = consume n } }
