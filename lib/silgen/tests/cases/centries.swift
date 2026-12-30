// `@c` makes one function, with C's convention, and Swift calls that one. `@_cdecl` makes two:
// a Swift function, and one for C that calls it.
@c public func add(_ a: Int, to b: Int) -> Int { return a + b }
@c(half_of) func half(_ n: Int32) -> Int32 { if n < 0 { return 0 }; return n / 2 }
@c private func hidden(_ p: UnsafeMutablePointer<Int>) { p.pointee += 1 }
@c @inline(never) @discardableResult public func count(n: UInt8) -> UInt8 { let m = n &+ 1; return m }
@_cdecl("old_add") public func oldAdd(_ a: Int, to b: Int) -> Int { return a + b }
@_cdecl("old_half") func oldHalf(_ n: Int32) -> Int32 { return n / 2 }
func calls(_ x: Int) -> Int {
  var n = add(x, to: 2)
  hidden(&n)
  count(n: 3)
  return n + Int(half(4)) + oldAdd(1, to: 2) + Int(oldHalf(8))
}
func value() -> (Int, Int) -> Int { return add }
func value2() -> (Int, Int) -> Int { return oldAdd }
func pointer() -> @convention(c) (Int32) -> Int32 { return half }
func pointer2() -> @convention(c) (Int32) -> Int32 { return oldHalf }
@inlinable public func inlined(_ n: UInt8) -> UInt8 { return count(n: n) }
func passed(_ f: (Int32) -> Int32) -> Int32 { return f(1) }
func passes() -> Int32 { return passed(half) }
@_extern(c, "outside") func outside(_ n: Int32) -> Int32
func value3(_ b: Bool) -> (Int32) -> Int32 { return b ? outside : half }
func value4() -> (UInt8) -> UInt8 { return count }
@inlinable public func shared() -> (UInt8) -> UInt8 { return count }
