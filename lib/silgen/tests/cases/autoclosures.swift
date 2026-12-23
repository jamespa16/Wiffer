// Autoclosures as parameters of methods in tables.
class C { func f(_ x: @autoclosure () -> Int, _ y: @escaping () -> Int, _ z: () -> Int, _ w: inout Int, _ v: Int...) {}; func g(_ x: @autoclosure @escaping () -> Int) -> Int { x() } }
protocol P { func f(_ x: @autoclosure () -> Int); subscript(a: @autoclosure () -> Int) -> Int { get } }
struct S: P { func f(_ x: @autoclosure () -> Int) {}; subscript(a: @autoclosure () -> Int) -> Int { a() } }
func t<T: P>(_ p: T, _ c: C) -> Int { p.f(1); var n = 1; c.f(1, { 1 }, { 2 }, &n, 1, 2); return p[2] + c.g(3) }
