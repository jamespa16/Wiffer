// Generic requirements that can't be, among some that can.

// MARK: dg3
protocol Dg3X { associatedtype B; associatedtype A }
protocol Dg3Y: Dg3X where A: AnyObject { }
class Dg3C { }
protocol Dg3Q2: Dg3X where A == Int { }
protocol Dg3Q3: Dg3X where A == String { }
protocol Dg3Q4: Dg3X where A: Dg3X { }
protocol Dg3Q5: Dg3X where A: Dg3C { }
func dg3_f1<T: Dg3Q2 & Dg3Q3>(_: T) { }  // ! no type for a generic parameter can be both 'Swift.Int' and 'Swift.String'
func dg3_f2<T: Dg3Q2 & Dg3Q4>(_: T) { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : Dg3X'
func dg3_f3<T: Dg3Q2 & Dg3Q5>(_: T) { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : requirements.Dg3C'
func dg3_f4<T: Dg3Q2 & Dg3Y>(_: T) { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : AnyObject'
func dg3_f5<T: Dg3X>(_: T) where T.B: Dg3Q2, T.B: Dg3Y { }  // ! no type for 'A.B.A' can satisfy both 'A.B.A == Swift.Int' and 'A.B.A : AnyObject'
func dg3_f6<T: Dg3X>(_: T) where T.B: Dg3Q2 & Dg3Q4 { }  // ! no type for 'A.B.A' can satisfy both 'A.B.A == Swift.Int' and 'A.B.A : Dg3X'
func dg3_f7<T: Dg3X>(_: T) where T.A == Int, T.A: Dg3C { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : requirements.Dg3C'
func dg3_f8<T: Dg3X>(_: T) where T.A == Dg3C, T.A: AnyObject { }
func dg3_f9<T: Dg3X>(_: T) where T.A: AnyObject, T.A == () -> Int { }  // ! no type for 'A.A' can satisfy both 'A.A == () -> Swift.Int' and 'A.A : AnyObject'
func dg3_g1<T: Dg3X>(_: T) where T.A: AnyObject, T.A == any Dg3Y { }  // ! no type for 'A.A' can satisfy both 'A.A == requirements.Dg3Y' and 'A.A : AnyObject'
func dg3_g2<T: Dg3X>(_: T) where T.A: AnyObject, T.A == [T.B] { }  // ! no type for 'A.A' can satisfy both 'A.A == [A.B]' and 'A.A : AnyObject'
func dg3_g3<T: AnyObject>(_: T) where T == Int { }  // ! no type for 'A' can satisfy both 'A == Swift.Int' and 'A : AnyObject'
protocol Dg3PA: AnyObject { }
func dg3_g4<T: Dg3X>(_: T) where T.A == any Dg3PA, T.A: AnyObject { }  // ! no type for 'A.A' can satisfy both 'A.A == requirements.Dg3PA' and 'A.A : AnyObject'
func dg3_g5<T: Dg3X>(_: T) where T.A == any Dg3PA, T.A: Dg3PA { }  // ! no type for 'A.A' can satisfy both 'A.A == requirements.Dg3PA' and 'A.A : Dg3PA'
func dg3_g6<T: Dg3X>(_: T) where T.A == any Dg3X, T.A: Dg3X { }  // ! no type for 'A.A' can satisfy both 'A.A == requirements.Dg3X' and 'A.A : Dg3X'
func dg3_g7<T: Dg3X>(_: T) where T.A == any Dg3C & Dg3X, T.A: Dg3C { }  // ! no type for 'A.A' can satisfy both 'A.A == requirements.Dg3C & requirements.Dg3X' and 'A.A : requirements.Dg3C'
func dg3_g8<T: Dg3X>(_: T) where T.A == T.B, T.B == Int, T.A: AnyObject { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : AnyObject'
func dg3_g9<T: Dg3X, U: Dg3Y>(_: T, _: U) where T.A == U.A, T.A == Int { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : AnyObject'
extension Dg3X where A == Int, A: AnyObject { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : AnyObject'
extension Dg3Q2 where A: AnyObject { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : AnyObject'
extension Dg3Q2 where A: Dg3X { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : Dg3X'
extension Dg3Q2 where A == String { }  // ! no type for a generic parameter can be both 'Swift.Int' and 'Swift.String'
extension Dg3Q2 where Self: Dg3Q3 { }  // ! no type for a generic parameter can be both 'Swift.Int' and 'Swift.String'
extension Dg3Q2 where Self: Dg3Q4 { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : Dg3X'
extension Dg3Q2 where Self: Dg3Y { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : AnyObject'
struct Dg3S<T: Dg3X> { func a() where T.A == Int, T.A: AnyObject { }; subscript<U: Dg3Q2 & Dg3Y>(_ u: U) -> Int { 1 }; init<U: Dg3Q2 & Dg3Y>(_ u: U) { } }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : AnyObject' | no type for 'A1.A' can satisfy both 'A1.A == Swift.Int' and 'A1.A : AnyObject' | no type for 'A1.A' can satisfy both 'A1.A == Swift.Int' and 'A1.A : AnyObject'
extension Dg3S where T.A == Int, T.A: Dg3C { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : requirements.Dg3C'
extension Dg3S where T: Dg3Q2 & Dg3Y { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : AnyObject'
enum Dg3E<T: Dg3Q2 & Dg3Q4> { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : Dg3X'
typealias Dg3TA<T: Dg3Q2 & Dg3Q4> = Int  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : Dg3X'
protocol Dg3PB { associatedtype Z: Dg3Q2 & Dg3Y }  // ! no type for 'A.Z.A' can satisfy both 'A.Z.A == Swift.Int' and 'A.Z.A : AnyObject'
protocol Dg3PC { associatedtype Z: Dg3Q2 where Z: Dg3Y }  // ! no type for 'A.Z.A' can satisfy both 'A.Z.A == Swift.Int' and 'A.Z.A : AnyObject' | no type for 'A.Z.A' can satisfy both 'A.Z.A == Swift.Int' and 'A.Z.A : AnyObject'
protocol Dg3PD { associatedtype Z: Dg3Q2 where Z.A: Dg3X }  // ! no type for 'A.Z.A' can satisfy both 'A.Z.A == Swift.Int' and 'A.Z.A : Dg3X'

// MARK: dg4
protocol Dg4X { associatedtype B; associatedtype A }
struct Dg4G<T: Dg4X> where T.A == T.B { }
struct Dg4HH<T: Hashable> { }
typealias Dg4B1<W> = (W) -> Dg4HH<W>  // ! type 'A' does not conform to protocol 'Hashable'
typealias Dg4B2<W: Hashable> = Dg4HH<[W]>
typealias Dg4B3<W: Equatable> = Dg4HH<[W]>  // ! type '[A]' does not conform to protocol 'Hashable'
typealias Dg4B4<W> = Dg4HH<W>?  // ! type 'A' does not conform to protocol 'Hashable'
typealias Dg4B5<W> = Dg4B2<W>  // ! type 'A' does not conform to protocol 'Hashable'
struct Dg4O<T> { typealias Z = Dg4HH<T>; typealias Y<W> = Dg4HH<(W)>; struct N<W: Hashable> { typealias Q = Dg4HH<W>; typealias R = Dg4HH<T> } }  // ! type 'A' does not conform to protocol 'Hashable' | type 'A' does not conform to protocol 'Hashable' | type 'A1' does not conform to protocol 'Hashable'
extension Dg4O where T: Hashable { typealias ZZ = Dg4HH<T> }
extension Dg4O { typealias ZY = Dg4HH<T> }  // ! type 'A' does not conform to protocol 'Hashable'
protocol Dg4PP { associatedtype E; typealias L = Dg4HH<E>; typealias M = Dg4HH<Self> }  // ! type 'A' does not conform to protocol 'Hashable' | type 'A.E' does not conform to protocol 'Hashable'
extension Dg4PP { typealias K = Dg4HH<E> }  // ! type 'A.E' does not conform to protocol 'Hashable'
extension Dg4PP where E: Hashable { typealias J = Dg4HH<E> }
func dg4_f<T>(_ x: T) { typealias Q = Dg4HH<T>; typealias R<W> = Dg4HH<W>; typealias RR<W: Hashable> = Dg4HH<W> }  // ! type 'A' does not conform to protocol 'Hashable' | type 'A1' does not conform to protocol 'Hashable'
typealias Dg4C1<W> = any Collection<Dg4HH<W>>  // ! type 'A' does not conform to protocol 'Hashable'
typealias Dg4C2<W> = Int where W: Hashable
typealias Dg4C3<W> = Dg4HH<W> where W: Hashable
typealias Dg4C4 = Dg4HH<Int?>
typealias Dg4C5 = Dg4HH<() -> Int>  // ! type '() -> Swift.Int' does not conform to protocol 'Hashable'

// MARK: dg5
struct Dg5HH<T: Hashable> { }
typealias Dg5C3<W> = Dg5HH<W> where W: Hashable
typealias Dg5C4<W: Hashable> = Dg5HH<W>
typealias Dg5C5<W> = Int where W: Hashable
typealias Dg5C6<W, X> = Int where W == Dg5HH<X>
typealias Dg5C7<W, X: Hashable> = Int where W == Dg5HH<X>
func dg5_f<X>(_ x: Dg5HH<X>) { }
struct Dg5J<X> where X: Collection, X.Element == Dg5HH<X.Index> { }

// MARK: dg8
class Dg8D<Dg8X> { }
protocol Dg8X { associatedtype A: Dg8X; associatedtype E: Dg8X; associatedtype B }
protocol Dg8Y { associatedtype B: Dg8X; associatedtype A }
struct Dg8G0<T: Dg8Y, U: Dg8X> where U == T { struct N<W> where U.E: AnyObject { } }
struct Dg8G1<T: Dg8Y, U: Dg8X> where U == T { struct N<W> where T.E: AnyObject { } }
struct Dg8G2<T: Dg8Y, U: Dg8X> where U == T { func h<W>(_ w: W) where U.E: AnyObject { }; func k(_ x: U.E) { }; var e: U.E { fatalError() } }
struct Dg8G3<T: Dg8Y, U: Dg8X> where U == T.B { struct N<W> where U.E: AnyObject { }; func k(_ x: U.E) { } }
struct Dg8G4<T: Dg8Y, U: Dg8X> where U == T { struct N<W> where T.B == U, U.E: AnyObject { } }
struct Dg8G5<T: Dg8Y, U: Dg8X> where T.B == U { struct N<W> where W == U, W.E: AnyObject { } }
protocol Dg8Z where Self.A == Self { associatedtype A: Dg8Z, Equatable }
struct Dg8H0<T: Dg8Z> { struct N<W> where T.A: AnyObject { } }
struct Dg8H1<T: Dg8Z, V: Dg8Z> { struct N<W> where T.A == V.A { } }
func dg8_h2<T: Dg8Z>(_ t: T, _ u: T.A) where T.A: AnyObject { }
func dg8_h3<T: Dg8Z, V: Dg8Z>(_ t: T, _ u: V) where T.A == V.A { }
struct Dg8H4<T: Dg8Z> { func f(_ x: T.A) { } }
func dg8_r1<T: Dg8D<T>>(_: T) { }
func dg8_r2<T: Dg8X>(_: T) where T: Dg8D<T.E> { }  // ! superclass constraint 'A' : 'requirements.Dg8D<A.E>' is recursive
func dg8_r3<T: Dg8X>(_: T) where T.A: Dg8D<T.E> { }
func dg8_r4<T: Dg8X>(_: T) where T.A: Dg8D<T.A> { }
func dg8_r5<T: Dg8X>(_: T) where T.A: Dg8D<T.A.E> { }  // ! superclass constraint 'A.A' : 'requirements.Dg8D<A.A.E>' is recursive
func dg8_r6<T: Dg8X>(_: T) where T.A: Dg8D<T> { }
func dg8_r7<T: Dg8X>(_: T) where T: Dg8D<[T.E]> { }  // ! superclass constraint 'A' : 'requirements.Dg8D<[A.E]>' is recursive
func dg8_r8<T: Dg8X, U: Dg8X>(_: T, _: U) where T: Dg8D<U.E>, U: Dg8D<T.E> { }
func dg8_r9<T: Dg8X, U: Dg8X>(_: T, _: U) where T == U, T: Dg8D<U.E> { }  // ! superclass constraint 'A' : 'requirements.Dg8D<B.E>' is recursive
protocol Dg8Y2 { associatedtype E: Dg8Y2 }
func dg8_r10<T: Dg8Y2>(_: T) where T.E.E: Dg8D<T.E.E>, T == T.E.E { }
func dg8_q1<T: Dg8X>(_: T) where T == [T.E] { }  // ! self-referential generic requirement
func dg8_q2<T: Dg8X, U: Dg8X>(_: T, _: U) where T == [U.E], U == [T.E] { }  // ! 'E' is not a member type of type 'A' | 'E' is not a member type of type 'B' | no type for 'A' can meet the requirements: it would contain itself
func dg8_q3<T, U: Dg8X>(_: T, _: U) where T == [U.A], T: Dg8X { }  // ! no type for 'A' can satisfy both 'A == [B.A]' and 'A : Dg8X'
func dg8_q4<T, U: Dg8X>(_: T, _: U) where T == [U.A], T: Hashable { }
func dg8_q5<T, U: Dg8X>(_: T, _: U) where T == (U.A, Int), T: Dg8X { }  // ! no type for 'A' can satisfy both 'A == (B.A, Swift.Int)' and 'A : Dg8X'
func dg8_q6<T, U>(_: T, _: U) where T: Dg8D<U>, T == (Int, Int) { }  // ! no type for 'A' can satisfy both 'A == (Swift.Int, Swift.Int)' and 'A : requirements.Dg8D<B>'
func dg8_q7<T, U>(_: T, _: U) where T: Dg8D<U>, T == Dg8D<Int> { }
func dg8_q8<T, U>(_: T, _: U) where T == Int, T: AnyObject { }  // ! no type for 'A' can satisfy both 'A == Swift.Int' and 'A : AnyObject'
struct Dg8G6<T: Dg8X> { func g() where T == [Int] { }; func h<W>(_: W) where T.E == [W], W == Int { } }  // ! no type for 'A' can satisfy both 'A == [Swift.Int]' and 'A : Dg8X' | no type for 'A.E' can satisfy both 'A.E == [Swift.Int]' and 'A.E : Dg8X'
struct Dg8G7<T: Dg8Y> where T.B: Dg8Y { struct N<W> where T.B: Hashable { } }
extension Dg8X where Self == Int { }  // ! no type for 'A' can satisfy both 'A == Swift.Int' and 'A : Dg8X'
extension Dg8X where Self == [Int] { func f() { } }  // ! no type for 'A' can satisfy both 'A == [Swift.Int]' and 'A : Dg8X'
extension Dg8X where A == [Self] { }  // ! no type for 'A.A' can satisfy both 'A.A == [A]' and 'A.A : Dg8X'

// MARK: dg9
protocol Dg9X { associatedtype A: Dg9X; associatedtype E: Dg9X; associatedtype B }
protocol Dg9Y { associatedtype B: Dg9X; associatedtype A }
protocol Dg9Z where Self.A == Self { associatedtype A: Dg9Z, Equatable }
protocol Dg9ZZ where Self.A == Self { associatedtype A: Dg9ZZ; associatedtype B }
func dg9_h3<T: Dg9Z, V: Dg9Z>(_ t: borrowing T, _ u: borrowing V) where T.A == V.A { }
func dg9_h4<T: Dg9ZZ, V: Dg9ZZ>(_ t: borrowing T, _ u: borrowing V) where T.B == V { }
func dg9_h5<T: Dg9ZZ, V: Dg9ZZ>(_ t: borrowing T, _ u: borrowing V) where T.B == V.A { }
func dg9_h6<T: Dg9ZZ, V: Dg9ZZ>(_ t: borrowing T, _ u: borrowing V) where T.B == V.B { }
func dg9_h7<T: Dg9ZZ, V: Dg9X>(_ t: borrowing T, _ u: borrowing V) where T == V.E { }
func dg9_h8<T: Dg9ZZ, V: Dg9X>(_ t: borrowing T, _ u: borrowing V) where T.A == V.E { }
func dg9_h9<T: Dg9ZZ, V: Dg9X>(_ t: borrowing T, _ u: borrowing V) where T.A == V { }
struct Dg9G4<T: Dg9Y, U: Dg9X> where U == T { struct N<W> where T.B == U { }; func f() where T.B == T { }; func g() where T.B.E: AnyObject { } }
func dg9_i1<T: Dg9Y, U: Dg9X>(_ t: borrowing T, _ u: borrowing U) where U == T, T.B == U { }
func dg9_i2<T: Dg9Y & Dg9X>(_ t: borrowing T) where T.B == T { }
func dg9_i3<T: Sequence & IteratorProtocol>(_ t: borrowing T) where T.Iterator == T { }
func dg9_i4<T: Collection, U: Collection>(_ t: borrowing T, _ u: borrowing U) where T.SubSequence == T, U.SubSequence == U, T == U.SubSequence { }

// MARK: dga
protocol DgaX { associatedtype A: DgaX; associatedtype E: DgaX; associatedtype B }
protocol DgaY { associatedtype B: DgaX; associatedtype A }
func dga_i1<T: DgaY, U: DgaX>(_ t: borrowing T, _ u: borrowing U, _ e: U.E) where U == T, T.B == U { }
func dga_i2<T: DgaY, U: DgaX>(_ t: borrowing T, _ u: borrowing U, _ e: T.B.E) where U == T, T.B == U { }
func dga_i3<T: DgaY>(_ t: borrowing T, _ e: T.E) where T.B == T { }
func dga_i4<T: DgaY>(_ t: borrowing T, _ e: T.B.E) where T.B == T { }
func dga_i5<T: DgaY, U: DgaX>(_ t: borrowing T, _ e: U.E) where T.B == U { }
func dga_i6<T: DgaY, U>(_ t: borrowing T, _ e: U.E) where T.B == U { }
func dga_need<T: DgaX>(_: borrowing T) { }
func dga_i7<T: DgaY>(_ t: borrowing T) where T.B == T { dga_need(t) }
func dga_i8<T: Sequence>(_ t: borrowing T, _ e: T.Element) where T.Iterator == T { }
func dga_i9<T: Sequence>(_ t: T) where T.Iterator == T { var t = t; _ = t.next() }

// MARK: dgb
protocol DgbX { associatedtype A: DgbX; associatedtype E: DgbX; associatedtype B }
protocol DgbY { associatedtype B: DgbX; associatedtype A }
struct DgbG4<T: DgbY, U: DgbX> where U == T { func f<W>(_ w: W) where T.B == U, U.E: AnyObject { } }
struct DgbG5<T: DgbY, U: DgbX> where U == T { func f<W>(_ w: W) where T.B == U { }; func g<W>(_ w: W, _ e: U.E) where T.B == U { } }
struct DgbG6<T: DgbY, U: DgbX> where U == T { func f<W>(_ w: W) where U.E: AnyObject, T.B == U { } }
struct DgbG7<T: DgbY, U: DgbX> where U == T { func f<W>(_ w: W) where T.B == U, T.E: AnyObject { } }
func dgb_i1<T: DgbY, U: DgbX>(_ t: borrowing T, _ u: borrowing U) where U == T, T.B == U, U.E: AnyObject { }
struct DgbG8<T: DgbY, U: DgbX> where U == T { func f() where T.B == T, T.E: AnyObject { } }
struct DgbG9<T: DgbY & DgbX> { func f() where T.B == T, T.E: AnyObject { } }
struct DgbGA<T: DgbY & DgbX> { func f() where T.B == T { }; func g(_ x: T.E) where T.B == T { } }

// MARK: dgc
protocol DgcX { associatedtype A: DgcX; associatedtype E: DgcX; associatedtype B }
protocol DgcY { associatedtype B: DgcX; associatedtype A }
func dgc_a1<T: DgcY & DgcX>(_ t: borrowing T, _ e: T.E) where T.B == T { }
struct DgcG<T: DgcY & DgcX> { func a2(_ e: T.E) where T.B == T { } }
struct DgcH<T: DgcY & DgcX> { func a3<W>(_ t: borrowing W, _ e: T.E) where T.B == T { } }
extension DgcG where T.B == T { func a4(_ e: T.E) { } }
func dgc_a5<T: DgcY>(_ t: borrowing T, _ e: T.E) where T: DgcX, T.B == T { }
struct DgcK<T: DgcY> where T: DgcX { func a6(_ e: T.E) where T.B == T { }; func a7(_ e: T.B.E) where T.B == T { }; func a8() where T.B == T { } }

// MARK: dgd
protocol DgdX { associatedtype A: DgdX; associatedtype E: DgdX; associatedtype B }
protocol DgdY { associatedtype A: AnyObject }
protocol DgdW1 where Self == Int { associatedtype A }  // ! same-type requirement makes generic parameter 'Self' non-generic
protocol DgdW2 { associatedtype A where Self == Self.A }
class DgdD<T> { }
protocol DgdW3 { associatedtype A; associatedtype B: DgdD<Self.B> }
protocol DgdW4: DgdX where Self: DgdD<Self.A> { }
extension DgdX where A: DgdD<E> { }
extension DgdX where A: DgdD<A.E> { }  // ! superclass constraint 'A.A' : 'requirements.DgdD<A.A.E>' is recursive
struct DgdS1<T: DgdX> where T.A: DgdD<T.A.E> { struct N<W> { }; func f<U>(_: U) { }; func g<U>(_: U) where U == T { } }  // ! superclass constraint 'A.A' : 'requirements.DgdD<A.A.E>' is recursive | superclass constraint 'A.A' : 'requirements.DgdD<A.A.E>' is recursive | superclass constraint 'A.A' : 'requirements.DgdD<A.A.E>' is recursive

// MARK: dg2
protocol Dg2X { associatedtype Dg2B; associatedtype A }
protocol Dg2Y: Dg2X where A: AnyObject { }
struct Dg2G<T: Dg2X> where T.A == T.Dg2B { }
struct Dg2H<T: Dg2X, U: Dg2Y> { }
typealias Dg2A1<W: Dg2X> = Dg2G<W>  // ! 'Dg2G' requires the types 'A.A' and 'A.Dg2B' be equivalent
typealias Dg2A2<W: Dg2X> = Dg2G<W> where W.A == W.Dg2B
typealias Dg2A3<W: Dg2X> = [Dg2G<W>]  // ! 'Dg2G' requires the types 'A.A' and 'A.Dg2B' be equivalent
typealias Dg2A4<W: Dg2X> = Dg2H<W, W>  // ! type 'A' does not conform to protocol 'Dg2Y'
typealias Dg2A5<W> = Set<W>  // ! type 'A' does not conform to protocol 'Hashable'
typealias Dg2A6<W> = Dg2H<W, W>  // ! type 'A' does not conform to protocol 'Dg2X'
struct Dg2K<U: Dg2Y> { struct N<W> where U.A == Int { }; func h<W>(_ w: W) where U.A == Int { }; func i() where U.A == Int { } }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : AnyObject' | no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : AnyObject' | no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : AnyObject'
extension Dg2K where U.A == Int { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : AnyObject'
func dg2_f<U: Dg2Y>(_: U) where U.A == Int { }  // ! no type for 'A.A' can satisfy both 'A.A == Swift.Int' and 'A.A : AnyObject'
protocol Dg2Q1 { associatedtype E where Self: Dg2X }  // ! constraint with subject type of 'Self' is not supported; add it to the protocol's inheritance clause
protocol Dg2Q2 { associatedtype E where Self.E: Dg2X; associatedtype F where E == Int }  // ! no type for 'A.E' can satisfy both 'A.E == Swift.Int' and 'A.E : Dg2X' | no type for 'A.E' can satisfy both 'A.E == Swift.Int' and 'A.E : Dg2X' | no type for 'A.E' can satisfy both 'A.E == Swift.Int' and 'A.E : Dg2X'
protocol Dg2Q3 { associatedtype E where Self: AnyObject }  // ! constraint with subject type of 'Self' is not supported; add it to the protocol's inheritance clause
protocol Dg2Q4 where Self: Dg2X { associatedtype E }
class Dg2B { }
protocol Dg2Q5 { associatedtype E where Self: Dg2B }  // ! constraint with subject type of 'Self' is not supported; add it to the protocol's inheritance clause
