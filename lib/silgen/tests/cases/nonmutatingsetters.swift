struct B<T> { var v: T; var c: T { get { v } nonmutating set {} }; var s: String { get { "" } nonmutating set {} }; func m(_ x: T) {} }
struct V { var s: String = "", o: String?, t: (String, String?) }
func a(_ x: inout B<String>, _ y: String) { x.c = y; x.s = y; x.m(y); x.c = x.v; x.s = x.v; x.m(x.v) }
func a2(_ x: inout B<(Int) -> Int>, _ y: @escaping (Int) -> Int) { x.c = y; x.m(y) }
func a3(_ x: B<(Int) -> Int>, _ y: @escaping (Int) -> Int) { x.c = y; x.c = x.v; x.m(x.v) }
func a4(_ x: inout B<[Int]>, _ y: [Int]) { x.c = y; x.c = x.v; x.m(x.v) }
func a5(_ x: B<Int>, _ y: inout B<String>, _ z: B<String>) { x.c = 1; x.c += 1; y.s += "a"; z.s += "b"; z.c.append("c"); swap(&z.c, &y.c); B(v: "a").c = "b"; B(v: "a").s += "b" }
func c(_ x: String?, _ y: String?) -> String { let t = (x, y); let u = ("a", y); return t.0 ?? t.1 ?? u.1 ?? u.0 }
func d(_ x: ((Int) -> Int)?, _ y: @escaping (Int) -> Int) -> (Int) -> Int { let t = (y, x); let u = (x, 1, y, "a"); return t.1 ?? u.0 ?? { true ? t.0 : u.2 }() }
func e(_ x: B<(((Int) -> Int)?, Int)>, _ y: B<(Int, (() -> String)?)>) -> Int { (x.v.0?(1) ?? 0) + (y.v.1?().utf8.count ?? 0) + (x.v.0.map { $0(1) } ?? 0) + (x.v.0 == nil ? 1 : 2) }
