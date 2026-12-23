// Assignments through optionals, tuples, statics and key paths.
struct P { var x = 1; var o: Q? = Q(); var t = (1, "a") ; static var s = P(); struct Q { var y = [1]; var z: R? = nil }; final class R { var w = 2 } }
func a(_ p: inout P) { p.o?.y.append(2); p.o?.z?.w += 1; p.t.0 += 1; p.t.1 += "b"; P.s.o!.y[0] = p.t.0; p.o = nil; p.o = P.Q(y: [], z: P.R()) }
func b() { var p = P(); a(&p); let q = p; p.x = q.x; let k = \P.x; p[keyPath: k] = 3; _ = p[keyPath: \.o?.y.count]; _ = [p].map(\.x) }
func c(_ x: inout Int, _ y: inout [Int]) { func inc(_ z: inout Int) { z += 1 }; inc(&x); inc(&y[x]); y.withUnsafeMutableBufferPointer { inc(&$0[0]) } }
func d(_ n: Int) -> [Int] { var r = [Int](); var i = n; repeat { i /= 2; if i == 3 { continue }; r.append(i) } while i > 0; outer: for a in r { for b in r.reversed() where a != b { if b > a { continue outer }; if b == 0 { break outer } } }; return r }
func e(_ x: Int) -> String { let s = switch x { case 0: "zero"; case 1...9: "digit"; case let y where y < 0: "neg\(y)"; default: "big" }; let t = if x > 1 { s + "!" } else if x > 0 { s } else { "" }; return x > 3 ? t : s }
