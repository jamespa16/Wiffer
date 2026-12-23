// "access-enforcement-selection": which accesses are checked when the program runs
// (lib/SILOptimizer/Mandatory/AccessEnforcementSelection.cpp). Those of a box that something
// else may hold by then; and those of a captured address if that is so where the closure is used.

private struct SoptCapture {
  let site: ApplySite
  /// Of the callee.
  let index: Int
}

extension Operand {
  /// An address that a closure gets without an exclusive access to it.
  fileprivate var soptCapture: SoptCapture? {
    guard let a = instruction.nsilAsApplySite, a.convention(of: self) == .indirectInoutAliasable,
          let k = a.operandConventions.calleeArgumentIndex(ofOperandIndex: index) else { return nil }
    return SoptCapture(site: a, index: k)
  }
}

/// Arguments of closures whose accesses have to be checked.
private final class SoptDynamicCaptures {
  private var all: [SwiftObject: Set<Int>] = [:]
  func record(_ x: SoptCapture) {
    if let f = x.site.referencedFunction { all[SwiftObject(f), default: []].insert(x.index) }
  }
  func contains(_ a: FunctionArgument) -> Bool { all[SwiftObject(a.parentFunction)]?.contains(a.index) ?? false }
}

/// The accesses of one box.
private struct SoptBoxAccesses {
  let captures: SoptDynamicCaptures
  let c: FunctionPassContext
  private var accesses: [BeginAccessInst] = [], captured: [SoptCapture] = []
  private var escapes: Set<SwiftObject> = []
  /// Blocks with an escape, and those that start after one.
  private var escaping: [BasicBlock] = [], after: Set<SwiftObject> = [], known: Set<SwiftObject> = []

  init(_ box: AllocBoxInst, _ captures: SoptDynamicCaptures, _ c: FunctionPassContext) {
    self.captures = captures; self.c = c
    var boxes: [SingleValueInstruction] = [box], projections: [SingleValueInstruction] = []
    while let b = boxes.popLast() {
      for u in b.uses {
        switch u.instruction {
        case let i as SingleValueInstruction where i is BeginBorrowInst || i is MarkUninitializedInst: boxes.append(i)
        case let i as ProjectBoxInst: projections.append(i)
        case is StrongRetainInst, is StrongReleaseInst, is DestroyValueInst, is DeallocBoxInst, is EndBorrowInst: continue
        case let i:
          escapes.insert(SwiftObject(i))
          if known.insert(SwiftObject(i.parentBlock)).inserted { escaping.append(i.parentBlock) }
        }
      }
    }
    while let p = projections.popLast() {
      for u in p.uses {
        if let m = u.instruction as? MarkUnresolvedNonCopyableValueInst { projections.append(m) }
        else if let a = u.instruction as? BeginAccessInst { if a.enforcement == .unknown { accesses.append(a) } }
        else if let x = u.soptCapture { captured.append(x) }
      }
    }
    var work = escaping
    while let b = work.popLast() {
      for s in b.successors where after.insert(SwiftObject(s)).inserted {
        known.insert(SwiftObject(s))
        work.append(s)
      }
    }
  }

  private func mayHaveEscaped(at i: Instruction) -> Bool {
    let b = i.parentBlock
    if after.contains(SwiftObject(b)) { return true }
    if !known.contains(SwiftObject(b)) { return false }
    var previous = i.previous
    while let p = previous {
      if escapes.contains(SwiftObject(p)) { return true }
      previous = p.previous
    }
    return false
  }

  func select() {
    for a in accesses { a.set(enforcement: isDynamic(a) ? .dynamic : .static, context: c) }
    for x in captured { update(x) }
  }

  private func isDynamic(_ a: BeginAccessInst) -> Bool {
    let ends = Array(a.endAccessInstructions)
    for e in ends where mayHaveEscaped(at: e) { return true }
    if known.isEmpty { return false }
    // An access in a loop, say: the box may escape after the access, and later it starts again.
    let start = a.parentBlock
    var across = BasicBlockSet(c), order: [BasicBlock] = [], work: [BasicBlock] = []
    defer { across.deinitialize() }
    for e in ends where e.parentBlock != start {
      work.append(e.parentBlock)
      while let b = work.popLast() {
        for p in b.predecessors where across.insert(p) {
          order.append(p)
          if p != start { work.append(p) }
        }
      }
    }
    var visited = BasicBlockSet(c)
    defer { visited.deinitialize() }
    for e in ends { visited.insert(e.parentBlock) }
    for b in order { for s in b.successors where !across.contains(s) && visited.insert(s) { work.append(s) } }
    while let b = work.popLast() {
      if known.contains(SwiftObject(b)) { return true }
      for s in b.successors where visited.insert(s) { work.append(s) }
    }
    return false
  }

  /// The closure's accesses are checked if the box may have escaped where it is called or handed on.
  private func update(_ x: SoptCapture) {
    guard let closure = x.site as? PartialApplyInst else {
      if mayHaveEscaped(at: x.site) { captures.record(x) }
      return
    }
    var work: [SingleValueInstruction] = [closure], seen: Set<SwiftObject> = []
    while let v = work.popLast() {
      for u in v.uses {
        switch u.instruction {
        case let i as SingleValueInstruction where i is ConvertEscapeToNoEscapeInst || i is MarkDependenceInst || i is ConvertFunctionInst
          || i is BeginBorrowInst || i is CopyValueInst || i is EnumInst || i is StructInst || i is TupleInst || i is PartialApplyInst:
          if seen.insert(SwiftObject(i)).inserted { work.append(i) }
        case is StrongRetainInst, is StrongReleaseInst, is DebugValueInst, is DestroyValueInst, is RetainValueInst, is ReleaseValueInst,
             is EndBorrowInst, is DeallocStackInst: continue
        case let i: if mayHaveEscaped(at: i) { captures.record(x); return }
        }
      }
    }
  }
}

private struct SoptAccessSelection {
  let captures = SoptDynamicCaptures()

  private enum Source { case fixed, dynamic, box }
  private func source(_ address: Value) -> Source {
    var v = address
    while true {
      switch v {
      case is MarkUninitializedInst, is MarkUnresolvedNonCopyableValueInst, is MoveOnlyWrapperToCopyableAddrInst,
           is CopyableToMoveOnlyWrapperAddrInst, is DropDeinitInst:
        v = (v as! SingleValueInstruction).operands[0].value
      case is ProjectBoxInst, is MoveOnlyWrapperToCopyableBoxInst:
        v = (v as! SingleValueInstruction).operands[0].value
        if let b = v as? BeginBorrowInst { v = b.borrowedValue }
        if let m = v as? MarkUninitializedInst { v = m.operands[0].value }
        return v is AllocBoxInst ? .box : .dynamic
      case let a as FunctionArgument:
        return a.convention == .indirectInoutAliasable && captures.contains(a) ? .dynamic : .fixed
      default: return .fixed
      }
    }
  }

  func process(_ f: Function, _ c: FunctionPassContext) {
    if f.blocks.isEmpty || f.wasDeserializedCanonical { return }
    var reachable = BasicBlockWorklist(c)
    defer { reachable.deinitialize() }
    reachable.pushIfNotVisited(f.entryBlock)
    while let b = reachable.pop() { reachable.pushIfNotVisited(contentsOf: b.successors) }
    let blocks = f.blocks.filter { reachable.hasBeenPushed($0) }
    for b in blocks { for i in b.instructions { if let x = i as? AllocBoxInst { SoptBoxAccesses(x, captures, c).select() } } }
    for b in blocks {
      for i in b.instructions {
        if let a = i as? BeginAccessInst {
          if a.enforcement == .unknown { a.set(enforcement: source(a.address) == .dynamic ? .dynamic : .static, context: c) }
        } else if let a = i.nsilAsApplySite {
          for o in a.argumentOperands { if let x = o.soptCapture, source(o.value) == .dynamic { captures.record(x) } }
        }
      }
    }
  }
}

/// Functions before the closures that they make: those that get an address without exclusive access.
private func soptClosuresLast(_ all: [Function]) -> [Function] {
  var waitsFor: [SwiftObject: Int] = [:], closures: [SwiftObject: [Function]] = [:]
  for f in all {
    var own: Set<SwiftObject> = []
    for b in f.blocks {
      for i in b.instructions {
        guard let a = i.nsilAsApplySite, let g = a.referencedFunction, g != f, a.argumentOperands.contains(where: { $0.soptCapture != nil }),
              own.insert(SwiftObject(g)).inserted else { continue }
        closures[SwiftObject(f), default: []].append(g)
        waitsFor[SwiftObject(g), default: 0] += 1
      }
    }
  }
  var order: [Function] = [], done: Set<SwiftObject> = []
  func add(_ f: Function) {
    var work = [f]
    while let f = work.popLast() {
      if !done.insert(SwiftObject(f)).inserted { continue }
      order.append(f)
      for g in closures[SwiftObject(f)] ?? [] {
        waitsFor[SwiftObject(g)]! -= 1
        if waitsFor[SwiftObject(g)]! == 0 { work.append(g) }
      }
    }
  }
  for f in all where waitsFor[SwiftObject(f), default: 0] == 0 { add(f) }
  // Local functions that call each other.
  for f in all { add(f) }
  return order
}

let soptAccessEnforcementSelection = ModulePass(name: "access-enforcement-selection") { (c: ModulePassContext) in
  let s = SoptAccessSelection()
  for f in soptClosuresLast(Array(c.functions)) { c.transform(function: f) { s.process(f, $0) } }
}
