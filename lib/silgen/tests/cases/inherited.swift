// initialisers that a class has from its superclass
class A { let n: Int; let s: String; init(_ s: String, _ k: Int) { n = k; self.s = s }; init(l: [Int]) { n = 1; s = "" }; init(b: Bool, _ x: Int?) { n = 0; s = "a" }; init(c: A, d: [String: Int], e: @escaping () -> Int) { n = 0; s = "a" } }
class B: A { var q = 1 }
class C: A { }
final class D: A { var z: [Int] = []; var y: A? = nil }
class G<T> { var t: T; var u: [T] = []; init(_ t: T, _ s: String) { self.t = t } }
class H<T>: G<T> { var k = 1 }
class I: G<Int> { var k = 1 }
class J: G<String> { }
