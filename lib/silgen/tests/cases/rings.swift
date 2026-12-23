// Collections of the program's own, with subscripts, slices and generic algorithms.
struct Ring<E> { private var s: [E?], head = 0; private(set) var count = 0; init(_ n: Int) { s = Array(repeating: nil, count: n) }
 mutating func push(_ e: E) -> Bool { guard count < s.count else { return false }; s[(head + count) % s.count] = e; count += 1; return true }
 mutating func pop() -> E? { guard count > 0 else { return nil }; defer { head = (head + 1) % s.count; count -= 1 }; return s[head].take() } }
extension Ring: RandomAccessCollection, MutableCollection { var startIndex: Int { 0 }; var endIndex: Int { count }; func index(after i: Int) -> Int { i + 1 }; func index(before i: Int) -> Int { i - 1 }; subscript(i: Int) -> E { get { s[(head + i) % s.count]! } set { s[(head + i) % s.count] = newValue } } }
extension Collection where Element: Comparable { func top(_ n: Int) -> [Element] { Array(sorted(by: >).prefix(n)) }; var isSorted: Bool { zip(self, dropFirst()).allSatisfy { $0 <= $1 } } }
extension Array { subscript(safe i: Int) -> Element? { get { indices ~= i ? self[i] : nil } set { if let v = newValue, indices ~= i { self[i] = v } } }; mutating func moveToEnd(_ p: (Element) -> Bool) -> Int { let k = partition(by: p); return count - k } }
struct Grid<T> { let w: Int; var c: [T]; subscript(x: Int, y: Int) -> T { get { c[y * w + x] } set { c[y * w + x] = newValue } }; subscript(row y: Int) -> ArraySlice<T> { c[y * w..<(y + 1) * w] } }
func a() -> Int { var r = Ring<Int>(4); _ = r.push(3); _ = r.push(1); _ = r.push(2); let p = r.pop() ?? 0; r[0] += 10; r.sort(); r.swapAt(0, 1); return p + r.reduce(0, +) + (r.isSorted ? 1 : 0) + r.top(1)[0] + (r.last ?? 0) }
func b(_ g: inout Grid<Int>) -> Int { g[1, 2] += g[0, 0]; swap(&g.c[0], &g.c[1]); return g[row: 1].max() ?? g[row: 0].reduce(1, *) }
func c(_ a: inout [String]) -> String? { a[safe: 2]? += "x"; a[safe: 9] = "q"; let n = a.moveToEnd { $0.isEmpty }; return n > 0 ? a[safe: n] : a[...].dropLast().last }
func d(_ a: [Int: [String]]) -> [(Int, String)] { a.flatMap { k, v in v.map { (k, $0) } }.sorted { ($0.0, $0.1) < ($1.0, $1.1) } }
func e(_ a: [Int], _ b: Set<Int>) -> Bool { !b.isDisjoint(with: a) && b.union(a).subtracting([1]).contains(2) && a.elementsEqual(b.sorted()) && Dictionary(grouping: a, by: { $0 / 2 }).values.contains { $0.count > 1 } && Dictionary(zip(a, a)) { x, _ in x }[1] != nil }
func f<C: Collection>(_ c: C, _ x: C.Element) -> C.Index? where C.Element: Equatable { var i = c.startIndex; while i != c.endIndex { if c[i] == x { return i }; c.formIndex(after: &i) }; return nil }
