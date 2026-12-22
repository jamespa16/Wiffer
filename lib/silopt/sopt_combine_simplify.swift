// Values that are there already: what an instruction makes is something that it was made of
// (Analysis/SimplifyInstruction.cpp). For sil-combine and simplify-cfg.

struct SoptValues {
  let function: Function

  func literal(_ v: Value) -> SoptInteger? {
    guard let l = v as? IntegerLiteralInst, let w = soptWidth(l.type.bridged), let x = l.value else { return nil }
    return SoptInteger(x, w)
  }

  /// The builtin, or the one that does the same as an LLVM intrinsic.
  func operation(_ b: BuiltinInst) -> BuiltinInst.ID {
    if b.id != .None || b.operands.count != 2 { return b.id }
    if b.name.startsWith("int_sadd_with_overflow_") { return .SAddOver }
    if b.name.startsWith("int_uadd_with_overflow_") { return .UAddOver }
    if b.name.startsWith("int_ssub_with_overflow_") { return .SSubOver }
    if b.name.startsWith("int_usub_with_overflow_") { return .USubOver }
    if b.name.startsWith("int_smul_with_overflow_") { return .SMulOver }
    if b.name.startsWith("int_umul_with_overflow_") { return .UMulOver }
    return .None
  }

  func simplified(_ v: SingleValueInstruction) -> Value? {
    switch v {
    case let x as StructInst: return whole(x) { ($0 as? StructExtractInst).map { ($0.struct, $0.fieldIndex) } }
    case let x as TupleInst: return whole(x) { ($0 as? TupleExtractInst).map { ($0.tuple, $0.fieldIndex) } }
    case let x as TupleExtractInst: return x.fieldIndex == 0 ? (x.tuple as? BuiltinInst).flatMap(withoutOverflow) : nil
    case let x as EnumInst: return sameEnum(x)
    case let x as SelectEnumInst:
      guard let e = x.enumOperand.value as? EnumInst else { return nil }
      return selected(x, e.caseIndex)
    case let x as AddressToPointerInst:
      if let p = x.address as? PointerToAddressInst, p.type == x.address.type { return p.pointer }
    case let x as RefToRawPointerInst: return (x.operand.value as? RawPointerToRefInst)?.pointer
    case let x as UnconditionalCheckedCastInst:
      if let u = x.operands[0].value as? UpcastInst, u.fromInstance.type == x.type { return u.fromInstance }
      return onlyCounted(x)
    case let x as UncheckedRefCastInst:
      let o = x.fromInstance
      if o.type == x.type { return o }
      if let y = o as? UncheckedRefCastInst, y.fromInstance.type == x.type { return y.fromInstance }
      if let y = o as? UpcastInst, y.fromInstance.type == x.type { return y.fromInstance }
      if let y = o as? OpenExistentialRefInst, y.operands[0].value.type == x.type { return y.operands[0].value }
      return onlyCounted(x)
    case let x as UpcastInst:
      if let y = x.fromInstance as? UncheckedRefCastInst, y.fromInstance.type == x.type { return y.fromInstance }
      return onlyCounted(x)
    case let x as EndCOWMutationInst: return onlyCounted(x)
    case let x as UncheckedTrivialBitCastInst:
      let o = x.operands[0].value
      if o.type == x.type { return o }
      if let y = o as? UncheckedTrivialBitCastInst, y.operands[0].value.type == x.type { return y.operands[0].value }
    case let x as UncheckedBitwiseCastInst:
      if x.operand.value.type == x.type { return x.operand.value }
      if let y = x.operand.value as? UncheckedBitwiseCastInst, y.operand.value.type == x.type { return y.operand.value }
    case let x as ConvertFunctionInst:
      if let y = x.fromFunction as? ConvertFunctionInst, y.fromFunction.type == x.type { return y.fromFunction }
    case let x as MetatypeInst:
      let t = x.type
      let instance = t.canonicalType.instanceTypeOfMetatype
      guard t.canonicalType.representationOfMetatype != .thin, instance.isTuple || instance.nominal is StructDecl || instance.nominal is EnumDecl else { return nil }
      for a in function.arguments where a.type == t { return a }
    case let x as BuiltinInst: return simplifiedBuiltin(x)
    default: break
    }
    return nil
  }

  /// All parts of one value, in order.
  private func whole(_ v: SingleValueInstruction, _ part: (Value) -> (Value, Int)?) -> Value? {
    guard let first = v.operands.first, let (from, _) = part(first.value), from.type == v.type else { return nil }
    for (i, o) in v.operands.enumerated() {
      guard let (x, index) = part(o.value), x == from, index == i else { return nil }
    }
    return from
  }

  private func sameEnum(_ e: EnumInst) -> Value? {
    if let p = e.payload {
      if let d = p as? UncheckedEnumDataInst, d.caseIndex == e.caseIndex, d.enum.type == e.type { return d.enum }
      guard let a = p as? Argument, a.parentBlock == e.parentBlock else { return nil }
    }
    guard let s = e.parentBlock.singlePredecessor?.terminator as? SwitchEnumInst, s.enumOp.type == e.type,
      s.enumOp.ownership == .none, s.getUniqueCase(forSuccessor: e.parentBlock) == e.caseIndex else { return nil }
    return s.enumOp
  }

  private func selected(_ s: SelectEnumInst, _ index: Int) -> Value? {
    let cases = s.bridged.SelectEnumInst_cases()
    if let k = cases.firstIndex(of: index) { return s.operands[1 + k].value }
    return s.bridged.SelectEnumInst_hasDefault() ? s.operands[1 + cases.count].value : nil
  }

  /// A cast that is only retained and released.
  private func onlyCounted(_ v: SingleValueInstruction) -> Value? {
    if v.uses.isEmpty { return nil }
    for u in v.uses {
      switch u.instruction {
      case is DestroyValueInst: break
      case is StrongReleaseInst, is StrongRetainInst: if !v.operands[0].value.type.isClass { return nil }
      default: return nil
      }
    }
    return v.operands[0].value
  }

  private func withoutOverflow(_ b: BuiltinInst) -> Value? {
    switch b.id {
    case .UToSCheckedTrunc, .UToUCheckedTrunc, .SToUCheckedTrunc, .SToSCheckedTrunc:
      guard let e = b.operands[0].value as? BuiltinInst, e.id == .ZExtOrBitCast || e.id == .SExtOrBitCast || e.id == .ZExt || e.id == .SExt else { return nil }
      let from = e.operands[0].value
      return from.type == b.type.tupleElements[0] && isNonNegative(from) ? from : nil
    default: if b.operands.count < 2 { return nil }
    }
    let x = b.operands[0].value, y = b.operands[1].value, m = literal(x)?.bits, n = literal(y)?.bits
    switch operation(b) {
    case .SAddOver, .UAddOver: return m == 0 ? y : n == 0 ? x : nil
    case .SSubOver, .USubOver: return n == 0 ? x : nil
    case .SMulOver, .UMulOver: return m == 0 ? x : n == 0 ? y : m == 1 ? y : n == 1 ? x : nil
    default: return nil
    }
  }

  /// Whether a value is known not to be negative.
  private func isNonNegative(_ v: Value) -> Bool {
    if let l = literal(v) { return l.signed >= 0 }
    if let x = v as? UncheckedTrivialBitCastInst { return literal(x.operands[0].value).map { $0.signed >= 0 } ?? false }
    guard let b = v as? BuiltinInst else { return false }
    switch b.id {
    case .Sizeof, .Strideof, .Alignof, .ZExt: return true
    case .And: return b.operands.contains { literal($0.value).map { $0.signed >= 0 } ?? false }
    case .LShr: return literal(b.operands[1].value).map { $0.signed > 0 } ?? false
    default: return false
    }
  }

  private func simplifiedBuiltin(_ b: BuiltinInst) -> Value? {
    guard let o = b.operands.first?.value else { return nil }
    let inner = o as? BuiltinInst
    switch b.id {
    case .IntToPtr: return inner?.id == .PtrToInt ? inner!.operands[0].value : nil
    case .ZExtOrBitCast, .SExtOrBitCast: return o.type == b.type ? o : nil
    case .TruncOrBitCast:
      if o.type == b.type { return o }
      if let i = inner, i.id == .ZExtOrBitCast || i.id == .SExtOrBitCast, i.operands[0].value.type == b.type { return i.operands[0].value }
    case .Shl, .AShr, .LShr: if literal(b.operands[1].value)?.bits == 0 { return o }
    case .Xor where b.operands.count == 2:
      for (p, q) in [(o, b.operands[1].value), (b.operands[1].value, o)] {
        guard let i = p as? BuiltinInst, i.id == .Xor else { continue }
        let x = i.operands[0].value, y = i.operands[1].value
        if y == q { return x }
        if x == q { return y }
        if x == y { return q }
      }
    default: break
    }
    return nil
  }
}

/// Replaces a value by an equal one that it was made of, if that needs no copy.
func soptReplace(_ old: SingleValueInstruction, with new: Value, _ c: some MutatingContext) -> Bool {
  if old == new { return false }
  if !old.parentFunction.hasOwnership || new.ownership == .none || old.ownership == .unowned {
    old.replace(with: new, c)
    return true
  }
  if old.ownership == .none { return false }
  // Up from the old value through what only forwards.
  var chain: [SingleValueInstruction] = [old]
  while let i = chain.last {
    guard let f = i.nsilAsForwardingInstruction, let o = f.singleForwardedOperand else { return false }
    if o.value == new { break }
    guard let next = o.value as? SingleValueInstruction, chain.count < 100 else { return false }
    if next.ownership == .owned && !next.uses.ignoreDebugUses.isSingleUse { return false }
    chain.append(next)
  }
  if new.ownership != old.ownership { return false }
  old.uses.replaceAll(with: new, c)
  for i in chain {
    if !i.uses.ignoreDebugUses.isEmpty { break }
    c.erase(instruction: i)
  }
  return true
}
