struct N: ~Copyable { var x = 1 }
struct W: ~Copyable { var n = N(); var o: N? = nil; let q: N? ; init(_ m: consuming N) { o = m; q = N() }; init(b m: consuming N) { q = m } }  // ! implicit conversion to 'moves.N?' is consuming | implicit conversion to 'moves.N?' is consuming
func v(_ p: consuming N?) { }
func a1(_ n: consuming N) { var o: N? = nil; o = n; _ = o }  // ! implicit conversion to 'moves.N?' is consuming
func a2(_ n: consuming N, _ b: Bool) { v(b ? n : nil) }  // ! implicit conversion to 'moves.N?' is consuming
func a3(_ n: consuming N, _ b: Bool) { let o: N? = b ? n : nil; _ = o }  // ! implicit conversion to 'moves.N?' is consuming
func a4(_ n: consuming N, _ b: Bool) -> N? { b ? n : nil }  // ! implicit conversion to 'moves.N?' is consuming
func a5(_ n: consuming N, _ b: Bool) -> N? { if b { n } else { nil } }
func a6(_ n: consuming N, _ b: Bool) { let o: N? = if b { n } else { nil }; _ = o }
func a7(_ n: consuming N) -> () -> N? { { N() } }
func a8(_ n: consuming N) { let f: (borrowing N?) -> Void = { _ in }; f(n) }  // ! implicit conversion to 'moves.N?' is consuming
func a9(_ n: consuming N) { v((n)); v(n as N?) }
func b1(_ n: consuming N, _ w: inout W) { w.o = n }  // ! implicit conversion to 'moves.N?' is consuming
func b2(_ n: consuming N) { let o: N?? = n; _ = o }
func b3(_ n: consuming N) { var o: N?; o = consume n; _ = o }
func b4(_ n: consuming N) { v(try n) }
func b5() { let n: N; n = N(); var a: N?; a = n; a = nil }  // ! implicit conversion to 'moves.N?' is consuming
func b6(_ n: __owned N) { v(n) }
func b7(_ o: consuming N?) { let n = o ?? N(); _ = n }
func b8(_ n: borrowing N) -> Bool { n as N? == nil }
class K { var o: N?; let w = W(N()); final var f = N(); init(_ n: consuming N) { o = n }; func g(_ n: consuming N) { o = n; self.o = n }; func h() { _ = consume f; _ = consume w.n; _ = consume self.f } ; var k: K? }  // ! 'consume' can only be used to partially consume storage | implicit conversion to 'moves.N?' is consuming | implicit conversion to 'moves.N?' is consuming | implicit conversion to 'moves.N?' is consuming
final class L { var f = N(); func h() { _ = consume f }; deinit { _ = consume f } }
enum E: ~Copyable { case a(N?), b(N); init(_ n: consuming N) { self = .a(n) } }
func b9(_ n: consuming N) { _ = E.a(n) }
func c1(_ w: consuming W) { _ = consume w.n; _ = consume w.o }
func c2() { let k: KeyPath<W, N> = \.n; _ = k }  // ! key path cannot refer to noncopyable type 'moves.N' | key path cannot refer to noncopyable type 'moves.W' | type 'moves.W' does not conform to protocol 'Copyable'
func c3(_ n: consuming N) { defer { v(n) } }
func c4(_ n: consuming N) { switch consume n { case let m: v(m) } }
func c5(_ w: consuming W) { switch w.o { case let m?: v(m); case nil: break } }
