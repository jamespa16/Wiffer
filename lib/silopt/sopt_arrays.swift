// Calls of functions with @_semantics("array...") (lib/SILOptimizer/Analysis/ArraySemantic.cpp).

/// include/swift/SILOptimizer/Analysis/ArrayCallKind.h; the importer drops the `k`.
public enum ArrayCallKind: Int {
  case none = 0, arrayPropsIsNativeTypeChecked, checkSubscript, checkIndex, getCount, getCapacity
  case getElement, getElementAddress, makeMutable, endMutation, mutateUnknown, reserveCapacityForAppend
  case withUnsafeMutableBufferPointer, appendContentsOf, appendElement, arrayInit, arrayInitEmpty
  case arrayUninitialized, arrayUninitializedIntrinsic, arrayFinalizeIntrinsic
}

func soptArrayKind(_ f: Function) -> ArrayCallKind {
  for a in f.bridged.node.nsilSemanticsAttrs {
    let kind: ArrayCallKind
    switch String(a) {
    case "array.props.isNativeTypeChecked": kind = .arrayPropsIsNativeTypeChecked
    case "array.init": kind = .arrayInit
    case "array.init.empty": kind = .arrayInitEmpty
    case "array.uninitialized": kind = .arrayUninitialized
    case "array.uninitialized_intrinsic": kind = .arrayUninitializedIntrinsic
    case "array.finalize_intrinsic": kind = .arrayFinalizeIntrinsic
    case "array.check_subscript": kind = .checkSubscript
    case "array.check_index": kind = .checkIndex
    case "array.get_count": kind = .getCount
    case "array.get_capacity": kind = .getCapacity
    case "array.get_element": kind = .getElement
    case "array.make_mutable": kind = .makeMutable
    case "array.end_mutation": kind = .endMutation
    case "array.get_element_address": kind = .getElementAddress
    case "array.mutate_unknown": kind = .mutateUnknown
    case "array.reserve_capacity_for_append": kind = .reserveCapacityForAppend
    case "array.withUnsafeMutableBufferPointer": kind = .withUnsafeMutableBufferPointer
    case "array.append_contentsOf": kind = .appendContentsOf
    case "array.append_element": kind = .appendElement
    default: continue
    }
    return kind
  }
  return .none
}

struct SoptArrayCall {
  let apply: ApplyInst
  let kind: ArrayCallKind

  init?(_ i: Instruction) {
    guard let a = i as? ApplyInst, let f = a.referencedFunction else { return nil }
    let k = soptArrayKind(f)
    if k == .none { return nil }
    apply = a
    kind = k
    if k.rawValue < ArrayCallKind.arrayInit.rawValue && !(f.bridged.node.nsilType.node.function!.hasSelf) { return nil }
    if !hasValidSignature(f) { return nil }
  }
  var selfConvention: BridgedArgumentConvention { apply.referencedFunction!.bridged.node.nsilType.node.function!.parameters.last!.convention }
  var selfOperand: Operand { apply.argumentOperands[apply.argumentOperands.count - 1] }

  /// The call of a check, whose result nothing needs but another call of the same kind.
  func remove(_ c: FunctionPassContext) {
    let b = Builder(before: apply, c)
    if selfConvention == .Direct_Owned {
      if apply.parentFunction.hasOwnership { b.createDestroyValue(operand: selfOperand.value) } else { b.createReleaseValue(operand: selfOperand.value) }
    }
    if !apply.uses.isEmpty { apply.uses.replaceAll(with: apply.type.isVoid ? b.createTuple(type: apply.type, elements: []) : b.createStruct(type: apply.type, elements: []), c) }
    c.erase(instruction: apply)
  }

  private func hasValidSignature(_ f: Function) -> Bool {
    let n = apply.arguments.count
    func isDirect() -> Bool { selfConvention == .Direct_Guaranteed || selfConvention == .Direct_Owned }
    func isTrivial(_ i: Int) -> Bool { apply.arguments[i].type.isTrivial(in: apply.parentFunction) }
    switch kind {
    case .arrayPropsIsNativeTypeChecked: return n == 1 && isDirect()
    case .checkIndex: return n == 2 && isTrivial(0) && isDirect()
    case .checkSubscript: return (n == 2 || n == 3) && isTrivial(0) && (n == 2 || isTrivial(1)) && isDirect()
    case .makeMutable: return selfConvention == .Indirect_Inout
    case .withUnsafeMutableBufferPointer: return n == 3 && selfConvention == .Indirect_Inout
    default: return true
    }
  }
}

extension BridgedPassContext {
  public static func getArraySemanticsCallKind(_ inst: BridgedInstruction) -> ArrayCallKind {
    SoptArrayCall(inst.instruction)?.kind ?? .none
  }

  /// The struct_element_addrs from an address up to one that is available at `to`.
  private func projections(_ address: Value, _ to: Instruction) -> [StructElementAddrInst]? {
    let dom = manager.dominators(function)
    var r: [StructElementAddrInst] = [], v = address
    while !dom.dominates(v.parentBlock.bridged, to.parentBlock.bridged) {
      guard let s = v as? StructElementAddrInst else { return nil }
      r.append(s)
      v = s.struct
    }
    return r
  }
  /// The address from which `self` is loaded.
  private func loadedFrom(_ v: Value) -> Value? {
    switch v {
    case let l as LoadBorrowInst: return l.address
    case let l as LoadInst: return l.address
    case let c as CopyValueInst: return (c.fromValue as? LoadInst)?.address
    default: return nil
    }
  }
  private func isAvailable(_ v: Value, _ at: Instruction) -> Bool {
    manager.dominators(function).dominates(v.parentBlock.bridged, at.parentBlock.bridged)
  }

  /// `toInst`: a terminator, so what dominates its block is available there.
  public func canHoistArraySemanticsCall(_ inst: BridgedInstruction, _ toInst: BridgedInstruction) -> Bool {
    guard let c = SoptArrayCall(inst.instruction) else { return false }
    let to = toInst.instruction
    switch c.kind {
    case .checkIndex, .arrayPropsIsNativeTypeChecked, .getElementAddress, .getCount, .getCapacity, .makeMutable, .endMutation: break
    case .checkSubscript:
      if c.apply.arguments.count == 3 {
        let native = c.apply.arguments[1]
        if let i = native.definingInstruction, let p = SoptArrayCall(i), p.kind == .arrayPropsIsNativeTypeChecked {
          if !canHoistArraySemanticsCall(i.bridged, toInst) { return false }
        } else {
          guard let s = native as? StructInst, s.operands.count > 0, s.operands[0].value is IntegerLiteralInst else { return false }
        }
      }
    default: return false
    }
    let k = c.selfConvention
    guard k == .Indirect_Inout || k == .Direct_Owned || k == .Direct_Guaranteed else { return false }
    let v = c.selfOperand.value
    if isAvailable(v, to) { return true }
    if !(v is LoadBorrowInst), c.apply.parentFunction.hasOwnership, k == .Direct_Guaranteed { return false }
    guard let address = loadedFrom(v) else { return false }
    return projections(address, to) != nil
  }

  public func hoistArraySemanticsCall(_ inst: BridgedInstruction, _ beforeInst: BridgedInstruction) {
    let to = beforeInst.instruction, c = SoptArrayCall(inst.instruction)!
    let context = FunctionPassContext(_bridged: self.context.bridged)
    let apply = c.apply, ownership = apply.parentFunction.hasOwnership
    let old = c.selfOperand.value

    /// placeFuncRef: up to the call, or to the start of the block that dominates both.
    func moveReference(_ a: ApplyInst) {
      guard let r = a.callee as? FunctionRefInst else { return }
      let dom = manager.dominators(function)
      var b = to.parentBlock
      while !dom.dominates(b.bridged, r.parentBlock.bridged) { b = BridgedBasicBlock(dom.parent(of: b.bridged)!).block }
      if b == r.parentBlock && b != to.parentBlock { return }
      r.move(before: b == to.parentBlock && b != r.parentBlock ? a : b.instructions.first!, context)
    }
    /// `self` in front of the new place.
    func hoistedSelf() -> Value {
      let v = c.selfOperand.value
      if c.selfConvention == .Indirect_Inout { return v }
      if isAvailable(v, to) { return v }
      let address = loadedFrom(v)!
      var at = to
      for s in projections(address, to)! { s.move(before: at, context); at = s }
      let b = Builder(before: to, location: v.definingInstruction!.location, context)
      if v is LoadBorrowInst { return b.createLoadBorrow(fromAddress: address) }
      return b.createLoad(fromAddress: address, ownership: ownership ? .copy : .unqualified)
    }

    let new = hoistedSelf()
    if c.selfConvention == .Direct_Owned {
      // The call consumes its own copy now; the old one is destroyed where the call was.
      let b = Builder(before: apply, context)
      if ownership { b.createDestroyValue(operand: old) } else { b.createReleaseValue(operand: old) }
      if !ownership { Builder(before: to, location: apply.location, context).createRetainValue(operand: new) }
    }
    if c.kind == .checkSubscript, c.apply.arguments.count == 3 {
      let native = c.apply.arguments[1]
      if let i = native.definingInstruction as? ApplyInst {
        if !isAvailable(i, to) {
          // Another copy of the call that says whether the array is native.
          i.copy(before: to, context)
          let copy = to.previous as! ApplyInst
          copy.argumentOperands[copy.argumentOperands.count - 1].set(to: new, context)
          moveReference(copy)
          apply.argumentOperands[1].set(to: copy, context)
        }
      } else if let s = native as? StructInst, !isAvailable(s, to) {
        s.operands[0].value.definingInstruction!.move(before: to, context)
        s.move(before: to, context)
      }
    }
    // The first arguments: an index that LICM has hoisted already, or available.
    apply.move(before: to, context)
    c.selfOperand.set(to: new, context)
    moveReference(apply)
    if let l = new as? LoadBorrowInst, !l.uses.contains(where: { $0.endsLifetime }) {
      Builder(before: apply.next!, location: l.location, context).createEndBorrow(of: l)
    }
  }
}
