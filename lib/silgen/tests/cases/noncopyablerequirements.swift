// Requirements whose values can't be copied, and what satisfies them.
struct NP: ~Copyable { var x = 0; borrowing func re() -> Int { x } }
class CO { var nc: NP = NP(); let nl = NP(); init() {} }
class CD: CO { override var nc: NP { get { NP() } set { } } }
protocol PR { var nc: NP { get set }; var ng: NP { get } }
struct A: PR { var nc: NP { get { NP() } set { } }; var ng: NP { NP() } }
struct AA: ~Copyable, QR { var nc = NP(); let ng = NP() }
final class AB: PR { var nc = NP(); let ng = NP() }
class AC: PR { var nc = NP(); let ng = NP() }
protocol QR: ~Copyable { var nc: NP { get set }; var ng: NP { get } }
protocol RR: ~Copyable { associatedtype T: ~Copyable; var nc: T { get set } }
struct AR: ~Copyable, RR { var nc = NP() }
func a(_ c: CO) -> Int { c.nc.x + c.nl.x + c.nc.re() }
func b(_ c: CO) { c.nc.x = 1; c.nc.x += 1; c.nc = NP() }
func c(_ c: CD) -> Int { c.nc.x }
func d<T: PR>(_ t: inout T) -> Int { t.nc.x = 1; return t.nc.x + t.ng.x + t.ng.re() }
func e<T: QR & ~Copyable>(_ t: inout T) -> Int { t.nc.x += 1; return t.nc.x + t.ng.x + t.ng.re() }
func f<T: RR & ~Copyable>(_ t: borrowing T, _ f: (borrowing T.T) -> Int) -> Int { f(t.nc) }
