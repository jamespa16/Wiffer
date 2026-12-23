// Parsers and readers put together of closures.
struct Reader<R> { let run: (R) -> R; func then(_ o: Reader) -> Reader { .init { o.run(run($0)) } } }
struct Parser<T> { let p: (inout Substring) -> T?; init(_ p: @escaping (inout Substring) -> T?) { self.p = p }
 func map<U>(_ f: @escaping (T) -> U) -> Parser<U> { .init { p(&$0).map(f) } }; func flatMap<U>(_ f: @escaping (T) -> Parser<U>) -> Parser<U> { .init { i in let o = i; guard let t = p(&i), let u = f(t).p(&i) else { i = o; return nil }; return u } }
 func many(sep: Parser<Void>? = nil) -> Parser<[T]> { .init { i in var out: [T] = []; while let x = p(&i) { out.append(x); if let sep { let k = i; guard sep.p(&i) != nil else { break }; if i.isEmpty { i = k; break } } }; return out } }; static func || (a: Self, b: @escaping @autoclosure () -> Self) -> Self { .init { a.p(&$0) ?? b().p(&$0) } }
 static func zip<A, B>(_ a: Parser<A>, _ b: Parser<B>) -> Parser<(A, B)> where T == (A, B) { a.flatMap { x in b.map { (x, $0) } } } }
let digit = Parser<Int> { i in guard let d = i.first?.wholeNumberValue else { return nil }; i.removeFirst(); return d }
func lit(_ s: String) -> Parser<Void> { .init { guard $0.hasPrefix(s) else { return nil }; $0.removeFirst(s.count); return () } }
let int = digit.many().map { $0.isEmpty ? nil : $0.reduce(0) { $0 * 10 + $1 } }
func a(_ s: String) -> [Int]? { var i = s[...]; let r = int.map { $0 ?? -1 }.many(sep: lit(",")).p(&i); return i.isEmpty ? r : nil }
func b() -> Int { var i: Substring = "4x"; guard let (d, _) = Parser.zip(digit || digit, lit("x")).p(&i) else { return 0 }; return d }
func memo<A: Hashable, R>(_ f: @escaping ((A) -> R, A) -> R) -> (A) -> R { var c: [A: R] = [:]; func g(_ a: A) -> R { if let r = c[a] { return r }; let r = f(g, a); c[a] = r; return r }; return g }
func c() -> Int { memo { (f, n: Int) in n < 2 ? n : f(n - 1) + f(n - 2) }(50) }
func curry<A, B, C>(_ f: @escaping (A, B) -> C) -> (A) -> (B) -> C { { a in { b in f(a, b) } } }
func d() -> [String] { [1, 2].map { curry { "\($0)\($1)" }($0)(3 as Int8) } + [("a", 1), ("b", 2)].map { (k, v) in k + String(v) } }
