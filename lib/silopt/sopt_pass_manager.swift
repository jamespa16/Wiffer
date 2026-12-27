// The pass manager (lib/SILOptimizer/PassManager/PassManager.cpp): runs function and
// module passes in the order of a pipeline, keeps analyses until a change makes them
// stale, and checks the result if asked to.

/// A pass of either kind.
public struct SoptPass {
  enum Kind { case function(FunctionPass), module(ModulePass) }
  let kind: Kind
  public let name: String
  public var isFunctionPass: Bool { if case .function = kind { return true }; return false }
  init(_ p: FunctionPass) { kind = .function(p); name = p.name }
  init(_ p: ModulePass) { kind = .module(p); name = p.name }
}

/// Every pass, by the name that `sil-opt` takes.
public func soptAllPasses() -> [SoptPass] {
  var r = soptFunctionPasses().map { SoptPass($0) }
  r += soptModulePasses().map { SoptPass($0) }
  r += soptNativePasses()
  r += soptPerformancePasses()
  return r
}

/// Something that must not happen: a check of the IR, or of what a pass left behind.
public struct SoptError {
  public let message: String
  /// The pass after which it was found; empty outside of passes.
  public let pass: String
  public let function: String
}

public final class SoptPassManager {
  public let module: NsilModule
  public var options: SoptOptions { didSet { module.optimizes = !options.preservesDebugInfo } }
  /// The pipeline that runs is a mandatory one: it is for every function.
  var isMandatoryPipeline = false
  public private(set) var errors: [SoptError] = []
  /// How many passes ran, on how many functions, and how many of these runs changed it.
  public private(set) var passesRun = 0
  public private(set) var passesThatChanged = 0

  /// Makes a function's body available, or a function that the module doesn't know yet;
  /// also the vtables and witness tables that go with it. The second argument: with
  /// everything that it calls.
  public var functionLoader: ((String, Bool) -> Function?)? = nil
  /// A function of the standard library by its Swift name, such as "_diagnoseUnexpected...".
  public var stdlibLoader: ((String) -> Function?)? = nil
  /// Told about each run: the pass, the function (nil: a module pass), whether it changed.
  /// A closure that uses the manager needs `[unowned(unsafe) manager]`: a cycle keeps the
  /// whole module alive.
  public var willRun: ((String, Function?) -> ())? = nil
  public var didRun: ((String, Function?, Bool) -> ())? = nil

  private var worklist: [(function: SwiftObject, index: Int, restarts: Int)] = []
  private var isRunningFunctionPasses = false
  /// sopt_ondemand.swift
  var onDemand: SoptOnDemand? = nil
  private var nesting = 0, deletedBefore = 0
  private var droppedCallees: [SoptCallees] = []
  /// Functions that are loaded from now on lose their ownership SSA, too.
  var ownershipIsLowered = false
  /// And their access markers.
  var accessMarkersAreErased = false
  private var passNumbers: [String: Int] = [:]
  private var currentPass = ""
  private var currentPassChanged = false
  private var subpassesRun = 0
  private var shouldRestart = false
  var dependsOnCalleeBodies = false
  /// sopt_library.swift
  var library: SoptLibrary? = nil
  var transparentPasses: [SoptPass]? = nil
  var isOptimizingLibrary = false, isMakingLibrary = false, isFinishingTransparent = false
  /// The function that "mandatory-performance-optimizations" works on, outside of a nested run.
  var beingOptimized: SwiftObject? = nil
  private var effectsGeneration = 0
  private var droppedAliasCaches: [SoptAliasCache] = []
  private var calleeCache: SoptCallees? = nil
  private var calleeTables = (0, 0)
  /// For analyses that have no pass.
  private var tableContext: NsilContext
  /// A pass has diagnosed an error.
  public var hadError: Bool { module.ast.hadError }

  static var everything: UInt8 { 15 }

  public init(_ m: NsilModule, _ options: SoptOptions = SoptOptions()) {
    module = m
    self.options = options
    m.optimizes = !options.preservesDebugInfo
    m.leavesOutDebugSteps = options.leavesOutDebugSteps
    tableContext = NsilContext(m)
    soptRegisterHooks()
  }
  deinit { for f in module.functionList { f.getAs(NsilFunctionNode.self).clientData = nil } }

  // MARK: Analyses

  func info(_ f: Function) -> SoptFunctionInfo {
    if let d = f.clientData { return unsafeDowncast(d, to: SoptFunctionInfo.self) }
    let i = SoptFunctionInfo()
    f.clientData = i
    return i
  }
  func existingInfo(_ f: Function) -> SoptFunctionInfo? {
    f.clientData.map { unsafeDowncast($0, to: SoptFunctionInfo.self) }
  }
  func dominators(_ f: Function) -> SoptDomTree {
    let i = info(f)
    if let d = i.dominators { return d }
    let d = SoptDomTree(dominatorsOf: f)
    i.dominators = d
    return d
  }
  func postDominators(_ f: Function) -> SoptDomTree {
    let i = info(f)
    if let d = i.postDominators { return d }
    let d = SoptDomTree(postDominatorsOf: f)
    i.postDominators = d
    return d
  }
  func loops(_ f: Function) -> SoptLoopTree {
    let i = info(f)
    if let l = i.loops { return l }
    let l = SoptLoopTree(f, dominators(f))
    i.loops = l
    return l
  }
  func deadEnds(_ f: Function) -> SoptDeadEnds {
    let i = info(f)
    if let d = i.deadEnds { return d }
    let d = SoptDeadEnds(f)
    i.deadEnds = d
    return d
  }
  func aliasCache(_ f: Function) -> SoptAliasCache {
    let i = info(f)
    if let a = i.alias, i.effectsGeneration == effectsGeneration { return a }
    dropAliasCache(i)
    let a = SoptAliasCache()
    i.alias = a
    i.effectsGeneration = effectsGeneration
    return a
  }
  /// A pass can still hold the address of the cache's memory, which stays until its end, empty.
  private func dropAliasCache(_ i: SoptFunctionInfo) {
    guard let a = i.alias else { return }
    i.alias = nil
    if !currentPass.isEmpty { a.clear(); droppedAliasCaches.append(a) }
  }
  var callees: SoptCallees {
    // Loading a function can add tables, and nobody tells.
    let now = (module.vTables.count, module.witnessTables.count)
    if let c = calleeCache, calleeTables == now { return c }
    let c = SoptCallees(tableContext)
    calleeCache = c
    calleeTables = now
    return c
  }

  /// A pass outside of a nested run can still hold it.
  private func dropCallees() {
    if nesting > 0, let c = calleeCache { droppedCallees.append(c) }
    calleeCache = nil
  }

  /// Drops what a change makes stale. `f` nil: a module pass, which may only change tables.
  func invalidate(_ f: Function?, _ changes: UInt8) {
    typealias Kind = BridgedContext.NotificationKind
    currentPassChanged = true
    if changes & Kind.Effects.rawValue != 0 { effectsGeneration += 1 }
    if changes & Kind.FunctionTables.rawValue != 0 {
      dropCallees()
      for f in module.functionList { existingInfo(f.getAs(Function.self))?.completedPasses = SoptPassSet() }
    }
    // What a function does to memory is news for its callers, not for its own passes. (Upstream
    // runs them again.)
    if changes == Kind.Effects.rawValue { return }
    guard let f else { return }
    // What is found out from here on knows nothing that is gone.
    if changes & Kind.Instructions.rawValue != 0 { f.bridged.node.lostInstructions = false }
    if changes & Kind.Branches.rawValue != 0 { f.bridged.node.lostBlocks = false }
    guard let i = existingInfo(f) else { return }
    i.completedPasses = SoptPassSet()
    i.coldBlocks = nil
    i.shortestPaths = nil
    i.isSelfRecursive = nil
    if changes & Kind.Instructions.rawValue != 0 { dropAliasCache(i) }
    if changes & Kind.Branches.rawValue != 0 {
      i.dominators = nil
      i.postDominators = nil
      i.loops = nil
      i.deadEnds = nil
    }
  }

  /// Of a function that has all passes of a pipeline behind it: most functions never need them
  /// again. What the passes have found out stays.
  private func dropAnalyses(_ f: Function) {
    guard let i = existingInfo(f) else { return }
    dropAliasCache(i)
    i.dominators = nil
    i.postDominators = nil
    i.loops = nil
    i.deadEnds = nil
    i.coldBlocks = nil
    i.shortestPaths = nil
  }

  /// The cached analyses that say something else than new ones.
  func staleAnalyses(_ f: Function) -> [String] {
    guard let i = existingInfo(f) else { return [] }
    var r: [String] = []
    if let d = i.dominators, !d.isEqual(to: SoptDomTree(dominatorsOf: f)) { r.append("dominator tree") }
    if let d = i.postDominators, !d.isEqual(to: SoptDomTree(postDominatorsOf: f)) { r.append("post-dominator tree") }
    if let l = i.loops, !l.isEqual(to: SoptLoopTree(f, SoptDomTree(dominatorsOf: f))) { r.append("loop tree") }
    if let d = i.deadEnds, !d.isEqual(to: SoptDeadEnds(f)) { r.append("dead-end blocks") }
    return r
  }

  func report(_ message: String, _ f: Function?) {
    errors.append(SoptError(message: message, pass: currentPass, function: f?.name.string ?? ""))
  }
  public func clearErrors() { errors = [] }

  // MARK: Functions

  func stdlibFunction(_ name: String) -> Function? { stdlibLoader?(name) ?? module.function(named: name) }

  func load(_ name: String, recursively: Bool) -> Function? {
    if let f = module.function(named: name), f.isSetAside {
      // Only what the body does, or the function for the module.
      if recursively { prepare(f) } else if !isFinishingTransparent, !onDemand!.inlined.contains(SwiftObject(f)) { nested { ensureInlined(f) } }
      return f
    }
    if let f = module.function(named: name), f.isDefinition, !recursively { return f }
    let f = functionLoader?(name, recursively) ?? module.function(named: name)
    if options.dropsDebugInfo { for x in recursively ? Array(module.functions) : f.map({ [$0] }) ?? [] where x.isDefinition { module.eraseDebugInfo(x) } }
    if ownershipIsLowered || accessMarkersAreErased {
      for x in recursively ? Array(module.functions) : f.map({ [$0] }) ?? [] where x.hasOwnership && x.isDefinition {
        let c = SoptContext(self, function: x), context = FunctionPassContext(_bridged: c.bridged)
        if accessMarkersAreErased { soptEraseAccessMarkers(x, context, keepsDynamic: options.enforcesDynamicExclusivity) }
        if ownershipIsLowered { soptLowerOwnership(x, context) }
        c.finish()
      }
    }
    return f
  }

  /// SILModule::linkFunction. Without `all`, only functions that every module has to have
  /// a copy of (shared ones).
  func loadCallees(of f: Function, all: Bool) {
    // On demand, everything that is there is a definition.
    guard functionLoader != nil, onDemand == nil else { return }
    let all = all || options.isEmbedded
    var seen: Set<SwiftObject> = [SwiftObject(f)], work = [SwiftObject(f)]
    while let p = work.popLast() {
      for i in p.getAs(Function.self).instructions {
        guard let r = i as? FunctionRefBaseInst else { continue }
        let callee = r.referencedFunction, q = SwiftObject(callee)
        if !seen.insert(q).inserted { continue }
        if !callee.isDefinition {
          if !all && callee.bridged.getLinkage() != .Shared { continue }
          _ = load(callee.name.string, recursively: false)
        }
        if callee.isDefinition { work.append(q) }
      }
    }
  }

  /// Before many functions are erased, in a module pass.
  func forget(_ f: Function) { f.clientData = nil }

  func erase(_ f: Function) {
    currentPassChanged = true
    f.clientData = nil
    let p = SwiftObject(f)
    worklist.removeAll { $0.function == p }
    if !module.eraseFunction(f) { report("an erased function is still used", f) }
  }

  /// A function pass has made a function: it gets all passes of the pipeline, too, and
  /// before the current function goes on.
  func addToWorklist(_ f: Function, derivedFrom g: Function) {
    if !isRunningFunctionPasses || !f.isDefinition { return }
    let level = info(g).derivationLevel + 1
    if level >= 10 { return }       // specialising the specialised, and so on
    let i = info(f)
    if i.derivationLevel > 0 { return }
    i.derivationLevel = level
    worklist.append((SwiftObject(f), 0, 0))
  }

  /// All definitions, callees before callers as far as there is an order: Tarjan's
  /// components of the call graph (BottomUpFunctionOrder in FunctionOrder.cpp).
  func bottomUpOrder() -> [Function] {
    let functions = module.functionList
    var index: [SwiftObject: Int] = [:]
    index.reserveCapacity(functions.count)
    for (i, f) in functions.enumerated() { index[f] = i }
    let callees = self.callees
    var edges: [(from: Int32, to: Int32)] = []
    for (i, f) in functions.enumerated() {
      for inst in f.getAs(Function.self).instructions {
        let targets: BridgedCalleeAnalysis.CalleeList
        switch inst.bridged.kind {
        case .applyInst, .tryApplyInst, .beginApplyInst: targets = callees.callees(of: inst.bridged.operand(0))
        // A global's initializer, before those that use the global.
        case .builtinInst:
          guard let b = inst as? BuiltinInst, b.id == .Once || b.id == .OnceWithContext else { continue }
          targets = callees.callees(of: inst.bridged.operand(1))
        case .strongReleaseInst, .releaseValueInst, .destroyValueInst:
          targets = callees.destructors(of: inst.bridged.operand(0).getType(), exact: false)
        default: continue
        }
        for t in targets.functions { if let n = index[t.obj] { edges.append((Int32(i), Int32(n))) } }
      }
    }
    let g = SoptGraph(count: functions.count, edges: edges)
    return g.componentsBottomUp().map { functions[Int($0)].getAs(Function.self) }.filter { $0.isDefinition }
  }

  // MARK: Running

  /// Runs the passes. Neighbouring function passes run function by function: all of them on
  /// one function, then on the next.
  public func run(_ passes: [SoptPass]) {
    // What was erased before is none of the first pass's doing.
    if nesting == 0 { flushDeleted(reports: false) }
    var i = 0
    while i < passes.count && passesRun < options.maxPasses {
      let count = runOnDemand(passes[i...])
      if count > 0 { i += count; continue }
      if passes[i].name == "sil-deadfuncelim" { endOnDemand() }
      guard case .module(let p) = passes[i].kind else {
        var j = i
        while j < passes.count && passes[j].isFunctionPass { j += 1 }
        runFunctionPasses(Array(passes[i ..< j]))
        i = j
        continue
      }
      runModulePass(p)
      i += 1
    }
  }

  /// Runs passes by name; the names that don't exist come back.
  public func run(named names: [String]) -> [String] {
    let all = soptAllPasses()
    var passes: [SoptPass] = [], unknown: [String] = []
    for n in names {
      if let p = all.first(where: { $0.name == n }) { passes.append(p) } else { unknown.append(n) }
    }
    if unknown.isEmpty { run(passes) }
    return unknown
  }

  private func isDisabled(_ name: String) -> Bool {
    for d in options.disabledPasses where !d.hasPrefix("simplify-") && soptContains(name, d) { return true }
    return false
  }
  private func number(_ name: String) -> Int {
    if let n = passNumbers[name] { return n }
    passNumbers[name] = passNumbers.count
    return passNumbers.count - 1
  }

  private func runFunctionPasses(_ passes: [SoptPass]) {
    for f in module.functionList { existingInfo(f.getAs(Function.self))?.derivationLevel = 0 }
    runFunctionPasses(passes, on: bottomUpOrder())
  }
  func runFunctionPasses(_ passes: [SoptPass], on functions: [Function]) {
    worklist = functions.reversed().map { (SwiftObject($0), 0, 0) }
    isRunningFunctionPasses = true
    while let entry = worklist.last, passesRun < options.maxPasses {
      if entry.index >= passes.count { worklist.removeLast(); dropAnalyses(entry.function.getAs(Function.self)); continue }
      if case .function(let p) = passes[entry.index].kind { runPass(p, on: entry.function.getAs(Function.self)) }
      // The pass may have pushed functions and erased others.
      var at = worklist.count - 1
      while at >= 0 && worklist[at].function != entry.function { at -= 1 }
      if at < 0 { shouldRestart = false; continue }
      if shouldRestart && entry.restarts < 20 {
        worklist[at].restarts += 1
        worklist[at].index = 0
      } else {
        worklist[at].index += 1
      }
      shouldRestart = false
    }
    worklist = []
    isRunningFunctionPasses = false
  }

  /// The current function starts again with the first pass of the pipeline.
  func restartPipeline() { shouldRestart = true }

  /// Whether somebody looks for the change that breaks something.
  var limitsSubpasses: Bool {
    options.maxPasses != Int.max || !options.simplifyOnly.isEmpty || !options.disabledPasses.isEmpty
  }

  func continueWithNextSubpass() -> Bool {
    subpassesRun += 1
    if options.isMandatory || passesRun != options.maxPasses - 1 { return true }
    return subpassesRun <= options.maxSubpasses
  }

  /// Runs passes on a function that the current pass doesn't work on and holds nothing of.
  func nested(_ body: () -> ()) {
    let pass = currentPass, changed = currentPassChanged, depends = dependsOnCalleeBodies, subpasses = subpassesRun, restarts = shouldRestart
    let list = worklist, isRunning = isRunningFunctionPasses, isMandatory = isMandatoryPipeline, before = deletedBefore
    let log = module.callLog, wasPreparing = onDemand?.isPreparing ?? false
    if log != nil { module.callLog = NsilCallLog() }
    isMandatoryPipeline = true
    onDemand?.isPreparing = true
    nesting += 1
    body()
    nesting -= 1
    onDemand?.isPreparing = wasPreparing
    module.callLog = log
    currentPass = pass; currentPassChanged = changed; dependsOnCalleeBodies = depends; subpassesRun = subpasses; shouldRestart = restarts
    worklist = list; isRunningFunctionPasses = isRunning; isMandatoryPipeline = isMandatory; deletedBefore = before
  }

  private func start(_ name: String) {
    currentPass = name
    deletedBefore = module.deletedCount
    currentPassChanged = false
    dependsOnCalleeBodies = false
    subpassesRun = 0
  }
  private func finish(_ f: Function?) {
    // No pass is left that could hold a location, and what the call log knew has been looked at.
    if nesting == 0 { module.freeUnusedScopes() }
    passesRun += 1
    if currentPassChanged { passesThatChanged += 1 }
    didRun?(currentPass, f, currentPassChanged)
    currentPass = ""
  }

  @inline(never)
  func runPass(_ pass: FunctionPass, on f: Function) {
    // -Onone has mandatory passes only.
    let isMandatory = options.isMandatory || isMandatoryPipeline
    if !isMandatory && module.optimizes && !f.shouldOptimize { return }
    let n = number(pass.name)
    // What the pass knows about other functions, such as constant globals, may be new.
    if !isMandatory && info(f).completedPasses.contains(n) { return }
    if isDisabled(pass.name) { return }
    start(pass.name)
    willRun?(pass.name, f)
    let context = SoptContext(self, function: f)
    pass.run(BridgedFunctionPassCtxt(function: f.bridged, passContext: context.bridged))
    context.finish()
    if module.callLog != nil { checkCalls() }
    // A pass that erased something and did not say so.
    if !currentPassChanged && module.deletedCount != deletedBefore { invalidate(f, SoptPassManager.everything) }
    flushDeleted()
    if (!currentPassChanged || soptIdempotentPasses.contains(pass.name)) && !dependsOnCalleeBodies { info(f).completedPasses.insert(n) }
    if options.verifyEach && currentPassChanged { verify(f) }
    finish(f)
  }

  @inline(never)
  /// `only`: the pass works on this function and changes no other.
  func runModulePass(_ pass: ModulePass, only f: Function? = nil) {
    if isDisabled(pass.name) { return }
    start(pass.name)
    willRun?(pass.name, nil)
    let context = SoptContext(self)
    pass.run(context.bridged)
    context.finish()
    if module.callLog != nil { checkCalls() }
    if !currentPassChanged && module.deletedCount != deletedBefore { invalidateAll() }
    flushDeleted()
    // In a nested run the pass outside is in the middle of a function.
    if options.verifyEach && currentPassChanged { if let f { verify(f) } else if nesting == 0 { verifyModule() } }
    finish(nil)
  }

  /// For a module pass that goes through many functions, between two of them: frees what it has
  /// erased, which would otherwise wait for its end. It must hold no instruction, block or value,
  /// and what the call log remembers by its address must not matter any more.
  func flushInModulePass() {
    module.callLog?.inlined = nil     // a new call may get the address
    if !currentPassChanged && module.deletedCount != deletedBefore { invalidateAll() }
    flushDeleted()
  }

  /// Frees what the pass erased. Analyses are full of addresses: none may be left that knows
  /// something that goes, even if the pass forgot to say so.
  private func flushDeleted(reports: Bool = true) {
    // The pass outside of this one may hold some of it.
    if nesting > 0 { return }
    droppedCallees.removeAll()
    for p in module.functionsWithDeleted {
      let f = p.getAs(Function.self), n = f.bridged.node
      guard let i = existingInfo(f) else { continue }
      let knowsBlocks = i.dominators != nil || i.postDominators != nil || i.loops != nil || i.deadEnds != nil
        || i.coldBlocks != nil || i.shortestPaths != nil
      if !(n.lostInstructions && i.alias != nil) && !(n.lostBlocks && knowsBlocks) { continue }
      if options.verifyEach && reports { report("erased \(n.lostBlocks && knowsBlocks ? "blocks" : "instructions") without saying so", f) }
      invalidate(f, SoptPassManager.everything)
    }
    droppedAliasCaches.removeAll()
    module.flushDeleted()
  }

  /// `SoptOptions.dropsDebugInfo` from here on, also for what is there already.
  public func dropDebugInfo() {
    options.dropsDebugInfo = true
    for f in module.functions where f.isDefinition { module.eraseDebugInfo(f) }
    invalidateAll()
    module.flushDeleted()
  }

  /// Something changed the module outside of a pass.
  public func invalidateAll() {
    currentPassChanged = true
    calleeCache = nil
    effectsGeneration += 1
    for f in module.functionList { f.getAs(NsilFunctionNode.self).clientData = nil }
  }

  // MARK: Checking

  /// Calls that a pass has erased: not inlined, not in a block that went, not replaced by another
  /// call, and not without effects.
  public private(set) var lostCalls: [(pass: String, caller: String, callee: String)] = []
  /// Whether `lostCalls` is filled in.
  public var watchesCalls: Bool { get { module.callLog != nil } set { module.callLog = newValue ? NsilCallLog() : nil } }

  private func checkCalls() {
    let l = module.callLog!
    if !l.erased.isEmpty {
      let lost = l.erased.filter { e in
        guard let f = e.callee?.getAs(Function.self) else { return true }
        // A global that is static data (initialize-static-globals does that only if the initialiser
        // has no other effects) has nothing left to initialise.
        if f.globalOfGlobalInitFunction?.staticInitValue != nil { return false }
        // Asked twice, an array says the same. The body would show it, but on demand (sopt_ondemand.swift)
        // there is none for calls in generic functions of which only copies are needed.
        switch f.isDefinition ? ArrayCallKind.none : soptArrayKind(f) {
        case .getCount, .getCapacity: return false
        default: break
        }
        let effects = f.effects.sideEffects?.global ?? f.getSideEffects()
        return effects.memory.write || effects.ownership.destroy || !f.isDefinition && effects.memory.read
      }
      var made = l.made
      for e in lost {
        // The initialiser of a global has effects once: another call of it will do.
        if let f = e.callee?.getAs(Function.self), f.isGlobalInitFunction,
           e.caller.getAs(Function.self).instructions.contains(where: { ($0 as? ApplyInst)?.referencedFunction == f }) { continue }
        // How many elements an array has that was made here.
        if let f = e.callee?.getAs(Function.self), currentPass == "array-count-propagation", f.hasSemanticsAttribute("array.get_count") { continue }
        // The same question about an array twice, whose answer the first call gives. (In the library's
        // own passes the effects of what the callee calls aren't known yet.)
        if let f = e.callee?.getAs(Function.self), currentPass == "high-level-common-subexpression-elimination",
           f.bridged.node.nsilSemanticsAttrs.contains(where: { $0.hasPrefix("array.") }),
           e.caller.getAs(Function.self).instructions.contains(where: { ($0 as? ApplyInst)?.referencedFunction == f }) { continue }
        // The same index of an array checked twice.
        if let f = e.callee?.getAs(Function.self), currentPass == "bcopts", NsilCallLog.isIndexCheck(f), let index = e.arguments.first,
           e.caller.getAs(Function.self).instructions.contains(where: {
             guard let a = $0 as? ApplyInst else { return false }
             return a.referencedFunction == f && a.arguments.first?.bridged.obj == index
           }) { continue }
        // A method of a class twice.
        if e.callee == nil, currentPass == "common-subexpression-elimination" || currentPass == "high-level-common-subexpression-elimination", isAnsweredByOther(e) { continue }
        // A key path that is written down, and the access that takes the call's place.
        if l.takesCopy(of: e) || e.asksForOffset && l.takesEnum(of: e) { continue }
        // `==` of enums with raw values that compares the cases instead (SimplifyApply.swift).
        // Before calls are looked for: what was inlined from one place has one location.
        if let f = e.callee?.getAs(Function.self), f.hasSemanticsAttribute("rawrepresentable.is_equal"), l.takesTags(of: e) { continue }
        if let k = made.firstIndex(where: { $0.isSamePlace(as: e.location) }) { made.remove(at: k); continue }
        // The cast of an array to its own type, which becomes a copy in an optional (there, too).
        if let f = e.callee?.getAs(Function.self), f.hasSemanticsAttribute("array.conditional_cast"), l.takesEnum(of: e) { continue }
        lostCalls.append((currentPass, e.caller.getAs(Function.self).name.string, e.callee?.getAs(Function.self).name.string ?? "?"))
      }
      l.erased = []
    }
    l.made = []
    l.tagsRead = []
    l.enumsMade = []
    l.copiesMade = []
    l.inlined = nil
  }

  /// Whether the caller still has the same call of a class's method, and none of the methods that
  /// it may be has an effect. That is what CSE has to ask before it takes the result of the first.
  private func isAnsweredByOther(_ e: NsilCallLog.Erased) -> Bool {
    guard let method = e.method else { return false }
    let f = e.caller.getAs(Function.self)
    let analysis = FunctionPassContext(_bridged: SoptContext(self, function: f).bridged).calleeAnalysis
    return f.instructions.contains { i in
      guard let a = i as? ApplyInst, let m = a.callee as? ClassMethodInst, m.member.bridged.isEqualTo(method),
            a.arguments.count == e.methodArguments.count else { return false }
      for (x, y) in zip(a.arguments, e.methodArguments) where x.bridged.obj != y { return false }
      return analysis.getSideEffects(ofApply: a).getMemBehavior(observeRetains: false) == .None
    }
  }

  /// Checks the function with sopt_verify.swift and lib/silload's verifier, and that no cached
  /// analysis is stale. True: it's fine. Errors are added to `errors`.
  @discardableResult
  public func verify(_ f: Function) -> Bool {
    let before = errors.count
    for m in soptVerify(f, self) { report(m, f) }
    if errors.count == before {
      // lib/silload's verifier, which runs upstream's, too, if that can't trap. What SILGen
      // makes may forget values on the way to an `unreachable`.
      let lifetimes = module.stage == .Raw ? SldLifetimes.incomplete : .complete
      for e in sldVerify(f, SoptContext(self, function: f), lifetimes: lifetimes) { report(e.text, f) }
    }
    for s in staleAnalyses(f) { report("stale " + s, f) }
    return errors.count == before
  }
  @discardableResult
  public func verifyModule() -> Bool {
    var ok = true
    for f in module.functions where f.isDefinition { ok = verify(f) && ok }
    return ok
  }
}

/// `part` occurs in `s`.
func soptContains(_ s: String, _ part: String) -> Bool {
  let a = Array(s.utf8), b = Array(part.utf8)
  if b.isEmpty { return true }
  if a.count < b.count { return false }
  for i in 0 ... a.count - b.count {
    var k = 0
    while k < b.count && a[i + k] == b[k] { k += 1 }
    if k == b.count { return true }
  }
  return false
}
