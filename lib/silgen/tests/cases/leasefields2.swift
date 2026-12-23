// Fields of an object that a noncopyable value gives.
final class Buf { var b: [UInt8] = []; var n = 0 }; struct Pt { var x = 0, y = 0 }
struct Le: ~Copyable { let o: Buf; var v: Buf { o }; var p = Pt(); var q: Pt { get { p } set { p = newValue } }; subscript(i: Int) -> Buf { o } }
struct Out: ~Copyable { var i: Le; var j: Buf { i.v }; mutating func f() { i.v.n = 1; i.q.x = 2; i.q.y += 1; i[0].b.append(1); j.n = i.v.n; (i.v.n, i.q.x) = (i.q.x, i.v.n) } }
func a(_ l: borrowing Le) -> Int { l.v.b = []; l.v.b.append(1); l.v.b[0] = 9; l.v.b[0] += 9; l.v.n += 1; l[1].n -= 1; l.o.b = []; return l.v.n }
func c(_ l: inout Le) { l.v.n = 1; l.q = Pt(x: 1); l.q.x = l.v.n; withUnsafeMutablePointer(to: &l.v.n) { $0.pointee = 2 } }
func d(_ l: borrowing Le, _ f: (inout Int) -> Void) { f(&l.v.n); swap(&l.v.n, &l.o.n) }
