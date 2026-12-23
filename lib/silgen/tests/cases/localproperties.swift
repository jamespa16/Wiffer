// computed variables inside functions, and what they capture
struct V { var a = 1; var b: Int { a } }
func one(_ value: V) -> Int {
  var triv: Bool { value.a == 1 }
  func same() -> Bool { triv }
  if triv { return 1 }
  return same() ? 2 : 3
}
func two(_ m: V) -> Bool {
  var k = 3
  var sq: Int { get { k * m.a } set { k = newValue } }
  sq = 4
  return m.b == 1 || (sq == 3 && { sq > 1 }())
}
func three<T: Equatable>(_ m: T, _ n: T) -> Bool {
  var same: Bool { m == n }
  return same && [1].contains { _ in same }
}
class K { var t = 1; func f() -> Int { var u: Int { t + 1 }; return u } }
