// Elements of tuples made in place: `(s, q).0.s`; when what was taken from is destroyed.
class C { var s = "" }
struct S { var s = ""; var n = 1 }
func mk() -> S { S() }
func mc() -> C { C() }
func sink<T>(_ t: T) {}
func b1(_ p: S, _ q: C) { let x = (mk(), q).0.s; sink(x) }
func b2(_ p: S, _ q: C) { let x = (mk(), mc()).0.s; sink(x) }
func b3(_ p: S, _ q: C) { var s = p; let x = (s, q).0.s; s = S(); sink(x) }
func b4(_ p: S, _ q: C) { var s = p; let x = (s, mc()).0.s; s = S(); sink(x) }
func b5(_ p: S, _ q: C) { let x = (q, mk()).1.s; sink(x) }
func b6(_ p: [S], _ q: C, _ i: Int) { var s = p; let x = (s, q).0[i]; s = []; sink(x) }
func b7(_ p: [S], _ q: C, _ i: Int) { let x = ([mk()], q).0[i]; sink(x) }
func b8(_ p: S, _ q: C) { var s = p; let x = (s).s; s = S(); sink(x) }
func b9(_ p: S, _ q: C) { var s = p; let x = (s, q).0; s = S(); sink(x) }
func c1(_ p: S, _ q: C) { var s = p; let x = (s, q).0.s.utf8.count; s = S(); sink(x) }
