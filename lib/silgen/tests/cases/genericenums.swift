// A generic enum with several forms of payload, a pool with coroutines.
enum Tok<T> { case one(T), two(T, T), pair(a: T, n: Int), many([T]), none; var first: T? { switch self { case .one(let x), .two(let x, _), .pair(let x, _): x; case .many(let l): l.first; case .none: nil } }
 func map<U>(_ f: (T) -> U) -> Tok<U> { switch self { case .one(let x): .one(f(x)); case let .two(x, y): .two(f(x), f(y)); case .pair(a: let a, n: let n): .pair(a: f(a), n: n + 1); case .many(let l): .many(l.map(f)); case .none: .none } }
 mutating func bump() { if case .pair(let a, var n) = self { n += 1; self = .pair(a: a, n: n) } }
 static func ?? (a: Self, b: @autoclosure () -> Self) -> Self { if case .none = a { b() } else { a } } }
extension Tok: Equatable where T: Equatable {}
extension Tok: Hashable where T: Hashable {}
func a(_ t: Tok<Int>) -> Int { var u = t.map { $0 + 1 } ?? .pair(a: 1, n: 2); u.bump(); return (u.first ?? 0) + (u == t ? 1 : 0) + Set([t, u]).count }
func b<T>(_ t: Tok<T>?, _ d: T) -> T { guard case .one(let x)? = t else { return t?.first ?? d }; return x }
func c<T>(_ t: Tok<Tok<T>>) -> Int { switch t { case .one(.one), .two(.one, _): 1; case .two(.two(_, let x), .pair(let y, 3...)): { _ = (x, y); return 2 }(); case .many(let l) where l.count > 3: 3; case .pair(.none, let n), .pair(_, let n): n; default: 0 } }
struct Pool<T> { private var free: [Int] = [], items: [T?] = []; mutating func put(_ x: T) -> Int { if let i = free.popLast() { items[i] = x; return i }; items.append(x); return items.count - 1 }; mutating func take(_ i: Int) -> T? { guard items.indices.contains(i), let x = items[i] else { return nil }; items[i] = nil; free.append(i); return x }; subscript(i: Int) -> T { _read { yield items[i]! } _modify { yield &items[i]! } } }
func d() -> Int { var p = Pool<[Int]>(); let i = p.put([1]); p[i].append(2); p[i][0] += 3; let n = p[i].count; return (p.take(i)?[0] ?? 0) + n }
