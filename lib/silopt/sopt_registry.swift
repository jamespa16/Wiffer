// The passes that upstream registers with C++ in PassManager/PassRegistration.swift,
// which is not compiled: it goes through C function pointers. Same names, same order.

func soptModulePasses() -> [ModulePass] {
  [
    mandatoryAllocBoxToStack,
    asyncDemotion,
    mandatoryPerformanceOptimizations,
    conformanceCheckOptimization,
    diagnoseUnknownConstValues,
    readOnlyGlobalVariablesPass,
    stackProtection,
    embeddedSwiftDiagnostics,
  ]
}

func soptFunctionPasses() -> [FunctionPass] {
  [
    allocBoxToStack,
    booleanLiteralFolding,
    commonSubexpressionElimination,
    highLevelCSE,
    embeddedWitnessCallSpecialization,
    letPropertyLowering,
    mergeBorrowScopes,
    mergeCondFailsPass,
    constantCapturePropagation,
    computeEscapeEffects,
    computeSideEffects,
    copySinking,
    condFailOptimization,
    diagnoseInfiniteRecursion,
    implicitDestroyChecker,
    destroyHoisting,
    mandatoryDestroyHoisting,
    initializeStaticGlobalsPass,
    objCBridgingOptimization,
    objectOutliner,
    stackPromotion,
    functionStackProtection,
    assumeSingleThreadedPass,
    classDestroyDevirtualizerPass,
    releaseDevirtualizerPass,
    simplificationPass,
    ononeSimplificationPass,
    lateOnoneSimplificationPass,
    cleanupDebugStepsPass,
    namedReturnValueOptimization,
    stripObjectHeadersPass,
    deadAccessScopeElimination,
    deadObjectElimination,
    mandatoryDeadObjectElimination,
    deadStoreElimination,
    redundantLoadElimination,
    mandatoryRedundantLoadElimination,
    earlyRedundantLoadElimination,
    redundantOverflowCheckRemoval,
    deinitDevirtualizer,
    lifetimeDependenceDiagnosticsPass,
    lifetimeDependenceInsertionPass,
    lifetimeDependenceScopeFixupPass,
    removeSILGenLifetimesPass,
    lifetimeResolutionPass,
    lifetimeResolutionDiagnosePass,
    copyToBorrowOptimization,
    tempRValueElimination,
    mandatoryTempRValueElimination,
    tempLValueElimination,
    mandatoryTempLValueElimination,
    closureSpecialization,
    autodiffClosureSpecialization,
    loopInvariantCodeMotionPass,
    killInvalidDebugValuesPass,
    deadDebugVariableEliminationPass,
    packTypeElimination,
    packSpecialization,
    trivialOwnershipElimination,
  ]
}

/// Upstream's C++ passes of the performance pipeline, as far as they are here.
func soptPerformancePasses() -> [SoptPass] {
  [
    SoptPass(soptDeadFunctionElimination),
    SoptPass(soptLateDeadFunctionElimination),
    SoptPass(soptDiagnosticDeadFunctionElimination),
    SoptPass(soptSerializeSIL),
    SoptPass(soptEarlyInliner),
    SoptPass(soptInliner),
    SoptPass(soptCombine),
    SoptPass(soptSimplifyCFGPass),
    SoptPass(soptJumpThreadingPass),
    SoptPass(soptSimplifyBlockArguments),
    SoptPass(soptSplitBlockArguments),
    SoptPass(soptMoveCondFails),
    SoptPass(soptSROA),
    SoptPass(soptEarlySROA),
    SoptPass(soptLowerAggregates),
    SoptPass(soptDCE),
    SoptPass(soptDevirtualizer),
    SoptPass(soptARCSequence),
    SoptPass(soptRetainSinking),
    SoptPass(soptReleaseHoisting),
    SoptPass(soptLateReleaseHoisting),
    SoptPass(soptCopyPropagation),
    SoptPass(soptSemanticARC),
    SoptPass(soptCOW),
    SoptPass(soptLoopRotate),
    SoptPass(soptLoopUnroll),
    SoptPass(soptArrayCountPropagation),
    SoptPass(soptDeadObjects),
    SoptPass(soptBoundsChecks),
    SoptPass(soptRedundantPhis),
    SoptPass(soptPhiExpansion),
    SoptPass(soptAccessMarkerElimination),
    SoptPass(soptDestroyAddrHoisting),
  ]
}

/// What SILCombine asks the Swift side to simplify.
protocol SILCombineSimplifiable: Instruction { func simplify(_ context: SimplifyContext) }

/// The instruction as a SILCombineSimplifiable, if upstream registers its kind.
func soptAsSILCombineSimplifiable(_ i: Instruction) -> SILCombineSimplifiable? {
  switch i.bridged.kind {
  case .beginBorrowInst: return unsafeDowncast(i, to: BeginBorrowInst.self)
  case .beginCOWMutationInst: return unsafeDowncast(i, to: BeginCOWMutationInst.self)
  case .builtinInst: return unsafeDowncast(i, to: BuiltinInst.self)
  case .condFailInst: return unsafeDowncast(i, to: CondFailInst.self)
  case .thinToThickFunctionInst: return unsafeDowncast(i, to: ThinToThickFunctionInst.self)
  case .explicitCopyAddrInst: return unsafeDowncast(i, to: ExplicitCopyAddrInst.self)
  case .explicitCopyValueInst: return unsafeDowncast(i, to: ExplicitCopyValueInst.self)
  case .fixLifetimeInst: return unsafeDowncast(i, to: FixLifetimeInst.self)
  case .globalValueInst: return unsafeDowncast(i, to: GlobalValueInst.self)
  case .structInst: return unsafeDowncast(i, to: StructInst.self)
  case .tupleInst: return unsafeDowncast(i, to: TupleInst.self)
  case .storeBorrowInst: return unsafeDowncast(i, to: StoreBorrowInst.self)
  case .strongRetainInst: return unsafeDowncast(i, to: StrongRetainInst.self)
  case .strongReleaseInst: return unsafeDowncast(i, to: StrongReleaseInst.self)
  case .retainValueInst: return unsafeDowncast(i, to: RetainValueInst.self)
  case .releaseValueInst: return unsafeDowncast(i, to: ReleaseValueInst.self)
  case .loadInst: return unsafeDowncast(i, to: LoadInst.self)
  case .loadBorrowInst: return unsafeDowncast(i, to: LoadBorrowInst.self)
  case .copyValueInst: return unsafeDowncast(i, to: CopyValueInst.self)
  case .copyBlockInst: return unsafeDowncast(i, to: CopyBlockInst.self)
  case .destroyValueInst: return unsafeDowncast(i, to: DestroyValueInst.self)
  case .endLifetimeInst: return unsafeDowncast(i, to: EndLifetimeInst.self)
  case .destructureStructInst: return unsafeDowncast(i, to: DestructureStructInst.self)
  case .destructureTupleInst: return unsafeDowncast(i, to: DestructureTupleInst.self)
  case .structExtractInst: return unsafeDowncast(i, to: StructExtractInst.self)
  case .tupleExtractInst: return unsafeDowncast(i, to: TupleExtractInst.self)
  case .typeValueInst: return unsafeDowncast(i, to: TypeValueInst.self)
  case .classifyBridgeObjectInst: return unsafeDowncast(i, to: ClassifyBridgeObjectInst.self)
  case .markDependenceInst: return unsafeDowncast(i, to: MarkDependenceInst.self)
  case .markDependenceAddrInst: return unsafeDowncast(i, to: MarkDependenceAddrInst.self)
  case .moveValueInst: return unsafeDowncast(i, to: MoveValueInst.self)
  case .openExistentialRefInst: return unsafeDowncast(i, to: OpenExistentialRefInst.self)
  case .pointerToAddressInst: return unsafeDowncast(i, to: PointerToAddressInst.self)
  case .rawPointerToRefInst: return unsafeDowncast(i, to: RawPointerToRefInst.self)
  case .uncheckedEnumDataInst: return unsafeDowncast(i, to: UncheckedEnumDataInst.self)
  case .witnessMethodInst: return unsafeDowncast(i, to: WitnessMethodInst.self)
  case .uncheckedAddrCastInst: return unsafeDowncast(i, to: UncheckedAddrCastInst.self)
  case .unconditionalCheckedCastInst: return unsafeDowncast(i, to: UnconditionalCheckedCastInst.self)
  case .allocStackInst: return unsafeDowncast(i, to: AllocStackInst.self)
  case .applyInst: return unsafeDowncast(i, to: ApplyInst.self)
  case .partialApplyInst: return unsafeDowncast(i, to: PartialApplyInst.self)
  case .tryApplyInst: return unsafeDowncast(i, to: TryApplyInst.self)
  case .endCOWMutationAddrInst: return unsafeDowncast(i, to: EndCOWMutationAddrInst.self)
  case .initBorrowAddrInst: return unsafeDowncast(i, to: InitBorrowAddrInst.self)
  case .checkedCastBranchInst: return unsafeDowncast(i, to: CheckedCastBranchInst.self)
  case .indexAddrInst: return unsafeDowncast(i, to: IndexAddrInst.self)
  case .indexRawPointerInst: return unsafeDowncast(i, to: IndexRawPointerInst.self)
  case .keyPathInst: return unsafeDowncast(i, to: KeyPathInst.self)
  case .switchEnumInst: return unsafeDowncast(i, to: SwitchEnumInst.self)
  case .switchEnumAddrInst: return unsafeDowncast(i, to: SwitchEnumAddrInst.self)
  case .dereferenceBorrowInst: return unsafeDowncast(i, to: DereferenceBorrowInst.self)
  case .dereferenceAddrBorrowInst: return unsafeDowncast(i, to: DereferenceAddrBorrowInst.self)
  case .differentiableFunctionInst: return unsafeDowncast(i, to: DifferentiableFunctionInst.self)
  case .uncheckedOwnershipConversionInst: return unsafeDowncast(i, to: UncheckedOwnershipConversionInst.self)
  default: return nil
  }
}

/// Upstream's in-IR tests that need a pass context (Utilities/OptimizerTest.swift),
/// without the four about autodiff's branch tracing enums.
func soptFunctionTests() -> [FunctionTest] {
  [
    addressOwnershipLiveRangeTest,
    argumentConventionsTest,
    breakInfiniteLoopsTest,
    domtreeTest,
    dominanceTest,
    postDominanceTest,
    extendBorrowScopeTest,
    interiorLivenessTest,
    lifetimeComletionTest,
    lifetimeDependenceRootTest,
    lifetimeDependenceScopeTest,
    lifetimeDependenceUseTest,
    lifetimeResolutionResolveTest,
    lifetimeResolutionDiagnoseTest,
    linearLivenessTest,
    localVariableReachableUsesTest,
    localVariableReachingAssignmentsTest,
    rangeOverlapsPathTest,
    variableIntroducerTest,
    destroyBarrierTest,
    deadEndBlockTest,
    escapeInfoTest,
    addressEscapeInfoTest,
    aliasingTest,
    memoryEffectsTest,
    scopedHashTableTest,
    scopedHashTableInsertLookupTest,
    scopedHashTablePopTest,
    isOptimizableLazyPropertyGetterTest,
  ]
}

/// Passes that find nothing right after they changed something, so that they need not run
/// again before another pass changes the function.
let soptIdempotentPasses: Set<String> = [
  "arc-sequence-opts", "cond-fail-optimization", "dce", "dead-access-scope-elimination",
  "dead-debug-variable-elimination", "dead-object-elimination", "dead-store-elimination", "early-sroa",
  "late-release-hoisting", "merge-borrow-scopes", "merge-cond_fails", "release-hoisting", "sroa", "stack-promotion",
]
