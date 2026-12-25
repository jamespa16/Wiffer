@inline(foo) func a1() {}  // ! unknown option 'foo' for attribute '@inline'
@inline func a2() {}  // ! expected '(' in '@inline' attribute
@inline(never) func a3() {}
@_silgen_name func a4()  // ! expected '(' in '@_silgen_name' attribute
@_silgen_name("x") func a5()
@_silgen_name(x) func a6()  // ! expected string literal in '@_silgen_name' attribute
@available(foo, *) func a7() {}  // ! unknown platform or option 'foo' in '@available' attribute
@available func a8() {}  // ! expected '()' in attribute | expected argument for '@available ' attribute
@available(*, unavailable, message: 1) func a9() {}  // ! expected value to end availability argument | unexpected code '1' in attribute
@available(*, deprecated, renamed: "x", foo: 2) func a10() {}  // ! unexpected code ': 2' in attribute
@available(swift 5) func a11() {}
@available(macOS 10.15, *) func a12() {}
@available(*, unavailable, message: "x") func a13() {}
@available(swift, introduced: 4.2) func a14() {}
@_semantics func a15() {}  // ! expected '(' in '@_semantics' attribute
@_semantics("x") func a16() {}
@_optimize(foo) func a17() {}  // ! unknown option 'foo' for attribute '@_optimize'
@_optimize(none) func a18() {}
@_effects(foo) func a19() {}
@_effects(readnone) func a20() {}
@_cdecl func a21() {}  // ! expected '(' in '@_cdecl' attribute
@_cdecl("a b") func a22() {}
@_cdecl("ab") func a23() {}
@frozen struct S24 {}  // ! '@frozen' can only be applied to '@usableFromInline', package, or public declarations, but 'S24' is internal
@frozen public struct S25 { var a: Int }
@inlinable(foo) public func a26() {}  // ? expected declaration
@discardableResult() func a27() -> Int { 1 }  // ! '@discardableResult' takes no arguments
@discardableResult(1) func a28() -> Int { 1 }  // ! '@discardableResult' takes no arguments
@discardableResult func a29() {}
@_specialize(where T == Int) func a30<T>(_ t: T) {}
@_specialize(where T == String, U == Int) func a31<T>(_ t: T) {}  // ? cannot find type 'U' in scope
@_specialize func a32<T>(_ t: T) {}  // ! expected '()' in attribute | expected argument for '@_specialize ' attribute
@_alignment(3) struct S33 { var a = 1 }  // ! alignment value must be a power of two
@_alignment(16) struct S34 { var a = 1 }
@_alignment struct S35 { var a = 1 }  // ! expected '(' in '@_alignment' attribute
@_alignment(x) struct S36 { var a = 1 }  // ! alignment value must be a positive integer literal
protocol P37 { func f() }
struct S38: P37 { @_implements(P37, f()) func g() {} }
struct S39: P37 { @_implements(P37, h()) func g() {}; func f() {} }  // ! protocol 'P37' has no member 'h()'
struct S40: P37 { @_implements(Foo, f()) func g() {}; func f() {} }  // ! cannot find type 'Foo' in scope
struct S41 { @_implements(P37, f()) func f() {} }  // ! containing type 'S41' does not conform to protocol 'P37'
@exclusivity(foo) var a42 = 1  // ! unknown option 'foo' for attribute '@exclusivity'
@exclusivity(unchecked) var a43 = 1
@_extern(c) func a44()  // ? '@_extern' requires '-enable-experimental-feature Extern'
@_extern(c, "x") func a45()  // ? '@_extern' requires '-enable-experimental-feature Extern'
@_extern(foo) func a46()  // ? expected '_extern' option such as 'c'
@_section("x") let a47 = 1
@_section func a48() {}  // ! expected '(' in '@_section' attribute
@used var a49 = 1
@section("a,b") let a50 = 1
@_documentation(visibility: foo) func a51() {}  // ! expected 'internal' in @_documentation argument | unexpected code 'foo' in attribute
@_spi(X) public func a52() {}
@_spi func a53() {}  // ! expected '(' in '@_spi' attribute
@backDeployed(before: macOS 12) public func at54() {}
@_dynamicReplacement(for: a3) func a55() {}
@dynamicMemberLookup struct S56 {}  // ! '@dynamicMemberLookup' requires 'S56' to have a 'subscript(dynamicMember:)' method
@dynamicCallable struct S57 {}  // ! '@dynamicCallable' requires 'S57' to have a 'dynamicallyCall' method
@propertyWrapper struct S58 {}  // ! property wrapper type 'S58' does not contain a non-static property named 'wrappedValue'
@resultBuilder struct S59 {}  // ! result builder must provide at least one static 'buildBlock' method, or 'buildPartialBlock(first:)' and 'buildPartialBlock(accumulated:next:)'
@main struct S60 {}  // ! 'S60' is annotated with '@main' and must provide a main static function of type () -> Void or () throws -> Void
@globalActor struct S61 {}  // ! missing 'Actor' declaration, probably because the '_Concurrency' module was not imported
@_transparent func a62() {}
@_typeEraser(S25) protocol P63 {}  // ? type eraser 'S25' must conform to protocol 'P63'
@_originallyDefinedIn(module: "x", macOS 1) public func a64() {}
@warn_unqualified_access func a65() {}  // ! only methods can be declared '@warn_unqualified_access'
@_disfavoredOverload func a66() {}
@_hasStorage var a67: Int  // ? global 'var' declaration requires an initializer expression or an explicitly stated getter
@_rawLayout(size: 4, alignment: 4) struct S68 {}  // ! '@_rawLayout' needs the experimental feature 'RawLayout', which isn't enabled
@_rawLayout(size: 4, alignment: 4) struct S69: ~Copyable {}  // ! '@_rawLayout' needs the experimental feature 'RawLayout', which isn't enabled
@_nonSendable struct S70 {}
@unchecked struct S71 {}  // ! attribute '@unchecked' can only be applied to types, not declarations
struct S72: @unchecked P37 { func f() {} }
struct S73: @retroactive P37 { func f() {} }  // ! '@retroactive' only applies in inheritance clauses in extensions
struct S74: @foo P37 { func f() {} }  // ! '@foo' cannot be used in an inheritance clause | unknown attribute 'foo'
precedencegroup G75 { higherThan: G76 }  // ! cycle in 'higherThan' relation
precedencegroup G76 { higherThan: G75 }  // ! cycle in 'higherThan' relation
precedencegroup G77 { associativity: foo }  // ! Expected 'none', 'left', or 'right' after 'associativity'
precedencegroup G78 { higherThan: Foo }  // ! unknown precedence group 'Foo'
precedencegroup G79 { assignment: 1 }  // ! expected 'true' in 'assignment' property of precedencegroup | unexpected code '1' in precedencegroup
precedencegroup G80 { associativity: left associativity: right }  // ! 'associativity' attribute for precedence group declared multiple times
precedencegroup G81 { foo: left }  // ! unexpected code 'foo: left' in precedencegroup
infix operator ++++ : Foo  // ! unknown precedence group 'Foo'
infix operator +++++ : G78, G79  // ? consecutive statements on a line must be separated by ';'
prefix operator ++++ : AdditionPrecedence  // ! only infix operators may declare a precedence
infix operator ++++  // ! redefinition of infix operator '++++'
infix operator ++++  // ! redefinition of infix operator '++++'
precedencegroup G78 { }  // ! redefinition of precedence group 'G78'
func a88(@inline(never) _ a: Int) {}  // ! '@inline' attribute cannot be applied to this declaration
func a89() { @inline(never) func g() {}; g(); @available(*, unavailable) let x = 1; _ = x }  // ! stored properties cannot be marked unavailable with '@available'
@abi(func a90()) func a90() {}
@_unavailableInEmbedded func a91() {}
@implementation extension S25 { }  // ! '@implementation' used without specifying the language being implemented
@_expose(Cxx) func a93() {}
@safe func a94() {}
@unsafe(1) func a95() {}  // ! unknown option '1' for attribute '@unsafe'
@_lifetime(a) func a96(a: Int) {}  // ! '@_lifetime' needs the experimental feature 'Lifetimes', which isn't enabled
@nonexhaustive public enum E97 { case a }
@nonobjc func a98() {}  // ! only class members and extensions of classes can be declared '@nonobjc'
@objcMembers class C99 {}  // ! Objective-C interoperability is disabled
@const let a100 = 1  // ! '@const' needs the experimental feature 'CompileTimeValues', which isn't enabled
@c func a101() {}
@c(foo) func a102() {}
@specialized(where T == Int) func a103<T>(_ t: T) {}
