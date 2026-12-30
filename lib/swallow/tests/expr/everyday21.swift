protocol EventSink: AnyObject { func handle(_ e: Event); var priority: Int { get } }
extension EventSink { var priority: Int { 0 } }
struct Event { enum Kind: String { case key, mouse = "m", tick }; let kind: Kind; var at: UInt64 = 0; var payload: Payload? = nil
    struct Payload { var x = 0, y = 0; var mods: Set<Mod> = [] }; enum Mod: Hashable { case shift, ctrl(left: Bool) } }
final class Bus { private var sinks: [ObjectIdentifier: any EventSink] = [:]; private var queue: [Event] = []; static let shared = Bus(); private init() { }
    func add(_ s: some EventSink) { sinks[ObjectIdentifier(s)] = s }
    func remove(_ s: some EventSink) { sinks.removeValue(forKey: ObjectIdentifier(s)) }
    func post(_ k: Event.Kind, at t: UInt64 = .max, _ configure: ((inout Event.Payload) -> Void)? = nil) {
        var e = Event(kind: k, at: t); if let configure { var p = Event.Payload(); configure(&p); e.payload = p }; queue.append(e) }
    func drain(limit: Int? = nil) -> Int { var n = 0
        while !queue.isEmpty, n < limit ?? .max { let e = queue.removeFirst(); for s in sinks.values.sorted(by: { $0.priority > $1.priority }) { s.handle(e) }; n += 1 }
        return n } }
final class Logger: EventSink { var lines: [String] = []; let priority = 5
    func handle(_ e: Event) { lines.append("\(e.kind.rawValue)@\(e.at == .max ? "?" : String(e.at, radix: 16, uppercase: true))\(e.payload.map { " \($0.x),\($0.y)" } ?? "")") } }
struct Vec3: Hashable { var x, y, z: Float
    static let zero = Vec3(x: 0, y: 0, z: 0); static func + (a: Self, b: Self) -> Self { .init(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
    static func * (a: Self, k: Float) -> Self { Self(x: a.x * k, y: a.y * k, z: a.z * k) }; static func * (k: Float, a: Self) -> Self { a * k }
    static prefix func - (a: Self) -> Self { a * -1 }; static func += (a: inout Self, b: Self) { a = a + b }
    func dot(_ o: Self) -> Float { x * o.x + y * o.y + z * o.z }; var length: Float { dot(self).squareRoot() }
    var normalized: Vec3? { let l = length; return l > .ulpOfOne ? self * (1 / l) : nil }
    subscript(_ k: WritableKeyPath<Vec3, Float>) -> Float { get { self[keyPath: k] } set { self[keyPath: k] = newValue } } }
struct Grid<Cell> { let w, h: Int; private(set) var cells: [Cell]
    init(_ w: Int, _ h: Int, fill: (_ x: Int, _ y: Int) -> Cell) { (self.w, self.h) = (w, h); cells = (0..<h).flatMap { y in (0..<w).map { x in fill(x, y) } } }
    subscript(x: Int, y: Int) -> Cell { _read { yield cells[y * w + x] } _modify { yield &cells[y * w + x] } }
    subscript(row y: Int) -> ArraySlice<Cell> { cells[y * w ..< (y + 1) * w] }
    func neighbours(_ x: Int, _ y: Int) -> [(Int, Int)] { [(-1, 0), (1, 0), (0, -1), (0, 1)].compactMap { (dx, dy) in let (nx, ny) = (x + dx, y + dy); return (0..<w).contains(nx) && 0..<h ~= ny ? (nx, ny) : nil } }
    func map<T>(_ f: (Cell) throws -> T) rethrows -> Grid<T> { let new = try cells.map(f); return Grid<T>(w, h) { new[$1 * w + $0] } } }
func flood(_ g: borrowing Grid<Bool>, from s: (Int, Int)) -> Int { var seen = Set<Int>(), todo = [s]
    while let (x, y) = todo.popLast() { guard g[x, y], seen.insert(y * g.w + x).inserted else { continue }; todo += g.neighbours(x, y) }; return seen.count }
func bench(_ n: Int) -> (ok: Bool, text: String) {
    let log = Logger(); Bus.shared.add(log); defer { Bus.shared.remove(log) }
    Bus.shared.post(.key) { $0.x = 3; $0.mods = [.shift, .ctrl(left: true)] }; Bus.shared.post(.tick, at: 255); Bus.shared.post(.mouse, at: 1) { p in p = .init(x: 1, y: 2); p.mods.formUnion([.shift]) }
    let done = Bus.shared.drain(limit: n); var v = Vec3.zero; for i in 1...3 { v += Float(i) * Vec3(x: 1, y: 0, z: 0) }; v[\.y] += 2; v[\.z] = -v[\.x]
    var g = Grid(4, 3) { x, y in (x + y).isMultiple(of: 2) || y == 1 }; g[0, 0].toggle(); let counts = g.map { $0 ? 1 : 0 }; let rows = (0..<counts.h).map { counts[row: $0].reduce(0, +) }
    let key: KeyPath<Vec3, Float> = \.length; let len = v[keyPath: key], u = v.normalized?.length ?? 0
    let best = rows.indices.max { rows[$0] < rows[$1] }.map { "row \($0)" }
    return (done == 3 && abs(u - 1) < 1e-3, [log.lines.joined(separator: ";"), best ?? "-", "\(flood(g, from: (1, 1)))", len > 1 ? "long" : "short"].joined(separator: "|")) }
@inline(__always) func rotl(_ x: UInt32, _ n: UInt32) -> UInt32 { (x << n) | (x >> (32 - n)) }
struct ChaCha { private var state: (UInt32, UInt32, UInt32, UInt32) = (0x61707865, 0x3320646e, 0x79622d32, 0x6b206574); var rounds = 20
    static func quarter(_ a: inout UInt32, _ b: inout UInt32, _ c: inout UInt32, _ d: inout UInt32) { a &+= b; d = rotl(d ^ a, 16); c &+= d; b = rotl(b ^ c, 12); a &+= b; d = rotl(d ^ a, 8); c &+= d; b = rotl(b ^ c, 7) }
    mutating func mix() { for _ in 0..<rounds / 2 { Self.quarter(&state.0, &state.1, &state.2, &state.3) } }
    var word: UInt32 { state.0 ^ state.3 } }
enum JSON { case null, bool(Bool), number(Double), string(String), array([JSON]), object([(key: String, value: JSON)])
    subscript(_ k: String) -> JSON? { guard case .object(let fields) = self else { return nil }; return fields.first { $0.key == k }?.value }
    subscript(_ i: Int) -> JSON? { if case let .array(a) = self, a.indices ~= i { a[i] } else { nil } }
    var text: String { switch self { case .null: "null"; case .bool(let b): b ? "true" : "false"; case .number(let n) where n == n.rounded(): "\(Int(n))"; case .number(let n): "\(n)"; case .string(let s): "\"\(s)\""
        case .array(let a): "[" + a.map(\.text).joined(separator: ",") + "]"; case .object(let o): "{" + o.map { "\"\($0.key)\":\($0.value.text)" }.joined(separator: ",") + "}" } } }
extension JSON: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral, ExpressibleByBooleanLiteral, ExpressibleByNilLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    init(stringLiteral s: String) { self = .string(s) }; init(integerLiteral n: Int) { self = .number(Double(n)) }; init(floatLiteral d: Double) { self = .number(d) }; init(booleanLiteral b: Bool) { self = .bool(b) }; init(nilLiteral: ()) { self = .null }
    init(arrayLiteral a: JSON...) { self = .array(a) }; init(dictionaryLiteral d: (String, JSON)...) { self = .object(d.map { (key: $0.0, value: $0.1) }) } }
struct Parser { enum Problem: Error { case unexpected(UInt8, at: Int), eof, depth }
    private let s: [UInt8]; private var i = 0; private var depth = 0; init(_ t: String) { s = Array(t.utf8) }
    private mutating func skip() { while i < s.count, [0x20, 0x0a, 0x0d, 0x09].contains(s[i]) { i += 1 } }
    private mutating func expect(_ w: String, _ v: JSON) throws(Problem) -> JSON { for c in w.utf8 { guard i < s.count else { throw .eof }; guard s[i] == c else { throw .unexpected(s[i], at: i) }; i += 1 }; return v }
    mutating func value() throws(Problem) -> JSON { skip(); guard i < s.count else { throw .eof }
        depth += 1; defer { depth -= 1 }; if depth > 64 { throw .depth }
        switch s[i] { case UInt8(ascii: "n"): return try expect("null", nil); case UInt8(ascii: "t"): return try expect("true", true); case UInt8(ascii: "f"): return try expect("false", false)
        case 0x22: i += 1; let from = i; while i < s.count, s[i] != 0x22 { i += s[i] == 0x5c ? 2 : 1 }; guard i < s.count else { throw .eof }; defer { i += 1 }; return .string(String(decoding: s[from..<i], as: UTF8.self))
        case 0x5b: i += 1; var out: [JSON] = []; while true { skip(); guard i < s.count else { throw .eof }; if s[i] == 0x5d { i += 1; return .array(out) }; if s[i] == 0x2c, !out.isEmpty { i += 1 }; out.append(try value()) }
        case 0x2d, 0x30...0x39: let neg = s[i] == 0x2d; if neg { i += 1 }; var n = 0.0, scale = 0.1, seenDot = false
            loop: while i < s.count { switch (s[i], seenDot) { case (0x30...0x39, false): n = n * 10 + Double(s[i] - 0x30); case (0x30...0x39, true): n += Double(s[i] - 0x30) * scale; scale /= 10; case (0x2e, false): seenDot = true; default: break loop }; i += 1 }
            return .number(neg ? -n : n)
        case let c: throw .unexpected(c, at: i) } } }
struct Bits: Sequence, IteratorProtocol { var rest: UInt64; mutating func next() -> Int? { guard rest != 0 else { return nil }; defer { rest &= rest - 1 }; return rest.trailingZeroBitCount } }
func fib() -> some Sequence<Int> { sequence(state: (0, 1)) { s in defer { s = (s.1, s.0 &+ s.1) }; return s.0 } }
func primes(below n: Int) -> [Int] { guard n > 2 else { return [] }; var sieve = [Bool](repeating: true, count: n); sieve.replaceSubrange(0..<2, with: [false, false])
    for i in 2..<n where sieve[i] && i * i < n { for j in stride(from: i * i, to: n, by: i) { sieve[j] = false } }; return sieve.indices.filter { sieve[$0] } }
func memo<A: Hashable, R>(_ f: @escaping ((A) -> R, A) -> R) -> (A) -> R { var cache: [A: R] = [:]; func go(_ a: A) -> R { if let r = cache[a] { return r }; let r = f(go, a); cache[a] = r; return r }; return go }
func all() -> [String] {
    var c = ChaCha(); c.rounds = 8; c.mix(); let j: JSON = ["a": [1, 2.5, nil, true], "b": ["c": "d"]]; var p = Parser("[1, -2.5, \"x\", [true]]")
    let parsed: String; do { parsed = try p.value().text } catch .unexpected(let c, at: let i) { parsed = "\(c)@\(i)" } catch { parsed = "other" }
    let f = memo { (rec: (Int) -> Int, n: Int) -> Int in n < 2 ? n : rec(n - 1) + rec(n - 2) }
    let evens = fib().prefix(12).filter { $0 % 2 == 0 }; let (q, r) = 17.quotientAndRemainder(dividingBy: 5); let (hi, lo) = UInt8(200).multipliedFullWidth(by: 3)
    let bs = Bits(rest: 0b1011).map { $0 }; let s = "héllo"; let i = s.index(s.startIndex, offsetBy: 1); let t = s[..<i] + String(s[i...].reversed()); let up = s.unicodeScalars.map { $0.value }.max() ?? 0
    return [String(c.word, radix: 16), j.text, j["b"]?["c"]?.text ?? "?", j["a"]?[1]?.text ?? "?", parsed, "\(f(30))", "\(evens)", "\(q) \(r) \(hi) \(lo) \(bs) \(t) \(up)", "\(primes(below: 30).suffix(3))"] }
