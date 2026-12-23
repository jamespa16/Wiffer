// Noncopyable leases and pages; fields of an object that such a value gives.
final class Pool<T: AnyObject> { private var free: [T] = []; private let make: () -> T; private let reset: ((T) -> Void)?; private(set) var made = 0; init(reset: ((T) -> Void)? = nil, _ make: @escaping () -> T) { self.make = make; self.reset = reset }
 struct Lease: ~Copyable { fileprivate let o: T, p: Pool; var v: T { o }; deinit { p.reset?(o); p.free.append(o) } }; func lease() -> Lease { if let o = free.popLast() { return Lease(o: o, p: self) }; made += 1; return Lease(o: make(), p: self) }
 func with<R>(_ f: (borrowing Lease) -> R) -> R { let l = lease(); return f(l) } }
final class Buf { var b: [UInt8]; init(_ n: Int) { b = .init(repeating: 0, count: n) } }
func a() -> Int { let p = Pool(reset: { $0.b[0] = 0 }) { Buf(4) }; do { let l = p.lease(); l.v.b[0] = 9; let m = p.lease(); m.v.b[0] += l.v.b[0] }; return p.with { Int($0.v.b[0]) + $0.v.b.count } * 10 + p.made }
struct Page: ~Copyable { let at: UInt; private var n: Int; init?(_ n: Int, _ alloc: (Int) -> UInt?) { guard let a = alloc(n) else { return nil }; at = a; self.n = n }; mutating func grow(_ k: Int) -> Bool { guard k > n else { return false }; n = k; return true }; consuming func leak() -> UInt { let a = at; discard self; return a }; deinit { freed += n } }
nonisolated(unsafe) var freed = 0
func b(_ f: Bool) -> Int { guard var p = Page(2, { $0 > 0 ? 0x1000 : nil }) else { return 0 }; _ = p.grow(5); if f { return Int(p.leak()) }; return Int(p.at) + 1 }
enum Res: ~Copyable { case page(Page), none, both(Page, Int); mutating func take() -> Page? { switch consume self { case .page(let p): self = .none; return p; case .both(let p, _): self = .none; return p; case .none: self = .none; return nil } } }
func c() -> Int { var r = Res.both(Page(3) { _ in 7 }!, 1); if let p = r.take() { return Int(p.at) }; return 0 }
