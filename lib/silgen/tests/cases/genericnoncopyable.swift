// Generic noncopyable values: results, methods, subscripts.
struct Buf<let n: Int>: ~Copyable { var a: InlineArray<n, UInt8>; subscript(i: Int) -> UInt8 { a[i] }; func m() -> Int { n }; var p: Int { n } }
struct Box<T>: ~Copyable { var a: T; var c: Buf<4>; func m() -> Int { 1 }; var p: Int { 2 }; subscript(i: Int) -> Int { i } }
func g<T>(_ b: borrowing Box<T>) -> Int { b.m() }
func h<T: ~Copyable>(_ b: borrowing T) {}
func a1() -> UInt8 { let b = Buf<4>(a: .init(repeating: 1)); return b[2] }
func a2() -> Int { let b = Buf<4>(a: .init(repeating: 1)); return b.m() }
func a3() -> Int { let b = Buf<4>(a: .init(repeating: 1)); return b.p }
func a4() { let b = Buf<4>(a: .init(repeating: 1)); h(b) }
func b1() -> Int { let b = Box(a: 1, c: Buf(a: .init(repeating: 1))); return b.m() }
func b2() -> Int { var b = Box(a: 1, c: Buf(a: .init(repeating: 1))); b.a = 2; return b.p }
func b3() -> Int { var b = Box(a: 1, c: Buf(a: .init(repeating: 1))); b.a = 2; return b[1] }
func b4() -> Int { var b = Box(a: 1, c: Buf(a: .init(repeating: 1))); b.a = 2; return g(b) }
func b5() -> Int { let b = Box(a: 1, c: Buf(a: .init(repeating: 1))); return g(b) + b.c.m() + b.c.p }
func c1(_ b: borrowing Box<Int>) -> Int { b.m() + b.p + b[2] + g(b) }
func c2(_ b: inout Box<Int>) -> Int { b.m() + b.p + b[2] + g(b) }
final class K { var b = Box(a: 1, c: Buf(a: .init(repeating: 1))); func f() -> Int { b.m() + b.p + b[2] + g(b) + b.c.m() } }
