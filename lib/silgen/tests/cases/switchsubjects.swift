// What a switch with casts looks at: existentials, generics, tuples, properties.
protocol P { }
protocol Q: AnyObject { var i: Int { get } }
class I: Q { var i = 0 }
final class G: I { }
struct S: P { var n = 1 }
enum E<T> { case a(T, G), b }
func e1(_ x: any P) -> Int { switch x { case let y as any P: _ = y; return 1 } }
func e2(_ x: any Q) -> Int { switch x { case let y as any Q: return y.i } }
func e3<T>(_ x: T) -> Int { switch x { case let y as T: _ = y; return 1 } }
func e4<T>(_ x: E<T>) -> Int { switch x { case .a(_, let g as I): return g.i; case .b: return 1 } }
func e5<T: I>(_ x: T) -> Int { switch x { case let y as I: return y.i } }
func e6(_ x: (any P, G)) -> Int { switch x { case (_, let g as I): return g.i } }
func e7(_ x: consuming G) -> Int { switch x { case let g as I: return g.i } }
func e9(_ x: G.Type) -> Int { switch x { case let t as I.Type: _ = t; return 1 } }
func ea(_ x: Never) -> Int { switch x { } }
struct H { var g: G; let k: G
  func f() -> Int { switch g { case let v as I: return v.i } }
  mutating func h() -> Int { switch g { case let v as I: return v.i } }
}
final class J { var g = G(); let k = G()
  func f() -> Int { switch g { case let v as I: return v.i } }
  func h() -> Int { switch k { case let v as I: return v.i } }
  func t() -> Int { switch (g, k) { case (let v as I, let w as I): return v.i + w.i } }
}
