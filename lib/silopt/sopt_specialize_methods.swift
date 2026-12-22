// Methods that are called through a table, and key paths, for known types
// (specializeClassMethodInst, specializeWitnessMethodInst and specializeKeyPathInst in
// lib/SILOptimizer/Utils/Generics.cpp). The tables' functions are specialised by
// GenericSpecialization.swift; here the calls get the type that those have then.

extension BridgedPassContext {
  /// In front of `i`.
  private func insert(_ s: NsilInstSpec, before i: Instruction) -> Instruction {
    var s = s
    s.location = i.location.bridged
    let new = module.append(s, to: i.parentBlock)!
    module.move(new.bridged.obj, before: i.bridged.obj)
    context.notify(.Instructions)
    return new
  }

  /// Every use has to be a call of the method.
  private func replaceCallee(_ old: SingleValueInstruction, _ new: Value, _ info: SoptReabstraction) {
    let c = FunctionPassContext(_bridged: context.bridged)
    for u in Array(old.uses) {
      guard let site = u.instruction.nsilAsApplySite, site.callee == old, site.arguments.allSatisfy({ $0 != old }) else { continue }
      soptReplace(site, callee: new, info, c)
      c.erase(instruction: site)
    }
    if !old.uses.isEmpty { manager.report("a method is used for something else than a call", function) }
  }

  public func specializeClassMethodInst(_ cm: BridgedInstruction) -> Bool {
    let i = cm.getAs(ClassMethodInst.self)
    var type = i.operand.value.type.bridged.ast
    if type.node.kind == .metatype { type = type.node.children[0] }
    var isOpen = false
    module.ast.forEachLeaf(type) { if $0.isArchetype(), $0.node.a == NsilArchetypeKind.primary.rawValue { isOpen = true } }
    if isOpen || !type.isGenericAtAnyLevel() { return false }
    let subs = type.getContextSubstitutionMap()
    let info = SoptReabstraction(i.type.bridged.ast.nsilSubstGenericArgs(subs), subs, nil, site: nil, in: i.parentFunction.bridged,
                                 converts: true, dropsUnused: false, self)
    var s = NsilInstSpec(.classMethodInst)
    s.operands = [i.operand.value]
    s.types = [BridgedType(info.specialized)]
    s.member = i.member.bridged
    replaceCallee(i, insert(s, before: i) as! ClassMethodInst, info)
    return true
  }

  /// For an opened existential. The conventions stay those of the requirement.
  public func specializeWitnessMethodInst(_ wm: BridgedInstruction) -> Bool {
    let i = wm.getAs(WitnessMethodInst.self), lookup = i.lookupType.bridged.getRawType()
    guard lookup.isArchetype(), lookup.node.a == NsilArchetypeKind.opened.rawValue, let t = i.type.bridged.ast.node.function,
          !t.invocationSignature.isNull, let u = i.uses.first, let site = u.instruction.nsilAsApplySite else { return false }
    // A requirement with its own parameters can't be called without knowing the type.
    if t.invocationSignature.node.params.count > 1 { return false }
    let subs = site.substitutionMap.bridged
    let info = SoptReabstraction(i.type.bridged.ast.nsilSubstGenericArgs(subs), subs, nil, site: nil, in: i.parentFunction.bridged,
                                 converts: false, dropsUnused: false, self)
    let c = FunctionPassContext(_bridged: context.bridged)
    let new = Builder(before: i, c).createWitnessMethod(lookupType: i.lookupType, conformance: i.conformance, member: i.member,
                                                        methodType: BridgedType(info.specialized).type)
    replaceCallee(i, new, info)
    return true
  }

  /// The pattern and all its functions for the types, or nothing.
  public func specializeKeyPathInst(_ kpi: BridgedInstruction) -> Bool {
    let i = kpi.getAs(KeyPathInst.self)
    guard let d = kpi.node.detail, var pattern = d.keyPath else { return false }
    let subs = d.substitutions
    if !subs.hasAnySubstitutableParams() || subs.replacements.contains(where: { $0.hasArchetype() }) { return false }

    /// Called with the conventions that the pattern implies: these stay.
    func accessor(_ f: Function?) -> (Function?, isMissing: Bool) {
      guard let f, f.isGeneric else { return (f, false) }
      let g = specializeFunction(f.bridged, subs, false, true).function
      return (g, g == nil)
    }
    for (n, k) in pattern.components.enumerated() {
      var k = k
      k.type = k.type.subst(subs)
      let functions = [accessor(k.getter), accessor(k.setter), accessor(k.equals), accessor(k.hash)]
      if functions.contains(where: { $0.isMissing }) { return false }
      (k.getter, k.setter, k.equals, k.hash) = (functions[0].0, functions[1].0, functions[2].0, functions[3].0)
      k.indices = k.indices.map {
        NsilKeyPathComponent.Index(operand: $0.operand, formalType: $0.formalType.subst(subs),
                                   loweredType: BridgedType($0.loweredType.ast.substLowered(subs), isAddress: $0.loweredType.isAddress()))
      }
      pattern.components[n] = k
    }
    pattern.root = pattern.root.subst(subs)
    pattern.signature = BridgedGenericSignature()
    var s = NsilInstSpec(.keyPathInst)
    s.operands = i.operands.filter { !$0.isTypeDependent }.map { $0.value }
    s.types = [i.type.bridged]
    s.keyPath = pattern
    let c = FunctionPassContext(_bridged: context.bridged)
    i.uses.replaceAll(with: insert(s, before: i) as! KeyPathInst, c)
    c.erase(instruction: i)
    return true
  }
}
