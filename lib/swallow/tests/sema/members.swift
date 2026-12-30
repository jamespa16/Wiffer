// Members: how they are stored, who can see them, how they take parameters, what they
// override, and which initialisers a type gets by itself.

let limit = 4, half = limit / 2, name = "swallow", ratio = 1.5
var table = [UInt8](repeating: 0, count: limit)
let (low, high) = (0, true)

struct Counter {
    private var hidden = 0
    private(set) var seen = 0
    fileprivate let fixed: Int = 2
    var optional: Int?
    lazy var late: [Int] = []
    var watched: Bool = false { didSet {} }
    static var shared = Counter()
    static let most = UInt16.max
    var doubled: Int { get { seen * 2 } nonmutating set {} }
    subscript(i: Int, by step: Int = 1) -> Int { _read { yield i } _modify { var x = 0; yield &x } }
    subscript<T: BinaryInteger>(as t: T) -> T { t }
    mutating func bump(_ n: inout Int, by m: consuming [Int], _ rest: Int...) -> Self { self }
    func borrow(_ f: borrowing Counter, then g: @escaping (Int) -> Void, or h: @autoclosure () -> Bool = true) {}
    static func + (a: Counter, b: Counter) -> Counter { a }
}
struct Whole { var a: Int; let b: String; let c = 1; private var d = 2; private let e: Int }
struct Empty {}
struct Own { var a = 0; init(_ a: Int) { self.a = a }; init?(text: String) { nil } }

open class Node<T> {
    public var value: T
    weak var up: Node?
    public private(set) unowned(unsafe) var root: Node
    init(_ value: T) { self.value = value; root = self }
    public required init?(from: [T]) { nil }
    convenience init(two: T) { self.init(two) }
    open func visit(_ f: (T) throws -> Void) rethrows {}
    class func make(_ x: T) -> Node<T> { Node(x) }
    var size: Int { 1 }
    deinit {}
}
class Leaf: Node<Int> {
    override func visit(_ f: (Int) throws -> Void) rethrows {}
    override class func make(_ x: Int) -> Node<Int> { Leaf(x) }
    override var size: Int { get { 2 } }
    override var value: Int { didSet {} }
    func own() {}
}
final class Extra: Node<String> { var more: Int; init(more: Int) { self.more = more; super.init("") }; public required init?(from: [String]) { nil } }
class Bare { var a = 1; let b: [Int] = [] }

public struct Public { var a: Int; public var b: Int; public init() { a = 0; b = 0 } }
extension Public { func inside() {}; public func outside() {} }
public extension Public { func open() {}; private func hidden() {} }
fileprivate struct Local { var x: Int; func f() {} }
extension Local { func g() {} }
public enum Level: Int { case low, high = 5, higher }
public protocol Visible { var a: Int { get set }; static func make() -> Self; init(_ a: Int) }
private protocol Hidden { associatedtype T; var a: Int { get set }; static func make() -> Self; init(_ a: Int); subscript(_ i: Int) -> T { get } }
fileprivate protocol Hidden2 { func f() }
extension Hidden { func more() {} }
extension Local: Hidden2 { }

func operate(_ f: @convention(c) (Int32) -> Int32, _ g: (inout [Int], _ named: Int) throws -> Void) rethrows {}
func opaque(_ n: Int) -> some Collection<Int> { [n] }
func never() -> Never { fatalError() }
func exists(_ a: any AnyObject, _ b: (any AnyObject)?, _ c: AnyObject.Type, _ d: Any) {}
func text(_ s: StaticString = #function, line: Int = #line) -> (Int, label: String) { (0, "") }
func lists(_ a: [Int]..., b: [Int: [String]]..., c: Int?...) {}
struct Lists { init(_ a: [[Int]]...) {}; subscript(_ a: [Int]...) -> Int { 1 } }
