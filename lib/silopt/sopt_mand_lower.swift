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

let soptRawSILLowering = FunctionPass(name: "raw-sil-inst-lowering") { (f: Function, c: FunctionPassContext) in
  if f.wasDeserializedCanonical { return }
  for i in f.instructions {
    switch i {
    case let a as AssignInst: soptLowerAssign(a, c)
    case is AssignOrInitInst:
      // Needs what the property's `@storageRestrictions` name, which isn't loaded.
      c.bridgedPassContext.context.manager.report("assign_or_init is not supported", f)
    case let m as MarkUninitializedInst: m.replace(with: m.operand.value, c)
    case is MarkFunctionEscapeInst: c.erase(instruction: i)
    default: break
    }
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
