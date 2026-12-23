// default arguments, `super.init`, closures over sequences and collections
final class Bx { var x = 1; init() {}; init(_ a: Int, _ b: Int = 4, c: String = "x") { x = a + b } }
class Up { let n: Int; init(n: Int = 3) { self.n = n }; init(q: Int) { n = q } }
class Dn: Up { var k = 1; init() { super.init() }; init(z: Int) { k = z; super.init(n: z) } }
class Im: Up { var k = 1 ; override init(q: Int) { super.init(q: q) } }
struct Clo { var f: (inout Int, (a: Int, b: Int)) -> Bool }
func each(_ xs: [Int], _ f: (inout [Int], Int) -> Void) { var a: [Int] = []; for x in xs { f(&a, x) } }
func ee(_ xs: [Int]) { each(xs) { a, x in a.append(x) }; _ = xs.enumerated().map { (i, x) in i + x }; _ = xs.reduce(into: [Int]()) { a, x in a.append(x) } }
func lz(_ xs: [Int]) -> Int { var n = 0; for x in xs.lazy.map({ $0 * 2 }).filter({ $0 > 3 }) { n += x }; return n }
func sl(_ xs: [Int]) -> Int { xs[1...].first! + xs.dropFirst(2).reduce(0, +) + (xs.first { $0 > 1 } ?? 0) }
struct Co: Collection { var a: [Int]; var startIndex: Int { 0 }; var endIndex: Int { a.count }; subscript(_ i: Int) -> Int { a[i] }; func index(after i: Int) -> Int { i + 1 } }
func co(_ c: Co) -> Int { c.map { $0 + 1 }.count + c[1..<2].count + c.prefix(2).count }
