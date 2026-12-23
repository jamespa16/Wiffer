// Self in class functions and required initialisers.
class A { required init() {}; class func mk() -> Self { self.init() }; class func mk2() -> Self { let s = self.init(); return s }; func dup() -> Self { type(of: self).init() }; static func two() -> (Int, Int) { (n(), self.n()) }; class func n() -> Int { 1 }; class func m() -> Int { self.n() } }
final class B: A { override class func n() -> Int { 2 }; class func q() -> Self { self.init() } }
func a() -> Int { B.mk().dup().hashValue2 }
extension A { var hashValue2: Int { type(of: self).n() } }
