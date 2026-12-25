func th() throws -> Int { 1 }
var g1 = th()  // ! call can throw but is not marked with 'try'
var g2 = try th()  // ! errors thrown from here are not handled
struct S3 { var a = th() }  // ! call can throw but is not marked with 'try'
struct S4 { var a = try th() }  // ! errors thrown from here are not handled
struct S5 { static var a = try th() }  // ! errors thrown from here are not handled
class C6 { lazy var a = try th() }  // ! errors thrown from here are not handled
func f7(_ a: Int = th()) {}  // ! call can throw but is not marked with 'try'
func f8(_ a: Int = try th()) {}  // ! errors thrown from here are not handled
func f9() -> some Equatable { }  // ! 'f9()' declares an opaque return type, but has no return statements in its body from which to infer an underlying type
func f10() -> some Equatable  // ! expected '{' in body of function declaration
func f11(_ b: Bool) -> some Equatable { if b { return 1 }; return "a" }  // ! 'f11(_:)' declares an opaque return type, but the return statements in its body do not have matching underlying types
func f12() -> some Equatable { fatalError() }
var g13: some Equatable  // ! global 'var' declaration requires an initializer expression or an explicitly stated getter | property declares an opaque return type, but has no initializer expression from which to infer an underlying type
var g14: some Equatable { fatalError() }
func f15() -> some Equatable { nil }  // ! cannot convert value of type '<<error type>>' to return type '<<opaque return type of values.f15>>.0'
class C16 { var a = Self.b; static let b = 1 }  // ! covariant 'Self' type cannot be referenced from a stored property initializer | pattern cannot match values of type '<<error type>>'
class C17 { static let b = 1; static var c = Self.b; let d: Int = Self.b }  // ! cannot convert value of type '<<error type>>' to specified type 'Swift.Int' | covariant 'Self' type cannot be referenced from a stored property initializer | covariant 'Self' type cannot be referenced from a stored property initializer | pattern cannot match values of type '<<error type>>'
final class C18 { static let b = 1; var a = Self.b }  // ! covariant 'Self' type cannot be referenced from a stored property initializer | pattern cannot match values of type '<<error type>>'
struct S19 { static let b = 1; var a = Self.b }
class C20 { lazy var a = Self.b; static let b = 1 }
protocol P21 { associatedtype A }
class C22 { func f<T: P21>(_ t: T) where T.A == Self {} }  // ! a generic parameter can't be the same as a class's 'Self'
class C23 { func f<T>(_ t: T) where T == Self {} }  // ! a generic parameter can't be the same as a class's 'Self'
struct S24 { var a: Int { get throws { try th() } } }
let g25 = S24().a  // ! property access can throw but is not marked with 'try'
struct S26 { var a = S24().a }  // ! property access can throw but is not marked with 'try'
enum E27: Int { case a = 1, b = 1 }  // ! raw value for enum case is not unique
enum E28: Int { case a, b = 0 }  // ! raw value for enum case is not unique
enum E29: String { case a = "b", b }  // ! raw value for enum case is not unique
enum E30: Int { case a(Int) }  // ! enum with raw type cannot have cases with arguments
enum E31: Int { case a = "x" }  // ! cannot convert value of type 'Swift.String' to specified type 'Swift.Int'
enum E32: Int { case a = -1, b, c = 0 }  // ! raw value for enum case is not unique
enum E33: Double { case a = 1.5, b }  // ! enum case must declare a raw value when the preceding raw value is not an integer
enum E34: Int { }  // ! an enum with no cases cannot declare a raw type
enum E35 { case a = 1 }  // ! enum case cannot have a raw value if the enum does not have a raw type
enum E36: S24 { case a }  // ! cannot convert value of type 'Swift.Int' to specified type 'values.S24' | raw type 'values.S24' is not expressible by a string, integer, or floating-point literal
struct S37 { let a: Int; init() { } ; init(b: Int) { self.init(); a = 1 } }  // ! cannot assign to property: 'a' is a 'let' constant
struct S38 { init() { self.a = 1 }; let a = 2 }
class C39 { let a: Int }  // ! class 'C39' has no initializers
class C40 { var a: Int; var b = 1 }  // ! class 'C40' has no initializers
class C41: C39 { let c: Int }  // ! class 'C41' has no initializers
struct S42 { subscript(_ a: Int) -> Int }  // ! subscript must have accessors specified
struct S43: Equatable { var f: () -> Void }  // ! type 'values.S43' does not conform to protocol 'Equatable': nothing witnesses '==(_:_:)'
enum E44: Hashable { case a(() -> Void) }  // ! type 'values.E44' does not conform to protocol 'Equatable': nothing witnesses '==(_:_:)' | type 'values.E44' does not conform to protocol 'Hashable': nothing witnesses 'hash(into:)'
struct S45: Comparable { var a = 1 }  // ! type 'values.S45' does not conform to protocol 'Comparable': nothing witnesses '<(_:_:)'
struct S46: Hashable { var a: S43 }  // ! type 'values.S46' does not conform to protocol 'Hashable': nothing witnesses 'hash(into:)'
class C47: Equatable { var a = 1 }  // ! type 'values.C47' does not conform to protocol 'Equatable': nothing witnesses '==(_:_:)'
enum E48: Comparable { case a, b(Int) }
enum E49: Int, Comparable { case a, b }  // ! type 'values.E49' does not conform to protocol 'Comparable': nothing witnesses '<(_:_:)'
enum E50: CaseIterable { case a(Int) }  // ! type 'values.E50' does not conform to protocol 'CaseIterable': nothing witnesses 'allCases'
struct S51: CaseIterable { }  // ! type 'values.S51' does not conform to protocol 'CaseIterable': nothing witnesses 'allCases'
struct S52: RawRepresentable { }  // ! type 'values.S52' does not conform to protocol 'RawRepresentable': can't infer 'RawValue' | type 'values.S52' does not conform to protocol 'RawRepresentable': nothing witnesses 'init(rawValue:)' | type 'values.S52' does not conform to protocol 'RawRepresentable': nothing witnesses 'rawValue'
struct S53<T>: Equatable { var a: T }  // ! type 'values.S53<A>' does not conform to protocol 'Equatable': nothing witnesses '==(_:_:)'
struct S54<T>: Equatable where T: Equatable { var a: T }
struct S55<T> { var a: T }
extension S55: Equatable {}  // ! type 'values.S55<A>' does not conform to protocol 'Equatable': nothing witnesses '==(_:_:)'
extension S55: Hashable where T: Hashable {}
struct S56 { var a = 1 }
extension S56: Equatable {}
struct S57: Error { var a: () -> Void }
