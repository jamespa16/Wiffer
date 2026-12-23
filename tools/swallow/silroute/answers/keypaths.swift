// Reading and writing through key paths that are known where they are used.
struct Inner { var x = 3; var y = 4 }
final class Box { var n = 7; var inner = Inner() }
struct Outer { var inner = Inner(); var box = Box(); var double: Int { inner.x * 2 } }
@inline(never) func say(_ s: StaticString, _ n: Int) { puts(s); puts(" "); printHex(UInt64(bitPattern: Int64(n))); newline() }
@inline(never) func read(_ o: Outer) -> Int { o[keyPath: \.inner.x] }
@inline(never) func readClass(_ b: Box) -> Int { b[keyPath: \Box.inner.y] + b[keyPath: \Box.n] }
@inline(never) func computed(_ o: Outer) -> Int { o[keyPath: \.double] }
@inline(never) func write(_ o: inout Outer) { o[keyPath: \Outer.inner.y] = 40; o[keyPath: \Outer.inner.x] += 5 }
@inline(never) func writeClass(_ b: Box) { b[keyPath: \Box.n] = 70 }
@inline(never) func names(_ a: [Inner]) -> Int { a.map(\.y).reduce(0, +) }
// And the other components: elements of tuples, classes in the middle, properties that are
// computed, with arguments or without, and optionals. The object in memory is the same as
// swiftc's, so `==` and `hashValue` are asked, too.
struct Name: Hashable { var text: String; var n: Int }
final class Token: Hashable {
  let id: Int
  init(_ id: Int) { self.id = id; Token.alive += 1 }
  deinit { Token.alive -= 1 }
  nonisolated(unsafe) static var alive = 0
  static func == (a: Token, b: Token) -> Bool { a.id == b.id }
  func hash(into h: inout Hasher) { h.combine(id) }
}
struct Part {
  var a: Int32 = 3; var b = 4; let c: UInt8 = 5; var t: (UInt8, Int32) = (6, 7)
  var twice: Int { b * 2 }
  var half: Int { get { b / 2 } set { b = newValue * 2 } }
  var flag = true
  subscript(i: Int) -> Int { get { b + i } set { b = newValue - i } }
  subscript(s: String, k: Name) -> Int { s.utf8.count * 100 + k.text.utf8.count * 10 + k.n + b }
  subscript(t: Token) -> Int { t.id + b }
}
class Base { var first = 1 }
final class Node: Base {
  var part = Part(); let k: Int; var next: Node?
  init(_ k: Int) { self.k = k }
  var twice: Int { get { part.b * 2 } set { part.b = newValue / 2 } }
}
struct Whole { var x = 10; var part = Part(); var maybe: Part? = nil; var node = Node(8); var flag: Bool? = nil; var name = "whole" }
struct Big { var many = InlineArray<1100000, UInt64>(repeating: 0); var z = 9 }
@inline(never) func get<R, V>(_ r: R, _ k: KeyPath<R, V>) -> V { r[keyPath: k] }
@inline(never) func set<R, V>(_ r: inout R, _ k: WritableKeyPath<R, V>, _ v: V) { r[keyPath: k] = v }
@inline(never) func put<R, V>(_ r: R, _ k: ReferenceWritableKeyPath<R, V>, _ v: V) { r[keyPath: k] = v }
@inline(never) func change<R>(_ r: inout R, _ k: WritableKeyPath<R, Int>) { r[keyPath: k] += 1000 }
@inline(never) func same<R, V>(_ a: KeyPath<R, V>, _ b: KeyPath<R, V>) -> Int { (a == b ? 1 : 0) + (a.hashValue == b.hashValue ? 10 : 0) }
@inline(never) func index(_ i: Int) -> WritableKeyPath<Part, Int> { \.[i] }
@inline(never) func deepIndex(_ i: Int) -> WritableKeyPath<Whole, Int> { \.part[i] }
@inline(never) func named(_ s: String, _ i: Int) -> KeyPath<Whole, Int> { \.part[s, Name(text: s + "!", n: i)] }
@inline(never) func token(_ t: Token) -> KeyPath<Part, Int> { \.[t] }
@inline(never) func pick(_ n: Int) -> WritableKeyPath<Whole, Int> { n == 0 ? \.x : n == 1 ? \.part.b : n == 2 ? \.part.half : \.maybe!.b }
@inline(never) func components() {
  var w = Whole(), p = Part()
  say("let", Int(get(w, \.part.c))); say("element", Int(get(w, \.part.t.1)))
  set(&w, \.part.t.1, 70); say("element set", Int(w.part.t.1) + Int(w.part.t.0) * 1000)
  say("getter", get(w, \.part.twice)); set(&w, \.part.half, 21); say("setter", w.part.b)
  // swiftc loses this change in Embedded Swift (2026-11-01), and the next one through deepIndex.
  change(&w, \.part.half); say("changed", w.part.b)
  put(w.node, \.part.b, 50); say("class", get(w, \.node.part.b)); say("class let", get(w.node, \.k)); say("superclass", get(w.node, \.first))
  put(w, \.node.twice, 90); say("nonmutating", w.node.part.b); put(w, \.node.part[3], 90); say("nonmutating index", w.node.part.b)
  say("nil", get(w, \.maybe?.b) ?? -1); say("nil flag", get(w, \.maybe?.flag) == nil ? 1 : 0)
  w.maybe = p
  say("some", get(w, \.maybe?.b) ?? -1); say("some flag", get(w, \.maybe?.flag) == true ? 1 : 0); say("force", get(w, \.maybe!.b))
  say("name", get(w, \.maybe?.half) ?? -1); say("string", get(w, \.name).utf8.count)
  for n in 0 ..< 4 { set(&w, pick(n), 100 + n); say("picked", get(w, pick(n))) }
  set(&p, index(5), 25); say("index", p.b); say("index get", get(p, index(1))); change(&w, deepIndex(2)); say("deep index", w.part.b)
  say("named", get(w, named("abc", 7))); say("long", get(w, named("a name that has no place in sixteen bytes", 7)))
  do { let t = Token(30), k = token(t); say("token", get(p, k)); say("alive", Token.alive); say("same token", same(k, token(Token(30)))) }
  say("alive after", Token.alive)
  say("same", same(\Whole.part.b, pick(1))); say("not same", same(\Whole.x, pick(1)) % 10); say("same index", same(index(1), index(1)))
  say("other index", same(index(1), index(2)) % 10); say("same names", same(named("q", 1), named("q", 1))); say("other names", same(named("q", 1), named("r", 1)) % 10)
  say("identity", get(5, \Int.self)); say("map", [w, w].map(\.part.twice).reduce(0, +)); say("offset", MemoryLayout<Whole>.offset(of: \.part.b) ?? -1)
  say("no offset", MemoryLayout<Whole>.offset(of: \.node.part.b) ?? -1)
}
@inline(never) func large() -> Int { MemoryLayout<Big>.offset(of: \.z) ?? -1 }
var o = Outer()
say("read", read(o)); say("class", readClass(o.box)); say("computed", computed(o))
write(&o); writeClass(o.box)
say("written", o.inner.x * 1000 + o.inner.y); say("in class", o.box.n)
say("map", names([Inner(), o.inner]))
components(); say("large", large())
