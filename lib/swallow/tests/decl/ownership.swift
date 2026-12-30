struct N: ~Copyable { var x = 1; let y = 2 }
struct W: ~Copyable { var n = N(); var o: N? = nil }
func w(_ p: borrowing N?) { }
func v(_ p: consuming N?) { }
func u(_ p: borrowing N?, _ q: borrowing N?) { }
let g = N()
func a1(_ n: consuming N) { w(n) }  // ! implicit conversion to 'ownership.N?' is consuming
func a2() { let n = N(); w(n) }  // ! implicit conversion to 'ownership.N?' is consuming
func a3() { w(N()) }
func a4(_ x: consuming W) { w(x.n) }  // ! implicit conversion to 'ownership.N?' is consuming
func a5(_ x: consuming W) { w(consume x.n) }
func a6(_ x: consuming N) { w(consume x); }
func a7(_ x: consuming N) { v(x) }
func a8() { w(g) }  // ! implicit conversion to 'ownership.N?' is consuming
func a9(_ n: borrowing N) { w(n) }  // ! implicit conversion to 'ownership.N?' is consuming
func b1(_ n: consuming N) { w((n)) }  // ! implicit conversion to 'ownership.N?' is consuming
func b2(_ n: consuming N) { let m: N? = n; w(m) }
func b3(_ n: consuming N) -> N? { n }
func b4(_ n: consuming N) { u(N(), n) }  // ! implicit conversion to 'ownership.N?' is consuming
func b5(_ a: [Int], _ n: consuming N) { let f: (borrowing N?) -> Void = w; f(n) }  // ! implicit conversion to 'ownership.N?' is consuming
func b6(_ n: consuming N) { let f = { w(n) }; f() }  // ! implicit conversion to 'ownership.N?' is consuming
func b7(_ n: consuming N, _ b: Bool) { w(b ? n : nil) }  // ! implicit conversion to 'ownership.N?' is consuming
struct Z { static func == (a: borrowing Z, b: borrowing N?) -> Bool { true }; init() { }; init(_ n: borrowing N?) { } }
func b8(_ n: consuming N) { _ = Z() == n }  // ! implicit conversion to 'ownership.N?' is consuming
func c1(_ n: consuming N) { _ = Z(n) }  // ! implicit conversion to 'ownership.N?' is consuming
func c2(_ n: inout N) { w(n) }  // ! implicit conversion to 'ownership.N?' is consuming
func c3(_ x: borrowing W) { w(x.n); w(x.o) }  // ! implicit conversion to 'ownership.N?' is consuming
class K { var n = N(); func f() { w(n); w(self.n) } }
func c4(_ x: consuming W?) { w(x!.n) }
func c5(_ n: consuming N) { u(n, nil); v(n) }  // ! implicit conversion to 'ownership.N?' is consuming
func c6(_ n: consuming N) { switch n { case nil: break; default: break } }  // ? implicit conversion to 'N?' is consuming
