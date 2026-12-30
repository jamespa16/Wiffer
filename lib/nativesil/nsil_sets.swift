// Sets of blocks, nodes and operands, and slabs for stacks: the Swift side of
// BridgedBasicBlockSet, BridgedNodeSet, BridgedOperandSet and BridgedContext.Slab.

/// One bit in every block, or every node, of a function (include/swift/SIL/
/// SILBitfield.h). Making a set and inserting are cheap, and nothing needs clearing:
/// a node remembers the ID of the last bitfield written to it, and bits of newer
/// bitfields count as zero.
///
/// Upstream limits a function to 32 nested sets and asserts; ours continue with a
/// hash set.
final class NsilBitfield {
  unowned(unsafe) let function: NsilFunctionNode
  private let id: UInt32
  private let bit: Int
  private let mask: UInt32
  private var parent: NsilBitfield?
  private var isReleased = false
  private var overflow: Set<UInt> = []

  init(_ f: NsilFunctionNode) {
    function = f
    parent = f.newestBitfield
    bit = (parent?.bit ?? -1) + 1
    mask = bit < 32 ? 1 << UInt32(bit) : 0
    id = f.currentBitfieldID
    f.currentBitfieldID += 1
    f.newestBitfield = self
  }

  /// Sets are normally freed in reverse order. One that isn't keeps its bit until all
  /// newer ones are gone.
  func release() {
    isReleased = true
    while let f = function.newestBitfield, f.isReleased {
      function.newestBitfield = f.parent
      f.parent = nil
    }
  }

  private func isSet(_ bits: UInt32, _ lastID: UInt32) -> Bool { id <= lastID && bits & mask != 0 }

  private func write(_ bits: inout UInt32, _ lastID: inout UInt32, _ on: Bool) {
    var clear = mask
    if id > lastID {
      // The enclosing sets that have not been written to yet either have stale bits.
      var p = parent
      while let f = p, f.id > lastID { clear |= f.mask; p = f.parent }
      lastID = id
    }
    bits = bits & ~clear | (on ? mask : 0)
  }

  func contains(node p: SwiftObject) -> Bool {
    if mask == 0 { return overflow.contains(UInt(bitPattern: p)) }
    let n = p.getAs(NsilValueNode.self)
    return isSet(n.setBits, n.setID)
  }
  func assign(node p: SwiftObject, _ on: Bool) -> Bool {
    if contains(node: p) == on { return false }
    if mask == 0 { if on { overflow.insert(UInt(bitPattern: p)) } else { overflow.remove(UInt(bitPattern: p)) }; return true }
    let n = p.getAs(NsilValueNode.self)
    write(&n.setBits, &n.setID, on)
    return true
  }
  func contains(block p: SwiftObject) -> Bool {
    if mask == 0 { return overflow.contains(UInt(bitPattern: p)) }
    let n = nsilBlock(p)
    return isSet(n.setBits, n.setID)
  }
  func assign(block p: SwiftObject, _ on: Bool) -> Bool {
    if contains(block: p) == on { return false }
    if mask == 0 { if on { overflow.insert(UInt(bitPattern: p)) } else { overflow.remove(UInt(bitPattern: p)) }; return true }
    let n = nsilBlock(p)
    write(&n.setBits, &n.setID, on)
    return true
  }
}

public struct BridgedBasicBlockSet {
  let set: Unmanaged<NsilBitfield>
  private var field: NsilBitfield { self.set.takeUnretainedValue() }
  public func contains(_ b: BridgedBasicBlock) -> Bool { field.contains(block: b.obj) }
  public func insert(_ b: BridgedBasicBlock) -> Bool { field.assign(block: b.obj, true) }
  public func erase(_ b: BridgedBasicBlock) { _ = field.assign(block: b.obj, false) }
  public func getFunction() -> BridgedFunction { BridgedFunction(obj: SwiftObject(field.function)) }
}

public struct BridgedNodeSet {
  let set: Unmanaged<NsilBitfield>
  private var field: NsilBitfield { self.set.takeUnretainedValue() }
  public func containsValue(_ v: BridgedValue) -> Bool { field.contains(node: v.obj) }
  public func insertValue(_ v: BridgedValue) -> Bool { field.assign(node: v.obj, true) }
  public func eraseValue(_ v: BridgedValue) { _ = field.assign(node: v.obj, false) }
  public func containsInstruction(_ i: BridgedInstruction) -> Bool { field.contains(node: i.obj) }
  public func insertInstruction(_ i: BridgedInstruction) -> Bool { field.assign(node: i.obj, true) }
  public func eraseInstruction(_ i: BridgedInstruction) { _ = field.assign(node: i.obj, false) }
  public func getFunction() -> BridgedFunction { BridgedFunction(obj: SwiftObject(field.function)) }
}

final class NsilOperandSetStorage {
  let function: SwiftObject
  var operands: Set<UInt> = []
  init(_ f: SwiftObject) { function = f }
}
public struct BridgedOperandSet {
  let set: Unmanaged<NsilOperandSetStorage>
  private func key(_ o: BridgedOperand) -> UInt { UInt(bitPattern: o.op) }
  public func contains(_ o: BridgedOperand) -> Bool { set.takeUnretainedValue().operands.contains(key(o)) }
  public func insert(_ o: BridgedOperand) -> Bool { set.takeUnretainedValue().operands.insert(key(o)).inserted }
  public func erase(_ o: BridgedOperand) { set.takeUnretainedValue().operands.remove(key(o)) }
  public func getFunction() -> BridgedFunction { BridgedFunction(obj: set.takeUnretainedValue().function) }
}

extension BridgedContext {
  public func allocBasicBlockSet() -> BridgedBasicBlockSet {
    BridgedBasicBlockSet(set: .passRetained(NsilBitfield(native.setFunction)))
  }
  public func freeBasicBlockSet(_ s: BridgedBasicBlockSet) {
    s.set.takeUnretainedValue().release()
    s.set.release()
  }
  public func allocNodeSet() -> BridgedNodeSet {
    BridgedNodeSet(set: .passRetained(NsilBitfield(native.setFunction)))
  }
  public func freeNodeSet(_ s: BridgedNodeSet) {
    s.set.takeUnretainedValue().release()
    s.set.release()
  }
  public func allocOperandSet() -> BridgedOperandSet {
    BridgedOperandSet(set: .passRetained(NsilOperandSetStorage(SwiftObject(native.setFunction))))
  }
  public func freeOperandSet(_ s: BridgedOperandSet) { s.set.release() }

  /// Fixed-size memory for `Stack`, in a doubly linked list. The links are in front of
  /// the data.
  public struct Slab {
    public var data: UnsafeMutableRawPointer?
    public init(_ data: UnsafeMutableRawPointer?) { self.data = data }
    static var headerSize: Int { 16 }
    public static func getCapacity() -> Int { 1008 }
    private func link(_ i: Int) -> UnsafeMutablePointer<UnsafeMutableRawPointer?> {
      (data! - Slab.headerSize).assumingMemoryBound(to: UnsafeMutableRawPointer?.self) + i
    }
    var nextLink: UnsafeMutablePointer<UnsafeMutableRawPointer?> { link(0) }
    var previousLink: UnsafeMutablePointer<UnsafeMutableRawPointer?> { link(1) }
    public func getNext() -> Slab { Slab(nextLink.pointee) }
    public func getPrevious() -> Slab { Slab(previousLink.pointee) }
  }

  /// `after`: a slab with null data for the first one.
  public func allocSlab(_ after: Slab) -> Slab {
    let raw: UnsafeMutableRawPointer
    if let p = native.freeSlabs.popLast() { raw = p } else {
      raw = .allocate(byteCount: Slab.getCapacity() + Slab.headerSize, alignment: 16)
    }
    native.liveSlabs += 1
    let s = Slab(raw + Slab.headerSize)
    s.previousLink.initialize(to: after.data)
    s.nextLink.initialize(to: nil)
    if after.data != nil {
      s.nextLink.pointee = after.nextLink.pointee
      if let n = after.nextLink.pointee { Slab(n).previousLink.pointee = s.data }
      after.nextLink.pointee = s.data
    }
    return s
  }
  /// Returns the previous slab.
  public func freeSlab(_ s: Slab) -> Slab {
    let prev = s.getPrevious(), next = s.getNext()
    if prev.data != nil { prev.nextLink.pointee = next.data }
    if next.data != nil { next.previousLink.pointee = prev.data }
    native.freeSlabs.append(s.data! - Slab.headerSize)
    native.liveSlabs -= 1
    return prev
  }
}
