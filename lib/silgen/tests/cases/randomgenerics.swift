enum F: Error { case x }
struct S { var s = "", n = 1 }
class C { var s = "", n = 1 }
protocol P { var n: Int { get } }
extension S: P {}
extension C: P {}
struct G<T> { var v: T; init(_ v: T) { self.v = v } }
final class R<T> { var v: T; let w: T; init(_ v: T) { self.v = v; w = v } }
class Q<T> { var v: T; init(_ v: T) { self.v = v }; func m(_ x: T) -> T { x }; var c: T { get { v } set { v = newValue } }; subscript(i: Int) -> T { get { v } set { v = newValue } } }
enum E<T> { case a(T), b(T, Int), c; var some: T? { switch self { case .a(let x), .b(let x, _): x; case .c: nil } } }
struct N: ~Copyable { var c = C(), n = 1; deinit { } }
struct M: ~Copyable { var s = "" }
enum B<T: ~Copyable>: ~Copyable { case some(T), none }
struct A<T: ~Copyable>: ~Copyable { var v: T; init(_ v: consuming T) { self.v = v }; consuming func take() -> T { v }; borrowing func see<R>(_ f: (borrowing T) -> R) -> R { f(v) }; mutating func change<R>(_ f: (inout T) throws(F) -> R) throws(F) -> R { try f(&v) } }
final class H<T: ~Copyable> { var v: T; init(_ v: consuming T) { self.v = v } }
func same<T>(_ x: T) -> T { x }
func give<T: ~Copyable>(_ x: consuming T) -> T { x }
func look<T: ~Copyable>(_ x: borrowing T) -> Int { 1 }
func set<T>(_ x: inout T, _ y: T) { x = y }
func swp<T: ~Copyable>(_ x: inout T, _ y: consuming T) { x = y }
func end<T: ~Copyable>(_ x: consuming T) {}
extension B where T: ~Copyable { consuming func get() -> T { switch consume self { case .some(let x): return x; case .none: fatalError() } } }
extension H where T: ~Copyable { func swap(_ x: consuming T) -> T { let o = A(x); return o.take() } }
func pick<T: ~Copyable>(_ a: consuming T, _ b: consuming T, _ q: Bool) -> T { if q { return a }; return b }

func f0<T: ~Copyable>(_ x: consuming T, _ a: consuming A<T>, _ q: Bool, _ make: () -> T) -> T { var a = a; do throws(F) { try a.change { (z: inout T) throws(F) in throw F.x } } catch {}; a.v = x; if q { return a.v }; return make() }
func f0a(_ q: Bool) -> A<(S) -> S> { var v = A({ (x: S) in x }); v = f0(v, A(A({ (x: S) in x })), q, { A({ (x: S) in x }) }); let w = f0(A({ (x: S) in x }), A(v), !q) { A(B.some(A({ (x: S) in x })).get()).v }; _ = look(w); if q { return w }; return A({ (x: S) in x }) }
func f0b(_ q: Bool) -> A<N> { var v = H(A(N())).swap(A(N())); v = f0(v, A(give(pick(A(N()), A(N()), q))), q, { A(N()) }); let w = f0(give(A(N())), A(v), !q) { A(H(A(N())).swap(A(N()))).take() }; _ = look(w); var k = A(w); swp(&k.v, give(A(A(N())).v)); return k.take() }
func f1<T, U>(_ t: T, _ u: U, _ a0: Q<T?>, _ a1: U) -> T { var v1: U = u; set(&v1, same(u)); return t }
func f1a(_ x: @escaping (Int) -> Int, _ y: ((Int) -> Int, S), _ s: S, _ c: C) { var z: (Int) -> Int = f1({ (p1: Int) -> Int in p1 }, (x, (((1 < 2)) ? s : y.1)), Q(x), ({ (p2: Int) -> Int in p2 }, S())); _ = S(); z = { (p3: Int) -> Int in p3 }; _ = z }
func f1b(_ x: (Int, () -> S), _ y: @escaping ((Int, S)) -> S, _ s: S, _ c: C) { var z: (Int, () -> S) = f1((x.0, { x.1() }), y, Q(x), y); z.1 = { G(z.1()).v }; z = ((same(z).0, 1).0, x.1); _ = z }
func f2<T, U>(_ t: T, _ u: U, _ a0: @escaping (T) -> T, _ a1: T) -> ([Int]) -> (U, T) { _ = a1; return { (p1: [Int]) -> (U, T) in (u, same(t)) } }
func f2a(_ x: @escaping (S) -> (Int, S), _ y: @escaping () -> (S) -> S, _ s: S, _ c: C) { var z: ([Int]) -> (() -> (S) -> S, (S) -> (Int, S)) = f2(x, { { (p1: S) -> S in s } }, { (p2: @escaping (S) -> (Int, S)) -> (S) -> (Int, S) in { (p3: S) -> (Int, S) in (2 + 1, s) } }, x); var v4: (Int) -> C = { p5 in c }; z = same(z); _ = z }
func f2b(_ x: @escaping (S) -> C, _ y: @escaping (C) -> S?, _ s: S, _ c: C) { var z: ([Int]) -> ((C) -> S?, (S) -> C) = f2(G(x).v, { (p1: C) -> S? in G(s).v }, { (p2: @escaping (S) -> C) -> (S) -> C in { (p3: S) -> C in c } }, { (p4: S) -> C in C() }); let v5: C = c; _ = s; z = { (p6: [Int]) -> ((C) -> S?, (S) -> C) in (same(y), G(x).v) }; _ = z }
func f3<T: ~Copyable>(_ x: consuming T, _ a: consuming A<T>, _ q: Bool, _ make: () -> T) -> T { var a = a; do throws(F) { try a.change { (z: inout T) throws(F) in throw F.x } } catch {}; a.v = x; if q { return a.v }; return make() }
func f3a(_ q: Bool) -> S { var v = A(give(S())).take(); v = f3(v, A(S()), q, { S() }); let w = f3(H(S()).swap(S()), A(v), !q) { give(S()) }; _ = look(w); if q { return w }; return give(S()) }
func f3b(_ q: Bool) -> M { var v = M(); v = f3(v, A(give(M())), q, { M() }); let w = f3(A(M()).take(), A(v), !q) { A(A(M()).v).v }; _ = look(w); if q { return w }; return give(M()) }
func f4<T, U>(_ t: T, _ u: U, _ a0: Q<(U) -> T>) -> E<E<U>> { var v1: (Int) -> Int = { p2 in p2 }; return E.a(E<U>.c) }
func f4a(_ x: @escaping () -> S, _ y: G<() -> S>, _ s: S, _ c: C) { var z: E<E<G<() -> S>>> = f4({ s }, G(y).v, Q({ (p1: G<() -> S>) -> () -> S in y.v })); set(&z, z); let v2: () -> S = y.v; z = G(same(z)).v; _ = z }
func f4b(_ x: C, _ y: @escaping (S) -> C, _ s: S, _ c: C) { var z: E<E<(S) -> C>> = f4(x, { (p1: S) -> C in c }, Q({ (p2: @escaping (S) -> C) -> C in c })); var v3: E<E<(S) -> C>> = z; _ = z; let v4: (Int) -> Int = { (p5: Int) -> Int in p5 }; z = same(z); _ = z }
func f5<T, U>(_ t: T, _ u: U, _ a0: Int?) -> () -> [T] { if let v1 = a0 { var v2: T = t }; _ = same(t); var v3: U = u; return { [t] } }
func f5a(_ x: C, _ y: G<() -> S>, _ s: S, _ c: C) { var z: () -> [C] = f5(C(), G(y.v), 1); _ = same(y.v()); _ = x; set(&z, { z() }); z = { same(z)() }; _ = z }
func f5b(_ x: (Int, S), _ y: @escaping (S) -> (Int, S), _ s: S, _ c: C) { var z: () -> [(Int, S)] = f5((y(S()), 1).0, y, x.0); var v1: (Int, S) = (z()[0].0, s); set(&z, { z() }); _ = v1; z = { same(z)() }; _ = z }
func f6<T: ~Copyable>(_ x: consuming T, _ a: consuming A<T>, _ q: Bool, _ make: () -> T) -> T { var a = a; var y = x; swp(&y, a.take()); a = A(y); return a.v }
func f6a(_ q: Bool) -> A<S> { var v = give(A(S())); v = f6(v, A(A(S())), q, { A(S()) }); let w = f6(H(A(S())).swap(A(S())), A(v), !q) { H(B.some(A(S())).get()).swap(A(S())) }; _ = look(w); return w }
func f6b(_ q: Bool) -> B<M> { var v = B.some(M()); v = f6(v, A(A(B.some(B.some(M())).get()).v), q, { B.some(M()) }); let w = f6(A(B.some(M())).take(), A(v), !q) { A(A(B.some(M())).v).v }; _ = look(w); return w }
func f7<T, U>(_ t: T, _ u: U, _ a0: @escaping (U) throws(F) -> U) -> (@escaping (U) -> T) -> (T, T) { _ = a0; return { p1 in ((t, 1).0, G(t).v) } }
func f7a(_ x: @escaping (@escaping (Int) -> S) -> S, _ y: @escaping (@escaping (Int) -> S) -> S, _ s: S, _ c: C) { var z: (@escaping (@escaping (@escaping (Int) -> S) -> S) -> (@escaping (Int) -> S) -> S) -> ((@escaping (Int) -> S) -> S, (@escaping (Int) -> S) -> S) = f7(x, { (p1: @escaping (Int) -> S) -> S in p1(2 + 1) }, { p2 in { (p3: @escaping (Int) -> S) -> S in same(s) } }); var v4: (@escaping (@escaping (@escaping (Int) -> S) -> S) -> (@escaping (Int) -> S) -> S) -> ((@escaping (Int) -> S) -> S, (@escaping (Int) -> S) -> S) = z; z = v4; _ = z }
func f7b(_ x: @escaping (C) -> S?, _ y: ((Int) -> Int, S), _ s: S, _ c: C) { var z: (@escaping (((Int) -> Int, S)) -> (C) -> S?) -> ((C) -> S?, (C) -> S?) = f7(x, (y, 1).0, { p1 in (p1.0, s) }); z = { (p2: @escaping (((Int) -> Int, S)) -> (C) -> S?) -> ((C) -> S?, (C) -> S?) in (same(x), x) }; set(&z, { (p3: @escaping (((Int) -> Int, S)) -> (C) -> S?) -> ((C) -> S?, (C) -> S?) in (x, x) }); z = { (p4: @escaping (((Int) -> Int, S)) -> (C) -> S?) -> ((C) -> S?, (C) -> S?) in (x, same(x)) }; _ = z }
func f8<T, U>(_ t: T, _ u: U, _ a0: T, _ a1: @escaping (U) -> U, _ a2: Int) -> U { var v1: (U) -> U = { (p2: U) -> U in a1((u, 1).0) }; var v3: E<U> = E.a(same(v1(same(u)))); return v3.some! }
func f8a(_ x: G<() -> S>, _ y: @escaping () -> S, _ s: S, _ c: C) { var z: () -> S = f8(G({ x.v() }), { y() }, G({ s }), { (p1: @escaping () -> S) -> () -> S in p1 }, S().n); var v2: () -> S = y; _ = z; _ = same(v2); z = { v2() }; _ = z }
func f8b(_ x: @escaping ((Int, S)) -> S, _ y: (Int, () -> S), _ s: S, _ c: C) { var z: (Int, () -> S) = f8({ (p1: (Int, S)) -> S in y.1() }, (2 + 1, { same(s) }), (x, 1).0, { (p2: (Int, () -> S)) -> (Int, () -> S) in (p2.0, p2.1) }, S().n); set(&z.1, { y.1() }); let v3: Int = y.0; z = (y.0, (y.1, 1).0); _ = z }
func f9<T: ~Copyable>(_ x: consuming T, _ a: consuming A<T>, _ q: Bool, _ make: () -> T) -> T { var a = a; var y = x; swp(&y, a.take()); a = A(y); return a.v }
func f9a(_ q: Bool) -> S { var v = S(); v = f9(v, A(A(B.some(S()).get()).v), q, { S() }); let w = f9(A(S()).v, A(v), !q) { A(pick(S(), S(), q)).take() }; _ = look(w); let k = B.some(w); return k.get() }
func f9b(_ q: Bool) -> A<(S) -> S> { var v = give(A({ (x: S) in x })); v = f9(v, A(A({ (x: S) in x })), q, { A({ (x: S) in x }) }); let w = f9(A(give(A({ (x: S) in x }))).v, A(v), !q) { A(A({ (x: S) in x })).v }; _ = look(w); let k = B.some(w); return k.get() }
func f10<T, U>(_ t: T, _ u: U, _ a0: U, _ a1: @escaping ((T, T)) -> (T, T)) -> (@escaping () -> T) -> T { let v1: (T) -> U = { (p2: T) -> U in a0 }; var v3: U = v1(t); return { (p4: @escaping () -> T) -> T in p4() } }
func f10a(_ x: (), _ y: [(S) -> S], _ s: S, _ c: C) { var z: (@escaping () -> ()) -> () = f10((), [same(y[0]), same(y[0])], [((true) ? y[0] : y[0]), { (p1: S) -> S in s }], { (p2: ((), ())) -> ((), ()) in p2 }); var v3: [(S) -> S] = [y[0]]; _ = c; _ = z; z = same(z); _ = z }
func f10b(_ x: @escaping (C) -> S?, _ y: S?, _ s: S, _ c: C) { var z: (@escaping () -> (C) -> S?) -> (C) -> S? = f10(x, y!, y, { (p1: ((C) -> S?, (C) -> S?)) -> ((C) -> S?, (C) -> S?) in p1 }); z = { p2 in x }; _ = y; if let v3 = y { set(&z, same(z)) }; z = { (p4: @escaping () -> (C) -> S?) -> (C) -> S? in p4() }; _ = z }
func f11<T, U>(_ t: T, _ u: U, _ a0: T, _ a1: U, _ a2: @escaping (Int) -> T) -> Int { _ = t; return S().n }
func f11a(_ x: @escaping () -> (), _ y: (), _ s: S, _ c: C) { var z: Int = f11({ same(x()) }, (), x, y, { (p1: Int) -> () -> () in x }); _ = x; _ = s; _ = c; z = G(same(z)).v; _ = z }
func f11b(_ x: @escaping (Int) -> Int, _ y: G<() -> S>, _ s: S, _ c: C) { var z: Int = f11({ (p1: Int) -> Int in p1 }, y, x, y, { (p2: Int) -> (Int) -> Int in { (p3: Int) -> Int in p2 } }); var v4: Int = 2 + 1; _ = y; _ = s; z = x(v4); _ = z }
func f12<T: ~Copyable>(_ x: consuming T, _ a: consuming A<T>, _ q: Bool, _ make: () -> T) -> T { var a = a; let b = B.some(x); switch b { case .some(let z): _ = look(z); case .none: break }; return a.take() }
func f12a(_ q: Bool) -> M { var v = B.some(M()).get(); v = f12(v, A(give(A(M()).take())), q, { M() }); let w = f12(give(M()), A(v), !q) { A(M()).take() }; _ = look(w); if q { return w }; return M() }
func f13<T, U>(_ t: T, _ u: U, _ a0: U) -> ((T, U)) -> Q<Int> { _ = u; _ = u; return { (p1: (T, U)) -> Q<Int> in Q(1) } }
func f13a(_ x: @escaping () -> S, _ y: S.Type, _ s: S, _ c: C) { var z: ((() -> S, S.Type)) -> Q<Int> = f13(x, y, y); set(&z, z); z = same(z); _ = z }
func f13b(_ x: (), _ y: String, _ s: S, _ c: C) { var z: (((), String)) -> Q<Int> = f13((), y, y); _ = z; _ = s; z = same(z); _ = z }
func f14<T, U>(_ t: T, _ u: U, _ a0: (U, T), _ a1: U) -> (T?) -> (T) -> Int { let v1: (U, U) = (a0.0, a0.0); var v2: (T) -> Int = { (p3: T) -> Int in 2 + 1 }; return { p4 in { (p5: T) -> Int in 1 } } }
func f14a(_ x: S, _ y: @escaping (Int) throws(F) -> S, _ s: S, _ c: C) { var z: (S?) -> (S) -> Int = f14(x, { p1 in s }, (y, S()), { p2 in S() }); z = { (p3: S?) -> (S) -> Int in { (p4: S) -> Int in S().n } }; z = { p5 in { (p6: S) -> Int in S().n } }; let v7: Int = 2 + 1; z = { (p8: S?) -> (S) -> Int in { (p9: S) -> Int in v7 } }; _ = z }
func f14b(_ x: (Int, S), _ y: Int, _ s: S, _ c: C) { var z: ((Int, S)?) -> ((Int, S)) -> Int = f14(x, y, (same(y), same(x)), 1); z = { (p1: (Int, S)?) -> ((Int, S)) -> Int in { (p2: (Int, S)) -> Int in p1!.0 } }; z = same(z); _ = z }
func f15<T: ~Copyable>(_ x: consuming T, _ a: consuming A<T>, _ q: Bool, _ make: () -> T) -> T { var a = a; swp(&a.v, x); return a.v }
func f15a(_ q: Bool) -> M { var v = M(); v = f15(v, A(B.some(M()).get()), q, { M() }); let w = f15(give(M()), A(v), !q) { M() }; _ = look(w); if q { return w }; return A(H(M()).swap(M())).v }
func f15b(_ q: Bool) -> B<M> { var v = give(B.some(M())); v = f15(v, A(pick(B.some(M()), B.some(M()), q)), q, { B.some(M()) }); let w = f15(give(B.some(M())), A(v), !q) { B.some(M()) }; _ = look(w); let h = H(A(B.some(M())).take()); h.v = w; return h.swap(B.some(M())) }
func f16<T, U>(_ t: T, _ u: U, _ a0: Int, _ a1: U?, _ a2: Q<T>) -> R<Int> { _ = a2.v; return R(a0) }
func f16a(_ x: @escaping (@escaping (Int) -> S) -> S, _ y: ((Int) -> Int, S), _ s: S, _ c: C) { var z: R<Int> = f16({ (p1: @escaping (Int) -> S) -> S in s }, y, 2 + 1, (y.0, y.1), Q(x)); _ = (c, 1).0; set(&z.v, z.w); z = same(z); _ = z }
func f16b(_ x: (), _ y: ((Int) -> Int)?, _ s: S, _ c: C) { var z: R<Int> = f16(x, same(y), 2 + 1, nil, Q(())); z.v = z.w; _ = x; z = R(G(same(z).v).v); _ = z }
func f17<T, U>(_ t: T, _ u: U, _ a0: T, _ a1: @escaping (Int?) -> U) -> () -> (Int, U) { _ = same(u); _ = a0; _ = a1(2 + 1); return { (1, G(u).v) } }
func f17a(_ x: C, _ y: @escaping (Int) -> Int, _ s: S, _ c: C) { var z: () -> (Int, (Int) -> Int) = f17((((1 < 2)) ? x : C()), { (p1: Int) -> Int in p1 }, x, { (p2: Int?) -> (Int) -> Int in { (p3: Int) -> Int in p3 } }); z = { (z(), 1).0 }; z = { same(z)() }; _ = z }
func f17b(_ x: S.Type, _ y: S?, _ s: S, _ c: C) { var z: () -> (Int, S?) = f17(same(x), same(y), S.self, { p1 in y }); _ = S(); _ = y!; z = { same(z)() }; _ = z }
func f18<T: ~Copyable>(_ x: consuming T, _ a: consuming A<T>, _ q: Bool, _ make: () -> T) -> T { var a = a; swp(&a.v, x); if q { return a.v }; return make() }
func f18a(_ q: Bool) -> (Int) -> Int { var v = { $0 + 1 }; v = f18(v, A({ $0 + 1 }), q, { { $0 + 1 } }); let w = f18({ $0 + 1 }, A(v), !q) { A({ $0 + 1 }).v }; _ = look(w); if q { return w }; return { $0 + 1 } }
func f18b(_ q: Bool) -> C { var v = C(); v = f18(v, A(H(B.some(C()).get()).swap(C())), q, { C() }); let w = f18(give(C()), A(v), !q) { A(H(C()).swap(C())).v }; _ = look(w); let h = H(pick(A(C()).take(), C(), q)); h.v = w; return h.swap(C()) }
func f19<T, U>(_ t: T, _ u: U, _ a0: T, _ a1: ((Int) -> T, T?), _ a2: @escaping (T) -> T) -> (@escaping (T) -> T) -> E<T> { _ = a0; let v1: T? = a1.1; var v2: () -> T = { a1.1! }; return { (p3: @escaping (T) -> T) -> E<T> in E.a(G(v1!).v) } }
func f19a(_ x: S, _ y: @escaping (Int) throws(F) -> S, _ s: S, _ c: C) { var z: (@escaping (S) -> S) -> E<S> = f19((((1 < 2)) ? s : s), y, G(x).v, ({ p1 in s }, (s, 1).0), { (p2: S) -> S in S() }); z = { (p3: @escaping (S) -> S) -> E<S> in E<S>.c }; _ = x; let v4: (Int) throws(F) -> S = G(y).v; z = { (p5: @escaping (S) -> S) -> E<S> in E.a(s) }; _ = z }
func f19b(_ x: (Int, S), _ y: (), _ s: S, _ c: C) { var z: (@escaping ((Int, S)) -> (Int, S)) -> E<(Int, S)> = f19((x.0, (s, 1).0), (), same(x), ({ (p1: Int) -> (Int, S) in same(x) }, same(x)), { p2 in (x.0, p2.1) }); z = same(z); let v3: S = x.1; set(&z, { (p4: @escaping ((Int, S)) -> (Int, S)) -> E<(Int, S)> in E<(Int, S)>.c }); z = { p5 in E.a(x) }; _ = z }
func f20<T, U>(_ t: T, _ u: U, _ a0: U, _ a1: Int) -> (U) -> T { let v1: G<U> = G(u); return { (p2: U) -> T in t } }
func f20a(_ x: S?, _ y: G<() -> S>, _ s: S, _ c: C) { var z: (G<() -> S>) -> S? = f20(x!, G(y.v), G({ s }), S().n); z = same(z); _ = y; _ = G(same(y.v)); z = ((true) ? same(z) : same(z)); _ = z }
func f20b(_ x: (Int, () -> S), _ y: Int, _ s: S, _ c: C) { var z: (Int) -> (Int, () -> S) = f20(x, same(x.0), 1, x.0); let v1: Int? = (x.0, 1).0; z = { (p2: Int) -> (Int, () -> S) in x }; _ = z }
func f21<T: ~Copyable>(_ x: consuming T, _ a: consuming A<T>, _ q: Bool, _ make: () -> T) -> T { var a = a; let b = B.some(x); switch consume b { case .some(let z): a.v = z; case .none: break }; if q { return a.v }; return make() }
func f21a(_ q: Bool) -> M { var v = H(give(M())).swap(M()); v = f21(v, A(M()), q, { M() }); let w = f21(give(M()), A(v), !q) { pick(M(), M(), q) }; _ = look(w); let k = B.some(w); return k.get() }
func f21b(_ q: Bool) -> (Int, S) { var v = (1, S()); v = f21(v, A(give((1, S()))), q, { (1, S()) }); let w = f21((1, S()), A(v), !q) { (1, S()) }; _ = look(w); let h = H((1, S())); h.v = w; return h.swap((1, S())) }
func f22<T, U>(_ t: T, _ u: U, _ a0: [(T) -> U], _ a1: U) -> (Int, (U) -> T) { _ = a1; _ = u; let v1: T = (((1 < 2)) ? t : t); return (2 + 1, { (p2: U) -> T in t }) }
func f22a(_ x: @escaping (Int) -> Int, _ y: ((Int) -> Int, S), _ s: S, _ c: C) { var z: (Int, (((Int) -> Int, S)) -> (Int) -> Int) = f22({ (p1: Int) -> Int in x(G(p1).v) }, y, [{ p2 in y }], ({ (p3: Int) -> Int in same(p3) }, y.1)); _ = z; set(&z, z); z = same(z); _ = z }
func f23<T, U>(_ t: T, _ u: U, _ a0: T, _ a1: T) -> (T?, U?) { _ = same(a1); _ = a0; _ = a0; return (t, u) }
func f23a(_ x: (), _ y: ((Int) -> Int, S), _ s: S, _ c: C) { var z: (()?, ((Int) -> Int, S)?) = f23((), (y.0, y.1), x, x); z.1 = z.1!; _ = S(); z = (same(z).0, z.1); _ = z }
func f23b(_ x: S?, _ y: @escaping (Int) -> Int, _ s: S, _ c: C) { var z: (S??, ((Int) -> Int)?) = f23(x, y, S(), x); set(&z.0!, z.0!); z.1! = { p1 in p1 }; z = (same(z).0, z.1); _ = z }
func f24<T: ~Copyable>(_ x: consuming T, _ a: consuming A<T>, _ q: Bool, _ make: () -> T) -> T { var a = a; swp(&a.v, x); if q { return a.v }; return make() }
func f24a(_ q: Bool) -> (Int, S) { var v = H(pick((1, S()), (1, S()), q)).swap((1, S())); v = f24(v, A((1, S())), q, { (1, S()) }); let w = f24((1, S()), A(v), !q) { A(give((1, S()))).v }; _ = look(w); let h = H((1, S())); h.v = w; return h.swap((1, S())) }
func f24b(_ q: Bool) -> (Int, S) { var v = (1, S()); v = f24(v, A((1, S())), q, { (1, S()) }); let w = f24(give((1, S())), A(v), !q) { (1, S()) }; _ = look(w); return w }
func f27<T: ~Copyable>(_ x: consuming T, _ a: consuming A<T>, _ q: Bool, _ make: () -> T) -> T { var a = a; defer { _ = look(a) }; a.v = x; return a.take() }
func f27a(_ q: Bool) -> (Int, S) { var v = give((1, S())); v = f27(v, A(pick(give((1, S())), (1, S()), q)), q, { (1, S()) }); let w = f27(H(pick((1, S()), (1, S()), q)).swap((1, S())), A(v), !q) { pick((1, S()), (1, S()), q) }; _ = look(w); if q { return w }; return give((1, S())) }
func f27b(_ q: Bool) -> A<S> { var v = give(A(S())); v = f27(v, A(A(S())), q, { A(S()) }); let w = f27(pick(A(A(S())).take(), A(S()), q), A(v), !q) { A(S()) }; _ = look(w); if q { return w }; return pick(give(A(S())), A(S()), q) }
func f28<T, U>(_ t: T, _ u: U, _ a0: T, _ a1: Q<R<Int>>) -> (() -> T)? { _ = t; var v1: T = t; return { v1 } }
func f28a(_ x: @escaping (C) -> S?, _ y: E<(S) -> S>, _ s: S, _ c: C) { var z: (() -> (C) -> S?)? = f28({ (p1: C) -> S? in x(p1) }, E.a(y.some!), { (p3: C) -> S? in G(x(p3)).v }, Q(R(2 + 1))); _ = c; set(&z!, { G(x).v }); z = same(same(z)!); _ = z }
func f28b(_ x: ((Int) -> Int, S), _ y: @escaping (@escaping (Int) -> S) -> S, _ s: S, _ c: C) { var z: (() -> ((Int) -> Int, S))? = f28((x.0, same(s)), { (p1: @escaping (Int) -> S) -> S in S() }, ({ (p2: Int) -> Int in p2 }, x.1), Q(R(S().n))); z! = same(z!); var v3: C? = c; z = (same(z)!, 1).0; _ = z }
func f30<T: ~Copyable>(_ x: consuming T, _ a: consuming A<T>, _ q: Bool, _ make: () -> T) -> T { var a = a; a.v = x; if q { return a.v }; return make() }
func f30a(_ q: Bool) -> A<N> { var v = H(A(N())).swap(A(N())); v = f30(v, A(give(give(A(N())))), q, { A(N()) }); let w = f30(A(N()), A(v), !q) { pick(H(A(N())).swap(A(N())), A(N()), q) }; _ = look(w); let k = B.some(w); return k.get() }
func f33<T: ~Copyable>(_ x: consuming T, _ a: consuming A<T>, _ q: Bool, _ make: () -> T) -> T { var a = a; if q { a.v = x } else { end(x) }; return give(a.take()) }
func f33a(_ q: Bool) -> S { var v = S(); v = f33(v, A(S()), q, { S() }); let w = f33(A(pick(S(), S(), q)).take(), A(v), !q) { S() }; _ = look(w); let k = B.some(w); return k.get() }
func f33b(_ q: Bool) -> A<S> { var v = A(S()); v = f33(v, A(pick(A(S()), A(S()), q)), q, { A(S()) }); let w = f33(A(A(S())).take(), A(v), !q) { give(give(A(S()))) }; _ = look(w); var k = A(w); swp(&k.v, A(S())); return k.take() }
func f34<T, U>(_ t: T, _ u: U, _ a0: T) -> (Int, (Int) -> Int) { _ = t; return (S().n, { (p1: Int) -> Int in p1 }) }
func f34a(_ x: (Int, S), _ y: (Int, () -> S), _ s: S, _ c: C) { var z: (Int, (Int) -> Int) = f34((y.0, S()), y, (x.0, y.1())); let v1: (S, C) = (s, c); set(&z.0, same(x.0)); let v2: (Int) -> S = { (p3: Int) -> S in s }; z = same(z); _ = z }
func f34b(_ x: [(S) -> S], _ y: ((Int) -> Int, S), _ s: S, _ c: C) { var z: (Int, (Int) -> Int) = f34([{ (p1: S) -> S in p1 }], (y.0, y.1), x); let v2: Q<C> = Q(c); z = same(z); _ = z }
