// "closure-lifetime-fixup" (lib/SILOptimizer/Mandatory/ClosureLifetimeFixup.cpp). SILGen makes
// every closure as if it could escape, and converts it where a call takes one that doesn't.
// Here such closures move to the stack and borrow what they capture; the others get a copy
// that lives long enough.
//
// Not here: `copy_block_without_escaping` (Objective-C blocks; an error), and what upstream
// does better for no-implicit-copy captures, opaque values and `async let`, whose closures
// are correct, but with a copy more.

// MARK: Who uses a closure

private func soptOnlyCounts(_ i: Instruction) -> Bool {
  switch i {
  case is CopyValueInst, is DestroyValueInst, is ReleaseValueInst, is RetainValueInst, is StrongReleaseInst, is StrongRetainInst: return true
  default: return false
  }
}

private func soptSingleUser(_ v: Value) -> Instruction? {
  var r: Instruction? = nil
  for u in v.uses.ignoreDebugUses where !soptOnlyCounts(u.instruction) && !(u.instruction is EndBorrowInst) {
    if r != nil { return nil }
    r = u.instruction
  }
  return r
}

/// The call that is the closure's only user, also through conversions and thunks.
private func soptOnlyCall(_ c: ConvertEscapeToNoEscapeInst) -> FullApplySite? {
  var i: Instruction? = c
  while let v = i as? SingleValueInstruction, v is ConvertFunctionInst || v is ConvertEscapeToNoEscapeInst || v is PartialApplyInst || v is BeginBorrowInst {
    i = soptSingleUser(v)
  }
  guard let i, !(i is BeginApplyInst) else { return nil }
  return i.nsilAsFullApplySite
}

private func soptPromotable(_ c: ConvertEscapeToNoEscapeInst) -> PartialApplyInst? {
  let closure = c.fromFunction
  var p = closure as? PartialApplyInst
  if let f = closure as? ConvertFunctionInst {
    p = f.fromFunction as? PartialApplyInst
    if p?.uses.singleElement == nil { return nil }
  }
  for u in closure.uses.ignoreDebugUses where !soptOnlyCounts(u.instruction) && u.instruction != c { return nil }
  return p
}

/// Where the life of a closure on the stack ends.
private func soptLifetimeEnds(_ closure: Value) -> [Instruction] {
  var r: [Instruction] = [], work = [closure]
  while let v = work.popLast() {
    var next: [Value] = []
    for u in v.uses where u.endsLifetime {
      let i = u.instruction
      if i is DestroyValueInst { r.append(i); continue }
      if i is PartialApplyInst {
        // It's going to the stack, too, and lives until what it's converted to ends.
        var x: SingleValueInstruction? = i as? SingleValueInstruction
        while let y = x, !(y is ConvertEscapeToNoEscapeInst) {
          x = y.uses.lazy.map { $0.instruction }.first { !($0 is DestroyValueInst) } as? SingleValueInstruction
        }
        if let x { next.append(x) }
        continue
      }
      if i is ApplyInst || i is TryApplyInst { r.append(i); continue }   // called at most once
      next += Array(i.results)
    }
    work += next.reversed()
  }
  return r
}

// MARK: Addresses

/// TransitiveAddressWalker: all that is done with memory. `isComplete`: nothing else can be;
/// `isKnown`: what else there is depends on it and doesn't write.
private func soptAddressUses(_ address: Value) -> (uses: [Operand], isComplete: Bool, isKnown: Bool) {
  var r: [Operand] = [], work = Array(address.uses), isComplete = true
  while let u = work.popLast() {
    if u.isTypeDependent { continue }
    let i = u.instruction
    switch i {
    case is BranchInst, is CondBranchInst, is AddressToPointerInst: return (r, false, false)
    case let p as PackElementSetInst where p.operands[0] == u: return (r, false, false)
    case is PartialApplyInst: isComplete = false; r.append(u)
    case is StructElementAddrInst, is TupleElementAddrInst, is UncheckedEnumDataAddrInstBase, is InitEnumDataAddrInst, is OpenExistentialAddrInst,
         is InitExistentialAddrInst, is BeginAccessInst, is TailAddrInst, is IndexAddrInst, is StoreBorrowInst, is UncheckedAddrCastInst,
         is VectorBaseAddrInst, is MarkUnresolvedNonCopyableValueInst, is MarkUninitializedInst, is DropDeinitInst,
         is TuplePackElementAddrInst, is CopyableToMoveOnlyWrapperAddrInst, is MoveOnlyWrapperToCopyableAddrInst, is ProjectBlockStorageInst:
      let v = i as! SingleValueInstruction
      if v.uses.isEmpty { r.append(u) } else { work += Array(v.uses) }
    case let m as MarkDependenceInst:
      if u.index == 1 { isComplete = false; r.append(u) } else { work += Array(m.uses) }
    case is MarkDependenceAddrInst:
      if u.index == 1 { isComplete = false }
      r.append(u)
    case let b as BuiltinInst:
      switch b.id {
      case .TaskRunInline, .ZeroInitializer, .PrepareInitialization, .GetEnumTag, .InjectEnumTag, .AddressOfRawLayout: r.append(u)
      default: return (r, false, false)
      }
    default:
      guard let a = i.nsilAsFullApplySite else { r.append(u); continue }
      if a.hasGuaranteedAddressResult { for v in i.results { work += Array(v.uses) } } else { r.append(u) }
    }
  }
  return (r, isComplete, true)
}

private func soptMayModify(_ u: Operand) -> Bool {
  switch u.instruction {
  case let c as CopyAddrInst: return u.index == 1 || c.isTakeOfSource
  case let l as LoadInst where l.loadOwnership == .copy: return false
  case is EndAccessInst, is EndFormalScopeInst: return false
  // One that may escape takes what it captures.
  case let p as PartialApplyInst where !p.isOnStack: return true
  default:
    if let a = u.instruction.nsilAsApplySite, let k = a.convention(of: u) { return !k.isGuaranteed }
    return u.instruction.mayWriteToMemory
  }
}

// MARK: Closures on the stack

private struct SoptStackClosure {
  let c: FunctionPassContext, f: Function
  let closure: PartialApplyInst
  let ends: [Instruction]
  /// What the closure has instead of a copy of it.
  private var originals: [Value] = []

  /// `conversion` gets the closure's uses.
  init(_ conversion: ConvertEscapeToNoEscapeInst, _ p: PartialApplyInst, _ c: FunctionPassContext) {
    self.c = c
    f = p.parentFunction
    let at = Builder(before: conversion, location: p.location.withScope(of: conversion.location), c)
    let once = p.hasCalledAtMostOnceSemantics
    let arguments = p.argumentOperands.map { o -> Value in
      let v = o.value
      if v.type.isAddress || v.type.isTrivial(in: v.parentFunction) { return v }
      // One that is called at most once owns them.
      if once && (!v.type.isMoveOnly || p.convention(of: o)!.isConsumed) { return v }
      return at.createBeginBorrow(of: v)
    }
    closure = at.createPartialApply(function: p.callee, substitutionMap: p.substitutionMap, capturedArguments: arguments,
                                    calleeConvention: p.calleeConvention, hasUnknownResultIsolation: p.hasUnknownResultIsolation,
                                    isOnStack: true, isNested: true, executionSemantics: p.executionSemantics)
    var v: Value = closure
    for o in closure.argumentOperands {
      let a = o.value
      if a is BeginBorrowInst || a.type.isTrivial(in: a.parentFunction) || once && !a.type.isAddress { continue }
      v = at.createMarkDependence(value: v, base: a, kind: .NonEscaping)
    }
    let old = conversion.fromFunction as! SingleValueInstruction
    if let x = old as? ConvertFunctionInst {
      let t = x.type.bridged.ast.node.function!.copy()
      t.isNoEscape = true
      let type = BridgedType(f.bridged.node.module.ast.silFunctionType(t))
      v = Builder(before: conversion, location: x.location.withScope(of: conversion.location), c)
        .createConvertFunction(originalFunction: v, resultType: type.type)
    }
    conversion.uses.replaceAll(with: v, c)
    c.erase(instruction: conversion)
    for u in Array(old.uses) where soptOnlyCounts(u.instruction) { soptForceDelete(u.instruction, c) }
    old.uses.replaceAll(with: closure, c)
    c.erase(instruction: old)
    if old != p { p.uses.replaceAll(with: closure, c); c.erase(instruction: p) }
    ends = soptLifetimeEnds(v)
    // SILGen may end a temporary before the call. It comes back after the closure's end.
    for o in closure.argumentOperands where closure.convention(of: o) == .indirectInGuaranteed {
      for u in Array(o.value.uses) where u.instruction is DeallocStackInst { c.erase(instruction: u.instruction) }
    }
    useOriginals(v)
    for e in ends {
      if let t = e as? TryApplyInst { for s in [t.normalBlock, t.errorBlock] { end(before: s.instructions.first!) } }
      else { end(before: e.next!) }
    }
  }

  /// A temporary that is a copy of something which nothing writes to as long as the closure
  /// lives isn't needed. The checker of non-copyable values would see a copy.
  private mutating func useOriginals(_ v: Value) {
    if ends.isEmpty || c.bridgedPassContext.context.manager.options.keepsClosureCopies { return }
    var range = InstructionRange(begin: v.definingInstruction!, ends: ends, c)
    defer { range.deinitialize() }
    for o in closure.argumentOperands {
      guard let stack = o.value as? AllocStackInst, closure.convention(of: o) == .indirectInGuaranteed,
            let (copy, dependence) = initialization(of: stack) else { continue }
      let original = copy.source, uses = soptAddressUses(original)
      if !uses.isKnown || uses.uses.contains(where: { soptMayModify($0) && range.inclusiveRangeContains($0.instruction) }) { continue }
      o.set(to: original, c)
      dependence?.baseOperand.set(to: original, c)
      c.erase(instruction: copy)
      while let u = stack.uses.first { c.erase(instruction: u.instruction) }
      c.erase(instruction: stack)
      originals.append(original)
    }
  }

  /// The copy_addr that is all that uses the temporary besides the closure.
  private func initialization(of stack: AllocStackInst) -> (CopyAddrInst, MarkDependenceInst?)? {
    var copy: CopyAddrInst? = nil, dependence: MarkDependenceInst? = nil
    for u in stack.uses {
      switch u.instruction {
      case closure: break
      case let m as MarkDependenceInst:
        var v = m.value
        while let x = v as? MarkDependenceInst { v = x.value }
        if v != closure || m.base != stack { return nil }
        dependence = m
      case is DebugValueInst, is DestroyAddrInst, is DeallocStackInst: break
      case let x as CopyAddrInst:
        if copy != nil || x.isTakeOfSource || !x.isInitializationOfDestination { return nil }
        copy = x
      default: return nil
      }
    }
    return copy.map { ($0, dependence) }
  }

  /// Ends the borrows and destroys what the closure would have owned.
  private func end(before i: Instruction) {
    let location = closure.location.withScope(of: i.location)
    let b = Builder(before: i, location: location, c), cleanup = Builder(before: i, location: location.asCleanup, c)
    let once = closure.hasCalledAtMostOnceSemantics
    for o in closure.argumentOperands {
      var v = o.value
      if v.type.isTrivial(in: f) { continue }
      let borrow = v as? BeginBorrowInst
      if let borrow { b.createEndBorrow(of: borrow); v = borrow.borrowedValue }
      if once && borrow == nil && (!v.type.isAddress || v.type.isMoveOnly && closure.convention(of: o) == .indirectIn) { continue }
      if originals.contains(where: { $0 == v }) { continue }
      switch closure.convention(of: o)! {
      case .indirectInout, .indirectInoutAliasable, .packInout: continue
      default: break
      }
      if v.type.isAddress { cleanup.createDestroyAddr(address: v) } else { cleanup.createDestroyValue(operand: v) }
    }
  }

  /// insertDeallocOfCapturedArguments: after the last use on every way out.
  func deallocate() {
    for o in closure.argumentOperands where closure.convention(of: o) == .indirectInGuaranteed {
      guard let stack = o.value as? AllocStackInst, !originals.contains(where: { $0 == stack }) else { continue }
      let root = stack.parentBlock, domTree = c.dominatorTree, uses = soptAddressUses(stack)
      var users = InstructionSet(c)
      defer { users.deinitialize() }
      for u in uses.uses { users.insert(u.instruction) }
      for b in domTree.getDominanceOrder(startingAt: root, filter: { _ in true }) {
        let t = b.terminator
        if t is UnreachableInst || domTree.getChildren(of: b).contains(where: { _ in true }) { continue }
        if !t.successors.isEmpty {
          guard let s = b.singleSuccessor else { continue }
          if s != root && root.dominates(s, domTree) { continue }
        }
        var at: Instruction = t
        if uses.isComplete {
          at = b.instructions.first!
          var i: Instruction? = t
          while let x = i { if users.contains(x) { at = x.next ?? x; break }; i = x.previous }
        }
        Builder(before: at, location: at.location.asCleanup, c).createDeallocStack(stack)
      }
    }
  }
}

private func soptForceDelete(_ i: Instruction, _ c: FunctionPassContext) {
  for r in i.results { while let u = r.uses.first { c.erase(instruction: u.instruction) } }
  c.erase(instruction: i)
}

// MARK: A copy for a closure that stays as it is

/// The copy lives until the call returns.
private func soptExtend(_ x: ConvertEscapeToNoEscapeInst, over call: FullApplySite, _ c: FunctionPassContext) {
  let copy = soptCopy(x, x.location, c), dead = c.deadEndBlocks
  func destroy(before i: Instruction, _ l: Location) {
    Builder(before: i, location: l, c).createDestroyValue(operand: copy, isDeadEnd: dead.isDeadEnd(i.parentBlock))
  }
  if let t = call as? TryApplyInst {
    for s in [t.normalBlock, t.errorBlock] { let i = s.instructions.first!; destroy(before: i, i.location) }
  } else { let i = call.next!; destroy(before: i, i.location) }
  // Ways from the closure that don't come to the call.
  let from = copy.parentBlock, to = call.parentBlock
  if from == to { return }
  var work = BasicBlockWorklist(c), leaks = BasicBlockSet(c)
  defer { work.deinitialize(); leaks.deinitialize() }
  work.pushIfNotVisited(to)
  var region: [BasicBlock] = []
  while let b = work.pop() {
    if b != to { region.append(b) }
    if b != from { for p in b.predecessors { work.pushIfNotVisited(p) } }
  }
  for b in region { for s in b.successors where !work.hasBeenPushed(s) && leaks.insert(s) {
    let i = s.instructions.first!
    destroy(before: i, i.location.asAutoGenerated)
  } }
}

private func soptCopy(_ x: ConvertEscapeToNoEscapeInst, _ l: Location, _ c: FunctionPassContext) -> CopyValueInst {
  let copy = Builder(before: x, location: l, c).createCopyValue(operand: x.fromFunction)
  x.bridged.node.flags[NsilBit.lifetimeGuaranteed] = true
  x.operand.set(to: copy, c)
  return copy
}

/// Before the instance goes to the superclass's deinit, or at the end.
private func soptSafePoint(_ b: BasicBlock) -> Instruction {
  for i in b.instructions.reversed() { if let e = i as? EndLifetimeInst, let d = e.operand.value.definingInstruction { return d } }
  return b.terminator
}

/// The copy lives until the function returns. If the closure isn't made on all ways there,
/// an optional has it.
private func soptExtendToEnd(_ x: ConvertEscapeToNoEscapeInst, _ c: FunctionPassContext) {
  let f = x.parentFunction, l = x.location.asAutoGenerated
  let exits = Array(f.blocks.filter { $0.terminator.isFunctionExiting || $0.terminator is UnreachableInst })
  func end(_ v: Value, before i: Instruction) {
    let b = Builder(before: i, location: l.withScope(of: i.location), c)
    if v.ownership == .owned { b.createDestroyValue(operand: v) } else if v.ownership == .guaranteed { b.createEndBorrow(of: v) }
  }
  let copy = soptCopy(x, l, c)
  if x.parentBlock == f.entryBlock {
    for b in exits { end(copy, before: soptSafePoint(b)) }
    return
  }
  let type = BridgedType(copy.type.bridged.ast.getOptionalType()).type
  let after = Builder(before: x.next!, location: l, c)
  let some = after.createOptionalSome(operand: copy, type: type), borrow = after.createBeginBorrow(of: some)
  // Otherwise nothing would need the optional.
  let dependent = after.createMarkDependence(value: x, base: borrow, kind: .Escaping)
  x.uses.ignore(user: dependent).replaceAll(with: dependent, c)

  let start = Builder(before: f.entryBlock.instructions.first!, location: l, c)
  let none = start.createOptionalNone(type: type), noBorrow = start.createBeginBorrow(of: none)
  for (value, entry) in [(borrow as Value, noBorrow as Value), (some as Value, none as Value)] {
    var updater = SSAUpdater(type: type, ownership: value.ownership, c)
    defer { updater.deinitialize() }
    updater.addAvailableValue(entry, in: f.entryBlock)
    updater.addAvailableValue(value, in: value.parentBlock)
    // The closure of the loop's last turn.
    end(updater.getValue(atBeginOf: value.parentBlock), before: x)
    for b in exits { end(updater.getValue(atEndOf: b), before: soptSafePoint(b)) }
    soptRemoveTrivial(updater.insertedPhis, entry, c)
  }
}

/// Phis that are only ever `entry`.
private func soptRemoveTrivial(_ phis: [Phi], _ entry: Value, _ c: FunctionPassContext) {
  var left = phis, changed = true
  while changed {
    changed = false
    for (k, p) in left.enumerated().reversed() where p.incomingValues.allSatisfy({ $0 == entry || $0 == p.value }) {
      left.remove(at: k)
      p.value.uses.replaceAll(with: entry, c)
      erasePhiArgument(phi: p, c)
      changed = true
      break
    }
  }
}

let soptClosureLifetimeFixup = FunctionPass(name: "closure-lifetime-fixup") { (f: Function, c: FunctionPassContext) in
  if f.wasDeserializedCanonical || !f.hasOwnership { return }
  var work: [ConvertEscapeToNoEscapeInst] = [], isStackChanged = false
  for i in f.instructions {
    if let x = i as? ConvertEscapeToNoEscapeInst { work.append(x) }
    if i is CopyBlockWithoutEscapingInst { c.bridgedPassContext.context.manager.report("copy_block_without_escaping is not supported", f) }
  }
  var reachable = ReachableBlocks(function: f, c)
  defer { reachable.deinitialize() }
  var changed = false
  for x in work where !x.isDeleted {
    let once = x.type.bridged.ast.node.function!.executionSemantics != nil
    if x.bridged.node.flags[NsilBit.lifetimeGuaranteed] && !once { continue }
    let call = soptOnlyCall(x)
    if call != nil, let p = soptPromotable(x) {
      let isReachable = reachable.isReachable(block: x.parentBlock), s = SoptStackClosure(x, p, c)
      if isReachable { s.deallocate() }
      isStackChanged = true
    } else if once { continue }
    else if let call { soptExtend(x, over: call, c); isStackChanged = true }
    else { soptExtendToEnd(x, c) }
    changed = true
  }
  if !changed { return }
  updateGuaranteedPhis(in: f, c)
  if isStackChanged { c.fixStackNesting(in: f) }
  completeLifetimes(in: f, c)
}
