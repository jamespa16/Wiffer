// Values that can't be copied: owners, consuming methods, generic holders.
struct File: ~Copyable { let fd: Int; init?(_ n: Int) { if n < 0 { return nil }; fd = n }; consuming func close() -> Int { let r = fd; discard self; return r }; borrowing func size() -> Int { fd * 2 }; mutating func seek(_ n: Int) { self = File(n) ?? File(0)! }; deinit { closed += fd } }
nonisolated(unsafe) var closed = 0
struct Holder<T: ~Copyable>: ~Copyable { private var v: T?; init(_ v: consuming T) { self.v = consume v }; mutating func take() -> T? { let o = v.take(); return o }; mutating func put(_ n: consuming T) { v = consume n }; var isEmpty: Bool { switch v { case .none: true; case .some(_): false } } }
func a(_ n: Int) -> Int { guard let f = File(n) else { return -1 }; let s = f.size(); return s + f.close() }
func b(_ n: Int) -> Int { guard var f = File(n) else { return 0 }; f.seek(n + 1); if n > 5 { return f.close() }; return f.size() }
func c() -> Int { var h = Holder(File(3)!); let e = h.isEmpty; if let f = h.take() { h.put(f) }; let g = h.take(); return (e ? 1 : 0) + (g?.size() ?? 0) }
func use(_ f: borrowing File) -> Int { f.size() }; func eat(_ f: consuming File) -> Int { f.close() }; func edit(_ f: inout File) { f.seek(1) }
func d(_ f: consuming File) -> Int { var f = f; edit(&f); let k = use(f); return k + eat(f) }
enum Ev: ~Copyable { case file(File), key(Int), none; consuming func n() -> Int { switch consume self { case .file(let f): f.close(); case .key(let k): k; case .none: 0 } }; borrowing func peek() -> Int { switch self { case .file(let f): f.size(); case .key(let k): k; case .none: 0 } } }
func e(_ x: Int) -> Int { let e = x > 0 ? Ev.file(File(x)!) : .key(x); return e.peek() + e.n() }
func g<T: ~Copyable, R>(_ x: borrowing T, _ f: (borrowing T) -> R) -> R { f(x) }
func h() -> Int { let f = File(8)!; let r = g(f) { $0.size() }; return r + f.size() }
final class Own { var f: File; let g: Holder<File>; init() { f = File(1)!; g = Holder(File(2)!) }; func go() -> Int { f.seek(3); return f.size() + (g.isEmpty ? 1 : 0) } }
