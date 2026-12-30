// "array-count-propagation" (lib/SILOptimizer/Transforms/ArrayCountPropagation.cpp): an array
// that the function has just made has a known count, if nothing it is used for can change it.

let soptArrayCountPropagation = FunctionPass(name: "array-count-propagation") { (f: Function, c: FunctionPassContext) in
  var dead: [SoptArrayCall] = []
  for i in f.instructions {
    guard let made = SoptArrayCall(i), let count = made.initialCount, let array = made.madeArray else { continue }
    var calls: [SoptArrayCall] = []
    if !soptCollectCounts(array, isBeingFilled: made.kind == .arrayUninitialized, &calls) { continue }
    for call in calls where call.apply.type == count.type {
      call.apply.uses.ignoreDebugUses.replaceAll(with: count, c)
      dead.append(call)
    }
  }
  for call in dead where !call.apply.isDeleted {
    c.erase(instructions: call.apply.uses.users(ofType: DebugValueInst.self))
    call.remove(c)
  }
}

private extension SoptArrayCall {
  /// getInitializationCount
  var initialCount: Value? {
    let a = apply.arguments
    switch kind {
    // `_allocateUninitialized(count)`, `_adoptStorage(storage, count)`.
    case .arrayUninitialized: return a.count > 1 && !a[0].type.isStruct ? a[1] : a.first
    // The value, the count, the metatype.
    case .arrayInit: return a.count == 3 ? a[1] : nil
    default: return nil
    }
  }
  /// getArrayValue
  var madeArray: Value? {
    if kind == .arrayInit { return apply }
    if apply.parentFunction.hasOwnership { return (apply.uses.singleUse?.instruction as? DestructureTupleInst)?.results[0] }
    for u in apply.uses {
      guard let e = u.instruction as? TupleExtractInst else { return nil }
      if e.fieldIndex == 0 { return e }
    }
    return nil
  }
}

/// The calls that ask for the count. False: something could change the array, or keeps it.
/// `isBeingFilled`: before the end of a literal, when its elements are written.
private func soptCollectCounts(_ array: Value, isBeingFilled: Bool, _ calls: inout [SoptArrayCall]) -> Bool {
  var next = [(array, isBeingFilled)]
  while let (v, isBeingFilled) = next.popLast() {
    for u in v.uses {
      switch u.instruction {
      case is RefCountingInst, is DestroyValueInst, is DebugValueInst: break
      case is BeginBorrowInst: if !isBeingFilled { return false }
      case let m as MarkDependenceInst: if m.base != v { return false }
      case let m as MarkDependenceAddrInst: if m.base != v { return false }
      case let e as StructExtractInst: next.append((e, isBeingFilled))
      case let a as ApplyInst:
        guard let call = SoptArrayCall(a) else { return false }
        switch call.kind {
        case .getCount: calls.append(call)
        case .arrayFinalizeIntrinsic: next.append((a, false))
        case .arrayPropsIsNativeTypeChecked, .checkSubscript, .checkIndex, .getCapacity, .getElement, .endMutation: break
        default: return false
        }
      default: return false
      }
    }
  }
  return true
}
