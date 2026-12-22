// debug_value's reconstruction blocks, and keeping variables alive in the debugger when
// instructions go (salvageDebugInfo in lib/SILOptimizer/Utils/InstOptUtils.cpp,
// DebugValueInst in lib/SIL/IR/SILInstructions.cpp).
//
// A reconstruction block computes the variable from the operands of the debug_value:
// one argument per operand, and a `return` of the variable. Its instructions have no
// ownership.

private func isAddressOnly(_ t: BridgedType, _ f: SwiftObject) -> Bool { !t.isLoadable(BridgedFunction(obj: f)) }

/// Replaces all uses of a value.
func nsilReplaceUses(_ old: SwiftObject, with new: SwiftObject) {
  while let u = old.getAs(NsilValueNode.self).firstUse { u.unlink(); u.link(to: new) }
}

func nsilReconstructionBlock(_ d: BridgedInstruction) -> BridgedBasicBlock {
  let n = d.node, m = n.module!, f = n.function!
  if n.debugExtra == nil { n.extra = NsilDebugExtra() }
  let e = n.debugExtra!
  if let b = e.block { return BridgedBasicBlock(b) }
  let b = m.makeBlock()
  nsilBlock(b).isDebugReconstruction = true
  nsilBlock(b).parent = f
  let value = d.operand(0), type = value.getType()
  let addressOnly = isAddressOnly(type, f)
  var result: SwiftObject
  if value.getKind() == .Undef {
    result = value.obj
    if !addressOnly { n.flags[NsilBit.deref] = false }
    _ = m.addArgument(b, at: 0, type, .None, isFunctionArgument: false)
  } else if n.flags[NsilBit.deref] {
    result = m.addArgument(b, at: 0, type.getAddressType(), .None, isFunctionArgument: false)
    if !addressOnly {
      let load = m.makeInst(.loadInst, n.nsilLocation, operands: [result], type: type.getObjectType())
      m.insert(load, in: b, before: nil)
      result = load
      n.flags[NsilBit.deref] = false
    }
  } else {
    result = m.addArgument(b, at: 0, type, .None, isFunctionArgument: false)
  }
  m.insert(m.makeInst(.returnInst, n.nsilLocation, operands: [result]), in: b, before: nil)
  e.block = b
  return BridgedBasicBlock(b)
}

private func replaceArgument(_ m: NsilModule, _ b: SwiftObject, _ i: Int, _ t: BridgedType) -> SwiftObject {
  m.deletedValues.append(nsilBlock(b).nsilArguments.remove(at: i))
  return m.addArgument(b, at: i, t, .None, isFunctionArgument: false)
}

func nsilPrependDeref(_ d: BridgedInstruction, _ i: Int) {
  let n = d.node, m = n.module!, f = n.function!
  guard let b = n.debugExtra?.block else { n.flags[NsilBit.deref] = true; return }
  if d.operand(i).getKind() == .Undef { return }
  let old = nsilBlock(b).nsilArguments[i], type = BridgedValue(obj: old).getType()
  if isAddressOnly(type, f) { nsilKillOperand(d, i, BridgedType()); return }
  let load = m.makeInst(.loadInst, n.nsilLocation, operands: [], type: type.getObjectType())
  m.insert(load, in: b, before: nsilBlock(b).first)
  nsilReplaceUses(old, with: load)
  let new = replaceArgument(m, b, i, type.getAddressType())
  m.setOperands(load, [new], typeDependent: [])
}

func nsilStripDeref(_ d: BridgedInstruction, _ i: Int) {
  let n = d.node, m = n.module!, f = n.function!
  if d.operand(i).getKind() == .Undef { return }
  guard let b = n.debugExtra?.block else { n.flags[NsilBit.deref] = false; return }
  // Loads of the operand become the value; other users of the address lose it.
  let old = nsilBlock(b).nsilArguments[i], type = BridgedValue(obj: old).getType()
  let undef = nsilUndef(f.getAs(NsilFunctionNode.self), type)
  var loads: [SwiftObject] = []
  while let u = old.getAs(NsilValueNode.self).firstUse {
    if nsilInst(u.pointee.user).nsilKind == .loadInst { loads.append(u.pointee.user) }
    u.unlink()
    u.link(to: undef)
  }
  // Without a load nothing of the operand is left.
  if loads.isEmpty { nsilKillOperand(d, i, BridgedType()); return }
  let new = replaceArgument(m, b, i, type.getObjectType())
  for l in loads {
    nsilReplaceUses(l, with: new)
    m.eraseInst(l)
  }
}

func nsilKillOperand(_ d: BridgedInstruction, _ i: Int, _ type: BridgedType) {
  let n = d.node, f = n.function!, value = d.operand(i), op = n.nsilOperands! + i
  func set(_ t: BridgedType) { op.unlink(); op.link(to: nsilUndef(f.getAs(NsilFunctionNode.self), t)) }
  if let b = n.debugExtra?.block {
    let a = nsilBlock(b).nsilArguments[i], t = BridgedValue(obj: a).getType()
    nsilReplaceUses(a, with: nsilUndef(f.getAs(NsilFunctionNode.self), t))
    set(t)
    return
  }
  if value.getKind() == .Undef { return }
  var t = type.isNull() ? value.getType() : type
  if type.isNull(), t.ast.isBox() { t = BridgedType.getBoxFieldType(t.getCanType(), 0, BridgedFunction(obj: f)) }
  let addressOnly = isAddressOnly(t, f)
  set(addressOnly ? t.getAddressType() : t.getObjectType())
  if !addressOnly { n.flags[NsilBit.deref] = false }
}

// MARK: - Salvaging

private func debugUse(of v: SwiftObject) -> UnsafeMutablePointer<NsilOperand>? {
  let n = v.getAs(NsilValueNode.self)
  var u = n.hadDebugUse ? n.firstUse : nil
  while let p = u {
    if nsilInst(p.pointee.user).nsilKind == .debugValueInst { return p }
    u = p.pointee.nextUse
  }
  return nil
}

private func killDebugUses(_ v: SwiftObject) {
  while let u = debugUse(of: v) {
    let o = BridgedOperand(op: u)
    nsilKillOperand(o.getUser(), o.index, BridgedType())
  }
}

private func repointDebugUses(_ v: SwiftObject, to new: SwiftObject) {
  while let u = debugUse(of: v) { u.unlink(); u.link(to: new) }
}

/// Computes `v`, an operand of a debug_value, inside its block with `make`, which gets
/// the values that stand for `inputs` there.
private func moveIntoBlock(_ use: UnsafeMutablePointer<NsilOperand>, _ inputs: [SwiftObject],
                           _ make: (NsilModule, NsilInstNode, [SwiftObject]) -> SwiftObject) {
  let user = use.pointee.user, d = BridgedInstruction(user), n = d.node, m = n.module!
  let index = BridgedOperand(op: use).index, count = Int(n.numOperands)
  // DebugValueInst::MaxOperands
  if count - 1 + inputs.count > 16 { nsilKillOperand(d, index, BridgedType()); return }
  let b = nsilReconstructionBlock(d).obj
  var operands: [SwiftObject] = []
  for i in 0 ..< count { operands.append(n.nsilOperands![i].value!) }

  let old = nsilBlock(b).nsilArguments[index]
  var values: [SwiftObject] = []
  if let first = inputs.first {
    // The first input takes the place of the operand, the others follow at the end.
    nsilBlock(b).nsilArguments.remove(at: index)
    values.append(m.addArgument(b, at: index, BridgedValue(obj: first).getType(), .None, isFunctionArgument: false))
    operands[index] = first
    for v in inputs.dropFirst() {
      if let i = operands.firstIndex(of: v) { values.append(nsilBlock(b).nsilArguments[i]); continue }
      values.append(m.addArgument(b, at: .max, BridgedValue(obj: v).getType(), .None, isFunctionArgument: false))
      operands.append(v)
    }
  } else {
    nsilBlock(b).nsilArguments.remove(at: index)
    operands.remove(at: index)
  }
  let new = make(m, n, values)
  m.insert(new, in: b, before: nsilBlock(b).first)
  nsilReplaceUses(old, with: new)
  m.deletedValues.append(old)
  m.setOperands(user, operands, typeDependent: [])
}

private func cloneIntoBlocks(_ i: BridgedInstruction) {
  let n = i.node
  while let u = debugUse(of: i.obj) {
    let inputs = (0 ..< Int(n.numOperands - n.numTypeDependent)).map { i.operand($0).obj }
    var unique: [SwiftObject] = []
    for v in inputs where !unique.contains(v) { unique.append(v) }
    moveIntoBlock(u, unique) { m, _, values in
      let c = NsilInstCloner(m)
      c.definesArchetypes = false
      for (v, w) in zip(unique, values) { c.values[v] = w }
      let new = c.clone(i.obj)
      if new.getAs(NsilValueNode.self).nodeKind == .singleValueInstruction { new.getAs(NsilOwnedValueNode.self).storedOwnership = .None }
      return new
    }
  }
}

/// Leaves out what a variable has in common with its instruction (getVarInfo in
/// nsil_inst_bridge.swift adds it again).
func nsilShortened(_ v: BridgedSILDebugVariable, _ l: NsilLocation, _ type: BridgedType) -> BridgedSILDebugVariable {
  var v = v
  if let x = v.location, x.location.source == l.source, x.location.isFileName == l.isFileName { v.location = nil }
  if v.debugScope.scope == l.scope { v.debugScope = OptionalBridgedDebugScope(scope: nil) }
  if let t = v.type, t.getObjectType().opaqueValue == type.getObjectType().opaqueValue, v.fragments.isEmpty { v.type = nil }
  return v
}

/// A pack's variable is described by the elements that were stored into the pack: a tuple
/// in parts, or for a pack of one element the element.
private func transferToElement(_ set: BridgedInstruction) {
  let index = set.operand(1), pack = set.operand(2), m = set.node.module!
  guard index.getKind() == .SingleValueInstruction, BridgedInstruction(index.obj).kind == .scalarPackIndexInst,
        pack.getKind() == .SingleValueInstruction, BridgedInstruction(pack.obj).kind == .allocPackInst else { return }
  let type = pack.getType().ast.node, elements = type.children
  if elements.contains(where: { $0.isKind(.packExpansion) }) { return }
  let tuple = m.ast.tupleType(elements)
  var u = pack.obj.getAs(NsilValueNode.self).firstUse
  while let p = u {
    u = p.pointee.nextUse
    let d = nsilInst(p.pointee.user)
    guard d.nsilKind == .debugValueInst, d.debugExtra?.block == nil else { continue }
    var v = d.debugExtra?.variable ?? BridgedSILDebugVariable()
    v.type = BridgedType(elements.count == 1 ? elements[0] : tuple)
    if elements.count > 1 {
      let part = "op_tuple_fragment:$" + nsilDescribe(tuple) + ":" + String(BridgedInstruction(index.obj).node.small)
      v.fragments.append(part._withBridgedStringRef { m.ast.intern($0).str() })
    }
    let e = NsilDebugExtra()
    e.variable = nsilShortened(v, d.nsilLocation, set.operand(0).getType())
    let n = m.makeInst(.debugValueInst, d.nsilLocation, operands: [set.operand(0).obj], extra: e)
    nsilInst(n).nsilPayload = d.nsilPayload
    nsilInst(n).flags[NsilBit.deref] = d.flags[NsilBit.deref]
    m.insert(n, in: set.node.parent!, before: set.obj)
  }
}

/// A variable that lived in memory is described by the last value stored there.
private func transferToStore(_ carrier: BridgedInstruction, _ store: BridgedInstruction) {
  let n = carrier.node, m = n.module!
  let isDebugValue = n.nsilKind == .debugValueInst
  var variable = n.debugExtra?.variable
  if variable == nil && !isDebugValue { return }
  if variable != nil { variable = isDebugValue ? carrier.DebugValue_getVarInfo() : carrier.AllocStack_getVarInfo() }
  if isDebugValue && n.numOperands > 1 { return }
  var l = store.node.nsilLocation
  l.scope = n.nsilLocation.scope
  let e = NsilDebugExtra()
  e.variable = variable.map { nsilShortened($0, l, store.operand(0).getType()) }
  let d = m.makeInst(.debugValueInst, l, operands: [store.operand(0).obj], extra: e)
  nsilInst(d).nsilPayload = n.nsilPayload
  m.insert(d, in: store.node.parent!, before: store.obj)
  if isDebugValue, let b = n.debugExtra?.block {
    let c = NsilInstCloner(m)
    c.function = n.function!.getAs(NsilFunctionNode.self)
    e.block = c.cloneReconstruction(b)
    nsilStripDeref(BridgedInstruction(d), 0)
  }
}

/// Before `i` is erased: rewrites the debug_values that use it.
func nsilSalvageDebugInfo(_ i: BridgedInstruction) {
  let n = i.node
  if n.function == nil || nsilBlock(n.parent!).isDebugReconstruction { return }
  switch i.kind {
  case .allocStackInst, .allocPackInst:
    while let u = debugUse(of: i.obj) { n.module!.eraseInst(u.pointee.user) }
    return
  case .storeInst, .storeBorrowInst:
    let dest = i.operand(1)
    let isAllocation = dest.getKind() == .SingleValueInstruction && BridgedInstruction(dest.obj).kind == .allocStackInst
    if isAllocation {
      transferToStore(BridgedInstruction(dest.obj), i)
    }
    var carriers: [SwiftObject] = []
    for v in (isAllocation ? [dest.obj] : []) + (i.kind == .storeInst ? [] : [i.obj]) {
      let n = v.getAs(NsilValueNode.self)
      var u = n.hadDebugUse ? n.firstUse : nil
      while let p = u {
        if nsilInst(p.pointee.user).nsilKind == .debugValueInst { carriers.append(p.pointee.user) }
        u = p.pointee.nextUse
      }
    }
    for c in carriers { transferToStore(BridgedInstruction(c), i) }
    return
  case .packElementSetInst: transferToElement(i); return
  case .destructureStructInst, .destructureTupleInst:
    let kind: NsilInstKind = i.kind == .destructureStructInst ? .structExtractInst : .tupleExtractInst
    for (index, r) in n.extra!.results.enumerated() {
      let type = BridgedValue(obj: r).getType()
      while let u = debugUse(of: r) {
        moveIntoBlock(u, [i.operand(0).obj]) { m, d, values in
          let x = m.makeInst(kind, d.nsilLocation, operands: values, type: type)
          nsilInst(x).small = Int32(index)
          return x
        }
      }
    }
    return
  default: break
  }
  if i.kind.category == .multiple { for r in n.extra!.results { killDebugUses(r) }; return }
  if i.kind.category != .single || debugUse(of: i.obj) == nil { return }
  if n.numTypeDependent > 0 { killDebugUses(i.obj); return }
  switch i.kind {
  case .copyValueInst, .moveValueInst, .beginBorrowInst, .beginAccessInst, .markUnresolvedNonCopyableValueInst:
    repointDebugUses(i.obj, to: i.operand(0).obj)
  case .structInst, .tupleInst, .enumInst, .integerLiteralInst, .floatLiteralInst, .structExtractInst,
       .tupleExtractInst, .uncheckedEnumDataInst, .addressToPointerInst, .pointerToAddressInst, .upcastInst,
       .uncheckedRefCastInst, .convertEscapeToNoEscapeInst, .convertFunctionInst, .thinToThickFunctionInst,
       .uncheckedInPlaceEnumDataAddrInst, .structElementAddrInst, .tupleElementAddrInst, .refElementAddrInst,
       .vectorBaseAddrInst, .refTailAddrInst, .indexAddrInst, .indexRawPointerInst, .functionRefInst:
    cloneIntoBlocks(i)
  case .globalAddrInst:
    if n.numOperands == 0 { cloneIntoBlocks(i) } else { killDebugUses(i.obj) }
  case .builtinInst:
    switch i.BuiltinInst_getID() {
    case .AssumeNonNegative, .AssumeAlignment: repointDebugUses(i.obj, to: i.operand(0).obj)
    case .None: killDebugUses(i.obj)
    case let id: if id.isReadNone { cloneIntoBlocks(i) } else { killDebugUses(i.obj) }
    }
  default: killDebugUses(i.obj)
  }
}
