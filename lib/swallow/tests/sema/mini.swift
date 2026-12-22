// A standard library in a page, for the fuzzer: checking the real one again for every
// mutant would take too long. Compiled as module `Swift`.

@_marker public protocol Copyable: Deinitable {}
@_marker public protocol Escapable {}
@_marker public protocol Deinitable {}
@_marker public protocol BitwiseCopyable: ~Escapable {}
@_marker public protocol SendableMetatype: ~Copyable, ~Escapable {}
@_marker public protocol Sendable: SendableMetatype, ~Copyable, ~Escapable {}
public typealias AnyObject = Builtin.AnyObject
public typealias Void = ()
@frozen public enum Never: Error {}
public protocol Error: Sendable {}
infix operator ==: ComparisonPrecedence
infix operator <: ComparisonPrecedence
infix operator +: AdditionPrecedence
precedencegroup ComparisonPrecedence { higherThan: AssignmentPrecedence }
precedencegroup AdditionPrecedence { higherThan: ComparisonPrecedence associativity: left }
precedencegroup AssignmentPrecedence { assignment: true associativity: right }
public protocol Equatable: ~Copyable, ~Escapable { static func == (a: borrowing Self, b: borrowing Self) -> Bool }
public struct Hasher { public mutating func combine<H: Hashable>(_ value: H) {} }
public protocol Hashable: Equatable, ~Copyable, ~Escapable { var hashValue: Int { get }; func hash(into hasher: inout Hasher); func _rawHashValue(seed: Int) -> Int }
extension Hashable where Self: ~Copyable & ~Escapable { public func _rawHashValue(seed: Int) -> Int { seed } }
public protocol Comparable: Equatable { static func < (a: Self, b: Self) -> Bool }
public protocol RawRepresentable<RawValue> { associatedtype RawValue; init?(rawValue: RawValue); var rawValue: RawValue { get } }
public protocol CaseIterable { associatedtype AllCases: Collection = [Self] where AllCases.Element == Self; static var allCases: AllCases { get } }
public protocol ExpressibleByIntegerLiteral { associatedtype IntegerLiteralType; init(integerLiteral value: IntegerLiteralType) }
public protocol ExpressibleByStringLiteral { associatedtype StringLiteralType; init(stringLiteral value: StringLiteralType) }
public protocol ExpressibleByArrayLiteral { associatedtype ArrayLiteralElement; init(arrayLiteral e: ArrayLiteralElement...) }
public protocol AdditiveArithmetic: Equatable { static var zero: Self { get }; static func + (a: Self, b: Self) -> Self }
public protocol BinaryInteger: Hashable, Comparable, AdditiveArithmetic, ExpressibleByIntegerLiteral { associatedtype Magnitude: BinaryInteger where Magnitude.Magnitude == Magnitude; var magnitude: Magnitude { get } }
@frozen public struct Bool: Hashable { var _value: Builtin.Int1; public static func == (a: Bool, b: Bool) -> Bool { a }; public func hash(into h: inout Hasher) {} }
@frozen public struct Int: BinaryInteger {
    var _value: Builtin.Int64
    public init(integerLiteral value: Int) { self = value }
    public static var zero: Int { 0 }
    public static func + (a: Int, b: Int) -> Int { a }
    public static func < (a: Int, b: Int) -> Bool { false }
    public static func == (a: Int, b: Int) -> Bool { false }
    public var magnitude: Int { self }
    public func hash(into h: inout Hasher) {}
}
@frozen public struct Double: Hashable { var _value: Builtin.FPIEEE64; public static func == (a: Double, b: Double) -> Bool { false }; public func hash(into h: inout Hasher) {} }
@frozen public struct String: Hashable, Sendable, ExpressibleByStringLiteral { var _guts: Builtin.BridgeObject; public init(stringLiteral value: String) { self = value }; public static func == (a: String, b: String) -> Bool { false }; public func hash(into h: inout Hasher) {} }
@frozen public struct UInt8: Hashable { var _value: Int }
@frozen public struct Int8: Hashable { var _value: Int }
@frozen public struct UInt32: Hashable { var _value: Int }
@frozen public struct Int32: Hashable { var _value: Int }
@frozen public enum Optional<Wrapped: ~Copyable & ~Escapable>: ~Copyable, ~Escapable { case none; case some(Wrapped) }
extension Optional: Copyable where Wrapped: Copyable & ~Escapable {}
extension Optional: Escapable where Wrapped: Escapable & ~Copyable {}
extension Optional: Equatable where Wrapped: Equatable { public static func == (a: Wrapped?, b: Wrapped?) -> Bool { true } }
extension Optional: Hashable where Wrapped: Hashable {}
public protocol IteratorProtocol<Element> { associatedtype Element; mutating func next() -> Element? }
public protocol Sequence<Element> { associatedtype Element; associatedtype Iterator: IteratorProtocol where Iterator.Element == Element; func makeIterator() -> Iterator }
extension Sequence where Self: IteratorProtocol, Self.Iterator == Self { public func makeIterator() -> Self { self } }
extension Sequence { public func map<T, E: Error>(_ f: (Element) throws(E) -> T) throws(E) -> [T] { [] } }
public struct IndexingIterator<Elements: Collection>: IteratorProtocol { var elements: Elements; public mutating func next() -> Elements.Element? { nil } }
public struct Slice<Base: Collection>: Collection {
    var base: Base
    public typealias Index = Base.Index
    public typealias Element = Base.Element
    public var startIndex: Base.Index { base.startIndex }
    public var endIndex: Base.Index { base.endIndex }
    public func index(after i: Base.Index) -> Base.Index { i }
    public subscript(i: Base.Index) -> Base.Element { base[i] }
    public subscript(r: Range<Base.Index>) -> Slice<Base> { self }
}
public struct Range<Bound: Comparable>: Equatable { public var lowerBound, upperBound: Bound }
public protocol Collection<Element>: Sequence {
    associatedtype Element
    associatedtype Index: Comparable
    associatedtype Iterator = IndexingIterator<Self>
    associatedtype SubSequence: Collection = Slice<Self> where Element == SubSequence.Element, SubSequence == SubSequence.SubSequence, Index == SubSequence.Index
    var startIndex: Index { get }
    var endIndex: Index { get }
    var count: Int { get }
    func index(after i: Index) -> Index
    subscript(position: Index) -> Element { get }
    subscript(bounds: Range<Index>) -> SubSequence { get }
}
extension Collection { public var count: Int { 0 } }
extension Collection where Iterator == IndexingIterator<Self> { public func makeIterator() -> IndexingIterator<Self> { IndexingIterator(elements: self) } }
extension Collection where SubSequence == Slice<Self> { public subscript(bounds: Range<Index>) -> Slice<Self> { Slice(base: self) } }
@frozen public struct Array<Element>: Collection {
    var _buffer: Builtin.BridgeObject
    public init() {}
    public var startIndex: Int { 0 }
    public var endIndex: Int { 0 }
    public func index(after i: Int) -> Int { i }
    public subscript(i: Int) -> Element { get { fatalError() } set {} }
}
extension Array: ExpressibleByArrayLiteral { public init(arrayLiteral e: Element...) {} }
extension Array: Equatable where Element: Equatable { public static func == (a: [Element], b: [Element]) -> Bool { true } }
extension Array: Hashable where Element: Hashable { public func hash(into h: inout Hasher) {} }
@frozen public struct Dictionary<Key: Hashable, Value> { var _buffer: Builtin.BridgeObject; public subscript(key: Key) -> Value? { nil } }
@frozen public struct Set<Element: Hashable> { var _buffer: Builtin.BridgeObject }
public func fatalError() -> Never { fatalError() }
