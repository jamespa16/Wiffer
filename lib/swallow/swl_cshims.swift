// Swift stand-ins for swift-syntax's _SwiftSyntaxCShims (Atomics.h,
// PlatformMutex.h): the same names, so the vendored sources need no edits at
// the call sites. Swallow is single-threaded, so atomics are plain loads and
// stores and the mutex does nothing. Do not share a syntax tree between
// threads: its layout buffers are filled in lazily behind this "mutex".

struct AtomicPointer {
    var value: UnsafeRawPointer?
}

@inline(__always)
func swiftsyntax_atomic_pointer_get(_ atomic: UnsafePointer<AtomicPointer>) -> UnsafeRawPointer? {
    atomic.pointee.value
}

@inline(__always)
func swiftsyntax_atomic_pointer_set(_ atomic: UnsafeMutablePointer<AtomicPointer>, _ newValue: UnsafeRawPointer?) {
    atomic.pointee.value = newValue
}

// Only used when RawSyntaxArena's assertions are on (DEBUG or
// SWIFTSYNTAX_ENABLE_ASSERTIONS).
struct AtomicBool {
    var value: Bool
}

func swiftsyntax_atomic_bool_create(_ initialValue: Bool) -> UnsafeMutablePointer<AtomicBool> {
    let p = UnsafeMutablePointer<AtomicBool>.allocate(capacity: 1)
    p.initialize(to: AtomicBool(value: initialValue))
    return p
}

func swiftsyntax_atomic_bool_get(_ atomic: UnsafeMutablePointer<AtomicBool>) -> Bool { atomic.pointee.value }

func swiftsyntax_atomic_bool_set(_ atomic: UnsafeMutablePointer<AtomicBool>, _ newValue: Bool) {
    atomic.pointee.value = newValue
}

func swiftsyntax_atomic_bool_destroy(_ atomic: UnsafeMutablePointer<AtomicBool>) { atomic.deallocate() }

struct PlatformMutex {
    var opaque: UnsafeMutableRawPointer?

    static func create() -> PlatformMutex { PlatformMutex(opaque: nil) }
    func lock() {}
    func unlock() {}
    func destroy() {}
}
