struct NC: ~Copyable { var a = 1 }
struct NH {}
enum E: Error { case a }
class C {}
func a1() { let x: Set<NH>? = nil; _ = x }  // ! type 'uses.NH' does not conform to protocol 'Hashable'
func a2() { _ = Set<NH>.self }  // ! type 'uses.NH' does not conform to protocol 'Hashable'
func a3(_ a: Any) { _ = a as? Set<NH> }  // ! type 'uses.NH' does not conform to protocol 'Hashable'
func a4() { let x: [NC]? = nil; _ = x }  // ! type 'uses.NC' does not conform to protocol 'Copyable'
func a5() { let x: (NC, Int)? = nil; _ = x }  // ! tuple with noncopyable element type 'uses.NC' is not supported
func a6() { let x: ((NC) -> Void)? = nil; _ = x }  // ! parameter of noncopyable type 'uses.NC' must specify ownership
func a7() { let x: (() throws(NH) -> Void)? = nil; _ = x }  // ! thrown type 'uses.NH' does not conform to the 'Error' protocol
func a8() { let f = { (x: Set<NH>) in }; _ = f }  // ! type 'uses.NH' does not conform to protocol 'Hashable'
func a9() { let f = { () -> Set<NH> in fatalError() }; _ = f }  // ! type 'uses.NH' does not conform to protocol 'Hashable'
func b1() { func g(_ x: Set<NH>) {} }  // ! type 'uses.NH' does not conform to protocol 'Hashable'
func b2() { func g(_ x: NC) {} }  // ! parameter of noncopyable type 'uses.NC' must specify ownership
func b3() { struct L { var x: Set<NH> } }  // ! type 'uses.NH' does not conform to protocol 'Hashable'
func b4() { typealias L = Set<NH> }  // ! type 'uses.NH' does not conform to protocol 'Hashable'
func b5() { do { } catch let x as Set<NH> { _ = x } }  // ! type 'uses.NH' does not conform to protocol 'Hashable'
func b6() { for x: Set<NH> in [] { _ = x } }  // ! type 'uses.NH' does not conform to protocol 'Hashable'
func b7<T>(_ t: T) { _ = Set<T>.self }  // ! type 'A' does not conform to protocol 'Hashable'
func b8() { let f = { (x: NC) in }; _ = f }  // ! parameter of noncopyable type 'uses.NC' must specify ownership
func b9() { let f = { (x: (NC, Int)) in }; _ = f }  // ! tuple with noncopyable element type 'uses.NC' is not supported
func c1() { let x = NC(); let y = (x, 1); _ = y }  // ! tuple with noncopyable element type 'uses.NC' is not supported
func c2() { let x = [NC()]; _ = x }  // ! this expression has no valid type
func c3() { let x: NC? = NC(); _ = x }
func c4() { let x = NC(); let f = { x.a }; _ = f }
func c5(_ x: [String: NC]) {}  // ! type 'uses.NC' does not conform to protocol 'Copyable'
func c6(_ x: inout (NC, Int)) {}  // ! tuple with noncopyable element type 'uses.NC' is not supported
func c7(_ x: () -> NC) {}
func c8(_ x: (inout NC) -> Void, _ y: (borrowing NC) -> Void, _ z: (consuming NC) -> Void) {}
func c9(_ x: (_ a: NC) -> Void) {}  // ! parameter of noncopyable type 'uses.NC' must specify ownership
struct D1 { var f: (NC) -> Void; subscript(n: NC) -> Int { 1 } }  // ! parameter of noncopyable type 'uses.NC' must specify ownership | parameter of noncopyable type 'uses.NC' must specify ownership
struct D2<T: ~Copyable> { var f: (T) -> Void; var g: (borrowing T) -> Void }  // ! parameter of noncopyable type 'A' must specify ownership
struct D3<T: ~Copyable> { typealias F = (T) -> Void }  // ! parameter of noncopyable type 'A' must specify ownership
struct D4<T: ~Copyable> { typealias F = (T, Int) }  // ! tuple with noncopyable element type 'A' is not supported
enum D5<T: ~Copyable>: ~Copyable { case a(T, Int), b(T) }
struct D6 { init(_ n: NC) {} }  // ! parameter of noncopyable type 'uses.NC' must specify ownership
extension D6 { var t: (NC, NC) { fatalError() } }  // ! tuple with noncopyable element type 'uses.NC' is not supported
protocol D7 { func f(_ n: NC); var t: (NC) -> Void { get } }  // ! parameter of noncopyable type 'uses.NC' must specify ownership | parameter of noncopyable type 'uses.NC' must specify ownership
func d8(_ x: some ~Copyable) {}  // ! parameter of noncopyable type 'A' must specify ownership
func d9(_ x: any ~Copyable) {}  // ! parameter of noncopyable type 'any Any<Self: ~Swift.Copyable>' must specify ownership
func e1(_ x: Optional<NC>) {}  // ! parameter of noncopyable type 'uses.NC?' must specify ownership
func e2(_ x: C?, _ y: NC...) {}  // ! parameter of noncopyable type 'uses.NC' must specify ownership
func e3(_ x: borrowing NC...) {}  // ! 'borrowing' must not be used on variadic parameters
func e4(_ x: borrowing C, _ y: consuming [Int]) { _ = x }
struct NC2: ~Copyable {}
indirect enum G1: ~Copyable { case a(Int) }  // ! noncopyable enum 'G1' cannot be marked indirect or have indirect cases yet
enum G2: ~Copyable { indirect case a(NC2); case b }  // ! noncopyable enum 'G2' cannot be marked indirect or have indirect cases yet
enum G3<T: ~Copyable>: ~Copyable { indirect case a(T); case b }
extension G3: Copyable where T: Copyable {}
protocol G4: ~Copyable, Copyable {}  // ! 'A' required to be 'Copyable' but is marked with '~Copyable'
struct G5: ~Escapable { }  // ! an implicit initializer cannot return a nonescapable result
struct G6: ~Escapable { init() {} }  // ! an initializer cannot return a nonescapable result
struct G7: ~Escapable { let a: Int }  // ! an implicit initializer cannot return a nonescapable result
struct G8: ~Escapable & ~Copyable { let a: Int; @_lifetime(immortal) init() { a = 1 } }  // ! '@_lifetime' needs the experimental feature 'Lifetimes', which isn't enabled | an initializer cannot return a nonescapable result
enum G9: ~Escapable { case a, b(Int) }
struct H1<T: ~Escapable>: ~Escapable { var t: T }  // ! an implicit initializer cannot return a nonescapable result
func h2(_ x: borrowing G7) -> G7 { fatalError() }  // ! a function cannot return a nonescapable result
func h3() -> G7 { fatalError() }  // ! a function cannot return a nonescapable result
protocol H4: ~Escapable { init() }  // ! an initializer cannot return a nonescapable result
func h5(_ x: inout G7) {}
struct H6: ~Escapable { var a: G7 { fatalError() } }  // ! an implicit initializer cannot return a nonescapable result | the 'get' accessor cannot return a nonescapable result
