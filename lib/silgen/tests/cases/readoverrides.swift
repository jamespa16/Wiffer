// Noncopyable properties that a subclass overrides, used through the class above.
struct NP: ~Copyable { var x = 0; borrowing func re() -> Int { x }; mutating func up() { x += 1 } }
class Top { var nc: NP = NP(); var g: NP { NP(x: 1) }; init() {}; subscript(i: Int) -> NP { get { NP(x: i) } set { } } }
class Mid: Top { override var nc: NP { get { NP(x: 5) } set { } } }
class Low: Mid { override var g: NP { NP(x: 2) }; override subscript(i: Int) -> NP { get { NP(x: 7) } set { } } }
class End: Low { override var nc: NP { get { NP(x: 6) } set { } } }
class Side: Top { }
class Far: Side { override var nc: NP { get { NP(x: 8) } set { } } }
func read(_ c: Top) -> Int { c.nc.x + c.nc.re() + c.g.x + c[1].x }
func modify(_ c: Top) { c.nc.x += 1; c.nc.up(); c[2].x = 3 }
func set(_ c: Top) { c.nc = NP(x: 3); c[4] = NP() }
func all(_ m: Mid, _ l: Low, _ e: End, _ f: Far) -> Int { modify(m); set(l); m.nc = NP(); e.nc.x = 1; f.nc.up(); return read(m) + read(l) + read(e) + read(f) + m.nc.x + l.nc.x + e.nc.re() + l.g.x + e[1].x }
