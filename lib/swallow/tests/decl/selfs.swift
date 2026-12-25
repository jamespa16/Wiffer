class C0 { static let b = 1 }
class C1 { static let b = 1; var a: () -> Int = { Self.b } }  // ! covariant 'Self' type cannot be referenced from a stored property initializer | this expression has no valid type
class C2 { static let b = 1; lazy var a: Int = Self.b }
class C3 { static let b = 1; var a: Int { Self.b } }
class C4 { static let b = 1; static var a: Int = { Self.b }() }  // ! covariant 'Self' type cannot be referenced from a stored property initializer | this expression has no valid type
class C5 { static let b = 1; func f(_ a: Int = Self.b) {} }  // ! cannot convert value of type '<<error type>>' to default argument type 'Swift.Int' | covariant 'Self' type cannot be referenced from a default argument expression
class C6 { var a = [Self]() }  // ! covariant 'Self' type cannot be referenced from a stored property initializer
class C7 { var a: Any.Type = Self.self }  // ! cannot convert value of type '<<error type>>' to specified type 'Any.Type' | covariant 'Self' type cannot be referenced from a stored property initializer
class C8 { init() {}; static let s = Self() }  // ! covariant 'Self' type cannot be referenced from a stored property initializer
final class C9 { init() {}; static let s = Self() }  // ! covariant 'Self' type cannot be referenced from a stored property initializer
struct S10 { static let s = Self(); init() {} }
class C11 { func f<T: Sequence>(_ t: T) where T.Element == [Self] {} }
final class C12 { func f<T: Sequence>(_ t: T) where T.Element == Self {} }  // ! a generic parameter can't be the same as a class's 'Self'
class C13 { func f<T: Sequence>(_ t: T) where T: Collection, T.Element == Self? {} }
class C14 { func f<T>(_ t: T) where Self == T {} }  // ! a generic parameter can't be the same as a class's 'Self'
func f15() -> some Equatable { let a = 1; _ = a; fatalError() }  // ! 'f15()' declares an opaque return type, but has no return statements in its body from which to infer an underlying type
func f16() -> some Equatable { let a = 1; _ = a }  // ! 'f16()' declares an opaque return type, but has no return statements in its body from which to infer an underlying type
var v17: some Equatable { let a = 1; _ = a; fatalError() }  // ! 'v17' declares an opaque return type, but has no return statements in its body from which to infer an underlying type
struct S18 { subscript(_ i: Int) -> some Equatable { let a = i; _ = a } }  // ! 'subscript(_:)' declares an opaque return type, but has no return statements in its body from which to infer an underlying type
extension C0 { static var q: Int = Self.b }  // ! cannot convert value of type '<<error type>>' to specified type 'Swift.Int' | covariant 'Self' type cannot be referenced from a stored property initializer
class C20 { struct N { var a = Self.x; static let x = 1 } }
