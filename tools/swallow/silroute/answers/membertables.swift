// A function that is generic over classes and also requires something of a member of its parameter:
// it is told that member's witness table.
protocol Node: AnyObject { var name: Int { get }; func sum(_ n: Int) -> Int }
extension Node { @inline(never) func twice() -> Int { name * 2 } }
class Leaf: Node { let name: Int; init(_ n: Int) { name = n }; func sum(_ n: Int) -> Int { name + n } }
final class Bud: Leaf { override func sum(_ n: Int) -> Int { name * n } }
final class Branch: Node { let name = 7; let next: any Node; init(_ n: any Node) { next = n }; func sum(_ n: Int) -> Int { next.sum(n) * 100 + name } }
protocol Holder: AnyObject { associatedtype Item; var item: Item { get } }
protocol NodeHolder: Holder where Item: Node { }
final class Held<T: Node>: NodeHolder { let item: T; init(_ t: T) { item = t } }
@inline(never) func inside<H: Holder>(_ h: H, _ n: Int) -> Int where H.Item: Node { h.item.sum(n) + h.item.twice() }
@inline(never) func holders(_ all: [any NodeHolder]) -> [Int] { all.map { inside($0, 3) } }
// (A Held<Bud> doesn't link with swiftc: it leaves out the witness table that Bud inherits.)
let all = holders([Held(Leaf(5)), Held(Bud(5) as Leaf), Held(Branch(Bud(6))), Held(Branch(Leaf(8)))])
print("\(all[0]) \(all[1]) \(all[2]) \(all[3])")
