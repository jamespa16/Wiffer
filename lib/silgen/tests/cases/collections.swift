struct A0: Collection { var startIndex: Int { 0 }; var endIndex: Int { 1 }; func index(after i: Int) -> Int { i + 1 }; subscript(_ i: Int) -> Int { i } }
struct A1: Collection { var s = ""; var startIndex: Int { 0 }; var endIndex: Int { 1 }; func index(after i: Int) -> Int { i + 1 }; subscript(_ i: Int) -> String { s } }
struct A2<T>: Collection { var s: [T]; var startIndex: Int { 0 }; var endIndex: Int { 1 }; func index(after i: Int) -> Int { i + 1 }; subscript(_ i: Int) -> T { s[i] } }
struct A3: Sequence { var x = 1; struct I: IteratorProtocol { var n = 0; mutating func next() -> Int? { nil } }; func makeIterator() -> I { I() } }
struct A4: MutableCollection { var s = [1]; var startIndex: Int { 0 }; var endIndex: Int { 1 }; func index(after i: Int) -> Int { i + 1 }; subscript(_ i: Int) -> Int { get { s[i] } set { s[i] = newValue } } }
struct A5: RandomAccessCollection { let n: UnsafeBufferPointer<Int>; var startIndex: Int { 0 }; var endIndex: Int { 1 }; func index(after i: Int) -> Int { i + 1 }; subscript(_ i: Int) -> (Int, String) { (i, "") } }
struct A6<T>: MutableCollection, RandomAccessCollection { var s: [T]; var startIndex: Int { 0 }; var endIndex: Int { 1 }; subscript(_ i: Int) -> T { get { s[i] } set { s[i] = newValue } } }
struct A7: RangeReplaceableCollection { var s: [String] = []; init() {}; var startIndex: Int { 0 }; var endIndex: Int { 1 }; func index(after i: Int) -> Int { i + 1 }; subscript(_ i: Int) -> String { s[i] }
  mutating func replaceSubrange<C: Collection>(_ r: Range<Int>, with c: C) where C.Element == String { s.replaceSubrange(r, with: c) } }
struct A8: Sequence, IteratorProtocol { var n = 0; mutating func next() -> String? { nil } }
struct A9<B: Sequence>: Sequence where B.Element: Hashable { var b: B; struct I: IteratorProtocol { var i: B.Iterator; mutating func next() -> B.Element? { i.next() } }; func makeIterator() -> I { I(i: b.makeIterator()) } }
func u<M: MutableCollection>(_ m: inout M, _ x: M.Element) where M.Index == Int, M.Element == Int { m[0] = x; m[1] += 1; m[0..<1] = m[1..<2]; for y in m { _ = y }; let z = m[0]; _ = z; m.swapAt(0, 1) }
func uu() { var a = A4(); u(&a, 1); for x in A8() { _ = x }; for x in A9(b: [1]) { _ = x }; var q = A7(); q.append(""); q += ["a"]; _ = q.map { $0 + "" }; _ = A0().first; _ = A5(n: UnsafeBufferPointer(start: nil, count: 0)).reversed().count; var b = A6(s: [1]); b.sort(); b[0] += 1; b.reverse() }
