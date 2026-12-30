// What is wrong with each line, in the order of the messages' text: `// ! message | message`.
// swiftc finds an error in the same lines, and in the one for SH8.

typealias A1 = B1; typealias B1 = A1  // ! type alias 'A1' references itself
class C1: C2 {}; class C2: C1 {}  // ! 'C1' inherits from itself
protocol P1: P2 {}; protocol P2: P1 {}  // ! protocol 'P1' refines itself | protocol 'P2' refines itself
struct S1 { var next: S1? }  // ! value type 'S1' cannot have a stored property that recursively contains it
struct S2 { var pair: (Int, S3) }; struct S3 { var back: S2 }  // ! value type 'S2' cannot have a stored property that recursively contains it | value type 'S3' cannot have a stored property that recursively contains it
enum E1 { case one(E1) }  // ! recursive enum 'E1' is not marked 'indirect'
enum E2: Int { case a, b }; enum E3: E2 { case x }  // ! raw type 'main.E2' is not expressible by a string, integer, or floating-point literal
struct N1: Equatable { var c: C1 }  // ! type 'main.N1' does not conform to protocol 'Equatable': nothing witnesses '==(_:_:)'
protocol Q { associatedtype T; func f(_: T); var v: Int { get set } }
struct W1: Q { func f(_: Int) {}; let v = 1 }  // ! type 'main.W1' does not conform to protocol 'Q': nothing witnesses 'v'
struct W2: Q {}  // ! type 'main.W2' does not conform to protocol 'Q': can't infer 'T' | type 'main.W2' does not conform to protocol 'Q': nothing witnesses 'f(_:)' | type 'main.W2' does not conform to protocol 'Q': nothing witnesses 'v'
struct W3: Q { func f(_: Int) {}; func f(_: String) {}; var v = 0 }  // ! type 'main.W3' does not conform to protocol 'Q': 'T' could be more than one type
struct D1: Hashable, Hashable {}  // ! redundant conformance of 'D1' to protocol 'Hashable'
extension D1: Equatable {}
func u1(_: Nope, _: Swift.Nope, _: Int.Nope) {}  // ! 'Nope' is not a member type of type 'Swift.Int' | cannot find type 'Nope' in scope | no type named 'Nope' in module 'Swift'
func u2(_: Array, _: Array<Int, Int>, _: Dictionary<Int>, _: Int<Int>) {}  // ! cannot specialize non-generic type 'Int' | generic type 'Array' specialized with too many type parameters (got 2, but expected 1) | generic type 'Dictionary' specialized with too few type parameters (got 1, but expected 2) | reference to generic type 'Array' requires arguments in <...>
func u3<T>(_: T.Element) {}  // ! 'Element' is not a member type of type 'A'
func u4<T: Sequence>(_: T, _: T.Nope) where T: Nope {}  // ! 'Nope' is not a member type of type 'A' | cannot find type 'Nope' in scope
func u5<T>(_: T) where T == Int, T == String {}  // ! no type for a generic parameter can be both 'Swift.Int' and 'Swift.String'
struct G<T: Hashable> { var t: T }
var g1: G<C1>  // ! global 'var' declaration requires an initializer expression or an explicitly stated getter | type 'main.C1' does not conform to protocol 'Hashable'
var g2: G<Any>  // ! global 'var' declaration requires an initializer expression or an explicitly stated getter | type 'Any' does not conform to protocol 'Hashable'
extension Nope { func f() {} }  // ! cannot find type 'Nope' in scope
extension Int: Q {}  // ! type 'Swift.Int' does not conform to protocol 'Q': can't infer 'T' | type 'Swift.Int' does not conform to protocol 'Q': nothing witnesses 'f(_:)' | type 'Swift.Int' does not conform to protocol 'Q': nothing witnesses 'v'
struct K1 { var x: Int { get { 1 } }; var y: some P1 }  // ! property declares an opaque return type, but has no initializer expression from which to infer an underlying type
class O1 { func f() {}; final func g() {}; init(a: Int) {} }
class O2: O1 { override func h() {}; override func g() {}; func f() {}; init() {} }  // ! 'g()' overrides a 'final' declaration | 'h()' does not override any member of its superclass | overriding declaration requires an 'override' keyword
struct T1: ~Copyable { var a: Int }; struct T2 { var t: T1 }  // ! stored property 't' of 'Copyable'-conforming struct 'T2' has non-'Copyable' type 'main.T1'
func t3(_: [T1], _: T1) {}  // ! parameter of noncopyable type 'main.T1' must specify ownership | type 'main.T1' does not conform to protocol 'Copyable'
class V1: Int {}  // ! inheritance from non-protocol, non-class type 'Swift.Int'
struct V2: C1 {}  // ! inheritance from non-protocol type 'main.C1'
// SH8: var i1 = i2, i2 = i1
let n1  // ! type annotation missing for 'n1'
func same() {}; func same() {}  // ! invalid redeclaration of 'same()'
struct Same {}; struct Same {}  // ! invalid redeclaration of 'Same'
protocol Cyc { associatedtype A: Cyc where A.A.A == A }
protocol Big { associatedtype A: Big; associatedtype B: Big where A.B == B.A, A.A == B.B }
typealias Deep = [[[[[[[[[[[[[[[[Int]]]]]]]]]]]]]]]]
subscript(x: Int) -> Int { 1 }  // ! 'subscript' may only be declared within a type
struct M1 { static subscript(x: Int) -> Nope { 1 }; deinit {} }  // ! cannot find type 'Nope' in scope | deinitializer cannot be declared in struct 'M1' that conforms to 'Copyable'
func th() throws(Int) {}  // ! thrown type 'Swift.Int' does not conform to the 'Error' protocol
func th2() throws(Nope) {}  // ! cannot find type 'Nope' in scope
struct Oops: Error {}
struct R1 { var r: Result<T1, Oops> }  // ! stored property 'r' of 'Copyable'-conforming struct 'R1' has non-'Copyable' type 'Swift.Result<main.T1, main.Oops>'
struct R2: ~Copyable { var r: Result<T1, Oops>, s: Result<Int, Oops> }
enum R3 { case a(T1) }  // ! associated value 'a' of 'Copyable'-conforming enum 'R3' has non-'Copyable' type 'main.T1'
protocol F1 { func f() }; protocol F2 { func f() }
struct F3: F1, F2 {}  // ! type 'main.F3' does not conform to protocol 'F1': nothing witnesses 'f()' | type 'main.F3' does not conform to protocol 'F2': nothing witnesses 'f()'
extension F1 where Self: Hashable { func f() {} }; extension F1 where Self: Comparable { func f() {} }
struct F4: F1, Hashable, Comparable { static func < (a: F4, b: F4) -> Bool { true } }  // ! type 'main.F4' does not conform to protocol 'F1': 'f()' has more than one possible witness
func some1(_: some Nope, _: any Nope) -> some Hashable { 1 }  // ! cannot find type 'Nope' in scope | cannot find type 'Nope' in scope
struct X1<let n: Int> {}; var x1: X1<Int>; var x2: X1<3>  // ! cannot pass type 'Swift.Int' as a value for generic value 'n' | global 'var' declaration requires an initializer expression or an explicitly stated getter | global 'var' declaration requires an initializer expression or an explicitly stated getter
final class Z1 {}; class Z2: Z1 {}  // ! inheritance from a final class 'main.Z1'
func z3(_: borrowing T1, _: consuming T1, _: inout T1, _: __shared T1) {}
func z4<T: ~Copyable>(_: T) {}  // ! parameter of noncopyable type 'A' must specify ownership
class Z5 { required init() {}; convenience init(b: Int) { self.init() } }; class Z6: Z5 { init(b: Int) {}; required init() {} }
struct Z7: Collection { var startIndex: Int { 0 } }  // ! type 'main.Z7' does not conform to protocol 'Collection': nothing witnesses 'endIndex' | type 'main.Z7' does not conform to protocol 'Collection': nothing witnesses 'index(after:)' | type 'main.Z7' does not conform to protocol 'Collection': nothing witnesses 'subscript(_:)'
protocol DA { associatedtype E = Int }; protocol DB { associatedtype E = String }; protocol DC: DA { associatedtype E = Bool }
struct D1: DA, DB { var e: E }  // ! 'E' has different defaults in 'DA' and 'DB', and which one counts here is not supported; add a typealias to 'D1' | invalid redeclaration of 'D1'
struct D2: DA, DB { func f() { let e: E? = nil; _ = e } }; func d2(_: D2.E) {}; struct D3: DC, DA { var e: E }
struct D4: DA, DB { typealias E = Int; var e: E }
