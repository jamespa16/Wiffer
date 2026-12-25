class B1 { required init() {}; init(a: Int) {}; func h() {} ; func k() -> Self { self } }
class D2: B1 { init(z: Int) { super.init(a: 1) } }  // ! 'required' initializer 'init()' must be provided by a subclass
class D3: B1 { init(z: Int) { super.init(a: 1) }; required init() { super.init() } }  // ? 'required' initializer 'init()' must be provided by subclass of 'B1'
class D4: B1 { override func h() {}; override func h() {} }  // ! 'h()' has already been overridden
protocol PI5 { init() }
class C6: PI5 { init() {} }  // ! initializer requirement 'init()' can only be satisfied by a 'required' initializer in non-final class 'C6'
final class C7: PI5 { init() {} }
class C8: PI5 { required init() {} }
protocol PS9 { func me() -> Self; var q: Self { get } }
class C10: PS9 { func me() -> C10 { self }; var q: C10 { self } }  // ! method 'me()' in non-final class 'C10' must return 'Self' to conform to protocol 'PS9' | property 'q' in non-final class 'C10' must specify type 'Self' to conform to protocol 'PS9'
final class C11: PS9 { func me() -> C11 { self }; var q: C11 { self } }
struct G12<T> {}
protocol PG13 { func g(_ a: G12<Self>) }
class C14: PG13 { func g(_ a: G12<C14>) {} }  // ! protocol 'PG13' requirement 'g(_:)' cannot be satisfied by a non-final class ('C14') because it uses 'Self' in a non-parameter, non-result type position
protocol PC15: AnyObject {}
struct S16: PC15 {}  // ! non-class type 'classes.S16' cannot conform to class protocol 'PC15' | type 'classes.S16' does not conform to protocol 'PC15': 'classes.S16' is not a class
class X17<T> where T == X17 {}  // ! self-referential generic requirement
class L18: M19 {}  // ! 'L18' inherits from itself
class M19: L18 {}
class C20 { func g(_ a: Self) {} }  // ! covariant 'Self' or 'Self?' can only appear as the type of a property, subscript or method result; did you mean 'C20'?
class C21 { var p: Self { get { self } set {} } }  // ! mutable property cannot have covariant 'Self' type
class C22 { func g() -> [Self] { [] } }  // ! covariant 'Self' or 'Self?' can only appear at the top level of method result type
class C23 { func g(_ f: () -> Self) {} }
class C24 { let p: Self? = nil }  // ! covariant 'Self' type cannot be referenced from a stored property initializer | stored property cannot have covariant 'Self' type
class C25 { typealias T = Self }  // ! covariant 'Self' or 'Self?' can only appear as the type of a property, subscript or method result; did you mean 'C25'?
struct S26 { func m(_ x: Self) -> Self { x } }
class C27 { subscript(i: Int) -> Self { self } }
class C28 { subscript(i: Self) -> Int { 1 } }  // ! covariant 'Self' or 'Self?' can only appear as the type of a property, subscript or method result; did you mean 'C28'?
class C29 { static func mk() -> Self { C29() } }  // ! cannot convert value of type 'classes.C29' to return type 'Self'
class C30 { static func mk() -> Self { self.init() } }  // ! type 'Self' has no member 'init'
class C31 { required init() {}; static func mk() -> Self { self.init() } }
class C32 { func mk() -> Self { type(of: self).init() } }  // ! type 'Self' has no member 'init'
func f33(_ t: C32.Type) -> C32 { t.init() }  // ! type 'classes.C32' has no member 'init'
func f34(_ t: any PS9.Type) { }
func f35<T: B1>(_ t: T.Type) -> T { t.init(a: 1) }  // ! no way to call this with arguments of type (Swift.Int)
func f36<T: B1>(_ t: T.Type) -> T { t.init() }
protocol PR37 { associatedtype A; func f<T: PS9>(_: T) where Self.A: PS9 }  // ! requirement 'f(_:)' cannot add a constraint on 'Self'
protocol PT38 { typealias X = Self; typealias Y = Int; associatedtype A; typealias Z = A }
func f39() { let _: PT38.X? = nil }  // ! 'X' is not a member type of type 'classes.PT38'
func f40() { let _: PT38.Y = 1 }
func f41() { let _: PT38.Z? = nil }  // ! 'Z' is not a member type of type 'classes.PT38'
struct S42<T> {}
extension S42 where T == Int { typealias I = String }
let v44: S42<Bool>.I = ""  // ! 'S42' requires the types 'Swift.Bool' and 'Swift.Int' be equivalent
let v45: S42<Int>.I = ""
