// Views, opaque types, an interpreter, an arena, a tokenizer, a scheduler.
protocol View { associatedtype Body: View; var body: Body { get } }
extension Never: View { var body: Never { self } }
struct Text: View { let s: String; init(_ s: String) { self.s = s }; var body: Never { fatalError() } }
struct Pair<A: View, B: View>: View { let a: A, b: B; var body: Never { fatalError() } }
struct Pad<C: View>: View { let c: C, n: Int; var body: some View { Pair(a: c, b: Text("\(n)")) } }
extension View { func pad(_ n: Int = 1) -> some View { Pad(c: self, n: n) }; func over<V: View>(_ v: V) -> some View { Pair(a: self, b: v) } }
struct Home: View { var name = "x"; var body: some View { Text(name).pad().over(Text("b").pad(2)) } }
struct Cond: View { let on: Bool; var body: some View { let t = Text(on ? "a" : "b"); return t.pad(3) } }
func depth<V: View>(_ v: V) -> Int { V.Body.self == Never.self ? 1 : 1 + depth(v.body) }
func t1() -> Int { depth(Home()) + depth(Cond(on: true).body) }
struct Nums { let n: Int; var evens: some Collection<Int> { (0..<n).lazy.filter { $0 % 2 == 0 } }; subscript(k: Int) -> some Sequence<String> { (0..<k).map { "\($0)" } } }
func t2() -> [String] { let x = Nums(n: 9); return x.evens.map { "\($0 + 1)" } + x[3].map { $0 + "!" } + Array(x[2]).reversed() }
func gen<T: Comparable>(_ a: [T]) -> some RandomAccessCollection<T> { a.sorted() }
func t3() -> Int { let g = gen([3, 1, 2]); return g[g.startIndex] + g.dropFirst().reduce(0, +) + (g.last ?? 0) + (gen(["a"]).first?.count ?? 0) }
struct Wrap: Collection { let a: [Int]; var startIndex: Int { 0 }; var endIndex: Int { a.count }; func index(after i: Int) -> Int { i + 1 }; subscript(i: Int) -> some Comparable { a[i] } }
func t4() -> Bool { let w = Wrap(a: [1, 2]); return w.max() == w[1] && w.sorted().first! < w[1] }
func same<T>(_ a: T, _ b: T) -> Bool { true }
func t5() -> Bool { same(gen([1]), gen([2])) && same(Home().body, Home(name: "y").body) }
protocol Fac { associatedtype Out; static func make() -> Out }
enum F1: Fac { static func make() -> some Hashable { 1 } }
enum F2<T: Fac>: Fac { static func make() -> [T.Out] { [T.make()] } }
func t6() -> Int { F1.make().hashValue + F2<F1>.make()[0].hashValue + Set(F2<F1>.make()).count }
final class Own { let it: any Fac.Type = F1.self; lazy var v: some Sequence<Int> = [1, 2].lazy.map { $0 }; func go() -> Int { v.reduce(0, +) } }
var glob: some Equatable = [1, 2]
func t7() -> Bool { glob == glob && t8(1) == t8(2) }
func t8(_ x: some Equatable & Hashable) -> some Hashable { [x] }
// A small interpreter, an allocator, a tokenizer and a scheduler: declarations that use each other.
enum Value: Equatable, CustomStringConvertible { case num(Double), str(String), bool(Bool), list([Value]), fn(Fn), null
  static func == (a: Value, b: Value) -> Bool { switch (a, b) { case let (.num(x), .num(y)): return x == y; case let (.str(x), .str(y)): return x == y; case let (.bool(x), .bool(y)): return x == y; case let (.list(x), .list(y)): return x == y; case let (.fn(x), .fn(y)): return x === y; case (.null, .null): return true; default: return false } }
  var description: String { switch self { case .num(let n): n == n.rounded() ? "\(Int(n))" : "?"; case .str(let s): s; case .bool(let b): b ? "true" : "false"; case .list(let l): "[" + l.map(\.description).joined(separator: ", ") + "]"; case .fn(let f): "fn \(f.name)/\(f.arity ?? -1)"; case .null: "null" } }
  var truthy: Bool { if case .bool(false) = self { return false }; if case .null = self { return false }; return true } }
extension Value: ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral, ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByNilLiteral, ExpressibleByArrayLiteral {
  init(floatLiteral v: Double) { self = .num(v) }; init(integerLiteral v: Int) { self = .num(Double(v)) }; init(stringLiteral v: String) { self = .str(v) }; init(booleanLiteral v: Bool) { self = .bool(v) }; init(nilLiteral: ()) { self = .null }; init(arrayLiteral v: Value...) { self = .list(v) } }
final class Fn { let name: String, arity: Int?; let body: (inout Env, [Value]) throws(Fault) -> Value
  init(_ name: String, _ arity: Int? = nil, _ body: @escaping (inout Env, [Value]) throws(Fault) -> Value) { (self.name, self.arity) = (name, arity); self.body = body } }
struct Fault: Error { enum Kind { case type(expected: String, Value), arity(Int, Int), unbound(String), user(Value) }; let kind: Kind; var depth = 0; init(_ k: Kind) { kind = k } }
struct Env { private(set) var frames: [[String: Value]] = [[:]]; var steps = 0
  subscript(name: String) -> Value? { get { for f in frames.reversed() { if let v = f[name] { return v } }; return nil } set { if let i = frames.lastIndex(where: { $0[name] != nil }) { frames[i][name] = newValue } else { frames[frames.count - 1][name] = newValue } } }
  mutating func scoped<T>(_ names: KeyValuePairs<String, Value> = [:], _ f: (inout Env) throws(Fault) -> T) throws(Fault) -> T { frames.append(Dictionary(uniqueKeysWithValues: names.map { ($0.key, $0.value) })); defer { frames.removeLast() }; return try f(&self) } }
indirect enum Node { case lit(Value), name(String), call(Node, [Node]), cond(Node, Node, Node?), bind(String, Node, in: Node), lambda([String], Node)
  static func op(_ o: String, _ a: Node...) -> Node { .call(.name(o), a) } }
extension Env { mutating func eval(_ n: Node) throws(Fault) -> Value { steps &+= 1
    switch n { case .lit(let v): return v
      case .name(let s): guard let v = self[s] else { throw Fault(.unbound(s)) }; return v
      case let .cond(c, a, b): if try eval(c).truthy { return try eval(a) } else if let b { return try eval(b) } else { return nil }
      case .bind(let s, let v, in: let body): let x = try eval(v); return try scoped([s: x]) { (e) throws(Fault) in try e.eval(body) }
      case .lambda(let ps, let body): let saved = frames; return .fn(Fn("λ", ps.count) { (env: inout Env, args) throws(Fault) -> Value in var inner = Env(); inner.frames = saved + [Dictionary(zip(ps, args), uniquingKeysWith: { $1 })]; defer { env.steps += inner.steps }; return try inner.eval(body) })
      case let .call(f, args): guard case .fn(let fn) = try eval(f) else { throw Fault(.type(expected: "fn", .null)) }; var vs: [Value] = []; vs.reserveCapacity(args.count); for a in args { vs.append(try eval(a)) }; if let n = fn.arity, n != vs.count { throw .init(.arity(n, vs.count)) }; do { return try fn.body(&self, vs) } catch { var e = error; e.depth += 1; throw e } } } }
let builtins: [Fn] = [Fn("+") { (_, a) throws(Fault) in var t = 0.0; for v in a { guard case .num(let n) = v else { throw Fault(.type(expected: "num", v)) }; t += n }; return .num(t) }, Fn("=", 2) { .bool($1[0] == $1[1]) }, Fn("len", 1) { _, a in if case .list(let l) = a[0] { .num(Double(l.count)) } else { nil } }, .init("fail") { (_, a) throws(Fault) in throw .init(.user(a.first ?? "?")) }]
func run5() -> String { var env = Env(); for f in builtins { env[f.name] = .fn(f) }; let program: Node = .bind("x", .lit(2), in: .cond(.op("=", .name("x"), .lit(2.0)), .op("+", .name("x"), .call(.lambda(["y"], .name("y")), [.lit(3)])), nil)); do { let v = try env.eval(program); return "\(v) in \(env.steps)" } catch { switch error.kind { case .type(expected: let t, let v): return "\(t) \(v)"; case .arity(let a, let b) where a > b: return "few"; case .arity: return "many"; case .unbound(let s), .user(.str(let s)): return s; case .user(let v): return v.description } } }
struct Arena { private var base: UnsafeMutableRawPointer, used = 0; let size: Int; init(size: Int) { base = .allocate(byteCount: size, alignment: 16); self.size = size }
  mutating func make<T>(_ v: T) -> UnsafeMutablePointer<T>? { let a = MemoryLayout<T>.alignment; let at = (used + a - 1) & ~(a - 1); guard at + MemoryLayout<T>.stride <= size else { return nil }; used = at + MemoryLayout<T>.stride; let p = (base + at).bindMemory(to: T.self, capacity: 1); p.initialize(to: v); return p }
  mutating func copy<C: Collection>(_ c: C) -> UnsafeBufferPointer<C.Element> where C.Element: BitwiseCopyable { let p = base.advanced(by: used).assumingMemoryBound(to: C.Element.self); for (i, x) in c.enumerated() { p[i] = x }; used += c.count * MemoryLayout<C.Element>.stride; return UnsafeBufferPointer(start: UnsafePointer(p), count: c.count) } }
func arena() -> Int32 { var a = Arena(size: 256); guard let p = a.make(Int32(7)), let q = a.make((1 as UInt8, 2.5)) else { return 0 }; p.pointee += 1; q.pointee.0 ^= 0xff; let b = a.copy([1, 2, 3] as [Int32]); return p.pointee + Int32(q.pointee.0) + b.reduce(0, &+) + (b.max() ?? .min) }
enum Tok: Equatable { case id(Substring), int(Int), sym(Character), end; static func ~= (p: Character, t: Tok) -> Bool { t == .sym(p) } }
struct Lexer: Sequence { let text: String; func makeIterator() -> some IteratorProtocol<Tok> { var rest = text[...]; var done = false; return AnyIterator<Tok> { while let c = rest.first, c == " " { rest.removeFirst() }; guard let c = rest.first else { defer { done = true }; return done ? nil : .end }; if c.isNumber { let n = rest.prefix { $0.isNumber }; rest = rest[n.endIndex...]; return .int(Int(n) ?? 0) }; if c.isLetter { let w = rest.prefix(while: \.isLetter); rest.removeFirst(w.count); return .id(w) }; rest = rest.dropFirst(); return .sym(c) } } }
func lex(_ s: String) -> Int { var n = 0; for t in Lexer(text: s) { switch t { case "(", ")": n += 1; case .int(let k) where k > 9: n += k; case .id("let"), .id("var"): n -= 1; case .end: break; case _: n &*= 2 } }; return n }
struct Heap<T> { private var a: [T] = []; let less: (T, T) -> Bool; init(by less: @escaping (T, T) -> Bool) { self.less = less }; var top: T? { a.first }
  mutating func push(_ x: T) { a.append(x); var i = a.count - 1; while case let p = (i - 1) / 2, i > 0, less(a[i], a[p]) { a.swapAt(i, p); i = p } }
  mutating func pop() -> T? { guard let first = a.first else { return nil }; let last = a.removeLast(); if !a.isEmpty { a[0] = last; var i = 0; while let c = [2 * i + 1, 2 * i + 2].filter({ $0 < a.count }).min(by: { less(a[$0], a[$1]) }), less(a[c], a[i]) { a.swapAt(c, i); i = c } }; return first } }
extension Heap where T: Comparable { init(_ s: some Sequence<T>) { self.init(by: <); for x in s { push(x) } }; static func sorted(_ s: [T]) -> [T] { var h = Heap(s), o: [T] = []; while let x = h.pop() { o.append(x) }; return o } }
final class Sched { typealias Job = (at: UInt64, run: (Sched) -> Void); private var q = Heap<Job> { $0.at < $1.at }; private(set) var now: UInt64 = 0; func after(_ d: UInt64, _ f: @escaping (Sched) -> Void) { q.push((now + d, f)) }; func every(_ d: UInt64, times n: Int, _ f: @escaping () -> Void) { guard n > 0 else { return }; after(d) { s in f(); s.every(d, times: n - 1, f) } }; func run(until t: UInt64 = .max) { while let j = q.top, j.at <= t { _ = q.pop(); now = j.at; j.run(self) } } }
func sched() -> [Int] { var log: [Int] = []; let s = Sched(); s.every(3, times: 2) { log.append(Int(s.now)) }; s.after(4) { [unowned s] in log += [Int($0.now), -Int(s.now)] }; s.run(); return log + Heap.sorted([3, 1, 2]) }
struct Sig<A: ~Copyable, B: ~Copyable> { let run: (borrowing A) -> B; static func >>> <C: ~Copyable>(f: Self, g: Sig<B, C>) -> Sig<A, C> { Sig<A, C> { g.run(f.run($0)) } } }
infix operator >>>: AdditionPrecedence
infix operator |>: MultiplicationPrecedence
func |> <A, B>(a: A, f: (A) throws -> B) rethrows -> B { try f(a) }
prefix operator ^
prefix func ^ <R, V>(k: KeyPath<R, V>) -> (R) -> V { { $0[keyPath: k] } }
func v1() -> Int { let s = Sig<Int, String> { "\($0)" } >>> Sig { $0.count }; return s.run(12) |> { $0 + 1 } }
struct Pt: Hashable, Comparable { var x = 0, y = 0; static func < (a: Pt, b: Pt) -> Bool { (a.x, a.y) < (b.x, b.y) } }
func v2(_ p: [Pt]) -> [Int] { p.map(^\.x) + p.sorted().map(\.y) + p.map(^\Pt.y).filter { $0 > 0 } + [p.min()?.x ?? -1] + p.sorted { $0.y > $1.y }.map { $0 |> ^\.x } }
enum Json { case null, bool(Bool), num(Double), str(String), arr([Json]), obj([(String, Json)])
  subscript(k: String) -> Json? { guard case .obj(let o) = self else { return nil }; return o.first { $0.0 == k }?.1 }
  subscript(i: Int) -> Json? { if case .arr(let a) = self, a.indices.contains(i) { a[i] } else { nil } }
  var text: String { switch self { case .null: "null"; case .bool(let b): String(b); case .num(let n) where n.truncatingRemainder(dividingBy: 1) == 0: String(Int(n)); case .num: "num"; case .str(let s): "\"" + s.flatMap { $0 == "\"" ? ["\\", $0] : [$0] } + "\""; case .arr(let a): "[" + a.map(\.text).joined(separator: ",") + "]"; case .obj(let o): "{" + o.map { "\"\($0)\":\($1.text)" }.joined(separator: ",") + "}" } } }
struct JP { var s: Substring; enum E: Error { case bad(at: Int, String) }; private let n: Int; init(_ t: String) { s = t[...]; n = t.count }
  private func fail<T>(_ m: String) throws(E) -> T { throw .bad(at: n - s.count, m) }
  mutating func eat(_ c: Character) -> Bool { s = s.drop(while: \.isWhitespace); guard s.first == c else { return false }; s.removeFirst(); return true }
  mutating func value() throws(E) -> Json { if eat("[") { var a: [Json] = []; while !eat("]") { a.append(try value()); if !eat(",") { guard eat("]") else { return try fail("]") }; break } }; return .arr(a) }
    if eat("{") { var o: [(String, Json)] = []; repeat { guard case .str(let k) = try value(), eat(":") else { return try fail("key") }; o.append((k, try value())) } while eat(","); return eat("}") ? .obj(o) : try fail("}") }
    if eat("\"") { let t = s.prefix { $0 != "\"" }; s = s[t.endIndex...].dropFirst(); return .str(.init(t)) }
    for (w, v) in [("true", Json.bool(true)), ("false", .bool(false)), ("null", .null)] where s.hasPrefix(w) { s.removeFirst(w.count); return v }
    let d = s.prefix { $0.isNumber || "+-.eE".contains($0) }; guard let x = Double(String(d)) else { return try fail("value") }; s.removeFirst(d.count); return .num(x) } }
func v3(_ s: String) -> String { var p = JP(s); do { let v = try p.value(); return v["a"]?[0]?.text ?? v.text } catch .bad(let at, let m) { return "\(at): \(m)" } catch { return "?" } }
protocol Mon { associatedtype T; static var zero: T { get }; static func add(_ a: T, _ b: T) -> T }
enum Sum<N: AdditiveArithmetic>: Mon { static var zero: N { .zero }; static func add(_ a: N, _ b: N) -> N { a + b } }
enum MaxM<N: FixedWidthInteger>: Mon { static var zero: N { .min }; static func add(_ a: N, _ b: N) -> N { max(a, b) } }
enum Both<A: Mon, B: Mon>: Mon { static var zero: (A.T, B.T) { (A.zero, B.zero) }; static func add(_ a: (A.T, B.T), _ b: (A.T, B.T)) -> (A.T, B.T) { (A.add(a.0, b.0), B.add(a.1, b.1)) } }
struct Seg<M: Mon> { private var t: [M.T], n: Int; init<C: Collection>(_ c: C, _: M.Type = M.self) where C.Element == M.T { n = c.count; t = Array(repeating: M.zero, count: n) + c; for i in stride(from: n - 1, to: 0, by: -1) { t[i] = M.add(t[2 * i], t[2 * i + 1]) } }
  subscript(r: Range<Int>) -> M.T { var (l, h) = (r.lowerBound + n, r.upperBound + n), (a, b) = (M.zero, M.zero); while l < h { if l & 1 == 1 { a = M.add(a, t[l]); l += 1 }; if h & 1 == 1 { h -= 1; b = M.add(t[h], b) }; l >>= 1; h >>= 1 }; return M.add(a, b) } }
func v4() -> Int { let s = Seg([1, 5, 2].map { ($0, UInt8($0)) }, Both<Sum<Int>, MaxM<UInt8>>.self); let (a, b) = s[0..<2]; return a + Int(b) + Seg<Sum<Double>>([1, 2.5])[0..<2].exponentWidth }
extension Double { var exponentWidth: Int { Int(self.rounded(.down)) } }
struct Bimap<L: Hashable, R: Hashable>: ExpressibleByDictionaryLiteral { private var l: [L: R] = [:], r: [R: L] = [:]; init(dictionaryLiteral e: (L, R)...) { for (a, b) in e { self[a] = b } }
  subscript(a: L) -> R? { get { l[a] } set { if let old = l[a] { r[old] = nil }; l[a] = newValue; if let newValue { r[newValue] = a } } }; subscript(key b: R) -> L? { r[b] }; var flipped: Bimap<R, L> { var o: Bimap<R, L> = [:]; for (a, b) in l { o[b] = a }; return o } }
func v5() -> Int { var m: Bimap = ["a": 1, "b": 2]; m["a"] = nil; m["c", default: 3] += 1; return (m[key: 2].map { $0.count } ?? 0) + (m.flipped[4]?.count ?? 0) }
extension Bimap { subscript(a: L, default d: @autoclosure () -> R) -> R { get { self[a] ?? d() } set { self[a] = newValue } } }
func v6(_ b: Span<UInt8>) -> UInt32 { var c: UInt32 = ~0; for i in b.indices { c ^= UInt32(b[i]); for _ in 0..<8 { c = c & 1 == 0 ? c >> 1 : c >> 1 ^ 0xedb8_8320 } }; return ~c }
func v7() -> UInt32 { let a: [UInt8] = [1, 2]; var i: InlineArray<4, UInt16> = .init(repeating: 7); i[1] &+= 1; var o = MutableSpanSum(); for k in i.indices { o.add(i[k]) }; return v6(a.span) &+ o.sum }
struct MutableSpanSum { private(set) var sum: UInt32 = 0; mutating func add(_ x: some FixedWidthInteger) { sum &+= UInt32(truncatingIfNeeded: x) } }
struct FD: ~Copyable { private var fd: Int32; init(_ n: Int32) { fd = n }; deinit { if fd >= 0 { closeIt(fd) } }; consuming func take() -> Int32 { let f = fd; discard self; return f }; borrowing func peek() -> Int32 { fd }; mutating func bump() { fd += 1 } }
nonisolated(unsafe) var closed: Int32 = 0
func closeIt(_ f: Int32) { closed += f }
enum Slot<T: ~Copyable>: ~Copyable { case empty, full(T)
  mutating func take() -> T? { switch consume self { case .full(let v): self = .empty; return v; case .empty: self = .empty; return nil } }
  mutating func put(_ v: consuming T) -> Bool { guard case .empty = self else { return false }; self = .full(v); return true }
  var isEmpty: Bool { switch self { case .empty: true; case .full: false } } }
extension Slot: Copyable where T: Copyable { }
func ev7_n1() -> Int32 { var s = Slot<FD>.empty; _ = s.put(FD(3)); guard var f = s.take() else { return -1 }; f.bump(); return f.peek() + f.take() }
struct OwnBox<T: ~Copyable>: ~Copyable { private let p: UnsafeMutablePointer<T>; init(_ v: consuming T) { p = .allocate(capacity: 1); p.initialize(to: v) }; deinit { p.deinitialize(count: 1); p.deallocate() }
  var value: T { _read { yield p.pointee } _modify { yield &p.pointee } }
  borrowing func with<R: ~Copyable, E: Error>(_ f: (borrowing T) throws(E) -> R) throws(E) -> R { try f(p.pointee) }
  mutating func change<R, E>(_ f: (inout T) throws(E) -> R) throws(E) -> R { try f(&p.pointee) } }
func ev7_n2() -> Int { var b = OwnBox([1, 2]); b.value.append(3); b.change { $0.append(4) }; let c = b.with { $0.count }; let d = OwnBox(FD(1)); return c + b.value[0] + Int(d.value.peek()) + Int(d.with { $0.peek() }) }
enum Bad: Error { case low(Int), high }
func ev7_n3<E: Error>(_ n: Int, _ f: (Int) throws(E) -> Int) throws(E) -> Int { n > 0 ? try f(n) : 0 }
func ev7_n4(_ n: Int) throws(Bad) -> Int { try ev7_n3(n) { x throws(Bad) in if x < 3 { throw .low(x) }; return x } + ev7_n3(n) { $0 * 2 } }
func ev7_n5() -> Int { do throws(Bad) { return try ev7_n4(2) } catch { switch error { case .low(let k) where k > 1: return k; case .low, .high: return -1 } } }
func ev7_n6(_ n: Int) -> Result<Int, Bad> { Result { () throws(Bad) in try ev7_n4(n) }.map { $0 + 1 }.flatMap { $0 > 9 ? .failure(.high) : .success($0) } }
func ev7_n7(_ r: Result<Int, Bad>) -> String { switch r { case .success(0...9): "small"; case .success(let n): "n\(n)"; case .failure(.low(let k)): "low\(k)"; case .failure(let e): "\(e == .high)" } }
extension Bad: Equatable { }
func ev7_n8(_ a: [UInt8]) -> Int { return a.withUnsafeBytes { $0.reduce(0) { $0 + Int($1) } } }
func ev7_n9() -> UInt32 { var a: [UInt32] = [1, 2, 3]; a.withUnsafeMutableBufferPointer { b in b[0] = 9; b.swapAt(0, 2); for i in b.indices where i % 2 == 0 { b[i] &*= 2 } }; return withUnsafeMutablePointer(to: &a[1]) { $0.pointee += 1; return $0.pointee } + a.reduce(0, &+) }
struct RawArena: ~Copyable { var cells: UnsafeMutableRawBufferPointer; var used = 0; init(_ n: Int) { cells = .allocate(byteCount: n, alignment: 16) }; deinit { cells.deallocate() }
  mutating func make<T: BitwiseCopyable>(_ v: T) -> UnsafeMutablePointer<T>? { let at = (used + MemoryLayout<T>.alignment - 1) & ~(MemoryLayout<T>.alignment - 1); guard at + MemoryLayout<T>.size <= cells.count, let base = cells.baseAddress else { return nil }; used = at + MemoryLayout<T>.size; let p = (base + at).bindMemory(to: T.self, capacity: 1); p.initialize(to: v); return p } }
func ev7_m1() -> Int { var a = RawArena(64); guard let p = a.make(7 as Int32), let q = a.make((1.5, UInt8(2))) else { return 0 }; p.pointee += Int32(q.pointee.1); return Int(p.pointee) + Int(q.pointee.0) + a.used }
struct Lst<T: ~Copyable>: ~Copyable { struct Node: ~Copyable { var v: T; var next: OwnBox<Node>? }; var head: OwnBox<Node>?; var n = 0
  mutating func push(_ v: consuming T) { let old = head.take(); head = OwnBox(Node(v: v, next: old)); n += 1 }
  borrowing func each(_ f: (borrowing T) -> Void) { if head != nil { head!.with { f($0.v) } } } }
func ev7_m2() -> Int { var l = Lst<FD>(); l.push(FD(1)); l.push(FD(2)); var t = 0; l.each { t += Int($0.peek()) }; return t + l.n }
