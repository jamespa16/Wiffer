// One noncopyable value that is owned: loaded from a variable, or marked itself. Its copies
// become the value, if each way through the function consumes it once
// (lib/SILOptimizer/Mandatory/MoveOnlyObjectCheckerUtils.cpp and OSSACanonicalizeOwned.cpp).

struct SoptMovedValue {
  let def: SingleValueInstruction
  let c: FunctionPassContext
  private var copies: [CopyValueInst] = []
  private(set) var destroys: [Instruction] = []
  private var debugUses: [Instruction] = []
  private var used: [Instruction] = []
  /// What consumes the value, but for destroy_values.
  private(set) var consuming: [Instruction] = []
  private(set) var needCopy: [Instruction] = []
  /// An instruction that consumes the value more than once, or also uses it.
  private(set) var consumesTwice: Instruction? = nil, consumesAndUses: Instruction? = nil
  private var liveness = SoptPartLiveness(count: 1)

  init(_ d: SingleValueInstruction, _ context: FunctionPassContext) { def = d; c = context }

  /// False if there is a use that isn't known.
  mutating func analyze() -> Bool {
    if !removeCopiesOfBorrows() || !findUses() { return false }
    let one = SoptParts(count: 1, 0 ..< 1)
    liveness.define(def, one)
    for i in used { liveness.use(i, one, ending: false) }
    for i in consuming { liveness.use(i, one, ending: true) }
    needCopy = consuming.filter { liveness.isAlive(after: $0, one) }
    return true
  }

  /// A copy of a borrowed value, or of a part of it, for something that only looks at the copy.
  private func removeCopiesOfBorrows() -> Bool {
    var work: [BeginBorrowInst] = []
    for u in def.uses {
      if let b = u.instruction as? BeginBorrowInst { work.append(b) }
      if let x = u.instruction as? CopyValueInst { for y in x.uses { if let b = y.instruction as? BeginBorrowInst { work.append(b) } } }
    }
    for b in work {
      var values: [Value] = [b], copies: [CopyValueInst] = [], ends: [Instruction] = [], others = false
      while let v = values.popLast() {
        for u in v.uses {
          switch u.instruction {
          case let x as CopyValueInst: if x.type.isMoveOnly { copies.append(x) } else { others = true }
          case let e as EndBorrowInst: ends.append(e)
          case is DebugValueInst: break
          default:
            others = true
            if u.ownership == .guaranteedForwarding { for r in u.instruction.results where r.ownership == .guaranteed { values.append(r) } }
          }
        }
      }
      if copies.isEmpty { continue }
      if !others {
        // Nothing else needs the borrow.
        for x in copies { x.operand.set(to: b.operand.value, c) }
        for e in ends { c.erase(instruction: e) }
        b.uses.replaceAll(with: b.operand.value, c)
        c.erase(instruction: b)
        continue
      }
      for x in copies {
        // Consuming a part would take the value apart.
        let uses = x.uses.ignoreDebugUses
        if uses.contains(where: { $0.endsLifetime && !($0.instruction is DestroyValueInst) }) {
          if x.operand.value == b { x.operand.set(to: b.operand.value, c); continue }
          return false
        }
        for d in Array(x.uses.users(ofType: DestroyValueInst.self)) { c.erase(instruction: d) }
        x.replace(with: x.operand.value, c)
      }
    }
    return true
  }

  private mutating func findUses() -> Bool {
    var work: [Value] = [def], operands: [SwiftObject: (consuming: Int, using: Int)] = [:]
    while let v = work.popLast() {
      for u in v.uses {
        let i = u.instruction
        if let x = i as? CopyValueInst { copies.append(x); work.append(x); continue }
        // What depends on the value doesn't use it.
        if let d = i as? MarkDependenceInst, d.baseOperand == u { used.append(i); continue }
        switch u.ownership {
        case .nonUse: break
        case .debugUse: debugUses.append(i)
        case .forwardingUnowned, .pointerEscape, .bitwiseEscape, .reborrow: return false
        case .trivialUse, .instantaneousUse, .unownedInstantaneousUse, .guaranteedForwarding, .endBorrow:
          used.append(i)
          operands[SwiftObject(i), default: (0, 0)].using += 1
        case .forwardingConsume, .destroyingConsume:
          if i is DestroyValueInst { destroys.append(i); continue }
          consuming.append(i)
          operands[SwiftObject(i), default: (0, 0)].consuming += 1
        case .borrow:
          guard let b = BorrowingInstruction(i) else { return false }
          used.append(i)
          var ends: [Instruction] = []
          if b.visitScopeEndingOperands(c, visitor: { ends.append($0.instruction); return .continueWalk }) == .abortWalk { return false }
          used += ends
        case .interiorPointer, .anyInteriorPointer:
          var w = SoptAddressUses(context: c)
          used.append(i)
          for r in i.results where r.type.isAddress { if !w.visit(r) { return false } }
          used += w.users
        }
      }
    }
    for i in consuming {
      let n = operands[SwiftObject(i)]!
      if n.consuming > 1 { consumesTwice = i } else if n.using > 0 { consumesAndUses = i }
    }
    return true
  }

  func isUse(_ i: Instruction) -> Bool { liveness.use(i, 0) != .none }

  /// All copies go. Where nothing consumes the value, it is destroyed as late as before.
  mutating func rewrite() {
    let one = SoptParts(count: 1, 0 ..< 1)
    var isDestroy = Set(destroys.map { SwiftObject($0) })
    liveness.extendToEnds(destroys.map { ($0, one, .destroy) } + consuming.map { ($0, one, .take) })
    let ends = liveness.boundary
    var kept: Set<SwiftObject> = [], merges: Set<SwiftObject> = []
    func destroy(before i: Instruction) {
      if isDestroy.contains(SwiftObject(i)), let d = i as? DestroyValueInst {
        kept.insert(SwiftObject(i))
        if d.destroyedValue != def { d.operand.set(to: def, c) }
        return
      }
      let isDeadEnd = c.deadEndBlocks.isDeadEnd(i.parentBlock)
      let d = Builder(before: i, location: i.location.asAutoGenerated, c).createDestroyValue(operand: def, isDeadEnd: isDeadEnd)
      kept.insert(SwiftObject(d))
      isDestroy.insert(SwiftObject(d))
    }
    for (i, _) in ends.lastUsers where liveness.use(i, 0) != .ending {
      if let n = i.next { destroy(before: n); continue }
      for b in i.parentBlock.successors where merges.insert(SwiftObject(b)).inserted { destroy(before: b.instructions.first!) }
    }
    for (b, _) in ends.edges where merges.insert(SwiftObject(b)).inserted { destroy(before: b.instructions.first!) }
    for (i, _) in ends.deadDefinitions { destroy(before: i.next!) }
    for i in debugUses where !liveness.isAlive(after: i, one) {
      if let n = i.next, kept.contains(SwiftObject(n)) { continue }
      c.erase(instruction: i)
    }
    for d in destroys where !kept.contains(SwiftObject(d)) { c.erase(instruction: d) }
    for x in copies { x.replace(with: def, c) }
  }
}
