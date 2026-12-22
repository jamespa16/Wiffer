// What an instruction may do to a counted object: take a reference to it away, or need it
// (lib/SILOptimizer/Analysis/ARCAnalysis.cpp).

struct SoptCountEffects {
  private let context: FunctionPassContext
  private let alias: BridgedAliasAnalysis
  /// Answers that may still be computed; after that everything may happen.
  var budget = 0
  private var answers: [UInt64: UInt8] = [:]

  init(_ c: FunctionPassContext) {
    context = c
    alias = BridgedPassContext(c._bridged).getAliasAnalysis()
  }

  /// Whether it can matter to any object.
  static func isRelevant(_ i: Instruction) -> Bool { mayUseSomething(i) || mayDecrementSomething(i) }

  static func mayDecrementSomething(_ i: Instruction) -> Bool {
    switch i.bridged.kind {
    case .isUniqueInst, .beginCOWMutationInst, .destroyNotEscapedClosureInst: return true
    default: return i.mayRelease
    }
  }

  static func mayUseSomething(_ i: Instruction) -> Bool {
    switch i.bridged.kind {
    case .functionRefInst, .dynamicFunctionRefInst, .previousDynamicFunctionRefInst, .integerLiteralInst, .floatLiteralInst,
         .stringLiteralInst, .allocStackInst, .allocRefInst, .allocRefDynamicInst, .allocBoxInst, .metatypeInst,
         .witnessMethodInst, .deallocStackInst, .debugValueInst, .upcastInst, .addressToPointerInst, .pointerToAddressInst,
         .uncheckedRefCastInst, .uncheckedAddrCastInst, .refToRawPointerInst, .rawPointerToRefInst, .uncheckedBitwiseCastInst,
         .endInitLetRefInst, .beginDeallocRefInst, .structExtractInst, .tupleExtractInst, .structElementAddrInst,
         .tupleElementAddrInst, .uncheckedTakeEnumDataAddrInst, .uncheckedBorrowEnumDataAddrInst, .uncheckedInPlaceEnumDataAddrInst,
         .refElementAddrInst, .refTailAddrInst, .uncheckedEnumDataInst, .indexAddrInst, .indexRawPointerInst, .enumInst,
         .structInst, .tupleInst, .condFailInst, .branchInst, .condBranchInst, .unreachableInst:
      return false
    case .uncheckedTrivialBitCastInst:
      return !i.operands[0].value.type.isTrivial(in: i.parentFunction)
    case .builtinInst:
      if i.mayReadOrWriteMemory { return true }
      let f = i.parentFunction
      for o in i.operands where !o.value.type.isTrivial(in: f) { return true }
      return false
    default:
      return true
    }
  }

  private mutating func ask(_ i: Instruction, _ v: Value, _ question: UInt8, _ number: Int, _ root: Int32,
                            _ answer: (SoptCountEffects) -> Bool) -> Bool {
    let key = UInt64(number) << 32 | UInt64(UInt32(bitPattern: root))
    let old = answers[key] ?? 0
    if old & question != 0 { return old & (question << 1) != 0 }
    if budget <= 0 { return true }
    budget -= 1
    let r = answer(self)
    answers[key] = old | question | (r ? question << 1 : 0)
    return r
  }

  /// `number`, `root`: small numbers for the instruction and the value.
  mutating func mayDecrement(_ i: Instruction, _ v: Value, _ number: Int, _ root: Int32) -> Bool {
    if !SoptCountEffects.mayDecrementSomething(i) { return false }
    switch i.bridged.kind {
    case .applyInst, .tryApplyInst, .builtinInst: break
    default: return true
    }
    return ask(i, v, 1, number, root) { e in
      if let a = i.nsilAsFullApplySite, a.isCalleeNoReturn { return true }
      guard let isReleased = soptHooks.isObjectReleased else { return true }
      return isReleased(e.context._bridged, e.alias, v.bridged, i.bridged)
    }
  }

  /// Whether the object has to be there for the instruction.
  mutating func mayUse(_ i: Instruction, _ v: Value, _ number: Int, _ root: Int32) -> Bool {
    if !SoptCountEffects.mayUseSomething(i) { return false }
    let address: Value
    switch i.bridged.kind {
    case .loadInst: address = i.operands[0].value
    case .storeInst: address = unsafeDowncast(i, to: StoreInst.self).destination
    case .switchEnumInst, .switchValueInst, .checkedCastBranchInst:
      if i.mayReadOrWriteMemory { return true }
      return ask(i, v, 4, number, root) { e in i.operands.contains { e.mayAlias($0.value, v) } }
    default: return true
    }
    return ask(i, v, 4, number, root) { e in
      guard let isVisible = soptHooks.isAddressVisible else { return true }
      return isVisible(e.context._bridged, e.alias, address.bridged, v.bridged)
    }
  }

  /// Whether the instruction is a call that takes the object for granted all the time that
  /// it runs, so that a reference is needed even if the call gives one away.
  mutating func mayNeedThroughout(_ i: Instruction, _ v: Value, _ number: Int, _ root: Int32) -> Bool {
    if i.bridged.kind == .destroyNotEscapedClosureInst { return true }
    guard let a = i.nsilAsFullApplySite else { return false }
    return ask(i, v, 16, number, root) { e in
      if a.callee.type.calleeConvention == .directGuaranteed && e.mayAlias(a.callee, v) { return true }
      for o in a.argumentOperands {
        guard let c = a.convention(of: o), c.isGuaranteed else { continue }
        if e.mayAlias(o.value, v) { return true }
      }
      return false
    }
  }

  func mayAlias(_ a: Value, _ b: Value) -> Bool {
    guard let ask = soptHooks.mayAlias else { return true }
    return ask(context._bridged, alias, a.bridged, b.bridged)
  }
}

/// Whether the program ends in this block, with nothing in it that counts references on the
/// way (isARCInertTrapBB).
func soptIsInertTrap(_ b: BasicBlock) -> Bool {
  if !(b.terminator is UnreachableInst) { return false }
  var i = b.terminator.previous
  while let x = i {
    i = x.previous
    if !x.mayHaveSideEffects || x is CondFailInst { continue }
    if let a = x as? ApplyInst, let f = a.referencedFunction, f.isProgramTerminationPoint { continue }
    if let k = x as? BuiltinInst, k.name == "condUnreachable" || k.name == "int_trap" { continue }
    return false
  }
  return true
}
