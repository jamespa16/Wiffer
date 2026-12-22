// InstSimplifier (lib/SILOptimizer/Analysis/SimplifyInstruction.cpp): another value that is
// the same as an instruction's. Only what looks at definitions; replacing is the client's.

/// A literal of 0 or 1.
private func soptLiteral(_ v: Value) -> Int? {
  guard let l = v as? IntegerLiteralInst, let n = l.value, n == 0 || n == 1 else { return nil }
  return n
}

/// All operands are extracted from one value of the same type, in order.
private func soptExtractedAggregate(_ i: SingleValueInstruction, _ field: (Value) -> (Value, Int)?) -> Value? {
  guard let first = i.operands.first.flatMap({ field($0.value) }), first.0.type == i.type else { return nil }
  for (n, o) in i.operands.enumerated() {
    guard let x = field(o.value), x.0 == first.0, x.1 == n else { return nil }
  }
  return first.0
}

/// If all that is left of a cast are destroys, they can destroy its operand.
private func soptDeadCast(_ c: SingleValueInstruction) -> Value? {
  if c.uses.isEmpty { return nil }
  for u in c.uses {
    switch u.instruction {
    case is DestroyValueInst: break
    case is StrongReleaseInst, is StrongRetainInst:
      if !c.operands[0].value.type.isReferenceCounted(in: c.parentFunction) { return nil }
    default: return nil
    }
  }
  return c.operands[0].value
}

private func soptSimplifiedOverflow(_ b: BuiltinInst) -> Value? {
  guard b.arguments.count >= 2 else { return nil }
  let x = b.arguments[0], y = b.arguments[1]
  switch b.id {
  case .SAddOver, .UAddOver: return soptLiteral(x) == 0 ? y : soptLiteral(y) == 0 ? x : nil
  case .SSubOver, .USubOver: return soptLiteral(y) == 0 ? x : nil
  case .SMulOver, .UMulOver:
    if soptLiteral(x) == 0 { return x }
    if soptLiteral(y) == 0 { return y }
    return soptLiteral(x) == 1 ? y : soptLiteral(y) == 1 ? x : nil
  default: return nil
  }
}

private func soptSimplifiedBuiltin(_ b: BuiltinInst) -> Value? {
  let a = b.arguments
  switch b.id {
  case .IntToPtr:
    if let o = a[0] as? BuiltinInst, o.id == .PtrToInt { return o.arguments[0] }
  case .ZExtOrBitCast, .SExtOrBitCast:
    if a[0].type == b.type { return a[0] }
  case .TruncOrBitCast:
    if a[0].type == b.type { return a[0] }
    if let o = a[0] as? BuiltinInst {
      switch o.id {
      case .ZExt, .SExt, .ZExtOrBitCast, .SExtOrBitCast: if o.arguments[0].type == b.type { return o.arguments[0] }
      default: break
      }
    }
  case .Xor:
    for (l, r) in [(a[0], a[1]), (a[1], a[0])] {
      guard let o = l as? BuiltinInst, o.id == .Xor else { continue }
      let v = o.arguments
      if v[1] == r { return v[0] }
      if v[0] == r { return v[1] }
      if v[0] == v[1] { return r }
    }
  case .Shl, .AShr, .LShr:
    if soptLiteral(a[1]) == 0 { return a[0] }
  default: break
  }
  return nil
}

/// Not here: checked truncations of values whose sign bit is known.
func soptSimplified(_ i: SingleValueInstruction) -> Value? {
  func operand<T: SingleValueInstruction>(_ x: T.Type) -> T? { i.operands[0].value as? T }
  /// `i` undoes what a T does.
  func back<T: SingleValueInstruction>(_ x: T.Type) -> Value? {
    guard let o = operand(x), o.operands[0].value.type == i.type else { return nil }
    return o.operands[0].value
  }
  switch i {
  case is StructInst: return soptExtractedAggregate(i) { ($0 as? StructExtractInst).map { ($0.struct, $0.fieldIndex) } }
  case is TupleInst: return soptExtractedAggregate(i) { ($0 as? TupleExtractInst).map { ($0.tuple, $0.fieldIndex) } }
  case let t as TupleExtractInst:
    if t.fieldIndex == 0, let b = t.tuple as? BuiltinInst { return soptSimplifiedOverflow(b) }
  case let e as EnumInst:
    let from: SwitchEnumInst?
    if let p = e.payload {
      if let u = p as? UncheckedEnumDataInst { return u.caseIndex == e.caseIndex && u.enum.type == e.type ? u.enum : nil }
      guard let a = p as? Argument, a.parentBlock == e.parentBlock else { return nil }
    }
    from = e.parentBlock.singlePredecessor?.terminator as? SwitchEnumInst
    if let s = from, s.enumOp.type == e.type, s.getUniqueCase(forSuccessor: e.parentBlock) == e.caseIndex { return s.enumOp }
  case let s as SelectEnumInst:
    if let e = s.enumOperand.value as? EnumInst {
      let b = s.bridged, n = b.SwitchEnumInst_getNumCases()
      for k in 0 ..< n where b.SwitchEnumInst_getCaseIndex(k) == e.caseIndex { return s.operands[k + 1].value }
      if s.operands.count > n + 1 { return s.operands[n + 1].value }
    }
  case is AddressToPointerInst: return operand(PointerToAddressInst.self)?.operands[0].value
  case is RefToRawPointerInst: return operand(RawPointerToRefInst.self)?.operands[0].value
  case is UnconditionalCheckedCastInst: return back(UpcastInst.self) ?? soptDeadCast(i)
  case is UncheckedRefCastInst:
    return back(UncheckedRefCastInst.self) ?? back(UpcastInst.self) ?? back(OpenExistentialRefInst.self)
      ?? (i.operands[0].value.type == i.type ? i.operands[0].value : soptDeadCast(i))
  case is UpcastInst: return back(UncheckedRefCastInst.self) ?? soptDeadCast(i)
  case is EndCOWMutationInst: return soptDeadCast(i)
  case is RefToUnmanagedInst: return back(UnmanagedToRefInst.self)
  case is UnmanagedToRefInst: return back(RefToUnmanagedInst.self)
  case is RefToUnownedInst: return back(UnownedToRefInst.self)
  case is UnownedToRefInst: return back(RefToUnownedInst.self)
  case is UncheckedTrivialBitCastInst: return i.operands[0].value.type == i.type ? i.operands[0].value : back(UncheckedTrivialBitCastInst.self)
  case is UncheckedBitwiseCastInst: return i.operands[0].value.type == i.type ? i.operands[0].value : back(UncheckedBitwiseCastInst.self)
  case let c as ConvertFunctionInst:
    if let o = c.fromFunction.lookThoughOwnershipInstructions as? ConvertFunctionInst, o.fromFunction.type == c.type {
      return o.fromFunction.lookThoughOwnershipInstructions
    }
  case is MetatypeInst:
    // Tuples, structs and enums have one metatype.
    let t = i.type.canonicalType.instanceTypeOfMetatype
    if t.isTuple || t.isStruct || t.isEnum {
      return i.parentFunction.arguments.first { $0.type.isObject && $0.type.canonicalType == i.type.canonicalType }
    }
  case let b as BuiltinInst: return soptSimplifiedBuiltin(b)
  default: break
  }
  return nil
}
