// Generic pairs in loops, conditions and results.
func a<T>(_ xs: [(name: String, v: T)]) -> [T] { var o: [T] = []; for (n, v) in xs where !n.isEmpty { o.append(v) }; for x in xs { let (_, v) = x; o.append(v) }; for case let (n, v?) in xs.map({ ($0.name, Optional($0.v)) }) { _ = n; o.append(v) }; return o }
func b<K: Hashable, V>(_ d: [K: V], _ f: (V) -> Bool) -> [K: V] { var o = d; for (k, v) in d where !f(v) { o[k] = nil }; for e in d { o[e.key] = e.value }; for var e in d { e.value = d[e.key]!; o.updateValue(e.value, forKey: e.key) }; return o }
func c<A, B>(_ a: [A], _ b: [B]) -> [(A, B)] { var o: [(A, B)] = []; for (i, x) in a.enumerated() { for y in b { if i > 0 { o += [(x, y)] } else { o.append((x, y)) } } }; for p in zip(a, b) { o.append(p) }; return o }
func d<T>(_ x: (T, Int)?, _ y: (T, Int)) -> (T, Int) { if let x { return x }; guard let (a, b) = x else { return y }; return (a, b) }
func e<T>(_ x: inout (T, (T, Int))) -> T { let o = x.0; x.0 = x.1.0; x.1 = (o, x.1.1 + 1); (x.0, x.1.0) = (x.1.0, x.0); swap(&x.0, &x.1.0); return x.1.0 }
func f<T, R>(_ x: T, _ g: (T) throws -> R) rethrows -> (T, R) { let r = try g(x); return (x, r) }
func g<T>(_ x: T, _ n: Int) -> (T, T)? { let p = f(x) { $0 }; switch (n, p) { case (0, _): return nil; case (1, let q): return q; case (_, let (a, b)): return (b, a) } }
