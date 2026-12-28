// lib/nativesil: the public API of swiftc's Swift `SIL` module over storage of
// our own (SELF_HOST_ROADMAP.md SH5). README.md has the design.
//
// This file: the object base class (manual lifetime, immortal reference count)
// and the raw memory pools.

/// What a Swift object starts with. Bridged structs point to it.
public struct BridgedSwiftObject {
  var metadata: Int
  var refcount: Int
}

public typealias OptionalSwiftObject = UnsafeMutablePointer<BridgedSwiftObject>?

/// The base of every object that upstream allocates in C++ and marks
/// `@_semantics("arc.immortal")`: values, instructions, blocks, functions, types,
/// declarations. The compiler drops some retains and releases of such classes, but
/// not in pairs, so a reference count means nothing. `init` therefore sets the
/// runtime's immortal count, which makes the remaining ones do nothing, and
/// `nsilFree` destroys an object explicitly. There are no ARC cycles and there is
/// no recursion when a function is torn down. Not marked immortal itself: the
/// release in `nsilFree` must stay.
public class NsilObject {
  init() {
    // HeapObject.immortalRefCount in the Embedded runtime
    // (vendor/swift-stdlib/core/EmbeddedRuntime.swift).
    nsilHeader(self).pointee.refcount = 0xffff_ffff
  }
}

@inline(__always)
func nsilHeader(_ object: AnyObject) -> UnsafeMutablePointer<BridgedSwiftObject> {
  unsafeBitCast(object, to: UnsafeMutablePointer<BridgedSwiftObject>.self)
}

/// The count of an object with one reference: 1 in the Embedded runtime. The other one, which
/// tools/swallow/compile is linked with, has another, and after a release from 1 it runs the
/// deinit but keeps the memory.
let nsilFreshCount: Int = {
  let p = nsilFreshObject()
  defer { Unmanaged<NsilFresh>.fromOpaque(p).release() }
  return p.assumingMemoryBound(to: BridgedSwiftObject.self).pointee.refcount
}()
private final class NsilFresh {}
/// An object that has only the reference in the result: not inlined, so that whatever else the
/// compiler retains for a moment is over when it returns.
@inline(never) private func nsilFreshObject() -> UnsafeMutableRawPointer { Unmanaged.passRetained(NsilFresh()).toOpaque() }

/// Runs the object's deinit (which releases its stored Swift arrays and strings)
/// and frees it. The caller must hold no reference to it, only raw pointers.
@inline(never)
func nsilFree(_ object: UnsafeMutablePointer<BridgedSwiftObject>) {
  object.pointee.refcount = nsilFreshCount
  Unmanaged<NsilObject>.fromOpaque(UnsafeRawPointer(object)).release()
}

/// What a chunk leaves of its power of two for the allocator: Wiffer's heap.swift puts 16 bytes in
/// front of a block and gives a large one whole pages, five instead of four for 16 KiB.
let nsilChunkRoom = 16

/// A bump allocator that frees everything at once. For names and other small data
/// that lives as long as its context.
struct NsilArena {
  private var chunks: [UnsafeMutableRawPointer] = []
  private var next: UnsafeMutableRawPointer? = nil
  private var left = 0
  private(set) var allocated = 0

  mutating func allocate(_ size: Int) -> UnsafeMutableRawPointer {
    let need = (max(size, 1) + 15) & ~15
    if need > left {
      let chunk = max(need, 16384 - nsilChunkRoom)
      let p = UnsafeMutableRawPointer.allocate(byteCount: chunk, alignment: 16)
      chunks.append(p)
      allocated += chunk
      next = p
      left = chunk
    }
    let result = next!
    next = result + need
    left -= need
    return result
  }

  mutating func freeAll() {
    for c in chunks { c.deallocate() }
    chunks = []
    next = nil
    left = 0
    allocated = 0
  }
}

/// Fixed-size cells with one free list per element count, for operand and
/// successor arrays. Cells are contiguous, which `OperandArray` relies on.
struct NsilArrayPool<Element> {
  private static var classes: Int { 16 }
  private var chunks: [UnsafeMutablePointer<Element>] = []
  private var next: UnsafeMutablePointer<Element>? = nil
  private var left = 0
  private var free: [UnsafeMutableRawPointer?]
  private(set) var allocated = 0

  init() { free = [UnsafeMutableRawPointer?](repeating: nil, count: NsilArrayPool.classes + 1) }

  mutating func allocate(_ count: Int) -> UnsafeMutablePointer<Element> {
    if count > NsilArrayPool.classes {
      allocated += count * MemoryLayout<Element>.stride
      return .allocate(capacity: count)
    }
    if let cell = free[count] {
      free[count] = cell.load(as: UnsafeMutableRawPointer?.self)
      return cell.assumingMemoryBound(to: Element.self)
    }
    if left < count {
      let chunk = 512 - (nsilChunkRoom + MemoryLayout<Element>.stride - 1) / MemoryLayout<Element>.stride
      next = .allocate(capacity: chunk)
      chunks.append(next!)
      allocated += chunk * MemoryLayout<Element>.stride
      left = chunk
    }
    let result = next!
    next = result + count
    left -= count
    return result
  }

  mutating func deallocate(_ p: UnsafeMutablePointer<Element>, _ count: Int) {
    if count > NsilArrayPool.classes {
      allocated -= count * MemoryLayout<Element>.stride
      p.deallocate()
      return
    }
    let raw = UnsafeMutableRawPointer(p)
    raw.storeBytes(of: free[count], as: UnsafeMutableRawPointer?.self)
    free[count] = raw
  }

  /// Frees the chunks. Arrays larger than a size class are freed by `deallocate`.
  mutating func freeAll() {
    for c in chunks { c.deallocate() }
    chunks = []
    next = nil
    left = 0
    allocated = 0
    for i in 0 ..< free.count { free[i] = nil }
  }
}

/// FNV-1a over words, for the interning tables.
struct NsilHash {
  private(set) var value: UInt64 = 0xcbf2_9ce4_8422_2325
  mutating func add(_ x: Int) {
    value = (value ^ UInt64(bitPattern: Int64(x))) &* 0x100_0000_01b3
    value ^= value >> 29
  }
  mutating func add(_ p: UnsafeMutableRawPointer?) { add(Int(bitPattern: p)) }
  mutating func add(_ s: BridgedStringRef) {
    for i in 0 ..< s.count { value = (value ^ UInt64(s.data![i])) &* 0x100_0000_01b3 }
    value ^= value >> 29
  }
}

/// An open-addressing set of raw pointers with externally supplied hashes.
struct NsilInternTable {
  private var hashes: [UInt64] = []
  private var slots: [UnsafeMutableRawPointer?] = []
  private(set) var count = 0

  func find(_ hash: UInt64, _ matches: (UnsafeMutableRawPointer) -> Bool) -> UnsafeMutableRawPointer? {
    if slots.isEmpty { return nil }
    let mask = slots.count - 1
    var i = Int(truncatingIfNeeded: hash) & mask
    while let p = slots[i] {
      if hashes[i] == hash && matches(p) { return p }
      i = (i + 1) & mask
    }
    return nil
  }

  /// Adds a pointer that `find` did not find.
  mutating func insert(_ hash: UInt64, _ p: UnsafeMutableRawPointer) {
    if (count + 1) * 4 > slots.count * 3 { grow() }
    place(hash, p)
    count += 1
  }

  private mutating func place(_ hash: UInt64, _ p: UnsafeMutableRawPointer) {
    let mask = slots.count - 1
    var i = Int(truncatingIfNeeded: hash) & mask
    while slots[i] != nil { i = (i + 1) & mask }
    slots[i] = p
    hashes[i] = hash
  }

  private mutating func grow() {
    let oldSlots = slots, oldHashes = hashes
    let n = max(64, oldSlots.count * 2)
    slots = [UnsafeMutableRawPointer?](repeating: nil, count: n)
    hashes = [UInt64](repeating: 0, count: n)
    for i in 0 ..< oldSlots.count {
      if let p = oldSlots[i] { place(oldHashes[i], p) }
    }
  }

  func forEach(_ body: (UnsafeMutableRawPointer) -> ()) {
    for s in slots { if let s { body(s) } }
  }
}
