// Which conformances there are, where they are, what witnesses them and which types
// their associated types are.

protocol Source { associatedtype Item; associatedtype Failure: Error = Never; mutating func next() throws(Failure) -> Item?; var count: Int { get } }
extension Source { var count: Int { 0 } }
extension Source where Item: Hashable { var count: Int { 1 } }
struct Bytes: Source { mutating func next() -> UInt8? { nil } }
struct Broken: Error { var code = 0 }
struct Risky: Source { mutating func next() throws(Broken) -> Double? { nil }; let count = 3 }
struct Pair<A, B>: Source { var a: A, b: B; mutating func next() -> (A, B)? { nil } }
extension Pair: Equatable where A: Equatable, B: Equatable {}
extension Pair: Hashable where A: Hashable, B: Hashable {}

struct Ring<Element>: RandomAccessCollection {
    var items: [Element]
    var startIndex: Int { 0 }
    var endIndex: Int { items.count }
    subscript(i: Int) -> Element { items[i] }
}
struct Countdown: Sequence, IteratorProtocol { var n: Int; mutating func next() -> Int? { nil } }
struct Flags: OptionSet { let rawValue: UInt8; static let a = Flags(rawValue: 1) }

enum Colour: UInt8, CaseIterable { case red = 1, green, blue }
enum Plain { case a, b }
enum Payload: Equatable { case none, some(Int, name: String) }
enum Letter: Character, Comparable { case x = "x"; static func < (a: Letter, b: Letter) -> Bool { false } }
indirect enum Tree<T> { case leaf(T), node(Tree, Tree) }
extension Tree: Equatable where T: Equatable {}

struct Point: Hashable { var x = 0, y = 0 }
struct Written: Hashable { var id: Int; static func == (a: Written, b: Written) -> Bool { a.id == b.id }; func hash(into h: inout Hasher) {} }

protocol Root { func f(); func g() }
protocol Left: Root {}
protocol Right: Root {}
extension Root { func f() {} }
extension Left { func f() {} }
extension Right { func g() {} }
struct Diamond: Left, Right {}
class Animal: Root { func f() {}; func g() {} }
final class Cat: Animal, Left { override func g() {} }

struct Token: ~Copyable { var id: Int; deinit {} }
struct Box<T: ~Copyable>: ~Copyable { var value: T }
extension Box: Copyable where T: Copyable {}
struct Cell { var a: Int, b: Double, c: (UInt8, UInt8)?, d: Colour }
struct Holds { var a: Int, b: [Int] }
