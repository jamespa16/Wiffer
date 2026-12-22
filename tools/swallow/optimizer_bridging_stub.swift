// upstream's include/swift/SILOptimizer/OptimizerBridging.h as Swift declarations, for
// check_optimizer.sh. Nothing here works: it is the list of what the analyses and the
// pass manager have to provide before the vendored passes can run.

private func todo() -> Never { fatalError("not implemented") }

// MARK: - Analyses

public struct BridgedAliasAnalysis {
  let aa: UnsafeMutableRawPointer
  static func registerAnalysis(
    _ initFn: (BridgedAliasAnalysis, Int) -> (), _ destroyFn: (BridgedAliasAnalysis) -> (),
    _ getMemEffectsFn: (BridgedContext, BridgedAliasAnalysis, BridgedValue, BridgedInstruction) -> BridgedMemoryBehavior,
    _ isObjReleasedFn: (BridgedContext, BridgedAliasAnalysis, BridgedValue, BridgedInstruction) -> Bool,
    _ isAddrVisibleFromObjFn: (BridgedContext, BridgedAliasAnalysis, BridgedValue, BridgedValue) -> Bool,
    _ mayAliasFn: (BridgedContext, BridgedAliasAnalysis, BridgedValue, BridgedValue) -> Bool) { todo() }
}
public struct BridgedCalleeAnalysis {
  public struct CalleeList {
    public func isIncomplete() -> Bool { todo() }
    public func getCount() -> Int { todo() }
    public func getCallee(_ i: Int) -> BridgedFunction { todo() }
  }
  public func getCallees(_ callee: BridgedValue) -> CalleeList { todo() }
  public func getDestructors(_ type: BridgedType, _ isExactType: Bool) -> CalleeList { todo() }
  static func registerAnalysis(
    _ isDeinitBarrierFn: (BridgedInstruction, BridgedCalleeAnalysis) -> Bool,
    _ getEffectsFn: (BridgedInstruction, Bool, BridgedCalleeAnalysis) -> BridgedMemoryBehavior) { todo() }
}
public struct BridgedDeadEndBlocksAnalysis {
  public func isDeadEnd(_ block: BridgedBasicBlock) -> Bool { todo() }
}
public struct BridgedDomChildrenIterator {
  public init(_ tree: BridgedDomTree, _ bb: BridgedBasicBlock) { todo() }
  public mutating func next() -> OptionalBridgedBasicBlock { todo() }
}
public struct BridgedDomTree {
  public func dominates(_ dominating: BridgedBasicBlock, _ dominated: BridgedBasicBlock) -> Bool { todo() }
  public func getImmediateDominator(_ block: BridgedBasicBlock) -> OptionalBridgedBasicBlock { todo() }
}
public struct BridgedPostDomTree {
  public func postDominates(_ dominating: BridgedBasicBlock, _ dominated: BridgedBasicBlock) -> Bool { todo() }
}
public struct BridgedOptimizerUtilities {
  static func registerLifetimeCompletion(
    _ completeAllLifetimesFn: (BridgedContext, BridgedFunction, Bool) -> (),
    _ completeLifetimeFn: (BridgedContext, BridgedArrayRef, BridgedArrayRef) -> ()) { todo() }
  static func registerControlFlowUtils(_ breakInfiniteLoopsFn: (BridgedContext, BridgedFunction) -> ()) { todo() }
}
public struct BridgedLoop {
  public func getInnerLoopCount() -> Int { todo() }
  public func getInnerLoop(_ index: Int) -> BridgedLoop { todo() }
  public func getBasicBlockCount() -> Int { todo() }
  public func getBasicBlock(_ index: Int) -> BridgedBasicBlock { todo() }
  public func getPreheader() -> OptionalBridgedBasicBlock { todo() }
  public func getHeader() -> BridgedBasicBlock { todo() }
  public func contains(_ block: BridgedBasicBlock) -> Bool { todo() }
}
public struct BridgedLoopTree {
  public func getTopLevelLoopCount() -> Int { todo() }
  public func getLoop(_ index: Int) -> BridgedLoop { todo() }
  public func splitEdge(_ bb: BridgedBasicBlock, _ edgeIndex: Int, _ domTree: BridgedDomTree) -> BridgedBasicBlock { todo() }
}
/// include/swift/SILOptimizer/Analysis/ArrayCallKind.h; the importer drops the `k`.
public enum ArrayCallKind: Int {
  case none = 0, arrayPropsIsNativeTypeChecked, checkSubscript, checkIndex, getCount, getCapacity
  case getElement, getElementAddress, makeMutable, endMutation, mutateUnknown, reserveCapacityForAppend
  case withUnsafeMutableBufferPointer, appendContentsOf, appendElement, arrayInit, arrayInitEmpty
  case arrayUninitialized, arrayUninitializedIntrinsic, arrayFinalizeIntrinsic
}

// MARK: - The pass context

public struct BridgedPassContext {
  public struct DevirtResult { let newApply: OptionalBridgedInstruction; let cfgChanged: Bool }
  public struct ClosureArgMangling {
    let argIdx: Int; let inst: OptionalBridgedInstruction; let otherArgIdx: Int
  }
  public enum AssertConfiguration: Int { case Debug = 0, Release, Unchecked }

  public init(_ ctxt: BridgedContext) { todo() }
  public func hadError() -> Bool { todo() }
  public func notifyDependencyOnBodyOf(_ otherFunction: BridgedFunction) { todo() }
  public func updateAnalysis() { todo() }

  public func getAliasAnalysis() -> BridgedAliasAnalysis { todo() }
  public func getCalleeAnalysis() -> BridgedCalleeAnalysis { todo() }
  public func getDeadEndBlocksAnalysis() -> BridgedDeadEndBlocksAnalysis { todo() }
  public func getDomTree() -> BridgedDomTree { todo() }
  public func getPostDomTree() -> BridgedPostDomTree { todo() }
  public func getSwiftArrayDecl() -> BridgedDeclObj { todo() }
  public func getSwiftMutableSpanDecl() -> BridgedDeclObj { todo() }
  public func getLoopTree() -> BridgedLoopTree { todo() }
  public func getLoop() -> BridgedLoop { todo() }
  public static func getArraySemanticsCallKind(_ inst: BridgedInstruction) -> ArrayCallKind { todo() }
  public func canHoistArraySemanticsCall(_ inst: BridgedInstruction, _ toInst: BridgedInstruction) -> Bool { todo() }
  public func hoistArraySemanticsCall(_ inst: BridgedInstruction, _ beforeInst: BridgedInstruction) { todo() }

  public func getDiagnosticEngine() -> BridgedDiagnosticEngine { todo() }
  public func isWholeModule() -> Bool { todo() }
  public func getModuleDecl() -> BridgedDeclObj { todo() }

  public func tryOptimizeApplyOfPartialApply(_ closure: BridgedInstruction) -> Bool { todo() }
  public func tryDeleteDeadClosure(_ closure: BridgedInstruction, _ needKeepArgsAlive: Bool) -> Bool { todo() }
  public func visitTypesWithEmittedMetadata(_ context: UnsafeMutableRawPointer,
                                            _ callback: (UnsafeMutableRawPointer, BridgedType) -> ()) { todo() }
  public func visitConformancesWithEagerlyEmittedWitnessTables(
    _ context: UnsafeMutableRawPointer, _ callback: (UnsafeMutableRawPointer, BridgedConformance) -> ()) { todo() }
  public func tryDevirtualizeApply(_ apply: BridgedInstruction, _ isMandatory: Bool) -> DevirtResult { todo() }
  public func tryOptimizeKeypath(_ apply: BridgedInstruction) -> Bool { todo() }
  public func constantFoldBuiltin(_ builtin: BridgedInstruction) -> OptionalBridgedValue { todo() }
  public func specializeFunction(_ function: BridgedFunction, _ substitutions: BridgedSubstitutionMap,
                                 _ convertIndirectToDirect: Bool, _ isMandatory: Bool) -> OptionalBridgedFunction { todo() }
  public func deserializeAllCallees(_ function: BridgedFunction, _ deserializeAll: Bool) { todo() }
  public func specializeClassMethodInst(_ cm: BridgedInstruction) -> Bool { todo() }
  public func specializeWitnessMethodInst(_ wm: BridgedInstruction) -> Bool { todo() }
  public func specializeKeyPathInst(_ kpi: BridgedInstruction) -> Bool { todo() }
  public func specializeAppliesInFunction(_ function: BridgedFunction, _ isMandatory: Bool) -> Bool { todo() }
  public func mangleOutlinedVariable(_ function: BridgedFunction) -> BridgedOwnedString { todo() }
  public func mangleAsyncRemoved(_ function: BridgedFunction) -> BridgedOwnedString { todo() }
  public func mangleWithDeadArgs(_ deadArgIndices: BridgedArrayRef, _ function: BridgedFunction) -> BridgedOwnedString { todo() }
  public func mangleWithClosureArgs(_ closureArgManglings: BridgedArrayRef, _ callee: BridgedFunction) -> BridgedOwnedString { todo() }
  public func mangleWithConstCaptureArgs(_ constArgs: BridgedArrayRef, _ callee: BridgedFunction) -> BridgedOwnedString { todo() }
  public func mangleWithBoxToStackPromotedArgs(_ indices: BridgedArrayRef, _ original: BridgedFunction) -> BridgedOwnedString { todo() }
  public func mangleWithExplodedPackArgs(_ packArgs: BridgedArrayRef, _ callee: BridgedFunction) -> BridgedOwnedString { todo() }
  public func mangleWithChangedRepresentation(_ callee: BridgedFunction) -> BridgedOwnedString { todo() }
  public func inlineFunction(_ apply: BridgedInstruction, _ mandatoryInline: Bool) { todo() }
  public func eraseFunction(_ function: BridgedFunction) { todo() }
  public func shouldExpand(_ type: BridgedType) -> Bool { todo() }

  public func getStaticSize(_ type: BridgedType) -> Int { todo() }
  public func getStaticAlignment(_ type: BridgedType) -> Int { todo() }
  public func getStaticStride(_ type: BridgedType) -> Int { todo() }
  public func canMakeStaticObjectReadOnly(_ type: BridgedType) -> Bool { todo() }
  public func hasClassFixedMetadataLayout(_ classDecl: BridgedDeclObj) -> Bool { todo() }
  public func fitsInOpaqueExistentialPayload(_ type: BridgedType) -> Bool { todo() }

  public func notifyInvalidatedStackNesting() { todo() }
  public func getNeedFixStackNesting() -> Bool { todo() }
  public func fixStackNesting(_ function: BridgedFunction) { todo() }
  public func getNeedBreakInfiniteLoops() -> Bool { todo() }
  public func setNeedBreakInfiniteLoops(_ value: Bool) { todo() }
  public func getNeedCompleteLifetimes() -> Bool { todo() }
  public func setNeedCompleteLifetimes(_ value: Bool) { todo() }

  public func getFirstFunctionInModule() -> OptionalBridgedFunction { todo() }
  public static func getNextFunctionInModule(_ function: BridgedFunction) -> OptionalBridgedFunction { todo() }
  public func getFirstGlobalInModule() -> OptionalBridgedGlobalVar { todo() }
  public static func getNextGlobalInModule(_ global: BridgedGlobalVar) -> OptionalBridgedGlobalVar { todo() }
  public func getNumVTables() -> Int { todo() }
  public func getVTable(_ index: Int) -> BridgedVTable { todo() }
  public func getFirstWitnessTableInModule() -> OptionalBridgedWitnessTable { todo() }
  public static func getNextWitnessTableInModule(_ table: BridgedWitnessTable) -> OptionalBridgedWitnessTable { todo() }
  public func getFirstDefaultWitnessTableInModule() -> OptionalBridgedDefaultWitnessTable { todo() }
  public static func getNextDefaultWitnessTableInModule(_ table: BridgedDefaultWitnessTable) -> OptionalBridgedDefaultWitnessTable { todo() }

  public func continueWithNextSubpassRun(_ inst: OptionalBridgedInstruction) -> Bool { todo() }
  public func continueWithNextSubpassRun(_ value: OptionalBridgedValue) -> Bool { todo() }
  public func initializeNestedPassContext(_ newFunction: BridgedFunction) -> BridgedContext { todo() }
  public func deinitializedNestedPassContext() { todo() }
  public func addFunctionToPassManagerWorklist(_ newFunction: BridgedFunction, _ oldFunction: BridgedFunction) { todo() }

  public func useAggressiveReg2MemForCodeSize() -> Bool { todo() }
  public func enableStackProtection() -> Bool { todo() }
  public func enableMergeableTraps() -> Bool { todo() }
  public func hasFeature(_ feature: BridgedFeature) -> Bool { todo() }
  public func shouldRemoveCondFail(_ message: BridgedStringRef, _ function: BridgedStringRef) -> Bool { todo() }
  public func enableMoveInoutStackProtection() -> Bool { todo() }
  public func getAssertConfiguration() -> AssertConfiguration { todo() }
  public func enableSimplificationFor(_ inst: BridgedInstruction) -> Bool { todo() }
  public func enableWMORequiredDiagnostics() -> Bool { todo() }
  public func noAllocations() -> Bool { todo() }
  public func createSpecializedFunctionDeclaration(
    _ specializedName: BridgedStringRef, _ parameters: UnsafePointer<BridgedParameterInfo>?, _ parameterCount: Int,
    _ results: UnsafePointer<BridgedResultInfo>?, _ resultCount: Int, _ original: BridgedFunction,
    _ representation: BridgedASTType.FunctionTypeRepresentation, _ makeBare: Bool,
    _ preserveGenericSignature: Bool) -> BridgedFunction { todo() }
  public func completeLifetime(_ value: BridgedValue) -> Bool { todo() }
}

// MARK: - Free functions

func BeginApply_canInline(_ beginApply: BridgedInstruction) -> Bool { todo() }
public struct BridgedInferredVariableName { let name: BridgedStringRef; let root: OptionalBridgedValue }
func VariableNameInferrer_inferNameAndRoot(_ value: BridgedValue) -> BridgedInferredVariableName { todo() }
public enum BridgedDynamicCastResult { case willSucceed, maySucceed, willFail }
func classifyDynamicCastBridged(_ source: BridgedCanType, _ dest: BridgedCanType, _ function: BridgedFunction,
                                _ sourceTypeIsExact: Bool) -> BridgedDynamicCastResult { todo() }
func classifyDynamicCastBridged(_ inst: BridgedInstruction) -> BridgedDynamicCastResult { todo() }
public struct BridgedFunctionPassCtxt { public let function: BridgedFunction; public let passContext: BridgedContext }
public struct BridgedInstructionPassCtxt { public let instruction: BridgedInstruction; public let passContext: BridgedContext }

/// PassManager/PassRegistration.swift is left out: registration goes through C function
/// pointers with Swift structs, and a native pass manager calls the passes itself.
protocol SILCombineSimplifiable: Instruction { func simplify(_ context: SimplifyContext) }
