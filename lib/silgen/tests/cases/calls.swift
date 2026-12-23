// main
class K { var n = 1; func m() -> Int { n } }
protocol P { func p() -> Int }
struct S: P { var a: Int; func p() -> Int { a } }
extension K: P { func p() -> Int { n } }
func neg() -> Int { -5 }
func big() -> UInt64 { 0xffff_ffff_ffff_ffff }
func flt() -> Double { 1.5 }
func interp(_ x: Int) -> String { "a\(x)b" }
func unwrap(_ x: Int?) -> Int { x! }
func chain(_ k: K?) -> Int? { k?.m() }
func chain2(_ k: K?) -> Int { k?.n ?? 3 }
func tern(_ b: Bool) -> Int { b ? 1 : 2 }
func ptr(_ a: [UInt8]) -> Int { a.withUnsafeBufferPointer { $0.count } }
func inoutp(_ a: inout Int) { withUnsafeMutablePointer(to: &a) { $0.pointee = 4 } }
func g<T: P>(_ t: T) -> Int { t.p() }
func ex(_ s: S) -> Int { g(s) }
func dict() -> [Int: Int] { [1: 2] }
func none() -> Int? { nil }
func some() -> Int? { 4 }
func tup() -> (Int, String) { (1, "x") }
func ifx(_ b: Bool) -> String { let s = if b { "a" } else { "b" }; return s }
struct M { var x = 1; var d: Int { didSet { x = oldValue } }
  mutating func f() { x += 1; d = 3 } }
func mk() -> M { M(x: 2, d: 3) }
struct G<T> { var t: T; init(_ t: T) { self.t = t }; func get() -> T { t }; mutating func set(_ u: T) { t = u } }
func useg(_ g: G<Int>) -> Int { var h = g; h.set(3); return h.get() }
func cap() -> () -> Int { var n = 0; let k = K(); return { n += k.n; return n } }
func esc(_ f: @escaping (Int) -> Int) -> [Int] { [1, 2].map(f) }
func tr() throws -> Int { throw E.a }
enum E: Error { case a, b(Int) }
func ft() -> Int { do { return try tr() } catch E.b(let n) { return n } catch { return 0 } }
func ot() -> Int? { try? tr() }
func fo() -> Int { try! tr() }
func q(_ a: [Int]) -> Bool { !a.isEmpty && a[0] == 1 }
struct Bad { let v: Int; init?(_ n: Int) { if n < 0 { return nil }; v = n } }
let ff: (Int) -> Int = { $0 + 1 }
print("x")
