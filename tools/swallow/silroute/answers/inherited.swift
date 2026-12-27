// Conformances that a class inherits from a generic superclass: the witness's parameters are the
// superclass's, not the class. Every answer names the types that the witness has got.
protocol Shape {
  associatedtype Item
  associatedtype Row
  static var width: Int { get }
  static func make(_ n: Int) -> Int
  var size: Int { get }
  var item: Item { get set }
  var row: Row { get }
  func area() -> Int
  func pair<U>(_ u: U) -> Int
  subscript(i: Int) -> Int { get }
}
class Box<T>: Shape {
  var value: T
  init(_ v: T) { value = v }
  class var width: Int { MemoryLayout<T>.size }
  static func make(_ n: Int) -> Int { n * 100 + MemoryLayout<T>.stride }
  final var size: Int { MemoryLayout<T>.size }
  var item: T { get { value } set { value = newValue } }
  var row: (T, UInt8) { (value, 7) }
  final func area() -> Int { MemoryLayout<(T, T)>.size }
  final func pair<U>(_ u: U) -> Int { MemoryLayout<T>.size * 1000 + MemoryLayout<U>.size }
  final subscript(i: Int) -> Int { i * 10 + MemoryLayout<T>.size }
}
final class ByteBox: Box<UInt8> {}
class WordBox: Box<UInt16> {}
final class LongBox: Box<(Int, Int, Int)> {}
final class PairBox<A, B>: Box<(A, B)> {}

@inline(never) func called<S: Shape>(_ s: S) -> Int {
  S.width + S.make(1) * 10 + s.size * 100_000 + s.area() * 10_000_000 + s[3] * 1_000_000_000
}
func specialised<S: Shape>(_ s: S) -> (Int, Int, Int, Int) { (S.width, s.size, s.area(), s.pair(UInt32(0))) }
@inline(__always) func inlined<S: Shape>(_ s: S) -> (Int, Int, Int) { (S.make(2), s[1], s.pair(UInt64(0))) }
@inline(never) func types<S: Shape>(_ s: S) -> (Int, Int, Int) {
  (MemoryLayout<S.Item>.size, MemoryLayout<S.Row>.size, MemoryLayout<S>.size)
}
@inline(never) func exchange<S: Shape>(_ s: inout S, _ with: S.Item) -> S.Item {
  let old = s.item
  s.item = with
  return old
}
func show<S: Shape>(_ name: String, _ s: S) {
  let a = specialised(s), b = inlined(s), c = types(s)
  print("\(name): \(called(s)) \(a.0) \(a.1) \(a.2) \(a.3) \(b.0) \(b.1) \(b.2) \(c.0) \(c.1) \(c.2)")
}
show("Box<Int32>", Box<Int32>(1))
show("ByteBox", ByteBox(9))
show("WordBox", WordBox(9))
show("LongBox", LongBox((1, 2, 3)))
show("PairBox", PairBox<UInt8, UInt32>((1, 2)))
var b = ByteBox(9), l = LongBox((1, 2, 3)), p = PairBox<UInt8, UInt32>((4, 5))
print("\(exchange(&b, 10)) \(b.value) \(exchange(&l, (4, 5, 6)).2) \(l.value.0) \(exchange(&p, (6, 7)).1) \(p.value.1) \(b.row.0) \(b.row.1)")
// On the class's own value, without a generic function around it.
print("\(b.size) \(b.area()) \(b.pair(1)) \(b[2]) \(ByteBox.width) \(ByteBox.make(3)) \(LongBox.width) \(PairBox<Int, Bool>.make(4))")
