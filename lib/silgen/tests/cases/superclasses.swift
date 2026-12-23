// Class existentials and type parameters whose superclass is generic.
class B { var n = 1; func f() -> Int { n } }
class GC<T> { var t: T; init(_ t: T) { self.t = t } }
protocol P: AnyObject { func p() -> Int }
func u1(_ x: B & P) -> B { x }
func u2(_ x: B & P) -> Int { let b: B = x; return b.f() + x.p() + x.n }
protocol PC: AnyObject { }
struct H<T, U> { let k: GC<T?> & PC; var kk: GC<T?> { k }; let w: GC<(T, U)> & PC
  func g() -> GC<T?> { let k: GC<T?> = k; return k }
  func q() -> (T, U) { let w: GC<(T, U)> = w; return w.t } }
func u3<T: B>(_ t: T) -> B { t }
func u4<T: GC<U>, U>(_ t: T) -> GC<U> { t }
