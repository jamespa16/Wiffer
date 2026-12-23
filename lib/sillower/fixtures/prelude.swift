// Instead of libwiffer for the programs in tools/swallow/silroute/answers: what they say
// goes to a page at a fixed address (SilLowerTests.swift), which starts with its length and argc.

let page = UnsafeMutablePointer<UInt64>(bitPattern: 0x1_0080_0000)!
var wifferArgc: Int { Int(page[1]) }
@inline(never) func put(_ c: UInt8) {
    let n = Int(page[0])
    UnsafeMutablePointer<UInt8>(bitPattern: 0x1_0080_0010)![n] = c
    page[0] = UInt64(n + 1)
}
func puts(_ s: StaticString) { let p = s.utf8Start; for i in 0 ..< s.utf8CodeUnitCount { put(p[i]) } }
func newline() { put(10) }
@inline(never) func printHex(_ v: UInt64) {
    puts("0x")
    for i in 0 ..< 16 { let d = UInt8(truncatingIfNeeded: v >> UInt64(60 - 4 * i)) & 15; put(d < 10 ? 48 + d : 87 + d) }
}

// What start.S and libwiffer have, as far as these programs come to it. trim.py keeps them.
@_cdecl("memcpy")
public func preludeCopy(_ to: UnsafeMutableRawPointer, _ from: UnsafeRawPointer, _ n: Int) -> UnsafeMutableRawPointer {
    var i = 0
    while i < n { to.storeBytes(of: from.load(fromByteOffset: i, as: UInt8.self), toByteOffset: i, as: UInt8.self); i += 1 }
    return to
}
@_cdecl("memmove")
public func preludeMove(_ to: UnsafeMutableRawPointer, _ from: UnsafeRawPointer, _ n: Int) -> UnsafeMutableRawPointer {
    if UInt(bitPattern: to) <= UInt(bitPattern: from) { return preludeCopy(to, from, n) }
    var i = n
    while i > 0 { i -= 1; to.storeBytes(of: from.load(fromByteOffset: i, as: UInt8.self), toByteOffset: i, as: UInt8.self) }
    return to
}
@_cdecl("memset")
public func preludeFill(_ to: UnsafeMutableRawPointer, _ v: Int32, _ n: Int) -> UnsafeMutableRawPointer {
    var i = 0
    while i < n { to.storeBytes(of: UInt8(truncatingIfNeeded: v), toByteOffset: i, as: UInt8.self); i += 1 }
    return to
}
@_cdecl("trunc")
public func preludeTrunc(_ x: Double) -> Double {
    if !(x.magnitude < 0x1p52) { return x }
    let t = Double(Int64(x))
    return t == 0 && x.sign == .minus ? -0.0 : t
}
@_cdecl("_swift_reportErrorAt")
public func preludeReport(_ a: UnsafePointer<UInt8>?, _ b: Int, _ c: UnsafePointer<UInt8>?, _ d: Int, _ e: Int, _ f: UInt64) {}
@_cdecl("swift_once")
public func preludeOnce(_ token: UnsafeMutablePointer<Int>, _ f: @convention(c) (UnsafeMutableRawPointer?) -> Void, _ context: UnsafeMutableRawPointer?) {
    if token.pointee == -1 { return }
    f(context)
    token.pointee = -1
}
struct PreludeHeap { var liveCount = 0, next: UInt = 0x1_0100_0000 }
var heap = PreludeHeap()
/// Freed memory is overwritten and not used again: whoever comes too late finds that.
@_cdecl("_swift_allocate")
public func preludeAllocate(_ alignment: UInt, _ size: UInt, _ flags: UInt64) -> UnsafeMutableRawPointer? {
    let at = (heap.next + 15) & ~15
    heap.next = at + size; heap.liveCount += 1
    return UnsafeMutableRawPointer(bitPattern: at)
}
@_cdecl("_swift_deallocate")
public func preludeDeallocate(_ p: UnsafeMutableRawPointer, _ alignment: UInt, _ size: UInt, _ flags: UInt64) {
    heap.liveCount -= 1
    var i = 0
    while i < Int(size) { p.storeBytes(of: 0xDD, toByteOffset: i, as: UInt8.self); i += 1 }
}
@_cdecl("_swift_typedDeallocate")
public func preludeTypedDeallocate(_ p: UnsafeMutableRawPointer, _ alignment: UInt, _ size: UInt, _ flags: UInt64, _ type: UInt64) { preludeDeallocate(p, alignment, size, flags) }
@_cdecl("_swift_writeToStandardOutput")
public func preludeWrite(_ p: UnsafePointer<UInt8>?, _ n: Int) -> Int32 { 0 }
@_cdecl("_swift_lockStandardOutput")
public func preludeLock() {}
@_cdecl("_swift_unlockStandardOutput")
public func preludeUnlock() {}
/// For the hash of a key path's captured arguments; the same every time.
@_cdecl("_swift_generateRandomHashSeed")
public func preludeSeed(_ buffer: UnsafeMutableRawPointer, _ count: Int) { for k in 0 ..< count { buffer.storeBytes(of: 7, toByteOffset: k, as: UInt8.self) } }
