// valid: near the new rules
enum XE: Error { case a, b }
func thr() throws {}
func r7(_ f: () throws -> ()) rethrows { try f() }
func r9(_ f: () throws -> ()) rethrows { do { try f() } catch { throw XE.a } }
func r10(_ f: () throws -> ()) rethrows { do { try thr() } catch { } }
func r12(_ f: () throws -> (), _ h: (() throws -> ())?) rethrows { try h?(); try h!() }
func r13(_ f: () throws -> ()) rethrows { try r7 { try f() }; try r7(f) }
func r14(_ f: () throws -> ()) rethrows { func g() throws { try f() }; try g(); try r7(g) }
func r15(_ f: () throws -> ()) rethrows { try? thr(); try! thr(); try f() }
func r16(_ f: () throws -> Int) rethrows -> Int { let x = try f(); return try x == 0 ? f() : f() + 1 }
func r17<E>(_ f: () throws(E) -> ()) throws(E) { try f() }
func r18(_ f: () throws -> ()) rethrows { try r17(f) }
func r19(_ a: @autoclosure () throws -> Bool, _ b: @autoclosure () throws -> Bool) rethrows -> Bool { try a() && b() }
func r20(_ a: Bool?, _ b: @autoclosure () throws -> Bool) rethrows -> Bool { try a ?? b() }
func r21(_ f: () throws -> ()) rethrows { do { do { try f() } catch XE.a { try f() } } catch { throw error } }
func r22(_ f: () throws -> ()) rethrows { for _ in 0..<2 { try f() }; defer { r7 { } } }
struct R23 { init(_ f: () throws -> ()) rethrows { try f() }; func m(_ f: (Int) throws -> Bool) rethrows -> [Int] { try [1, 2].filter(f).map { try f($0) ? 1 : 2 } } }
func r24<T>(_ f: () throws -> T) rethrows -> T { try withUnsafePointer(to: 1) { _ in try f() } }
protocol PI5 { init(); init(a: Int) }
class C8: PI5 { required init() {}; required init(a: Int) {} }
final class C7: PI5 { init() {}; init(a: Int) {} }
class C9: C8 { }
protocol PS9 { func me() -> Self; var q: Self { get }; func o() -> Self?; func t(_ x: Self) -> Bool; static func mk() -> Self }
class C10: PS9 { required init() {}; func me() -> Self { self }; var q: Self { self }; func o() -> Self? { nil }; func t(_ x: C10) -> Bool { true }; static func mk() -> Self { self.init() } }
final class C11: PS9 { func me() -> C11 { self }; var q: C11 { self }; func o() -> C11? { nil }; func t(_ x: C11) -> Bool { true }; static func mk() -> C11 { C11() } }
extension PS9 { func twice() -> Self { me().me() } }
class C12: Equatable { static func == (a: C12, b: C12) -> Bool { a === b } }
class C13: Hashable { static func == (a: C13, b: C13) -> Bool { a === b }; func hash(into h: inout Hasher) {} }
class C14 { func a() -> Self { let x: Self = self; let f = { (y: Self) -> Self in y }; func l(_ z: Self) -> [Self] { [z] }; return l(f(x))[0] }; func b(_ f: () -> Self) {}; subscript(i: Int) -> Self { self } }
class C15 { init() {}; class func mk() -> C15 { C15() }; func n() -> C15 { C15.init() }; convenience init(a: Int) { self.init() } }
final class C16 { init() {}; class func mk() -> C16 { self.init() }; func n() -> Self { type(of: self).init() } }
func g17<T: C8>(_ t: T.Type) -> T { t.init() }
func g18(_ t: C8.Type) -> C8 { t.init(a: 1) }
let v19: C15 = .init()
let v20: C15 = .init(a: 1)
protocol PA<A> { associatedtype A; func a(_ x: A); var v: A { get set }; func b() -> A }
func g21(_ p: any PA<Int>) { p.a(1); _ = p.v + p.b() }
func g22(_ p: inout any PA<Int>) { p.v = 3 }
protocol P23 { func g(_ f: (Self) -> Void); func h(_ f: ((Self) -> Void)?) }
func g23(_ p: any P23) { p.g { _ in }; p.h(nil) }
func g24(_ f: () throws(XE) -> Void) {}
typealias T25<E: Error> = () throws(E) -> Void
func g26<E>(_ f: () throws(E) -> Void) throws(E) { try f() }
struct S42<T> {}
extension S42 where T == Int { typealias I = String }
extension S42 { typealias J = String }
let v45: S42<Int>.I = ""
let v46: S42<Bool>.J = ""
protocol PT38 { typealias Y = Int; associatedtype A; typealias Z = A; func z(_ z: Z) }
func f40() { let _: PT38.Y = 1 }
func f41<T: PT38>(_ t: T, _ z: T.Z) { t.z(z) }
protocol PR47 { associatedtype A: Equatable; func f<T: Sequence>(_: T) where T.Element == A }
