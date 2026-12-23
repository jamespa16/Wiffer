// Tuples loaded from fields, and parameters that are `Void` or tuples in tuples.
struct S { var n = 1 }
final class C { var n = 1; var s = S(); var o: S? }
struct G<T> { var v: T; init(_ v: T) { self.v = v } }
class R<T> { var v: T; let w: T; init(_ v: T) { self.v = v; w = v } }
typealias H = (Int) -> Int
func same<T>(_ x: T) -> T { x }
func ap<T, U>(_ f: (T) -> U) {}
func a1(_ z: (C?, S?), _ c: C) { var z = z; _ = (z.1!.n, 1); _ = (z.0!.n, 2); _ = (z.0!.s.n, 3); _ = (c.o!.n, 4); _ = (c.s.n, 5); _ = (z.1!, 6); z = (nil, nil) }
func a2(_ r: R<(H, S)>) { _ = R(same(r).w); _ = R(r.w); _ = R(same(r).v); _ = same(same(r).w); _ = G(same(r).w).v; let k = same(r).w; _ = k; let l: (H, S)? = same(r).w; _ = l; _ = [same(r).w]; var m = r.v; m = same(r).w; _ = m }
func a3() { ap { (p: ((), Int)) in 1 }; ap { (p: (String, (C, S))) in 1 }; ap { (p: ()) in 1 }; ap { (p: ((String, Int), (C, S))) in p.0 }; ap { (p: ((), ())) in p }; ap { (p: (Int, (String, H))) in p.1 } }
func a4(_ x: ()) { ap { (p: ()) in same(x) }; let z: (()) -> G<()> = { p in G(x) }; _ = z(()) }
