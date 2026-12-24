// valid: access
private struct Pr { var x = In(); func f() -> Pr { self }; struct N { var p: Pr } }
struct In { private struct Q { var a = 1 }; private var q = Q(); private func h(_ q: Q) -> Q { q }; fileprivate func k(_ p: Pr) {}; var n: Int { q.a } }
extension In { private func j(_ q: Q) {} ; fileprivate typealias U = Pr }
fileprivate func a(_ p: Pr) -> Pr { p }
private func b(_ p: Pr, _ u: In.U) {}
private let c = Pr()
fileprivate var d: Pr? = nil
private typealias T = Pr
private class K: L { override func f(_ p: Pr) {} }
private class L { func f(_ p: Pr) {} }
private protocol P { associatedtype A; func f(_ p: Pr) }
private struct V: P { typealias A = Pr; func f(_ p: Pr) {} }
extension In: P { fileprivate typealias A = Pr; fileprivate func f(_ p: Pr) {} }
public struct Pu { var i = In(); public private(set) var n = 1; internal func f() -> In { i }; public init() {}; init(_ i: In) {} }
public protocol PP { func a(); var v: Int { get } }
extension Pu: PP { public func a() {}; public var v: Int { 1 } }
struct Pi: PP { func a() {}; var v: Int { 1 } }
public extension Pu { func b() {}; internal func c(_ i: In) {} }
extension Pu { func d(_ i: In) {}; private func e(_ p: Pr) {} }
func loc() { struct Lo { var p = Pr() }; let l = Lo(); func g(_ p: Pr) -> Lo { l }; _ = g(l.p) }
private enum E { case a(Pr); indirect case b(E) }
enum E2: Int { case a; private var p: Pr { Pr() } }
extension Pr { func q(_ p: Pr) {}; var z: Pr { self } }
struct G<X> { private struct I { var x: X }; private var i: I; init(_ x: X) { i = I(x: x) } }
internal struct W<X: PP> where X: Equatable { var x: X }
@usableFromInline struct UF { @usableFromInline var a: Int; @usableFromInline init(a: Int) { self.a = a }; var h: In { In() } }
@usableFromInline func uf(_ u: UF) -> UF { u }
@inlinable public func inl(_ u: Int) -> Int { uf(UF(a: u)).a }
class Bs { private func p() {}; private var v = Pr(); init() {} }
class Ds: Bs { private func p() {}; private var v = 3 }
