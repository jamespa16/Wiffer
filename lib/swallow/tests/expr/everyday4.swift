// More of what a stdlib-like library writes.
struct Heap<T> { private var a: [T] = []; let less: (T, T) -> Bool
  init(_ less: @escaping (T, T) -> Bool) { self.less = less }
  var count: Int { a.count }; var isEmpty: Bool { a.isEmpty }; var top: T? { a.first }
  mutating func push(_ x: T) { a.append(x); var i = a.count - 1; while i > 0, case let p = (i - 1) / 2, less(a[i], a[p]) { a.swapAt(i, p); i = p } }
  mutating func pop() -> T? { guard let last = a.popLast() else { return nil }; guard let out = a.first else { return last }; a[0] = last; var i = 0
    while true { let l = 2 * i + 1, r = l + 1; var m = i; if l < a.count, less(a[l], a[m]) { m = l }; if r < a.count, less(a[r], a[m]) { m = r }; if m == i { return out }; a.swapAt(i, m); i = m } } }
extension Heap where T: Comparable { init() { self.init(<) }; init<S: Sequence>(_ s: S) where S.Element == T { self.init(); for x in s { push(x) } } }
struct Graph<V: Hashable, W: BinaryInteger> { var edges: [V: [(to: V, weight: W)]] = [:]
  mutating func connect(_ a: V, _ b: V, _ w: W = 1) { edges[a, default: []].append((b, w)); edges[b, default: []].append((to: a, weight: w)) }
  func distances(from s: V) -> [V: W] { var d = [s: 0 as W], h = Heap<(V, W)> { $0.1 < $1.1 }; h.push((s, 0))
    while let (v, x) = h.pop() { if let known = d[v], known < x { continue }; for (to, w) in edges[v] ?? [] where d[to].map({ $0 > x + w }) ?? true { d[to] = x + w; h.push((to, x + w)) } }; return d } }
struct BitSet: SetAlgebra, Sequence, ExpressibleByArrayLiteral, CustomStringConvertible { typealias Element = Int; private var w: [UInt64] = []; init() { }
  func contains(_ x: Int) -> Bool { x >> 6 < w.count && w[x >> 6] & (1 << UInt64(x & 63)) != 0 }
  @discardableResult mutating func insert(_ x: Int) -> (inserted: Bool, memberAfterInsert: Int) { while w.count <= x >> 6 { w.append(0) }; defer { w[x >> 6] |= 1 << UInt64(x & 63) }; return (!contains(x), x) }
  @discardableResult mutating func remove(_ x: Int) -> Int? { guard contains(x) else { return nil }; w[x >> 6] &= ~(1 << UInt64(x & 63)); return x }
  mutating func update(with x: Int) -> Int? { insert(x).inserted ? nil : x }
  private func zip(_ o: BitSet, _ f: (UInt64, UInt64) -> UInt64) -> BitSet { var r = BitSet(); r.w = (0..<Swift.max(w.count, o.w.count)).map { f($0 < w.count ? w[$0] : 0, $0 < o.w.count ? o.w[$0] : 0) }; return r }
  func union(_ o: BitSet) -> BitSet { zip(o, |) }; func intersection(_ o: BitSet) -> BitSet { zip(o, &) }; func symmetricDifference(_ o: BitSet) -> BitSet { zip(o) { $0 ^ $1 } }
  mutating func formUnion(_ o: BitSet) { self = union(o) }; mutating func formIntersection(_ o: BitSet) { self = intersection(o) }; mutating func formSymmetricDifference(_ o: BitSet) { self = symmetricDifference(o) }
  func makeIterator() -> some IteratorProtocol<Int> { w.enumerated().lazy.flatMap { i, x in (0..<64).lazy.filter { x >> UInt64($0) & 1 == 1 }.map { i << 6 + $0 } }.makeIterator() }
  static func == (a: BitSet, b: BitSet) -> Bool { a.zip(b, ^).w.allSatisfy { $0 == 0 } }
  var description: String { "{" + self.map(String.init).joined(separator: ", ") + "}" } }
enum Token: Equatable { case num(Double), op(Character), name(Substring), open, close }
func lex(_ s: String) -> [Token]? { var out: [Token] = [], rest = s[...]
  while let c = rest.first { switch c { case " ", "\t": rest.removeFirst(); case "0"..."9", ".": let n = rest.prefix { $0.isNumber || $0 == "." }; guard let v = Double(String(n)) else { return nil }; out.append(.num(v)); rest = rest[n.endIndex...]
    case "(": out.append(.open); rest = rest.dropFirst(); case ")": out.append(.close); rest = rest.dropFirst(); case let x where x.isLetter: let n = rest.prefix(while: \.isLetter); out += [.name(n)]; rest.removeFirst(n.count)
    case "+", "-", "*", "/": out.append(.op(c)); rest = rest.dropFirst(); default: return nil } }
  return out }
func check() -> Bool { var g = Graph<String, Int>(); g.connect("a", "b", 3); g.connect("b", "c"); let d = g.distances(from: "a")
  var b: BitSet = [1, 70, 3]; b.formUnion([4]); b.subtract([3]); let u = b.union([9]).isSuperset(of: b), h = Heap([3, 1, 2]), l = lex("1 + x*(2)")?.count
  return d["c"] == 4 && u && h.top == 1 && l == 7 && b.contains { $0 > 64 } && lex("?") == nil && b.sorted() == [1, 4, 70] && "\(b)".hasPrefix("{") }
