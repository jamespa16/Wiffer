// "deadobject-elim" (lib/SILOptimizer/Transforms/DeadObjectElimination.cpp): an object or stack
// memory that is only written to goes, with all that is done to it. "dead-object-elimination" does
// that on ownership SSA; this is for what only becomes dead later: an array whose elements have
// all been folded, say, which would keep "initialize-static-globals" from its global.
//
// Not here: values with a destructor that are stored in the object (they would have to be
// released in its place) and reference counting of it (its deinit would have to do nothing), so
// no deinit is lost; dead key paths; and arrays that come from a call.

let soptDeadObjects = FunctionPass(name: "deadobject-elim") { (f: Function, c: FunctionPassContext) in
  if f.hasOwnership { return }
  var allocations: [Instruction] = [], budget = 1000
  for i in f.instructions {
    budget += 20
    if i is AllocRefInstBase || i is AllocStackInst { allocations.append(i) }
  }
  for a in allocations where !a.isDeleted {
    guard let all = soptOnlyWritten(a, &budget) else { continue }
    // Users first. There are no phis among them, so there is always one without uses.
    var work = all.filter { !$0.results.contains { !$0.uses.isEmpty } }
    while let i = work.popLast() {
      if i.isDeleted || i.results.contains(where: { !$0.uses.isEmpty }) { continue }
      let definitions = i.operands.compactMap { o in o.value.definingInstruction.flatMap { all.contains($0) ? $0 : nil } }
      c.erase(instruction: i)
      work += definitions
    }
  }
}

/// The allocation and all that depends on it, if nobody can tell whether it is there.
private func soptOnlyWritten(_ allocation: Instruction, _ budget: inout Int) -> SoptInstructionList? {
  var list = SoptInstructionList(), work = [allocation]
  while let i = work.popLast() {
    if !list.insert(i) { continue }
    for r in i.results {
      for u in r.uses {
        budget -= 1
        if budget < 0 || !soptIsForgettable(u) { return nil }
        work.append(u.instruction)
      }
    }
  }
  return list
}

/// canZapInstruction, for an instruction that uses the memory or something made of it.
private func soptIsForgettable(_ use: Operand) -> Bool {
  switch use.instruction {
  case let s as StoreInst:
    // The other operand: the memory's address would escape.
    return use == s.destinationOperand && s.source.type.isTrivial(in: s.parentFunction)
  case is TermInst: return false
  case is UpcastInst, is UncheckedRefCastInst, is EndInitLetRefInst, is BeginDeallocRefInst, is FixLifetimeInst, is DebugValueInst,
       is DeallocStackInst, is DeallocStackRefInst, is DeallocRefInst, is InjectEnumAddrInst, is BeginAccessInst, is EndAccessInst:
    return true
  case let d as DestroyAddrInst:
    // Only what was stored: trivial values.
    return d.destroyedAddress.type.isTrivial(in: d.parentFunction)
  case let b as BuiltinInst where b.id == .ZeroInitializer || b.id == .PrepareInitialization: return true
  case let i: return !i.mayHaveSideEffects && !i.mayReadFromMemory
  }
}

/// Instructions, each once, in the order in which they came.
private struct SoptInstructionList: Sequence {
  private var set: Set<SwiftObject> = [], list: [Instruction] = []
  mutating func insert(_ i: Instruction) -> Bool {
    if !set.insert(SwiftObject(i)).inserted { return false }
    list.append(i)
    return true
  }
  func contains(_ i: Instruction) -> Bool { set.contains(SwiftObject(i)) }
  func makeIterator() -> IndexingIterator<[Instruction]> { list.makeIterator() }
}
