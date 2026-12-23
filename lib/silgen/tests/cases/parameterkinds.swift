// Default, variadic and autoclosure parameters, C functions, composition.
func a(_ x: [Int], _ f: ((Int) -> Int)? = nil, by k: Int = x0, _ r: Int..., last: Bool = false) -> Int { (f?(k) ?? 1) + r.count + (last ? x.count : 0) }
let x0 = 7
func b() -> Int { a([1]) + a([1], { $0 * 2 }) + a([], by: 3, 4, 5) + a([2], nil, by: 1, last: true) }
func c(file: StaticString = #fileID, line: UInt = #line, fn: String = #function) -> Int { file.utf8CodeUnitCount + Int(line) + fn.count }
func d() -> Int { c() + c(line: 3) }
struct Cb { typealias F = @convention(c) (Int32) -> Int32; let f: F; let g: @Sendable (Int) -> Int }
func e() -> Int { let c = Cb(f: { $0 + 1 }, g: { $0 * 3 }); return Int(c.f(2)) + c.g(4) }
func comp<A, B, C>(_ f: @escaping (A) -> B, _ g: @escaping (B) -> C) -> (A) -> C { { g(f($0)) } }
func f() -> Int { let h = comp({ (x: Int) in "\(x)" }, \.count); let k = comp(h, { [$0] }); return k(100)[0] }
func g(_ x: @autoclosure () throws -> Int, _ y: @autoclosure @escaping () -> Int) rethrows -> () -> Int { let v = try x(); return { v + y() } }
func h(_ n: Int) -> Int { g(n + 1, n * 2)() }
func i(_ a: inout [Int], _ b: inout Int) { func s(_ x: inout Int) { x += b; b = x }; for i in a.indices { s(&a[i]) }; withUnsafeMutablePointer(to: &b) { $0.pointee -= 1 }; j(&a, &b) }
func j(_ p: UnsafeMutablePointer<Int>, _ q: UnsafePointer<Int>) { p[0] = q.pointee }
func k() -> Int { { (x: Int, y: Int) -> Int in if x > y { return x }; return y }(1, 2) + { $0 }(3) }
@discardableResult func l(_ s: String) -> Int { s.count }
func m() { l("a"); _ = { l("b") }; let f = l; f("c"); let g: (String) -> Void = { l($0) }; g("d") }
