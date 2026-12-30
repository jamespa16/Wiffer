// Setting properties of an `any R` that is only for classes, while the protocol that has them isn't:
// the reference goes through memory, and what is there afterwards goes back.
protocol Counted { var count: Int { get set } }
protocol Listed { subscript(i: Int) -> Int { get set }; mutating func clear() }
protocol Item: AnyObject, Counted, Listed { var next: (any Item)? { get set } }
var gone = 0
final class Node: Item {
  var count: Int, list = [1, 2, 3], next: (any Item)?
  init(_ n: Int) { count = n }
  deinit { gone += 1 }
  subscript(i: Int) -> Int { get { list[i] } set { list[i] = newValue } }
  func clear() { list = [0, 0, 0] }
}
final class Holder { var item: any Item; init(_ i: any Item) { item = i } }
struct Owner { var item: any Item }
@inline(never) func write(_ x: any Item) -> Int { var a = x; a.count = 4; a.count += 3; return a.count }
@inline(never) func pass(_ n: inout Int) { n = n * 2 + 1 }
@inline(never) func change(_ x: inout any Item) { pass(&x.count); x[1] += 40; x[2] = x[1] + 1 }
@inline(never) func after(_ x: any Item) { x.next?.count = 5; x.next!.count += 6 }
@inline(never) func composed(_ x: any Counted & AnyObject) -> Int { var z = x; z.count -= 1; return z.count }
func text(_ x: any Item) -> String { "\(x.count) \(x[0]) \(x[1]) \(x[2])" }
@inline(never) func run() {
  let n = Node(1)
  print("\(write(n)) \(text(n))")
  var x: any Item = n
  change(&x)
  print("\(text(n)) \(x === n)")
  n.next = Node(2)
  after(n)
  print("\(text(n.next!)) \(composed(n)) \(gone)")
  x = Node(70)
  let h = Holder(x)
  h.item.count += 1; h.item.clear()
  var o = Owner(item: h.item), list: [any Item] = [n, x, h.item]
  o.item.count += 100; list[1].count += 1000; list[0] = Node(90); list[0].count -= 1
  print("\(text(h.item)) \(text(o.item)) \(text(list[0])) \(text(list[1])) \(gone)")
}
run()
print("\(gone)")
