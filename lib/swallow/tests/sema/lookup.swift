// Which declaration a name means: nearer before farther, a type's own members before
// what its protocols give it, and this module before Swift.

struct Int8 { struct Words {}; var a: Swift.Int8 }
enum Unicode { struct Scalar {} }
typealias Alias = Outer.Inner
struct Outer {
    typealias Element = String
    struct Inner {
        var e: Element
        var i: Index
        struct Deep { var o: Outer, i: Inner, e: Element }
    }
    enum Index { case one }
    var s: Unicode.Scalar, t: Swift.Unicode.Scalar, w: Int8.Words
}
extension Outer.Inner { struct More { var d: Deep }; func f(_: More) -> Outer.Index { .one } }
extension Alias { var aliased: Deep? { nil } }
struct Shadow<Element> {
    struct Element2 { var a: Element }
    func f<Element>(_: Element) -> [Element] { [] }
    func g(_: Element) -> Element2? { nil }
}
struct List: Collection {
    typealias Index = Int
    struct Item { var at: Index }
    var startIndex: Index { 0 }
    var endIndex: Index { 0 }
    func index(after i: Index) -> Index { i }
    subscript(i: Index) -> Item { Item(at: i) }
    func first(_: Element, _: SubSequence, _: Iterator) -> Indices { indices }
}
protocol Has { associatedtype Value; typealias Values = [Value]; typealias Pair = (Value, Self) }
struct With: Has { typealias Value = Bool; var all: Values; func f(_: Pair) {} }
extension Has { func all(_: Values) -> Pair? { nil } }
func through<T: Has>(_: T.Values, _: T.Pair) {}
class Up { struct Nested {}; typealias Id = UInt32 }
class Down: Up { var n: Nested, id: Id; override init() { n = Nested(); id = 0 } }
func outside(_: Down.Nested, _: Down.Id, _: Array<Int>.Element, _: [Int: Outer].Index, _: Int?.Type) {}
