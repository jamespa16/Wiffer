// Patterns that parsers and visitors use.
protocol Node { var raw: Raw { get }; init?(_ raw: Raw) }
struct Raw { var kind: Kind; var kids: [Raw?]; var text: String }
enum Kind: UInt8, CaseIterable { case a = 1, b, c; var isB: Bool { if case .b = self { return true }; return false } }
extension Node { func `as`<T: Node>(_: T.Type) -> T? { T(raw) }; func `is`<T: Node>(_ t: T.Type) -> Bool { `as`(t) != nil }
  var children: Children { Children(self) } }
struct Children: Sequence { let raw: Raw; init(_ n: some Node) { raw = n.raw }
  struct Iterator: IteratorProtocol { var i = 0; let raw: Raw; mutating func next() -> Raw? { while i < raw.kids.count { defer { i += 1 }; if let k = raw.kids[i] { return k } }; return nil } }
  func makeIterator() -> Iterator { .init(raw: raw) } }
struct A: Node { let raw: Raw; init?(_ raw: Raw) { guard raw.kind == .a else { return nil }; self.raw = raw }
  var first: Raw? { get { raw.kids.first ?? nil } } }
struct B: Node { let raw: Raw; init?(_ raw: Raw) { guard raw.kind.isB else { return nil }; self.raw = raw }
  enum Choice { case a(A), b(B); init?(_ n: some Node) { if let x = n.as(A.self) { self = .a(x) } else if let y = n.as(B.self) { self = .b(y) } else { return nil } } } }
class Visitor { enum Go { case on, skip }; func visit(_ n: A) -> Go { .on }; func visit(_ n: B) -> Go { .on }; func visitPost(_ n: A) {}
  final func walk(_ n: some Node) { switch n.raw.kind { case .a: let it = A(n.raw)!; if visit(it) == .on { n.children.forEach { w($0) } }; visitPost(it)
    case .b: guard let it = n.as(B.self) else { break }; _ = visit(it) == .skip ? () : n.children.forEach(w); case .c: break } }
  func w(_ r: Raw) { if let a = A(r) { walk(a) } else if let b = B(r) { walk(b) } } }
final class Names: Visitor { var out: [String: [Int]] = [:]; private(set) var n = 0
  override func visit(_ a: A) -> Go { out[a.raw.text, default: []].append(n); n += 1; return a.raw.text.isEmpty ? .skip : super.visit(a) }
  override func visitPost(_ a: A) { defer { n -= 1 }; out[a.raw.text]?.removeLast() } }
struct Bits: OptionSet { let rawValue: UInt16; static let x = Bits(rawValue: 1 << 0), y = Self(rawValue: 1 << 1), all: Bits = [.x, .y] }
struct Arena: ~Copyable { var p: UnsafeMutableRawBufferPointer; init(_ n: Int) { p = .allocate(byteCount: n, alignment: 16) }; deinit { p.deallocate() }
  mutating func take<T>(_ t: T.Type, _ n: Int) -> UnsafeMutableBufferPointer<T> { let m = p.baseAddress!.assumingMemoryBound(to: UInt8.self) + 0; return .init(start: UnsafeMutableRawPointer(m).bindMemory(to: t, capacity: n), count: n) } }
struct Cursor { var at: UnsafePointer<UInt8>, end: UnsafePointer<UInt8>
  mutating func eat(while f: (UInt8) throws -> Bool) rethrows { while at < end, try f(at.pointee) { at += 1 } }
  mutating func eat(_ s: StaticString) -> Bool { let n = s.utf8CodeUnitCount; guard end - at >= n, (0..<n).allSatisfy({ at[$0] == s.utf8Start[$0] }) else { return false }; at += n; return true }
  func peek(_ i: Int = 0) -> UInt8? { at + i < end ? (at + i).pointee : nil }
  mutating func word() -> Substring.UTF8View? { let s = self.at; eat { ($0 | 0x20) &- UInt8(ascii: "a") < 26 || $0 == UInt8(ascii: "_") }; return s == at ? nil : String(decoding: UnsafeBufferPointer(start: s, count: at - s), as: UTF8.self)[...].utf8 } }
func lex(_ s: String) -> [(Range<Int>, Kind)] { var s = s; return s.withUTF8 { b in guard let base = b.baseAddress else { return [] }
  var c = Cursor(at: base, end: base + b.count), out: [(Range<Int>, Kind)] = []
  while let ch = c.peek() { let from = c.at - base; switch ch { case UInt8(ascii: "0")...UInt8(ascii: "9"): c.eat { 48...57 ~= $0 }; out.append((from..<c.at - base, .a)); case _ where ch & 0x80 != 0: c.at += 1; case 0x20, 0x0A where from > 0: c.at += 1; default: if c.word() == nil { c.at += 1 }; out.append((from..<(c.at - base), .b)) } }; return out } }
extension Collection where Element: Node { func only<T: Node>(_ t: T.Type) -> [T] { compactMap { $0.as(t) } }; var texts: some Collection<String> { lazy.map(\.raw.text) } }
func go(_ xs: [A], _ m: [Kind: (String) -> Int]) -> Int { let t = xs.only(B.self).map(\.raw).filter { !$0.kids.isEmpty }.reduce(into: [:]) { $0[$1.kind.rawValue, default: 0] += $1.kids.count }
  return t.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(3).map { (k, v) in Int(k) * v }.reduce(0, +) + (m[.b]?("x") ?? m.values.lazy.map { $0("y") }.max() ?? 0) + xs.texts.count }
