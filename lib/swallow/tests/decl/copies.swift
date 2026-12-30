struct NC: ~Copyable { var a = 1; deinit {} }
struct A1 { var n: NC }  // ! stored property 'n' of 'Copyable'-conforming struct 'A1' has non-'Copyable' type 'copies.NC'
enum A2 { case a(NC) }  // ! associated value 'a' of 'Copyable'-conforming enum 'A2' has non-'Copyable' type 'copies.NC'
struct A3<T: ~Copyable>: ~Copyable { var t: T }
struct A4 { var n: A3<Int> }
extension A3: Copyable where T: Copyable {}
struct A5 { var n: A3<Int> }
struct A6 { var n: A3<NC> }  // ! stored property 'n' of 'Copyable'-conforming struct 'A6' has non-'Copyable' type 'copies.A3<copies.NC>'
class A7 { var n = NC() }
struct A8<T: ~Copyable> { var t: T }  // ! stored property 't' of 'Copyable'-conforming struct 'A8' has non-'Copyable' type 'A'
struct A9: ~Copyable, Copyable { }  // ! 'A9' required to be 'Copyable' but is marked with '~Copyable'
struct B1: ~Copyable { deinit {} }
struct B2 { deinit {} }  // ! deinitializer cannot be declared in struct 'B2' that conforms to 'Copyable'
enum B3 { case a; deinit {} }  // ! deinitializer cannot be declared in enum 'B3' that conforms to 'Copyable'
struct B4<T: ~Copyable>: ~Copyable { var t: T; deinit {} }  // ! deinitializer cannot be declared in struct 'B4' that conforms to 'Copyable'
extension B4: Copyable where T: Copyable {}
func c1(_ x: NC) {}  // ! parameter of noncopyable type 'copies.NC' must specify ownership
func c2(_ x: borrowing NC) {}
func c3(_ x: consuming NC) -> NC { x }
func c4<T>(_ t: T) {}
func c5(_ x: borrowing NC) { c4(x) }  // ! no way to call this with arguments of type (copies.NC)
func c6(_ x: borrowing NC) -> [NC] { [] }  // ! type 'copies.NC' does not conform to protocol 'Copyable'
func c7(_ x: borrowing NC) -> NC? { nil }
func c8(_ x: borrowing NC) -> (NC, Int) { fatalError() }  // ! tuple with noncopyable element type 'copies.NC' is not supported
func c9(_ x: borrowing NC) -> any Any { x }  // ! cannot convert value of type 'copies.NC' to return type 'Any'
protocol P1: ~Copyable { func f() }
extension NC: P1 { func f() {} }
protocol P2 { func f() }
extension B1: P2 { func f() {} }  // ! type 'copies.B1' does not conform to protocol 'Copyable', which 'P2' requires | type 'copies.B1' does not conform to protocol 'P2': 'copies.B1' does not conform to 'Copyable'
func d1(_ x: borrowing NC) -> any P1 { x }  // ! cannot convert value of type 'copies.NC' to return type 'copies.P1'
func d2(_ x: consuming NC) -> any P1 & ~Copyable { x }
struct NE: ~Escapable { }  // ! an implicit initializer cannot return a nonescapable result
struct E1 { var n: NE }  // ! stored property 'n' of 'Escapable'-conforming struct 'E1' has non-'Escapable' type 'copies.NE'
class E2 { var n: NE?; init() {} }  // ! stored property 'n' of 'Escapable'-conforming class 'E2' has non-'Escapable' type 'copies.NE?'
struct F1: ~Copyable { var x = 1; mutating func f() { let g = { self.x += 1 }; g() } }
extension F1: Equatable { }
struct F2<T> where T: ~Copyable { }
extension F2 where T: ~Copyable { func f(_ t: T) {} }  // ! parameter of noncopyable type 'A' must specify ownership
extension F2 { func g(_ t: T) {} }
func h1(_ x: F2<NC>) { x.g(NC()) }  // ! value of type 'copies.F2<copies.NC>' has no member 'g'
class F3: ~Copyable {}  // ! classes cannot be '~Copyable'
struct F4: ~Copyable, ~Copyable {}
struct F5: ~Int {}  // ! 'Int' cannot be suppressed
struct F6: ~P2 {}  // ! 'P2' cannot be suppressed
protocol F7: ~Copyable, Copyable {}  // ! 'A' required to be 'Copyable' but is marked with '~Copyable'
struct F8 { let f: (NC) -> Void }  // ! parameter of noncopyable type 'copies.NC' must specify ownership
struct F9 { subscript(_ i: Int) -> NC { NC() } }
struct G1 { static let n = NC() }
struct G2 { lazy var n = NC() }  // ! stored property 'n' of 'Copyable'-conforming struct 'G2' has non-'Copyable' type 'copies.NC?'
struct G3 { weak var n: NC? }  // ! 'weak' may only be applied to class and class-bound protocol types, not 'copies.NC'
typealias G4 = Array<NC>  // ! type 'copies.NC' does not conform to protocol 'Copyable'
struct G5: ~Copyable { let a: NC; init(_ a: NC) { self.a = a } }  // ! parameter of noncopyable type 'copies.NC' must specify ownership
struct G6: ~Copyable { indirect enum X: ~Copyable { case a(NC) } }  // ! noncopyable enum 'X' cannot be marked indirect or have indirect cases yet
func i1<T: ~Copyable>(_ t: T) {}  // ! parameter of noncopyable type 'A' must specify ownership
func i2<T: ~Copyable>(_ t: inout T, _ u: __owned T, _ v: __shared T) {}
func i3(_ f: (NC) -> Void) {}  // ! parameter of noncopyable type 'copies.NC' must specify ownership
func i4() { _ = { (n: NC) in } }  // ! parameter of noncopyable type 'copies.NC' must specify ownership
func i5<T: ~Copyable>(_ t: borrowing T) -> T.Type { T.self }
func i6(_ x: borrowing NC) { switch x { case let y: _ = y.a } }
