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

// MARK: Calls through a convert_function

/// The types that a function value is called with.
private func soptArgumentTypes(_ f: Value) -> [BridgedType] { nsilArgumentTypes(f.type.bridged.ast, f.parentFunction.hasLoweredAddresses) }
private func soptCalleeResult(_ f: Value) -> BridgedType { nsilResultType(f.type.bridged.ast, f.parentFunction.hasLoweredAddresses) }

/// Whether a call can call `f` instead of what `f` was converted to
/// (optimizeApplyOfConvertFunctionInst). `withoutError`: with an apply in place of a try_apply.
func soptCanCall(_ f: Value, _ a: FullApplySite, withoutError: Bool = false) -> Bool {
  let callee = a.callee
  if callee.type == f.type { return true }
  guard callee.type.bridged.ast.node.function != nil, f.type.bridged.ast.node.function != nil else { return false }
  if callee.type.hasArchetype || f.type.hasArchetype { return false }
  let old = soptArgumentTypes(callee), new = soptArgumentTypes(f)
  if old.count != new.count || new.contains(where: { $0.type.hasTypeParameter }) { return false }
  for (x, y) in zip(old, new) where x.isAddress() != y.isAddress() { return false }
  switch a {
  case is ApplyInst: return true
  case is TryApplyInst where withoutError: return true
  case is TryApplyInst:
    // Without an error, or with another result, the control flow would have to change.
    return f.type.bridged.ast.node.function!.errorResult != nil && soptCalleeResult(callee) == soptCalleeResult(f)
  default: return false
  }
}

/// The value as the type that a function that it was converted to has in its place
/// (castValueToABICompatibleType). Optionals become others without a switch: their bits agree.
func soptForwardingCast(_ value: Value, to t: Type, _ b: Builder) -> SingleValueInstruction {
  let f = value.parentFunction, x = t.bridged.ast
  func object(_ y: BridgedASTType) -> Type { BridgedType(y.node.children[0]).type }
  var v = value
  if t.isObject && x.isOptional() && !v.type.bridged.ast.isOptional() {
    let some = b.createOptionalSome(operand: v, type: BridgedType(v.type.bridged.ast.getOptionalType()).type)
    if some.type == t { return some }
    v = some
  }
  if t.isExactSuperclass(of: v.type) { return b.createUpcast(from: v, to: t) }
  if x.isOptional() && v.type.bridged.ast.isOptional() && object(x).isExactSuperclass(of: object(v.type.bridged.ast)) { return b.createUpcast(from: v, to: t) }
  // SILBuilder::createUncheckedForwardingCast.
  if v.type.isTrivial(in: f) && t.isTrivial(in: f) { return b.createUncheckedTrivialBitCast(from: v, to: t) }
  if v.type.isClass && t.isClass { return b.createUncheckedRefCast(from: v, to: t) }
  if f.hasOwnership { return b.createUncheckedValueCast(from: v, to: t) }
  return b.bridged.createUncheckedBitwiseCast(v.bridged, t.bridged).instruction as! SingleValueInstruction
}

func soptConvertedArguments(of a: FullApplySite, for f: Value, _ b: Builder) -> (arguments: [Value], borrows: [Value]) {
  if a.callee.type == f.type { return (Array(a.arguments), []) }
  var r: [Value] = [], borrows: [Value] = []
  let old = soptArgumentTypes(a.callee), new = soptArgumentTypes(f)
  for (i, o) in a.argumentOperands.enumerated() {
    if i >= new.count || old[i] == new[i] { r.append(o.value); continue }
    if new[i].isAddress() { r.append(b.createUncheckedAddrCast(from: o.value, to: new[i].type)); continue }
    var v = o.value
    if v.ownership == .owned && !o.endsLifetime {
      v = b.createBeginBorrow(of: v)
      borrows.append(v)
    }
    r.append(soptForwardingCast(v, to: new[i].type, b))
  }
  return (r, borrows)
}

/// The users that end the closure or a copy of it, copies after their users. `isDead`: nothing
/// else uses it.
private func soptDestroys(_ c: SingleValueInstruction) -> (users: [Instruction], isDead: Bool) {
  var r: [Instruction] = [], work: [SingleValueInstruction] = [c], isDead = true
  while let v = work.popLast() {
    for u in v.uses {
      switch u.instruction {
      case let i as CopyValueInst: r.append(i); work.append(i)
      case let i as MoveValueInst: r.append(i); work.append(i)
      case let i as BeginBorrowInst: r.append(i); work.append(i)
      case let i as ConvertEscapeToNoEscapeInst: r.append(i); work.append(i)
      case let i as ConvertFunctionInst: r.append(i); work.append(i)
      case let i as MarkDependenceInst where u.index == 0: r.append(i); work.append(i)
      case let i where i is DestroyValueInst || i is EndBorrowInst || i is StrongReleaseInst || i is StrongRetainInst
             || i is ReleaseValueInst || i is RetainValueInst || i is DebugValueInst:
        r.append(i)
      default: isDead = false
      }
    }
  }
  return (r.reversed(), isDead)
}

extension BridgedPassContext {
  private func destroy(_ v: Value, _ b: Builder, _ c: FunctionPassContext) {
    if v.type.isAddress { soptEmitDestroy(address: v, b, c) }
    else if v.parentFunction.hasOwnership { if !v.type.isTrivial(in: v.parentFunction) { b.createDestroyValue(operand: v) } }
    else { soptEmitRelease(v, b, c) }
  }

  /// Destroys `v` where the closure's life ends. A temporary's memory goes, too.
  private func end(_ v: Value, _ ends: [Instruction], _ c: FunctionPassContext) {
    for i in ends {
      let b = Builder(before: i, c)
      destroy(v, b, c)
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
        case let i as ConvertFunctionInst: work.append(i)
        case let i as MarkDependenceInst where u.index == 0 && i.value.type.isNoEscapeFunction: work.append(i)
        default:
          if let a = u.instruction.nsilAsFullApplySite, u.index == 0, !a.hasSubstitutions, soptCanCall(p, a) { calls.append(a) }
        }
      }
    }
    if calls.isEmpty { return false }

    // What the context owns lives as long as the closure: calls after the closure's end
    // need copies of their own.
    let once = closure.PartialApplyInst_getExecutionSemantics().hasValue
    var kept = p.isOnStack ? [] : soptConsumedArguments(p, trivialAddresses: true)
    if p.isOnStack && once {
      for o in p.argumentOperands {
        // Memory that the closure owns can't be copied to live longer.
        if o.value.type.isAddress && info.parameters[first + o.index - 1].convention == .Indirect_In { return false }
        if o.endsLifetime { kept.append(o) }
      }
    }
    for o in p.argumentOperands where o.value is StoreBorrowInst { kept.append(o) }
    if kept.contains(where: { $0.value.type.isMoveOnly }) { return false }
    // A generic or indirect context value needs an address of its own.
    var copies: [SwiftObject: Value] = [:]
    if !kept.isEmpty {
      var users: [Instruction] = calls.map { $0 as Instruction }
      users += soptDestroys(p).users
      guard let ends = frontier(p, users.filter { !($0 is DebugValueInst) }, c) else { return false }
      let b = Builder(before: p, c)
      for o in kept where copies[o.value.bridged.obj] == nil {
        let v = o.value, copy: Value
        if v.type.isAddress {
          let s = b.createAllocStack(v.type.objectType)
          b.createCopyAddr(from: v, to: s, takeSource: false, initializeDest: true)
          copy = s
        } else if ownership { copy = b.createCopyValue(operand: v) }
        else { soptEmitRetain(v, b); copy = v }
        copies[v.bridged.obj] = copy
        end(copy, ends, c)
      }
    }

    for call in calls {
      let b = Builder(before: call, c)
      var (arguments, borrows) = soptConvertedArguments(of: call, for: p, b)
      var after: [(Builder) -> ()] = borrows.map { x in { $0.createEndBorrow(of: x) } }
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
          else { soptEmitRetain(v, b) }
        }
        arguments.append(v)
      }
      if p.calleeConvention != .directGuaranteed, !p.isOnStack {
        // The call consumed the closure.
        let f = call.callee
        after.append { self.destroy(f, $0, c) }
      }
      func finish(_ i: Instruction) { let b = Builder(before: i, c); for f in after { f(b) } }
      let subs = p.substitutionMap
      // The closure may have been converted to a type that throws.
      let throwing = p.callee.type.bridged.ast.node.function!.errorResult != nil
      switch call {
      case let a as ApplyInst:
        let n = b.createApply(function: p.callee, subs, arguments: arguments, isNonThrowing: throwing && a.isNonThrowing, isNonAsync: a.isNonAsync)
        a.uses.replaceAll(with: n.type == a.type ? n : soptForwardingCast(n, to: a.type, b), c)
        finish(a)
      case let t as TryApplyInst:
        _ = b.createTryApply(function: p.callee, subs, arguments: arguments, normalBlock: t.normalBlock, errorBlock: t.errorBlock,
                             isNonAsync: t.isNonAsync)
        for s in [t.normalBlock, t.errorBlock] { finish(s.instructions.first!) }
      case let a as BeginApplyInst:
        let n = b.createBeginApply(function: p.callee, subs, arguments: arguments, isNonThrowing: throwing && a.isNonThrowing, isNonAsync: a.isNonAsync)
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
      // A borrow of the closure keeps what it captured alive up to where upstream's stays, in
      // the mandatory passes and at -Onone: then destroys of that aren't hoisted either.
      let module = p.parentFunction.bridged.node.module
      let throughBorrows = module.stage != .Raw && module.optimizes
      var dead: [Instruction] = [], work: [SingleValueInstruction] = [p]
      while let v = work.popLast() {
        for u in v.uses {
          switch u.instruction {
          case let m as MarkDependenceInst where u.index == 0: dead.append(m); work.append(m)
          case let b as BeginBorrowInst where throughBorrows: dead.append(b); work.append(b)
          case let x where x is DeallocStackInst || x is DestroyValueInst || x is EndBorrowInst || x is StrongReleaseInst
                 || x is ReleaseValueInst: dead.append(x)
          case is DebugValueInst: break
          default: return false
          }
        }
      }
      let info = closure.ApplySite_getSubstitutedCalleeType().node.function!
      if closure.PartialApplyInst_getExecutionSemantics().hasValue {
        let first = info.parameters.count - p.argumentOperands.count, b = Builder(before: p, c)
        for (k, o) in p.argumentOperands.enumerated()
          where o.endsLifetime || o.value.type.isAddress && info.parameters[first + k].convention == .Indirect_In {
          destroy(o.value, b, c)
        }
      }
      for d in dead.reversed() { c.erase(instruction: d) }
      c.erase(instruction: p)
      return true
    }
    if !(i is PartialApplyInst) && !(i is ThinToThickFunctionInst) { return false }
    let (dead, isDead) = soptDestroys(i)
    if !isDead { return false }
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
        for o in arguments { destroy(o.value, b, c) }
      }
    }
    for d in dead where !(d is DebugValueInst) { c.erase(instruction: d) }
    c.erase(instruction: i)
    return true
  }
}
