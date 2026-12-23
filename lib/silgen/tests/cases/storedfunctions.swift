typealias F = (Int) -> Int
enum R<T> { case ok(T), two(T, String), no; func map<U>(_ f: (T) -> U) -> R<U> { switch self { case .ok(let x): .ok(f(x)); case .two(let x, let s): .two(f(x), s); case .no: .no } }; var get: T? { if case .ok(let x) = self { return x }; return nil } }
struct B<T> { var v: T; var list: [T] = []; var d: [String: T] = [:]; var t: (T, Int); var r: R<T> = .no; init(_ v: T) { self.v = v; t = (v, 1) }; subscript(i: Int) -> T { get { list[i] } set { list[i] = newValue } }; var c: T { get { v } nonmutating set {} } }
final class K<T> { var v: T; var o: T? = nil; let l: T; init(_ v: T) { self.v = v; l = v }; func f(_ x: T, _ g: (T) -> T) -> T { g(x) }; var c: T { get { v } set { v = newValue } } }
class P1 { func m(_ f: F) -> F? { nil }; var p: F? { nil } }; class P2<T>: P1 { var x: T; init(_ x: T) { self.x = x }; func g(_ y: T) -> T { y } }; final class P3: P2<F> { override func g(_ y: @escaping F) -> F { { y($0) + super.g(y)(1) } }; override func m(_ f: F) -> F? { x } }
func id<T>(_ x: T) -> T { x }
func a(_ r: R<F>) -> Int { switch r { case .ok(let f): return f(1); case .two(let f, "x"): return f(2); case let .two(f, s): return f(s.utf8.count); case .no: return 0 } }
func b(_ f: @escaping F) -> R<F> { let r = R.ok(f); if case .ok(let g) = r { return .two(g, "") }; return r.map { h in { h(h($0)) } } }
func c(_ x: inout B<F>, _ f: @escaping F) -> Int { x.v = f; x.list.append(f); x.list += [f, { $0 }]; x[0] = x[1]; x.d["a"] = f; x.d["b", default: f] = x.v; x.t = (f, 2); x.t.0 = x.v; x.r = .ok(x.v); x.c = x.t.0; return x.v(1) + x[0](2) + (x.d["a"]?(3) ?? 0) + x.t.0(4) + (x.r.get?(5) ?? 0) + x.c(6) }
func d(_ k: K<F>, _ f: @escaping F) -> F { k.v = f; k.o = k.v; k.c = k.l; k.o = nil; let g = k.f(k.v) { h in { h($0) + 1 } }; k.v = id(k.o ?? g); return k.o.map { $0 } ?? k.l }
func e(_ x: B<(F, Int)>, _ y: B<F?>) -> Int { let (f, s) = x.v; let (g, _) = x.t; let h = y.v; return f(1) + s + g.0(2) + (h?(3) ?? 0) + (y.t.0?(4) ?? 0) + (y.list.first??(5) ?? 0) }
func g(_ x: B<() -> Void>, _ y: B<() -> String>, _ z: B<(inout Int) -> Bool>, _ w: B<(String, Int) throws -> [Int]>) throws -> Int { x.v(); var n = y.v().utf8.count; while z.v(&n) {}; let q = z.v; _ = q(&n); return try w.v("a", 1).count + (try? w.t.0("b", 2))!.count }
func h(_ x: P3, _ y: P2<F>) -> Int { x.g { $0 }(1) + y.g(x.x)(2) + (y.m { $0 + 1 }?(3) ?? 0) }
func j<T>(_ x: T, _ y: B<(T) -> T>, _ z: @escaping (T) -> T) -> B<(T) -> T> { var y = y; y.v = z; y.list = [z, y.v, { $0 }]; _ = y.v(x); return y[0](x) as Any is Int ? y : B(z) }
func k(_ x: [String: F], _ y: [F]) -> [F] { var o = Array(x.values) + y.reversed(); o.sort { $0(1) < $1(1) }; if let i = o.firstIndex(where: { $0(0) == 0 }) { o.remove(at: i) }; o.swapAt(0, 1); let z = zip(o, y).map { f, g in { g(f($0)) } }; return z + [o.reduce({ $0 }) { f, g in { g(f($0)) } }] }
func m(_ f: @escaping (F) -> F, _ g: B<(F) -> F>) -> Int { let c = f { $0 + 1 }; return c(1) + g.v { $0 }(2) + g.v(c)(3) }
