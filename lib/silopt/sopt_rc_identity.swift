// Which values count the same references (lib/SILOptimizer/Analysis/RCIdentityAnalysis.cpp):
// a retain of one can be paired with a release of the other. For functions without ownership.

struct SoptRCIdentity {
  private let function: Function
  private let dominators: SoptDomTree
  private var roots: [ObjectIdentifier: Value] = [:]

  init(_ f: Function, _ c: FunctionPassContext) {
    function = f
    dominators = BridgedPassContext(c._bridged).manager.dominators(f)
  }

  /// The value that `v` was made from, as far as counting goes.
  mutating func root(of v: Value) -> Value {
    if let r = roots[ObjectIdentifier(v)] { return r }
    var x = v
    var phis: Set<ObjectIdentifier> = []
    while true {
      if let y = roots[ObjectIdentifier(x)] { x = y; break }
      if let y = operand(of: x) { x = y; continue }
      guard let phi = Phi(x), phis.insert(ObjectIdentifier(x)).inserted, let y = common(phi) else { break }
      x = y
    }
    roots[ObjectIdentifier(v)] = x
    return x
  }

  /// One step: through casts, and into and out of aggregates that count one thing.
  private func operand(of v: Value) -> Value? {
    if let a = v as? Argument { return operand(of: a) }
    guard let i = v as? SingleValueInstruction else { return nil }
    switch i.bridged.kind {
    case .upcastInst, .uncheckedRefCastInst, .initExistentialRefInst, .openExistentialRefInst,
         .refToBridgeObjectInst, .bridgeObjectToRefInst, .convertFunctionInst, .endInitLetRefInst:
      return i.operands[0].value
    case .unconditionalCheckedCastInst:
      let from = i.operands[0].value
      return from.type.isClass && i.type.isClass ? from : nil
    case .structExtractInst:
      let s = unsafeDowncast(i, to: StructExtractInst.self)
      let t = s.struct.type
      if t.isMoveOnly || !isNonTrivial(i.type) { return nil }
      guard let fields = t.getNominalFields(in: function) else { return nil }
      for (k, f) in fields.enumerated() where k != s.fieldIndex && isNonTrivial(f) { return nil }
      return s.struct
    case .tupleExtractInst:
      let s = unsafeDowncast(i, to: TupleExtractInst.self)
      if !isNonTrivial(i.type) { return nil }
      for (k, e) in s.tuple.type.tupleElements.enumerated() where k != s.fieldIndex && isNonTrivial(e) { return nil }
      return s.tuple
    case .structInst, .tupleInst:
      if i.type.isValueTypeWithDeinit { return nil }
      var only: Value? = nil
      for o in i.operands where isNonTrivial(o.value.type) {
        if only != nil { return nil }
        only = o.value
      }
      return only
    case .uncheckedEnumDataInst:
      let e = i.operands[0].value
      return e.type.isValueTypeWithDeinit ? nil : e
    case .enumInst:
      return i.type.isValueTypeWithDeinit ? nil : i.operands.first?.value
    default:
      return nil
    }
  }

  private func operand(of a: Argument) -> Value? {
    if a is FunctionArgument { return nil }
    guard let p = a.parentBlock.singlePredecessor else { return nil }
    let t = p.terminator
    if let br = t as? BranchInst { return br.operands[a.index].value }
    if let s = t as? SwitchEnumInst { return s.enumOp.type.isValueTypeWithDeinit ? nil : s.enumOp }
    if let c = t as? CheckedCastBranchInst, c.successBlock == a.parentBlock, c.source.type.isClass, a.type.isClass { return c.source }
    return nil
  }

  private func isNonTrivial(_ t: Type) -> Bool { !t.isTrivial(in: function) }

  /// What all values that come into the phi are the same as. An enum without a payload
  /// counts nothing, so it is the same as the enum that is known to have no payload there.
  private func common(_ phi: Phi) -> Value? {
    let b = phi.value.parentBlock
    var incoming: [(from: BasicBlock, value: Value)] = []
    for p in b.predecessors {
      guard let br = p.terminator as? BranchInst else { return nil }
      incoming.append((p, br.operands[phi.value.index].value))
    }
    if incoming.count < 2 { return nil }
    if let first = operand(of: incoming[0].value),
       incoming.allSatisfy({ operand(of: $0.value).map { $0 == first } ?? false }) { return first }

    var empty: [BasicBlock] = []
    var first: Value? = nil
    for (p, v) in incoming {
      if let e = v as? EnumInst, e.payload == nil { empty.append(p); continue }
      var x = v
      while let y = operand(of: x) { x = y }
      if let f = first { if f != x { return nil }; continue }
      let from = x.parentBlock
      if from == b || !dominators.dominates(from.bridged, b.bridged) { return nil }
      first = x
    }
    guard let first else { return nil }
    if empty.isEmpty { return first }
    if !first.type.isEnum { return nil }
    for p in empty where !isWithoutPayload(first, in: p) { return nil }
    return first
  }

  /// Whether a switch on `v` that dominates the block has chosen a case without a payload.
  private func isWithoutPayload(_ v: Value, in block: BasicBlock) -> Bool {
    let top = v.parentBlock
    if block == top || !dominators.dominates(top.bridged, block.bridged) { return false }
    var b = block
    while b != top {
      if let s = b.singlePredecessor?.terminator as? SwitchEnumInst, s.enumOp == v, let k = s.getUniqueCase(forSuccessor: b),
         let cases = v.type.getEnumCases(in: function) {
        for c in cases where c.index == k { return c.payload == nil }
        return false
      }
      guard let p = dominators.parent(of: b.bridged) else { return false }
      b = BridgedBasicBlock(p).block
    }
    return false
  }
}
