// closures in literals, payloads and optionals; parts of a `let` that got its value late
final class El { var a = ""; func set(_ s: String) { a = s }; let v: Int = 3; let q: (Int, String) = (1, "a"); var c: Int { 4 } }
struct Vb { var size: Int; var name: String; var k: El; var z: Int { size } }
enum Fn { case f((String) -> Void), g((Int, String) -> Int), n((String) -> Void, Int) }
struct H<T> { var f: (T) -> Void; init(_ f: @escaping (T) -> Void) { self.f = f } }
func pay(_ e: El) -> [Fn] { [.f { [weak e] x in e?.set(x) }, .g { [unowned(unsafe) e] i, s in e.v + i }, .n({ [weak e] x in e?.set(x) }, 1)] }
func opt(_ e: El) -> ((String) -> Void)? { let o: ((String) -> Void)? = { [weak e] x in e?.set(x) }; return o }
func arr(_ e: El) -> [(String) -> Void] { [{ [weak e] x in e?.set(x) }, { [unowned(unsafe) e] x in e.set(x) }] }
func dic(_ e: El) -> [String: (String) -> Void] { ["a": { [weak e] x in e?.set(x) }, "b": { [unowned(unsafe) e] x in e.set(x) }] }
func gen(_ e: El) -> H<String> { H { [weak e] x in e?.set(x) } }
func oar(_ e: El) -> [((String) -> Void)?] { [{ [weak e] x in e?.set(x) }, nil] }
func late1(_ b: Bool, _ e: El) -> Int { let v: Vb; if b { v = Vb(size: 1, name: "a", k: e) } else { v = Vb(size: 2, name: "b", k: e) }; return v.size + v.name.count + v.k.v + v.z + v.k.c }
func late2(_ b: Bool) -> Int { let v: El; if b { v = El() } else { v = El() }; v.set("a"); v.a = "c"; return v.v + v.a.count + v.c + v.q.0 + v.q.1.count }
func late3(_ b: Bool, _ e: El) -> Int { let v: (Int, Vb); if b { v = (1, Vb(size: 1, name: "a", k: e)) } else { v = (2, Vb(size: 2, name: "", k: e)) }; return v.0 + v.1.size + v.1.name.count + v.1.k.v }
func late4(_ b: Bool, _ e: El) -> String { let v: Vb; if b { v = Vb(size: 1, name: "a", k: e) } else { v = Vb(size: 2, name: "b", k: e) }; let c = { v.name + v.k.a }; return c() + v.name }
func late5(_ b: Bool) -> Int { let v: [Int]; if b { v = [1] } else { v = [2] }; var n = 0; for x in v { n += x }; return v[0] + v.count + n }
func late6<T: Equatable>(_ b: Bool, _ x: T, _ y: H<T>) -> Bool { let v: T, w: H<T>; if b { v = x; w = y } else { v = x; w = y }; w.f(v); return v == x }
