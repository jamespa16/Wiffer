protocol P {}; protocol Q {}; struct SP: P, Q {}
func rnd() -> Bool { true }
func q<T>(_ x: T) -> T { x }
func a1() { let s = (if rnd() { "a" } else { "b" }); _ = s }  // ! 'if' may only be used as expression in return, throw, or as the source of an assignment
func a2() { q(if rnd() { 1 } else { 2 }) }  // ! 'if' may only be used as expression in return, throw, or as the source of an assignment
func a3() { let s = (switch rnd() { default: "a" }); _ = s }  // ! 'switch' may only be used as expression in return, throw, or as the source of an assignment
func a4() { let s = 1 + (if rnd() { 1 } else { 2 }); _ = s }  // ! 'if' may only be used as expression in return, throw, or as the source of an assignment
func a5() { _ = [if rnd() { 1 } else { 2 }] }  // ! 'if' may only be used as expression in return, throw, or as the source of an assignment
class C1 { required init() {}; func o() -> some P { SP() }; func f() -> some Any { return self } }
class C2: P { func m() -> some P { return Self() }; required init() {} }  // ! function with opaque return type cannot return the covariant 'Self' type of a class
func b1(_ x: Bool, _ y: Int, _ z: String) -> (some Any, Int) { if x { return (y, 1) } else { return (z, 1) } }  // ! 'b1(_:_:_:)' declares an opaque return type, but the return statements in its body do not have matching underlying types
func b2() -> [some P] { [] }  // ! cannot convert value of type '[Any]' to return type '[<<opaque return type of places.b2>>.0]'
func b3() -> (some P)? { nil }  // ! cannot convert value of type '<<error type>>' to return type '<<opaque return type of places.b3>>.0?'
func tA(_ f: @autoclosure () -> UnsafeRawPointer) {}
func c1() { var i = 1; tA(&i) }  // ! no way to call this with arguments of type (Swift.Int)
func c2() { var a = [1]; tA(&a); tA("x"); tA([1]) }  // ! no way to call this with arguments of type (Swift.String) | no way to call this with arguments of type ([Swift.Int]) | no way to call this with arguments of type ([Swift.Int])
typealias F1 = (a: Int) -> Int  // ! function types cannot have argument labels; use '_' before 'a'
typealias F2 = (a: Int, b: Int) -> Int  // ! function types cannot have argument labels; use '_' before 'a' | function types cannot have argument labels; use '_' before 'b'
typealias F3 = (_ a: Int) -> Int
typealias F4 = (c d: Int) -> Int  // ! function types cannot have argument labels; use '_' before 'c'
func d1(_ f: (e _: Int) -> Int) {}  // ! function types cannot have argument labels; use '_' before 'e'
func e1() -> [AnyHashable: Any] { ["x": "y"] }  // ! 'AnyHashable' is unavailable | conformance of 'Swift.AnyHashable' to 'Hashable' is unavailable | conformance of 'Swift.AnyHashable' to 'Hashable' is unavailable
func e2() -> Set<AnyHashable> { ["x"] }  // ! 'AnyHashable' is unavailable | conformance of 'Swift.AnyHashable' to 'Hashable' is unavailable
func e3() -> AnyHashable { "x" }  // ! 'AnyHashable' is unavailable
class D0 { func foo() {}; var v = 1 }
class D1: D0 { func g() { let _ = super } ; func g2() { super }; func g3() { _ = (0, super) }; func g4() { super() } }  // ! 'super' may be used only to access a superclass member, subscript, or initializer | 'super' may be used only to access a superclass member, subscript, or initializer | 'super' may be used only to access a superclass member, subscript, or initializer | 'super' may be used only to access a superclass member, subscript, or initializer | no way to call this with arguments of type ()
class D2: D0 { func g() { h { [self] in super.foo() } } }  // ! using 'super' in a closure where 'self' is explicitly captured is not yet supported
class D3: D0 { func g() { h { [self] in _ = 1; super.foo() } } }  // ! using 'super' in a closure where 'self' is explicitly captured is not yet supported
class D4: D0 { func g() { h { super.foo() } ; h { _ = 1; super.foo() } } }
func h(_ f: @escaping () -> Void) {}
func tany(_ a: Any) {}; func tgen<T>(_ a: T) {}
func f1(_ f: () -> Void) { tany(f) }  // ! no way to call this with arguments of type (() -> ())
func f2(_ f: () -> Void) { tgen(f) }  // ! no way to call this with arguments of type (() -> ())
func f3(_ f: () -> Void) { let a: Any = f; _ = a }  // ! cannot convert value of type '() -> ()' to specified type 'Any'
func f4(_ f: () -> Void) { _ = [f] }  // ! this expression has no valid type
func f5(_ f: () -> Void) { _ = (f, 1) }
func f6(_ f: () -> Void) { _ = f as Any }  // ! cannot convert value of type '() -> ()' to type 'Any' in coercion
struct GG<T> { init(f: T) {} }
func f7(_ f: () -> Void) { _ = GG<Any>(f: f) }  // ! no way to call this with arguments of type (() -> ())
func f8(_ f: () -> Void) -> Any { f }  // ! cannot convert value of type '() -> ()' to return type 'Any'
func f9(_ f: () -> Void) { var x: Any = 1; x = f; _ = x }  // ! cannot assign value of type '() -> ()' to type 'Any'
struct IA<T> {}
func g1() { _ = IA<[Int of 3]>() }  // ! type 'Swift.InlineArray<Swift.Int, 3>' does not conform to protocol 'Copyable'
func g2() { let _: [Int of 3] = [1, 2, 3] }  // ! cannot convert value of type '[Swift.Int]' to specified type 'Swift.InlineArray<Swift.Int, 3>'
func ov(int: Int, string: String) {}; func ov(int: Int, string: Int) {}
func g3() { let _ = ov(int:string:) as (Int, Int) -> Void; let _ = ov(int:string:) as Int }  // ! pattern cannot match values of type '<<error type>>'
func g4() { let _ = ov(int:string:) }  // ! ambiguous use of 'ov(int:string:)'
struct MG { var m: Int { mutating get { 1 } }; subscript(i: Int) -> Int { mutating get { 1 } }; var s: MGi { mutating get { MGi() } } }
struct MGi { var a = 1 }
func g5(_ c: MG) { _ = c.m }  // ! value of type 'places.MG' has no member 'm'
func g6(_ c: MG) { _ = c[1] }  // ! no subscript of 'places.MG' takes arguments of type (Swift.Int)
func g7(_ c: MG) { _ = c.s.a }  // ! value of type 'places.MG' has no member 's'
func g8() { _ = MG().m; let k = MG(); _ = k.m; print(k.s) }  // ! value of type 'places.MG' has no member 'm' | value of type 'places.MG' has no member 'm' | value of type 'places.MG' has no member 's'
protocol CB: AnyObject {}
struct RD<T> { }
extension RD where T: AnyObject { func ds() {}; static func ss() {} }
class SK: CB {}
func g9(_ x: RD<CB>, _ y: RD<SK & CB>, _ z: RD<P>) { x.ds(); y.ds(); RD<CB>.ss() }  // ! type 'places.RD<places.CB>' has no member 'ss' | value of type 'places.RD<places.CB>' has no member 'ds' | value of type 'places.RD<places.SK & places.CB>' has no member 'ds'
func h0(_ z: RD<P>) { z.ds() }  // ! value of type 'places.RD<places.P>' has no member 'ds'
extension RD { func dq() where T: P {} }
func h1(_ z: RD<P>) { z.dq() }  // ! value of type 'places.RD<places.P>' has no member 'dq'
enum E0 { case a, b(Int); init(_ x: Int) { self = .a }; func method(_ x: Int) {}; static func st(_ x: Int) -> E0 { .a } }
func h2(_ e: E0) { switch e { case .init(_): break; default: break } }  // ! '_' can only appear in a pattern or on the left side of an assignment
func h3(_ e: E0) { switch e { case .st(_): break; default: break } }  // ! '_' can only appear in a pattern or on the left side of an assignment
func h4(_ e: E0) { if case .method(_) = e {} }  // ! '_' can only appear in a pattern or on the left side of an assignment
protocol OP { func m() -> some P }  // ! 'some' type cannot be the return type of a protocol requirement; did you mean to add an associated type?
protocol OQ { var p: some P { get } }  // ! 'some' type cannot be the return type of a protocol requirement; did you mean to add an associated type?
protocol OR { subscript() -> some P { get } }  // ! 'some' type cannot be the return type of a protocol requirement; did you mean to add an associated type?
protocol OS { func m(_ x: some P) }
enum E1<T> { case x(T), n }
enum Wa { case ed, sp }
func h5(_ p: E1<Int>) { switch p { case E1<String>.x: break; default: break } }  // ! pattern of type 'places.E1<Swift.String>' cannot match 'places.E1<Swift.Int>'
func h6(_ p: E1<Int>) { switch p { case E1<_>.x: break; default: break } }  // ! generic enum type 'places.E1<Swift._>' is ambiguous without explicit generic parameters when matching value of type 'places.E1<Swift.Int>' | type placeholder not allowed here
func h7(_ p: any P) { switch p { case Wa.ed: break; default: break } }  // ! pattern of type 'places.Wa' cannot match 'places.P'
func h8(_ p: E1<Int>) { switch p { case E1.x: break; default: break } }
func h9(_ p: Error) { switch p { case Wa.ed: break; default: break } }  // ! pattern of type 'places.Wa' cannot match 'Swift.Error'
func i1() { let y = [1].bar; [0].zz; _ = y }  // ! value of type '[Swift.Int]' has no member 'bar' | value of type '[Swift.Int]' has no member 'zz'
func i2() { h { return 1 }; let f: (Int) -> Bool = { s in if s == 1 { return }; return true }; _ = f }  // ! no way to call this with arguments of type (() -> Swift.Int) | this expression has no valid type
func i3() { let f = { (s: Int) -> Bool in if s == 1 { return () }; return true }; _ = f }  // ! this expression has no valid type
func i4(_ f: () throws -> Void) rethrows { do { try f() } catch { throw error }; do { throw Wx() } catch { throw error } }  // ! a function declared 'rethrows' may only throw if its parameter does
struct Wx: Error {}
func i5(_ f: () throws -> Void) rethrows { do { throw Wx() } catch { throw error } }  // ! a function declared 'rethrows' may only throw if its parameter does
func i6(_ f: () throws -> Void) rethrows { let x = if rnd() { 1 } else { throw Wx() }; _ = x }  // ! a function declared 'rethrows' may only throw if its parameter does
func i7(_ f: () throws -> Void) rethrows { do { try f(); throw Wx() } catch { throw error } }  // ! a function declared 'rethrows' may only throw if its parameter does
func i8() throws(Wx) { do { try i9() } catch { throw error } }  // ! cannot convert value of type 'Swift.Error' to thrown error type 'places.Wx'
func i9() throws {}
func j1() throws(Wx) { do { throw Wx() } catch { throw error }; do { throw Wy() } catch { throw error } }  // ! cannot convert value of type 'Swift.Error' to thrown error type 'places.Wx' | cannot convert value of type 'Swift.Error' to thrown error type 'places.Wx'
struct Wy: Error {}
func j2() { do throws(Wx) { throw Wy() } catch {} }  // ! cannot convert value of type 'places.Wy' to thrown error type 'places.Wx'
func j3() { do throws(Wx) { try i9() } catch {} }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'places.Wx'
func j4<E: Error>(_ f: () throws(E) -> Void) throws(E) { do { try f() } catch { throw Wx() } }  // ! cannot convert value of type 'places.Wx' to thrown error type 'A'
func tta(_ f: @autoclosure () throws(Wx) -> Int) {}
func gi() throws -> Int { 1 }
func j5() { tta(try gi()) }  // ! thrown expression type 'Swift.Error' cannot be converted to error type 'places.Wx'
