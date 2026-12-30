// captures of [self] and of local functions, overrides with observers, @section, @used
class C { var t: Task2? { didSet { n += 1 } }; var n = 0
  func later(_ f: @escaping () -> Void) { f() }
  func arm() { let gen = n; later { [self] in guard gen == n else { return }; n += 1 } }
  func arm2(_ q: C) { let gen = n; later { [self] in q.n = gen; n += 1 } } 
  func arm3(_ q: C) { let gen = n; later { [self, q] in q.n = gen; n += 1 } } }
class Task2 { var x = 0 }
class D: C { override var t: Task2? { didSet { if t == nil, let o = oldValue { o.x = 1 } } } }
class E2: C { override var t: Task2? { willSet { n = 2 } } }
class F2: C { override var t: Task2? { didSet { n = 2 } } }
final class G2: C { override var t: Task2? { didSet { if oldValue != nil { n = 1 } } } }
func ck(_ b: @autoclosure () -> Bool) -> Bool { b() }
func isx(_ c: C, _ f: (Int, Int) -> Int) -> Bool { f(1, 2) == c.n }
func tests() -> Bool {
  let front = C(), top = C(), win = C(), sentinel = 4
  func expected(_ x: Int, _ y: Int) -> Int { if top.n == x { return 1 }; return win.n == y ? 2 : 3 }
  let a = ck(isx(front, expected))
  return a && ck(isx(front) { x, y in x > 3 || y > 3 ? expected(x, y) : sentinel })
}
@section(".abc") @used
var mark: (UInt64, UInt64) = (1, 2)
@used var mark2 = 3


func ta() -> Bool {
  let front = C(), top = C(), win = C(), sentinel = 4
  func expected(_ x: Int, _ y: Int) -> Int { if top.n == x { return 1 }; return win.n == y ? 2 : 3 }
  return ck(isx(front) { x, y in x > 3 || y > 3 ? expected(x, y) : sentinel })
}
func tb() -> Bool {
  let front = C(), top = C(), win = C(), sentinel = 4
  func expected(_ x: Int, _ y: Int) -> Int { if top.n == x { return 1 }; return win.n == y ? 2 : 3 }
  return ck(isx(front) { x, y in x > 3 ? expected(x, y) : sentinel })
}
func tc() -> Bool {
  let front = C(), top = C(), win = C(), sentinel = 4
  func expected(_ x: Int, _ y: Int) -> Int { if top.n == x { return 1 }; return win.n == y ? 2 : 3 }
  return true && isx(front) { x, y in x > 3 ? expected(x, y) : sentinel }
}
