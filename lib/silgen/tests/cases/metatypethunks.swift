protocol K { static var c: Int { get } }
protocol N { static var n: Int { get } }
protocol C: AnyObject { static var n: Int { get } }
struct G<T>: K { static var c: Int { 1 } }
class B {}
func g<T, U>(_ x: T, _ f: (T) -> U) -> U { f(x) }
func a1(_ t: any K.Type) -> Int { t.c }
func a2(_ t: any (K & N).Type) -> Int { t.n }
func a3(_ t: any C.Type) -> any C.Type { t }
func a4(_ t: any Any.Type) -> Int { 1 }
func a5(_ t: any (C & K).Type) -> Int { t.c }
func a6(_ t: AnyObject.Type) -> Int { 1 }
func a7(_ t: any (B & K).Type) -> Int { t.c }
func a8(_ t: (any K).Type) -> Int { 1 }
func b1(_ t: any K) -> Int { 1 }
func u(_ k: any K.Type, _ kn: any (K & N).Type, _ c: any C.Type, _ a: any Any.Type, _ ck: any (C & K).Type, _ o: AnyObject.Type, _ bk: any (B & K).Type, _ m: (any K).Type, _ v: any K) {
  _ = g(k, a1); _ = g(kn, a2); _ = g(c, a3); _ = g(a, a4); _ = g(ck, a5); _ = g(o, a6); _ = g(bk, a7); _ = g(m, a8); _ = g(v, b1)
}
struct S: K, N { static var c: Int { 2 }; static var n: Int { 3 } }
final class F: B, C, K { static var c: Int { 4 }; static var n: Int { 5 } }
func e1() -> any K.Type { S.self }
func e2() -> any (K & N).Type { S.self }
func e3<T: K>(_ t: T.Type) -> any K.Type { t }
func e4(_ t: any (K & N).Type) -> any N.Type { t }
func e5(_ x: any K) -> any K.Type { type(of: x) }
func e6() -> any (B & K).Type { F.self }
func e7() -> (any (C & K).Type, any Any.Type, AnyObject.Type) { (F.self, S.self, F.self) }
func e9(_ q: Bool) -> [any N.Type] { q ? [S.self] : [] }
