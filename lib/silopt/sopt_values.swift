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
/// loads, copies, accesses and calls of methods are looked through. No name if a step has none.
func VariableNameInferrer_inferNameAndRoot(_ value: BridgedValue) -> BridgedInferredVariableName {
  let n = soptVariableName(of: value.value, throughCalls: true)
  guard let n, let m = value.function?.getAs(NsilFunctionNode.self).module else {
    return BridgedInferredVariableName(name: BridgedStringRef(), root: OptionalBridgedValue(obj: nil))
  }
  return BridgedInferredVariableName(name: m.ast.string(n.name), root: OptionalBridgedValue(obj: n.root.bridged.obj))
}

extension Decl {
  /// `x` for an accessor of x.
  fileprivate var soptUserFacingName: String? {
    var n = (self as? ValueDecl)?.userFacingName.string ?? ""
    if let i = n.utf8.firstIndex(of: 0x21) { n = String(n[..<i]) }    // `x!getter`
    return n.isEmpty ? nil : n
  }
}

extension Function {
  /// What the source calls it: `f`, or `x` for an accessor of x.
  var soptUserFacingName: String? {
    if let d = bridged.node.nsilDeclRef?.decl, let n = d.soptUserFacingName { return n }
    let symbol = name.string
    if !symbol.hasPrefix("$") { return symbol }
    return soptBaseName(demangled: bridged.node.nsilDemangledName)
  }
}

extension GlobalVariable {
  /// The variable's name, if there is a variable.
  var soptUserFacingName: String? {
    if let d = varDecl { return d.userFacingName.string }
    return name.string.hasPrefix("$") ? soptBaseName(demangled: bridged.node.nsilDemangledName) : nil
  }
}

/// From a demangled symbol: `static Outer<>.f<A>(_:)`, `(extension in main):Outer.x.read`.
private func soptBaseName(demangled: BridgedStringRef) -> String? {
  let text = Array(StringRef(bridged: demangled).string.utf8)
  var parts: [ArraySlice<UInt8>] = [], from = 0, depth = 0, i = 0
  while i < text.count {
    switch text[i] {
    case 0x28, 0x3c, 0x5b:    // ( < [
      // The parameters or a parameter list of types end the name.
      if depth == 0 && i > from { parts.append(text[from ..< i]); from = text.count }
      depth += 1
    case 0x29, 0x5d: depth -= 1
    case 0x3e where i == 0 || text[i - 1] != 0x2d: depth -= 1
    case 0x2e where depth == 0:    // .
      if from < i { parts.append(text[from ..< i]) }
      from = i + 1
    case 0x20, 0x3a: if depth == 0 { from = i + 1 }
    default: break
    }
    i += 1
  }
  if from < text.count { parts.append(text[from...]) }
  guard var last = parts.last else { return nil }
  let accessors: [StaticString] = ["getter", "setter", "read", "modify", "read2", "modify2", "yielding_borrow", "yielding_mutate", "borrow", "mutate",
                                   "init", "willset", "didset", "unsafeAddressor", "unsafeMutableAddressor", "owningAddressor", "nativeOwningAddressor"]
  if parts.count > 1 && accessors.contains(where: { a in a.utf8CodeUnitCount == last.count && last.elementsEqual(UnsafeBufferPointer(start: a.utf8Start, count: a.utf8CodeUnitCount)) })
      && !last.elementsEqual("init".utf8) { last = parts[parts.count - 2] }
  return last.isEmpty ? nil : String(decoding: last, as: UTF8.self)
}

extension FullApplySite {
  /// The callee without conversions, and what is captured on the way.
  private var soptCalleeAndCaptures: (callee: Value, captures: PartialApplyInst?) {
    var v = callee, p: PartialApplyInst? = nil, steps = 0
    while steps < 1000, let i = v as? SingleValueInstruction {
      steps += 1
      switch i {
      case is ThinToThickFunctionInst, is ConvertFunctionInst, is ConvertEscapeToNoEscapeInst, is CopyValueInst, is BeginBorrowInst, is MoveValueInst:
        v = i.operands[0].value
      case let a as PartialApplyInst: if p == nil { p = a }; v = a.callee
      default: return (v, p)
      }
    }
    return (v, p)
  }
  fileprivate var soptCalleeName: String? {
    switch soptCalleeAndCaptures.callee {
    case let m as ClassMethodInst: return m.member.decl.soptUserFacingName
    case let m as WitnessMethodInst: return m.member.decl.soptUserFacingName
    case let f as FunctionRefInst: return f.referencedFunction.soptUserFacingName
    default: return nil
    }
  }
  fileprivate var soptSelf: Value? {
    if functionConvention.hasSelfParameter { return arguments.last }
    if let p = soptCalleeAndCaptures.captures, p.functionConvention.hasSelfParameter { return p.arguments.last }
    return nil
  }
}

/// What the instruction stores into all of the memory, or into an existential that is all of it.
private func soptWhole(_ i: Instruction, into s: AllocStackInst) -> Value? {
  let from: Value, to: Value
  switch i {
  case let i as CopyAddrInst where i.isInitializationOfDestination: from = i.source; to = i.destination
  case let i as StoreInst where i.storeOwnership != .assign: from = i.source; to = i.destination
  case let i as StoreBorrowInst: from = i.source; to = i.destination
  default: return nil
  }
  if to == s { return from }
  if let e = to as? InitExistentialAddrInst, e.operand.value == s { return from }
  return nil
}
extension FunctionArgument {
  /// The parameter's name: of its declaration, or in SIL without one of its debug_value.
  var soptUserFacingName: String? { decl?.userFacingName.string ?? soptDebugName }
}

extension Value {
  fileprivate var soptDebugName: String? {
    for u in uses { if let d = u.instruction as? DebugValueInst, let n = d.debugVariable, !n.name.isEmpty { return String(n.name) } }
    return nil
  }

  /// What a `borrow` or `mutate` accessor returned: a value or an address in its argument.
  var soptIsBorrowAccessorResult: Bool {
    guard let a = definingInstruction as? ApplyInst else { return false }
    return a.functionConvention.hasGuaranteedResult || a.functionConvention.hasAddressResult
  }

  /// The address that a projection starts from.
  fileprivate var soptBase: Value {
    var v: Value = self
    while true {
      switch v {
      case is StructElementAddrInst, is TupleElementAddrInst, is InitEnumDataAddrInst, is InitExistentialAddrInst, is BeginAccessInst: v = v.definingInstruction!.operands[0].value
      default: return v
      }
    }
  }
}

private enum SoptNameStep { case none, next(Value), done(String?) }

/// The name of the variable that a value comes from, and the value that has it
/// (`VariableNameInferrer`). The results of calls are named after the function only with
/// `throughCalls`; those of coroutines and of accessors that return an address always are.
func soptVariableName(of value: Value, throughCalls: Bool) -> (name: String, root: Value)? {
  var parts: [String] = [], v = value, visited: Set<SwiftObject> = [], blocks: Set<SwiftObject> = []
  // Other values that arrive at a phi, and how long the path was there.
  var others: [(value: Value, parts: Int)] = []
  func found(_ name: String) -> (name: String, root: Value) {
    var s = name
    for p in parts.reversed() { s += s.isEmpty ? p : "." + p }
    return (s, v)
  }
  func element(_ t: Type, _ i: Int) -> String? {
    guard let d = t.nominal as? EnumDecl else { return nil }
    let cases = d.nsilCases
    return i < cases.count ? cases[i].userFacingName.string : nil
  }
  func field(_ t: Type, _ i: Int) -> String? {
    guard let d = t.nominal as? StructDecl ?? t.nominal as? ClassDecl else { return nil }
    let fields = d.nsilResolve().fields
    return i < fields.count ? fields[i].userFacingName.string : nil
  }
  /// The next value, or nil if there is no name this way.
  func step() -> SoptNameStep {
    func on(_ part: String?, _ x: Value) -> SoptNameStep {
      guard let part else { return .none }
      parts.append(part)
      return .next(x)
    }
    if let n = v.soptDebugName { return .done(n) }
    // What a call returns gets its name only in the next instruction.
    if let m = v.uses.singleUse?.instruction as? MoveValueInst, m.isFromVarDecl, let n = m.soptDebugName { return .done(n) }
    var borrow: BeginBorrowInst? = nil, isOnlyBorrowed = true
    for u in v.uses where !u.instruction.isIncidentalUse && !(u.instruction is DestroyValueInst) {
      if borrow == nil, !u.endsLifetime, let b = u.instruction as? BeginBorrowInst, b.isFromVarDecl { borrow = b } else { isOnlyBorrowed = false; break }
    }
    if isOnlyBorrowed, let borrow, let n = borrow.soptDebugName { return .done(n) }
    if let s = v as? AllocStackInst {
      if let d = s.debugVariable, !d.name.isEmpty { return .done(String(d.name)) }
      if let d = s.varDecl { return .done(d.userFacingName.string) }
      var i = s.next
      while let x = i {
        if let from = soptWhole(x, into: s) { return .next(from) }
        if x.mayWriteToMemory && x.operands.contains(where: { $0.value.soptBase == s }) { return .none }
        i = x.next
      }
      return .none
    }
    if let i = (v as? SingleValueInstruction)?.nsilAsDebugVariableInstruction, let d = i.debugVariable, !d.name.isEmpty { return .done(String(d.name)) }
    if let a = v as? FunctionArgument { return .done(a.soptUserFacingName) }
    switch v {
    case let s as StructExtractInst: return on(field(s.struct.type, s.fieldIndex), s.struct)
    case let s as StructElementAddrInst: return on(field(s.struct.type, s.fieldIndex), s.struct)
    case let r as RefElementAddrInst: return on(field(r.instance.type, r.fieldIndex), r.instance)
    case let t as TupleExtractInst: return on(String(t.fieldIndex), t.tuple)
    case let t as TupleElementAddrInst: return on(String(t.fieldIndex), t.tuple)
    case let e as UncheckedEnumDataInst: return on(element(e.enum.type, e.caseIndex), e.enum)
    case let e as UncheckedEnumDataAddrInstBase: return on(element(e.enum.type, e.caseIndex), e.enum)
    case let e as EnumInst:
      guard let p = e.payload else { return .none }
      return e.type.canonicalType.isOptional ? .next(p) : on(element(e.type, e.caseIndex), p)
    case let g as GlobalAddrInst: return .done(g.global.soptUserFacingName ?? g.global.name.string)
    case let r as MultipleValueInstructionResult:
      if let d = r.parentInstruction as? DestructureTupleInst { return on(String(r.index), d.tuple) }
      if let d = r.parentInstruction as? DestructureStructInst { return on(field(d.struct.type, r.index), d.struct) }
    case let a as Argument:
      if let s = a.parentBlock.singlePredecessor?.terminator as? SwitchEnumInst { return .next(s.enumOp) }
      if let p = Phi(a), blocks.insert(SwiftObject(a)).inserted {
        for x in Array(p.incomingValues).reversed() { others.append((x, parts.count)) }
        return .none
      }
    default: break
    }
    let call = (v.definingInstruction ?? (v as? Argument)?.parentBlock.singlePredecessor?.terminator as? TryApplyInst)?.nsilAsFullApplySite
    if let call, throughCalls || call is BeginApplyInst || v.soptIsBorrowAccessorResult, let n = call.soptCalleeName {
      if let s = call.soptSelf { return on(n, s) }
      if throughCalls || call is BeginApplyInst { return .done(n) }
    }
    // An addressor returns the pointer, or an `UnsafePointer` with it.
    if let p = v as? PointerToAddressInst, let call = ((p.pointer as? StructExtractInst)?.struct ?? p.pointer) as? ApplyInst, let n = call.soptCalleeName {
      if let s = call.soptSelf { return on(n, s) }
      return .done(n)
    }
    if let p = v as? PartialApplyInst, let f = p.referencedFunction, f.thunkKind != .noThunk, p.arguments.count == 1, p.arguments[0].type.canonicalType.isFunction { return .next(p.arguments[0]) }
    switch v {
    case is BeginBorrowInst, is LoadInst, is LoadBorrowInst, is BeginAccessInst, is MarkUnresolvedNonCopyableValueInst, is StoreBorrowInst,
         is ProjectBoxInst, is CopyValueInst, is ExplicitCopyValueInst, is MoveValueInst, is ConvertFunctionInst, is MarkUninitializedInst, is EndInitLetRefInst,
         is CopyableToMoveOnlyWrapperAddrInst, is MarkDependenceInst, is MoveOnlyWrapperToCopyableAddrInst, is MoveOnlyWrapperToCopyableValueInst,
         is CopyableToMoveOnlyWrapperValueInst, is ConvertEscapeToNoEscapeInst, is InitExistentialRefInst, is InitExistentialAddrInst, is OpenExistentialAddrInst:
      return .next((v as? StoreBorrowInst)?.destination ?? v.definingInstruction!.operands[0].value)
    default: return .none
    }
  }
  while true {
    if visited.count < 4096, visited.insert(v.bridged.obj).inserted {
      switch step() {
      case .next(let n): v = n; continue
      case .done(let n?): return found(n)
      default: break
      }
    }
    guard let o = others.popLast() else { return nil }
    v = o.value
    parts.removeSubrange(o.parts...)
  }
}
