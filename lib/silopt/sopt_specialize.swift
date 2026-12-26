// The generic specialiser: calls of generic functions become calls of copies made for the
// types (lib/SILOptimizer/Utils/Generics.cpp and IPO/GenericSpecializer.cpp). Not here, as
// they are off or not used for Embedded Swift upstream: partial specialisation (some types
// stay generic), and the prespecialised functions of libraries (@_specialize, @specialized).

extension BridgedPassContext {
  /// The callee's conventions stay as they are without `convertIndirectToDirect`. With it a
  /// function that isn't generic can have a copy, too: a thunk that is called like a generic one.
  public func specializeFunction(_ function: BridgedFunction, _ substitutions: BridgedSubstitutionMap,
                                 _ convertIndirectToDirect: Bool, _ isMandatory: Bool) -> OptionalBridgedFunction {
    let f = function.function
    manager.prepare(f)
    manager.optimizeLibrary(f)
    if !f.isGeneric {
      let info = SoptReabstraction(f.bridged.node.nsilType, BridgedSubstitutionMap(), f, site: nil, in: function,
                                   converts: convertIndirectToDirect, dropsUnused: false, self)
      if !convertIndirectToDirect || !info.hasConversions { return OptionalBridgedFunction(obj: function.obj) }
      guard f.isDefinition, let (new, _) = specialized(f, info, serialized: function.getSerializedKind(), site: nil, isMandatory: isMandatory)
      else { return OptionalBridgedFunction(obj: nil) }
      return OptionalBridgedFunction(obj: new.bridged.obj)
    }
    guard f.isDefinition,
          let info = SoptReabstraction(f, substitutions, site: nil, converts: convertIndirectToDirect, dropsUnused: false,
                                       isMandatory: isMandatory, self),
          let (new, _) = specialized(f, info, serialized: function.getSerializedKind(), site: nil, isMandatory: isMandatory)
    else { return OptionalBridgedFunction(obj: nil) }
    return OptionalBridgedFunction(obj: new.bridged.obj)
  }

  public func specializeAppliesInFunction(_ function: BridgedFunction, _ isMandatory: Bool) -> Bool {
    let f = function.function, c = FunctionPassContext(_bridged: context.bridged)
    var changed = false
    // Blocks and calls that are made on the way are not looked at: there is nothing to
    // specialise in them.
    for b in Array(f.blocks) {
      let sites = b.instructions.filter { i in
        guard let a = i.nsilAsApplySite, a.hasSubstitutions, let callee = a.referencedFunction else { return false }
        return callee.isDefinition
      }
      for i in sites where !i.isDeleted {
        guard let site = i.nsilAsApplySite, let callee = site.referencedFunction else { continue }
        if !isMandatory && !callee.shouldOptimize { continue }
        manager.prepare(callee)
        manager.optimizeLibrary(callee)
        guard let (dead, new) = specialize(site, callee, isMandatory: isMandatory, c) else { continue }
        for d in dead.reversed() { soptEraseWithOperands(d, c) }
        changed = true
        for n in new.reversed() {
          // Code generation needs the witness tables that the new types refer to.
          if isMandatory && module.ast.features.contains(.Embedded) { manager.loadCallees(of: n, all: false) }
          manager.addToWorklist(n, derivedFrom: callee)
        }
      }
    }
    return changed
  }

  // MARK: Functions

  /// The copy of `f` for the types, which may be there already.
  private func specialized(_ f: Function, _ info: SoptReabstraction, serialized: BridgedFunction.SerializedKind, site: ApplySite?,
                           isMandatory: Bool, isThunkFor target: Function? = nil) -> (Function, isNew: Bool)? {
    // The library's own copies have other names than a program's, which are made from other bodies.
    let name = info.name(isThunk: target != nil, serialized: serialized != .IsNotSerialized || manager.isMakingLibrary)
    let type = target == nil ? info.specialized : info.thunkType(), old = f.bridged.node
    var unique = name, n = 0
    while let g = module.function(named: unique) ?? manager.load(unique, recursively: true) {
      manager.prepare(g)
      let node = g.bridged.node
      // Two types can print the same.
      let isSame = node.specialization.map { $0.parent == old.nameIdentifier && $0.substitutions.map == info.substitutions.map } ?? true
      if node.nsilType.type == type.type && isSame { return (g, false) }
      n += 1
      unique = name + "_" + String(n)
    }
    if target == nil && !f.shouldOptimize && !isMandatory { return nil }

    let linkage = f.linkage == .private && !f.isAnySerialized ? BridgedLinkage.Private : .Shared
    let new = module.makeFunction(unique, type, linkage: target == nil ? linkage : .Shared, hasOwnership: (target ?? f).hasOwnership,
                                  before: target == nil ? f : nil)!
    soptCopyAttributes(old, to: new.bridged.node)
    let node = new.bridged.node
    node.nsilSerialized = serialized
    node.specialization = module.makeSpecialization(of: old, info.substitutions, caller: site?.parentFunction.bridged.node.specialization)
    if let target {
      node.flags.insert(.isTransparent)
      node.nsilThunkKind = .IsThunk
      node.nsilSemanticsAttrs = []
      node.nsilInlineStrategy = .InlineDefault
      node.nsilEffectAttribute = .Unspecified
      soptBuildThunk(new, calling: target, info, self)
    } else {
      if old.flags.contains(.hasOptimizeNone) { node.flags.insert(.hasOptimizeNone) }
      SoptGenericCloner.run(manager.bodyOfCallee(f), into: new, info, self)
      _ = soptEffectFunctions.copy(new.bridged, f.bridged)
    }
    return (new, true)
  }

  // MARK: Calls

  /// trySpecializeApplyOfGeneric: what is dead then, and the new functions.
  private func specialize(_ site: ApplySite, _ callee: Function, isMandatory: Bool, _ c: FunctionPassContext) -> ([Instruction], [Function])? {
    let caller = site.parentFunction, kind = caller.bridged.getSerializedKind()
    let canInline = callee.bridged.canBeInlinedIntoCaller(kind)
    if !canInline && !isMandatory { return nil }
    guard var info = SoptReabstraction(callee, site.substitutionMap.bridged, site: site, converts: true, dropsUnused: true,
                                       isMandatory: isMandatory, self) else { return nil }
    let closure = site as? PartialApplyInst
    // Whoever calls the closure can be adapted, or it needs the generic function's conventions.
    let adaptsUsers = closure != nil && info.hasConversions
    let needsThunk = adaptsUsers && !usersCanBeAdapted(closure!, info)
    guard let (new, isNew) = specialized(callee, info, serialized: kind, site: site, isMandatory: isMandatory) else { return nil }
    var functions = isNew ? [new] : []
    if needsThunk && !new.isDefinition { return nil }

    if !canInline {
      // The caller's body can be used in other modules, and the callee's can't.
      new.bridged.setLinkage(callee.bridged.getLinkage())
      new.bridged.node.nsilSerialized = .IsNotSerialized
    } else if caller.isAnySerialized && !new.bridged.canBeInlinedIntoCaller(kind) {
      new.bridged.node.nsilSerialized = kind
      manager.loadCallees(of: new, all: true)
    }

    let builder = Builder(before: site, c)
    if let closure, needsThunk {
      let (thunk, isNew) = specialized(callee, info, serialized: kind, site: site, isMandatory: isMandatory, isThunkFor: new)!
      if isNew { functions.append(thunk) }
      let first = closure.unappliedArgumentCount
      let arguments = closure.arguments.enumerated().filter { info.argument(first + $0.offset) != .dropped }.map { $0.element }
      let x = builder.soptPartialApply(builder.createFunctionRef(thunk), Array(arguments), like: closure)
      closure.uses.replaceAll(with: x, c)
      return ([closure], functions)
    }

    let made = soptReplace(site, callee: builder.createFunctionRef(new), info, c)
    var dead: [Instruction] = [site]
    if adaptsUsers, let made = made as? PartialApplyInst {
      info.removeCaptures(closure!.arguments.count)
      for u in Array(made.uses) {
        if let a = u.instruction.nsilAsFullApplySite, a.callee == made {
          soptReplace(a, callee: made, info, c)
          dead.append(a)
        } else if let p = u.instruction as? PartialApplyInst {
          // The thunk that undid the conventions of the generic function.
          var x: Value = made
          if caller.hasOwnership && p.convention(of: u)! == .directGuaranteed { x = builder.createCopyValue(operand: made) }
          p.uses.replaceAll(with: x, c)
          dead.append(p)
        }
      }
    }
    return (dead, functions)
  }

  private func usersCanBeAdapted(_ p: PartialApplyInst, _ info: SoptReabstraction) -> Bool {
    let captured = p.arguments.count - info.changes.filter { $0 == .dropped }.count
    let new = nsilPartialApplyType(info.specialized, captured, p.calleeConvention.bridged, isOnStack: p.isOnStack,
                                   erasedIsolation: !p.hasUnknownResultIsolation, p.executionSemantics)
    var work: [Value] = [p]
    while let v = work.popLast() {
      for u in v.uses {
        if let a = u.instruction.nsilAsFullApplySite, a.callee == p { continue }
        switch u.instruction {
        case let x as CopyValueInst: work.append(x)
        case is DestroyValueInst, is RefCountingInst: break
        case let i where i.isIncidentalUse: break
        case let x as PartialApplyInst where isOfReabstractionThunk(x) && x.type.bridged.ast.type == new.type: break
        default: return false
        }
      }
    }
    return true
  }

  /// Its first argument is the closure whose conventions it changes.
  private func isOfReabstractionThunk(_ p: PartialApplyInst) -> Bool {
    guard let f = p.referencedFunction, let v = p.arguments.first, p.arguments.count <= 2, f.thunkKind == .reabstractionThunk else { return false }
    return v.type.isFunction && (v.type.isThickFunction || v.type.isHeapObjectReferenceType)
  }
}

/// Erases the instruction and what was only made for it.
func soptEraseWithOperands(_ i: Instruction, _ c: FunctionPassContext) {
  var work = [i], isFirst = true
  while let x = work.popLast() {
    if x.isDeleted || !isFirst && !x.isTriviallyDead { continue }
    isFirst = false
    let definitions = x.operands.compactMap { $0.value.definingInstruction }
    c.erase(instruction: x)
    work += definitions
  }
}

/// Passes that upstream has in C++ and that are here in Swift.
func soptNativePasses() -> [SoptPass] {
  [SoptPass(soptOwnershipModelEliminator), SoptPass(soptGenericSpecializer),
   SoptPass(soptMandatoryInlining), SoptPass(soptInlineAlwaysInlining), SoptPass(soptMandatoryLinker),
   SoptPass(soptSILGenCleanup), SoptPass(soptRawSILLowering), SoptPass(soptLowerTupleAddrConstructor),
   SoptPass(soptDefiniteInitialization), SoptPass(soptNoReturnFolding), SoptPass(soptDiagnoseUnreachable),
   SoptPass(soptDiagnosticConstantPropagation), SoptPass(soptPerformanceConstantPropagation), SoptPass(soptMissingReturn),
   SoptPass(soptAccessEnforcementSelection), SoptPass(soptMandatoryARC), SoptPass(soptTypeEliminator),
   SoptPass(soptMoveOnlyChecker), SoptPass(soptMoveOnlyObjectChecker), SoptPass(soptMoveOnlyAddressChecker), SoptPass(soptMoveOnlyTakingApart),
   SoptPass(soptInvalidEscapingCaptures), SoptPass(soptStaticExclusivity), SoptPass(soptYieldOnceCheck),
   SoptPass(soptCapturePromotion),
   SoptPass(soptClosureLifetimeFixup)]
}

let soptGenericSpecializer = FunctionPass(name: "generic-specializer") { (f: Function, c: FunctionPassContext) in
  if !c.specializeApplies(in: f, isMandatory: false) { return }
  c.notifyBranchesChanged()
  _ = c.removeDeadBlocks(in: f)
  if c.needBreakInfiniteLoops { breakInfiniteLoops(in: f, c) }
  if c.needCompleteLifetimes { completeLifetimes(in: f, c) }
}
