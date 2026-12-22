// Calls and properties of values whose type is a protocol.
protocol Shape {
    var area: Int { get }
    func scaled(by n: Int) -> Int
    func other(_ s: any Shape) -> any Shape
    static var sides: Int { get }
    static func make() -> Self
    subscript(i: Int) -> Int { get }
}
extension Shape {
    func doubled() -> Int { area * 2 }
    var name: Int { area + 1 }
}
struct Square: Shape {
    var side: Int
    var area: Int { side * side }
    func scaled(by n: Int) -> Int { side * n }
    func other(_ s: any Shape) -> any Shape { s }
    static var sides: Int { 4 }
    static func make() -> Square { Square(side: 1) }
    subscript(i: Int) -> Int { side + i }
}
protocol Node: AnyObject {
    var value: Int { get set }
    func next() -> Optional<any Node>
    func visit(_ n: Int) throws -> Int
}
final class Leaf: Node {
    var value = 3
    func next() -> Optional<any Node> { nil }
    func visit(_ n: Int) throws -> Int { n + value }
}
class Base { var b = 1; func f() -> Int { b } }
protocol Named { func title() -> String }

func calls(_ s: any Shape, _ t: any Shape) -> Int {
    let u = s.other(t)
    return s.area + t.scaled(by: 2) + s.doubled() + t.name + u[3] + u.area
}
func types(_ s: any Shape) -> Int { type(of: s).sides }
func makes(_ m: any Shape.Type) -> any Shape { m.make() }
func nodes(_ n: any Node) throws -> Int {
    var at: Optional<any Node> = n, sum = 0
    while let x = at { sum += x.value; at = x.next() }
    return try sum + n.visit(sum)
}
func chain(_ n: Optional<any Node>) -> Int { n?.value ?? 0 }
func twice(_ n: Optional<any Node>) -> Int { n?.next()?.value ?? 0 }
func both(_ x: any Base & Named) -> Int { x.f() + x.title().utf8.count + x.b }
func list(_ a: [any Shape]) -> Int {
    var n = 0
    for s in a { n += s.area }
    return n + a[0].area
}
func upcast(_ x: any Base & Named) -> any Named { x }
struct Holder {
    var shape: any Shape
    let node: any Node
    func total() -> Int { shape.area + node.value }
}
func opened<T: Shape>(_ t: T) -> Int { t.area }
func opens(_ s: any Shape) -> Int { opened(s) }
