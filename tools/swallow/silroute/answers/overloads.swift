// A method that overrides one of several with its name. The sil_vtable has it as the one that it
// overrides, `class_method` names the override, and only its type says which that is. (Labels: ../../compile/cases/labels.swift.)
struct Tok { var a: Int }
struct Nod { var b: Int }
class Visitor {
  let m: Int
  init(m: Int = 3) { self.m = m }
  func visit(_ x: Nod) -> Int { x.b }
  func visit(_ x: Tok) -> Tok { x }
  func visit(_ x: [Int]) -> Int { x.count }
  func made(_ x: Tok) -> Visitor { Visitor(m: x.a) }
  func made(_ x: Nod) -> Visitor { Visitor(m: -x.b) }
  func visitPre(_ x: Nod) -> Int { 0 }
}
class Format: Visitor {
  var w = 4
  func needs(_ x: Tok?) -> Bool { x != nil }
  override func visit(_ x: Tok) -> Tok { needs(x) ? Tok(a: x.a + w + m) : x }
  // Another result: the caller gets a Format, from the entry that has a Visitor.
  override func made(_ x: Nod) -> Format { let f = Format(m: x.b * 2); f.w = 50; return f }
}
class Flat: Format { override func needs(_ x: Tok?) -> Bool { false } }
class Again: Format {
  override func visit(_ x: Tok) -> Tok { Tok(a: super.visit(x).a * 1000) }
  override func visit(_ x: [Int]) -> Int { x.reduce(w, +) }
}
class Of<T>: Visitor {
  var kept: [T] = []
  func visit(_ x: T, _ y: T) -> Int { kept += [x, y]; return kept.count }
  override func visit(_ x: [Int]) -> Int { x.count * 10 + kept.count }
}
// (Overrides of what has T in its type: ../../compile/cases/genericoverrides.swift.)
final class Ints: Of<Int8> { override func visit(_ x: [Int]) -> Int { super.visit(x) * 2 + x[0] } }

@inline(never) func make(_ n: Int) -> Format { n == 0 ? Flat(m: 1) : n == 1 ? Again(m: 2) : Format(m: 5) }
@inline(never) func tokens(_ f: Format, _ t: [Tok]) -> [Int] { t.map({ f.visit($0).a }) }
@inline(never) func again(_ n: Int) -> Again { let a = Again(m: n); a.w = n; return a }
@inline(never) func of(_ n: Int8) -> Of<Int8> { n > 3 ? Ints() : Of<Int8>() }
for n in 0 ..< 3 {
  let f = make(n), t = tokens(f, [Tok(a: 1), Tok(a: 20)])
  print("\(n): \(t[0]) \(t[1]) \(f.visit(Nod(b: 9))) \(f.visit([4, 5])) \(f.made(Nod(b: 6)).w) \(f.made(Tok(a: 8)).m) \(make(n + 1).made(Nod(b: 3)).needs(nil))")
}
print("\(again(6).visit(Tok(a: 1)).a) \(again(7).visit([1, 2]))")
for n: Int8 in [1, 5] { let o = of(n); print("\(o.visit(n, 2)) \(o.visit([1, 2, 3])) \(o.kept[0]) \(o.visit(Tok(a: 3)).a)") }
