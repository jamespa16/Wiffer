// Whether a dynamic cast can succeed (lib/SIL/Utils/DynamicCasts.cpp, classifyDynamicCast).
// Says "may succeed" where upstream looks at imported Objective-C or CF types.

public enum BridgedDynamicCastResult: Int { case willSucceed = 0, maySucceed, willFail }

private func soptWorse(_ a: BridgedDynamicCastResult, _ b: BridgedDynamicCastResult) -> BridgedDynamicCastResult {
  a.rawValue > b.rawValue ? a : b
}

private func soptObjectOfOptional(_ t: BridgedASTType) -> BridgedASTType? { t.isOptional() ? t.node.children[0] : nil }
private func soptIsSubclass(_ c: ClassDecl, of base: ClassDecl) -> Bool {
  var x: SwiftObject? = SwiftObject(c), steps = 0
  while let d = x, steps < 1000 {
    if d == SwiftObject(base) { return true }
    x = BridgedDeclObj(d).Class_getSuperclassDecl().obj
    steps += 1
  }
  return false
}

/// `depth`: types can nest without end in hostile SIL.
private func soptClassify(_ from: BridgedASTType, _ to: BridgedASTType, exact: Bool, _ m: NsilModule, _ depth: Int = 0) -> BridgedDynamicCastResult {
  if from.type == to.type { return .willSucceed }
  if depth > 32 { return .maySucceed }
  switch (soptObjectOfOptional(from), soptObjectOfOptional(to)) {
  case (let a?, let b?):
    // nil is in both.
    let r = soptClassify(a, b, exact: false, m, depth + 1)
    return r == .willFail ? .maySucceed : r
  case (nil, let b?):
    let r = soptClassify(from, b, exact: false, m, depth + 1)
    // An existential or archetype can hold an optional.
    if from.isExistential() || from.hasArchetype() { return .maySucceed }
    return r
  case (let a?, nil):
    let r = soptClassify(a, to, exact: false, m, depth + 1)
    return to.isExistential() ? .maySucceed : r == .willSucceed ? .maySucceed : r
  default: break
  }
  if from.isExistential() || to.isExistential() || from.hasArchetype() || to.hasArchetype() {
    guard to.isExistential(), !from.isExistential(), !from.hasArchetype() else { return .maySucceed }
    let protocols = to.node.protocols
    if from.node.kind == .metatype || to.isClassExistential() && !protocols.isEmpty && from.getClassOrBoundClass() == nil { return .maySucceed }
    if protocols.isEmpty { return to.isClassExistential() && from.getClassOrBoundClass() == nil ? .maySucceed : .willSucceed }
    // Conformances that are known hold; that there is none can't be told from here.
    for p in protocols where !m.ast.lookupConformance(from, p).isValid() || !m.ast.lookupConformance(from, p).isConcrete() {
      return .maySucceed
    }
    return .willSucceed
  }
  let a = from.node, b = to.node
  if a.kind == .metatype {
    if b.kind != .metatype { return b.kind == .existentialMetatype || to.getClassOrBoundClass() != nil ? .maySucceed : .willFail }
    let x = a.children[0], y = b.children[0]
    if x.type == y.type { return .willSucceed }
    if x.isExistential() || y.isExistential() || x.hasArchetype() || y.hasArchetype() { return .maySucceed }
    if let c = x.getClassOrBoundClass(), let d = y.getClassOrBoundClass() { return classes(x, c, y, d, exact: exact) }
    return x.getNominalDecl().obj != nil && y.getNominalDecl().obj != nil ? .willFail : .maySucceed
  }
  if a.kind == .existentialMetatype || b.kind == .existentialMetatype { return .maySucceed }
  if from.isTuple() && to.isTuple() {
    if a.children.count != b.children.count { return .willFail }
    var r = BridgedDynamicCastResult.willSucceed
    for (x, y) in zip(a.children, b.children) {
      r = soptWorse(r, soptClassify(x, y, exact: exact, m, depth + 1))
      if r == .willFail { return r }
    }
    return a.labels.elementsEqual(b.labels, by: { $0 == $1 }) ? r : .maySucceed
  }
  let c = from.getNominalDecl().obj, d = to.getNominalDecl().obj
  if let c = c, let d = d {
    if let x = from.getClassOrBoundClass() {
      guard let y = to.getClassOrBoundClass() else {
        return .maySucceed      // bridging
      }
      return classes(from, x, to, y, exact: exact)
    }
    if BridgedDeclObj(c).hasClangNode() || BridgedDeclObj(d).hasClangNode() { return .maySucceed }
    // Bridged pairs such as String and NSString, and the collections, which convert.
    if to.getClassOrBoundClass() != nil { return .maySucceed }
    let name = d.getAs(Decl.self) as? NominalTypeDecl, source = c.getAs(Decl.self) as? NominalTypeDecl
    if c == d {
      // The elements of a collection are cast, and an empty one can always be.
      return a.children.isEmpty ? .willSucceed : soptIsNamed(name, "Array") || soptIsNamed(name, "Set") || soptIsNamed(name, "Dictionary") ? .maySucceed : .willFail
    }
    if soptIsNamed(name, "AnyHashable") || soptIsNamed(source, "AnyHashable") { return .maySucceed }
    return .willFail
  }
  return .maySucceed

  func classes(_ from: BridgedASTType, _ c: ClassDecl, _ to: BridgedASTType, _ d: ClassDecl, exact: Bool) -> BridgedDynamicCastResult {
    if c.bridged.hasClangNode() || d.bridged.hasClangNode() { return .maySucceed }
    if soptIsSubclass(c, of: d) {
      // Upcasts between generic classes depend on the arguments.
      return from.node.children.isEmpty && to.node.children.isEmpty ? .willSucceed : .maySucceed
    }
    if soptIsSubclass(d, of: c) { return exact ? .willFail : .maySucceed }
    return .willFail
  }
}

private func soptIsNamed(_ d: NominalTypeDecl?, _ name: StaticString) -> Bool {
  d.map { String($0.name.string) == String(BridgedStringRef(name)) } ?? false
}

func classifyDynamicCastBridged(_ source: BridgedCanType, _ dest: BridgedCanType, _ function: BridgedFunction,
                                _ sourceTypeIsExact: Bool) -> BridgedDynamicCastResult {
  soptClassify(source.getRawType(), dest.getRawType(), exact: sourceTypeIsExact, function.node.module)
}

func classifyDynamicCastBridged(_ inst: BridgedInstruction) -> BridgedDynamicCastResult {
  let f = inst.getParent().getFunction(), i = inst.instruction
  let from: CanonicalType, to: CanonicalType
  switch i {
  case let c as CheckedCastBranchInst: (from, to) = (c.source.type.canonicalType, c.targetFormalType)
  case let c as CheckedCastAddrBranchInst: (from, to) = (c.sourceFormalType, c.targetFormalType)
  case let c as UnconditionalCheckedCastInst: (from, to) = (c.sourceFormalType, c.targetFormalType)
  case let c as UnconditionalCheckedCastAddrInst: (from, to) = (c.sourceFormalType, c.targetFormalType)
  default: return .maySucceed
  }
  let exact = (i.operands[0].value as? MetatypeInst).map(soptIsExact) ?? false
  return classifyDynamicCastBridged(from.bridged, to.bridged, f, exact)
}
