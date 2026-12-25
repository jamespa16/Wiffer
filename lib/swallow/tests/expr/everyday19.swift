struct Matrix<let R: Int, let C: Int>: ~Copyable {
    var cells: InlineArray<R, InlineArray<C, Double>>
    init(repeating v: Double) { cells = .init(repeating: .init(repeating: v)) }
    subscript(r: Int, c: Int) -> Double { get { cells[r][c] } set { cells[r][c] = newValue } }
    borrowing func sum() -> Double { var s = 0.0; for r in 0..<R { for c in 0..<C { s += cells[r][c] } }; return s }
    consuming func scaled(by k: Double) -> Self { var m = self; for r in cells.indices { for c in m.cells[r].indices { m[r, c] *= k } }; return m }
}
struct Permissions: OptionSet { let rawValue: UInt8
    static let read = Permissions(rawValue: 1 << 0), write = Self(rawValue: 1 << 1)
    static let all: Permissions = [.read, .write] }
indirect enum Expr { case num(Double), neg(Expr), bin(Expr, Character, Expr), call(name: String, args: [Expr]) }
extension Expr {
    func eval(_ env: [String: ([Double]) -> Double] = [:]) throws(EvalError) -> Double {
        switch self {
        case .num(let d): return d
        case .neg(let e): return try -e.eval(env)
        case let .bin(l, op, r):
            let (a, b) = (try l.eval(env), try r.eval(env))
            switch op { case "+": return a + b; case "-": return a - b; case "*": return a * b
            case "/" where b == 0: throw .divisionByZero
            case "/": return a / b
            default: throw .badOperator(op) }
        case .call(name: let n, args: let args):
            guard let f = env[n] else { throw EvalError.unknown(n) }
            var values: [Double] = []
            for a in args { values.append(try a.eval(env)) }
            return f(values)
        }
    }
}
enum EvalError: Error, Equatable { case divisionByZero, badOperator(Character), unknown(String) }
final class LRU<Key: Hashable, Value> {
    private final class Node { let key: Key; var value: Value; var next: Node?; unowned(unsafe) var prev: Node?; init(_ k: Key, _ v: Value) { key = k; value = v } }
    private var map: [Key: Node] = [:], head: Node?, tail: Node?
    let capacity: Int
    private(set) var hits = 0 { didSet { if hits > 1000 { hits = 0 } } }
    init(capacity: Int) { precondition(capacity > 0, "capacity"); self.capacity = capacity }
    subscript(key: Key) -> Value? {
        get { guard let n = map[key] else { return nil }; hits += 1; move(n); return n.value }
        set {
            if let newValue { if let n = map[key] { n.value = newValue; move(n) } else { insert(Node(key, newValue)) } }
            else if let n = map.removeValue(forKey: key) { unlink(n) }
        }
    }
    private func insert(_ n: Node) { if map.count == capacity, let t = tail { map[t.key] = nil; unlink(t) }; map[n.key] = n; link(n) }
    private func move(_ n: Node) { guard head !== n else { return }; unlink(n); link(n) }
    private func unlink(_ n: Node) { n.prev?.next = n.next; n.next?.prev = n.prev; if head === n { head = n.next }; if tail === n { tail = n.prev }; (n.prev, n.next) = (nil, nil) }
    private func link(_ n: Node) { n.next = head; head?.prev = n; head = n; tail = tail ?? n }
}
extension Sequence where Element: AdditiveArithmetic { func total() -> Element { reduce(.zero, +) } }
extension Collection { func chunked(into n: Int) -> [SubSequence] { stride(from: 0, to: count, by: n).map { let a = index(startIndex, offsetBy: $0); return self[a..<(index(a, offsetBy: n, limitedBy: endIndex) ?? endIndex)] } } }
func words(_ s: String) -> [String: Int] {
    s.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init).reduce(into: [:]) { $0[$1, default: 0] += 1 }
}
func top(_ s: String, _ n: Int = 3) -> [(word: String, count: Int)] {
    words(s).sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(n).map { (word: $0.key, count: $0.value) }
}
func run() -> String {
    let e = Expr.bin(.num(2), "*", .call(name: "max", args: [.num(1), .neg(.num(-4))]))
    let v = try? e.eval(["max": { $0.max() ?? 0 }])
    let r = Result { () throws(EvalError) -> Double in try e.eval() }
    let msg = switch r { case .success(let d) where d > 0: "ok \(d)"; case .success: "neg"; case .failure(.unknown(let n)): "no \(n)"; case .failure(let e): e == .divisionByZero ? "div" : "op" }
    let c = LRU<String, Int>(capacity: 2); c["a"] = 1; c["b"] = 2; c["a"]? += 5; c["c"] = c["a"].map { $0 * 2 }
    let p: Permissions = [.read]; let ok = p.union(.write).isSuperset(of: .all) && !p.contains(.write)
    let t = top("a b a c b a").map { "\($0.word)=\($0.count)" }.joined(separator: ",")
    let ch = Array(1...7).chunked(into: 3).map { $0.total() }
    return "\(v ?? -1) \(msg) \(c["c"] ?? 0) \(ok) \(t) \(ch)"
}
struct Handle: ~Copyable { let fd: Int32; init?(_ fd: Int32) { guard fd >= 0 else { return nil }; self.fd = fd }
    deinit { closeIt(fd) }
    consuming func release() -> Int32 { let f = fd; discard self; return f }
    borrowing func with<R, E: Error>(_ body: (borrowing Handle) throws(E) -> R) throws(E) -> R { try body(self) } }
func closeIt(_ fd: Int32) { }
enum Slot<T: ~Copyable>: ~Copyable { case empty, full(T)
    mutating func take() -> T? { switch consume self { case .empty: self = .empty; return nil; case .full(let t): self = .empty; return t } }
    mutating func put(_ t: consuming T) { self = .full(t) } }
extension Slot: Copyable where T: Copyable {}
struct Ring<T> { private var buf: UnsafeMutableBufferPointer<T>; private var head = 0, count = 0
    init(_ n: Int) { buf = .allocate(capacity: n) }
    func free() { buf.baseAddress.map { ($0 + 0).deallocate() } }
    mutating func push(_ x: T) -> Bool { guard count < buf.count else { return false }; buf.initializeElement(at: (head &+ count) % buf.count, to: x); count += 1; return true }
    mutating func pop() -> T? { if count == 0 { return nil }; defer { head = (head + 1) % buf.count; count -= 1 }; return buf.moveElement(from: head) } }
func checksum(_ p: UnsafeRawBufferPointer) -> UInt16 {
    var sum: UInt32 = 0
    for i in stride(from: 0, to: p.count & ~1, by: 2) { sum &+= UInt32(p.loadUnaligned(fromByteOffset: i, as: UInt16.self).bigEndian) }
    if p.count % 2 == 1 { sum &+= UInt32(p[p.count - 1]) << 8 }
    while sum >> 16 != 0 { sum = (sum & 0xffff) + (sum >> 16) }
    return ~UInt16(truncatingIfNeeded: sum) }
func parts(_ s: Span<UInt8>) -> (UInt8, Int) { var m: UInt8 = 0; for i in s.indices { m = max(m, s[i]) }; return (m, s.count) }
class Animal { var name: String; class var kind: String { "animal" }; required init(name: String) { self.name = name }; func speak() -> String { "..." }
    final lazy var tag: String = { [unowned self] in "\(Self.kind):\(name)" }() }
class Dog: Animal { override class var kind: String { "dog" }; override func speak() -> String { super.speak() + "wuf" }
    convenience init() { self.init(name: "rex") }
    override var name: String { willSet { count += newValue.utf8.count } didSet { if oldValue != name { count += 1 } } }
    private var count = 0; required init(name: String) { super.init(name: name) } }
protocol Visitor { associatedtype Out; func visit(_ n: Tree) -> Out }
final class Tree { var left, right: Tree?; let v: Int; init(_ v: Int, _ l: Tree? = nil, _ r: Tree? = nil) { self.v = v; left = l; right = r }
    func accept<V: Visitor>(_ v: V) -> V.Out { v.visit(self) }
    var depth: Int { 1 + max(left?.depth ?? 0, right?.depth ?? 0) } }
struct Sum: Visitor { func visit(_ n: Tree) -> Int { n.v + (n.left?.accept(self) ?? 0) + (n.right.map { $0.accept(self) } ?? 0) } }
struct Flatten: Visitor { typealias Out = [Int]; func visit(_ n: Tree) -> [Int] { (n.left.map(visit) ?? []) + [n.v] + (n.right.map(visit) ?? []) } }
@frozen enum Reg: UInt8, CaseIterable { case a = 1, b, c = 0x10, d
    static subscript(_ i: Int) -> Reg? { allCases.indices.contains(i) ? allCases[i] : nil }
    var next: Reg { Self(rawValue: rawValue &+ 1) ?? .a } }
func bits<T: FixedWidthInteger & UnsignedInteger>(_ x: T) -> String { let s = String(x, radix: 2); return String(repeating: "0", count: T.bitWidth - s.count) + s }
func swapAll<T>(_ a: inout [T], by f: (inout T, inout T) -> Void) { guard a.count > 1 else { return }; for i in a.indices.dropLast() { a.withUnsafeMutableBufferPointer { p in f(&p[i], &p[i + 1]) } } }
var counter: (n: Int, last: String?) = (0, nil)
func go(_ xs: [Int?], _ d: [String: [Int]]) -> Int {
    outer: for case let x? in xs where x > 0 { for (k, v) in d { if v.contains(x) { counter = (counter.n + 1, k); continue outer }; if x > 100 { break outer } } }
    let dogs: [Animal] = [Dog(), Animal(name: "x")]; let s = dogs.compactMap { ($0 as? Dog)?.speak() }.first ?? dogs[0].tag
    let t = Tree(1, Tree(2), Tree(3, nil, Tree(4))); let f = t.accept(Flatten()), n = t.accept(Sum())
    var ys = f; swapAll(&ys) { a, b in (a, b) = (b, a) }
    let sum = withUnsafeBytes(of: 0x0102_0304 as UInt32) { checksum($0) }
    let h = Handle(3); let fd = switch consume h { case .some(let h): h.release(); case nil: Int32(-1) }
    let r = Reg[1]?.next.rawValue ?? 0, name = type(of: dogs[0]).kind
    let w: some Collection<Int> = ys.lazy.map { $0 + 1 }
    return s.count + n + ys[0] + Int(sum) + Int(fd) + Int(r) + name.count + w.reduce(0) { $0 ^ $1 } + bits(5 as UInt8).count + t.depth }
