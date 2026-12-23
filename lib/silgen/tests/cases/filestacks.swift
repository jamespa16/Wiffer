struct File: ~Copyable { let fd: Int; var pos = 0; init?(_ n: Int) { if n < 0 { return nil }; fd = n }; mutating func read(_ n: Int) throws(Bad) -> [UInt8] { if pos > 9 { throw .end }; pos += n; return [UInt8](repeating: 1, count: n) }; consuming func close() -> Int { let f = fd; discard self; return f }; deinit { count += 1 } }
nonisolated(unsafe) var count = 0
enum Bad: Error { case end, io(code: Int) }
struct Box<T: ~Copyable>: ~Copyable { private let p: UnsafeMutablePointer<T>; init(_ v: consuming T) { p = .allocate(capacity: 1); p.initialize(to: v) }; var value: T { _read { yield p.pointee } _modify { yield &p.pointee } }; consuming func take() -> T { let v = p.move(); p.deallocate(); discard self; return v }; deinit { p.deinitialize(count: 1); p.deallocate() } }
struct Stack<T: ~Copyable>: ~Copyable { var head: UnsafeMutablePointer<Link>? = nil; var n = 0; struct Link: ~Copyable { var v: T; var next: UnsafeMutablePointer<Link>? }
    mutating func push(_ v: consuming T) { let p = UnsafeMutablePointer<Link>.allocate(capacity: 1); p.initialize(to: Link(v: v, next: head)); head = p; n += 1 }
    mutating func pop() -> T? { guard let p = head else { return nil }; let l = p.move(); p.deallocate(); head = l.next; n -= 1; return l.v }
    func peek<R>(_ f: (borrowing T) throws -> R) rethrows -> R? { guard let p = head else { return nil }; return try f(p.pointee.v) }
    deinit { var at = head; while let p = at { at = p.pointee.next; p.deinitialize(count: 1); p.deallocate() } } }
func all(_ n: Int) throws(Bad) -> Int { guard var f = File(n) else { throw .io(code: n) }; let a = try f.read(3); var s = Stack<File>(); s.push(f); if let g = File(n + 1) { s.push(g) }; let d = s.peek { $0.pos } ?? 0; var t = 0; while let x = s.pop() { t += x.close() }; return a.count + d + t }
func boxed(_ n: Int) -> Int { var b = Box(File(n)!); b.value.pos += 2; let k = b.value.pos; let f = b.take(); return k + f.fd }
func either(_ f: consuming File, _ q: Bool) -> File? { if q { return f }; _ = f.close(); return nil }
func lend(_ f: borrowing File, _ g: inout File) -> Int { g.pos += g2.value.pos; return f.fd + g.pos }
nonisolated(unsafe) var g2 = Box(File(1)!)
enum Token: ~Copyable { case file(File), name(String), none; borrowing func size() -> Int { switch self { case .file(let f): f.fd; case .name(let s): s.utf8.count; case .none: 0 } }; consuming func open() -> File? { switch consume self { case .file(let f): return f; default: return nil } } }
