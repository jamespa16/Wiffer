// Existentials in arrays, casts, observers by identity.
protocol Draw { func draw(_ d: Int) -> String; var id: Int { get } }
extension Draw { func draw(_ d: Int) -> String { String(repeating: " ", count: d) + "\(id)" }; var id: Int { 0 } }
struct Leaf: Draw { var id: Int }
struct Group: Draw { var kids: [any Draw]; func draw(_ d: Int) -> String { kids.map { $0.draw(d + 1) }.joined(separator: "\n") } }
func a(_ x: any Draw) -> Int { (x as? Leaf)?.id ?? (x is Group ? 1 : 2) }
func b(_ l: [any Draw]) -> any Draw { l.max { $0.id < $1.id } ?? Leaf(id: 3) }
func c(_ x: some Draw, _ y: (any Draw)?) -> String { x.draw(1) + (y?.draw(2) ?? "") }
func d<T: Draw>(_ x: T) -> any Draw { Group(kids: [x, x, Leaf(id: 1)]) }
class Obs { var cb: [ObjectIdentifier: (Int) -> Void] = [:]; func add<O: AnyObject>(_ o: O, _ f: @escaping (O, Int) -> Void) { cb[ObjectIdentifier(o)] = { [weak o] n in if let o { f(o, n) } } }; func fire(_ n: Int) { for (_, f) in cb { f(n) } } }
final class Cnt { var n = 0; func on(_ o: Obs) { o.add(self) { $0.n += $1 } } }
