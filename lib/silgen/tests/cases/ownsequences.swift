// Sequences: the program's own, labelled loops, lazy and zipped ones.
struct Seq: Sequence, IteratorProtocol { var n: Int; mutating func next() -> Int? { n == 0 ? nil : { n -= 1; return n }() } }
func a(_ s: Seq) -> Int { var t = 0; outer: for x in s where x % 2 == 0 { for y in 0..<x { if y == 3 { continue outer }; if y == 5 { break outer }; t += y } }; return t }
func b(_ s: some Sequence<Int>) -> Int { s.reduce(0, +) }
func c(_ s: Seq) -> [Int] { s.filter { $0 > 1 }.map { $0 * 2 }.reversed() }
func d(_ s: Seq) -> [(Int, Int)] { Array(zip(s, s)) }
func e(_ a: [Int]) -> Int { for (i, x) in a.enumerated() { if x == 0 { return i } }; return a[1...].first ?? a.lazy.map { $0 + 1 }.first! }
