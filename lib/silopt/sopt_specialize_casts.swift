// checked_cast_addr_br whose types are known now, done as checked_cast_br: a value is loaded,
// cast and stored (visitCheckedCastAddrBranchInst in TypeSubstCloner.h and
// emitIndirectConditionalCastWithScalar in DynamicCasts.cpp).

func soptUseScalarCast(_ t: TermInst, _ c: FunctionPassContext) {
  guard let cast = t as? CheckedCastAddrBranchInst else { return }
  let f = cast.parentFunction, m = c.nsilModule, old = cast.bridged.node.detail!
  let kind = cast.consumptionKind
  let types = nsilClassifyCast(old.types[0], old.types[1], objCInterop: m.usesObjCInterop)
  if m.hasLoweredAddresses && !types.isScalar { return }
  if kind == .CopyOnSuccess && f.hasOwnership && !types.preservesOwnership { return }
  let source = cast.source, destination = cast.destination
  let target = destination?.type.objectType ?? old.loweredTypes[0].getObjectType().type
  let block = cast.parentBlock, success = cast.successBlock, failure = cast.failureBlock
  // Upstream makes them in this order.
  let onFailure = c.createBlock(after: block), onSuccess = c.createBlock(after: block)
  func end(_ b: BasicBlock) -> Builder { Builder(atEndOf: b, location: cast.location, c) }

  let testsCopy = kind == .TestOnly && f.hasOwnership && !types.preservesOwnership
  let value: Value
  var isBorrowed = false
  let before = Builder(before: cast, c)
  if testsCopy {
    value = before.createLoad(fromAddress: source, ownership: source.type.objectType.isTrivial(in: f) ? .trivial : .copy)
  } else if kind == .CopyOnSuccess || kind == .TestOnly {
    (value, isBorrowed) = before.soptLoadBorrow(source, f)
  } else { value = before.soptLoadTake(source, f) }

  var s = NsilInstSpec(.checkedCastBranchInst)
  s.location = cast.location.bridged
  s.operands = [value]
  s.formalTypes = old.types
  s.loweredTypes = [target.bridged]
  s.successors = [onSuccess, onFailure]
  // deriveForwardingOwnership: also without ownership.
  s.forwardingOwnership = value.ownership != .none || target.isTrivial(in: f) ? value.ownership : .owned
  var flags = NsilNodeFlags()
  flags[NsilBit.castOptions] = cast.bridged.node.flags[NsilBit.castOptions]
  s.flags = flags.bits
  c.erase(instruction: cast)
  let new = m.append(s, to: block)! as! CheckedCastBranchInst
  c.notifyInstructionsChanged()
  c.notifyBranchesChanged()

  func destroy(_ v: Value, _ b: Builder) {
    if !f.hasOwnership { soptEmitRelease(v, b) } else if !v.type.isTrivial(in: f) { b.createDestroyValue(operand: v) }
  }
  let ownership: Ownership = !f.hasOwnership || target.isTrivial(in: f) ? .none : new.forwardingOwnership
  var result: Value = onSuccess.addArgument(type: target, ownership: ownership, c)
  if kind == .TestOnly {
    if testsCopy { destroy(result, end(onSuccess)) }
  } else if kind == .CopyOnSuccess {
    if !f.hasOwnership { soptEmitRetain(result, end(onSuccess)) }
    else if ownership != .none { result = end(onSuccess).createCopyValue(operand: result) }
  }
  if isBorrowed { end(onSuccess).createEndBorrow(of: value) }
  if let destination { end(onSuccess).soptStoreInit(result, to: destination, f) }
  end(onSuccess).createBranch(to: success)

  let failed = f.hasOwnership ? onFailure.addArgument(type: value.type, ownership: value.ownership, c) : value
  switch kind {
  case .TakeAlways: destroy(failed, end(onFailure))
  case .TakeOnSuccess: end(onFailure).soptStoreInit(failed, to: source, f)
  default:
    if testsCopy { destroy(failed, end(onFailure)) }
    if isBorrowed { end(onFailure).createEndBorrow(of: value) }
  }
  end(onFailure).createBranch(to: failure)
}
