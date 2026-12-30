// Designated, convenience and required initialisers, class methods, casts.
class B { var n: Int; init(n: Int) { self.n = n }; convenience init() { self.init(n: 3) }; func f() -> Int { n }; class func g() -> Int { 1 }; var p: Int { n }; required init(q: Int) { n = q } }
final class D: B { let k: String; init(k: String) { self.k = k; super.init(n: k.count) }; required init(q: Int) { k = ""; super.init(q: q) }; override func f() -> Int { super.f() + 1 }; override class func g() -> Int { super.g() + 2 }; override var p: Int { super.p * 2 } }
func a(_ b: B) -> Int { if let d = b as? D { return d.k.count }; return b is D ? 1 : b.f() + type(of: b).g() }
func c(_ t: B.Type) -> B { t.init(q: 4) }
func e(_ d: D) -> B { d }
