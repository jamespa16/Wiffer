// Clones a block for some of its predecessors (BasicBlockCloner and SinkAddressProjections in
// Utils/BasicBlockOptUtils.cpp): what the block defines and others use becomes a phi of both
// copies; addresses, for which there can be no phi, are computed again where they are used.

extension Value {
  func soptIsUsed(outside b: BasicBlock) -> Bool { uses.contains { $0.instruction.parentBlock != b } }
}

/// SILInstruction::isTriviallyDuplicatable.
func soptCanDuplicate(_ i: Instruction) -> Bool {
  switch i {
  case is AllocStackInst, is AllocPackInst, is OpenExistentialAddrInst, is OpenExistentialRefInst, is OpenExistentialMetatypeInst,
       is OpenExistentialValueInst, is OpenExistentialBoxInst, is OpenExistentialBoxValueInst, is OpenPackElementInst, is ThrowInst,
       is ThrowAddrInst, is BeginAccessInst, is BeginApplyInst, is DynamicMethodBranchInst: return false
  case let a as AllocRefInstBase: return !a.canAllocOnStack
  case let p as PartialApplyInst: return !p.isOnStack
  case let m as MarkDependenceInst: return !m.isNonEscaping || m.type.isAddress
  case let b as BuiltinInst: return b.id != .Once && b.id != .StackAlloc && b.id != .UnprotectedStackAlloc
  case is BeginBorrowInst, is LoadBorrowInst, is StoreBorrowInst:
    // In a dead end, whether a phi of it is a reborrow could not be told.
    return (i as! SingleValueInstruction).uses.contains { $0.ownership == .endBorrow || $0.ownership == .reborrow }
  default: break
  }
  switch i.bridged.kind {
  case .openCOMExistentialInst, .getAsyncContinuationInst, .getAsyncContinuationAddrInst, .awaitAsyncContinuationInst,
       .objCMethodInst, .objCSuperMethodInst: return false
  default: return true
  }
}

struct SoptBlockCloner {
  let block: BasicBlock
  let context: FunctionPassContext
  private var needsSSAUpdate = false
  private var blocksWithNewPhis: [BasicBlock] = []
  private var clones: [(old: Value, new: Value)] = []

  init(_ b: BasicBlock, _ c: FunctionPassContext) { block = b; context = c }

  /// Must be asked for each instruction of the block before it is cloned.
  mutating func canClone(_ i: Instruction) -> Bool {
    if !soptCanDuplicate(i) { return false }
    for r in i.results where r.soptIsUsed(outside: block) {
      if !r.type.isAddress { needsSSAUpdate = true; continue }
      if projections(from: r) == nil { return false }
    }
    return true
  }
  mutating func canCloneBlock() -> Bool {
    for i in block.instructions where !canClone(i) { return false }
    return true
  }
  mutating func hasNewPhi(_ b: BasicBlock) { blocksWithNewPhis.append(b) }

  /// The address and what it is computed from within the block, last to first; nil if that
  /// can't be done again elsewhere.
  private mutating func projections(from v: Value) -> [SingleValueInstruction]? {
    var r: [SingleValueInstruction] = [], next: Value? = v
    while let a = next {
      guard let i = a as? SingleValueInstruction else { return nil }
      switch i {
      case is StructElementAddrInst, is TupleElementAddrInst, is RefElementAddrInst, is RefTailAddrInst, is IndexAddrInst, is TailAddrInst,
           is PointerToAddressInst, is UncheckedAddrCastInst, is GlobalAddrInst, is ProjectBoxInst: break
      default: return nil
      }
      r.append(i)
      next = nil
      for o in i.operands where o.value.parentBlock == block {
        if !o.value.type.isAddress { needsSSAUpdate = true } else if next == nil { next = o.value } else { return nil }
      }
    }
    return r
  }

  private mutating func sinkProjections() {
    var dead: [SingleValueInstruction] = []
    for i in block.instructions {
      for r in i.results where r.type.isAddress && r.soptIsUsed(outside: block) {
        for p in projections(from: r) ?? [] {
          var copies: [BasicBlock: SingleValueInstruction] = [:], counts: [BasicBlock: Int] = [:]
          let uses = Array(p.uses.filter { $0.instruction.parentBlock != block })
          for u in uses { counts[u.instruction.parentBlock, default: 0] += 1 }
          for u in uses {
            let b = u.instruction.parentBlock
            var copy = copies[b]
            if copy == nil {
              var c = Cloner(in: block.parentFunction, context)
              c.setInsertionPoint(before: counts[b]! == 1 ? u.instruction : b.instructions.first(where: { !($0 is BorrowedFromInst) })!)
              copy = (c.clone(instruction: p) as! SingleValueInstruction)
              c.deinitialize()
              copies[b] = copy
            }
            u.set(to: copy!, context)
          }
          dead.append(p)
        }
      }
    }
    for p in dead where !p.isDeleted && p.uses.ignoreDebugUses.isEmpty { context.erase(instructionIncludingAllUsers: p) }
  }

  /// Lets the branch go to a copy of the block, which comes after the branch's own. The ways
  /// out of both get blocks of their own if they aren't plain branches.
  mutating func cloneTarget(of br: BranchInst) -> BasicBlock {
    sinkProjections()
    let f = block.parentFunction, module = f.bridged.node.module
    let new = context.createBlock(after: br.parentBlock)
    let cloner = NsilInstCloner(module)
    cloner.function = f.bridged.node
    for a in block.arguments {
      let n = new.addArgument(type: a.type, ownership: a.ownership, context)
      n.bridged.obj.getAs(NsilValueNode.self).flags = a.bridged.obj.getAs(NsilValueNode.self).flags
      cloner.values[a.bridged.obj] = n.bridged.obj
      clones.append((a, n))
    }
    for i in block.instructions {
      let c = cloner.clone(i.bridged.obj)
      module.insert(c, in: new.bridged.obj, before: nil)
      for (a, b) in zip(i.results, BridgedInstruction(c).instruction.results) { clones.append((a, b)) }
    }
    context.notifyInstructionsChanged()
    context.notifyCallsChanged()
    let targets = Array(block.successors)
    if !(block.terminator is BranchInst) {
      // Also for a switch over an enum with one case: both copies go to its block, which can only
      // have phis if branches lead there. In the order that upstream lays them out.
      for k in targets.indices { _ = soptSplitEdge(new.bridged, k, nil) }
      for k in targets.indices.reversed() { _ = soptSplitEdge(block.bridged, k, nil) }
      for t in targets where !t.arguments.isEmpty { hasNewPhi(t) }
    }
    context.notifyBranchesChanged()
    Builder(before: br, context).createBranch(to: new, arguments: Array(br.operands.values))
    context.erase(instruction: br)
    return new
  }

  /// Joins the values of both copies for the uses elsewhere.
  mutating func updateSSA(_ new: BasicBlock) {
    enum Use { case operand(Operand), argument(BasicBlock, Int) }
    var phis: [Phi] = []
    if needsSSAUpdate || block.arguments.contains(where: { $0.soptIsUsed(outside: block) }) {
      for (old, value) in clones {
        var uses: [Use] = []
        for u in old.uses where u.instruction.parentBlock != block {
          // The updater makes branches anew.
          uses.append(u.instruction is BranchInst ? .argument(u.instruction.parentBlock, u.index) : .operand(u))
        }
        if uses.isEmpty { continue }
        var updater = SSAUpdater(type: old.type, ownership: old.ownership, context)
        updater.addAvailableValue(old, in: block)
        updater.addAvailableValue(value, in: new)
        for u in uses {
          switch u {
          case .operand(let o): o.set(to: updater.getValue(atBeginOf: o.instruction.parentBlock), context)
          case .argument(let b, let k):
            let v = updater.getValue(atBeginOf: b)
            b.terminator.operands[k].set(to: v, context)
          }
        }
        phis += updater.insertedPhis
        updater.deinitialize()
      }
    }
    for b in blocksWithNewPhis {
      for a in b.arguments where a.ownership == .guaranteed { if let p = Phi(a) { phis.append(p) } }
    }
    if phis.isEmpty { return }
    updateGuaranteedPhis(phis: phis, context)
    replacePhisWithIncomingValues(phis: phis, context)
  }
}
