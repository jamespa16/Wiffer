// What a pass sees of the pass manager: SwiftPassInvocation upstream, and
// BridgedPassContext, the struct between it and the vendored passes
// (include/swift/SILOptimizer/OptimizerBridging.h, lib/.../Utils/OptimizerBridging.cpp).

/// The analyses of one function and what the pass manager remembers about it; kept in the
/// function's `clientData`.
final class SoptFunctionInfo {
  var dominators: SoptDomTree? = nil
  var postDominators: SoptDomTree? = nil
  var loops: SoptLoopTree? = nil
  var deadEnds: SoptDeadEnds? = nil
  var alias: SoptAliasCache? = nil
  /// The alias cache was made before this many changes of effects anywhere.
  var effectsGeneration = 0
  /// Passes, by number, that changed nothing since the function last changed.
  var completedPasses = SoptPassSet()
  // For the inliner: what is new after any change.
  var coldBlocks: SoptColdBlocks? = nil
  var shortestPaths: SoptShortestPaths? = nil
  var isSelfRecursive: Bool? = nil
  /// How often the function was derived from another one in this run of passes.
  var derivationLevel = 0
}

/// Passes by number, in the function's own object: there is one of these for every function. The
/// pipelines have about 160; one behind the 256th is never in it, and runs again.
struct SoptPassSet {
  private var a: UInt64 = 0, b: UInt64 = 0, c: UInt64 = 0, d: UInt64 = 0
  func contains(_ n: Int) -> Bool {
    let bit: UInt64 = 1 << UInt64(n & 63)
    switch n >> 6 {
    case 0: return a & bit != 0
    case 1: return b & bit != 0
    case 2: return c & bit != 0
    case 3: return d & bit != 0
    default: return false
    }
  }
  mutating func insert(_ n: Int) {
    let bit: UInt64 = 1 << UInt64(n & 63)
    switch n >> 6 {
    case 0: a |= bit
    case 1: b |= bit
    case 2: c |= bit
    case 3: d |= bit
    default: break
    }
  }
}

/// The memory in which AliasAnalysis.swift keeps its cache. The cache has counted references to
/// instructions: it has to go before their memory does.
final class SoptAliasCache {
  static var size: Int { 64 }
  let memory: UnsafeMutableRawPointer
  init() {
    memory = .allocate(byteCount: SoptAliasCache.size, alignment: 16)
    soptHooks.initAliasCache?(BridgedAliasAnalysis(aa: memory), SoptAliasCache.size)
  }
  /// Forgets everything, and with it the counted references to instructions.
  func clear() {
    soptHooks.destroyAliasCache?(BridgedAliasAnalysis(aa: memory))
    soptHooks.initAliasCache?(BridgedAliasAnalysis(aa: memory), SoptAliasCache.size)
  }
  deinit {
    soptHooks.destroyAliasCache?(BridgedAliasAnalysis(aa: memory))
    memory.deallocate()
  }
}

/// Swift functions that upstream's C++ calls back.
struct SoptHooks {
  typealias OfValue<R> = (BridgedContext, BridgedAliasAnalysis, BridgedValue, BridgedInstruction) -> R
  typealias OfValues = (BridgedContext, BridgedAliasAnalysis, BridgedValue, BridgedValue) -> Bool
  var isRegistered = false
  var initAliasCache: ((BridgedAliasAnalysis, Int) -> ())? = nil
  var destroyAliasCache: ((BridgedAliasAnalysis) -> ())? = nil
  var memoryBehavior: OfValue<BridgedMemoryBehavior>? = nil
  var isObjectReleased: OfValue<Bool>? = nil
  var isAddressVisible: OfValues? = nil
  var mayAlias: OfValues? = nil
  var isDeinitBarrier: ((BridgedInstruction, BridgedCalleeAnalysis) -> Bool)? = nil
  var applyBehavior: ((BridgedInstruction, Bool, BridgedCalleeAnalysis) -> BridgedMemoryBehavior)? = nil
  var completeAllLifetimes: ((BridgedContext, BridgedFunction, Bool) -> ())? = nil
  var completeLifetime: ((BridgedContext, BridgedArrayRef, BridgedArrayRef) -> ())? = nil
  var breakInfiniteLoops: ((BridgedContext, BridgedFunction) -> ())? = nil
}
var soptHooks = SoptHooks()

func soptRegisterHooks() {
  if soptHooks.isRegistered { return }
  soptHooks.isRegistered = true
  AliasAnalysis.register()
  CalleeAnalysis.register()
  registerLifetimeCompletion()
  registerControlFlowUtils()
}

public struct BridgedAliasAnalysis {
  let aa: UnsafeMutableRawPointer
  static func registerAnalysis(
    _ initFn: @escaping (BridgedAliasAnalysis, Int) -> (), _ destroyFn: @escaping (BridgedAliasAnalysis) -> (),
    _ getMemEffectsFn: @escaping SoptHooks.OfValue<BridgedMemoryBehavior>,
    _ isObjReleasedFn: @escaping SoptHooks.OfValue<Bool>,
    _ isAddrVisibleFromObjFn: @escaping SoptHooks.OfValues,
    _ mayAliasFn: @escaping SoptHooks.OfValues) {
    soptHooks.initAliasCache = initFn
    soptHooks.destroyAliasCache = destroyFn
    soptHooks.memoryBehavior = getMemEffectsFn
    soptHooks.isObjectReleased = isObjReleasedFn
    soptHooks.isAddressVisible = isAddrVisibleFromObjFn
    soptHooks.mayAlias = mayAliasFn
  }
}

public struct BridgedOptimizerUtilities {
  static func registerLifetimeCompletion(
    _ completeAllLifetimesFn: @escaping (BridgedContext, BridgedFunction, Bool) -> (),
    _ completeLifetimeFn: @escaping (BridgedContext, BridgedArrayRef, BridgedArrayRef) -> ()) {
    soptHooks.completeAllLifetimes = completeAllLifetimesFn
    soptHooks.completeLifetime = completeLifetimeFn
  }
  static func registerControlFlowUtils(_ breakInfiniteLoopsFn: @escaping (BridgedContext, BridgedFunction) -> ()) {
    soptHooks.breakInfiniteLoops = breakInfiniteLoopsFn
  }
}

/// The context of one pass on one function, or of a module pass (then without a function).
/// A pass that works on a second function gets a nested one.
final class SoptContext: NsilContext {
  unowned(unsafe) let manager: SoptPassManager
  var needFixStackNesting = false
  private(set) var nested: SoptContext? = nil

  init(_ m: SoptPassManager, function: Function? = nil) {
    manager = m
    super.init(m.module, function: function)
  }

  /// Every change passes through here before an analysis is asked again; the analyses
  /// themselves are dropped at the end of the pass or by `updateAnalysis`.
  func updateAnalysis() {
    if changes != 0 { manager.invalidate(function, changes) }
    clearChanges()
  }

  func beginNested(_ f: Function) -> SoptContext {
    precondition(nested == nil, "silopt: only one nested pass context at a time")
    let c = SoptContext(manager, function: f)
    nested = c
    return c
  }
  func endNested() {
    guard let c = nested else { fatalError("silopt: no nested pass context") }
    c.finish()
    nested = nil
  }

  /// At the end of a pass: what upstream asserts.
  func finish() {
    if needFixStackNesting { manager.report("stack nesting was not fixed", function) }
    if !isCleared { manager.report("a stack or a cloner was not given back", function) }
    if let i = function?.bridged.obj.getAs(NsilFunctionNode.self) {
      if i.needBreakInfiniteLoops { manager.report("infinite loops were not broken", function) }
      if i.needCompleteLifetimes { manager.report("lifetimes were not completed", function) }
    }
    needFixStackNesting = false
    updateAnalysis()
  }

  override func moveFunctionBody(_ from: NsilFunctionNode, _ to: NsilFunctionNode) {
    super.moveFunctionBody(from, to)
    manager.invalidate(SwiftObject(from).getAs(Function.self), SoptPassManager.everything)
    manager.invalidate(SwiftObject(to).getAs(Function.self), SoptPassManager.everything)
  }
  override func lookupStdlibFunction(_ name: String) -> Function? { manager.stdlibFunction(name) }
  override func loadFunction(_ name: String, loadCalleesRecursively: Bool) -> Function? {
    manager.load(name, recursively: loadCalleesRecursively)
  }
}

public struct BridgedPassContext {
  public struct DevirtResult { let newApply: OptionalBridgedInstruction; let cfgChanged: Bool }
  public struct ClosureArgMangling {
    let argIdx: Int; let inst: OptionalBridgedInstruction; let otherArgIdx: Int
  }
  public enum AssertConfiguration: Int { case Debug = 0, Release, Unchecked, DisableReplacement }

  let context: SoptContext
  var manager: SoptPassManager { context.manager }
  var module: NsilModule { context.module }
  private var options: SoptOptions { context.manager.options }
  /// The function of a function pass or a nested context.
  var function: Function { context.function! }
  private var info: SoptFunctionInfo { manager.info(function) }

  /// Passes only run in contexts that the pass manager makes.
  public init(_ ctxt: BridgedContext) { context = unsafeDowncast(ctxt.native, to: SoptContext.self) }
  public func hadError() -> Bool { manager.hadError }
  public func notifyDependencyOnBodyOf(_ otherFunction: BridgedFunction) { manager.dependsOnCalleeBodies = true }
  public func updateAnalysis() { context.updateAnalysis() }

  // MARK: Analyses

  public func getAliasAnalysis() -> BridgedAliasAnalysis { BridgedAliasAnalysis(aa: manager.aliasCache(function).memory) }
  public func getCalleeAnalysis() -> BridgedCalleeAnalysis { BridgedCalleeAnalysis(callees: manager.callees) }
  public func getDeadEndBlocksAnalysis() -> BridgedDeadEndBlocksAnalysis {
    BridgedDeadEndBlocksAnalysis(blocks: manager.deadEnds(function))
  }
  public func getDomTree() -> BridgedDomTree { BridgedDomTree(tree: manager.dominators(function)) }
  public func getPostDomTree() -> BridgedPostDomTree { BridgedPostDomTree(tree: manager.postDominators(function)) }
  public func getLoopTree() -> BridgedLoopTree { BridgedLoopTree(tree: manager.loops(function)) }

  // MARK: The module

  public func getSwiftArrayDecl() -> BridgedDeclObj { context.bridged.getSwiftArrayDecl() }
  public func getSwiftMutableSpanDecl() -> BridgedDeclObj { context.bridged.getSwiftMutableSpanDecl() }
  public func getDiagnosticEngine() -> BridgedDiagnosticEngine {
    BridgedDiagnosticEngine(raw: Unmanaged.passUnretained(module.ast).toOpaque())
  }
  public func isWholeModule() -> Bool { module.isWholeModule }
  public func getModuleDecl() -> BridgedDeclObj { module.swiftModule.bridged }

  public func getFirstFunctionInModule() -> OptionalBridgedFunction { OptionalBridgedFunction(obj: module.functionList.first) }
  public static func getNextFunctionInModule(_ function: BridgedFunction) -> OptionalBridgedFunction {
    OptionalBridgedFunction(obj: function.node.nextInModule)
  }
  public func getFirstGlobalInModule() -> OptionalBridgedGlobalVar { OptionalBridgedGlobalVar(obj: module.globalList.first) }
  public static func getNextGlobalInModule(_ global: BridgedGlobalVar) -> OptionalBridgedGlobalVar {
    OptionalBridgedGlobalVar(obj: global.node.nextInModule)
  }
  public func getNumVTables() -> Int { module.vTables.count }
  public func getVTable(_ index: Int) -> BridgedVTable { BridgedVTable(module.vTables[index]) }
  // Tables don't know their module, so the context finds the next one.
  public func getFirstWitnessTableInModule() -> OptionalBridgedWitnessTable {
    OptionalBridgedWitnessTable(table: module.witnessTables.first.map { nsilHeader($0) })
  }
  public static func getNextWitnessTableInModule(_ table: BridgedWitnessTable) -> OptionalBridgedWitnessTable {
    OptionalBridgedWitnessTable(table: table.native.next.map { nsilHeader($0) })
  }
  public func getFirstDefaultWitnessTableInModule() -> OptionalBridgedDefaultWitnessTable {
    OptionalBridgedDefaultWitnessTable(table: module.defaultWitnessTables.first.map { nsilHeader($0) })
  }
  public static func getNextDefaultWitnessTableInModule(_ table: BridgedDefaultWitnessTable) -> OptionalBridgedDefaultWitnessTable {
    OptionalBridgedDefaultWitnessTable(table: table.native.next.map { nsilHeader($0) })
  }

  /// Types for which code generation emits metadata although nothing in SIL refers to it:
  /// the client says which (`SoptOptions.typesWithEmittedMetadata`).
  public func visitTypesWithEmittedMetadata(_ context: UnsafeMutableRawPointer,
                                            _ callback: (UnsafeMutableRawPointer, BridgedType) -> ()) {
    for t in options.typesWithEmittedMetadata { callback(context, t) }
  }
  public func visitConformancesWithEagerlyEmittedWitnessTables(
    _ context: UnsafeMutableRawPointer, _ callback: (UnsafeMutableRawPointer, BridgedConformance) -> ()) {
    for c in options.eagerConformances { callback(context, c) }
  }
  public func deserializeAllCallees(_ function: BridgedFunction, _ deserializeAll: Bool) {
    manager.loadCallees(of: function.function, all: deserializeAll)
  }
  public func eraseFunction(_ function: BridgedFunction) { manager.erase(function.function) }

  // MARK: State of the pass

  public func notifyInvalidatedStackNesting() { context.needFixStackNesting = true }
  public func getNeedFixStackNesting() -> Bool { context.needFixStackNesting }
  public func fixStackNesting(_ function: BridgedFunction) {
    let change = soptFixStackNesting(function)
    if change != .none { context.notify(.Instructions) }
    if change == .blocks { context.notify(.Branches) }
    context.needFixStackNesting = false
  }
  public func getNeedBreakInfiniteLoops() -> Bool { function.needBreakInfiniteLoops }
  public func setNeedBreakInfiniteLoops(_ value: Bool) { function.needBreakInfiniteLoops = value }
  public func getNeedCompleteLifetimes() -> Bool { function.needCompleteLifetimes }
  public func setNeedCompleteLifetimes(_ value: Bool) { function.needCompleteLifetimes = value }

  public func continueWithNextSubpassRun(_ inst: OptionalBridgedInstruction) -> Bool { manager.continueWithNextSubpass() }
  public func continueWithNextSubpassRun(_ value: OptionalBridgedValue) -> Bool { manager.continueWithNextSubpass() }
  public func initializeNestedPassContext(_ newFunction: BridgedFunction) -> BridgedContext {
    context.beginNested(newFunction.function).bridged
  }
  public func deinitializedNestedPassContext() { context.endNested() }
  public func addFunctionToPassManagerWorklist(_ newFunction: BridgedFunction, _ oldFunction: BridgedFunction) {
    manager.addToWorklist(newFunction.function, derivedFrom: oldFunction.function)
  }

  // MARK: Options

  public func useAggressiveReg2MemForCodeSize() -> Bool { options.useAggressiveReg2MemForCodeSize }
  public func enableStackProtection() -> Bool { options.enableStackProtection }
  public func enableMergeableTraps() -> Bool { options.enableMergeableTraps }
  public func hasFeature(_ feature: BridgedFeature) -> Bool { module.ast.features.contains(feature) }
  public func shouldRemoveCondFail(_ message: BridgedStringRef, _ function: BridgedStringRef) -> Bool {
    if options.removeRuntimeAsserts { return true }
    return options.condFailsToRemove.contains { message.isSame($0) || function.isSame($0) }
  }
  public func enableMoveInoutStackProtection() -> Bool { options.enableMoveInoutStackProtection }
  public func getAssertConfiguration() -> AssertConfiguration { options.assertConfiguration }
  public func enableSimplificationFor(_ inst: BridgedInstruction) -> Bool {
    if options.simplifyOnly.isEmpty && options.disabledPasses.isEmpty { return true }
    let name = String(BridgedStringRef(inst.kind.name))
    if options.disabledPasses.contains("simplify-" + name) { return false }
    return options.simplifyOnly.isEmpty || options.simplifyOnly.contains(name)
  }
  public func enableWMORequiredDiagnostics() -> Bool { options.enableWMORequiredDiagnostics }
  func enforcesStaticExclusivity() -> Bool { options.enforcesStaticExclusivity }
  func expandsAllAggregates() -> Bool { options.expandsAllAggregates }
  public func noAllocations() -> Bool { options.noAllocations }

  // MARK: Layout. These need code generation's type information; -1 and false mean unknown.

  public func getStaticSize(_ type: BridgedType) -> Int { options.typeLayout?(type)?.size ?? -1 }
  public func getStaticAlignment(_ type: BridgedType) -> Int { options.typeLayout?(type)?.alignment ?? -1 }
  public func getStaticStride(_ type: BridgedType) -> Int { options.typeLayout?(type)?.stride ?? -1 }
  public func canMakeStaticObjectReadOnly(_ type: BridgedType) -> Bool { options.canMakeStaticObjectReadOnly?(type) ?? false }
  public func hasClassFixedMetadataLayout(_ classDecl: BridgedDeclObj) -> Bool {
    options.hasFixedMetadataLayout?(classDecl.getAs(ClassDecl.self)) ?? false
  }
  /// The existential's inline buffer has three words.
  public func fitsInOpaqueExistentialPayload(_ type: BridgedType) -> Bool {
    guard let l = options.typeLayout?(type) else { return false }
    return l.size <= 24 && l.alignment <= 8 && l.isBitwiseTakable
  }

  /// InstOptUtils.cpp, shouldExpand: splitting the value up is worth it.
  public func shouldExpand(_ type: BridgedType) -> Bool {
    let f = context.function.map { $0.bridged } ?? BridgedFunction(obj: module.functionList[0])
    if !type.isLoadable(f) || type.type.isValueTypeWithDeinit { return false }
    var known: [Type: Int] = [:]
    return max(1, soptNumberOfFields(type.type, f.function, &known, depth: 0)) <= BridgedType.getMaxNumFieldsToExpand()
  }
}

extension BridgedType {
  var nsilIsStruct: Bool { ast.getNominalDecl().obj.map { $0.getAs(Decl.self) is StructDecl } ?? false }
}

public struct BridgedFunctionPassCtxt { public let function: BridgedFunction; public let passContext: BridgedContext }
public struct BridgedInstructionPassCtxt { public let instruction: BridgedInstruction; public let passContext: BridgedContext }

/// What the client chooses. The defaults are upstream's.
public struct SoptOptions {
  /// -Osize: the inliner takes less.
  public var optimizeForSize = true
  public struct Layout {
    public var size, alignment, stride: Int
    public var isBitwiseTakable = true
    public init(size: Int, alignment: Int, stride: Int, isBitwiseTakable: Bool = true) {
      self.size = size; self.alignment = alignment; self.stride = stride; self.isBitwiseTakable = isBitwiseTakable
    }
  }
  public var enableStackProtection = true
  public var enableMoveInoutStackProtection = false
  public var useAggressiveReg2MemForCodeSize = true
  public var enableMergeableTraps = false
  public var removeRuntimeAsserts = false
  /// SILOptions::EnforceExclusivityStatic: overlapping accesses are errors.
  public var enforcesStaticExclusivity = true
  /// Nobody reads debug info from what is made: debug_values are erased as soon as a body is there,
  /// which is not to change any code.
  public var dropsDebugInfo = false
  /// SILOptions::EnforceExclusivityDynamic. Embedded has no runtime that could check it.
  public var enforcesDynamicExclusivity = false
  /// Messages and function names (-cond-fail-config-file).
  public var condFailsToRemove: [BridgedStringRef] = []
  public var assertConfiguration = BridgedPassContext.AssertConfiguration.Debug
  /// -D: for Builtin.ifdef.
  public var compilationFlags: [String] = []
  public var enableWMORequiredDiagnostics = true
  public var noAllocations = false
  /// lower-aggregate-instrs takes everything apart: for tests.
  public var expandsAllAggregates = false
  /// SILOptions::EmbeddedSwift: all code of other modules that is reached becomes part of this
  /// one. (sil-opt leaves it off, whatever the language's features are.)
  public var isEmbedded = false
  /// With `isEmbedded`: what mandatory-linker brings from other modules although no SIL refers
  /// to it: the runtime's functions, and functions that are @used.
  public var linkedFunctions: [String] = []
  /// With `isEmbedded`, for a module with raw SIL of all that it could reach: whether a function
  /// is another module's and is only wanted if something needs it (sopt_ondemand.swift).
  public var isLibrary: ((Function) -> Bool)? = nil
  /// With `isLibrary`: its functions get the mandatory passes only if something needs them; and
  /// they go into others as the library's own passes leave them (sopt_library.swift).
  public var isOnDemand = true, optimizesLibrary = true
  /// -Onone: a debug_value counts as a use (SILOptions::OptMode).
  public var preservesDebugInfo = false
  /// Nobody steps through what is made: no debug_step in the place of what -Onone simplifies
  /// away, which can be half of all instructions there. No other code changes.
  public var leavesOutDebugSteps = false
  /// Warn about unreachable code whose place is a file's name, as in modules from SIL text.
  /// Otherwise it is taken to be another module's.
  public var warnsAboutFileLocations = false
  /// -sil-disable-copy-elimination-of-copyable-closure-capture
  public var keepsClosureCopies = false
  /// destroy-addr-hoisting as upstream has it, which runs the deinit of what an `inout` argument
  /// had before calls that could observe it. For upstream's tests.
  public var hoistsDestroysOverBarriers = false
  /// Mandatory passes also run on functions with @_optimize(none), and always.
  public var isMandatory = false
  /// Names of passes, or "simplify-" and an instruction's name.
  public var disabledPasses: [String] = []
  /// Only simplify these instructions (-simplify-instruction).
  public var simplifyOnly: [String] = []
  /// Stop after this many passes, and in the last one after this many steps: for finding
  /// the change that breaks something.
  public var maxPasses = Int.max
  public var maxSubpasses = Int.max
  /// Check functions and cached analyses after each pass that changed something.
  public var verifyEach = false
  public var typeLayout: ((BridgedType) -> Layout?)? = nil
  public var canMakeStaticObjectReadOnly: ((BridgedType) -> Bool)? = nil
  public var hasFixedMetadataLayout: ((ClassDecl) -> Bool)? = nil
  public var typesWithEmittedMetadata: [BridgedType] = []
  public var eagerConformances: [BridgedConformance] = []
  public init() {}
}

/// TypeLowering.cpp, countNumberOfInnerFields: 0 for what has no parts, which counts as one
/// where it is a struct's field. Enough to tell what is too many: it stops at 1000.
private func soptNumberOfFields(_ t: Type, _ f: Function, _ known: inout [Type: Int], depth: Int) -> Int {
  if let n = known[t] { return n }
  if depth > 100 { return 1000 }
  var n = 0
  if t.isStruct, let fields = t.getNominalFields(in: f) {
    for i in 0 ..< fields.count where n < 1000 { n += max(1, soptNumberOfFields(fields[i], f, &known, depth: depth + 1)) }
  } else if t.isTuple {
    for x in t.tupleElements where n < 1000 { n += soptNumberOfFields(x, f, &known, depth: depth + 1) }
  } else if t.isBuiltinFixedArray {
    let size = t.canonicalType.builtinFixedArraySizeType.rawType.bridged.node
    n = size.kind == .integer && size.a >= 0 ? Int(size.a) : 1
  } else if t.isEnum, let cases = t.getEnumCases(in: f) {
    for c in cases { if let p = c.payload { n = max(n, soptNumberOfFields(p, f, &known, depth: depth + 1)) } }
  }
  n = min(n, 1000)
  known[t] = n
  return n
}
