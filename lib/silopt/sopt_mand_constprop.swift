// "diagnostic-constant-propagation" and "performance-constant-propagation"
// (lib/SILOptimizer/Mandatory/ConstantPropagation.cpp, the ConstantFolder of
// lib/SILOptimizer/Utils/ConstantFolding.cpp).

private struct SoptConstants {
  let f: Function
  let c: FunctionPassContext
  let diagnoses: Bool
  private var folder: SoptFolder
  private let deleter: SoptDeleter
  /// Last in, first out; what is in it isn't added again.
  private var work: [Instruction] = [], waiting: Set<SwiftObject> = []
  private var failed: Set<SwiftObject> = []
  private let assertConfiguration: BridgedPassContext.AssertConfiguration

  init(_ f: Function, _ c: FunctionPassContext, diagnoses: Bool) {
    self.f = f; self.c = c; self.diagnoses = diagnoses
    folder = SoptFolder(c, diagnoses: diagnoses)
    deleter = SoptDeleter(c, keepsLifetimes: !diagnoses)
    assertConfiguration = c.bridgedPassContext.getAssertConfiguration()
  }

  private mutating func add(_ i: Instruction) {
    if waiting.insert(SwiftObject(i)).inserted { work.append(i) }
  }

  mutating func run() {
    for b in f.blocks { for i in b.instructions { seed(i) } }
    while let i = work.popLast() {
      waiting.remove(SwiftObject(i))
      if i.isDeleted || visit(i) { continue }
      foldUsers(of: i)
      deleter.cleanUp()
    }
  }

  private mutating func seed(_ i: Instruction) {
    switch i {
    case let l as FloatLiteralInst:
      // More than the largest format has.
      if diagnoses, let v = l.soptValue, v.isInfinite, let n = f.soptSourceNode(l.location), n.kind == .literal {
        f.soptDiagnose(.warning_float_overflows_maxbuiltin, [n.text, String(v.isNegative)], at: l.location)
      }
      if !l.uses.isEmpty { add(l) }
    case is IntegerLiteralInst, is StringLiteralInst:
      if !(i as! SingleValueInstruction).uses.isEmpty { add(i) }
    case let b as BuiltinInst:
      switch b.id {
      case .AssertConf, .CondUnreachable: if assertConfiguration != .DisableReplacement { add(b) }
      case .GlobalStringTablePointer, .IsConcrete, .Ifdef: add(b)
      default: break
      }
    case is CheckedCastBranchInst, is CheckedCastAddrBranchInst, is UnconditionalCheckedCastInst, is UnconditionalCheckedCastAddrInst,
         is StructInst, is TupleInst: add(i)
    default: break
    }
  }

  private func replace(_ b: BuiltinInst, with v: Bool) {
    let new = Builder(before: b, c).createBoolLiteral(v)
    b.uses.replaceAll(with: new, c)
  }
  private func eliminate(_ i: Instruction) { if deleter.deleteIfDead(i) { deleter.cleanUp() } }

  /// Instructions that are more than the source of a constant. False: look at the users.
  private mutating func visit(_ i: Instruction) -> Bool {
    if i is CheckedCastBranchInst || i is CheckedCastAddrBranchInst || i is UnconditionalCheckedCastInst || i is UnconditionalCheckedCastAddrInst {
      return true
    }
    guard let b = i as? BuiltinInst else { return false }
    switch b.id {
    case .AssertConf:
      if assertConfiguration == .DisableReplacement { return false }
      let new = Builder(before: b, c).createIntegerLiteral(assertConfiguration.rawValue, type: b.type)
      b.uses.replaceAll(with: new, c)
      add(new)
      eliminate(b)
    case .CondUnreachable:
      if assertConfiguration == .DisableReplacement { return false }
      soptDeleteAll([b], c)
    case .GlobalStringTablePointer:
      if let s = literalOfString(b.arguments[0]) {
        b.uses.replaceAll(with: s, c)
        eliminate(b)
      } else if diagnoses && !f.isTransparent { f.soptDiagnose(.global_string_pointer_on_non_constant, at: b.location) }
    case .CondFailMessage:
      guard let s = b.arguments[1] as? StringLiteralInst, s.encoding == .UTF8 else { return true }
      let new = Builder(before: b, c).bridged.createCondFail(b.arguments[0].bridged, s.bridged.StringLiteralInst_getValue())
      add(new.instruction)
      soptDeleteAll([b], c)
    case .IsConcrete:
      if b.operands[0].value.type.hasArchetype { return true }
      replace(b, with: true)
      soptDeleteAll([b], c)
    case .Ifdef:
      // Flags of the command line: only the standard library's functions ask for them.
      let name = Array(String(b.bridged.node.payloadText).utf8.dropFirst(6))
      replace(b, with: c.bridgedPassContext.context.manager.options.compilationFlags.contains { $0.utf8.elementsEqual(name) })
      eliminate(b)
    default: return false
    }
    return true
  }

  /// Of a String that is made from a literal.
  private func literalOfString(_ v: Value) -> StringLiteralInst? {
    var v = v
    while let i = v as? SingleValueInstruction, i is CopyValueInst || i is BeginBorrowInst || i is MoveValueInst { v = i.operands[0].value }
    guard let a = v as? ApplyInst, let g = a.referencedFunction, g.hasSemanticsAttribute("string.makeUTF8") else { return nil }
    return a.arguments[0] as? StringLiteralInst
  }

  private mutating func foldUsers(of i: Instruction) {
    for r in i.results {
      for u in Array(r.uses) {
        let user = u.instruction
        // Reported already.
        if user.isDeleted || failed.contains(SwiftObject(user)) { continue }
        if user is StructInst || user is TupleInst { add(user); continue }
        if user is CondFailInst { deleter.trackIfDead(user) }
        if let b = user as? BuiltinInst {
          switch b.id {
          case .PtrToInt, .IntToPtr, .BitCast: add(b)
          case .CondFailMessage: if let s = i as? StringLiteralInst, s.encoding == .UTF8 { add(b) }
          default: break
          }
        }
        folder.isReported = false
        let new = fold(u)
        if folder.isReported { failed.insert(SwiftObject(user)) }
        for (k, v) in new.enumerated() {
          // An unreachable loop may have cycles of values.
          guard let v, v.definingInstruction != user else { continue }
          // Without this a result that is used and can't be folded would keep us here for ever.
          let old = user.results[k]
          if !old.uses.isEmpty {
            old.uses.replaceAll(with: v, c)
            if let d = v.definingInstruction { add(d) }
          }
          deleter.trackIfDead(user)
        }
      }
    }
  }

  /// constantFoldInstruction: what the results of the user are.
  private mutating func fold(_ u: Operand) -> [Value?] {
    switch u.instruction {
    case let b as BuiltinInst: return [folder.fold(b)]
    case let e as TupleExtractInst: return (e.tuple as? TupleInst).map { [$0.operands[e.fieldIndex].value] } ?? []
    case let e as StructExtractInst: return (e.struct as? StructInst).map { [$0.operands[e.fieldIndex].value] } ?? []
    case is DestructureStructInst, is DestructureTupleInst:
      guard let a = u.value as? SingleValueInstruction, a is StructInst || a is TupleInst else { return [] }
      return a.operands.map { o in
        // An owned part would be used after its end. And one without ownership can be the last
        // trace of an owned value that was found to be trivial.
        let v = o.value
        if v.ownership == .none ? !v.type.isTrivial(in: f) : v.ownership != .guaranteed { return nil }
        return v
      }
    default: return []
    }
  }
}

private func soptPropagateConstants(_ f: Function, _ c: FunctionPassContext, diagnoses: Bool) {
  var p = SoptConstants(f, c, diagnoses: diagnoses)
  p.run()
}

/// Also runs again on functions of other modules, which may ask for the assert configuration.
let soptDiagnosticConstantPropagation = FunctionPass(name: "diagnostic-constant-propagation") { (f: Function, c: FunctionPassContext) in
  soptPropagateConstants(f, c, diagnoses: true)
}
let soptPerformanceConstantPropagation = FunctionPass(name: "performance-constant-propagation") { (f: Function, c: FunctionPassContext) in
  soptPropagateConstants(f, c, diagnoses: false)
}
