// Optional chains and `!` on values that can't be copied.
struct File: ~Copyable { let fd: Int; borrowing func size() -> Int { fd * 2 }; mutating func seek() {}; consuming func close() -> Int { 1 }; deinit {} }
func mk() -> File? { nil }
func a() -> Int { let g = mk(); return g?.size() ?? 0 }
func b() -> Int? { let g = mk(); return g?.fd }
func c() -> Int { var g = mk(); g?.seek(); return g?.size() ?? 0 }
func d(_ g: borrowing File?) -> Int { g?.size() ?? 0 }
func e(_ g: consuming File?) -> Int { g?.size() ?? 0 }
func f(_ g: inout File?) -> Int { g?.size() ?? 0 }
struct H: ~Copyable { var f: File?; func g() -> Int { f?.size() ?? 0 }; mutating func h() -> Int { f?.seek(); return f?.fd ?? 0 } }
final class K { var f: File?; let l: File?; init() { l = mk(); f = nil }; func g() -> Int { (f?.size() ?? 0) + (l?.fd ?? 0) } }
func g() -> Int { mk()?.size() ?? 0 }
func h() -> Int { let g = mk(); return g!.size() + g!.fd }
func i(_ x: consuming File?) -> Int { x?.close() ?? 0 }
func j() -> Int { var g = mk(); return g.take()?.close() ?? 0 }
func k(_ g: borrowing File?) -> Int { g!.size() + g!.fd }
func l(_ g: inout File?) -> Int { g!.seek(); return g!.size() + g!.fd }
func m(_ t: borrowing G) -> Int { t.a!.size() + (t.b?.size() ?? 0) + (t.c.f?.size() ?? 0) }
struct G: ~Copyable { var a: File?, b: File?, c: H }
func n(_ k: K) -> Int { k.f!.size() + k.l!.size() + k.f!.fd }
func o<T: ~Copyable>(_ x: borrowing T?, _ y: borrowing Hold<T>, _ f: (borrowing T) -> Int) -> Int { (x == nil ? 0 : f(x!)) + (y.v == nil ? 1 : f(y.v!)) }
struct Hold<T: ~Copyable>: ~Copyable { var v: T?; func u(_ f: (borrowing T) -> Int) -> Int? { v == nil ? nil : f(v!) } }
