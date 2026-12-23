// Functions and optionals of a generic type's own type.
final class R { var n = 1; var f: (Int) -> Int = { $0 }; weak var w: R?; unowned var u: R; init() { u = unsafeBitCast(0, to: R.self) }; init(u: R) { self.u = u } }
struct G<T> { var t: T; var o: T?; var f: (T) -> T }
func opt<T>(_ t: T) -> T? { t }
func opt2<T>(_ t: T?) -> (T?, Int) { (t, 1) }
func opt3<T, U>(_ t: T?, _ f: (T) throws -> U) rethrows -> U? { if let t { return try f(t) }; return nil }
func tup<T>(_ t: (T, Int)) -> (T, Int)? { t }
func tup2<T>(_ t: (T, Int)?) -> (T, Int) { t! }
func arrF(_ a: [(Int) -> Int]) -> Int { a[0](1) + a.map { $0(2) }.reduce(0, +) }
func dictF(_ d: [String: (Int) -> Int]) -> Int { d["a"]!(1) + (d["b"]?(2) ?? 0) }
func tupF(_ d: (Int, (Int) -> Int)?) -> Int { d?.1(3) ?? 0 }
func ge<T>(_ a: [T], _ f: (T) -> Int) -> [Int] { a.map(f) }
func genT<T>(_ a: T, _ g: G<T>) -> T { g.f(g.o ?? a) }
func setT<T>(_ a: T, _ g: inout G<T>) { g.o = a; g.t = a; g.o = nil; g.f = { $0 } }
func pat(_ x: Any.Type) -> Bool { x == Int.self }
func weak1(_ r: R) -> () -> Int { { [weak r, unowned u = r] in (r?.n ?? 0) + u.n } }
struct P { private(set) var a = 1 { didSet { b = a } }; var b = 2; var (c, d) = (1, 2) }
func p1(_ p: inout P) -> Int { p.b = 1; return p.a + p.c }
enum Ind<T> { case leaf(T); indirect case node(Ind<T>, Ind<T>) }
func ind<T>(_ i: Ind<T>, _ f: (T) -> Int) -> Int { switch i { case .leaf(let t): return f(t); case .node(let a, let b): return ind(a, f) + ind(b, f) } }
func ind2<T>(_ t: T) -> Ind<T> { .node(.leaf(t), .leaf(t)) }

struct O<T> { var f: ((T) -> T)? }
