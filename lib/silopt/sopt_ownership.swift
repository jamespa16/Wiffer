// Lowering ownership SSA to retains and releases: the pass "ownership-model-eliminator"
// (lib/SILOptimizer/Mandatory/OwnershipModelEliminator.cpp), and what SILCloner does when
// code with ownership is inlined into a function without.

/// How values of a type are counted without ownership: a reference by itself, or a value's parts.
private enum SoptCounting { case none, strong, unowned, parts }
private func soptCounting(_ v: Value) -> SoptCounting {
  let t = v.type
  if t.isTrivial(in: v.parentFunction) { return .none }
  if t.isUnownedStorageType { return .unowned }
  return t.isHeapObjectReferenceType || t.isThickFunction && !t.isNoEscapeFunction ? .strong : .parts
}

/// TypeLowering::emitCopyValue
func soptEmitRetain(_ v: Value, _ b: Builder) {
  switch soptCounting(v) {
  case .none: break
  case .strong: b.createStrongRetain(operand: v)
  case .unowned: b.createUnownedRetain(operand: v)
  case .parts: b.createRetainValue(operand: v)
  }
}

/// TypeLowering::emitDestroyValue
func soptEmitRelease(_ v: Value, _ b: Builder) {
  switch soptCounting(v) {
  case .none: break
  case .strong: b.createStrongRelease(operand: v)
  case .unowned: b.createUnownedRelease(operand: v)
  case .parts: b.createReleaseValue(operand: v)
  }
}

/// The same, but instead of a release after a retain there is neither
/// (SILBuilder::emitStrongRelease and emitReleaseValue).
func soptEmitRelease(_ v: Value, _ b: Builder, _ c: FunctionPassContext) {
  let counting = soptCounting(v)
  if counting == .strong && v is FunctionRefInst { return }
  if counting == .strong || counting == .parts, b.bridged.insertAt == .beforeInst {
    var i = b.bridged.insertionObj.getAs(Instruction.self).previous
    while let r = i {
      if counting == .strong ? r is StrongRetainInst : r is RetainValueInst {
        if r.operands[0].value == v { c.erase(instruction: r); return }
      } else {
        switch r {
        case is LoadInst, is StoreInst, is RetainValueInst, is StrongRetainInst, is AllocStackInst, is DeallocStackInst,
             is UnownedReleaseInst, is UnownedRetainInst, is StrongRetainUnownedInst, is StrongCopyUnownedValueInst,
             is StrongCopyUnmanagedValueInst: break
        case let x as CopyAddrInst where x.isInitializationOfDestination || x.source.type.isTrivial(in: v.parentFunction): break
        default: if r.mayHaveSideEffects { i = nil; continue }
        }
      }
      i = r.previous
    }
  }
  soptEmitRelease(v, b)
}

/// SILBuilder::emitDestroyAddr: a copy just before becomes a take. (Upstream also turns the
/// access that a copy is in into a [deinit] access.)
func soptEmitDestroy(address v: Value, _ b: Builder, _ c: FunctionPassContext) {
  if b.bridged.insertAt == .beforeInst {
    var i = b.bridged.insertionObj.getAs(Instruction.self).previous
    while let x = i {
      if let k = x as? CopyAddrInst, k.source == v, !k.isTakeOfSource { k.set(isTakeOfSource: true, c); return }
      if !(x is DeallocStackInst || x is EndBorrowInst) && x.mayHaveSideEffects { break }
      i = x.previous
    }
  }
  b.createDestroyAddr(address: v)
}

/// PartialApplyInst::visitOnStackLifetimeEnds: the last of the instructions that end the
/// closure, a copy of it or another closure that captures it.
func soptLifetimeEnds(_ p: PartialApplyInst, _ context: FunctionPassContext) -> [Instruction] {
  var range = InstructionRange(begin: p, context), work = ValueWorklist(context)
  defer { range.deinitialize(); work.deinitialize() }
  func isCalledOnce(_ v: Value) -> Bool { v.type.canonicalType.bridged.node.function?.executionSemantics != nil }
  work.pushIfNotVisited(p)
  while let v = work.pop() {
    for u in v.uses {
      let i = u.instruction
      if !u.endsLifetime {
        if let c = i as? CopyValueInst { work.pushIfNotVisited(c) }
        continue
      }
      switch i {
      case is DestroyValueInst: range.insert(i)
      case is ApplyInst, is TryApplyInst: if isCalledOnce(p) || isCalledOnce(v) { range.insert(i) }
      case let s as StoreInst:
        // An inlined parameter of the caller: the closure lives in memory for a while.
        guard let slot = s.destination as? AllocStackInst else { break }
        for w in slot.uses {
          if let d = w.instruction as? DestroyAddrInst { range.insert(d) }
          if let l = w.instruction as? LoadInst, l.loadOwnership == .take { work.pushIfNotVisited(l) }
        }
      case is TermInst: break
      default: for r in i.results { work.pushIfNotVisited(r) }
      }
    }
  }
  return Array(range.ends)
}

/// Rewrites the instructions of `blocks` for a function without ownership. All blocks that
/// use the values in them must be there. `inlining`: as the cloner does it, which leaves
/// more to the passes after it.
private struct SoptOwnershipLowering {
  let function: Function
  let context: FunctionPassContext
  let inlining: Bool
  var dropDeinits: [DropDeinitInst] = []
  var changed = false

  mutating func run(_ blocks: [BasicBlock]) {
    // The memory of closures on the stack goes at the end of the closure's lifetime. Those
    // have to be found first, with the closure's uses as they were.
    var ends: [(PartialApplyInst, Instruction)] = []
    // Operands only end lifetimes in a function with ownership.
    if inlining { function.bridged.node.flags.insert(.hasOwnership) }
    for b in blocks {
      for i in b.instructions {
        if let p = i as? PartialApplyInst, p.isOnStack { for e in soptLifetimeEnds(p, context) { ends.append((p, e)) } }
      }
    }
    if inlining { function.bridged.node.flags.remove(.hasOwnership) }
    if inlining && !ends.isEmpty { context.notifyInvalidatedStackNesting() }
    for (p, e) in ends {
      if let t = e as? TermInst {
        for s in t.successors { Builder(before: s.instructions.first!, location: e.location, context).createDeallocStack(p) }
      } else { Builder(before: e.next!, location: e.location, context).createDeallocStack(p) }
      changed = true
    }
    var work = Array(blocks.reversed())
    while let b = work.popLast() {
      for a in b.arguments { clearOwnership(a.bridged.obj) }
      for i in b.instructions {
        if let rest = lower(i) { work.append(rest); break }
      }
    }
    for d in dropDeinits { replace(d, with: d.operand.value) }
  }

  private func clearOwnership(_ v: SwiftObject) { v.getAs(NsilValueNode.self).storedOwnership = .None }

  /// What goes has a replacement: there is no debug information to save.
  private mutating func erase(_ i: Instruction) { context.erase(instruction: i, salvageDebugInfo: false); changed = true }
  private mutating func replace(_ i: SingleValueInstruction, with v: Value) {
    i.uses.replaceAll(with: v, context)
    erase(i)
  }

  private func isTrivialClosure(_ v: Value) -> Bool { v.type.isNoEscapeFunction }

  /// `plain`: what the cloner makes of the unmanaged instructions and of destroy_value. (For
  /// copy_value it asks the type, as the lowering does.)
  private func retain(_ v: Value, _ b: Builder, plain: Bool = false) {
    if !plain { soptEmitRetain(v, b) } else if !v.type.isTrivial(in: function) { b.createRetainValue(operand: v) }
  }
  private func release(_ v: Value, _ b: Builder, plain: Bool = false) {
    if !plain { soptEmitRelease(v, b) } else if !v.type.isTrivial(in: function) { b.createReleaseValue(operand: v) }
  }

  /// Returns a new block with the rest of the block, if it was split.
  private mutating func lower(_ i: Instruction) -> BasicBlock? {
    let b = Builder(before: i, context)
    // The cloner leaves this one what it forwards.
    if !(inlining && i is CheckedCastBranchInst) { clearOwnership(i.bridged.obj) }
    for r in i.results { clearOwnership(r.bridged.obj) }
    switch i {
    case let l as LoadInst:
      if l.loadOwnership == .unqualified { return nil }
      let n = b.createLoad(fromAddress: l.address, ownership: .unqualified)
      if l.loadOwnership == .copy { retain(n, b) }
      replace(l, with: n)
    case let l as LoadBorrowInst:
      replace(l, with: b.createLoad(fromAddress: l.address, ownership: .unqualified))
    case let s as StoreInst:
      if s.storeOwnership == .unqualified { return nil }
      let old = s.storeOwnership == .assign ? b.createLoad(fromAddress: s.destination, ownership: .unqualified) : nil
      b.createStore(source: s.source, destination: s.destination, ownership: .unqualified)
      if let old { release(old, b) }
      erase(s)
    case let s as StoreBorrowInst:
      b.createStore(source: s.source, destination: s.destination, ownership: .unqualified)
      replace(s, with: s.destination)
    case let c as CopyValueInst:
      if c.type.isAddress || !c.type.isLoadable(in: function) { return nil }
      if isTrivialClosure(c) {
        for u in Array(c.uses.map { $0.instruction }) where u is DestroyValueInst { erase(u) }
      } else { retain(c.fromValue, b) }
      replace(c, with: c.fromValue)
    case let c as ExplicitCopyValueInst:
      if !c.type.isLoadable(in: function) { return nil }
      retain(c.fromValue, b)
      replace(c, with: c.fromValue)
    case let c as ExplicitCopyAddrInst:
      b.createCopyAddr(from: c.source, to: c.destination, takeSource: c.isTakeOfSource, initializeDest: c.isInitializationOfDestination)
      erase(c)
    case let d as DestroyValueInst:
      let v = d.destroyedValue
      if d.isDeadEnd || isTrivialClosure(v) { erase(d); return nil }
      if !inlining {
        var x = v
        while true {
          if let c = x as? CopyValueInst { x = c.fromValue } else if let c = x as? MoveValueInst { x = c.fromValue }
          else if let c = x as? BeginBorrowInst { x = c.borrowedValue } else { break }
        }
        if x is DropDeinitInst { return destroyParts(d, v) }
      }
      release(v, b, plain: inlining)
      erase(d)
    case let d as DeallocBoxInst where d.isDeadEnd: erase(d)
    case let d as DropDeinitInst: if inlining { replace(d, with: d.operand.value) } else { dropDeinits.append(d) }
    case let m as MoveValueInst: replace(m, with: m.fromValue)
    case let x as BeginBorrowInst: replace(x, with: x.borrowedValue)
    case let x as BorrowedFromInst: replace(x, with: x.borrowedValue)
    case let x as UncheckedOwnershipConversionInst: replace(x, with: x.operands[0].value)
    case is EndBorrowInst, is EndLifetimeInst, is ExtendLifetimeInst, is IgnoredUseInst, is MergeIsolationRegionInst: erase(i)
    case let r as ReturnBorrowInst:
      b.createReturn(of: r.operands[0].value)
      erase(r)
    case let r as RawPointerToRefInst where !r.isImmortal && !inlining:
      Builder(before: r.next!, location: r.location, context).createStrongRetain(operand: r)
      changed = true
    case let u as UnmanagedRetainValueInst:
      retain(u.operands[0].value, b, plain: inlining)
      erase(u)
    case let u as UnmanagedReleaseValueInst:
      release(u.operands[0].value, b, plain: inlining)
      erase(u)
    case let u as UnmanagedAutoreleaseValueInst:
      _ = b.bridged.createAutoreleaseValue(u.operands[0].value.bridged)
      erase(u)
    case let u as UncheckedValueCastInst:
      replace(u, with: b.bridged.createUncheckedBitwiseCast(u.operands[0].value.bridged, u.type.bridged).instruction as! SingleValueInstruction)
    case let c as CheckedCastBranchInst: dropArgument(of: c.failureBlock, c.source)
    case let s as SwitchEnumInst:
      if let d = s.bridged.SwitchEnumInst_getSuccessorForDefault().block { dropArgument(of: d, s.enumOp) }
    case let d as DestructureStructInst:
      split(d, d.struct) { b.createStructExtract(struct: $0, fieldIndex: $1) }
    case let d as DestructureTupleInst:
      if !inlining, let t = sameTuple(d) {
        t.uses.replaceAll(with: d.tuple, context)
        erase(t)
        erase(d)
        return nil
      }
      split(d, d.tuple) { b.createTupleExtract(tuple: $0, elementIndex: $1) }
    case let a as ApplyInst where !inlining: retainResults(a)
    case let p as PartialApplyInst where p.isOnStack && !inlining: addDependences(p)
    default: break
    }
    return nil
  }

  /// With ownership the operand comes back to where the cast or the case failed.
  private mutating func dropArgument(of block: BasicBlock, _ v: Value) {
    guard let a = block.arguments.first else { return }
    a.uses.replaceAll(with: v, context)
    block.eraseArgument(at: 0, context)
    changed = true
  }

  private mutating func split(_ i: MultipleValueInstruction, _ v: Value, _ project: (Value, Int) -> Value) {
    for (n, r) in i.results.enumerated() where !r.uses.isEmpty {
      // What was built from its parts just before.
      let made = v as? StructInst ?? v as? TupleInst as SingleValueInstruction?
      if !inlining, let x = made?.operands[n].value { r.uses.replaceAll(with: x, context); continue }
      let x = project(v, n)
      if !inlining { clearOwnership(x.bridged.obj) }
      r.uses.replaceAll(with: x, context)
    }
    erase(i)
  }

  /// The tuple that is only put together again from all the parts.
  private func sameTuple(_ d: DestructureTupleInst) -> TupleInst? {
    var t: TupleInst? = nil
    for (n, r) in d.results.enumerated() {
      guard let u = r.uses.singleUse, let x = u.instruction as? TupleInst, u.index == n else { return nil }
      if let t, t != x { return nil }
      t = x
    }
    return t?.type == d.tuple.type ? t : nil
  }

  /// A direct result that the callee doesn't own for the caller.
  private mutating func retainResults(_ a: ApplyInst) {
    let info = a.bridged.ApplySite_getSubstitutedCalleeType().node.function!
    let b = Builder(before: a.next!, location: a.location, context)
    for (i, p) in info.parameters.enumerated() where p.convention == .Indirect_In_CXX {
      let first = a.arguments.count - info.parameters.count
      b.createDestroyAddr(address: a.arguments[first + i])
      changed = true
    }
    let direct = info.results.filter { $0.convention != .Indirect && $0.convention != .Pack }
    if direct.count == 1 {
      if direct[0].convention == .Unowned && !a.type.isTrivial(in: function) { retain(a, b); changed = true }
      return
    }
    // As upstream, which takes all of them apart, whether it needs them or not.
    for (i, r) in direct.enumerated() {
      let x = b.createTupleExtract(tuple: a, elementIndex: i)
      clearOwnership(x.bridged.obj)
      if r.convention == .Unowned && !x.type.isTrivial(in: function) { retain(x, b) }
      changed = true
    }
  }

  /// The captures of a closure on the stack must live as long as it: says that to later
  /// passes, which don't see borrows any more.
  private mutating func addDependences(_ p: PartialApplyInst) {
    let info = p.bridged.ApplySite_getSubstitutedCalleeType().node.function!
    let first = info.parameters.count - p.argumentOperands.count
    let b = Builder(before: p.next!, location: p.location, context)
    var v: Value = p, firstNew: MarkDependenceInst? = nil
    for (i, o) in p.argumentOperands.enumerated() {
      let x = o.value
      if x.type.isTrivial(in: function) || x.type.isAddress { break }
      if p.bridged.PartialApplyInst_getExecutionSemantics().hasValue && !(x.type.isMoveOnly && info.parameters[first + i].convention == .Direct_Guaranteed) { continue }
      let m = b.createMarkDependence(value: v, base: x, kind: .Escaping)
      clearOwnership(m.bridged.obj)
      if firstNew == nil { firstNew = m }
      v = m
    }
    guard let firstNew else { return }
    for u in Array(p.uses) where u.instruction != firstNew && !(u.instruction is DeallocStackInst) { u.set(to: v, context) }
    changed = true
  }

  /// A destroy without the type's own deinit: its parts, one by one.
  private mutating func destroyParts(_ d: DestroyValueInst, _ v: Value) -> BasicBlock? {
    let b = Builder(before: d, context)
    if v.type.isStruct {
      guard let fields = v.type.getNominalFields(in: function) else { return nil }
      for n in 0 ..< fields.count where !fields[n].isTrivial(in: function) { release(b.createStructExtract(struct: v, fieldIndex: n), b) }
      erase(d)
      return nil
    }
    guard v.type.isEnum, let cases = v.type.getEnumCases(in: function) else { return nil }
    let from = d.parentBlock, rest = context.splitBlock(after: d)
    var targets: [(Int, BasicBlock)] = [], last = from
    for c in cases {
      let block = context.createBlock(after: last)
      last = block
      if let t = c.payload {
        let a = block.addArgument(type: t, ownership: .none, context)
        release(a, Builder(atEndOf: block, location: d.location, context))
      }
      Builder(atEndOf: block, location: d.location, context).createBranch(to: rest)
      targets.append((c.index, block))
    }
    Builder(atEndOf: from, location: d.location, context).createSwitchEnum(enum: v, cases: targets)
    erase(d)
    return rest
  }
}

/// After blocks with ownership were cloned into a function without.
func soptLowerClonedOwnership(_ blocks: [BasicBlock], in f: Function, _ c: FunctionPassContext) {
  var l = SoptOwnershipLowering(function: f, context: c, inlining: true)
  l.run(blocks)
}

/// The function loses its ownership SSA.
func soptLowerOwnership(_ f: Function, _ c: FunctionPassContext) {
  if !f.hasOwnership || !f.isDefinition { return }
  var l = SoptOwnershipLowering(function: f, context: c, inlining: false)
  l.run(Array(f.blocks))
  f.bridged.node.flags.remove(.hasOwnership)
  c.notifyInstructionsChanged()
  c.notifyBranchesChanged()
  c.notifyInvalidatedStackNesting()
  c.fixStackNesting(in: f)
}

/// A module pass, as upstream: bodies that are loaded later have to be lowered, too.
let soptOwnershipModelEliminator = ModulePass(name: "ownership-model-eliminator") { (c: ModulePassContext) in
  for f in c.functions { if f.hasOwnership && f.isDefinition { c.transform(function: f) { soptLowerOwnership(f, $0) } } }
  BridgedPassContext(c._bridged).manager.ownershipIsLowered = true
}
