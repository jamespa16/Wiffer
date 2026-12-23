// Protocols with static members, defaults and conditional conformances.
protocol Shape { static var sides: Int { get }; static func make(_ n: Int) -> Self; var area: Double { get }; mutating func grow(by k: Double) }
extension Shape { static var isRound: Bool { sides == 0 }; var twice: Double { area * 2 }; mutating func reset() { self = Self.make(0) }; func grown(_ k: Double) -> Self { var c = self; c.grow(by: k); return c } }
struct Sq: Shape { var a: Double; static let sides = 4; static func make(_ n: Int) -> Sq { Sq(a: Double(n)) }; var area: Double { a * a }; mutating func grow(by k: Double) { a *= k } }
final class Ci: Shape { var r: Double; init(r: Double) { self.r = r }; static var sides: Int { 0 }; static func make(_ n: Int) -> Ci { Ci(r: Double(n)) }; var area: Double { r * r * 3 }; func grow(by k: Double) { r *= k } }
struct Pair<A, B> { var a: A, b: B }
extension Pair: Equatable where A: Equatable, B: Equatable {}
extension Pair: Hashable where A: Hashable, B: Hashable {}
extension Pair: Shape where A: Shape, B: Shape { static var sides: Int { A.sides + B.sides }; static func make(_ n: Int) -> Self { Pair(a: .make(n), b: .make(n + 1)) }; var area: Double { a.area + b.area }; mutating func grow(by k: Double) { a.grow(by: k); b.grow(by: k) } }
func total<S: Shape>(_ s: [S]) -> Double { s.reduce(0) { $0 + $1.area } + (S.isRound ? 1 : 0) }
func f() -> Double { var p = Pair(a: Sq(a: 2), b: Ci(r: 1)); p.grow(by: 2); p.reset(); let q = p.grown(3); return total([p, q]) + p.twice + Double(type(of: p).sides) }
func g(_ x: Pair<Int, String>, _ y: Pair<Int, String>) -> Int { x == y ? x.hashValue : Set([x, y]).count }
func h(_ x: any Shape) -> Double { var c = x; c.grow(by: 2); return c.area + c.twice + Double(type(of: c).sides) }
