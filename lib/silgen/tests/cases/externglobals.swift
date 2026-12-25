// Variables that are defined elsewhere, and variables with a symbol of their own: nobody
// initialises the first, and both are used without an accessor.
@_extern(c) var ext1: Int
@_extern(c, "other_name") var ext2: UnsafePointer<UInt8>?
@_extern(c) public var ext3: Int32
@_silgen_name("a_symbol") var named: Int = 7
@_silgen_name("b_symbol") public let named2: (a: Int, b: UnsafeRawPointer?) = (a: 1, b: nil)
class C { var n = 1 }
@_silgen_name("c_symbol") var named3: C = C()
struct S { @_extern(c) static var inS: Int; @_silgen_name("d_symbol") static var d: Int = 3 }
func r1() -> Int { ext1 }
func r2() -> UInt8 { ext2![3] }
func w1(_ n: Int) { ext1 = n; ext1 += 1; ext3 = Int32(n) }
func p1() -> Int { withUnsafeMutablePointer(to: &ext1) { $0.pointee } }
func r4() -> Int { named += 1; return named + named2.a + named3.n + S.inS + S.d }
func clo() -> () -> Int { { ext1 + 1 } }
func io(_ x: inout Int) { x = 1 }
func w2() { io(&ext1); S.inS = 4 }
