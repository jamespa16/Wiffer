// main
final class Res { var n = 0 }
func opt(_ a: Int) -> Int? { a > 0 ? a : nil }
var before = 1
guard var a = opt(3), let b = opt(4) else { fatalError("no") }
guard let r = Optional(Res()), case let s = "x\(b)" else { fatalError("no") }
var after = 2
func one() -> Int { a += 1; return a + before }
func two(_ x: Int) -> Int { one() + b * x + after }
func three() -> String { r.n += two(1); return s }
func never() -> Int { r.n }
func outer() -> () -> Int { func inner() -> Int { b + a }; return { inner() + r.n } }
print("\(one()) \(two(2)) \(three())")
let c = [1, 2].map { two($0) + a }
let g = { three() }
print(g() + "\(c.count) \(outer()())")
for i in 0..<2 { defer { a -= i }; if one() > 100 { break } }
