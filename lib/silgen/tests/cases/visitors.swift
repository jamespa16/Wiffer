// Visitors, default implementations and generic classes.
protocol Visitor { associatedtype R; func num(_ n: Int) -> R; func add(_ a: R, _ b: R) -> R }
indirect enum T1 { case n(Int), a(T1, T1); func accept<V: Visitor>(_ v: V) -> V.R { switch self { case .n(let x): v.num(x); case .a(let l, let r): v.add(l.accept(v), r.accept(v)) } } }
struct Sum: Visitor { func num(_ n: Int) -> Int { n }; func add(_ a: Int, _ b: Int) -> Int { a + b } }
struct Show: Visitor { var d = "+"; func num(_ n: Int) -> String { "\(n)" }; func add(_ a: String, _ b: String) -> String { "(\(a)\(d)\(b))" } }
func a() -> String { let t = T1.a(.n(1), .a(.n(2), .n(3))); return t.accept(Show()) + "\(t.accept(Sum()))" + t.accept(Show(d: "*")) }
protocol Def { static var `default`: Self { get } }
extension Int: Def { static var `default`: Int { 0 } }
extension String: Def { static var `default`: String { "" } }
extension Optional: Def { static var `default`: Self { .none } }
extension Array: Def where Element: Def { static var `default`: [Element] { [.default] } }
func b<T: Def>(_ t: T.Type = T.self) -> T { t.default }
func c() -> Int { let x: [[Int]] = b(); let s: String = b(); return x[0][0] + s.count + (b(Int?.self) ?? 1) + b(Int.self) }
struct Reg<K: Hashable, V> { private var d: [K: [V]] = [:]; mutating func on(_ k: K, _ v: V) -> () -> Void { d[k, default: []].append(v); return {} }; func all(_ k: K) -> [V] { d[k] ?? [] }; var keys: [K] { Array(d.keys) } }
func d() -> Int { var r = Reg<String, (Int) -> Int>(); _ = r.on("a") { $0 + 1 }; _ = r.on("a") { $0 * 2 }; return r.all("a").reduce(3) { $1($0) } }
class Base<T> { var v: T; init(_ v: T) { self.v = v }; func get() -> T { v }; func map<U>(_ f: (T) -> U) -> Base<U> { Base<U>(f(v)) } }
final class IntB: Base<Int> { override func get() -> Int { super.get() + 1 }; override var v: Int { didSet { n += 1 } }; var n = 0 }
func e() -> Int { let b: Base<Int> = IntB(1); b.v += 2; return b.get() + b.map { "\($0)" }.get().count + ((b as? IntB)?.n ?? 0) }
