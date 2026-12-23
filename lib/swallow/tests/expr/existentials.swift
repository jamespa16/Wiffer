// Values of protocol types: their members, conversions, and opening them for generic
// functions. And functions that are escaping for a while.
protocol P {
    var n: Int { get }
    var m: Int { get set }
    func f(_ x: Int) -> Int
    mutating func g()
    func me() -> Self
    static func s() -> Int
    init()
    func t() throws
}
extension P {
    func ext<T>(_ t: T) -> T { t }
    var twice: Int { n * 2 }
    subscript(i: Int) -> Int { n + i }
    func pair() -> (Self, Int) { (self, 1) }
    func maybe() -> Self? { self }
}
struct A: P {
    var n = 1
    var m = 2
    func f(_ x: Int) -> Int { x }
    mutating func g() { m += 1 }
    func me() -> A { self }
    static func s() -> Int { 3 }
    init() {}
    func t() throws {}
}
protocol O: AnyObject {
    var v: Int { get set }
    func o() -> O?
}
class B: O {
    var v = 0
    func o() -> O? { self }
}
protocol Q: O { var w: Int { get } }
class Base { func b() -> Int { 1 }; var x = 0 }

func members(_ p: P) -> Int { p.n + p.f(3) + p.twice + p[4] + p.ext(5) }
func changes(_ p: inout P) { p.g(); p.m = 5; p.m += 1; _ = p.m }
func selves(_ p: P) -> P { p.me() }
func optionalSelf(_ p: P) -> P? { p.maybe() }
func metatypes(_ t: P.Type) -> Int { t.s() }
func made(_ t: P.Type) -> P { t.init() }
func classes(_ o: O) -> Int { o.v = 3; o.v += 1; return o.o()!.v }
func chained(_ o: O?) -> Int? { o?.o()?.v }
func throwing(_ p: P) throws { try p.t() }
func partly(_ p: P) -> Int { let f = p.f; return f(1) }
func toAny(_ p: P) -> Any { p }
func toObject(_ o: O) -> AnyObject { o }
func toParent(_ q: Q) -> O { q }
func types(_ t: P.Type) -> Any.Type { t }
func arrays(_ a: [P]) -> [Any] { a }
func dictionaries(_ a: [Int: P]) -> [Int: Any] { a }
func literals(_ p: P, _ a: A) -> [Any] { [p, a, 1, "b"] }
func errors(_ e: Error) -> Any { e }
func composed(_ b: Base & O) -> Int { b.b() + b.v + b.x }
func toBase(_ b: Base & O) -> Base { b }
func casts(_ x: Any) -> Int { (x as? Int) ?? 0 }

func gen<T: P>(_ t: T) -> Int { t.n }
func genSame<T: P>(_ t: T) -> T { t }
func genType<T: P>(_ t: T.Type) -> Int { t.s() }
func genTwo<T: P>(_ t: T, _ n: Int) -> (T, Int) { (t, n) }
func genInout<T: P>(_ t: inout T) { t.g() }
func anything<T>(_ t: T) -> Int { 1 }
func open1(_ p: P) -> Int { let t = type(of: p); return gen(p) + genType(t) }
func open2(_ p: P) -> P { genSame(p) }
func open3(_ p: P) -> P { genTwo(p, 1).0 }
func open4(_ p: inout P) { genInout(&p) }
func notOpen(_ p: P, _ o: O) -> Int { anything(p) + anything(o) + anything(p as P) }
func open5(_ p: P) -> Int { _openExistential(p, do: gen) }
func open6(_ x: Any) -> ObjectIdentifier {
    func id<T>(_ t: T.Type) -> ObjectIdentifier { ObjectIdentifier(t) }
    return _openExistential(type(of: x), do: id)
}

func escaping1(_ f: () -> Int) -> Int { withoutActuallyEscaping(f) { g in g() + 1 } }
func escaping2(_ f: (Int) -> Int, _ xs: [Int]) -> [Int] { withoutActuallyEscaping(f) { g in xs.lazy.map(g).map { $0 } } }
func escaping3(_ f: () throws -> Int) rethrows -> Int { try withoutActuallyEscaping(f) { try $0() } }
func escaping4(_ f: () -> Void) { withoutActuallyEscaping(f) { g in let k = g; k() } }
