// Globals, static members, autoclosures, variadics, curried closures.
var g1 = [1, 2, 3], g2 = 5
let g3: (Int) -> Int = { $0 + g2 }
struct G { static var n = 0; static let t = (1, "a"); static subscript(i: Int) -> Int { i + n } }
func a() -> Int { g1.append(g2); G.n += 1; let (x, y) = G.t; return g3(x) + y.count + G[2] }
func c(_ x: Int, _ y: @autoclosure () -> Bool = g2 > 1, _ z: Int...) -> Int { y() ? z.count : x }
func d() -> Int { c(1) + c(2, false, 1, 2, 3) + c(3, 1 > 2) }
func e() -> (Int) -> (Int) -> Int { { a in { b in a * b } } }
