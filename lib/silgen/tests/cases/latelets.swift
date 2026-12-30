// `let` that gets its value late, tuples as arguments, observers, a local function in an init
final class W {
  var b: [Int] = []; var gap: [Int] = []; var st: [Int] = []
  func newline() { if gap.isEmpty { return }; b.append(1) }
  func arr(_ v: Int) throws { st.append(1); defer { st.removeLast() }; var i = 0; while i < v { if i > 0 { b.append(2) }; newline(); i += 1 }; if v > 0 { newline() } }
}
struct Pers { var i: Int }
final class Obj { var n = 0; var q: String = "" }
final class Loop {
  var tasks: [() -> Void] = []
  func ret(_ i: Int) -> Pers { Pers(i: i) }
  func queue(_ f: Int, args: [Int] = []) { let pf = ret(f); var pa: [Pers] = []; for a in args { pa.append(ret(a)) }; tasks.append { [self] in _ = self.ret(pf.i); for p in pa { _ = self.ret(p.i) } } }
  func run(sleep: (Int) -> Void, stop: () -> Bool = { false }) { while !stop() { sleep(1) } }
}
func pats(_ s: String) -> (start: String, end: String, two: String) { (s, s, s) }
func use(_ n: [Int], _ p: (start: String, end: String, two: String), lang: String) -> Int { n.count }
func parts(_ s: String, _ n: [Int]) throws -> Int { let p = pats(s); let lang = s; return use(n.map { $0 + 1 }, p, lang: lang) }
func upd(_ n: Int, atomic: Bool, _ f: (UInt64) -> UInt64?) -> UInt64 { f(1) ?? 0 }
public func inst(_ n: Int, now: @escaping () -> Double = { 0 }) -> Double { now() }
struct Oops: Error {}
func comp(_ n: Int) throws(Oops) -> (Obj, Obj, [Int], Int) { (Obj(), Obj(), [n], n) }
func reg(_ n: Int) throws(Oops) -> Int {
  let c: (Obj, Obj, [Int], Int)
  do throws(Oops) { c = try comp(n) } catch { throw error }
  let r = Obj(); r.n = c.0.n; r.q = c.1.q; let k = c.3; return k + c.2.count
}
final class Run {
  public var loader: (() -> [UInt8]?)? = nil { didSet { n = 1 } }
  var n = 0
}
struct Loc {
  var data: Obj?; var loc = "en"; var dec: [UInt16] = [1]; var dig: [[UInt16]]? = nil
  init(_ d: Obj?, _ l: String) {
    data = d; loc = l; guard data != nil else { return }
    func sym(_ k: String) -> [UInt16]? { value("s", k).map { Array($0.utf16) } }
    if let x = sym("d") { dec = x }
  }
  func value(_ a: String, _ b: String) -> String? { data?.q }
}
enum Res { case bind(Int, Int), no }
struct Ex { var name: String; var slot: Int }
func exp(_ l: [Ex], _ v: inout [(Int, String)], _ m: Int, _ n: String) -> Res { for (a, b) in v where a == m && b == n { return .no }; v.append((m, n)); for (_, b) in v { if b == n { return .bind(m, 1) } }; return .no }
func star(_ l: [(Int, String)]) -> Res { if case let (_, i) = l[0], i == "x" { return .no }; let (_, z) = l[0]; return z == "" ? .no : .bind(1, 2) }
