// Inlining a call (lib/SILOptimizer/Utils/SILInliner.cpp): the callee's blocks are cloned
// behind the call's block, and what leaves the callee branches to the code after the call.

/// SILInliner::canInlineBeginApply: one resumption of each kind, and one yield.
func BeginApply_canInline(_ beginApply: BridgedInstruction) -> Bool {
  let apply = beginApply.getAs(BeginApplyInst.self)
  var ends = 0, aborts = 0
  for u in apply.token.uses {
    switch u.instruction {
    case is EndApplyInst: ends += 1
    case is AbortApplyInst: aborts += 1
    default: break
    }
  }
  guard ends <= 1, aborts <= 1, let f = apply.referencedFunction else { return false }
  var yields = 0
  for b in f.blocks where b.terminator is YieldInst { yields += 1 }
  return yields <= 1
}

private enum SoptArgumentScope { case none, bare, lexical }

/// How the callee's argument has to be protected in the caller.
private func soptScope(_ v: Value, _ argument: FunctionArgument, _ callee: Function, owned: Bool) -> SoptArgumentScope {
  let plain: SoptArgumentScope = !owned && v.ownership == .owned ? .bare : .none
  if !argument.isLexical || v.isLexical { return plain }
  if let k = callee.returnInstruction, k is ReturnBorrowInst { return plain }
  return .lexical
}

extension BridgedPassContext {
  /// May leave blocks that nothing leads to: the error block if the callee doesn't throw,
  /// the unwind block without an abort_apply. As upstream, that is for the caller.
  public func inlineFunction(_ call: BridgedInstruction, _ mandatoryInline: Bool) {
    let apply = call.getAs(Instruction.self).nsilAsFullApplySite!
    guard let callee = apply.referencedFunction else { fatalError("silopt: nothing to inline") }
    _ = inline(apply, manager.bodyOfCallee(callee), apply.substitutionMap, Array(apply.arguments), mandatoryInline)
  }

  /// Inlines `callee` in place of the call. The call may be one of a closure: then the arguments
  /// are those of the call and what the closure has captured, and the substitutions the
  /// closure's. Returns the last block with inlined code in the function's list of blocks.
  func inline(_ apply: FullApplySite, _ callee: Function, _ substitutions: SubstitutionMap, _ arguments: [Value],
              _ mandatoryInline: Bool) -> BasicBlock {
    guard callee.isDefinition else { fatalError("silopt: nothing to inline") }
    precondition(!callee.isSetAside || manager.onDemand!.inlined.contains(SwiftObject(callee)), "silopt: inlined before its own calls")
    let call = apply.bridged
    let caller = apply.parentFunction, m = module, c = FunctionPassContext(_bridged: context.bridged)
    precondition(!caller.hasOwnership || callee.hasOwnership, "silopt: the callee has lost its ownership")
    let location = apply.location
    let cloner = NsilInstCloner(m)
    cloner.function = caller.bridged.node
    cloner.types.substitutions = substitutions.bridged

    let callLocation = call.node.nsilLocation
    if mandatoryInline {
      var l = callLocation
      l.kind = .inlined        // diagnostics leave it alone
      cloner.fixedLocation = l
      cloner.leavesOut = [.debugValueInst]      // like a "nodebug" function in C
      cloner.dropsVariables = true
    } else if let s = callLocation.scope?.getAs(NsilDebugScope.self) ?? caller.bridged.node.nsilScope {
      let parent = s
      cloner.scopes = [:]
      cloner.inlinedAt = m.makeScopeCopy(loc: BridgedLocation(location: callLocation), parent: parent, function: nil,
                                     inlinedAt: parent.inlinedCallSite)
    }

    cloner.trivialTakesAreCopies = !mandatoryInline
    if !caller.isAsync { cloner.leavesOut.append(.hopToExecutorInst) }

    // The arguments.
    var borrows: [Value] = []
    let before = Builder(before: apply, c), entry = callee.entryBlock
    for (i, v) in arguments.enumerated() {
      let a = callee.argument(at: i)
      var v = v
      if caller.hasOwnership {
        if v.type.isAddress {
          if i >= callee.argumentConventions.firstParameterIndex, a.convention != .indirectInout, callee.isDeinitBarrier,
             let s = v.accessBase.nsilAllocStack { s.bridged.node.flags[NsilBit.lexical] = true }
        } else if a.convention.isGuaranteed {
          let s = soptScope(v, a, callee, owned: false)
          if s != .none { v = before.createBeginBorrow(of: v, isLexical: s == .lexical); borrows.append(v) }
        } else if a.convention.isConsumed && soptScope(v, a, callee, owned: true) == .lexical {
          let move = before.bridged.createMoveValue(v.bridged, true, false, false)
          v = move.getAs(MoveValueInst.self)
        }
      }
      cloner.values[a.bridged.obj] = v.bridged.obj
    }

    // The code after the call.
    let block = apply.parentBlock
    var normal: BasicBlock? = nil, error: BasicBlock? = nil
    var resume: (from: BasicBlock, to: BasicBlock)? = nil, unwind: (from: BasicBlock, to: BasicBlock)? = nil
    var scopeEnds: [Instruction] = []       // borrows end in front of these
    var endBorrows: [Instruction] = []
    var result: Value? = nil
    switch apply {
    case let a as ApplyInst:
      let b = c.splitBlock(after: a)
      let ownership: Ownership = !caller.hasOwnership || a.type.isAddress ? .none : a.ownership
      result = b.addArgument(type: a.type, ownership: ownership, c)
      a.uses.replaceAll(with: result!, c)
      normal = b
      scopeEnds = [b.instructions.first!]
    case let t as TryApplyInst:
      normal = t.normalBlock
      error = t.errorBlock
      scopeEnds = [normal!.instructions.first!, error!.instructions.first!]
    case let b as BeginApplyInst:
      normal = c.splitBlock(after: b)
      for u in Array(b.token.uses.map { $0.instruction }) {
        switch u {
        case is EndApplyInst, is AbortApplyInst:
          let from = u.parentBlock, to = c.splitBlock(before: u)
          if u is EndApplyInst { resume = (from, to) } else { unwind = (from, to) }
          scopeEnds.append(u.next!)
        case is EndBorrowInst: endBorrows.append(u); scopeEnds.append(u.next!)
        case let d as MarkDependenceInst:
          // What the coroutine made is visible itself after inlining.
          d.uses.replaceAll(with: d.value, c)
          c.erase(instruction: d)
        case is MarkDependenceAddrInst: c.erase(instruction: u)
        default: break
        }
      }
    default: fatalError("silopt: not a full apply")
    }
    for i in scopeEnds {
      let b = Builder(before: i, location: location, c)
      for v in borrows { b.createEndBorrow(of: v) }
    }

    // The callee's code goes into the call's block. A begin_apply is used until the end;
    // it moves out of the way.
    let removed: BasicBlock? = apply is BeginApplyInst ? c.createBlock(after: block) : nil
    var tail: Instruction? = nil
    if let removed {
      let end = Builder(atEndOf: removed, location: location, c).createUnreachable()
      m.move(call.obj, before: end.bridged.obj)
      tail = end
    } else {
      m.callLog?.inlined = call.obj
      m.eraseInst(call.obj)
    }
    let order = cloner.cloneBlocks(from: entry.bridged.obj, to: block.bridged.obj)
    if callee.hasOwnership && !caller.hasOwnership {
      soptLowerClonedOwnership(order.map { BridgedBasicBlock(cloner.blocks[$0]!).block }, in: caller, c)
    }

    // Ways out.
    var yielded: [Value] = [], hasYield = false, enclosing: [Value] = []
    for old in order {
      let b = BridgedBasicBlock(cloner.blocks[old]!).block, t = b.terminator
      let at = Builder(before: t, c)
      func leave(_ to: BasicBlock?, _ v: [Value]) {
        if let to { at.createBranch(to: to, arguments: v) } else { at.createUnreachable() }
        c.erase(instruction: t)
      }
      switch t {
      case let y as YieldInst:
        hasYield = true
        let call = apply as! BeginApplyInst
        for (o, v) in zip(y.operands, call.yieldedValues) {
          var w = o.value
          if caller.hasOwnership && w.ownership == .owned && v.ownership != .owned {
            w = at.createBeginBorrow(of: w)
            yielded.append(w)
          }
          v.uses.replaceAll(with: w, c)
        }
        let onResume = y.resumeBlock, onUnwind = y.unwindBlock
        for (side, target) in [(resume, onResume), (unwind, onUnwind)] {
          guard let side else { continue }
          let b = Builder(atEndOf: side.from, location: location, c)
          for v in yielded.reversed() { b.createEndBorrow(of: v) }
          b.createBranch(to: target)
        }
        leave(normal, [])
      case _ where t.nsilAsReturnInstruction != nil:
        let v = t.operands[0].value
        if apply is BeginApplyInst {
          if let resume {
            let end = resume.to.instructions.first as! EndApplyInst
            end.uses.replaceAll(with: v, c)
          }
          leave(resume?.to, [])
        } else {
          if t is ReturnBorrowInst { enclosing = t.operands.dropFirst().map { $0.value } }
          leave(normal, [v])
        }
      case is UnwindInst: leave(unwind?.to, [])
      case is ThrowInst: leave(error, [t.operands[0].value])
      case is ThrowAddrInst: leave(error, [])
      // What the caller has not ended yet has to end here.
      case is UnreachableInst: if caller.hasOwnership { c.setNeedCompleteLifetimes(to: true) }
      default: break
      }
    }
    if !enclosing.isEmpty, let result = result as? Argument {
      // The borrows that the callee returned from end where the result does.
      soptEndEnclosing(enclosing, of: result, c)
    }

    if let removed, let tail, let b = removed.instructions.first as? BeginApplyInst {
      if !hasYield {
        for side in [resume, unwind] { if let side { Builder(atEndOf: side.from, location: location, c).createUnreachable() } }
        for v in b.yieldedValues { v.uses.replaceAll(with: Undef.get(type: v.type, c), c) }
        // Nothing leads to the code after the call now, if the callee can't return either.
      }
      for side in [resume, unwind] { if let side, let i = side.to.instructions.first { c.erase(instruction: i) } }
      if let a = b.calleeAllocation { for u in Array(a.uses.map { $0.instruction }) { c.erase(instruction: u) } }
      if !endBorrows.isEmpty {
        // Here the coroutine is dropped at the yield: end what is alive.
        var values: [Value] = []
        func add(_ old: Value) {
          guard let new = cloner.values[old.bridged.obj] else { return }
          let v = BridgedValue(obj: new).value
          if v.ownership != .none || v is BeginAccessInst || v is StoreBorrowInst { values.append(v) }
        }
        for old in order {
          let b = BridgedBasicBlock(old).block
          for a in b.arguments { add(a) }
          for i in b.instructions { for r in i.results { add(r) } }
        }
        values += yielded
        completeLifetimes(of: values, at: endBorrows, c)
        for e in endBorrows { c.erase(instruction: e) }
      }
      _ = tail
      c.erase(block: removed)
    }
    // What casts to and from a type parameter may be a cast of loadable values now.
    if mandatoryInline { for old in order { soptUseScalarCast(BridgedBasicBlock(cloner.blocks[old]!).block.terminator, c) } }
    c.notifyBranchesChanged()
    c.notifyInstructionsChanged()
    c.notifyCallsChanged()
    // The clones are next to the call's block, in the order in which they were made.
    let clones = Set(order.map { cloner.blocks[$0]! })
    var last = block
    while let n = last.next, clones.contains(n.bridged.obj) { last = n }
    return last
  }
}

/// Ends the borrows after the last uses of a guaranteed result, also of phis that it flows into
/// (SILInlineCloner::fixupReturnBorrow).
private func soptEndEnclosing(_ enclosing: [Value], of result: Argument, _ c: FunctionPassContext) {
  let enclosing = enclosing.filter { $0.ownership == .guaranteed }
  updateBorrowedFrom(for: CollectionOfOne(Phi(result)!), c)
  var updaters = enclosing.map { v -> SSAUpdater<FunctionPassContext> in
    var u = SSAUpdater(type: v.type, ownership: .guaranteed, c)
    u.addAvailableValue(v, in: v.parentBlock)
    return u
  }
  defer { for i in updaters.indices { updaters[i].deinitialize() } }
  func values(in b: BasicBlock) -> [Value] { updaters.indices.map { updaters[$0].getValue(atEndOf: b) } }

  var phis: [Argument] = [result], next = 0
  while next < phis.count {
    var range = InstructionRange(begin: phis[next].parentBlock.instructions.first!, c)
    defer { range.deinitialize() }
    var walker = InteriorUseWalker(definingValue: phis[next], ignoreEscape: true, visitInnerUses: false, c) { u in
      range.insert(u.instruction)
      if let phi = Phi(using: u), phi.value.ownership == .guaranteed, !phi.isReborrow, !phis.contains(where: { $0 == phi.value }) {
        phis.append(phi.value)
      }
      return .continueWalk
    }
    _ = walker.visitUses()
    walker.deinitialize()
    next += 1
    for e in Array(range.ends) {
      switch e {
      case is BranchInst: break       // goes on in a phi
      case let r where r.nsilAsReturnInstruction != nil:
        let old = r.operands.dropFirst().map { $0.value.bridged }
        let b = Builder(before: r, c)
        _ = b.bridged.createReturnBorrow(r.operands[0].value.bridged, old + values(in: r.parentBlock).map { $0.bridged })
        c.erase(instruction: r)
      case let t as TermInst:
        for s in t.successors { for v in values(in: s) { Builder(before: s.instructions.first!, c).createEndBorrow(of: v) } }
      default:
        let b = Builder(after: e, c)
        for v in values(in: e.parentBlock) { b.createEndBorrow(of: v) }
      }
    }
    for e in Array(range.exits) {
      let b = Builder(before: e, c)
      for v in values(in: e.parentBlock) { b.createEndBorrow(of: v) }
    }
  }
  for u in updaters { updateGuaranteedPhis(phis: u.insertedPhis, c) }
}

extension AccessBase {
  var nsilAllocStack: AllocStackInst? {
    switch self {
    case .stack(let s): return s
    case .storeBorrow(let s): return s.destination.accessBase.nsilAllocStack
    default: return nil
    }
  }
}
