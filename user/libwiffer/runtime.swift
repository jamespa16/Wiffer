// libwiffer: the Embedded Swift runtime hooks for user programs.
//
// The heap is the kernel's heap.swift, compiled into every program a second
// time (build.sh). It asks `pmm` for frames and takes `heapLock`; here
// those are shims: frames come from the map() syscall (allocated by the
// kernel on first touch; small runs from reused arenas, see UserFrames),
// and the lock is a no-op (processes are single-threaded). heap.swift's diagnostics print
// through puts/printHex/newline, which go to debug_write.

// MARK: heap.swift's environment

let frameSize = 4096

/// Runs of up to this many pages come from arenas and are reused, not unmapped.
let userFramesMaxRun = 16
/// Pages per arena (one map() region).
let userFramesArenaPages = 512

/// The heap's page source. Small runs (heap.swift's 16 KiB class chunks,
/// and its "large" blocks just over 2 KiB, such as layout boxes) are carved
/// from 2 MiB arenas, one map() region each, and a freed run goes on a free
/// list for its page count instead of back to the kernel. A map()/unmap()
/// pair per block was slow (a syscall, a demand fault, and the kernel's
/// region list grows with every mapping). Bigger runs map and unmap directly.
struct UserFrames {
    /// Free runs by page count (address of the first page, 0 = empty); the
    /// next link is the run's first word.
    var freeRuns = InlineArray<17, UInt>(repeating: 0)
    var arenaNext: UInt = 0
    var arenaEnd: UInt = 0

    /// `count` contiguous pages, as an address (never 0). Not zeroed.
    mutating func allocate(count: Int = 1) -> UInt? {
        guard count >= 1 && count <= userFramesMaxRun else { return mapPages(count) }
        let head = freeRuns[count]
        if head != 0 {
            freeRuns[count] = UnsafeMutablePointer<UInt>(bitPattern: head)!.pointee
            return head
        }
        let bytes = UInt(count * frameSize)
        if arenaEnd - arenaNext < bytes {
            // Keep the old arena's tail as a free run, then start a new arena.
            let left = Int((arenaEnd - arenaNext) / UInt(frameSize))
            if left > 0 { free(arenaNext, count: left) }
            arenaNext = 0; arenaEnd = 0
            guard let a = mapPages(userFramesArenaPages) else { return mapPages(count) }
            arenaNext = a
            arenaEnd = a + UInt(userFramesArenaPages * frameSize)
        }
        let r = arenaNext
        arenaNext += bytes
        return r
    }

    mutating func free(_ address: UInt, count: Int = 1) {
        guard count >= 1 && count <= userFramesMaxRun else {
            _ = sysUnmap(UInt64(address), UInt64(count * frameSize))
            return
        }
        UnsafeMutablePointer<UInt>(bitPattern: address)!.pointee = freeRuns[count]
        freeRuns[count] = address
    }

    private func mapPages(_ count: Int) -> UInt? {
        let r = sysMap(0, UInt64(count * frameSize), MapProt.read | MapProt.write)
        return r > 0 ? UInt(r) : nil
    }
}

var pmm = UserFrames()

struct UserHeapLock {
    mutating func acquireIRQ() -> UInt64 { 0 }
    mutating func releaseIRQ(_ flags: UInt64) {}
}

var heapLock = UserHeapLock()

/// The heap is out of memory: _swift_allocate returns nil, and the program
/// faults or traps on it (address 0 is unmapped in user space).
func heapAllocationFailed(_ size: UInt) -> UnsafeMutableRawPointer? { nil }

func puts(_ s: StaticString) {
    _ = wiffer_syscall(SyscallNumber.debugWrite, UInt64(UInt(bitPattern: s.utf8Start)), UInt64(s.utf8CodeUnitCount),
                       0, 0, 0, 0)
}

func newline() { puts("\n") }

func printHex(_ value: UInt64) {
    var bytes = InlineArray<18, UInt8>(repeating: 0x30)
    bytes[1] = 0x78
    for i in 0..<16 {
        let nibble = UInt8(truncatingIfNeeded: (value >> UInt64(60 - 4 * i)) & 0xF)
        bytes[2 + i] = nibble < 10 ? 0x30 + nibble : 0x61 + nibble - 10
    }
    withUnsafePointer(to: &bytes) { p in
        _ = wiffer_syscall(SyscallNumber.debugWrite, UInt64(UInt(bitPattern: p)), 18, 0, 0, 0, 0)
    }
}

// MARK: Embedded Swift hooks

@_cdecl("_swift_writeToStandardOutput")
public func swiftWriteToStandardOutput(_ chars: UnsafePointer<UInt8>?, _ count: UInt) -> UInt {
    guard let chars, count > 0 else { return 0 }
    let r = sysWrite(1, UnsafeRawPointer(chars), Int(count))
    return r > 0 ? UInt(r) : 0
}

@_cdecl("_swift_lockStandardOutput")
public func swiftLockStandardOutput() {}

@_cdecl("_swift_unlockStandardOutput")
public func swiftUnlockStandardOutput() {}

/// What stopped the program, on standard error; the caller traps afterwards. Only code that
/// wasn't optimized (-Onone) calls it.
@_cdecl("_swift_reportErrorAt")
public func swiftReportErrorAt(_ message: UnsafePointer<UInt8>?, _ count: Int, _ file: UnsafePointer<UInt8>?, _ fileCount: Int,
                               _ line: Int, _ flags: UInt64) {
    func put(_ p: UnsafePointer<UInt8>?, _ n: Int) { if let p, n > 0 { _ = sysWrite(2, p, n) } }
    func put(_ s: StaticString) { put(s.utf8Start, s.utf8CodeUnitCount) }
    put(file, fileCount)
    var digits = InlineArray<21, UInt8>(repeating: 0x3A), i = 20, n = UInt(bitPattern: line)
    repeat { i -= 1; digits[i] = 0x30 + UInt8(truncatingIfNeeded: n % 10); n /= 10 } while n != 0 && i > 1
    put(":")
    // Not a literal: one that others have, too, would move in programs that don't use this.
    digits[0] = 0x0A
    withUnsafePointer(to: &digits) {
        UnsafeRawPointer($0).withMemoryRebound(to: UInt8.self, capacity: 21) {
            put($0 + i, 21 - i)
            put(" Fatal error: ")
            put(message, count)
            put($0, 1)
        }
    }
}

/// Hasher's per-process seed: the TSC through splitmix64 (not
/// cryptographic; 8A's getrandom will be).
@_cdecl("_swift_generateRandomHashSeed")
public func swiftGenerateRandomHashSeed(_ buffer: UnsafeMutableRawPointer, _ count: Int) {
    var state = wiffer_rdtsc()
    let bytes = buffer.assumingMemoryBound(to: UInt8.self)
    var i = 0
    while i < count {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        for _ in 0..<8 where i < count {
            bytes[i] = UInt8(truncatingIfNeeded: z)
            z >>= 8
            i += 1
        }
    }
}

/// libm `ceil` (Dictionary and Set's capacity maths), as in the kernel.
@_cdecl("ceil")
public func wifferCeil(_ x: Double) -> Double {
    guard x.magnitude < 4_503_599_627_370_496.0 else { return x }
    let t = Double(Int64(x))
    let r = t < x ? t + 1 : t
    return r == 0 && x.sign == .minus ? -0.0 : r
}

// Phase 8H: the rest of the libm calls the browser's libraries reach
// (.rounded(), .truncatingRemainder, Float maths). Written without calling
// the Swift rounding methods, which would lower to these same symbols.

private func wifferTrunc(_ x: Double) -> Double {
    guard x.magnitude < 4_503_599_627_370_496.0 else { return x }
    let t = Double(Int64(x))
    return t == 0 && x.sign == .minus ? -0.0 : t
}

@_cdecl("trunc")
public func wifferTruncC(_ x: Double) -> Double { wifferTrunc(x) }

@_cdecl("floor")
public func wifferFloor(_ x: Double) -> Double {
    guard x.magnitude < 4_503_599_627_370_496.0 else { return x }
    let t = Double(Int64(x))
    return t > x ? t - 1 : (t == 0 && x.sign == .minus ? -0.0 : t)
}

/// Half away from zero.
@_cdecl("round")
public func wifferRound(_ x: Double) -> Double {
    guard x.magnitude < 4_503_599_627_370_496.0 else { return x }
    let t = wifferTrunc(x)
    let f = x - t
    if f >= 0.5 { return t + 1 }
    if f <= -0.5 { return t - 1 }
    return t
}

@_cdecl("fmod")
public func wifferFmodC(_ x: Double, _ y: Double) -> Double { wifferFmod(x, y) }

@_cdecl("ceilf")
public func wifferCeilf(_ x: Float) -> Float { Float(wifferCeil(Double(x))) }
@_cdecl("floorf")
public func wifferFloorf(_ x: Float) -> Float { Float(wifferFloor(Double(x))) }
@_cdecl("roundf")
public func wifferRoundf(_ x: Float) -> Float { Float(wifferRound(Double(x))) }
@_cdecl("truncf")
public func wifferTruncf(_ x: Float) -> Float { Float(wifferTrunc(Double(x))) }
@_cdecl("fmodf")
public func wifferFmodf(_ x: Float, _ y: Float) -> Float { Float(wifferFmod(Double(x), Double(y))) }

// libm.swift has these and `fmod`.
@_cdecl("fma")
public func wifferFMAC(_ x: Double, _ y: Double, _ z: Double) -> Double { wifferFMA(x, y, z) }
@_cdecl("fmaf")
public func wifferFMAfC(_ x: Float, _ y: Float, _ z: Float) -> Float { wifferFMAf(x, y, z) }

// MARK: free (Phase 9H)

/// The Embedded runtime frees some coroutine frames (yield-once accessors,
/// e.g. Dictionary's _modify in lib/js-dom) with libc's free; the memory came
/// from _swift_allocate, so hand it back to the same heap.
@_cdecl("free")
public func wifferFree(_ p: UnsafeMutableRawPointer?) {
    guard let p else { return }
    swiftDeallocate(p, 0, 0, 0)
}

// MARK: Allocation with a type

/// What a program that wasn't optimized (-Onone) allocates with a type's number: the same heap,
/// which has no use for the number.
@_cdecl("_swift_typedAllocate")
public func swiftTypedAllocate(_ size: UInt, _ alignment: UInt, _ flags: UInt64, _ type: UInt64) -> UnsafeMutableRawPointer? {
    swiftAllocate(alignment, size, flags)
}

@_cdecl("_swift_typedDeallocate")
public func swiftTypedDeallocate(_ p: UnsafeMutableRawPointer, _ size: UInt, _ alignment: UInt, _ flags: UInt64, _ type: UInt64) {
    swiftDeallocate(p, alignment, size, flags)
}

// MARK: Process entry and exit (start.S)

var wifferArgc = 0
var wifferArgv: UnsafePointer<UInt64>? = nil

/// Called by _start with the initial stack pointer (at argc).
@_cdecl("wiffer_init")
public func wifferInit(_ sp: UnsafePointer<UInt64>) {
    wifferArgc = Int(sp[0])
    wifferArgv = sp + 1
}

/// main returned (or Process.exit): end the process.
@_cdecl("wiffer_exit")
public func wifferExit(_ code: Int32) -> Never {
    _ = wiffer_syscall(SyscallNumber.exit, UInt64(bitPattern: Int64(code)), 0, 0, 0, 0, 0)
    while true { wiffer_fault_ud2() } // not reached
}
