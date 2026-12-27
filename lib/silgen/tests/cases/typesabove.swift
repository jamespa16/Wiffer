// An associated type that a protocol above the conformance's one declares.
protocol Node: AnyObject { func sum() -> Int }
protocol Holder { associatedtype Item; var item: Item { get } }
protocol NodeHolder: Holder where Item: Node { associatedtype Other = Int; var other: Other { get } }
protocol Deep: NodeHolder where Other: Equatable {}
struct Held<T: Node>: NodeHolder { let item: T; var other: Int { 1 } }
final class Below<T: Node, U: Equatable>: Deep { let item: T; let other: U; init(_ t: T, _ u: U) { item = t; other = u } }
func inside<H: Holder>(_ h: H) -> Int where H.Item: Node { h.item.sum() }
func same<H: Deep>(_ h: H) -> Bool { h.other == h.other }
func f1<T: Node>(_ x: Held<T>) -> Int { inside(x) }
func f2<T: Node, U: Equatable>(_ x: Below<T, U>) -> Bool { same(x) && inside(x) == 1 }
func f3(_ x: any NodeHolder) -> Int { inside(x) }
