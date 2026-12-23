// closures as C functions
@_extern(c, "reg") func reg(_ f: @convention(c) (UnsafeMutableRawPointer?) -> Void, _ p: UnsafeMutableRawPointer?)
@_extern(c, "reg2") func reg2(_ f: (@convention(c) (Int32) -> Int32)?)
func loc(_ f: @convention(c) (Int32) -> Int32) -> Int32 { f(1) }
func nm(_ i: Int32) -> Int32 { i }
func a() { reg({ _ in }, nil); reg2 { $0 }; _ = loc { $0 + 1 }; _ = loc(nm); reg2(nm) }
let g: @convention(c) (Int32) -> Int32 = { $0 }
var h: (@convention(c) (Int32) -> Int32)? = { $0 + 2 }
