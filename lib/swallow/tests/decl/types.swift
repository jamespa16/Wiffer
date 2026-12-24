func a1(a: consuming inout Int) { }  // ! parameter may have at most one of the 'inout', 'borrowing', or 'consuming' specifiers
func a2(a: (Int, inout Int)) { }  // ! 'inout' may only be used on parameters
func a3(a: [inout Int]) { }  // ! 'inout' may only be used on parameters
func a4(a: @escaping Int) { }  // ! '@escaping' only applies to function types
func a5(a: @autoclosure Int) { }  // ! '@autoclosure' only applies to function types
func a6(a: @escaping (() -> Void)?) { }  // ! closure is already escaping in optional type argument
func a7(a: @autoclosure () -> Int...) { }  // ! '@autoclosure' must not be used on variadic parameters
func a8(a: inout Int...) { }  // ! 'inout' must not be used on variadic parameters
enum E9 { case a(a: inout Int) }  // ! 'inout' may only be used on function or initializer parameters
enum E10 { case a(a: borrowing Int) }  // ! 'borrowing' may only be used on function or initializer parameters
enum E11 { case a(a: @escaping () -> Void) }  // ! '@escaping' may only be used in function parameter position
struct S12 { subscript(a: inout Int) -> Int { 0 } }  // ! 'inout' may only be used on function or initializer parameters
struct S13 { subscript(a: borrowing Int) -> Int { 0 } }  // ! 'borrowing' may only be used on function or initializer parameters
struct S14 { subscript(a: consuming Int) -> Int { 0 } }  // ! 'consuming' may only be used on function or initializer parameters
func a15() -> @escaping () -> Void { {} }  // ! '@escaping' may only be used in function parameter position
var a16: @escaping () -> Void = {}  // ! '@escaping' may only be used in function parameter position
var a17: @autoclosure () -> Int = 1  // ! '@autoclosure' may only be used on parameters | cannot convert value of type 'Swift.Int' to specified type '() -> Swift.Int'
func a18(a: [@escaping () -> Void]) { }  // ! '@escaping' may only be used in function parameter position
func a19(a: (@escaping () -> Void, Int)) { }  // ! '@escaping' may only be used in function parameter position
typealias A20 = @escaping () -> Void  // ! '@escaping' may only be used in function parameter position
func a21() -> inout Int { fatalError() }  // ! 'inout' may only be used on parameters
var a22: inout Int = 1  // ! 'inout' may only be used on parameters
func a23(a: @autoclosure (Int) -> Int) { }  // ! argument type of '@autoclosure' parameter must be '()'
func a24(a: (inout Int) -> Void, b: (borrowing Int) -> Void, c: (@escaping () -> Void) -> Void) { }
func a25(a: (inout Int...) -> Void) { }  // ! 'inout' must not be used on variadic parameters
func a26(a: inout Int = 1) { }  // ! cannot provide default value to inout parameter 'a'
func a27() { let f = { (a: Int, a: Int) in }; f(1, 2) }  // ! invalid redeclaration of 'a'
func a28() { let f = { (a: inout Int...) in } }  // ! 'inout' must not be used on variadic parameters | the closure's parameter has no valid type
func a29(a: @convention(c) (Int) -> Void, b: @convention(foo) () -> Void) { }  // ! '@convention(foo)' isn't supported
func a30(a: @Sendable Int) { }  // ! '@Sendable' only applies to function types
func a31(a: @foo Int) { }  // ! unknown attribute 'foo'
func a32(a: inout borrowing Int) { }  // ! parameter may have at most one of the 'inout', 'borrowing', or 'consuming' specifiers
func a33(a: borrowing borrowing Int) { }  // ! parameter may have at most one of the 'inout', 'borrowing', or 'consuming' specifiers
func a34(a: __owned Int, b: __shared Int, c: __owned inout Int) { }  // ! parameter may have at most one of the 'inout', 'borrowing', or 'consuming' specifiers
func a35(a: (Int...) -> Void) { }
func a36(a: (Int..., Int)) { }  // ! variadic parameter cannot appear outside of a function parameter list
func a37() -> (Int...) { fatalError() }  // ! variadic parameter cannot appear outside of a function parameter list
struct S39 { var x: @escaping () -> Void }  // ! '@escaping' may only be used in function parameter position
func a40(a: Optional<inout Int>) { }  // ! 'inout' may only be used on parameters
func a41(a: @escaping @autoclosure () -> Int, b: @autoclosure @escaping () -> Int) { }
typealias A42 = () -> Void
func a43(a: @escaping A42) { }
func a44(a: inout (() -> Void)) { }
func a46(a: isolated Int) { }  // ! 'isolated' is not supported: Wiffer has no concurrency
func a47(a: sending Int, b: _const Int) { }
func a49(a: @escaping () throws -> Void = { }) { }
func a50<T>(a: @escaping T, _: T) { }  // ! '@escaping' only applies to function types
func a51(a: any (Int)) { }  // ! 'any' has no effect on concrete type 'Swift.Int'
func a52(a: Int.Type.Protocol) { }  // ! cannot use 'Protocol' with non-protocol type 'Swift.Int.Type'
func a53(a: ~Copyable) { }  // ! parameter of noncopyable type 'any Any<Self: ~Swift.Copyable>' must specify ownership
func a54(a: any ~Copyable) { }  // ! parameter of noncopyable type 'any Any<Self: ~Swift.Copyable>' must specify ownership
func a55(a: some ~Copyable) { }  // ! parameter of noncopyable type 'A' must specify ownership
func a56(a: borrowing some ~Copyable) { }
func a57(a: Int & String) { }  // ! only protocols and a class can be composed with '&'
func a58(a: some Int) { }  // ! type 'A' constrained to non-protocol, non-class type 'Swift.Int'
func a59() -> some Equatable {  }  // ! 'a59()' declares an opaque return type, but has no return statements in its body from which to infer an underlying type
func a60(a: inout some Equatable, b: (some Equatable) -> Void) { }  // ! 'some' cannot appear in parameter position in a function type | generic parameter 'some' is not used in function signature
func a61(a: () -> some Equatable) { }
func a62(a: [some Equatable], b: (some Equatable)?) { }
typealias A63 = some Equatable  // ! 'some' types are only permitted in parameters, results and variables
struct S64 { let a: some Equatable }  // ! property declares an opaque return type, but has no initializer expression from which to infer an underlying type
func a65(a: (a: Int, a: Int)) { }  // ! cannot create a tuple with a duplicate element label
func a66(a: (a: Int)) { }  // ! cannot create a single-element tuple with an element label
func a67() -> (a: Int) { 1 }  // ! cannot create a single-element tuple with an element label
class C68 { func f<T>(_ t: T) {} ; func g() {} }
open class C69 { open func f<T>(_ t: T) {} ; public init() {} }  // ! generic instance method 'f' in a class cannot be 'open' in Embedded Swift
class C70: C68 { override func f<T>(_ t: T) {} }  // ! generic 'f(_:)' in a class cannot override another method in Embedded Swift
func a71(_ x: Any) -> Bool { x is any Equatable }  // ! cannot perform a dynamic cast to a type involving protocol 'Equatable' in Embedded Swift
func a72(_ x: Any) -> (any CustomStringConvertible)? { x as? any CustomStringConvertible }  // ! cannot perform a dynamic cast to a type involving protocol 'CustomStringConvertible' in Embedded Swift
func a73(a: @noescape () -> Void) { }  // ! unknown attribute 'noescape'
func a74(a: @MainActor () -> Void) { }  // ! unknown attribute 'MainActor'
func a75(a: _ , b: [_]) { }  // ! a type placeholder is not allowed here | a type placeholder is not allowed here
func a76(a: Int?.Type, b: (Int).Type, c: Int!, d: [Int!], e: Int!!) { }  // ! using '!' is not allowed here; perhaps '?' was intended? | using '!' is not allowed here; perhaps '?' was intended?
func a77() -> Int! { 1 }
var a78: (Int!) -> Int! = { $0 }  // ! using '!' is not allowed here; perhaps '?' was intended? | using '!' is not allowed here; perhaps '?' was intended?
