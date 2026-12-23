// The small passes that lower what only raw SIL has: "raw-sil-inst-lowering"
// (RawSILInstLowering.cpp) and "lower-tuple-addr-constructor" (LowerTupleAddrConstructor.cpp).

/// SILBuilder::emitStoreValueOperation, and createTrivialStoreOr for an initialisation.
private func soptStore(_ v: Value, to a: Value, isInitialization: Bool, _ b: Builder, _ f: Function) {
  b.createStore(source: v, destination: a, ownership: StoreInst.StoreOwnership(for: v.type, in: f, initialize: isInitialization))
}

private func soptLowerAssign(_ a: AssignInst, _ c: FunctionPassContext) {
  let f = a.parentFunction, b = Builder(before: a, c), to = a.destination
  // Definite initialisation leaves some as they are, where SILGen has marked nothing.
  if a.assignOwnership == .initialize || to.type.isTrivial(in: f) { soptStore(a.source, to: to, isInitialization: true, b, f) }
  else if a.assignOwnership == .reinitialize {
    // `self = ...` in a class's initialiser: the instance without contents goes away.
    let old = b.createLoad(fromAddress: to, ownership: .take)
    b.createStore(source: a.source, destination: to, ownership: .initialize)
    let metatype = b.bridged.createValueMetatype(old.bridged).instruction as! SingleValueInstruction
    _ = b.bridged.createDeallocPartialRef(old.bridged, metatype.bridged)
  } else { b.createStore(source: a.source, destination: to, ownership: .assign) }
  c.erase(instruction: a)
}

/// The arguments of an init accessor or a setter for the assigned value: the elements of a
/// tuple are separate ones.
private func soptAddArguments(_ v: Value, _ function: Value, _ arguments: inout [Value], _ b: Builder, _ after: Builder, _ f: Function) {
  let parameters = function.type.bridged.ast.node.function!.parameters
  var work = [v], next = 0
  while var v = work.popLast() {
    if v.type.isTuple {
      if v.type.isAddress {
        for i in (0 ..< v.type.tupleElements.count).reversed() { work.append(b.createTupleElementAddr(tupleAddress: v, elementIndex: i)) }
      } else { for r in b.createDestructureTuple(tuple: v).results.reversed() { work.append(r) } }
      continue
    }
    guard next < parameters.count else { return }
    let convention = parameters[next].convention
    next += 1
    let isIndirect = convention == .Indirect_In || convention == .Indirect_In_Guaranteed || convention == .Indirect_In_CXX
    if v.type.isAddress && !isIndirect { v = b.createLoad(fromAddress: v, ownership: v.type.isTrivial(in: f) ? .trivial : .take) }
    if convention == .Indirect_In_Guaranteed { after.createDestroyAddr(address: v) }
    if convention == .Direct_Guaranteed { after.createDestroyValue(operand: v) }
    arguments.append(v)
  }
}

/// `x = v` with an init accessor in an initialiser: a call of that or of the setter. What the
/// other one has needed is added to `unused`.
private func soptLowerAssignOrInit(_ a: AssignOrInitInst, _ unused: inout [SingleValueInstruction], _ c: FunctionPassContext) {
  let f = a.parentFunction, b = Builder(before: a, c), after = Builder(after: a, c)
  var arguments: [Value] = []
  func unuse(_ v: Value) {
    if let i = v as? SingleValueInstruction, !unused.contains(where: { $0 == i }) { unused.append(i) }
  }
  // Without a mode it is one in an initialiser that delegates, after `self.init`.
  if a.bridged.AssignOrInitInst_getMode() != 1 {
    if !(a.setter is Undef) {
      soptAddArguments(a.newValue, a.setter, &arguments, b, after, f)
      b.createApply(function: a.setter, SubstitutionMap(), arguments: arguments)
    }
    unuse(a.initAccessor)
    c.erase(instruction: a)
    return
  }
  var value = a.selfOrLocal
  let isClass = value.type.nominal is ClassDecl
  var scope: SingleValueInstruction? = nil
  func address(_ d: VarDecl) -> SingleValueInstruction? {
    guard let k = value.type.nominal?.nsilFields.firstIndex(where: { $0 === d }) else { return nil }
    if !isClass { return b.createStructElementAddr(structAddress: value, fieldIndex: k) }
    let inherited = value.type.bridged.getNumNominalFields() - value.type.nominal!.nsilFields.count
    return (b.bridged.createRefElementAddr(value.bridged, inherited + k).instruction as! SingleValueInstruction)
  }
  if a.bridged.AssignOrInitInst_isLocal() { arguments.append(value) } else {
    if isClass {
      if value.ownership != .guaranteed { scope = b.createBeginBorrow(of: value) }
    } else if let access = value as? BeginAccessInst { access.set(accessKind: .modify, context: c) }
    else {
      scope = (b.bridged.createBeginAccess(value.bridged, BeginAccessInst.AccessKind.modify.rawValue, BeginAccessInst.Enforcement.dynamic.rawValue)
        .instruction as! SingleValueInstruction)
    }
    if let scope { value = scope }
    for (k, d) in (a.soptProperty?.nsilInitAccessor?.initializes ?? []).enumerated() {
      guard let p = address(d) else { continue }
      if a.bridged.AssignOrInitInst_isInitialized(k) { b.createDestroyAddr(address: p) }
      arguments.append(p)
    }
  }
  soptAddArguments(a.newValue, a.initAccessor, &arguments, b, after, f)
  for d in a.soptProperty?.nsilInitAccessor?.accesses ?? [] { if let p = address(d) { arguments.append(p) } }
  b.createApply(function: a.initAccessor, SubstitutionMap(), arguments: arguments)
  if let s = scope as? BeginAccessInst { b.createEndAccess(beginAccess: s) } else if let scope { b.createEndBorrow(of: scope) }
  // A partial_apply of an `inout` self can't stay without a use.
  unuse(a.setter)
  if let p = a.setter as? PartialApplyInst, p.arguments.count == 1 { unuse(p.arguments[0]) }
  c.erase(instruction: a)
}

/// What only a call that isn't there needs.
private func soptEraseUnused(_ i: SingleValueInstruction, _ c: FunctionPassContext) {
  switch i {
  case is BeginAccessInst: if i.uses.contains(where: { !($0.instruction is EndAccessInst) }) { return }
  case let l as LoadInst:
    if l.loadOwnership != .trivial && l.loadOwnership != .copy || i.uses.contains(where: { !($0.instruction is DestroyValueInst) }) { return }
  default: _ = c.tryDeleteDeadClosure(closure: i); return
  }
  for u in Array(i.uses) { c.erase(instruction: u.instruction) }
  c.erase(instruction: i)
}

let soptRawSILLowering = FunctionPass(name: "raw-sil-inst-lowering") { (f: Function, c: FunctionPassContext) in
  if f.wasDeserializedCanonical { return }
  for block in f.blocks {
    var unused: [SingleValueInstruction] = []
    for i in block.instructions {
      switch i {
      case let a as AssignInst: soptLowerAssign(a, c)
      case let a as AssignOrInitInst: soptLowerAssignOrInit(a, &unused, c)
      case let m as MarkUninitializedInst: m.replace(with: m.operand.value, c)
      case is MarkFunctionEscapeInst: c.erase(instruction: i)
      default: break
      }
    }
    for i in unused { soptEraseUnused(i, c) }
  }
}

/// `tuple_addr_constructor %a with (all results of destructure_tuple %t)`: `store %t to %a`.
private func soptStoreWholeTuple(_ t: TupleAddrConstructorInst, _ c: FunctionPassContext) -> Bool {
  let elements = t.operands.dropFirst(), to = t.destinationOperand.value
  guard let d = elements.first?.value.definingInstruction as? DestructureTupleInst, d.results.count == elements.count,
        to.type.objectType == d.tuple.type else { return false }
  for (r, e) in zip(d.results, elements) { if r != e.value || r.uses.singleElement == nil { return false } }
  soptStore(d.tuple, to: to, isInitialization: t.isInitializationOfDestination, Builder(before: t, c), t.parentFunction)
  c.erase(instruction: t)
  c.erase(instruction: d)
  return true
}

let soptLowerTupleAddrConstructor = FunctionPass(name: "lower-tuple-addr-constructor") { (f: Function, c: FunctionPassContext) in
  for i in f.instructions {
    if i is IgnoredUseInst { c.erase(instruction: i); continue }
    guard let t = i as? TupleAddrConstructorInst, !soptStoreWholeTuple(t, c) else { continue }
    let b = Builder(before: t, c), isInit = t.isInitializationOfDestination
    // The leaves of the destination's type, in order; the last one is next.
    var left: [(tuple: Value, element: Int)] = [(t.destinationOperand.value, -1)], next = 1
    while let (tuple, element) = left.popLast() {
      let to = element < 0 ? tuple : b.createTupleElementAddr(tupleAddress: tuple, elementIndex: element)
      if to.type.isTuple {
        for k in (0 ..< to.type.tupleElements.count).reversed() { left.append((to, k)) }
        continue
      }
      let v = t.operands[next].value
      next += 1
      if v.type.isAddress { b.createCopyAddr(from: v, to: to, takeSource: true, initializeDest: isInit) }
      else { soptStore(v, to: to, isInitialization: isInit, b, f) }
    }
    c.erase(instruction: t)
  }
}
