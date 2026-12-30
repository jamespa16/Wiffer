// The freestanding runtime the compiler may call: memcpy, memset, memmove and
// memcmp (formerly boot.c). Loops over 32 bytes, then 8, then single bytes;
// x86 has no trouble with words at odd addresses. LLVM's loop-idiom pass would
// turn a plain copy or fill loop back into a call to the function it is in
// (a @_cdecl thunk is a different function from the loop's, so the pass's
// "don't idiom-ise memcpy/memset themselves" check does not apply). The
// accesses are therefore volatile (Machine.mmio*): never a library call,
// never vectorised, which also keeps xmm out of code that runs before SSE is
// enabled. Checked against byte loops in the selftest (memmoveTests).

/// From the lowest address up: right as long as `dst` isn't inside the source.
@inline(__always)
private func copyUp(_ dst: UnsafeMutableRawPointer, _ src: UnsafeRawPointer, _ n: Int) {
    var i = 0
    while n &- i >= 32 {
        // All four are read before the first is written: they may overlap.
        let a = Machine.mmioRead64(src + i), b = Machine.mmioRead64(src + (i &+ 8))
        let c = Machine.mmioRead64(src + (i &+ 16)), d = Machine.mmioRead64(src + (i &+ 24))
        Machine.mmioWrite64(dst + i, a); Machine.mmioWrite64(dst + (i &+ 8), b)
        Machine.mmioWrite64(dst + (i &+ 16), c); Machine.mmioWrite64(dst + (i &+ 24), d)
        i &+= 32
    }
    while n &- i >= 8 { Machine.mmioWrite64(dst + i, Machine.mmioRead64(src + i)); i &+= 8 }
    while i < n { Machine.mmioWrite8(dst + i, Machine.mmioRead8(src + i)); i &+= 1 }
}

/// From the highest address down, for a `dst` inside the source.
@inline(__always)
private func copyDown(_ dst: UnsafeMutableRawPointer, _ src: UnsafeRawPointer, _ n: Int) {
    var i = n
    while i >= 32 {
        i &-= 32
        let a = Machine.mmioRead64(src + i), b = Machine.mmioRead64(src + (i &+ 8))
        let c = Machine.mmioRead64(src + (i &+ 16)), d = Machine.mmioRead64(src + (i &+ 24))
        Machine.mmioWrite64(dst + (i &+ 24), d); Machine.mmioWrite64(dst + (i &+ 16), c)
        Machine.mmioWrite64(dst + (i &+ 8), b); Machine.mmioWrite64(dst + i, a)
    }
    while i >= 8 { i &-= 8; Machine.mmioWrite64(dst + i, Machine.mmioRead64(src + i)) }
    while i > 0 { i &-= 1; Machine.mmioWrite8(dst + i, Machine.mmioRead8(src + i)) }
}

@_cdecl("memcpy")
public func wifferMemcpy(_ dst: UnsafeMutableRawPointer, _ src: UnsafeRawPointer, _ n: Int) -> UnsafeMutableRawPointer {
    copyUp(dst, src, n)
    return dst
}

@_cdecl("memset")
public func wifferMemset(_ dst: UnsafeMutableRawPointer, _ c: Int32, _ n: Int) -> UnsafeMutableRawPointer {
    let b = UInt8(truncatingIfNeeded: c), w = UInt64(b) &* 0x0101_0101_0101_0101
    var i = 0
    while n &- i >= 32 {
        Machine.mmioWrite64(dst + i, w); Machine.mmioWrite64(dst + (i &+ 8), w)
        Machine.mmioWrite64(dst + (i &+ 16), w); Machine.mmioWrite64(dst + (i &+ 24), w)
        i &+= 32
    }
    while n &- i >= 8 { Machine.mmioWrite64(dst + i, w); i &+= 8 }
    while i < n { Machine.mmioWrite8(dst + i, b); i &+= 1 }
    return dst
}

@_cdecl("memmove")
public func wifferMemmove(_ dst: UnsafeMutableRawPointer, _ src: UnsafeRawPointer, _ n: Int) -> UnsafeMutableRawPointer {
    // Below the source this difference wraps to a large number.
    if UInt(bitPattern: dst) &- UInt(bitPattern: src) >= UInt(bitPattern: n) { copyUp(dst, src, n) } else { copyDown(dst, src, n) }
    return dst
}

@_cdecl("memcmp")
public func wifferMemcmp(_ a: UnsafeRawPointer, _ b: UnsafeRawPointer, _ n: Int) -> Int32 {
    var i = 0
    while n &- i >= 8, Machine.mmioRead64(a + i) == Machine.mmioRead64(b + i) { i &+= 8 }
    while i < n {
        let x = Machine.mmioRead8(a + i), y = Machine.mmioRead8(b + i)
        if x != y { return x < y ? -1 : 1 }
        i &+= 1
    }
    return 0
}
