// A noncopyable value of which only a part is consumed
// (lib/SILOptimizer/Mandatory/MoveOnlyBorrowToDestructureUtils.cpp). SILGen borrows the value,
// projects the part and copies that. Here the value is copied once, and that copy is taken apart
// as late as possible: where a part is consumed, or where ways meet that need different parts.
// What is left over is destroyed. The other uses borrow what there is at their place.

struct SoptTakingApart {
  private let root: SingleValueInstruction
  private let mark: MarkUnresolvedNonCopyableValueInst
  private let errors: SoptMoveErrors
  private let c: FunctionPassContext
  private var counts: SoptPartCounts
  private let total: Int
  private var liveness: SoptPartLiveness

  /// Which operands of an instruction use the value, in the order in which they were found.
  private var operands: [SwiftObject: [Int]] = [:], users: [Instruction] = []
  private var consuming: [Operand] = []
  private var needed: [SwiftObject: SoptParts] = [:]

  /// A value that is there, and how far it is from the root.
  private struct Held { let value: Value; let parts: Range<Int>; let depth: Int }
  /// What there is at the end of a block, for each part. Of a block that wasn't rewritten yet, at its beginning.
  private var available: [SwiftObject: [Held?]] = [:]
  private var order: [SwiftObject: Int] = [:]
  private var created: [Instruction] = [], phis: [Argument] = []
  private var wayBack: [(from: BasicBlock, to: BasicBlock, phis: [Argument])] = []

  private init(_ r: SingleValueInstruction, _ m: MarkUnresolvedNonCopyableValueInst, _ e: SoptMoveErrors, _ context: FunctionPassContext) {
    root = r; mark = m; errors = e; c = context
    counts = SoptPartCounts(r.parentFunction)
    total = counts.count(of: r)
    liveness = SoptPartLiveness(count: total)
  }

  /// False if something isn't understood. `always`: also if no part is consumed.
  static func run(_ r: SingleValueInstruction, _ m: MarkUnresolvedNonCopyableValueInst, _ e: SoptMoveErrors, _ c: FunctionPassContext, always: Bool = false) -> Bool {
    if r.type.bridged.nsilWithoutWrapper.type != r.type { return true }
    guard let borrows = borrows(of: r, throughCopies: !always) else { return false }
    if borrows.isEmpty || !always && !isPartConsumed(borrows) { return true }
    var x = Self(r, m, e, c)
    let before = e.count
    x.liveness.define(r, SoptParts(count: x.total, 0 ..< x.total))
    for b in borrows where !x.gather(b) { return false }
    x.checkConsumes()
    if e.count != before { return true }
    x.checkSameInstruction()
    if e.count != before { return true }
    if !x.rewrite() { return e.count != before }
    for b in borrows { x.erase(b) }
    return true
  }

  // MARK: What there is

  private static func borrows(of root: Value, throughCopies: Bool) -> [BeginBorrowInst]? {
    var r: [BeginBorrowInst] = [], work: [Value] = [root]
    while let v = work.popLast() {
      for u in v.uses where !u.isTypeDependent {
        let i = u.instruction
        switch u.ownership {
        case .forwardingUnowned, .pointerEscape:
          if let d = i as? MarkDependenceInst, d.baseOperand == u { continue }
          return nil
        case .forwardingConsume:
          if v.type.isMoveOnly && i.nsilAsApplySite == nil && !(i is TermInst) { work += Array(i.results) }
        case .borrow: if let b = i as? BeginBorrowInst { r.append(b) }
        default: if throughCopies, v == root, let x = i as? CopyValueInst { work.append(x) }
        }
      }
    }
    return r
  }

  private static func isPartConsumed(_ borrows: [BeginBorrowInst]) -> Bool {
    var work = borrows.map { b -> Value in b }
    while let v = work.popLast() {
      for u in v.uses {
        if let x = u.instruction as? CopyValueInst, x.type.isMoveOnly {
          if v.soptIsBorrowAccessorResult { continue }
          if x.uses.contains(where: { $0.endsLifetime && !($0.instruction is DestroyValueInst) }) { return true }
          work.append(x)
        } else if u.ownership == .guaranteedForwarding && !(u.instruction is TermInst) || u.instruction is BeginBorrowInst {
          work += Array(u.instruction.results)
        }
      }
    }
    return false
  }

  /// The values on the way from the root to `v`: the type, the parts, and which field, element or
  /// payload the next one is.
  private struct Node { let type: Type; let parts: Range<Int>; var next: Int }
  private mutating func nodes(to value: Value) -> [Node]? {
    var steps: [Int] = [], v = value
    while v != root {
      switch v.definingInstruction {
      case let i as SingleValueInstruction where i is BeginBorrowInst || i is CopyValueInst: v = i.operands[0].value
      case let d as MarkDependenceInst: v = d.value
      case let s as StructExtractInst: steps.append(s.fieldIndex); v = s.struct
      case let t as TupleExtractInst: steps.append(t.fieldIndex); v = t.tuple
      case let e as UncheckedEnumDataInst:
        guard let p = counts.payloads(e.enum.type), p.indices.contains(e.caseIndex) else { return nil }
        steps.append(p.prefix(e.caseIndex).count(where: { $0 != nil }))
        v = e.enum
      case let d as MultipleValueInstruction where d is DestructureStructInst || d is DestructureTupleInst:
        guard let k = d.results.firstIndex(where: { $0 == v }) else { return nil }
        steps.append(k)
        v = d.operands[0].value
      default: return nil
      }
    }
    var r = [Node(type: root.type, parts: 0 ..< total, next: -1)]
    for s in steps.reversed() {
      let n = r[r.count - 1]
      guard let t = children(n.type), t.indices.contains(s) else { return nil }
      r[r.count - 1].next = s
      let first = n.parts.lowerBound + counts.count(before: s, in: t)
      r.append(Node(type: t[s], parts: first ..< first + counts.count(t[s]), next: -1))
    }
    return r
  }
  private func children(_ t: Type) -> [Type]? { counts.fields(t) ?? counts.payloads(t)?.compactMap { $0 } }

  private mutating func parts(_ u: Operand, _ n: Node) -> Range<Int> {
    let end = n.parts.upperBound
    if u.instruction is DropDeinitInst { return end - 1 ..< end }
    // A coroutine or closure that borrows the value doesn't need its deinit.
    if SoptPartCounts.hasDeinit(n.type), u.ownership == .borrow, u.instruction.nsilAsApplySite != nil { return n.parts.lowerBound ..< end - 1 }
    return n.parts
  }

  private mutating func note(_ u: Operand, ending: Bool = false, until ends: [Instruction] = []) -> Bool {
    guard let n = nodes(to: u.value)?.last else { return false }
    let i = u.instruction, p = SoptParts(count: total, parts(u, n))
    if operands[SwiftObject(i)] == nil { users.append(i) }
    operands[SwiftObject(i), default: []].append(u.index)
    needed[SwiftObject(i.parentBlock), default: SoptParts(count: total)].formUnion(p)
    liveness.use(i, p, ending: ending)
    for e in ends { liveness.use(e, p, ending: false) }
    return true
  }

  private mutating func gather(_ b: BeginBorrowInst) -> Bool {
    var work: [Value] = [b]
    while let v = work.popLast() {
      for u in v.uses where !u.isTypeDependent {
        let i = u.instruction
        switch u.ownership {
        case .nonUse, .endBorrow: break
        case .forwardingUnowned, .pointerEscape, .reborrow: return false
        case .trivialUse, .instantaneousUse, .unownedInstantaneousUse, .debugUse, .bitwiseEscape:
          // The mark on the copy of a borrow accessor's result has its own errors.
          if let x = i as? CopyValueInst, x.type.isMoveOnly { if !v.soptIsBorrowAccessorResult { work.append(x) } } else if !note(u) { return false }
        case .forwardingConsume, .destroyingConsume:
          if i is DestroyValueInst { break }
          let isTrivial = v.type.isTrivial(in: root.parentFunction)
          if !isTrivial { consuming.append(u) }
          if !note(u, ending: !isTrivial) { return false }
        case .interiorPointer, .anyInteriorPointer:
          guard let e = scopeEnds(of: u), note(u, until: e) else { return false }
        case .guaranteedForwarding:
          // What a `switch` takes out isn't known before it.
          if i is SwitchEnumInst || i is OpenExistentialValueInst {
            guard let e = scopeEnds(of: u), note(u, until: e) else { return false }
            break
          }
          if i is TermInst { return false }
          let inner = i.results.filter { !$0.type.isTrivial(in: root.parentFunction) }
          if inner.isEmpty { if !note(u) { return false } } else { work += inner }
        case .borrow:
          if let b = i as? BeginBorrowInst { work.append(b); break }
          guard let e = borrowEnds(i), note(u, until: e) else { return false }
        }
      }
    }
    return true
  }

  /// Where the borrow ends that the operand's value comes from.
  private func scopeEnds(of u: Operand) -> [Instruction]? {
    var v = u.value
    while !(v is BeginBorrowInst) {
      guard v != root, let i = v.definingInstruction, !i.operands.isEmpty else { return nil }
      v = i.operands[0].value
    }
    if v.uses.contains(where: { $0.ownership == .reborrow }) { return nil }
    return v.uses.filter { $0.instruction is EndBorrowInst }.map(\.instruction)
  }
  private func borrowEnds(_ i: Instruction) -> [Instruction]? {
    guard let b = BorrowingInstruction(i) else { return nil }
    var r: [Instruction] = []
    return b.visitScopeEndingOperands(c, visitor: { r.append($0.instruction); return .continueWalk }) == .abortWalk ? nil : r
  }

  // MARK: Errors

  private mutating func partsOf(_ u: Operand) -> SoptParts {
    guard let n = nodes(to: u.value)?.last else { return SoptParts(count: total) }
    return SoptParts(count: total, parts(u, n))
  }

  /// A part is needed after something has consumed it.
  private mutating func checkConsumes() {
    var boundary: SoptPartLiveness.Boundary? = nil
    for u in consuming {
      let i = u.instruction, p = partsOf(u)
      if !liveness.isAlive(after: i, p) { continue }
      if boundary == nil { boundary = liveness.boundary }
      if !errors.isFirst(at: i) { continue }
      var notes = [(NsilDiagID.sil_movechecking_partial_consume_here, [String](), i)]
      for (last, parts) in boundary!.lastUsers where parts.intersects(p) { notes.append((.sil_movechecking_nonconsuming_use_here, [], last)) }
      errors.report(mark, .sil_movechecking_use_after_partial_consume, [errors.name(mark)], at: mark, notes)
    }
  }

  private mutating func checkSameInstruction() {
    for i in users {
      let all = operands[SwiftObject(i)]!
      if all.count < 2 { continue }
      var taken = SoptParts(count: total), bad: (parts: SoptParts, isConsuming: Bool)? = nil
      let consumes = all.filter { i.operands[$0].endsLifetime }.map { partsOf(i.operands[$0]) }
      for p in consumes where bad == nil {
        if p.intersects(taken) { bad = (p, true) }
        taken.formUnion(p)
      }
      for k in all where bad == nil && !i.operands[k].endsLifetime {
        let p = partsOf(i.operands[k])
        if p.intersects(taken) { bad = (p, false) }
      }
      guard let bad, let first = consumes.first(where: { $0.intersects(bad.parts) }) else { continue }
      // Upstream says it for each part.
      for k in first.numbers where bad.parts.contains(k) {
        errors.report(mark, bad.isConsuming ? .sil_movechecking_owned_value_consumed_more_than_once : .sil_movechecking_owned_value_consumed_and_used_at_same_time,
                      [errors.name(mark)], at: mark,
                      [(bad.isConsuming ? .sil_movechecking_two_consuming_uses_here : .sil_movechecking_consuming_and_non_consuming_uses_here, [], i)])
      }
    }
  }

  // MARK: The new uses

  private mutating func rewrite() -> Bool {
    let blocks = Array(soptPostOrder(root.parentFunction).reversed())
    for (n, b) in blocks.enumerated() { order[SwiftObject(b)] = n }
    let copy = Builder(before: root.next!, c).createCopyValue(operand: root)
    available[SwiftObject(root.parentBlock)] = Array(repeating: Held(value: copy, parts: 0 ..< total, depth: 0), count: total)
    for b in blocks {
      if needed[SwiftObject(b)] == nil { continue }
      if !makeAvailable(b) { return false }
      var values = available[SwiftObject(b)]!
      for i in Array(b.instructions) {
        guard let all = operands[SwiftObject(i)] else { continue }
        for k in all.sorted() { if !rewrite(i.operands[k], &values) { return false } }
      }
      available[SwiftObject(b)] = values
    }
    // A part can't be consumed in a loop that it comes from outside of: it is the same at the end.
    for (from, to, phis) in wayBack {
      if order[SwiftObject(from)] != nil && !to.dominates(from, c.dominatorTree) { return false }
      if !addToBranch(from, to, phis.map { p -> Value in order[SwiftObject(from)] == nil ? Undef.get(type: p.type, c) : p }) { return false }
    }
    while let d = created.popLast() {
      for r in d.results where !r.type.isTrivial(in: root.parentFunction) { destroyUnused(r, d) }
    }
    while let p = phis.popLast() { if !p.type.isTrivial(in: root.parentFunction) { destroyUnused(p, nil) } }
    destroyUnused(copy, copy)
    return true
  }

  private mutating func extract(_ v: Value, _ n: Node, _ to: Type, _ b: Builder) -> Value? {
    if n.type.isTuple { return b.createTupleExtract(tuple: v, elementIndex: n.next) }
    if counts.fields(n.type) != nil { return b.createStructExtract(struct: v, fieldIndex: n.next) }
    guard n.type.isOptional, let k = counts.payloads(n.type)?.firstIndex(where: { $0 != nil }) else { return nil }
    return b.createUncheckedEnumData(enum: v, caseIndex: k, resultType: to)
  }

  private mutating func rewrite(_ u: Operand, _ values: inout [Held?]) -> Bool {
    let i = u.instruction, b = Builder(before: i, c)
    guard let path = nodes(to: u.value), let last = path.last else { return false }
    let p = parts(u, last)
    if p.isEmpty {
      if !last.type.isTuple { return false }
      u.set(to: b.createTuple(type: last.type, elements: []), c)
      return true
    }
    guard let first = values[p.lowerBound], first.depth < path.count, p.upperBound <= first.parts.upperBound else { return false }
    let way = path[first.depth ..< path.count - 1]
    if u.endsLifetime {
      var h = first
      for n in way {
        if !takeApart(h, b, &values) { return false }
        guard let t = children(n.type), let next = values[n.parts.lowerBound + counts.count(before: n.next, in: t)] else { return false }
        h = next
      }
      if !way.isEmpty { for k in h.parts { values[k] = nil } }
      u.set(to: h.value, c)
      return true
    }
    if way.isEmpty && u.canAccept(ownership: .owned) { u.set(to: first.value, c); return true }
    let borrow = b.createBeginBorrow(of: first.value)
    var v: Value = borrow
    for n in way.indices {
      guard let x = extract(v, path[n], path[n + 1].type, b) else { return false }
      v = x
    }
    // While the operand still shows how long the old borrow was.
    if !end(borrow, u) { return false }
    u.set(to: v, c)
    return true
  }

  private func end(_ borrow: BeginBorrowInst, _ u: Operand) -> Bool {
    let i = u.instruction
    func end(before x: Instruction) { Builder(before: x, location: safeLocation(x), c).createEndBorrow(of: borrow) }
    switch u.ownership {
    case .interiorPointer, .anyInteriorPointer, .guaranteedForwarding where i is SwitchEnumInst || i is OpenExistentialValueInst:
      guard let e = scopeEnds(of: u) else { return false }
      for x in e { end(before: x) }
    case .borrow:
      guard let e = borrowEnds(i) else { return false }
      for x in e {
        if let n = x.next { end(before: n) } else { for s in x.parentBlock.successors { end(before: s.instructions.first!) } }
      }
    default:
      if let n = i.next { end(before: n) }
      else if (i as! TermInst).isFunctionExiting { end(before: i) }
      else { for s in i.parentBlock.successors { end(before: s.instructions.first!) } }
    }
    return true
  }
  private func safeLocation(_ i: Instruction) -> Location { i is TermInst ? i.location.asAutoGenerated : i.location }

  /// The parts of `h` take its place.
  private mutating func takeApart(_ h: Held, _ b: Builder, _ values: inout [Held?]) -> Bool {
    let t = h.value.type
    if SoptPartCounts.hasDeinit(t) {
      if case .before(let i) = b.insertionPoint { errors.report(mark, .sil_movechecking_cannot_destructure_has_deinit, [errors.name(mark)], at: i) }
      return false
    }
    guard let inner = children(t) else { return false }
    let d: Instruction
    if t.isTuple { d = b.createDestructureTuple(tuple: h.value) }
    else if counts.fields(t) != nil { d = b.createDestructureStruct(struct: h.value) }
    else {
      guard t.isOptional, let k = counts.payloads(t)?.firstIndex(where: { $0 != nil }) else { return false }
      d = b.createUncheckedEnumData(enum: h.value, caseIndex: k, resultType: inner[0])
    }
    created.append(d)
    for k in h.parts { values[k] = nil }
    var first = h.parts.lowerBound
    for (r, t) in zip(d.results, inner) {
      let new = Held(value: r, parts: first ..< first + counts.count(t), depth: h.depth + 1)
      for k in new.parts { values[k] = new }
      first = new.parts.upperBound
    }
    return true
  }

  // MARK: Where ways meet

  private mutating func makeAvailable(_ target: BasicBlock) -> Bool {
    var work = [target]
    while let b = work.last {
      if available[SwiftObject(b)] != nil { work.removeLast(); continue }
      guard let n = order[SwiftObject(b)] else { return false }
      let before = b.predecessors.filter { (order[SwiftObject($0)] ?? .max) < n }
      if before.isEmpty { return false }
      if let p = before.first(where: { available[SwiftObject($0)] == nil }) { work.append(p); continue }
      if !merge(b, before) { return false }
      work.removeLast()
    }
    return true
  }

  private mutating func merge(_ b: BasicBlock, _ before: [BasicBlock]) -> Bool {
    // How far the parts are taken apart on one of the ways; -1 where one is missing.
    var depth = Array(repeating: 0, count: total)
    for p in before {
      for (k, h) in available[SwiftObject(p)]!.enumerated() { depth[k] = h == nil || depth[k] < 0 ? -1 : max(depth[k], h!.depth) }
    }
    for p in before {
      let at = Builder(before: p.terminator, location: safeLocation(p.terminator), c)
      var values = available[SwiftObject(p)]!
      for k in 0 ..< total {
        while let h = values[k], h.depth < depth[k] { if !takeApart(h, at, &values) { return false } }
      }
      available[SwiftObject(p)] = values
    }
    var new: [Held?] = Array(repeating: nil, count: total), added: [Argument] = [], k = 0
    var arguments: [[Value]] = Array(repeating: [], count: before.count)
    while k < total {
      if depth[k] < 0 { k += 1; continue }
      guard let h = available[SwiftObject(before[0])]![k] else { return false }
      let values = before.compactMap { available[SwiftObject($0)]![k]?.value }
      if values.count != before.count { return false }
      if values.allSatisfy({ $0 == h.value }) { new[k] = h; k += 1; continue }
      let phi = b.addArgument(type: h.value.type, ownership: h.value.type.isTrivial(in: root.parentFunction) ? .none : .owned, c)
      added.append(phi)
      for (n, v) in values.enumerated() { arguments[n].append(v) }
      for j in h.parts { new[j] = Held(value: phi, parts: h.parts, depth: h.depth) }
      k = h.parts.upperBound
    }
    available[SwiftObject(b)] = new
    if added.isEmpty { return true }
    phis += added
    for (p, a) in zip(before, arguments) where !addToBranch(p, b, a) { return false }
    for p in b.predecessors where !before.contains(p) { wayBack.append((p, b, added)) }
    return true
  }

  private func addToBranch(_ from: BasicBlock, _ to: BasicBlock, _ arguments: [Value]) -> Bool {
    guard let old = from.terminator as? BranchInst else { return false }
    Builder(before: old, c).createBranch(to: to, arguments: Array(old.operands.values) + arguments)
    c.erase(instruction: old)
    return true
  }

  // MARK: What is left

  /// `d` is nil for the argument of a block.
  private func destroyUnused(_ v: Value, _ d: Instruction?) {
    var life = SoptPartLiveness(count: 1)
    let one = SoptParts(count: 1, 0 ..< 1)
    if let d { life.define(d, one) } else { life.define(argumentOf: v.parentBlock, one) }
    for u in v.uses where !u.isTypeDependent {
      life.use(u.instruction, one, ending: u.endsLifetime)
      if u.ownership == .borrow { for e in borrowEnds(u.instruction) ?? [] { life.use(e, one, ending: false) } }
    }
    func destroy(before i: Instruction) { Builder(before: i, location: safeLocation(i), c).createDestroyValue(operand: v) }
    let ends = life.boundary(withDeadEnds: true)
    for (i, _) in ends.lastUsers where life.use(i, 0) != .ending {
      if let n = i.next { destroy(before: n) } else { for s in i.parentBlock.successors { destroy(before: s.instructions.first!) } }
    }
    for (b, _) in ends.edges { destroy(before: b.instructions.first!) }
    for (i, _) in ends.deadDefinitions { destroy(before: i.next!) }
    for b in ends.deadArguments { destroy(before: b.instructions.first!) }
  }

  /// The old borrow with the projections and copies that hang on it.
  private func erase(_ b: BeginBorrowInst) {
    if b.isDeleted { return }
    var all: [Instruction] = [b], seen: Set<SwiftObject> = [SwiftObject(b)], k = 0
    while k < all.count {
      for r in all[k].results { for u in r.uses where seen.insert(SwiftObject(u.instruction)).inserted { all.append(u.instruction) } }
      k += 1
    }
    for i in all.reversed() { c.erase(instruction: i) }
  }
}
