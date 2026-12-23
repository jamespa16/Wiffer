// A queue of raw cells, system calls in a table, global state.
final class Q<T> { private var h: UnsafeMutablePointer<Cell>?, t: UnsafeMutablePointer<Cell>?; struct Cell { var v: T; var n: UnsafeMutablePointer<Cell>? }; private(set) var n = 0
 func put(_ v: T) { let c = UnsafeMutablePointer<Cell>.allocate(capacity: 1); c.initialize(to: Cell(v: v, n: nil)); if let t { t.pointee.n = c } else { h = c }; t = c; n += 1 }
 func get() -> T? { guard let c = h else { return nil }; h = c.pointee.n; if h == nil { t = nil }; n -= 1; defer { c.deallocate() }; return c.move().v }
 deinit { while get() != nil {} } }
func a() -> Int { let q = Q<String>(); q.put("a"); q.put("b"); return (q.get()?.count ?? 0) + q.n }
enum Sys: UInt64 { case read = 0, write, open = 2, exit = 60; static let names: StaticString = "rwoe" }
struct Regs { var rax = 0 as UInt64, rdi: UInt64 = 0, rsi: UInt64 = 0, rdx: UInt64 = 0 }
func b(_ r: inout Regs, _ t: [Sys: (inout Regs) -> Int64]) { guard let s = Sys(rawValue: r.rax), let f = t[s] else { r.rax = UInt64(bitPattern: -38); return }; r.rax = UInt64(bitPattern: f(&r)) }
let table: [Sys: (inout Regs) -> Int64] = [.read: { r in r.rdx = 0; return 0 }, .write: { Int64($0.rdx) }, .exit: exit(_:)]
func exit(_ r: inout Regs) -> Int64 { swap(&r.rdi, &r.rsi); return Int64(truncatingIfNeeded: r.rdi) }
nonisolated(unsafe) var ticks: UInt64 = 0
var spin = (count: 0, on: false)
func c() -> Bool { ticks &+= 1; spin.count += 1; spin.on.toggle(); let (n, o) = spin; return o && n > 1 && ticks % 2 == 0 }
func d(_ s: String) -> [Substring] { s.split(separator: ",", omittingEmptySubsequences: false).filter { !$0.isEmpty && $0.first != "#" } }
func e(_ a: [String], _ i: Int) -> String { a.indices.contains(i) ? a[i] : a.isEmpty ? "" : a[a.count - 1] + a[0].dropFirst().description }
