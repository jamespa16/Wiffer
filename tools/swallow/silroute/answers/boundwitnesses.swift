// Witnesses of types whose own parameter has a superclass: that isn't the extra parameter that
// a witness for a class has.
@inline(never) func say(_ s: StaticString, _ n: Int) { puts(s); puts(" "); printHex(UInt64(bitPattern: Int64(n))); newline() }
class Node { var id = 0; init(_ i: Int) { id = i }; var kind: Int { 1 } }
final class Leaf: Node { override var kind: Int { 2 } }
protocol Bag {
  associatedtype Element
  init()
  func contains(_ e: Element) -> Bool
  @discardableResult mutating func insert(_ e: Element) -> Bool
  func total<N: FixedWidthInteger>(_ from: N) -> N
}
extension Bag { func both(_ a: Element, _ b: Element) -> Int { (contains(a) ? 1 : 0) + (contains(b) ? 10 : 0) } }
struct Ids<T: Node>: Bag {
  private var ids: [Int] = [], kinds = 0
  init() {}
  func contains(_ e: T) -> Bool { ids.contains(e.id) }
  mutating func insert(_ e: T) -> Bool { if contains(e) { return false }; ids.append(e.id); kinds += e.kind; return true }
  func total<N: FixedWidthInteger>(_ from: N) -> N { ids.reduce(from) { $0 + N($1) } + N(kinds) * 100 }
}
final class Kept<T: Node>: Bag {
  private var all: [T] = []
  init() {}
  func contains(_ e: T) -> Bool { all.contains { $0 === e } }
  func insert(_ e: T) -> Bool { if contains(e) { return false }; all.append(e); return true }
  func total<N: FixedWidthInteger>(_ from: N) -> N { all.reduce(from) { $0 + N($1.id * $1.kind) } }
}
class Open<T: Node, U>: Bag {
  var all: [T] = []
  var size: Int { MemoryLayout<U>.size }
  required init() {}
  func contains(_ e: T) -> Bool { all.contains { $0.id == e.id } }
  func insert(_ e: T) -> Bool { all.append(e); return all.count < 3 }
  final func total<N: FixedWidthInteger>(_ from: N) -> N { from + N(all.count * 1000 + size) }
}
final class Below: Open<Leaf, UInt32> { override var size: Int { super.size * 5 } }
struct Work<S: Bag> {
  var set = S(), list: [S.Element] = []
  @inline(never) mutating func push(_ e: S.Element) { if set.insert(e) { list.append(e) } }
  @inline(never) func sum(_ a: S.Element) -> Int { list.count * 100000 + set.both(a, list[0]) * 10000 + set.total(5 as Int) + Int(set.total(1 as UInt16)) }
}
@inline(never) func run<S: Bag>(_ s: StaticString, _ t: S.Type, _ make: (Int) -> S.Element) {
  var w = Work<S>()
  for i in 1 ... 4 { w.push(make(i % 3)) }
  say(s, w.sum(make(1)))
}
run("node ids", Ids<Node>.self) { Node($0) }; run("leaf ids", Ids<Leaf>.self) { Leaf($0) }; run("mixed", Ids<Node>.self) { $0 == 1 ? Leaf($0) : Node($0) }
run("kept", Kept<Node>.self) { Leaf($0) }; run("open", Open<Node, UInt8>.self) { Node($0) }; run("below", Below.self) { Leaf($0) }
