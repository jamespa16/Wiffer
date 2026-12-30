class N { var up: N?; var n = 0
  var depth: Int { (up?.depth ?? 0) + 1 }
  var own: Int { get { n > 0 ? self.own : up!.own } set { if n > 1 { own = newValue } else { up!.own = newValue } } }
  subscript(i: Int) -> Int { get { i > 0 ? self[i - 1] : up![i] } set { up![i] = newValue; self[i - 1] = newValue } }
  var seen: Int = 0 { didSet { if let up { up.seen += 1; let x = up; x.seen = oldValue }; seen = 1 } }
  lazy var path: Int = (up?.path ?? 0) + n
  lazy var other: Int = { [unowned self] in up!.other + self.n }()
  func walk() -> Int { up?.walk() ?? 0 }
  class var kind: Int { let t: N.Type = N.self; return t.kind + Self.kind + kind }
  var made: () -> Int { { self.made() + self.up!.made() } }
  init() {} }
final class M: N { override var depth: Int { super.depth + (up?.depth ?? 0) + (up as! M).depth }; override var seen: Int { didSet { up?.seen = 1; seen = 2 } }
  final var z: Int { (up as! M).z } }
protocol P: AnyObject { var q: Int { get set }; var r: P2? { get } }; protocol P2 { var q: Int { get } }
extension P { var twice: Int { q + twice } }
struct Lk: ~Copyable { let p: UnsafeMutablePointer<Int>; var v: Tk; var c = "" }
struct Tk: ~Copyable { var x = 0; var s = "" }
func a(_ p: UnsafeMutablePointer<Lk>) -> Tk { let l = p.move(); let q = l.p; q.deallocate(); return l.v }
func b(_ p: UnsafeMutablePointer<Lk>) -> Tk { let l = p.move(); var h = l.p; h += 1; h = l.p; return l.v }
func c(_ p: UnsafeMutablePointer<Lk>, _ h: inout UnsafeMutablePointer<Int>, _ s: inout String) -> Tk { let l = p.move(); h = l.p; s = l.c; s = l.v.s; h.pointee = l.v.x; return l.v }
func d(_ p: UnsafeMutablePointer<Lk>) -> Tk { var l = p.move(); let q = l.p; q.pointee += l.v.x; l.v.x = 2; l.c = l.v.s; return l.v }
struct H: ~Copyable { var h: UnsafeMutablePointer<Int>; var s = ""; mutating func g(_ p: UnsafeMutablePointer<Lk>) { let l = p.move(); h = l.p; s = l.c }; func e(_ l: borrowing Lk) -> Int { let k = l.p; var s = l.c; s = l.v.s; return k.pointee + s.utf8.count } }
