class C1 { class var c: Self.Type { self } }  // ! covariant 'Self' or 'Self?' can only appear at the top level of property type
protocol PR2 { func g() where Self: AnyObject }  // ! requirement 'g()' cannot add a constraint on 'Self'
class B3 { init(a: Int) {} }
class C4 { init() {}; func a() -> Self { Self() } }  // ! no way to call this with arguments of type ()
class C5 { init() {}; class func a() -> C5 { self.init() } }  // ! type 'conforming.C5' has no member 'init'
protocol P6: B3 {}
extension P6 { init(z: Int) { self.init(a: 1) } }  // ? constructing an object of class type 'Self' with a metatype value must use a 'required' initializer
func f8(_ t: (any B3 & P9).Type) { }
protocol P9 {}
func f10(_ t: any (B3 & P9).Type) { _ = t.init(a: 1) }  // ! value of type '(conforming.B3 & conforming.P9).Type' has no member 'init'
protocol P11 { subscript(i: Int) -> Self { get } ; func f(_ a: Self...) ; func h() -> (Self, Int) }
class C12: P11 { subscript(i: Int) -> C12 { self }; func f(_ a: C12...) {}; func h() -> (C12, Int) { (self, 1) } }  // ! protocol 'P11' requirement 'h()' cannot be satisfied by a non-final class ('C12') because it uses 'Self' in a non-parameter, non-result type position | subscript 'subscript(_:)' in non-final class 'C12' must specify type 'Self' to conform to protocol 'P11'
protocol P13 { func f() -> [Self] }
class C14: P13 { func f() -> [C14] { [] } }  // ! protocol 'P13' requirement 'f()' cannot be satisfied by a non-final class ('C14') because it uses 'Self' in a non-parameter, non-result type position
class C15 { static let s: Self? = nil; lazy var l: Self = self }  // ! cannot convert value of type 'conforming.C15' to specified type 'Self' | covariant 'Self' type cannot be referenced from a stored property initializer | stored property cannot have covariant 'Self' type | stored property cannot have covariant 'Self' type
class C16 { func f<T>(_ t: T) where T == Self {} }  // ! a generic parameter can't be the same as a class's 'Self'
struct S17 { private init() {}; private var a = 1; fileprivate static func z() {} }
func f18() { _ = S17() }  // ! no way to call this with arguments of type ()
func f19(_ s: S17) { _ = s.a }  // ! value of type 'conforming.S17' has no member 'a'
public protocol PP20 { func a(); var v: Int { get set }; associatedtype X; init() }
public struct S21: PP20 { func a() {}; public var v: Int; public typealias X = Int; public init() { v = 1 } }  // ! method 'a()' must be declared public because it matches a requirement in public protocol 'PP20'
public struct S22: PP20 { public func a() {}; public internal(set) var v: Int; typealias X = Int; public init() { v = 1 } }  // ! setter for property 'v' must be as accessible as its enclosing type because it matches a requirement in protocol 'PP20'
public struct S23: PP20 { public func a() {}; var v: Int; public struct X {}; init() { v = 1 } }  // ! initializer 'init()' must be declared public because it matches a requirement in public protocol 'PP20' | property 'v' must be declared public because it matches a requirement in public protocol 'PP20'
struct S24 { private struct I {}; func f(_ i: I) {}; var i: I? = nil; private func g(_ i: I) {} }  // ! method must be declared private or fileprivate because its parameter uses a private type | property must be declared private or fileprivate because its type uses a private type
extension S24 { private struct J {}; fileprivate func h(_ i: J) {} }  // ! method cannot be declared fileprivate because its parameter uses a private type
public class C25 { var a: Int = 1; init() {} }
open class C26: C25 {}  // ! superclass 'conforming.C25' of open class must be open
public extension S24 { func pp() {} }  // ! extension of internal struct cannot be declared public | extension of internal type cannot be declared public
private extension S24 { public func pq() {} ; func pr(_ i: I) {} }  // ! method must be declared private or fileprivate because its parameter uses a private type
@usableFromInline struct U30 { var x: Int }
@usableFromInline func u31(_ i: S24) {}  // ! function of a '@usableFromInline' declaration: its parameter uses must be '@usableFromInline' or public
@inlinable public func u32() { h33() }  // ? global function 'h33()' is internal and cannot be referenced from an '@inlinable' function
func h33() {}
@inlinable public func u34() { let _: S24? = nil }  // ? struct 'S24' is internal and cannot be referenced from an '@inlinable' function
@usableFromInline struct U35 { @usableFromInline var x: S24? }  // ! property of a '@usableFromInline' declaration: its type uses must be '@usableFromInline' or public
@frozen public struct F36 { var y: S24? }  // ? type referenced from a stored property in a '@frozen' struct must be '@usableFromInline' or public
public func d37(_ a: Int = h38()) {}  // ? global function 'h38()' is internal and cannot be referenced from a default argument value
func h38() -> Int { 1 }
class C39 { func f() throws {}; var v: Int { get throws { 1 } }; init() throws {} }
func f40(_ c: C39) { c.v }  // ! property access can throw but is not marked with 'try'
func f41(_ c: C39) { _ = try c.v }  // ! errors thrown from here are not handled
func f42(_ c: C39) throws { _ = c.v }  // ! property access can throw but is not marked with 'try'
func f43() throws { _ = C39() }  // ! call can throw but is not marked with 'try'
func f44(_ f: () throws -> ()) { f() }  // ! call can throw but is not marked with 'try'
func f45(_ f: () throws -> ()) { let g: () -> () = f; g() }  // ! using non-escaping function in a context expecting an '@escaping' closure
func f46(_ f: (() throws -> ()) -> ()) { f { try C39().f() } }
func f47() { let g = { try C39().f() }; g() }  // ! call can throw but is not marked with 'try'
struct S48 { lazy var a = try C39() }  // ! errors thrown from here are not handled
let g49 = try C39()  // ! errors thrown from here are not handled
func f50(_ a: Int = try h51()) {}  // ! errors thrown from here are not handled
func h51() throws -> Int { 1 }
