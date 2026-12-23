class K { var n = 1; init(_ x: Int) { n = x }
  convenience init() { self.init(4) } }
class K2 { var n = 1; init(_ x: Int) { n = x }
  convenience init() { let a = 4; self.init(a) } }
class K3 { var n = 1; init(x: Int) { n = x }
  convenience init() { self.init(x: 4) } }
class K4 { var n: Int; init(_ x: Int) { n = x }
  convenience init(a: Int) { self.init(a) } }
