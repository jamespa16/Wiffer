// Loops with labels, fallthrough, late constants, recursive closures.
func a(_ x: Int) -> Int { var t = 0; outer: while true { switch x + t { case ..<0: break outer; case 0, 5: t += 1; fallthrough; case 1...4: t += 2; if t > 9 { break outer }; continue outer; case let v where v % 2 == 0: t -= v; case _: break }; if t < -5 { break }; t -= 3 }; return t }
func b(_ a: [Int], _ b: [Int]) -> Int { var n = 0; for (i, x) in a.enumerated() where i < b.count { defer { n += 1 }; guard x != b[i] else { continue }; do { if x > 5 { break }; n += x } }; return n }
func c(_ x: Int) -> String { let r: String; if x > 0 { r = "p" } else if x < 0 { r = "n" } else { r = "z" }; let k: Int; switch x { case 1: k = 1; default: k = r.count }; return r + "\(k)" }
func d(_ x: (Int, String?), _ y: [Int: [Int]]) -> Int { switch x { case (0, nil): return 0; case (_, let s?) where s.isEmpty: return 1; case (let n, "a"?), (let n, "b"?): return n; case (1..., .some(let s)): return s.count; default: if let f = y[x.0]?.first(where: { $0 > 1 }), case 2...8 = f { return f }; return y.values.joined().reduce(0, &+) } }
func e(_ n: Int) -> Int { var f: ((Int) -> Int)! = nil; f = { $0 <= 1 ? 1 : $0 * f($0 - 1) }; defer { f = nil }; return f(n) }
func f() -> [() -> Int] { var o: [() -> Int] = []; for i in 0..<3 { var k = i; o.append { k += i; return k } }; return o }
func g(_ s: inout Set<Int>, _ d: inout [String: [Int]]) { s.formSymmetricDifference([1, 2]); s = s.filter { $0 > 0 }.union([3]); d["a", default: []] += [1]; d["b"]?.removeLast(); if let i = d["a"]?.firstIndex(of: 1) { d["a"]!.remove(at: i) }; d = d.filter { !$1.isEmpty }; for k in d.keys.sorted() { d[k]![0] *= 2 } }
func h(_ x: UInt8) -> Bool { switch x { case 0x30...0x39, 0x41...0x46: true; case UInt8(ascii: "x"): false; default: x & 1 == 0 } }
