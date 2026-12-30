// A calculator by precedence, fractions.
enum Tok { case n(Int), op(Character), l, r }
struct Calc { private var s: Substring; private var peeked: Tok??; init(_ t: String) { s = t[...] }
 private mutating func lex() -> Tok? { while let c = s.first, c == " " { s.removeFirst() }; guard let c = s.first else { return nil }; if let d = c.wholeNumberValue { var v = d; s = s.dropFirst(); while let e = s.first?.wholeNumberValue { v = v * 10 + e; s = s.dropFirst() }; return .n(v) }; defer { s = s.dropFirst() }; switch c { case "(": return .l; case ")": return .r; default: return .op(c) } }
 private mutating func peek() -> Tok? { if let p = peeked { return p }; let t = lex(); peeked = .some(t); return t }
 private mutating func next() -> Tok? { defer { peeked = nil }; return peek() }
 mutating func expr(_ min: Int = 0) -> Int? { guard var l = atom() else { return nil }; while case .op(let c)? = peek(), let p = Self.prec[c], p >= min { _ = next(); guard let r = expr(p + 1) else { return nil }; switch c { case "+": l += r; case "-": l -= r; case "*": l *= r; case "/" where r != 0: l /= r; default: return nil } }; return l }
 private mutating func atom() -> Int? { switch next() { case .n(let v)?: return v; case .op("-")?: return atom().map(-); case .l?: guard let v = expr(), case .r? = next() else { return nil }; return v; default: return nil } }
 private static let prec: [Character: Int] = ["+": 1, "-": 1, "*": 2, "/": 2] }
func a(_ s: String) -> Int { var c = Calc(s); return c.expr() ?? .min }
@inline(never) func gcd<T: BinaryInteger>(_ a: T, _ b: T) -> T { b == 0 ? a : gcd(b, a % b) }
struct Fr: Comparable, Hashable, CustomStringConvertible { let n: Int, d: Int; init(_ n: Int, _ d: Int = 1) { let g = gcd(abs(n), abs(d)), s = d < 0 ? -1 : 1; (self.n, self.d) = (s * n / g, s * d / g) }; static func < (a: Fr, b: Fr) -> Bool { a.n * b.d < b.n * a.d }; static func + (a: Fr, b: Fr) -> Fr { Fr(a.n * b.d + b.n * a.d, a.d * b.d) }; var description: String { d == 1 ? "\(n)" : "\(n)/\(d)" } }
func b() -> String { let l = (1...4).map { Fr(1, $0) }; let m = l.min()!, s = l.reduce(Fr(0), +); return "\(m) \(s) \(Set(l).count) \(l.sorted(by: >).first!)" }
