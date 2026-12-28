// Properties of an `any R` that is only for classes, while the protocol that has them isn't: the
// setter wants the reference in memory, and what is there afterwards goes back into the variable.
protocol Counted { var count: Int { get set }; var name: String { get nonmutating set } }
protocol Listed { subscript(i: Int) -> Int { get set }; mutating func clear() }
protocol Item: AnyObject, Counted, Listed { var next: (any Item)? { get set } }

func write(_ x: any Item) -> Int { var a = x; a.count = 4; return a.count }
func add(_ x: any Item) { var y = x; y.count += 1; y[2] = 3; y[3] += y[2] }
func rename(_ x: any Item) { x.name = "n" }
func clear(_ x: inout any Item) { x.clear() }
func pass(_ n: inout Int) { n += 1 }
func through(_ x: inout any Item) { pass(&x.count) }
func composed(_ x: any Counted & AnyObject) { var z = x; z.count = 1 }
func after(_ x: any Item) { x.next?.count = 5; x.next!.count += 6 }

struct Owner { var item: any Item }
func inField(_ o: inout Owner) { o.item.count = 7; o.item.count += 8 }
final class Holder { var item: any Item; init(_ i: any Item) { item = i } }
func inClass(_ h: Holder) { h.item.count = 9; h.item[1] = 10 }
func inElement(_ list: inout [any Item]) { list[0].count += 11 }
