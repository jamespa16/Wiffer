// what isn't mutating for a mutating requirement, iterators of classes, [self] in mutating methods
final class It: IteratorProtocol {
  var n = 0
  init() {}
  func next() -> Int? { n += 1; return n < 4 ? n : nil }
}
struct Seq: Sequence { func makeIterator() -> It { It() } }
func sum(_ s: Seq) -> Int { var t = 0; for x in s { t += x }; return t }
func direct() -> Int { let i = It(); var t = 0; while let x = i.next() { t += x }; return t }

protocol Walker { mutating func root(_ x: Int) -> Bool; mutating func up(_ x: Int) -> Bool }
extension Walker { mutating func up(_ x: Int) -> Bool { root(x) } }
struct Empty: Walker { func root(_ x: Int) -> Bool { x > 1 } }
struct Holder: Walker { var it: It; func root(_ x: Int) -> Bool { x > it.n } }
struct Holder2: Walker { var it: It; mutating func root(_ x: Int) -> Bool { x > it.n } }
final class Ref: Walker { var k = 1; init() {}; func root(_ x: Int) -> Bool { x > k } }
enum Way: Walker { case a, b(It); func root(_ x: Int) -> Bool { false } }
func use() -> Bool { var e = Empty(); return e.up(3) }
protocol P2 { func f() -> Int; var v: Int { mutating get } }
struct Q2: P2 { func f() -> Int { 1 }; var v: Int { 2 } }
struct Q3<T>: P2 { var t: T; func f() -> Int { 1 }; var v: Int { 2 } }

struct Under<E> { var x: E; mutating func mark<R>(push body: (inout Under<E>) throws -> R, new f: (Int) -> ()) rethrows -> R { let r = try body(&self); f(1); return r } }
struct Counted<E> {
  var count = 0
  var under: Under<E>
  func seen() -> Int { count }
  mutating func mark<R>(push body: (inout Under<E>) throws -> R, new f: (Int) -> ()) rethrows -> R {
    return try under.mark(push: body) { [self] s in f(s + self.seen()) }
  }
  mutating func plain() { let g = { [self] in self.seen() }; count = g() }
}
struct Loadable {
  var it: It, n = 0
  func seen() -> Int { n }
  mutating func plain(_ f: (() -> Int) -> ()) { f { [self] in self.seen() }; f { [self] in n } }
}
struct Still: IteratorProtocol { let p: It; func next() -> Int? { p.next() } }
struct StillT: IteratorProtocol { var p = 1; func next() -> Int? { nil } }
struct StillG<T>: IteratorProtocol { var p: T; func next() -> T? { nil } }
struct S1: Sequence { func makeIterator() -> Still { Still(p: It()) } }
struct S2: Sequence { func makeIterator() -> StillT { StillT() } }
struct S3<T>: Sequence { var p: T; func makeIterator() -> StillG<T> { StillG(p: p) } }
func sums<T>(_ a: S1, _ b: S2, _ c: S3<T>) -> Int { var t = 0; for x in a { t += x }; for x in b { t += x }; for _ in c { t += 1 }; return t }
extension Loadable {
  mutating func deep(_ f: (() -> Int) -> ()) { f { [self] in var t = 0; f { t += self.seen(); return t }; return t }; f { [self] in let g = { [self] in self.n }; return g() } }
  mutating func later() -> () -> Int { n += 1; return { [self] in n + seen() } }
}
enum Tri { case a, b
  mutating func plain(_ f: (() -> Bool) -> ()) { f { [self] in self == .a }; self = .b } }
protocol Drawn { mutating func draw(_ f: (() -> Int) -> ()); func size() -> Int }
extension Drawn { mutating func twice(_ f: (() -> Int) -> ()) { f { [self] in self.size() }; draw(f) } }
