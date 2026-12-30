// "sil-move-only-type-eliminator": what was only there for the checkers of noncopyable values
// and of `consume` goes: `@moveOnly T` becomes T, and trivial values have no lifetime any more
// (lib/SILOptimizer/Mandatory/MoveOnlyWrappedTypeEliminator.cpp).

private struct SoptWrappers {
  let f: Function
  let c: FunctionPassContext
  /// Last in, first out, each once.
  private var work: [Instruction] = [], waiting: Set<SwiftObject> = []

  init(_ f: Function, _ c: FunctionPassContext) { self.f = f; self.c = c }

  private mutating func add(_ i: Instruction) { if waiting.insert(SwiftObject(i)).inserted { work.append(i) } }
  private mutating func strip(_ v: Value) -> Bool {
    if !v.bridged.node.nsilRemoveWrapper() { return false }
    for u in v.uses { add(u.instruction) }
    return true
  }

  mutating func run() {
    var isChanged = false
    for b in f.blocks {
      for a in b.arguments where strip(a) {
        if a.type.isTrivial(in: f) { a.bridged.setOwnership(.None) }
        isChanged = true
      }
      for i in b.instructions {
        for o in i.operands { if let u = o.value as? Undef { _ = strip(u) } }
        var isTouched = i is MoveValueInst || i is ExtendLifetimeInst
        for r in i.results where strip(r) { isTouched = true }
        if isTouched { add(i); isChanged = true }
      }
    }
    if !isChanged && work.isEmpty { return }
    c.notifyInstructionsChanged()
    // An instruction waits for the one that makes its operand.
    while !work.isEmpty {
      var deferred: [Instruction] = []
      while let i = work.popLast() {
        waiting.remove(SwiftObject(i))
        if i.isDeleted { continue }
        if i is StoreInst || i is StoreBorrowInst, let d = i.operands[0].value.definingInstruction, waiting.contains(SwiftObject(d)) {
          deferred.append(i)
        } else { visit(i) }
      }
      for i in deferred { add(i) }
    }
  }

  private func isTrivial(_ v: Value) -> Bool { v.type.isTrivial(in: f) }
  private func replace(_ i: SingleValueInstruction, with v: Value) {
    i.uses.replaceAll(with: v, c)
    c.erase(instruction: i)
  }

  private func visit(_ i: Instruction) {
    switch i {
    case let l as LoadInst: if isTrivial(l) { l.set(ownership: .trivial, c) }
    case let s as StoreInst: if isTrivial(s.source) { s.set(ownership: .trivial, c) }
    case let s as StoreBorrowInst:
      if !isTrivial(s.source) { return }
      Builder(before: s, c).createStore(source: s.source, destination: s.destination, ownership: .trivial)
      for u in Array(s.uses) where u.instruction is EndBorrowInst { c.erase(instruction: u.instruction) }
      replace(s, with: s.destination)
    case let l as LoadBorrowInst:
      if isTrivial(l) { replace(l, with: Builder(before: l, c).createLoad(fromAddress: l.address, ownership: .trivial)) }
    case is CopyValueInst, is MoveValueInst, is ExplicitCopyValueInst, is BeginBorrowInst:
      let v = i as! SingleValueInstruction
      if isTrivial(v) { replace(v, with: v.operands[0].value) }
    case is MoveOnlyWrapperToCopyableValueInst, is MoveOnlyWrapperToCopyableBoxInst, is MoveOnlyWrapperToCopyableAddrInst,
         is CopyableToMoveOnlyWrapperValueInst, is CopyableToMoveOnlyWrapperAddrInst:
      let v = i as! SingleValueInstruction
      replace(v, with: v.operands[0].value)
    case is DestroyValueInst, is EndBorrowInst, is ExtendLifetimeInst: if isTrivial(i.operands[0].value) { c.erase(instruction: i) }
    case is StructExtractInst, is TupleExtractInst, is UncheckedEnumDataInst, is SwitchEnumInst:
      if isTrivial(i.operands[0].value) { i.bridged.ForwardingInst_setForwardingOwnership(.None) }
    case is EnumInst, is StructInst, is TupleInst:
      if isTrivial(i as! SingleValueInstruction) { i.bridged.ForwardingInst_setForwardingOwnership(.None) }
    case is UpcastInst, is UncheckedAddrCastInst, is UncheckedRefCastInst, is UnconditionalCheckedCastInst:
      let v = i as! SingleValueInstruction
      if v.operands[0].value.type == v.type { replace(v, with: v.operands[0].value) }
    default: break
    }
  }
}

/// Of the types of functions nothing is taken away: SILGen gives calls unwrapped arguments.
let soptTypeEliminator = FunctionPass(name: "sil-move-only-type-eliminator") { (f: Function, c: FunctionPassContext) in
  if f.wasDeserializedCanonical { return }
  var w = SoptWrappers(f, c)
  w.run()
}
