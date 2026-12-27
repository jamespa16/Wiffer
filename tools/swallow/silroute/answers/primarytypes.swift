// `any Holder<Branch>`: that the item of what is inside is a Branch, and with that a Node, is
// only said by the existential. swiftc opens it as `Self` with `Self.Item == Branch`.
protocol Node: AnyObject { var weight: Int { get } }
class Branch: Node { let weight: Int; init(_ w: Int) { weight = w } }
final class Root: Node { var weight: Int { 7000 } }
protocol Holder<Item>: AnyObject { associatedtype Item; var item: Item { get } }
final class Pot<Item>: Holder { let item: Item; init(_ i: Item) { item = i } }
final class Garden: Holder { var count = 0; var item: Branch { count += 1; return Branch(count * 100) } }

// The conformance of `H.Item` follows from the equality.
@inline(never) func inside<H: Holder>(_ h: H) -> Int where H.Item: Node { h.item.weight }
@inline(never) func holders(_ all: [any Holder<Branch>]) -> Int { all.reduce(0) { $0 * 10 + inside($1) } }
@inline(never) func root(_ h: any Holder<Root>) -> Int { inside(h) + h.item.weight }
@inline(never) func item(_ h: any Holder<Int>) -> Int { h.item * 2 }

// Two of them, which must not change places: both ways round, and one that isn't a Node.
protocol Link<From, To>: AnyObject { associatedtype From; associatedtype To; var from: From { get }; var to: To { get } }
final class Edge<A, B>: Link { let from: A, to: B; init(_ a: A, _ b: B) { from = a; to = b } }
@inline(never) func both<L: Link>(_ l: L) -> Int where L.From: Node, L.To: Node { l.from.weight * 10 + l.to.weight }
@inline(never) func first<L: Link>(_ l: L) -> Int where L.From: Node, L.To == Int { l.from.weight - l.to }
@inline(never) func last<L: Link>(_ l: L) -> Int where L.From == Int, L.To: Node { l.from - l.to.weight }
@inline(never) func links(_ a: any Link<Branch, Root>, _ b: any Link<Root, Branch>) -> Int { both(a) * 1_000_000 + both(b) }
@inline(never) func ends(_ a: any Link<Branch, Int>, _ b: any Link<Int, Branch>) -> Int { first(a) * 1000 + last(b) }

func say(_ s: StaticString, _ n: Int) { puts(s); puts(" "); printHex(UInt64(bitPattern: Int64(n))); newline() }
say("holders", holders([Pot(Branch(1)), Garden(), Pot(Branch(3))]))
say("root", root(Pot(Root())))
say("item", item(Pot(21)))
say("links", links(Edge(Branch(5), Root()), Edge(Root(), Branch(6))))
say("ends", ends(Edge(Branch(50), 8), Edge(90, Branch(4))))
// The argument is a type parameter of the function around it.
@inline(never) func given<T: Node>(_ h: any Holder<T>, _ t: T) -> Int { inside(h) * 10 + t.weight }
say("given", given(Pot(Branch(12)), Branch(3)) * 100_000 + given(Pot(Root()), Root()))
