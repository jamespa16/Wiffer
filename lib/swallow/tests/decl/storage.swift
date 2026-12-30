protocol P1 { var v: Int { get; set } }  // ! unexpected code '; set' in variable
protocol P2 { subscript(a: Int) -> Int { get; set } }  // ! unexpected code '; set' in subscript
class C1 { var z = 0; var a: Int { get; set(v) { } } }  // ! unexpected code '; set(v)' in accessor
class C2 { var z = 0; subscript(a: Int) -> Int { get; set(v) { } } }  // ! unexpected code '; set(v)' in accessor
class C3 { var z = 0; var a: Int { get; didSet { } } }  // ! unexpected code '; didSet' in accessor
class C4 { var a: Int { get { 1 } set } }  // ! expected '{' to start the definition of 'set'
class C5 { var a: Int { get set { } } }  // ! unexpected code 'set' in accessor
struct S5 { var a: Int { get set } }  // ! expected '{' to start the definition of 'get' | expected '{' to start the definition of 'set'
struct S6 { subscript(i: Int) -> Int { get } }  // ! expected '{' to start the definition of 'get'
var g1: Int { get; set { } }  // ! unexpected code '; set' in accessor
func f1<let N: Int>() {}  // ! generic parameter 'N' is not used in function signature
func f2<let N: Int>(_ x: InlineArray<N, Int>) {}
class A {}
class B: A {}
class P { private(set) var x: A = A(); init() { } }
class Q: P { override var x: B { get { B() } } }  // ! cannot override mutable property 'x' of type 'storage.A' with covariant type 'storage.B'
class R: P { override var x: B { get { B() } set { } } }  // ! cannot override mutable property 'x' of type 'storage.A' with covariant type 'storage.B'
protocol P3 { let v: Int { get } }  // ! 'let' declarations cannot be computed properties
struct S7 { let v: Int { get { 1 } } }  // ! 'let' declarations cannot be computed properties
struct S8 { let v: Int { 1 } }  // ! 'let' declarations cannot be computed properties
func f3() { case a }  // ! 'case' can only appear inside a 'switch' statement or 'enum' declaration | expected an expression
func f4() { final case a, b(Int) }  // ! 'case' can only appear inside a 'switch' statement or 'enum' declaration | cannot find 'final' in scope | consecutive statements on a line must be separated by newline or ';' | expected an expression
func f5() { associatedtype A }  // ! associated types can only be defined in a protocol
func f6() { import Swift }  // ! an import is only valid at file scope
func f7() { deinit {} }  // ! deinitializers may only be declared within a class or noncopyable type
func f8() { subscript(a: Int) -> Int { 1 } }  // ! 'subscript' may only be declared within a type
func f9() { init() {} }  // ! 'init' may only be declared within a type
nonisolated var n1: Int = 0  // ! 'nonisolated' cannot be applied to mutable stored properties
struct S9 { nonisolated var n2: Int = 0; nonisolated let n3 = 1; nonisolated var n4: Int { 1 } }  // ! 'nonisolated' cannot be applied to mutable stored properties
func h1() { nonisolated var n5: Int { 0 }; nonisolated let n6 = 1; _ = n6; _ = n5 }  // ! 'nonisolated' cannot be applied to local variables
protocol P4 { _const var a: Int { get }; _const static var b: Int { get } }  // ! 'static' is required for a '_const' variable declaration
