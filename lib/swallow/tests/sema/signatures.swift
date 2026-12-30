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

// Equal types that a protocol already shortens.
class C1: P1 { }
protocol P1 { }
protocol P2: C2 { }
class C2: P2 { }
func a1<T: C2 & P2>(_: T) { }
func a2<T: C1 & P1>(_: T) { }
protocol Q1 { associatedtype E: Q1 where E.B == E; associatedtype B }
struct G1<T: Q1, U: Q1> { func h<W>(_ w: W) where T.E.B == W { }; func i<W: Q1>(_ w: W) where W.E == T.E.B { } }
protocol R1 { associatedtype A: R1 where Self.A == Self.A.A }
protocol R2 { associatedtype B: R1 where Self == Self.B.A }
func b1<T: R1, U: R2>(_: T, _: U) where T.A.A == U.B.A, T.A.A: AnyObject { }
func b2<T: R1, U: R1>(_: T, _: U) where T.A.A == U.A.A { }
func b3<T: R1, U>(_: T, _: U) where T.A.A.A == U { }
protocol X1 { associatedtype B: X1 }
protocol X2: X1 { associatedtype E }
extension X1 where Self.B: Hashable, Self.B.B == Self, Self.B: X2 { func g0<T: X1>(_: T) where Self.B: AnyObject { } }
func c1<T: X1, U: X1>(_: T, _: U) where T.B == U.B, T.B.B == T { }
func c2<T: Sequence, U: Sequence>(_: T, _: U) where T.Iterator.Element == U, U.Element == T.Element { }
func c3<T: Collection>(_: T) where T.SubSequence == T, T.Element: Equatable { }
func c4<T: Collection>(_: T) where T.SubSequence.SubSequence: Hashable { }
protocol Y1 { associatedtype A: Y1, AnyObject where Self.E == Self; associatedtype E }
protocol Y2 { associatedtype E: Y1, Sequence; associatedtype A }
func d1<T: Y2>(_: T) where T == T.E, T: Y1 { }
func d2<T: Y2 & Y1>(_: T) { }
func d3<T: Y2, U: Y1>(_: T, _: U) where T.E == U { }
func d4<T: Y2, U: Y1>(_: T, _: U) where T.E == U, U.E == T.E { }

class Sg2C { }
protocol Sg2A1: Sg2C { }
protocol Sg2A2: AnyObject { }
protocol Sg2A3: Sg2A1 { associatedtype E where Self == Self.E.B, E: Sg2A4 }
protocol Sg2A4 { associatedtype B }
protocol Sg2A5: Sg2C, Sg2A4 { }
protocol Sg2A6: Sg2A4 where B == Self { }
protocol Sg2A7: Sg2C, Sg2A4 where B == Self { }

class Sg3D<A> { }
class Sg3E1<A>: Sg3D<[A]> { }
protocol Sg3P { associatedtype B }
func sg3_f1<T, U>(_: T, _: U) where T == Sg3D<Int>, T: Sg3D<U> { }
func sg3_f2<T, U>(_: T, _: U) where T == Sg3E1<Int>, T: Sg3D<U> { }
func sg3_f3<T: Sg3P, U>(_: T, _: U) where T.B == Sg3E1<U>, T.B: Sg3D<[Int]> { }
func sg3_f4<T, U>(_: T, _: U) where T: Sg3E1<Int>, T: Sg3D<U> { }

// What an equal type needs to conform.
protocol Sg5X { associatedtype A: Equatable }
protocol Sg5X2 { associatedtype A: Sequence }
protocol Sg5E0 { }
extension Array: Sg5E0 where Element: Sg5E0 { }
protocol Sg5X3 { associatedtype A: Sg5E0 }
func sg5_f1<T: Sg5X, U>(_: T, _: U) where T.A == [U] { }
func sg5_f2<T: Sg5X2, U>(_: T, _: U) where T.A == [U] { }
func sg5_f3<T: Sg5X3, U>(_: T, _: U) where T.A == [U] { }
func sg5_f4<T: Sg5X, U>(_: T, _: U) where T.A == U? { }
func sg5_f5<T: Sg5X, U, V>(_: T, _: U, _: V) where T.A == [U: V] { }
func sg5_f6<T, U>(_: T, _: U) where T: Equatable, T == [U] { }
struct Sg5G<T: Sg5X, U> { func g() where T.A == [U] { } }
extension Sg5G where T.A == [U] { func m() { }; var v: T.A { fatalError() } }
protocol Sg5Y: Sg5X where A == [B] { associatedtype B }

// What libraries write.
func sg7_a1<S: Sequence>(_ s: S) where S.Element == (Int, String) { }
func sg7_a2<S: Sequence, T>(_ s: S, _: T) where S.Element == [T], T: Hashable { }
func sg7_a3<C: Collection>(_ c: C) where C.Element: Collection, C.Element.Element == C.Element { }
func sg7_a4<A: Collection, B: Collection>(_ a: A, _ b: B) where A.Element == B.Element, A.Element: Equatable { }
func sg7_a5<A: Collection, B: Collection>(_ a: A, _ b: B) where A.Index == B.Index, A.SubSequence == B.SubSequence { }
func sg7_a6<C: RangeReplaceableCollection & MutableCollection>(_ c: C) where C.Element == Character { }
func sg7_a7<C: BidirectionalCollection>(_ c: C) where C.SubSequence == Substring { }
func sg7_a8<C: Collection>(_ c: C) where C.SubSequence == C { }
func sg7_a9<C: Collection>(_ c: C) where C.SubSequence: RandomAccessCollection, C.Indices == Range<Int> { }
func sg7_b1<K: Hashable, V, S: Sequence>(_ s: S, _: K, _: V) where S.Element == (key: K, value: V) { }
func sg7_b2<K, V, S: Sequence>(_ s: S, _: K, _: V) where S.Element == Dictionary<K, V>.Element { }
func sg7_b3<S: Sequence, K>(_ s: S, _: K) where S.Element == Set<K> { }
func sg7_b4<S: Sequence>(_ s: S) where S.Element: Sequence, S.Element.Element: Sequence, S.Element.Element.Element == UInt8 { }
func sg7_b5<I: IteratorProtocol>(_ i: I) where I.Element == I { }
func sg7_b6<S: Sequence>(_ s: S) where S.Iterator == S { }
func sg7_b7<S: Sequence>(_ s: S) where S.Iterator == IndexingIterator<S> { }
func sg7_b8<S: Sequence, T>(_ s: S, _: T) where S == Array<T>, T: Equatable { }
func sg7_b9<S: StringProtocol>(_ s: S) where S.SubSequence == Substring { }
func sg7_c1<T: FixedWidthInteger>(_ t: T) where T.Magnitude: UnsignedInteger, T.Stride == Int { }
func sg7_c2<T: BinaryInteger>(_ t: T) where T.Words.Element == UInt, T.Magnitude == T { }
func sg7_c3<T: Strideable>(_ t: T) where T.Stride: SignedInteger { }
func sg7_c4<T: SIMD>(_ t: T) where T.Scalar: FixedWidthInteger, T.MaskStorage == T { }
func sg7_c5<T: SIMD, U: SIMD>(_ t: T, _ u: U) where T.Scalar == U.Scalar, T.MaskStorage == U.MaskStorage { }
func sg7_c6<T: RawRepresentable>(_ t: T) where T.RawValue == String { }
func sg7_c7<T: RawRepresentable>(_ t: T) where T.RawValue: RawRepresentable, T.RawValue.RawValue == Int { }
func sg7_c8<T: OptionSet>(_ t: T) where T.RawValue: FixedWidthInteger, T.Element == T { }
func sg7_c9<T: SetAlgebra>(_ t: T) where T.Element: Comparable, T.ArrayLiteralElement == T.Element { }
struct Sg7Z<A: Sequence, B: Sequence> where A.Element == B.Element { let a: A; let b: B; struct I { var x: A.Iterator; var y: B.Iterator } }
extension Sg7Z: Equatable where A: Equatable, B: Equatable { }
extension Sg7Z where A: Collection, B == [A.Element] { func f() { } }
extension Sg7Z where A == Set<B.Element> { func g() { } }
extension Sg7Z where A.Element: Hashable, B.Iterator == A.Iterator { func h<T: Collection>(_: T) where T.Element == A.Element { } }
extension Dictionary where Value: Collection, Value.Element == Key { func f() { } }
extension Dictionary where Value == [Key] { func g() { } }
extension Array where Element == Array<Int> { func f() { } }
extension Array where Element: Collection, Element.Element: Comparable { func g() { } }
extension Optional where Wrapped == String { func f() { } }
extension Collection where Element == [String: Int], Index == Int { func ff() { } }
extension Collection where Self: RandomAccessCollection, SubSequence == Slice<Self> { func fg() { } }
extension Sequence where Element: Sequence, Element.Element: Hashable { func fh() -> Set<Element.Element> { [] } }
extension LazySequenceProtocol where Elements == Self { func fi() { } }
extension Result where Failure == Never, Success: Sequence { func f() { } }
extension KeyValuePairs where Key == Value { func f() { } }
func sg7_d1<L: Collection, R>(_ l: L, _ r: R) where L.Element == R?, R: Comparable { }
func sg7_d2<L: Collection>(_ l: L) where L.Element == Optional<L.Index> { }
func sg7_d3<L: Collection, F>(_ l: L, _ f: F) where F == (L.Element) -> L.Index { }
func sg7_d4<T, C: Collection>(_: T, _ c: C) where T == C.SubSequence, C: Equatable { }
func sg7_d5<T, C: Collection>(_: T, _ c: C) where T: Collection, T.Element == C.Element, C.SubSequence == T { }

// Typealiases ask what their own parameters ask.
typealias Sg8H<T: Hashable> = [T]
struct Sg8O<K: Hashable> { typealias P = (K, Int); typealias Q<U: Comparable> = (K, U); struct N { } ; typealias R = Int }
func sg8_a1<K, V>(_: Dictionary<K, V>.Element) { }
func sg8_a2<K>(_: Sg8O<K>.P) { }
func sg8_a3<K, U>(_: Sg8O<K>.Q<U>) { }
func sg8_a4<K>(_: Sg8H<K>) { }
func sg8_a5<K>(_: K, _: Sg8O<K>.R) { }
func sg8_a6<S: Sequence, K>(_: S, _: K) where S.Element == Sg8O<K>.P { }
func sg8_a7<S: Sequence, K>(_: S, _: K) where S.Element == Sg8H<K> { }
func sg8_a8<S: Sequence, K>(_: S, _: K) where S.Element == [Sg8O<K>.P?] { }
func sg8_a9<K>(_: K) -> Sg8O<K>.P { fatalError() }
func sg8_b1<K>(_: (Sg8O<K>.P) -> Void) { }
struct Sg8M<K> { func f() where K: Sequence, K.Element == Sg8O<K>.P { } }
typealias Sg8L<K> = Sg8O<K>.P where K: Hashable
func sg8_b2<K>(_: Sg8L<K>) { }
func sg8_b3<K>(_: Sg8O<K>.N) { }
typealias Sg8W<T> = Set<T> where T: Hashable
func sg8_b4<K>(_: Sg8W<K>) { }
typealias Sg8Y<A: Sequence> = Int
func sg8_b5<K>(_: K, _: Sg8Y<K>) { }

// MARK: What nested arguments, members of superclasses and witnesses ask

class Sh9D<A> { }
class Sh9E<A>: Sh9D<[A]> { }
protocol Sh9P { associatedtype B }
func sh9_a1<T: Sh9P, U>(_: T, _: U) where T.B == Sh9E<U>, T.B: Sh9D<[Int]> { }
func sh9_a2<T, U>(_: T, _: U) where T == Sh9E<U>, T: Sh9D<[Int]> { }
func sh9_a3<T: Sh9P, U: Sh9P>(_: T, _: U) where T.B == Sh9E<U.B>, T.B: Sh9D<[Int]> { }
func sh9_a4<T, U, V>(_: T, _: U, _: V) where T: Sh9D<(U, V)>, T: Sh9D<(Int, V)> { }
struct Sh9O<K: Hashable> { typealias P = (K, Int); typealias Q<U: Sequence> = (K, U.Element); struct N { } }
struct Sh9G<T> { var t: [T] }
extension Sh9G: Sequence where T: Hashable { func makeIterator() -> IndexingIterator<[T]> { t.makeIterator() } }
func sh9_b1<T>(_: T) -> Set<T>.Element { fatalError() }
func sh9_b2<T>(_: T, _: Dictionary<T, Int>.Value) { }
func sh9_b3<T>(_: T) -> Sh9G<T>.Iterator? { nil }
func sh9_b4<T>(_: T) -> Sh9G<T>.Element? { nil }
func sh9_b5<T, U>(_: T, _: U, _: Sh9O<T>.Q<U>) { }
func sh9_b6<T>(_: T) -> LazySequence<Set<T>>.Elements? { nil }
protocol Sh9X: Collection { associatedtype B: Collection where Self.Element == Self }
protocol Sh9Z { associatedtype E; associatedtype F: Sh9Z where F.E == E }
protocol Sh9W: Sh9Z where E == Self { }
protocol Sh9Y { associatedtype C: Collection where C.Indices: Sh9X }
func sh9_c1<U: Collection>(_: U) where U.Indices: Sh9X { }
func sh9_c2<U: Collection>(_: U) where U.Indices: Sh9X, U.Index: Hashable { }
func sh9_c3<U: Collection>(_: U) where U.SubSequence.Element: Hashable, U.Iterator.Element: Comparable { }
func sh9_c4<T: Sh9Z>(_: T) where T.F: Sh9W { }
func sh9_c5<T: Sh9Z>(_: T) where T.F.F: Sh9W, T.E: Sequence { }
class Sh9K1<T> { typealias E = [T]; typealias F = T; struct N { }; typealias G = Int }
class Sh9K2<U>: Sh9K1<U> { }
func sh9_d1<T, U>(_: T, _: U) where T: Sh9K1<U>, T.E == [Int] { }
func sh9_d2<T, U>(_: T, _: U) where T: Sh9K2<U>, T.F == Int { }
func sh9_d3<T, U, V>(_: T, _: U, _: V) where T: Sh9K1<U>, V == T.F { }
func sh9_d4<T, U>(_: T, _: U) where T: Sh9K1<U>, T.F: Hashable { }
func sh9_d5<T, U>(_: T, _: U) where T: Sh9K1<U>, T.G == Int { }
func sh9_d6<T: Sh9K1<U>, U>(_: T, _: U) where T.F == Int { }
struct Sh9S<T, U> where T: Sh9K1<U> { func f() where T.F == Int { }; func g<V>(_: V) where V == T.F { }; func h() where T.F: Sequence { } }
extension Sh9S where T.F == Int { func e() { } }
protocol Sh9R { associatedtype A: Sh9K1<Int>; associatedtype B where B == A.F }
func sh9_d7<T: Sh9R, U>(_: T, _: U) where T.A: Sh9K1<U> { }
protocol Sh9V { associatedtype F }
func sh9_d8<T, U>(_: T, _: U) where T: Sh9V, T: Sh9K1<U>, T.F == Int { }
func sh9_d9<T, U>(_: T, _: U) where T: Sequence, T: Sh9K1<U>, T.Element == Int { }
func sh9_e1<T>(_: T) where Set<T>: Collection { }
func sh9_e2<T>(_: T) where Set<T>.Element: Comparable { }
struct Sh9C<T> where Set<T>: Hashable { }
extension Array where Set<Element>: Hashable { func sh9_q() { } }
class Sh9B: Sh9V { typealias F = Int }
protocol Sh9U: Sh9B { }
func sh9_e3<T: Sh9U>(_: T) where T: Sh9B { }
func sh9_e4<T: Sh9V & Sh9B, U>(_: T, _: U) where U == T.F { }
func sh9_e5<T, U>(_: T, _: U) where T == [U], T.Element == Int { }
func sh9_e6<T, U, V>(_: T, _: U, _: V) where T == Dictionary<U, V>, T.Index: Hashable, T.Value: Sequence, V.Element == U { }

// What a type made of members asks for to conform: `Slice<A.Element>` as the Indices of a RandomAccessCollection.
func slices_a<A: RandomAccessCollection>(_: A) where A.Indices == Slice<A.Element> {}
func slices_b<A: RandomAccessCollection, B: Sequence>(_: A, _: B) where A.Indices == Slice<B.Element> {}
func slices_c<A: RandomAccessCollection, B: Sequence>(_: A, _: B) where A.Indices == Slice<B.Element>, B.Element: Collection {}
func slices_d<A: Sequence, B: Sequence>(_: A, _: B) where A.Element: Equatable, A.Element == [B.Element] {}
func slices_e<A: Sequence>(_: A) where A.Element: Equatable, A.Element == [A.Iterator] {}
func slices_f<A: Collection>(_: A) where A.Element: Equatable, A.Element == [A.SubSequence] {}
func slices_g<A: BidirectionalCollection>(_: A) where A.Indices == Slice<A.Element> {}
func slices_h<A: BidirectionalCollection>(_: A) where A.Indices == Slice<A.SubSequence> {}
func slices_i<A: MutableCollection>(_: A) where A.SubSequence == Slice<A.Element>, A.Element: Collection {}
func slices_j<A: RandomAccessCollection, B: Sequence>(_: A, _: B) where A.Element: RandomAccessCollection, A.Element == Slice<B.Element> {}

// Rules that go round: `A.E == E.A`, and what `A` says of its members holds for `A.E.A` and so on, too.
protocol Round1 { associatedtype E: Round1 where E.E == A; associatedtype A: Collection }
protocol Round2 { associatedtype E: Round2; associatedtype B: FixedWidthInteger where Self.E.E == Self.A; associatedtype A: RandomAccessCollection, Sequence }
protocol Round3 { associatedtype B: Round3 where Self.A == Self.B.B; associatedtype A: Collection, AnyObject }
class RoundD<T> { typealias X = T }
protocol RoundQ { associatedtype X }
extension RoundD: RoundQ {}
extension Int: RoundQ { typealias X = Bool }
protocol Round4 { associatedtype E: Round4 where E.E == A; associatedtype A: RoundD<Int> }
func round_a<T: Round4>(_ t: T) where T.E.E: RoundQ {}
func round_b<T: Round4>(_ t: T, _ x: T.E.A.X) -> Int where T.E.A: RoundQ { x }
func round_c<T: Round1>(_ t: T, _ x: T.E.A.A.Index) where T.A.Index == Int {}
protocol RoundP { associatedtype E: RoundP; associatedtype A where A == Int; associatedtype B }
protocol RoundP2: RoundP where E.A: RoundQ, E.B == E.A {}
func round_d<T: RoundP>(_: T) where T.E.A: RoundQ, T.B == T.E.B {}

// The other side of an equation is as short as the other requirements make it, also if it comes
// from further out; and equal members can make the parameters equal.
protocol SgPart { associatedtype E }
protocol SgWhole { associatedtype E; associatedtype I; associatedtype S: SgPart where S.E == E; associatedtype X: SgPart where X.E == I }
struct SgOuter<T, U: SgWhole> where T == U.I { func inner() where U.S == U.X { }; func inner<W>(_: W) where U.S == U.X, W == U.I { } }
struct SgIndices<T, U: Collection> where U.Index == T { func inner() where U.Indices == U.SubSequence { } }
struct SgTwo<T: SgWhole, U: SgWhole> where T.I == U.I { func inner() where U.S == U.X { }; func both() where T.S == T.X, U.S == U.X { } }
func sgFlat<T, U: SgWhole>(_: T, _: U) where T == U.I, U.S == U.X { }
protocol SgLonger: SgWhole where S == X { associatedtype D where D == I }
protocol SgSelf { associatedtype A; associatedtype B; associatedtype E: SgSelf where Self == Self.E.B }
protocol SgSelfToo: SgSelf { associatedtype B: SgSelf, AnyObject; associatedtype A }
func sgSame<T: SgSelf, U: SgSelf>(_: T, _: U) where T.E == U.E { }
func sgSame<T: SgSelfToo & SgSelf, U: SgSelfToo>(_: T, _: U, _: Int) where T.A: SgSelfToo, T.E == U.E { }
