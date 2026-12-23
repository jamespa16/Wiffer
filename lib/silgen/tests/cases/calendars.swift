// Dates and amounts of money.
struct Date1: Comparable, Hashable, CustomStringConvertible { var y, m, d: Int; init?(_ y: Int, _ m: Int, _ d: Int) { guard 1...12 ~= m, (1...Self.days(y, m)).contains(d) else { return nil }; (self.y, self.m, self.d) = (y, m, d) }
 static func leap(_ y: Int) -> Bool { y.isMultiple(of: 4) && (!y.isMultiple(of: 100) || y.isMultiple(of: 400)) }
 static func days(_ y: Int, _ m: Int) -> Int { switch m { case 2: leap(y) ? 29 : 28; case 4, 6, 9, 11: 30; default: 31 } }
 static func < (a: Self, b: Self) -> Bool { (a.y, a.m, a.d) < (b.y, b.m, b.d) }
 var description: String { func p(_ n: Int, _ w: Int = 2) -> String { let s = String(n); return String(repeating: "0", count: max(0, w - s.count)) + s }; return "\(p(y, 4))-\(p(m))-\(p(d))" }
 var next: Date1 { var c = self; c.d += 1; if c.d > Self.days(y, m) { c.d = 1; c.m += 1; if c.m > 12 { (c.y, c.m) = (y + 1, 1) } }; return c } }
extension Date1: Strideable { func distance(to o: Date1) -> Int { var n = 0, a = min(self, o); let b = max(self, o); while a < b { a = a.next; n += 1 }; return self <= o ? n : -n }; func advanced(by n: Int) -> Date1 { var a = self; for _ in 0..<n { a = a.next }; return a } }
func a() -> String { guard let x = Date1(2023, 12, 30), let y = Date1(2024, 3, 1) else { return "" }; var o = "\(x.distance(to: y))"; for d in x..<x.advanced(by: 3) { o += " \(d)" }; for d in stride(from: x, through: y, by: 30) { o += "\(d.m)" }; return o + "\(Set([x, y, x]).count) \([x, y].max()!)" }
struct Money { private(set) var cents: Int; static let zero = Self(cents: 0); init(cents: Int) { self.cents = cents }; init(_ d: Int, _ c: Int = 0) { self.init(cents: d * 100 + c) } }
extension Money: AdditiveArithmetic { static func + (a: Money, b: Money) -> Money { .init(cents: a.cents + b.cents) }; static func - (a: Money, b: Money) -> Money { .init(cents: a.cents - b.cents) } }
extension Money: ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral, ExpressibleByStringLiteral { init(integerLiteral v: Int) { self.init(v) }; init(floatLiteral v: Double) { cents = Int((v * 100).rounded()) }; init(stringLiteral v: String) { self = v.isEmpty ? .zero : 1.5 } }
extension Sequence where Element: AdditiveArithmetic { func sum() -> Element { reduce(.zero, +) } }
func b() -> Int { let m: [Money] = [1, 2.25, "x", .init(3, 5)]; var t = m.sum(); t += 1; t -= 0.5; let neg = m.map { .zero - $0 }.sum(); return t.cents + neg.cents }
