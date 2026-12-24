// Generic requirements that can't be, among some that can.

// MARK: dg3
protocol Dg3X { associatedtype B; associatedtype A }
protocol Dg3Y: Dg3X where A: AnyObject { }
class Dg3C { }
protocol Dg3Q2: Dg3X where A == Int { }
protocol Dg3Q3: Dg3X where A == String { }
protocol Dg3Q4: Dg3X where A: Dg3X { }
protocol Dg3Q5: Dg3X where A: Dg3C { }
func dg3_f1<T: Dg3Q2 & Dg3Q3>(_: T) { }
func dg3_f2<T: Dg3Q2 & Dg3Q4>(_: T) { }
func dg3_f3<T: Dg3Q2 & Dg3Q5>(_: T) { }
func dg3_f4<T: Dg3Q2 & Dg3Y>(_: T) { }
func dg3_f5<T: Dg3X>(_: T) where T.B: Dg3Q2, T.B: Dg3Y { }
func dg3_f6<T: Dg3X>(_: T) where T.B: Dg3Q2 & Dg3Q4 { }
func dg3_f7<T: Dg3X>(_: T) where T.A == Int, T.A: Dg3C { }
func dg3_f8<T: Dg3X>(_: T) where T.A == Dg3C, T.A: AnyObject { }
func dg3_f9<T: Dg3X>(_: T) where T.A: AnyObject, T.A == () -> Int { }
func dg3_g1<T: Dg3X>(_: T) where T.A: AnyObject, T.A == any Dg3Y { }
func dg3_g2<T: Dg3X>(_: T) where T.A: AnyObject, T.A == [T.B] { }
func dg3_g3<T: AnyObject>(_: T) where T == Int { }
protocol Dg3PA: AnyObject { }
func dg3_g4<T: Dg3X>(_: T) where T.A == any Dg3PA, T.A: AnyObject { }
func dg3_g5<T: Dg3X>(_: T) where T.A == any Dg3PA, T.A: Dg3PA { }
func dg3_g6<T: Dg3X>(_: T) where T.A == any Dg3X, T.A: Dg3X { }
func dg3_g7<T: Dg3X>(_: T) where T.A == any Dg3C & Dg3X, T.A: Dg3C { }
func dg3_g8<T: Dg3X>(_: T) where T.A == T.B, T.B == Int, T.A: AnyObject { }
func dg3_g9<T: Dg3X, U: Dg3Y>(_: T, _: U) where T.A == U.A, T.A == Int { }
extension Dg3X where A == Int, A: AnyObject { }
extension Dg3Q2 where A: AnyObject { }
extension Dg3Q2 where A: Dg3X { }
extension Dg3Q2 where A == String { }
extension Dg3Q2 where Self: Dg3Q3 { }
extension Dg3Q2 where Self: Dg3Q4 { }
extension Dg3Q2 where Self: Dg3Y { }
struct Dg3S<T: Dg3X> { func a() where T.A == Int, T.A: AnyObject { }; subscript<U: Dg3Q2 & Dg3Y>(_ u: U) -> Int { 1 }; init<U: Dg3Q2 & Dg3Y>(_ u: U) { } }
extension Dg3S where T.A == Int, T.A: Dg3C { }
extension Dg3S where T: Dg3Q2 & Dg3Y { }
enum Dg3E<T: Dg3Q2 & Dg3Q4> { }
typealias Dg3TA<T: Dg3Q2 & Dg3Q4> = Int
protocol Dg3PB { associatedtype Z: Dg3Q2 & Dg3Y }
protocol Dg3PC { associatedtype Z: Dg3Q2 where Z: Dg3Y }
protocol Dg3PD { associatedtype Z: Dg3Q2 where Z.A: Dg3X }

// MARK: dg4
protocol Dg4X { associatedtype B; associatedtype A }
struct Dg4G<T: Dg4X> where T.A == T.B { }
struct Dg4HH<T: Hashable> { }
typealias Dg4B1<W> = (W) -> Dg4HH<W>
typealias Dg4B2<W: Hashable> = Dg4HH<[W]>
typealias Dg4B3<W: Equatable> = Dg4HH<[W]>
typealias Dg4B4<W> = Dg4HH<W>?
typealias Dg4B5<W> = Dg4B2<W>
struct Dg4O<T> { typealias Z = Dg4HH<T>; typealias Y<W> = Dg4HH<(W)>; struct N<W: Hashable> { typealias Q = Dg4HH<W>; typealias R = Dg4HH<T> } }
extension Dg4O where T: Hashable { typealias ZZ = Dg4HH<T> }
extension Dg4O { typealias ZY = Dg4HH<T> }
protocol Dg4PP { associatedtype E; typealias L = Dg4HH<E>; typealias M = Dg4HH<Self> }
extension Dg4PP { typealias K = Dg4HH<E> }
extension Dg4PP where E: Hashable { typealias J = Dg4HH<E> }
func dg4_f<T>(_ x: T) { typealias Q = Dg4HH<T>; typealias R<W> = Dg4HH<W>; typealias RR<W: Hashable> = Dg4HH<W> }
typealias Dg4C1<W> = any Collection<Dg4HH<W>>
typealias Dg4C2<W> = Int where W: Hashable
typealias Dg4C3<W> = Dg4HH<W> where W: Hashable
typealias Dg4C4 = Dg4HH<Int?>
typealias Dg4C5 = Dg4HH<() -> Int>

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
func dg8_r2<T: Dg8X>(_: T) where T: Dg8D<T.E> { }
func dg8_r3<T: Dg8X>(_: T) where T.A: Dg8D<T.E> { }
func dg8_r4<T: Dg8X>(_: T) where T.A: Dg8D<T.A> { }
func dg8_r5<T: Dg8X>(_: T) where T.A: Dg8D<T.A.E> { }
func dg8_r6<T: Dg8X>(_: T) where T.A: Dg8D<T> { }
func dg8_r7<T: Dg8X>(_: T) where T: Dg8D<[T.E]> { }
func dg8_r8<T: Dg8X, U: Dg8X>(_: T, _: U) where T: Dg8D<U.E>, U: Dg8D<T.E> { }
func dg8_r9<T: Dg8X, U: Dg8X>(_: T, _: U) where T == U, T: Dg8D<U.E> { }
func dg8_q1<T: Dg8X>(_: T) where T == [T.E] { }
func dg8_q2<T: Dg8X, U: Dg8X>(_: T, _: U) where T == [U.E], U == [T.E] { }
func dg8_q3<T, U: Dg8X>(_: T, _: U) where T == [U.A], T: Dg8X { }
func dg8_q4<T, U: Dg8X>(_: T, _: U) where T == [U.A], T: Hashable { }
func dg8_q5<T, U: Dg8X>(_: T, _: U) where T == (U.A, Int), T: Dg8X { }
func dg8_q6<T, U>(_: T, _: U) where T: Dg8D<U>, T == (Int, Int) { }
func dg8_q7<T, U>(_: T, _: U) where T: Dg8D<U>, T == Dg8D<Int> { }
func dg8_q8<T, U>(_: T, _: U) where T == Int, T: AnyObject { }
struct Dg8G6<T: Dg8X> { func g() where T == [Int] { }; func h<W>(_: W) where T.E == [W], W == Int { } }
struct Dg8G7<T: Dg8Y> where T.B: Dg8Y { struct N<W> where T.B: Hashable { } }
extension Dg8X where Self == Int { }
extension Dg8X where Self == [Int] { func f() { } }
extension Dg8X where A == [Self] { }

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
protocol DgdW1 where Self == Int { associatedtype A }
protocol DgdW2 { associatedtype A where Self == Self.A }
class DgdD<T> { }
protocol DgdW3 { associatedtype A; associatedtype B: DgdD<Self.B> }
protocol DgdW4: DgdX where Self: DgdD<Self.A> { }
extension DgdX where A: DgdD<E> { }
extension DgdX where A: DgdD<A.E> { }
struct DgdS1<T: DgdX> where T.A: DgdD<T.A.E> { struct N<W> { }; func f<U>(_: U) { }; func g<U>(_: U) where U == T { } }

// MARK: dg2
protocol Dg2X { associatedtype Dg2B; associatedtype A }
protocol Dg2Y: Dg2X where A: AnyObject { }
struct Dg2G<T: Dg2X> where T.A == T.Dg2B { }
struct Dg2H<T: Dg2X, U: Dg2Y> { }
typealias Dg2A1<W: Dg2X> = Dg2G<W>
typealias Dg2A2<W: Dg2X> = Dg2G<W> where W.A == W.Dg2B
typealias Dg2A3<W: Dg2X> = [Dg2G<W>]
typealias Dg2A4<W: Dg2X> = Dg2H<W, W>
typealias Dg2A5<W> = Set<W>
typealias Dg2A6<W> = Dg2H<W, W>
struct Dg2K<U: Dg2Y> { struct N<W> where U.A == Int { }; func h<W>(_ w: W) where U.A == Int { }; func i() where U.A == Int { } }
extension Dg2K where U.A == Int { }
func dg2_f<U: Dg2Y>(_: U) where U.A == Int { }
protocol Dg2Q1 { associatedtype E where Self: Dg2X }
protocol Dg2Q2 { associatedtype E where Self.E: Dg2X; associatedtype F where E == Int }
protocol Dg2Q3 { associatedtype E where Self: AnyObject }
protocol Dg2Q4 where Self: Dg2X { associatedtype E }
class Dg2B { }
protocol Dg2Q5 { associatedtype E where Self: Dg2B }
