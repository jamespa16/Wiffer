// What instructions do to ownership and memory. The regular cases come from upstream's
// tables (nsil_tables_generated.swift); this file has the kinds marked `special` there.
// Sources, under lib/SIL/IR: ValueOwnership.cpp, OperandOwnership.cpp and
// SILInstruction.cpp.

typealias NsilOwnership = BridgedValue.Ownership
typealias NsilOperandUse = BridgedOperand.OperandOwnership

// MARK: - Ownership of values

/// ValueOwnershipKind::merge: `none` goes with everything, others only with
/// themselves. Nil: they conflict.
func nsilMerge(_ a: NsilOwnership?, _ b: NsilOwnership) -> NsilOwnership? {
  guard let a else { return nil }
  if a == b || b == .None { return a }
  return a == .None ? b : nil
}

/// The ownership that a forwarding instruction with these operands gets, before nsilForwardToInit.
func nsilForwardedOwnership(_ operands: [SwiftObject]) -> NsilOwnership {
  var o: NsilOwnership? = .None
  for p in operands { o = nsilMerge(o, BridgedValue(obj: p).getOwnership()) }
  return o ?? .None     // upstream asserts; the verifier reports it
}

/// ValueOwnershipKind::forwardToInit: a noncopyable struct or enum made of nothing or of trivial
/// values is owned, though nothing was consumed: destroying it runs its deinit. In a function
/// without ownership nothing has any.
func nsilForwardToInit(_ n: NsilInstNode, _ f: BridgedFunction?) {
  if (n.nsilKind == .structInst || n.nsilKind == .enumInst) && n.storedOwnership == .None && f?.hasOwnership() == true
      && n.nsilValueType.isMoveOnly() { n.storedOwnership = .Owned }
}

/// SILResultInfo::getOwnershipKind (lib/SIL/IR/SILType.cpp). An unowned result counts as
/// owned: a retain follows the call.
private func ownership(of r: BridgedResultInfo, _ type: BridgedASTType, _ f: BridgedFunction) -> NsilOwnership {
  switch r.convention {
  case .Owned, .Autoreleased: return .Owned
  case .Unowned: return BridgedType(type).isTrivial(f) ? .None : .Owned
  case .UnownedInnerPointer: return BridgedType(type).isTrivial(f) ? .None : .Unowned
  case .Guaranteed: return .Guaranteed
  case .Indirect, .Pack: return f.hasLoweredAddresses() ? .None : .Owned
  case .GuaranteedAddress: return f.hasLoweredAddresses() ? .None : .Guaranteed
  case .Inout: return .None
  }
}

/// The ownership of the direct results of a function together. `map`: of its types to those
/// of `f`.
private func directResultOwnership(_ info: NsilFunctionInfo, _ f: BridgedFunction, _ map: (BridgedASTType) -> BridgedASTType) -> NsilOwnership {
  let lowered = f.hasLoweredAddresses()
  var o: NsilOwnership? = .None
  for r in info.results {
    if r.convention == .Pack || (r.convention == .Indirect && lowered) { continue }
    o = nsilMerge(o, ownership(of: r, map(r.type.getRawType().substLowered(info.patternSubstitutions)), f))
  }
  return o ?? .None
}

/// visitFullApplySite
private func resultOwnership(ofApply a: BridgedInstruction, _ type: BridgedType, _ f: BridgedFunction) -> NsilOwnership {
  if type.isAddress() || type.isTrivial(f) { return .None }
  return directResultOwnership(a.ApplySite_getSubstitutedCalleeType().node.function!, f) { $0 }
}

/// What a return asks for follows from the function's type, not from the value
/// (ReturnInst's constructor).
private func returnOwnership(_ value: BridgedValue, _ f: BridgedFunction) -> NsilOwnership {
  if value.getType().isTrivial(f) { return .None }
  return directResultOwnership(f.info, f) { f.mapTypeIntoEnvironment($0) }
}

func nsilOwnership(of v: BridgedValue) -> NsilOwnership {
  let n = v.node
  switch n.nodeKind {
  case .undef, .placeholder: return .None
  case .argument, .functionArgument:
    let owner = v.obj.getAs(NsilOwnedValueNode.self).owner!
    let b = nsilBlock(owner)
    guard let p = b.parent, !b.isInGlobal, !b.isDebugReconstruction,
          p.getAs(NsilFunctionNode.self).flags.contains(.hasOwnership) else { return .None }
    return n.storedOwnership
  case .multiValueResult, .singleValueInstruction, .instruction: break
  }
  let isResult = n.nodeKind == .multiValueResult
  let i = BridgedInstruction(isResult ? v.obj.getAs(NsilOwnedValueNode.self).owner! : v.obj)
  // An instruction in no block counts as one in OSSA, but needs the function for its
  // type; a stored ownership is all there is to tell.
  guard let block = i.node.parent else { return n.storedOwnership }
  let b = nsilBlock(block)
  guard let p = b.parent, !b.isInGlobal, !b.isDebugReconstruction else { return .None }
  let f = BridgedFunction(obj: p)
  if !f.hasOwnership() { return .None }
  if isResult { return n.storedOwnership }

  let type = n.nsilValueType
  var isTrivial: Bool { type.isAddress() || type.isTrivial(f) }
  func apply(_ r: NsilResultRule) -> NsilOwnership {
    switch r {
    case .none, .special: return .None
    case .owned: return .Owned
    case .guaranteed: return .Guaranteed
    case .unowned: return .Unowned
    case .ownedOrNone: return isTrivial ? .None : .Owned
    case .guaranteedOrNone: return isTrivial ? .None : .Guaranteed
    case .unownedOrNone: return isTrivial ? .None : .Unowned
    case .forwarding: return isTrivial ? .None : n.storedOwnership
    }
  }
  let rule = i.kind.resultRule
  if rule != .special { return apply(rule) }
  switch i.kind {
  case .rawPointerToRefInst: return i.RawPointerToRefInst_isImmortal() ? .None : .Owned
  case .tupleExtractInst, .structExtractInst:
    return isTrivial || i.operand(0).getOwnership() == .None ? .None : .Guaranteed
  case .enumInst:
    if !f.hasLoweredAddresses() && !type.isLoadable(f) { return .Owned }
    return isTrivial ? .None : n.storedOwnership
  case .uncheckedOwnershipConversionInst: return n.storedOwnership
  case .applyInst: return resultOwnership(ofApply: i, type, f)
  case .endApplyInst:
    let token = i.operand(0)
    if token.getKind() != .MultipleValueInstructionResult { return .None }
    return resultOwnership(ofApply: BridgedMultiValueResult(obj: token.obj).getParent(), type, f)
  case .loadInst: return (1...2).contains(i.LoadInst_getLoadOwnership()) ? .Owned : .None
  case .dropDeinitInst: return type.isAddress() ? .None : .Owned
  case .partialApplyInst: return .Owned
  case .builtinInst:
    let id = i.BuiltinInst_getID()
    return id == .None ? .None : apply(id.resultRule)   // LLVM intrinsics: none
  default: return .None
  }
}

/// The convention's ownership of an argument (ValueOwnershipKind's constructor).
public func BridgedValueOwnership_init(_ f: BridgedFunction, _ type: BridgedType,
                                       _ convention: BridgedArgumentConvention) -> BridgedValue.Ownership {
  if f.hasLoweredAddresses() || !convention.isIndirectIn {
    if type.isAddress() { return .None }
  }
  if type.isTrivial(f) { return .None }
  switch convention {
  case .Indirect_In, .Direct_Owned: return .Owned
  case .Indirect_In_Guaranteed, .Direct_Guaranteed: return .Guaranteed
  case .Direct_Unowned: return .Unowned
  default: return .None
  }
}
extension BridgedArgumentConvention {
  fileprivate var isIndirectIn: Bool { self == .Indirect_In || self == .Indirect_In_Guaranteed }
}

// MARK: - Ownership of operands

/// OperandOwnership::getOwnershipConstraint. A nil kind accepts every ownership.
func nsilConstraint(_ u: NsilOperandUse) -> (kind: NsilOwnership?, endsLifetime: Bool) {
  switch u {
  case .TrivialUse: return (.None, false)
  case .NonUse, .InstantaneousUse, .UnownedInstantaneousUse, .DebugUse, .ForwardingUnowned, .PointerEscape,
       .BitwiseEscape, .Borrow, .AnyInteriorPointer: return (nil, false)
  case .DestroyingConsume, .ForwardingConsume: return (.Owned, true)
  case .InteriorPointer, .GuaranteedForwarding: return (.Guaranteed, false)
  case .EndBorrow, .Reborrow: return (.Guaranteed, true)
  }
}

func nsilCanAccept(_ u: NsilOperandUse, _ o: NsilOwnership) -> Bool {
  if o == .None { return true }
  let c = nsilConstraint(u)
  if c.kind != nil && c.kind! != o { return false }
  if o != .Unowned { return true }
  switch u {      // canAcceptUnownedValue
  case .NonUse, .UnownedInstantaneousUse, .DebugUse, .ForwardingUnowned, .PointerEscape, .BitwiseEscape: return true
  default: return false
  }
}

/// ValueOwnershipKind::getForwardingOperandOwnership. Upstream doesn't allow Unowned
/// everywhere and asserts; the operand then has a use that no unowned value satisfies.
private func forwardingUse(_ o: NsilOwnership, allowUnowned: Bool) -> NsilOperandUse {
  switch o {
  case .Unowned: return allowUnowned ? .ForwardingUnowned : .ForwardingConsume
  case .None: return .TrivialUse
  case .Guaranteed: return .GuaranteedForwarding
  case .Owned: return .ForwardingConsume
  }
}

/// getFunctionArgOwnership
private func argumentUse(_ c: BridgedArgumentConvention, scoped: Bool, forwardsGuaranteed: Bool) -> NsilOperandUse {
  switch c {
  case .Indirect_In, .Indirect_In_CXX, .Direct_Owned, .Pack_Owned: return .ForwardingConsume
  // An argument with a guaranteed convention lives as long as the coroutine.
  case .Indirect_In_Guaranteed, .Pack_Guaranteed, .Pack_Inout, .Pack_Out: return scoped ? .Borrow : .InstantaneousUse
  case .Direct_Guaranteed:
    return scoped ? .Borrow : forwardsGuaranteed ? .GuaranteedForwarding : .InstantaneousUse
  case .Direct_Unowned: return .UnownedInstantaneousUse
  case .Indirect_Out, .Indirect_Inout, .Indirect_InoutAliasable: return .TrivialUse
  }
}

func nsilOperandOwnership(_ op: BridgedOperand) -> NsilOperandUse {
  let i = BridgedInstruction(op.op.pointee.user), n = i.node
  if op.isTypeDependent() {
    // Upstream doesn't tell these two's dependent operands from the others.
    if i.kind != .packElementGetInst && i.kind != .tuplePackElementAddrInst { return .NonUse }
  }
  guard let block = n.parent, let p = nsilBlock(block).parent, !nsilBlock(block).isInGlobal else { return .InstantaneousUse }
  let f = BridgedFunction(obj: p)
  if !f.hasOwnership() { return .InstantaneousUse }

  let index = op.index
  func fixed(_ r: NsilOperandRule) -> NsilOperandUse {
    switch r {
    case .nonUse, .never, .special: return .NonUse
    case .trivialUse: return .TrivialUse
    case .instantaneousUse: return .InstantaneousUse
    case .unownedInstantaneousUse: return .UnownedInstantaneousUse
    case .forwardingUnowned: return .ForwardingUnowned
    case .pointerEscape: return .PointerEscape
    case .bitwiseEscape: return .BitwiseEscape
    case .borrow: return .Borrow
    case .destroyingConsume: return .DestroyingConsume
    case .forwardingConsume: return .ForwardingConsume
    case .interiorPointer: return .InteriorPointer
    case .anyInteriorPointer: return .AnyInteriorPointer
    case .guaranteedForwarding: return .GuaranteedForwarding
    case .endBorrow: return .EndBorrow
    case .reborrow: return .Reborrow
    case .debugUse: return .DebugUse
    case .forwarding: return forwardingUse(n.storedOwnership, allowUnowned: false)
    case .forwardingAny: return forwardingUse(n.storedOwnership, allowUnowned: true)
    }
  }
  let rule = i.kind.operandRule
  if rule != .special { return fixed(rule) }

  let value = op.getValue()
  var isAddress: Bool { value.getType().isAddress() }
  var isTrivialOrAddress: Bool { isAddress || value.getType().isTrivial(f) }
  switch i.kind {
  case .applyInst, .tryApplyInst, .beginApplyInst:
    let callee = i.ApplySite_getSubstitutedCalleeType().node.function!
    let scoped = i.kind == .beginApplyInst
    if isAddress { return .TrivialUse }
    if index == 0 { return argumentUse(callee.calleeConvention, scoped: scoped, forwardsGuaranteed: false) }
    let c = nsilArgumentConvention(callee, index - 1, f.hasLoweredAddresses())
    return argumentUse(c, scoped: scoped, forwardsGuaranteed: callee.results.contains { $0.convention == .Guaranteed })
  case .partialApplyInst:
    if !i.PartialApplyInst_isOnStack() { return .ForwardingConsume }
    if isTrivialOrAddress { return .TrivialUse }
    if i.PartialApplyInst_getExecutionSemantics().hasValue {
      return value.getType().isMoveOnly() && value.getOwnership() != .Owned ? .Borrow : .ForwardingConsume
    }
    return .Borrow
  case .yieldInst: return isAddress ? .TrivialUse : argumentUse(i.YieldInst_getConvention(op), scoped: false, forwardsGuaranteed: false)
  case .returnInst:
    switch returnOwnership(value, f) {
    case .None: return .TrivialUse
    case .Guaranteed: return .GuaranteedForwarding
    case .Unowned: return .UnownedInstantaneousUse
    case .Owned: return .ForwardingConsume
    }
  case .returnBorrowInst: return index == 0 ? .GuaranteedForwarding : .EndBorrow
  case .branchInst:
    let a = nsilBlock(i.successorTargets[0]).nsilArguments
    guard index < a.count else { return .TrivialUse }
    let dest = BridgedArgument(obj: a[index]), o = BridgedValue(obj: a[index]).getOwnership()
    if o == .Guaranteed { return dest.isReborrow() ? .Reborrow : .GuaranteedForwarding }
    return forwardingUse(o, allowUnowned: true)
  case .convertEscapeToNoEscapeInst:
    return value.getType().ast.node.function?.executionSemantics != nil ? .ForwardingConsume : .PointerEscape
  case .beginBorrowInst: return .Borrow
  case .makeBorrowInst: return .InstantaneousUse
  case .borrowedFromInst: return index == 0 ? .GuaranteedForwarding : .Borrow
  case .storeBorrowInst: return index == 0 ? .Borrow : .TrivialUse
  case .deallocPartialRefInst: return index == 0 ? .DestroyingConsume : .TrivialUse
  case .selectEnumInst: return index == 0 ? .InstantaneousUse : .TrivialUse
  case .dropDeinitInst: return isAddress ? .TrivialUse : .ForwardingConsume
  case .storeInst, .assignInst: return index == 0 ? .DestroyingConsume : .TrivialUse
  case .assignOrInitInst: return index == 1 ? .DestroyingConsume : .InstantaneousUse   // self, value, functions
  case .copyBlockWithoutEscapingInst: return index == 1 ? .ForwardingConsume : .UnownedInstantaneousUse
  case .markDependenceInst:
    if index == 0 { return forwardingUse(n.storedOwnership, allowUnowned: true) }
    switch i.MarkDependenceInst_dependenceKind() {
    case .NonEscaping: return isAddress ? .AnyInteriorPointer : .Borrow
    case .Unresolved: return .UnownedInstantaneousUse
    case .Escaping: return .PointerEscape
    }
  case .markDependenceAddrInst: return index == 0 ? .TrivialUse : .PointerEscape
  case .beginDeallocRefInst: return index == 0 ? .DestroyingConsume : .NonUse
  case .keyPathInst: return .ForwardingConsume
  case .tupleAddrConstructorInst: return isAddress ? .TrivialUse : .DestroyingConsume
  case .builtinInst:
    let id = i.BuiltinInst_getID()
    if id == .None { return .TrivialUse }          // LLVM intrinsics
    if id.operandRule != .special { return fixed(id.operandRule) }
    let last = index == Int(n.numOperands - n.numTypeDependent) - 1
    switch id {
    case .StartAsyncLetWithLocalBuffer: return index == 0 ? .TrivialUse : .Borrow
    case .CreateAsyncTask: return index == 4 ? .ForwardingConsume : last ? .DestroyingConsume : .InstantaneousUse
    case .AddTaskLocalValue, .TaskLocalValuePush: return index == 0 || isAddress ? .TrivialUse : .DestroyingConsume
    case .ResumeNonThrowingContinuationReturning, .ResumeThrowingContinuationReturning,
         .ResumeThrowingContinuationThrowing: return index == 1 ? .DestroyingConsume : .TrivialUse
    default: return isAddress ? .TrivialUse : .InstantaneousUse
    }
  default: return .NonUse
  }
}

/// The convention of argument `i`, counting indirect results first.
func nsilArgumentConvention(_ f: NsilFunctionInfo, _ i: Int, _ loweredAddresses: Bool) -> BridgedArgumentConvention {
  let n = nsilNumIndirectResults(f, loweredAddresses)
  if i < n { return .Indirect_Out }
  return i - n < f.parameters.count ? f.parameters[i - n].convention : .Direct_Unowned
}

// MARK: - Memory

/// doesCastPreserveOwnershipForTypes (lib/SIL/Utils/DynamicCasts.cpp): the result is the same
/// object as the operand. Not between a class and a value, which may be put in a box, and not
/// from AnyObject, which may be such a box. Upstream's exceptions for NSError and COM are
/// missing.
func nsilCastPreservesOwnership(_ i: BridgedInstruction) -> Bool {
  guard let d = i.node.detail, d.types.count >= 2 else { return false }
  return nsilClassifyCast(d.types[0], d.types[1], objCInterop: i.node.module!.usesObjCInterop).preservesOwnership
}

/// `isScalar`: checked_cast_br and unconditional_checked_cast can do it
/// (canIRGenUseScalarCheckedCastInstructions).
func nsilClassifyCast(_ source: BridgedASTType, _ target: BridgedASTType, objCInterop: Bool) -> (isScalar: Bool, preservesOwnership: Bool) {
  func object(_ t: BridgedASTType) -> BridgedASTType {
    var t = t
    while t.isOptional() { t = t.node.children[0] }
    return t
  }
  func isMetatype(_ t: BridgedASTType) -> Bool { t.isMetatypeType() || t.isExistentialMetatypeType() }
  // isAnyClassReferenceType
  func isReference(_ t: BridgedASTType) -> Bool {
    switch t.node.kind {
    case .builtinNativeObject, .builtinBridgeObject, .box: return true
    default: return hasClass(t) || t.isClassExistential()
    }
  }
  // mayHaveSuperclass
  func hasClass(_ t: BridgedASTType) -> Bool { t.getClassOrBoundClass() != nil || t.archetypeRequiresClass() }
  func isPotentiallyAnyObject(_ t: BridgedASTType) -> Bool {
    let t = object(t)
    if t.isArchetype() {
      for p in t.node.signature.protocols(of: t.node.children[0]) {
        let name = p.nsilName
        if !name.isSame(BridgedStringRef("Copyable")) && !name.isSame(BridgedStringRef("Escapable")) { return false }
      }
      return t.getSuperClassType().type == nil
    }
    return t.isExistential() && t.isClassExistential() && t.node.protocols.isEmpty && t.getClassOrBoundClass() == nil
      && !t.node.children.contains { $0.getClassOrBoundClass() != nil }
  }
  // canIRGenUseScalarCheckedCastInstructions
  if source.hasParameterizedExistential || target.hasParameterizedExistential { return (false, false) }
  let from = source.isOptional() ? source.node.children[0] : source
  if target.isArchetype() {
    // It could be NSError.
    if !isReference(from) || (objCInterop ? target.getSuperClassType().type == nil : !target.archetypeRequiresClass()) { return (false, false) }
  } else if !((isReference(from) || isMetatype(from)) && isReference(target)) && !(isMetatype(from) && isMetatype(target)) {
    return (false, false)
  }
  if isPotentiallyAnyObject(source) { return (true, false) }
  return (true, !isPotentiallyAnyObject(target) || hasClass(source) || source.isClassExistential())
}

/// SILDynamicCastInst::isRCIdentityPreserving
private func nsilCastKeepsIdentity(_ i: BridgedInstruction) -> Bool {
  guard let p = i.node.parent.flatMap({ nsilBlock($0).parent }), let d = i.node.detail, d.types.count >= 2 else { return false }
  let f = BridgedFunction(obj: p)
  if f.getLoweredType(d.types[0], false).isTrivial(f) && f.getLoweredType(d.types[1], false).isTrivial(f) { return true }
  return nsilCastPreservesOwnership(i)
}

func nsilMemoryBehavior(_ i: BridgedInstruction) -> BridgedMemoryBehavior {
  switch i.kind {
  case .builtinInst:
    switch i.BuiltinInst_getID() {
    case .ZeroInitializer, .PrepareInitialization: return i.node.numOperands > 0 ? .MayWrite : .None
    case .WillThrow: return .MayRead
    case .None: return nsilIntrinsicBehavior(i.BuiltinInst_getName())
    case let id: return id.isReadNone ? .None : .MayHaveSideEffects
    }
  case .unconditionalCheckedCastInst: return nsilCastPreservesOwnership(i) ? i.kind.memBehavior : .MayHaveSideEffects
  case .applyInst, .tryApplyInst, .beginApplyInst:
    if let f = nsilCalleeFunction(i.operand(0)), f.getEffectAttribute() == .ReadNone { return .None }
    return .MayHaveSideEffects
  case .globalAddrInst:
    // A global of a type of unknown size may live in a buffer which alloc_global makes.
    let g = i.GlobalAccessInst_getGlobal()
    return g.canBeInitializedStatically() ? .None : .MayHaveSideEffects
  case .loadInst:
    switch i.LoadInst_getLoadOwnership() {
    case 1: return .MayReadWrite            // take: conservatively
    case 2: return .MayHaveSideEffects      // copy
    default: return .MayRead
    }
  case .storeInst: return i.StoreInst_getStoreOwnership() == 2 ? .MayHaveSideEffects : .MayWrite
  case .markDependenceInst: return i.operand(1).getType().isAddress() ? .MayRead : .None
  default: return i.kind.memBehavior
  }
}

/// Upstream asks LLVM for the attributes. These are the families that Swift code uses;
/// an unknown name has side effects.
private func nsilIntrinsicBehavior(_ name: BridgedStringRef) -> BridgedMemoryBehavior {
  let pure: [StaticString] = [
    "int_ctlz", "int_cttz", "int_ctpop", "int_bswap", "int_bitreverse", "int_sqrt", "int_fma", "int_fabs",
    "int_floor", "int_ceil", "int_trunc", "int_rint", "int_nearbyint", "int_round", "int_sin", "int_cos",
    "int_exp", "int_log", "int_pow", "int_minnum", "int_maxnum", "int_minimum", "int_maximum", "int_copysign",
    "int_smax", "int_smin", "int_umax", "int_umin", "int_sadd", "int_uadd", "int_ssub", "int_usub", "int_smul",
    "int_umul", "int_fshl", "int_fshr", "int_abs", "int_vector_reduce",
  ]
  for p in pure {
    let q = BridgedStringRef(p)
    if name.count >= q.count && BridgedStringRef(data: name.data, count: q.count).isSame(q) { return .None }
  }
  return .MayHaveSideEffects
}

/// ApplyInstBase::getCalleeFunction: through conversions and partial applications.
func nsilCalleeFunction(_ callee: BridgedValue) -> BridgedFunction? {
  var v = callee
  // Instructions in unreachable blocks can use each other in a circle.
  for _ in 0 ..< 1000 where v.getKind() == .SingleValueInstruction {
    let i = BridgedInstruction(v.obj)
    switch i.kind {
    case .functionRefInst: return i.FunctionRefBaseInst_getReferencedFunction()
    case .thinToThickFunctionInst, .convertFunctionInst, .convertEscapeToNoEscapeInst, .beginBorrowInst, .copyValueInst,
         .partialApplyInst: v = i.operand(0)
    default: return nil
    }
  }
  return nil
}

func nsilReferencedFunction(_ v: BridgedValue) -> BridgedFunction? {
  guard v.getKind() == .SingleValueInstruction else { return nil }
  let i = BridgedInstruction(v.obj)
  return i.kind == .functionRefInst ? i.FunctionRefBaseInst_getReferencedFunction() : nil
}

/// SILInstruction::mayTrap
private func nsilMayTrap(_ i: BridgedInstruction) -> Bool {
  switch i.kind {
  case .condFailInst, .unconditionalCheckedCastInst, .unconditionalCheckedCastAddrInst: return true
  case .builtinInst: return i.BuiltinInst_getID() == .WillThrow
  default: return false
  }
}

func nsilMayHaveSideEffects(_ i: BridgedInstruction) -> Bool {
  if nsilMayTrap(i) { return true }
  switch nsilMemoryBehavior(i) {
  case .None, .MayRead: return false
  case .MayWrite, .MayReadWrite, .MayHaveSideEffects: return true
  }
}

func nsilMayRelease(_ i: BridgedInstruction) -> Bool {
  switch i.kind {
  case .unconditionalCheckedCastInst, .unconditionalCheckedCastAddrInst, .checkedCastBranchInst, .checkedCastAddrBranchInst:
    if !nsilCastKeepsIdentity(i) { return true }
  default: break
  }
  if i.kind == .uncheckedOwnershipConversionInst { return i.kind.mayRelease }
  if !i.kind.mayRelease { return false }
  switch i.kind {
  case .endLifetimeInst, .markUnresolvedMoveAddrInst, .getAsyncContinuationInst, .getAsyncContinuationAddrInst, .awaitAsyncContinuationInst: return false
  case .checkedCastAddrBranchInst: return i.CheckedCastAddrBranch_getConsumptionKind() == .TakeAlways
  case .copyAddrInst, .explicitCopyAddrInst: return !i.CopyAddrInst_isInitializationOfDest()
  case .tupleAddrConstructorInst: return !i.TupleAddrConstructorInst_isInitializationOfDest()
  case .storeInst: return i.StoreInst_getStoreOwnership() == 2
  case .builtinInst:
    if !nsilMayHaveSideEffects(i) { return false }
    let id = i.BuiltinInst_getID()
    if id == .CopyArray || id == .WillThrow { return false }
    if id == .None {
      let n = i.BuiltinInst_getName(), memset = BridgedStringRef("int_memset")
      if i.BuiltinInst_getIntrinsicID() != .unknown { return false }
      if n.count >= memset.count && BridgedStringRef(data: n.data, count: memset.count).isSame(memset) { return false }
    }
    return true
  default: return true
  }
}

func nsilMaySuspend(_ i: BridgedInstruction) -> Bool {
  switch i.kind {
  case .awaitAsyncContinuationInst, .hopToExecutorInst: return true
  case .applyInst, .tryApplyInst, .beginApplyInst: return i.operand(0).getType().ast.node.function?.isAsync ?? false
  case .builtinInst: return i.BuiltinInst_getID() == .FinishAsyncLet
  default: return false
  }
}

// MARK: - Identity

/// SILInstruction::isIdenticalTo: the same kind, operands and result types, and no
/// difference in what else the instruction says. Kinds that upstream doesn't know how to
/// compare are never identical. `ignoringOperands`: whoever asks compares the operands.
public func nsilIsIdentical(_ a: BridgedInstruction, _ b: BridgedInstruction, ignoringOperands: Bool = false) -> Bool {
  let m = a.node, n = b.node
  if a.kind != b.kind || m.numOperands != n.numOperands { return false }
  let t = a.resultTypes, u = b.resultTypes
  if t.count != u.count { return false }
  for i in 0 ..< t.count where t[i] != u[i] { return false }
  if !ignoringOperands {
    for i in 0 ..< Int(m.numOperands) where m.nsilOperands![i].value != n.nsilOperands![i].value { return false }
  }

  /// All kind-specific flags agree.
  var sameFlags: Bool { m.flags.bits >> 8 == n.flags.bits >> 8 }
  func sameTypes(_ x: [BridgedASTType], _ y: [BridgedASTType]) -> Bool {
    if x.count != y.count { return false }
    for i in 0 ..< x.count where x[i].type != y[i].type { return false }
    return true
  }
  func sameConformances() -> Bool {
    let x = m.detail?.conformances ?? [], y = n.detail?.conformances ?? []
    if x.count != y.count { return false }
    for i in 0 ..< x.count where x[i].opaqueValue != y[i].opaqueValue { return false }
    return true
  }
  let d = m.detail, e = n.detail
  switch a.kind {
  case .destroyAddrInst, .releaseValueInst, .releaseValueAddrInst, .retainValueInst, .retainValueAddrInst,
       .deallocStackInst, .deallocStackRefInst, .allocStackInst, .deallocBoxInst, .allocBoxInst, .deallocRefInst,
       .deallocPartialRefInst, .destructureStructInst, .destructureTupleInst, .destroyValueInst, .allocRefDynamicInst,
       .projectExistentialBoxInst, .strongReleaseInst, .strongRetainInst, .loadBorrowInst, .endBorrowInst,
       .beginBorrowInst, .storeBorrowInst, .structInst, .tupleInst, .metatypeInst, .valueMetatypeInst,
       .existentialMetatypeInst, .indexRawPointerInst, .condFailInst, .uncheckedRefCastInst, .uncheckedAddrCastInst,
       .uncheckedTrivialBitCastInst, .uncheckedBitwiseCastInst, .upcastInst, .refToRawPointerInst, .refToUnownedInst,
       .unownedToRefInst, .strongCopyUnownedValueInst, .strongRetainUnownedInst, .refToUnmanagedInst,
       .unmanagedToRefInst, .strongCopyUnmanagedValueInst, .thinToThickFunctionInst, .thickToObjCMetatypeInst,
       .objCToThickMetatypeInst, .convertFunctionInst, .convertEscapeToNoEscapeInst, .objCMetatypeToObjectInst,
       .objCExistentialMetatypeToObjectInst, .projectBlockStorageInst, .bridgeObjectToRefInst,
       .valueToBridgeObjectInst, .bridgeObjectToWordInst, .refToBridgeObjectInst, .classifyBridgeObjectInst,
       .markDependenceInst, .markDependenceAddrInst, .openExistentialRefInst, .openCOMExistentialInst, .typeValueInst:
    return true
  case .projectBoxInst: return m.small == n.small   // upstream says true: a bug for boxes with two fields
  case .beginCOWMutationInst, .endCOWMutationInst, .beginAccessInst, .endAccessInst, .beginUnpairedAccessInst,
       .endUnpairedAccessInst, .loadInst, .storeInst, .indexAddrInst, .addressToPointerInst, .rawPointerToRefInst:
    return sameFlags
  case .pointerToAddressInst: return m.flags[NsilBit.strict] == n.flags[NsilBit.strict]
  case .injectEnumAddrInst, .structExtractInst, .structElementAddrInst, .refElementAddrInst, .tupleExtractInst,
       .tupleElementAddrInst, .enumInst, .uncheckedEnumDataInst:
    return m.small == n.small
  case .allocRefInst, .bindMemoryInst:
    let x = d?.loweredTypes ?? [], y = e?.loweredTypes ?? []
    return x == y
  case .refTailAddrInst, .tailAddrInst: return true  // the tail type is the result type
  case .functionRefInst, .dynamicFunctionRefInst, .previousDynamicFunctionRefInst, .allocGlobalInst, .globalAddrInst,
       .objCProtocolInst:
    return m.nsilPayload == n.nsilPayload
  case .integerLiteralInst, .floatLiteralInst: return m.nsilPayload == n.nsilPayload && d?.words ?? [] == e?.words ?? []
  case .stringLiteralInst: return sameFlags && m.payloadText.isSame(n.payloadText)
  case .applyInst: return m.nsilPayload == n.nsilPayload
  case .builtinInst:
    return m.payloadText.isSame(n.payloadText) && a.BuiltinInst_getSubstitutionMap().isEqualTo(b.BuiltinInst_getSubstitutionMap())
  case .selectEnumInst, .selectEnumAddrInst: return sameFlags && d?.indices ?? [] == e?.indices ?? []
  case .classMethodInst, .superMethodInst, .objCMethodInst, .comMethodInst, .objCSuperMethodInst:
    return d!.member!.isEqualTo(e!.member!)
  case .witnessMethodInst:
    return d!.member!.isEqualTo(e!.member!) && sameTypes(d!.types, e!.types) && sameConformances()
  case .initExistentialMetatypeInst: return sameConformances()
  case .scalarPackIndexInst: return m.small == n.small && sameTypes(d!.types, e!.types)
  case .dynamicPackIndexInst: return sameTypes(d!.types, e!.types)
  case .tuplePackElementAddrInst: return true        // the element type is the result type
  default: return false
  }
}

// MARK: - Pointer escapes

extension BridgedValue {
  /// Some use lets a pointer into the value escape (findPointerEscape in
  /// lib/SIL/Utils/OwnershipUtils.cpp).
  public func findPointerEscape() -> Bool {
    let o = getOwnership()
    if o != .Owned && o != .Guaranteed { return false }
    var work: [SwiftObject] = [], seen: Set<SwiftObject> = []
    func push(_ p: SwiftObject) { if seen.insert(p).inserted { work.append(p) } }
    func pushResults(_ i: BridgedInstruction) {
      if i.kind.category == .single && BridgedValue(obj: i.obj).getOwnership() != .None { push(i.obj) }
      for r in i.node.extra?.results ?? [] where BridgedValue(obj: r).getOwnership() != .None { push(r) }
      if i.kind.category == .term {
        for b in i.successorTargets {
          for a in nsilBlock(b).nsilArguments where BridgedValue(obj: a).getOwnership() != .None { push(a) }
        }
      }
    }
    push(obj)
    // The values that come into a phi, transitively.
    var phis = [obj]
    while let p = phis.popLast() {
      var v = p
      if v.getAs(NsilValueNode.self).nodeKind == .singleValueInstruction, nsilInst(v).nsilKind == .borrowedFromInst {
        v = nsilInst(v).nsilOperands![0].value!
      }
      let n = v.getAs(NsilValueNode.self)
      guard n.nodeKind == .argument, let b = v.getAs(NsilOwnedValueNode.self).owner,
            let index = nsilBlock(b).nsilArguments.firstIndex(of: v) else { continue }
      var s = nsilBlock(b).firstPred
      while let q = s {
        let t = nsilInst(q.pointee.terminator)
        if t.nsilKind == .branchInst, index < Int(t.numOperands), let x = t.nsilOperands![index].value, !seen.contains(x) {
          push(x)
          phis.append(x)
        }
        s = q.pointee.next
      }
    }
    while let p = work.popLast() {
      var u = p.getAs(NsilValueNode.self).firstUse
      while let q = u {
        let use = BridgedOperand(op: q), user = use.getUser()
        u = q.pointee.nextUse
        switch nsilOperandOwnership(use) {
        case .PointerEscape, .ForwardingUnowned: return true
        case .ForwardingConsume, .Reborrow:
          if user.kind == .branchInst { push(nsilBlock(user.successorTargets[0]).nsilArguments[use.index]) }
        case .Borrow, .GuaranteedForwarding: pushResults(user)
        case .InteriorPointer, .AnyInteriorPointer:
          if user.kind.category == .single && nsilAddressEscapes(user.obj) { return true }
        default: break
        }
      }
    }
    return false
  }
}

/// A pointer derived from the address leaves the uses that can be seen.
private func nsilAddressEscapes(_ address: SwiftObject) -> Bool {
  var work = [address], seen: Set<SwiftObject> = [address]
  while let p = work.popLast() {
    if !p.getAs(NsilValueNode.self).nsilValueType.isAddress() { continue }
    var u = p.getAs(NsilValueNode.self).firstUse
    while let q = u {
      let use = BridgedOperand(op: q), user = use.getUser()
      u = q.pointee.nextUse
      switch user.kind {
      case .addressToPointerInst: return true
      case .partialApplyInst: if !user.node.flags[NsilBit.onStack] { return true }
      case .markDependenceInst, .markDependenceAddrInst: if use.index == 1 { return true }
      case .branchInst, .condBranchInst, .yieldInst, .returnInst: break
      default: break
      }
      if user.kind.category == .single && seen.insert(user.obj).inserted { work.append(user.obj) }
    }
  }
  return false
}
