// Closures with capture lists that are called at once.
final class O { var n = 1; lazy var a: Int = { [unowned self] in self.n }(); lazy var b: Int = { self.n }(); lazy var c: Int = { [n] in n }(); func f() -> Int { { [n] in n }() + { [unowned self] in self.n }() } }
let gg = { [x = 1] in x }()
func f2(_ x: Int) -> Int { { [y = x] (z: Int) in y + z }(2) + { x }() }
