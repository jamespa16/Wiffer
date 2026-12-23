// "mandatory-arc-opts": copies whose value takes over where the lifetime of the original ends, and
// moves that change nothing (lib/SILOptimizer/SemanticARC with only the mandatory part:
// tryJoiningCopyValueLiveRangeWithOperand in CopyValueOpts.cpp, RedundantMoveValueElimination.cpp).

/// Values, each once; the last one added comes first.
private struct SoptValueStack {
  private var all: [Value?] = [], index: [HashableValue: Int] = [:]
  mutating func insert(_ v: Value) {
    if index[v.hashable] != nil { return }
    index[v.hashable] = all.count
    all.append(v)
  }
  mutating func remove(_ v: Value) { if let k = index.removeValue(forKey: v.hashable) { all[k] = nil } }
  mutating func pop() -> Value? {
    while let v = all.popLast() { if let v { index[v.hashable] = nil; return v } }
    return nil
  }
  func contains(_ v: Value) -> Bool { index[v.hashable] != nil }
}

private struct SoptJoiner {
  let f: Function
  let c: FunctionPassContext
  private var work = SoptValueStack(), visited = SoptValueStack()
  private(set) var isChanged = false

  init(_ f: Function, _ c: FunctionPassContext) { self.f = f; self.c = c }

  mutating func run() {
    for b in f.blocks {
      for i in b.instructions {
        switch i {
        case is CopyValueInst, is BeginBorrowInst, is LoadInst, is MoveValueInst, is UncheckedOwnershipConversionInst:
          work.insert(i as! SingleValueInstruction)
        default: break
        }
      }
    }
    let debug = f.soptPreservesDebugInfo(c)
    while let v = work.pop() {
      if visited.contains(v) { continue }
      visited.insert(v)
      if let i = v.definingInstruction, i.soptIsTriviallyDead(preservingDebugInfo: debug) {
        for r in i.results { for u in Array(r.uses) where u.instruction is DebugValueInst { erase(u.instruction) } }
        erase(i)
      } else if let x = v as? CopyValueInst { _ = join(x) }
      else if let m = v as? MoveValueInst, isRedundant(m) { replace(m, with: m.operand.value) }
    }
  }

  private mutating func erase(_ i: Instruction) {
    for r in i.results { work.remove(r); visited.remove(r) }
    c.erase(instruction: i, salvageDebugInfo: false)
    // What didn't work before may now.
    while let v = visited.pop() { work.insert(v) }
    isChanged = true
  }
  private mutating func replace(_ i: SingleValueInstruction, with v: Value) {
    work.insert(v)
    for u in i.uses { for r in u.instruction.results { work.insert(r) } }
    i.uses.replaceAll(with: v, c)
    for o in i.operands { work.insert(o.value) }
    erase(i)
  }

  // MARK: Copies

  private func singleConsumingUse(_ v: Value) -> Operand? {
    var found: Operand? = nil
    for u in v.uses where u.endsLifetime {
      if found != nil { return nil }
      found = u
    }
    return found
  }

  private mutating func join(_ x: CopyValueInst, _ destroy: DestroyValueInst) -> Bool {
    let v = x.fromValue
    erase(destroy)
    replace(x, with: v)
    return true
  }

  /// True if the copy is gone: the original isn't destroyed any more, and has the copy's uses.
  private mutating func join(_ x: CopyValueInst) -> Bool {
    let v = x.fromValue
    if v.ownership != .owned { return false }
    let end = singleConsumingUse(x)
    if let d = singleConsumingUse(v)?.instruction as? DestroyValueInst, let end {
      // The copy lives until the function returns.
      let b = end.instruction.parentBlock
      if end.instruction is ReturnInst || b.terminator is ReturnInst && b != d.parentBlock { return join(x, d) }
      if d.parentBlock == b && canJoin(x, d, end) { return join(x, d) }
    }
    for u in v.uses where u.endsLifetime {
      guard let d = u.instruction as? DestroyValueInst, d.parentBlock == x.parentBlock else { continue }
      // With several ends the copy is used after this block.
      guard let end, end.instruction.parentBlock == x.parentBlock else { return join(x, d) }
      if canJoin(x, d, end) { return join(x, d) }
    }
    return false
  }

  /// The copy's lifetime ends in the block of the destroy. If that is before it, what the copy is
  /// forwarded to has to live on after it, and nothing in between may use the original.
  private func canJoin(_ x: CopyValueInst, _ d: DestroyValueInst, _ end: Operand) -> Bool {
    let v = x.fromValue
    if x.bridged.findPointerEscape() || v.bridged.findPointerEscape() { return false }
    guard let between = instructions(from: end.instruction, to: d) else { return true }
    if between.contains(where: { $0.isDeinitBarrier(c.calleeAnalysis) }) { return false }
    let known = Set(between.map { SwiftObject($0) })

    /// The value that takes it over, if the use forwards it.
    func forwarded(_ u: Operand) -> Value? {
      if u.isTypeDependent { return nil }
      switch u.ownership {
      case .forwardingUnowned, .forwardingConsume, .guaranteedForwarding: return u.instruction as? SingleValueInstruction
      default: return nil
      }
    }
    var last = end
    while let w = forwarded(last), let next = singleConsumingUse(w), known.contains(SwiftObject(next.instruction)) { last = next }
    // Here `last` is before the destroy.
    guard let w = forwarded(last) else { return false }
    if let next = singleConsumingUse(w)?.instruction, next.parentBlock == d.parentBlock, instructions(from: d, to: next) == nil { return false }

    for u in v.uses {
      let i = u.instruction
      if i == d { continue }
      if known.contains(SwiftObject(i)) || i == end.instruction { return false }
      // A borrow may end there.
      var isFine = true
      if let b = i as? BeginBorrowInst {
        let ends = b.uses.filter { $0.endsLifetime }
        isFine = !ends.isEmpty && !ends.contains { known.contains(SwiftObject($0.instruction)) }
      } else if let b = BorrowingInstruction(i), b.scopedValue != nil {
        isFine = b.visitScopeEndingOperands(c) { known.contains(SwiftObject($0.instruction)) ? .abortWalk : .continueWalk } == .continueWalk
      }
      if !isFine { return false }
    }
    return true
  }

  /// What is between two instructions of a block; nil if the second doesn't come later.
  private func instructions(from i: Instruction, to end: Instruction) -> [Instruction]? {
    var all: [Instruction] = [], next = i.next
    while let n = next {
      if n == end { return all }
      all.append(n)
      next = n.next
    }
    return nil
  }

  // MARK: Moves

  /// The new lifetime says nothing that the old one didn't.
  private func isRedundant(_ m: MoveValueInst) -> Bool {
    let v = m.operand.value
    if v.ownership != .owned || m.isLexical != v.isLexical { return false }
    let isPhi = Phi(v) != nil
    if !isPhi && v.uses.singleUse?.instruction == m { return true }
    let escapes = v.bridged.findPointerEscape()
    if !escapes && singleConsumingUse(v)?.instruction == m { return true }
    return m.bridged.findPointerEscape() == escapes
  }
}

let soptMandatoryARC = FunctionPass(name: "mandatory-arc-opts") { (f: Function, c: FunctionPassContext) in
  if !f.hasOwnership { return }
  var j = SoptJoiner(f, c)
  j.run()
  if j.isChanged { updateGuaranteedPhis(in: f, c) }
}
