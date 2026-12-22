@_addressableForDependencies struct _InlineArray<let count : Int, Element> : ~Copyable where Element : ~Copyable {
@_hasStorage var _storage: Builtin.FixedArray<τ_0_0, τ_0_1>
}
extension _InlineArray : Copyable where Element : Copyable {
}
extension _InlineArray : BitwiseCopyable where Element : BitwiseCopyable {
}
extension _InlineArray : @unchecked Sendable where Element : Sendable, Element : ~Copyable {
}
extension _InlineArray where Element : ~Copyable {
typealias Element = Element
typealias Index = Int
}
extension _InlineArray : Iterable where Element : ~Copyable {
typealias BorrowingIterator = Span<Element>.BorrowingIterator
typealias Failure = Never
}
extension _InlineArray : ConvertibleToBytes where Element : ConvertibleToBytes {
}
extension _InlineArray : ConvertibleFromBytes where Element : ConvertibleFromBytes {
}
extension _InlineArray : Equatable where Element : Equatable, Element : ~Copyable {
}
extension _InlineArray : Hashable where Element : Hashable, Element : ~Copyable {
}
protocol _HasCustomAnyHashableRepresentation {
}
protocol _AnyHashableBox {
}
struct _ConcreteHashableBox<Base> : _AnyHashableBox where Base : Hashable {
@_hasStorage var _baseHashable: Base
}
struct AnyHashable {
@_hasStorage var _box: any _AnyHashableBox
}
extension AnyHashable : Sendable {
}
extension AnyHashable : Equatable {
}
extension AnyHashable : Hashable {
}
extension AnyHashable : CustomStringConvertible {
}
extension AnyHashable : CustomDebugStringConvertible {
}
extension AnyHashable : _HasCustomAnyHashableRepresentation {
}
@_eagerMove struct Array<Element> : _DestructorSafeContainer {
typealias _Buffer = _ContiguousArrayBuffer<Element>
@_hasStorage var _buffer: _ContiguousArrayBuffer<Element>
}
extension Array : _ArrayProtocol {
typealias AnyObject = Builtin.NativeObject
}
extension Array : RandomAccessCollection, MutableCollection {
typealias Index = Int
typealias Indices = Range<Int>
typealias Iterator = IndexingIterator<Array<Element>>
typealias Element = Element
typealias SubSequence = ArraySlice<Element>
}
extension Array : ExpressibleByArrayLiteral {
typealias ArrayLiteralElement = Element
}
extension Array : RangeReplaceableCollection {
}
extension Array : CustomStringConvertible, CustomDebugStringConvertible {
}
extension Array : Equatable where Element : Equatable {
}
extension Array : Hashable where Element : Hashable {
}
extension Array : _HasCustomAnyHashableRepresentation where Element : Hashable {
}
protocol _ArrayAnyHashableProtocol : _AnyHashableBox {
}
struct _ArrayAnyHashableBox<Element> : _ArrayAnyHashableProtocol where Element : Hashable {
@_hasStorage let _value: [Element]
}
extension Array : @unchecked Sendable where Element : Sendable {
}
struct _ArrayBody {
@_hasStorage var _storage: _SwiftArrayBodyStorage
}
protocol _ArrayBufferProtocol : MutableCollection, RandomAccessCollection where Self.Indices == Range<Int> {
typealias AnyObject = Builtin.NativeObject
}
struct _DependenceToken {
}
struct ArraySlice<Element> : _DestructorSafeContainer {
typealias _Buffer = _SliceBuffer<Element>
@_hasStorage var _buffer: _SliceBuffer<Element>
}
extension ArraySlice : _ArrayProtocol {
typealias AnyObject = Builtin.NativeObject
}
extension ArraySlice : RandomAccessCollection, MutableCollection {
typealias Index = Int
typealias Indices = Range<Int>
typealias Iterator = IndexingIterator<ArraySlice<Element>>
typealias Element = Element
typealias SubSequence = ArraySlice<Element>
}
extension ArraySlice : ExpressibleByArrayLiteral {
typealias ArrayLiteralElement = Element
}
extension ArraySlice : RangeReplaceableCollection {
}
extension ArraySlice : CustomStringConvertible, CustomDebugStringConvertible {
}
extension ArraySlice : Equatable where Element : Equatable {
}
extension ArraySlice : Hashable where Element : Hashable {
}
extension ArraySlice : @unchecked Sendable where Element : Sendable {
}
protocol _ArrayProtocol : ExpressibleByArrayLiteral, RangeReplaceableCollection where Self.Indices == Range<Int> {
typealias AnyObject = Builtin.NativeObject
associatedtype _Buffer : _ArrayBufferProtocol where Self.Element == Self._Buffer.Element
}
extension Unicode {
enum ASCII {
}
}
extension Unicode.ASCII : _UnicodeEncoding {
typealias CodeUnit = UInt8
typealias EncodedScalar = CollectionOfOne<UInt8>
struct Parser {
}
typealias ForwardParser = Unicode.ASCII.Parser
typealias ReverseParser = Unicode.ASCII.Parser
}
extension Unicode.ASCII.Parser : _UnicodeParser {
typealias Encoding = Unicode.ASCII
}
typealias _SwiftStdlibVersion = _SwiftStdlibVersion
extension _SwiftStdlibVersion : CustomStringConvertible {
}
protocol BidirectionalCollection<Element> : Collection where Self.Indices : BidirectionalCollection, Self.SubSequence : BidirectionalCollection {
associatedtype Element
associatedtype Index
associatedtype SubSequence
associatedtype Indices
}
struct _UnsafeBitset {
@_hasStorage let words: UnsafeMutablePointer<_UnsafeBitset.Word>
@_hasStorage let wordCount: Int
}
extension _UnsafeBitset : Sendable {
}
extension _UnsafeBitset : @unsafe Sequence {
typealias Element = Int
struct Iterator : IteratorProtocol {
@_hasStorage let bitset: _UnsafeBitset
@_hasStorage var index: Int
@_hasStorage var word: _UnsafeBitset.Word
typealias Element = Int
}
}
extension _UnsafeBitset.Iterator : Sendable {
}
extension _UnsafeBitset {
struct Word {
@_hasStorage var value: UInt
}
}
extension _UnsafeBitset.Word : @unsafe Sequence, @unsafe IteratorProtocol {
typealias Element = Int
typealias Iterator = _UnsafeBitset.Word
}
struct Bool : Sendable {
@_hasStorage var _value: Builtin.Int1
}
extension Bool : _ExpressibleByBuiltinBooleanLiteral, ExpressibleByBooleanLiteral {
typealias BooleanLiteralType = Bool
}
extension Bool : CustomStringConvertible {
}
extension Bool : Equatable {
}
extension Bool : Hashable {
}
extension Bool : LosslessStringConvertible {
}
extension Bool : ConvertibleToBytes {
}
protocol BorrowingIteratorProtocol<Element, Failure> : ~Copyable, ~Escapable {
associatedtype Element : ~Copyable
associatedtype Failure : Error = Never
}
extension Span where Element : ~Copyable {
struct BorrowingIterator : BorrowingIteratorProtocol, ~Copyable, ~Escapable {
@_hasStorage var _span: Span<Element>
@_hasStorage var _start: Int
@_hasStorage var _count: Int
typealias Failure = Never
typealias Element = Element
}
}
protocol Iterable<Element, Failure> : ~Copyable, ~Escapable {
associatedtype Element : ~Copyable where Self.Element == Self.BorrowingIterator.Element
associatedtype Failure = Never where Self.Failure == Self.BorrowingIterator.Failure
associatedtype BorrowingIterator : BorrowingIteratorProtocol, ~Copyable, ~Escapable
}
struct BorrowingIteratorAdapter<Iterator> : BorrowingIteratorProtocol where Iterator : IteratorProtocol {
@_hasStorage var _iterator: Iterator
@_hasStorage var _currentValue: Iterator.Element?
typealias Element = Iterator.Element
typealias Failure = Never
}
struct _BridgeStorage<NativeClass> where NativeClass : AnyObject {
typealias Native = NativeClass
@_hasStorage var rawValue: NativeClass
}
enum ByteOrder : Equatable, Hashable, Sendable {
case bigEndian
case littleEndian
}
@_rawLayout(like: Value, movesAsLike) struct Cell<Value> : ~Copyable where Value : ~Copyable {
deinit
}
struct Character : Sendable {
@_hasStorage var _str: String
}
extension Character {
typealias UTF8View = String.UTF8View
typealias UTF16View = String.UTF16View
typealias UnicodeScalarView = String.UnicodeScalarView
}
extension Character : _ExpressibleByBuiltinExtendedGraphemeClusterLiteral, ExpressibleByExtendedGraphemeClusterLiteral {
typealias ExtendedGraphemeClusterLiteralType = Character
typealias UnicodeScalarLiteralType = Character
}
extension Character : CustomStringConvertible {
}
extension Character : LosslessStringConvertible {
}
extension Character : CustomDebugStringConvertible {
}
extension Character : Equatable {
}
extension Character : Comparable {
}
extension Character : Hashable {
}
struct ClosedRange<Bound> where Bound : Comparable {
@_hasStorage let lowerBound: Bound
@_hasStorage let upperBound: Bound
}
extension ClosedRange : RangeExpression {
typealias Bound = Bound
}
extension ClosedRange : Sequence where Bound : Strideable, Bound.Stride : SignedInteger {
typealias Element = Bound
typealias Iterator = IndexingIterator<ClosedRange<Bound>>
}
extension ClosedRange where Bound : Strideable, Bound.Stride : SignedInteger {
enum Index {
case pastEnd
case inRange(Bound)
}
}
extension ClosedRange.Index : Comparable {
}
extension ClosedRange.Index : Hashable where Bound : Hashable {
}
extension ClosedRange : Collection, BidirectionalCollection, RandomAccessCollection where Bound : Strideable, Bound.Stride : SignedInteger {
typealias SubSequence = Slice<ClosedRange<Bound>>
typealias Indices = DefaultIndices<ClosedRange<Bound>>
}
extension ClosedRange : Equatable {
}
extension ClosedRange : Hashable where Bound : Hashable {
}
extension ClosedRange : CustomStringConvertible {
}
extension ClosedRange : CustomDebugStringConvertible {
}
typealias CountableClosedRange<Bound> = ClosedRange<Bound> where Bound : Strideable, Bound.Stride : SignedInteger
extension ClosedRange : Decodable where Bound : Decodable {
}
extension ClosedRange : Encodable where Bound : Encodable {
}
extension ClosedRange : Sendable where Bound : Sendable {
}
extension ClosedRange.Index : Sendable where Bound : Sendable {
}
extension ClosedRange : ConvertibleToBytes where Bound : ConvertibleToBytes {
}
struct IndexingIterator<Elements> where Elements : Collection {
@_hasStorage let _elements: Elements
@_hasStorage var _position: Elements.Index
}
extension IndexingIterator : IteratorProtocol, Sequence {
typealias Element = Elements.Element
typealias Iterator = IndexingIterator<Elements>
typealias SubSequence = AnySequence<Elements.Element>
}
extension IndexingIterator : Sendable where Elements : Sendable, Elements.Index : Sendable {
}
protocol Collection<Element> : Sequence {
typealias IndexDistance = Int
associatedtype Element
typealias _Element = Self.Element
associatedtype Index : Comparable where Self.Index == Self.Indices.Element, Self.Indices.Element == Self.Indices.Index, Self.Indices.Index == Self.SubSequence.Index
associatedtype Iterator = IndexingIterator<Self>
associatedtype SubSequence : Collection = Slice<Self> where Self.Element == Self.SubSequence.Element, Self.SubSequence == Self.SubSequence.SubSequence
associatedtype Indices : Collection = DefaultIndices<Self> where Self.Indices == Self.Indices.SubSequence
}
struct CollectionDifference<ChangeElement> {
enum Change {
case insert(offset: Int, element: ChangeElement, associatedWith: Int?)
case remove(offset: Int, element: ChangeElement, associatedWith: Int?)
}
@_hasStorage let insertions: [CollectionDifference<ChangeElement>.Change]
@_hasStorage let removals: [CollectionDifference<ChangeElement>.Change]
}
extension CollectionDifference : Collection {
typealias Element = CollectionDifference<ChangeElement>.Change
struct Index {
@_hasStorage let _offset: Int
}
typealias Indices = DefaultIndices<CollectionDifference<ChangeElement>>
typealias Iterator = IndexingIterator<CollectionDifference<ChangeElement>>
typealias SubSequence = Slice<CollectionDifference<ChangeElement>>
}
extension CollectionDifference.Index : Equatable {
}
extension CollectionDifference.Index : Comparable {
}
extension CollectionDifference.Index : Hashable {
}
extension CollectionDifference.Change : Equatable where ChangeElement : Equatable {
}
extension CollectionDifference : Equatable where ChangeElement : Equatable {
}
extension CollectionDifference.Change : Hashable where ChangeElement : Hashable {
}
extension CollectionDifference : Hashable where ChangeElement : Hashable {
}
extension CollectionDifference : Sendable where ChangeElement : Sendable {
}
extension CollectionDifference.Change : Sendable where ChangeElement : Sendable {
}
extension CollectionDifference.Index : Sendable where ChangeElement : Sendable {
}
@_addressableForDependencies struct CollectionOfOne<Element> {
@_hasStorage var _element: Element
}
extension CollectionOfOne {
struct Iterator {
@_hasStorage var _elements: Element?
}
}
extension CollectionOfOne.Iterator : IteratorProtocol {
typealias Element = Element
}
extension CollectionOfOne : RandomAccessCollection, MutableCollection {
typealias Index = Int
typealias Indices = Range<Int>
typealias SubSequence = Slice<CollectionOfOne<Element>>
typealias Element = Element
}
extension CollectionOfOne : CustomDebugStringConvertible {
}
extension CollectionOfOne : Sendable where Element : Sendable {
}
extension CollectionOfOne.Iterator : Sendable where Element : Sendable {
}
extension CollectionOfOne : Equatable where Element : Equatable {
}
extension CollectionOfOne : Hashable where Element : Hashable {
}
extension CollectionOfOne : ConvertibleToBytes where Element : ConvertibleToBytes {
}
extension CollectionOfOne : ConvertibleFromBytes where Element : ConvertibleFromBytes {
}
protocol Comparable : Equatable, ~Copyable, ~Escapable {
}
protocol RawRepresentable<RawValue> {
associatedtype RawValue
}
protocol CaseIterable {
associatedtype AllCases : Collection = [Self] where Self == Self.AllCases.Element
}
protocol ExpressibleByNilLiteral : ~Copyable, ~Escapable {
}
protocol _ExpressibleByBuiltinIntegerLiteral {
}
protocol ExpressibleByIntegerLiteral {
associatedtype IntegerLiteralType : _ExpressibleByBuiltinIntegerLiteral
}
protocol _ExpressibleByBuiltinFloatLiteral {
}
protocol ExpressibleByFloatLiteral {
associatedtype FloatLiteralType : _ExpressibleByBuiltinFloatLiteral
}
protocol _ExpressibleByBuiltinBooleanLiteral {
}
protocol ExpressibleByBooleanLiteral {
associatedtype BooleanLiteralType : _ExpressibleByBuiltinBooleanLiteral
}
protocol _ExpressibleByBuiltinUnicodeScalarLiteral {
}
protocol ExpressibleByUnicodeScalarLiteral {
associatedtype UnicodeScalarLiteralType : _ExpressibleByBuiltinUnicodeScalarLiteral
}
protocol _ExpressibleByBuiltinExtendedGraphemeClusterLiteral : _ExpressibleByBuiltinUnicodeScalarLiteral {
}
protocol ExpressibleByExtendedGraphemeClusterLiteral : ExpressibleByUnicodeScalarLiteral {
associatedtype ExtendedGraphemeClusterLiteralType : _ExpressibleByBuiltinExtendedGraphemeClusterLiteral
}
protocol _ExpressibleByBuiltinStringLiteral : _ExpressibleByBuiltinExtendedGraphemeClusterLiteral {
}
protocol ExpressibleByStringLiteral : ExpressibleByExtendedGraphemeClusterLiteral {
associatedtype StringLiteralType : _ExpressibleByBuiltinStringLiteral
}
protocol ExpressibleByArrayLiteral {
associatedtype ArrayLiteralElement
}
protocol ExpressibleByDictionaryLiteral {
associatedtype Key
associatedtype Value
}
protocol ExpressibleByStringInterpolation : ExpressibleByStringLiteral {
associatedtype StringInterpolation : StringInterpolationProtocol where Self.StringLiteralType == Self.StringInterpolation.StringLiteralType
}
protocol StringInterpolationProtocol {
associatedtype StringLiteralType : _ExpressibleByBuiltinStringLiteral
}
protocol _ExpressibleByColorLiteral {
}
protocol _ExpressibleByImageLiteral {
}
protocol _ExpressibleByFileReferenceLiteral {
}
protocol _DestructorSafeContainer {
}
@_rawLayout(like: Value, movesAsLike) struct ConstCell<Value> : ~Copyable where Value : ~Copyable {
deinit
}
@_eagerMove struct ContiguousArray<Element> : _DestructorSafeContainer {
typealias _Buffer = _ContiguousArrayBuffer<Element>
@_hasStorage var _buffer: _ContiguousArrayBuffer<Element>
}
extension ContiguousArray : _ArrayProtocol {
typealias AnyObject = Builtin.NativeObject
}
extension ContiguousArray : RandomAccessCollection, MutableCollection {
typealias Index = Int
typealias Indices = Range<Int>
typealias Iterator = IndexingIterator<ContiguousArray<Element>>
typealias Element = Element
typealias SubSequence = ArraySlice<Element>
}
extension ContiguousArray : ExpressibleByArrayLiteral {
typealias ArrayLiteralElement = Element
}
extension ContiguousArray : RangeReplaceableCollection {
}
extension ContiguousArray : CustomStringConvertible, CustomDebugStringConvertible {
}
extension ContiguousArray : Equatable where Element : Equatable {
}
extension ContiguousArray : Hashable where Element : Hashable {
}
extension ContiguousArray : @unchecked Sendable where Element : Sendable {
}
class __EmptyArrayStorage : __ContiguousArrayStorageBase {
deinit
}
@_hasStorage var _swiftEmptyArrayStorage: (Int, Int, Int, Int)
class __StaticArrayStorage : __ContiguousArrayStorageBase {
deinit
}
class _ContiguousArrayStorage<Element> : __ContiguousArrayStorageBase {
deinit
}
struct _ContiguousArrayBuffer<Element> : _ArrayBufferProtocol {
@_hasStorage var _storage: __ContiguousArrayStorageBase
typealias AnyObject = Builtin.NativeObject
}
extension _ContiguousArrayBuffer : RandomAccessCollection {
typealias Indices = Range<Int>
typealias Element = Element
typealias Index = Int
typealias Iterator = IndexingIterator<_ContiguousArrayBuffer<Element>>
typealias SubSequence = _SliceBuffer<Element>
}
struct _UnsafePartiallyInitializedContiguousArrayBuffer<Element> {
@_hasStorage var result: _ContiguousArrayBuffer<Element>
@_hasStorage var p: UnsafeMutablePointer<Element>
@_hasStorage var remainingCapacity: Int
}
extension _UnsafePartiallyInitializedContiguousArrayBuffer : Sendable {
}
protocol _HasContiguousBytes {
}
extension Array : _HasContiguousBytes {
}
extension ContiguousArray : _HasContiguousBytes {
}
extension UnsafeBufferPointer : @unsafe _HasContiguousBytes {
}
extension UnsafeMutableBufferPointer : @unsafe _HasContiguousBytes {
}
extension UnsafeRawBufferPointer : @unsafe _HasContiguousBytes {
}
extension UnsafeMutableRawBufferPointer : @unsafe _HasContiguousBytes {
}
extension String : _HasContiguousBytes {
}
extension Substring : _HasContiguousBytes {
}
typealias CChar = Int8
typealias CUnsignedChar = UInt8
typealias CUnsignedShort = UInt16
typealias CUnsignedInt = UInt32
typealias CUnsignedLong = UInt
typealias CUnsignedLongLong = UInt64
typealias CUnsignedInt128 = UInt128
typealias CSignedChar = Int8
typealias CShort = Int16
typealias CInt = Int32
typealias CLong = Int
typealias CLongLong = Int64
typealias CInt128 = Int128
typealias CFloat16 = Float16
typealias CFloat = Float
typealias CDouble = Double
typealias CLongDouble = Double
typealias CWideChar = Unicode.Scalar
typealias CChar8 = UInt8
typealias CChar16 = UInt16
typealias CChar32 = Unicode.Scalar
typealias CBool = Bool
struct OpaquePointer {
@_hasStorage var _rawValue: Builtin.RawPointer
}
extension OpaquePointer : Sendable {
}
extension OpaquePointer : ConvertibleToBytes {
}
extension OpaquePointer : Equatable {
}
extension OpaquePointer : @unsafe Hashable {
}
extension OpaquePointer : CustomDebugStringConvertible {
}
struct CVaListPointer {
@_hasStorage var _value: UnsafeMutableRawPointer
}
extension CVaListPointer : CustomDebugStringConvertible {
}
extension CVaListPointer : Sendable {
}
@_eagerMove struct Dictionary<Key, Value> where Key : Hashable {
typealias Element = (key: Key, value: Value)
@_hasStorage var _variant: Dictionary<Key, Value>._Variant
}
extension Dictionary : Sequence {
}
extension Dictionary : Collection {
typealias SubSequence = Slice<Dictionary<Key, Value>>
typealias Indices = DefaultIndices<Dictionary<Key, Value>>
}
extension Dictionary : ExpressibleByDictionaryLiteral {
typealias Key = Key
typealias Value = Value
}
extension Dictionary {
struct Keys : Collection, Equatable {
typealias Element = Key
typealias SubSequence = Slice<Dictionary<Key, Value>.Keys>
@_hasStorage var _variant: Dictionary<Key, Value>._Variant
typealias Index = Dictionary<Key, Value>.Index
typealias Indices = DefaultIndices<Dictionary<Key, Value>.Keys>
}
struct Values : MutableCollection {
typealias Element = Value
@_hasStorage var _variant: Dictionary<Key, Value>._Variant
typealias Index = Dictionary<Key, Value>.Index
typealias Indices = DefaultIndices<Dictionary<Key, Value>.Values>
typealias SubSequence = Slice<Dictionary<Key, Value>.Values>
}
}
extension Dictionary.Keys : CustomStringConvertible, CustomDebugStringConvertible {
}
extension Dictionary.Values : CustomStringConvertible, CustomDebugStringConvertible {
}
extension Dictionary.Keys {
struct Iterator : IteratorProtocol {
@_hasStorage var _base: Dictionary<Key, Value>.Iterator
typealias Element = Key
}
}
extension Dictionary.Keys : Hashable {
}
extension Dictionary.Values {
struct Iterator : IteratorProtocol {
@_hasStorage var _base: Dictionary<Key, Value>.Iterator
typealias Element = Value
}
}
extension Dictionary : Equatable where Value : Equatable {
}
extension Dictionary : Hashable where Value : Hashable {
}
extension Dictionary : _HasCustomAnyHashableRepresentation where Value : Hashable {
}
struct _DictionaryAnyHashableBox<Key, Value> : _AnyHashableBox where Key : Hashable, Value : Hashable {
@_hasStorage let _value: Dictionary<Key, Value>
@_hasStorage let _canonical: Dictionary<AnyHashable, AnyHashable>
}
extension Dictionary : CustomStringConvertible, CustomDebugStringConvertible {
}
enum _MergeError : Error {
case keyCollision
}
extension Dictionary {
struct Index {
enum _Variant {
case native(_HashTable.Index)
}
@_hasStorage var _variant: Dictionary<Key, Value>.Index._Variant
}
}
extension Dictionary.Index._Variant : @unchecked Sendable {
}
extension Dictionary.Index : Equatable {
}
extension Dictionary.Index : Comparable {
}
extension Dictionary.Index : Hashable {
}
extension Dictionary {
struct Iterator {
enum _Variant {
case native(_NativeDictionary<Key, Value>.Iterator)
}
@_hasStorage var _variant: Dictionary<Key, Value>.Iterator._Variant
}
}
extension Dictionary.Iterator._Variant : @unchecked Sendable where Key : Sendable, Value : Sendable {
}
extension Dictionary.Iterator : IteratorProtocol {
typealias Element = (key: Key, value: Value)
}
typealias DictionaryIndex<Key, Value> = Dictionary<Key, Value>.Index where Key : Hashable
typealias DictionaryIterator<Key, Value> = Dictionary<Key, Value>.Iterator where Key : Hashable
extension Dictionary : @unchecked Sendable where Key : Sendable, Value : Sendable {
}
extension Dictionary.Keys : @unchecked Sendable where Key : Sendable, Value : Sendable {
}
extension Dictionary.Values : @unchecked Sendable where Key : Sendable, Value : Sendable {
}
extension Dictionary.Keys.Iterator : @unchecked Sendable where Key : Sendable, Value : Sendable {
}
extension Dictionary.Values.Iterator : @unchecked Sendable where Key : Sendable, Value : Sendable {
}
extension Dictionary.Index : @unchecked Sendable where Key : Sendable, Value : Sendable {
}
extension Dictionary.Iterator : @unchecked Sendable where Key : Sendable, Value : Sendable {
}
struct _DictionaryBuilder<Key, Value> where Key : Hashable {
@_hasStorage var _target: _NativeDictionary<Key, Value>
@_hasStorage let _requestedCount: Int
}
extension _DictionaryBuilder : Sendable {
}
class __RawDictionaryStorage : __SwiftNativeNSDictionary {
@_hasStorage var _count: Int
@_hasStorage var _capacity: Int
@_hasStorage var _scale: Int8
@_hasStorage var _reservedScale: Int8
@_hasStorage var _extra: Int16
@_hasStorage var _age: Int32
@_hasStorage var _seed: Int
@_hasStorage var _rawKeys: UnsafeMutableRawPointer
@_hasStorage var _rawValues: UnsafeMutableRawPointer
deinit
}
class __EmptyDictionarySingleton : __RawDictionaryStorage {
deinit
}
@_hasStorage var _swiftEmptyDictionarySingleton: (Int, Int, Int, Int, UInt8, UInt8, UInt16, UInt32, Int, Int, Int, Int)
class _DictionaryStorage<Key, Value> : __RawDictionaryStorage, @unsafe _NSDictionaryCore where Key : Hashable {
deinit
}
protocol _DictionaryBuffer {
associatedtype Key
associatedtype Value
associatedtype Index
}
extension Dictionary {
struct _Variant {
@_hasStorage var object: _BridgeStorage<__RawDictionaryStorage>
}
}
extension Dictionary._Variant : _DictionaryBuffer {
typealias Element = (key: Key, value: Value)
typealias Index = Dictionary<Key, Value>.Index
typealias Key = Key
typealias Value = Value
}
enum _ApplicationError : Error {
case failed
}
struct DoubleKVector : ~Copyable {
@_hasStorage let buffer: UnsafeMutableBufferPointer<Int>
@_hasStorage let forwardOffset: Int
@_hasStorage let backwardOffset: Int
deinit
}
struct EditGraphRect : Equatable {
@_hasStorage var left: Int
@_hasStorage var top: Int
@_hasStorage var right: Int
@_hasStorage var bottom: Int
}
struct LinearMyers : ~Copyable {
@_hasStorage var kVector: DoubleKVector
}
struct DiscontiguousSlice<Base> where Base : Collection {
@_hasStorage var _base: Base
@_hasStorage let subranges: RangeSet<Base.Index>
}
extension DiscontiguousSlice : Sendable where Base : Sendable, Base.Index : Sendable {
}
extension DiscontiguousSlice : Equatable where Base.Element : Equatable {
}
extension DiscontiguousSlice : Hashable where Base.Element : Hashable {
}
extension DiscontiguousSlice : CustomStringConvertible {
}
extension DiscontiguousSlice {
struct Index {
@_hasStorage let _rangeOffset: Int
@_hasStorage let base: Base.Index
}
}
extension DiscontiguousSlice.Index : Equatable {
}
extension DiscontiguousSlice.Index : Hashable where Base.Index : Hashable {
}
extension DiscontiguousSlice.Index : Comparable {
}
extension DiscontiguousSlice.Index : CustomStringConvertible {
}
extension DiscontiguousSlice.Index : Sendable where Base.Index : Sendable {
}
extension DiscontiguousSlice : Sequence {
typealias Element = Base.Element
typealias Iterator = IndexingIterator<DiscontiguousSlice<Base>>
}
extension DiscontiguousSlice : Collection {
typealias SubSequence = DiscontiguousSlice<Base>
typealias Indices = DefaultIndices<DiscontiguousSlice<Base>>
}
extension DiscontiguousSlice : BidirectionalCollection where Base : BidirectionalCollection {
}
struct Double {
@_hasStorage var _value: Builtin.FPIEEE64
}
extension Double : CustomStringConvertible {
}
extension Double : CustomDebugStringConvertible {
}
extension Double : TextOutputStreamable {
}
extension Double : BinaryFloatingPoint {
typealias Magnitude = Double
typealias Exponent = Int
typealias RawSignificand = UInt64
typealias FloatLiteralType = Double
typealias RawExponent = UInt
}
extension Double : _ExpressibleByBuiltinIntegerLiteral, ExpressibleByIntegerLiteral {
typealias IntegerLiteralType = Int64
}
extension Double : _ExpressibleByBuiltinFloatLiteral {
}
extension Double : Hashable {
}
extension Double : _HasCustomAnyHashableRepresentation {
}
extension Double : Sendable {
}
extension Double : Strideable {
typealias Stride = Double
}
struct _DoubleAnyHashableBox : _AnyHashableBox {
typealias Base = Double
@_hasStorage let _value: Double
}
extension Double : ConvertibleToBytes {
}
extension Double : ConvertibleFromBytes {
}
struct LazyDropWhileSequence<Base> where Base : Sequence {
typealias Element = Base.Element
@_hasStorage var _base: Base
@_hasStorage let _predicate: (Base.Element) -> Bool
}
extension LazyDropWhileSequence : Sendable {
}
extension LazyDropWhileSequence {
struct Iterator {
typealias Element = Base.Element
@_hasStorage var _predicateHasFailed: Bool
@_hasStorage var _base: Base.Iterator
@_hasStorage let _predicate: (Base.Element) -> Bool
}
}
extension LazyDropWhileSequence.Iterator : Sendable {
}
extension LazyDropWhileSequence.Iterator : IteratorProtocol {
}
extension LazyDropWhileSequence : Sequence {
}
extension LazyDropWhileSequence : LazySequenceProtocol {
typealias Elements = LazyDropWhileSequence<Base>
}
typealias LazyDropWhileCollection<T> = LazyDropWhileSequence<T> where T : Collection
extension LazyDropWhileCollection : Collection where Base : Collection {
typealias SubSequence = Slice<LazyDropWhileSequence<Base>>
typealias Index = Base.Index
typealias Indices = DefaultIndices<LazyDropWhileSequence<Base>>
}
extension LazyDropWhileCollection : BidirectionalCollection where Base : BidirectionalCollection {
}
extension LazyDropWhileCollection : LazyCollectionProtocol where Base : Collection {
}
struct Duration : Sendable {
@_hasStorage var _low: UInt64
@_hasStorage var _high: Int64
}
extension Duration : Decodable & Encodable {
}
extension Duration : Hashable {
}
extension Duration : Equatable {
}
extension Duration : Comparable {
}
extension Duration : AdditiveArithmetic {
}
extension Duration : CustomStringConvertible {
}
extension Duration : DurationProtocol {
}
extension Duration : ConvertibleToBytes, ConvertibleFromBytes {
}
protocol DurationProtocol : AdditiveArithmetic, Comparable, Sendable {
}
struct DynamicCastFlags {
}
struct ValueWitnessFlags {
}
enum ExistentialTypeRepresentation : UInt8 {
case opaque
case `class`
case error
typealias RawValue = UInt8
}
enum MetadataKind : Equatable {
case `class`
case `struct`
case `enum`
case existential(ExistentialTypeRepresentation)
}
enum DynamicCastResult {
case failure
case successViaCopy
case successViaTake
case testSuccess
}
struct ClassMetadata {
@_hasStorage var superclassMetadata: UnsafePointer<ClassMetadata>?
@_hasStorage var destroy: UnsafeRawPointer
@_hasStorage var ivarDestroyer: UnsafeRawPointer?
}
struct HeapObject {
@_hasStorage var metadata: UnsafeRawPointer?
@_hasStorage var refcount: Int
}
@_hasStorage var _emptyBoxStorage: (Int, Int)
@_hasStorage var _errorMetadataStorage: (superclass: UnsafeRawPointer?, destroy: UnsafeRawPointer?, ivarDestroyer: UnsafeRawPointer?)
@_hasStorage var _errorMetadataInitialized: Bool
@_hasStorage var _errorBoxDestroyImplRef: (Builtin.RawPointer) -> ()
typealias WeakReference = UnsafeMutablePointer<HeapObject>
typealias WeakSlot = UnsafeMutablePointer<UnsafeMutablePointer<HeapObject>?>
typealias _Unwind_Action = Int32
typealias _Unwind_Reason_Code = Int32
protocol Encodable {
}
protocol Decodable {
}
typealias Codable = Decodable & Encodable
protocol CodingKey {
}
struct KeyedDecodingContainer<K> where K : CodingKey {
}
struct KeyedEncodingContainer<K> where K : CodingKey {
}
protocol UnkeyedDecodingContainer {
}
protocol UnkeyedEncodingContainer {
}
protocol SingleValueDecodingContainer {
}
protocol SingleValueEncodingContainer {
}
protocol Encoder {
}
protocol Decoder {
}
enum DecodingError : Error {
struct Context : Sendable {
}
case typeMismatch(any Any.Type, DecodingError.Context)
case valueNotFound(any Any.Type, DecodingError.Context)
case keyNotFound(any CodingKey, DecodingError.Context)
case dataCorrupted(DecodingError.Context)
}
struct EmptyCollection<Element> {
}
extension EmptyCollection {
struct Iterator {
}
}
extension EmptyCollection.Iterator : IteratorProtocol, Sequence {
typealias Element = Element
typealias Iterator = EmptyCollection<Element>.Iterator
}
extension EmptyCollection : Sequence {
typealias Element = Element
}
extension EmptyCollection : RandomAccessCollection, MutableCollection {
typealias Index = Int
typealias Indices = Range<Int>
typealias SubSequence = EmptyCollection<Element>
}
extension EmptyCollection : Equatable {
}
extension EmptyCollection : Sendable {
}
extension EmptyCollection.Iterator : Sendable {
}
extension EmptyCollection : Hashable {
}
struct EnumeratedSequence<Base> where Base : Sequence {
@_hasStorage var _base: Base
}
extension EnumeratedSequence : Sendable where Base : Sendable {
}
extension EnumeratedSequence {
struct Iterator {
@_hasStorage var _base: Base.Iterator
@_hasStorage var _count: Int
}
}
extension EnumeratedSequence.Iterator : Sendable where Base.Iterator : Sendable {
}
extension EnumeratedSequence.Iterator : IteratorProtocol, Sequence {
typealias Element = (offset: Int, element: Base.Element)
typealias Iterator = EnumeratedSequence<Base>.Iterator
}
extension EnumeratedSequence : Sequence {
typealias Element = (offset: Int, element: Base.Element)
}
extension EnumeratedSequence : Collection where Base : Collection {
struct Index {
@_hasStorage let base: Base.Index
@_hasStorage let _offset: Int
}
typealias Indices = DefaultIndices<EnumeratedSequence<Base>>
typealias SubSequence = Slice<EnumeratedSequence<Base>>
}
extension EnumeratedSequence.Index : Comparable {
}
extension EnumeratedSequence : BidirectionalCollection where Base : RandomAccessCollection {
}
extension EnumeratedSequence : RandomAccessCollection where Base : RandomAccessCollection {
}
protocol Equatable : ~Copyable, ~Escapable {
}
protocol Error : Sendable {
}
@_hasStorage let ValueBufferSize: Int
@_hasStorage let TrackingFlag: UInt
@_hasStorage let ActionMask: UInt
typealias AccessPointer = UnsafeMutablePointer<Access>
struct Access {
enum Action : UInt {
case read
case modify
typealias RawValue = UInt
}
struct NextAndAction {
@_hasStorage var rawValue: UInt
}
@_hasStorage var location: UnsafeRawPointer?
@_hasStorage var pc: UnsafeRawPointer?
@_hasStorage var nextAndAction: Access.NextAndAction
}
struct AnyIterator<Element> {
@_hasStorage let _box: _AnyIteratorBoxBase<Element>
}
extension AnyIterator : Sendable {
}
extension AnyIterator : IteratorProtocol {
typealias Element = Element
}
extension AnyIterator : Sequence {
typealias Iterator = AnyIterator<Element>
}
struct _ClosureBasedIterator<Element> : IteratorProtocol {
@_hasStorage let _body: () -> Element?
typealias Element = Element
}
extension _ClosureBasedIterator : Sendable {
}
class _AnyIteratorBoxBase<Element> : IteratorProtocol {
deinit
typealias Element = Element
}
extension _AnyIteratorBoxBase : Sendable {
}
class _IteratorBox<Base> : _AnyIteratorBoxBase<Base.Element> where Base : IteratorProtocol {
deinit
@_hasStorage var _base: Base
}
class _AnySequenceBox<Element> {
deinit
}
extension _AnySequenceBox : Sendable {
}
class _AnyCollectionBox<Element> : _AnySequenceBox<Element> {
deinit
@_hasStorage let _startIndex: any _AnyIndexBox
@_hasStorage let _endIndex: any _AnyIndexBox
}
class _AnyBidirectionalCollectionBox<Element> : _AnyCollectionBox<Element> {
deinit
}
class _AnyRandomAccessCollectionBox<Element> : _AnyBidirectionalCollectionBox<Element> {
deinit
}
class _SequenceBox<S> : _AnySequenceBox<S.Element> where S : Sequence {
typealias Element = S.Element
deinit
@_hasStorage var _base: S
}
class _CollectionBox<S> : _AnyCollectionBox<S.Element> where S : Collection {
typealias Element = S.Element
deinit
@_hasStorage var _base: S
}
class _BidirectionalCollectionBox<S> : _AnyBidirectionalCollectionBox<S.Element> where S : BidirectionalCollection {
typealias Element = S.Element
deinit
@_hasStorage var _base: S
}
class _RandomAccessCollectionBox<S> : _AnyRandomAccessCollectionBox<S.Element> where S : RandomAccessCollection {
typealias Element = S.Element
deinit
@_hasStorage var _base: S
}
struct _ClosureBasedSequence<Iterator> where Iterator : IteratorProtocol {
@_hasStorage var _makeUnderlyingIterator: () -> Iterator
}
extension _ClosureBasedSequence : Sendable {
}
extension _ClosureBasedSequence : Sequence {
typealias Element = Iterator.Element
typealias Iterator = Iterator
}
struct AnySequence<Element> {
@_hasStorage let _box: _AnySequenceBox<Element>
}
extension AnySequence : Sendable {
}
extension AnySequence : Sequence {
typealias Iterator = AnyIterator<Element>
typealias Element = Element
}
protocol _AnyIndexBox : AnyObject {
}
class _IndexBox<BaseIndex> : _AnyIndexBox where BaseIndex : Comparable {
@_hasStorage var _base: BaseIndex
deinit
}
extension _IndexBox : Sendable {
}
struct AnyIndex {
@_hasStorage var _box: any _AnyIndexBox
}
extension AnyIndex : Sendable {
}
extension AnyIndex : Comparable {
}
protocol _AnyCollectionProtocol : Collection {
}
struct AnyCollection<Element> {
@_hasStorage let _box: _AnyCollectionBox<Element>
}
extension AnyCollection : Sendable {
}
extension AnyCollection : Collection {
typealias Indices = DefaultIndices<AnyCollection<Element>>
typealias Iterator = AnyIterator<Element>
typealias Index = AnyIndex
typealias SubSequence = AnyCollection<Element>
typealias Element = Element
}
extension AnyCollection : _AnyCollectionProtocol {
}
struct AnyBidirectionalCollection<Element> {
@_hasStorage let _box: _AnyBidirectionalCollectionBox<Element>
}
extension AnyBidirectionalCollection : Sendable {
}
extension AnyBidirectionalCollection : BidirectionalCollection {
typealias Indices = DefaultIndices<AnyBidirectionalCollection<Element>>
typealias Iterator = AnyIterator<Element>
typealias Index = AnyIndex
typealias SubSequence = AnyBidirectionalCollection<Element>
typealias Element = Element
}
extension AnyBidirectionalCollection : _AnyCollectionProtocol {
}
struct AnyRandomAccessCollection<Element> {
@_hasStorage let _box: _AnyRandomAccessCollectionBox<Element>
}
extension AnyRandomAccessCollection : Sendable {
}
extension AnyRandomAccessCollection : RandomAccessCollection {
typealias Indices = DefaultIndices<AnyRandomAccessCollection<Element>>
typealias Iterator = AnyIterator<Element>
typealias Index = AnyIndex
typealias SubSequence = AnyRandomAccessCollection<Element>
typealias Element = Element
}
extension AnyRandomAccessCollection : _AnyCollectionProtocol {
}
struct LazyFilterSequence<Base> where Base : Sequence {
@_hasStorage var _base: Base
@_hasStorage let _predicate: (Base.Element) -> Bool
}
extension LazyFilterSequence : Sendable {
}
extension LazyFilterSequence {
struct Iterator {
@_hasStorage var _base: Base.Iterator
@_hasStorage let _predicate: (Base.Element) -> Bool
}
}
extension LazyFilterSequence.Iterator : Sendable {
}
extension LazyFilterSequence.Iterator : IteratorProtocol, Sequence {
typealias Element = Base.Element
typealias Iterator = LazyFilterSequence<Base>.Iterator
}
extension LazyFilterSequence : Sequence {
typealias Element = Base.Element
}
extension LazyFilterSequence : LazySequenceProtocol {
typealias Elements = LazyFilterSequence<Base>
}
typealias LazyFilterCollection<T> = LazyFilterSequence<T> where T : Collection
extension LazyFilterCollection : Collection where Base : Collection {
typealias SubSequence = LazyFilterSequence<Base.SubSequence>
typealias Index = Base.Index
typealias Indices = DefaultIndices<LazyFilterSequence<Base>>
}
extension LazyFilterCollection : LazyCollectionProtocol where Base : Collection {
}
extension LazyFilterCollection : BidirectionalCollection where Base : BidirectionalCollection {
}
struct FlattenSequence<Base> where Base : Sequence, Base.Element : Sequence {
@_hasStorage var _base: Base
}
extension FlattenSequence : Sendable where Base : Sendable {
}
extension FlattenSequence {
struct Iterator {
@_hasStorage var _base: Base.Iterator
@_hasStorage var _inner: Base.Element.Iterator?
}
}
extension FlattenSequence.Iterator : Sendable where Base.Iterator : Sendable, Base.Element.Iterator : Sendable {
}
extension FlattenSequence.Iterator : IteratorProtocol {
typealias Element = Base.Element.Element
}
extension FlattenSequence.Iterator : Sequence {
typealias Iterator = FlattenSequence<Base>.Iterator
}
extension FlattenSequence : Sequence {
typealias Element = Base.Element.Element
}
typealias FlattenCollection<T> = FlattenSequence<T> where T : Collection, T.Element : Collection
extension FlattenSequence where Base : Collection, Base.Element : Collection {
struct Index {
@_hasStorage let _outer: Base.Index
@_hasStorage let _inner: Base.Element.Index?
}
}
extension FlattenSequence.Index : Sendable where Base.Index : Sendable, Base.Element.Index : Sendable {
}
extension FlattenSequence.Index : Equatable {
}
extension FlattenSequence.Index : Comparable {
}
extension FlattenSequence.Index : Hashable where Base.Index : Hashable, Base.Element.Index : Hashable {
}
extension FlattenCollection : Collection where Base : Collection, Base.Element : Collection {
typealias Indices = DefaultIndices<FlattenSequence<Base>>
typealias SubSequence = Slice<FlattenSequence<Base>>
}
extension FlattenCollection : BidirectionalCollection where Base : BidirectionalCollection, Base.Element : BidirectionalCollection {
}
struct Float {
@_hasStorage var _value: Builtin.FPIEEE32
}
extension Float : CustomStringConvertible {
}
extension Float : CustomDebugStringConvertible {
}
extension Float : TextOutputStreamable {
}
extension Float : BinaryFloatingPoint {
typealias Magnitude = Float
typealias Exponent = Int
typealias RawSignificand = UInt32
typealias FloatLiteralType = Float
typealias RawExponent = UInt
}
extension Float : _ExpressibleByBuiltinIntegerLiteral, ExpressibleByIntegerLiteral {
typealias IntegerLiteralType = Int64
}
extension Float : _ExpressibleByBuiltinFloatLiteral {
}
extension Float : Hashable {
}
extension Float : _HasCustomAnyHashableRepresentation {
}
extension Float : Sendable {
}
extension Float : Strideable {
typealias Stride = Float
}
struct _FloatAnyHashableBox : _AnyHashableBox {
typealias Base = Float
@_hasStorage let _value: Float
}
extension Float : ConvertibleToBytes {
}
extension Float : ConvertibleFromBytes {
}
struct Float16 {
@_hasStorage var _value: Builtin.FPIEEE16
}
extension Float16 : CustomStringConvertible {
}
extension Float16 : CustomDebugStringConvertible {
}
extension Float16 : TextOutputStreamable {
}
extension Float16 : BinaryFloatingPoint {
typealias Magnitude = Float16
typealias Exponent = Int
typealias RawSignificand = UInt16
typealias FloatLiteralType = Float16
typealias RawExponent = UInt
}
extension Float16 : _ExpressibleByBuiltinIntegerLiteral, ExpressibleByIntegerLiteral {
typealias IntegerLiteralType = Int64
}
extension Float16 : _ExpressibleByBuiltinFloatLiteral {
}
extension Float16 : Hashable {
}
extension Float16 : Sendable {
}
extension Float16 : Strideable {
typealias Stride = Float16
}
extension Float16 : ConvertibleToBytes {
}
extension Float16 : ConvertibleFromBytes {
}
struct Float80 {
}
protocol FloatingPoint : Hashable, SignedNumeric, Strideable where Self == Self.Magnitude {
associatedtype Exponent : SignedInteger
}
enum FloatingPointSign : Int, Sendable {
case plus
case minus
typealias RawValue = Int
}
enum FloatingPointClassification : Sendable {
case signalingNaN
case quietNaN
case negativeInfinity
case negativeNormal
case negativeSubnormal
case negativeZero
case positiveZero
case positiveSubnormal
case positiveNormal
case positiveInfinity
}
enum FloatingPointRoundingRule : Sendable {
case toNearestOrAwayFromZero
case toNearestOrEven
case up
case down
case towardZero
case awayFromZero
}
protocol BinaryFloatingPoint : ExpressibleByFloatLiteral, FloatingPoint {
associatedtype RawSignificand : UnsignedInteger
associatedtype RawExponent : UnsignedInteger
}
@_hasStorage let _hexdigit: _InlineArray<256, UInt8>
@_hasStorage let powersOf10_Float: _InlineArray<110, UInt64>
@_hasStorage let powersOf10_CoarseBinary64: _InlineArray<30, UInt64>
struct TargetFormat {
@_hasStorage let significandBits: Int
@_hasStorage let minBinaryExponent: Int
@_hasStorage let maxBinaryExponent: Int
@_hasStorage let minDecimalExponent: Int
@_hasStorage let maxDecimalExponent: Int
@_hasStorage let maxDecimalMidpointDigits: Int
}
enum ParseResult {
case decimal(digits: UInt64, base10Exponent: Int16, unparsedDigitCount: UInt16, firstUnparsedDigitOffset: UInt16, leadingDigitCount: UInt8, sign: FloatingPointSign)
case binary(significand: UInt64, significandHigh: UInt64, exponent: Int16, sign: FloatingPointSign)
case zero(sign: FloatingPointSign)
case infinity(sign: FloatingPointSign)
case nan(payload: UInt64, payloadHigh: UInt64, signaling: Bool, sign: FloatingPointSign)
case failure
}
typealias MPWord = UInt32
typealias MPDWord = UInt64
@_hasStorage let powersOfFive_32: _InlineArray<14, UInt32>
@_hasStorage let powersOfFive_64: _InlineArray<14, UInt64>
@_hasStorage let powersOfFive: _InlineArray<98, UInt32>
@_hasStorage let powersOfFive_maxPower: Int
@_hasStorage let floatPowersOf10_exact: _InlineArray<11, Float>
@_hasStorage let doublePowersOf10_exact: _InlineArray<23, Double>
extension Float16 : LosslessStringConvertible {
}
extension Float : LosslessStringConvertible {
}
extension Double : LosslessStringConvertible {
}
@_hasStorage let powersOf10_Float16: _InlineArray<8, UInt32>
@_hasStorage let asciiDigitTable: _InlineArray<100, UInt16>
@_hasStorage let hexdigits: _InlineArray<16, UInt8>
struct _UInt256 {
@_hasStorage var high: UInt128
@_hasStorage var low: UInt128
}
@_hasStorage let powersOf10_Float32: _InlineArray<84, UInt64>
@_hasStorage let powersOf10_Exact128: _InlineArray<112, UInt64>
@_hasStorage let powersOf10_Binary64: _InlineArray<58, UInt64>
@_hasStorage let powersOf10_Binary128_Medium: _InlineArray<64, UInt64>
@_hasStorage let powersOf10_Binary128_Coarse: _InlineArray<48, UInt64>
protocol ConvertibleToBytes {
}
protocol ConvertibleFromBytes : BitwiseCopyable {
}
typealias FullyInhabited = ConvertibleFromBytes & ConvertibleToBytes
protocol Hashable : Equatable, ~Copyable, ~Escapable {
}
extension Hasher {
struct _TailBuffer {
@_hasStorage var value: UInt64
}
}
extension Hasher {
struct _Core {
@_hasStorage var _buffer: Hasher._TailBuffer
@_hasStorage var _state: Hasher._State
}
}
@_hasStorage var _swift_stdlib_Hashing_parameters: _SwiftHashingParameters
struct Hasher {
@_hasStorage var _core: Hasher._Core
}
protocol _HashTableDelegate {
}
struct _HashTable {
typealias Word = _UnsafeBitset.Word
@_hasStorage var words: UnsafeMutablePointer<_UnsafeBitset.Word>
@_hasStorage let bucketMask: Int
}
extension _HashTable : Sendable {
}
extension _HashTable {
struct Bucket {
@_hasStorage var offset: Int
}
}
extension _HashTable.Bucket : Equatable {
}
extension _HashTable.Bucket : Comparable {
}
extension _HashTable {
struct Index {
@_hasStorage let bucket: _HashTable.Bucket
@_hasStorage let age: Int32
}
}
extension _HashTable.Index : Equatable {
}
extension _HashTable.Index : Comparable {
}
extension _HashTable : @unsafe Sequence {
struct Iterator : @unsafe IteratorProtocol {
@_hasStorage let hashTable: _HashTable
@_hasStorage var wordIndex: Int
@_hasStorage var word: _UnsafeBitset.Word
typealias Element = _HashTable.Bucket
}
typealias Element = _HashTable.Bucket
}
extension _HashTable.Iterator : Sendable {
}
protocol Identifiable<ID> {
associatedtype ID : Hashable
}
struct DefaultIndices<Elements> where Elements : Collection {
@_hasStorage var _elements: Elements
@_hasStorage var _startIndex: Elements.Index
@_hasStorage var _endIndex: Elements.Index
}
extension DefaultIndices : Collection {
typealias Index = Elements.Index
typealias Element = Elements.Index
typealias Indices = DefaultIndices<Elements>
typealias SubSequence = DefaultIndices<Elements>
typealias Iterator = IndexingIterator<DefaultIndices<Elements>>
}
extension DefaultIndices : BidirectionalCollection where Elements : BidirectionalCollection {
}
extension DefaultIndices : RandomAccessCollection where Elements : RandomAccessCollection {
}
extension DefaultIndices : Sendable where Elements : Sendable, Elements.Index : Sendable {
}
@_addressableForDependencies struct InlineArray<let count : Int, Element> : ~Copyable where Element : ~Copyable {
@_hasStorage var _storage: Builtin.FixedArray<τ_0_0, τ_0_1>
}
extension InlineArray : Copyable where Element : Copyable {
}
extension InlineArray : BitwiseCopyable where Element : BitwiseCopyable {
}
extension InlineArray : @unchecked Sendable where Element : Sendable, Element : ~Copyable {
}
extension InlineArray where Element : ~Copyable {
typealias Element = Element
typealias Index = Int
}
extension InlineArray : Iterable where Element : ~Copyable {
typealias BorrowingIterator = Span<Element>.BorrowingIterator
typealias Failure = Never
}
extension InlineArray : ConvertibleToBytes where Element : ConvertibleToBytes {
}
extension InlineArray : ConvertibleFromBytes where Element : ConvertibleFromBytes {
}
extension InlineArray : Equatable where Element : Equatable, Element : ~Copyable {
}
extension InlineArray : Hashable where Element : Hashable, Element : ~Copyable {
}
protocol InstantProtocol<Duration> : Comparable, Hashable, Sendable {
associatedtype Duration : DurationProtocol
}
struct Int128 : Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Int128
}
extension Int128 : ExpressibleByIntegerLiteral, _ExpressibleByBuiltinIntegerLiteral {
typealias IntegerLiteralType = Int128
}
extension Int128 : Equatable {
}
extension Int128 : Comparable {
}
extension Int128 : Hashable {
}
extension Int128 : AdditiveArithmetic {
}
extension Int128 : SignedNumeric {
typealias Magnitude = UInt128
}
extension Int128 : BinaryInteger {
typealias Stride = Int
typealias Words = UInt128.Words
}
extension Int128 : FixedWidthInteger, SignedInteger {
}
extension Int128 : ConvertibleToBytes, ConvertibleFromBytes {
}
protocol AdditiveArithmetic : Equatable {
}
protocol Numeric : AdditiveArithmetic, ExpressibleByIntegerLiteral {
associatedtype Magnitude : Comparable, Numeric
}
protocol SignedNumeric : Numeric {
}
protocol BinaryInteger : CustomStringConvertible, Hashable, Numeric, Strideable where Self.Magnitude : BinaryInteger, Self.Magnitude == Self.Magnitude.Magnitude {
associatedtype Words : RandomAccessCollection where Self.Words.Element == UInt, Self.Words.Index == Int
}
protocol FixedWidthInteger : BinaryInteger, LosslessStringConvertible where Self.Magnitude : FixedWidthInteger, Self.Magnitude : UnsignedInteger, Self.Stride : FixedWidthInteger, Self.Stride : SignedInteger {
}
protocol UnsignedInteger : BinaryInteger {
}
protocol SignedInteger : BinaryInteger, SignedNumeric {
}
struct UInt8 : FixedWidthInteger, UnsignedInteger, _ExpressibleByBuiltinIntegerLiteral {
typealias IntegerLiteralType = UInt8
@_hasStorage var _value: Builtin.Int8
struct Words : RandomAccessCollection, Sendable {
typealias Indices = Range<Int>
typealias SubSequence = Slice<UInt8.Words>
@_hasStorage var _value: UInt8
typealias Element = UInt
typealias Index = Int
typealias Iterator = IndexingIterator<UInt8.Words>
}
typealias Magnitude = UInt8
typealias Stride = Int
}
extension UInt8 : Hashable {
}
extension UInt8 : _HasCustomAnyHashableRepresentation {
}
extension UInt8 : Sendable {
}
extension UInt8 : ConvertibleToBytes, ConvertibleFromBytes {
}
struct Int8 : FixedWidthInteger, SignedInteger, _ExpressibleByBuiltinIntegerLiteral {
typealias IntegerLiteralType = Int8
@_hasStorage var _value: Builtin.Int8
struct Words : RandomAccessCollection, Sendable {
typealias Indices = Range<Int>
typealias SubSequence = Slice<Int8.Words>
@_hasStorage var _value: Int8
typealias Element = UInt
typealias Index = Int
typealias Iterator = IndexingIterator<Int8.Words>
}
typealias Magnitude = UInt8
typealias Stride = Int
}
extension Int8 : Hashable {
}
extension Int8 : _HasCustomAnyHashableRepresentation {
}
extension Int8 : Sendable {
}
extension Int8 : ConvertibleToBytes, ConvertibleFromBytes {
}
struct UInt16 : FixedWidthInteger, UnsignedInteger, _ExpressibleByBuiltinIntegerLiteral {
typealias IntegerLiteralType = UInt16
@_hasStorage var _value: Builtin.Int16
struct Words : RandomAccessCollection, Sendable {
typealias Indices = Range<Int>
typealias SubSequence = Slice<UInt16.Words>
@_hasStorage var _value: UInt16
typealias Element = UInt
typealias Index = Int
typealias Iterator = IndexingIterator<UInt16.Words>
}
typealias Magnitude = UInt16
typealias Stride = Int
}
extension UInt16 : Hashable {
}
extension UInt16 : _HasCustomAnyHashableRepresentation {
}
extension UInt16 : Sendable {
}
extension UInt16 : ConvertibleToBytes, ConvertibleFromBytes {
}
struct Int16 : FixedWidthInteger, SignedInteger, _ExpressibleByBuiltinIntegerLiteral {
typealias IntegerLiteralType = Int16
@_hasStorage var _value: Builtin.Int16
struct Words : RandomAccessCollection, Sendable {
typealias Indices = Range<Int>
typealias SubSequence = Slice<Int16.Words>
@_hasStorage var _value: Int16
typealias Element = UInt
typealias Index = Int
typealias Iterator = IndexingIterator<Int16.Words>
}
typealias Magnitude = UInt16
typealias Stride = Int
}
extension Int16 : Hashable {
}
extension Int16 : _HasCustomAnyHashableRepresentation {
}
extension Int16 : Sendable {
}
extension Int16 : ConvertibleToBytes, ConvertibleFromBytes {
}
struct UInt32 : FixedWidthInteger, UnsignedInteger, _ExpressibleByBuiltinIntegerLiteral {
typealias IntegerLiteralType = UInt32
@_hasStorage var _value: Builtin.Int32
struct Words : RandomAccessCollection, Sendable {
typealias Indices = Range<Int>
typealias SubSequence = Slice<UInt32.Words>
@_hasStorage var _value: UInt32
typealias Element = UInt
typealias Index = Int
typealias Iterator = IndexingIterator<UInt32.Words>
}
typealias Magnitude = UInt32
typealias Stride = Int
}
extension UInt32 : Hashable {
}
extension UInt32 : _HasCustomAnyHashableRepresentation {
}
extension UInt32 : Sendable {
}
extension UInt32 : ConvertibleToBytes, ConvertibleFromBytes {
}
struct Int32 : FixedWidthInteger, SignedInteger, _ExpressibleByBuiltinIntegerLiteral {
typealias IntegerLiteralType = Int32
@_hasStorage var _value: Builtin.Int32
struct Words : RandomAccessCollection, Sendable {
typealias Indices = Range<Int>
typealias SubSequence = Slice<Int32.Words>
@_hasStorage var _value: Int32
typealias Element = UInt
typealias Index = Int
typealias Iterator = IndexingIterator<Int32.Words>
}
typealias Magnitude = UInt32
typealias Stride = Int
}
extension Int32 : Hashable {
}
extension Int32 : _HasCustomAnyHashableRepresentation {
}
extension Int32 : Sendable {
}
extension Int32 : ConvertibleToBytes, ConvertibleFromBytes {
}
struct UInt64 : FixedWidthInteger, UnsignedInteger, _ExpressibleByBuiltinIntegerLiteral {
typealias IntegerLiteralType = UInt64
@_hasStorage var _value: Builtin.Int64
struct Words : RandomAccessCollection, Sendable {
typealias Indices = Range<Int>
typealias SubSequence = Slice<UInt64.Words>
@_hasStorage var _value: UInt64
typealias Element = UInt
typealias Index = Int
typealias Iterator = IndexingIterator<UInt64.Words>
}
typealias Magnitude = UInt64
typealias Stride = Int
}
extension UInt64 : Hashable {
}
extension UInt64 : _HasCustomAnyHashableRepresentation {
}
extension UInt64 : Sendable {
}
extension UInt64 : ConvertibleToBytes, ConvertibleFromBytes {
}
struct Int64 : FixedWidthInteger, SignedInteger, _ExpressibleByBuiltinIntegerLiteral {
typealias IntegerLiteralType = Int64
@_hasStorage var _value: Builtin.Int64
struct Words : RandomAccessCollection, Sendable {
typealias Indices = Range<Int>
typealias SubSequence = Slice<Int64.Words>
@_hasStorage var _value: Int64
typealias Element = UInt
typealias Index = Int
typealias Iterator = IndexingIterator<Int64.Words>
}
typealias Magnitude = UInt64
typealias Stride = Int
}
extension Int64 : Hashable {
}
extension Int64 : _HasCustomAnyHashableRepresentation {
}
extension Int64 : Sendable {
}
extension Int64 : ConvertibleToBytes, ConvertibleFromBytes {
}
struct UInt : FixedWidthInteger, UnsignedInteger, _ExpressibleByBuiltinIntegerLiteral {
typealias IntegerLiteralType = UInt
@_hasStorage var _value: Builtin.Int64
struct Words : RandomAccessCollection, Sendable {
typealias Indices = Range<Int>
typealias SubSequence = Slice<UInt.Words>
@_hasStorage var _value: UInt
typealias Element = UInt
typealias Index = Int
typealias Iterator = IndexingIterator<UInt.Words>
}
typealias Magnitude = UInt
typealias Stride = Int
}
extension UInt : Hashable {
}
extension UInt : _HasCustomAnyHashableRepresentation {
}
extension UInt : Sendable {
}
extension UInt : ConvertibleToBytes, ConvertibleFromBytes {
}
struct Int : FixedWidthInteger, SignedInteger, _ExpressibleByBuiltinIntegerLiteral {
typealias IntegerLiteralType = Int
@_hasStorage var _value: Builtin.Int64
struct Words : RandomAccessCollection, Sendable {
typealias Indices = Range<Int>
typealias SubSequence = Slice<Int.Words>
@_hasStorage var _value: Int
typealias Element = UInt
typealias Index = Int
typealias Iterator = IndexingIterator<Int.Words>
}
typealias Magnitude = UInt
typealias Stride = Int
}
extension Int : Hashable {
}
extension Int : _HasCustomAnyHashableRepresentation {
}
extension Int : Sendable {
}
extension Int : ConvertibleToBytes, ConvertibleFromBytes {
}
struct _IntegerAnyHashableBox<Base> : _AnyHashableBox where Base : FixedWidthInteger {
@_hasStorage let _value: Base
}
struct JoinedSequence<Base> where Base : Sequence, Base.Element : Sequence {
typealias Element = Base.Element.Element
@_hasStorage var _base: Base
@_hasStorage var _separator: ContiguousArray<Base.Element.Element>
}
extension JoinedSequence : Sendable where Base : Sendable, Base.Element.Element : Sendable {
}
extension JoinedSequence {
struct Iterator {
enum _JoinIteratorState {
case start
case generatingElements
case generatingSeparator
case end
}
@_hasStorage var _base: Base.Iterator
@_hasStorage var _inner: Base.Element.Iterator?
@_hasStorage var _separatorData: ContiguousArray<Base.Element.Element>
@_hasStorage var _separator: IndexingIterator<ContiguousArray<Base.Element.Element>>?
@_hasStorage var _state: JoinedSequence<Base>.Iterator._JoinIteratorState
}
}
extension JoinedSequence.Iterator : Sendable where Base.Iterator : Sendable, Base.Element.Element : Sendable, Base.Element.Iterator : Sendable {
}
extension JoinedSequence.Iterator : IteratorProtocol {
typealias Element = Base.Element.Element
}
extension JoinedSequence : Sequence {
}
@_alignment(16) struct _SixteenAligned {
@_hasStorage let x: UInt8
}
class AnyKeyPath : _AppendKeyPath {
@_hasStorage var _kvcKeyPathStringPtr: UnsafePointer<Int8>?
deinit
}
extension AnyKeyPath : Hashable {
}
class PartialKeyPath<Root> : AnyKeyPath {
deinit
}
enum KeyPathKind {
case readOnly, value, reference
}
class KeyPath<Root, Value> : PartialKeyPath<Root> {
class var _rootAndValueType: (root: any Any.Type, value: any Any.Type) {
}
typealias Kind = KeyPathKind
deinit
}
class WritableKeyPath<Root, Value> : KeyPath<Root, Value> {
deinit
}
class ReferenceWritableKeyPath<Root, Value> : WritableKeyPath<Root, Value> {
class var kind: KeyPathKind {
}
deinit
}
enum KeyPathComponentKind {
case external
case `struct`
case `class`
case computed
case optionalChain
case optionalForce
case optionalWrap
}
struct ComputedPropertyID : Hashable {
@_hasStorage var value: Int
@_hasStorage var kind: KeyPathComputedIDKind
}
struct ComputedAccessorsPtr {
@_hasStorage let _value: UnsafeRawPointer
typealias Getter<CurValue, NewValue> = @convention(thin) (CurValue, UnsafeRawPointer, Int) -> NewValue
typealias NonmutatingSetter<CurValue, NewValue> = @convention(thin) (NewValue, CurValue, UnsafeRawPointer, Int) -> ()
typealias MutatingSetter<CurValue, NewValue> = @convention(thin) (NewValue, inout CurValue, UnsafeRawPointer, Int) -> ()
}
struct ComputedArgumentWitnessesPtr {
@_hasStorage let _value: UnsafeRawPointer
typealias Destroy = @convention(thin) (UnsafeMutableRawPointer, Int) -> ()
typealias Copy = @convention(thin) (UnsafeRawPointer, UnsafeMutableRawPointer, Int) -> ()
typealias Equals = @convention(thin) (UnsafeRawPointer, UnsafeRawPointer, Int) -> Bool
typealias Hash = @convention(thin) (UnsafeRawPointer, Int) -> Int
}
enum KeyPathComponent {
struct ArgumentRef {
@_hasStorage var data: UnsafeRawBufferPointer
@_hasStorage var witnesses: ComputedArgumentWitnessesPtr
@_hasStorage var witnessSizeAdjustment: Int
}
case `struct`(offset: Int)
case `class`(offset: Int)
case get(id: ComputedPropertyID, accessors: ComputedAccessorsPtr, argument: KeyPathComponent.ArgumentRef?)
case mutatingGetSet(id: ComputedPropertyID, accessors: ComputedAccessorsPtr, argument: KeyPathComponent.ArgumentRef?)
case nonmutatingGetSet(id: ComputedPropertyID, accessors: ComputedAccessorsPtr, argument: KeyPathComponent.ArgumentRef?)
case optionalChain
case optionalForce
case optionalWrap
}
extension KeyPathComponent : @unsafe Hashable {
}
class ClassHolder<ProjectionType> {
typealias AccessRecord = Builtin.UnsafeValueBuffer
@_hasStorage var previous: AnyObject?
@_hasStorage var instance: AnyObject
deinit
}
class MutatingWritebackBuffer<CurValue, NewValue> {
@_hasStorage let previous: AnyObject?
@_hasStorage let base: UnsafeMutablePointer<CurValue>
@_hasStorage let set: @convention(thin) (NewValue, inout CurValue, UnsafeRawPointer, Int) -> ()
@_hasStorage let argument: UnsafeRawPointer
@_hasStorage let argumentSize: Int
@_hasStorage var value: NewValue
deinit
}
class NonmutatingWritebackBuffer<CurValue, NewValue> {
@_hasStorage let previous: AnyObject?
@_hasStorage let base: CurValue
@_hasStorage let set: @convention(thin) (NewValue, CurValue, UnsafeRawPointer, Int) -> ()
@_hasStorage let argument: UnsafeRawPointer
@_hasStorage let argumentSize: Int
@_hasStorage var value: NewValue
deinit
}
class _EmbeddedWritebackBuffer {
@_hasStorage let previous: AnyObject?
@_hasStorage let base: UnsafeMutableRawPointer
@_hasStorage let setter: UnsafeRawPointer
@_hasStorage let argument: UnsafeRawPointer
@_hasStorage let argumentSize: Int
@_hasStorage let scratch: UnsafeMutableRawPointer
@_hasStorage let valueMetadata: UnsafeRawPointer
@_hasStorage let scratchSize: Int
@_hasStorage let scratchAlignMask: Int
deinit
}
class _EmbeddedRootHolder {
@_hasStorage let previous: AnyObject?
@_hasStorage let storage: UnsafeMutableRawPointer
@_hasStorage let metadata: UnsafeRawPointer
@_hasStorage let size: Int
@_hasStorage let alignMask: Int
deinit
}
typealias KeyPathComputedArgumentLayoutFn = @convention(thin) (UnsafeRawPointer?) -> (size: Int, alignmentMask: Int)
typealias KeyPathComputedArgumentInitializerFn = @convention(thin) (UnsafeRawPointer?, UnsafeMutableRawPointer) -> ()
enum KeyPathComputedIDKind {
case pointer
case storedPropertyIndex
case vtableOffset
}
enum KeyPathComputedIDResolution {
case resolved
case resolvedAbsolute
case indirectPointer
case functionCall
}
struct ComputedArgumentSize {
@_hasStorage var value: UInt
}
struct RawKeyPathComponent {
@_hasStorage var header: RawKeyPathComponent.Header
@_hasStorage var body: UnsafeRawBufferPointer
struct Header {
@_hasStorage var _value: UInt32
}
}
struct KeyPathBuffer {
@_hasStorage var data: UnsafeRawBufferPointer
@_hasStorage var trivial: Bool
@_hasStorage var hasReferencePrefix: Bool
@_hasStorage var isSingleComponent: Bool
struct Builder {
@_hasStorage var buffer: UnsafeMutableRawBufferPointer
}
struct Header {
@_hasStorage var _value: UInt32
}
}
protocol _AppendKeyPath {
}
typealias MetadataReference = UnsafeRawPointer
enum KeyPathStructOrClass {
case `struct`, `class`
}
enum KeyPathPatternStoredOffset {
case inline(UInt32)
case outOfLine(UInt32)
case unresolvedFieldOffset(UInt32)
case unresolvedIndirectOffset(UnsafePointer<UInt>)
}
struct KeyPathPatternComputedArguments {
@_hasStorage var getLayout: @convention(thin) (UnsafeRawPointer?) -> (size: Int, alignmentMask: Int)
@_hasStorage var witnesses: ComputedArgumentWitnessesPtr
@_hasStorage var initializer: @convention(thin) (UnsafeRawPointer?, UnsafeMutableRawPointer) -> ()
}
protocol KeyPathPatternVisitor {
}
struct GetKeyPathClassAndInstanceSizeFromPattern : KeyPathPatternVisitor {
@_hasStorage var size: Int
@_hasStorage var sizeWithMaxSize: Int
@_hasStorage var capability: KeyPathKind
@_hasStorage var didChain: Bool
@_hasStorage var root: (any Any.Type)!
@_hasStorage var leaf: (any Any.Type)!
@_hasStorage var genericEnvironment: UnsafeRawPointer?
@_hasStorage let patternArgs: UnsafeRawPointer?
@_hasStorage var structOffset: UInt32
@_hasStorage var isPureStruct: [Bool]
}
struct InstantiateKeyPathBuffer : KeyPathPatternVisitor {
@_hasStorage var destData: UnsafeMutableRawBufferPointer
@_hasStorage var genericEnvironment: UnsafeRawPointer?
@_hasStorage let patternArgs: UnsafeRawPointer?
@_hasStorage var base: any Any.Type
@_hasStorage var structOffset: UInt32
@_hasStorage var isPureStruct: [Bool]
@_hasStorage var maxSize: Int
@_hasStorage var isTrivial: Bool
@_hasStorage var endOfReferencePrefixComponent: UnsafeMutableRawPointer?
@_hasStorage var previousComponentAddr: UnsafeMutableRawPointer?
}
extension AnyKeyPath : CustomDebugStringConvertible {
}
struct KeyValuePairs<Key, Value> : ExpressibleByDictionaryLiteral {
@_hasStorage let _elements: [(Key, Value)]
typealias Key = Key
typealias Value = Value
}
extension KeyValuePairs : RandomAccessCollection {
typealias Element = (key: Key, value: Value)
typealias Index = Int
typealias Indices = Range<Int>
typealias SubSequence = Slice<KeyValuePairs<Key, Value>>
typealias Iterator = IndexingIterator<KeyValuePairs<Key, Value>>
}
extension KeyValuePairs : CustomStringConvertible {
}
extension KeyValuePairs : CustomDebugStringConvertible {
}
extension KeyValuePairs : Sendable where Key : Sendable, Value : Sendable {
}
protocol LazyCollectionProtocol : Collection, LazySequenceProtocol where Self.Elements : Collection {
}
typealias LazyCollection<T> = LazySequence<T> where T : Collection
extension LazyCollection : Collection where Base : Collection {
typealias Index = Base.Index
typealias Indices = Base.Indices
typealias SubSequence = Slice<LazySequence<Base>>
}
extension LazyCollection : LazyCollectionProtocol where Base : Collection {
}
extension LazyCollection : BidirectionalCollection where Base : BidirectionalCollection {
}
extension LazyCollection : RandomAccessCollection where Base : RandomAccessCollection {
}
extension Slice : LazySequenceProtocol where Base : LazySequenceProtocol {
typealias Elements = Slice<Base>
}
extension ReversedCollection : LazySequenceProtocol where Base : LazySequenceProtocol {
typealias Elements = ReversedCollection<Base>
}
protocol LazySequenceProtocol : Sequence {
associatedtype Elements : Sequence = Self where Self.Element == Self.Elements.Element
}
struct LazySequence<Base> where Base : Sequence {
@_hasStorage var _base: Base
}
extension LazySequence : Sendable where Base : Sendable {
}
extension LazySequence : Sequence {
typealias Element = Base.Element
typealias Iterator = Base.Iterator
}
extension LazySequence : LazySequenceProtocol {
typealias Elements = Base
}
typealias _HeapObject = HeapObject
class ManagedBuffer<Header, Element> where Element : ~Copyable {
@_hasStorage var header: Header
deinit
}
extension ManagedBuffer : Sendable where Element : ~Copyable {
}
struct ManagedBufferPointer<Header, Element> : Copyable where Element : ~Copyable {
@_hasStorage var _nativeBuffer: Builtin.NativeObject
}
extension ManagedBufferPointer : Sendable where Element : ~Copyable {
}
extension ManagedBufferPointer : Equatable where Element : ~Copyable {
}
struct LazyMapSequence<Base, Element> where Base : Sequence {
typealias Elements = LazyMapSequence<Base, Element>
@_hasStorage var _base: Base
@_hasStorage let _transform: (Base.Element) -> Element
}
extension LazyMapSequence : Sendable {
}
extension LazyMapSequence {
struct Iterator {
@_hasStorage var _base: Base.Iterator
@_hasStorage let _transform: (Base.Element) -> Element
}
}
extension LazyMapSequence.Iterator : Sendable {
}
extension LazyMapSequence.Iterator : IteratorProtocol, Sequence {
typealias Element = Element
typealias Iterator = LazyMapSequence<Base, Element>.Iterator
}
extension LazyMapSequence : LazySequenceProtocol {
typealias Element = Element
}
typealias LazyMapCollection<T, U> = LazyMapSequence<T, U> where T : Collection
extension LazyMapCollection : Collection where Base : Collection {
typealias Index = Base.Index
typealias Indices = Base.Indices
typealias SubSequence = LazyMapSequence<Base.SubSequence, Element>
}
extension LazyMapCollection : BidirectionalCollection where Base : BidirectionalCollection {
}
extension LazyMapCollection : LazyCollectionProtocol where Base : Collection {
}
extension LazyMapCollection : RandomAccessCollection where Base : RandomAccessCollection {
}
enum MemoryLayout<T> : ~BitwiseCopyable, Copyable, Escapable where T : ~Copyable, T : ~Escapable {
}
typealias ImplicitlyUnwrappedOptional<Wrapped> = Optional<Wrapped>
extension String {
typealias CharacterView = String
}
extension String.UnicodeScalarView : _CustomPlaygroundQuickLookable {
}
typealias UTF8 = Unicode.UTF8
typealias UTF16 = Unicode.UTF16
typealias UTF32 = Unicode.UTF32
typealias UnicodeScalar = Unicode.Scalar
extension String.UTF16View : _CustomPlaygroundQuickLookable {
}
extension String.UTF8View : _CustomPlaygroundQuickLookable {
}
extension Substring {
typealias CharacterView = Substring
}
extension UnsafeRawPointer : @unsafe _CustomPlaygroundQuickLookable {
}
extension UnsafeMutableRawPointer : @unsafe _CustomPlaygroundQuickLookable {
}
extension UnsafePointer : @unsafe _CustomPlaygroundQuickLookable {
}
extension UnsafeMutablePointer : @unsafe _CustomPlaygroundQuickLookable {
}
typealias UnsafeBufferPointerIterator<T> = UnsafeBufferPointer<T>.Iterator
typealias UnsafeRawBufferPointerIterator<T> = UnsafeBufferPointer<T>.Iterator
typealias UnsafeMutableRawBufferPointerIterator<T> = UnsafeBufferPointer<T>.Iterator
extension Zip2Sequence {
typealias Stream1 = Sequence1.Iterator
typealias Stream2 = Sequence2.Iterator
}
typealias PlaygroundQuickLook = _PlaygroundQuickLook
enum _PlaygroundQuickLook {
case text(String)
case int(Int64)
case uInt(UInt64)
case float(Float)
case double(Double)
case image(Any)
case sound(Any)
case color(Any)
case bezierPath(Any)
case attributedString(Any)
case rectangle(Double, Double, Double, Double)
case point(Double, Double)
case size(Double, Double)
case bool(Bool)
case range(Int64, Int64)
case view(Any)
case sprite(Any)
case url(String)
case _raw([UInt8], String)
}
extension _PlaygroundQuickLook : Sendable {
}
typealias CustomPlaygroundQuickLookable = _CustomPlaygroundQuickLookable
protocol _CustomPlaygroundQuickLookable {
}
typealias _DefaultCustomPlaygroundQuickLookable = __DefaultCustomPlaygroundQuickLookable
protocol __DefaultCustomPlaygroundQuickLookable {
}
extension String {
typealias IndexDistance = Int
}
struct Mirror {
enum AncestorRepresentation {
case generated
case customized(() -> Mirror)
case suppressed
}
typealias Child = (label: String?, value: Any)
typealias Children = AnyCollection<(label: String?, value: Any)>
enum DisplayStyle : Sendable {
case `struct`, `class`, `enum`, tuple, optional, collection
case dictionary, set
case foreignReference
}
@_hasStorage let subjectType: any Any.Type
@_hasStorage let children: AnyCollection<(label: String?, value: Any)>
@_hasStorage let displayStyle: Mirror.DisplayStyle?
}
protocol CustomReflectable {
}
protocol CustomLeafReflectable : CustomReflectable {
}
protocol MirrorPath {
}
extension Int : MirrorPath {
}
extension String : MirrorPath {
}
protocol Copyable : Deinitable {
}
protocol Escapable {
}
protocol Deinitable {
}
protocol BitwiseCopyable : ~Escapable {
}
typealias _BitwiseCopyable = BitwiseCopyable
protocol MutableCollection<Element> : Collection where Self.SubSequence : MutableCollection {
associatedtype Element
associatedtype Index
associatedtype SubSequence
}
struct MutableRef<Value> : ~Copyable, ~Escapable where Value : ~Copyable {
@_hasStorage let pointer: UnsafeMutablePointer<Value>
}
extension MutableRef : @unchecked Sendable where Value : Sendable, Value : ~Copyable {
}
struct _NativeDictionary<Key, Value> where Key : Hashable {
typealias Element = (key: Key, value: Value)
@_hasStorage var _storage: __RawDictionaryStorage
}
extension _NativeDictionary : Sendable {
}
extension _NativeDictionary {
typealias Bucket = _HashTable.Bucket
}
extension _NativeDictionary : _DictionaryBuffer {
typealias Index = Dictionary<Key, Value>.Index
typealias Key = Key
typealias Value = Value
}
extension _NativeDictionary : _HashTableDelegate {
}
extension _NativeDictionary : Sequence {
struct Iterator {
@_hasStorage let base: _NativeDictionary<Key, Value>
@_hasStorage var iterator: _HashTable.Iterator
}
}
extension _NativeDictionary.Iterator : Sendable {
}
extension _NativeDictionary.Iterator : IteratorProtocol {
typealias Element = (key: Key, value: Value)
}
struct _NativeSet<Element> where Element : Hashable {
@_hasStorage var _storage: __RawSetStorage
}
extension _NativeSet : Sendable {
}
extension _NativeSet {
typealias Bucket = _HashTable.Bucket
}
extension _NativeSet : _SetBuffer {
typealias Index = Set<Element>.Index
}
extension _NativeSet : _HashTableDelegate {
}
extension _NativeSet : Sequence {
struct Iterator {
@_hasStorage let base: _NativeSet<Element>
@_hasStorage var iterator: _HashTable.Iterator
}
typealias Element = Element
}
extension _NativeSet.Iterator : Sendable {
}
extension _NativeSet.Iterator : IteratorProtocol {
typealias Element = Element
}
protocol _SwiftNewtypeWrapper : RawRepresentable {
}
extension Unicode {
struct _InternalNFC<Source> where Source : Sequence, Source.Element == Unicode.Scalar {
@_hasStorage let source: Source
}
}
extension Unicode._InternalNFC : Sequence {
struct Iterator : IteratorProtocol {
@_hasStorage var source: Source.Iterator
@_hasStorage var normalizer: Unicode._NFCNormalizer
typealias Element = Unicode.Scalar
}
typealias Element = Unicode.Scalar
}
extension Unicode._InternalNFC : Sendable where Source : Sendable {
}
extension Unicode._InternalNFC.Iterator : Sendable where Source.Iterator : Sendable {
}
extension Unicode {
struct _NFCNormalizer : Sendable {
enum State {
case emittingSegment
case consuming
}
@_hasStorage var state: Unicode._NFCNormalizer.State
@_hasStorage var isTerminated: Bool
@_hasStorage var sourceIsAlreadyNFC: Bool
@_hasStorage var nfd: Unicode._NFDNormalizer
@_hasStorage var buffer: Unicode._NormDataBuffer
@_hasStorage var composee: Unicode.Scalar?
}
}
extension Unicode {
struct _InternalNFD<Source> where Source : Sequence, Source.Element == Unicode.Scalar {
@_hasStorage let source: Source
}
}
extension Unicode._InternalNFD : Sequence {
struct Iterator : IteratorProtocol {
@_hasStorage var source: Source.Iterator
@_hasStorage var normalizer: Unicode._NFDNormalizer
typealias Element = Unicode.Scalar
}
typealias Element = Unicode.Scalar
}
extension Unicode._InternalNFD : Sendable where Source : Sendable {
}
extension Unicode._InternalNFD.Iterator : Sendable where Source.Iterator : Sendable {
}
extension Unicode {
struct _NFDNormalizer : Sendable {
enum State {
case emittingSegment
case consuming
case terminated
}
@_hasStorage var state: Unicode._NFDNormalizer.State
@_hasStorage var buffer: Unicode._NormDataBuffer
@_hasStorage var pendingStarter: (scalar: Unicode.Scalar, normData: Unicode._NormData)?
@_hasStorage var bufferIsSorted: Bool
}
}
struct ObjectIdentifier : Sendable {
@_hasStorage let _value: Builtin.RawPointer
}
extension ObjectIdentifier : CustomDebugStringConvertible {
}
extension ObjectIdentifier : Equatable {
}
extension ObjectIdentifier : Comparable {
}
extension ObjectIdentifier : Hashable {
}
extension ObjectIdentifier : ConvertibleToBytes {
}
enum Optional<Wrapped> : ~Copyable, ~Escapable where Wrapped : ~Copyable, Wrapped : ~Escapable {
case none
case some(Wrapped)
}
extension Optional : Copyable where Wrapped : Copyable, Wrapped : ~Escapable {
}
extension Optional : Escapable where Wrapped : Escapable, Wrapped : ~Copyable {
}
extension Optional : BitwiseCopyable where Wrapped : BitwiseCopyable, Wrapped : ~Escapable {
}
extension Optional : Sendable where Wrapped : Sendable, Wrapped : ~Copyable, Wrapped : ~Escapable {
}
extension Optional : ExpressibleByNilLiteral where Wrapped : ~Copyable, Wrapped : ~Escapable {
}
extension Optional : CustomDebugStringConvertible {
}
extension Optional : Equatable where Wrapped : Equatable {
}
extension Optional : Hashable where Wrapped : Hashable {
}
struct _OptionalNilComparisonType : ExpressibleByNilLiteral {
}
protocol OptionSet : RawRepresentable, SetAlgebra {
associatedtype Element = Self
}
protocol TextOutputStream {
}
protocol TextOutputStreamable {
}
protocol CustomStringConvertible {
}
protocol LosslessStringConvertible : CustomStringConvertible {
}
protocol CustomDebugStringConvertible {
}
struct _Stdout : TextOutputStream {
}
extension String : TextOutputStream {
}
extension String : TextOutputStreamable {
}
extension Character : TextOutputStreamable {
}
extension Unicode.Scalar : TextOutputStreamable {
}
@_hasStorage var _playgroundPrintHook: ((String) -> ())?
struct _TeeStream<L, R> : TextOutputStream where L : TextOutputStream, R : TextOutputStream {
@_hasStorage var left: L
@_hasStorage var right: R
}
typealias _CustomReflectableOrNone = Any
typealias _CustomDebugStringConvertibleOrNone = Any
protocol _Pointer : BitwiseCopyable, Hashable, Strideable {
typealias Distance = Int
associatedtype Pointee : ~Copyable
}
typealias _ConvertedObject = Builtin.NativeObject
enum Never {
}
extension Never : BitwiseCopyable {
}
extension Never : Sendable {
}
extension Never : Error {
}
extension Never : Equatable, Comparable, Hashable {
}
extension Never : Identifiable {
typealias ID = Never
}
extension Never : Encodable {
}
extension Never : Decodable {
}
typealias Void = ()
typealias Float32 = Float
typealias Float64 = Double
typealias IntegerLiteralType = Int
typealias FloatLiteralType = Double
typealias BooleanLiteralType = Bool
typealias UnicodeScalarType = String
typealias ExtendedGraphemeClusterType = String
typealias StringLiteralType = String
typealias _MaxBuiltinFloatType = Builtin.FPIEEE64
typealias AnyObject = AnyObject
typealias AnyClass = any AnyObject.Type
struct LazyPrefixWhileSequence<Base> where Base : Sequence {
typealias Element = Base.Element
@_hasStorage var _base: Base
@_hasStorage let _predicate: (Base.Element) -> Bool
}
extension LazyPrefixWhileSequence : Sendable {
}
extension LazyPrefixWhileSequence {
struct Iterator {
typealias Element = Base.Element
@_hasStorage var _predicateHasFailed: Bool
@_hasStorage var _base: Base.Iterator
@_hasStorage let _predicate: (Base.Element) -> Bool
}
}
extension LazyPrefixWhileSequence.Iterator : Sendable {
}
extension LazyPrefixWhileSequence.Iterator : IteratorProtocol, Sequence {
typealias Iterator = LazyPrefixWhileSequence<Base>.Iterator
}
extension LazyPrefixWhileSequence : Sequence {
}
extension LazyPrefixWhileSequence : LazySequenceProtocol {
typealias Elements = LazyPrefixWhileSequence<Base>
}
typealias LazyPrefixWhileCollection<T> = LazyPrefixWhileSequence<T> where T : Collection
extension LazyPrefixWhileCollection where Base : Collection {
enum _IndexRepresentation {
case index(Base.Index)
case pastEnd
}
struct Index {
@_hasStorage let _value: LazyPrefixWhileSequence<Base>._IndexRepresentation
}
}
extension LazyPrefixWhileSequence._IndexRepresentation : Sendable where Base.Index : Sendable {
}
extension LazyPrefixWhileSequence.Index : Sendable where Base.Index : Sendable {
}
extension LazyPrefixWhileSequence.Index : Comparable {
}
extension LazyPrefixWhileSequence.Index : Hashable where Base.Index : Hashable {
}
extension LazyPrefixWhileCollection : Collection where Base : Collection {
typealias SubSequence = Slice<LazyPrefixWhileSequence<Base>>
typealias Indices = DefaultIndices<LazyPrefixWhileSequence<Base>>
}
extension LazyPrefixWhileCollection : LazyCollectionProtocol where Base : Collection {
}
extension LazyPrefixWhileCollection : BidirectionalCollection where Base : BidirectionalCollection {
}
enum _PtrAuth {
struct Key {
@_hasStorage var _value: Int32
}
}
protocol RandomNumberGenerator {
}
struct SystemRandomNumberGenerator : RandomNumberGenerator, Sendable {
}
protocol RandomAccessCollection<Element> : BidirectionalCollection where Self.Indices : RandomAccessCollection, Self.SubSequence : RandomAccessCollection {
associatedtype Element
associatedtype Index
associatedtype SubSequence
associatedtype Indices
}
extension RandomAccessCollection where Self.Index : Strideable, Self.Index.Stride == Int {
typealias _Default_Indices = Range<Self.Index>
}
protocol RangeExpression<Bound> {
associatedtype Bound : Comparable
}
struct Range<Bound> where Bound : Comparable {
@_hasStorage let lowerBound: Bound
@_hasStorage let upperBound: Bound
}
extension Range : Sequence where Bound : Strideable, Bound.Stride : SignedInteger {
typealias Element = Bound
typealias Iterator = IndexingIterator<Range<Bound>>
}
extension Range : Collection, BidirectionalCollection, RandomAccessCollection where Bound : Strideable, Bound.Stride : SignedInteger {
typealias Index = Bound
typealias Indices = Range<Bound>
typealias SubSequence = Range<Bound>
}
extension Range : RangeExpression {
typealias Bound = Bound
}
extension Range : CustomStringConvertible {
}
extension Range : CustomDebugStringConvertible {
}
extension Range : Equatable {
}
extension Range : Hashable where Bound : Hashable {
}
extension Range : Decodable where Bound : Decodable {
}
extension Range : Encodable where Bound : Encodable {
}
struct PartialRangeUpTo<Bound> where Bound : Comparable {
@_hasStorage let upperBound: Bound
}
extension PartialRangeUpTo : RangeExpression {
typealias Bound = Bound
}
extension PartialRangeUpTo : Decodable where Bound : Decodable {
}
extension PartialRangeUpTo : Encodable where Bound : Encodable {
}
struct PartialRangeThrough<Bound> where Bound : Comparable {
@_hasStorage let upperBound: Bound
}
extension PartialRangeThrough : RangeExpression {
typealias Bound = Bound
}
extension PartialRangeThrough : Decodable where Bound : Decodable {
}
extension PartialRangeThrough : Encodable where Bound : Encodable {
}
struct PartialRangeFrom<Bound> where Bound : Comparable {
@_hasStorage let lowerBound: Bound
}
extension PartialRangeFrom : RangeExpression {
typealias Bound = Bound
}
extension PartialRangeFrom : Sequence where Bound : Strideable, Bound.Stride : SignedInteger {
typealias Element = Bound
struct Iterator : IteratorProtocol {
@_hasStorage var _current: Bound
typealias Element = Bound
}
}
extension PartialRangeFrom : Decodable where Bound : Decodable {
}
extension PartialRangeFrom : Encodable where Bound : Encodable {
}
enum UnboundedRange_ {
}
typealias UnboundedRange = (UnboundedRange_) -> ()
typealias CountableRange<Bound> = Range<Bound> where Bound : Strideable, Bound.Stride : SignedInteger
typealias CountablePartialRangeFrom<Bound> = PartialRangeFrom<Bound> where Bound : Strideable, Bound.Stride : SignedInteger
extension Range : Sendable where Bound : Sendable {
}
extension PartialRangeUpTo : Sendable where Bound : Sendable {
}
extension PartialRangeThrough : Sendable where Bound : Sendable {
}
extension PartialRangeFrom : Sendable where Bound : Sendable {
}
extension PartialRangeFrom.Iterator : Sendable where Bound : Sendable {
}
extension Range : ConvertibleToBytes where Bound : ConvertibleToBytes {
}
extension PartialRangeFrom : ConvertibleToBytes where Bound : ConvertibleToBytes {
}
extension PartialRangeFrom : ConvertibleFromBytes where Bound : ConvertibleFromBytes {
}
extension PartialRangeFrom.Iterator : ConvertibleToBytes where Bound : ConvertibleToBytes {
}
extension PartialRangeFrom.Iterator : ConvertibleFromBytes where Bound : ConvertibleFromBytes {
}
extension PartialRangeThrough : ConvertibleToBytes where Bound : ConvertibleToBytes {
}
extension PartialRangeThrough : ConvertibleFromBytes where Bound : ConvertibleFromBytes {
}
extension PartialRangeUpTo : ConvertibleToBytes where Bound : ConvertibleToBytes {
}
extension PartialRangeUpTo : ConvertibleFromBytes where Bound : ConvertibleFromBytes {
}
protocol RangeReplaceableCollection<Element> : Collection where Self.SubSequence : RangeReplaceableCollection {
associatedtype SubSequence
}
struct RangeSet<Bound> where Bound : Comparable {
@_hasStorage var _ranges: RangeSet<Bound>.Ranges
}
extension RangeSet : Equatable {
}
extension RangeSet : Hashable where Bound : Hashable {
}
extension RangeSet : Sendable where Bound : Sendable {
}
extension RangeSet : CustomStringConvertible {
}
extension RangeSet {
struct Ranges {
@_hasStorage var _storage: ContiguousArray<Range<Bound>>
}
}
extension RangeSet.Ranges : Sequence {
typealias Element = Range<Bound>
typealias Iterator = IndexingIterator<RangeSet<Bound>.Ranges>
}
extension RangeSet.Ranges : Collection {
typealias Index = Int
typealias Indices = Range<Int>
typealias SubSequence = Slice<RangeSet<Bound>.Ranges>
}
extension RangeSet.Ranges : RandomAccessCollection {
}
extension RangeSet.Ranges : Equatable {
}
extension RangeSet.Ranges : Hashable where Bound : Hashable {
}
extension RangeSet.Ranges : Sendable where Bound : Sendable {
}
extension RangeSet.Ranges : CustomStringConvertible {
}
struct _Pair<Element> : RandomAccessCollection {
@_hasStorage var pair: (first: Element, second: Element)
typealias Element = Element
typealias Index = Int
typealias Indices = Range<Int>
typealias Iterator = IndexingIterator<_Pair<Element>>
typealias SubSequence = Slice<_Pair<Element>>
}
struct Ref<Value> : Copyable, ~Escapable where Value : ~Copyable {
@_hasStorage let builtin: Builtin.Borrow<τ_0_0>
}
extension Ref : @unchecked Sendable where Value : Sendable, Value : ~Copyable {
}
extension Ref : BitwiseCopyable {
}
struct Repeated<Element> {
@_hasStorage let count: Int
@_hasStorage let repeatedValue: Element
}
extension Repeated : RandomAccessCollection {
typealias Indices = Range<Int>
typealias Index = Int
typealias Element = Element
typealias Iterator = IndexingIterator<Repeated<Element>>
typealias SubSequence = Slice<Repeated<Element>>
}
extension Repeated : Sendable where Element : Sendable {
}
enum Result<Success, Failure> where Failure : Error, Success : ~Copyable, Success : ~Escapable {
case success(Success)
case failure(Failure)
}
extension Result : Copyable where Success : Copyable, Success : ~Escapable {
}
extension Result : Escapable where Success : Escapable, Success : ~Copyable {
}
extension Result : Sendable where Success : Sendable, Success : ~Copyable, Success : ~Escapable {
}
extension Result : Equatable where Success : Equatable, Failure : Equatable {
}
extension Result : Hashable where Success : Hashable, Failure : Hashable {
}
struct ReversedCollection<Base> where Base : BidirectionalCollection {
@_hasStorage let _base: Base
}
extension ReversedCollection : Sendable where Base : Sendable {
}
extension ReversedCollection {
struct Iterator {
@_hasStorage let _base: Base
@_hasStorage var _position: Base.Index
}
}
extension ReversedCollection.Iterator : Sendable where Base : Sendable, Base.Index : Sendable {
}
extension ReversedCollection.Iterator : IteratorProtocol, Sequence {
typealias Element = Base.Element
typealias Iterator = ReversedCollection<Base>.Iterator
}
extension ReversedCollection : Sequence {
typealias Element = Base.Element
}
extension ReversedCollection {
struct Index {
@_hasStorage let base: Base.Index
}
}
extension ReversedCollection.Index : Sendable where Base.Index : Sendable {
}
extension ReversedCollection.Index : Comparable {
}
extension ReversedCollection.Index : Hashable where Base.Index : Hashable {
}
extension ReversedCollection : BidirectionalCollection {
typealias Indices = DefaultIndices<ReversedCollection<Base>>
typealias SubSequence = Slice<ReversedCollection<Base>>
}
extension ReversedCollection : RandomAccessCollection where Base : RandomAccessCollection {
}
struct _RigidArray<Element> : ~Copyable where Element : ~Copyable {
@_hasStorage var _ptr: UnsafeMutablePointer<Element>
@_hasStorage var _capacity: Int
@_hasStorage var _count: Int
deinit
}
extension _RigidArray : @unchecked Sendable where Element : Sendable, Element : ~Copyable {
}
extension _RigidArray where Element : ~Copyable {
typealias Index = Int
}
extension _RigidArray : Equatable where Element : Equatable, Element : ~Copyable {
}
extension _RigidArray : Hashable where Element : Hashable, Element : ~Copyable {
}
class __SwiftNativeNSArray {
deinit
}
class __SwiftNativeNSDictionary {
deinit
}
class __SwiftNativeNSSet {
deinit
}
protocol SendableMetatype : ~Copyable, ~Escapable, ~Deinitable {
}
protocol Sendable : SendableMetatype {
}
protocol UnsafeSendable : Sendable {
}
typealias ConcurrentValue = Sendable
typealias UnsafeConcurrentValue = UnsafeSendable
protocol IteratorProtocol<Element> {
associatedtype Element
}
protocol Sequence<Element> {
associatedtype Element where Self.Element == Self.Iterator.Element
associatedtype Iterator : IteratorProtocol
typealias Generator = Self.Iterator
}
extension Sequence where Self : IteratorProtocol {
typealias _Default_Iterator = Self
}
struct DropFirstSequence<Base> where Base : Sequence {
@_hasStorage let _base: Base
@_hasStorage let _limit: Int
}
extension DropFirstSequence : Sendable where Base : Sendable {
}
extension DropFirstSequence : Sequence {
typealias Element = Base.Element
typealias Iterator = Base.Iterator
typealias SubSequence = AnySequence<Base.Element>
}
struct PrefixSequence<Base> where Base : Sequence {
@_hasStorage var _base: Base
@_hasStorage let _maxLength: Int
}
extension PrefixSequence : Sendable where Base : Sendable {
}
extension PrefixSequence {
struct Iterator {
@_hasStorage var _base: Base.Iterator
@_hasStorage var _remaining: Int
}
}
extension PrefixSequence.Iterator : Sendable where Base.Iterator : Sendable {
}
extension PrefixSequence.Iterator : IteratorProtocol {
typealias Element = Base.Element
}
extension PrefixSequence : Sequence {
typealias Element = Base.Element
}
struct DropWhileSequence<Base> where Base : Sequence {
typealias Element = Base.Element
@_hasStorage var _iterator: Base.Iterator
@_hasStorage var _nextElement: Base.Element?
}
extension DropWhileSequence : Sendable where Base.Element : Sendable, Base.Iterator : Sendable {
}
extension DropWhileSequence {
struct Iterator {
@_hasStorage var _iterator: Base.Iterator
@_hasStorage var _nextElement: Base.Element?
}
}
extension DropWhileSequence.Iterator : Sendable where Base.Element : Sendable, Base.Iterator : Sendable {
}
extension DropWhileSequence.Iterator : IteratorProtocol {
typealias Element = Base.Element
}
extension DropWhileSequence : Sequence {
}
struct IteratorSequence<Base> where Base : IteratorProtocol {
@_hasStorage var _base: Base
}
extension IteratorSequence : IteratorProtocol, Sequence {
typealias Element = Base.Element
typealias Iterator = IteratorSequence<Base>
}
extension IteratorSequence : Sendable where Base : Sendable {
}
@_eagerMove struct Set<Element> where Element : Hashable {
@_hasStorage var _variant: Set<Element>._Variant
}
extension Set : ExpressibleByArrayLiteral {
typealias ArrayLiteralElement = Element
}
extension Set : Sequence {
typealias Element = Element
}
extension Set : Collection {
typealias Indices = DefaultIndices<Set<Element>>
typealias SubSequence = Slice<Set<Element>>
}
extension Set : Equatable {
}
extension Set : Hashable {
}
extension Set : _HasCustomAnyHashableRepresentation {
}
struct _SetAnyHashableBox<Element> : _AnyHashableBox where Element : Hashable {
@_hasStorage let _value: Set<Element>
@_hasStorage let _canonical: Set<AnyHashable>
}
extension Set : SetAlgebra {
}
extension Set : CustomStringConvertible, CustomDebugStringConvertible {
}
extension Set {
struct Index {
enum _Variant {
case native(_HashTable.Index)
}
@_hasStorage var _variant: Set<Element>.Index._Variant
}
}
extension Set.Index : Equatable {
}
extension Set.Index : Comparable {
}
extension Set.Index : Hashable {
}
extension Set {
struct Iterator {
enum _Variant {
case native(_NativeSet<Element>.Iterator)
}
@_hasStorage var _variant: Set<Element>.Iterator._Variant
}
}
extension Set.Iterator._Variant : Sendable {
}
extension Set.Iterator : IteratorProtocol {
typealias Element = Element
}
typealias SetIndex<Element> = Set<Element>.Index where Element : Hashable
typealias SetIterator<Element> = Set<Element>.Iterator where Element : Hashable
extension Set : @unchecked Sendable where Element : Sendable {
}
extension Set.Index : @unchecked Sendable where Element : Sendable {
}
extension Set.Iterator : @unchecked Sendable where Element : Sendable {
}
protocol SetAlgebra<Element> : Equatable, ExpressibleByArrayLiteral {
associatedtype Element
}
struct _SetBuilder<Element> where Element : Hashable {
@_hasStorage var _target: _NativeSet<Element>
@_hasStorage let _requestedCount: Int
}
extension _SetBuilder : Sendable {
}
class __RawSetStorage : __SwiftNativeNSSet {
@_hasStorage var _count: Int
@_hasStorage var _capacity: Int
@_hasStorage var _scale: Int8
@_hasStorage var _reservedScale: Int8
@_hasStorage var _extra: Int16
@_hasStorage var _age: Int32
@_hasStorage var _seed: Int
@_hasStorage var _rawElements: UnsafeMutableRawPointer
deinit
}
class __EmptySetSingleton : __RawSetStorage {
deinit
}
@_hasStorage var _swiftEmptySetSingleton: (Int, Int, Int, Int, UInt8, UInt8, UInt16, UInt32, Int, Int, Int)
extension __EmptySetSingleton : @unsafe _NSSetCore {
}
class _SetStorage<Element> : __RawSetStorage, @unsafe _NSSetCore where Element : Hashable {
deinit
}
protocol _SetBuffer {
associatedtype Element
associatedtype Index
}
extension Set {
struct _Variant {
@_hasStorage var object: _BridgeStorage<__RawSetStorage>
}
}
extension Set._Variant : _SetBuffer {
typealias Index = Set<Element>.Index
typealias Element = Element
}
protocol _NSSetCore {
}
protocol _NSDictionaryCore {
}
protocol SIMDStorage {
associatedtype Scalar : Hashable
}
protocol SIMDScalar : BitwiseCopyable {
associatedtype SIMDMaskScalar : FixedWidthInteger, SIMDScalar, SignedInteger where Self.SIMDMaskScalar == Self.SIMDMaskScalar.SIMDMaskScalar
associatedtype SIMD2Storage : SIMDStorage where Self.SIMD2Storage.Scalar == Self.SIMD32Storage.Scalar
associatedtype SIMD4Storage : SIMDStorage where Self.SIMD4Storage.Scalar == Self.SIMD64Storage.Scalar
associatedtype SIMD8Storage : SIMDStorage
associatedtype SIMD16Storage : SIMDStorage where Self == Self.SIMD16Storage.Scalar, Self.SIMD16Storage.Scalar == Self.SIMD2Storage.Scalar
associatedtype SIMD32Storage : SIMDStorage where Self.SIMD32Storage.Scalar == Self.SIMD4Storage.Scalar
associatedtype SIMD64Storage : SIMDStorage where Self.SIMD64Storage.Scalar == Self.SIMD8Storage.Scalar
}
protocol SIMD<Scalar> : ExpressibleByArrayLiteral, Hashable, SIMDStorage {
associatedtype MaskStorage : SIMD where Self.MaskStorage.Scalar : FixedWidthInteger, Self.MaskStorage.Scalar : SignedInteger
}
struct SIMDMask<Storage> : SIMD where Storage : SIMD, Storage.Scalar : FixedWidthInteger, Storage.Scalar : SignedInteger {
@_hasStorage var _storage: Storage
typealias MaskStorage = Storage
typealias Scalar = Bool
typealias ArrayLiteralElement = Bool
}
extension SIMDMask : Sendable where Storage : Sendable {
}
struct SIMD2<Scalar> : SIMD where Scalar : SIMDScalar {
@_hasStorage var _storage: Scalar.SIMD2Storage
typealias MaskStorage = SIMD2<Scalar.SIMDMaskScalar>
typealias ArrayLiteralElement = Scalar
typealias Scalar = Scalar
}
extension SIMD2 : CustomDebugStringConvertible {
}
extension SIMD2 : Sendable where Scalar : Sendable, Scalar.SIMD2Storage : Sendable {
}
extension SIMD2 : BitwiseCopyable where Scalar.SIMD2Storage : BitwiseCopyable {
}
extension SIMD2 : ConvertibleToBytes where Scalar : ConvertibleToBytes, Scalar.SIMD2Storage : BitwiseCopyable {
}
extension SIMD2 : ConvertibleFromBytes where Scalar : ConvertibleFromBytes, Scalar.SIMD2Storage : BitwiseCopyable {
}
struct SIMD4<Scalar> : SIMD where Scalar : SIMDScalar {
@_hasStorage var _storage: Scalar.SIMD4Storage
typealias MaskStorage = SIMD4<Scalar.SIMDMaskScalar>
typealias ArrayLiteralElement = Scalar
typealias Scalar = Scalar
}
extension SIMD4 : CustomDebugStringConvertible {
}
extension SIMD4 : Sendable where Scalar : Sendable, Scalar.SIMD4Storage : Sendable {
}
extension SIMD4 : BitwiseCopyable where Scalar.SIMD4Storage : BitwiseCopyable {
}
extension SIMD4 : ConvertibleToBytes where Scalar : ConvertibleToBytes, Scalar.SIMD4Storage : BitwiseCopyable {
}
extension SIMD4 : ConvertibleFromBytes where Scalar : ConvertibleFromBytes, Scalar.SIMD4Storage : BitwiseCopyable {
}
struct SIMD8<Scalar> : SIMD where Scalar : SIMDScalar {
@_hasStorage var _storage: Scalar.SIMD8Storage
typealias MaskStorage = SIMD8<Scalar.SIMDMaskScalar>
typealias ArrayLiteralElement = Scalar
typealias Scalar = Scalar
}
extension SIMD8 : CustomDebugStringConvertible {
}
extension SIMD8 : Sendable where Scalar : Sendable, Scalar.SIMD8Storage : Sendable {
}
extension SIMD8 : BitwiseCopyable where Scalar.SIMD8Storage : BitwiseCopyable {
}
extension SIMD8 : ConvertibleToBytes where Scalar : ConvertibleToBytes, Scalar.SIMD8Storage : BitwiseCopyable {
}
extension SIMD8 : ConvertibleFromBytes where Scalar : ConvertibleFromBytes, Scalar.SIMD8Storage : BitwiseCopyable {
}
struct SIMD16<Scalar> : SIMD where Scalar : SIMDScalar {
@_hasStorage var _storage: Scalar.SIMD16Storage
typealias MaskStorage = SIMD16<Scalar.SIMDMaskScalar>
typealias ArrayLiteralElement = Scalar
typealias Scalar = Scalar
}
extension SIMD16 : CustomDebugStringConvertible {
}
extension SIMD16 : Sendable where Scalar : Sendable, Scalar.SIMD16Storage : Sendable {
}
extension SIMD16 : BitwiseCopyable where Scalar.SIMD16Storage : BitwiseCopyable {
}
extension SIMD16 : ConvertibleToBytes where Scalar : ConvertibleToBytes, Scalar.SIMD16Storage : BitwiseCopyable {
}
extension SIMD16 : ConvertibleFromBytes where Scalar : ConvertibleFromBytes, Scalar.SIMD16Storage : BitwiseCopyable {
}
struct SIMD32<Scalar> : SIMD where Scalar : SIMDScalar {
@_hasStorage var _storage: Scalar.SIMD32Storage
typealias MaskStorage = SIMD32<Scalar.SIMDMaskScalar>
typealias ArrayLiteralElement = Scalar
typealias Scalar = Scalar
}
extension SIMD32 : CustomDebugStringConvertible {
}
extension SIMD32 : Sendable where Scalar : Sendable, Scalar.SIMD32Storage : Sendable {
}
extension SIMD32 : BitwiseCopyable where Scalar.SIMD32Storage : BitwiseCopyable {
}
extension SIMD32 : ConvertibleToBytes where Scalar : ConvertibleToBytes, Scalar.SIMD32Storage : BitwiseCopyable {
}
extension SIMD32 : ConvertibleFromBytes where Scalar : ConvertibleFromBytes, Scalar.SIMD32Storage : BitwiseCopyable {
}
struct SIMD64<Scalar> : SIMD where Scalar : SIMDScalar {
@_hasStorage var _storage: Scalar.SIMD64Storage
typealias MaskStorage = SIMD64<Scalar.SIMDMaskScalar>
typealias ArrayLiteralElement = Scalar
typealias Scalar = Scalar
}
extension SIMD64 : CustomDebugStringConvertible {
}
extension SIMD64 : Sendable where Scalar : Sendable, Scalar.SIMD64Storage : Sendable {
}
extension SIMD64 : BitwiseCopyable where Scalar.SIMD64Storage : BitwiseCopyable {
}
extension SIMD64 : ConvertibleToBytes where Scalar : ConvertibleToBytes, Scalar.SIMD64Storage : BitwiseCopyable {
}
extension SIMD64 : ConvertibleFromBytes where Scalar : ConvertibleFromBytes, Scalar.SIMD64Storage : BitwiseCopyable {
}
struct SIMD3<Scalar> : SIMD where Scalar : SIMDScalar {
@_hasStorage var _storage: Scalar.SIMD4Storage
typealias MaskStorage = SIMD3<Scalar.SIMDMaskScalar>
typealias ArrayLiteralElement = Scalar
typealias Scalar = Scalar
}
extension SIMD3 : CustomDebugStringConvertible {
}
extension SIMD3 : Sendable where Scalar : Sendable, Scalar.SIMD4Storage : Sendable {
}
extension SIMD3 : BitwiseCopyable where Scalar.SIMD4Storage : BitwiseCopyable {
}
extension SIMD3 : ConvertibleFromBytes where Scalar : ConvertibleFromBytes, Scalar.SIMD4Storage : BitwiseCopyable {
}
extension UInt8 : SIMDScalar {
typealias SIMDMaskScalar = Int8
@_alignment(2) struct SIMD2Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec2xInt8
typealias Scalar = UInt8
}
@_alignment(4) struct SIMD4Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec4xInt8
typealias Scalar = UInt8
}
@_alignment(8) struct SIMD8Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec8xInt8
typealias Scalar = UInt8
}
@_alignment(16) struct SIMD16Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec16xInt8
typealias Scalar = UInt8
}
@_alignment(16) struct SIMD32Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec32xInt8
typealias Scalar = UInt8
}
@_alignment(16) struct SIMD64Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec64xInt8
typealias Scalar = UInt8
}
}
extension Int8 : SIMDScalar {
typealias SIMDMaskScalar = Int8
@_alignment(2) struct SIMD2Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec2xInt8
typealias Scalar = Int8
}
@_alignment(4) struct SIMD4Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec4xInt8
typealias Scalar = Int8
}
@_alignment(8) struct SIMD8Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec8xInt8
typealias Scalar = Int8
}
@_alignment(16) struct SIMD16Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec16xInt8
typealias Scalar = Int8
}
@_alignment(16) struct SIMD32Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec32xInt8
typealias Scalar = Int8
}
@_alignment(16) struct SIMD64Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec64xInt8
typealias Scalar = Int8
}
}
extension UInt16 : SIMDScalar {
typealias SIMDMaskScalar = Int16
@_alignment(4) struct SIMD2Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec2xInt16
typealias Scalar = UInt16
}
@_alignment(8) struct SIMD4Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec4xInt16
typealias Scalar = UInt16
}
@_alignment(16) struct SIMD8Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec8xInt16
typealias Scalar = UInt16
}
@_alignment(16) struct SIMD16Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec16xInt16
typealias Scalar = UInt16
}
@_alignment(16) struct SIMD32Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec32xInt16
typealias Scalar = UInt16
}
@_alignment(16) struct SIMD64Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec64xInt16
typealias Scalar = UInt16
}
}
extension Int16 : SIMDScalar {
typealias SIMDMaskScalar = Int16
@_alignment(4) struct SIMD2Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec2xInt16
typealias Scalar = Int16
}
@_alignment(8) struct SIMD4Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec4xInt16
typealias Scalar = Int16
}
@_alignment(16) struct SIMD8Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec8xInt16
typealias Scalar = Int16
}
@_alignment(16) struct SIMD16Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec16xInt16
typealias Scalar = Int16
}
@_alignment(16) struct SIMD32Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec32xInt16
typealias Scalar = Int16
}
@_alignment(16) struct SIMD64Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec64xInt16
typealias Scalar = Int16
}
}
extension UInt32 : SIMDScalar {
typealias SIMDMaskScalar = Int32
@_alignment(8) struct SIMD2Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec2xInt32
typealias Scalar = UInt32
}
@_alignment(16) struct SIMD4Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec4xInt32
typealias Scalar = UInt32
}
@_alignment(16) struct SIMD8Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec8xInt32
typealias Scalar = UInt32
}
@_alignment(16) struct SIMD16Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec16xInt32
typealias Scalar = UInt32
}
@_alignment(16) struct SIMD32Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec32xInt32
typealias Scalar = UInt32
}
@_alignment(16) struct SIMD64Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec64xInt32
typealias Scalar = UInt32
}
}
extension Int32 : SIMDScalar {
typealias SIMDMaskScalar = Int32
@_alignment(8) struct SIMD2Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec2xInt32
typealias Scalar = Int32
}
@_alignment(16) struct SIMD4Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec4xInt32
typealias Scalar = Int32
}
@_alignment(16) struct SIMD8Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec8xInt32
typealias Scalar = Int32
}
@_alignment(16) struct SIMD16Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec16xInt32
typealias Scalar = Int32
}
@_alignment(16) struct SIMD32Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec32xInt32
typealias Scalar = Int32
}
@_alignment(16) struct SIMD64Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec64xInt32
typealias Scalar = Int32
}
}
extension UInt64 : SIMDScalar {
typealias SIMDMaskScalar = Int64
@_alignment(16) struct SIMD2Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec2xInt64
typealias Scalar = UInt64
}
@_alignment(16) struct SIMD4Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec4xInt64
typealias Scalar = UInt64
}
@_alignment(16) struct SIMD8Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec8xInt64
typealias Scalar = UInt64
}
@_alignment(16) struct SIMD16Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec16xInt64
typealias Scalar = UInt64
}
@_alignment(16) struct SIMD32Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec32xInt64
typealias Scalar = UInt64
}
@_alignment(16) struct SIMD64Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec64xInt64
typealias Scalar = UInt64
}
}
extension Int64 : SIMDScalar {
typealias SIMDMaskScalar = Int64
@_alignment(16) struct SIMD2Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec2xInt64
typealias Scalar = Int64
}
@_alignment(16) struct SIMD4Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec4xInt64
typealias Scalar = Int64
}
@_alignment(16) struct SIMD8Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec8xInt64
typealias Scalar = Int64
}
@_alignment(16) struct SIMD16Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec16xInt64
typealias Scalar = Int64
}
@_alignment(16) struct SIMD32Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec32xInt64
typealias Scalar = Int64
}
@_alignment(16) struct SIMD64Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec64xInt64
typealias Scalar = Int64
}
}
extension UInt : SIMDScalar {
typealias SIMDMaskScalar = Int
@_alignment(16) struct SIMD2Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec2xInt64
typealias Scalar = UInt
}
@_alignment(16) struct SIMD4Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec4xInt64
typealias Scalar = UInt
}
@_alignment(16) struct SIMD8Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec8xInt64
typealias Scalar = UInt
}
@_alignment(16) struct SIMD16Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec16xInt64
typealias Scalar = UInt
}
@_alignment(16) struct SIMD32Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec32xInt64
typealias Scalar = UInt
}
@_alignment(16) struct SIMD64Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec64xInt64
typealias Scalar = UInt
}
}
extension Int : SIMDScalar {
typealias SIMDMaskScalar = Int
@_alignment(16) struct SIMD2Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec2xInt64
typealias Scalar = Int
}
@_alignment(16) struct SIMD4Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec4xInt64
typealias Scalar = Int
}
@_alignment(16) struct SIMD8Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec8xInt64
typealias Scalar = Int
}
@_alignment(16) struct SIMD16Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec16xInt64
typealias Scalar = Int
}
@_alignment(16) struct SIMD32Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec32xInt64
typealias Scalar = Int
}
@_alignment(16) struct SIMD64Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec64xInt64
typealias Scalar = Int
}
}
extension Float16 : SIMDScalar {
typealias SIMDMaskScalar = Int16
@_alignment(4) struct SIMD2Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec2xFPIEEE16
typealias Scalar = Float16
}
@_alignment(8) struct SIMD4Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec4xFPIEEE16
typealias Scalar = Float16
}
@_alignment(16) struct SIMD8Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec8xFPIEEE16
typealias Scalar = Float16
}
@_alignment(16) struct SIMD16Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec16xFPIEEE16
typealias Scalar = Float16
}
@_alignment(16) struct SIMD32Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec32xFPIEEE16
typealias Scalar = Float16
}
@_alignment(16) struct SIMD64Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec64xFPIEEE16
typealias Scalar = Float16
}
}
extension Float : SIMDScalar {
typealias SIMDMaskScalar = Int32
@_alignment(8) struct SIMD2Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec2xFPIEEE32
typealias Scalar = Float
}
@_alignment(16) struct SIMD4Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec4xFPIEEE32
typealias Scalar = Float
}
@_alignment(16) struct SIMD8Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec8xFPIEEE32
typealias Scalar = Float
}
@_alignment(16) struct SIMD16Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec16xFPIEEE32
typealias Scalar = Float
}
@_alignment(16) struct SIMD32Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec32xFPIEEE32
typealias Scalar = Float
}
@_alignment(16) struct SIMD64Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec64xFPIEEE32
typealias Scalar = Float
}
}
extension Double : SIMDScalar {
typealias SIMDMaskScalar = Int64
@_alignment(16) struct SIMD2Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec2xFPIEEE64
typealias Scalar = Double
}
@_alignment(16) struct SIMD4Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec4xFPIEEE64
typealias Scalar = Double
}
@_alignment(16) struct SIMD8Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec8xFPIEEE64
typealias Scalar = Double
}
@_alignment(16) struct SIMD16Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec16xFPIEEE64
typealias Scalar = Double
}
@_alignment(16) struct SIMD32Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec32xFPIEEE64
typealias Scalar = Double
}
@_alignment(16) struct SIMD64Storage : SIMDStorage, Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Vec64xFPIEEE64
typealias Scalar = Double
}
}
extension Hasher {
struct _State {
@_hasStorage var v0: UInt64
@_hasStorage var v1: UInt64
@_hasStorage var v2: UInt64
@_hasStorage var v3: UInt64
@_hasStorage var v4: UInt64
@_hasStorage var v5: UInt64
@_hasStorage var v6: UInt64
@_hasStorage var v7: UInt64
}
}
struct Slice<Base> where Base : Collection {
@_hasStorage var _startIndex: Base.Index
@_hasStorage var _endIndex: Base.Index
@_hasStorage var _base: Base
}
extension Slice : Collection {
typealias Index = Base.Index
typealias Indices = Base.Indices
typealias Element = Base.Element
typealias SubSequence = Slice<Base>
typealias Iterator = IndexingIterator<Slice<Base>>
}
extension Slice : BidirectionalCollection where Base : BidirectionalCollection {
}
extension Slice : MutableCollection where Base : MutableCollection {
}
extension Slice : RandomAccessCollection where Base : RandomAccessCollection {
}
extension Slice : RangeReplaceableCollection where Base : RangeReplaceableCollection {
}
extension Slice : Sendable where Base : Sendable, Base.Index : Sendable {
}
struct _SliceBuffer<Element> : _ArrayBufferProtocol, RandomAccessCollection {
typealias AnyObject = Builtin.NativeObject
typealias NativeStorage = _ContiguousArrayStorage<Element>
typealias NativeBuffer = _ContiguousArrayBuffer<Element>
@_hasStorage var owner: Builtin.NativeObject
@_hasStorage let subscriptBaseAddress: UnsafeMutablePointer<Element>
@_hasStorage var startIndex: Int
@_hasStorage var endIndexAndFlags: UInt
typealias Indices = Range<Int>
typealias Element = Element
typealias Index = Int
typealias Iterator = IndexingIterator<_SliceBuffer<Element>>
typealias SubSequence = _SliceBuffer<Element>
}
extension _SliceBuffer : Sendable {
}
struct _SmallString {
typealias RawBitPattern = (UInt64, UInt64)
@_hasStorage var _storage: (UInt64, UInt64)
}
extension _SmallString : RandomAccessCollection, MutableCollection {
typealias Index = Int
typealias Element = UInt8
typealias SubSequence = _SmallString
typealias Indices = Range<Int>
typealias Iterator = IndexingIterator<_SmallString>
}
struct MutableRawSpan : ~Copyable & ~Escapable {
@_hasStorage let _pointer: UnsafeMutableRawPointer?
@_hasStorage let _count: Int
}
extension MutableRawSpan : @unchecked Sendable {
}
extension MutableRawSpan : Iterable {
typealias Failure = Never
typealias BorrowingIterator = Span<UInt8>.BorrowingIterator
typealias Element = UInt8
}
struct MutableSpan<Element> : ~Copyable, ~Escapable where Element : ~Copyable {
@_hasStorage let _pointer: UnsafeMutableRawPointer?
@_hasStorage let _count: Int
}
extension MutableSpan : @unchecked Sendable where Element : Sendable, Element : ~Copyable {
}
extension MutableSpan where Element : ~Copyable {
typealias Index = Int
}
extension MutableSpan : Iterable where Element : ~Copyable {
typealias Failure = Never
typealias BorrowingIterator = Span<Element>.BorrowingIterator
typealias Element = Element
}
struct OutputRawSpan : ~Copyable, ~Escapable {
@_hasStorage let _pointer: UnsafeMutableRawPointer?
@_hasStorage let capacity: Int
@_hasStorage var _count: Int
}
extension OutputRawSpan : @unchecked Sendable {
}
extension OutputRawSpan : Iterable {
typealias Failure = Never
typealias BorrowingIterator = Span<UInt8>.BorrowingIterator
typealias Element = UInt8
}
struct OutputSpan<Element> : ~Copyable, ~Escapable where Element : ~Copyable {
@_hasStorage let _pointer: UnsafeMutableRawPointer?
@_hasStorage let capacity: Int
@_hasStorage var _count: Int
deinit
}
extension OutputSpan : @unchecked Sendable where Element : Sendable, Element : ~Copyable {
}
extension OutputSpan where Element : ~Copyable {
typealias Index = Int
}
extension OutputSpan : Iterable where Element : ~Copyable {
typealias Failure = Never
typealias BorrowingIterator = Span<Element>.BorrowingIterator
typealias Element = Element
}
struct RawSpan : ~Escapable, Copyable, BitwiseCopyable {
@_hasStorage let _pointer: UnsafeRawPointer?
@_hasStorage let _count: Int
}
extension RawSpan : @unchecked Sendable {
}
extension RawSpan : Iterable {
typealias Failure = Never
typealias BorrowingIterator = Span<UInt8>.BorrowingIterator
typealias Element = UInt8
}
struct Span<Element> : ~Escapable, Copyable, BitwiseCopyable where Element : ~Copyable {
@_hasStorage let _pointer: UnsafeRawPointer?
@_hasStorage let _count: Int
}
extension Span : @unchecked Sendable where Element : Sendable, Element : ~Copyable {
}
extension Span where Element : ~Copyable {
typealias Index = Int
}
extension Span : Iterable where Element : ~Copyable {
typealias Failure = Never
typealias Element = Element
}
struct StaticBigInt : _ExpressibleByBuiltinIntegerLiteral, ExpressibleByIntegerLiteral, Sendable {
@_hasStorage let _value: Builtin.IntLiteral
typealias IntegerLiteralType = StaticBigInt
}
extension StaticBigInt : CustomDebugStringConvertible {
}
struct StaticString : Sendable {
@_hasStorage var _startPtrOrData: Builtin.Word
@_hasStorage var _utf8CodeUnitCount: Builtin.Word
@_hasStorage var _flags: Builtin.Int8
}
extension StaticString : _ExpressibleByBuiltinUnicodeScalarLiteral {
}
extension StaticString : ExpressibleByUnicodeScalarLiteral {
typealias UnicodeScalarLiteralType = StaticString
}
extension StaticString : _ExpressibleByBuiltinExtendedGraphemeClusterLiteral {
}
extension StaticString : ExpressibleByExtendedGraphemeClusterLiteral {
typealias ExtendedGraphemeClusterLiteralType = StaticString
}
extension StaticString : _ExpressibleByBuiltinStringLiteral {
}
extension StaticString : ExpressibleByStringLiteral {
typealias StringLiteralType = StaticString
}
extension StaticString : CustomStringConvertible {
}
extension StaticString : CustomDebugStringConvertible {
}
protocol Strideable<Stride> : Comparable {
associatedtype Stride : Comparable, SignedNumeric
}
struct StrideToIterator<Element> where Element : Strideable {
@_hasStorage let _start: Element
@_hasStorage let _end: Element
@_hasStorage let _stride: Element.Stride
@_hasStorage var _current: (index: Int?, value: Element)
}
extension StrideToIterator : IteratorProtocol {
typealias Element = Element
}
struct StrideTo<Element> where Element : Strideable {
@_hasStorage let _start: Element
@_hasStorage let _end: Element
@_hasStorage let _stride: Element.Stride
}
extension StrideTo : Sequence {
typealias Element = Element
typealias Iterator = StrideToIterator<Element>
}
struct StrideThroughIterator<Element> where Element : Strideable {
@_hasStorage let _start: Element
@_hasStorage let _end: Element
@_hasStorage let _stride: Element.Stride
@_hasStorage var _current: (index: Int?, value: Element)
@_hasStorage var _didReturnEnd: Bool
}
extension StrideThroughIterator : IteratorProtocol {
typealias Element = Element
}
struct StrideThrough<Element> where Element : Strideable {
@_hasStorage let _start: Element
@_hasStorage let _end: Element
@_hasStorage let _stride: Element.Stride
}
extension StrideThrough : Sequence {
typealias Element = Element
typealias Iterator = StrideThroughIterator<Element>
}
extension StrideToIterator : Sendable where Element : Sendable, Element.Stride : Sendable {
}
extension StrideTo : Sendable where Element : Sendable, Element.Stride : Sendable {
}
extension StrideThroughIterator : Sendable where Element : Sendable, Element.Stride : Sendable {
}
extension StrideThrough : Sendable where Element : Sendable, Element.Stride : Sendable {
}
@_eagerMove struct String {
@_hasStorage var _guts: _StringGuts
}
extension String : Sendable {
}
extension String : _ExpressibleByBuiltinUnicodeScalarLiteral {
}
extension String : _ExpressibleByBuiltinExtendedGraphemeClusterLiteral {
}
extension String : _ExpressibleByBuiltinStringLiteral {
}
extension String : ExpressibleByStringLiteral {
typealias ExtendedGraphemeClusterLiteralType = String
typealias StringLiteralType = String
typealias UnicodeScalarLiteralType = String
}
extension String : CustomDebugStringConvertible {
}
extension String : CustomStringConvertible {
}
class _StringBreadcrumbs {
@_hasStorage var utf16Length: Int
@_hasStorage var crumbs: _StringBreadcrumbs._CrumbStorage
enum _CrumbStorage : ~Copyable {
struct _PackedCrumb {
@_hasStorage var _bits: UInt32
}
case narrow(ContiguousArray<_StringBreadcrumbs._CrumbStorage._PackedCrumb>)
case wide(ContiguousArray<String.Index>)
}
deinit
}
typealias _CocoaString = AnyObject
class __SwiftNativeNSString {
deinit
}
extension String : BidirectionalCollection {
typealias SubSequence = Substring
typealias Element = Character
typealias Indices = DefaultIndices<String>
}
extension String {
struct Iterator : IteratorProtocol, Sendable {
@_hasStorage var _guts: _StringGuts
@_hasStorage var _position: Int
@_hasStorage var _end: Int
typealias Element = Character
}
}
extension String : Equatable {
}
extension String : Comparable {
}
extension Substring : Equatable {
}
enum _StringComparisonResult {
case equal
case less
}
struct _GraphemeBreakingState : Sendable, Equatable {
@_hasStorage var hasSeenInCBLinker: Bool
@_hasStorage var isInEmojiSequence: Bool
@_hasStorage var isInIndicSequence: Bool
@_hasStorage var shouldBreakRI: Bool
}
extension _GraphemeBreakingState : CustomStringConvertible {
}
extension Unicode {
struct _CharacterRecognizer : Sendable {
@_hasStorage var _previous: Unicode.Scalar
@_hasStorage var _state: _GraphemeBreakingState
}
}
extension Unicode._CharacterRecognizer : Equatable {
}
extension Unicode._CharacterRecognizer : CustomStringConvertible {
}
@_addressableForDependencies struct _StringGuts : @unchecked Sendable {
@_hasStorage var _object: _StringObject
}
extension _StringGuts {
typealias Index = String.Index
}
struct _StringGutsSlice {
@_hasStorage var _guts: _StringGuts
@_hasStorage var _offsetRange: Range<Int>
}
extension String : Hashable {
}
extension String {
struct Index : Sendable {
@_hasStorage var _rawBits: UInt64
}
}
extension String.Index : Equatable {
}
extension String.Index : Comparable {
}
extension String.Index : Hashable {
}
extension String.Index : CustomDebugStringConvertible {
}
struct DefaultStringInterpolation : StringInterpolationProtocol, Sendable {
@_hasStorage var _storage: String
typealias StringLiteralType = String
}
extension DefaultStringInterpolation : CustomStringConvertible {
}
extension DefaultStringInterpolation : TextOutputStream {
}
struct _StringObject {
enum Nibbles {
}
struct CountAndFlags {
@_hasStorage var _storage: UInt64
}
typealias AnyObject = Builtin.NativeObject
@_hasStorage var _countAndFlagsBits: UInt64
@_hasStorage var _object: Builtin.BridgeObject
}
extension _StringObject {
typealias RawBitPattern = (UInt64, UInt64)
}
extension _StringObject.CountAndFlags {
typealias RawBitPattern = UInt64
}
protocol StringProtocol : BidirectionalCollection, Comparable, ExpressibleByStringInterpolation, Hashable, LosslessStringConvertible, TextOutputStream, TextOutputStreamable where Self.Element == Character, Self.Index == String.Index, Self.StringInterpolation == DefaultStringInterpolation, Self.SubSequence : StringProtocol {
associatedtype UTF8View : Collection where Self.UTF8View.Element == UInt8, Self.UTF8View.Index == String.Index
associatedtype UTF16View : BidirectionalCollection where Self.UTF16View.Element == UInt16, Self.UTF16View.Index == String.Index
associatedtype UnicodeScalarView : BidirectionalCollection where Self.UnicodeScalarView.Element == Unicode.Scalar, Self.UnicodeScalarView.Index == String.Index
associatedtype SubSequence = Substring
}
extension String : StringProtocol {
typealias StringInterpolation = DefaultStringInterpolation
}
extension String : RangeReplaceableCollection {
}
protocol _AbstractStringStorage {
}
typealias _CountAndFlags = _StringObject.CountAndFlags
struct _CapacityAndFlags {
@_hasStorage var _storage: UInt64
}
class __StringStorage : __SwiftNativeNSString, _AbstractStringStorage {
@_hasStorage var _capacityAndFlags: _CapacityAndFlags
@_hasStorage var _countAndFlags: _StringObject.CountAndFlags
deinit
}
class __SharedStringStorage : __SwiftNativeNSString, _AbstractStringStorage {
@_hasStorage var start: UnsafePointer<UInt8>
@_hasStorage var _countAndFlags: _StringObject.CountAndFlags
@_hasStorage var _breadcrumbs: _StringBreadcrumbs?
deinit
}
struct _OpaqueStringSwitchCache {
@_hasStorage var a: Builtin.Word
@_hasStorage var b: Builtin.Word
}
typealias _StringSwitchCache = Dictionary<String, Int>
struct _StringSwitchContext {
@_hasStorage let cases: [StaticString]
@_hasStorage let cachePtr: UnsafeMutablePointer<Dictionary<String, Int>>
}
struct _StringRepresentation {
@_hasStorage var _isASCII: Bool
@_hasStorage var _count: Int
@_hasStorage var _capacity: Int
typealias AnyObject = Builtin.NativeObject
enum _Form {
case _small
case _cocoa(object: Builtin.NativeObject)
case _native(object: Builtin.NativeObject)
case _immortal(address: UInt)
}
@_hasStorage var _form: _StringRepresentation._Form
}
extension _StringRepresentation : Sendable {
}
extension _StringRepresentation._Form : Sendable {
}
extension String {
struct UnicodeScalarView : Sendable {
@_hasStorage var _guts: _StringGuts
}
}
extension String.UnicodeScalarView : BidirectionalCollection {
typealias Index = String.Index
typealias Element = Unicode.Scalar
typealias Indices = DefaultIndices<String.UnicodeScalarView>
}
extension String.UnicodeScalarView {
struct Iterator : IteratorProtocol, Sendable {
@_hasStorage var _guts: _StringGuts
@_hasStorage var _position: Int
@_hasStorage var _end: Int
typealias Element = Unicode.Scalar
}
}
extension String.UnicodeScalarView : CustomStringConvertible {
}
extension String.UnicodeScalarView : CustomDebugStringConvertible {
}
extension String {
typealias UnicodeScalarIndex = String.Index
}
extension String.UnicodeScalarView : RangeReplaceableCollection {
}
extension String.UnicodeScalarView {
typealias SubSequence = Substring.UnicodeScalarView
}
extension String {
struct UTF16View : Sendable {
@_hasStorage var _guts: _StringGuts
}
}
extension String.UTF16View : BidirectionalCollection {
typealias Index = String.Index
typealias Element = UInt16
typealias Indices = DefaultIndices<String.UTF16View>
}
extension String.UTF16View {
struct Iterator : IteratorProtocol, Sendable {
@_hasStorage var _guts: _StringGuts
@_hasStorage var _position: Int
@_hasStorage var _end: Int
@_hasStorage var _nextIsTrailingSurrogate: UInt16?
typealias Element = UInt16
}
}
extension String.UTF16View : CustomStringConvertible {
}
extension String.UTF16View : CustomDebugStringConvertible {
}
extension String.UTF16View {
typealias SubSequence = Substring.UTF16View
}
struct UTF8ExtraInfo : Equatable {
@_hasStorage var isASCII: Bool
}
enum UTF8ValidationResult {
case success(UTF8ExtraInfo)
case error(kind: _UTF8EncodingErrorKind, toBeReplaced: Range<Int>)
}
struct _UTF8EncodingErrorKind : Error, Sendable, Hashable, RawRepresentable {
@_hasStorage var rawValue: UInt8
typealias RawValue = UInt8
}
extension UTF8ValidationResult : Equatable {
}
extension String {
struct UTF8View : Sendable {
@_hasStorage var _guts: _StringGuts
}
}
extension String.UTF8View : BidirectionalCollection {
typealias Index = String.Index
typealias Element = UInt8
typealias Indices = DefaultIndices<String.UTF8View>
typealias Iterator = IndexingIterator<String.UTF8View>
}
extension String.UTF8View : CustomStringConvertible {
}
extension String.UTF8View : CustomDebugStringConvertible {
}
extension String.UTF8View {
typealias SubSequence = Substring.UTF8View
}
extension Unicode {
struct _WordRecognizer : Sendable {
@_hasStorage var _prevScalar: Unicode.Scalar
@_hasStorage var _prevCategory: Unicode._WordBreakProperty
@_hasStorage var _baseCategory: Unicode._WordBreakProperty
@_hasStorage var _state: Unicode._WordRecognizer._State
}
}
extension Unicode._WordRecognizer {
enum _State : Int, Sendable {
case ordinary
case afterWB6
case afterWB7b
case afterWB12
case afterMidFlag
typealias RawValue = Int
}
}
extension Unicode {
struct _RandomAccessWordRecognizer : Sendable {
@_hasStorage var _nextScalar: Unicode.Scalar
@_hasStorage var _nextCategory: Unicode._WordBreakProperty
@_hasStorage var _baseCategory: Unicode._WordBreakProperty
@_hasStorage var _state: Unicode._RandomAccessWordRecognizer._State
@_hasStorage var _hasPendingCandidate: Bool
}
}
extension Unicode._RandomAccessWordRecognizer {
enum _State : Int, Sendable {
case initial
case ordinary
case beforeWB7
case beforeWB7c
case beforeWB11
typealias RawValue = Int
}
}
struct Substring : Sendable {
@_hasStorage var _slice: Slice<String>
}
extension Substring : StringProtocol {
typealias Index = String.Index
typealias SubSequence = Substring
typealias Element = Character
typealias Indices = DefaultIndices<Substring>
typealias Iterator = IndexingIterator<Substring>
typealias StringInterpolation = DefaultStringInterpolation
}
extension Substring : CustomStringConvertible {
}
extension Substring : CustomDebugStringConvertible {
}
extension Substring : LosslessStringConvertible {
}
extension Substring {
struct UTF8View : Sendable {
@_hasStorage var _slice: Slice<String.UTF8View>
}
}
extension Substring.UTF8View : BidirectionalCollection {
typealias Index = String.Index
typealias Indices = DefaultIndices<String.UTF8View>
typealias Element = UInt8
typealias SubSequence = Substring.UTF8View
typealias Iterator = IndexingIterator<Substring.UTF8View>
}
extension Substring {
struct UTF16View : Sendable {
@_hasStorage var _slice: Slice<String.UTF16View>
}
}
extension Substring.UTF16View : BidirectionalCollection {
typealias Index = String.Index
typealias Indices = DefaultIndices<String.UTF16View>
typealias Element = UInt16
typealias SubSequence = Substring.UTF16View
typealias Iterator = IndexingIterator<Substring.UTF16View>
}
extension Substring {
struct UnicodeScalarView : Sendable {
@_hasStorage var _slice: Slice<String.UnicodeScalarView>
}
}
extension Substring.UnicodeScalarView : BidirectionalCollection {
typealias Index = String.Index
typealias Indices = DefaultIndices<String.UnicodeScalarView>
typealias Element = Unicode.Scalar
typealias SubSequence = Substring.UnicodeScalarView
typealias Iterator = IndexingIterator<Substring.UnicodeScalarView>
}
extension Substring.UnicodeScalarView : RangeReplaceableCollection {
}
extension Substring : RangeReplaceableCollection {
}
extension Substring : TextOutputStream {
}
extension Substring : TextOutputStreamable {
}
extension Substring : ExpressibleByUnicodeScalarLiteral {
typealias UnicodeScalarLiteralType = String
}
extension Substring : ExpressibleByExtendedGraphemeClusterLiteral {
typealias ExtendedGraphemeClusterLiteralType = String
}
extension Substring : ExpressibleByStringLiteral {
typealias StringLiteralType = String
}
enum _SwiftifyExpr {
case param(_: Int)
case `return`
case `self`
}
enum _DependenceType {
case borrow
case copy
}
enum _SwiftifyInfo {
case countedBy(pointer: _SwiftifyExpr, count: String)
case sizedBy(pointer: _SwiftifyExpr, size: String)
case countedByOrNull(pointer: _SwiftifyExpr, count: String)
case sizedByOrNull(pointer: _SwiftifyExpr, size: String)
case endedBy(start: _SwiftifyExpr, end: Int)
case nonescaping(pointer: _SwiftifyExpr)
case lifetimeDependence(dependsOn: _SwiftifyExpr, pointer: _SwiftifyExpr, type: _DependenceType)
}
enum _SwiftifyProtocolMethodInfo {
case method(signature: String, paramInfo: [_SwiftifyInfo])
}
class __SwiftNativeNSArrayWithContiguousStorage {
deinit
}
extension __SwiftNativeNSArrayWithContiguousStorage : Sendable {
}
class __ContiguousArrayStorageBase : __SwiftNativeNSArrayWithContiguousStorage {
@_hasStorage var countAndCapacity: _ArrayBody
deinit
}
struct UInt128 : Sendable, BitwiseCopyable {
@_hasStorage var _value: Builtin.Int128
}
extension UInt128 : ExpressibleByIntegerLiteral, _ExpressibleByBuiltinIntegerLiteral {
typealias IntegerLiteralType = UInt128
}
extension UInt128 : Equatable {
}
extension UInt128 : Comparable {
}
extension UInt128 : Hashable {
}
extension UInt128 : AdditiveArithmetic {
}
extension UInt128 : Numeric {
typealias Magnitude = UInt128
}
extension UInt128 : BinaryInteger {
struct Words {
@_hasStorage let _value: UInt128
}
typealias Stride = Int
}
extension UInt128.Words : RandomAccessCollection {
typealias Element = UInt
typealias Index = Int
typealias SubSequence = Slice<UInt128.Words>
typealias Indices = Range<Int>
typealias Iterator = IndexingIterator<UInt128.Words>
}
extension UInt128 : FixedWidthInteger, UnsignedInteger {
}
extension UInt128 : ConvertibleToBytes, ConvertibleFromBytes {
}
struct _UIntBuffer<Element> where Element : FixedWidthInteger, Element : UnsignedInteger {
typealias Storage = UInt32
@_hasStorage var _storage: UInt32
@_hasStorage var _bitCount: UInt8
}
extension _UIntBuffer : Sendable where Element : Sendable {
}
extension _UIntBuffer : Sequence {
typealias SubSequence = Slice<_UIntBuffer<Element>>
struct Iterator : IteratorProtocol, Sequence {
@_hasStorage var _impl: _UIntBuffer<Element>
typealias Element = Element
typealias Iterator = _UIntBuffer<Element>.Iterator
}
typealias Element = Element
}
extension _UIntBuffer.Iterator : Sendable where Element : Sendable {
}
extension _UIntBuffer : Collection {
struct Index : Comparable {
@_hasStorage var bitOffset: UInt8
}
}
extension _UIntBuffer : BidirectionalCollection {
}
extension _UIntBuffer : RandomAccessCollection {
typealias Indices = DefaultIndices<_UIntBuffer<Element>>
}
extension _UIntBuffer : RangeReplaceableCollection {
}
typealias UnfoldFirstSequence<T> = UnfoldSequence<T, (T?, Bool)>
struct UnfoldSequence<Element, State> : Sequence, IteratorProtocol {
@_hasStorage var _state: State
@_hasStorage let _next: (inout State) -> Element?
@_hasStorage var _done: Bool
typealias Element = Element
typealias Iterator = UnfoldSequence<Element, State>
}
extension UnfoldSequence : @unchecked Sendable where Element : Sendable, State : Sendable {
}
enum UnicodeDecodingResult : Equatable, Sendable {
case scalarValue(Unicode.Scalar)
case emptyInput
case error
}
protocol UnicodeCodec : _UnicodeEncoding {
}
extension Unicode.UTF8 : UnicodeCodec {
}
extension Unicode.UTF16 : UnicodeCodec {
}
extension Unicode.UTF32 : UnicodeCodec {
}
protocol _StringElement {
}
extension UInt16 : _StringElement {
}
extension UInt8 : _StringElement {
}
enum Unicode : ~BitwiseCopyable {
}
extension Unicode {
enum _GraphemeBreakProperty : Sendable {
case any
case control
case extend
case l
case lv
case lvt
case prepend
case regionalIndicator
case spacingMark
case t
case v
case zwj
}
}
extension Unicode {
enum _WordBreakProperty : UInt8, Sendable {
case aLetter
case any
case doubleQuote
case extend
case extendNumLet
case format
case hebrewLetter
case katakana
case midLetter
case midNum
case midNumLet
case newlineCRLF
case numeric
case regionalIndicator
case singleQuote
case wSegSpace
case zwj
typealias RawValue = UInt8
}
}
typealias ScalarAndNormData = (scalar: Unicode.Scalar, normData: Unicode._NormData)
extension Unicode {
struct _NormData {
@_hasStorage var rawValue: UInt16
}
}
extension Unicode {
struct _NormDataBuffer {
@_hasStorage var storage: [(scalar: Unicode.Scalar, normData: Unicode._NormData)]
@_hasStorage var isReversed: Bool
}
}
extension Unicode {
struct _DecompositionEntry {
@_hasStorage let rawValue: UInt32
}
}
@_hasStorage var _swift_stdlib_nfd_decompositions: UnsafePointer<UInt8>?
protocol _UnicodeEncoding {
associatedtype CodeUnit : FixedWidthInteger, UnsignedInteger where Self.CodeUnit == Self.EncodedScalar.Element
associatedtype EncodedScalar : BidirectionalCollection
associatedtype ForwardParser : _UnicodeParser where Self == Self.ForwardParser.Encoding, Self.ForwardParser.Encoding == Self.ReverseParser.Encoding
associatedtype ReverseParser : _UnicodeParser
}
extension Unicode {
typealias Encoding = _UnicodeEncoding
}
extension Unicode {
enum ParseResult<T> {
case valid(T)
case emptyInput
case error(length: Int)
}
}
protocol _UnicodeParser {
associatedtype Encoding : _UnicodeEncoding
}
extension Unicode {
typealias Parser = _UnicodeParser
}
extension Unicode.ParseResult : Sendable where T : Sendable {
}
extension Unicode {
struct Scalar : Sendable {
@_hasStorage var _value: UInt32
}
}
extension Unicode.Scalar : _ExpressibleByBuiltinUnicodeScalarLiteral, ExpressibleByUnicodeScalarLiteral {
typealias UnicodeScalarLiteralType = Unicode.Scalar
}
extension Unicode.Scalar : CustomStringConvertible, CustomDebugStringConvertible {
}
extension Unicode.Scalar : LosslessStringConvertible {
}
extension Unicode.Scalar : Hashable {
}
extension Unicode.Scalar : Equatable {
}
extension Unicode.Scalar : Comparable {
}
extension Unicode.Scalar {
struct UTF16View : Sendable {
@_hasStorage var value: Unicode.Scalar
}
}
extension Unicode.Scalar.UTF16View : RandomAccessCollection {
typealias Indices = Range<Int>
typealias Element = UInt16
typealias Index = Int
typealias Iterator = IndexingIterator<Unicode.Scalar.UTF16View>
typealias SubSequence = Slice<Unicode.Scalar.UTF16View>
}
extension Unicode.Scalar {
struct UTF8View : Sendable {
@_hasStorage var value: Unicode.Scalar
}
}
extension Unicode.Scalar.UTF8View : RandomAccessCollection {
typealias Indices = Range<Int>
typealias Element = UInt8
typealias Index = Int
typealias Iterator = IndexingIterator<Unicode.Scalar.UTF8View>
typealias SubSequence = Slice<Unicode.Scalar.UTF8View>
}
extension Unicode.Scalar {
struct Properties : Sendable {
@_hasStorage var _scalar: Unicode.Scalar
}
}
extension Unicode.Scalar.Properties {
struct _BinaryProperties : OptionSet {
@_hasStorage let rawValue: UInt64
typealias ArrayLiteralElement = Unicode.Scalar.Properties._BinaryProperties
typealias Element = Unicode.Scalar.Properties._BinaryProperties
typealias RawValue = UInt64
}
}
extension Unicode.Scalar.Properties {
struct _CaseMapping {
@_hasStorage let rawValue: UInt8
}
}
extension Unicode {
typealias Version = (major: Int, minor: Int)
}
extension Unicode {
enum GeneralCategory : Sendable {
case uppercaseLetter
case lowercaseLetter
case titlecaseLetter
case modifierLetter
case otherLetter
case nonspacingMark
case spacingMark
case enclosingMark
case decimalNumber
case letterNumber
case otherNumber
case connectorPunctuation
case dashPunctuation
case openPunctuation
case closePunctuation
case initialPunctuation
case finalPunctuation
case otherPunctuation
case mathSymbol
case currencySymbol
case modifierSymbol
case otherSymbol
case spaceSeparator
case lineSeparator
case paragraphSeparator
case control
case format
case surrogate
case privateUse
case unassigned
}
}
extension Unicode {
struct CanonicalCombiningClass : Comparable, Hashable, RawRepresentable, Sendable {
@_hasStorage let rawValue: UInt8
typealias RawValue = UInt8
}
}
extension Unicode {
enum NumericType : Sendable {
case decimal
case digit
case numeric
}
}
extension Unicode {
struct _NFD {
@_hasStorage let base: Substring.UnicodeScalarView
}
}
extension Unicode._NFD : Sendable {
}
extension Unicode._NFD {
struct Iterator {
@_hasStorage var base: Unicode._InternalNFD<Substring.UnicodeScalarView>.Iterator
}
}
extension Unicode._NFD.Iterator : Sendable {
}
extension Unicode._NFD.Iterator : IteratorProtocol {
typealias Element = Unicode.Scalar
}
extension Unicode._NFD : Sequence {
typealias Element = Unicode.Scalar
}
extension Unicode {
struct _NFC {
@_hasStorage let base: Substring.UnicodeScalarView
}
}
extension Unicode._NFC : Sendable {
}
extension Unicode._NFC {
struct Iterator {
@_hasStorage var base: Unicode._InternalNFC<Substring.UnicodeScalarView>.Iterator
}
}
extension Unicode._NFC.Iterator : Sendable {
}
extension Unicode._NFC.Iterator : IteratorProtocol {
typealias Element = Unicode.Scalar
}
extension Unicode._NFC : Sequence {
typealias Element = Unicode.Scalar
}
struct UniqueArray<Element> : ~Copyable where Element : ~Copyable {
@_hasStorage var _storage: _RigidArray<Element>
}
extension UniqueArray : Sendable where Element : Sendable, Element : ~Copyable {
}
extension UniqueArray : Iterable where Element : ~Copyable {
typealias BorrowingIterator = Span<Element>.BorrowingIterator
typealias Failure = Never
typealias Element = Element
}
extension UniqueArray where Element : ~Copyable {
typealias Index = Int
}
extension UniqueArray : Equatable where Element : Equatable, Element : ~Copyable {
}
extension UniqueArray : Hashable where Element : Hashable, Element : ~Copyable {
}
struct UniqueBox<Value> : ~Copyable where Value : ~Copyable {
@_hasStorage let pointer: UnsafeMutablePointer<Value>
deinit
}
extension UniqueBox : @unchecked Sendable where Value : Sendable, Value : ~Copyable {
}
struct Unmanaged<Instance> where Instance : AnyObject {
@_hasStorage unowned(unsafe) var _value: @sil_unmanaged Instance
}
extension Unmanaged : Sendable where Instance : Sendable {
}
struct UnsafeMutableBufferPointer<Element> : Copyable where Element : ~Copyable {
@_hasStorage let _position: UnsafeMutablePointer<Element>?
@_hasStorage let count: Int
}
extension UnsafeMutableBufferPointer : BitwiseCopyable where Element : ~Copyable {
}
extension UnsafeMutableBufferPointer : Sendable where Element : ~Copyable {
}
extension UnsafeMutableBufferPointer {
typealias Iterator = UnsafeBufferPointer<Element>.Iterator
}
extension UnsafeMutableBufferPointer : @unsafe Sequence {
}
extension UnsafeMutableBufferPointer where Element : ~Copyable {
typealias Index = Int
}
extension UnsafeMutableBufferPointer : @unsafe Collection, @unsafe MutableCollection, @unsafe BidirectionalCollection, @unsafe RandomAccessCollection {
typealias Indices = Range<Int>
typealias SubSequence = Slice<UnsafeMutableBufferPointer<Element>>
typealias Element = Element
}
extension UnsafeMutableBufferPointer : CustomDebugStringConvertible where Element : ~Copyable {
}
extension UnsafeMutableBufferPointer : ConvertibleToBytes {
}
struct UnsafeBufferPointer<Element> : Copyable where Element : ~Copyable {
@_hasStorage let _position: UnsafePointer<Element>?
@_hasStorage let count: Int
}
extension UnsafeBufferPointer : BitwiseCopyable where Element : ~Copyable {
}
extension UnsafeBufferPointer : Sendable where Element : ~Copyable {
}
extension UnsafeBufferPointer {
struct Iterator {
@_hasStorage var _position: UnsafePointer<Element>?
@_hasStorage var _end: UnsafePointer<Element>?
}
}
extension UnsafeBufferPointer.Iterator : Sendable {
}
extension UnsafeBufferPointer.Iterator : @unsafe IteratorProtocol {
typealias Element = Element
}
extension UnsafeBufferPointer : @unsafe Sequence {
typealias Element = Element
}
extension UnsafeBufferPointer where Element : ~Copyable {
typealias Index = Int
}
extension UnsafeBufferPointer : @unsafe Collection, @unsafe BidirectionalCollection, @unsafe RandomAccessCollection {
typealias Indices = Range<Int>
typealias SubSequence = Slice<UnsafeBufferPointer<Element>>
}
extension UnsafeBufferPointer : CustomDebugStringConvertible where Element : ~Copyable {
}
extension UnsafeBufferPointer : ConvertibleToBytes {
}
struct UnsafePointer<Pointee> : Copyable where Pointee : ~Copyable {
@_hasStorage let _rawValue: Builtin.RawPointer
}
extension UnsafePointer : Sendable where Pointee : ~Copyable {
}
extension UnsafePointer : _Pointer where Pointee : ~Copyable {
typealias Distance = Int
typealias Pointee = Pointee
}
extension UnsafePointer : Equatable where Pointee : ~Copyable {
}
extension UnsafePointer : Hashable where Pointee : ~Copyable {
}
extension UnsafePointer : Comparable where Pointee : ~Copyable {
}
extension UnsafePointer : Strideable where Pointee : ~Copyable {
typealias Stride = Int
}
struct UnsafeMutablePointer<Pointee> : Copyable where Pointee : ~Copyable {
@_hasStorage let _rawValue: Builtin.RawPointer
}
extension UnsafeMutablePointer : Sendable where Pointee : ~Copyable {
}
extension UnsafeMutablePointer : _Pointer where Pointee : ~Copyable {
typealias Distance = Int
typealias Pointee = Pointee
}
extension UnsafeMutablePointer : Equatable where Pointee : ~Copyable {
}
extension UnsafeMutablePointer : Hashable where Pointee : ~Copyable {
}
extension UnsafeMutablePointer : Comparable where Pointee : ~Copyable {
}
extension UnsafeMutablePointer : Strideable where Pointee : ~Copyable {
typealias Stride = Int
}
extension UnsafePointer : ConvertibleToBytes {
}
extension UnsafeMutablePointer : ConvertibleToBytes {
}
struct UnsafeMutableRawBufferPointer {
@_hasStorage let _position: UnsafeMutableRawPointer?
@_hasStorage let _end: UnsafeMutableRawPointer?
}
extension UnsafeMutableRawBufferPointer : Sendable {
}
extension UnsafeMutableRawBufferPointer {
typealias Iterator = UnsafeRawBufferPointer.Iterator
}
extension UnsafeMutableRawBufferPointer : @unsafe Sequence {
typealias SubSequence = Slice<UnsafeMutableRawBufferPointer>
}
extension UnsafeMutableRawBufferPointer : @unsafe MutableCollection {
typealias Element = UInt8
typealias Index = Int
typealias Indices = Range<Int>
}
extension UnsafeMutableRawBufferPointer : @unsafe RandomAccessCollection {
}
extension UnsafeMutableRawBufferPointer : CustomDebugStringConvertible {
}
extension UnsafeMutableRawBufferPointer : ConvertibleToBytes {
}
struct UnsafeRawBufferPointer {
@_hasStorage let _position: UnsafeRawPointer?
@_hasStorage let _end: UnsafeRawPointer?
}
extension UnsafeRawBufferPointer : Sendable {
}
extension UnsafeRawBufferPointer {
struct Iterator {
@_hasStorage var _position: UnsafeRawPointer?
@_hasStorage var _end: UnsafeRawPointer?
}
}
extension UnsafeRawBufferPointer.Iterator : Sendable {
}
extension UnsafeRawBufferPointer.Iterator : @unsafe IteratorProtocol, @unsafe Sequence {
typealias Element = UInt8
typealias Iterator = UnsafeRawBufferPointer.Iterator
}
extension UnsafeRawBufferPointer : @unsafe Sequence {
typealias SubSequence = Slice<UnsafeRawBufferPointer>
}
extension UnsafeRawBufferPointer : @unsafe Collection {
typealias Element = UInt8
typealias Index = Int
typealias Indices = Range<Int>
}
extension UnsafeRawBufferPointer : @unsafe RandomAccessCollection {
}
extension UnsafeRawBufferPointer : CustomDebugStringConvertible {
}
extension UnsafeRawBufferPointer : ConvertibleToBytes {
}
struct UnsafeRawPointer : @unsafe _Pointer {
typealias Pointee = UInt8
@_hasStorage let _rawValue: Builtin.RawPointer
}
extension UnsafeRawPointer : Sendable {
}
extension UnsafeRawPointer : @unsafe Strideable {
typealias Stride = Int
}
struct UnsafeMutableRawPointer : @unsafe _Pointer {
typealias Pointee = UInt8
@_hasStorage let _rawValue: Builtin.RawPointer
}
extension UnsafeMutableRawPointer : Sendable {
}
extension UnsafeMutableRawPointer : @unsafe Strideable {
typealias Stride = Int
}
extension UnsafeRawPointer : ConvertibleToBytes {
}
extension UnsafeMutableRawPointer : ConvertibleToBytes {
}
extension Unicode {
enum UTF16 : Sendable {
case _swift3Buffer(Unicode.UTF16.ForwardParser)
}
}
extension Unicode.UTF16 : _UnicodeEncoding {
typealias CodeUnit = UInt16
typealias EncodedScalar = _UIntBuffer<UInt16>
struct ForwardParser : Sendable {
typealias _Buffer = _UIntBuffer<UInt16>
@_hasStorage var _buffer: _UIntBuffer<UInt16>
}
struct ReverseParser : Sendable {
typealias _Buffer = _UIntBuffer<UInt16>
@_hasStorage var _buffer: _UIntBuffer<UInt16>
}
}
extension Unicode.UTF16.ReverseParser : _UnicodeParser, _UTFParser {
typealias Encoding = Unicode.UTF16
}
extension Unicode.UTF16.ForwardParser : _UnicodeParser, _UTFParser {
typealias Encoding = Unicode.UTF16
}
enum ScalarFallbackResult : UInt8 {
case invalid
case singleByte
case multiByte
typealias RawValue = UInt8
}
extension Unicode {
enum UTF32 : Sendable {
case _swift3Codec
}
}
extension Unicode.UTF32 : _UnicodeEncoding {
typealias CodeUnit = UInt32
typealias EncodedScalar = CollectionOfOne<UInt32>
struct Parser : Sendable {
}
typealias ForwardParser = Unicode.UTF32.Parser
typealias ReverseParser = Unicode.UTF32.Parser
}
extension Unicode.UTF32.Parser : _UnicodeParser {
typealias Encoding = Unicode.UTF32
}
extension Unicode {
enum UTF8 : Sendable {
case _swift3Buffer(Unicode.UTF8.ForwardParser)
}
}
extension Unicode.UTF8 : _UnicodeEncoding {
typealias CodeUnit = UInt8
typealias EncodedScalar = _ValidUTF8Buffer
struct ForwardParser : Sendable {
typealias _Buffer = _UIntBuffer<UInt8>
@_hasStorage var _buffer: _UIntBuffer<UInt8>
}
struct ReverseParser : Sendable {
typealias _Buffer = _UIntBuffer<UInt8>
@_hasStorage var _buffer: _UIntBuffer<UInt8>
}
}
extension Unicode.UTF8.ReverseParser : _UnicodeParser, _UTFParser {
typealias Encoding = Unicode.UTF8
}
extension Unicode.UTF8.ForwardParser : _UnicodeParser, _UTFParser {
typealias Encoding = Unicode.UTF8
}
extension Unicode.UTF8 {
struct ValidationError : Error, Sendable, Hashable {
@_hasStorage let kind: Unicode.UTF8.ValidationError.Kind
@_hasStorage let byteOffsets: Range<Int>
}
}
extension Unicode.UTF8.ValidationError {
struct Kind : Error, Sendable, Hashable, RawRepresentable {
@_hasStorage let rawValue: UInt8
typealias RawValue = UInt8
}
}
extension Unicode.UTF8.ValidationError.Kind : CustomStringConvertible {
}
extension Unicode.UTF8.ValidationError : CustomStringConvertible {
}
struct UTF8Span : Copyable, ~Escapable, BitwiseCopyable {
@_hasStorage var _unsafeBaseAddress: UnsafeRawPointer?
@_hasStorage var _countAndFlags: UInt64
}
extension UnsafeRawPointer {
enum _UTF8ValidationResult {
case success(isASCII: Bool)
case error(Range<Int>)
}
}
extension UTF8Span {
struct UnicodeScalarIterator : ~Escapable {
@_hasStorage let codeUnits: UTF8Span
@_hasStorage var currentCodeUnitOffset: Int
}
}
extension UTF8Span {
struct CharacterIterator : ~Escapable {
@_hasStorage let codeUnits: UTF8Span
@_hasStorage var currentCodeUnitOffset: Int
}
}
protocol _UTFParser {
associatedtype Encoding : _UnicodeEncoding
}
struct _ValidUTF8Buffer {
typealias Element = UInt8
@_hasStorage var _biasedBits: UInt32
}
extension _ValidUTF8Buffer : Sequence {
typealias SubSequence = Slice<_ValidUTF8Buffer>
struct Iterator : IteratorProtocol, Sequence {
@_hasStorage var _biasedBits: UInt32
typealias Element = UInt8
typealias Iterator = _ValidUTF8Buffer.Iterator
}
}
extension _ValidUTF8Buffer : Collection {
struct Index : Comparable {
@_hasStorage var _biasedBits: UInt32
}
}
extension _ValidUTF8Buffer : BidirectionalCollection {
}
extension _ValidUTF8Buffer : RandomAccessCollection {
typealias Indices = DefaultIndices<_ValidUTF8Buffer>
}
extension _ValidUTF8Buffer : RangeReplaceableCollection {
}
protocol CVarArg {
}
protocol _CVarArgPassedAsDouble : CVarArg {
}
protocol _CVarArgAligned : CVarArg {
}
@_hasStorage let _countGPRegisters: Int
@_hasStorage let _countFPRegisters: Int
@_hasStorage let _fpRegisterWords: Int
@_hasStorage let _registerSaveWords: Int
typealias _VAUInt = UInt32
typealias _VAInt = Int32
extension Int : CVarArg {
}
extension Bool : CVarArg {
}
extension Int64 : CVarArg, _CVarArgAligned {
}
extension Int32 : CVarArg {
}
extension Int16 : CVarArg {
}
extension Int8 : CVarArg {
}
extension UInt : CVarArg {
}
extension UInt64 : CVarArg, _CVarArgAligned {
}
extension UInt32 : CVarArg {
}
extension UInt16 : CVarArg {
}
extension UInt8 : CVarArg {
}
extension OpaquePointer : @unsafe CVarArg {
}
extension UnsafePointer : @unsafe CVarArg where Pointee : ~Copyable {
}
extension UnsafeMutablePointer : @unsafe CVarArg where Pointee : ~Copyable {
}
extension Float : _CVarArgPassedAsDouble, _CVarArgAligned {
}
extension Double : _CVarArgPassedAsDouble, _CVarArgAligned {
}
class __VaListBuilder {
struct Header {
@_hasStorage var gp_offset: UInt32
@_hasStorage var fp_offset: UInt32
@_hasStorage var overflow_arg_area: UnsafeMutablePointer<Int>?
@_hasStorage var reg_save_area: UnsafeMutablePointer<Int>?
}
@_hasStorage var gpRegistersUsed: Int
@_hasStorage var fpRegistersUsed: Int
@_hasStorage var header: __VaListBuilder.Header
@_hasStorage var storage: ContiguousArray<Int>
deinit
}
extension __VaListBuilder : Sendable {
}
struct Zip2Sequence<Sequence1, Sequence2> where Sequence1 : Sequence, Sequence2 : Sequence {
@_hasStorage let _sequence1: Sequence1
@_hasStorage let _sequence2: Sequence2
}
extension Zip2Sequence {
struct Iterator {
@_hasStorage var _baseStream1: Sequence1.Iterator
@_hasStorage var _baseStream2: Sequence2.Iterator
@_hasStorage var _reachedEnd: Bool
}
}
extension Zip2Sequence.Iterator : IteratorProtocol {
typealias Element = (Sequence1.Element, Sequence2.Element)
}
extension Zip2Sequence : Sequence {
typealias Element = (Sequence1.Element, Sequence2.Element)
}
extension Zip2Sequence : Sendable where Sequence1 : Sendable, Sequence2 : Sendable {
}
extension Zip2Sequence.Iterator : Sendable where Sequence1.Iterator : Sendable, Sequence2.Iterator : Sendable {
}
