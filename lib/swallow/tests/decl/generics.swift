protocol P { associatedtype A; func p() -> A }
protocol Q: P where A == Int {}
class C {}
class D: C {}
struct I: P { func p() -> Int { 1 } }
struct S<T> { var t: T }
struct H<K: Hashable> { var k: K }
typealias A1 = A1  // ! type alias 'A1' references itself
typealias A2 = A3  // ! type alias 'A2' references itself
typealias A3 = [A2]
class A4: A4 {}  // ! 'A4' inherits from itself
class A5: A6 {}  // ! 'A5' inherits from itself
class A6: A5 {}
protocol A7: A7 {}  // ! protocol 'A7' refines itself
protocol A8: A9 {}  // ! protocol 'A8' refines itself
protocol A9: A8 {}  // ! protocol 'A9' refines itself
struct B1 { var x: B1 }  // ! value type 'B1' cannot have a stored property that recursively contains it
enum B2 { case a(B2) }  // ! recursive enum 'B2' is not marked 'indirect'
struct B3 { var x: B4 }  // ! value type 'B3' cannot have a stored property that recursively contains it
struct B4 { var x: B3? }  // ! value type 'B4' cannot have a stored property that recursively contains it
struct B5<T> { var x: T }
struct B6 { var x: B5<B6> }  // ! value type 'B6' cannot have a stored property that recursively contains it
struct B7 { var x: [B7]; var y: (B7, Int)? }  // ! value type 'B7' cannot have a stored property that recursively contains it
func c1<T: Int>(_ t: T) {}  // ! type 'A' constrained to non-protocol, non-class type 'Swift.Int'
func c2<T: C & D>(_ t: T) {}  // ? protocol-constrained type cannot contain class 'D' because it already contains class 'C'
func c3<T>(_ t: T) where T: C, T: P, T == D {}  // ! type 'generics.D' does not conform to protocol 'P'
func c4<T>(_ t: T) where T == Int, T == String {}  // ! same-type requirement makes 'Swift.Int' and 'Swift.String' equal, which they are not
func c5<T>(_ t: T) where T.A == Int {}  // ! 'A' is not a member type of type 'A'
func c6<T: P>(_ t: T) where T.B == Int {}  // ! 'B' is not a member type of type 'A'
func c7<T: P>(_ t: T) where T.A: Int {}  // ! type 'A.A' constrained to non-protocol, non-class type 'Swift.Int'
func c8<T: P>(_ t: T) where T.A == T {}
func c9<T, U>(_ t: T, _ u: U) where T == U, U == S<T> {}  // ? cannot build rewrite system for generic signature; concrete type nesting limit exceeded
func d1(_ x: P) {}
func d2(_ x: any P<Int>) {}  // ! protocol type 'P' specialized with too many type arguments (got 1, but expected 0)
func d3(_ x: S) {}  // ! reference to generic type 'S' requires arguments in <...>
func d4(_ x: S<Int, Int>) {}  // ! generic type 'S' specialized with too many type parameters (got 2, but expected 1)
func d5(_ x: Int<Int>) {}  // ! cannot specialize non-generic type 'Int'
func d6(_ x: H<S<Int>>) {}  // ! type 'generics.S<Swift.Int>' does not conform to protocol 'Hashable'
func d7<T>(_ x: H<T>) {}
func d8<T>(_ x: T) -> H<T> { fatalError() }
func d9(_ x: some P, _ y: any C) {}  // ! 'any' has no effect on concrete type 'generics.C'
func e1() -> some Int { 1 }  // ! a 'some' type must specify only 'Any', 'AnyObject', protocols, and/or a base class
func e2() -> any Int { 1 }  // ! 'any' has no effect on concrete type 'Swift.Int'
var e3: some P  // ! global 'var' declaration requires an initializer expression or an explicitly stated getter | property declares an opaque return type, but has no initializer expression from which to infer an underlying type
var e4: some P = 1  // ! return type of 'e4' requires that 'Swift.Int' conform to 'generics.P'
var e5: some P { I() }
let e6: (some P, some P) = (I(), I())
struct E7 { var x: some P }  // ! property declares an opaque return type, but has no initializer expression from which to infer an underlying type
struct E8: P { typealias A = String; func p() -> Int { 1 } }  // ! type 'generics.E8' does not conform to protocol 'P': nothing witnesses 'p()'
struct E9: Q { func p() -> String { "" } }  // ! type 'generics.E9' does not conform to protocol 'P': can't infer 'A' | type 'generics.E9' does not conform to protocol 'P': nothing witnesses 'p()'
struct F1: P { }  // ! type 'generics.F1' does not conform to protocol 'P': can't infer 'A' | type 'generics.F1' does not conform to protocol 'P': nothing witnesses 'p()'
struct F2<T>: P { func p() -> T { fatalError() } }
extension F2: Equatable {}
extension F2: P {}  // ! redundant conformance of 'F2' to protocol 'P'
struct F3: Equatable, Equatable {}  // ! redundant conformance of 'F3' to protocol 'Equatable'
struct F4: Hashable { var x: S<Int> }  // ! type 'generics.F4' does not conform to protocol 'Equatable': nothing witnesses '==(_:_:)' | type 'generics.F4' does not conform to protocol 'Hashable': nothing witnesses 'hash(into:)'
enum F5: Int { case a = 1, b = 1 }  // ! raw value for enum case is not unique
enum F6: Int { case a = "x" }  // ! cannot convert value of type 'Swift.String' to specified type 'Swift.Int'
enum F7: Int { case a(Int) }  // ! enum with raw type cannot have cases with arguments
enum F8: S<Int> { case a }  // ! cannot convert value of type 'Swift.Int' to specified type 'generics.S<Swift.Int>' | raw type 'generics.S<Swift.Int>' is not expressible by a string, integer, or floating-point literal
enum F9: Double { case a = 1.5, b }  // ! enum case must declare a raw value when the preceding raw value is not an integer
enum G1: String, Int { case a }  // ! raw type 'Swift.Int' must appear first in the enum inheritance clause
enum G2: Hashable, Int { case a }  // ! raw type 'Swift.Int' must appear first in the enum inheritance clause
struct G3: C {}  // ! inheritance from non-protocol type 'generics.C'
struct G4: Int {}  // ! inheritance from non-protocol type 'Swift.Int'
class G5: P, C { func p() -> Int { 1 } }  // ! superclass 'generics.C' must appear first in the inheritance clause
class G6: C, D {}  // ! superclass 'generics.D' must appear first in the inheritance clause
protocol G7: C {}
protocol G8: Int {}  // ! type 'A' constrained to non-protocol, non-class type 'Swift.Int'
struct G9: G7 {}  // ! non-class type 'generics.G9' cannot conform to class protocol 'G7' | type 'generics.G9' does not conform to protocol 'G7': 'generics.G9' does not inherit from 'generics.C'
class H1: G7 {}  // ! type 'generics.H1' does not conform to protocol 'G7': 'generics.H1' does not inherit from 'generics.C'
class H2: D, G7 {}
extension Int: G8 {}
extension Foo {}  // ! cannot find type 'Foo' in scope
extension S<Int> { func f() {} }
extension S where T == Int { var y: Int }  // ! extensions must not contain stored properties
extension S { case a }  // ! enum 'case' is not allowed outside of an enum
extension C { var z = 1; deinit {}; init() {} }  // ! deinitializers may only be declared within a class or noncopyable type | designated initializer cannot be declared in an extension of 'C'; did you mean this to be a convenience initializer? | extensions must not contain stored properties | invalid redeclaration of synthesized 'init()'
extension C { init(a: Int) {}; convenience init(b: Int) { self.init() } }  // ! ambiguous use of 'init()' | designated initializer cannot be declared in an extension of 'C'; did you mean this to be a convenience initializer?
struct H3 { init() { } ; convenience init(a: Int) { self.init() } }  // ! initializers in structs are not marked with 'convenience'
struct H4 { required init() {} }  // ! 'required' initializer in non-class type
struct H5 { override func f() {}; final var x = 1; static final func g() {} }  // ! 'override' can only be specified on class members | only classes and class members may be marked with 'final' | only classes and class members may be marked with 'final'
struct H6<T, T> {}  // ! invalid redeclaration of 'T'
struct H7<T> { func f<T>(_ t: T) {} }
struct H8<let n: Int> { let x: InlineArray<n, Int> }
func h9(_ x: H8<Int>, _ y: S<3>) {}  // ! cannot pass type '3' as a type for generic parameter 'T' | cannot pass type 'Swift.Int' as a value for generic value 'n' | type '3' does not conform to protocol 'Copyable'
func i1(_ x: H8<3>) -> H8<-1> { fatalError() }
func i2<let n: Int>(_ x: H8<n>) -> Int { n }
func i3<each T>(_ t: repeat each T) {}
func i4<each T>(_ t: T) {}  // ! generic parameter 'T' is not used in function signature | type pack 'T' must be referenced with 'each'
struct I5<each T, each U> {}  // ! generic type cannot declare more than one type pack
func i6(_ x: Int..., _ y: Int) {}  // ! a parameter following a variadic parameter requires a label
func i7(_ x: Int = "a", _ y: String = 1) {}  // ! cannot convert value of type 'Swift.Int' to default argument type 'Swift.String' | cannot convert value of type 'Swift.String' to default argument type 'Swift.Int'
func i8<T>(_ x: T = 1) {}
func i9(_ x: () -> Void = {}, y: @escaping () -> Void) {}
func j1(_ x: @escaping Int) {}  // ! '@escaping' only applies to function types
func j2(_ x: @autoclosure Int) {}  // ! '@autoclosure' only applies to function types
func j3(_ x: @autoclosure (Int) -> Int) {}  // ! argument type of '@autoclosure' parameter must be '()'
var j4: @escaping () -> Void = {}  // ! '@escaping' may only be used in function parameter position
var j5: inout Int  // ! 'inout' may only be used on parameters | global 'var' declaration requires an initializer expression or an explicitly stated getter
func j6() -> inout Int { fatalError() }  // ! 'inout' may only be used on parameters
func j7(_ x: [inout Int]) {}  // ! 'inout' may only be used on parameters
var j8: @convention(c) (S<Int>) -> Void = { _ in }  // ! '(generics.S<Swift.Int>) -> ()' is not representable in C, so it cannot be used with '@convention(c)'
var j9: @convention(foo) () -> Void  // ! '@convention(foo)' isn't supported | global 'var' declaration requires an initializer expression or an explicitly stated getter
