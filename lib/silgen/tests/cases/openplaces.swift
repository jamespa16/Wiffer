// Values of protocol types that change.
protocol Counter {
    var count: Int { get set }
    mutating func bump(_ n: Int)
    subscript(i: Int) -> Int { get set }
}
struct Plain: Counter {
    var count = 0
    mutating func bump(_ n: Int) { count += n }
    subscript(i: Int) -> Int { get { count + i } set { count = newValue - i } }
}
protocol Box: AnyObject { var item: Int { get set }; var text: String { get set }; func reset() }
extension Box { func twice() { item *= 2 } }
extension Counter { mutating func clear() { count = 0 } }
func local() -> Int {
    var c: any Counter = Plain()
    c.bump(2)
    c.count = 5
    c.count += 1
    c[2] = 9
    c[1] += 3
    c.clear()
    return c.count
}
func given(_ c: inout any Counter) { c.bump(1); c.count += 2 }
func boxes(_ b: any Box) { b.item = 3; b.item += 1; b.text += "x"; b.twice(); b.reset() }
func swaps(_ b: any Box, _ c: any Box) { swap(&b.item, &c.item) }
struct Owner {
    var c: any Counter
    var all: [any Counter]
    weak var box: (any Box)?
    mutating func run() { c.bump(4); all[0].bump(5); all[1].count += 1; box?.item += 1; box?.reset() }
}
final class Keeper { var c: any Counter = Plain(); func run() { c.bump(1); c.count = 2 } }
func optional(_ c: inout (any Counter)?) { c?.bump(1); c?.count = 4 }
