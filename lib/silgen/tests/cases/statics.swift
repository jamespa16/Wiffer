class Ds { var n = 1; static let k = 7; static func ok(_ x: Int) -> Bool { x > k }; class func cl() -> Int { 3 }
  func a(_ x: Int) -> Bool { Self.ok(x) }
  func b(_ x: Int) -> Bool { x > 1 && Self.ok(x) }
  func c(_ x: Int) -> Bool { let f = { Self.ok(self.n) }; return f() || Self.k > x || Self.cl() > n }
  func d() -> Self { n += 1; return self }
  func e(_ v: [Int]) -> Int { v.withUnsafeBufferPointer { p in Self.ok(p[0]) ? 1 : n } }
  static func st(_ x: Int) -> Bool { x > 2 && Self.ok(x) || ok(x) && cl() > 1 }
  func g(_ x: Int) -> Bool { func inner(_ y: Int) -> Bool { Self.ok(y) || y > n }; return inner(x) }
}
final class Df { static func ok(_ x: Int) -> Bool { x > 3 }; func b(_ x: Int) -> Bool { x > 1 && Self.ok(x) }; func d() -> Self { self } }
struct Dt { static func ok(_ x: Int) -> Bool { x > 3 }; func b(_ x: Int) -> Bool { x > 1 && Self.ok(x) } }
final class Pn { weak var parent: Pn?; var kids: [Pn] = []; var obs: [Int] = []; unowned(unsafe) var up: Pn?
  final var tok: Tz; init(_ x: Int) { tok = Tz(x); tok.tb = self; up = nil }
  func rm(_ i: Int) { if let j = obs.firstIndex(where: { $0 == i }) { obs.remove(at: j) } }
  func fil() -> [Pn] { kids.filter { k in k.parent === self } }
  var count: Int { var n = 0; var s = [self]; while let x = s.popLast() { n += 1; s += x.kids; if let p = x.parent { n += p.obs.count } }; return n }
  func dis() { var s = [self]; while let x = s.popLast() { for k in x.kids { s.append(k) }; x.kids = []; if let r = x.up { r.obs = [] } } }
}
final class Tz { unowned(unsafe) var tb: Pn?; init(_ x: Int) { if x > 1 { tb = nil } } }
enum Ve: Equatable { case a, bad(expected: Int32, got: Int32), str(String), b(Int, String) }
func ve(_ x: Ve, _ y: Ve) -> Bool { x == y }
func ln(_ p: [Int?]) -> Int {
  let r = p.withUnsafeBufferPointer { b in
    b[0]! +
      b[1]!
  }
  return r }
enum Ci: UInt8, CaseIterable { case x, y, z }
func ci() -> Int { Ci.allCases.count }
struct Et { var decl: Int; var path: String }
func tp(_ s: inout [(decl: Int, path: String)], _ i: Int) -> String? { guard let l = s.last, l.decl == i else { return nil }; let (d, p) = s.removeLast(); if d > 1 { return p }; s.append((decl: d, path: p)); return s[0].path }
