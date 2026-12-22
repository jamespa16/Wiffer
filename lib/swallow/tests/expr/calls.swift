// Overloads, generics, literals, conversions and members. What each node should be comes
// from swiftc: calls.facts (tools/swallow/oracle/compare.sh fixtures).

struct P: Equatable { var x: Int; var y: Int = 0; static let zero = P(x: 0) }
extension P { static func + (a: P, b: P) -> P { P(x: a.x + b.x, y: a.y + b.y) }; static func += (a: inout P, b: P) { a = a + b } }
class Base { var n: Int; init(n: Int) { self.n = n }; func name() -> String { "base" }; class func make() -> Base { Base(n: 1) } }
final class Derived: Base { var extra = [1, 2]; override init(n: Int) { super.init(n: n + 1) }; convenience init() { self.init(n: 7) }; override func name() -> String { "derived " + super.name() } }
protocol Shape { var area: Double { get }; func scaled(_ by: Double) -> Self }
extension Shape { var doubled: Self { scaled(2) }; func bigger<T: Shape>(than other: T) -> Bool { area > other.area } }
struct Square: Shape { var side: Double; var area: Double { side * side }; func scaled(_ by: Double) -> Square { Square(side: side * by) } }
enum Level: Int { case low = 1, high; var next: Level? { Level(rawValue: rawValue + 1) }; mutating func raise() { if let n = next { self = n } } }

func over(_ a: Int) -> Int { a }
func over(_ a: UInt8) -> String { "byte" }
func over(_ a: Double) -> Double { a }
func over<T>(_ a: T) -> [T] { [a] }
func labels(_ a: Int, b: Int = 2, c: Int..., d: String = "d") -> Int { a + b + c.count + d.utf8.count }
func generic<T: Equatable, U>(_ a: T, _ b: T, _ f: (T) -> U) -> U? { a == b ? f(a) : nil }
func optional(_ a: Int?) -> Int { a ?? -1 }
func pointer(_ p: UnsafePointer<UInt8>, _ n: Int) -> UInt8 { p[n] }
func change(_ a: inout [Int], _ i: Int) { a[i] += 1; a.append(i) }

func literals() {
    let a = 1, b = 1.5, c = "x", d: UInt8 = 0xFF, e: Character = "e", f: [Double] = [1, 2.5], g = [1: "one", 2: "two"], h: Set<Int> = [1, 2]
    let i: Unicode.Scalar = "i", j = true, k: Int? = nil, l: [Int?] = [1, nil], m = (1, b: 2.0), n: Float = 3, o = -5, p = [a, 2, 3], q: Double = 1
    let r = [[1], []], s: [String: [Int]] = [:], t: StaticString = "t", u: (Int, Double) = (1, 2), v = 1 + 2.5, w = 7 as UInt16
    _ = (a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p, q, r, s, t, u, v, w)
}

func calls(_ bytes: [UInt8], _ s: String) -> Int {
    let a = over(1), b = over(bytes[0]), c = over(1.5), d = over("s"), e = over(bytes)
    var list = [3, 1, 2]
    change(&list, 0)
    list.sort()
    let f = labels(1), g = labels(1, b: 3), h = labels(1, c: 4, 5), i = labels(1, b: 2, c: 3, d: "e")
    let j = generic(1, 2) { $0 + 1 }, k = generic("a", s) { $0.count }
    let l = optional(1), m = optional(list.first), n = pointer(bytes, 1)
    let o = bytes.map { Int($0) }.filter { $0 > 1 }.reduce(0, +), p = bytes.reduce(0) { $0 &+ UInt32($1) }
    let q = UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3])
    let r = min(list.count, max(f, 3)), t = abs(-3), u = Int(truncatingIfNeeded: q), v = s.utf8.count &- 1
    let w = s == "a" || s.isEmpty && !bytes.isEmpty, x = list.contains(1), y = list.firstIndex(of: 2) ?? list.endIndex
    _ = (a, b, c, d, e, g, h, i, j, k, l, m, n, o, p, r, t, u, v, w, x, y)
    return list[1...].count + bytes.prefix(2).count + (w ? 1 : 0)
}

func members(_ q: Square, _ d: Derived) -> Double {
    var p = P(x: 1), level = Level.low
    p.y = 3
    p += .zero
    p = P.zero + P(x: 2, y: 3)
    level.raise()
    let same = p == .zero, base: Base = d, made = Base.make(), names = [base.name(), made.name(), d.name()]
    let maybe: Derived? = d, n = maybe?.extra.first, count = maybe?.extra.count ?? 0, raw = level.next?.rawValue, forced = maybe!.n
    d.extra[0] = 5
    maybe?.n = 4
    let f = d.name, g = over as (Int) -> Int, h = Square.init(side:), t = type(of: d), z = q.doubled.bigger(than: q)
    _ = (same, names, n, count, raw, forced, f(), g(1), h(2), t, z)
    let tuple = (a: 1, b: "b")
    let (one, two) = tuple
    return q.scaled(3).area + Double(tuple.a) + Double(one) + (two.isEmpty ? 0 : 1)
}

func casts(_ base: Base, _ x: UInt32) -> Int {
    let a = Int(bitPattern: UInt(x)), b = UInt8(truncatingIfNeeded: x >> 8), c = Int32(bitPattern: x), d = Double(x) / 2, e = Int8(exactly: 5)
    let raw = UnsafeRawPointer(bitPattern: 16), f = raw.map { UInt(bitPattern: $0) } ?? 0
    return a + Int(b) + Int(c) + Int(d) + Int(e ?? 0) + Int(f) + MemoryLayout<UInt64>.size + base.n
}
