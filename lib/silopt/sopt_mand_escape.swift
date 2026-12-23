// "diagnose-invalid-escaping-captures": a closure that may outlive the call must not capture
// `inout` parameters or functions that don't escape themselves
// (lib/SILOptimizer/Mandatory/DiagnoseInvalidEscapingCaptures.cpp). Only errors: the code stays.

let soptInvalidEscapingCaptures = FunctionPass(name: "diagnose-invalid-escaping-captures") { (f: Function, c: FunctionPassContext) in
  if f.wasDeserializedCanonical { return }
  for i in f.instructions {
    if let p = i as? PartialApplyInst { checkClosure(p, f) }
    else if i is ApplyInst || i is TryApplyInst { checkCall(i.nsilAsFullApplySite!, f) }
  }
}

/// Values or operands still to look at, each one once.
private struct SoptUseWalk {
  private var work: [Operand] = [], seen: Set<SoptUseKey> = []
  mutating func add(usesOf v: Value) { for u in v.uses where seen.insert(SoptUseKey(user: SwiftObject(u.instruction), index: u.index)).inserted { work.append(u) } }
  mutating func next() -> Operand? { work.popLast() }
}
private struct SoptUseKey: Hashable { let user: SwiftObject, index: Int }

extension Instruction {
  /// The same function or reference in another form (`getSingleValueCopyOrCast`).
  fileprivate var soptIsCopyOrCast: Bool {
    switch self {
    case is CopyValueInst, is BeginBorrowInst, is BeginAccessInst, is MarkDependenceInst, is MoveValueInst, is ConvertFunctionInst,
         is ThinToThickFunctionInst, is UpcastInst, is UncheckedRefCastInst, is UncheckedAddrCastInst, is UncheckedTrivialBitCastInst,
         is UncheckedBitwiseCastInst, is UncheckedValueCastInst, is ConvertEscapeToNoEscapeInst: return true
    default: return false
    }
  }
  fileprivate var soptIsUninteresting: Bool { isIncidentalUse || self is DestroyValueInst || self is RefCountingInst }
}

extension PartialApplyInst {
  /// The closure is only another function in a different form.
  fileprivate var soptIsReabstraction: Bool {
    guard let f = referencedFunction else { return false }
    return f.thunkKind == .reabstractionThunk && arguments.count == 1 && arguments[0].type.canonicalType.isFunction
  }
}

/// Something may keep the closure for longer than the function runs.
private func escapes(_ p: PartialApplyInst) -> Bool {
  var walk = SoptUseWalk()
  walk.add(usesOf: p)
  while let u = walk.next() {
    let i = u.instruction
    if i.soptIsUninteresting || i is ConvertEscapeToNoEscapeInst || i is DeallocStackInst || i is CondBranchInst { continue }
    if let x = i as? ConvertFunctionInst, x.withoutActuallyEscaping { continue }
    if i.soptIsCopyOrCast {
      // The base of a mark_dependence doesn't matter.
      if u.index == 0 { walk.add(usesOf: i as! SingleValueInstruction) }
      continue
    }
    switch i {
    case let x as SingleValueInstruction where x is EnumInst || x is DifferentiableFunctionInst: walk.add(usesOf: x)
    case let b as BranchInst: walk.add(usesOf: b.getArgument(for: u))
    case let q as PartialApplyInst:
      if u.index == 0 { walk.add(usesOf: q); continue }
      if !q.soptIsReabstraction { return true }
      if !q.referencedFunction!.isWithoutActuallyEscapingThunk { walk.add(usesOf: q) }
    default: return true
    }
  }
  return false
}

/// The parameter whose value this is.
private func parameter(of value: Value) -> FunctionArgument? {
  var v = value
  while true {
    switch v {
    case let m as MarkUnresolvedNonCopyableValueInst: v = m.operand.value
    case let c as CopyValueInst: v = c.fromValue
    case is AllocStackInst, is LoadInst:
      guard let p = pack(copiedTo: v.definingInstruction!) else { return nil }
      v = p
    case let a as FunctionArgument: return a.decl is ParamDecl ? a : nil
    default: return nil
    }
  }
}

/// The argument with the pack whose elements are copied to the temporary memory.
private func pack(copiedTo i: Instruction) -> Argument? {
  var work = [i], seen: Set<SwiftObject> = [SwiftObject(i)]
  func add(_ i: Instruction?) { if let i, seen.insert(SwiftObject(i)).inserted { work.append(i) } }
  while let i = work.popLast() {
    switch i {
    case let s as SingleValueInstruction where s is AllocStackInst || s is AllocPackInst: for u in s.uses { add(u.instruction) }
    case let c as CopyAddrInst: add(c.source.definingInstruction)
    case let l as LoadInst: add(l.address.definingInstruction)
    case let s as PackElementSetInst: add(s.valueOperand.value.definingInstruction)
    case let t as TuplePackElementAddrInst:
      if let a = t.tupleOperand.value as? Argument { return a }
      for u in t.uses { add(u.instruction) }
    case let g as PackElementGetInst:
      if let a = g.packOperand.value as? Argument { return a }
      add(g.packOperand.value.definingInstruction)
    default: break
    }
  }
  return nil
}

/// `self` of an initializer, which isn't a parameter.
private func isSelfOfInitializer(_ v: Value) -> Bool {
  guard let p = v as? ProjectBoxInst else { return false }
  var box = p.box
  if let b = box as? BeginBorrowInst { box = b.borrowedValue }
  guard let m = box as? MarkUninitializedInst else { return false }
  return m.kind != .variable && m.kind != .indirectResult
}

private enum SoptClosureKind: String { case localFunction = "0", closure = "1", autoclosure = "2" }

extension Function {
  /// From the end of the symbol: `U_` or `U3_`, and `u_` for an autoclosure.
  fileprivate var soptClosureKind: SoptClosureKind {
    let n = name
    var i = n.count - 1
    guard i > 0, n[i] == 0x5f else { return .localFunction }
    i -= 1
    while i > 0, n[i] >= 0x30 && n[i] <= 0x39 { i -= 1 }
    return n[i] == 0x55 ? .closure : n[i] == 0x75 ? .autoclosure : .localFunction
  }
  /// The function is written inside the other one: its symbol starts with that.
  fileprivate func isInside(_ f: Function) -> Bool {
    let a = name, b = f.name
    if a.count <= b.count { return false }
    for i in 0 ..< b.count where a[i] != b[i] { return false }
    return true
  }
}

private func checkClosure(_ p: PartialApplyInst, _ f: Function) {
  if p.soptIsReabstraction { return }
  let inouts = p.argumentOperands.filter { p.convention(of: $0) == .indirectInoutAliasable }
  let functions = p.argumentOperands.filter { $0.value.type.containsNoEscapeFunction }
  if inouts.isEmpty && functions.isEmpty || !escapes(p) { return }
  let kind = p.referencedFunction?.soptClosureKind ?? .closure
  for u in inouts {
    let a = isSelfOfInitializer(u.value) ? nil : parameter(of: u.value), name = a?.decl?.userFacingName.string ?? "self"
    if name == "self" {
      f.soptDiagnose(.escaping_mutable_self_capture, [kind.rawValue], at: p.location)
    } else {
      f.soptDiagnose(.escaping_inout_capture, [kind.rawValue, "'" + name + "'"], at: p.location)
      f.soptDiagnose(.inout_param_defined_here, ["'" + name + "'"], at: f.location)
    }
    if kind != .autoclosure { showCaptures(p, u, f) }
    else if name == "self" { f.soptDiagnose(.copy_self_captured_by_autoclosure, at: p.location) }
    else { f.soptDiagnose(.copy_inout_captured_by_autoclosure, ["'" + name + "'"], at: p.location) }
  }
  for u in functions {
    if let n = parameter(of: u.value)?.decl?.userFacingName.string {
      f.soptDiagnose(.escaping_noescape_param_capture, [kind.rawValue, "'" + n + "'"], at: p.location)
      f.soptDiagnose(.noescape_param_defined_here, ["'" + n + "'"], at: f.location)
    } else {
      f.soptDiagnose(.escaping_noescape_var_capture, [kind.rawValue], at: p.location)
    }
    showCaptures(p, u, f)
  }
  // More errors about the same variable would not help.
  if let g = p.referencedFunction { g.bridged.node.nsilSemanticsAttrs.append(f.bridged.node.module.ast.string("sil.optimizer.moveonly.diagnostic.ignore")) }
}

/// Where the closure uses what it captures.
private func showCaptures(_ p: PartialApplyInst, _ capture: Operand, _ f: Function) {
  var walk = SoptUseWalk()
  func look(into a: ApplySite, _ u: Operand) -> Bool {
    guard let g = a.referencedFunction, g.isDefinition, g.isInside(f), let x = a.calleeArgument(of: u, in: g) else { return false }
    walk.add(usesOf: x)
    return true
  }
  _ = look(into: p, capture)
  while let u = walk.next() {
    let i = u.instruction
    if i.soptIsUninteresting || i is DeallocStackInst || i is DeallocBoxInst || i is DeallocPackInst || i is DestroyAddrInst { continue }
    if i is MarkUnresolvedNonCopyableValueInst || i.soptIsCopyOrCast && u.index == 0 || i is TuplePackElementAddrInst || i is PackElementGetInst {
      walk.add(usesOf: i as! SingleValueInstruction)
      continue
    }
    if let a = i.nsilAsApplySite, u.index != 0, look(into: a, u) {
      f.soptDiagnose(.value_captured_transitively, at: i.location)
      continue
    }
    if let s = i as? PackElementSetInst { walk.add(usesOf: s.packOperand.value); continue }
    if let x = i as? CopyAddrInst {
      if x.sourceOperand != u { continue }
      var to = x.destination
      while true {
        if let t = to as? TuplePackElementAddrInst { to = t.tupleOperand.value } else if let t = to as? PackElementGetInst { to = t.packOperand.value } else { break }
      }
      walk.add(usesOf: to)
      continue
    }
    // Where the value comes from, unless that is the variable itself.
    var from: Instruction = i
    if let d = u.value.definingInstruction, !(d is AllocStackInst), !(d is AllocBoxInst), !(d is ProjectBoxInst) { from = d }
    f.soptDiagnose(.value_captured_here, at: from.location)
  }
}

/// Calls of a parameter that doesn't escape with another one that doesn't: the first one could
/// change what the second one is just working with.
private func checkCall(_ call: FullApplySite, _ f: Function) {
  func noEscapeParameter(_ v: Value) -> String? { v.type.containsNoEscapeFunction ? parameter(of: v)?.decl?.userFacingName.string : nil }
  var callee = call.callee
  while let i = callee as? SingleValueInstruction, i.soptIsCopyOrCast { callee = i.operands[0].value }
  if noEscapeParameter(callee) == nil { return }
  var work: [(value: Value, isCaptured: Bool)] = [], seen: Set<SwiftObject> = []
  for a in call.arguments { work.append((a, false)) }
  while let (v, isCaptured) = work.popLast() {
    if !seen.insert(v.bridged.obj).inserted { continue }
    if let c = v as? CopyValueInst { work.append((c.fromValue, isCaptured)) }
    else if let i = v as? SingleValueInstruction, i.soptIsCopyOrCast, !(i is BeginAccessInst), !(i is BeginBorrowInst), !(i is MarkDependenceInst), !(i is MoveValueInst) {
      work.append((i.operands[0].value, false))
      continue
    }
    if let n = noEscapeParameter(v) {
      f.soptDiagnose(.err_noescape_param_call, ["'" + n + "'", isCaptured ? "1" : "0"], at: call.location)
      return
    }
    if let p = v as? PartialApplyInst { for a in p.arguments { work.append((a, true)) } }
  }
}
