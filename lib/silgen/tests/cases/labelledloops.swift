// Labels, fallthrough, and loops that end in several ways.
struct R: Sequence, IteratorProtocol { var n = 0, to: Int; mutating func next() -> Int? { if n >= to { return nil }; defer { n += 1 }; return n } }
func a(_ g: [[Int]], _ k: Int) -> (Int, Int)? { outer: for (i, r) in g.enumerated() { for (j, x) in r.enumerated() { if x == k { return (i, j) }; if x < 0 { continue outer }; if x > 99 { break outer } } }; return nil }
func b(_ n: Int) -> Int { var s = 0; switch n { case 1: s += 1; fallthrough; case 2, 3: s += 2; if n == 3 { break }; s += 10; fallthrough; default: s += 100 }; return s }
func c(_ x: inout [Int]) -> Int { var i = 0; repeat { if x.isEmpty { break }; let l = x.removeLast(); if l == 0 { continue }; i += l } while i < 10; while let f = x.first, f != 0 { x.removeFirst(); if f == 5 { x.append(0); continue }; i -= 1 }; return i }
func d(_ s: String) -> [Character: Int] { var o: [Character: Int] = [:]; for c in s where c != " " { o[c, default: 0] += 1 }; for (k, v) in o where v == 1 { o[k] = nil }; return o }
func e() -> Int { var t = 0; done: do { for x in R(to: 9) { if x == 4 { break done }; t += x }; t = -1 }; for case let x? in [1, nil, 3] { t += x }; for case (let a, 2) in [(1, 2), (3, 4)] { t += a }; return t }
func f(_ a: (Int, String?), _ b: Bool) -> Int { switch (a, b) { case ((0, _), true): 0; case ((let n, nil), _) where n > 3: n; case ((_, let s?), false): s.count; case ((1...3, "x"), _): 3; case ((let n, _), let b): b ? n : -n } }
func g(_ n: UInt8) -> String { let s: String; if n < 10 { s = "a" } else if n < 20 { s = "b" } else { switch n { case 20: s = "c"; case 21...29: return "d"; default: s = "e" } }; return s + s }
func h(_ xs: [Int?]) -> [Int] { var o: [Int] = []; for x in xs { guard let x else { continue }; let y = if x > 2 { x * 2 } else if x < 0 { 0 } else { x }; o.append(y) }; return o }
func i(_ r: Range<Int>, _ s: ClosedRange<UInt8>) -> Int { var t = 0; for x in r.reversed() { t = t * 3 + x }; for y in s { t ^= Int(y) }; for z in stride(from: 10, through: 0, by: -3) { t -= z }; for _ in 0..<3 { t += 1 }; return t }
func ff1(_ a: (Int, String?), _ b: Bool) -> Int { switch (a, b) { case ((let n, nil), _) where n > 3: n; case ((_, let s?), false): s.count; case ((1...3, "x"), _): 3; case ((let n, _), let b): b ? n : -n } }
func ff2(_ a: (Int, String?), _ b: Bool) -> Int { switch (a, b) { case ((let n, nil), _) where n > 3: n; case ((1...3, "x"), _): 3; case ((let n, _), let b): b ? n : -n } }
func ff3(_ a: (Int, String?)) -> Int { switch a { case (let n, nil) where n > 3: n; case (1...3, "x"): 3; case (let n, _): n } }
func ff4(_ a: (Int, String?), _ b: Bool) -> Int { switch (a, b) { case ((let n, nil), _) where n > 3: n; case ((_, let s?), false): s.count; case ((let n, _), let b): b ? n : -n } }
func ff5(_ a: (Int, String?), _ b: Bool) -> Int { switch (a, b) { case ((_, let s?), false): s.count; case ((1...3, "x"), _): 3; case ((let n, _), let b): b ? n : -n } }
func ff6(_ a: (Int, String?), _ b: Bool) -> Int { switch (a, b) { case ((0, _), true): 0; case ((let n, nil), _) where n > 3: n; case ((_, let s?), false): s.count; case ((let n, _), let b): b ? n : -n } }
func ff7(_ a: (Int, String?), _ b: Bool) -> Int { switch (a, b) { case ((0, _), true): 0; case ((let n, nil), _): n; case ((1...3, "x"), _): 3; case ((let n, _), let b): b ? n : -n } }
