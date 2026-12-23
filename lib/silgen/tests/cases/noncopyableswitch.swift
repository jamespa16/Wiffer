public struct File: ~Copyable { var n = 1; deinit {} }
public enum Src: ~Copyable { case file(File), number(Int), both(File, Int), none }
public enum Gen<T: ~Copyable>: ~Copyable { case one(T), two(T, Int), empty }
extension Gen: Copyable where T: Copyable {}
struct Holder: ~Copyable { var s: Src; var g: Src { _read { yield s } }; var made: Src { .number(2) } }
final class Box { var s: Src = .none; let t: Src = .none }
func peek(_ x: borrowing File) -> Int { x.n }
func eat(_ x: consuming File) {}
func b1(_ x: borrowing Src) -> Int {
  switch x {
  case .file(let f): return peek(f)
  case .number(let n): return n
  case .both(let f, let n): return peek(f) + n
  case .none: return 0
  }
}
func b2(_ x: borrowing Src) -> Int {
  var r = 0
  switch x {
  case .file(let f) where f.n > 3: r = f.n
  case .number(let n) where n > 2: r = n
  case .both(let f, 7): r = f.n
  default: r = 5
  }
  return r
}
func c1(_ x: consuming Src) -> File? {
  switch consume x {
  case .file(let f): return f
  case .number: return nil
  case .both(let f, let n): if n > 2 { return f }; return nil
  case .none: return nil
  }
}
func c2(_ x: consuming Src) -> Int {
  var r = 1
  switch consume x {
  case .file(let f) where f.n > 3: eat(f); r = 2
  case .number(let n) where n > 2: r = n
  case .both(var f, let n): f.n = n; r = f.n
  default: r = 5
  }
  return r
}
func g1<T: ~Copyable>(_ x: borrowing Gen<T>, _ f: (borrowing T) -> Int) -> Int {
  switch x {
  case .one(let t): return f(t)
  case .two(let t, let n): return f(t) + n
  case .empty: return 0
  }
}
func g2<T: ~Copyable>(_ x: consuming Gen<T>) -> T? {
  switch consume x {
  case .one(let t): return t
  case .two(let t, let n) where n > 1: return t
  case .two: return nil
  case .empty: return nil
  }
}
func made() -> Src { .none }
func f1() -> Int { switch made() { case .number(let n): return n; default: return 0 } }
func f2(_ h: borrowing Holder) -> Int { switch h.s { case .number(let n): return n; case .file(let f): return f.n; default: return 0 } }
func f3(_ h: borrowing Holder) -> Int { switch h.g { case .number(let n): return n; default: return 0 } }
func f4(_ h: borrowing Holder) -> Int { switch h.made { case .number(let n): return n; default: return 0 } }
func f5(_ b: Box) -> Int { switch b.s { case .file(let f): return f.n; default: return 0 } }
func f6(_ b: Box) -> Int { switch b.t { case .file(let f): return f.n; default: return 0 } }
func f7() -> Int {
  var s = Src.none
  s = .number(4)
  switch s { case .file(let f): return f.n; case .number(let n): return n; default: break }
  return 7
}
func o1(_ x: consuming File?) -> Int { switch consume x { case let f?: return f.n; case nil: return 0 } }
func o2(_ x: borrowing File?) -> Int { switch x { case let f?: return f.n; case nil: return 0 } }
func o3(_ x: borrowing File?) -> Bool { x == nil }
func n1(_ b: Bool) -> File? { if b { return nil }; return File() }
func n2(_ b: Bool) { var f: File? = nil; if b { f = File() }; f = nil; _ = consume f }
func o5<T: ~Copyable>(_ a: consuming T?, _ b: () -> T) -> T { switch consume a { case .some(let v): return v; case .none: return b() } }
func o6<T: ~Copyable>(_ a: borrowing T?) -> Bool { switch a { case .some: return true; case .none: return false } }
public func swp<T: ~Copyable>(_ a: inout T, _ b: inout T) { let temp = consume a; a = consume b; b = consume temp }
func ex<T: ~Copyable>(_ item: inout T, _ new: consuming T) -> T { let old = consume item; item = consume new; return old }
func keep<T: ~Copyable>(_ a: consuming T, _ f: (borrowing T) -> Int) -> T { let t = a; _ = f(t); let u = consume t; _ = f(u); return u }
struct Fi: ~Copyable { var n = 1; deinit {} }
func lo(_ b: Bool) -> Fi { let a = Fi(); let c = consume a; if b { let d = consume c; return d }; return c }
func lp(_ a: consuming Fi) -> Int { let c = consume a; return c.n }
func lq(_ a: borrowing Fi) -> Int { let k = a.n; return k }
