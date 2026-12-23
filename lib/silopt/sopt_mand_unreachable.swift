// "diagnose-unreachable": terminators whose way is known, and warnings about the code that
// nobody gets to (lib/SILOptimizer/Mandatory/DiagnoseUnreachable.cpp).

extension Function {
  /// Reports to the module's `diagnosticHandler`.
  func soptDiagnose(_ id: NsilDiagID, _ arguments: [String] = [], at l: Location,
                    fixIts: [(start: swift.SourceLoc, length: Int, text: String)] = []) {
    var d = NsilDiagnostic(id: id, arguments: arguments, location: l.bridged.getSourceLocation(), fixIts: fixIts)
    if l.bridged.isFilenameAndLocation() { d.filePosition = l.bridged.getFilenameAndLocation() }
    bridged.node.module.ast.diagnose(d)
  }
  func soptSourceNode(_ l: Location) -> NsilSourceNode? { bridged.node.module.ast.sourceNode?(l.bridged) }
}

private enum SoptReason { case branch(isAlwaysTrue: Bool), enumSwitch, noReturn }

/// The enum case that a temporary was initialised with, if that happens once and nothing else
/// can write to it.
private func soptOnlyCase(_ s: SwitchEnumAddrInst) -> Int? {
  guard let slot = s.enumOp as? AllocStackInst else { return nil }
  /// Uses, through projections.
  func forEachUse(of v: Value, _ body: (Operand) -> Bool) -> Bool {
    var work = Array(v.uses)
    while let u = work.popLast() {
      switch u.instruction {
      case let p as SingleValueInstruction where p is StructElementAddrInst || p is TupleElementAddrInst || p is UncheckedTakeEnumDataAddrInst
        || p is RefElementAddrInst || p is RefTailAddrInst || p is ProjectBoxInst || p is IndexAddrInst && p.operands[1].value is IntegerLiteralInst:
        work += p.uses
      default: if !body(u) { return false }
      }
    }
    return true
  }
  var inject: InjectEnumAddrInst? = nil, payload: InitEnumDataAddrInst? = nil
  let isTemporary = forEachUse(of: slot) { u in
    switch u.instruction {
    case let i where i == s: return true
    case is LoadInst, is LoadBorrowInst, is DeallocStackInst, is DestroyAddrInst: return true
    case let c as CopyAddrInst: return u != c.destinationOperand && !c.isTakeOfSource
    case let p as InitEnumDataAddrInst:
      if payload != nil { return false }
      payload = p
      return true
    case let i as InjectEnumAddrInst:
      if inject != nil { return false }
      inject = i
      return true
    default: return false
    }
  }
  guard isTemporary, let inject else { return nil }
  guard let payload else { return inject.caseIndex }
  var stores = 0
  let isInitialized = forEachUse(of: payload) { u in
    stores += 1
    if stores > 1 { return false }
    if let c = u.instruction as? CopyAddrInst { return u == c.destinationOperand && c.isInitializationOfDestination }
    return u.instruction is StoreInst
  }
  return isInitialized && stores == 1 ? inject.caseIndex : nil
}

/// Gives a block's arguments up if all branches to it pass the same.
private func soptPropagateArguments(to b: BasicBlock, _ c: FunctionPassContext) {
  if b.arguments.isEmpty { return }
  var values: [Value] = [], branches: [Instruction] = []
  for p in b.predecessors {
    guard let i = p.terminator as? BranchInst else { return }
    let v = i.operands.map { $0.value }
    if branches.isEmpty { values = v } else if !zip(values, v).allSatisfy({ $0 == $1 }) { return }
    branches.append(i)
  }
  if branches.isEmpty { return }
  for i in branches { Builder(before: i, c).createBranch(to: b) }
  for (a, v) in zip(b.arguments, values) {
    if let f = a.uses.lazy.compactMap({ $0.instruction as? BorrowedFromInst }).first(where: { $0.borrowedValue == a }) { f.replace(with: v, c) } else { a.uses.replaceAll(with: v, c) }
  }
  b.eraseAllArguments(c)
  soptDeleteAll(branches, c)
}

private struct SoptUnreachable {
  let f: Function
  let c: FunctionPassContext
  /// Blocks that lost a way in, and why.
  var suspects: [(block: BasicBlock, reason: SoptReason, location: Location)] = []
  var known: Set<SwiftObject> = [], reported: Set<SwiftObject> = []

  mutating func suspect(_ b: BasicBlock, _ r: SoptReason, _ l: Location) {
    if known.insert(SwiftObject(b)).inserted { suspects.append((b, r, l)) }
  }

  // MARK: Terminators

  mutating func fold(_ b: BasicBlock) -> Bool {
    let t = b.terminator, l = t.location, isUsers = l.bridged.location.kind == .regular
    switch t {
    case let t as CondBranchInst:
      guard let v = (t.condition as? IntegerLiteralInst)?.value else { return false }
      let isTrue = v != 0, dead = isTrue ? t.falseBlock : t.trueBlock
      Builder(before: t, c).createBranch(to: isTrue ? t.trueBlock : t.falseBlock)
      // #available and the like are true here and may not be elsewhere.
      if isUsers && f.soptSourceNode(l)?.kind != .statementCondition { suspect(dead, .branch(isAlwaysTrue: isTrue), l) }
    case let t as SwitchEnumInst:
      guard let e = t.enumOp as? EnumInst else { return false }
      return fold(t, e.caseIndex, e, isUsers)
    case let t as SwitchEnumAddrInst:
      guard let k = soptOnlyCase(t) else { return false }
      return fold(t, k, nil, isUsers)
    case let t as SwitchValueInst:
      guard let v = t.operands[0].value as? IntegerLiteralInst else { return false }
      let n = t.operands.count - 1, targets = t.successors
      var live = targets.count > n ? targets[n] : nil
      for k in 0 ..< n {
        guard let x = t.operands[k + 1].value as? IntegerLiteralInst, let a = x.value, let b = v.value else { return false }
        if a == b { live = targets[k] }
      }
      guard let live else { return false }
      Builder(before: t, c).createBranch(to: live)
    default: return false
    }
    soptDeleteAll([t], c)
    return true
  }

  /// `e`: the value, if there is one.
  private mutating func fold(_ t: SwitchEnumInstBase, _ k: Int, _ e: EnumInst?, _ isUsers: Bool) -> Bool {
    let n = t.caseIndices.firstIndex(of: k), fallback = t.getSuccessorForDefault()
    // A switch that doesn't cover everything ends in `unreachable`, and that is an error later.
    if n == nil && fallback?.terminator is UnreachableInst { return false }
    guard let live = n.map({ t.successors[$0] }) ?? fallback else { return false }
    let make = Builder(before: t, c)
    if let e, let a = live.arguments.first {
      make.createBranch(to: live, arguments: [n == nil ? e : make.createUncheckedEnumData(enum: e, caseIndex: k, resultType: a.type)])
    } else { make.createBranch(to: live) }
    if isUsers {
      if t.numCases > 1 { suspect(t.successors[n == 0 ? 1 : 0], .enumSwitch, t.location) }
      else if t.numCases == 1, let fallback { suspect(n == 0 ? fallback : t.successors[0], .enumSwitch, t.location) }
    }
    soptDeleteAll([t], c)
    return true
  }

  mutating func simplify(_ b: BasicBlock) {
    if fold(b) { return }
    let next = Array(b.successors)
    if let (l, isDiagnosed) = soptFoldNoReturn(b, c), !isDiagnosed, l.bridged.location.kind == .regular {
      for s in next { suspect(s, .noReturn, l) }
    }
  }

  // MARK: Blocks

  mutating func removeDeadBlocks() {
    var reachable = BasicBlockWorklist(c)
    defer { reachable.deinitialize() }
    reachable.pushIfNotVisited(f.entryBlock)
    while let b = reachable.pop() { reachable.pushIfNotVisited(contentsOf: b.successors) }
    let dead = f.blocks.filter { !reachable.hasBeenPushed($0) }
    if dead.isEmpty { return }
    for s in suspects where !reachable.hasBeenPushed(s.block) { diagnose(s, reachable) }
    for b in dead { soptDeleteAll([b.terminator], areUnreachable: true, c) }
    var all: [Instruction] = []
    for b in dead { all += b.instructions }
    soptDeleteAll(all, areUnreachable: true, c)
    let gone = Set(dead.map { SwiftObject($0) })
    suspects.removeAll { gone.contains(SwiftObject($0.block)) }
    for b in dead { c.erase(block: b) }
  }

  /// Warns about the first thing in the block, or in what only it leads to, that a user has written.
  private mutating func diagnose(_ s: (block: BasicBlock, reason: SoptReason, location: Location), _ reachable: BasicBlockWorklist) {
    var work = [s.block], visited: Set<SwiftObject> = []
    next: while let b = work.popLast() {
      if !visited.insert(SwiftObject(b)).inserted { continue }
      for i in b.instructions {
        let l = i.location.bridged.location
        if l.kind == .implicitReturn || l.isAutoGenerated { continue next }
        // Other modules' code.
        if l.isFileName && !c.bridgedPassContext.context.manager.options.warnsAboutFileLocations { continue }
        if !i.soptIsUserCode || reported.contains(SwiftObject(b)) { continue }
        report(i.location, s.reason, s.location)
        reported.insert(SwiftObject(b))
        return
      }
      for n in b.successors.reversed() where !n.predecessors.contains(where: { reachable.hasBeenPushed($0) }) { work.append(n) }
    }
  }

  private func report(_ l: Location, _ r: SoptReason, _ cause: Location) {
    let node = f.soptSourceNode(cause)
    switch r {
    case .branch(let isAlwaysTrue):
      f.soptDiagnose(.unreachable_code, at: l)
      f.soptDiagnose(.unreachable_code_branch, [isAlwaysTrue ? "1" : "0"], at: cause)
    case .enumSwitch:
      guard let node, node.kind == .switch else { return }
      f.bridged.node.module.ast.diagnose(NsilDiagnostic(id: .switch_on_a_constant, arguments: [], location: node.subject, fixIts: []))
      f.soptDiagnose(.unreachable_code_note, at: l)
    case .noReturn:
      if node?.kind == .explicitCast { return }
      f.soptDiagnose(.unreachable_code, at: l)
      f.soptDiagnose(.call_to_noreturn_note, at: cause)
    }
  }
}

/// Also runs on other modules' functions: constant propagation finds new things in them.
/// Not here: the cases of a switch that are unavailable, since declarations don't say so.
let soptDiagnoseUnreachable = FunctionPass(name: "diagnose-unreachable") { (f: Function, c: FunctionPassContext) in
  var u = SoptUnreachable(f: f, c: c)
  for b in f.blocks { u.simplify(b) }
  u.removeDeadBlocks()
  for b in f.blocks { soptPropagateArguments(to: b, c) }
  for b in f.blocks { u.simplify(b) }
  u.removeDeadBlocks()
  if c.needBreakInfiniteLoops { breakInfiniteLoops(in: f, c) }
  if c.needCompleteLifetimes { completeLifetimes(in: f, c) }
}
