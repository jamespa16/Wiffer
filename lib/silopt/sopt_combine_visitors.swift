// What sil-combine does for each kind of instruction in C++ (SILCombinerMiscVisitors.cpp,
// SILCombinerCastVisitors.cpp, SILCombinerBuiltinVisitors.cpp, SILCombinerApplyVisitors.cpp and
// Analysis/SimplifyInstruction.cpp), without existentials, key paths and autodiff. A visitor
// either replaces the instruction or leaves it as it is.

extension SoptCombiner {
  func visit(_ i: Instruction) {
    switch i {
    case let x as BuiltinInst: visitBuiltin(x)
    case let x as AllocStackInst: visitAllocStack(x)
    case let x as InjectEnumAddrInst: visitInject(x)
    case let x as UncheckedEnumDataAddrInstBase: visitEnumDataAddress(x)
    case let x as CondBranchInst: visitBranch(x)
    case let x as SelectEnumInst: visitSelect(x)
    case let x as TupleExtractInst:
      if x.fieldIndex == 1, let b = x.tuple as? BuiltinInst, !canOverflow(b), let zero = integer(0, x.type, before: x) { replaceTrivial(x, zero) }
    case let x as ApplyInst: visitApply(x)
    case let x as TryApplyInst: visitTryApply(x)
    case let x as EndBorrowInst: if x.borrow is EnumInst, x.borrow.ownership == .none { edit.erase(instruction: x) }
    case let x as DestroyValueInst: if x.destroyedValue is EnumInst, x.destroyedValue.ownership == .none { edit.erase(instruction: x) }
    default: if let x = i as? SingleValueInstruction { visitCast(x) }
    }
  }

  func integer(_ bits: UInt64, _ t: Type, before i: Instruction) -> Value? {
    guard let w = soptWidth(t.bridged) else { return nil }
    let v = Builder(before: i, edit).bridged.createIntegerLiteral(t.bridged, SoptInteger(bits: bits, w).signed, true).getAs(IntegerLiteralInst.self)
    created(v)
    return v
  }
  /// For what a bridged builder made.
  private func created(_ i: Instruction) {
    edit.notifyInstructionsChanged()
    edit.notifyInstructionChanged(i)
  }
  private func literal(_ v: Value) -> SoptInteger? {
    guard let l = v as? IntegerLiteralInst, let w = soptWidth(l.type.bridged), let x = l.value else { return nil }
    return SoptInteger(x, w)
  }

  // MARK: Values that are there already (SimplifyInstruction.cpp)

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

  // MARK: Builtins

  /// Not of a word.
  private func fixedWidth(_ t: Type) -> Int? { t.bridged.ast.node.kind == .builtinInteger ? t.bridged.ast.node.a : nil }

  /// The builtin, or the one that does the same as an LLVM intrinsic.
  private func operation(_ b: BuiltinInst) -> BuiltinInst.ID {
    if b.id != .None || b.operands.count != 2 { return b.id }
    if b.name.startsWith("int_sadd_with_overflow_") { return .SAddOver }
    if b.name.startsWith("int_uadd_with_overflow_") { return .UAddOver }
    if b.name.startsWith("int_ssub_with_overflow_") { return .SSubOver }
    if b.name.startsWith("int_usub_with_overflow_") { return .USubOver }
    if b.name.startsWith("int_smul_with_overflow_") { return .SMulOver }
    if b.name.startsWith("int_umul_with_overflow_") { return .UMulOver }
    return .None
  }

  private func canOverflow(_ b: BuiltinInst) -> Bool {
    guard b.operands.count >= 2 else { return true }
    guard let x = literal(b.operands[0].value) ?? literal(b.operands[1].value) else { return true }
    let isRight = literal(b.operands[1].value) != nil
    switch operation(b) {
    case .SAddOver, .UAddOver: return x.bits != 0
    case .SSubOver, .USubOver: return !(isRight && literal(b.operands[1].value)!.bits == 0)
    case .SMulOver, .UMulOver: return x.bits != 0 && x.bits != 1
    default: return true
    }
  }

  private func visitBuiltin(_ b: BuiltinInst) {
    switch b.id {
    case .COWBufferForReading: return readOnly(b)
    case .TruncOrBitCast, .ZExtOrBitCast:
      guard let i = b.operands[0].value as? BuiltinInst, i.id == .ZExtOrBitCast,
        let from = fixedWidth(i.operands[0].value.type), let through = fixedWidth(i.type), let to = fixedWidth(b.type) else { return }
      if b.id == .TruncOrBitCast && (through <= from || to < from) { return }
      let old = i.operands[0].value
      return replaceTrivial(b, Builder(before: b, edit).createBuiltinBinaryFunction(name: "zextOrBitCast_Int" + String(from), operandType: b.type,
                                                                                  resultType: b.type, arguments: [old]))
    default: break
    }
    if b.operands.count >= 2, b.operands[0].value == b.operands[1].value, withSameOperands(b) { return }
    switch b.id {
    case .ICMP_ULT, .ICMP_ULE, .ICMP_UGE, .ICMP_UGT, .ICMP_EQ, .ICMP_NE:
      let x = b.operands[0].value, y = b.operands[1].value
      if b.id == .ICMP_ULT, let m = literal(x), m.bits == SoptInteger.mask(m.width), let zero = integer(0, b.type, before: b) {
        return replaceTrivial(b, zero)
      }
      if let p = x as? BuiltinInst, let q = y as? BuiltinInst, p.id == .ZExtOrBitCast, q.id == .ZExtOrBitCast,
        p.operands[0].value.type == q.operands[0].value.type {
        let o = [p.operands[0].value, q.operands[0].value]
        return replaceTrivial(b, Builder(before: b, edit).createBuiltinBinaryFunction(name: comparison(b.id), operandType: o[0].type, resultType: b.type, arguments: o))
      }
      if b.id == .ICMP_EQ || b.id == .ICMP_NE { visitEquality(b, x, y) }
    case .And: if !stringObject(b) { bitOperation(b, neutral: { $0 }, zero: 0, &) }
    case .Or: bitOperation(b, neutral: { _ in 0 }, zero: .max, |)
    case .Xor: bitOperation(b, neutral: { _ in 0 }, zero: nil, ^)
    case .CondFailMessage:
      if let s = b.operands[1].value as? StringLiteralInst, s.encoding == .UTF8 {
        Builder(before: b, edit).createCondFail(condition: b.operands[0].value, message: s.value.string)
        edit.erase(instruction: b)
      }
    case .Sub:
      if b.operands.count == 2, let p = b.operands[0].value as? BuiltinInst, p.id == .PtrToInt, let i = p.operands[0].value as? IndexRawPointerInst,
        let q = b.operands[1].value as? BuiltinInst, q.id == .PtrToInt, q.operands[0].value == i.base, i.index.type == b.type {
        replaceTrivial(b, i.index)
      }
    case .SMulOver:
      let x = b.operands[0].value, y = b.operands[1].value
      if (x as? BuiltinInst)?.id == .Strideof, y is IntegerLiteralInst {
        b.operands[0].set(to: y, edit)
        b.operands[1].set(to: x, edit)
      }
    default: break
    }
  }

  private func comparison(_ id: BuiltinInst.ID) -> String {
    switch id {
    case .ICMP_ULT: return "cmp_ult"
    case .ICMP_ULE: return "cmp_ule"
    case .ICMP_UGE: return "cmp_uge"
    case .ICMP_UGT: return "cmp_ugt"
    case .ICMP_EQ: return "cmp_eq"
    default: return "cmp_ne"
    }
  }

  /// Zero, not zero, or nil if it isn't known (isZeroValue).
  private func isZero(_ value: Value) -> Bool? {
    var v = value, steps = 0
    while steps < 100 {
      steps += 1
      if let l = literal(v) { return l.bits == 0 }
      switch v {
      case let x as BuiltinInst where x.id == .ZExt || x.id == .IntToPtr || x.id == .PtrToInt: v = x.operands[0].value
      case let x as UncheckedTrivialBitCastInst: v = x.operands[0].value
      case let x as StructExtractInst: v = x.struct
      case is StringLiteralInst, is GlobalAddrInst, is AllocStackInst, is AllocRefInstBase, is AllocBoxInst: return false
      default: return nil
      }
    }
    return nil
  }

  private func visitEquality(_ b: BuiltinInst, _ x: Value, _ y: Value) {
    guard let l = isZero(x) else { return }
    guard let r = isZero(y) else {
      let new = Builder(before: b, edit).createBuiltin(name: b.name, type: b.type, substitutions: b.substitutionMap, arguments: [y, x])
      return replaceTrivial(b, new)
    }
    if !l && !r { return }
    if let v = integer((l == r) == (b.id == .ICMP_EQ) ? 1 : 0, b.type, before: b) { replaceTrivial(b, v) }
  }

  private func withSameOperands(_ b: BuiltinInst) -> Bool {
    let result: UInt64
    switch b.id {
    case .And, .Or:
      replaceTrivial(b, b.operands[0].value)
      return true
    case .Sub, .SRem, .URem, .Xor, .ICMP_NE, .ICMP_SLT, .ICMP_SGT, .ICMP_ULT, .ICMP_UGT, .FCMP_ONE: result = 0
    case .ICMP_EQ, .ICMP_SLE, .ICMP_SGE, .ICMP_ULE, .ICMP_UGE, .FCMP_UEQ, .FCMP_UGE, .FCMP_ULE, .SDiv, .UDiv, .IsSameMetatype: result = 1
    case .SSubOver, .USubOver:
      guard let x = integer(0, b.type.tupleElements[0], before: b), let y = integer(0, b.type.tupleElements[1], before: b) else { return false }
      replaceTrivial(b, Builder(before: b, edit).createTuple(type: b.type, elements: [x, y]))
      return true
    default: return false
    }
    guard let v = integer(result, b.type, before: b) else { return false }
    replaceTrivial(b, v)
    return true
  }

  /// `x op c1 op c2`.
  private func bitOperation(_ b: BuiltinInst, neutral: (UInt64) -> UInt64, zero: UInt64?, _ combine: (UInt64, UInt64) -> UInt64) {
    guard let w = soptWidth(b.type.bridged) else { return }
    func parts(_ b: BuiltinInst) -> (Value, UInt64)? {
      let x = b.operands[0].value, y = b.operands[1].value
      if let l = literal(x) { return (y, l.bits) }
      if let l = literal(y) { return (x, l.bits) }
      return nil
    }
    guard let (first, c) = parts(b) else { return }
    var value = first, bits = c, steps = 0
    while let p = value as? BuiltinInst, p.id == b.id, steps < 10_000, let (v, d) = parts(p) { value = v; bits = combine(bits, d); steps += 1 }
    let mask = SoptInteger.mask(w)
    if bits == neutral(mask) { return replaceTrivial(b, value) }
    if let zero, bits == zero & mask { if let v = integer(bits, b.type, before: b) { replaceTrivial(b, v) }; return }
    if value == first { return }
    guard let l = integer(bits, b.type, before: b) else { return }
    replaceTrivial(b, Builder(before: b, edit).createBuiltin(name: b.name, type: b.type, substitutions: b.substitutionMap, arguments: [value, l]))
  }

  /// The discriminator bits of a string literal's object.
  private func stringObject(_ b: BuiltinInst) -> Bool {
    guard let mask = literal(b.operands[1].value)?.bits, mask & 0x00ff_ffff_ffff_ffff == 0 else { return false }
    var bits: UInt64 = 0, v = b.operands[0].value, steps = 0
    while !(v is StringLiteralInst) {
      steps += 1
      if steps > 1000 { return false }
      switch v {
      case let x as StructExtractInst: v = x.struct
      case is UncheckedTrivialBitCastInst, is ValueToBridgeObjectInst: v = (v as! SingleValueInstruction).operands[0].value
      case let x as StructInst where x.operands.count == 1: v = x.operands[0].value
      case let x as BuiltinInst where x.id == .ZExtOrBitCast || x.id == .PtrToInt: v = x.operands[0].value
      case let x as BuiltinInst where x.id == .StringObjectOr:
        guard let l = literal(x.operands[1].value) else { return false }
        bits |= l.bits
        v = x.operands[0].value
      default: return false
      }
    }
    guard let r = integer(bits & mask, b.type, before: b) else { return false }
    replaceTrivial(b, r)
    return true
  }

  /// The buffer isn't written while it is only used as this: its memory can be read as constant.
  private func readOnly(_ b: BuiltinInst) {
    if !hasOwnership {
      for u in Array(b.uses) {
        switch u.instruction {
        case let x as RefElementAddrInst: x.set(isImmutable: true, edit)
        case let x as RefTailAddrInst: x.bridged.RefTailAddrInst_setImmutable(true)
        case is DestroyValueInst, is StrongReleaseInst: break
        default: continue
        }
        u.set(to: b.operands[0].value, edit)
      }
      if b.uses.isEmpty { edit.erase(instruction: b) }
      return
    }
    var values: [Value] = [], projections: [Instruction] = []
    for u in b.uses {
      switch u.instruction {
      case let x as BeginBorrowInst: values.append(x)
      case is DebugValueInst, is DestroyValueInst, is CopyValueInst: break
      default: return
      }
    }
    var next = 0
    while next < values.count {
      let v = values[next]
      next += 1
      for u in v.uses {
        switch u.instruction {
        case let x as RefElementAddrInst: projections.append(x)
        case let x as RefTailAddrInst: projections.append(x)
        case let x as BeginBorrowInst: values.append(x)
        case is EndBorrowInst: break
        case let x where x is BranchInst && u.ownership == .reborrow: return
        case let x: if let s = x as? SingleValueInstruction, s.ownership == .guaranteed, s.nsilAsForwardingInstruction != nil { values.append(s) }
        }
      }
    }
    for p in projections {
      if let x = p as? RefElementAddrInst { x.set(isImmutable: true, edit) } else if let x = p as? RefTailAddrInst { x.bridged.RefTailAddrInst_setImmutable(true); edit.notifyInstructionsChanged() }
    }
    b.replace(with: b.operands[0].value, edit)
  }

  private func payloadType(_ t: Type, _ index: Int) -> Type? { t.getEnumCases(in: function)?.first { $0.index == index }?.payload }

  // MARK: Memory

  /// A stack location that is only written.
  private func visitAllocStack(_ a: AllocStackInst) {
    if a.type.isMoveOnly { return }
    var users: [Instruction] = [], takes: [CopyAddrInst] = []
    for u in a.uses {
      switch u.instruction {
      case is DebugValueInst, is DestroyAddrInst, is DeallocStackInst: break
      case let x as CopyAddrInst where x.destination == a && x.source != a: if x.isTakeOfSource { takes.append(x) }
      default: return
      }
      users.append(u.instruction)
    }
    if !takes.isEmpty && !hasOwnership { return }
    for x in takes { Builder(before: x, edit).createDestroyAddr(address: x.source) }
    for x in users { edit.erase(instruction: x) }
    edit.erase(instruction: a)
  }

  private func ownership(ofStoring t: Type) -> StoreInst.StoreOwnership {
    !hasOwnership ? .unqualified : t.isTrivial(in: function) ? .trivial : .initialize
  }

  /// `inject_enum_addr`: the enum is made as a value and stored.
  private func visitInject(_ i: InjectEnumAddrInst) {
    let address = i.enum, type = address.type.objectType
    if !address.type.isLoadable(in: function) { return }
    guard let payload = payloadType(type, i.caseIndex) else {
      let b = Builder(before: i, edit)
      let e = b.createEnum(caseIndex: i.caseIndex, payload: nil, enumType: type)
      b.createStore(source: e, destination: address, ownership: !hasOwnership ? .unqualified : type.isMoveOnly ? .initialize : .trivial)
      edit.erase(instruction: i)
      return
    }
    guard address is AllocStackInst else { return }
    var data: InitEnumDataAddrInst? = nil, stores: [Instruction] = []
    for u in address.uses {
      switch u.instruction {
      case is DeallocStackInst, is DebugValueInst, is LoadInst: break
      case let x as InitEnumDataAddrInst: if data != nil { return }; data = x
      case let x as InjectEnumAddrInst: if x != i { return }
      case is StoreInst: stores.append(u.instruction)
      default: return
      }
    }
    guard let data else { return }
    if hasOwnership && !data.type.isTrivial(in: function) && data.parentBlock != i.parentBlock { return }
    if data.caseIndex != i.caseIndex { return }
    if !stores.isEmpty {
      // Nothing may be stored between the two.
      guard data.parentBlock == i.parentBlock else { return }
      var x = i.previous
      while let y = x, y != data { if stores.contains(y) { return }; x = y.previous }
      if x == nil { return }
    }
    let dominators = context.dominatorTree
    func isBefore(_ x: Instruction) -> Bool {
      if x.parentBlock != i.parentBlock { return x.parentBlock.dominates(i.parentBlock, dominators) }
      var y = i.previous
      while let z = y { if z == x { return true }; y = z.previous }
      return false
    }
    func isUsable(_ s: StoreInst) -> Bool { !s.source.type.isEmpty(in: function) || isBefore(s) }

    // The payload is stored as a whole, or as the elements of a tuple.
    let uses = data.uses.ignoreDebugUses
    var value: Value? = nil, old: [Instruction] = []
    let b = Builder(before: i, location: data.location, edit)
    if let s = uses.singleUse?.instruction as? StoreInst, s.destination == data {
      if !isUsable(s) { return }
      value = s.source
      old = [s]
    } else if payload.isTuple, uses.allSatisfy({ $0.instruction is TupleElementAddrInst }) {
      var parts: [Value?] = Array(repeating: nil, count: payload.tupleElements.count)
      for u in uses {
        let e = u.instruction as! TupleElementAddrInst
        guard parts[e.fieldIndex] == nil, let s = e.uses.ignoreDebugUses.singleUse?.instruction as? StoreInst, s.destination == e, isUsable(s) else { return }
        parts[e.fieldIndex] = s.source
        old += [s, e]
      }
      if parts.contains(where: { $0 == nil }) { return }
      value = b.createTuple(type: payload.objectType, elements: parts.map { $0! })
    }
    if let value {
      let e = b.createEnum(caseIndex: i.caseIndex, payload: value, enumType: type)
      b.createStore(source: e, destination: address, ownership: ownership(ofStoring: type))
      for x in old where !(x is TupleElementAddrInst) { edit.erase(instruction: x) }
      for x in old where !x.isDeleted { edit.erase(instruction: x) }
      edit.erase(instruction: data)
      edit.erase(instruction: i)
      return
    }

    // Or a call returns it there.
    guard let u = uses.singleUse, let a = u.instruction as? ApplyInst, a.convention(of: u)?.isIndirectOut ?? false,
      !data.type.isEmpty(in: function), data.parentBlock == a.parentBlock else { return }
    let before = Builder(before: a, location: data.location, edit)
    let memory = before.createAllocStack(data.type.objectType)
    u.set(to: memory, edit)
    Builder.insert(after: a, location: data.location, edit) { b in
      let v = b.createLoad(fromAddress: memory, ownership: !hasOwnership ? .unqualified : data.type.isTrivial(in: function) ? .trivial : .take)
      let e = b.createEnum(caseIndex: i.caseIndex, payload: v, enumType: type)
      b.createStore(source: e, destination: address, ownership: ownership(ofStoring: type))
      b.createDeallocStack(memory)
    }
    edit.erase(instruction: data)
    edit.erase(instruction: i)
    invalidatedStackNesting = true
  }

  /// The payload's address, if it is only loaded: the enum is loaded instead.
  private func visitEnumDataAddress(_ d: UncheckedEnumDataAddrInstBase) {
    let uses = d.uses.ignoreDebugUses
    if uses.isEmpty || d is UncheckedBorrowEnumDataAddrInst { return }
    let address = d.enum
    if uses.allSatisfy({ $0.instruction is DestroyAddrInst }) {
      if address.type.isMoveOnly { return }
      for u in Array(uses) { u.set(to: address, edit) }
      edit.erase(instruction: d)
      return
    }
    if !address.type.isLoadable(in: function) { return }
    for u in uses {
      switch u.instruction {
      case let l as LoadInst: if l.loadOwnership == .copy && address.type.isMoveOnly { return }
      case let l as LoadBorrowInst: if l.uses.endingLifetime.contains(where: { !($0.instruction is EndBorrowInst) }) { return }
      default: return
      }
    }
    for u in Array(uses) {
      let load = u.instruction as! SingleValueInstruction, b = Builder(before: load, location: d.location, edit)
      let isTrivialPart = (load as? LoadInst)?.loadOwnership == .trivial && !address.type.isTrivial(in: function)
      let whole: SingleValueInstruction
      if load is LoadBorrowInst || isTrivialPart { whole = b.createLoadBorrow(fromAddress: address) }
      else { whole = b.createLoad(fromAddress: address, ownership: (load as! LoadInst).loadOwnership) }
      let v = b.createUncheckedEnumData(enum: whole, caseIndex: d.caseIndex, resultType: d.type.objectType)
      if isTrivialPart { b.createEndBorrow(of: whole) }
      if load is LoadBorrowInst { for e in Array(load.uses.endingLifetime) { e.set(to: whole, edit) } }
      load.replace(with: v, edit)
    }
    edit.erase(instruction: d)
  }

  // MARK: Control flow

  private func visitBranch(_ i: CondBranchInst) {
    let c = i.condition
    if let b = c as? BuiltinInst, b.operands.count == 2 {
      let x = b.operands[0].value, y = b.operands[1].value
      func isOne(_ v: Value) -> Bool { literal(v).map { $0.width == 1 && $0.bits == 1 } ?? false }
      func isZero(_ v: Value) -> Bool { literal(v).map { $0.width == 1 && $0.bits == 0 } ?? false }
      var new: Value? = nil
      switch b.id {
      case .Xor: new = isOne(y) ? x : isOne(x) ? y : nil
      case .ICMP_EQ: new = isZero(y) ? x : nil
      case .ICMP_NE: new = isOne(y) ? x : nil
      default: break
      }
      if let new, soptWidth(new.type.bridged) == 1 {
        Builder(before: i, edit).createCondBranch(condition: new, trueBlock: i.falseBlock, falseBlock: i.trueBlock)
        edit.erase(instruction: i)
      }
      return
    }
    guard let s = c as? SelectEnumInst else { return }
    let e = s.enumOperand.value, cases = s.bridged.SelectEnumInst_cases()
    if !e.type.isLoadable(in: function) || e.type.isMoveOnly || i.trueBlock.singlePredecessor == nil || i.falseBlock.singlePredecessor == nil { return }
    var isTrue: [Bool] = []
    for o in s.operands.dropFirst() { guard let l = literal(o.value) else { return }; isTrue.append(l.bits != 0) }
    var other: Bool     // which way the other cases go
    if s.bridged.SelectEnumInst_hasDefault() { other = isTrue[cases.count] }
    else { let t = isTrue.filter { $0 }.count; other = isTrue.count - t <= t }
    var list: [(Int, BasicBlock)] = []
    for (k, index) in cases.enumerated() where isTrue[k] != other { list.append((index, other ? i.falseBlock : i.trueBlock)) }
    if list.count > 1 { return }
    let rest = other ? i.trueBlock : i.falseBlock
    let b = Builder(before: i, location: s.location, edit)
    if !hasOwnership {
      b.createSwitchEnum(enum: e, cases: list, defaultBlock: rest)
      edit.erase(instruction: i)
      return
    }
    var value = e
    if e.ownership != .none {
      let copy = Builder(before: s, edit).createCopyValue(operand: e)
      value = s.parentBlock == i.parentBlock ? copy : copy.makeAvailable(in: i.parentBlock, edit)
    }
    let new = b.createSwitchEnum(enum: value, cases: list, defaultBlock: rest)
    func receive(_ block: BasicBlock, _ t: Type) {
      let isTrivial = t.isTrivial(in: function)
      let a = block.addArgument(type: t, ownership: isTrivial ? .none : value.ownership, edit)
      if a.ownership == .owned {
        let first = block.instructions.first!
        Builder(before: first, location: first.location.asAutoGenerated, edit).createDestroyValue(operand: a)
      }
    }
    for (index, block) in list { if let t = payloadType(e.type, index) { receive(block, t) } }
    // The default gets the payload of the only other case, or the enum itself.
    if new.getUniqueCaseForDefault() != nil {
      if let t = payloadType(e.type, new.getUniqueCaseForDefault()!) { receive(rest, t) }
    } else { receive(rest, e.type) }
    edit.erase(instruction: i)
  }

  private func visitSelect(_ s: SelectEnumInst) {
    let cases = s.bridged.SelectEnumInst_cases(), last = s.bridged.SelectEnumInst_getUniqueCaseForDefault()
    if s.bridged.SelectEnumInst_hasDefault(), last >= 0 {
      var list: [(index: Int, value: BridgedValue)] = []
      for (k, c) in (cases + [last]).enumerated() { list.append((c, s.operands[1 + k].value.bridged)) }
      let new = Builder(before: s, edit).bridged.createSelectEnum(s.enumOperand.value.bridged, s.type.bridged, list, OptionalBridgedValue(obj: nil)).getAs(SelectEnumInst.self)
      created(new)
      s.replace(with: new, edit)
    }
  }

  // MARK: Casts

  private func visitCast(_ i: SingleValueInstruction) {
    guard let o = i.operands.first?.value else { return }
    func b() -> Builder { Builder(before: i, edit) }
    /// Whether the inner cast can be left out.
    func isFoldable(_ inner: SingleValueInstruction) -> Bool {
      if inner.ownership != .owned { return true }
      return inner.uses.ignoreDebugUses.isSingleUse && inner.parentBlock == i.parentBlock
    }
    func fold(_ inner: SingleValueInstruction, _ make: (Value) -> SingleValueInstruction) {
      if !isFoldable(inner) { return }
      let new = make(inner.operands[0].value)
      if new.ownership != i.ownership, hasOwnership, i.ownership != .none {
        // Not the same kind of value: leave it.
        edit.erase(instruction: new)
        return
      }
      i.uses.replaceAll(with: new, edit)
      edit.erase(instruction: i)
      if inner.uses.ignoreDebugUses.isEmpty { edit.erase(instruction: inner) }
    }
    switch i {
    case is RefToRawPointerInst:
      if let x = o as? UncheckedRefCastInst, x.fromInstance.type.isClass { replaceTrivial(i, {
        let new = b().bridged.createRefToRawPointer(x.fromInstance.bridged, i.type.bridged).getAs(RefToRawPointerInst.self)
        created(new)
        return new
      }()) }
    case is UpcastInst:
      if let x = o as? UpcastInst { fold(x) { b().createUpcast(from: $0, to: i.type) } }
    case is UncheckedRefCastInst:
      if let x = o as? UncheckedRefCastInst { fold(x) { b().createUncheckedRefCast(from: $0, to: i.type) } }
      else if let x = o as? UpcastInst { fold(x) { b().createUncheckedRefCast(from: $0, to: i.type) } }
      else if i.type.isExactSuperclass(of: o.type) {
        let new = b().createUpcast(from: o, to: i.type)
        i.uses.replaceAll(with: new, edit)
        edit.erase(instruction: i)
      }
    case let e as EndCOWMutationInst:
      // The cast goes after it, where it can be folded with others.
      guard let x = o as? SingleValueInstruction, x is UncheckedRefCastInst || x is UpcastInst, x.uses.ignoreDebugUses.isSingleUse,
        !hasOwnership || x.parentBlock == i.parentBlock else { return }
      let y = b().createEndCOWMutation(instance: x.operands[0].value, keepUnique: e.doKeepUnique)
      let new: SingleValueInstruction = x is UpcastInst ? b().createUpcast(from: y, to: i.type) : b().createUncheckedRefCast(from: y, to: i.type)
      i.uses.replaceAll(with: new, edit)
      edit.erase(instruction: i)
      edit.erase(instruction: x)
    case is UncheckedTrivialBitCastInst:
      if let x = o as? UncheckedTrivialBitCastInst { replaceTrivial(i, b().createUncheckedTrivialBitCast(from: x.operands[0].value, to: i.type)) }
      else if let x = o as? UncheckedRefCastInst, x.ownership != .owned { replaceTrivial(i, b().createUncheckedTrivialBitCast(from: x.fromInstance, to: i.type)) }
    case is UncheckedBitwiseCastInst:
      if i.type.isTrivial(in: function) && o.type.isTrivial(in: function) {
        var from = o
        if let x = o as? UncheckedBitwiseCastInst { from = x.operand.value }
        if from.type.isTrivial(in: function) { replaceTrivial(i, b().createUncheckedTrivialBitCast(from: from, to: i.type)) }
      } else if i.type.isClass && o.type.isClass && i.ownership == .none && o.ownership == .none {
        replaceTrivial(i, b().createUncheckedRefCast(from: o, to: i.type))
      }
    case let c as ConvertEscapeToNoEscapeInst:
      if let t = c.fromFunction as? ThinToThickFunctionInst, t.uses.isSingleUse || !hasOwnership || t.ownership == .none {
        let new = b().createThinToThickFunction(thinFunction: t.operand.value, resultType: i.type)
        i.uses.replaceAll(with: new, edit)
        edit.erase(instruction: i)
      }
    default: break
    }
  }

  // MARK: Calls

  /// The users of a call's result, if they only count it or take it apart; in the order from
  /// the call on.
  private func countingUsers(_ root: Value) -> [Instruction]? {
    var r: [Instruction] = [], work: [Value] = [root]
    while let v = work.popLast() {
      for u in v.uses {
        switch u.instruction {
        case is DebugValueInst: break
        case is DestroyValueInst, is EndBorrowInst, is StrongRetainInst, is StrongReleaseInst, is RetainValueInst, is ReleaseValueInst: r.append(u.instruction)
        case let x as SingleValueInstruction where x is TupleExtractInst || x is StructExtractInst || x is CopyValueInst || x is BeginBorrowInst || x is PointerToAddressInst:
          r.append(x)
          work.append(x)
        default: return nil
        }
        if r.count > 1000 { return nil }
      }
    }
    return r
  }

  /// A function that is only converted before it is called.
  private func calledDirectly(_ a: FullApplySite) -> Bool {
    var f = a.callee, steps = 0
    while steps < 100 {
      steps += 1
      switch f {
      case let x as ConvertEscapeToNoEscapeInst: f = x.fromFunction
      case let x as MarkDependenceInst: f = x.value
      case let x as CopyValueInst: f = x.operand.value
      case let x as ConvertFunctionInst:
        var g = x.fromFunction
        if let y = g as? ThinToThickFunctionInst { g = y.operand.value }
        guard g is FunctionRefInst, !a.hasSubstitutions, soptCanCall(g, a) else { return false }
        let b = Builder(before: a, edit), (arguments, borrows) = soptConvertedArguments(of: a, for: g, b)
        if let y = a as? ApplyInst {
          let throwing = g.type.bridged.ast.node.function!.errorResult != nil
          let new = b.createApply(function: g, SubstitutionMap(), arguments: arguments, isNonThrowing: throwing && y.isNonThrowing, isNonAsync: y.isNonAsync)
          let value: Value = new.type == y.type ? new : soptForwardingCast(new, to: y.type, b)
          for v in borrows { b.createEndBorrow(of: v) }
          y.replace(with: value, edit)
        } else if let y = a as? TryApplyInst {
          b.createTryApply(function: g, SubstitutionMap(), arguments: arguments, normalBlock: y.normalBlock, errorBlock: y.errorBlock, isNonAsync: y.isNonAsync)
          for v in borrows { for s in [y.normalBlock, y.errorBlock] { Builder(before: s.instructions.first!, edit).createEndBorrow(of: v) } }
          edit.erase(instruction: y)
        }
        return true
      default: return false
      }
    }
    return false
  }

  private func visitApply(_ a: ApplyInst) {
    if a.callee is PartialApplyInst || calledDirectly(a) { return }
    if let f = a.referencedFunction, f.effectAttribute == .readNone || f.effectAttribute == .readOnly, a.indirectResultOperands.isEmpty,
      hasOwnership || !a.argumentOperands.contains(where: { a.convention(of: $0)?.isConsumed ?? false && !$0.value.type.isTrivial(in: function) }),
      let users = countingUsers(a) {
      // Without the call its owned arguments are destroyed here.
      let b = Builder(before: a, edit)
      for o in a.argumentOperands where a.convention(of: o)?.isConsumed ?? false {
        if o.value.type.isAddress { b.createDestroyAddr(address: o.value) } else if !o.value.type.isTrivial(in: function) { b.createDestroyValue(operand: o.value) }
      }
      for i in users.reversed() where !i.isDeleted { edit.erase(instruction: i) }
      edit.erase(instruction: a)
    }
  }

  private func visitTryApply(_ a: TryApplyInst) {
    if calledDirectly(a) { return }
    guard let t = a.callee as? ThinToThickFunctionInst, !a.callee.type.isCalleeConsumedFunction else { return }
    Builder(before: a, edit).createTryApply(function: t.operand.value, a.substitutionMap, arguments: Array(a.arguments), normalBlock: a.normalBlock,
                                          errorBlock: a.errorBlock, isNonAsync: a.isNonAsync, specializationInfo: a.specializationInfo)
    edit.erase(instruction: a)
  }
}
