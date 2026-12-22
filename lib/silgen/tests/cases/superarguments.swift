// casts of optionals, self in the arguments of super.init, nameless inout parameters
class FO { var n = 0 }
final class WF: FO { var k = 0 }
struct E1: Error { var a = 0 }
func cnt(_ a: [FO?]) -> Int { var c = 0; for o in a where o is WF { c += 1 }; return c }
func one(_ a: FO?) -> WF? { a as? WF }
func two(_ a: FO?) -> Bool { a is WF }
func three(_ a: FO?) -> WF { a as! WF }
func four(_ a: FO??) -> Bool { if let b = a as? WF { return b.k == 1 }; return false }
class Vw { let p: [Int]; init(p: [Int]) { self.p = p } }
class Wn { var content = [0]; var serial = false; init(t: Int) {} }
final class TW: Wn { var c: Int; let v: Vw
  init(cols: Int, palette: [Int]) { c = cols; v = Vw(p: palette); super.init(t: c * 2); content.append(palette[Int(c)]); serial = true } }
final class TX: Wn { var c: Int; let v: Vw; let q: InlineArray<4, UInt32>
  init(cols: Int, palette: InlineArray<4, UInt32>) { c = cols; v = Vw(p: []); q = palette; super.init(t: c * 2); content.append(Int(palette[Int(c)])); serial = true } }
struct Cm { var run: (inout Int, [Int]) -> Void }
func mk() -> [Cm] { [Cm { sh, a in sh += a.count }, Cm { _, _ in }, Cm { _, a in _ = a }] }
func word(_ b: [UInt8], _ i: Int) -> UInt32 { UInt32(b[i]) }
func hx(_ b: [UInt8]) -> String { "\(word(b, 0)), xml 0x\(String(UInt64(word(b, 1)) << 32 | UInt64(word(b, 2)), radix: 16)) n" }
func hy(_ b: [UInt8]) -> String { "\(UInt64(word(b, 1)) | UInt64(word(b, 2)))" }
struct ST { var a = 1 }
func five(_ a: E1?) -> Bool { a is E1 }
func six(_ a: FO??) -> Bool { a is WF }
func seven(_ a: FO?) -> Int { if a is WF { return 1 }; guard !(a is WF) else { return 2 }; return 3 }
func eight(_ a: (any Error)?) -> Bool { a is E1 }
func nine(_ a: FO?) -> Bool { a is WF? }
func ten(_ a: FO??) -> WF? { a as! WF? }
class Wm { var q: Int; init(q: Int, r: [Int]) { self.q = q }; init(_ a: Int) throws { q = a } }
final class TY: Wm { let c: Int; var v: [Int]; let w: Vw
  init(z: Int) { c = z; v = [z]; w = Vw(p: [1]); super.init(q: c + self.v[0] + w.p.count, r: v) }
  init(y: Int) throws { c = y; v = []; w = Vw(p: v); try super.init(v.count + c) } }
