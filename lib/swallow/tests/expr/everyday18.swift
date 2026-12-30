indirect enum Expr: ExpressibleByIntegerLiteral, ExpressibleByStringLiteral {
    case lit(Int), name(String), bin(Expr, Op, Expr), call(String, [Expr]), cond(if: Expr, then: Expr, else: Expr?)
    enum Op: String, CaseIterable { case add = "+", sub = "-", mul = "*", less = "<"; var isLogic: Bool { self == .less } }
    init(integerLiteral v: Int) { self = .lit(v) }
    init(stringLiteral v: String) { self = .name(v) }
    static func + (a: Expr, b: Expr) -> Expr { .bin(a, .add, b) }
    static func * (a: Expr, b: Expr) -> Expr { .bin(a, .mul, b) }
    static func < (a: Expr, b: Expr) -> Expr { .bin(a, .less, b) }
    func fold<R, E: Error>(_ env: [String: R], lit: (Int) throws(E) -> R, bin: (R, Op, R) throws(E) -> R, missing: (String) throws(E) -> R) throws(E) -> R {
        switch self {
        case .lit(let v): return try lit(v)
        case .name(let n): if let v = env[n] { return v }; return try missing(n)
        case let .bin(a, op, b):
            let x = try a.fold(env, lit: lit, bin: bin, missing: missing)
            return try bin(x, op, b.fold(env, lit: lit, bin: bin, missing: missing))
        case .call(let f, let args) where args.isEmpty: return try missing(f)
        case .call(_, let args): return try args[args.count - 1].fold(env, lit: lit, bin: bin, missing: missing)
        case .cond(let c, let t, let e?): _ = try c.fold(env, lit: lit, bin: bin, missing: missing); _ = t; return try e.fold(env, lit: lit, bin: bin, missing: missing)
        case .cond(_, then: let t, else: nil): return try t.fold(env, lit: lit, bin: bin, missing: missing)
        }
    }
    var size: Int { switch self { case .lit, .name: 1; case .bin(let a, _, let b): a.size + 1 + b.size; case .call(_, let a): a.reduce(1) { $0 + $1.size }; case .cond(let a, let b, let c): 1 + [a, b, c].compactMap(\.self).map(\.size).reduce(0, +) } }
}
struct Ring<T>: RandomAccessCollection, MutableCollection, ExpressibleByArrayLiteral, CustomStringConvertible where T: Equatable {
    private var slots: [T?], head = 0
    private(set) var count = 0
    var startIndex: Int { 0 }
    var endIndex: Int { count }
    init(capacity n: Int) { slots = .init(repeating: nil, count: Swift.max(n, 1)) }
    init(arrayLiteral xs: T...) { self.init(capacity: xs.count); for x in xs { push(x) } }
    subscript(i: Int) -> T {
        get { precondition(indices.contains(i)); return slots[(head + i) % slots.count]! }
        set { slots[(head + i) % slots.count] = newValue }
    }
    @discardableResult mutating func push(_ x: T) -> T? {
        guard count == slots.count else { slots[(head + count) % slots.count] = x; count += 1; return nil }
        defer { slots[head] = x; head = (head + 1) % slots.count }
        return slots[head]
    }
    var description: String { "[" + map { _ in "x" }.joined(separator: ",") + "]" }
}
protocol Shape: AnyObject { associatedtype Unit: BinaryFloatingPoint; var area: Unit { get }; func scaled(by f: Unit) -> Self }
class Base { let id: Int; private static var last = 0; required init() { Base.last += 1; id = Base.last }; func name() -> String { "base \(id)" }; class var kind: String { "base" } }
final class Square: Base, Shape {
    var side: Double = 1 { willSet { if newValue < 0 { log.append(side) } } didSet { if side < 0 { side = oldValue } } }
    lazy var log: [Double] = []
    convenience init(side: Double) { self.init(); self.side = side }
    var area: Double { side * side }
    func scaled(by f: Double) -> Square { Square(side: side * f) }
    override func name() -> String { super.name().replacing("base", with: "square") }
    override class var kind: String { super.kind + "/square" }
}
extension String { func replacing(_ a: String, with b: String) -> String { hasPrefix(a) ? b + dropFirst(a.count) : self } }
func largest<S: Shape>(_ xs: [S]) -> S? where S.Unit: Comparable { xs.max { $0.area < $1.area } }
func total(_ xs: some Collection<some Shape>) -> Int { xs.count }
struct Owned: ~Copyable {
    let p: UnsafeMutableBufferPointer<UInt16>
    init(_ n: Int) { p = .allocate(capacity: n); p.initialize(repeating: 0xFF) }
    borrowing func sum() -> UInt32 { p.reduce(0) { $0 &+ UInt32($1) } }
    consuming func take() -> UnsafeMutableBufferPointer<UInt16> { let q = p; discard self; return q }
    deinit { p.deallocate() }
}
extension Owned { mutating func with<R>(_ i: Int, _ f: (inout UInt16) throws -> R) rethrows -> R { try f(&p[i]) } }
struct Flags: OptionSet { let rawValue: UInt8; static let a = Flags(rawValue: 1 << 0), b = Self(rawValue: 1 << 1); static let all: Flags = [.a, .b] }
enum Oops: Error { case missing(String), other }
func run() throws {
    let e: Expr = 1 + "x" * 2 + .call("f", ["y", 3]), cond = Expr.cond(if: "x" < 3, then: e, else: nil)
    let v = try cond.fold(["x": 4, "y": 5], lit: { (n) throws(Oops) in n }, bin: { (a, op, b) throws(Oops) in switch op { case .add: a + b; case .sub: a - b; case .mul: a * b; case .less: a < b ? 1 : 0 } }, missing: { n throws(Oops) in throw .missing(n) })
    let depth = e.fold([:], lit: { _ in 1 }, bin: { max($0, $2) + 1 }, missing: { _ in 0 })
    var ring: Ring = [1, 2, 3]
    if let old = ring.push(v), old == depth { ring[0] -= old }
    ring.swapAt(0, 2); ring.sort(by: >); ring[1...].reverse()
    let (evens, odds) = ring.reduce(into: ([Int](), [Int]())) { r, x in if x.isMultiple(of: 2) { r.0.append(x) } else { r.1.append(x) } }
    print("\(ring) \(evens.count) \(odds.count) \(Expr.Op.allCases.filter(\.isLogic).map(\.rawValue)[0])")
    let squares = (1...3).map { Square(side: Double($0)) }
    let big = largest(squares).map { $0.scaled(by: 0.5) }
    print(big?.name() ?? type(of: squares[0]).kind); _ = total(squares)
    (squares.first as Base?).flatMap { $0 as? Square }?.side = -1
    var o = Owned(4)
    let was = o.with(2) { w -> UInt16 in defer { w ^= 0xF0 }; return w }
    let left = o.sum(); let q = o.take(); defer { q.deallocate() }
    let bytes = q.withMemoryRebound(to: Int16.self) { $0.map { UInt8(truncatingIfNeeded: $0) } }
    print("\(was) \(left) \(bytes.last.map { String($0, radix: 2) } ?? "")")
    var f: Flags = .all.subtracting(.a); f.formSymmetricDifference([.a, .b]); f.insert(.b)
    let bits: [(String, Flags)] = [("a", .a), ("b", .b)]
    print(bits.filter { f.contains($0.1) }.map(\.0).joined(separator: "|"))
    let packed = withUnsafeBytes(of: UInt32(0x01020304).bigEndian) { $0.enumerated().map { Int($1) << ($0 * 8) }.reduce(0, |) }
    let table: [Character: (Int, Int) -> Int] = ["+": (+), "-": (-), "m": max, "%": { $1 == 0 ? 0 : $0 % $1 }]
    print("\(packed) \(table["%"]?(7, 4) ?? 0) \(["b", "a"].sorted().first!) \(Unicode.Scalar(65).properties.numericType == nil)")
}
