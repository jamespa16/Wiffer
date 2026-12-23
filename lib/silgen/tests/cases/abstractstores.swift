// A store behind a protocol, sequences around sequences, binary search.
protocol St: ~Copyable { associatedtype El; var n: Int { get }; subscript(i: Int) -> El { get set }; mutating func add(_ e: El) }
struct Fixed<T>: St { var a: [T]; var n: Int { a.count }; subscript(i: Int) -> T { get { a[i] } set { a[i] = newValue } }; mutating func add(_ e: T) { a.append(e) } }
extension St where El: Numeric { func total() -> El { var t: El = 0; for i in 0..<n { t += self[i] }; return t }; mutating func scale(_ k: El) { for i in 0..<n { self[i] *= k } } }
func a() -> Int { var f = Fixed(a: [1, 2]); f.add(3); f.scale(2); f[0] -= 1; return f.total() }
func b<S: St>(_ s: inout S, _ e: S.El) -> S.El where S.El: Equatable { s.add(e); let l = s[s.n - 1]; if l == e { s[0] = l }; return s[0] }
func c() -> String { var f = Fixed(a: ["a"]); return b(&f, "b") + f[1] }
struct Wrap<S: Sequence>: Sequence { let s: S; let k: Int; func makeIterator() -> It { It(i: s.makeIterator(), k: k) }; struct It: IteratorProtocol { var i: S.Iterator; let k: Int; mutating func next() -> S.Element? { for _ in 1..<k { _ = i.next() }; return i.next() } } }
extension Sequence { func every(_ k: Int) -> Wrap<Self> { Wrap(s: self, k: k) } }
func d() -> [Int] { Array((1...10).every(3)) + (0..<9).lazy.map { $0 * 2 }.filter { $0 > 3 }.every(2).map { $0 } }
func e<C: RandomAccessCollection>(_ c: C, _ x: C.Element) -> C.Index? where C.Element: Comparable { var l = c.startIndex, h = c.endIndex; while l < h { let m = c.index(l, offsetBy: c.distance(from: l, to: h) / 2); if c[m] == x { return m } else if c[m] < x { l = c.index(after: m) } else { h = m } }; return nil }
func f() -> Int { (e([1, 2, 3], 2) ?? 0) + (e(ArraySlice([4, 5]), 5) ?? 0) }
