struct G0 { }; class G1 { init() { } }; protocol G2 { }; infix operator +++
__consuming static func +++(x: Self, y: Self) { }  // ! 'Self' is only available in a type | 'Self' is only available in a type | '__consuming' is only valid on methods | static function may only be declared on a type
__consuming init(a2132: Int) { }  // ! '__consuming' modifier cannot be applied to this declaration | 'init' may only be declared within a type
__consuming deinit { }  // ! '__consuming' modifier cannot be applied to this declaration | deinitializers may only be declared within a class or noncopyable type
__consuming subscript(a2134 b: Int) -> Int { 0 }  // ! '__consuming' modifier cannot be applied to this declaration | 'subscript' may only be declared within a type
__consuming associatedtype A2141  // ! '__consuming' modifier cannot be applied to this declaration | associated types can only be defined in a protocol
__consuming infix operator +*!|-  // ! unexpected code '__consuming' before operator declaration
struct C2157 { __consuming extension G0 { } }  // ! '__consuming' modifier cannot be applied to this declaration | an extension is only valid at file scope
struct C2160 { __consuming case a2160 }  // ! '__consuming' modifier cannot be applied to this declaration | enum 'case' is not allowed outside of an enum
struct C2162 { __consuming infix operator +*<~- }  // ! 'operator' may only be declared at file scope | unexpected code '__consuming' before operator declaration
protocol C2223 { __consuming var a2223: Int = 0 }  // ! '__consuming' modifier cannot be applied to this declaration | initial value is not allowed here | property in protocol must have explicit { get } or { get set } specifier
extension G0 { __consuming deinit { } }  // ! '__consuming' modifier cannot be applied to this declaration | deinitializers may only be declared within a class or noncopyable type
__consuming var a2125: Int = 0  // ! '__consuming' modifier cannot be applied to this declaration
__consuming func a2130() { }  // ! '__consuming' is only valid on methods
struct C2149 { __consuming static func +++(x: Self, y: Self) { } }  // ! static functions must not be declared __consuming
class C2169 { __consuming static func +++(x: Self, y: Self) { } }  // ! covariant 'Self' or 'Self?' can only appear as the type of a property, subscript or method result; did you mean 'C2169'? | covariant 'Self' or 'Self?' can only appear as the type of a property, subscript or method result; did you mean 'C2169'? | static functions must not be declared __consuming
enum C2203 { __consuming var a2203: Int = 0 }  // ! '__consuming' modifier cannot be applied to this declaration | enums must not contain stored properties
enum C2211 { __consuming deinit { } }  // ! '__consuming' modifier cannot be applied to this declaration | deinitializer cannot be declared in enum 'C2211' that conforms to 'Copyable'
protocol C2225 { __consuming let a2225: Int = 0 }  // ! '__consuming' modifier cannot be applied to this declaration | initial value is not allowed here | property in protocol must have explicit { get } or { get set } specifier
protocol C2233 { __consuming struct A2233 { } }  // ! '__consuming' modifier cannot be applied to this declaration | type 'A2233' cannot be nested in protocol 'C2233'
protocol C2236 { __consuming protocol A2236 { } }  // ! '__consuming' modifier cannot be applied to this declaration | type 'A2236' cannot be nested in protocol 'C2236'
extension G0 { __consuming var a2263: Int = 0 }  // ! '__consuming' modifier cannot be applied to this declaration | extensions must not contain stored properties
extension G1 { __consuming init(a2290: Int) { } }  // ! '__consuming' modifier cannot be applied to this declaration | designated initializer cannot be declared in an extension of 'G1'; did you mean this to be a convenience initializer?
extension G2 { __consuming struct A2313 { } }  // ! '__consuming' modifier cannot be applied to this declaration | type 'A2313' cannot be nested in protocol extension of 'G2'
func f2349() { __consuming static func +++(x: Self, y: Self) { } }  // ! 'Self' is only available in a type | 'Self' is only available in a type | '__consuming' is only valid on methods | operator functions can only be declared at global or in type scope | static function may only be declared on a type
_const var a7789: Int = 0  // ! '_const' may only be used on 'let' declarations
_const var a7792: Int { 0 }  // ! '_const' may only be used on 'let' declarations
_const func a7794() { }  // ! '_const' modifier cannot be applied to this declaration
struct C7807 { _const var a7807: Int = 0 }  // ! '_const' may only be used on 'let' declarations
class var a6845: Int = 0  // ! class stored properties not supported in classes; did you mean 'static'? | class variable may only be declared on a type
class func a6850() { }  // ! class function may only be declared on a type
class static func +++(x: Self, y: Self) { }  // ! 'Self' is only available in a type | 'Self' is only available in a type | 'static' cannot appear after another 'static' or 'class' keyword | class function may only be declared on a type
class init(a6852: Int) { }  // ! 'init' may only be declared within a type | declaration cannot be marked 'class'
struct C6863 { class var a6863: Int = 0 }  // ! class property is only allowed within classes; use 'static' to declare a static one | class stored properties not supported in classes; did you mean 'static'?
struct C6868 { class func a6868() { } }  // ! class method is only allowed within classes; use 'static' to declare a static one
struct C6872 { class subscript(a6872 b: Int) -> Int { 0 } }  // ! class subscript is only allowed within classes; use 'static' to declare a static one
protocol C6943 { class var a6943: Int = 0 }  // ! class property is only allowed within classes; use 'static' to declare a static one | initial value is not allowed here | property in protocol must have explicit { get } or { get set } specifier
protocol C6948 { class func a6948() }  // ! class method is only allowed within classes; use 'static' to declare a static one
protocol C6952 { class subscript(a6952 b: Int) -> Int { get } }  // ! class subscript is only allowed within classes; use 'static' to declare a static one
class C6883 { class var a6883: Int = 0 }  // ! class stored properties not supported in classes; did you mean 'static'?
class C6889 { class static func +++(x: Self, y: Self) { } }  // ! 'static' cannot appear after another 'static' or 'class' keyword | covariant 'Self' or 'Self?' can only appear as the type of a property, subscript or method result; did you mean 'C6889'? | covariant 'Self' or 'Self?' can only appear as the type of a property, subscript or method result; did you mean 'C6889'? | operator '+++' declared in non-final class 'C6889' must be 'final'
extension G2 { class var a7023: Int = 0 }  // ! class property is only allowed within classes; use 'static' to declare a static one | static stored properties not supported in protocol extensions
struct C2858 { convenience init(a2858: Int) { } }  // ! initializers in structs are not marked with 'convenience'
enum C2918 { convenience init(a2918: Int) { } }  // ! initializers in enums are not marked with 'convenience'
protocol C2938 { convenience init(a2938: Int) }  // ! initializers in protocols are not marked with 'convenience'
extension G2 { convenience init(a3018: Int) { } }  // ! initializers in protocols are not marked with 'convenience'
protocol C3639 { fileprivate var a3639: Int = 0 }  // ! 'fileprivate' modifier cannot be used in protocols | initial value is not allowed here | property in protocol must have explicit { get } or { get set } specifier
func f3759() { fileprivate var a3759: Int = 0 }  // ! 'fileprivate' cannot be used on a local variable
final var a237: Int = 0  // ! only classes and class members may be marked with 'final'
class C281 { final static func +++(x: Self, y: Self) { } }  // ! covariant 'Self' or 'Self?' can only appear as the type of a property, subscript or method result; did you mean 'C281'? | covariant 'Self' or 'Self?' can only appear as the type of a property, subscript or method result; did you mean 'C281'? | static declarations are already final
enum C6468 { indirect case a6468 }  // ! enum case 'a6468' without associated value cannot be 'indirect'
infix func a1422() { }  // ! 'infix' modifier is not required or allowed on func declarations
infix infix operator +*=|*  // ! unexpected code 'infix' in operator declaration
internal(set) let a4959: Int = 0  // ! 'internal(set)' modifier cannot be applied to read-only variables
internal(set) var a4960: Int { 0 }  // ! 'internal(set)' modifier cannot be applied to read-only variables
internal(set) subscript(a4966 b: Int) -> Int { 0 }  // ! 'internal(set)' modifier cannot be applied to read-only subscripts | 'subscript' may only be declared within a type
struct C4977 { internal(set) let a4977: Int = 0 }  // ! 'internal(set)' modifier cannot be applied to read-only variables
func f5175() { internal(set) var a5175: Int = 0 }  // ! 'internal' cannot be used on a local variable
func f5184() { internal(set) subscript(a5184 b: Int) -> Int { 0 } }  // ! 'internal' can only be used in a non-local scope | 'subscript' may only be declared within a type
lazy var a945: Int = 0  // ! 'lazy' cannot be used on an already-lazy global
lazy let a947: Int = 0  // ! 'lazy' cannot be used on a let
lazy var a948: Int { 0 }  // ! 'lazy' cannot be used on an already-lazy global | lazy properties must have an initializer
class C986 { lazy var a986: Int { 0 } }  // ! lazy properties must have an initializer
protocol C1043 { lazy var a1043: Int = 0 }  // ! 'lazy' isn't allowed on a protocol requirement | initial value is not allowed here | property in protocol must have explicit { get } or { get set } specifier
class C2404 { mutating func a2404() { } }  // ! 'mutating' is not valid on methods in classes
class C2405 { mutating static func +++(x: Self, y: Self) { } }  // ! 'mutating' is not valid on methods in classes | covariant 'Self' or 'Self?' can only appear as the type of a property, subscript or method result; did you mean 'C2405'? | covariant 'Self' or 'Self?' can only appear as the type of a property, subscript or method result; did you mean 'C2405'?
protocol C2484: AnyObject { mutating func a2484() }  // ! 'mutating' is not valid on methods in class-bound protocols
protocol C2485: AnyObject { mutating static func +++(x: Self, y: Self) }  // ! 'mutating' is not valid on methods in class-bound protocols
nonisolated var a7081: Int = 0  // ! 'nonisolated' cannot be applied to mutable stored properties
func f7301() { nonisolated let a7301: Int = 0 }  // ! 'nonisolated' cannot be applied to local variables
open var a4485: Int = 0  // ! only classes and overridable class members can be declared 'open'; use 'public'
open extension G0 { }  // ! extension of internal struct cannot be declared open | extensions cannot be declared 'open'; declare individual members as 'open' instead
class C4525 { open let a4525: Int = 0 }  // ! 'let' properties are implicitly 'final'; use 'public' instead of 'open'
class C4529 { open static func +++(x: Self, y: Self) { } }  // ! covariant 'Self' or 'Self?' can only appear as the type of a property, subscript or method result; did you mean 'C4529'? | covariant 'Self' or 'Self?' can only appear as the type of a property, subscript or method result; did you mean 'C4529'? | only classes and overridable class members can be declared 'open'; use 'public'
final class C4543 { open var a4543: Int = 0 }  // ! members of 'final' classes are implicitly 'final'; use 'public' instead of 'open'
optional var a709: Int = 0  // ! 'optional' can only be applied to protocol members
protocol C807 { optional var a807: Int = 0 }  // ! 'optional' requirements are an Objective-C compatibility feature, which is not supported | initial value is not allowed here | property in protocol must have explicit { get } or { get set } specifier
override var a3069: Int = 0  // ! 'override' can only be specified on class members
class C3107 { override var a3107: Int = 0 }  // ! 'a3107' does not override any member of its superclass
class C3112 { override func a3112() { } }  // ! 'a3112()' does not override any member of its superclass
class C3114 { override init(a3114: Int) { } }  // ! 'init(a3114:)' does not override any member of its superclass
class C3116 { override subscript(a3116 b: Int) -> Int { 0 } }  // ! 'subscript(a3116:)' does not override any member of its superclass
protocol C3167 { override var a3167: Int = 0 }  // ! initial value is not allowed here | property does not override any property from its parent protocol | property in protocol must have explicit { get } or { get set } specifier
protocol C3172 { override func a3172() }  // ! method does not override any method from its parent protocol
protocol C3174 { override init(a3174: Int) }  // ! initializer does not override any initializer from its parent protocol
protocol C3176 { override subscript(a3176 b: Int) -> Int { get } }  // ! subscript does not override any subscript from its parent protocol
package var a4013: Int = 0  // ! the package access level requires a package name
package extension G0 { }  // ! extension of internal struct cannot be declared package | extension of internal type cannot be declared package
postfix infix operator +*<~-  // ! unexpected code 'infix' in operator declaration
postfix func a1894() { }  // ! 'postfix' requires a function with an operator identifier
postfix static func +*+(x: Self, y: Self) { }  // ! 'Self' is only available in a type | 'Self' is only available in a type | 'postfix' requires a function with one argument | operator implementation without matching operator declaration | static function may only be declared on a type
public extension G0 { }  // ! extension of internal struct cannot be declared public | extension of internal type cannot be declared public
public(set) var a5193: Int = 0  // ! internal variable cannot have a public setter
public(set) subscript(a5202 b: Int) -> Int { 0 }  // ! 'public(set)' modifier cannot be applied to read-only subscripts | 'subscript' may only be declared within a type
struct C5211 { public(set) var a5211: Int = 0 }  // ! internal property cannot have a public setter
func f5411() { public(set) var a5411: Int = 0 }  // ! 'public' cannot be used on a local variable
func f5420() { public(set) subscript(a5420 b: Int) -> Int { 0 } }  // ! 'public' can only be used in a non-local scope | 'subscript' may only be declared within a type
struct C498 { required init(a498: Int) { } }  // ! 'required' initializer in non-class type
extension G1 { required init(a638: Int) { } }  // ! 'required' initializer must be declared directly in a class, not in an extension
static var a6609: Int = 0  // ! static variable may only be declared on a type
extension G2 { static var a6787: Int = 0 }  // ! static stored properties not supported in protocol extensions
unowned var a5665: Int = 0  // ! 'unowned' may only be applied to class and class-bound protocol types, not 'Swift.Int'
protocol C5763 { unowned var a5763: Int = 0 }  // ! 'unowned' may only be applied to class and class-bound protocol types, not 'Swift.Int' | initial value is not allowed here | property in protocol must have explicit { get } or { get set } specifier
weak var a5429: Int = 0  // ! 'weak' variable should have optional type 'Swift.Int?'
func f8027() { case a8027 }  // ! 'case' can only appear inside a 'switch' statement or 'enum' declaration | expected an expression
func f8031() { final case a8031 }  // ! 'case' can only appear inside a 'switch' statement or 'enum' declaration | cannot find 'final' in scope | consecutive statements on a line must be separated by newline or ';' | expected an expression
func f8083() { private case a8083 }  // ! 'private' can only be used in a non-local scope | enum 'case' is not allowed outside of an enum | this declaration is only valid at file scope
package case a8093  // ! 'case' can only appear inside a 'switch' statement or 'enum' declaration | cannot find 'package' in scope | consecutive statements on a line must be separated by newline or ';'
func f8143() { class case a8143 }  // ! expected an expression
