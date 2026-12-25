// Inlining that has to happen whatever the optimisation: "mandatory-inlining" for transparent
// functions, "inline-always-inlining" for `@inline(always)`
// (lib/SILOptimizer/Mandatory/MandatoryInlining.cpp). Callees first; a circle is an error.
// Upstream recurses along the calls, here there is a stack.

private enum SoptMandatoryInline { case transparent, always }

/// The function that a call reaches, also through a closure that is made in the same function.
private struct SoptInlineTarget {
  var callee: Function
  var arguments: [Value]
  var substitutions: SubstitutionMap
  var closure: PartialApplyInst? = nil
}

/// ConvertFunctionInst::onlyConvertsSubstitutions, onlyConvertsSendable, and from a function
/// without a context to one that doesn't escape.
private func soptConvertsNothing(_ c: ConvertFunctionInst) -> Bool {
  guard let from = c.fromFunction.type.bridged.ast.node.function, let to = c.type.bridged.ast.node.function else { return false }
  if from.nsilUnsubstituted().isSame(to.nsilUnsubstituted()) { return true }
  let a = from.copy(), b = to.copy()
  a.isSendable = false
  b.isSendable = false
  if a.isSame(b) { return true }
  if from.representation == .Thick || from.representation == .Block { return false }
  let e = to.copy()
  e.isNoEscape = false
  return from.isSame(e)
}

private func soptStripConversions(_ v: Value) -> Value {
  var v = v.lookThoughOwnershipInstructions
  while let c = v as? ConvertFunctionInst, soptConvertsNothing(c) { v = c.fromFunction.lookThoughOwnershipInstructions }
  if v is ConvertFunctionInst { return v }
  if v is MarkDependenceInst {
    while let m = v as? MarkDependenceInst { v = m.value }
    return v
  }
  guard let c = v as? ConvertEscapeToNoEscapeInst, let from = c.fromFunction.type.bridged.ast.node.function,
        let to = c.type.bridged.ast.node.function?.copy() else { return v }
  to.isNoEscape = false
  return from.isSame(to) ? c.fromFunction.lookThoughOwnershipInstructions : v
}

/// What is known about a box with one closure in it.
private struct SoptBoxedClosure {
  let box: AllocBoxInst, project: ProjectBoxInst, store: StoreInst?, destroy: Instruction?

  /// Nil if there are other uses. `load`: one that is all right.
  init?(_ address: Value, load: LoadInst?) {
    guard let p = address as? ProjectBoxInst, let b = p.box as? AllocBoxInst else { return nil }
    var destroy: Instruction? = nil, store: StoreInst? = nil
    for u in b.uses {
      let i = u.instruction
      if destroy == nil, i is StrongReleaseInst || i is DestroyValueInst { destroy = i; continue }
      if i != p { return nil }
    }
    for u in p.uses {
      if let load, u.instruction == load { continue }
      guard let s = u.instruction as? StoreInst else { return nil }
      if load != nil && (store != nil || s.parentBlock != b.parentBlock) { return nil }
      store = s
    }
    box = b; project = p; self.store = store; self.destroy = destroy
  }
}

/// The points where a value that `use` consumes has to be destroyed on the other ways, and
/// whether `use` is in a loop that doesn't contain the value
/// (LinearLifetimeChecker::completeConsumingUseSet).
private func soptLeaks(of def: Instruction, consumedBy use: Instruction, _ c: FunctionPassContext) -> (blocks: [BasicBlock], inLoop: Bool) {
  let begin = def.parentBlock, end = use.parentBlock
  if begin == end { return ([], false) }
  var visited = BasicBlockSet(c), inLoop = false, work: [BasicBlock] = [], leaks: [BasicBlock] = []
  defer { visited.deinitialize() }
  visited.insert(end)
  func add(_ p: BasicBlock) {
    if p == end {
      inLoop = true
      for s in p.successors where !visited.contains(s) && !leaks.contains(where: { $0 == s }) { leaks.append(s) }
    }
    if visited.insert(p) { work.append(p) }
  }
  for p in end.predecessors { add(p) }
  while let b = work.popLast() {
    leaks.removeAll { $0 == b }
    for s in b.successors where !visited.contains(s) && !leaks.contains(where: { $0 == s }) { leaks.append(s) }
    if b != begin { for p in b.predecessors { add(p) } }
  }
  return (leaks, inLoop)
}

private struct SoptMandatoryInliner {
  let what: SoptMandatoryInline
  let c: FunctionPassContext
  let f: Function

  init(_ what: SoptMandatoryInline, _ f: Function, _ c: FunctionPassContext) { self.what = what; self.f = f; self.c = c }

  // MARK: What is called

  func target(of a: FullApplySite) -> SoptInlineTarget? {
    var v = a.callee.lookThoughOwnershipInstructions
    if let l = v as? LoadInst {
      guard let s = SoptBoxedClosure(l.address, load: l)?.store else { return nil }
      v = s.source.lookThoughOwnershipInstructions
    }
    v = soptStripConversions(v)
    var arguments = Array(a.arguments), closure: PartialApplyInst? = nil
    if let p = v as? PartialApplyInst {
      arguments += p.arguments
      closure = p
      v = p.callee.lookThoughOwnershipInstructions
    } else if let t = v as? ThinToThickFunctionInst { v = t.operand.value.lookThoughOwnershipInstructions }
    guard let r = soptStripConversions(v) as? FunctionRefInst else { return nil }
    var callee = r.referencedFunction
    switch callee.bridged.getLoweredFunctionTypeInContext().getRawType().node.function!.representation {
    case .CFunctionPointer, .COMMethod, .CXXMethod, .ObjCMethod, .Block: return nil
    default: break
    }
    switch what {
    case .transparent: if !callee.isTransparent { return nil }
    case .always: if callee.inlineStrategy != .always && !(callee.isTransparent && callee.thunkKind != .noThunk) { return nil }
    }
    if !callee.isDefinition && !c.loadFunction(function: callee, loadCalleesRecursively: false) { return nil }
    if what == .transparent, let c = c.bridgedPassContext.manager.onDemand?.copies[SwiftObject(callee)] { callee = c.getAs(Function.self) }
    if !callee.canBeInlinedIntoCaller(withSerializedKind: f.serializedKind) { return nil }
    return SoptInlineTarget(callee: callee, arguments: arguments, substitutions: closure?.substitutionMap ?? a.substitutionMap, closure: closure)
  }

  /// The call through a table as a direct one, if possible.
  func devirtualize(_ a: FullApplySite) -> FullApplySite {
    let operands = a.operands.compactMap { $0.value.definingInstruction }
    guard let new = c.tryDevirtualize(apply: a, isMandatory: false) else { return a }
    let d = SoptDeleter(c)
    for o in operands { d.trackIfDead(o) }
    d.cleanUp()
    return new.nsilAsFullApplySite!
  }

  // MARK: One call

  /// Returns the last block to look at again. Nil: it can't be inlined.
  func inline(_ a: FullApplySite, _ target: SoptInlineTarget) -> BasicBlock? {
    if let b = a as? BeginApplyInst, !b.canInline { return nil }
    var target = target
    if let p = target.closure, !p.isOnStack { keepCaptures(p, a, &target) }
    if a is BeginApplyInst || target.callee.hasOwnership && !f.hasOwnership { c.notifyInvalidatedStackNesting() }

    let cleaner = SoptClosureCleaner(c), deleter = SoptDeleter(c)
    deleter.willDelete = { cleaner.record($0) }
    cleaner.record(a)
    let operands = a.operands.compactMap { $0.value.definingInstruction }
    let last = c.bridgedPassContext.inline(a, target.callee, target.substitutions, target.arguments, what == .transparent)
    for i in operands { deleter.trackIfDead(i) }
    deleter.cleanUp()
    cleaner.cleanUp()
    return last
  }

  /// What the closure has captured lives until after the call, also if an earlier call or
  /// the end of its variable destroys the closure (fixupReferenceCounts).
  private func keepCaptures(_ p: PartialApplyInst, _ a: FullApplySite, _ target: inout SoptInlineTarget) {
    let info = p.bridged.ApplySite_getSubstitutedCalleeType().node.function!, ownership = f.hasOwnership
    let first = info.parameters.count - p.argumentOperands.count, offset = target.arguments.count - p.argumentOperands.count
    let location = p.location.asAutoGenerated
    let isLexical = p.uses.contains { ($0.instruction as? MoveValueInst)?.isLexical ?? false }
    func before(_ i: Instruction) -> Builder { Builder(before: i, location: location, c) }
    func afterCall(_ body: (Builder) -> ()) {
      switch a {
      case let t as TryApplyInst: for b in [t.normalBlock, t.errorBlock] { body(before(b.instructions.first!)) }
      case let b as BeginApplyInst:
        for u in Array(b.token.uses.map { $0.instruction }) where u is EndApplyInst || u is AbortApplyInst || u is EndBorrowInst {
          body(before(u.next!))
        }
      default: body(before(a.next!))
      }
    }
    func destroy(_ v: Value, _ b: Builder) { if ownership { b.createDestroyValue(operand: v) } else { soptEmitRelease(v, b, c) } }
    func copy(_ v: Value) -> Value {
      if ownership { return before(p).createCopyValue(operand: v) }
      soptEmitRetain(v, before(p))
      return v
    }
    let leaks = soptLeaks(of: p, consumedBy: a, c)
    func atLeaks(_ body: (Builder) -> ()) { for b in leaks.blocks { body(before(b.instructions.first!)) } }

    for (i, o) in p.argumentOperands.enumerated() {
      var v = o.value
      if v.type.isTrivial(in: f) { continue }
      switch info.parameters[first + i].convention {
      case .Indirect_Inout, .Indirect_InoutAliasable, .Pack_Inout: continue
      case .Indirect_In_Guaranteed:
        let s = before(p).createAllocStack(v.type.objectType)
        before(p).createCopyAddr(from: v, to: s, takeSource: false, initializeDest: true)
        func end(_ b: Builder) {
          b.createDestroyAddr(address: s)
          b.createDeallocStack(s)
        }
        atLeaks(end)
        if !leaks.inLoop { afterCall(end) }
        c.notifyInvalidatedStackNesting()
        v = s
      case .Direct_Guaranteed:
        if isLexical && v.ownership == .owned {
          // The closure was what kept the argument alive.
          let m = before(p).bridged.createMoveValue(v.bridged, true, false, false).getAs(MoveValueInst.self)
          o.set(to: m, c)
          v = m
        }
        let copied = copy(v)
        v = ownership ? before(p).createBeginBorrow(of: copied) : copied
        func end(_ b: Builder) {
          if ownership { b.createEndBorrow(of: v) }
          destroy(copied, b)
        }
        atLeaks(end)
        if !leaks.inLoop { afterCall(end) }
      case .Direct_Unowned:
        v = copy(v)
        atLeaks { destroy(v, $0) }
        afterCall { destroy(v, $0) }
      case .Direct_Owned:
        // The callee destroys the copy.
        v = copy(v)
        atLeaks { destroy(v, $0) }
      default: fatalError("silopt: a closure with an argument that can't be captured")
      }
      target.arguments[offset + i] = v
    }
    if p.calleeConvention != .directGuaranteed { afterCall { destroy(a.callee, $0) } }
  }
}

/// Closures that nothing calls any more after inlining.
private final class SoptClosureCleaner {
  private let c: FunctionPassContext
  private var functions: [Instruction?] = []

  init(_ c: FunctionPassContext) { self.c = c }

  /// `i` is about to go: the functions that it used may be dead then.
  func record(_ i: Instruction) {
    if i is DebugValueInst || i is DebugStepInst { return }
    if let k = functions.firstIndex(where: { $0 == i }) { functions[k] = nil }
    for o in i.operands where o.value.type.isFunction {
      if let d = o.value.definingInstruction, !functions.contains(where: { $0 == d }) { functions.append(d) }
    }
  }

  func cleanUp() {
    var next = 0
    while next < functions.count {
      if let i = functions[next], !i.isDeleted, let v = i as? SingleValueInstruction { cleanUp(v) }
      next += 1
    }
  }

  /// The closure that was stored in the box of `v`, which goes (cleanupLoadedCalleeValue).
  private func unbox(_ v: Value) -> Value? {
    var address = v
    if let l = v as? LoadInst {
      address = l.address
      guard let p = address as? ProjectBoxInst, p.box is AllocBoxInst else { return nil }
      if l.parentFunction.hasOwnership {
        guard let u = l.uses.singleUse?.instruction as? DestroyValueInst else { return nil }
        c.erase(instruction: u)
      } else if !l.uses.isEmpty { return nil }
      c.erase(instruction: l)
    }
    guard let b = SoptBoxedClosure(address, load: nil), b.project.uses.singleUse != nil || b.project.uses.isEmpty else { return nil }
    let value = b.store?.source
    if let s = b.store { c.erase(instruction: s) }
    if let d = b.destroy {
      if let value {
        let x = Builder(before: d, c)
        if d is DestroyValueInst { x.createDestroyValue(operand: value) } else { soptEmitRelease(value, x, c) }
      }
      c.erase(instruction: d)
    }
    c.erase(instruction: b.project)
    c.erase(instruction: b.box)
    return value
  }

  /// cleanupCalleeValue
  private func cleanUp(_ value: SingleValueInstruction) {
    var v = (unbox(value) ?? value).lookThoughOwnershipInstructions
    if let i = v.definingInstruction, i.isDeleted { return }
    var source = v
    if let x = v as? ConvertFunctionInst { source = x.fromFunction.lookThoughOwnershipInstructions }
    else if let x = v as? ConvertEscapeToNoEscapeInst { source = x.fromFunction.lookThoughOwnershipInstructions }
    if let p = source as? PartialApplyInst {
      let callee = p.callee
      if !c.tryDeleteDeadClosure(closure: p) { return }
      c.notifyInvalidatedStackNesting()
      v = callee
    } else if let t = source as? ThinToThickFunctionInst {
      let callee = t.callee
      if !c.tryDeleteDeadClosure(closure: t) { return }
      v = callee
    }
    v = v.lookThoughOwnershipInstructions
    if let x = v as? ConvertFunctionInst {
      let d = SoptDeleter(c)
      d.trackIfDead(x)
      d.cleanUp()
    } else if let r = v as? FunctionRefInst, r.uses.isEmpty { c.erase(instruction: r) }
  }
}

// MARK: All functions

/// mergeBasicBlocks: the inliner splits blocks at calls.
func soptMergeStraightBlocks(in f: Function, _ c: FunctionPassContext) {
  // No loop is made or lost here, though blocks are erased.
  let breakLoops = c.needBreakInfiniteLoops
  defer { c.setNeedBreakInfiniteLoops(to: breakLoops) }
  var next = f.blocks.first
  while let b = next {
    guard let t = b.terminator as? BranchInst, let to = b.successors.first, to != b, to.singlePredecessor != nil else { next = b.next; continue }
    for (a, o) in zip(to.arguments, t.operands) { a.uses.replaceAll(with: o.value, c) }
    to.eraseAllArguments(c)
    c.erase(instruction: t)
    to.moveAllInstructions(toEndOf: b, c)
    c.erase(block: to)
    c.notifyBranchesChanged()
  }
}

/// A function whose calls are being looked at, from the last to the first.
private final class SoptInlineFrame {
  let f: Function
  let context: SoptContext
  let inliner: SoptMandatoryInliner
  var block: BasicBlock?
  var next: Instruction?
  /// The call in the frame below that needs this function.
  let caller: Instruction?

  init(_ f: Function, _ what: SoptMandatoryInline, caller: Instruction?, _ c: BridgedPassContext) {
    self.f = f
    self.caller = caller
    context = soptContext(of: f, in: c)
    inliner = SoptMandatoryInliner(what, f, FunctionPassContext(_bridged: context.bridged))
    enter(f.isDefinition ? f.blocks.reversed().first : nil)
  }

  func enter(_ b: BasicBlock?) {
    block = b
    next = b?.terminator
  }

  func finish() {
    let c = inliner.c
    if f.isDefinition {
      if context.needFixStackNesting { c.fixStackNesting(in: f) }
      if c.removeDeadBlocks(in: f) { c.notifyBranchesChanged() }
      if c.needBreakInfiniteLoops { breakInfiniteLoops(in: f, c) }
      c.setNeedBreakInfiniteLoops(to: false)
      if c.needCompleteLifetimes { completeLifetimes(in: f, c) }
      c.setNeedCompleteLifetimes(to: false)
    }
    context.finish()
  }
}

private func soptInlineMandatory(_ what: SoptMandatoryInline, _ m: ModulePassContext, only: Function? = nil) {
  let c = m.bridgedPassContext, onDemand = what == .transparent ? c.manager.onDemand : nil
  var done: Set<SwiftObject> = []
  func isDone(_ f: SwiftObject) -> Bool {
    if done.contains(f) { return true }
    // A copy is of a function that was done.
    return onDemand.map { $0.inlined.contains(f) || $0.copies[f] == nil && f.getAs(Function.self).isCopy } ?? false
  }

  /// All calls in `f`, and before that those in the functions that go into it.
  func run(_ f: Function) {
    if done.contains(SwiftObject(f)) { return }
    var frames = [SoptInlineFrame(f, what, caller: nil, c)], active: Set<SwiftObject> = [SwiftObject(f)]
    while let frame = frames.last {
      guard let i = frame.next else {
        if let b = frame.block { frame.enter(b.previous); continue }
        frame.finish()
        done.insert(SwiftObject(frame.f))
        onDemand?.inlined.insert(SwiftObject(frame.f))
        active.remove(SwiftObject(frame.f))
        frames.removeLast()
        if what == .transparent { c.context.manager.finishTransparent(frame.f) }
        continue
      }
      guard let call = i.nsilAsFullApplySite else { frame.next = i.previous; continue }
      let site = frame.inliner.devirtualize(call)
      frame.next = site
      guard let target = frame.inliner.target(of: site) else { frame.next = site.previous; continue }
      let callee = SwiftObject(target.callee)
      if active.contains(callee) {
        // A circle.
        m.diagnosticEngine.diagnose(what == .transparent ? .circular_transparent : .circular_inlineAlways, at: site.location)
        for x in frames.reversed() { if let call = x.caller { m.diagnosticEngine.diagnose(.note_while_inlining, at: call.location) } }
        for x in frames.reversed() { x.finish() }
        return
      }
      if !isDone(callee) {
        active.insert(callee)
        frames.append(SoptInlineFrame(target.callee, what, caller: site, c))
        continue
      }
      if let last = frame.inliner.inline(site, target) { frame.enter(last) } else { frame.next = site.previous }
    }
  }

  func isWanted(_ f: Function) -> Bool {
    switch f.thunkKind {
    case .noThunk, .backDeployedThunk, .distributedProxyAdapterThunk: return !f.wasDeserializedCanonical
    default: return false
    }
  }
  if let only {
    if isWanted(only) { run(only) }
    return
  }
  for f in m.functions where isWanted(f) {
    run(f)
    if f.isDefinition { m.transform(function: f) { soptMergeStraightBlocks(in: f, $0) } }
    // Most of the standard library goes through here: 600 MB for hello if it all waits.
    c.context.manager.flushInModulePass()
  }
}

let soptMandatoryInlining = ModulePass(name: "mandatory-inlining") { (c: ModulePassContext) in soptInlineMandatory(.transparent, c) }
/// Only for the calls in `f`, and in what goes into it.
func soptMandatoryInlining(of f: Function) -> ModulePass {
  ModulePass(name: "mandatory-inlining") { (c: ModulePassContext) in soptInlineMandatory(.transparent, c, only: f) }
}
let soptInlineAlwaysInlining = ModulePass(name: "inline-always-inlining") { (c: ModulePassContext) in soptInlineMandatory(.always, c) }
