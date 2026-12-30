// main
// functions in properties of generic types, globals, nested private classes, defer
struct Rec { var at: Int; var href: String }
final class Page { var v: [Int: String] = [:]; func sync() {} }
var editing: Page? = Page(); var page: Page? = Page(); var field = Page(); var start = "a"; var sp: Page? = nil
func commit() {
  guard let n = editing, let p = page else { field.v = [:]; editing = nil; return }
  p.v[1] = start; p.sync(); editing = nil
  if let s = sp, field.v[0] != start { s.sync(); n.sync() }
}
enum Why { case heap, stop, steps, other }
final class Scr {
  var errors = 0; var cur = ""; var url = Rec(at: 1, href: "x"); func log(_ s: String) {}
  func report(_ w: Why) {
    errors += 1
    switch w {
    case .heap: log("js error " + (cur.isEmpty ? url.href : cur) + ":0: out of memory (heap limit)")
    case .stop: log("js stopped " + url.href)
    default: log("js error " + (cur.isEmpty ? url.href : cur) + ":0: terminated")
    }
  }
  var jobs: [Int: (transport: Int, done: (Int) -> Void)] = [:]
  func fetch(_ i: Int, _ done: @escaping (Int) -> Void) -> Int { let ti = i + 1; jobs[i] = (transport: ti, done: done); return ti }
  func scrollTo(x: Int, y: Int) {}
  func ens() { scrollTo(x: 1, y: 2) }
}
final class Host<T> { var len: ((T) -> Int)? = nil; var get: ((Page, T, Int) throws -> Int?)? = nil; var flag = false }
struct HostS<T> { var len: ((T) -> Int)? = nil; var get: ((Page, T, Int) throws -> Int?)? = nil }
func exo() -> HostS<Rec> { var e = HostS<Rec>(); e.len = { $0.at }; e.get = { (p: Page, r: Rec, i: Int) throws -> Int? in i }; e.len = nil; return e }
func exo2(_ h: Host<Page>) { h.len = { [unowned(unsafe) h] p in p.v.count } }
struct Oops: Error {}
func acc(_ set: ((Page, Rec, String) throws(Oops) -> Void)?, _ get: @escaping (Rec) -> String) -> Int {
  let g = { (p: Page, r: Rec) throws(Oops) -> String in get(r) }
  guard let st = set else { return take(g) }
  return take(g, { (p: Page, r: Rec, v: Int) throws(Oops) -> Void in try st(p, r, "a") })
}
func take(_ g: @escaping (Page, Rec) throws(Oops) -> String, _ s: ((Page, Rec, Int) throws(Oops) -> Void)? = nil) -> Int { 1 }
private final class Outer { fileprivate final class Job { var n = [1] }; private struct Z { var o = "" }; var j = Job() }
final class Tr { private final class Conn { var n = [1] }; fileprivate class C2 { var s = "" }; private var c: Conn? = Conn() }
public final class RT { public var loader: (() -> [UInt8]?)? = nil { didSet { n = 1 } }; public var k = 1 { didSet { n = 2 } }; var n = 0; public init() {} }
struct Fr { var code: Int; var pc: Int }
func ex(_ f: inout [Fr]) -> Int { let n = f.count; let c = f[n - 1].code; f[n - 1].pc = 2; let z = f[f.count - 1].pc; return c + z }
func dfr(_ x: Page?, _ y: Page) { var l: Page? = nil; defer { if let m = l { y.v = m.v } }; if let x { l = x } }
func dfr2(_ r: Scr?) { defer { r?.ens() }; print("a") }
func lt<T: FixedWidthInteger>(_ a: T, _ b: T) -> Int { let s = a.addingReportingOverflow(b), d = a.subtractingReportingOverflow(b), p = a.multipliedReportingOverflow(by: b); return Int(truncatingIfNeeded: s.partialValue) + (d.overflow ? 1 : 0) + Int(truncatingIfNeeded: p.0) }
let handlers: (@convention(c) (Int32) -> Int32, @convention(c) (Int32) -> Int32) = ({ $0 &+ 1 }, { $0 &* 3 })
struct NC: ~Copyable { var fd: Int32; deinit { } }
func mk() -> Int32 { let n = NC(fd: 3); return n.fd }
struct Tf: Error { var c: Int }
func thr(_ f: (Int) throws(Tf) -> UInt64, _ n: Int) -> UInt64 { do { return try f(n) } catch { return UInt64(error.c) } }
func callthr() -> UInt64 { let k = 3; let g = { (i: Int) throws(Tf) -> UInt64 in if i > k { throw Tf(c: i) }; return 1 }; return thr(g, 4) + thr({ i throws(Tf) in 2 }, 1) }
func pr(_ l: [(Int, String, Page)]) -> Int { var t = 0; for (i, _, p) in l where p.v.isEmpty { t += i }; let q = l; for x in q { let (_, s, _) = x; t += s.count }; return t }
