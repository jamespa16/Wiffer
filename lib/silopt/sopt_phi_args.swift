// redundant-phi-elimination and phi-expansion
// (lib/SILOptimizer/Transforms/PhiArgumentOptimizations.cpp).

/// Two arguments of a block that always have the same value become one, also when they go
/// around a loop, such as two counters that start alike and count alike.
let soptRedundantPhis = FunctionPass(name: "redundant-phi-elimination") { (f: Function, c: FunctionPassContext) in
  for b in f.blocks where b.arguments.count > 1 && Phi(b.arguments[0]) != nil { removeRedundant(in: b, c) }
}

/// A struct that is passed on through phis, but of which only one field is read, is passed
/// on as that field.
let soptPhiExpansion = FunctionPass(name: "phi-expansion") { (f: Function, c: FunctionPassContext) in
  for b in f.blocks {
    for i in 0 ..< b.arguments.count where Phi(b.arguments[i]) != nil {
      // Again for a struct in a struct.
      while expand(b.arguments[i], c) {}
    }
  }
}

// MARK: - The same value twice

private func removeRedundant(in b: BasicBlock, _ c: FunctionPassContext) {
  // Few blocks have so many arguments; comparing all pairs would be quadratic.
  var pairs = 48, first = 0
  while first < b.arguments.count {
    var second = first + 1
    while second < b.arguments.count {
      if pairs == 0 { return }
      pairs -= 1
      let x = b.arguments[first], y = b.arguments[second]
      // Making one of two owned phis would need a copy that may stay.
      if x.ownership == .owned && y.ownership == .owned || !areEqual(x, y) { second += 1; continue }
      if x.ownership == .owned {
        x.uses.replaceAll(with: y, c)
        eraseUnused(x, c)
      } else {
        y.uses.replaceAll(with: x, c)
        eraseUnused(y, c)
      }
    }
    first += 1
  }
}

private func eraseUnused(_ a: Argument, _ c: FunctionPassContext) {
  guard let phi = Phi(a) else { return }
  if a.ownership == .owned {
    for o in Array(phi.incomingOperands) where o.endsLifetime {
      Builder(before: o.instruction, c).createDestroyValue(operand: o.value)
    }
  }
  erasePhiArgument(phi: phi, c)
}

/// Whether two values are equal wherever both are there. Around a loop: they are, if they are
/// equal at its start and what a round makes of equal values is equal.
private func areEqual(_ x: Value, _ y: Value) -> Bool {
  var pairs: [(x: Value, y: Value)] = [(x, y)], next = 0
  func add(_ x: Value, _ y: Value) {
    if x == y || pairs.contains(where: { $0.x == x && $0.y == y }) { return }
    pairs.append((x, y))
  }
  while next < pairs.count {
    if pairs.count > 16 { return false }
    let (x, y) = pairs[next]
    next += 1
    if let a = x as? Argument {
      guard let b = y as? Argument, a.parentBlock == b.parentBlock, a.type == b.type,
            a.ownership != .guaranteed, b.ownership != .guaranteed,
            let p = Phi(a), let q = Phi(b) else { return false }
      for (v, w) in zip(p.incomingValues, q.incomingValues) { add(v, w) }
      continue
    }
    guard let i = x as? SingleValueInstruction, let j = y as? SingleValueInstruction,
          i.bridged.getMemBehavior() == .None, !allocates(i),
          nsilIsIdentical(i.bridged, j.bridged, ignoringOperands: true) else { return false }
    for (v, w) in zip(i.operands, j.operands) { add(v.value, w.value) }
  }
  return true
}

/// Two allocations are two objects, though neither has a side effect.
private func allocates(_ i: SingleValueInstruction) -> Bool {
  switch i.bridged.kind {
  case .allocStackInst, .allocPackInst, .allocBoxInst, .allocRefInst, .allocRefDynamicInst, .allocExistentialBoxInst: return true
  default: return false
  }
}

// MARK: - One field of a struct

private func expand(_ start: Argument, _ c: FunctionPassContext) -> Bool {
  if !start.type.isStruct { return false }
  // Upstream has no limit; without one, a long chain of phis is walked again from each.
  let limit = 128
  var phis = [start], next = 0, seen: Set<SwiftObject> = [start.bridged.obj]
  var extract: StructExtractInst? = nil
  while next < phis.count {
    if phis.count > limit { return false }
    for u in phis[next].uses {
      switch u.instruction {
      case is DebugValueInst: break
      case let e as StructExtractInst:
        if let extract, extract.fieldIndex != e.fieldIndex { return false }
        extract = e
      case let br as BranchInst:
        let a = br.getArgument(for: u)
        if seen.insert(a.bridged.obj).inserted { phis.append(a) }
      default: return false
      }
    }
    next += 1
  }
  guard let extract else { return false }
  let field = extract.fieldIndex, type = extract.type, whole = start.type, location = extract.location
  let function = start.parentBlock.parentFunction
  guard let fields = whole.getNominalFields(in: function) else { return false }

  for old in phis {
    let new = old.parentBlock.replacePhiArgumentAndReplaceAllUses(at: old.index, type: type, ownership: old.ownership, c)
    var described: Set<SwiftObject> = []
    let users = Array(new.uses.map { $0.instruction })
    for user in users {
      switch user {
      case let d as DebugValueInst:
        if !described.insert(d.bridged.obj).inserted { break }
        // The debugger gets the field, and nothing for the others.
        let values = (0 ..< fields.count).map { $0 == field ? new as Value : Undef.get(type: fields[$0], c) }
        let s = Builder(before: d, c).createStruct(type: whole, elements: values)
        // One that describes a variable by several values can have this one twice. Both change
        // now: salvaging makes new operands, and `u` of the second would be gone.
        for o in d.operands where o.value == new { o.set(to: s, c) }
        c.erase(instruction: s, salvageDebugInfo: true)
      case let e as StructExtractInst:
        e.uses.replaceAll(with: new, c)
        c.erase(instruction: e)
      default: break
      }
    }
    for o in Array(Phi(new)!.incomingOperands) where o.value.type != type {
      let e = Builder(before: o.instruction, location: location, c).createStructExtract(struct: o.value, fieldIndex: field)
      o.set(to: e, c)
    }
  }
  return true
}
