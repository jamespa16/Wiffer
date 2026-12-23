final class K { var im: K?; var k = 0; var s: S? = nil; var o: O<Int>? }
struct S { var a = "", k: K? = nil }
final class O<T> { var v: K? = nil }
func g(_ x: () -> K?) {}
func gg<R>(_ x: () -> R) -> R { x() }
func t0(_ a: K?) -> K? { var r = a?.im; r = nil; return r }
func t1(_ a: K?, _ b: K?) -> K? { return a ?? b?.im }
func t2(_ a: K?, _ b: K?) -> K? { return a?.im ?? b?.im }
func t3(_ a: S?, _ b: S?) -> K? { return a?.k ?? b?.k }
func t4(_ b: S?) { g { b?.k }; _ = gg { b?.k }; _ = gg { b?.a } }
func t5<T>(_ a: O<T>?, _ b: O<T>?) -> K? { return a?.v ?? b?.v }
func t6(_ b: S?) -> [K?] { [b?.k, nil] }
struct R { var k: K?; init(_ b: S?) { k = b?.k }; mutating func m(_ b: S?) { k = b?.k } }
func t7(_ b: S?) -> R { var r = R(b); r.k = b?.k; let c: (K?, Int) = (b?.k, 1); r.k = c.0; return r }
struct Q<A> { var i: O<A>; var j: O<A>? }
func t9<T>(_ a: Q<T>?, _ b: O<T>?) -> O<T>? { return b ?? a?.i }
func ta<T>(_ a: Q<T>?, _ b: O<T>?) -> O<T>? { return b ?? a?.j }
func tb(_ a: Q<Int>?, _ b: O<Int>?) -> O<Int>? { return b ?? a?.i }
func tc(_ a: Q<Int>?, _ b: O<Int>?) -> O<Int>? { return b ?? a?.j }
struct Z { var n = 1, a = "", q: (Int, K)? = nil; subscript(_ i: Int) -> String { a } ; func f() -> String? { a }; func h() throws -> String? { a } }
func u0(_ z: Z?, _ i: Int?) { var x = z?.n; x = 2; var y = z?.a; y = nil; let w = [z?.a, z?[1], z?.f()]; var v = z?.f(); v = z?[2]; v = z?.f(); v = i.map { _ in "" } }
func u1(_ z: Z?, _ i: Int?) -> String? { return i == nil ? z?.a : try? z?.h() }
func u2<T>(_ z: Z?, _ i: Int?, _ t: O<T>?) -> [K??] { return [t?.v, z?.q?.1, z?.q?.1.im] }
func u3(_ z: Z?, _ i: String?) -> String { let r = i ?? z?.a ?? z?.f(); _ = gg { z?.f() ?? "" }; return gg { z?.a } ?? r ?? "" }
func u4(_ z: Z?) -> String? { let r = if z != nil { z?.a } else { z?.f() }; let q = switch z?.n { case 1?: z?.a; default: z?[1] }; return q ?? r }
