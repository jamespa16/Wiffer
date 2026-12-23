// Completing the lifetime of a value (lib/SIL/Utils/OSSACompleteLifetime.cpp) and the names
// of values for diagnostics (VariableNameUtils.cpp).

extension BridgedPassContext {
  /// Ends an owned value or a borrow on the ways into dead ends, where nothing ends it.
  /// True if something was inserted. Upstream's "availability boundary": as late as
  /// possible.
  public func completeLifetime(_ value: BridgedValue) -> Bool {
    let v = value.value, c = FunctionPassContext(_bridged: context.bridged)
    if !v.parentFunction.hasOwnership || v.ownership == .none || v.ownership == .unowned { return false }
    if v.ownership == .guaranteed && BeginBorrowValue(v) == nil { return false }
    let before = v.uses.count(where: { _ in true })
    SwiftLifetimes.complete(v, c)
    return v.uses.count(where: { _ in true }) != before
  }
}

private enum SwiftLifetimes {
  static func complete(_ v: Value, _ c: FunctionPassContext) { completeOne(v, c) }
}
/// The vendored function has the name of the method above.
private func completeOne(_ v: Value, _ c: FunctionPassContext) { completeLifetime(of: v, c) }

public struct BridgedInferredVariableName { let name: BridgedStringRef; let root: OptionalBridgedValue }

/// The name of the variable that the value comes from: projections add their fields, and
/// loads, copies and accesses are looked through. No name if a step has none.
func VariableNameInferrer_inferNameAndRoot(_ value: BridgedValue) -> BridgedInferredVariableName {
  let none = BridgedInferredVariableName(name: BridgedStringRef(), root: OptionalBridgedValue(obj: nil))
  var parts: [String] = [], v = value.value, steps = 0
  func found(_ name: String) -> BridgedInferredVariableName {
    var s = name
    for p in parts.reversed() { s += "." + p }
    guard let m = value.function?.getAs(NsilFunctionNode.self).module else { return none }
    return BridgedInferredVariableName(name: m.ast.string(s), root: OptionalBridgedValue(obj: v.bridged.obj))
  }
  func field(_ t: Type, _ i: Int) -> String? {
    guard let d = t.nominal as? StructDecl ?? t.nominal as? ClassDecl else { return nil }
    let fields = d.nsilResolve().fields
    return i < fields.count ? fields[i].userFacingName.string : nil
  }
  while steps < 4096 {
    steps += 1
    if let i = (v as? SingleValueInstruction)?.nsilAsDebugVariableInstruction, let d = i.debugVariable, !d.name.isEmpty { return found(String(d.name)) }
    for u in v.uses { if let d = u.instruction as? DebugValueInst, let n = d.debugVariable, !n.name.isEmpty { return found(String(n.name)) } }
    if let a = v as? FunctionArgument, let d = a.decl { return found(d.userFacingName.string) }
    switch v {
    case let s as StructExtractInst:
      guard let n = field(s.struct.type, s.fieldIndex) else { return none }
      parts.append(n)
      v = s.struct
    case let s as StructElementAddrInst:
      guard let n = field(s.struct.type, s.fieldIndex) else { return none }
      parts.append(n)
      v = s.struct
    case let r as RefElementAddrInst:
      guard let n = field(r.instance.type, r.fieldIndex) else { return none }
      parts.append(n)
      v = r.instance
    case let t as TupleExtractInst: parts.append(String(t.fieldIndex)); v = t.tuple
    case let t as TupleElementAddrInst: parts.append(String(t.fieldIndex)); v = t.tuple
    // What an unsafe addressor returns: `x.unsafeAddress`.
    case let p as PointerToAddressInst where (p.pointer as? StructExtractInst)?.struct is ApplyInst:
      guard let a = (p.pointer as! StructExtractInst).struct as? ApplyInst, let f = a.referencedFunction, f.convention.hasSelfParameter, let s = a.arguments.last,
            f.name.count > 0, f.name[0] != 0x24 else { return none }
      parts.append(f.name.string)
      v = s
    // A borrow accessor: `x.borrowed`.
    case let a as ApplyInst where a.type.isAddress:
      guard let f = a.referencedFunction, f.convention.hasSelfParameter, let s = a.arguments.last,
            f.name.count > 0, f.name[0] != 0x24 else { return none }
      parts.append(f.name.string)
      v = s
    case let g as GlobalAddrInst: return found(g.global.name.string)
    case let i as SingleValueInstruction:
      switch i {
      case is BeginBorrowInst, is LoadInst, is LoadBorrowInst, is BeginAccessInst, is MarkUnresolvedNonCopyableValueInst,
           is ProjectBoxInst, is CopyValueInst, is MoveValueInst, is ConvertFunctionInst, is MarkUninitializedInst,
           is CopyableToMoveOnlyWrapperAddrInst, is MarkDependenceInst, is MoveOnlyWrapperToCopyableAddrInst, is MoveOnlyWrapperToCopyableValueInst,
           is ConvertEscapeToNoEscapeInst:
        v = i.operands[0].value
      default: return none
      }
    default: return none
    }
  }
  return none
}
