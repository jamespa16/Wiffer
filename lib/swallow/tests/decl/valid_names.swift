// Valid: what the checker of declarations refused before.
struct Generic<T> { var a: T }
extension Generic where T == Int { static let shared = 3; static var count = 0 }
struct Cyclic {
    static func pickMe(please: Bool) -> Int { 42 }
    static let pickMe = Cyclic.pickMe(please: true)
}
func local() -> Int {
    protocol Shape { var area: Int { get } }
    struct Square: Shape { var side: Int; var area: Int { side * side } }
    func sum<S: Shape>(_ s: S) -> Int { s.area }
    return sum(Square(side: 3))
}
@available(*, unavailable) struct Never1 { init() {} }
@available(*, unavailable) func never() -> Never1 { Never1() }
@available(swift, obsoleted: 4) struct Old { init() {} }
@available(swift, obsoleted: 4) func old() -> Old { Old() }
@available(*, unavailable) extension Never1 { func f(_ x: Never1, _ y: Old) -> Never1? { nil } }
enum Kind { case a, b(Int); static func a(x: Int) -> Kind { .b(x) }; static func b(_ x: Int, _ y: Int) -> Kind { .a } }
struct Over {
    var size: Int { 0 }
    func size(of x: Int) -> Int { x }
    static var size: Int { 1 }
    func f(_ x: Int) {}
    func f(_ x: Int) -> Int { x }
    func g<T>(_ x: T) {}
    func g<T: Equatable>(_ x: T) {}
    func h(_ x: () throws -> Void) {}
    func h(_ x: () -> Void) {}
    func io(_ x: inout Int) {}
    func io(_ x: Int) {}
    init?(x: Int) { return nil }
    init(y: Int) {}
}
protocol Req { func f(); var v: Int { get } }
extension Req { func f() {}; var v: Int { 1 } }
extension Generic where T == Int { typealias Other = Int }
extension Generic where T == Bool { typealias Other = Bool }
prefix operator +++
postfix operator +++
prefix func +++ (x: Int) -> Int { x }
postfix func +++ (x: Int) -> Int { x }
