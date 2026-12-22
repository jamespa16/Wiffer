enum VE: Error { case a(String), b }
protocol VT: AnyObject { func go() throws(VE) -> Int }
struct Fe { var x = 1; var names: [String] = [] }
final class VI<T: VT> { let t: T; var img: Im<T>?; init(_ t: T) { self.t = t }; func n() -> Int { 1 } }
final class Im<T: VT> { let v: VI<T>; let k: Int; init(_ v: VI<T>, _ k: Int) { self.v = v; self.k = k } }
func vt<R>(_ f: () throws(VE) -> R) throws(VE) -> R { do throws(VE) { return try f() } catch { throw error } }
final class Ph<T: VT> {
    let i: VI<T>
    let h: Int
    let names: [String]
    let props: [Int]
    let fe: Fe
    init(i: VI<T>, h: Int) throws(VE) {
        self.i = i
        self.h = h
        let c = i.t
        let p = try vt { () throws(VE) in try c.go() }
        props = [p]
        names = ["a"]
        fe = Fe()
    }
    enum State: Hashable { case a, b, c }
    enum State2: Equatable { case a, b, c }
    var s = State.a
    func same(_ x: State) -> Bool { s == x }
    struct At { var im: Im<T>; var y = 0 }
    func br(_ a: At? = nil, _ c: [At] = []) -> Im<T>? { let q = c.first?.im ?? a?.im; return q }
    func br2(_ a: At? = nil, _ c: [Ph<T>] = []) -> Int { (c.first?.i.img ?? a?.im)?.k ?? 3 }
}
func w1(_ a: VI<X>?) -> Int { guard let a, let d = try? a.t.go(), d > 1 else { return 1 }; return d }
final class X: VT { var l: [String] = []; func go() throws(VE) -> Int { 1 }
  func run(_ q: @escaping (Int) -> Void) { q(1) }
  func fail(_ e: VE) {}
  func w() { run { _ in 
     do throws(VE) { _ = try self.go() } catch { self.fail(error); return }
     self.l = [] } }
}
enum V2: Error { case q }
func th2() throws(V2) -> Int { 1 }
func dd<R>(_ f: () -> R) -> R { f() }
func w2() { dd { do throws(V2) { _ = try th2() } catch { _ = error; let e: V2 = error; _ = e } }
  let r = dd { () -> Int in do throws(V2) { return try th2() } catch { return 2 } }; _ = r
  dd { do throws(V2) { do throws(V2) { _ = try th2() } catch { throw error } } catch { } } 
  dd { do throws { _ = try th2() } catch { _ = error } } }
func print1(_ s: String) {}
struct Au { var p: Int? }
func w3(_ d: Au?, _ o: Int?, _ s: K1) { guard let d else { return }; if let q = d.p, let r = o { _ = "\(q) \(r)" } ; if let z = s.n?.n, let k = z.n { _ = "\(k.v)" } ; if let z = s.n?.n, z.v == "" { let l = z.v; _ = "\(l)" } else { _ = 1 }; _ = "a" }
final class K1 { var n: K1?; var v = "" }
