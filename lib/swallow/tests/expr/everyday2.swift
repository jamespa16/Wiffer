// Small programs as people write them: containers, parsers, stores, visitors, handles.
protocol Shape { associatedtype Unit: Numeric & Comparable; var area: Unit { get }; init(side: Unit) }
extension Shape { static func largest(_ all: [Self]) -> Self? { all.max { $0.area < $1.area } } }
struct Sq: Shape { var side: Int; var area: Int { side * side } }
struct SqD<U: Numeric & Comparable>: Shape { var side: U; var area: U { side * side }; init(side: U) { self.side = side } }
func total<S: Sequence>(_ s: S) -> S.Element.Unit where S.Element: Shape { s.reduce(0) { $0 + $1.area } }
func t1() -> Int { total([Sq(side: 1), Sq(side: 2)]) + (Sq.largest([.init(side: 3)])?.area ?? 0) }
enum Tree<T> { indirect case node(Tree, T, Tree); case leaf
  func map<U, E: Error>(_ f: (T) throws(E) -> U) throws(E) -> Tree<U> { switch self { case .leaf: return .leaf; case let .node(l, v, r): return .node(try l.map(f), try f(v), try r.map(f)) } }
  var depth: Int { if case let .node(l, _, r) = self { 1 + Swift.max(l.depth, r.depth) } else { 0 } }
}
extension Tree: Sequence { func makeIterator() -> AnyIterator<T> { var all: [T] = []; func go(_ t: Tree) { guard case let .node(l, v, r) = t else { return }; go(l); all.append(v); go(r) }; go(self); var i = all.makeIterator(); return AnyIterator { i.next() } } }
extension Tree where T: Comparable { mutating func insert(_ v: T) { switch self { case .leaf: self = .node(.leaf, v, .leaf); case .node(var l, let x, var r): if v < x { l.insert(v) } else { r.insert(v) }; self = .node(l, x, r) } } }
func t2() -> [String] { var t = Tree<Int>.leaf; for i in [3, 1, 2] { t.insert(i) }; return t.map { "\($0)" }.filter { $0 != "2" } }
struct Matrix { var rows: Int, cols: Int, data: [Double]
  init(_ r: Int, _ c: Int, fill: Double = 0) { (rows, cols) = (r, c); data = .init(repeating: fill, count: r * c) }
  subscript(r: Int, c: Int) -> Double { get { data[r * cols + c] } set { data[r * cols + c] = newValue } }
  static func * (a: Matrix, b: Matrix) -> Matrix { var o = Matrix(a.rows, b.cols); for i in 0..<a.rows { for j in 0..<b.cols { o[i, j] = (0..<a.cols).reduce(0) { $0 + a[i, $1] * b[$1, j] } } }; return o }
  static prefix func - (a: Matrix) -> Matrix { var o = a; for i in o.data.indices { o.data[i].negate() }; return o }
}
final class Cache<K: Hashable, V> { private var store: [K: (V, Int)] = [:]; private(set) var clock = 0; let limit: Int
  init(limit: Int) { self.limit = limit }
  func get(_ k: K, or make: @autoclosure () throws -> V) rethrows -> V { clock += 1; if let (v, _) = store[k] { store[k]!.1 = clock; return v }; let v = try make(); store[k] = (v, clock); if store.count > limit, let old = store.min(by: { $0.value.1 < $1.value.1 })?.key { store[old] = nil }; return v } }
func t3() -> Int { let c = Cache<String, Int>(limit: 2); return c.get("a", or: 1) + c.get("b", or: c.clock) }
struct Flags: OptionSet { let rawValue: UInt8; static let a = Flags(rawValue: 1 << 0), b = Self(rawValue: 1 << 1); static let all: Flags = [.a, .b] }
func t4(_ f: Flags) -> Bool { f.contains(.a) || f.isSuperset(of: [.a, .b]) || !f.intersection(.all).isEmpty || f == [] }
enum Op: Character, CaseIterable { case add = "+", sub = "-"; var f: (Int, Int) -> Int { switch self { case .add: (+); case .sub: { $0 - $1 } } } }
func t5(_ s: String) -> Int? { guard let i = s.firstIndex(where: { Op(rawValue: $0) != nil }), let op = Op(rawValue: s[i]), let a = Int(s[..<i]), let b = Int(s[s.index(after: i)...]) else { return nil }; return op.f(a, b) }
struct Err: Error, Equatable { var code: Int }
func t6(_ x: Int) throws(Err) -> Int { guard x > 0 else { throw Err(code: x) }; return x }
func t7() -> Result<Int, Err> { Result { () throws(Err) in try t6(1) }.flatMap { v in do { return .success(try t6(v - 1)) } catch { return .failure(error as! Err) } } }
func t8(_ d: [String: [Int]]) -> [(String, Int)] { d.mapValues { $0.reduce(0, +) }.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.map { ($0.key, $0.value) } }
func t9(_ d: inout [String: [Int]], _ k: String) { d[k, default: []].append(1); d[k]?.removeAll { $0 > 3 }; d.merge(["x": [1]]) { $0 + $1 }; for (k, v) in d where v.isEmpty { d[k] = nil } }
func u1<T: Comparable>(_ a: [T]) -> [T] { guard let p = a.first else { return [] }; let r = a.dropFirst(); return u1(r.filter { $0 < p }) + [p] + u1(r.filter { $0 >= p }) }
func u2(_ p: UnsafeMutablePointer<UInt32>, _ n: Int) -> UInt32 { let b = UnsafeMutableBufferPointer(start: p, count: n); b[0] |= 1 << 31; b.withMemoryRebound(to: Int32.self) { $0[0] &= ~7 }; return b.lazy.map { $0 & 0xff }.reduce(0, ^) }
func u3(_ s: StaticString) -> [UInt8] { s.withUTF8Buffer { Array($0.prefix(while: { $0 != 0x20 })) } }
func u4(_ x: UInt64) -> (UInt8, Bool) { let (v, o) = UInt8(truncatingIfNeeded: x >> 8).addingReportingOverflow(200); return (v.byteSwapped, o || x.nonzeroBitCount.isMultiple(of: 2)) }
struct Lens<Root, Value> { let get: (Root) -> Value; let set: (inout Root, Value) -> Void; init(_ p: WritableKeyPath<Root, Value>) { get = { $0[keyPath: p] }; set = { $0[keyPath: p] = $1 } } 
  func over(_ f: @escaping (Value) -> Value) -> (Root) -> Root { { var r = $0; set(&r, f(get(r))); return r } } }
func u5() -> Int { Lens(\Matrix.rows).over { $0 + 1 }(Matrix(1, 1)).rows }
func u6(_ xs: [Int?]) -> Int { var n = 0; for case let x? in xs where x > 1 { n += x }; while let l = xs.last, let l, l > n { n += 1 }; return xs.compactMap(\.self).count + n + xs.lazy.compactMap { $0 }.map { $0 * 2 }.reduce(into: 0) { $0 += $1 } }
class Node { weak var up: Node?; unowned let root: Node?; var kids: [Node] = [] { didSet { kids.forEach { $0.up = self } } }; init(root: Node?) { self.root = root }; lazy var name: String = { [unowned self] in "\(kids.count)" }()
  var path: [Node] { Array(sequence(first: self, next: \.up)).reversed() } }
func u7(_ n: Node) -> String { n.path.map(\.name).joined(separator: "/") + (n.up?.up?.name ?? "-") + String(n.kids.count, radix: 16, uppercase: true) }
protocol Parser<Output> { associatedtype Input; associatedtype Output; func parse(_ i: inout Input) throws(PErr) -> Output }
enum PErr: Error { case end, bad(Int) }
extension Parser { func map<T>(_ f: @escaping (Output) -> T) -> MapP<Self, T> { .init(base: self, f: f) }; func then<P: Parser>(_ p: P) -> Then<Self, P> where P.Input == Input { Then(a: self, b: p) }
  var many: Many<Self> { Many(p: self) }; func or<P: Parser<Output>>(_ p: P) -> some Parser<Output> where P.Input == Input { Or(a: self, b: p) } }
struct MapP<P: Parser, T>: Parser { let base: P; let f: (P.Output) -> T; func parse(_ i: inout P.Input) throws(PErr) -> T { f(try base.parse(&i)) } }
struct Then<A: Parser, B: Parser>: Parser where A.Input == B.Input { let a: A, b: B; func parse(_ i: inout A.Input) throws(PErr) -> (A.Output, B.Output) { (try a.parse(&i), try b.parse(&i)) } }
struct Many<P: Parser>: Parser { let p: P; func parse(_ i: inout P.Input) throws(PErr) -> [P.Output] { var o: [P.Output] = []; while let x = try? p.parse(&i) { o.append(x) }; return o } }
struct Or<A: Parser, B: Parser>: Parser where A.Input == B.Input, A.Output == B.Output { let a: A, b: B; func parse(_ i: inout A.Input) throws(PErr) -> A.Output { let s = i; do { return try a.parse(&i) } catch { i = s; return try b.parse(&i) } } }
struct Digit: Parser { func parse(_ i: inout Substring) throws(PErr) -> Int { guard let c = i.first else { throw .end }; guard let n = c.wholeNumberValue else { throw .bad(i.count) }; i.removeFirst(); return n } }
func w1(_ s: String) -> Int? { var i = s[...]; return try? Digit().many.map { $0.reduce(0) { $0 * 10 + $1 } }.then(Digit()).parse(&i).0 }
protocol Store { associatedtype Key: Hashable; associatedtype Value; subscript(key: Key) -> Value? { get set }; var count: Int { get } }
extension Store { var isEmpty: Bool { count == 0 }; mutating func update(_ k: Key, _ f: (inout Value?) -> Void) { f(&self[k]) }; mutating func take(_ k: Key) -> Value? { defer { self[k] = nil }; return self[k] } }
extension Dictionary: Store { subscript(key k: Key) -> Value? { get { self[k] } set { self[k] = newValue } } }
struct Two<A: Store, B: Store>: Store where A.Key == B.Key { var a: A, b: B; var count: Int { Swift.min(a.count, b.count) }
  subscript(key: A.Key) -> (A.Value, B.Value)? { get { if let x = a[key], let y = b[key] { (x, y) } else { nil } } set { a[key] = newValue?.0; b[key] = newValue?.1 } } }
extension Two: Equatable where A: Equatable, B: Equatable { }
func w2() -> Bool { var t = Two(a: ["a": 1], b: ["a": "x"]); t.update("a") { $0?.0 += 1 }; return t.take("a")?.1 == "x" && t.isEmpty && t == t }
class Base<T> { var v: T; init(_ v: T) { self.v = v }; func show() -> String { "base" }; class var kind: String { "b" }; subscript(i: Int) -> T { v } }
class Mid: Base<[Int]> { override init(_ v: [Int]) { super.init(v + [0]) }; convenience init(n: Int) { self.init([n]) }; override func show() -> String { super.show() + "\(v[0])" }; override class var kind: String { "m" + super.kind }; override var v: [Int] { willSet { precondition(newValue.count > 0) } }; override subscript(i: Int) -> [Int] { [super[i][i]] } }
final class Leaf: Mid, CustomStringConvertible { var description: String { type(of: self).kind + show() + "\(self[0])" }; override init(_ v: [Int]) { extra = 1; super.init(v) }; let extra: Int }
func w3() -> [String] { let all: [Mid] = [Mid(n: 1), Leaf([2]), Leaf(n: 3)]; return all.map { ($0 as? Leaf)?.description ?? $0.show() } }
struct Ring<E>: RandomAccessCollection, MutableCollection, ExpressibleByArrayLiteral { var s: ContiguousArray<E>, head = 0; init(arrayLiteral e: E...) { s = .init(e) }; var startIndex: Int { 0 }; var endIndex: Int { s.count }; subscript(i: Int) -> E { get { s[(i + head) % s.count] } _modify { yield &s[(i + head) % s.count] } } }
extension Ring: Equatable where E: Equatable { }
extension Ring: Hashable where E: Hashable { static func == (a: Self, b: Self) -> Bool { a.elementsEqual(b) }; func hash(into h: inout Hasher) { forEach { h.combine($0) } } }
func w4() -> Int { var r: Ring = [3, 1, 2]; r.head = 1; r.sort(); r[0] += 1; r.swapAt(0, 1); return r.reversed().enumerated().map { $0 * $1 }.reduce(0, +) + r[1...].count + Set([r]).count + r.indices.last! }
protocol Visitor { associatedtype R; mutating func visit(_ e: Ex) -> R }
indirect enum Ex { case lit(Int), add(Ex, Ex), neg(Ex); func accept<V: Visitor>(_ v: inout V) -> V.R { v.visit(self) } }
struct Eval: Visitor { mutating func visit(_ e: Ex) -> Int { switch e { case .lit(let n): n; case .add(let a, let b): a.accept(&self) + b.accept(&self); case .neg(let x): -x.accept(&self) } } }
struct Show: Visitor { var depth = 0; mutating func visit(_ e: Ex) -> String { depth += 1; defer { depth -= 1 }; return switch e { case .lit(let n) where n < 0: "(\(n))"; case .lit(let n): "\(n)"; case let .add(a, b): visit(a) + "+" + visit(b); case let .neg(x): "-" + visit(x) } } }
func w5() -> String { var e = Eval(), s = Show(); let x = Ex.add(.lit(1), .neg(.lit(-2))); return s.visit(x) + "=" + String(x.accept(&e)) }
struct Handle: ~Copyable { let fd: Int32; init?(_ n: Int32) { guard n >= 0 else { return nil }; fd = n }; deinit { _ = fd }; consuming func close() -> Int32 { let f = fd; discard self; return f }; borrowing func dup() -> Handle? { Handle(fd + 1) } }
func w6(_ h: consuming Handle) -> Int32 { let d = h.dup(); if let d { return d.close() + h.close() }; return h.close() }
struct Box<T: ~Copyable>: ~Copyable { private let p: UnsafeMutablePointer<T>; init(_ v: consuming T) { p = .allocate(capacity: 1); p.initialize(to: v) }; deinit { p.deinitialize(count: 1); p.deallocate() }; var value: T { _read { yield p.pointee } _modify { yield &p.pointee } } }
extension Box where T: Copyable { func copy() -> T { value } }
func w7() -> Int { var b = Box(1); b.value += 1; if let h = Handle(1) { let bh = Box(h); return Int(bh.value.fd) + b.copy() }; return b.value }
struct Sm<S: Hashable, E> { typealias Edge = (S, (E) -> S?); private var edges: [S: [Edge]] = [:]; var now: S; init(_ s: S) { now = s }
  mutating func on(_ s: S, _ f: @escaping (E) -> S?) { edges[s, default: []].append((s, f)) }
  @discardableResult mutating func send(_ e: E) -> Bool { for (_, f) in edges[now] ?? [] { if let n = f(e) { now = n; return true } }; return false } }
enum Lt { case red, green(Int) }
extension Lt: Hashable { static func == (l: Lt, r: Lt) -> Bool { switch (l, r) { case (.red, .red): true; case (.green(let a), .green(let b)) where a == b: true; default: false } }; func hash(into h: inout Hasher) { if case .green(let n) = self { h.combine(n) } } }
func x1() -> Bool { var m = Sm<Lt, String>(.red); m.on(.red) { $0 == "go" ? .green(1) : nil }; m.on(.green(1)) { e in switch e { case "stop", "halt": .red; case let s where s.hasPrefix("x"): .green(s.count); case _: nil } }; m.send("go"); return m.send("x") && m.now == .green(1) }
struct Vec3<T: BinaryFloatingPoint> { var x, y, z: T; static var zero: Self { .init(x: 0, y: 0, z: 0) }; static func + (a: Self, b: Self) -> Self { .init(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }; static func * (k: T, v: Self) -> Self { Self(x: k * v.x, y: k * v.y, z: k * v.z) }; static func += (a: inout Self, b: Self) { a = a + b }; var norm: T { (x * x + y * y + z * z).squareRoot() }
  func to<U: BinaryFloatingPoint>(_: U.Type = U.self) -> Vec3<U> { .init(x: U(x), y: U(y), z: U(z)) } }
func x2() -> Float { var a = Vec3<Double>.zero; a += 2 * .init(x: 1, y: -1, z: 0.5) + a; let f: Vec3<Float> = a.to(); return f.norm / 2 + Float(a.to(Double.self).x) }
struct Reader { let bytes: UnsafeRawBufferPointer; var at = 0; enum Fail: Error { case short(need: Int), magic([UInt8]) }
  mutating func int<T: FixedWidthInteger>(_ t: T.Type = T.self, big: Bool = false) throws(Fail) -> T { let n = MemoryLayout<T>.size; guard at + n <= bytes.count else { throw .short(need: at + n - bytes.count) }; defer { at += n }; let v = bytes.loadUnaligned(fromByteOffset: at, as: T.self); return big ? T(bigEndian: v) : T(littleEndian: v) }
  mutating func magic(_ m: [UInt8]) throws(Fail) { let s = bytes[at..<Swift.min(at + m.count, bytes.count)]; guard s.elementsEqual(m) else { throw .magic(Array(s)) }; at += m.count } }
func x3(_ b: [UInt8]) -> String { b.withUnsafeBytes { p in var r = Reader(bytes: p); do throws(Reader.Fail) { try r.magic([0x7f, 0x45]); let v: UInt16 = try r.int(big: true); return "\(try r.int(UInt8.self) == 1 ? v : 0)" } catch .short(let n) where n > 2 { return "short \(n)" } catch { switch error { case .short: return "s"; case .magic(let m): return m.map { String($0, radix: 16) }.joined() } } } }
struct Bits: Sequence, IteratorProtocol { var v: UInt64; mutating func next() -> Int? { guard v != 0 else { return nil }; defer { v &= v - 1 }; return v.trailingZeroBitCount } }
func x4(_ v: UInt64) -> [Int] { Bits(v: v).lazy.filter { $0 % 2 == 0 }.map { 1 << $0 }.reversed() + zip(Bits(v: v), 0...).map { $0.0 * $0.1 } }
func x5(_ a: [[Character]]) -> Set<[Int]> { var seen: Set<[Int]> = []; var todo = [(0, 0)]; while let (r, c) = todo.popLast() { guard a.indices ~= r, a[r].indices.contains(c), a[r][c] != "#", seen.insert([r, c]).inserted else { continue }; for (dr, dc) in [(0, 1), (1, 0), (0, -1), (-1, 0)] { todo.append((r + dr, c + dc)) } }; return seen }
func x6(_ s: String) -> [Substring: Int] { s.split { " \n,".contains($0) }.reduce(into: [:]) { $0[$1, default: 0] += 1 } }
func x7(_ s: String) -> [(key: Character, value: [String])] { Dictionary(grouping: s.split(separator: " ").map(String.init), by: { $0.first! }).sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key } }
func x8(_ x: Int?, _ y: Int?) -> String { switch (x, y) { case (nil, nil): "none"; case let (a?, nil), let (nil, a?): "one \(a)"; case (let a?, let b?) where a == b: "same"; case (.some(0...9), _): "small"; case (.some, .some(let b)): b > 0 ? "pos" : "neg" } }
struct Temp { var c: Double; var f: Double { get { c * 9 / 5 + 32 } set { c = (newValue - 32) * 5 / 9 } }; mutating func warm(by d: Double = 1.5) { f += d } }
func x21() -> (Temp, Bool) { var t = [Temp(c: 20)]; t[0].warm(); t[0].f -= 1; let p = \Temp.f; t[0][keyPath: p] *= 2; return (t[0], t.first.map { $0.c > 1 } ?? false) }
protocol Plug: AnyObject { var id: Int { get }; func run(_ a: [any Plug]) throws -> Int }
extension Plug { var id: Int { 0 }; func same(_ o: any Plug) -> Bool { self === o || id == o.id } }
final class Pa: Plug { let id = 1; func run(_ a: [any Plug]) -> Int { a.count } }
final class Pb<T: Plug>: Plug { let inner: T; init(_ t: T) { inner = t }; func run(_ a: [any Plug]) throws -> Int { try inner.run(a.filter { !$0.same(self) }) + a.reduce(0) { $0 + $1.id } } }
func x22() -> Int { let all: [any Plug] = [Pa(), Pb(Pa()), Pb(Pb(Pa()))]; return all.map { p in (try? p.run(all)) ?? -1 }.max() ?? 0 }
func x23(_ n: Int) -> [Int] { var p = Array(repeating: true, count: n + 1); p.replaceSubrange(0...1, with: [false, false]); for i in 2... { if i * i > n { break }; guard p[i] else { continue }; for j in stride(from: i * i, through: n, by: i) { p[j] = false } }; return p.indices.filter { p[$0] } }
func x14(_ a: ArraySlice<Int>, _ x: Int) -> Int? { guard !a.isEmpty else { return nil }; let m = a.startIndex + a.count / 2; return a[m] == x ? m : a[m] < x ? x14(a[(m + 1)...], x) : x14(a[..<m], x) }
@inline(__always) func x15<T: SignedInteger & FixedWidthInteger>(_ x: T, _ lo: T = .min, _ hi: T = .max) -> T { Swift.min(Swift.max(x, lo), hi) }
func x26() -> Int { let f = { (a: inout [Int], g: (Int) throws -> Int) throws -> Void in for i in a.indices { a[i] = try g(a[i]) } }; var v = [1, 2]; _ = f; x17(&v) { $0 + Int(x15(Int8($0), 0, 9)) }; return v[0] }
func x17<C: MutableCollection>(_ c: inout C, _ f: (C.Element) -> C.Element) { var i = c.startIndex; while i != c.endIndex { c[i] = f(c[i]); c.formIndex(after: &i) } }
