// An option set, enums that change themselves, tuples compared.
struct Flags: OptionSet { let rawValue: UInt8; static let a = Flags(rawValue: 1), b = Flags(rawValue: 1 << 1); static let all: Flags = [.a, .b] }
func a(_ f: inout Flags) -> Bool { f.insert(.a); f.remove(.b); f.formUnion([.b]); return f.contains([.a, .b]) && !f.isEmpty && f == .all && f.isSuperset(of: .a) }
enum Op { case add(Int), mul(Int), neg, seq([Op]); func run(_ x: Int) -> Int { switch self { case .add(let n): x + n; case .mul(let n) where n == 0: 0; case let .mul(n): x * n; case .neg: -x; case .seq(let o): o.reduce(x) { $1.run($0) } } } }
func b(_ o: Op) -> Bool { if case .add(1...3) = o { return true }; guard case .seq(let l) = o, let f = l.first, case .neg = f else { return false }; return true }
enum Side: Int { case l = -1, r = 1; var other: Side { self == .l ? .r : .l }; init?(_ s: String) { switch s { case "l": self = .l; case "r": self = .r; default: return nil } }; mutating func flip() { self = other } }
func c(_ s: String) -> Int { var x = Side(s) ?? .l; x.flip(); return x.rawValue + (Side(rawValue: 1)?.rawValue ?? 0) }
struct Ver: Comparable { let p: (Int, Int); static func == (a: Ver, b: Ver) -> Bool { a.p == b.p }; static func < (a: Ver, b: Ver) -> Bool { a.p < b.p } }
func d(_ a: Ver, _ b: Ver) -> Bool { a <= b || a > b || [a, b].min()! == a }
