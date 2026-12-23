// main
func ph(_ n: String = #function) -> Int { n.utf8.count }
struct S { var a: Int { ph() }; var b: Int { get { ph() } set { _ = ph(); print1(#function) } }; subscript(i: Int, k j: Int) -> Int { ph() }; init(x: Int) { _ = ph() }; init() {}
  func m(_ a: Int, b: Int) { let f = { ph() }; _ = f(); func inner(c: Int) { _ = ph() }; inner(c: ph()) }
  static let z = ph(); var q = ph() ; lazy var l = ph()
  static func + (a: S, b: S) -> Int { ph() } }
class K { deinit { _ = ph(); print1(#function) }; init() { print1(#function); _ = ph() } }
let g = ph()
func d(_ x: Int = ph()) {}
extension Int { func e() { _ = ph() } }
func print1(_ s: String) {}
