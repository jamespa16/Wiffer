// Noncopyable values: borrowed, consumed, in generic ones and optionals.
struct M: ~Copyable { var fd: Int32; init(_ f: Int32) { fd = f }; deinit { close(fd) }; borrowing func get() -> Int32 { fd }; consuming func take() -> Int32 { let f = fd; discard self; return f } }
func close(_ x: Int32) {}
func a(_ m: borrowing M) -> Int32 { m.get() }
func b(_ m: consuming M) -> Int32 { m.fd += 1; return m.take() }
func c() -> Int32 { var m = M(1); m.fd = 3; let n = M(2); return a(m) + b(n) }
struct Pair<T: ~Copyable>: ~Copyable { var a: T; var b: T? }
func d(_ p: consuming Pair<M>) -> Int32 { p.a.get() }
func e(_ o: consuming M?) -> Int32 { if let m = consume o { return m.take() }; return 0 }
