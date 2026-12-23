// Deleting instructions and what becomes dead with them, with destroys in place of the
// uses that ended a lifetime (lib/SILOptimizer/Utils/InstructionDeleter.cpp).

extension Function {
  /// getEffectiveOptimizationMode() <= NoOptimization
  func soptPreservesDebugInfo(_ c: FunctionPassContext) -> Bool { !shouldOptimize || c.bridgedPassContext.context.manager.options.preservesDebugInfo }
}

extension ApplyInst {
  /// isReadOnlyConstantEvaluableCall: it only makes a value or destroys what it is given.
  var soptIsReadOnlyConstantEvaluable: Bool {
    guard let f = referencedFunction else { return false }
    let known: [StaticString] = ["array.init.empty", "array.uninitialized_intrinsic", "string.init_empty", "string.makeUTF8", "string.equals",
                                 "string.escapePercent.get", "binaryInteger.description"]
    if known.contains(where: { f.hasSemanticsAttribute($0) }) { return true }
    return f.hasSemanticsAttribute("constant_evaluable") && !hasSubstitutions && indirectResultOperands.isEmpty
      && !argumentOperands.contains { convention(of: $0)?.isInout ?? false }
  }
}

/// getSingleValueCopyOrCast
func soptIsCopyOrCast(_ i: Instruction) -> Bool {
  switch i {
  case is CopyValueInst, is CopyBlockInst, is CopyBlockWithoutEscapingInst, is BeginBorrowInst, is BeginAccessInst,
       is MarkDependenceInst, is MoveValueInst: return true
  case is ConvertEscapeToNoEscapeInst: return true    // no ConversionInstruction in Swift, but a ConversionOperation in C++
  default: return i.nsilAsConversionInstruction != nil
  }
}

extension Instruction {
  /// isInstructionTriviallyDead
  func soptIsTriviallyDead(preservingDebugInfo: Bool) -> Bool {
    if self is TermInst { return false }
    for r in results { for u in r.uses where preservingDebugInfo || !(u.instruction is DebugValueInst) { return false } }
    switch self {
    case let b as BuiltinInst where b.id == .OnFastPath: return false
    case let c as CondFailInst:
      if let l = c.condition as? IntegerLiteralInst, l.value == 0 { return true }
    case is MarkUninitializedInst, is DebugValueInst, is BorrowedFromInst: return false
    case is DestructureStructInst, is DestructureTupleInst:
      if operands[0].value.type.isMoveOnly && operands[0].value.ownership == .owned { return false }
    case is UncheckedTakeEnumDataAddrInst, is UncheckedBorrowEnumDataAddrInst: return true
    case is EndBorrowInst, is DestroyValueInst:
      let v = operands[0].value
      if parentFunction.hasOwnership, !(v is StoreBorrowInst), v.ownership == .none, !v.type.isMoveOnly { return true }
    default: break
    }
    return !mayHaveSideEffects
  }

  /// isScopeAffectingInstructionDead: all that uses it ends its scope or its lifetime.
  /// `keepsLifetimes`: only if no lifetime gets shorter, which leaves closures that don't escape.
  func soptIsDeadScope(keepsLifetimes: Bool, preservingDebugInfo: Bool) -> Bool {
    if !parentFunction.hasOwnership || self is DropDeinitInst { return false }
    for r in results {
      for u in r.uses {
        let i = u.instruction
        if i is DebugValueInst { if preservingDebugInfo { return false }; continue }
        if !i.isIncidentalUse && !(i is DestroyValueInst) && !(self is AllocStackInst && i is DeallocStackInst) { return false }
      }
      if r.type.isMoveOnly && r.ownership == .owned { return false }
      if r.isLexical || keepsLifetimes, !r.type.isNoEscapeFunction { return false }
    }
    if soptIsCopyOrCast(self) { return true }
    switch self {
    case let s as AllocStackInst: return s.varDecl == nil && s.bridged.node.debugExtra?.variable == nil
    case is LoadBorrowInst, is StructInst, is EnumInst, is TupleInst, is ConvertFunctionInst, is DestructureStructInst,
         is DestructureTupleInst: return true
    case let l as LoadInst: return l.loadOwnership != .unqualified
    case let a as ApplyInst: return a.soptIsReadOnlyConstantEvaluable
    case let p as PartialApplyInst: return !p.argumentOperands.contains { $0.value.type.isAddress }
    default: return false
    }
  }
}

final class SoptDeleter {
  private let c: FunctionPassContext
  private var dead: [Instruction] = [], tracked: Set<SwiftObject> = []
  /// Told about each instruction before it goes, not about those that only used it.
  var willDelete: (Instruction) -> () = { _ in }

  /// Told about each one that goes.
  var willErase: (Instruction) -> () = { _ in }
  private let keepsLifetimes: Bool

  init(_ c: FunctionPassContext, keepsLifetimes: Bool = true) { self.c = c; self.keepsLifetimes = keepsLifetimes }

  func isDead(_ i: Instruction) -> Bool {
    let debug = i.parentFunction.soptPreservesDebugInfo(c)
    return i.soptIsTriviallyDead(preservingDebugInfo: debug) || i.soptIsDeadScope(keepsLifetimes: keepsLifetimes, preservingDebugInfo: debug)
  }

  func trackIfDead(_ i: Instruction) {
    if i.isDeleted || tracked.contains(SwiftObject(i)) { return }
    if isDead(i) {
      tracked.insert(SwiftObject(i))
      willDelete(i)
      dead.append(i)
    }
  }

  /// Deletes what was tracked, and what that makes dead.
  func cleanUp() {
    while !dead.isEmpty {
      let now = dead
      dead = []
      tracked = []
      for i in now where !i.isDeleted { delete(i, fixLifetimes: i.parentFunction.hasOwnership) }
    }
  }

  func deleteIfDead(_ i: Instruction) -> Bool {
    if i.isDeleted || !isDead(i) { return false }
    willDelete(i)
    delete(i, fixLifetimes: i.parentFunction.hasOwnership)
    return true
  }

  /// The instruction and all that uses it.
  func delete(_ i: Instruction, fixLifetimes: Bool) {
    var all: [Instruction] = [], known: Set<SwiftObject> = []
    func collect() {
      all = [i]; known = [SwiftObject(i)]
      var next = 0
      while next < all.count {
        for r in all[next].results { for u in r.uses where known.insert(SwiftObject(u.instruction)).inserted { all.append(u.instruction) } }
        next += 1
      }
    }
    // Afterwards no debug_value uses them.
    collect()
    for x in all.reversed() { nsilSalvageDebugInfo(x.bridged) }
    collect()
    var definitions: [Instruction] = []
    for x in all {
      for o in x.operands {
        let v = o.value
        if let d = v.definingInstruction, known.contains(SwiftObject(d)) { continue }
        if fixLifetimes {
          let b = Builder(before: x, c)
          if o.endsLifetime && v.ownership == .owned {
            if v is DropDeinitInst { b.createEndLifetime(of: v) } else { b.createDestroyValue(operand: v) }
          } else if let l = x as? LoadInst, l.loadOwnership == .take { b.createDestroyAddr(address: v) }
        }
        if let d = v.definingInstruction { definitions.append(d) }
      }
    }
    for x in all.reversed() { willErase(x); c.erase(instruction: x, salvageDebugInfo: false) }
    for d in definitions { trackIfDead(d) }
  }
}
