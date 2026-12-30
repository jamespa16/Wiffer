// What lib/silload/fixtures/module-*.sil were made from (SilLoadTests.swift says how).
// Small, but with every kind of table that a program has.

public protocol Shape {
  associatedtype Unit: Equatable
  var area: Int { get }
  func unit() -> Unit
}

public struct Square: Shape, Equatable {
  public var side: Int
  public init(side: Int) { self.side = side }
  public var area: Int { side &* side }
  public func unit() -> Int { side }
}

// Associated conformances: specialized, conditional and dependent ones.
struct Countdown: Collection {
  let from: Int
  var startIndex: Int { 0 }
  var endIndex: Int { from }
  func index(after i: Int) -> Int { i &+ 1 }
  subscript(i: Int) -> Int { from &- i }
}

struct Pair<A, B> { var a: A, b: B }
extension Pair: Equatable where A: Equatable, B: Equatable {}
extension Pair: Shape where A: Shape, B: Shape {
  var area: Int { a.area &+ b.area }
  func unit() -> Pair<A.Unit, B.Unit> { Pair<A.Unit, B.Unit>(a: a.unit(), b: b.unit()) }
}

class Node {
  var next: Node?
  unowned(unsafe) var up: Node?
  var size: Int { 1 }
  init(next: Node?) { self.next = next }
  func visit(_ body: (Node) throws(Failure) -> Void) throws(Failure) {
    try body(self)
    try next?.visit(body)
  }
}
final class Leaf: Node {
  var kind = Kind.none
  override var size: Int { kind == .none ? 0 : 2 }
}
enum Kind: Equatable { case none, some(Int), pair(Int, Bool) }
enum Failure: Error { case tooDeep(Int) }

struct Handle: ~Copyable {
  let id: Int
  deinit { counter &-= 1 }
}

var counter = 0
let table: (Int, Int) -> Int = { $0 &+ $1 }
let names: StaticString = "a\tb\u{1F600}"

func sum<S: Sequence>(_ s: S) -> Int where S.Element == Int {
  var total = 0
  for x in s { total = table(total, x) }
  return total
}

public func run(_ depth: Int) -> Int {
  let h = Handle(id: depth)
  counter &+= 1
  let leaf = Leaf(next: nil), node = Node(next: leaf)
  leaf.kind = .pair(depth, true)
  var seen = [Int]()
  do throws(Failure) {
    try node.visit { n throws(Failure) in
      if seen.count > depth { throw .tooDeep(n.size) }
      seen.append(n.size)
    }
  } catch { if case .tooDeep(let d) = error { return d } }
  let both = Pair(a: Square(side: depth), b: Square(side: h.id))
  return sum(Countdown(from: depth)) &+ sum(seen) &+ both.area &+ (both.unit() == both.unit() ? 1 : 0)
}
