class CO { var n = 1 }; class DO: CO {}
protocol PB { associatedtype B: AnyObject; func g() -> B }
struct SB: PB { func g() -> some CO { return CO() } }
protocol PC { associatedtype B: CO; func g() -> B }
struct SC: PC { func g() -> some CO { return DO() } }
struct SD: PC { func g() -> some DO { return DO() } }
protocol PE { associatedtype B: CO; associatedtype D: PC; func g() -> D; func h() -> B }
func mk<T: AnyObject>(_ t: T) -> Int { 1 }; func mc<T: CO>(_ t: T) -> Int { t.n }
struct GO<T: AnyObject> { let t: T }; struct GC<T: CO> { let t: T }
func a1() -> Int { mk(SB().g()) + mc(SC().g()) + mc(SD().g()) + SD().g().n }
func a2() -> Int { let x = GO(t: SB().g()), y = GC(t: SC().g()); return x.t.n + y.t.n }
func a3() -> GC<SC.B> { GC(t: SC().g()) }
func a4() -> GO<SB.B> { GO(t: SB().g()) }
func a5(_ x: SB.B) -> CO { unowned let y = x; return y }
struct K5 { weak var a: SB.B? }
func som() -> some PC { SC() }
func a6() -> Int { mk(som().g()) + mc(som().g()) }
let gg = GO(t: som().g())  // ! property definition has inferred type 'opaqueclasses.GO<<<opaque return type of opaqueclasses.som>>.0.B>', involving the 'some' return type of another declaration
print(a1(), a2(), a3().t.n, a4().t.n, a5(SB().g()).n, a6(), gg.t.n)  // ! no way to call this with arguments of type (Swift.Int, Swift.Int, Swift.Int, Swift.Int, Swift.Int, Swift.Int, Swift.Int)
