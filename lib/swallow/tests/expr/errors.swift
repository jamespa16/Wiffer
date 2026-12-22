// What is wrong with each line, as in sema/errors.swift: `// ! message | message`.
// swiftc -typecheck finds an error in the same lines, and in no other: `// SIL` marks
// what it only finds later, in SILGen's diagnostics (SH9).

struct V { let c = 1; var x = 0; mutating func up() { x += 1 }; func same() { x = 1 } }
class K { var n = 0; let m: Int; init(m: Int) { self.m = m }; func set() { m = 2 } }
class L: K { var extra = 0 }
enum E { case a, b(Int), c(name: String) }
enum F: Error { case bad, worse }
protocol Q { associatedtype A; func q(_: A) -> A }
struct NC: ~Copyable { var x = 0 }
func two(_ a: Int, b: String) {}
func change(_ a: inout Int) {}
func throwing() throws -> Int { 1 }
func typed() throws(F) -> Int { 1 }
func same<T>(_ a: T, _ b: T) -> T { a }
func hashed<T: Hashable>(_ a: T) {}

func e01() { let a: Int = "x"; _ = a }
func e02() { let a: String = 1; _ = a }
func e03() { _ = nope }
func e04(_ v: V) { _ = v.nope }
func e05() { two(1, "b") }
func e06() { two(1) }
func e07() { two(1, b: "b", 3) }
func e08() { two("a", b: "b") }
func e09() { let a = 1; a = 2 }
func e10() { let v = V(); v.x = 1 }
func e11() { let v = V(); v.up() }
func e12(_ a: Int) { change(&a) }
func e13() { var a = 1; change(a); a = 2 }
func e14() { throwing() }
func e15() { _ = try throwing() }
func e16() { do { _ = try throwing() } catch F.bad {} }
func e17(_ e: E) { switch e { case .a: break; case .b: break } }
func e18(_ e: E) -> Int { switch e { case .a: 1; case .b(let n): n } }
func e19(_ n: Int) { switch n { case 0: break } }
func e20(_ b: Bool, _ c: Bool) { switch (b, c) { case (true, _): break; case (false, true): break } }
func e21(_ e: E) { if case .nope = e {} }
func e22(_ e: E) { if case .b(let a, let b) = e { _ = (a, b) } }
func e23() -> Int { return "x" }
func e24() -> Int { return }
func e25() { return 1 }
func e26() -> Int { let a = 1; _ = a }  // SIL
func e27(_ a: Int?) -> Int { a }
func e28(_ a: Int?) -> Int { a + 1 }
func e29(_ a: Int?) { if a {} }
func e30(_ a: Int) { if a {} }
func e31(_ a: Int) { if let b = a { _ = b } }  // a warning
func e32() { _ = 1 + "a" }
func e33() { _ = same(1, "a") }
func e34(_ k: K) { hashed(k) }
func e35() { let a = []; _ = a }
func e36() { let a = nil; _ = a }
func e37() { let a = { $0 }; _ = a }
func e38(_ k: K) { let l: L = k; _ = l }
func e39(_ a: UInt8, _ b: Int) -> Int { a + b }
func e40() { let a: UInt8 = 256; _ = a }  // SIL
func e41() { for x in 5 { _ = x } }
func e42() { break }
func e43() { while true { continue nope } }
func e44() { throw 1 }
func e45() throws(F) { _ = try throwing() }
func e46() throws(F) { throw .nope }
func e47() { _ = [1, 2].map { $0.nope } }
func e48(_ q: some Q) { _ = q.q(1) }
func e49() { _ = K() }
func e50() { _ = E.b("x") }
func e51() { _ = V.x }
func e52() { _ = V(y: 1) }
func e53() { var a = 1; a += "b" }
func e54() { _ = 1 as String }
func e55() { let (a, b) = (1, 2, 3); _ = (a, b) }
func e56() { _ = ["a": 1, 2: 3] as [String: Int] }
func e57() { _ = "\(nope)" }
func e58() { guard true else { } }  // SIL
func e59(_ a: Int) { let a = 1; let a = 2; _ = a }
func e60() { _ = a; let a = 1; _ = a }
func e61() -> some Sequence { 5 }
func e62(_ a: [Int]) { a.append(1) }
func e63(_ a: [Int]) { a[0] = 1 }
func e64(_ s: String) { _ = s[0] }
func e65() { let f: (Int) -> Int = { a, b in a }; _ = f }
func e66() { let f: (Int, Int) -> Int = { a in 1 }; _ = f }
func e67() { _ = { () -> Int in "x" } }
func e68(_ f: () -> Void) -> () -> Void { f }
func e69(_ f: () -> Void) -> () -> Void { { f() } }  // SIL
func e70(_ a: Int) { a() }
func e71() { _ = self }
func e72() { super.nope() }
struct T73 { var x: Int { get { 1 } }; func f() { var me = self; me.x = 2 } }
struct T74 { init() { self.init(a: 1) }; init(a: Int) { nope = a } }
class T75: K { init() { super.init(n: 1) } }
struct T76 { static func s() { i() }; func i() {} }
struct T77 { func i() { s() }; static func s() {} }
var g78: Int = "x"
let g79 = nope
func e80(a: Int = "x") {}
func e81(_ a: Int) { switch a { case "x": break; default: break } }
func e82(_ a: Any) { switch a { case let s as String: _ = s } }
func e83() { let x = 1; x.nope() }
func e84() { _ = Array<Int>(1, 2, 3) }
func e85() { let a: [Int] = [1, "b"]; _ = a }
func e86() { _ = true ? 1 : "a" }
func e87() { let x = if true { 1 } else { "a" }; _ = x }
func e88() { let x = if true { 1 }; _ = x }
func e89() { _ = &g78 }
func e90() { defer { return } }
