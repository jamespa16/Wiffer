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
