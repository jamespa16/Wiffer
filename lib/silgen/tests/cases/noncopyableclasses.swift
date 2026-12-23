// Noncopyable properties of classes are read through `read`, which can be overridden.
struct NP: ~Copyable { var x = 0 }
class CO { var g: NP { NP() }; var gs: NP { get { NP() } set { } }; let l = NP(); var r: NP { _read { yield l } }; final var fg: NP { NP() }; init() {}; subscript(i: Int) -> NP { NP() } }
class CD: CO { override var g: NP { NP() }; override subscript(i: Int) -> NP { NP() } }
struct SO { var g: NP { NP() }; var gs: NP { get { NP() } set { } } }
func a(_ c: CO) -> Int { c.g.x + c.gs.x + c.l.x + c.r.x + c.fg.x + c[1].x }
func b(_ c: CD, _ s: SO) -> Int { c.g.x + c.gs.x + c[1].x + s.g.x + s.gs.x }
func c(_ c: CO) { c.gs.x = 1; c.gs = NP() }
