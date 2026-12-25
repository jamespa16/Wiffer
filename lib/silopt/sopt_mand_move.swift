// "sil-move-only-checker": noncopyable variables and values are never copied
// (lib/SILOptimizer/Mandatory/MoveOnlyChecker.cpp, MoveOnlyAddressCheckerUtils.cpp,
// MoveOnlyObjectCheckerUtils.cpp, MoveOnlyDiagnostics.cpp). SILGen copies such a value wherever
// it is used, and marks where it comes from. Here a copy that is the last use becomes a move,
// the others become borrows, and the destroys go where the life of each part really ends.
// What consumes a value that is still needed is an error.

typealias SoptMark = MarkUnresolvedNonCopyableValueInst

final class SoptMoveErrors {
  let f: Function
  private(set) var count = 0
  private var marks: Set<SwiftObject> = [], uses: Set<SwiftObject> = []
  init(_ f: Function) { self.f = f }

  func name(_ m: SoptMark) -> String {
    for v in [m as Value, m.operand.value] {
      let n = soptVariableName(of: v, throughCalls: false)?.name ?? ""
      if !n.isEmpty { return n }
    }
    return "unknown"
  }
  func hasError(_ m: SoptMark) -> Bool { marks.contains(SwiftObject(m)) }
  func isFirst(at i: Instruction) -> Bool { uses.insert(SwiftObject(i)).inserted }
  func forgetUses() { uses = [] }

  func report(_ m: SoptMark?, _ id: NsilDiagID, _ arguments: [String] = [], at i: Instruction, _ notes: [(NsilDiagID, [String], Instruction)] = []) {
    count += 1
    if let m { marks.insert(SwiftObject(m)) }
    f.soptDiagnose(id, arguments, at: i.location)
    for (id, arguments, i) in notes { f.soptDiagnose(id, arguments, at: i.location) }
  }
  /// An earlier pass has reported an error about the variable.
  func isReported(_ m: SoptMark) { count += 1; marks.insert(SwiftObject(m)) }
  func notUnderstood(_ m: SoptMark) { report(m, .sil_movechecking_not_understand_moveonly, at: m) }
  func consumed(_ m: SoptMark, _ id: NsilDiagID, _ arguments: [String] = [], by i: Instruction) {
    if isFirst(at: i) { report(m, id, [name(m)] + arguments, at: m, [(.sil_movechecking_consuming_use_here, [], i)]) }
  }

  func needCopy(_ m: SoptMark, _ v: SoptMovedValue) {
    let n = name(m)
    for i in v.needCopy {
      // The next use after that one.
      var x = i.next, work: [BasicBlock] = [], seen: Set<SwiftObject> = [], b = i.parentBlock, later: Instruction? = nil
      search: while true {
        while let y = x {
          if v.consuming.contains(where: { $0 == y }) || v.isUse(y) { later = y; break search }
          x = y.next
        }
        for s in b.successors where seen.insert(SwiftObject(s)).inserted { work.append(s) }
        guard let s = work.popLast() else { break }
        b = s
        x = s.instructions.first
      }
      let here = (NsilDiagID.sil_movechecking_consuming_use_here, [String](), i)
      if later == i { report(m, .sil_movechecking_value_consumed_in_a_loop, [n], at: m, [(.sil_movechecking_consumed_in_loop_here, [], i)]) }
      else if let y = later, v.consuming.contains(where: { $0 == y }) {
        report(m, .sil_movechecking_owned_value_consumed_more_than_once, [n], at: m, [here, (.sil_movechecking_consumed_again_here, [], y)])
      } else { 
        var notes = [here]
        if let y = later { notes.append((.sil_movechecking_nonconsuming_use_here, [], y)) }
        report(m, .sil_movechecking_value_used_after_consume, [n], at: m, notes)
      }
    }
  }

  private static func isCapture(_ i: Instruction) -> Bool {
    if let w = i as? MoveOnlyWrapperToCopyableValueInst { return w.uses.contains { $0.instruction is PartialApplyInst } }
    return i is PartialApplyInst
  }
  /// Something consumes a value that is only borrowed.
  func borrowed(_ m: SoptMark, _ v: SoptMovedValue) {
    let captures = v.consuming.filter(Self.isCapture), others = v.consuming.filter { !Self.isCapture($0) }
    if !captures.isEmpty {
      report(m, .sil_movechecking_borrowed_parameter_captured_by_closure, [name(m)], at: m, captures.map { (.sil_movechecking_consuming_closure_use_here, [name(m)], $0) })
    }
    if others.isEmpty { return }
    var from = m.operand.value
    while let x = from as? CopyValueInst { from = x.operand.value }
    let isCaptured = (from as? FunctionArgument)?.isClosureCapture ?? false
    report(m, isCaptured ? .sil_movechecking_capture_consumed : .sil_movechecking_guaranteed_value_consumed, [name(m)], at: m,
           others.map { (.sil_movechecking_consuming_use_here, [], $0) })
  }

  /// The variable can't lose its value: a class's property, a global, a borrowed argument, a capture.
  func cannotConsume(_ m: SoptMark, _ v: SoptMovedValue?) {
    var a: Value = m.operand.value
    while true { if let b = a as? BeginAccessInst { a = b.address } else if let d = a as? MarkDependenceInst { a = d.value } else { break } }
    let notes = (v.map { $0.consuming } ?? []).map { (NsilDiagID.sil_movechecking_consuming_use_here, [String](), $0) }
    // One that is initialized when it is first used comes from its addressor.
    let isLazy = ((a as? PointerToAddressInst)?.pointer as? ApplyInst)?.referencedFunction?.isGlobalInitFunction ?? false
    if a is RefElementAddrInst || a is GlobalAddrInst || isLazy && !(v != nil && m.checkKind == .noConsumeOrAssign) {
      return report(m, .sil_movechecking_notconsumable_but_assignable_was_consumed, [name(m), a is RefElementAddrInst ? "0" : "1"], at: m)
    }
    if let v, a.soptIsBorrowAccessorResult { return borrowed(m, v) }
    if let v, a is FunctionArgument && !(a as! FunctionArgument).isClosureCapture || a is PointerToAddressInst {
      if !v.consuming.contains(where: Self.isCapture) { return borrowed(m, v) }
      return report(m, .sil_movechecking_capture_consumed, [name(m)], at: m)
    }
    report(m, .sil_movechecking_capture_consumed, [name(m)], at: m, a is FunctionArgument ? notes : [])
  }
}

extension MarkUnresolvedNonCopyableValueInst {
  fileprivate var soptSource: Value {
    var v = operand.value
    while let a = v as? BeginAccessInst { v = a.address }
    return v
  }

  /// Where the variable must have a value again, and what ends there.
  fileprivate var soptScopeEnds: [(instruction: Instruction, isAccess: Bool, isCoroutine: Bool)] {
    var m = self, steps = 0
    while steps < 1000 {
      steps += 1
      if m.checkKind != .consumableAndAssignable && m.checkKind != .assignableButNotConsumable { return [] }
      var v = m.operand.value
      if let w = v as? CopyableToMoveOnlyWrapperAddrInst { v = w.operand.value }
      if let a = v as? FunctionArgument {
        return a.convention.isInout ? parentFunction.blocks.map(\.terminator).filter(\.isFunctionExiting).map { ($0, false, false) } : []
      }
      guard let d = v.definingInstruction else { return [] }
      switch d {
      case let b as BeginApplyInst: return b.token.uses.map { ($0.instruction, false, true) }
      case let b as BeginAccessInst: return b.accessKind == .modify ? b.endAccessInstructions.map { ($0, true, false) } : []
      case let a as ApplyInst:
        guard a.functionConvention.hasAddressResult, !a.functionConvention.hasGuaranteedAddressResult, let s = a.arguments.last else { return [] }
        if case .access(let b) = s.enclosingAccessScope { return b.endAccessInstructions.map { ($0, true, false) } }
        var p = s
        while p is StructElementAddrInst || p is TupleElementAddrInst { p = p.definingInstruction!.operands[0].value }
        guard let outer = p as? SoptMark else { return [] }
        m = outer
      default: return []
      }
    }
    return []
  }

  /// There is a value before the first use.
  fileprivate var soptHasValueAtBegin: Bool {
    var m = self
    while true {
      var v = m.operand.value
      if let d = v as? MarkDependenceInst { v = d.value }
      if let w = v as? CopyableToMoveOnlyWrapperAddrInst { v = w.operand.value }
      if let a = v as? FunctionArgument { return !a.convention.isIndirectOut }
      if v is StoreBorrowInst || v is DropDeinitInst || m.operand.value is CopyableToMoveOnlyWrapperAddrInst { return true }
      if let a = v as? BeginAccessInst, a.accessKind != .`init` { return true }
      while let a = v as? BeginAccessInst { v = a.address }
      switch v {
      case is ProjectBoxInst, is RefElementAddrInst, is GlobalAddrInst, is PointerToAddressInst, is UncheckedEnumDataAddrInstBase: 
        guard let p = v as? ProjectBoxInst else { return true }
        var box = p.box
        while box is BeginBorrowInst || box is CopyValueInst || box is MoveValueInst { box = box.definingInstruction!.operands[0].value }
        if box is AllocBoxInst || (box as? FunctionArgument)?.isClosureCapture ?? false { return true }
      case let s as AllocStackInst:
        if m.isStrict { return true }
        if s.parentBlock == m.parentBlock {
          // A copy_addr into it, and nothing else that writes.
          var i = s.next, isSet = false
          while let x = i, x != m {
            if let y = x as? CopyAddrInst, y.destination == s, y.isInitializationOfDestination { isSet = true } else if x.mayWriteToMemory { isSet = false; break }
            i = x.next
          }
          if isSet { return true }
        }
      default: break
      }
      guard let d = v.definingInstruction else { return m.isStrict }
      switch d {
      case is BeginApplyInst: return true
      case let a as ApplyInst where a.functionConvention.hasAddressResult: return true
      case let outer as SoptMark:
        if outer.checkKind == .consumableAndAssignable || outer.checkKind == .initableButNotConsumable { return true }
        if outer.checkKind == .noConsumeOrAssign { m = outer; continue }
      default: break
      }
      return m.isStrict
    }
  }
}

/// One marked address.
private struct SoptVariable {
  let mark: SoptMark
  let c: FunctionPassContext
  let errors: SoptMoveErrors
  private var counts: SoptPartCounts
  private let total: Int
  private var hasDroppedDeinit = false

  private var destroys = SoptPartMap(), needs = SoptPartMap(), takes = SoptPartMap(), copies = SoptPartMap()
  private var inits = SoptPartMap(), reinits = SoptPartMap()
  /// Loads that become load_borrows.
  private var borrows = SoptPartMap()
  private var initAddresses: [(instruction: Instruction, address: Value)] = []
  private var dropDeinits: [Instruction] = []
  private var debugValue: DebugValueInst? = nil
  private var ends: [SwiftObject: (isAccess: Bool, isCoroutine: Bool)] = [:], endOrder: [Instruction] = []
  private var liveness: SoptPartLiveness
  /// What really ends the life of parts.
  private var final: [SwiftObject: [SoptParts]] = [:]

  init(_ m: SoptMark, _ e: SoptMoveErrors, _ c: FunctionPassContext) {
    mark = m; errors = e; self.c = c
    counts = SoptPartCounts(m.parentFunction)
    total = counts.count(of: m)
    liveness = SoptPartLiveness(count: total)
  }

  private var all: SoptParts { SoptParts(count: total, 0 ..< total) }
  private var isConsumable: Bool { mark.checkKind == .consumableAndAssignable }

  /// False if something isn't understood.
  mutating func check() -> Bool {
    let before = errors.count
    defer { errors.forgetUses() }
    if !loadBorrowsThatAreCopied() { return false }
    removeTemporaries()
    guard let uses = soptAddressUses(mark, c) else { return false }
    for u in uses { if !u.instruction.isDeleted && !classify(u) { return false } }
    if errors.count != before { return true }
    for (i, isAccess, isCoroutine) in mark.soptScopeEnds where ends.updateValue((isAccess, isCoroutine), forKey: SwiftObject(i)) == nil { endOrder.append(i) }
    computeLiveness()
    checkPartialInits()
    if errors.count != before { return true }
    if checkConsumes() { return true }
    if let d = debugValue {
      if mark.soptHasValueAtBegin { d.move(before: mark.next!, c) }
      liveness.use(d, all, ending: false)
    }
    var e: [(instruction: Instruction, parts: SoptParts, kind: SoptPartLiveness.End)] = destroys.all.map { ($0.instruction, $0.parts, .destroy) }
    e += takes.all.map { ($0.instruction, $0.parts, .take) }
    for (i, p) in reinits.all {
      var from = i
      if i.soptCanStoreIntoEmpty {
        let to = (i as? StoreInst)?.destination ?? (i as! CopyAddrInst).destination
        if let a = to as? BeginAccessInst { from = a }
      }
      e.append((from, p, .reinit))
    }
    liveness.extendToEnds(e)
    insertDestroys()
    checkStoresAfterDiscard()
    rewrite()
    return true
  }

  // MARK: Before the uses

  /// `load_borrow` of something that is copied then: a load [copy] and a borrow of that.
  private func loadBorrowsThatAreCopied() -> Bool {
    guard let uses = soptAddressUses(mark, c) else { return false }
    for u in uses {
      guard let l = u.instruction as? LoadBorrowInst else { continue }
      var work: [Value] = [l], isCopied = false
      while let v = work.popLast(), !isCopied {
        for x in v.uses {
          // What a borrow accessor returned is copied for a mark of its own.
          if let y = x.instruction as? CopyValueInst { if y.type.isMoveOnly && !v.soptIsBorrowAccessorResult { isCopied = true }; continue }
          switch x.ownership {
          case .guaranteedForwarding, .borrow: for r in x.instruction.results where r.ownership == .guaranteed { work.append(r) }
          case .reborrow: return false
          default: break
          }
        }
      }
      if !isCopied { continue }
      let b = Builder(before: l, c), new = b.createLoad(fromAddress: l.address, ownership: .copy), borrow = b.createBeginBorrow(of: new)
      for x in l.uses {
        if let e = x.instruction as? EndBorrowInst { Builder(before: e.next!, location: e.location.asAutoGenerated, c).createDestroyValue(operand: new) }
      }
      l.replace(with: borrow, c)
    }
    return true
  }

  /// `let x; x.y.z` with address-only types copies `x.y` before it looks at `z`.
  private func removeTemporaries() {
    guard let s = mark.operand.value as? AllocStackInst, s.debugVariable?.isLet() ?? s.varDecl?.isLet ?? false, let uses = soptAddressUses(mark, c) else { return }
    for u in uses {
      guard let copy = u.instruction as? CopyAddrInst, copy.sourceOperand == u, !copy.isTakeOfSource, copy.isInitializationOfDestination,
            let to = copy.destination as? AllocStackInst, !to.isLexical, to != s, let of = soptAddressUses(to, c) else { continue }
      var reads: Set<SwiftObject> = [SwiftObject(copy)], isSimple = true, last: Instruction = copy, isRead = false
      for x in of {
        let i = x.instruction
        if i == copy { continue }
        if i is DestroyAddrInst || i is DeallocStackInst { if x.value != to { isSimple = false }; continue }
        let isFinal = (i as? LoadInst).map { $0.loadOwnership != .take } ?? (i as? CopyAddrInst).map { $0.sourceOperand == x && !$0.isTakeOfSource } ?? false
        if !isFinal || isRead || i.parentBlock != copy.parentBlock { isSimple = false; break }
        isRead = true
        last = i
        reads.insert(SwiftObject(i))
      }
      if !isSimple || !isRead { continue }
      var i = copy.next
      while let x = i, x != last { if x.mayHaveSideEffects { isSimple = false; break }; i = x.next }
      if !isSimple || i == nil { continue }
      for x in Array(to.uses) where x.instruction is DestroyAddrInst || x.instruction is DeallocStackInst { c.erase(instruction: x.instruction) }
      let source = copy.source
      c.erase(instruction: copy)
      to.uses.replaceAll(with: source, c)
      c.erase(instruction: to)
    }
  }

  // MARK: Uses

  private mutating func classify(_ u: Operand) -> Bool {
    let i = u.instruction
    if i is DropDeinitInst { hasDroppedDeinit = true }
    if i is DeallocStackInst || i is EndAccessInst || i is EndCOWMutationAddrInst { return true }
    if let b = i as? BuiltinInst, b.id == .TSanInoutAccess { return true }
    if let d = i as? DebugValueInst {
      if u.value == mark { debugValue = d }
      return true
    }
    if i is EndBorrowInst && !(u.value is StoreBorrowInst) { return true }
    guard let parts = counts.parts(u, in: mark, total) else { return false }
    if u.soptInitializes || i is EndBorrowInst {
      inits.insert(i, parts)
      initAddresses.append((i, u.value))
      return true
    }
    if u.soptReinitializes {
      reinits.insert(i, parts)
      if i.soptCanStoreIntoEmpty { initAddresses.append((i, u.value)) }
      return true
    }
    if i is DestroyAddrInst { destroys.insert(i, parts); return true }
    if let x = i as? CopyAddrInst {
      if isCopyable(x.source) { needs.insert(i, parts); return true }
      return consume(u, parts, isTake: x.isTakeOfSource)
    }
    if let l = i as? LoadInst { return classify(l, u, parts) }
    if let x = i as? CheckedCastAddrBranchInst {
      if x.destinationOperand == u {
        inits.insert(x.successBlock.instructions.first!, parts)
        initAddresses.append((x.successBlock.instructions.first!, u.value))
        return true
      }
      switch x.consumptionKind {
      case .TakeOnSuccess:
        if !isConsumable { errors.cannotConsume(mark, nil); return true }
        takes.insert(x.successBlock.instructions.first!, parts)
        needs.insert(i, parts)
        return true
      case .TakeAlways: break
      default: needs.insert(i, parts); return true
      }
    }
    if u.soptConsumes {
      if !isConsumable { errors.cannotConsume(mark, nil); return true }
      if !isWholeForConsuming(u, parts, i) { return true }
      takes.insert(i, parts)
      return true
    }
    if let p = i as? PartialApplyInst {
      // Such a closure escapes, and diagnose-invalid-escaping-captures has said so.
      if let f = p.referencedFunction, f.hasSemanticsAttribute("sil.optimizer.moveonly.diagnostic.ignore"),
          p.convention(of: u)?.isInout ?? false || (mark.soptSource as? FunctionArgument)?.convention.isInout ?? false {
        errors.isReported(mark)
        return true
      }
      return needsAtCalls(of: p, parts)
    }
    // `copy x`. A take is a consume, above.
    if i is ExplicitCopyAddrInst { needs.insert(i, parts); return true }
    if i.mayWriteToMemory && i.nsilAsFullApplySite == nil && !(i is YieldInst) && !(i is LoadBorrowInst) && !(i is EndFormalScopeInst) && !(i is FixLifetimeInst)
        && !(i is BeginAccessInst) && !(i is UnconditionalCheckedCastAddrInst) { return false }
    needs.insert(i, parts)
    return true
  }

  /// A part of a wrapped value is a plain copyable value.
  private func isCopyable(_ v: Value) -> Bool {
    if !v.type.isMoveOnly {
      guard let w = v as? MoveOnlyWrapperToCopyableAddrInst else { return true }
      return w.operand.value is StructElementAddrInst || w.operand.value is TupleElementAddrInst
    }
    return false
  }

  /// A copy of what can't be copied has to be a take in the end.
  private mutating func consume(_ u: Operand, _ parts: SoptParts, isTake: Bool) -> Bool {
    if mark.checkKind == .noConsumeOrAssign {
      if mark.soptSource is ProjectBoxInst { errors.cannotConsume(mark, nil) } else { errors.consumed(mark, .sil_movechecking_guaranteed_value_consumed, by: u.instruction) }
      return true
    }
    _ = isWholeForConsuming(u, parts, u.instruction)
    if isTake { takes.insert(u.instruction, parts) } else { copies.insert(u.instruction, parts) }
    return true
  }

  private mutating func classify(_ l: LoadInst, _ u: Operand, _ parts: SoptParts) -> Bool {
    if l.loadOwnership == .trivial || isCopyable(l) {
      if l.loadOwnership == .take { takes.insert(l, parts) } else { needs.insert(l, parts) }
      return true
    }
    if l.uses.contains(where: { $0.instruction is UncheckedBitwiseCastInst }) { return consume(u, parts, isTake: l.loadOwnership == .take) }
    let known = errors.count
    if !SoptTakingApart.run(l, mark, errors, c) { return false }
    if errors.count != known { return true }
    var v = SoptMovedValue(l, c)
    if !v.analyze() { return false }
    if let i = v.consumesTwice { errors.consumed(mark, .sil_movechecking_owned_value_consumed_more_than_once, by: i); return true }
    if let i = v.consumesAndUses { errors.consumed(mark, .sil_movechecking_owned_value_consumed_and_used_at_same_time, by: i); return true }
    if !isConsumable && !v.consuming.isEmpty { errors.cannotConsume(mark, v); return true }
    if !v.needCopy.isEmpty { errors.needCopy(mark, v); return true }
    v.rewrite()
    dropDeinits += v.consuming.filter { $0 is DropDeinitInst }      // `discard self`
    if v.consuming.isEmpty {
      if leavesAccess(l) { return true }
      borrows.insert(l, parts)
      for d in l.uses.endingLifetime { needs.insert(d.instruction, parts) }
      return true
    }
    let before = errors.count
    _ = isWholeForConsuming(u, parts, l)
    if errors.count != before { return true }
    if l.loadOwnership == .take { takes.insert(l, parts) } else { copies.insert(l, parts) }
    return true
  }

  /// The value would be borrowed for longer than the access goes on.
  private func leavesAccess(_ l: LoadInst) -> Bool {
    guard case .access(let a) = l.address.enclosingAccessScope else { return false }
    var life = SoptPartLiveness(count: 1), isWrong = false
    let one = SoptParts(count: 1, 0 ..< 1)
    life.define(a, one)
    for e in a.endAccessInstructions { life.use(e, one, ending: true) }
    for u in l.uses.endingLifetime where !life.isAlive(after: u.instruction, one) {
      errors.consumed(mark, .sil_movechecking_bug_exclusivity_violation, by: u.instruction)
      isWrong = true
    }
    return isWrong
  }

  /// A closure that lives on the stack needs its captures wherever it may be called.
  private mutating func needsAtCalls(of p: PartialApplyInst, _ parts: SoptParts) -> Bool {
    var work: [Value] = [p]
    while let v = work.popLast() {
      for u in v.uses where !u.isTypeDependent {
        switch u.instruction {
        case is DestroyValueInst: break
        case let i as SingleValueInstruction where i is BeginBorrowInst || i is CopyValueInst || i is MoveValueInst || i is PartialApplyInst || i is ConvertFunctionInst:
          work.append(i)
        case let i as MarkDependenceInst where i.valueOperand == u: work.append(i)
        case let i where i.nsilAsFullApplySite != nil:
          needs.insert(i, parts)
          if let b = i as? BeginApplyInst { for e in b.token.uses where !(e.instruction is EndBorrowInst) { needs.insert(e.instruction, parts) } }
        case let i: if !i.isIncidentalUse { return false }
        }
      }
    }
    return true
  }

  // MARK: Taking a value apart

  private func isWholeForConsuming(_ u: Operand, _ parts: SoptParts, _ i: Instruction) -> Bool {
    let before = errors.count
    checkApart(u.value, i, isReinit: false, consumedBy: nil)
    return errors.count == before
  }

  /// Only the whole value, if a type on the way to the part has a deinit or isn't known in full.
  private func checkApart(_ address: Value, _ i: Instruction, isReinit: Bool, consumedBy: Instruction?) {
    if i is DropDeinitInst { return }
    var path: [Type] = [], names: [String] = [], v = address
    while v != mark, let x = v as? SingleValueInstruction {
      switch x {
      case let s as StructElementAddrInst: path.append(s.struct.type); names.append((s.struct.type.nominal as? StructDecl)?.nsilFields[s.fieldIndex].userFacingName.string ?? "")
      case let t as TupleElementAddrInst: path.append(t.tuple.type); names.append(String(t.fieldIndex))
      case let e as UncheckedEnumDataAddrInstBase: path.append(e.enum.type); names.append((e.enum.type.nominal as? EnumDecl)?.nsilCases[e.caseIndex].userFacingName.string ?? "")
      default: break
      }
      if let s = x as? StoreBorrowInst { v = s.destination } else { v = x.operands[0].value }
    }
    let f = mark.parentFunction, module = f.bridged.node.module.ast
    if path.isEmpty {
      if !isReinit && hasDroppedDeinit && !(mark.type.nominal is EnumDecl) && !module.features.contains(.ConsumeSelfInDeinit) && !module.features.contains(.MutateAndConsumeInDeinit) {
        errors.report(mark, .sil_movechecking_consume_during_deinit, at: i)
      }
      return
    }
    let notes: [(NsilDiagID, [String], Instruction)] = consumedBy.map { [(.sil_movechecking_consuming_use_here, [], $0)] } ?? []
    if isReinit && !module.features.contains(.MoveOnlyPartialReinitialization) {
      errors.report(mark, .sil_movechecking_cannot_partially_reinit, [errors.name(mark)], at: i, notes)
      return
    }
    for (k, t) in path.enumerated().reversed() {
      if t.nominal?.valueTypeDestructor == nil { continue }
      if !isReinit && hasDroppedDeinit && t.nominal == mark.type.nominal { continue }
      var n = errors.name(mark)
      for x in names[(k + 1)...].reversed() { n += "." + x }
      errors.report(mark, isReinit ? .sil_movechecking_cannot_partially_reinit_has_deinit : .sil_movechecking_cannot_destructure_has_deinit, [n], at: i)
      return
    }
  }

  /// A part that is stored into, after something has consumed it.
  private func checkPartialInits() {
    for (i, a) in initAddresses {
      guard let range = counts1(a) else { continue }
      search: for part in range {
        var work: [BasicBlock] = [], seen: Set<SwiftObject> = [], x = i.previous, b = i.parentBlock
        while true {
          var isDefined = false
          while let y = x {
            if liveness.defines(y, part) { isDefined = true; break }
            if liveness.use(y, part) == .ending {
              let before = errors.count
              checkApart(a, i, isReinit: true, consumedBy: y)
              if errors.count != before { break search }
            }
            x = y.previous
          }
          if !isDefined { for p in b.predecessors where seen.insert(SwiftObject(p)).inserted { work.append(p) } }
          guard let n = work.popLast() else { break }
          b = n
          x = n.terminator
        }
      }
    }
  }
  private func counts1(_ a: Value) -> Range<Int>? {
    var n = counts
    guard let (first, whole) = n.start(of: a, in: mark) else { return nil }
    return first ..< first + (whole.map { n.count($0) } ?? n.count(of: a))
  }

  // MARK: Liveness

  private mutating func computeLiveness() {
    for (i, p) in inits.all { liveness.define(i, p) }
    for (i, p) in reinits.all where i.soptCanStoreIntoEmpty { liveness.define(i, p) }
    if mark.soptHasValueAtBegin {
      inits.insert(mark, all)
      liveness.define(mark, all)
    }
    for (i, p) in reinits.all where !i.soptCanStoreIntoEmpty { liveness.use(i, p, ending: false) }
    for (i, p) in takes.all + copies.all { liveness.use(i, p, ending: true) }
    for (i, p) in borrows.all {
      liveness.use(i, p, ending: false)
      if case .access(let a) = (i as! LoadInst).address.enclosingAccessScope { useAccess(a, p) }
    }
    for (i, p) in needs.all {
      if let l = i as? LoadBorrowInst {
        if case .access(let a) = l.address.enclosingAccessScope { useAccess(a, p) } else {
          for u in l.uses { if let e = u.instruction as? EndBorrowInst { liveness.use(e, p, ending: false) } }
        }
      } else if let a = i as? BeginAccessInst { useAccess(a, p) } else { liveness.use(i, p, ending: false) }
    }
    for i in endOrder { liveness.use(i, all, ending: false) }
  }
  private mutating func useAccess(_ a: BeginAccessInst, _ p: SoptParts) { for e in a.endAccessInstructions { liveness.use(e, p, ending: false) } }

  private func isConsume(_ i: Instruction, _ p: SoptParts) -> Bool { takes[i]?.intersects(p) ?? false || copies[i]?.intersects(p) ?? false }
  private func isNeeded(_ i: Instruction, _ p: SoptParts) -> Bool {
    if needs[i]?.intersects(p) ?? false || borrows[i]?.intersects(p) ?? false || ends[SwiftObject(i)] != nil { return true }
    if let r = reinits[i], !i.soptCanStoreIntoEmpty, r.intersects(p) { return true }
    return liveness.isRealUse(i, p, .notEnding)
  }
  private func isInit(_ i: Instruction, _ p: SoptParts) -> Bool { inits[i]?.intersects(p) ?? false || i.soptCanStoreIntoEmpty && reinits[i]?.intersects(p) ?? false }

  /// True if something consumes parts that are needed later.
  private func checkConsumes() -> Bool {
    var isWrong = false
    for (i, p) in takes.all + copies.all {
      if needs[i]?.intersects(p) ?? false {
        errors.report(mark, .sil_movechecking_owned_value_consumed_and_used_at_same_time, [errors.name(mark)], at: mark,
                      [(.sil_movechecking_consuming_and_non_consuming_uses_here, [], i)])
        isWrong = true
        continue
      }
      if !liveness.isAlive(after: i, p) { continue }
      isWrong = true
      var x = i.next, work: [BasicBlock] = [], seen: Set<SwiftObject> = [], b = i.parentBlock, found = false
      while !found {
        var isStored = false
        while let y = x {
          if isConsume(y, p) { reportUse(y, after: i, isConsuming: true); found = true; break }
          if isNeeded(y, p) { reportUse(y, after: i, isConsuming: false); found = true; break }
          if isInit(y, p) { isStored = true; break }
          x = y.next
        }
        if found { break }
        if !isStored { for n in b.successors where seen.insert(SwiftObject(n)).inserted { work.append(n) } }
        guard let n = work.popLast() else { break }
        b = n
        x = n.instructions.first
      }
      if !found { errors.notUnderstood(mark) }
    }
    return isWrong
  }

  private func reportUse(_ later: Instruction, after i: Instruction, isConsuming: Bool) {
    if !errors.isFirst(at: i) { return }
    let n = errors.name(mark), here = (NsilDiagID.sil_movechecking_consuming_use_here, [String](), i)
    // SILGen's `drop_deinit` of a deinit's `self` isn't in the source.
    if i is DropDeinitInst, later != i, ends[SwiftObject(later)] == nil, mark.parentFunction.name.string.hasSuffix("fD") {
      return errors.report(mark, isConsuming ? .sil_movechecking_consume_entire_self_in_deinit : .sil_movechecking_mutate_entire_self_in_deinit, [mark.type.soptQuoted], at: later)
    }
    if later == i { return errors.report(mark, .sil_movechecking_value_consumed_in_a_loop, [n], at: mark, [here]) }
    if let e = ends[SwiftObject(later)] {
      var a = mark.soptSource
      if let p = a as? ProjectBoxInst { a = p.box }
      let isCapture = (a as? FunctionArgument)?.isClosureCapture ?? false ? "1" : "0"
      if e.isCoroutine { errors.report(mark, .sil_movechecking_not_reinitialized_before_end_of_coroutine, [n], at: mark, [here]) }
      else { errors.report(mark, e.isAccess ? .sil_movechecking_not_reinitialized_before_end_of_access : .sil_movechecking_not_reinitialized_before_end_of_function, [n, isCapture], at: mark, [here]) }
      return
    }
    if isConsuming { errors.report(mark, .sil_movechecking_owned_value_consumed_more_than_once, [n], at: mark, [here, (.sil_movechecking_consumed_again_here, [], later)]) }
    else { errors.report(mark, .sil_movechecking_value_used_after_consume, [n], at: mark, [here, (.sil_movechecking_nonconsuming_use_here, [], later)]) }
  }

  /// `discard self` leaves nothing that could be stored into.
  private func checkStoresAfterDiscard() {
    if reinits.all.isEmpty { return }
    for d in dropDeinits {
      var x = d.next, work: [BasicBlock] = [], seen: Set<SwiftObject> = [], b = d.parentBlock
      while true {
        while let y = x {
          if reinits[y] != nil { errors.report(mark, .sil_movechecking_reinit_after_discard, at: y, [(.sil_movechecking_discard_self_here, [], d)]); return }
          x = y.next
        }
        for n in b.successors where seen.insert(SwiftObject(n)).inserted { work.append(n) }
        guard let n = work.popLast() else { break }
        b = n
        x = n.instructions.first
      }
    }
  }

  // MARK: The new code

  /// What the debugger knows the variable as.
  private var variable: (value: DebugVariableInstruction.DebugVariable, of: Value, location: Location)? {
    let source = mark.soptSource
    if let s = source as? AllocStackInst, let v = s.debugVariable { return (v, s, s.location) }
    // An argument, for example.
    for u in source.uses { if let d = u.instruction as? DebugValueInst, let v = d.debugVariable { return (v, source, d.location) } }
    return nil
  }
  private func isGone(before i: Instruction) {
    guard let (v, of, l) = variable else { return }
    Builder(before: i, location: l, c).createDebugValue(value: Undef.get(type: of.type, c), debugVariable: v)
  }

  private mutating func insertDestroys() {
    if mark.checkKind == .noConsumeOrAssign { return }
    let b = liveness.boundary
    var merges: [SwiftObject: SoptParts] = [:]
    for (i, parts) in b.lastUsers {
      // Parts next to each other that end in the same way go together.
      var runs: [(parts: SoptParts, last: Int, isEnding: Bool)] = []
      for k in parts.numbers {
        let isEnding = liveness.use(i, k) == .ending
        if let r = runs.last, r.last + 1 == k, r.isEnding == isEnding { runs[runs.count - 1].last = k } else { runs.append((SoptParts(count: total), k, isEnding)) }
        runs[runs.count - 1].parts.insert(k)
      }
      for (p, _, isEnding) in runs {
        if isEnding {
          if let n = i.next { isGone(before: n) } else { for s in i.parentBlock.successors { isGone(before: s.instructions.first!) } }
          final[SwiftObject(i), default: []].append(p)
          continue
        }
        if i is TermInst {
          for s in i.parentBlock.successors {
            var new = p
            if let old = merges[SwiftObject(s)] { new.subtract(old); if new != p { merges[SwiftObject(s)]!.formUnion(p); continue } }
            merges[SwiftObject(s), default: SoptParts(count: total)].formUnion(p)
            destroy(p, before: s.instructions.first!)
          }
        } else if ends[SwiftObject(i)] != nil { isGone(before: i.next!) } else { destroy(p, before: i.next!) }
      }
    }
    for (s, p) in b.edges { destroy(p, before: s.instructions.first!) }
    for (i, p) in b.deadDefinitions {
      if mark.checkKind == .initableButNotConsumable { continue }
      destroy(p, before: (i as? TryApplyInst)?.normalBlock.instructions.first! ?? i.next!)
    }
  }

  private mutating func destroy(_ p: SoptParts, before i: Instruction) {
    defer { isGone(before: i) }
    if mark.uses.contains(where: { $0.instruction is StoreBorrowInst }) { return }
    if p.isAll, let d = i as? DestroyAddrInst, d.destroyedAddress == mark { final[SwiftObject(i), default: []].append(p); return }
    let b = Builder(before: i, location: i.location.asAutoGenerated, c)
    guard let addresses = counts.addresses(of: p, in: mark, b, c) else { errors.notUnderstood(mark); return }
    for (a, range) in addresses.reversed() {
      if a.type.isTrivial(in: mark.parentFunction) { continue }
      let d = b.createDestroyAddr(address: a), parts = SoptParts(count: total, range)
      final[SwiftObject(d), default: []].append(parts)
      destroys.insert(d, parts)
    }
  }

  private mutating func claim(_ i: Instruction, _ p: SoptParts) -> Bool {
    guard let k = final[SwiftObject(i)]?.firstIndex(of: p) else { return false }
    final[SwiftObject(i)]!.remove(at: k)
    return true
  }

  private mutating func rewrite() {
    for (i, p) in destroys.all {
      if !claim(i, p) { c.erase(instruction: i); continue }
      if dropDeinits.isEmpty { continue }
      // A way out on which the value goes without `consume self`.
      var x: Instruction? = i, isStored = false
      while let y = x { if reinits[y] != nil { isStored = true; break }; x = y.next }
      if !isStored { errors.report(mark, .sil_movechecking_discard_missing_consume_self, at: i, [(.sil_movechecking_discard_self_here, [], dropDeinits[0])]) }
    }
    for (i, p) in reinits.all where i.soptCanStoreIntoEmpty && !claim(i, p) {
      if let s = i as? StoreInst { s.set(ownership: .initialize, c) } else { (i as! CopyAddrInst).set(isInitializationOfDestination: true, c) }
      if let (v, of, l) = variable { Builder(before: i.next!, location: l, c).createDebugValue(value: of, debugVariable: v) }
    }
    for (i, _) in copies.all {
      let from = (i as? LoadInst)?.address ?? (i as! CopyAddrInst).source
      if case .access(let a) = from.enclosingAccessScope { a.set(accessKind: .modify, context: c) }
      if let l = i as? LoadInst { l.set(ownership: .take, c); continue }
      if let o = from as? OpenExistentialAddrInst { o.bridged.node.flags[NsilBit.immutable] = false }
      (i as! CopyAddrInst).set(isTakeOfSource: true, c)
    }
    for (i, _) in borrows.all {
      let l = i as! LoadInst, new = Builder(before: l, c).createLoadBorrow(fromAddress: l.address)
      for u in Array(l.uses.endingLifetime) {
        let d = u.instruction
        Builder(before: d, c).createEndBorrow(of: new)
        c.erase(instruction: d)
      }
      l.replace(with: new, c)
    }
  }
}

// MARK: - Marked values

/// False if something isn't understood.
private func soptCheckValue(_ m: SoptMark, _ errors: SoptMoveErrors, _ c: FunctionPassContext) -> Bool {
  let before = errors.count
  if !SoptTakingApart.run(m, m, errors, c) { return false }
  if errors.count != before { return true }
  var v = SoptMovedValue(m, c)
  if !v.analyze() { return false }
  let n = errors.name(m)
  if let i = v.consumesTwice {
    errors.report(m, .sil_movechecking_owned_value_consumed_more_than_once, [n], at: m, [(.sil_movechecking_two_consuming_uses_here, [], i)])
    return true
  }
  if let i = v.consumesAndUses {
    errors.report(m, .sil_movechecking_owned_value_consumed_and_used_at_same_time, [n], at: m, [(NsilDiagID.sil_movechecking_consuming_and_non_consuming_uses_here, [String](), i)])
    return true
  }
  if m.checkKind == .noConsumeOrAssign {
    if !v.consuming.isEmpty { errors.borrowed(m, v) }
  } else {
    errors.needCopy(m, v)
  }
  if errors.hasError(m) { return true }
  v.rewrite()
  return true
}

/// The value of a borrowed argument, or of a borrow, needs no copy.
private func soptRemove(_ m: SoptMark, _ c: FunctionPassContext) {
  guard m.checkKind == .noConsumeOrAssign, let copy = m.operand.value as? CopyValueInst, copy.uses.isSingleUse else { m.replace(with: m.operand.value, c); return }
  var from = copy.operand.value
  while true {
    if let w = from as? CopyableToMoveOnlyWrapperValueInst { from = w.operand.value }
    else if let d = from as? MarkDependenceInst { from = d.value }
    else if let d = from.definingInstruction as? DestructureTupleInst { from = d.operand.value } else { break }
  }
  let isBorrowed = from is Argument && from.ownership == .guaranteed || from is LoadBorrowInst
    || from.definingInstruction?.nsilAsFullApplySite != nil && from.ownership == .guaranteed
  if !isBorrowed { m.replace(with: copy, c); return }
  for u in Array(m.uses.endingLifetime) { c.erase(instruction: u.instruction) }
  if from is Argument {
    for b in Array(m.uses.users(ofType: BeginBorrowInst.self)) where !(b.isLexical && m.parentFunction.soptPreservesDebugInfo(c)) {
      if b.uses.contains(where: { $0.ownership == .reborrow }) { continue }
      for u in Array(b.uses) where u.instruction is EndBorrowInst { c.erase(instruction: u.instruction) }
      b.replace(with: m, c)
    }
  }
  m.replace(with: copy.operand.value, c)
  c.erase(instruction: copy)
}

// MARK: - The pass

func soptPostOrder(_ f: Function) -> [BasicBlock] {
  var r: [BasicBlock] = [], work: [(block: BasicBlock, next: Int)] = [(f.entryBlock, 0)], seen: Set<SwiftObject> = [SwiftObject(f.entryBlock)]
  while let (b, i) = work.last {
    let s = b.successors
    if i == s.count { r.append(b); work.removeLast(); continue }
    work[work.count - 1].next += 1
    if seen.insert(SwiftObject(s[i])).inserted { work.append((s[i], 0)) }
  }
  return r
}

let soptMoveOnlyChecker = FunctionPass(name: "sil-move-only-checker") { (f: Function, c: FunctionPassContext) in
  soptCheckMoves(f, c, checksValues: true, checksAddresses: true)
}
/// Upstream's tests run the two halves by themselves.
let soptMoveOnlyObjectChecker = FunctionPass(name: "sil-move-only-object-checker") { (f: Function, c: FunctionPassContext) in
  soptCheckMoves(f, c, checksValues: true, checksAddresses: false)
}
let soptMoveOnlyAddressChecker = FunctionPass(name: "sil-move-only-address-checker") { (f: Function, c: FunctionPassContext) in
  soptCheckMoves(f, c, checksValues: false, checksAddresses: true)
}

/// The first step for every marked value, which upstream's tests run by itself.
let soptMoveOnlyTakingApart = FunctionPass(name: "sil-move-only-borrow-to-destructure") { (f: Function, c: FunctionPassContext) in
  let errors = SoptMoveErrors(f)
  for b in f.blocks {
    for i in Array(b.instructions) {
      guard let m = i as? SoptMark, m.type.isObject else { continue }
      if !SoptTakingApart.run(m, m, errors, c, always: true) { errors.notUnderstood(m) }
    }
  }
  if errors.count > 0 { soptCleanUp(f, c) }
}

private func soptCheckMoves(_ f: Function, _ c: FunctionPassContext, checksValues: Bool, checksAddresses: Bool) {
  if f.wasDeserializedCanonical { return }
  if f.hasSemanticsAttribute("sil.optimizer.moveonly.diagnostic.ignore") { soptCleanUp(f, c); return }
  let errors = SoptMoveErrors(f)
  var values: [SoptMark] = [], addresses: [SoptMark] = []
  for b in f.blocks { for i in b.instructions { if let m = i as? SoptMark, m.type.isObject { values.append(m) } } }
  if checksValues && !values.isEmpty {
    completeLifetimes(in: f, c)
    for m in values { if !soptCheckValue(m, errors, c) { errors.notUnderstood(m) } }
    for m in values.reversed() where !errors.hasError(m) { soptRemove(m, c) }
  }
  for b in soptPostOrder(f) { for i in b.instructions.reversed() { if let m = i as? SoptMark, m.type.isAddress { addresses.append(m) } } }
  if checksAddresses && !addresses.isEmpty {
    completeLifetimes(in: f, c)
    for m in addresses {
      var v = SoptVariable(m, errors, c)
      if !v.check() { errors.notUnderstood(m) }
      m.replace(with: m.operand.value, c)
    }
  }
  if errors.count == 0 {
    for i in f.instructions where i.soptCopiesNoncopyable { errors.report(nil, .sil_movechecking_bug_missed_copy, at: i) }
  }
  let isWholePass = checksValues && checksAddresses
  if errors.count > 0 && isWholePass {
    let ignore = f.bridged.node.module.ast.string("sil.optimizer.moveonly.diagnostic.ignore")
    f.bridged.node.nsilSemanticsAttrs.append(ignore)
  }
  soptCleanUp(f, c, checksBorrows: isWholePass)
}

extension Instruction {
  fileprivate var soptCopiesNoncopyable: Bool {
    switch self {
    case let i as CopyValueInst: return i.operand.value.type.isMoveOnly
    case let i as LoadInst: return i.loadOwnership == .copy && i.type.isMoveOnly
    case let i as CopyAddrInst: return !i.isTakeOfSource && i.source.type.isMoveOnly
    default: return false
    }
  }
}

/// The compiler has stopped with errors already, or there is nothing left to do here.
private func soptCleanUp(_ f: Function, _ c: FunctionPassContext, checksBorrows: Bool = true) {
  for b in f.blocks {
    for i in b.instructions {
      if let l = i as? LoadBorrowInst { if l.isUnchecked && checksBorrows { l.bridged.node.flags[NsilBit.unchecked] = false }; continue }
      if let m = i as? SoptMark { m.replace(with: m.operand.value, c); continue }
      if !i.soptCopiesNoncopyable { continue }
      let b = Builder(before: i, c)
      switch i {
      case let l as LoadInst:
        let borrow = b.createLoadBorrow(fromAddress: l.address), copy = b.bridged.createExplicitCopyValue(borrow.bridged).instruction as! ExplicitCopyValueInst
        b.createEndBorrow(of: borrow)
        l.replace(with: copy, c)
      case let x as CopyAddrInst:
        _ = b.bridged.createExplicitCopyAddr(x.source.bridged, x.destination.bridged, false, x.isInitializationOfDestination)
        c.erase(instruction: x)
      case let x as CopyValueInst: x.replace(with: b.bridged.createExplicitCopyValue(x.operand.value.bridged).instruction as! ExplicitCopyValueInst, c)
      default: break
      }
    }
  }
}
