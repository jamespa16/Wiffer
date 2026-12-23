struct S { var n = 1 }
class C { var n = 1 }
protocol P {}
struct X { var c: C; var p: any P }
struct Y<T> { var c: C; var p: T }
enum D { case d(C?), e(Int) }
func a1(_ x: X, _ c: C) { var x = x; let a = D.d((x, c).1); _ = a; x = (x, c).0; let b = D.e((x, 1).1); _ = b }
func a2(_ c: C, _ s: S) { var s = s; let a = D.d((s, c).1); _ = a; s = (s, c).0; let b = D.e((s, 1).1); _ = b }
func a3<T>(_ x: Y<T>, _ c: C) { var x = x; let a = D.d((x, c).1); _ = a; x = (x, c).0; let b = D.e((x, 1).1); _ = b }
func a4(_ x: X, _ c: C) { var x = x, c = c; let a = D.d((x, c).1); _ = a; x = (x, c).0; c = (x, c).1; let e = (x, c).1; _ = e; let f: C? = (x, c).1; _ = f; let g = (x.p, x, c.n).2; _ = g }
func b1<T>(_ x: T, _ c: C) { var x = x, c = c; let a = D.d((x, c).1); _ = a; x = (x, c).0; let b = D.e((x, 1).1); _ = b; c = (x, c).1; let e = (x, c).1; _ = e; let f: C? = (x, c).1; _ = f }
func b2<T>(_ x: T, _ c: C) { let f: C? = (x, c).1; _ = f; let g: Int = (x, 1).1; _ = g; let e: any P = (x, S()).1; _ = e; _ = (x, c).1 }
func b3<T>(_ x: T, _ c: C) { var x = x; _ = (x, c).1; let g: Int = (x, 1).1; _ = g; let y = (x, x, 1).0; _ = y; x = y; let (z, _) = (x, c); _ = z; let h: Any = (x, c).0; _ = h; _ = D.d((x, c).1) }
extension S: P {}
