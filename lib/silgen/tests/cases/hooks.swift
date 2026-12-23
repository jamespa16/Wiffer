// functions in arrays and dictionaries, `super.init()` with default arguments
struct H { var a = 1; var b: [Int] = [] }
struct P { var p: [UInt8] = [] }
typealias PH = (H, P) -> Void
typealias EH = (H) -> Void
final class Net {
  var hs = [PH?](repeating: nil, count: 4); var es = [EH?](repeating: nil, count: 4); var n = 0; var d: [Int: EH] = [:]; var one: EH?; var pr: (EH, Int)?
  func reg(_ i: Int, _ h: @escaping PH) { hs[i] = h }
  func unreg(_ i: Int) { hs[i] = nil }
  func seth(_ i: Int, _ h: @escaping EH) { es[i] = h }
  func setd(_ i: Int, _ h: @escaping EH) { d[i] = h; d[i] = nil; one = h; one = nil }
  func call(_ i: Int, _ h: H) { es[i]?(h); if let f = hs[i] { f(h, P()) }; d[i]?(h) }
  init() { hs[1] = { [self] h, p in self.n += h.a }; es[2] = { [self] e in self.n += e.a }; d[3] = { [unowned(unsafe) self] e in self.n = e.a } }
}
class FO { var refs = 1; let name: String; init(_ n: String = "x", flag: Bool = false) { name = n } }
class CF: FO { let ch: Int; init(_ c: Int) { ch = c } }
class CG: FO { let ch: Int; init(_ c: Int) { ch = c; super.init() } }
class Pl { init(z: Int = 3) {} }
class Pm: Pl { var a = [1]; init(_ s: String) { if s == "" { a = [2] } } }
