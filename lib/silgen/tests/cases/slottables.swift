// Noncopyable values in optionals, enums and raw memory.
struct Slot: ~Copyable { var id: Int; var data: [UInt8]; deinit { freed += 1 } }
nonisolated(unsafe) var freed = 0
enum Res: ~Copyable { case none, slot(Slot), err(Int); consuming func take() -> Slot? { switch consume self { case .slot(let s): return s; case .none: return nil; case .err: return nil } }; borrowing func id() -> Int { switch self { case .slot(let s): s.id; case .err(let e): -e; case .none: 0 } } }
struct Tab: ~Copyable { var s: UnsafeMutablePointer<Slot?>; let n: Int; init(_ n: Int) { self.n = n; s = .allocate(capacity: n); for i in 0..<n { (s + i).initialize(to: nil) } }; deinit { for i in 0..<n { (s + i).deinitialize(count: 1) }; s.deallocate() }
 mutating func add(_ d: [UInt8]) -> Int? { for i in 0..<n where isFree(i) { s[i] = Slot(id: i, data: d); return i }; return nil }
 func isFree(_ i: Int) -> Bool { switch s[i] { case .none: true; case .some: false } }
 mutating func remove(_ i: Int) -> Slot? { s[i].take() }
 func with<R>(_ i: Int, _ f: (borrowing Slot) throws -> R) rethrows -> R? { switch s[i] { case .some(let x): try f(x); case .none: nil } } }
func a() -> Int { var t = Tab(3); guard let i = t.add([1, 2]), let j = t.add([3]) else { return 0 }; let n = t.with(i) { $0.data.count } ?? 0; let x = t.remove(j); if let x { return n + x.id }; return n + 9 }
func b(_ r: consuming Res) -> Int { let i = r.id(); if let s = r.take() { return s.data.count + i }; return i }
func c() -> Int { b(.slot(Slot(id: 1, data: [1]))) + b(.err(3)) + b(.none) }
func d(_ s: consuming Slot, _ f: Bool) -> Slot { if f { s.id += 1; return s }; let n = Slot(id: 0, data: s.data); _ = consume s; return n }
