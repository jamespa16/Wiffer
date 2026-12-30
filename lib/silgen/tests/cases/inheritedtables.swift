// A protocol whose table refers to a conformance that the class has from its superclass: the
// passes find the generic method behind it only by way of the superclass's own table.
protocol Named { func name<T>(_ x: T) -> Int; static var count: Int { get } }
protocol Listed: Named { func place() -> Int }
protocol Kept: Listed { associatedtype Item: Named; var item: Item { get } }

class Base: Named {
    final func name<T>(_ x: T) -> Int { 1 }
    class var count: Int { 3 }
}
class Middle: Base {}
class Leaf: Middle, Listed {
    func place() -> Int { 2 }
    override class var count: Int { 4 }
}
final class Holder: Leaf, Kept { var item = Leaf() }

func names<T: Named>(_ t: T) -> Int { t.name(7) + T.count }
func lists<T: Listed>(_ t: T) -> Int { names(t) + t.place() }
func keeps<T: Kept>(_ t: T) -> Int { lists(t) + names(t.item) }

func all() -> Int {
    lists(Leaf()) + keeps(Holder()) + names(Middle())
}
