// The freestanding runtime the compiler may call: memcpy, memset, memmove and
// memcmp (formerly boot.c). Plain byte loops. LLVM's loop-idiom pass would
// turn a plain copy or fill loop back into a call to the function it is in
// (a @_cdecl thunk is a different function from the loop's, so the pass's
// "don't idiom-ise memcpy/memset themselves" check does not apply). The
// accesses are therefore volatile (Machine.mmio*): never a library call,
// never vectorised, which also keeps xmm out of code that runs before SSE is
// enabled.

@_cdecl("memcpy")
public func wifferMemcpy(_ dst: UnsafeMutableRawPointer, _ src: UnsafeRawPointer, _ n: Int) -> UnsafeMutableRawPointer {
    var i = 0
    while i < n { Machine.mmioWrite8(dst + i, Machine.mmioRead8(src + i)); i &+= 1 }
    return dst
}

@_cdecl("memset")
public func wifferMemset(_ dst: UnsafeMutableRawPointer, _ c: Int32, _ n: Int) -> UnsafeMutableRawPointer {
    let b = UInt8(truncatingIfNeeded: c)
    var i = 0
    while i < n { Machine.mmioWrite8(dst + i, b); i &+= 1 }
    return dst
}

@_cdecl("memmove")
public func wifferMemmove(_ dst: UnsafeMutableRawPointer, _ src: UnsafeRawPointer, _ n: Int) -> UnsafeMutableRawPointer {
    if UInt(bitPattern: dst) < UInt(bitPattern: src) {
        var i = 0
        while i < n { Machine.mmioWrite8(dst + i, Machine.mmioRead8(src + i)); i &+= 1 }
    } else {
        var i = n
        while i > 0 { Machine.mmioWrite8(dst + (i &- 1), Machine.mmioRead8(src + (i &- 1))); i &-= 1 }
    }
    return dst
}

@_cdecl("memcmp")
public func wifferMemcmp(_ a: UnsafeRawPointer, _ b: UnsafeRawPointer, _ n: Int) -> Int32 {
    var i = 0
    while i < n {
        let x = Machine.mmioRead8(a + i), y = Machine.mmioRead8(b + i)
        if x != y { return x < y ? -1 : 1 }
        i &+= 1
    }
    return 0
}
