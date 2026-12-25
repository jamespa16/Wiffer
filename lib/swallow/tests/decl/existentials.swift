protocol P1 { func eq(_ o: Self) -> Bool; func ar(_ o: [Self]); func re() -> Self; func ra() -> [Self]; func g(_ f: (Self) -> Void); func h(_ f: () -> Self); var me: Self { get }; associatedtype A; func a(_ x: A); func b() -> A; func c() -> [A]; func io(_ x: inout Self); static func s(); init(); func go() -> G<Self>; func ge<T>(_ t: T) -> Self; subscript(i: Self) -> Int { get }; subscript(j: Int) -> Self { get set }; var gg: G<A> { get } }
struct G<T> {}
func f3(_ p: any P1) { _ = p.eq(p) }  // ! value of type 'existentials.P1' has no member 'eq'
func f4(_ p: any P1) { p.ar([]) }  // ! value of type 'existentials.P1' has no member 'ar'
func f5(_ p: any P1) { _ = p.re() }
func f6(_ p: any P1) { _ = p.ra() }
func f7(_ p: any P1) { p.g { _ in } }
func f8(_ p: any P1) { p.h { p } }  // ! value of type 'existentials.P1' has no member 'h'
func f9(_ p: any P1) { _ = p.me }
func f10(_ p: any P1) { p.a(1) }  // ! value of type 'existentials.P1' has no member 'a'
func f11(_ p: any P1) { _ = p.b() }
func f12(_ p: any P1) { _ = p.c() }
func f13(_ p: any P1) { var q = p; p.io(&q) }  // ! value of type 'existentials.P1' has no member 'io'
func f14() { P1.s() }  // ! type 'existentials.P1' has no member 's'
func f15() { _ = P1() }  // ! no way to call this with arguments of type ()
func f16(_ p: any P1) { _ = p.go() }  // ! value of type 'existentials.P1' has no member 'go'
func f17(_ p: any P1) { _ = p.ge(1) }
func f18(_ p: any P1) { _ = p[p] }  // ! no subscript of 'existentials.P1' takes arguments of type (existentials.P1)
func f19(_ p: any P1) { _ = p[1] }
func f20(_ p: inout any P1) { p[1] = p }  // ! cannot assign value of type 'existentials.P1' to type 'existentials.P1'
func f21(_ p: any P1) { _ = p.gg }  // ! value of type 'existentials.P1' has no member 'gg'
func f22(_ t: any P1.Type) { t.s(); _ = t.init() }
func f23(_ t: (any P1).Type) { t.s() }  // ! type 'existentials.P1' has no member 's'
func f24(_ p: any P1) { let x = p.eq; _ = x }  // ! value of type 'existentials.P1' has no member 'eq'
func f25(_ p: any P1) { type(of: p).s() }
func f26() { let _: any P1<Int>? = nil }  // ! protocol type 'P1' specialized with too many type arguments (got 1, but expected 0)
func f27(_ p: P1) {}
func f28<T: P1>(_ p: T, _ q: any P1) { _ = p.eq(q) }  // ! no way to call this with arguments of type (existentials.P1)
func f29(_ p: any P1) { _ = f30(p) }
func f30<T: P1>(_ t: T) -> T { t }
func f31<T: P1>(_ t: T, _ u: T) {}
func f32(_ p: any P1) { f31(p, p) }  // ! no way to call this with arguments of type (existentials.P1, existentials.P1)
func f33<T: P1>(_ t: [T]) {}
func f34(_ p: [any P1]) { f33(p) }  // ! no way to call this with arguments of type ([existentials.P1])
