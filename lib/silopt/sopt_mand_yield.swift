// "yield-once-check": `read` and `modify` accessors yield exactly once on every way to a return
// (lib/SILOptimizer/Mandatory/YieldOnceCheck.cpp). Only errors: the code stays.

let soptYieldOnceCheck = FunctionPass(name: "yield-once-check") { (f: Function, c: FunctionPassContext) in
  let kind = f.bridged.node.nsilType.node.function?.coroutineKind ?? 0
  if kind == 1 || kind == 3 {    // yield_once, yield_once_2
    SoptYieldCheck(f).run()
  }
}

private struct SoptYieldCheck {
  /// At the start of a block: whether there was a yield. In a conflict, the predecessors that say
  /// yes and no.
  private enum State { case before, after(Instruction), conflict(Instruction, yields: BasicBlock, not: BasicBlock) }
  private let f: Function
  init(_ f: Function) { self.f = f }

  func run() {
    var states: [SwiftObject: State] = [SwiftObject(f.entryBlock): .before]
    var work = [f.entryBlock], first = 0, early: Instruction? = nil
    while first < work.count {
      let b = work[first]
      first += 1
      var s = states[SwiftObject(b)]!
      switch b.terminator {
      case let r as ReturnInst:
        // Another path may have a better error.
        if case .before = s { if early == nil { early = r }; continue }
        if case .conflict(_, let a, let n) = s {
          f.soptDiagnose(.possible_return_before_yield, at: r.location)
          explain(a, n, states)
          return
        }
      case let y as YieldInst:
        switch s {
        case .before: s = .after(y)
        case .after(let i), .conflict(let i, _, _):
          f.soptDiagnose(.multiple_yields, at: y.location)
          f.soptDiagnose(.previous_yield, at: i.location)
          return
        }
      default: break
      }
      for n in b.successors {
        guard let old = states[SwiftObject(n)] else {
          states[SwiftObject(n)] = s
          work.append(n)
          continue
        }
        let new: State
        switch (old, s) {
        case (.conflict, _), (.before, .before), (.after, .after): continue
        case (_, .conflict): new = s
        case (.before, .after(let y)): new = .conflict(y, yields: b, not: other(n, b, states))
        case (.after(let y), .before): new = .conflict(y, yields: other(n, b, states), not: b)
        }
        states[SwiftObject(n)] = new
        work.append(n)
      }
    }
    if let early { f.soptDiagnose(.return_before_yield, at: early.location) }
  }

  /// The predecessor that the block's state came from.
  private func other(_ b: BasicBlock, _ not: BasicBlock, _ states: [SwiftObject: State]) -> BasicBlock {
    b.predecessors.first { $0 != not && states[SwiftObject($0)] != nil } ?? not
  }

  /// The branch where the way without a yield starts.
  private func explain(_ yields: BasicBlock, _ not: BasicBlock, _ states: [SwiftObject: State]) {
    func before(_ b: BasicBlock, _ visit: (BasicBlock) -> Bool) {
      var work = [b], first = 0, seen: Set<SwiftObject> = [SwiftObject(b)]
      while first < work.count {
        let x = work[first]
        first += 1
        if states[SwiftObject(x)] != nil, !visit(x) { return }
        for p in x.predecessors where seen.insert(SwiftObject(p)).inserted { work.append(p) }
      }
    }
    var withYield: Set<SwiftObject> = [], without: Set<SwiftObject> = [], common: BasicBlock? = nil
    before(yields) { withYield.insert(SwiftObject($0)); return true }
    before(not) {
      if withYield.contains(SwiftObject($0)) { common = $0; return false }
      without.insert(SwiftObject($0))
      return true
    }
    guard let common, let to = common.successors.first(where: { without.contains(SwiftObject($0)) }) else { return }
    let at = to.instructions.first!.location
    switch common.terminator {
    case let c as CondBranchInst: f.soptDiagnose(.branch_doesnt_yield, [c.trueBlock == to ? "1" : "0"], at: c.location)
    case let t as TryApplyInst: f.soptDiagnose(.try_branch_doesnt_yield, [t.errorBlock == to ? "1" : "0"], at: t.location)
    case let s as SwitchEnumInstBase:
      guard let i = s.getUniqueCase(forSuccessor: to) else { return f.soptDiagnose(.case_doesnt_yield, ["0"], at: at) }
      if s.enumOp.type.canonicalType.isOptional { return f.soptDiagnose(.case_doesnt_yield, [i == 0 ? "1" : "2"], at: at) }
      let cases = (s.enumOp.type.nominal as? EnumDecl)?.nsilCases ?? []
      f.soptDiagnose(.named_case_doesnt_yield, ["'" + (i < cases.count ? cases[i].userFacingName.string : "") + "'"], at: at)
    case let s as SwitchValueInst:
      let i = s.successors.firstIndex { $0 == to }!
      if i >= s.operands.count - 1 { return f.soptDiagnose(.case_doesnt_yield, ["0"], at: at) }
      let n = i + 1, isTeen = n % 100 / 10 == 1
      f.soptDiagnose(.switch_value_case_doesnt_yield, [String(n) + (isTeen ? "th" : n % 10 == 1 ? "st" : n % 10 == 2 ? "nd" : n % 10 == 3 ? "rd" : "th")], at: at)
    default: break
    }
  }
}
