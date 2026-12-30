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

// Classes that override something and conform by themselves.
protocol OverAn { var name: String { get }; func eat(_ f: Int) -> Bool; init(n: Int); static var kind: Int { get }; subscript(i: Int) -> Int { get } }
class OverBa { var name: String { "" }; func eat(_ f: Int) -> Bool { true }; required init(n: Int) { }; class var kind: Int { 1 }; subscript(i: Int) -> Int { i } }
class OverDo: OverBa, OverAn { override var name: String { "d" }; override func eat(_ f: Int) -> Bool { false }; required init(n: Int) { super.init(n: n) }; override class var kind: Int { 2 }; override subscript(i: Int) -> Int { 2 } }
class OverDu: OverBa, OverAn { }
class OverDv: OverDo { override var name: String { "e" } }
protocol OverHo { associatedtype R; func give() -> R; associatedtype E; var e: E { get }; func t(_ e: E) }
class OverCa { func give() -> OverBa { OverBa(n: 1) }; var e: Int { 1 }; func t(_ e: Int) { } }
class OverCb: OverCa { override func give() -> OverDo { OverDo(n: 1) }; override func t(_ e: Int) { } }
class OverCc: OverCb, OverHo { override func give() -> OverDv { OverDv(n: 1) }; override var e: Int { 2 } }
class OverEq: Equatable { static func == (a: OverEq, b: OverEq) -> Bool { true } }
class OverEr: OverEq, Comparable { static func == (a: OverEr, b: OverEr) -> Bool { true }; static func < (a: OverEr, b: OverEr) -> Bool { true } }
class OverGo<T> { func take(_ t: T) -> T { t }; var v: T { fatalError() } }
protocol OverTa { associatedtype T; func take(_ t: T) -> T; var v: T { get } }
class OverGi: OverGo<Int>, OverTa { override func take(_ t: Int) -> Int { t + 1 } }
class OverGj<U>: OverGo<[U]>, OverTa { override var v: [U] { [] } }
protocol OfAny { }
struct ManyAny: RandomAccessCollection { var startIndex: Int { 0 }; var endIndex: Int { 0 }; subscript(_ i: Int) -> OfAny { fatalError() } }
struct NextAny: Sequence, IteratorProtocol { mutating func next() -> [any OfAny]? { nil } }
