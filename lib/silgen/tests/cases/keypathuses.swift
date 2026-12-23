// withoutActuallyEscaping, assignment through key paths, key paths into tuples.
struct N { var a: Int }
func t2(_ x: [(type: Int, label: N)]) -> [(type: Int, label: N)] { x.filter { $0.type == 1 && $0.label.a == 2 } }
func t3(_ x: [(type: Int, label: N)]) -> Bool { x.contains { $0 == 1 && $1.a == 2 } }
func t4(_ x: [(type: Int, label: N)]) -> Bool { x.contains { t, l in t == 1 && l.a == 2 } }
func t5(_ x: [(type: Int, label: N)]) -> Bool { for (t, l) in x where t == l.a { return true }; return false }
protocol P {}
extension P { func with<T>(_ k: WritableKeyPath<Self, T>, _ n: T) -> Self { var c = self; c[keyPath: k] = n; return c } }
extension N: P {}
func t6(_ n: N) -> N { n.with(\.a, 4) }
func t1(_ x: [(type: Int, label: N)]) -> [String] { x.map { "\($0.type)" } }
func k1(_ x: [(type: Int, label: N)]) -> [Int] { x.map(\.type) }
func k2(_ x: [(type: Int, label: N)]) -> [Int] { x.map(\.label.a) }
func k3(_ x: [(type: Int, label: [N])]) -> [Int] { x.map(\.label.count) }
func wae(_ f: (Int) -> Int) -> Int { withoutActuallyEscaping(f) { g in [1, 2].map(g).count } }
func wae2(_ f: (Int) throws -> Int) rethrows -> [Int] { try withoutActuallyEscaping(f) { g in var a: [Int] = []; let h = g; a.append(try h(1)); return a } }
// Changed and lent, by KeyPath's own coroutines.
struct Lent<T> { var v: T; var w: [T] }
final class LentIn { var a = [1]; var g = Lent(v: 1, w: [2]) }
func lent1(_ g: inout Lent<Int>, _ k: WritableKeyPath<Lent<Int>, Int>) { g[keyPath: k] += 1 }
func lent2(_ g: inout Lent<[Int]>, _ k: WritableKeyPath<Lent<[Int]>, [Int]>) { g[keyPath: k].append(1) }
func lent3(_ c: LentIn, _ k: ReferenceWritableKeyPath<LentIn, [Int]>) { c[keyPath: k].append(1); c[keyPath: \.g.v] += 1 }
func lent4<T>(_ g: Lent<[T]>, _ k: KeyPath<Lent<[T]>, [T]>, _ i: Int) -> T { g[keyPath: k][i] }
func lent5(_ x: inout Int) {}
func lent6(_ g: inout [Lent<Int>], _ k: WritableKeyPath<Lent<Int>, Int>) { lent5(&g[1][keyPath: k]) }
