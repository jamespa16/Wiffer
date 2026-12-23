// "capture-promotion" (lib/SILOptimizer/Mandatory/CapturePromotion.cpp): a closure that only
// reads a captured variable gets the value instead of the box, if nothing changes the
// variable once the closure is made. SILGen captures every `var` as a box.

/// What happens to one box.
private struct SoptBoxUses {
  /// The operands through which it's changed, and those through which it gets away.
  var mutations: [Operand] = [], hasEscapes = false
  /// The closures that get it, the argument, and what in the closure's function reads it.
  var closures: [(closure: PartialApplyInst, argument: Int, reads: [Operand])] = []
  private var projection: ProjectBoxInst? = nil

  init(_ box: AllocBoxInst) {
    var work: [Operand] = Array(box.uses)
    while !work.isEmpty {
      let u = work.removeFirst()
      switch u.instruction {
      case let p as PartialApplyInst: capture(p, u)
      case let m as MarkDependenceInst where u.index == 1:
        // The base of what depends on a closure.
        var v = m.value
        while let x = v as? MarkDependenceInst { v = x.value }
        if !(v is PartialApplyInst) { hasEscapes = true }
      case let p as ProjectBoxInst:
        // One is all that SILGen makes.
        if projection != nil { continue }
        projection = p
        for x in p.uses { visit(x) }
      case let i as SingleValueInstruction where i is CopyValueInst || i is MarkUninitializedInst || i is BeginBorrowInst:
        work += Array(i.uses)
      default: visit(u)
      }
    }
  }

  /// NonEscapingUserVisitor
  private mutating func visit(_ first: Operand) {
    var work = [first]
    while let u = work.popLast() {
      if u.isTypeDependent { continue }
      switch u.instruction {
      case is MarkFunctionEscapeInst, is StrongRetainInst, is LoadInst, is StrongReleaseInst, is DestroyValueInst, is EndBorrowInst,
           is DeallocBoxInst, is EndAccessInst, is DebugValueInst: break
      case let a as ApplyInst:
        guard let k = a.convention(of: u), k.isIndirect else { hasEscapes = true; return }
        mutations.append(u)
      case let i as SingleValueInstruction where i is StructElementAddrInst || i is TupleElementAddrInst || i is InitEnumDataAddrInst
             || i is OpenExistentialAddrInst || i is BeginAccessInst || i is UncheckedInPlaceEnumDataAddrInst:
        work += Array(i.uses)
      case let i as SingleValueInstruction where i is UncheckedTakeEnumDataAddrInst || i is UncheckedBorrowEnumDataAddrInst:
        mutations.append(u)
        work += Array(i.uses)
      case let c as CopyAddrInst: if u.index == 1 || c.isTakeOfSource { mutations.append(u) }
      case is MarkUnresolvedMoveAddrInst: if u.index == 1 { mutations.append(u) }
      case is StoreInst, is AssignInst:
        if u.index != 1 { hasEscapes = true; return }
        mutations.append(u)
      default: hasEscapes = true; return
      }
    }
  }

  private mutating func capture(_ p: PartialApplyInst, _ u: Operand) {
    // Another module's function, or one that can be replaced, may do anything with it.
    guard !closures.contains(where: { $0.closure == p }), let callee = p.referencedFunction, callee.isDefinition, callee.hasOwnership,
          !callee.bridged.node.flags.contains(.isDynamicReplaceable), let index = p.calleeArgumentIndex(of: u) else {
      hasEscapes = true
      return
    }
    let box = callee.arguments[index]
    if !box.type.getBoxFields(in: callee)[0].isLoadable(in: p.parentFunction) { hasEscapes = true; return }
    guard let reads = soptReads(ofBox: box) else { hasEscapes = true; return }
    closures.append((p, index, reads))
  }
}

private func soptIsRead(_ i: Instruction) -> Bool { i is LoadBorrowInst || (i as? LoadInst).map { $0.loadOwnership != .take } ?? false }

/// The loads from the box that a closure gets, directly or from a field of a struct. Nil if
/// it does anything else with it.
private func soptReads(ofBox box: Value) -> [Operand]? {
  var r: [Operand] = [], uses: [Operand] = []
  for u in box.uses {
    if u.instruction is StrongReleaseInst || u.instruction is DestroyValueInst { continue }
    guard let p = u.instruction as? ProjectBoxInst else { return nil }
    for x in p.uses { if let b = x.instruction as? BeginAccessInst { uses += Array(b.uses) } else { uses.append(x) } }
  }
  for u in uses {
    let i = u.instruction
    if let s = i as? StructElementAddrInst {
      for x in s.uses { if soptIsRead(x.instruction) { r.append(x) } else { return nil } }
    } else if soptIsRead(i) { r.append(u) }
    else if !(i is DebugValueInst) && !(i is MarkFunctionEscapeInst) && !(i is EndAccessInst) { return nil }
  }
  return r
}

/// Can `i` run after `closure` was made?
private func soptCanFollow(_ i: Instruction, _ closure: Instruction, _ c: FunctionPassContext) -> Bool {
  if i.parentBlock == closure.parentBlock {
    var n = closure.next
    while let x = n { if x == i { return true }; n = x.next }
  }
  var work = BasicBlockWorklist(c)
  defer { work.deinitialize() }
  for s in closure.parentBlock.successors { work.pushIfNotVisited(s) }
  while let b = work.pop() {
    if b == i.parentBlock { return true }
    for s in b.successors { work.pushIfNotVisited(s) }
  }
  return false
}

/// A `@Sendable` closure would see the variable change.
private func soptDiagnose(_ box: AllocBoxInst, _ p: PartialApplyInst, _ reads: [Operand], _ change: Instruction, _ c: FunctionPassContext) {
  let name = box.bridged.node.debugExtra?.variable.map { String($0.name) } ?? "<unknown>", d = c.diagnosticEngine
  d.diagnose(.capturepromotion_concurrentcapture_mutation, name, at: change.location)
  d.diagnose(.capturepromotion_variable_defined_here, at: box.location)
  d.diagnose(.capturepromotion_concurrentcapture_closure_here, at: p.location)
  for r in reads.reversed() { d.diagnose(.capturepromotion_concurrentcapture_capturinguse_here, at: r.instruction.location) }
}

// MARK: The closure's function

/// The function with values in place of the boxes at `indices`.
private func soptPromoted(_ callee: Function, _ indices: [Int], for f: Function, _ c: FunctionPassContext) -> Function {
  let name = indices.withBridgedArrayRef { String(taking: c.bridgedPassContext.mangleWithBoxToValuePromotedArgs($0, callee.bridged, f.bridged)) }
  if let old = c.lookupFunction(name: name) { return old }
  let results = callee.convention.indirectSILResultCount
  let parameters = callee.convention.parameters.enumerated().map { (i, p) -> ParameterInfo in
    if !indices.contains(results + i) { return p }
    let isTrivial = callee.arguments[results + i].type.getBoxFields(in: callee)[0].isTrivial(in: callee)
    return ParameterInfo(type: p.type.getBoxFields(in: callee).singleElement!.canonicalType,
                         convention: isTrivial ? .directUnowned : p.convention == .directGuaranteed ? .directGuaranteed : .directOwned,
                         options: p.options, hasLoweredAddresses: p.hasLoweredAddresses)
  }
  let new = c.createSpecializedFunctionDeclaration(from: callee, withName: name, withParams: parameters)
  let node = new.bridged.node
  node.nsilLinkage = callee.bridged.node.nsilLinkage
  node.nsilSerialized = f.bridged.node.nsilSerialized
  node.flags.remove(.isTransparent)
  c.buildSpecializedFunction(specializedFunction: new) { (new, c) in
    cloneFunction(from: callee, toEmpty: new, c)
    let b = Builder(before: new.entryBlock.instructions.first!, location: new.location.asAutoGenerated, c)
    var values: [(box: Value, argument: Value, borrowed: Value)] = []
    for i in indices {
      let box = new.arguments[i + values.count], type = box.type.getBoxFields(in: new)[0].objectType
      let ownership: Ownership = parameters[i - results].convention == .directGuaranteed ? .guaranteed : type.isTrivial(in: new) ? .none : .owned
      let value = new.entryBlock.insertFunctionArgument(atPosition: i + values.count, type: type, ownership: ownership, decl: box.decl, c)
      value.copyFlags(from: box, c)
      values.append((box, value, ownership == .owned ? b.createBeginBorrow(of: value) : value))
    }
    for (i, v) in zip(indices, values) {
      soptReplace(box: v.box, with: v.argument, borrowed: v.borrowed, c)
      new.entryBlock.eraseArgument(at: i + 1, c)
    }
    c.setNeedCompleteLifetimes(to: false)
  }
  c.notifyNewFunction(function: new, derivedFrom: callee)
  return new
}

/// `v` is `argument`, or a borrow of it if there is something to borrow.
private func soptReplace(box: Value, with argument: Value, borrowed v: Value, _ c: FunctionPassContext) {
  /// Loads get the value or a field of it.
  func read(_ load: SingleValueInstruction, _ field: Int?) {
    let b = Builder(before: load, c)
    var new = v
    if let field { new = b.createStructExtract(struct: v, fieldIndex: field) }
    if let l = load as? LoadInst { if l.loadOwnership == .copy { new = b.createCopyValue(operand: new) } }
    else { for u in Array(load.uses) where u.instruction is EndBorrowInst { c.erase(instruction: u.instruction) } }
    load.uses.replaceAll(with: new, c)
    c.erase(instruction: load)
  }
  func replace(_ address: SingleValueInstruction) {
    while let u = address.uses.first {
      switch u.instruction {
      case let a as BeginAccessInst: replace(a)
      case let s as StructElementAddrInst:
        for x in Array(s.uses) { read(x.instruction as! SingleValueInstruction, s.fieldIndex) }
        c.erase(instruction: s)
      case let d as DebugValueInst:
        nsilStripDeref(d.bridged, u.index)
        u.set(to: v, c)
      case let l as SingleValueInstruction: read(l, nil)
      case let i: c.erase(instruction: i)       // end_access, mark_function_escape
      }
    }
    c.erase(instruction: address)
  }
  while let u = box.uses.first {
    if let p = u.instruction as? ProjectBoxInst { replace(p); continue }
    let b = Builder(before: u.instruction, c)
    if v != argument { b.createEndBorrow(of: v) }
    if argument.ownership == .owned { b.createDestroyValue(operand: argument) }
    c.erase(instruction: u.instruction)
  }
}

// MARK: The closure

private func soptProjection(ofCaptured box: Value, _ c: FunctionPassContext) -> Value {
  if box is AllocBoxInst, let m = box.uses.singleUser(ofType: MarkUninitializedInst.self),
     let p = m.uses.singleUser(ofType: ProjectBoxInst.self) { return p }
  return Builder(afterDefinitionOf: box, c).createProjectBox(box: box, fieldIndex: 0)
}

/// What depends on the closure depends on what it now has.
private func soptMapDependences(_ closure: SingleValueInstruction, _ map: [(box: Value, value: Value)], _ c: FunctionPassContext) {
  var work = [closure], all: [MarkDependenceInst] = []
  while let v = work.popLast() {
    for m in v.uses.users(ofType: MarkDependenceInst.self) where m.value == v { all.append(m); work.append(m) }
  }
  for m in all.reversed() {
    if let x = map.first(where: { $0.box == m.base }) { m.baseOperand.set(to: x.value, c) }
    if m.base.type.isTrivial(in: m.parentFunction) { m.replace(with: m.value, c) }
  }
}

private func soptPromote(_ p: PartialApplyInst, _ indices: [Int], _ c: FunctionPassContext) -> Function {
  let f = p.parentFunction, ref = p.callee as! FunctionRefInst, callee = ref.referencedFunction
  let new = soptPromoted(callee, indices, for: f, c)
  // Nothing may need the original any more.
  if !callee.hasSemanticsAttribute("sil.optimizer.delete_if_unused") {
    let node = callee.bridged.node
    node.nsilSemanticsAttrs.append(node.module.ast.string("sil.optimizer.delete_if_unused"))
  }
  let b = Builder(before: p, c), target = b.createFunctionRef(new)
  var arguments: [Value] = [], promoted: [(box: Value, value: Value)] = []
  for o in p.argumentOperands {
    let box = o.value
    guard indices.contains(p.calleeArgumentIndex(of: o)!) else { arguments.append(box); continue }
    let address = soptProjection(ofCaptured: box, c)
    let v = b.createLoad(fromAddress: address, ownership: address.type.isTrivial(in: f) ? .trivial : .copy)
    arguments.append(v)
    promoted.append((box, v))
    if !p.isOnStack { b.createDestroyValue(operand: box) }
  }
  let closure = b.createPartialApply(function: target, substitutionMap: p.substitutionMap, capturedArguments: arguments,
                                     calleeConvention: p.calleeConvention, hasUnknownResultIsolation: p.hasUnknownResultIsolation,
                                     isOnStack: p.isOnStack, isNested: p.isNested, executionSemantics: p.executionSemantics,
                                     argumentLocationsFrom: p)
  p.replace(with: closure, c)
  if ref.uses.isEmpty { c.erase(instruction: ref) }
  if closure.isOnStack {
    // It doesn't own what it captures.
    for d in closure.uses.users(ofType: DeallocStackInst.self) {
      let b = Builder(after: d, c)
      for x in promoted where x.value.ownership == .owned { b.createDestroyValue(operand: x.value) }
    }
    soptMapDependences(closure, promoted, c)
  }
  return new
}

/// The functions that were made for closures.
private func soptPromoteCaptures(in f: Function, _ c: FunctionPassContext) -> [Function] {
  var all: [(closure: PartialApplyInst, indices: [Int])] = []
  for i in f.instructions {
    guard let box = i as? AllocBoxInst else { continue }
    var uses = SoptBoxUses(box)
    if uses.hasEscapes { continue }
    for m in uses.mutations {
      uses.closures.removeAll { x in
        guard soptCanFollow(m.instruction, x.closure, c) else { return false }
        if x.closure.type.bridged.ast.node.function!.isSendable { soptDiagnose(box, x.closure, x.reads, m.instruction, c) }
        return true
      }
      if uses.closures.isEmpty { break }
    }
    for x in uses.closures {
      if let k = all.firstIndex(where: { $0.closure == x.closure }) { all[k].indices.append(x.argument) } else { all.append((x.closure, [x.argument])) }
    }
  }
  return all.map { soptPromote($0.closure, $0.indices.sorted(), c) }
}

let soptCapturePromotion = ModulePass(name: "capture-promotion") { (m: ModulePassContext) in
  var work: [Function] = []
  func run(_ f: Function) {
    if !f.isDefinition || !f.hasOwnership { return }
    m.transform(function: f) { work += soptPromoteCaptures(in: f, $0) }
  }
  for f in m.functions where !f.wasDeserializedCanonical { run(f) }
  // A closure can have closures.
  while let f = work.popLast() { run(f) }
}
