// Tuples as payloads, and through thunks.
struct S { var n = 1 }
class C { var n = 1 }
class Q<T> { var v: T; init(_ v: T) { self.v = v }; var c: T { get { v } set { v = newValue } }; subscript(_ i: Int) -> T { v } }
struct G<T> { var v: T; init(_ v: T) { self.v = v }; func get() -> T { v } }
enum B<T> { case some(T), none, two(T, Int) }
typealias H = (Int) -> Int
func same<T>(_ x: T) -> T { x }
func take<T>(_ f: (T) -> T) {}
func opt<T>(_ f: ([T]) -> T?) {}
func b<T>(_ f: ([T]) -> B<T>) {}
func a1(_ q: Q<(Int, S)>, _ g: G<(Int, S)>, _ h: Q<(Int, H)>) { _ = B.some(q.c); _ = B.some(same((1, S()))); _ = B.some(g.get()); _ = B.some(g.v); _ = B.some(q[1]); _ = B.two(q.c, 1); _ = B.some(h.c); _ = B.some(same((1, C()))) }
func a2(_ q: Q<(Int, S)>, _ h: Q<(Int, H)>, _ y: (Int, H)) { let z: (Int, S)? = q.c; _ = z; let w: (Int, H)? = h.c; _ = w; _ = same(h.c as (Int, H)?); _ = same(q.c as (Int, S)?); _ = same(y as (Int, H)?); _ = same(same(y) as (Int, H)?) }
func a3(_ x: @escaping H) { opt { (p: [(Int, H)]) in p[0] }; opt { (p: [(Int, S)]) in p[0] }; opt { (p: [H]) in p[0] }; b { (p: [(Int, H)]) in .some(p[0]) }; b { (p: [(Int, S)]) in .some(p[0]) }; b { (p: [H]) in .some(p[0]) }; b { (p: [H]) in .two(p[0], 1) } }
func a4() { take { (p: ((), H?)) in p }; take { (p: (H, ())) in p }; take { (p: @escaping (((), H?)) -> (H, ())) in p }; take { (p: @escaping (H) -> ((), H)) in p } }
