// Quick answers from the nodes of lib/nativesil to what passes ask about most instructions,
// most often in vain (the edits tagged `fast` in vendor/swift-compiler-sources/PATCHES.md).

extension NsilInstNode {
  /// Something uses a result.
  func isUsed(ignoringDebugUses: Bool) -> Bool {
    func isUsed(_ v: NsilValueNode) -> Bool {
      if !ignoringDebugUses { return v.firstUse != nil }
      var u = v.firstUse
      while let o = u {
        if nsilInst(o.pointee.user).nsilKind != .debugValueInst { return true }
        u = o.pointee.nextUse
      }
      return false
    }
    if nodeKind == .singleValueInstruction { return isUsed(self) }
    if nsilKind.category != .multiple { return false }
    for r in extra?.results ?? [] where isUsed(r.getAs(NsilValueNode.self)) { return true }
    return false
  }
}

extension NsilInstKind {
  /// `AliasAnalysis.computeMemoryEffect` says `noEffects` for it, whatever the address.
  var hasNoEffectOnMemory: Bool {
    switch self {
    case .functionRefInst, .integerLiteralInst, .floatLiteralInst, .stringLiteralInst, .metatypeInst,
         .structInst, .structExtractInst, .tupleInst, .tupleExtractInst, .enumInst, .uncheckedEnumDataInst, .selectEnumInst,
         .structElementAddrInst, .tupleElementAddrInst, .refElementAddrInst, .refTailAddrInst, .indexAddrInst, .indexRawPointerInst,
         .addressToPointerInst, .pointerToAddressInst, .rawPointerToRefInst, .refToRawPointerInst,
         .upcastInst, .uncheckedRefCastInst, .uncheckedAddrCastInst, .uncheckedTrivialBitCastInst, .uncheckedBitwiseCastInst,
         .convertFunctionInst, .thinToThickFunctionInst, .classMethodInst, .witnessMethodInst, .projectBoxInst,
         .destructureStructInst, .destructureTupleInst, .branchInst, .condBranchInst, .switchEnumInst,
         .condFailInst, .strongRetainInst, .unownedRetainInst, .retainValueInst, .copyValueInst, .beginBorrowInst, .beginCOWMutationInst:
      return true
    default: return false
    }
  }
}

/// For `getHash` in CommonSubexpressionElimination.swift.
enum SoptQuickHash { case ineligible, hash(Int), unknown }

extension Instruction {
  /// The hash without a Hasher, for the usual kinds. Equal for instructions that
  /// `nsilIsIdentical` says are the same.
  var quickHash: SoptQuickHash {
    let n = nsilInst(SwiftObject(self))
    var h: UInt
    switch n.nsilKind {
    case .loadInst, .storeInst, .copyAddrInst, .destroyAddrInst, .debugValueInst, .allocStackInst, .deallocStackInst,
         .allocRefInst, .allocBoxInst, .strongRetainInst, .strongReleaseInst, .retainValueInst, .releaseValueInst,
         .copyValueInst, .destroyValueInst, .beginBorrowInst, .endBorrowInst, .beginAccessInst, .endAccessInst,
         .branchInst, .condBranchInst, .switchEnumInst, .tryApplyInst, .returnInst, .unreachableInst:
      return .ineligible
    case .upcastInst, .uncheckedRefCastInst, .uncheckedAddrCastInst, .uncheckedTrivialBitCastInst, .uncheckedBitwiseCastInst,
         .refToRawPointerInst, .rawPointerToRefInst, .addressToPointerInst, .refTailAddrInst, .projectBoxInst, .metatypeInst,
         .structInst, .tupleInst, .condFailInst, .indexAddrInst, .indexRawPointerInst, .pointerToAddressInst: h = 0
    case .structExtractInst, .structElementAddrInst, .tupleExtractInst, .tupleElementAddrInst, .refElementAddrInst, .enumInst,
         .uncheckedEnumDataInst: h = UInt(truncatingIfNeeded: n.small)
    case .integerLiteralInst, .functionRefInst, .globalAddrInst: h = UInt(bitPattern: n.nsilPayload)
    default: return .unknown
    }
    if n.nodeKind == .singleValueInstruction && BridgedValue(obj: SwiftObject(self)).getOwnership() == .Owned { return .ineligible }
    func add(_ x: UInt) { h = (h ^ x) &* 0x9E37_79B9_7F4A_7C15; h ^= h >> 29 }
    add(UInt(n.nsilKind.rawValue))
    add(UInt(bitPattern: n.nsilValueType.opaqueValue))
    for k in 0 ..< Int(n.numOperands) { add(UInt(bitPattern: n.nsilOperands![k].value)) }
    return .hash(Int(bitPattern: h))
  }
}
