// cow-opts (lib/SILOptimizer/Transforms/COWOpts.cpp): a begin_cow_mutation of a buffer for
// which all ends of earlier mutations are known, and that nobody else can have retained since,
// needs no check: the buffer is unique.

let soptCOW = FunctionPass(name: "cow-opts") { (f: Function, c: FunctionPassContext) in
  for b in f.blocks { for i in b.instructions { if let x = i as? BeginCOWMutationInst { optimize(x, c) } } }
}

private func optimize(_ begin: BeginCOWMutationInst, _ context: FunctionPassContext) {
  if begin.uniquenessResult.uses.isEmpty { return }
  guard let ends = endsOfMutations(begin.instance) else { return }
  var found = InstructionSet(context), escapes = InstructionSet(context)
  defer { escapes.deinitialize(); found.deinitialize() }
  found.insert(contentsOf: ends)
  if addEscapes(of: ends, to: &escapes) && mayEscape(before: begin, found, escapes, context) { return }
  let one = Builder(before: begin, context).createIntegerLiteral(1, type: begin.uniquenessResult.type)
  begin.uniquenessResult.uses.replaceAll(with: one, context)
  // The code relies on it now.
  for e in ends { e.set(keepUnique: true, context) }
}

/// A struct of one field, or the field.
private func withoutWrapper(_ value: Value) -> Value {
  func hasOneField(_ t: Type) -> Bool { (t.nominal as? StructDecl)?.nsilResolve().fields.count == 1 }
  var v = value
  while true {
    switch v {
    case let s as StructInst where s.operands.count == 1: v = s.operands[0].value
    case let e as StructExtractInst where hasOneField(e.struct.type): v = e.struct
    case let r as MultipleValueInstructionResult:
      guard let d = r.parentInstruction as? DestructureStructInst, hasOneField(d.struct.type) else { return v }
      v = d.struct
    default: return v
    }
  }
}

/// All end_cow_mutations from which the buffer can come, also through phis. Nil: also something else.
private func endsOfMutations(_ buffer: Value) -> [EndCOWMutationInst]? {
  var ends: [EndCOWMutationInst] = [], work = [buffer], seen: Set<ObjectIdentifier> = []
  while let next = work.popLast() {
    let v = withoutWrapper(next)
    if let e = v as? EndCOWMutationInst {
      if seen.insert(ObjectIdentifier(e)).inserted { ends.append(e) }
    } else if let c = v as? UncheckedRefCastInst { work.append(c.fromInstance) }
    else if let phi = Phi(v) { if seen.insert(ObjectIdentifier(v)).inserted { work += Array(phi.incomingValues) } }
    else { return nil }
  }
  return ends
}

/// Whatever could make a second reference to the buffer. False if there is nothing.
private func addEscapes(of ends: [EndCOWMutationInst], to escapes: inout InstructionSet) -> Bool {
  var work: [Value] = ends.map { $0 }, seen: Set<ObjectIdentifier> = [], any = false
  while let v = work.popLast() {
    if !seen.insert(ObjectIdentifier(v)).inserted { continue }
    for u in v.uses {
      switch u.instruction {
      case is BeginCOWMutationInst, is RefElementAddrInst, is RefTailAddrInst, is EndBorrowInst, is DebugValueInst, is CondBranchInst: break
      case let b as BranchInst: work.append(b.getArgument(for: u))
      case is StructInst, is StructExtractInst, is TupleInst, is TupleExtractInst, is UncheckedRefCastInst, is BeginBorrowInst:
        work.append(u.instruction as! SingleValueInstruction)
      case let d as DestructureStructInst: for r in d.results where !r.type.isTrivial(in: d.parentFunction) { work.append(r) }
      default:
        escapes.insert(u.instruction)
        any = true
      }
    }
  }
  return any
}

/// Whether something of `escapes` runs between the ends of mutations and `begin`. The buffer may be
/// stored where nothing reads it before.
private func mayEscape(before begin: BeginCOWMutationInst, _ ends: InstructionSet, _ escapes: InstructionSet, _ context: FunctionPassContext) -> Bool {
  var work: [Instruction] = [begin], blocks = BasicBlockSet(context), stores: [Value] = [], reads: [Instruction] = []
  defer { blocks.deinitialize() }
  while let start = work.popLast() {
    var next: Instruction? = start
    while let i = next {
      if escapes.contains(i) {
        guard let s = i as? StoreInst else { return true }
        if !stores.contains(where: { $0 == s.destination }) { stores.append(s.destination) }
      }
      if i.mayReadFromMemory { reads.append(i) }
      // Not quadratic in what is there.
      if !stores.isEmpty && stores.count * reads.count > 128 { return true }
      if i is EndCOWMutationInst && ends.contains(i) { break }
      next = i.previous
      if next == nil { for p in i.parentBlock.predecessors where blocks.insert(p) { work.append(p.terminator) } }
    }
  }
  for r in reads { for s in stores where r.mayRead(fromAddress: s, context.aliasAnalysis) { return true } }
  return false
}
