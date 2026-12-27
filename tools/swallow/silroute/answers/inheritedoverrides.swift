// Subclasses that override the witness, with and without `super`.
protocol Sized { static var width: Int { get }; var size: Int { get }; func area(_ n: Int) -> Int }
class Box<T>: Sized {
  var value: T
  init(_ v: T) { value = v }
  class var width: Int { MemoryLayout<T>.size }
  var size: Int { MemoryLayout<T>.size }
  func area(_ n: Int) -> Int { n * MemoryLayout<T>.size }
}
class Words: Box<UInt16> {}
class Loud: Words {
  override class var width: Int { super.width + 100 }
  override var size: Int { super.size + 200 }
  override func area(_ n: Int) -> Int { super.area(n + 1) + 300 }
}
final class Louder: Loud { override var size: Int { super.size + 1000 } }
final class Half<T>: Box<(T, T)> { override func area(_ n: Int) -> Int { super.area(n) / 2 } }
@inline(never) func ask<S: Sized>(_ s: S) -> (Int, Int, Int) { (S.width, s.size, s.area(5)) }
@inline(never) func pick(_ n: Int) -> Words { n == 0 ? Words(1) : n == 1 ? Loud(1) : Louder(1) }
func show<S: Sized>(_ name: String, _ s: S) { let r = ask(s); print("\(name): \(r.0) \(r.1) \(r.2)") }
show("Words", Words(1)); show("Loud", Loud(1)); show("Louder", Louder(1)); show("Half", Half<UInt32>((1, 2)))
// The class isn't known here, only its superclass.
for i in 0 ..< 3 { show("pick \(i)", pick(i)) }
