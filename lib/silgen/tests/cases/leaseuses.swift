// Objects, observers and optionals reached through a noncopyable value.
final class Buf { var b: [UInt8] = []; var n = 0 }; struct Pt { var x = 0, y = 0 }
struct Le: ~Copyable { let o: Buf; var v: Buf { o }; var w: Buf { _read { yield o } }; var p = Pt(); var q: Pt { get { p } set { p = newValue } }; subscript(i: Int) -> Buf { o }; var opt: Buf? { o } }
struct Out: ~Copyable { var i: Le; var j: Buf { i.v }; mutating func f() { i.v.n = 1; i.w.n += 1; i.q.x = 2; i.q.y += 1; i[0].b.append(1); i.opt?.n = 3; i.opt!.n += 4; j.n = i.v.n; (i.v.n, i.q.x) = (i.q.x, i.v.n); swap(&i.p.x, &i.p.y) } }
func a(_ l: borrowing Le) -> Int { l.v.n += 1; l.w.n = 2; l[1].n -= 1; l.opt?.b = [1]; let k = \Buf.n; l.v[keyPath: k] = 4; return l.v[keyPath: k] + (l.opt?.b.count ?? 0) }
func b(_ l: consuming Le) -> Buf { l.v.n = 1; let r = l.v; r.b = l.v.b; return r }
func c(_ l: inout Le) { l.v.n = 1; l.q = Pt(x: 1); l.q.x = l.v.n; withUnsafeMutablePointer(to: &l.v.n) { $0.pointee = 2 } }
class K { var l = Le(o: Buf()); func f() { l.v.n = 3; l.q.x += l.v.n; l[2].n = 1 } }
nonisolated(unsafe) var g = Le(o: Buf()); func d() -> Int { g.v.n = 1; g.q.x = 4; return g.w.n + g.v.b.count }
