// Storage of values, operands, instructions and blocks: what SILInstruction,
// SILValue, Operand, SILSuccessor and SILBasicBlock are upstream. The vendored
// classes (Instruction, Argument, BasicBlock) derive from the nodes here.
//
// An instruction takes 128 bytes, plus 32 per operand, 32 per successor, and an
// `extra` object for the kinds that need one.

enum NsilNodeKind: UInt8 {
  case instruction, singleValueInstruction, argument, functionArgument, multiValueResult, undef, placeholder
}

/// Everything that a NodeSet can contain: values and instructions.
@_semantics("arc.immortal")
public class NsilValueNode: NsilObject {
  final var nodeKind = NsilNodeKind.instruction
  /// BridgedValue.Ownership of arguments, undef, and forwarding instructions.
  final var storedOwnership = BridgedValue.Ownership.None
  /// The instruction kind; meaningless in other nodes.
  final var nsilKind = NsilInstKind.unreachableInst
  /// A debug_value has used it at some time: spares a search through all uses.
  final var hadDebugUse = false
  final var flags = NsilNodeFlags()
  final var firstUse: UnsafeMutablePointer<NsilOperand>? = nil
  final var nsilValueType = BridgedType()
  // SILNode::customBits and lastInitializedBitfieldID: nsil_sets.swift.
  final var setBits: UInt32 = 0
  final var setID: UInt32 = 0

  /// ValueBase::unsafelyEliminateMoveOnlyWrapper. True if the type had one.
  public final func nsilRemoveWrapper() -> Bool {
    let new = nsilValueType.nsilWithoutWrapper
    if new.opaqueValue == nsilValueType.opaqueValue { return false }
    nsilValueType = new
    return true
  }
}

/// Bits 0-7 are common to all nodes; the others belong to the instruction kind
/// (nsil_inst_bridge.swift) or the argument.
struct NsilNodeFlags {
  var bits: UInt32 = 0

  subscript(_ bit: Int) -> Bool {
    get { bits >> UInt32(bit) & 1 != 0 }
    set { if newValue { bits |= 1 << UInt32(bit) } else { bits &= ~(1 << UInt32(bit)) } }
  }
  /// A small number in bits `at ..< at + width`.
  subscript(at at: Int, width width: Int) -> Int {
    get { Int(bits >> UInt32(at)) & (1 << width - 1) }
    set {
      let mask = UInt32(1 << width - 1) << UInt32(at)
      bits = bits & ~mask | UInt32(truncatingIfNeeded: newValue) << UInt32(at) & mask
    }
  }
  var isDeleted: Bool { get { self[0] } set { self[0] = newValue } }
  var isNonAtomic: Bool { get { self[1] } set { self[1] = newValue } }
}

/// Arguments, results of multi-value instructions, undef and placeholders.
public class NsilOwnedValueNode: NsilValueNode {
  /// The block, the instruction or the function.
  final var owner: SwiftObject? = nil
  final var nsilIndex = 0          // of a result
  final var nsilDecl: OptionalSwiftObject = nil
}

struct NsilOperand {
  var value: SwiftObject?       // nil: deleted. The list pointers stay valid then.
  var nextUse: UnsafeMutablePointer<NsilOperand>?
  var previousUse: UnsafeMutablePointer<NsilOperand>?
  var user: SwiftObject
}

extension UnsafeMutablePointer where Pointee == NsilOperand {
  /// Adds the operand to the front of the value's use list.
  func link(to value: SwiftObject) {
    let v = value.getAs(NsilValueNode.self)
    pointee.value = value
    pointee.previousUse = nil
    pointee.nextUse = v.firstUse
    v.firstUse?.pointee.previousUse = self
    v.firstUse = self
    if nsilInst(pointee.user).nsilKind == .debugValueInst { v.hadDebugUse = true }
  }
  /// Removes it. `nextUse` stays, so that an iteration over the uses which stands at
  /// this operand can go on.
  func unlink() {
    guard let value = pointee.value else { return }
    if let p = pointee.previousUse { p.pointee.nextUse = pointee.nextUse } else {
      value.getAs(NsilValueNode.self).firstUse = pointee.nextUse
    }
    pointee.nextUse?.pointee.previousUse = pointee.previousUse
    pointee.previousUse = nil
    pointee.value = nil
  }
}

struct NsilSuccessor {
  var target: SwiftObject?
  var next: UnsafeMutablePointer<NsilSuccessor>?       // the next predecessor of `target`
  var previous: UnsafeMutablePointer<NsilSuccessor>?
  var terminator: SwiftObject
}

extension UnsafeMutablePointer where Pointee == NsilSuccessor {
  func link(to target: SwiftObject) {
    let b = target.getAs(NsilBlockNode.self)
    pointee.target = target
    pointee.previous = nil
    pointee.next = b.firstPred
    b.firstPred?.pointee.previous = self
    b.firstPred = self
  }
  func unlink() {
    guard let target = pointee.target else { return }
    if let p = pointee.previous { p.pointee.next = pointee.next } else {
      target.getAs(NsilBlockNode.self).firstPred = pointee.next
    }
    pointee.next?.pointee.previous = pointee.previous
    pointee.previous = nil
    pointee.next = nil
    pointee.target = nil
  }
}

/// A source location (56 bits, the client's encoding, or a pointer to a file name,
/// line and column), its kind, and the debug scope.
struct NsilLocation: Equatable {
  var bits: UInt64 = 0
  var scope: UnsafeMutablePointer<BridgedSwiftObject>? = nil

  enum Kind: Int { case regular, `return`, implicitReturn, inlined, cleanup, artificialUnreachable }
  private func flag(_ i: UInt64) -> Bool { bits >> i & 1 != 0 }
  private mutating func set(_ i: UInt64, _ v: Bool) { bits = v ? bits | 1 << i : bits & ~(1 << i) }

  var source: UInt64 {
    get { bits & (1 << 56 - 1) }
    set { bits = bits & ~(1 << 56 - 1) | newValue & (1 << 56 - 1) }
  }
  var kind: Kind {
    get { Kind(rawValue: Int(bits >> 56 & 7)) ?? .regular }
    set { bits = bits & ~(7 << 56) | UInt64(newValue.rawValue) << 56 }
  }
  var isAutoGenerated: Bool { get { flag(59) } set { set(59, newValue) } }
  var isInPrologue: Bool { get { flag(60) } set { set(60, newValue) } }
  var isFileName: Bool { get { flag(61) } set { set(61, newValue) } }
  /// What stands in the source, where a diagnostic depends on it.
  enum Node: UInt64 {
    case other
    /// The expression is a closure; the statement is a return or throw.
    case closure
    case `defer`, assignment
  }
  var node: Node {
    get { Node(rawValue: bits >> 62)! }
    set { bits = bits & (1 << 62 - 1) | newValue.rawValue << 62 }
  }
  var isClosure: Bool { get { node == .closure } set { node = newValue ? .closure : .other } }
}

/// The parts that only some instructions have. Subclasses: nsil_inst_bridge.swift.
class NsilInstExtra {
  // TermInst
  final var successors: UnsafeMutablePointer<NsilSuccessor>? = nil
  final var numSuccessors = 0
  // MultipleValueInstruction
  final var results: [SwiftObject] = []
  /// What the text form has and no part of the API can give back.
  final var attributes: [BridgedStringRef] = []
}

public class NsilInstNode: NsilValueNode {
  final var nsilNext: SwiftObject? = nil
  final var nsilPrevious: SwiftObject? = nil
  final var parent: SwiftObject? = nil        // the block
  final var nsilOperands: UnsafeMutablePointer<NsilOperand>? = nil
  final var numOperands: Int32 = 0            // with the type-dependent ones, which come last
  final var numTypeDependent: Int32 = 0
  final var order: Int32 = 0                  // increasing within the block, or 0: not assigned
  final var small: Int32 = 0                  // a second payload
  final var nsilLocation = NsilLocation()
  final var nsilPayload = 0
  final var extra: NsilInstExtra? = nil
}

@_semantics("arc.immortal")
public class NsilBlockNode: NsilObject {
  final var nsilNext: SwiftObject? = nil
  final var nsilPrevious: SwiftObject? = nil
  /// The function, or the global variable that this initialises.
  final var parent: SwiftObject? = nil
  final var isInGlobal = false
  final var isDebugReconstruction = false
  final var hasOrder = false                  // every instruction has a valid `order`
  final var first: SwiftObject? = nil
  final var last: SwiftObject? = nil
  final var nsilArguments: [SwiftObject] = []
  final var firstPred: UnsafeMutablePointer<NsilSuccessor>? = nil
  final var setBits: UInt32 = 0
  final var setID: UInt32 = 0
  /// Different for all blocks that the function has had, and below its `blockNumbers`:
  /// analyses index arrays with it. Not the position.
  final var nsilNumber: Int32 = 0
}

@inline(__always) func nsilInst(_ p: SwiftObject) -> NsilInstNode { p.getAs(NsilInstNode.self) }
@inline(__always) func nsilBlock(_ p: SwiftObject) -> NsilBlockNode { p.getAs(NsilBlockNode.self) }

extension NsilModule {
  // MARK: Instructions

  /// A new instruction that is in no block. `types` are the results' types; the
  /// number must fit the kind.
  func makeInst(_ kind: NsilInstKind, _ loc: NsilLocation, operands: [SwiftObject], typeDependent: [SwiftObject] = [],
                type: BridgedType = BridgedType(), extra: NsilInstExtra? = nil) -> SwiftObject {
    let inst = kind.allocate()
    let p = SwiftObject(inst)
    let n = nsilInst(p)
    n.nsilKind = kind
    n.nsilLocation = loc
    n.nsilValueType = type
    n.extra = extra
    if kind.category == .single { n.nodeKind = .singleValueInstruction }
    if kind.category == .term { n.extra = extra ?? NsilInstExtra() }
    let count = operands.count + typeDependent.count
    if count > 0 {
      let ops = operandPool.allocate(count)
      n.nsilOperands = ops
      n.numOperands = Int32(count)
      n.numTypeDependent = Int32(typeDependent.count)
      // In upstream's order: of a value used twice, the last operand is the first use.
      for i in 0 ..< count {
        (ops + i).initialize(to: NsilOperand(value: nil, nextUse: nil, previousUse: nil, user: p))
        (ops + i).link(to: i < operands.count ? operands[i] : typeDependent[i - operands.count])
      }
    }
    liveInstructions += 1
    return p
  }

  func setResults(_ p: SwiftObject, _ types: [BridgedType]) {
    let n = nsilInst(p)
    if n.extra == nil { n.extra = NsilInstExtra() }
    n.extra!.results = types.enumerated().map { i, t in
      let r = MultipleValueInstructionResult()
      r.nodeKind = .multiValueResult
      r.owner = p
      r.nsilIndex = i
      r.nsilValueType = t
      return SwiftObject(r)
    }
  }

  func setSuccessors(_ p: SwiftObject, _ targets: [SwiftObject]) {
    if targets.isEmpty { return }
    let e = nsilInst(p).extra!
    let s = successorPool.allocate(targets.count)
    e.successors = s
    e.numSuccessors = targets.count
    for i in 0 ..< targets.count {
      (s + i).initialize(to: NsilSuccessor(target: nil, next: nil, previous: nil, terminator: p))
      (s + i).link(to: targets[i])
    }
  }

  /// Replaces the operand array. The instruction must not be in the middle of an
  /// iteration over its operands.
  func setOperands(_ p: SwiftObject, _ operands: [SwiftObject], typeDependent: [SwiftObject]) {
    let n = nsilInst(p)
    freeOperands(n)
    let count = operands.count + typeDependent.count
    n.numOperands = Int32(count)
    n.numTypeDependent = Int32(typeDependent.count)
    if count == 0 { return }
    let ops = operandPool.allocate(count)
    n.nsilOperands = ops
    for i in 0 ..< count {
      (ops + i).initialize(to: NsilOperand(value: nil, nextUse: nil, previousUse: nil, user: p))
      (ops + i).link(to: i < operands.count ? operands[i] : typeDependent[i - operands.count])
    }
  }

  private func freeOperands(_ n: NsilInstNode) {
    guard let ops = n.nsilOperands else { return }
    for i in 0 ..< Int(n.numOperands) { (ops + i).unlink() }
    deletedOperands.append((ops, Int(n.numOperands)))   // a pass may still hold one of them
    n.nsilOperands = nil
    n.numOperands = 0
  }

  /// Unlinks an instruction from everything it refers to and is in, and keeps the
  /// memory until `flushDeleted`: a pass may still hold it.
  func eraseInst(_ p: SwiftObject) {
    let n = nsilInst(p)
    if n.flags.isDeleted { return }
    if let l = callLog, n.nsilKind.isFullApply { l.erase(p, n) }
    dropReferences(n)
    noteDeleted(in: n.parent, isBlock: false)
    removeFromBlock(p, keepLinks: true)
    n.flags.isDeleted = true
    deleted.append(p)
    liveInstructions -= 1
  }

  /// Drops operands, successors and referenced functions.
  func dropReferences(_ n: NsilInstNode) {
    if let ops = n.nsilOperands { for i in 0 ..< Int(n.numOperands) { (ops + i).unlink() } }
    if let e = n.extra, let s = e.successors { for i in 0 ..< e.numSuccessors { (s + i).unlink() } }
    n.dropReferencedFunctions()
    if let b = n.debugExtra?.block {
      var i = nsilBlock(b).first
      while let q = i { dropReferences(nsilInst(q)); i = nsilInst(q).nsilNext }
    }
  }

  /// Frees the memory. All references must have been dropped; nothing may use it.
  func freeInst(_ p: SwiftObject) {
    // `n` is only a pointer here: nothing may retain it across the free.
    do {
      let n = nsilInst(p)
      if let ops = n.nsilOperands { operandPool.deallocate(ops, Int(n.numOperands)) }
      if let e = n.extra {
        if let s = e.successors { successorPool.deallocate(s, e.numSuccessors) }
        for r in e.results { nsilFree(r) }
        if let env = n.detail?.environment, archetypes[env.id] == p { archetypes[env.id] = nil }
        if let d = e as? NsilDebugExtra, let b = d.block { freeBlocks(b) }
      }
    }
    nsilFree(p)
  }

  /// Frees deleted instructions, blocks and arguments. No pass may be running.
  public func flushDeleted() {
    hasErasedFunctions = false
    forgetDeleted()
    for p in deleted { freeInst(p) }
    deleted.removeAll()
    for p in deletedValues { nsilFree(p) }
    deletedValues.removeAll()
    for (ops, count) in deletedOperands { operandPool.deallocate(ops, count) }
    deletedOperands.removeAll()
  }

  // MARK: Instruction lists

  /// Inserts before `before`, or at the end of the block.
  func insert(_ p: SwiftObject, in block: SwiftObject, before: SwiftObject?) {
    let n = nsilInst(p), b = nsilBlock(block)
    n.parent = block
    n.nsilNext = before
    let prev = before == nil ? b.last : nsilInst(before!).nsilPrevious
    n.nsilPrevious = prev
    if let prev { nsilInst(prev).nsilNext = p } else { b.first = p }
    if let before { nsilInst(before).nsilPrevious = p } else { b.last = p }
    assignOrder(n, b, prev, before)
  }

  /// Gives the new instruction a number between those of its neighbours, if there is
  /// one left; otherwise the block is renumbered when somebody asks next.
  private func assignOrder(_ n: NsilInstNode, _ b: NsilBlockNode, _ prev: SwiftObject?, _ next: SwiftObject?) {
    n.order = 0
    if prev == nil && next == nil { b.hasOrder = true; n.order = 1024; return }
    if !b.hasOrder { return }
    let low = prev == nil ? 0 : nsilInst(prev!).order
    if let next {
      let high = nsilInst(next).order
      if high - low >= 2 { n.order = low + (high - low) / 2 } else { b.hasOrder = false }
    } else if low < Int32.max - 16 { n.order = low + 8 } else { b.hasOrder = false }
  }

  func recomputeOrder(_ block: SwiftObject) {
    let b = nsilBlock(block)
    var i = b.first
    var order: Int32 = 1024
    while let p = i {
      let n = nsilInst(p)
      n.order = order
      order &+= 8
      i = n.nsilNext
    }
    b.hasOrder = true
  }

  /// `keepLinks`: leave the instruction's own `next` and `previous`, for iterators.
  func removeFromBlock(_ p: SwiftObject, keepLinks: Bool = false) {
    let n = nsilInst(p)
    guard let block = n.parent else { return }
    let b = nsilBlock(block)
    if let q = n.nsilPrevious { nsilInst(q).nsilNext = n.nsilNext } else { b.first = n.nsilNext }
    if let q = n.nsilNext { nsilInst(q).nsilPrevious = n.nsilPrevious } else { b.last = n.nsilPrevious }
    if !keepLinks { n.nsilNext = nil; n.nsilPrevious = nil; n.parent = nil }
  }

  func move(_ p: SwiftObject, before q: SwiftObject) {
    if p == q { return }
    removeFromBlock(p)
    insert(p, in: nsilInst(q).parent!, before: q)
  }

  /// Moves `from` and everything after it to the end of `dest`.
  func moveTail(from: SwiftObject, to dest: SwiftObject) {
    let n = nsilInst(from), b = nsilBlock(n.parent!), d = nsilBlock(dest)
    let last = b.last
    if let q = n.nsilPrevious { nsilInst(q).nsilNext = nil } else { b.first = nil }
    b.last = n.nsilPrevious
    n.nsilPrevious = d.last
    if let q = d.last { nsilInst(q).nsilNext = from } else { d.first = from }
    d.last = last
    var i: SwiftObject? = from
    while let p = i { nsilInst(p).parent = dest; i = nsilInst(p).nsilNext }
    d.hasOrder = false
  }

  // MARK: Blocks

  func makeBlock() -> SwiftObject {
    let b = BasicBlock()
    return SwiftObject(b)
  }

  /// Inserts after `after`, or at the front.
  func insertBlock(_ p: SwiftObject, in function: SwiftObject, after: SwiftObject?) {
    let b = nsilBlock(p), f = function.getAs(NsilFunctionNode.self)
    b.parent = function
    b.nsilNumber = f.blockNumbers
    f.blockNumbers += 1
    b.nsilPrevious = after
    b.nsilNext = after == nil ? f.firstBlock : nsilBlock(after!).nsilNext
    if let a = after { nsilBlock(a).nsilNext = p } else { f.firstBlock = p }
    if let n = b.nsilNext { nsilBlock(n).nsilPrevious = p } else { f.lastBlock = p }
  }

  /// Keeps the block's `next`, for iterators.
  func removeBlock(_ p: SwiftObject) {
    let b = nsilBlock(p)
    guard let parent = b.parent, !b.isInGlobal else { return }
    let f = parent.getAs(NsilFunctionNode.self)
    if let q = b.nsilPrevious { nsilBlock(q).nsilNext = b.nsilNext } else { f.firstBlock = b.nsilNext }
    if let q = b.nsilNext { nsilBlock(q).nsilPrevious = b.nsilPrevious } else { f.lastBlock = b.nsilPrevious }
    b.nsilPrevious = nil
  }

  /// Erases a block with its instructions and arguments. Uses elsewhere of what it
  /// defines must be gone.
  func eraseBlock(_ p: SwiftObject) {
    // Users come after definitions, so go backwards.
    callLog?.blocksInErasure += 1
    var i = nsilBlock(p).last
    while let q = i { i = nsilInst(q).nsilPrevious; eraseInst(q) }
    callLog?.blocksInErasure -= 1
    noteDeleted(in: p, isBlock: true)
    deletedValues += nsilBlock(p).nsilArguments
    nsilBlock(p).nsilArguments = []
    removeBlock(p)
    deletedValues.append(p)
  }

  /// Frees all blocks of a function or global, whatever refers to what. `first`: the
  /// first block. Nothing outside may refer to them.
  func freeBlocks(_ first: SwiftObject?) {
    var b = first
    while let p = b {   // drop all references first, so that the order doesn't matter
      var i = nsilBlock(p).first
      while let q = i { dropReferences(nsilInst(q)); i = nsilInst(q).nsilNext }
      b = nsilBlock(p).nsilNext
    }
    b = first
    while let p = b {
      var i = nsilBlock(p).first
      while let q = i { i = nsilInst(q).nsilNext; freeInst(q); liveInstructions -= 1 }
      for a in nsilBlock(p).nsilArguments { nsilFree(a) }
      b = nsilBlock(p).nsilNext
      nsilFree(p)
    }
  }

  // MARK: Arguments

  func addArgument(_ block: SwiftObject, at index: Int, _ type: BridgedType, _ ownership: BridgedValue.Ownership,
                   isFunctionArgument: Bool, decl: OptionalSwiftObject = nil) -> SwiftObject {
    let a = isFunctionArgument ? FunctionArgument() : Argument()
    a.nodeKind = isFunctionArgument ? .functionArgument : .argument
    a.owner = block
    a.nsilValueType = type
    a.storedOwnership = ownership
    a.nsilDecl = decl
    let p = SwiftObject(a)
    let b = nsilBlock(block)
    if index >= b.nsilArguments.count { b.nsilArguments.append(p) } else { b.nsilArguments.insert(p, at: max(0, index)) }
    return p
  }
}
