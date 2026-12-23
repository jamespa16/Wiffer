// js-like and generic things
struct Val: Equatable { enum Tag: UInt8 { case undef, null, bool, num, str, obj }; var tag: Tag; var bits: UInt64; var ref: AnyObject?; static func == (a: Val, b: Val) -> Bool { a.tag == b.tag && a.bits == b.bits && a.ref === b.ref }; static let undef = Val(tag: .undef, bits: 0, ref: nil)
  init(tag: Tag, bits: UInt64, ref: AnyObject?) { self.tag = tag; self.bits = bits; self.ref = ref }; init(_ d: Double) { self.init(tag: .num, bits: d.bitPattern, ref: nil) }; init(_ o: Obj) { tag = .obj; bits = 0; ref = o }
  var num: Double? { tag == .num ? Double(bitPattern: bits) : nil }; var obj: Obj? { if tag == .obj, let r = ref { return unsafeDowncast(r, to: Obj.self) }; return nil } }
struct Thrown: Error { var v: Val; var line = #line }
typealias Native = (inout Ctx, Val, [Val]) throws(Thrown) -> Val
struct Ctx { var stack: [Val] = []; var depth = 0; unowned(unsafe) var realm: Realm; mutating func push(_ v: Val) { stack.append(v) }; mutating func pop() -> Val { stack.popLast() ?? .undef } }
struct Prop { var key: Int; var value: Val; var getter: Native?; var flags: UInt8 = 7 }
class Obj { var props: [Prop] = []; var proto: Obj?; init(_ p: Obj?) { proto = p }
  func find(_ k: Int) -> Int? { props.firstIndex { $0.key == k } }
  func get(_ k: Int, _ c: inout Ctx) throws(Thrown) -> Val { var o: Obj? = self; while let x = o { if let i = x.find(k) { if let g = x.props[i].getter { return try g(&c, Val(self), []) }; return x.props[i].value }; o = x.proto }; return .undef }
  func set(_ k: Int, _ v: Val) { if let i = find(k) { props[i].value = v; props[i].flags |= 1 } else { props.append(Prop(key: k, value: v)) } }
  func call(_ c: inout Ctx, _ this: Val, _ a: [Val]) throws(Thrown) -> Val { throw Thrown(v: this) } }
final class Fn: Obj { let body: Native; let name: String; init(_ r: Realm, _ n: String, _ b: @escaping Native) { body = b; name = n; super.init(r.fproto) }; override func call(_ c: inout Ctx, _ this: Val, _ a: [Val]) throws(Thrown) -> Val { c.depth += 1; defer { c.depth -= 1 }; guard c.depth < 100 else { throw Thrown(v: this, line: 0) }; return try body(&c, this, a) } }
final class Realm { var fproto: Obj?; var global = Obj(nil); private(set) lazy var arr: Obj = Obj(self.fproto); init() { fproto = Obj(nil); def("add") { c, _, a in Val((a.first?.num ?? 0) + (a.dropFirst().first?.num ?? 0)) }; def("each") { (c: inout Ctx, t: Val, a: [Val]) throws(Thrown) -> Val in guard let f = a.first?.obj else { throw Thrown(v: t) }; for x in a[1...] { _ = try f.call(&c, t, [x]) }; return .undef } }
  func def(_ n: String, _ b: @escaping Native) { let f = Fn(self, n, b); global.set(n.utf8.count, Val(f)); global.props.withUnsafeMutableBufferPointer { p in p[p.count - 1].flags = 3 } } }
enum Op: Int { case push = 1, add, call, jmp, ret; var size: Int { switch self { case .push, .jmp: 2; case .call: 3; default: 1 } } }
func exec(_ code: [Int], _ consts: [Val], _ c: inout Ctx) throws(Thrown) -> Val { var pc = 0; outer: while true { guard let op = Op(rawValue: code[pc]) else { throw Thrown(v: .undef) }; defer { pc += op.size }
  switch op { case .push: c.push(consts[code[pc + 1]]); case .add: let b = c.pop(), a = c.pop(); if let x = a.num, let y = b.num { c.push(Val(x + y)); continue outer }; throw Thrown(v: a); case .call: var args: [Val] = []; for _ in 0..<code[pc + 1] { args.insert(c.pop(), at: 0) }; let f = c.pop(); guard let o = f.obj else { throw Thrown(v: f) }; do { c.push(try o.call(&c, .undef, args)) } catch let e where e.line == 0 { c.stack.removeAll(); c.push(e.v) }; case .jmp: pc = code[pc + 1] - op.size; case .ret: break outer } }; return c.pop() }
func gen<K: Hashable, V>(_ s: some Sequence<(K, V)>, _ merge: (V, V) throws -> V) rethrows -> [K: V] { var d: [K: V] = [:]; for (k, v) in s { d[k] = try d[k].map { try merge($0, v) } ?? v }; return d }
protocol Shape { associatedtype A: Numeric & Comparable; var area: A { get }; static var unit: Self { get }; mutating func grow(by: A) }
extension Shape { func bigger(_ o: Self) -> Self { area > o.area ? self : o }; mutating func twice() { grow(by: area) } }
struct Sq: Shape { var s = 1; var area: Int { s * s }; static var unit: Sq { Sq() }; mutating func grow(by a: Int) { s += a } }
struct Ci: Shape { var r = 1.0; var area: Double { r * r * 3 }; static let unit = Ci(); mutating func grow(by a: Double) { r += a } }
func big<S: Shape>(_ l: [S]) -> S where S.A: ExpressibleByIntegerLiteral { var m = S.unit; for x in l where x.area > 0 { m = m.bigger(x) }; m.twice(); return m }
struct Two<A, B> { var a: A, b: B; func swap() -> Two<B, A> { Two<B, A>(a: b, b: a) }; func map<C>(_ f: (A) throws -> C) rethrows -> Two<C, B> { .init(a: try f(a), b: b) }; static func pair(_ a: A, _ b: B) -> Self { Self(a: a, b: b) } }
extension Two: Equatable where A: Equatable, B: Equatable {}
extension Two where A == Int { var inc: Int { a + 1 }; mutating func bump() { a += inc } }
func use() throws -> Int { let r = Realm(); var c = Ctx(realm: r); let v = try? exec([1, 0, 1, 0, 2, 5], [Val(2)], &c); let g = gen([(1, "a"), (2, "b"), (1, "c")]) { $0 + $1 }; var t = Two.pair(1, "x"); t.bump(); let u = t.swap().map { $0.utf8.count }; let e = u == Two(a: 1, b: 4); let l = big([Sq(s: 2), Sq(s: 3)]).s; _ = big([Ci(r: 2)]); do { _ = try r.global.get(3, &c).obj?.call(&c, .undef, [Val(1), Val(2)]) } catch { _ = error.v }
  return (v?.num.map { Int($0) } ?? 0) + g.count + (e ? 1 : 0) + l }
