// Methods of a class that only their labels tell apart. SIL text doesn't have those, so that
// silroute gives a message; ours has them.
struct Tok { var a: Int }
class Visitor {
  func visit(_ x: Tok) -> Int { x.a }
  func visit(old x: Tok) -> Int { -x.a }
  func visit(new x: Tok) -> Int { x.a + 1 }
}
class Format: Visitor {
  var w = 7
  override func visit(_ x: Tok) -> Int { x.a * 100 + w }
  override func visit(old x: Tok) -> Int { x.a * 1000 + w }
}
final class Again: Format { override func visit(old x: Tok) -> Int { super.visit(old: x) * 10 } }
@inline(never) func make(_ n: Int) -> Visitor { n == 0 ? Visitor() : n == 1 ? Format() : Again() }
@inline(never) func format(_ n: Int) -> Format { n > 1 ? Again() : Format() }
@inline(never) func all(_ v: Visitor, _ t: Tok) -> [Int] { [v.visit(t), v.visit(old: t), v.visit(new: t)] }
@inline(never) func own(_ v: Format, _ t: Tok) -> [Int] { [v.visit(new: t), v.visit(old: t), v.visit(t)] }
for n in 0 ..< 3 {
  let a = all(make(n), Tok(a: 3)), b = own(format(n), Tok(a: 4))
  print("\(a[0]) \(a[1]) \(a[2]) \(b[0]) \(b[1]) \(b[2])")
}
