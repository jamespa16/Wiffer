// Closures whose value is an `if` or `switch`, inside other closures.
enum Shape { case dot, line(Int), box(Int, Int) }
final class Log { var n = 0 }
func give<T>(_ make: () -> T) -> T { make() }
func keep(_ make: @escaping () -> Int) -> () -> Int { make }
func area(_ s: Shape) -> Int {
    give { give { switch s { case .dot: 0; case .line(let n): n; case .box(let a, let b): a * b } } }
}
func pick(_ x: Int, _ log: Log) -> Int {
    let f = { give { if x > 2 { log.n } else if x == 0 { 7 } else { x + 1 } } }
    return f() + give { let y = give { switch x { case 0..<3: 1; default: x } }; return y + x }
}
func text(_ x: Int?) -> String {
    give { give { if let x { x > 1 ? "many" : "one" } else { "none" } } }
}
func late(_ s: Shape) -> () -> Int {
    keep { give { switch s { case .dot: Log().n; case .line(let n) where n > 3: give { n + 1 }; default: 2 } } }
}
func nothing(_ s: Shape, _ log: Log) {
    give { give { switch s { case .dot: log.n = 1; case .line: log.n += 2; case .box: break } } }
}
