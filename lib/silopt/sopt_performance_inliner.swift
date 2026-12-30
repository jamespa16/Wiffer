// The performance inliner (lib/SILOptimizer/Transforms/PerformanceInliner.cpp and
// Utils/PerformanceInlinerUtils.cpp): which calls to replace by the callee's code, by what
// the code costs and what the caller could make of it. How it is done: sopt_inline.swift.
// Upstream's cost model without profiles, dynamic exclusivity and autodiff.

let soptEarlyInliner = FunctionPass(name: "early-inline") { soptInlineCalls(in: $0, $1, early: true) }
let soptInliner = FunctionPass(name: "inline") { soptInlineCalls(in: $0, $1, early: false) }

private func soptInlineCalls(in f: Function, _ c: FunctionPassContext, early: Bool) {
  let manager = BridgedPassContext(c._bridged).manager
  var inliner = SoptInliner(f, manager, early: early)
  let calls = inliner.collect()
  if calls.isEmpty { return }
  var fixNesting = false, perhapsDead: [Instruction] = []
  // Backwards: in a block with many calls, each one splits it.
  for i in calls.reversed() {
    let site = i.nsilAsFullApplySite!
    guard let callee = site.referencedFunction, callee.hasOwnership || !f.hasOwnership else { continue }
    if site.inliningCanInvalidateStackNesting { fixNesting = true }
    for o in i.operands { if let d = o.value.definingInstruction { perhapsDead.append(d) } }
    c.inlineFunction(apply: site, mandatoryInline: false)
  }
  soptEraseDead(&perhapsDead, c)
  _ = c.removeDeadBlocks(in: f)
  soptMergeBlocks(in: f, c)
  if fixNesting { c.fixStackNesting(in: f) }
  if f.hasOwnership { updateGuaranteedPhis(in: f, c) }
  if c.needBreakInfiniteLoops { breakInfiniteLoops(in: f, c) }
  if c.needCompleteLifetimes { completeLifetimes(in: f, c) }
  c.notifyBranchesChanged()
  c.notifyInstructionsChanged()
  c.notifyCallsChanged()
  manager.restartPipeline()
}

/// Erases the instructions that have no use but debug_values, and then what only they used.
func soptEraseDead(_ work: inout [Instruction], _ c: FunctionPassContext) {
  while let i = work.popLast() {
    if i.isDeleted { continue }
    if let l = i as? LoadInst, l.loadOwnership != .take {
      if !l.uses.ignoreDebugUses.isEmpty { continue }
    } else if !i.isTriviallyDeadIgnoringDebugUses { continue }
    for o in i.operands { if let d = o.value.definingInstruction { work.append(d) } }
    c.erase(instruction: i)
  }
}

/// Joins a block with its only successor, if that has no other predecessor.
func soptMergeWithSuccessor(_ b: BasicBlock, _ c: FunctionPassContext) -> Bool {
  guard let br = b.terminator as? BranchInst, br.targetBlock != b, br.targetBlock != b.parentFunction.entryBlock,
        br.targetBlock.singlePredecessor == b else { return false }
  let target = br.targetBlock
  for (i, o) in br.operands.enumerated() {
    let a = target.arguments[i]
    if let borrowed = Phi(a)?.borrowedFrom { borrowed.replace(with: o.value, c) } else { a.uses.replaceAll(with: o.value, c) }
  }
  target.eraseAllArguments(c)
  c.erase(instruction: br)
  target.moveAllInstructions(toEndOf: b, c)
  c.erase(block: target)
  return true
}

/// Joins all blocks that can be.
@discardableResult
func soptMergeBlocks(in f: Function, _ c: FunctionPassContext) -> Bool {
  var changed = false, next = f.blocks.first
  while let b = next {
    if soptMergeWithSuccessor(b, c) { changed = true } else { next = b.next }
  }
  return changed
}

// MARK: - Constants

/// What values would be known if the callee were inlined: a rough simulation of SROA, mem2reg
/// and constant propagation. It may be wrong, for example where addresses alias.
private final class SoptConstants {
  /// A field, element or case.
  struct Projection: Equatable { let kind: NsilInstKind; let index: Int }
  struct Integer { let width: Int; let bits: UInt64; let isFromCaller: Bool }

  private let function: SwiftObject
  private let caller: SoptConstants?
  private let call: BridgedInstruction?
  /// From loads (or copies) to the stores (or copies) that wrote what they read.
  private var links: [SwiftObject: SwiftObject] = [:]
  /// What was stored last, by base address; forgotten with each block.
  private var memory: [SwiftObject: SwiftObject] = [:]
  private var integers: [SwiftObject: Integer?] = [:]

  init(_ f: Function, caller: SoptConstants? = nil, call: BridgedInstruction? = nil) {
    function = SwiftObject(f)
    self.caller = caller
    self.call = call
  }

  func beginBlock() { if !memory.isEmpty { memory.removeAll(keepingCapacity: true) } }

  private func content(_ a: SwiftObject) -> SwiftObject? { memory[a] ?? caller?.content(a) }

  func track(_ i: BridgedInstruction) {
    switch i.kind {
    case .loadInst:
      if memory.isEmpty && caller == nil { return }
      if let s = content(base(i.operand(0).obj)) { links[i.obj] = s }
    case .storeInst: memory[base(i.operand(1).obj)] = i.obj
    case .copyAddrInst where !i.getAs(CopyAddrInst.self).isTakeOfSource:
      if let s = content(base(i.operand(0).obj)) {
        links[i.obj] = s
        memory[base(i.operand(1).obj)] = i.obj
      }
    default: break
    }
  }

  private static func instruction(_ v: SwiftObject) -> BridgedInstruction? {
    v.getAs(NsilValueNode.self).nodeKind == .singleValueInstruction ? BridgedInstruction(v) : nil
  }
  /// The value that the caller passes for an argument of this function.
  private func parameter(_ v: SwiftObject) -> SwiftObject? {
    guard let call, v.getAs(NsilValueNode.self).nodeKind == .functionArgument else { return nil }
    let a = v.getAs(FunctionArgument.self)
    if SwiftObject(a.parentFunction) != function { return nil }
    return call.operand(1 + a.index).obj
  }

  private static func addressProjection(_ i: BridgedInstruction) -> Projection? {
    switch i.kind {
    case .structElementAddrInst: return Projection(kind: .structInst, index: i.StructElementAddrInst_fieldIndex())
    case .tupleElementAddrInst: return Projection(kind: .tupleInst, index: i.TupleElementAddrInst_fieldIndex())
    case .refElementAddrInst: return Projection(kind: .refElementAddrInst, index: i.RefElementAddrInst_fieldIndex())
    case .projectBoxInst: return Projection(kind: .projectBoxInst, index: i.ProjectBoxInst_fieldIndex())
    case .refTailAddrInst: return Projection(kind: .refTailAddrInst, index: 0)
    case .uncheckedTakeEnumDataAddrInst: return Projection(kind: .enumInst, index: i.UncheckedEnumDataAddrInstBase_caseIndex())
    case .indexAddrInst:
      guard let l = i.operand(1).value as? IntegerLiteralInst, let x = l.value else { return nil }
      return Projection(kind: .indexAddrInst, index: x)
    default: return nil
    }
  }
  private static func objectProjection(_ i: BridgedInstruction) -> Projection? {
    switch i.kind {
    case .structExtractInst: return Projection(kind: .structInst, index: i.StructExtractInst_fieldIndex())
    case .tupleExtractInst: return Projection(kind: .tupleInst, index: i.TupleExtractInst_fieldIndex())
    case .uncheckedEnumDataInst: return Projection(kind: .enumInst, index: i.UncheckedEnumDataInst_caseIndex())
    default: return nil
    }
  }

  private func base(_ address: SwiftObject) -> SwiftObject {
    var none: [Projection]? = nil
    return base(address, &none)
  }
  /// The first address that isn't a projection.
  private func base(_ address: SwiftObject, _ path: inout [Projection]?) -> SwiftObject {
    var a = address
    while true {
      if let i = SoptConstants.instruction(a), let p = SoptConstants.addressProjection(i) {
        path?.append(p)
        a = i.operand(0).obj
      } else if let p = parameter(a) { a = p } else { return a }
    }
  }

  func isStackInCaller(_ address: SwiftObject) -> Bool {
    guard let p = parameter(SoptConstants.stripped(address)) else { return false }
    return SoptConstants.instruction(SoptConstants.stripped(p))?.kind == .allocStackInst
  }
  private static func stripped(_ address: SwiftObject) -> SwiftObject {
    var a = address
    while let i = instruction(a), addressProjection(i) != nil { a = i.operand(0).obj }
    return a
  }

  private func stored(_ load: BridgedInstruction, _ path: inout [Projection]) -> SwiftObject? {
    var load = load
    for _ in 0 ..< 100 {
      guard let s = links[load.obj] ?? caller?.links[load.obj] else { return nil }
      var projections: [Projection]? = []
      _ = base(load.operand(0).obj, &projections)
      path += projections!
      projections = []
      let store = BridgedInstruction(s)
      _ = base(store.operand(1).obj, &projections)
      for p in projections!.reversed() {
        guard path.last == p else { return nil }
        path.removeLast()
      }
      if store.kind == .storeInst { return store.operand(0).obj }
      // A copy both reads and writes.
      load = store
    }
    return nil
  }

  static func withoutConversions(_ i: BridgedInstruction) -> SwiftObject? {
    switch i.kind {
    case .thinToThickFunctionInst, .convertFunctionInst, .convertEscapeToNoEscapeInst, .markDependenceInst: return i.operand(0).obj
    default: return nil
    }
  }

  /// Where the value probably comes from; nil: an argument.
  func definition(_ value: SwiftObject) -> BridgedInstruction? {
    var v = value, path: [Projection] = []
    for _ in 0 ..< 1000 {
      guard let i = SoptConstants.instruction(v) else {
        guard let p = parameter(v) else { return nil }
        v = p
        continue
      }
      if let p = SoptConstants.objectProjection(i) { path.append(p); v = i.operand(0).obj; continue }
      if let p = path.last, p.kind == i.kind {
        if i.kind == .enumInst {
          if i.EnumInst_caseIndex() == p.index, i.node.numOperands > 0 { path.removeLast(); v = i.operand(0).obj; continue }
        } else if i.kind == .structInst || i.kind == .tupleInst, p.index < Int(i.node.numOperands) {
          path.removeLast()
          v = i.operand(p.index).obj
          continue
        }
      }
      if i.kind == .loadInst || i.kind == .copyAddrInst, let s = stored(i, &path) { v = s; continue }
      if let o = SoptConstants.withoutConversions(i) { v = o; continue }
      return i
    }
    return nil
  }
  func definitionInCaller(_ value: SwiftObject) -> BridgedInstruction? {
    guard caller != nil, let d = definition(value), d.node.function != function else { return nil }
    return d
  }

  func integer(_ v: SwiftObject, _ depth: Int = 0) -> Integer? {
    if depth >= 10 { return nil }
    guard let d = definition(v) else { return nil }
    if d.kind == .integerLiteralInst {
      let l = d.getAs(IntegerLiteralInst.self)
      guard let x = l.value, let w = soptWidth(l.type.bridged) else { return nil }
      return Integer(width: w, bits: UInt64(bitPattern: Int64(x)) & SoptInteger.mask(w), isFromCaller: d.node.function != function)
    }
    if d.kind != .builtinInst { return nil }
    if let known = integers[d.obj] { return known }
    let r = evaluate(d, depth + 1)
    integers[d.obj] = .some(r)
    return r
  }

  private func evaluate(_ b: BridgedInstruction, _ depth: Int) -> Integer? {
    let id = b.BuiltinInst_getID()
    switch id {
    case .Trunc, .TruncOrBitCast, .ZExt, .ZExtOrBitCast, .SExt, .SExtOrBitCast:
      guard let x = integer(b.operand(0).obj, depth), let w = soptWidth(b.getAs(BuiltinInst.self).type.bridged) else { return nil }
      let isSigned = id == .SExt || id == .SExtOrBitCast
      let bits = isSigned ? UInt64(bitPattern: Int64(SoptInteger(bits: x.bits, x.width).signed)) : x.bits
      return Integer(width: w, bits: bits & SoptInteger.mask(w), isFromCaller: x.isFromCaller)
    case .SAddOver, .UAddOver, .SSubOver, .USubOver, .SMulOver, .UMulOver, .SDiv, .SRem, .UDiv, .URem, .And, .Or, .Xor, .Shl, .LShr, .AShr,
         .ICMP_EQ, .ICMP_NE, .ICMP_SLT, .ICMP_SLE, .ICMP_SGT, .ICMP_SGE, .ICMP_ULT, .ICMP_ULE, .ICMP_UGT, .ICMP_UGE:
      guard let l = integer(b.operand(0).obj, depth), let r = integer(b.operand(1).obj, depth), l.width == r.width else { return nil }
      let x = SoptInteger(bits: l.bits, l.width), y = SoptInteger(bits: r.bits, r.width)
      var w = l.width
      let bits: UInt64
      func flag(_ f: Bool) -> UInt64 { w = 1; return f ? 1 : 0 }
      switch id {
      case .SAddOver, .UAddOver: bits = x.bits &+ y.bits
      case .SSubOver, .USubOver: bits = x.bits &- y.bits
      case .SMulOver, .UMulOver: bits = x.bits &* y.bits
      case .SDiv, .SRem:
        if y.bits == 0 || (y.signed == -1 && x.bits == x.maxSigned + 1) { return nil }
        bits = UInt64(bitPattern: Int64(id == .SDiv ? x.signed / y.signed : x.signed % y.signed))
      case .UDiv, .URem:
        if y.bits == 0 { return nil }
        bits = id == .UDiv ? x.bits / y.bits : x.bits % y.bits
      case .And: bits = x.bits & y.bits
      case .Or: bits = x.bits | y.bits
      case .Xor: bits = x.bits ^ y.bits
      case .Shl: bits = y.bits < 64 ? x.bits << y.bits : 0
      case .LShr: bits = y.bits < 64 ? x.bits >> y.bits : 0
      case .AShr: bits = UInt64(bitPattern: Int64(x.signed) >> Int64(min(y.bits, 63)))
      case .ICMP_EQ: bits = flag(x.bits == y.bits)
      case .ICMP_NE: bits = flag(x.bits != y.bits)
      case .ICMP_SLT: bits = flag(x.signed < y.signed)
      case .ICMP_SLE: bits = flag(x.signed <= y.signed)
      case .ICMP_SGT: bits = flag(x.signed > y.signed)
      case .ICMP_SGE: bits = flag(x.signed >= y.signed)
      case .ICMP_ULT: bits = flag(x.bits < y.bits)
      case .ICMP_ULE: bits = flag(x.bits <= y.bits)
      case .ICMP_UGT: bits = flag(x.bits > y.bits)
      default: bits = flag(x.bits >= y.bits)
      }
      return Integer(width: w, bits: bits & SoptInteger.mask(w), isFromCaller: l.isFromCaller || r.isFromCaller)
    default: return nil
    }
  }

  /// The block to which a terminator goes for certain, by what the caller passes.
  func takenBlock(_ t: TermInst) -> BasicBlock? {
    switch t {
    case let c as CondBranchInst:
      guard let x = integer(c.condition.bridged.obj), x.isFromCaller else { return nil }
      return x.bits != 0 ? c.trueBlock : c.falseBlock
    case let s as SwitchEnumInst:
      guard let d = definitionInCaller(s.enumOp.bridged.obj), d.kind == .enumInst else { return nil }
      return s.nsilSuccessor(forCase: d.EnumInst_caseIndex())
    case let s as SwitchValueInst:
      guard let x = integer(s.operands[0].value.bridged.obj), x.isFromCaller else { return nil }
      for i in 1 ..< s.operands.count {
        guard let l = s.operands[i].value as? IntegerLiteralInst, let y = l.value else { return nil }
        if UInt64(bitPattern: Int64(y)) & SoptInteger.mask(x.width) == x.bits { return s.successors[i - 1] }
      }
      return s.successors.count == s.operands.count ? s.successors[s.successors.count - 1] : nil
    default: return nil
    }
  }
}

private extension SwitchEnumInst {
  func nsilSuccessor(forCase i: Int) -> BasicBlock? { getUniqueSuccessor(forCaseIndex: i) ?? getSuccessorForDefault() }
}

// MARK: - Decisions

private struct SoptInliner {
  // In upstream's words: RemovedCallBenefit and so on, and thresholds.
  private static var call: Int { 20 }
  private static var coroutine: Int { 300 }
  private static var closure: Int { call + 50 }
  private static var load: Int { call + 5 }
  private static var store: Int { call + 10 }
  private static var terminator: Int { call + 10 }
  private static var refCount: Int { call + 20 }
  private static var fastPath: Int { call + 40 }
  private static var devirtualized: Int { call + 300 }
  private static var specialized: Int { call + 300 }
  private static var classMethodForSize: Int { 5 }
  private static var globalInit: Int { 100 }
  private static var trivial: Int { 18 }
  private static var blockLimit: Int { 400 }

  private let function: Function
  private let manager: SoptPassManager
  private let isEarly: Bool
  private let forSize: Bool

  init(_ f: Function, _ m: SoptPassManager, early: Bool) {
    function = f; manager = m
    isEarly = early
    let a = f.bridged.node.nsilOtherAttributes
    // The library is built for speed.
    forSize = soptAttribute("[Osize", of: a) != nil || m.options.optimizeForSize && !m.isOptimizingLibrary && soptAttribute("[Ospeed", of: a) == nil
  }

  /// The calls to inline, in the order in which they were found.
  mutating func collect() -> [Instruction] {
    var hasCalls = false
    for i in function.instructions where i.isFullApplySite { if i.nsilAsFullApplySite!.referencedFunction != nil { hasCalls = true; break } }
    if !hasCalls { return [] }
    manager.dependsOnCalleeBodies = true

    let dom = manager.dominators(function), loops = manager.loops(function)
    let cold = manager.coldBlocks(function)
    var corrections: [SwiftObject: Int] = [:]
    // Only needed for a call that the cost model has to decide.
    var paths: SoptShortestPaths? = nil
    func weights() -> SoptShortestPaths {
      if let paths { return paths }
      let p = SoptShortestPaths(function, loops, cold) { i in
        let site = i.nsilAsFullApplySite!
        if let c = site.referencedFunction, c.hasSemanticsAttribute("array.uninitialized"), let a = site.arguments.first,
           // The call that makes the array's buffer: inlined, the buffer can go on the stack.
           let made = soptStripped(a) as? ApplyInst { corrections[SwiftObject(made), default: 0] += 6 }
        guard let callee = eligible(site) else { return SoptShortestPaths.defaultCallLength }
        let n = manager.shortestPaths(callee).scopeLength(0, 0)
        return n >= SoptShortestPaths.far ? SoptShortestPaths.defaultCallLength : n
      }
      paths = p
      return p
    }

    let constants = SoptConstants(function)
    var blockCount = dom.blocks.blocks.count, always: [Instruction] = [], decided: [Instruction] = []
    var work: [Int32] = [0], next = 0
    while next < work.count {
      let n = work[next], b = dom.blocks.blocks[Int(n)]
      next += 1
      constants.beginBlock()
      var weight: SoptWeight? = nil
      var instruction = nsilBlock(b).first
      while let p = instruction {
        instruction = nsilInst(p).nsilNext
        let i = BridgedInstruction(p)
        constants.track(i)
        switch i.kind { case .applyInst, .tryApplyInst, .beginApplyInst: break; default: continue }
        let site = i.getAs(Instruction.self).nsilAsFullApplySite!
        guard let callee = eligible(site) else { continue }
        if isAlwaysInlined(callee, blockCount) {
          blockCount += manager.blockCount(callee)
          always.append(site)
          continue
        }
        if blockCount > SoptInliner.blockLimit && manager.blockCount(callee) > 8
            && !function.hasSemanticsAttribute("optimize.sil.inline.aggressive") { continue }
        if weight == nil { weight = weights().weight(Int(n), SoptWeight(length: 0, loop: 0)) }
        var w = weight!
        w.loop += corrections[p] ?? 0
        if decide(site, callee, w, constants, &blockCount) { decided.append(site) }
      }
      var c = dom.firstChild(of: BridgedBasicBlock(b))
      while c >= 0 {
        if cold.isCold(Int(c)) { visitCold(c, dom, blockCount, &decided) } else { work.append(c) }
        c = dom.child(c).next
      }
    }
    return always + decided
  }

  /// In cold blocks only what has to be inlined, or what gets no larger by it.
  private func visitCold(_ root: Int32, _ dom: SoptDomTree, _ blockCount: Int, _ out: inout [Instruction]) {
    var work = [root], next = 0
    while next < work.count {
      let b = dom.blocks.blocks[Int(work[next])]
      next += 1
      for i in BridgedBasicBlock(b).block.instructions {
        guard let site = i as? ApplyInst, let callee = eligible(site) else { continue }
        if site.hasSubstitutions {
          if decideGeneric(site, callee, blockCount) == true { out.append(site) }
        } else if isAlwaysInlined(callee, blockCount) || cost(of: callee, limit: SoptInliner.trivial) <= SoptInliner.trivial {
          out.append(site)
        }
      }
      var c = dom.firstChild(of: BridgedBasicBlock(b))
      while c >= 0 { work.append(c); c = dom.child(c).next }
    }
  }

  /// Stops above the limit.
  private func cost(of f: Function, limit: Int) -> Int {
    var n = 0
    for i in f.instructions {
      n += soptInlineCost(i.bridged)
      if n > limit { break }
    }
    return n
  }

  // MARK: What can be inlined

  /// The callee, if inlining it is possible and allowed at this point of the pipeline.
  private func eligible(_ site: FullApplySite) -> Function? {
    guard let f = site.referencedFunction, f.isDefinition, f != function, f.inlineStrategy != .never else { return nil }
    if let b = site as? BeginApplyInst, !b.canInline { return nil }
    if let l = manager.library, manager.isOptimizingLibrary, !l.done.contains(SwiftObject(f)) { return nil }
    let node = f.bridged.node
    if !node.nsilSemanticsAttrs.isEmpty || node.nsilEffectAttribute != .Unspecified {
      if isEarly {
        // What later passes know how to deal with stays a call for now.
        if node.nsilEffectAttribute != .Unspecified || soptIsFundamental(f) { return nil }
        for a in node.nsilSemanticsAttrs where a.hasPrefix("inline_late") || a.hasPrefix("availability") { return nil }
      }
    }
    if !f.shouldOptimize { return nil }
    if soptAttribute("[_target", of: node.nsilOtherAttributes) != soptAttribute("[_target", of: function.nsilOtherAttributes) { return nil }
    if f.mayBindDynamicSelf {
      guard let mine = function.dynamicSelfMetadata, let theirs = site.selfArgument, soptStripped(theirs, casts: true) == mine else { return nil }
    }
    if !f.canBeInlinedIntoCaller(withSerializedKind: function.serializedKind) { return nil }
    if manager.isSelfRecursive(f) { return nil }
    if site.hasSubstitutions {
      if site.substitutionMap.bridged.replacements.contains(where: { $0.hasDynamicSelf() }) { return nil }
      if f.inlineStrategy != .heuristicAlways && !f.isTransparent && f.genericSignature.bridged.requirements.contains(where: { if case .layout = $0 { return true }; return false }) { return nil }
    }
    return f
  }

  private func hasArchetype(_ s: SubstitutionMap) -> Bool { s.bridged.replacements.contains { $0.hasArchetype() } }

  private func isAlwaysInlined(_ f: Function, _ blockCount: Int) -> Bool {
    if f.isTransparent || f.inlineStrategy == .always { return true }
    // Not a large function, in case it is recursive in a roundabout way.
    return f.inlineStrategy == .heuristicAlways && (blockCount < 64 || manager.blockCount(f) <= 64)
  }

  /// Nil: the cost model has to decide.
  private func decideGeneric(_ site: FullApplySite, _ f: Function, _ blockCount: Int) -> Bool? {
    // Programs are to see these calls.
    if manager.isOptimizingLibrary, f.bridged.node.nsilSemanticsAttrs.contains(where: { $0.hasPrefix("array.") || $0.hasPrefix("fixed_storage.") }) { return false }
    if function.thunkKind != .noThunk { return false }
    if isAlwaysInlined(f, blockCount) { return true }
    // Specialising is better than inlining what is generic.
    if !hasArchetype(site.substitutionMap) { return false }
    if site is BeginApplyInst { return nil }
    if f.thunkKind != .noThunk && f.returnInstruction?.operands[0].value is PartialApplyInst { return true }
    // -sil-inline-generics
    return manager.isOptimizingLibrary ? nil : false
  }

  /// ReabstractionInfo::canBeSpecialized, for some of the types with -sil-partial-specialization.
  private func canSpecialize(_ s: BridgedSubstitutionMap) -> Bool {
    let r = s.replacements
    if !r.contains(where: { $0.hasArchetype() }) { return true }
    return manager.isOptimizingLibrary && r.contains { !$0.isArchetype() }
  }

  private func decide(_ site: FullApplySite, _ f: Function, _ w: SoptWeight, _ constants: SoptConstants, _ blockCount: inout Int) -> Bool {
    if site.hasSubstitutions, let d = decideGeneric(site, f, blockCount) { return d }
    return isProfitable(site, f, w, constants, &blockCount)
  }

  // MARK: Whether it is worth it

  private func isProfitable(_ site: FullApplySite, _ f: Function, _ w: SoptWeight, _ callerConstants: SoptConstants, _ blockCount: inout Int) -> Bool {
    let isCoroutine = site is BeginApplyInst
    var base = isCoroutine ? SoptInliner.coroutine : SoptInliner.call
    // From here on, parameters and results go through memory.
    let operands = Int(site.bridged.node.numOperands - site.bridged.node.numTypeDependent), results = site.results.count
    if operands > 5 { base += (SoptInliner.load + SoptInliner.store) * (operands - 5) }
    if results > 5 { base += (SoptInliner.load + SoptInliner.store) * (results - 5) }

    var isClassMethod = false
    if forSize && !isCoroutine {
      if function.thunkKind != .noThunk { return false }
      if f.bridged.node.nsilType.node.function?.representation == .Method, let s = f.selfArgument {
        var t = s.type.bridged.ast
        if t.isMetatypeType() { t = t.getInstanceTypeOfMetatype() }
        isClassMethod = t.getClassOrBoundClass() != nil
      }
      base /= 2
    }
    if isPureCall(site) { return true }
    if f.hasSemanticsAttribute("optimize.sil.inline.constant.arguments") && hasConstantArguments(site) { return true }
    if f.hasSemanticsAttribute("derived_enum_equals") && site.arguments.contains(where: { $0 is EnumInst }) { return true }
    if site.hasSubstitutions && canSpecialize(site.substitutionMap.bridged) { return false }

    let paths = manager.shortestPaths(f), dom = manager.dominators(f)
    let constants = SoptConstants(f, caller: callerConstants, call: site.bridged)
    var cost = 0, benefit = 0, returnsAllocation = false
    w.update(&benefit, base)
    // No benefit can be larger than this. Upstream goes on to the end.
    let most = w.length <= 20 ? SoptInliner.devirtualized + 20 + (w.loop + 16) * 16 : SoptInliner.devirtualized + (w.loop + 16) * 16
    var work: [Int32] = [0], next = 0
    while next < work.count {
      let n = Int(work[next]), b = dom.blocks.blocks[n]
      next += 1
      constants.beginBlock()
      let bw = paths.weight(n, w)
      var instruction = nsilBlock(b).first
      while let p = instruction {
        instruction = nsilInst(p).nsilNext
        let i = BridgedInstruction(p)
        constants.track(i)
        cost += soptInlineCost(i)
        switch i.kind {
        case .applyInst, .tryApplyInst, .beginApplyInst:
          let callee = i.operand(0).obj
          if let d = constants.definitionInCaller(callee), d.kind == .functionRefInst || d.kind == .partialApplyInst {
            bw.update(&benefit, SoptInliner.closure)
          }
          if manager.isOptimizingLibrary, let a = i.getAs(Instruction.self).nsilAsFullApplySite, a.hasSubstitutions {
            // The call could be specialised or devirtualised in the caller.
            let kind = a.callee.definingInstruction?.bridged.kind
            if kind == .functionRefInst, a.referencedFunction!.isDefinition,
               canSpecialize(a.substitutionMap.bridged.subst(site.substitutionMap.bridged)) { bw.update(&benefit, SoptInliner.specialized) }
            if kind == .witnessMethodInst, !hasArchetype(a.substitutionMap) { bw.update(&benefit, SoptInliner.devirtualized) }
          }
        case .loadInst: if constants.isStackInCaller(i.operand(0).obj) { bw.update(&benefit, SoptInliner.load) }
        case .storeInst: if constants.isStackInCaller(i.operand(1).obj) { bw.update(&benefit, SoptInliner.store) }
        case .strongReleaseInst, .releaseValueInst:
          if let a = soptStripped(i.operand(0).value, casts: true) as? FunctionArgument, a.convention == .directGuaranteed {
            bw.update(&benefit, SoptInliner.refCount)
          }
        case .builtinInst: if i.BuiltinInst_getID() == .OnFastPath { bw.update(&benefit, SoptInliner.fastPath) }
        case .returnInst:
          if returnsNewObject(i.operand(0).value) { bw.update(&benefit, SoptInliner.call + 10); returnsAllocation = true }
        default: break
        }
      }
      if cost > most { return false }
      // What the constants make unreachable costs nothing.
      let taken = constants.takenBlock(BridgedBasicBlock(b).block.terminator)
      if taken != nil { bw.update(&benefit, SoptInliner.terminator) }
      var c = dom.firstChild(of: BridgedBasicBlock(b))
      while c >= 0 {
        let (child, following) = dom.child(c)
        let k = BridgedBasicBlock(child).block
        if taken == nil || k == taken || k.singlePredecessor?.bridged.obj != b { work.append(c) }
        c = following
      }
    }

    // A global that a constructor fills could become a constant.
    if function.isGlobalInitOnceFunction && soptIsAllocator(f) { w.update(&benefit, SoptInliner.globalInit) }
    if function.thunkKind != .noThunk { return cost <= SoptInliner.trivial }
    // In a large function less is worth it, from about 800 blocks on almost nothing.
    benefit = blockCount < 18608 ? benefit - blockCount * blockCount / 3000 * blockCount / 3000 : 0
    if isClassMethod && benefit > SoptInliner.classMethodForSize {
      benefit = SoptInliner.classMethodForSize + (returnsAllocation ? 10 : 0)
    }
    if cost > benefit { return false }
    blockCount += dom.blocks.blocks.count
    return true
  }

  /// A new object or closure, which the caller could do more with if it saw it being made.
  private func returnsNewObject(_ value: Value) -> Bool {
    func isNew(_ v: Value) -> Bool {
      guard let i = v as? SingleValueInstruction else { return false }
      switch i.bridged.kind {
      case .allocStackInst, .allocRefInst, .allocRefDynamicInst, .allocBoxInst, .allocExistentialBoxInst, .allocPackInst, .partialApplyInst: return true
      default: return false
      }
    }
    var v = value
    if let e = v as? EndInitLetRefInst { v = e.operands[0].value }
    if let u = v as? UpcastInst { v = u.fromInstance }
    if isNew(v) { return true }
    guard let t = v as? TupleInst else { return false }
    return t.operands.contains { o in
      var x = o.value.bridged.obj
      while x.getAs(NsilValueNode.self).nodeKind == .singleValueInstruction, let y = SoptConstants.withoutConversions(BridgedInstruction(x)) { x = y }
      return isNew(BridgedValue(obj: x).value)
    }
  }

  private func hasConstantArguments(_ site: FullApplySite) -> Bool {
    var work: [Value] = [], seen = Set<SwiftObject>()
    for o in site.argumentOperands where !site.isIndirectResult(operand: o) { work.append(o.value) }
    while let v = work.popLast() {
      if !seen.insert(v.bridged.obj).inserted { continue }
      switch v {
      case is IntegerLiteralInst, is FloatLiteralInst, is StringLiteralInst, is FunctionRefInst, is GlobalAddrInst, is GlobalValueInst: break
      case let s as StructInst: for o in s.operands { work.append(o.value) }
      default: return false
      }
    }
    return true
  }

  /// No side effects, and only constant arguments: it folds away.
  private func isPureCall(_ site: FullApplySite) -> Bool {
    let c = BridgedCalleeAnalysis(callees: manager.callees)
    guard soptHooks.applyBehavior!(site.bridged, true, c) == .None else { return false }
    for o in site.argumentOperands.dropFirst(site.numIndirectResultArguments) {
      // The value and all it is made of and used for: nothing in there may have an effect.
      guard let d = o.value.definingInstruction else { return false }
      var work = [d], seen: Set<SwiftObject> = [SwiftObject(d)]
      func add(_ i: Instruction) { if seen.insert(SwiftObject(i)).inserted { work.append(i) } }
      while let i = work.popLast() {
        if seen.count > 1000 { return false }
        switch i {
        case is StrongRetainInst, is StrongReleaseInst, is RetainValueInst, is ReleaseValueInst, is StoreInst, is DeallocStackRefInst,
             is DeallocRefInst: break
        default: if i.bridged.getMemBehavior() != .None { return false }
        }
        for r in i.results { for u in r.uses where u != o { add(u.instruction) } }
        for p in i.operands {
          guard let x = p.value.definingInstruction else { return false }
          add(x)
        }
      }
    }
    return true
  }
}

/// Without the projections of values, and casts of references.
private func soptStripped(_ value: Value, casts: Bool = false) -> Value {
  var v = value
  while let i = v as? SingleValueInstruction {
    switch i.bridged.kind {
    case .upcastInst, .uncheckedRefCastInst, .refToBridgeObjectInst, .bridgeObjectToRefInst, .copyValueInst, .beginBorrowInst, .moveValueInst,
         .endInitLetRefInst: break
    case .structExtractInst, .tupleExtractInst: if casts { return v }
    default: return v
    }
    v = i.operands[0].value
  }
  return v
}

/// `init`, also specialised: by the symbol, since a specialised function has no declaration.
private func soptIsAllocator(_ f: Function) -> Bool { soptContains(f.name.string, "cfC") }

/// Array functions that passes recognise: they are only inlined after these have run
/// (getSemanticFunctionLevel).
private func soptIsFundamental(_ f: Function) -> Bool {
  if f.hasSemanticsAttribute("fixed_storage.check_index") || f.hasSemanticsAttribute("fixed_storage.get_count") { return true }
  switch soptArrayKind(f) {
  case .none, .reserveCapacityForAppend, .appendContentsOf, .appendElement, .arrayUninitializedIntrinsic, .arrayFinalizeIntrinsic: return false
  default: return true
  }
}

// MARK: - Cached for each function until it changes

extension SoptPassManager {
  func coldBlocks(_ f: Function) -> SoptColdBlocks {
    let i = info(f)
    if let c = i.coldBlocks { return c }
    let c = SoptColdBlocks(f, dominators(f)) { postDominators(f) }
    i.coldBlocks = c
    return c
  }
  /// As a callee: each call in it has the default length.
  func shortestPaths(_ f: Function) -> SoptShortestPaths {
    let i = info(f)
    if let p = i.shortestPaths { return p }
    let p = SoptShortestPaths(f, loops(f), coldBlocks(f)) { _ in SoptShortestPaths.defaultCallLength }
    i.shortestPaths = p
    return p
  }
  func blockCount(_ f: Function) -> Int { dominators(f).blocks.blocks.count }
  func isSelfRecursive(_ f: Function) -> Bool {
    let i = info(f)
    if let r = i.isSelfRecursive { return r }
    var r = false
    for x in f.instructions where x.isFullApplySite { if x.nsilAsFullApplySite!.referencedFunction == f { r = true; break } }
    i.isSelfRecursive = r
    return r
  }
}
