// Key paths, most of them as functions.
struct Point { var x = 0, y = 0; let id: Int; var sum: Int { x + y }; var both: (a: Int, b: Int) = (1, 2) }
struct Line { var from: Point; var to: Point?; var twice: Int { get { from.x * 2 } set { from.x = newValue / 2 } } }
final class Item { var name = "a"; var line: Line; var run: () -> Int = { 1 }; init(_ l: Line) { line = l } }
class Open { var n = 1 }
struct Pair<A, B> { var a: A; var b: B; var c: Int { 3 } }
func maps(_ p: [Point]) -> [Int] { p.map(\.x) }
func computed(_ p: [Point]) -> [Int] { p.map(\.sum) }
func names(_ p: [Item]) -> [String] { p.map(\.name) }
func deep(_ p: [Item]) -> [Int] { p.map(\.line.from.x) }
func chained(_ p: [Line]) -> [Int?] { p.map(\.to?.x) }
func forced(_ p: [Line]) -> [Int] { p.map(\.to!.x) }
func tuples(_ p: [Point]) -> [Int] { p.map(\.both.b) }
func pairs<A, B>(_ p: [Pair<A, B>]) -> [B] { p.map(\.b) }
func generic<A, B>(_ p: [Pair<A, B>]) -> [Int] { p.map(\.c) }
func myself(_ p: [Int]) -> [Int] { p.map(\.self) }
func path() -> KeyPath<Point, Int> { \Point.x }
func writable() -> WritableKeyPath<Line, Int> { \Line.twice }
func reference() -> ReferenceWritableKeyPath<Item, String> { \Item.name }
func reads(_ p: Point) -> Int { p[keyPath: \.x] + p[keyPath: \.sum] }
func writes(_ l: inout Line, _ i: Item) { l[keyPath: \.twice] = 4; i[keyPath: \.name] = "b" }
func sorted(_ a: [Open]) -> [Int] { a.map(\.n) }
