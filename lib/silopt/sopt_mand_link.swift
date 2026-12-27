// "mandatory-linker" (lib/SILOptimizer/UtilityPasses/Link.cpp, lib/SIL/IR/Linker.cpp): bodies
// from other modules that this one needs a copy of. With SoptOptions.isEmbedded those are all
// that can be reached, and the runtime's functions.

/// SILModule::linkFunction in the mode LinkNormal.
struct SoptLinker {
  let manager: SoptPassManager
  /// Doesn't go into functions that are set aside, but collects them: without the generic ones,
  /// of which only specialised copies are needed. And looks at what later passes bring in.
  let findsNeeded: Bool
  private(set) var needed: [Function] = []
  private var seen: Set<SwiftObject> = [], classesSeen: Set<SwiftObject> = [], tablesSeen: Set<UnsafeMutableRawPointer> = [], work: [SwiftObject] = []
  var isEmbedded: Bool { manager.options.isEmbedded }

  init(_ m: SoptPassManager, findsNeeded: Bool = false) { manager = m; self.findsNeeded = findsNeeded }

  mutating func link(_ f: Function) {
    add(f)
    while let p = work.popLast() {
      for i in p.getAs(Function.self).instructions { visit(i) }
    }
  }

  private mutating func add(_ f: Function) {
    if !seen.insert(SwiftObject(f)).inserted { return }
    if findsNeeded {
      if f.isGeneric && !f.isEmittedGenericThunk { return }
      if f.isSetAside || manager.onDemand!.isUnvisited(f) { needed.append(f); return }
    }
    if !f.isDefinition {
      let l = f.bridged.getLinkage()
      if !isEmbedded && l != .Shared && l != .HiddenExternal { return }
      _ = manager.load(f.name.string, recursively: false)
    }
    if f.isDefinition { work.append(SwiftObject(f)) }
  }

  private mutating func visit(_ i: Instruction) {
    switch i {
    case let r as FunctionRefBaseInst: add(r.referencedFunction)
    case is InitExistentialAddrInst, is InitExistentialRefInst, is AllocExistentialBoxInst, is InitExistentialMetatypeInst:
      if isEmbedded { for c in i.bridged.node.detail?.conformances ?? [] { link(c) } }
    case is AllocRefInst, is AllocRefDynamicInst:
      if isEmbedded, let d = (i as! SingleValueInstruction).type.nominal { linkTables(of: d) }
    case let b as BuiltinInst where isEmbedded:
      switch b.id {
      case .BuildOrdinaryTaskExecutorRef, .BuildOrdinarySerialExecutorRef, .BuildComplexEqualitySerialExecutorRef:
        if let c = b.bridged.node.detail?.substitutions.conformances.first { link(c) }
      default: break
      }
    case let g as GlobalAddrInst where isEmbedded:
      // The importing module has its own definition, but of variables in C.
      let n = g.global.bridged.node
      if n.nsilLinkage == .PublicExternal && g.global.staticInitializerInstructions == nil { return }
      n.nsilLinkage = n.nsilLinkage.withoutExternal
      // With its initial value comes what that refers to.
      for x in g.global.staticInitializerInstructions ?? InstructionList(first: nil) { if let r = x as? FunctionRefBaseInst { add(r.referencedFunction) } }
    case let k as KeyPathInst where findsNeeded:
      var functions: [Function] = []
      k.visitReferencedFunctions { functions.append($0) }
      for f in functions { add(f) }
      if let d = (k.staticInstanceClassType ?? k.type).nominal as? ClassDecl { linkTables(of: d) }
    // Casts and values of types need the class, and so its table and the superclasses', without an object of it.
    case let m as MetatypeInst where findsNeeded:
      if m.type.representationOfMetatype == .thick, let d = m.type.canonicalType.instanceTypeOfMetatype.nominal as? ClassDecl { linkTables(of: d) }
    case let c as UnconditionalCheckedCastInst where findsNeeded:
      if let d = c.targetFormalType.nominal as? ClassDecl { linkTables(of: d) }
    case let c as UnconditionalCheckedCastAddrInst where findsNeeded:
      if let d = c.targetFormalType.nominal as? ClassDecl { linkTables(of: d) }
    case let c as CheckedCastBranchInst where findsNeeded:
      if let d = c.targetFormalType.nominal as? ClassDecl { linkTables(of: d) }
    case let c as CheckedCastAddrBranchInst where findsNeeded:
      if let d = c.targetFormalType.nominal as? ClassDecl { linkTables(of: d) }
    case is DestroyValueInst where findsNeeded, is DestroyAddrInst where findsNeeded:
      let t = i.operands[0].value.type
      if t.isMoveOnly, let d = t.nominal { for x in manager.module.deinits where x.decl === d { add(x.function.getAs(Function.self)) } }
    default: break
    }
  }

  /// The methods of a class and of those that it inherits from.
  private mutating func linkTables(of d: NominalTypeDecl) {
    var next: SwiftObject? = SwiftObject(d)
    while let c = next, classesSeen.insert(c).inserted {
      for e in manager.module.vTable(of: c)?.entries ?? [] { add(e.implementation.function) }
      next = BridgedDeclObj(c).Class_getSuperclassDecl().obj
    }
  }

  /// The tables of what goes into an existential, and those that they refer to.
  private mutating func link(_ c: BridgedConformance) {
    var tables = [c], next = 0
    while next < tables.count {
      let c = tables[next]
      next += 1
      guard c.isConcrete(), let key = c.opaqueValue, tablesSeen.insert(key).inserted else { continue }
      // An inherited conformance has a table of its own if "mandatory-performance-optimizations"
      // specialised one of its methods, and uses its superclass's if not. And another module's
      // table for a generic type stands for all of its types.
      var root = c
      while root.isInheritedConformance() && manager.module.witnessTable(of: root) == nil { root = root.getInheritedConformance() }
      if root.isSpecializedConformance() && manager.module.witnessTable(of: root) == nil { root = root.getGenericConformance() }
      guard let t = manager.module.witnessTable(of: root), !t.isDeclaration else { continue }
      // From here on it is this module's own, or it would go as a dead external one.
      if t.linkage != t.linkage.withoutExternal { t.linkage = c.node.proto.requiresClass ? .Hidden : .Shared }
      for e in t.entries {
        switch e.getKind() {
        case .method: if let f = e.getMethodWitness().function { add(f) }
        case .baseProtocol: tables.append(e.getBaseProtocolWitness())
        case .associatedConformance: tables.append(e.getAssociatedConformanceWitness())
        default: break
        }
      }
    }
  }
}

extension BridgedLinkage {
  /// addExternalToLinkage: of a function whose body comes from the module that defines it.
  public var withExternal: BridgedLinkage {
    switch self {
    case .Public: return .PublicExternal
    case .Package: return .PackageExternal
    case .Hidden: return .HiddenExternal
    default: return self
    }
  }
  /// stripExternalFromLinkage
  var withoutExternal: BridgedLinkage {
    switch self {
    case .PublicExternal: return .Public
    case .PackageExternal: return .Package
    case .HiddenExternal: return .Hidden
    default: return self
    }
  }
}

let soptMandatoryLinker = ModulePass(name: "mandatory-linker") { (c: ModulePassContext) in
  let manager = c.bridgedPassContext.manager
  var linker = SoptLinker(manager)
  for f in Array(c.functions) { linker.link(f) }
  if !manager.options.isEmbedded { return }
  for name in manager.options.linkedFunctions {
    let known = manager.module.function(named: name)
    guard let f = known.flatMap({ $0.isDefinition ? $0 : nil }) ?? manager.load(name, recursively: false) else { continue }
    linker.link(f)
    // Nothing in SIL refers to it, so it has to look used.
    if f.isDefinition && known?.isDefinition != true { f.bridged.setLinkage(.Public) }
  }
}
