// Optionals: guard, patterns, chains, dictionaries of them.
func a(_ x: Int?, _ y: Int?) -> Int { guard let x, let y = y, x > y else { return 0 }; if let z = x == 3 ? y : nil, z > 1 { return z }; return x &+ y }
func b(_ s: String?) -> Int { s?.count ?? s.map { $0.count } ?? -1 }
func c(_ x: Int??) -> Int { if case .some(.some(let v)) = x { return v }; if case nil = x { return 1 }; switch x { case .none: return 2; case .some(nil): return 3; case let v??: return v } }
func d(_ a: [Int?]) -> Int { var n = 0; for case let x? in a where x > 0 { n += x }; while let l = a.last, let m = l, m > n { n += 1 }; return n }
func e(_ x: Int!) -> Int { x + (x ?? 1) }
func f(_ a: inout [String: Int?]) { a["x"] = .some(nil); a["y"]! = 3; a["z"]??  += 1 }
struct O { var p: P?; struct P { var q: [Int]?; func r() -> Int? { q?.first } } }
func g(_ o: inout O) -> Int? { o.p?.q?[0] = 4; o.p?.q?.append(1); o.p!.q! += [1]; return o.p?.r()?.magnitude.hashValue }
