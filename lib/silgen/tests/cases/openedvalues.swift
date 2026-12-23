protocol P { var p: Int { get } }; struct S: P { var p = 1, s = "" }; final class C: P { var p: Int { 1 } }; class K { var s = S(); let l = S() }
func same<T>(_ x: T) -> T { x }; func pick<T>(_ a: T, _ b: T) -> T { a }; func take(_ x: any P) {}; func opt(_ x: (any P)?) {}; func call<A>(_ a: A, _ f: (A) -> Int) -> Int { f(a) }
func a(_ s: S) { var s = s; s.p = 2; take(s) }
func b(_ s: S) { var s = s; s.p = 2; _ = same(s as any P) }
func c(_ s: S, _ p: any P) { var s = s; s.p = 2; _ = pick(s, p) }
func d(_ s: S) -> Int { var s = s; s.p = 2; return call(s) { (x: any P) in x.p } }
func e(_ s: S) { var s = s; s.p = 2; let x: any P = s; take(x) }
func f(_ s: S) -> any P { var s = s; s.p = 2; return s }
func g(_ s: S) -> [any P] { var s = s; s.p = 2; return [s] }
func h(_ s: S) { var s = s; s.p = 2; opt(s) }
func i(_ s: S) -> Int { call(s) { (x: any P) in x.p } }
func j(_ s: S) -> Int { call(S()) { (x: any P) in x.p } }
func k(_ s: C) -> Int { var s = s; s = C(); return call(s) { (x: any P) in x.p } }
func l(_ k: K) -> Int { call(k.s) { (x: any P) in x.p } }
func m(_ k: K) -> Int { call(k.l) { (x: any P) in x.p } }
func n(_ s: S) -> Int { var s = s; s.p = 2; return call(s) { (x: (any P)?) in x!.p } }
func o(_ s: S) -> Int { var s = s; s.p = 2; return call(s) { (x: any P) -> Int in x.p } }
func q(_ s: S) -> Int { var s = s; s.p = 2; let f = { (x: any P) -> Int in x.p }; return call(s, f) }
