// Two and three levels: a class between fixes, swaps or wraps the superclass's parameters.
protocol Sized { static var width: Int { get }; func sizes() -> Int; func first<U>(_ u: U) -> Int }
class Two<A, B>: Sized {
  var a: A, b: B
  init(_ a: A, _ b: B) { self.a = a; self.b = b }
  class var width: Int { MemoryLayout<A>.size * 100 + MemoryLayout<B>.size }
  final func sizes() -> Int { MemoryLayout<A>.size * 100 + MemoryLayout<B>.size }
  final func first<U>(_ u: U) -> Int { MemoryLayout<A>.size * 10_000 + MemoryLayout<B>.size * 100 + MemoryLayout<U>.size }
}
class Fixed<B>: Two<UInt16, B> {}            // one of two
class Swapped<A, B>: Two<B, A> {}
class Wrapped<T>: Two<(T, T), [T]> {}
class Middle<T>: Swapped<T, (T, T, T)> {}
final class Leaf1: Fixed<UInt32> {}
final class Leaf2: Swapped<UInt8, Int> {}
final class Leaf3: Wrapped<UInt32> {}
final class Leaf4: Middle<UInt8> {}
class Leaf5<X>: Middle<(X, X)> {}
@inline(never) func ask<S: Sized>(_ s: S) -> (Int, Int, Int) { (S.width, s.sizes(), s.first(UInt64(1))) }
func show<S: Sized>(_ name: String, _ s: S) { let r = ask(s); print("\(name): \(r.0) \(r.1) \(r.2) \(s.sizes())") }
show("Fixed", Fixed<UInt8>(1, 2))
show("Swapped", Swapped<UInt8, UInt32>(1, 2))
show("Wrapped", Wrapped<UInt8>((1, 2), [3]))
show("Leaf1", Leaf1(1, 2))
show("Leaf2", Leaf2(1, 2))
show("Leaf3", Leaf3((1, 2), [3]))
show("Leaf4", Leaf4((1, 2, 3), 4))
show("Leaf5", Leaf5<UInt16>(((1, 2), (1, 2), (1, 2)), (1, 2)))
