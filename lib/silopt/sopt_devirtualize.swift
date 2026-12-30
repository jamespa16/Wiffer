// Turns calls of methods into calls of functions (lib/SILOptimizer/Utils/Devirtualize.cpp),
// if it is known which one is called and the types fit without more than a cast of
// references.

/// "devirtualizer" (lib/SILOptimizer/Transforms/Devirtualizer.cpp). Upstream then runs the
/// function passes on the new callees again; here they run on all functions anyway, callees first.
let soptDevirtualizer = FunctionPass(name: "devirtualizer") { (f: Function, c: FunctionPassContext) in
  var calls: [FullApplySite] = []
  for i in f.instructions { if let a = i.nsilAsFullApplySite, !(a.callee is FunctionRefInst) { calls.append(a) } }
  for a in calls {
    let method = a.callee as? SingleValueInstruction
    guard let new = c.tryDevirtualize(apply: a, isMandatory: false) else { continue }
    if let m = method, m.uses.ignoreDebugUses.isEmpty { c.erase(instruction: m) }
    if let callee = new.referencedFunction, !callee.isDefinition { _ = c.loadFunction(function: callee, loadCalleesRecursively: true) }
  }
}

/// Not with `Self` of a class, which may be a subclass.
func soptIsExact(_ m: MetatypeInst) -> Bool { !m.type.bridged.ast.hasDynamicSelf() }

/// What Devirtualize.cpp calls getExactDynamicType: an object made here.
private func soptExactClass(_ v: Value) -> Type? {
  var v = v
  while true {
    switch v {
    case let u as UpcastInst: v = u.fromInstance
    case let u as UncheckedRefCastInst: v = u.fromInstance
    case let b as BeginBorrowInst: v = b.borrowedValue
    case let c as CopyValueInst: v = c.fromValue
    case let m as MoveValueInst: v = m.fromValue
    case let e as EndInitLetRefInst: v = e.operand.value
    case let a as AllocRefInst: return a.isObjC ? nil : a.type
    case let m as MetatypeInst: return soptIsExact(m) ? m.type : nil
    default: return nil
    }
  }
}

private func soptStripUpcasts(_ v: Value) -> Value {
  var v = v
  while let u = v as? UpcastInst { v = u.fromInstance }
  return v
}

/// The class of an instance or of a metatype.
private func soptClassType(_ t: Type) -> BridgedASTType {
  var x = t.bridged.ast
  if x.node.kind == .metatype { x = x.node.children[0] }
  if x.node.kind == .dynamicSelf { x = x.node.children[0] }
  return x
}

extension BridgedPassContext {
  public func tryDevirtualizeApply(_ apply: BridgedInstruction, _ isMandatory: Bool) -> DevirtResult {
    let none = DevirtResult(newApply: OptionalBridgedInstruction(nil), cfgChanged: false)
    guard let site = apply.getAs(Instruction.self).nsilAsFullApplySite else { return none }
    switch site.callee {
    case let w as WitnessMethodInst: return devirtualizeWitness(site, w, isMandatory) ?? none
    case let m as ClassMethodInst: return devirtualizeClass(site, m) ?? none
    default: return none
    }
  }

  private func devirtualizeClass(_ site: FullApplySite, _ m: ClassMethodInst) -> DevirtResult? {
    let caller = site.parentFunction
    var type = soptClassType(soptStripUpcasts(m.operand.value).type)
    guard var c = type.getClassOrBoundClass() else { return nil }
    let member = m.member.bridged
    var isFinal = c.nsilFlags.contains(.isFinal) || member.decl.nsilFlags.contains(.isFinal)
    if !isFinal, context.calleesAreStaticallyKnowable(member) {
      // Nothing below the class overrides it.
      let l = manager.callees.callees(of: m.bridgedValue)
      isFinal = !l.isIncomplete() && l.getCount() == 1
    }
    if isFinal {
      if caller.isAnySerialized { return nil }
    } else if let exact = soptExactClass(m.operand.value), let d = soptClassType(exact).getClassOrBoundClass() {
      type = soptClassType(exact)
      c = d
    } else { return nil }

    // A class without an entry of its own inherits it.
    let specialized = module.vTables.first { $0.specializedType?.ast.type == type.type }
    if specialized != nil && site.substitutionMap.hasAnySubstitutableParams { return nil }
    var implementation: BridgedFunction? = nil
    var x: SwiftObject? = SwiftObject(c), steps = 0
    var table = specialized ?? module.vTable(of: SwiftObject(c))
    while implementation == nil, let d = x, steps < 1000 {
      let found = table?.entries.filter { $0.method.isEqualTo(member) } ?? []
      // Overloads that text doesn't tell apart: see `soptWitness`.
      let exact = found.first { $0.method.isExactly(member) }
      if exact == nil && found.contains(where: { $0.implementation.obj != found[0].implementation.obj }) { return nil }
      implementation = (exact ?? found.first)?.implementation
      x = BridgedDeclObj(d).Class_getSuperclassDecl().obj
      table = x.flatMap { module.vTable(of: $0) }
      steps += 1
    }
    guard let implementation else { return nil }
    let f = implementation.function
    if module.stage != .Raw && !f.shouldOptimize { return nil }
    if caller.isAnySerialized && !f.hasValidLinkageForFragileRef(caller.serializedKind) { return nil }

    // The method's generic parameters: those of its class.
    var subs = BridgedSubstitutionMap()
    if f.isGeneric {
      let own = f.bridged.node.signature.getGenericParams().getCount()
      if own == site.substitutionMap.bridged.replacements.count, specialized == nil {
        subs = module.ast.substitutionMap(f.bridged.node.signature, site.substitutionMap.bridged.replacements,
                                          site.substitutionMap.bridged.conformances)
      } else { return nil }
    }
    return replace(site, with: f, subs)
  }

  private func devirtualizeWitness(_ site: FullApplySite, _ w: WitnessMethodInst, _ isMandatory: Bool) -> DevirtResult? {
    let conformance = w.conformance.bridged
    guard conformance.isValid(), conformance.isConcrete() else { return nil }
    var found = soptWitness(module, conformance, w.member.bridged)
    if let f = found, !f.function.isDefinition, let g = context.loadFunction(f.function.name.string, loadCalleesRecursively: true) {
      found = g.bridged
    }
    guard let found else { return nil }
    let f = found.function, caller = site.parentFunction
    if !isMandatory && caller.isAnySerialized && !f.hasValidLinkageForFragileRef(caller.serializedKind) { return nil }
    if !isMandatory && isThunkOfGenericExternal(f) { return nil }

    // getWitnessMethodSubstitutions: first the parameters of the conforming type, then
    // those of the requirement after Self.
    var subs = BridgedSubstitutionMap()
    let original = site.substitutionMap.bridged
    if f.isGeneric {
      let signature = f.bridged.node.signature, parameters = signature.getGenericParams().types
      let mine = original.replacements
      // Those of the type that states the conformance: a class can inherit it from a generic
      // superclass, and then the arguments are the superclass's.
      var base = BridgedSubstitutionMap(), c = conformance, steps = 0
      while steps < 1000 {
        if c.isInheritedConformance() { c = c.getInheritedConformance() }
        else if c.isSpecializedConformance() { base = c.getSpecializedSubstitutions().subst(base); c = c.getGenericConformance() }
        else { break }
        steps += 1
      }
      let selfOnly = Array(mine.dropFirst())
      // A witness for a class has the class as an extra first parameter; a default witness
      // is generic over Self. The type's own first parameter can have a superclass, too.
      let first = parameters.count == base.replacements.count + selfOnly.count + 1 && signature.superclass(of: parameters[0]).type != nil
      let all: [BridgedASTType]
      if first { all = mine.prefix(1) + base.replacements + selfOnly }
      else if base.replacements.isEmpty && mine.count == parameters.count { all = mine }
      else { all = base.replacements + selfOnly }
      if all.count != parameters.count { return nil }
      subs = module.ast.substitutionMap(signature, all)
    }
    return replace(site, with: f, subs)
  }

  /// Calling a thunk through the table is better than calling a generic function that
  /// can't be specialised here.
  private func isThunkOfGenericExternal(_ thunk: Function) -> Bool {
    if thunk.thunkKind == .noThunk || thunk.isGeneric { return false }
    for i in thunk.instructions {
      if let a = i.nsilAsFullApplySite, a.hasSubstitutions, let f = a.referencedFunction, !f.isDefinition { return true }
    }
    return false
  }

  /// A call with the same arguments. Nil, without a change, if a type would need more
  /// than a cast.
  private func replace(_ site: FullApplySite, with f: Function, _ subs: BridgedSubstitutionMap) -> DevirtResult? {
    let c = FunctionPassContext(_bridged: context.bridged), caller = site.parentFunction
    let callee = f.bridged.getLoweredFunctionTypeInContext().getRawType().nsilSubstGenericArgs(subs)
    guard let info = callee.node.function, let old = site.bridged.ApplySite_getSubstitutedCalleeType().node.function else { return nil }
    if site is TryApplyInst && info.errorResult == nil { return nil }
    let lowered = module.hasLoweredAddresses
    let types = nsilArgumentTypes(callee, lowered)
    let arguments = Array(site.arguments)
    if types.count != arguments.count || info.yields.count != old.yields.count { return nil }
    /// A class's metatype as that of one of its superclasses, whose witness it inherits.
    func isMetatypeUpcast(_ from: BridgedType, _ to: BridgedType) -> Bool {
      let from = from.type, to = to.type
      guard from.isObject, to.isObject, from.isMetatype, to.isMetatype, from.representationOfMetatype == to.representationOfMetatype else { return false }
      return to.loweredInstanceTypeOfMetatype(in: caller).isExactSuperclass(of: from.loweredInstanceTypeOfMetatype(in: caller))
    }
    func canCast(_ from: BridgedType, _ to: BridgedType) -> Bool {
      if from == to || isMetatypeUpcast(from, to) { return true }
      if from.isAddress() != to.isAddress() { return false }
      return from.isAddress() || from.ast.getClassOrBoundClass() != nil && to.ast.getClassOrBoundClass() != nil
    }
    for (a, t) in zip(arguments, types) where !canCast(a.type.bridged, t) { return nil }
    let result = nsilResultType(callee, lowered), oldResult = nsilResultType(site.bridged.ApplySite_getSubstitutedCalleeType().getRawType(), lowered)
    if !canCast(result, oldResult) { return nil }
    if let b = site as? BeginApplyInst {
      for (y, v) in zip(info.nsilUnsubstituted().yields, b.yieldedValues) where y.type.getRawType().type != v.type.bridged.ast.type { return nil }
    }

    let builder = Builder(before: site, c)
    func cast(_ v: Value, _ t: BridgedType, _ b: Builder) -> Value {
      if v.type.bridged == t { return v }
      if v.type.isAddress { return b.createUncheckedAddrCast(from: v, to: t.type) }
      if isMetatypeUpcast(v.type.bridged, t) { return b.createUpcast(from: v, to: t.type) }
      if let from = v.type.bridged.ast.getClassOrBoundClass(), let to = t.ast.getClassOrBoundClass() {
        var x: SwiftObject? = SwiftObject(from), steps = 0
        while let d = x, steps < 1000 {
          if d == SwiftObject(to) { return b.createUpcast(from: v, to: t.type) }
          x = BridgedDeclObj(d).Class_getSuperclassDecl().obj
          steps += 1
        }
      }
      return b.createUncheckedRefCast(from: v, to: t.type)
    }
    let reference = builder.createFunctionRef(f)
    let first = arguments.count - info.parameters.count
    var new: [Value] = [], borrows: [Value] = []
    for (i, (a, t)) in zip(arguments, types).enumerated() {
      var v = a
      if caller.hasOwnership, i >= first, v.type.isObject, v.ownership == .owned,
         info.parameters[i - first].convention.nsilIsGuaranteed {
        v = builder.createBeginBorrow(of: v)
        borrows.append(v)
      }
      new.append(cast(v, t, builder))
    }
    func endBorrows(_ i: Instruction) {
      let b = Builder(before: i, location: site.location, c)
      for v in borrows { b.createEndBorrow(of: v) }
    }

    let made: Instruction
    var changedBlocks = false
    switch site {
    case let a as ApplyInst:
      let n = builder.createApply(function: reference, SubstitutionMap(bridged: subs), arguments: new,
                                  isNonThrowing: a.isNonThrowing, isNonAsync: a.isNonAsync)
      endBorrows(a)
      a.uses.replaceAll(with: cast(n, oldResult, builder), c)
      made = n
    case let t as TryApplyInst:
      var target = t.normalBlock
      if result != oldResult {
        let b = c.createBlock(after: t.parentBlock)
        let v = b.addArgument(type: result.type, ownership: caller.hasOwnership && !result.isAddress() ? .owned : .none, c)
        let end = Builder(atEndOf: b, location: t.location, c)
        end.createBranch(to: target, arguments: [cast(v, oldResult, end)])
        target = b
        changedBlocks = true
      }
      let n = builder.createTryApply(function: reference, SubstitutionMap(bridged: subs), arguments: new,
                                     normalBlock: target, errorBlock: t.errorBlock, isNonAsync: t.isNonAsync)
      if !borrows.isEmpty {
        endBorrows(t.normalBlock.instructions.first!)
        endBorrows(t.errorBlock.instructions.first!)
      }
      made = n
    case let b as BeginApplyInst:
      let n = builder.createBeginApply(function: reference, SubstitutionMap(bridged: subs), arguments: new,
                                       isNonThrowing: b.isNonThrowing, isNonAsync: b.isNonAsync)
      for (o, v) in zip(b.results, n.results) { o.uses.replaceAll(with: v, c) }
      if !borrows.isEmpty { for u in Array(n.token.uses.map { $0.instruction }) where !(u is MarkDependenceInst) { endBorrows(u.next!) } }
      made = n
    default: return nil
    }
    return DevirtResult(newApply: OptionalBridgedInstruction(made.bridged.obj), cfgChanged: changedBlocks)
  }
}

extension Instruction { fileprivate var bridgedValue: BridgedValue { BridgedValue(obj: bridged.obj) } }

extension BridgedArgumentConvention {
  var nsilIsGuaranteed: Bool {
    self == .Direct_Guaranteed || self == .Indirect_In_Guaranteed || self == .Pack_Guaranteed
  }
}
