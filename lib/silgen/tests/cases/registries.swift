// A generic class with subscripts that take autoclosures, generic methods called through `super`.
class Reg<T> { private var it: [Int: T] = [:]; private(set) lazy var ks = Array(it.keys); static func make() -> Reg<T> { Reg() }; required init() {}; convenience init(_ s: T...) { self.init(); for (i, x) in s.enumerated() { it[i] = x } }; subscript(i: Int, or d: @autoclosure () -> T) -> T { get { it[i] ?? d() } set { it[i] = newValue } }; subscript<R>(i: Int, as f: (T) -> R) -> R? { it[i].map(f) }; func each<E: Error>(_ f: (T) throws(E) -> Void) throws(E) { for x in it.values { try f(x) } } }
final class SR: Reg<String> { var n = 0; required init() { super.init() }; init(n: Int) { self.n = n; super.init() }; func count<E: Error>(_ f: (String) throws(E) -> Void) throws(E) { n += 1; try super.each(f) } }
func a() -> Int { let r = SR.make(); let s = SR(n: 2); s[1, or: ""] = "x"; s[1, or: "z"] += "y"; var c = 0; s.count { c += $0.count }; return c + s.n + (s[1, as: { $0.count }] ?? 0) + r.ks.count + SR("a", "b").ks.count }
enum Er: Error { case x }
func b(_ r: Reg<Int>) throws(Er) -> Int { var t = 0; try r.each { (v) throws(Er) in if v < 0 { throw .x }; t += v }; return t }
struct Weak<T: AnyObject> { weak var v: T?; init(_ v: T) { self.v = v }; init<S>(from s: Weak<S>, _ f: (S) -> T?) { v = s.v.flatMap(f) } }
func c(_ s: SR) -> Bool { let w = Weak(s); let u = Weak<Reg<String>>(from: w) { $0 }; return u.v === w.v }
struct Either<L, R> { private enum K { case l(L), r(R) }; private let k: K; init(l: L) { k = .l(l) }; init(r: R) { k = .r(r) }; func fold<T>(_ f: (L) throws -> T, _ g: (R) throws -> T) rethrows -> T { switch k { case .l(let x): try f(x); case .r(let y): try g(y) } }; var left: L? { if case .l(let x) = k { x } else { nil } } }
extension Either: Equatable where L: Equatable, R: Equatable { static func == (a: Self, b: Self) -> Bool { switch (a.k, b.k) { case (.l(let x), .l(let y)): x == y; case let (.r(x), .r(y)): x == y; default: false } } }
extension Either where L == R { var value: L { fold({ $0 }, { $0 }) } }
func d() -> Int { let e = Either<Int, String>(l: 1), f = Either<Int, String>(r: "a"); return e.fold({ $0 }, \.count) + (e == f ? 1 : 0) + (f.left ?? 2) + Either(l: 3).value2 }
extension Either where R == Never { var value2: L { fold({ $0 }, { switch $0 {} }) } }
