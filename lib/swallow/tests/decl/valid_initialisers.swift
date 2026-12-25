class A { var n = 0; init() {}; init(a: Int) throws {}; convenience init(b: Int) { if b > 0 { self.init() } else { self.init(c: 1) } }; convenience init(c: Int) { (self.init()) } }
class B: A { override init() { super.init() }; init(d: Int) { }; convenience init(e: Int) throws { try self.init(a: e) }; override init(a: Int) throws { try super.init(a: a) } }
class C: A { var k: Int; init?(k: Int) { if k == 0 { return nil }; self.k = k; do { try super.init(a: 1) } catch { return nil } } }
class D: A { init(z: Int) { switch z { case 0: super.init(); default: try! super.init(a: z) } } }
extension A { convenience init(f: Int) { self.init(); n = f } }
class E { init() throws {} }
class F: E { override init() throws {}; init(a: Int) throws { try super.init() } }
class G { init() throws {}; init(a: Int) {} }
class H: G { init(q: Int) { super.init(a: q) } }
struct S { init() {}; init(a: Int) { self.init() }; init?(b: Int) { guard b > 0 else { return nil }; self.init() } }
enum N { case a, b; init(_ x: Int) { if x > 0 { self = .a } else { self.init(1) } } }
struct T1 { var x: [T1]; var y: UnsafePointer<T1>?; var z: () -> T1; var c: K<T1>?; var m: T1.Type }
class K<T> { var t: T; init(_ t: T) { self.t = t } }
struct Ref<T> { var p: K<T>; var q: [Int: T] }
struct T2 { var r: Ref<T2>; var a: (Ref<T2>, [T2]) }
indirect enum L<T> { case nil_, cons(T, L<T>) }
enum M { case a([M]), b(L<M>); indirect case c(M) }
struct T3<X> { var x: X; var e: L<T3<X>>? }
func loc() -> Int { func f(_ x: Int) -> Int { x }; func f(_ x: String) -> Int { 1 }; func f(a: Int) -> Int { a }; struct Q { var a = 1 }; func g() -> Int { let f = 1; return f }; return f(1) + f("") + f(a: 1) + Q().a + g() }
protocol P1 {}; protocol P2 {}
func co<T: A & P1>(_ t: T) -> Int { t.n }
func co2<T>(_ t: T) -> Int where T: A & P1 & P2 { t.n }
func co3<T: P1 & P2 & AnyObject>(_ t: T, _ u: any P1 & A) -> Int { u.n }
func eq<T, U>(_ t: T, _ u: [U]) where T == [U], U: Equatable {}
func eq2<T, U: Sequence>(_ t: T, _ u: U) where T == U.Element, U.Element == Int {}
let cf: @convention(c) (Int, UnsafeMutableRawPointer?, Bool, UnsafePointer<UInt8>?) -> UnsafeMutablePointer<Int>? = { _, _, _, _ in nil }
let cg: @convention(c) () -> Void = { }, ch: (@convention(c) (Int32) -> Int)? = nil
@_cdecl("vf") public func vf(_ x: UnsafeRawPointer, _ f: @convention(c) (UnsafeMutableRawPointer?) -> Void, _ n: Int) -> UInt64 { f(nil); return 1 }
@_cdecl("vg") func vg() -> Never { fatalError() }
extension Array { func pairs<X, Y>(_ x: X.Type) -> [X] where Element == (X, Y) { map { $0.0 } }; func pp<X, Y>() -> Int where Element == (X, Y) { count } }
struct NCo<T: ~Copyable>: ~Copyable { var t: T }
extension NCo: Copyable where T: Copyable {}
struct NE<T: ~Copyable & ~Escapable>: ~Copyable { var a = 1 }
extension NE: Copyable where T: Copyable & ~Escapable {}
protocol NP: ~Copyable { func f() }
extension NCo: NP where T: ~Copyable { func f() {} }
class W { weak var w: W?; unowned var u: W; unowned(unsafe) let v: W; init(_ x: W) { u = x; v = x } }
func lab(_ o: Int?) -> Int { a: do { if let o { if o > 1 { break a }; return o } }; b: if o == nil { break b }; c: switch o { case .some(let x) where x > 1: break c; default: return 1 }; return 2 }
class RQ { required init(x: Int) {}; class func make() -> Self { self.init(x: 1) } }
final class RR: RQ { }
class SS: RQ { required init(x: Int) { super.init(x: x) }; convenience init() { self.init(x: 1) } }
struct PG { private(set) var a = 1; static nonisolated(unsafe) var g = 1; nonisolated let n = 2 }
struct Rth { func each(_ f: (Int) throws -> Void) rethrows { try { try f(1) }(); for i in 0..<2 { try f(i) } } }
