// Methods, initialisers and C functions as values.
struct P { var x: Int, y: Int; func sum() -> Int { x + y }; mutating func bump() { x += 1 }; static func make(_ a: Int) -> P { P(x: a, y: a) }; subscript(_ i: Int) -> Int { get { i == 0 ? x : y } set { x = newValue } } }
struct Q { var x: Int; func sum() -> Int { x } }
func a(_ p: P) -> Int { let f = P.sum; return f(p)() }
func g(_ a: [Q]) -> [() -> Int] { a.map { $0.sum } }
func c3(_ a: [Int]) -> [String] { a.map(String.init) }
func d3(_ a: [Int]) -> [Double] { a.map(Double.init) }
func cc(_ f: @convention(c) (Int32) -> Int32) -> Int32 { f(1) }
func inc(_ x: Int32) -> Int32 { x + 1 }
func o() -> Int32 { cc(inc) + cc { $0 * 2 } }
