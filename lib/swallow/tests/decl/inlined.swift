func hid() -> Int { 1 }; struct Hid { init() {}; static var z = 1 }; public struct Pub { public init() {}; var h = 1; @usableFromInline var u = 1; public var p = 1; public internal(set) var ps = 1; @usableFromInline init(a: Int) {}; init(b: Int) {} }; typealias AH = Int; enum EH { case a }  // ? SwiftSyntax generated errors for code that C++ parser accepted
@inlinable public func a1() -> Int { hid() }  // ! hid() is internal and cannot be referenced from an '@inlinable' function
@inlinable public func a2() { _ = Hid() }  // ! Hid is internal and cannot be referenced from an '@inlinable' function | Hid.init() is internal and cannot be referenced from an '@inlinable' function
@inlinable public func a3() { let x: Hid? = nil; _ = x }  // ! Hid is internal and cannot be referenced from an '@inlinable' function
@inlinable public func a4() { _ = [Hid]() }  // ! Hid is internal and cannot be referenced from an '@inlinable' function
@inlinable public func a5(_ p: Pub) -> Int { p.h + p.u + p.p }  // ! Pub.h is internal and cannot be referenced from an '@inlinable' function
@inlinable public func a6(_ p: inout Pub) { p.ps = 2 }  // ! setter for Pub.ps is internal and cannot be referenced from an '@inlinable' function
@inlinable public func a7() { _ = Pub(a: 1); _ = Pub(b: 2); _ = Pub() }  // ! Pub.init(b:) is internal and cannot be referenced from an '@inlinable' function
@inlinable public func a8() { let x: AH = 1; _ = x }  // ? type alias 'AH' is internal and cannot be referenced from an '@inlinable' function
@inlinable public func a9() { func l() -> Int { hid() }; _ = l(); let c = { hid() }; _ = c() }  // ! hid() is internal and cannot be referenced from an '@inlinable' function
@inlinable public func b1(_ x: Any) -> Bool { x is Hid }  // ? struct 'Hid' is internal and cannot be referenced from an '@inlinable' function
@inlinable func b2() -> Int { hid() }  // ? global function 'hid()' is internal and cannot be referenced from an '@inlinable' function
@usableFromInline func b3() -> Int { hid() }
@inlinable public var b4: Int { hid() }  // ! hid() is internal and cannot be referenced from an '@inlinable' function
public var b5: Int { @inlinable get { hid() } }  // ! hid() is internal and cannot be referenced from an '@inlinable' function
@_transparent public func b6() -> Int { hid() }  // ! hid() is internal and cannot be referenced from a '@_transparent' function
@_alwaysEmitIntoClient public func b7() -> Int { hid() }  // ! hid() is internal and cannot be referenced from an '@export(implementation)' function
public func b8(_ x: Int = hid()) {}  // ! hid() is internal and cannot be referenced from a default argument value
public func b9(_ x: Int = Hid.z, _ y: Pub = Pub(b: 1), _ z: Pub = .init(b: 1)) {}  // ! Hid is internal and cannot be referenced from a default argument value | Hid.z is internal and cannot be referenced from a default argument value | Pub.init(b:) is internal and cannot be referenced from a default argument value | Pub.init(b:) is internal and cannot be referenced from a default argument value
func c1(_ x: Int = hid()) {}
public func c2() -> Int { hid() }
@frozen public struct C3 { public var a = hid(); var b: Hid = Hid(); var c: Int; @usableFromInline var d = [Hid]() }  // ! C3.b is internal and cannot be referenced from a property initializer in a '@frozen' type | Hid is internal and cannot be referenced from a property initializer in a '@frozen' type | Hid is internal and cannot be referenced from a property initializer in a '@frozen' type | Hid is internal and cannot be referenced from a property initializer in a '@frozen' type | Hid.init() is internal and cannot be referenced from a property initializer in a '@frozen' type | hid() is internal and cannot be referenced from a property initializer in a '@frozen' type | property of a '@usableFromInline' declaration: its type uses must be '@usableFromInline' or public | type referenced from a stored property in a '@frozen' struct must be '@usableFromInline' or public | type referenced from a stored property in a '@frozen' struct must be '@usableFromInline' or public
@inlinable public func c4() { let e: EH = .a; switch e { case .a: break } }  // ! EH is internal and cannot be referenced from an '@inlinable' function | EH.a is internal and cannot be referenced from an '@inlinable' function | EH.a is internal and cannot be referenced from an '@inlinable' function
@inlinable public func c5(_ e: Any) { if let x = e as? Hid { _ = x } }  // ! Hid is internal and cannot be referenced from an '@inlinable' function
@inlinable public func c6() { gen(hid) ; _ = \Pub.h }  // ! Pub.h is internal and cannot be referenced from an '@inlinable' function | hid() is internal and cannot be referenced from an '@inlinable' function
@usableFromInline func gen<T>(_ t: T) {}
@inlinable public func c7() -> Int { { () -> Int in hid() }() }  // ! hid() is internal and cannot be referenced from an '@inlinable' function
extension Pub { @inlinable public func c8() -> Int { h }; @inlinable public func c9() -> Int { self.h }; @inlinable public subscript(i: Int) -> Int { h }; @inlinable public init(c: Int) { h = 1 } }  // ! Pub.h is internal and cannot be referenced from an '@inlinable' function | Pub.h is internal and cannot be referenced from an '@inlinable' function | Pub.h is internal and cannot be referenced from an '@inlinable' function | Pub.h is internal and cannot be referenced from an '@inlinable' function
@inlinable public func d1(_ x: Int = hid()) -> Int { x }  // ! hid() is internal and cannot be referenced from a default argument value
@inlinable public func d2() { struct L { var a = hid() }; _ = L() }  // ! hid() is internal and cannot be referenced from an '@inlinable' function
@inlinable public func d3(_ p: Pub) -> Int { switch p { case Pub(b: 1): 1; default: 2 } }  // ! Pub.init(b:) is internal and cannot be referenced from an '@inlinable' function | ~=(_:_:) is internal and cannot be referenced from an '@inlinable' function
func ~= (a: Pub, b: Pub) -> Bool { true }
prefix operator +++; prefix func +++ (a: Int) -> Int { a }; @inlinable public func d4() -> Int { +++1 }  // ! ';' is not allowed in operator names | +++(_:) is internal and cannot be referenced from an '@inlinable' function
class KH { }; @inlinable public func d5() { for x in [KH]() { _ = x } }  // ! KH is internal and cannot be referenced from an '@inlinable' function
@inlinable public func d6() { do { throw EE.a } catch let e as EE { _ = e } catch {} }; enum EE: Error { case a }  // ! EE is internal and cannot be referenced from an '@inlinable' function | EE.a is internal and cannot be referenced from an '@inlinable' function
@inlinable public func d7() { let v = make(); _ = v; _ = v.q }; public func make() -> Pub2 { Pub2() }; public struct Pub2 { let q = 1 }  // ! Pub2.q is internal and cannot be referenced from an '@inlinable' function
