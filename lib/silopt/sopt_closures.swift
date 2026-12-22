// Folding a partial_apply into the calls of its closure, and removing closures that
// nothing calls (PartialApplyCombiner.cpp, and tryDeleteDeadClosure in InstOptUtils.cpp).

/// Arguments that the closure's context owns (getConsumedPartialApplyArgs).
private func soptConsumedArguments(_ p: PartialApplyInst, trivialAddresses: Bool) -> [Operand] {
  let info = p.bridged.ApplySite_getSubstitutedCalleeType().node.function!
  let first = info.parameters.count - p.argumentOperands.count
  var r: [Operand] = []
  for (i, o) in p.argumentOperands.enumerated() {
    let k = info.parameters[first + i].convention
    if k == .Indirect_Inout || k == .Indirect_InoutAliasable { continue }
    let v = o.value
    if v.type.isTrivial(in: p.parentFunction) && !(trivialAddresses && v.type.isAddress) { continue }
    r.append(o)
  }
  return r
}

/// The users that end the closure or a copy of it, copies after their users; nil if
/// something else uses it.
private func soptDestroys(_ c: SingleValueInstruction) -> [Instruction]? {
  var r: [Instruction] = [], work: [SingleValueInstruction] = [c], isDead = true
  while let v = work.popLast() {
    for u in v.uses {
      switch u.instruction {
      case let i as CopyValueInst: r.append(i); work.append(i)
      case let i as MoveValueInst: r.append(i); work.append(i)
      case let i as BeginBorrowInst: r.append(i); work.append(i)
      case let i as ConvertEscapeToNoEscapeInst where i.uses.ignoreDebugUses.isEmpty: r.append(i)
      case let i where i is DestroyValueInst || i is EndBorrowInst || i is StrongReleaseInst || i is StrongRetainInst
             || i is ReleaseValueInst || i is RetainValueInst || i is DeallocStackInst || i is FixLifetimeInst || i is DebugValueInst:
        r.append(i)
      default: isDead = false
      }
    }
  }
  return isDead ? r.reversed() : nil
}

extension BridgedPassContext {
  private func destroy(_ v: Value, _ b: Builder) {
    if v.type.isAddress { b.createDestroyAddr(address: v) }
    else if v.type.isTrivial(in: v.parentFunction) { return }
    else if v.parentFunction.hasOwnership { b.createDestroyValue(operand: v) }
    else { b.createReleaseValue(operand: v) }
  }

  /// Destroys `v` where the closure's life ends. A temporary's memory goes, too.
  private func end(_ v: Value, _ ends: [Instruction], _ c: FunctionPassContext) {
    for i in ends {
      let b = Builder(before: i, c)
      destroy(v, b)
      if v is AllocStackInst { b.createDeallocStack(v) }
    }
    if v is AllocStackInst { c.notifyInvalidatedStackNesting() }
  }

  /// The points after the last ones of `users`, and those where the closure is not needed
  /// any more on another way.
  private func frontier(_ p: Instruction, _ users: [Instruction], _ c: FunctionPassContext) -> [Instruction]? {
    var range = InstructionRange(begin: p, c)
    defer { range.deinitialize() }
    for u in users { range.insert(u) }
    var r: [Instruction] = []
    for e in range.ends {
      if let t = e as? TermInst {
        for s in t.successors { if s.singlePredecessor == nil { return nil }; r.append(s.instructions.first!) }
      } else { r.append(e.next!) }
    }
    for e in range.exits { r.append(e) }
    return r
  }

  public func tryOptimizeApplyOfPartialApply(_ closure: BridgedInstruction) -> Bool {
    let p = closure.getAs(PartialApplyInst.self), c = FunctionPassContext(_bridged: context.bridged)
    let info = closure.ApplySite_getSubstitutedCalleeType().node.function!
    let ownership = p.parentFunction.hasOwnership
    if info.results.contains(where: { $0.convention == .UnownedInnerPointer }) { return false }
    let first = info.parameters.count - p.argumentOperands.count
    // Calls of the closure or of what it's converted to.
    var work: [Value] = [p], calls: [FullApplySite] = []
    while let v = work.popLast() {
      for u in v.uses {
        switch u.instruction {
        case let i as CopyValueInst: work.append(i)
        case let i as BeginBorrowInst: work.append(i)
        case let i as MoveValueInst: work.append(i)
        case let i as ConvertEscapeToNoEscapeInst: work.append(i)
        case let i as MarkDependenceInst where u.index == 0 && i.value.type.isNoEscapeFunction: work.append(i)
        default:
          if let a = u.instruction.nsilAsFullApplySite, u.index == 0, !a.hasSubstitutions { calls.append(a) }
        }
      }
    }
    if calls.isEmpty { return false }

    // What the context owns lives as long as the closure: calls after the closure's end
    // need copies of their own.
    let once = info.executionSemantics != nil
    var kept = p.isOnStack ? [] : soptConsumedArguments(p, trivialAddresses: true)
    if p.isOnStack && once {
      for o in p.argumentOperands {
        if o.endsLifetime { kept.append(o) } else if o.value.type.isAddress && info.parameters[first + o.index - 1].convention == .Indirect_In { return false }
      }
    }
    for o in p.argumentOperands where o.value is StoreBorrowInst { kept.append(o) }
    if kept.contains(where: { $0.value.type.isMoveOnly }) { return false }
    // A generic or indirect context value needs an address of its own.
    var copies: [SwiftObject: Value] = [:]
    if !kept.isEmpty {
      var users: [Instruction] = calls.map { $0 as Instruction }
      users += soptDestroys(p) ?? []
      guard let ends = frontier(p, users, c) else { return false }
      let b = Builder(before: p, c)
      for o in kept where copies[o.value.bridged.obj] == nil {
        let v = o.value, copy: Value
        if v.type.isAddress {
          let s = b.createAllocStack(v.type.objectType)
          b.createCopyAddr(from: v, to: s, takeSource: false, initializeDest: true)
          copy = s
        } else if ownership { copy = b.createCopyValue(operand: v) }
        else { b.createRetainValue(operand: v); copy = v }
        copies[v.bridged.obj] = copy
        end(copy, ends, c)
      }
    }

    for call in calls {
      let b = Builder(before: call, c)
      var arguments = Array(call.arguments), after: [(Builder) -> ()] = []
      for (i, o) in p.argumentOperands.enumerated() {
        var v = copies[o.value.bridged.obj] ?? o.value
        let convention = info.parameters[first + i].convention
        if convention == .Direct_Owned || convention == .Indirect_In || convention == .Pack_Owned {
          // The callee destroys it.
          if v.type.isAddress {
            let s = b.createAllocStack(v.type.objectType)
            b.createCopyAddr(from: v, to: s, takeSource: false, initializeDest: true)
            after.append { $0.createDeallocStack(s) }
            c.notifyInvalidatedStackNesting()
            v = s
          } else if ownership { if v.ownership != .none { v = b.createCopyValue(operand: v) } }
          else if !v.type.isTrivial(in: p.parentFunction) { b.createRetainValue(operand: v) }
        } else if ownership, convention == .Direct_Guaranteed, v.ownership == .owned {
          let w = b.createBeginBorrow(of: v)
          after.append { $0.createEndBorrow(of: w) }
          v = w
        }
        arguments.append(v)
      }
      if p.calleeConvention != .directGuaranteed, !p.isOnStack {
        // The call consumed the closure.
        let f = call.callee
        after.append { self.destroy(f, $0) }
      }
      func finish(_ i: Instruction) { let b = Builder(before: i, c); for f in after { f(b) } }
      let subs = p.substitutionMap
      switch call {
      case let a as ApplyInst:
        let n = b.createApply(function: p.callee, subs, arguments: arguments, isNonThrowing: a.isNonThrowing, isNonAsync: a.isNonAsync)
        a.uses.replaceAll(with: n, c)
        finish(a)
      case let t as TryApplyInst:
        _ = b.createTryApply(function: p.callee, subs, arguments: arguments, normalBlock: t.normalBlock, errorBlock: t.errorBlock,
                             isNonAsync: t.isNonAsync)
        for s in [t.normalBlock, t.errorBlock] { finish(s.instructions.first!) }
      case let a as BeginApplyInst:
        let n = b.createBeginApply(function: p.callee, subs, arguments: arguments, isNonThrowing: a.isNonThrowing, isNonAsync: a.isNonAsync)
        for (o, v) in zip(a.results, n.results) { o.uses.replaceAll(with: v, c) }
        for u in Array(n.token.uses.map { $0.instruction }) where !(u is MarkDependenceInst) { finish(u.next!) }
      default: continue
      }
      c.erase(instruction: call)
    }
    return true
  }

  public func tryDeleteDeadClosure(_ closure: BridgedInstruction, _ needKeepArgsAlive: Bool) -> Bool {
    let i = closure.getAs(SingleValueInstruction.self), c = FunctionPassContext(_bridged: context.bridged)
    if let p = i as? PartialApplyInst, p.isOnStack {
      var dead: [Instruction] = [], work: [SingleValueInstruction] = [p]
      while let v = work.popLast() {
        for u in v.uses {
          switch u.instruction {
          case let m as MarkDependenceInst where u.index == 0: dead.append(m); work.append(m)
          case let b as BeginBorrowInst: dead.append(b); work.append(b)
          case let x where x is DeallocStackInst || x is DestroyValueInst || x is EndBorrowInst || x is StrongReleaseInst
                 || x is ReleaseValueInst: dead.append(x)
          case is DebugValueInst: break
          default: return false
          }
        }
      }
      let info = closure.ApplySite_getSubstitutedCalleeType().node.function!
      if info.executionSemantics != nil {
        let first = info.parameters.count - p.argumentOperands.count, b = Builder(before: p, c)
        for (k, o) in p.argumentOperands.enumerated()
          where o.endsLifetime || o.value.type.isAddress && info.parameters[first + k].convention == .Indirect_In {
          destroy(o.value, b)
        }
      }
      for d in dead.reversed() { c.erase(instruction: d) }
      c.erase(instruction: p)
      return true
    }
    if !(i is PartialApplyInst) && !(i is ThinToThickFunctionInst) { return false }
    guard let dead = soptDestroys(i) else { return false }
    if let p = i as? PartialApplyInst {
      let arguments = soptConsumedArguments(p, trivialAddresses: false)
      if needKeepArgsAlive && !arguments.isEmpty {
        if arguments.contains(where: { $0.value.type.isMoveOnly }) { return false }
        guard let ends = frontier(p, dead.filter { !($0 is DebugValueInst) }, c) else { return false }
        for o in arguments {
          var v = o.value
          if v.type.isAddress {
            let b = Builder(before: p, c), s = b.createAllocStack(v.type.objectType)
            b.createCopyAddr(from: v, to: s, takeSource: true, initializeDest: true)
            v = s
          }
          end(v, ends, c)
        }
      } else {
        let b = Builder(before: p, c)
        for o in arguments { destroy(o.value, b) }
      }
    }
    for d in dead where !(d is DebugValueInst) { c.erase(instruction: d) }
    c.erase(instruction: i)
    return true
  }
}
