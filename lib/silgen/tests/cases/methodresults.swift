// Tuples that generic methods give, and an initialiser that takes one apart.
typealias H = (Int) -> Int
class E<T> { init(_ x: T) {} }
class G: E<(Int, String)> { init(_ a: Int, _ b: String) { super.init((a, b)) }; override init(_ x: (Int, String)) { super.init(x) } }
class K<T> { func t(_ f: T, _ n: Int) -> (T, T?) { (f, nil) }; func u(_ f: T) -> T { f } }
func same<T>(_ x: T) -> T { x }
func a1(_ k: K<H>, _ x: @escaping H, _ s: K<(H, Int)>) { _ = same(k.t(x, 1)); _ = same(k.t(x, 1).0); _ = same(k.u(x)); _ = same(s.t((x, 1), 1)); let z = k.t(x, 2); _ = z; _ = [s.u((x, 1))]; _ = [s.t((x, 1), 1).0]; _ = [k.t(x, 1)] }
