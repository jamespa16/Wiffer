// simplify-cfg, continued: conditional terminators, and blocks that end in `unreachable`.

/// A block that does nothing but branch on, seen from one of its predecessors.
struct SoptTrampoline {
  let destination: BasicBlock
  let arguments: [Value]

  init?(from source: BasicBlock, over b: BasicBlock, _ c: FunctionPassContext) {
    for i in b.instructions where !(i is DebugValueInst || i is DebugStepInst || i is TermInst) { return nil }
    guard let br = b.terminator as? BranchInst else { return nil }
    // Not if it only leads back to itself.
    var visited = BasicBlockSet(c), next: BranchInst? = br
    defer { visited.deinitialize() }
    while let n = next {
      let t = n.targetBlock
      if !visited.insert(t) { break }
      if t == b { return nil }
      next = t.terminator as? BranchInst
    }
    for a in b.arguments { guard let u = a.uses.singleUse, u.instruction == br else { return nil } }
    var values: [Value] = []
    for v in br.operands.values {
      if v is Undef { values.append(v); continue }
      let at = v.parentBlock
      if at == br.targetBlock { return nil }
      if at != b { values.append(v); continue }
      guard let a = v as? Argument, let s = source.terminator as? BranchInst else { return nil }
      values.append(s.operands[a.index].value)
    }
    destination = br.targetBlock
    arguments = values
  }

  func isSame(as t: SoptTrampoline) -> Bool {
    destination == t.destination && arguments.count == t.arguments.count && zip(arguments, t.arguments).allSatisfy { $0 == $1 }
  }

  /// Its destination gets another terminator in front: the arguments are no phis any more.
  func eraseArguments(_ c: FunctionPassContext) {
    for (a, v) in zip(destination.arguments, arguments) {
      if let borrowed = Phi(a)?.borrowedFrom { borrowed.replace(with: v, c) }
      a.uses.replaceAll(with: v, c)
    }
    destination.eraseAllArguments(c)
  }
}

private extension BasicBlock {
  /// The cond_fail that comes before every other side effect.
  var firstCondFail: CondFailInst? {
    var next = bridged.node.first
    while let p = next {
      let n = nsilInst(p)
      if n.nsilKind == .condFailInst { return p.getAs(CondFailInst.self) }
      switch BridgedInstruction(p).getMemBehavior() {
      case .None, .MayRead: break
      default: return nil
      }
      if n.nsilKind == .unconditionalCheckedCastInst || n.nsilKind == .unconditionalCheckedCastAddrInst { return nil }
      next = n.nsilNext
    }
    return nil
  }
  var isOnlyUnreachable: Bool {
    instructions.allSatisfy { $0 is EndBorrowInst || $0 is DestroyValueInst || $0 is EndLifetimeInst || $0 is DeallocStackInst || $0 is UnreachableInst }
  }
}

extension SoptCFG {
  /// Skips `xor -1`. Nil if `once` is set and something else uses the inverted value as well.
  private func withoutInversion(_ v: Value, _ inverted: inout Bool, once: Bool = false) -> Value? {
    var v = v
    while let b = v as? BuiltinInst {
      if once && !b.uses.isSingleUse { return nil }
      guard b.id == .Xor, b.operands.count == 2 else { break }
      if isAllOnes(b.operands[1].value) { v = b.operands[0].value }
      else if isAllOnes(b.operands[0].value) { v = b.operands[1].value }
      else { break }
      inverted.toggle()
    }
    return v
  }
  private func isAllOnes(_ v: Value) -> Bool { values.literal(v).map { $0.bits == SoptInteger.mask($0.width) } ?? false }

  private func createCondFail(like c: CondFailInst, _ condition: Value, inverted: Bool, before i: Instruction) {
    let b = Builder(before: i, context)
    var x = condition
    if inverted {
      let ones = b.createIntegerLiteral(-1, type: x.type)
      x = b.createBuiltinBinaryFunction(name: "xor", operandType: x.type, resultType: x.type, arguments: [x, ones])
    }
    _ = b.bridged.createCondFail(x.bridged, c.message._bridged)
    context.notifyInstructionsChanged()
  }

  // MARK: cond_br

  func simplify(_ c: CondBranchInst) -> Bool {
    simplifyOperands(c)
    let b = c.parentBlock, yes = c.trueBlock, no = c.falseBlock
    if let l = values.literal(c.condition) {
      let condition = c.condition as! IntegerLiteralInst
      let (live, dead) = l.bits != 0 ? (yes, no) : (no, yes)
      branch(c, to: live)
      if condition.uses.isEmpty { context.erase(instruction: condition) }
      add(b)
      addWithPredecessors(dead)
      add(live)
      return true
    }
    // cond_br (not x), a, b -> cond_br x, b, a
    if let x = c.condition.soptWithoutExpect as? BuiltinInst, x.id == .Xor, isAllOnes(x.operands[1].value) {
      let builder = Builder(before: c, context)
      var condition = x.operands[0].value
      if let e = c.condition as? BuiltinInst, e.soptIsExpect, e.operands.count > 1, let l = values.literal(e.operands[1].value) {
        let other = builder.createIntegerLiteral(l.bits == 0 ? -1 : 0, type: e.operands[1].value.type)
        condition = builder.createBuiltin(name: e.name, type: e.type, arguments: [condition, other])
      }
      builder.createCondBranch(condition: condition, trueBlock: no, falseBlock: yes)
      context.erase(instruction: c)
      add(b)
      return true
    }
    // Not to the block itself: values from one round to the next need a phi.
    let first = SoptTrampoline(from: b, over: yes, context)
    if let t = first, t.destination.hasSinglePredecessor, t.destination != b { skip(t, yes, t.destination, no); return true }
    let second = SoptTrampoline(from: b, over: no, context)
    if let t = second, t.destination.hasSinglePredecessor, t.destination != b { skip(t, no, yes, t.destination); return true }
    func skip(_ t: SoptTrampoline, _ over: BasicBlock, _ yes: BasicBlock, _ no: BasicBlock) {
      t.eraseArguments(context)
      Builder(before: c, context).createCondBranch(condition: c.condition, trueBlock: yes, falseBlock: no)
      context.erase(instruction: c)
      removeIfDead(over)
      add(b)
    }
    // Both ways lead to the same block with the same arguments.
    var same: SoptTrampoline? = nil
    if yes == no { branch(c, to: yes); add(b); return true }
    if let t = first, t.destination == no, t.arguments.isEmpty { same = t }
    else if let t = second, t.destination == yes, t.arguments.isEmpty { same = t }
    else if let t = first, let u = second, t.isSame(as: u) { same = t }
    if let same {
      branch(c, to: same.destination, same.arguments)
      add(b)
      removeIfDead(yes)
      removeIfDead(no)
      return true
    }
    if let s = c.condition as? SelectEnumInst, selectFirstCase(s, c) { return true }
    // A way that is certain to fail becomes a cond_fail.
    if let f = certainFailure(yes, c.condition, inverted: false) { fail(f, inverted: false, dead: yes, live: no); return true }
    if let f = certainFailure(no, c.condition, inverted: true) { fail(f, inverted: true, dead: no, live: yes); return true }
    return false
    func fail(_ f: CondFailInst, inverted: Bool, dead: BasicBlock, live: BasicBlock) {
      createCondFail(like: f, c.condition, inverted: inverted, before: c)
      branch(c, to: live)
      add(b)
      addWithPredecessors(dead)
      add(live)
    }
  }

  /// Asks about the first of two cases, not the second: then equal questions look the same.
  private func selectFirstCase(_ s: SelectEnumInst, _ c: CondBranchInst) -> Bool {
    let cases = s.bridged.SelectEnumInst_cases()
    guard let k = cases.first, k == 1, s.operands.count >= 3, let all = s.enumOperand.value.type.getEnumCases(in: function), Array(all).count == 2 else { return false }
    let builder = Builder(before: s, context)
    let new = builder.bridged.createSelectEnum(s.enumOperand.value.bridged, s.type.bridged,
      [(0, s.operands[1].value.bridged), (1, s.operands[2].value.bridged)], OptionalBridgedValue(obj: nil)).instruction as! SelectEnumInst
    let (yes, no) = (c.trueBlock, c.falseBlock)
    Builder(before: c, context).createCondBranch(condition: new, trueBlock: no, falseBlock: yes)
    context.erase(instruction: c)
    if s.uses.isEmpty { context.erase(instruction: s) }
    add(new.parentBlock)
    add(yes)
    add(no)
    return true
  }

  /// A cond_fail that fails for sure if the condition sent us to the block.
  private func certainFailure(_ b: BasicBlock, _ condition: Value, inverted: Bool) -> CondFailInst? {
    var at = b
    if let br = b.terminator as? BranchInst {
      for i in b.instructions where i.mayHaveSideEffects { return nil }
      at = br.targetBlock
    }
    guard let f = at.firstCondFail else { return nil }
    if let l = values.literal(f.condition) { return l.bits != 0 ? f : nil }
    var inverted = inverted
    let x = withoutInversion(condition, &inverted), y = withoutInversion(f.condition, &inverted)
    return x! == y! && !inverted ? f : nil
  }

  /// Lets a cond_fail of a phi that is constant for some predecessor fail there.
  @discardableResult
  func moveCondFail(fromStartOf b: BasicBlock) -> Bool {
    if b.arguments.isEmpty { return false }
    guard let f = b.firstCondFail else { return false }
    var inverted = false
    guard let a = withoutInversion(f.condition, &inverted, once: true) as? Argument, a.parentBlock == b, let phi = Phi(a), a.uses.isSingleUse
    else { return false }
    if !phi.incomingValues.contains(where: { $0 is IntegerLiteralInst }) { return false }
    for o in phi.incomingOperands { createCondFail(like: f, o.value, inverted: inverted, before: o.instruction) }
    context.erase(instruction: f)
    return true
  }

  // MARK: Switches

  /// Goes to the target of a known case. True if the target has a phi for the payload now.
  func replaceSwitch(_ s: SwitchEnumInst, case k: Int, to t: BasicBlock) -> Bool {
    if t.arguments.isEmpty {
      if s.enumOp.ownership == .owned { Builder(before: s, context).createDestroyValue(operand: s.enumOp) }
      branch(s, to: t)
      return false
    }
    // A default gets the payload if it stands for one case, else the enum.
    let isWhole = t == s.getSuccessorForDefault() && s.getUniqueCase(forSuccessor: t) == nil && s.getUniqueCaseForDefault() == nil
    let v: Value = isWhole ? s.enumOp : Builder(before: s, context).createUncheckedEnumData(enum: s.enumOp, caseIndex: k, resultType: t.arguments[0].type)
    branch(s, to: t, [v])
    return true
  }

  func simplify(_ s: SwitchEnumInst) -> Bool {
    guard let k = knownCase(s.enumOp, in: s.parentBlock) else { return dropUnreachableCases(s) }
    let b = s.parentBlock, live = s.getSuccessor(forCaseIndex: k), dead = Array(s.successors.filter { $0 != live }), e = s.enumOp as? EnumInst
    if replaceSwitch(s, case: k, to: live) { updateGuaranteedPhis(phis: [Phi(live.arguments[0])!], context) }
    if let e, e.isTriviallyDead { context.erase(instruction: e) }
    add(b)
    for d in dead { addWithPredecessors(d) }
    add(live)
    return true
  }

  /// If all but one of the cases can't happen, there is nothing to ask.
  private func dropUnreachableCases(_ s: SwitchEnumInst) -> Bool {
    if s.numCases == 0 { return false }
    var live: BasicBlock? = nil
    for t in s.successors where !t.isOnlyUnreachable {
      if live != nil { return false }
      live = t
    }
    let b = s.parentBlock, t = live ?? s.successors[0], k = s.getUniqueCase(forSuccessor: t)
    if t.arguments.isEmpty {
      // A destroy_value would call the deinit of a noncopyable enum.
      if s.enumOp.ownership == .owned { Builder(before: s, context).createEndLifetime(of: s.enumOp) }
      branch(s, to: t)
    } else {
      let a = t.arguments[0], v: Value
      if let k = k ?? s.getUniqueCaseForDefault() { v = Builder(before: s, context).createUncheckedEnumData(enum: s.enumOp, caseIndex: k, resultType: a.type) }
      else { v = s.enumOp }
      a.uses.replaceAll(with: v, context)
      t.eraseAllArguments(context)
      branch(s, to: t)
    }
    add(b)
    add(t)
    return true
  }

  func simplify(_ s: SwitchValueInst) -> Bool {
    let b = s.parentBlock
    guard let v = values.literal(s.operands[0].value) else { return joinTargets(of: b) }
    let n = s.operands.count - 1, targets = Array(s.successors)
    var live: BasicBlock? = targets.count > n ? targets[n] : nil
    for k in 0 ..< n {
      guard let x = values.literal(s.operands[k + 1].value) else { return joinTargets(of: b) }
      if x.bits == v.bits { live = targets[k]; break }
    }
    guard let live else { return joinTargets(of: b) }
    branch(s, to: live)
    add(b)
    for t in targets where t != live { addWithPredecessors(t) }
    add(live)
    return true
  }

  /// A branch, if every way out leads to the same block with the same arguments.
  func joinTargets(of b: BasicBlock) -> Bool {
    var common: SoptTrampoline? = nil
    for s in b.successors {
      guard let t = SoptTrampoline(from: b, over: s, context) else { return false }
      if let c = common, !c.isSame(as: t) { return false }
      common = t
    }
    guard let c = common else { return false }
    let t = b.terminator, targets = Array(b.successors)
    if t.operands.contains(where: { $0.endsLifetime }) { return false }
    branch(t, to: c.destination, c.arguments)
    add(b)
    add(c.destination)
    for x in targets { removeIfDead(x) }
    return true
  }

  /// Names the case that a default stands for.
  func useCasesForDefaults() {
    for b in function.blocks {
      guard let s = b.terminator as? SwitchEnumInstBase, let d = s.getSuccessorForDefault(), let k = s.getUniqueCaseForDefault() else { continue }
      let cases: [(Int, BasicBlock)] = Array(s.cases.map { ($0.0, $0.1) }) + [(k, d)], builder = Builder(before: s, context)
      if s is SwitchEnumInst { builder.createSwitchEnum(enum: s.enumOp, cases: cases) }
      else { builder.createSwitchEnumAddr(enumAddress: s.enumOp, cases: cases) }
      context.erase(instruction: s)
    }
  }

  // MARK: Calls and ends

  /// A call that can't throw is an apply.
  func simplify(_ t: TryApplyInst) -> Bool {
    let normal = t.normalBlock, error = t.errorBlock, b = t.parentBlock
    var callee = t.callee
    if let f = nonThrowing(callee) { callee = f } else if !error.isOnlyUnreachable { return false }
    let builder = Builder(before: t, context)
    var arguments = Array(t.arguments), borrows: [Value] = []
    if callee != t.callee {
      if callee.ownership != .none || !soptCanCall(callee, t, withoutError: true) { return false }
      (arguments, borrows) = soptConvertedArguments(of: t, for: callee, builder)
      if t.operands[0].endsLifetime { builder.createDestroyValue(operand: t.callee) }
    }
    let new = builder.createApply(function: callee, t.substitutionMap, arguments: arguments,
                                  isNonThrowing: t.functionConvention.errorResult != nil && callee == t.callee, isNonAsync: t.isNonAsync,
                                  specializationInfo: t.specializationInfo)
    for x in borrows { builder.createEndBorrow(of: x) }
    let type = normal.arguments[0].type
    branch(t, to: normal, [new.type == type ? new : soptForwardingCast(new, to: type, builder)])
    add(b)
    add(normal)
    addWithPredecessors(error)
    return true
  }
  /// What was converted to a throwing function, if it is none itself.
  private func nonThrowing(_ f: Value) -> Value? {
    var v = f, steps = 0
    if let x = v as? ConvertEscapeToNoEscapeInst { v = x.fromFunction }
    guard let c = v as? ConvertFunctionInst, throwsError(c), !throwsError(c.fromFunction) else { return nil }
    v = c.fromFunction
    while steps < 100 {
      switch v {
      case let x as ConvertFunctionInst: v = x.fromFunction
      case let x as ConvertEscapeToNoEscapeInst: v = x.fromFunction
      case let x as ThinToThickFunctionInst: v = x.operand.value
      default: return throwsError(v) ? nil : v
      }
      steps += 1
    }
    return nil
  }

  private func throwsError(_ f: Value) -> Bool { f.type.bridged.ast.node.function?.errorResult != nil }

  /// Nothing needs to happen before `unreachable` that the program can't tell.
  func simplify(_ u: UnreachableInst) {
    let b = u.parentBlock
    var changed = false, onlyCounts: Bool? = nil
    for i in b.instructions.reversed() where i != u {
      switch i {
      case is StrongRetainInst, is StrongReleaseInst, is RetainValueInst, is ReleaseValueInst: break
      case is DeallocStackInst:
        // Only if everything before it goes, too.
        if onlyCounts == nil {
          onlyCounts = true
          var x: Instruction? = i
          while let y = x, onlyCounts! {
            onlyCounts = y is StrongRetainInst || y is StrongReleaseInst || y is RetainValueInst || y is ReleaseValueInst || y is DeallocStackInst
            x = y.previous
          }
        }
        if !onlyCounts! { return finish() }
      default: if i.mayHaveSideEffects { return finish() }
      }
      for r in i.results { r.uses.replaceAll(with: Undef.get(type: r.type, context), context) }
      context.erase(instruction: i)
      changed = true
    }
    finish()
    func finish() {
      if changed && b.isOnlyUnreachable { for p in b.predecessors { add(p) } }
    }
  }
}
