// Protocols with default implementations, existentials that are changed, erased types.
protocol Shape { associatedtype Pt = Int; static var unit: Self { get }; func area() -> Double; mutating func grow(by k: Double) }
extension Shape { func twice() -> Double { var c = self; c.grow(by: 2); return c.area() }; static func total(_ s: Self...) -> Double { s.reduce(0) { $0 + $1.area() } } }
struct Sq: Shape { var s: Double; static let unit = Sq(s: 1); func area() -> Double { s * s }; mutating func grow(by k: Double) { s *= k } }
struct Ci: Shape { var r: Double; static var unit: Ci { Ci(r: 1) }; func area() -> Double { 3 * r * r }; mutating func grow(by k: Double) { r *= k } }
func a<S: Shape>(_ s: S) -> Double { s.twice() + S.unit.area() + S.total(s, .unit) }
func b(_ s: [any Shape]) -> Double { var t = 0.0; for var x in s { x.grow(by: 3); t += x.area() + a2(x) }; return t }
func a2<S: Shape>(_ s: S) -> Double { s.area() }
func d() -> Double { a(Sq(s: 2)) + b([Sq.unit, Ci.unit, Sq(s: 2)]) }
func e(_ x: any Shape) -> String { switch x { case let s as Sq where s.s > 1: "big"; case is Sq: "sq"; case let c as Ci: "\(c.r)"; default: "?" } }
struct AnyS { let f: () -> Double; init<S: Shape>(_ s: S) { f = { s.area() } }; init(copy o: AnyS) { f = o.f } }
func g() -> Double { [AnyS(Sq.unit), AnyS(copy: AnyS(Ci(r: 2)))].map { $0.f() }.max() ?? .nan }
