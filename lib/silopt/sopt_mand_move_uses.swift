// What the uses of a marked noncopyable variable do with its parts
// (lib/SILOptimizer/Mandatory/MoveOnlyAddressCheckerUtils.cpp, GatherUsesVisitor and MoveOnlyUtils.cpp).

/// A list of instructions in the order in which they came, with the parts of each one.
struct SoptPartMap {
  private(set) var all: [(instruction: Instruction, parts: SoptParts)] = []
  private var index: [SwiftObject: Int] = [:]
  mutating func insert(_ i: Instruction, _ p: SoptParts) {
    if let k = index[SwiftObject(i)] { all[k].parts.formUnion(p); return }
    index[SwiftObject(i)] = all.count
    all.append((i, p))
  }
  subscript(_ i: Instruction) -> SoptParts? { index[SwiftObject(i)].map { all[$0].parts } }
}

/// Every instruction that something is done to the address with. Projections and accesses are
/// looked through.
private struct SoptAddressWalk: AddressUseVisitor {
  let context: Context
  private(set) var found: [Operand] = []
  private var work: [Operand] = []

  init(_ c: Context) { context = c }

  /// The oldest use comes first, as in TransitiveAddressWalker, and what is done with a
  /// projection before the next use. Which errors there are depends on it: SILGen's
  /// `drop_deinit` at the end of a deinit comes after what its body does.
  mutating func run(_ v: Value) -> Bool {
    look(through: v)
    while let u = work.popLast() {
      if u.isTypeDependent { continue }
      if found.count > 100_000 { return false }
      switch u.instruction {
      case let i as BeginAccessInst:
        // `switch` looks at a noncopyable value through such an access. It hides what is inside.
        if i.enforcement == .static && i.bridged.node.flags[NsilBit.noNestedConflict] { found.append(u) } else { look(through: i) }
      case let i as DropDeinitInst: found.append(u); look(through: i)
      case let i as UncheckedEnumDataAddrInstBase: found.append(u); look(through: i)
      case is PartialApplyInst, is AddressToPointerInst, is FixLifetimeInst, is DebugValueInst: found.append(u)
      case let i as MarkDependenceInst where i.baseOperand == u: found.append(u)
      default: if classifyAddress(operand: u) == .abortWalk { return false }
      }
    }
    return true
  }
  private mutating func look(through v: Value) { for u in v.uses { work.append(u) } }
  mutating func projectedAddressUse(of o: Operand, into v: Value) -> WalkResult { look(through: v); return .continueWalk }
  mutating func scopedAddressUse(of o: Operand) -> WalkResult {
    found.append(o)
    if let s = o.instruction as? StoreBorrowInst { look(through: s) }
    return .continueWalk
  }
  private mutating func leaf(_ o: Operand) -> WalkResult { found.append(o); return .continueWalk }
  mutating func scopeEndingAddressUse(of o: Operand) -> WalkResult { leaf(o) }
  mutating func leafAddressUse(of o: Operand) -> WalkResult { leaf(o) }
  mutating func appliedAddressUse(of o: Operand, by a: FullApplySite) -> WalkResult { leaf(o) }
  mutating func loadedAddressUse(of o: Operand, intoValue v: Value) -> WalkResult { leaf(o) }
  mutating func loadedAddressUse(of o: Operand, intoAddress a: Operand) -> WalkResult { leaf(o) }
  mutating func yieldedAddressUse(of o: Operand) -> WalkResult { leaf(o) }
  mutating func dependentAddressUse(of o: Operand, dependentValue v: Value) -> WalkResult { .abortWalk }
  mutating func dependentAddressUse(of o: Operand, dependentAddress a: Value) -> WalkResult { leaf(o) }
  mutating func escapingAddressUse(of o: Operand) -> WalkResult { .abortWalk }
  mutating func unknownAddressUse(of o: Operand) -> WalkResult { .abortWalk }
}

/// The uses of an address, or nil if something isn't known.
func soptAddressUses(_ v: Value, _ c: Context) -> [Operand]? {
  var w = SoptAddressWalk(c)
  return w.run(v) ? w.found : nil
}

extension Operand {
  /// The memory has no value before, and one after the instruction.
  var soptInitializes: Bool {
    switch instruction {
    case let i as CopyAddrInst: return i.destinationOperand == self && i.isInitializationOfDestination
    case let i as ExplicitCopyAddrInst: return i.destinationOperand == self && i.isInitializationOfDestination
    case is InitExistentialAddrInst, is InitEnumDataAddrInst, is InjectEnumAddrInst, is StoreBorrowInst: return true
    case is InitBorrowAddrInst: return index == 0
    case let i as UnconditionalCheckedCastAddrInst: return i.destinationOperand == self
    case let i as StoreInst: return i.destinationOperand == self && (i.storeOwnership == .initialize || i.storeOwnership == .trivial)
    case let i as BuiltinInst: return i.id == .ZeroInitializer || i.id == .PrepareInitialization
    default: return instruction.nsilAsFullApplySite?.isIndirectResult(operand: self) ?? false
    }
  }

  /// The memory has a value before, and another one after the instruction.
  var soptReinitializes: Bool {
    switch instruction {
    case let i as CopyAddrInst: return i.destinationOperand == self && !i.isInitializationOfDestination
    case let i as ExplicitCopyAddrInst: return i.destinationOperand == self && !i.isInitializationOfDestination
    case let i as MarkDependenceAddrInst: return i.addressOperand == self
    case let i as YieldInst: return i.convention(of: self).isInout
    case let i as StoreInst: return i.destinationOperand == self && i.storeOwnership == .assign
    default: return instruction.nsilAsFullApplySite?.convention(of: self)?.isInout ?? false
    }
  }

  /// The memory has a value before, and none after the instruction.
  var soptConsumes: Bool {
    switch instruction {
    case let i as BeginAccessInst: return i.accessKind == .deinit
    case let i as CopyAddrInst: return i.sourceOperand == self && i.isTakeOfSource
    case let i as ExplicitCopyAddrInst: return i.sourceOperand == self && i.isTakeOfSource
    case is DestroyAddrInst, is DropDeinitInst, is UncheckedTakeEnumDataAddrInst: return true
    case let i as LoadInst: return i.loadOwnership == .take
    case let i as PartialApplyInst: return !i.isOnStack && !(i.convention(of: self)?.isInout ?? true)
    case let i as UnconditionalCheckedCastAddrInst: return i.sourceOperand == self && !i.isCopy
    case let i as CheckedCastAddrBranchInst: return i.sourceOperand == self && i.consumptionKind == .TakeAlways
    default: return instruction.nsilAsFullApplySite?.convention(of: self)?.isConsumed ?? false
    }
  }
}

extension Instruction {
  /// A store over an old value that can also be a destroy_addr and a store into empty memory.
  var soptCanStoreIntoEmpty: Bool {
    let to: Value
    switch self {
    case let i as CopyAddrInst where !i.isInitializationOfDestination: to = i.destination
    case let i as StoreInst where i.storeOwnership == .assign: to = i.destination
    default: return false
    }
    // The destroy_addr would go before the access, which is only for the store then.
    guard let a = to as? BeginAccessInst else { return true }
    return a.uses.allSatisfy { $0.instruction == self || $0.instruction is EndAccessInst }
  }
}

// MARK: - Which parts

extension SoptPartCounts {
  /// Of a value that has lost its deinit there is one part less.
  mutating func count(of v: Value) -> Int { count(v.type) - (v is DropDeinitInst ? 1 : 0) }

  /// Where the parts of an address inside `root` begin; `whole` if it lies in something whose
  /// parts aren't known, which it counts for then.
  mutating func start(of address: Value, in root: Value) -> (first: Int, whole: Type?)? {
    var v = address, first = 0, whole: Type? = nil
    while v != root {
      guard let i = v as? SingleValueInstruction else { return nil }
      switch i {
      case is ProjectBoxInst, is BeginAccessInst, is MoveOnlyWrapperToCopyableAddrInst, is CopyableToMoveOnlyWrapperAddrInst, is InitEnumDataAddrInst,
           is DropDeinitInst, is MarkUnresolvedNonCopyableValueInst, is MarkDependenceInst: v = i.operands[0].value
      case let s as StoreBorrowInst: v = s.destination
      case is UncheckedAddrCastInst, is OpenExistentialAddrInst, is InitExistentialAddrInst:
        v = i.operands[0].value
        whole = v.type
      case let t as TupleElementAddrInst:
        first += count(before: t.fieldIndex, in: Array(t.tuple.type.tupleElements))
        v = t.tuple
      case let s as StructElementAddrInst:
        if let f = fields(s.struct.type.bridged.nsilWithoutWrapper.type) { first += count(before: s.fieldIndex, in: f) } else { whole = s.struct.type }
        v = s.struct
      case let e as UncheckedEnumDataAddrInstBase:
        guard let p = payloads(e.enum.type) else { return nil }
        first += count(before: p.prefix(e.caseIndex).count(where: { $0 != nil }), in: p.compactMap { $0 })
        v = e.enum
      default: return nil
      }
    }
    return (first, whole)
  }

  /// The parts of `root`, which has `total`, that the instruction does something with.
  mutating func parts(_ u: Operand, in root: Value, _ total: Int) -> SoptParts? {
    let v = u.value
    guard let (first, whole) = start(of: v, in: root) else { return nil }
    if let whole { return SoptParts(count: total, first ..< first + count(whole)) }
    let n = count(of: v), hasDeinit = Self.hasDeinit(v.type) && !(v is DropDeinitInst)
    switch u.instruction {
    case is DropDeinitInst: return SoptParts(count: total, first + n - 1 ..< first + n)
    case let i as InjectEnumAddrInst:
      // The payload is there already.
      if let p = payloads(v.type), p.indices.contains(i.caseIndex), p[i.caseIndex] != nil {
        let end = first + n - (hasDeinit ? 1 : 0)
        return SoptParts(count: total, end - 1 ..< end)
      }
    case let i as UncheckedEnumDataAddrInstBase:
      // All but the payload, whose uses come one by one, and the deinit.
      guard let p = payloads(v.type) else { return nil }
      var r = SoptParts(count: total), k = first
      for (c, t) in p.enumerated() {
        guard let t else { continue }
        let m = count(t)
        if c != i.caseIndex { r.insert(k ..< k + m) }
        k += m
      }
      r.insert(k)
      return r
    default: break
    }
    // Borrowing the value doesn't need its deinit.
    let isBorrow = hasDeinit && u.instruction.nsilAsApplySite != nil && (u.instruction.nsilAsApplySite!.convention(of: u) == .indirectInGuaranteed)
    return SoptParts(count: total, first ..< first + n - (isBorrow ? 1 : 0))
  }

  /// The addresses of the parts, as few as possible. Those that make them are inserted.
  mutating func addresses(of parts: SoptParts, in root: Value, _ b: Builder, _ c: FunctionPassContext) -> [(address: Value, parts: Range<Int>)]? {
    var r: [(address: Value, parts: Range<Int>)] = [], work: [(address: Value, parts: Range<Int>)] = [(root, 0 ..< parts.count)]
    while let (v, range) = work.popLast() {
      let n = range.count(where: { parts.contains($0) })
      if n == 0 { continue }
      if n == range.count { r.append((v, range)); continue }
      var first = range.lowerBound
      if let f = fields(v.type) {
        for (i, t) in f.enumerated() {
          let m = first ..< first + count(t)
          first = m.upperBound
          if !m.contains(where: { parts.contains($0) }) { continue }
          work.append((v.type.isTuple ? b.createTupleElementAddr(tupleAddress: v, elementIndex: i) : b.createStructElementAddr(structAddress: v, fieldIndex: i), m))
        }
        continue
      }
      guard let p = payloads(v.type) else { return nil }
      // Only a switch can have taken one payload apart. Its projection is still there.
      var projections: [UncheckedEnumDataAddrInstBase] = [], values = [v]
      while let x = values.popLast() {
        for u in x.uses {
          if let d = u.instruction as? DropDeinitInst { values.append(d) }
          if let e = u.instruction as? UncheckedEnumDataAddrInstBase, e.enum == x { projections.append(e) }
        }
      }
      for (i, t) in p.enumerated() {
        guard let t else { continue }
        let m = first ..< first + count(t)
        first = m.upperBound
        if !m.contains(where: { parts.contains($0) }) { continue }
        for e in projections where e.caseIndex == i && soptDominates(e, b, c) { work.append((e, m)) }
      }
    }
    return r
  }

  private func soptDominates(_ i: Instruction, _ b: Builder, _ c: FunctionPassContext) -> Bool {
    guard case .before(let at) = b.insertionPoint else { return false }
    if i.parentBlock != at.parentBlock { return i.parentBlock.dominates(at.parentBlock, c.dominatorTree) }
    var x = at.previous
    while let y = x { if y == i { return true }; x = y.previous }
    return false
  }
}
