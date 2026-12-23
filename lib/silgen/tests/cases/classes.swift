// main
@_cdecl("cfun") func cf(_ x: Int32, _ p: UnsafeMutablePointer<UInt8>) -> Int32 { x }
class A { func a(_ x: Int) {}; final func b() {}; var v: Int { 1 }; class func s() {}; static func t() {}; required init() {}; final var q = 1; let k = 2; private var pp = 3; subscript(i: Int) -> Int { get { i } set {} } }
class B: A { override func a(_ x: Int) {}; override var v: Int { 2 }; func c() {}; override class func s() {}; required init() {}; init(z: Int) { super.init() } }
final class F: B { override func c() {}; func own() {} }
class C0: B { }
protocol P0 { func z() }
protocol P1: P0, AnyObject { associatedtype X: Equatable; associatedtype Y; func f(_ x: X) -> Y; var g: X { get set }; static func st(); init(q: X); subscript(i: Int) -> X { get } }
extension P1 { func z() {} }
class I1: P1 { var g = 1; func f(_ x: Int) -> String { "" }; static func st() {}; required init(q: Int) {}; subscript(i: Int) -> Int { i } }
struct GG<T> { var t: T }
extension GG: P0 where T: P0 { func z() { t.z() } }
extension GG: Equatable where T: Equatable {}
enum Raw: Int { case a = 1, b }
enum RS: String { case x, y }
enum Sim { case a, b, c }
enum Pay: Equatable { case a(Int), b(String), c }
struct St: Hashable { var a: Int; var s: String }
func use2(_ a: Sim, _ b: Sim) -> Bool { a == b }
print("z")
