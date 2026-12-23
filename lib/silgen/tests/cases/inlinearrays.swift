struct Q { var a: InlineArray<4, Int> = .init(repeating: 0); var b: InlineArray<2, String> = .init(repeating: "a")
  func get(_ i: Int) -> Int { a[i] }
  mutating func set(_ i: Int, _ v: Int) { a[i] = v }
  mutating func add(_ i: Int) { a[i] += 1; b[0].append("x"); b[1] = "u" }
  func text(_ i: Int) -> String { b[i] }
  func size() -> Int { a.count + b.indices.count } }
final class R { var a: InlineArray<4, UInt64> = .init(repeating: 1); func get(_ i: Int) -> UInt64 { a[i] }; func set(_ i: Int) { a[i] &+= 2; let x = a[1]; a[2] = x } }
func loc() -> Int { var u: [2 of Int] = .init(repeating: 1); u[0] = 3; for i in u.indices { u[i] += i }; return u[1] }
nonisolated(unsafe) var g: InlineArray<3, Int> = .init(repeating: 2)
func gl(_ i: Int) -> Int { g[i] = 4; return g[i] }
