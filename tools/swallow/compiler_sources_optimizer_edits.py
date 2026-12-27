"""The edits of patch_compiler_sources.py for Sources/Optimizer (lib/silopt). The same
format as compiler_sources_edits.py; PATCHES.md has the reasons, by tag."""
from compiler_sources_edits import Cut

OPTIMIZER_RENAMES = [
    ('Optimizer/Utilities/Test.swift', 'Optimizer/Utilities/OptimizerTest.swift'),
]

# Not compiled by lib/silopt, so not patched either (lib/silopt/README.md says why).
OPTIMIZER_SKIPPED = [
    'Optimizer/PassManager/PassRegistration.swift',
    'Optimizer/FunctionPasses/AutoDiffBranchTracingEnumUtilities.swift',
]

OPTIMIZER_EDITS = {
    'Optimizer/Utilities/FunctionSignatureTransforms.swift': [
        ('array-conversion', 'let applyArgs = Array(thunk.arguments.filter { !$0.type.isRemovableMetatype(in: thunk) })', 'let applyArgs = Array(thunk.arguments.filter { !$0.type.isRemovableMetatype(in: thunk) }.map { $0 as Value })', 1),
    ],
    'Optimizer/FunctionPasses/DestroyHoisting.swift': [
        ('protocol-cast', 'case let termInst as TermInst & ForwardingInstruction:', 'case let termInst as TermInst where termInst.nsilAsForwardingInstruction != nil:', 1),
        ('protocol-cast', 'termInst.forwardedResults', 'termInst.nsilAsForwardingInstruction!.forwardedResults', 1),
    ],
    'Optimizer/PassManager/ContextCommon.swift': [
        ('generic-on-existential', 'context.bridgedPassContext.hoistArraySemanticsCall', 'BridgedPassContext(context._bridged).hoistArraySemanticsCall', 1),
        ('on-demand', '    if function.isDefinition {\n      return true\n    }\n    _bridged.loadFunction', '    if function.isDefinition && !function.isSetAside {\n      return true\n    }\n    _bridged.loadFunction', 1),
    ],
    'Optimizer/PassManager/ModulePassContext.swift': [
        ('on-demand', '    if function.isDefinition {\n      return true\n    }\n    _bridged.loadFunction', '    if function.isDefinition && !function.isSetAside {\n      return true\n    }\n    _bridged.loadFunction', 1),
    ],
    'Optimizer/InstructionSimplification/SimplifyBuiltin.swift': [
        ('on-demand', '    if callee.instructions.contains(where: hasSideEffectForBuiltinOnce) {', '    guard let body = context.readableBody(of: callee), !body.instructions.contains(where: hasSideEffectForBuiltinOnce) else {', 1),
    ],
    'Optimizer/Utilities/Devirtualization.swift': [
        ('generic-on-existential', '_ = context.loadFunction(function: deinitFunc, loadCalleesRecursively: false)', 'context._bridged.loadFunction(deinitFunc.bridged, false)', 1),
        ('array-conversion', 'var caseBlocks: [(caseIndex: Int, targetBlock: BasicBlock)]', 'var caseBlocks: [(Int, BasicBlock)]', 1),
        ('generic-on-existential', 'deinitFunc.isGeneric && context.options.enableEmbeddedSwift', 'deinitFunc.isGeneric && Options(_bridged: BridgedPassContext(context._bridged)).enableEmbeddedSwift', 1),
        ('generic-on-existential', 'context.getContextSubstitutionMap(for: type)', 'SubstitutionMap(bridged: context._bridged.getContextSubstitutionMap(type.bridged))', 1),
        ('generic-on-existential', 'context.getContextSubstitutionMap(for: destroyedAddress.type)', 'SubstitutionMap(bridged: context._bridged.getContextSubstitutionMap(destroyedAddress.type.bridged))', 1),
    ],
    'Optimizer/FunctionPasses/LifetimeResolution.swift': [
        ('short-description', '\\($0.range.description)', '[\\($0.range.lowerBound), \\($0.range.upperBound))', 1),
    ],
    'Optimizer/FunctionPasses/ComputeSideEffects.swift': [
        ('generic-on-existential', 'alloc.isEscaping(context)', 'alloc.at(SmallProjectionPath()).isEscaping(context)', 1),
    ],
    'Optimizer/Utilities/EscapeUtils.swift': [
        ('generic-on-existential', 'self.calleeAnalysis = context.calleeAnalysis', 'self.calleeAnalysis = CalleeAnalysis(bridged: BridgedPassContext(context._bridged).getCalleeAnalysis())', 1),
        ('print', '        print(lhs)\n        print(rhs)\n', '        print("\\(lhs)")\n        print("\\(rhs)")\n', 1),
    ],
    'Optimizer/Utilities/OptUtils.swift': [
        ('call-log', '    for inst in instructions.reversed() {\n      for result in inst.results {\n        result.uses.replaceAll(with: Undef.get(type: result.type, context), context)\n      }\n      context.erase(instruction: inst)\n    }\n',
         '    for inst in instructions.reversed() {\n      context._bridged.erasesUnreachable(true)\n      for result in inst.results {\n        result.uses.replaceAll(with: Undef.get(type: result.type, context), context)\n      }\n      context.erase(instruction: inst)\n      context._bridged.erasesUnreachable(false)\n    }\n', 1),
        ('array-conversion', 'builder.createStruct(type: self.type, elements: elements)', 'builder.createStruct(type: self.type, elements: elements.map { $0 as Value })', 1),
        ('array-conversion', 'builder.createTuple(type: self.type, elements: elements)', 'builder.createTuple(type: self.type, elements: elements.map { $0 as Value })', 1),
        ('generic-on-existential', 'context.canMakeStaticObjectReadOnly(objectType: gvi.type)', 'BridgedPassContext(context._bridged).canMakeStaticObjectReadOnly(gvi.type.bridged)', 1),
        ('generic-on-existential', 'context.bridgedPassContext.shouldExpand', 'BridgedPassContext(context._bridged).shouldExpand', 1),
        ('fast', '    if results.contains(where: { !$0.uses.isEmpty }) {\n      return false\n', '    if nsilInst(SwiftObject(self)).isUsed(ignoringDebugUses: false) {\n      return false\n', 1),
        ('fast', '    if results.contains(where: { !$0.uses.ignoreDebugUses.isEmpty }) {\n      return false\n', '    if nsilInst(SwiftObject(self)).isUsed(ignoringDebugUses: true) {\n      return false\n', 1),
        ('self-alias', 'typealias Type = `Type`', '// (an alias of upstream\'s SIL.Type is not needed in one module)', 1),
    ],
    'Optimizer/FunctionPasses/ClosureSpecialization.swift': [
        ('array-conversion', 'var argumentsToSpecialize = [(Operand, Closure)]()', 'var argumentsToSpecialize = [(closureArgument: Operand, rootClosure: Closure)]()', 1),
        ('array-conversion', 'closureArguments.map { (argOp, closure) in\n      let argIdx', 'closureArguments.map { (argOp, closure) -> (argumentIndex: Int, argumentValue: FunctionPassContext.ClosureArgumentMangling) in\n      let argIdx', 1),
        ('self-alias', 'private typealias Cloner = Cloner<FunctionPassContext>',
         'private typealias PassCloner = Cloner<FunctionPassContext>', 1),
        ('self-alias', 'inout Cloner)', 'inout PassCloner)', 4),
        ('autodiff', Cut('private extension BasicBlock {\n  func getBranchTracingEnumArg', None), '', 1),
    ],
    'Optimizer/Utilities/GenericSpecialization.swift': [
        ('direct-overrides', '      if !origVTable.entries.contains(where: { $0.implementation.isGeneric }) {\n        // The vtable (of the non-generic class) doesn\'t contain any generic functions (from a generic base class).\n        return\n      }\n      let newEntries = specializeEntries(of: origVTable, notifyNewFunction)\n',
         '      let newEntries = specializeEntries(of: origVTable, classType, notifyNewFunction)\n      if newEntries.count == origVTable.entries.count,\n         !zip(newEntries, origVTable.entries).contains(where: { $0.implementation != $1.implementation }) {\n        // Neither generic functions (from a generic base class) nor thunks that override some.\n        return\n      }\n', 1),
        ('direct-overrides', 'let newEntries = specializeEntries(of: origVTable, notifyNewFunction)', 'let newEntries = specializeEntries(of: origVTable, classType, notifyNewFunction)', 1),
        ('direct-overrides', '  private func specializeEntries(of vTable: VTable, _ notifyNewFunction: (Function) -> ()) -> [VTable.Entry] {\n    return vTable.entries.compactMap { entry in\n      if !entry.implementation.isGeneric {\n        return entry\n      }\n',
         '''  /// The class in the hierarchy of `classType` that `method` is declared in.
  private func declaringType(of method: DeclRef, from classType: Type) -> Type? {
    var parent = method.decl.bridged.getParent().decl
    while let p = parent, !(p is ClassDecl) {
      parent = p.bridged.getParent().decl
    }
    var type: Type? = classType
    while let t = type, t.nominal !== parent {
      type = t.superClassType
    }
    return type
  }

  /// `entry`, which is not generic. If it overrides a method of a generic class, it is a thunk
  /// with the conventions of the generic method, but the calls have the type of the specialized
  /// one (`convertIndirectToDirect` below).
  private func convertOverride(_ entry: VTable.Entry, _ classType: Type,
                               _ notifyNewFunction: (Function) -> ()) -> VTable.Entry {
    guard let declaringType = declaringType(of: entry.methodDecl, from: classType),
          declaringType.isGenericAtAnyLevel else {
      return entry
    }
    guard let converted = context.specialize(function: entry.implementation, for: SubstitutionMap(),
                                             convertIndirectToDirect: true, isMandatory: true) else {
      context.diagnosticEngine.diagnose(.cannot_specialize_class, classType, at: errorLocation)
      return entry
    }
    if converted == entry.implementation {
      return entry
    }
    notifyNewFunction(converted)
    context.deserializeAllCallees(of: converted, mode: .allFunctions)
    converted.set(linkage: .public, context)
    converted.set(isSerialized: false, context)
    return VTable.Entry(kind: entry.kind, isNonOverridden: entry.isNonOverridden,
                        methodDecl: entry.methodDecl, implementation: converted)
  }

  private func specializeEntries(of vTable: VTable, _ classType: Type,
                                 _ notifyNewFunction: (Function) -> ()) -> [VTable.Entry] {
    return vTable.entries.compactMap { entry in
      if !entry.implementation.isGeneric {
        return convertOverride(entry, classType, notifyNewFunction)
      }
''', 1),
        ('hidden-function', 'func specializeVTable(forClassType classType: Type,\n',
         'func optSpecializeVTable(forClassType classType: Type,\n', 1),
        ('inherited-type', 'let substType = witness.subst(with: conformance.specializedSubstitutions)',
         'let substType = witness.subst(with: substitutions)', 1),
    ],
    'Optimizer/ModulePasses/MandatoryPerformanceOptimizations.swift': [
        ('hidden-function', ' specializeVTable(forClassType:', ' optSpecializeVTable(forClassType:', 2),
        ('on-demand', '  while let f = worklist.pop() {\n    moduleContext.transform(function: f) { context in\n',
         '''  while true {
    guard let f = worklist.pop() else {
      let needed = moduleContext.neededFunctions()
      if needed.isEmpty { break }
      for f in needed { worklist.pushIfNotVisited(f) }
      continue
    }
    moduleContext.finishLibraryFunction(f)
    moduleContext.transform(function: f) { context in
''', 1),
        ('on-demand', '    worklist.addCallees(of: f, moduleContext)\n  }\n}\n\n/// Creates', '    worklist.addCallees(of: f, moduleContext)\n    moduleContext.endOfFunction(f)\n  }\n}\n\n/// Creates', 1),
        ('library-stage', '  guard let callee = apply.referencedFunction else {\n    return\n  }\n\n',
         '''  guard let callee = apply.referencedFunction else {
    return
  }
  context.finishLibraryFunction(callee)

''', 1),
        ('library-stage', '  }\n}\n\nprivate func removeMetatypeArgumentsInCallees(', '''  }
}

/// For the library's own build (sopt_library.swift): `f` alone.
func optMandatoryOptimize(libraryFunction f: Function, _ worklist: inout FunctionWorklist, _ handledDeinitTypes: inout Set<Type>,
                          _ specializationHistory: inout SpecializationHistory, _ moduleContext: ModulePassContext) {
  moduleContext.transform(function: f) { context in
    optimize(function: f, context, moduleContext, &worklist, &handledDeinitTypes, &specializationHistory)
  }
  removeMetatypeArgumentsInCallees(of: f, moduleContext)
}

private func removeMetatypeArgumentsInCallees(''', 1),
    ],
    'Optimizer/DataStructures/FunctionUses.swift': [
        ('reflection', '    \n    var customMirror: Mirror { Mirror(self, children: []) }\n', '', 1),
    ],
    'Optimizer/FunctionPasses/DeadObjectElimination.swift': [
        ('private-casts', '.load(md as! LoadLikeInstruction)',
         '.load(md is MarkDependenceInst ? md as! MarkDependenceInst : md as! MarkDependenceAddrInst)', 1),
        ('on-demand', '      return nil\n    }\n\n    return destructorFn\n', '      return nil\n    }\n\n    return context.readableBody(of: destructorFn)\n', 1),
    ],
    'Optimizer/FunctionPasses/CommonSubexpressionElimination.swift': [
        ('fast', '  calleeAnalysis: CalleeAnalysis? = nil\n) -> Int? {\n  // In OSSA',
         '  calleeAnalysis: CalleeAnalysis? = nil\n) -> Int? {\n  switch inst.quickHash {\n  case .ineligible: return nil\n  case .hash(let h): return h\n  case .unknown: break\n  }\n  // In OSSA', 1),
    ],
    'Optimizer/FunctionPasses/RedundantLoadElimination.swift': [
        ('debug-share', 'var complexityBudget = 50_000', 'var complexityBudget = function.lacksDebugInfo ? 27_000 : 50_000', 1),
        ('fast', '(instruction: Instruction) -> ScanResult {\n    switch',
         '(instruction: Instruction) -> ScanResult {\n    if instruction.bridged.kind.hasNoEffectOnMemory { return .transparent }\n    switch', 1),
        ('private-casts', 'let load = inst as! LoadingInstruction',
         'let load: LoadingInstruction = inst is LoadInst ? inst as! LoadInst : inst as! CopyAddrInst', 1),
    ],
    'Optimizer/InstructionSimplification/SimplifyGlobalValue.swift': [
        ('user-twice', '      for inst in users {\n', '      for inst in users where !inst.isDeleted {\n', 1),
    ],
    'Optimizer/InstructionSimplification/SimplifyDestructure.swift': [
        ('private-casts', 'extension TupleInst: ConstructureInstruction {}\nextension StructInst: ConstructureInstruction {}\n',
         '''extension TupleInst: ConstructureInstruction {}

/// `v as? ConstructureInstruction`
private func constructure(_ v: Value) -> ConstructureInstruction? {
  if let t = v as? TupleInst { return t }
  return v as? StructInst
}

extension StructInst: ConstructureInstruction {}
''', 1),
        ('private-casts', '    case let constructInst as ConstructureInstruction:\n',
         '    case _ where constructure(aggregate) != nil:\n      let constructInst = constructure(aggregate)!\n', 1),
        ('private-casts', 'let constructure = copy.fromValue.lookThroughCopy as? ConstructureInstruction,',
         'let constructure = constructure(copy.fromValue.lookThroughCopy),', 1),
    ],
    'Optimizer/Utilities/OwnershipLiveness.swift': [
        ('short-description', 'print("Overlap kind:", range.overlaps(pathBegin: pathInst, pathEnd: end, context))',
         'print("Overlap kind: \\(range.overlaps(pathBegin: pathInst, pathEnd: end, context).soptName)")', 1),
        ('short-description', 'print("Overlap kind:", range.overlaps(pathBegin: pathInst, pathEnd: end.instruction, context))',
         'print("Overlap kind: \\(range.overlaps(pathBegin: pathInst, pathEnd: end.instruction, context).soptName)")', 1),
    ],
    'Optimizer/Utilities/LocalVariableUtils.swift': [
        ('short-description', 'String(describing: _isFullyAssigned!)', '_isFullyAssigned!.soptName', 1),
        ('short-description', 'String(describing: hasEscaped!)', '(hasEscaped! ? "true" : "false")', 1),
    ],
    'Optimizer/ModulePasses/EmbeddedSwiftDiagnostics.swift': [
        ('typed-throws', ') throws {', ') throws(Violation) {', 5),
        ('typed-throws', 'do {\n      assert', 'do throws(Violation) {\n      assert', 1),
        ('typed-throws', '} catch let violation as Violation {\n      checker.diagnose(violation, popCallStack: true)\n    } catch {\n      fatalError("unknown error thrown")\n    }', '} catch {\n      checker.diagnose(error, popCallStack: true)\n    }', 1),
        ('diagnostic-arguments', '''      guard let printableArgument = argument as? CustomStringConvertible else {
        return nil
      }
      arguments += printableArgument.description + ";"
''', '''      argument._withBridgedDiagnosticArgument { arguments += $0.text + ";" }
''', 1),
    ],
    'Optimizer/Analysis/AliasAnalysis.swift': [
        ('fast', 'requires address value")\n    var result =',
         'requires address value")\n    if inst.bridged.kind.hasNoEffectOnMemory { return .noEffects }\n    var result =', 1),
        ('print', '    }\n  }\n  print()\n}', '    }\n  }\n  print("")\n}', 1),
    ],
    'Optimizer/Utilities/OptimizerTest.swift': [
        ('test-registry', Cut('public func registerOptimizerTests()', None), '', 1),
    ],
}
