// Generic parameters that would contain themselves, or be two types.

// MARK: el1
struct El1S1<A, B> { }
class El1D1<A> { }
protocol El1P1 { associatedtype A }
protocol El1P2: El1P1 { associatedtype E: El1P1 }
func el1_a1<T>(_: T) where T == [T] { }  // ! self-referential generic requirement
func el1_a2<T: El1P1, U: El1P1>(_: T, _: U) where U == El1S1<T.A, Int>, T.A == U { }  // ! no type for 'B' can meet the requirements: it would contain itself
func el1_a3<T: El1P1, U>(_: T, _: U) where U == El1S1<T.A, Int>, T.A == U { }  // ! no type for 'B' can meet the requirements: it would contain itself
func el1_a4<T: El1P1>(_: T) where T.A == El1S1<T.A, Int> { }  // ! self-referential generic requirement
func el1_a5<T: El1P1>(_: T) where T.A == El1S1<T, Int> { }
func el1_a6<T, U>(_: T, _: U) where T == [U], U == [T] { }  // ! no type for 'A' can meet the requirements: it would contain itself
protocol El1Q1 where Self.E == Self.A { associatedtype E: El1P1; associatedtype A where Self.A == El1D1<Self.E.A> }  // ! no type for 'A.A' can meet the requirements: it would contain itself | no type for 'A.E' can meet the requirements: it would contain itself
protocol El1Q2 { associatedtype E where E == [E] }  // ! self-referential generic requirement
protocol El1Q3 { associatedtype E: El1P1 where E == El1S1<E.A, Int> }  // ! self-referential generic requirement
extension El1P1 where A == [A] { }  // ! self-referential generic requirement
extension El1P1 where A == [Self] { }
extension El1P1 where Self == El1D1<A> { }  // ! self-referential generic requirement
extension El1P1 where Self == El1D1<Self> { }  // ! self-referential generic requirement
struct El1G1<T> where T == (T, Int) { }  // ! self-referential generic requirement
struct El1G2<T: El1P1> where T.A == (T.A) -> Int { }  // ! self-referential generic requirement
struct El1G3<T: El1P1> { func f() where T.A == T.A? { } }  // ! self-referential generic requirement
class El1C1<T> { }
func el1_b1<T: El1C1<U>, U>(_: T, _: U) where U == [T] { }
func el1_b2<T: El1C1<T>>(_: T) { }
func el1_b3<T: El1P1>(_: T) where T.A: El1C1<T.A> { }

// MARK: sg4
class Sg4D<A> { }
class Sg4E1<A>: Sg4D<[A]> { }
protocol Sg4P { associatedtype B }
func sg4_f1<T>(_: T) where T == Sg4D<Int>, T: Sg4D<String> { }  // ! same-type requirement makes 'Swift.Int' and 'Swift.String' equal, which they are not
func sg4_f2<T, U>(_: T, _: U) where T == Sg4E1<Int>, T: Sg4D<U>, U == String { }  // ! same-type requirement makes '[Swift.Int]' and 'Swift.String' equal, which they are not
func sg4_f3<T: Sg4P>(_: T) where T.B == Sg4E1<String>, T.B: Sg4D<[Int]> { }  // ? no type for 'T.B' can satisfy both 'T.B : Sg4D<Array<String>>' and 'T.B : Sg4D<Array<Int>>'
func sg4_f4<T, U>(_: T, _: U) where T: Sg4E1<Int>, T: Sg4D<U>, U == Int { }  // ! no type for a generic parameter can be both '[Swift.Int]' and 'Swift.Int'
func sg4_f5<T, U>(_: T, _: U) where T == Sg4E1<Int>, T: Sg4D<U>, U: Sequence { }
func sg4_f6<T, U>(_: T, _: U) where T == Sg4E1<Int>, T: Sg4D<U>, U: FixedWidthInteger { }  // ! no type for 'B' can satisfy both 'B == [Swift.Int]' and 'B : FixedWidthInteger'

// MARK: sg6
class Sg6B0 { }
struct Sg6S0<Sg6X, Y: Equatable> { }
protocol Sg6A0 where Self.B.B == Sg6S0<String, Int> { associatedtype B: Sg6A0 }  // ? no type for 'Self.B.B' can satisfy both 'Self.B.B == Sg6S0<String, Int>' and 'Self.B.B : Sg6A0'
protocol Sg6A1 where Self.B.B == Int { associatedtype B: Sg6A2 }  // ? no type for 'Self.B.B' can satisfy both 'Self.B.B == Int' and 'Self.B.B : Sequence'
protocol Sg6A2 { associatedtype B: Sequence }
protocol Sg6A3 where Self.B.B == [Int] { associatedtype B: Sg6A2 }
protocol Sg6A4: Sequence where Element == [Int] { }
protocol Sg6A5: Sequence where Iterator.Element == [Int], Element: Equatable { }
struct Sg6N { }
protocol Sg6X { associatedtype A: Equatable }
func sg6_f1<T: Sg6X>(_: T) where T.A == [Sg6N] { }
func sg6_f2<T: Sg6X, U>(_: T, _: U) where T.A == [U], U == Sg6N { }  // ? no type for 'U' can satisfy both 'U == Sg6N' and 'U : Equatable'
func sg6_f3<T: Sg6X, U: AnyObject>(_: T, _ u: U) where T.A == [U] { _ = u == u }  // ! operator '==' cannot be applied to operands of type 'B' and 'B'
func sg6_f4<U>(_ u: U) { _ = u == u }  // ! operator '==' cannot be applied to operands of type 'A' and 'A'
class Sg6D94<Y> { }
protocol Sg6P94x { associatedtype E where Self.E: Sg6D94<Self.A.A>; associatedtype A: Sg6P94x }
func sg6_f942<T: Sg6P94x, V: Sg6P94x>(_: T, _: V) where V.E: Sg6D94<Int>, T.E: AnyObject { }  // ? no type for 'V.A.A' can satisfy both 'V.A.A == Int' and 'V.A.A : Sg6P94x'

// MARK: sga
protocol SgaP1 { associatedtype A; associatedtype B where B == Set<A> }  // ? type 'Self.A' does not conform to protocol 'Hashable'
struct SgaO<K: Hashable> { typealias P = (K, Int) }
protocol SgaP2 { associatedtype A; associatedtype B where B == SgaO<A>.P }  // ! type 'A.A' does not conform to protocol 'Hashable'
protocol SgaP3 { associatedtype A; associatedtype B: Collection<Set<A>> }  // ? type 'Self.A' does not conform to protocol 'Hashable'
class SgaK<T: Hashable> { typealias E = [T] }
protocol SgaP4 { associatedtype A; associatedtype B: SgaK<A> }  // ? type 'Self.A' does not conform to protocol 'Hashable'
protocol SgaP5 { associatedtype A: Hashable; typealias C = Set<A>; associatedtype B where B == C }
protocol SgaP6: SgaP5 { associatedtype D where D == C }
extension SgaP5 where B == C { func f() { } }
protocol SgaP7 { associatedtype A; associatedtype B where B == Dictionary<A, Int>.Element }  // ! type 'A.A' does not conform to protocol 'Hashable'
typealias SgaH<T: Hashable> = [T]
protocol SgaP8 { associatedtype A; associatedtype B where B == SgaH<A> }  // ! type 'A.A' does not conform to protocol 'Hashable'
