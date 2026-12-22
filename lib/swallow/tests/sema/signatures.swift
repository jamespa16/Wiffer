// Generic signatures: what follows from something else is left out, and the rest has
// one order.

protocol Shape { associatedtype Part: Shape; associatedtype Name: Hashable }
protocol Named: Shape where Name == String { associatedtype Label }
protocol Twice: Shape where Part.Part == Self {}
class Base<T> { func same(_: T) {} }
struct Table<Key: Hashable, Value> { var keys: [Key] = [] }

func redundant<T: Equatable & Hashable & Comparable>(_: T) where T: Equatable {}
func implied<C: Collection, D: Sequence>(_: C, _: D) where C.Element == D.Element, C.Element: Hashable, C.Iterator.Element: Equatable {}
func chain<A: Sequence, B: Sequence, C: Sequence>(_: A, _: B, _: C) where A.Element == B.Element, B.Element == C.Element, C.Element == A.Element {}
func concrete<A: Sequence, B: Sequence>(_: A, _: B) where A.Element == B.Element, B.Element == UInt8 {}
func byType<K, V>(_: Table<K, V>) -> [K: V]? { nil }
func members<T: Named>(_: T, _: T.Name, _: T.Part.Name, _: T.Label) {}
func round<T: Twice>(_: T, _: T.Part.Part.Part.Name) {}
func inherits<T, U: Base<T>>(_: T, _: U) {}
func layout<T: AnyObject, U: Base<Int> & Shape>(_: T, _: U) {}
func pinned<U>(_: U) where U: Collection, U.Index == Int, U.SubSequence == ArraySlice<U.Element> {}
func noncopyable<T: ~Copyable & ~Escapable, U: ~Copyable>(_: borrowing T, _: consuming U) {}
func some(_ a: some Collection<Int>, _ b: some Sequence<some Hashable>) {}
func fails<E: Error, T>(_ f: () throws(E) -> T) throws(E) -> T { try f() }
func failing<E, T>(_ f: (T) throws(E) -> Void) {}
func counted<let n: Int, T>(_: InlineArray<n, T>) {}

extension Table where Key == String { func named() {} }
extension Table where Value: Shape, Value.Name == Key { func shaped<T>(_: T) where T == Value.Part {} }
extension Shape where Part == Self { var itself: Part { self } }
extension Named where Self: Collection, Element == Label { var labels: [Label] { [] } }
extension Dictionary where Value == [Key] { subscript(all key: Key) -> Value { [] } }
typealias Bytes<C: Collection> = Slice<C> where C.Element == UInt8
extension Bytes { func checksum() -> UInt8 { 0 } }
