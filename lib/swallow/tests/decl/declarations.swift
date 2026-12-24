protocol P { var a: Int { get }; init(z: Int) }
class B { var a = 1; init(q: Int) {}; func f() {}; subscript(i: Int) -> Int { 1 }; class func k() {} }
struct S1 { let x: Int; let y = 1 }
func a1() { _ = S1(); _ = S1(x: 1, y: 2) }  // ! no way to call this with arguments of type () | no way to call this with arguments of type (Swift.Int, Swift.Int)
class S2 { let x: Int }  // ! class 'S2' has no initializers
class S3: B { let x: Int }  // ! class 'S3' has no initializers
class S4: B { var y = 1; init() {} }
class S5: B { override init(q: Int) { super.init(q: q); self.init() }; convenience init() { super.init(q: 1) } }  // ! convenience initializer for 'S5' must delegate (with 'self.init') rather than chaining to a superclass initializer (with 'super.init') | initializer cannot both delegate ('self.init') and chain to a superclass initializer ('super.init')
struct S6 { var a: Int { willSet { } get { 1 } } }  // ! 'willSet' cannot be provided together with a 'get'
struct S7 { var a: Int { didSet { } }; let b: Int { didSet {} }; var c = 1 { get { 1 } } }  // ! 'let' declarations cannot be observing properties | variable with getter/setter cannot have an initial value
struct S8 { lazy var a: Int; lazy let b = 1; static lazy var c = 1; lazy var d: Int { 1 } }  // ! 'lazy' cannot be used on a let | 'lazy' cannot be used on an already-lazy global | lazy properties must have an initializer | lazy properties must have an initializer
struct S9 { static let a: Int; static var b: Int }  // ! static 'let' declaration requires an initializer expression or an explicitly stated getter | static 'var' declaration requires an initializer expression or an explicitly stated getter
protocol T1 { let a: Int; var b: Int; var c: Int { get set } = 1; func f() {}; var d = 1 }  // ! initial value is not allowed here | property in protocol must have explicit { get } or { get set } specifier | property in protocol must have explicit { get } or { get set } specifier | property in protocol must have explicit { get } or { get set } specifier | protocol methods must not have bodies | unexpected code '= 1' in protocol
enum T2 { var a: Int; case b; let c = 1; static var d = 1 }  // ! enums must not contain stored properties | enums must not contain stored properties
extension B { static var z = 1; var w: Int; let v = 1; override func f() {} }  // ! 'f()' does not override any member of its superclass | extensions must not contain stored properties | extensions must not contain stored properties | invalid redeclaration of 'f()'
class T3: B { override var a: Int { get { 1 } }; override subscript(i: Int) -> Int { get { 1 } set {} } ; override class func k() {}; override static func k() {} }  // ! 'k()' has already been overridden | cannot override mutable property with read-only property 'a'
class T4: B { var a: String { "" }; let a2 = 1; func f() {} }  // ! cannot override mutable property with read-only property 'a' | overriding declaration requires an 'override' keyword | overriding declaration requires an 'override' keyword
class T5: B { override func f() -> Int { 1 }; override func g() {}; override var b: Int { 1 } }  // ! 'b' does not override any member of its superclass | 'f()' does not override any member of its superclass | 'g()' does not override any member of its superclass
struct T6: P { var a = 1 }  // ! type 'declarations.T6' does not conform to protocol 'P': nothing witnesses 'init(z:)'
class T7: P { var a = 1; init(z: Int) {} }  // ! initializer requirement 'init(z:)' can only be satisfied by a 'required' initializer in non-final class 'T7'
struct T8: P { private var a = 1; init(z: Int) {} }  // ! property 'a' must be declared internal because it matches a requirement in internal protocol 'P'
public struct T9: P { var a = 1; init(z: Int) {} }
public protocol U1 { func f() }
public struct U2: U1 { func f() {} }  // ! method 'f()' must be declared public because it matches a requirement in public protocol 'U1'
struct U3 { init() { return nil }; init?() { return nil }; init!(a: Int) {} }  // ! 'nil' is the only return value permitted in an initializer | invalid redeclaration of 'init()'
struct U4 { mutating init() {}; mutating var x = 1; nonmutating func f() {}; mutating nonmutating func g() {} }  // ! 'mutating' modifier cannot be applied to this declaration | 'mutating' modifier cannot be applied to this declaration | method must not be declared both mutating and nonmutating
class U5 { mutating func f() {} }  // ! 'mutating' is not valid on methods in classes
struct U6 { subscript() -> Int { 1 }; subscript(a: Int) { 1 }; subscript(b: Int) -> Int; static subscript(c: Int) -> Int { 1 }; var d: Int { } }  // ! expected '->' and return type in subscript | subscript must have accessors specified | type is not supported
func u7(a: Int, a: Int) {}  // ! invalid redeclaration of 'a'
func u8(_ x: Int) -> Int  // ! expected '{' in body of function declaration
func u9() -> { }  // ! expected return type in function signature | type is not supported
let v1 = v1  // ! circular reference: the type of 'v1' depends on itself | this expression has no valid type
let v2: Int = v3  // ! this expression has no valid type
let v3 = v2 + v4  // ! circular reference: the type of 'v3' depends on itself | this expression has no valid type
let v4 = v3  // ! this expression has no valid type
var v5: Int { v5 }
var (v6, v7) = (1, 2) { didSet {} }  // ! getter/setter can only be defined for a single variable
var v8: Int { get }  // ! expected '{' to start the definition of 'get'
var v9: Int { set { } }  // ! variable with a 'set' must also have a getter
weak var w1 = B(q: 1)
weak var w2: B = B(q: 1)  // ! 'weak' variable should have optional type 'declarations.B?'
weak var w3: Int? = 1  // ! 'weak' may only be applied to class and class-bound protocol types, not 'Swift.Int'
unowned let w4: B? = nil
weak let w5: B? = nil
unowned(unsafe) var w6: Int = 1  // ! 'unowned' may only be applied to class and class-bound protocol types, not 'Swift.Int' | operator must be declared as 'prefix', 'postfix', or 'infix'
operator + {}  // ! operator should not be declared with body
infix operator ++ : Foo  // ! unknown precedence group 'Foo'
precedencegroup W7 { higherThan: W7 }  // ! cycle in 'higherThan' relation
precedencegroup W8 { higherThan: Nope; associativity: up }  // ! unexpected code '; associativity: up' in precedencegroup | unknown precedence group 'Nope'
prefix func *(a: Int) {}  // ! operator implementation without matching operator declaration
func + (a: Int) -> Int { a }  // ! unary operator implementation must have a 'prefix' or 'postfix' modifier
func +++ (a: Int, b: Int) -> Int { a }  // ! operator implementation without matching operator declaration
infix func - (a: S1, b: S1) {}  // ! 'infix' modifier is not required or allowed on func declarations
prefix operator ~~
postfix func ~~ (a: Int) {}  // ! operator implementation without matching operator declaration
@inlinable private func x1() {}  // ! '@inlinable' attribute can only be applied to internal or public declarations, but 'x1()' is private
@inline(foo) func x2() {}  // ! unknown option 'foo' for attribute '@inline'
@discardableResult func x3() {}
@available(foo) func x4() {}  // ? expected ',' in 'available' attribute
@main struct X5 {}  // ! 'X5' is annotated with '@main' and must provide a main static function of type () -> Void or () throws -> Void
@main struct X6 { static func main() {} }
@frozen struct X7 {}  // ! '@frozen' can only be applied to '@usableFromInline', package, or public declarations, but 'X7' is internal
@objc class X8 {}  // ! Objective-C interoperability is disabled
@dynamicMemberLookup struct X9 {}  // ! '@dynamicMemberLookup' requires 'X9' to have a 'subscript(dynamicMember:)' method
@dynamicCallable struct Y1 {}  // ! '@dynamicCallable' requires 'Y1' to have a 'dynamicallyCall' method
@propertyWrapper struct Y2 {}  // ! property wrapper type 'Y2' does not contain a non-static property named 'wrappedValue'
@resultBuilder struct Y3 {}  // ! result builder must provide at least one static 'buildBlock' method, or 'buildPartialBlock(first:)' and 'buildPartialBlock(accumulated:next:)'
@foo struct Y4 {}  // ! unknown attribute 'foo'
indirect struct Y5 {}  // ! 'indirect' modifier cannot be applied to this declaration
fileprivate extension Y5 { public func f() {}; open func g() {} }  // ! only classes and overridable class members can be declared 'open'; use 'public'
static func y6() {}  // ! static function may only be declared on a type
class func y7() {}  // ! class function may only be declared on a type
final struct Y8 {}  // ! 'final' modifier cannot be applied to this declaration
required init() {}  // ! 'init' may only be declared within a type | 'required' initializer in non-class type
deinit {}  // ! deinitializers may only be declared within a class or noncopyable type
subscript(y: Int) -> Int { 1 }  // ! 'subscript' may only be declared within a type
case y9  // ! 'case' can only appear inside a 'switch' statement or 'enum' declaration
self.x = 1  // ! expected an expression
