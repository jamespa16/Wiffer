// Overrides that throw another type than the method, initialiser or accessor above, or nothing:
// thunks and entries of their own in the class tables. Also `init` over `init?`, and an `init?`
// that is inherited.
enum Bad: Error { case plain, text(String) }
final class Oops: Error { var n = 0 }
class A { func m() throws -> Int { 0 }; func n(_ i: Int) throws(Bad) -> Int { i }; func o() throws {}; init() throws {}; var p: Int { get throws { 0 } }; func q() throws(Oops) -> Int { 1 } }
class B: A { override func m() throws(Bad) -> Int { throw .plain }; override func n(_ i: Int) -> Int { i }; override func o() throws(Oops) { throw Oops() }; override init() throws(Bad) { do { try super.init() } catch { throw .plain } }; override var p: Int { get throws(Bad) { 1 } }; override func q() throws(Oops) -> Int { 2 } }
class C: B { override func m() -> Int { 3 }; override func o() {} }
class G<E: Error> { func m() throws(E) -> Int { 0 }; func a() throws -> Int { 0 } }
class H: G<Bad> { override func m() throws(Bad) -> Int { throw .plain }; override func a() throws(Bad) -> Int { 0 } }
class I<F: Error>: G<F> { override func m() throws(F) -> Int { 1 }; override func a() throws(F) -> Int { 0 } }
class J: G<any Error> { override func m() throws(Bad) -> Int { 1 } }
class K: G<Never> { override func m() -> Int { 1 } }
protocol P { func m() throws -> Int; func n() throws(Bad) -> Int }
struct S: P { func m() throws(Bad) -> Int { 0 }; func n() throws(Bad) -> Int { 0 } }
struct U: P { func m() throws(Oops) -> Int { 0 }; func n() -> Int { 0 } }
func use(_ a: A, _ g: H, _ i: I<Bad>, _ j: J) throws -> Int { try a.m() + a.n(1) + a.p + a.q() + g.m() + g.a() + i.m() + i.a() + j.m() }
class L { init() throws {}; init(a: Int) throws(Bad) {}; init?(b: Int) throws {}; var p: Int { get throws { 0 } }; var q: Int { get throws(Bad) { 0 } }; var r: Keep? { get throws { nil } }; subscript(_ i: Int) -> Int { get throws { i } }; func v(_ k: Keep) throws -> Keep? { k } }
class Keep {}; class Sub: Keep {}
class M: L { override init() { try! super.init() }; override init(a: Int) { try! super.init(a: a) }; override init(b: Int) throws(Bad) { do { try super.init() } catch { throw .plain } }; override var p: Int { 1 }; override var q: Int { 1 }; override var r: Sub? { get throws { nil } }; override subscript(_ i: Int) -> Int { get throws(Bad) { i } }; override func v(_ k: Keep) throws -> Sub? { nil } }
class N: L { override var r: Keep? { get throws(Bad) { nil } }; override subscript(_ i: Int) -> Int { i }; override func v(_ k: Keep) throws(Bad) -> Keep? { nil } }
func use2(_ b: B, _ m: M, _ n: N, _ k: Keep) throws { _ = try b.p; _ = try b.m(); _ = b.n(1); try b.o(); _ = m.p; _ = m.q; _ = try m.r; _ = try m[1]; _ = try m.v(k); _ = try n.r; _ = n[1]; _ = try n.v(k); _ = try n.p; _ = try n.q }
func make(_ l: L.Type) {}
class R { required init() throws {} }
class RS: R { required init() throws(Bad) { do { try super.init() } catch { throw .plain } } }
class RT: R { required init() { try! super.init() } }
func makeR(_ r: R.Type, _ s: RS.Type, _ t: RT.Type) throws { _ = try r.init(); _ = try s.init(); _ = t.init() }
