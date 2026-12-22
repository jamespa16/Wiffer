// Whether a generic function can be specialised for some substitutions, and what becomes of
// its type: indirect parameters and results of loadable types are passed directly, and what
// the callee doesn't need is dropped (ReabstractionInfo in lib/SILOptimizer/Utils/Generics.cpp).

/// Too deep or too wide types stand for specialising without end.
private func soptIsTooComplex(_ first: BridgedASTType) -> Bool {
  var work = [(first, 1)], count = 0
  while let (t, depth) = work.popLast() {
    count += 1
    if depth >= 50 || count >= 2000 { return true }
    let n = t.node
    if n.kind == .archetype {
      if n.a == NsilArchetypeKind.opaque.rawValue, let i = n.children.first {
        var x = i, length = 0
        while x.node.kind == .dependentMember { x = x.node.children[0]; length += 1 }
        if length >= 10 { return true }
      }
      continue
    }
    for c in t.nsilParts { work.append((c, depth + 1)) }
  }
  return false
}

/// createsInfiniteSpecializationLoop: the function was specialised before on the way to this
/// call, for smaller types. Mandatory specialisation goes on for ten rounds, and never again
/// after it had to stop once for the function.
private func soptWouldNeverEnd(_ site: ApplySite, _ callee: Function, _ isMandatory: Bool) -> Bool {
  let node = callee.bridged.node
  var rounds = isMandatory ? (node.hasInfiniteSpecializations ? 0 : 10) : 1
  var history = site.bridged.node.specialization ?? site.parentFunction.bridged.node.specialization
  let subs = site.substitutionMap.bridged
  // Histories are made after what they refer to, so there are no cycles.
  while let h = history {
    if h.parent == node.nameIdentifier, SubstitutionMap_isGrowing(subs, h.substitutions) {
      if rounds == 0 {
        if isMandatory { node.hasInfiniteSpecializations = true }
        return true
      }
      rounds -= 1
    }
    history = h.caller
  }
  return false
}

extension NsilFunctionInfo {
  /// Without pattern substitutions: its types are what is passed.
  func nsilUnsubstituted() -> NsilFunctionInfo {
    let pattern = patternSubstitutions
    let c = pattern.isEmpty() ? copy() : mapTypes { $0.substLowered(pattern) }
    c.patternSignature = BridgedGenericSignature()
    c.patternSubstitutions = BridgedSubstitutionMap()
    return c
  }
}

struct SoptReabstraction {
  enum Change { case none, direct, dropped }

  let module: NsilModule
  /// Nil for a method that is called through a table.
  let callee: Function?
  let substitutions: BridgedSubstitutionMap
  /// The callee's type with the substitutions.
  let substituted: BridgedASTType
  private(set) var specialized: BridgedASTType
  /// For the formal indirect results, the indirect error and the parameters.
  private(set) var changes: [Change]
  /// The first of `changes` for the error and for the parameters.
  let errorIndex: Int, firstParameter: Int
  /// Something could be passed directly, whether it is or not.
  let hasConversions: Bool
  let converts: Bool

  var resultIsConverted: Bool { changes[..<errorIndex].contains(.direct) }
  var hasDropped: Bool { changes.contains(.dropped) }
  func parameter(_ i: Int) -> Change { changes[firstParameter + i] }

  /// The change for an argument of a function in SIL, where packs and other indirect results
  /// come first. Without lowered addresses there are only parameters.
  func argument(_ i: Int) -> Change { module.hasLoweredAddresses ? changes[i] : .none }

  /// For a closure's caller: without the captured parameters.
  mutating func removeCaptures(_ n: Int) { changes.removeLast(n) }

  /// For a call, or for a function alone. Nil if it can't be specialised.
  init?(_ callee: Function, _ subs: BridgedSubstitutionMap, site: ApplySite?, converts: Bool, dropsUnused: Bool,
        isMandatory: Bool, _ context: BridgedPassContext) {
    let m = context.module
    if !subs.hasAnySubstitutableParams() { return nil }
    if !m.ast.features.contains(.Embedded) {
      if callee.hasSemanticsAttribute("optimize.sil.specialize.generic.never") { return nil }
    }
    for r in subs.replacements {
      // Partial specialisation is off in upstream, too.
      if r.type == nil || r.hasArchetype() || r.hasTypeParameter() || r.hasDynamicSelf() || soptIsTooComplex(r) { return nil }
    }
    if let site, soptWouldNeverEnd(site, callee, isMandatory) { return nil }
    self.init(callee.bridged.node.nsilType.nsilSubstGenericArgs(subs), subs, callee, site: site, in: callee.bridged,
              converts: converts, dropsUnused: dropsUnused, context)
    if substituted.type == callee.bridged.node.nsilType.type { return nil }
  }

  /// `f`: where the types are looked at.
  init(_ type: BridgedASTType, _ subs: BridgedSubstitutionMap, _ callee: Function?, site: ApplySite?, in f: BridgedFunction,
       converts: Bool, dropsUnused: Bool, _ context: BridgedPassContext) {
    module = context.module
    self.callee = callee
    substitutions = subs
    substituted = type
    self.converts = converts
    let old = type.node.function!, t = old.nsilUnsubstituted()
    let results = t.results.indices.filter { t.results[$0].convention == .Indirect || t.results[$0].convention == .Pack }
    let hasError = t.errorResult?.convention == .Indirect
    errorIndex = results.count
    firstParameter = results.count + (hasError ? 1 : 0)
    var changes = [Change](repeating: .none, count: firstParameter + t.parameters.count), hasConversions = false

    func canReturn(_ r: BridgedResultInfo) -> Bool {
      let x = BridgedType(r.type.getRawType())
      return r.convention == .Indirect && x.isLoadable(f) && !x.type.isVoid && context.shouldExpand(x)
    }
    // Only one result becomes direct, and only if there is no direct one yet.
    if results.count == t.results.count, let i = results.firstIndex(where: { canReturn(t.results[$0]) }) {
      hasConversions = true
      if converts {
        changes[i] = .direct
        let r = t.results[results[i]], isTrivial = BridgedType(r.type.getRawType()).isTrivial(f)
        t.results[results[i]].convention = isTrivial ? .Unowned : .Owned
      }
    }
    if hasError, canReturn(t.errorResult!) {
      hasConversions = true
      if converts {
        changes[errorIndex] = .direct
        t.errorResult!.convention = .Owned
      }
    }
    var parameters: [BridgedParameterInfo] = [], dropsSelf = false
    for (i, p) in t.parameters.enumerated() {
      let x = BridgedType(p.type.getRawType())
      var p = p
      switch p.convention {
      case .Indirect_In, .Indirect_In_Guaranteed, .Indirect_In_CXX:
        if !x.isLoadable(f) { break }
        if let site, !soptCanConvert(i, old, site.parentFunction) { break }
        if dropsUnused, let site, let callee, !soptMayRead(i, site, callee) { changes[firstParameter + i] = .dropped; break }
        hasConversions = true
        if !converts { break }
        changes[firstParameter + i] = .direct
        p.convention = x.isTrivial(f) ? .Direct_Unowned : p.convention == .Indirect_In_Guaranteed ? .Direct_Guaranteed : .Direct_Owned
      case .Direct_Owned, .Direct_Unowned, .Direct_Guaranteed:
        if dropsUnused, x.ast.isMetatypeType(), let site, let callee, soptCanDropMetatype(i, site, callee) {
          changes[firstParameter + i] = .dropped
        }
      default: break
      }
      if changes[firstParameter + i] == .dropped {
        if t.hasSelf && i == t.parameters.count - 1 { dropsSelf = true }
      } else { parameters.append(p) }
    }
    t.parameters = parameters
    if dropsSelf {
      t.hasSelf = false
      t.representation = .Thin
      t.witnessConformance = BridgedConformance()
    }
    self.changes = changes
    self.hasConversions = hasConversions
    specialized = module.ast.silFunctionType(t)
  }

  /// The type of a function that is called like the generic one and calls the specialised one.
  func thunkType() -> BridgedASTType {
    if !hasDropped { return substituted }
    let t = substituted.node.function!.copy()
    t.parameters = t.parameters.indices.filter { parameter($0) != .dropped }.map { t.parameters[$0] }
    return module.ast.silFunctionType(t)
  }

  /// `notReabstracted`: with the same conventions as the generic function.
  func name(isThunk: Bool, serialized: Bool) -> String {
    let f = callee!, original = f.name.string
    let isMangled = original.utf8.starts(with: "$s".utf8) || original.utf8.starts(with: "$e".utf8)
    var r = isMangled ? original : (module.ast.features.contains(.Embedded) ? "$e" : "$s") + String(original.utf8.count) + original
    for t in substitutions.replacements { r += soptMangled(t) }
    r += "T"
    for (i, c) in changes.enumerated() where c == .dropped { r += "t" + (i == 0 ? "" : String(i - 1)) }
    r += isThunk || !converts && hasConversions ? "G" : "g"
    return r + (serialized ? "q5" : "5")
  }
}

private func soptCanConvert(_ i: Int, _ t: NsilFunctionInfo, _ caller: Function) -> Bool { !t.nsilIsAddressable(i, caller.bridged) }

let soptEffectFunctions = Function.nsilEffectFunctions()

/// An argument that isn't read may not be initialised.
private func soptMayRead(_ i: Int, _ site: ApplySite, _ callee: Function) -> Bool {
  guard site.nsilAsFullApplySite != nil, callee.bridged.node.nsilType.node.function!.lifetimes.isEmpty else { return true }
  let o = site.parameterOperands[site.parameterOperands.startIndex + i]
  return soptEffectFunctions.argumentMayRead(callee.bridged, o.bridged, o.value.bridged)
}

/// canDropMetatypeArg: what is passed is known, or it doesn't matter.
private func soptCanDropMetatype(_ i: Int, _ site: ApplySite, _ callee: Function) -> Bool {
  let info = callee.bridged.node.nsilType.node.function!
  if !callee.isDefinition || !info.lifetimes.isEmpty || !callee.bridged.node.module.hasLoweredAddresses { return false }
  let first = callee.arguments.count - info.parameters.count
  let a = callee.argument(at: first + i)
  if a.uses.contains(where: { $0.isTypeDependent }) || a.type.bridged.ast.hasDynamicSelf() { return false }
  let passed = Array(site.arguments), k = first + i - site.unappliedArgumentCount
  if k < 0 { return false }
  if a.type.bridged.ast.getRepresentationOfMetatype() == .Thin { return true }
  return passed[k] is MetatypeInst || a.uses.ignoreDebugUses.isEmpty
}
