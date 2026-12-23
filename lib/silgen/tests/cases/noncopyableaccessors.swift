// Accessors of every kind whose values can't be copied.
struct NP: ~Copyable { var x = 0; borrowing func re() -> Int { x } }
class CO { var nc: NP = NP(); var s = 0; var c: Int { _read { yield s } _modify { yield &s } }; var d: Int { _read { yield s } }; var p: UnsafeMutablePointer<Int>; init(_ p: UnsafeMutablePointer<Int>) { self.p = p }; var e: Int { unsafeAddress { UnsafePointer(p) } unsafeMutableAddress { p } } }
struct A { var s = 0; var nc: NP { get { NP() } set { } }; var nd: NP { get { NP() } nonmutating set { } } }
protocol PR { var nc: NP { get set }; var c: Int { get set } }
struct B: PR { var s = 0; var nc: NP { get { NP() } set { } }; var c: Int { _read { yield s } _modify { yield &s } } }
protocol RR: ~Copyable { associatedtype T: ~Copyable; var nc: T { get set }; subscript(i: Int) -> T { get } }
func a(_ a: inout A) { a.nc.x = 1; a.nd.x = 2 }
func d<T: PR>(_ t: inout T) -> Int { t.nc.x + t.nc.re() }
func e<T: PR>(_ t: T) -> Int { t.nc.x + t.nc.re() }
func f<T: RR & ~Copyable>(_ t: borrowing T, _ f: (borrowing T.T) -> Int) -> Int { f(t.nc) + f(t[1]) }
func g(_ c: CO) -> Int { c.nc.x += 1; c.c += 1; c.c = c.d; c.e += c.e; return c.nc.re() }
