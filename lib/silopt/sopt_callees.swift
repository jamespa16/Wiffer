// Which functions a call can reach: BasicCalleeAnalysis and CalleeCache upstream
// (lib/SIL/Utils/CalleeCache.cpp), from function references, vtables and witness tables.

/// A method as a dictionary key.
struct SoptMethodKey: Hashable {
  let method: BridgedDeclRef
  init(_ m: BridgedDeclRef) { method = m }
  static func == (a: SoptMethodKey, b: SoptMethodKey) -> Bool { a.method.isEqualTo(b.method) }
  func hash(into h: inout Hasher) {
    h.combine(method.object)
    h.combine(method.kind.rawValue)
  }
}

final class SoptCallees {
  private unowned(unsafe) let context: NsilContext
  private var module: NsilModule { context.module }
  private var methods: [SoptMethodKey: BridgedCalleeAnalysis.CalleeList] = [:]
  /// The deallocating deinits of a class and of everything below it.
  private var deinits: [SwiftObject: BridgedCalleeAnalysis.CalleeList] = [:]

  init(_ c: NsilContext) {
    context = c
    for t in module.vTables where t.specializedType == nil {
      for e in t.entries {
        add(e.method, e.implementation, incomplete: !isKnowable(e.method))
        if e.method.kind == .deallocator { addDeinit(e.implementation, of: t.classDecl) }
      }
    }
    for t in module.witnessTables {
      // Another module can conform to a public protocol. And one file alone is only sure of a
      // private witness, which it is if the type is private: the module knows no more of it.
      let access = t.conformance.getRequirement().getAs(Decl.self).nsilAccess
      let type = t.conformance.getType().getNominalDecl().obj?.getAs(Decl.self).nsilAccess
      let known = module.isWholeModule ? access == .Private || access == .FilePrivate || access == .Internal
        : (access == .Private || access == .FilePrivate) && (type == .Private || type == .FilePrivate)
      for e in t.entries {
        guard case .method(let requirement, let witness) = e.storage, let f = witness.obj else { continue }
        add(requirement, BridgedFunction(obj: f), incomplete: !known || !isKnowable(requirement))
      }
    }
  }

  private func isKnowable(_ m: BridgedDeclRef) -> Bool { !m.isForeign && context.calleesAreStaticallyKnowable(m) }

  private func add(_ m: BridgedDeclRef, _ f: BridgedFunction, incomplete: Bool) {
    methods[SoptMethodKey(m), default: BridgedCalleeAnalysis.CalleeList(functions: [])].add(f, incomplete)
  }

  /// Upstream's table has only the class's own deinit under its name; a call through a
  /// base class can reach those of the subclasses as well.
  private func addDeinit(_ f: BridgedFunction, of c: ClassDecl) {
    var x: SwiftObject? = SwiftObject(c), steps = 0
    while let d = x, steps < 1000 {     // the bound is for superclass cycles in bad input
      let access = d.getAs(Decl.self).nsilAccess
      let known = module.declares(d.getAs(Decl.self))
        && (module.isWholeModule ? access != .Open : access == .Private || access == .FilePrivate)
      deinits[d, default: BridgedCalleeAnalysis.CalleeList(functions: [])].add(f, !known)
      x = BridgedDeclObj(d).Class_getSuperclassDecl().obj
      steps += 1
    }
  }

  func callees(of callee: BridgedValue) -> BridgedCalleeAnalysis.CalleeList {
    var v = callee
    while v.node.nodeKind == .singleValueInstruction {
      let i = BridgedInstruction(v.obj)
      switch i.kind {
      case .functionRefInst: return .init(functions: [i.FunctionRefBaseInst_getReferencedFunction()])
      case .partialApplyInst: v = i.operand(0)
      case .classMethodInst: return methods[SoptMethodKey(i.ClassMethodInst_getMember())] ?? .unknown
      case .witnessMethodInst:
        if let f = soptWitness(module, i.WitnessMethodInst_getConformance(), i.WitnessMethodInst_getMember()) {
          return .init(functions: [f])
        }
        return methods[SoptMethodKey(i.WitnessMethodInst_getMember())] ?? .unknown
      default: return .unknown
      }
    }
    return .unknown
  }

  func destructors(of type: BridgedType, exact: Bool) -> BridgedCalleeAnalysis.CalleeList {
    var t = type
    while t.ast.isOptional() { t = BridgedType(t.ast.node.children[0]) }
    guard let c = t.ast.getClassOrBoundClass(), !c.bridged.hasClangNode() else { return .unknown }
    let d = SwiftObject(c)
    if exact || c.nsilFlags.contains(.isFinal) {
      let table = module.vTables.first { $0.specializedType == t.getObjectType() } ?? module.vTable(of: d)
      if let e = table?.entries.first(where: { $0.method.kind == .deallocator }) { return .init(functions: [e.implementation]) }
      // Upstream asks for the function by its symbol, so SIL text without vtables has it too.
      for prefix in ["$s", "$e"] {
        if let n = soptDeallocatorSymbol(c, prefix: prefix), let f = module.function(named: n) { return .init(functions: [f.bridged]) }
      }
      return .unknown
    }
    return deinits[d] ?? .unknown
  }
}

/// The function that implements a requirement, if its witness table is in the module.
func soptWitness(_ m: NsilModule, _ c: BridgedConformance, _ method: BridgedDeclRef) -> BridgedFunction? {
  var x = c, steps = 0
  while x.isValid(), x.isConcrete(), steps < 1000 {
    if let t = m.witnessTable(of: x), !t.isDeclaration {
      var found: [SwiftObject] = []
      for e in t.entries {
        guard case .method(let r, let w) = e.storage, r.isEqualTo(method) else { continue }
        // SIL text names requirements without their argument labels: `init(_:)` and
        // `init(truncatingIfNeeded:)` of BinaryInteger look the same. Then it's neither,
        // unless somebody knows.
        if r.isExactly(method) { return w.obj.map { BridgedFunction(obj: $0) } }
        guard let f = w.obj else { return nil }
        if !found.contains(f) { found.append(f) }
      }
      if found.count > 1 {
        let all = found.map { BridgedFunction(obj: $0) }
        return m.overloadChooser?(all) ?? soptWitnessWithLabels(all, method.decl.nsilFullName.str())
      }
      return found.first.map { BridgedFunction(obj: $0) }
    }
    if x.isInheritedConformance() { x = x.getInheritedConformance() }
    else if x.isSpecializedConformance() { x = x.getGenericConformance() }
    else { return nil }
    steps += 1
  }
  return nil
}

public struct BridgedCalleeAnalysis {
  let callees: SoptCallees

  public struct CalleeList {
    private(set) var functions: [BridgedFunction]
    private var incomplete = false
    init(functions: [BridgedFunction]) { self.functions = functions }
    static var unknown: CalleeList { var l = CalleeList(functions: []); l.incomplete = true; return l }
    mutating func add(_ f: BridgedFunction, _ isIncomplete: Bool) {
      if !functions.contains(where: { $0.obj == f.obj }) { functions.append(f) }
      if isIncomplete { incomplete = true }
    }
    public func isIncomplete() -> Bool { incomplete }
    public func getCount() -> Int { functions.count }
    public func getCallee(_ i: Int) -> BridgedFunction { functions[i] }
  }
  public func getCallees(_ callee: BridgedValue) -> CalleeList { callees.callees(of: callee) }
  public func getDestructors(_ type: BridgedType, _ isExactType: Bool) -> CalleeList {
    callees.destructors(of: type, exact: isExactType)
  }
  static func registerAnalysis(
    _ isDeinitBarrierFn: @escaping (BridgedInstruction, BridgedCalleeAnalysis) -> Bool,
    _ getEffectsFn: @escaping (BridgedInstruction, Bool, BridgedCalleeAnalysis) -> BridgedMemoryBehavior) {
    soptHooks.isDeinitBarrier = isDeinitBarrierFn
    soptHooks.applyBehavior = getEffectsFn
  }
}
