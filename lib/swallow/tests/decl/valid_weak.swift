class B { init() {} }
func mk() -> B { B() }
func mo() -> B? { B() }
weak var g1 = mk()
struct T { weak var a = mk(); weak var b = mo(); weak var c: B? = mk() }
class U { weak var a = mk(); static weak var s = mk() }
func l() { weak var a = mk(); weak var b = mo(); let k = B(); weak var c = k; _ = (a, b, c); a = nil; unowned let u = k; _ = u; weak var z = k as B?; _ = z; if let c { _ = c } }
