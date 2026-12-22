// BridgedCloner and BridgedTypeSubstCloner (include/swift/SIL/SILCloner.h). Because all
// kinds store their data the same way, one function clones every instruction.

/// Substitutes archetypes and type parameters, and renames local archetypes.
final class NsilCloneTypes: NsilTypeMapper {
  private unowned(unsafe) let ast: NsilASTContext
  var substitutions = BridgedSubstitutionMap()
  private var renamed: [Int: BridgedGenericEnvironment] = [:]
  private var concrete: [Int: BridgedSubstitutionMap] = [:]
  init(_ ast: NsilASTContext) { self.ast = ast }

  func rename(_ from: BridgedGenericEnvironment, _ to: BridgedGenericEnvironment) { renamed[from.id] = to }
  func replace(_ from: BridgedGenericEnvironment, _ to: BridgedSubstitutionMap) { concrete[from.id] = to }
  private var hasLocals: Bool { !renamed.isEmpty || !concrete.isEmpty }
  var isIdentity: Bool { substitutions.isEmpty() && !hasLocals }

  override func map(_ t: BridgedASTType) -> BridgedASTType {
    if t.type == nil { return t }
    let r = substitutions.isEmpty() ? t : t.subst(substitutions)
    if !hasLocals || !r.hasLocalArchetype() { return r }
    return ast.map(r) { x in
      let n = x.node
      guard n.kind == .archetype, n.a == NsilArchetypeKind.opened.rawValue || n.a == NsilArchetypeKind.element.rawValue else {
        return nil
      }
      if let s = self.concrete[n.b] { return n.children[0].subst(s) }
      guard let to = self.renamed[n.b] else { return x }
      return self.ast.archetype(NsilArchetypeKind(rawValue: n.a)!, n.children[0], to.signature, id: to.id, name: n.name)
    }
  }
  override func map(_ c: BridgedConformance) -> BridgedConformance {
    if !c.isValid() { return c }
    let r = c.subst(substitutions)
    if !hasLocals || !r.isValid() || !r.getType().hasLocalArchetype() { return r }
    return ast.lookupConformance(map(r.getType()), r.node.proto)
  }
  override func map(_ s: BridgedSubstitutionMap) -> BridgedSubstitutionMap {
    if s.isEmpty() || isIdentity { return s }
    return ast.substitutionMap(s.signature, s.replacements.map { map($0) }, s.conformances.map { map($0) })
  }
}

/// Clones instructions; what is not mapped stays as it is.
final class NsilInstCloner {
  private unowned(unsafe) let module: NsilModule
  let types: NsilCloneTypes
  var values: [SwiftObject: SwiftObject] = [:]
  var blocks: [SwiftObject: SwiftObject] = [:]
  /// Cloning into another function: a value nobody mapped is a mistake there.
  var function: NsilFunctionNode? = nil
  var scopes: [UnsafeMutablePointer<BridgedSwiftObject>: NsilDebugScope]? = nil
  var fixedLocation: NsilLocation? = nil
  /// Inlining: the scope of the call; the callee's scopes are copied as inlined there.
  var inlinedAt: NsilDebugScope? = nil
  /// Instructions without results that `cloneBlocks` skips.
  var leavesOut: [NsilInstKind] = []
  /// The clone will be in debug reconstruction blocks or globals: no archetype definitions.
  var definesArchetypes = true

  init(_ m: NsilModule) { module = m; types = NsilCloneTypes(m.ast) }

  func mapped(_ v: SwiftObject) -> SwiftObject {
    if let m = values[v] { return m }
    let n = v.getAs(NsilValueNode.self)
    if n.nodeKind == .undef, let f = function { return nsilUndef(f, types.map(n.nsilValueType)) }
    return v
  }

  private func location(_ l: NsilLocation) -> NsilLocation {
    if let fixedLocation { return fixedLocation }
    guard scopes != nil else { return l }
    var r = l
    guard let s = l.scope else {
      if let inlinedAt { r.scope = nsilHeader(inlinedAt) }
      return r
    }
    if let inlinedAt { r.scope = nsilHeader(inlined(BridgedDebugScope(scope: s).native, inlinedAt)); return r }
    r.scope = nsilHeader(scope(BridgedDebugScope(scope: s).native))
    return r
  }

  /// ScopeCloner: the scopes of a function that is cloned as a whole move to the new one.
  /// Works up the parent chain without recursion.
  private func scope(_ s: NsilDebugScope) -> NsilDebugScope {
    var chain: [NsilDebugScope] = []
    var x: NsilDebugScope? = s
    while let y = x, scopes![nsilHeader(y)] == nil { chain.append(y); x = y.parent }
    for y in chain.reversed() {
      let parent = y.parent.map { scopes![nsilHeader($0)]! }
      let f = y.inlinedCallSite == nil ? function.map { SwiftObject($0) } : y.function
      scopes![nsilHeader(y)] = module.makeScope(
        loc: BridgedLocation(location: y.location), parent: parent, function: f?.getAs(Function.self),
        inlinedAt: y.inlinedCallSite)
    }
    return scopes![nsilHeader(s)]!
  }

  /// SILInlineCloner::getOrCreateInlineScope. A scope waits until those it refers to are done.
  private func inlined(_ s: NsilDebugScope, _ call: NsilDebugScope) -> NsilDebugScope {
    var work = [s]
    while let y = work.last {
      if scopes![nsilHeader(y)] != nil { work.removeLast(); continue }
      if let p = y.parent, scopes![nsilHeader(p)] == nil { work.append(p); continue }
      if let i = y.inlinedCallSite, scopes![nsilHeader(i)] == nil { work.append(i); continue }
      work.removeLast()
      scopes![nsilHeader(y)] = module.makeScope(
        loc: BridgedLocation(location: y.location), parent: y.parent.map { scopes![nsilHeader($0)]! },
        function: y.function?.getAs(Function.self), inlinedAt: y.inlinedCallSite.map { scopes![nsilHeader($0)]! } ?? call)
    }
    return scopes![nsilHeader(s)]!
  }

  func clone(_ p: SwiftObject) -> SwiftObject {
    let n = nsilInst(p), kind = n.nsilKind
    // Opened archetypes are defined by the clone, so they get a new identity.
    var environment: BridgedGenericEnvironment? = nil
    if definesArchetypes, let e = n.detail?.environment {
      environment = BridgedGenericEnvironment(signature: e.signature, id: module.ast.makeEnvironmentID())
      types.rename(e, environment!)
    }
    let mapper: NsilTypeMapper? = types.isIdentity ? nil : types
    let type = mapper?.map(n.nsilValueType) ?? n.nsilValueType

    var operands: [SwiftObject] = [], dependent: [SwiftObject] = []
    let plain = Int(n.numOperands - n.numTypeDependent)
    for i in 0 ..< Int(n.numOperands) {
      guard let v = n.nsilOperands![i].value else { continue }
      if i < plain { operands.append(mapped(v)) } else {
        let m = mapped(v)
        // The archetype may have been replaced by a type.
        if !types.isIdentity && m == v && values[v] == nil && !archetypeIsUsed(v) { continue }
        dependent.append(m)
      }
    }
    let extra = n.copyExtra(mapper)
    if let environment { (extra as? NsilDetailExtra)?.environment = environment }
    if let d = extra as? NsilDebugExtra, let l = d.variable?.location { d.variable!.location = BridgedLocation(location: location(l.location)) }
    let c = module.makeInst(kind, location(n.nsilLocation), operands: operands, typeDependent: dependent, type: type, extra: extra)
    let m = nsilInst(c)
    m.flags.bits = n.flags.bits & ~5        // not deleted, references not dropped
    m.small = n.small
    m.nsilPayload = n.nsilPayload
    m.storedOwnership = n.storedOwnership
    switch kind {
    case .applyInst, .tryApplyInst, .beginApplyInst, .partialApplyInst:
      if let mapper { m.nsilPayload = Int(bitPattern: mapper.map(n.payloadSubstitutions).map) }
    default: break
    }
    m.retainReferencedFunctions()
    if kind.category == .multiple {
      let old = n.extra!.results
      module.setResults(c, old.map { r in
        let t = r.getAs(NsilValueNode.self).nsilValueType
        return mapper?.map(t) ?? t
      })
      for (a, b) in zip(old, m.extra!.results) {
        b.getAs(NsilValueNode.self).storedOwnership = a.getAs(NsilValueNode.self).storedOwnership
        values[a] = b
      }
    }
    if kind.category == .term { module.setSuccessors(c, BridgedInstruction(p).successorTargets.map { blocks[$0] ?? $0 }) }
    if let environment { module.registerArchetype(environment, c) }
    if let block = n.debugExtra?.block { m.debugExtra!.block = cloneReconstruction(block) }
    if kind.category == .single { values[p] = c }
    return c
  }

  private func archetypeIsUsed(_ v: SwiftObject) -> Bool {
    guard v.getAs(NsilValueNode.self).nodeKind == .singleValueInstruction, let e = nsilInst(v).detail?.environment else { return true }
    let probe = module.ast.archetype(.opened, module.ast.genericParam(depth: 0, index: 0), e.signature, id: e.id)
    return types.map(probe).hasLocalArchetype()
  }

  /// A debug_value's block refers to nothing outside, so its cloner starts empty.
  func cloneReconstruction(_ block: SwiftObject) -> SwiftObject {
    let c = NsilInstCloner(module)
    c.types.substitutions = types.substitutions
    c.definesArchetypes = false
    c.function = function
    let b = module.makeBlock()
    nsilBlock(b).isDebugReconstruction = true
    nsilBlock(b).parent = function.map { SwiftObject($0) } ?? nsilBlock(block).parent
    for a in nsilBlock(block).nsilArguments {
      let t = a.getAs(NsilValueNode.self).nsilValueType
      c.values[a] = module.addArgument(b, at: .max, types.isIdentity ? t : types.map(t), .None, isFunctionArgument: false)
    }
    var i = nsilBlock(block).first
    while let q = i { module.insert(c.clone(q), in: b, before: nil); i = nsilInst(q).nsilNext }
    return b
  }

  // MARK: Whole functions

  /// Clones the blocks reachable from `entry`, whose clone is given and whose arguments are
  /// mapped, in the order that upstream lays them out.
  /// Returns the cloned blocks, dominating ones first.
  @discardableResult
  func cloneBlocks(from entry: SwiftObject, to clonedEntry: SwiftObject) -> [SwiftObject] {
    let f = nsilBlock(clonedEntry).parent!
    blocks[entry] = clonedEntry
    var last = clonedEntry, work = [entry], order: [SwiftObject] = []
    while let b = work.popLast() {
      order.append(b)
      if b != entry { clonePhis(b) }
      guard let t = nsilBlock(b).last else { continue }
      let start = work.count
      for s in BridgedInstruction(t).successorTargets where blocks[s] == nil {
        let new = module.makeBlock()
        module.insertBlock(new, in: f, after: last)
        blocks[s] = new
        last = new
        work.append(s)
      }
      work[start...].reverse()
    }
    // Definitions dominate uses, but the order above doesn't guarantee that they come
    // first: operands which are not cloned yet are filled in at the end.
    var clones: [(old: SwiftObject, new: SwiftObject)] = []
    for b in order {
      var i = nsilBlock(b).first
      while let p = i {
        if leavesOut.contains(BridgedInstruction(p).kind) { i = nsilInst(p).nsilNext; continue }
        let c = clone(p)
        module.insert(c, in: blocks[b]!, before: nil)
        clones.append((p, c))
        i = nsilInst(p).nsilNext
      }
    }
    for (old, new) in clones {
      let n = nsilInst(old), m = nsilInst(new)
      if n.numOperands != m.numOperands { continue }
      for k in 0 ..< Int(n.numOperands) {
        guard let v = n.nsilOperands![k].value, let want = values[v], m.nsilOperands![k].value != want else { continue }
        (m.nsilOperands! + k).unlink()
        (m.nsilOperands! + k).link(to: want)
      }
    }
    return order
  }

  private func clonePhis(_ b: SwiftObject) {
    for a in nsilBlock(b).nsilArguments {
      let o = a.getAs(NsilOwnedValueNode.self)
      let new = module.addArgument(blocks[b]!, at: .max, types.map(o.nsilValueType), o.storedOwnership, isFunctionArgument: false, decl: o.nsilDecl)
      new.getAs(NsilValueNode.self).flags = o.flags
      values[a] = new
    }
  }

  /// SILCloner::cloneFunction: makes the entry block and its arguments if there are none.
  func cloneFunction(_ from: NsilFunctionNode, into to: NsilFunctionNode) {
    function = to
    guard let entry = from.firstBlock else { return }
    let f = SwiftObject(to)
    if to.firstBlock == nil {
      let b = module.makeBlock()
      module.insertBlock(b, in: f, after: nil)
      for a in nsilBlock(entry).nsilArguments {
        let o = a.getAs(NsilOwnedValueNode.self)
        let new = module.addArgument(b, at: .max, types.map(o.nsilValueType), o.storedOwnership, isFunctionArgument: true, decl: o.nsilDecl)
        BridgedArgument(obj: new).copyFlags(BridgedArgument(obj: a))
        values[a] = new
      }
    }
    cloneBlocks(from: entry, to: to.firstBlock!)
  }
}

final class NsilClonerState {
  let cloner: NsilInstCloner
  let function: SwiftObject?
  var block: SwiftObject? = nil         // where clones go
  var before: SwiftObject? = nil
  var isIdentity = false
  init(_ c: NsilInstCloner, _ f: SwiftObject?) { cloner = c; function = f }
}

public struct BridgedCloner {
  private let state: Unmanaged<NsilClonerState>
  private var s: NsilClonerState { state.takeUnretainedValue() }

  private init(_ s: NsilClonerState, _ context: BridgedContext) {
    state = .passRetained(s)
    context.native.liveCloners += 1
  }
  /// Into a global's initialiser.
  public init(_ g: BridgedGlobalVar, _ context: BridgedContext) {
    let m = context.native.module, s = NsilClonerState(NsilInstCloner(m), nil)
    s.block = m.initializerBlock(g.obj)
    s.cloner.fixedLocation = BridgedLocation.getArtificialUnreachableLocation().location
    s.cloner.definesArchetypes = false
    self.init(s, context)
  }
  /// In front of an instruction, with a location for all clones.
  public init(_ i: BridgedInstruction, _ loc: BridgedLocation, _ context: BridgedContext) {
    let s = NsilClonerState(NsilInstCloner(context.native.module), i.node.function)
    s.cloner.function = s.function?.getAs(NsilFunctionNode.self)
    s.cloner.fixedLocation = loc.location
    s.block = i.node.parent
    s.before = i.obj
    self.init(s, context)
  }
  /// Into an empty function.
  public init(_ f: BridgedFunction, _ context: BridgedContext) {
    let s = NsilClonerState(NsilInstCloner(context.native.module), f.obj)
    s.cloner.function = f.node
    s.cloner.scopes = [:]
    self.init(s, context)
  }
  /// Within a function: operands, blocks and locations stay the same.
  public init(_ f: BridgedFunction, _ context: BridgedContext, _ forLocalArchetypeRemapping: Bool) {
    let s = NsilClonerState(NsilInstCloner(context.native.module), f.obj)
    s.cloner.function = f.node
    s.isIdentity = forLocalArchetypeRemapping
    self.init(s, context)
  }
  public func destroy(_ context: BridgedContext) {
    state.release()
    context.native.liveCloners -= 1
  }

  public func getCloned() -> BridgedFunction { BridgedFunction(obj: s.function!) }
  public func getClonedValue(_ v: BridgedValue) -> BridgedValue { BridgedValue(obj: s.isIdentity ? v.obj : s.cloner.mapped(v.obj)) }
  public func isValueCloned(_ v: BridgedValue) -> Bool { s.cloner.values[v.obj] != nil }
  public func getClonedBasicBlock(_ b: BridgedBasicBlock) -> BridgedBasicBlock { BridgedBasicBlock(s.cloner.blocks[b.obj] ?? b.obj) }
  public func recordClonedInstruction(_ old: BridgedInstruction, _ new: BridgedInstruction) {
    if old.kind.category == .single { s.cloner.values[old.obj] = new.obj }
    if old.kind.category == .multiple {
      for (a, b) in zip(old.node.extra!.results, new.node.extra!.results) { s.cloner.values[a] = b }
    }
  }
  public func recordFoldedValue(_ old: BridgedValue, _ new: BridgedValue) { s.cloner.values[old.obj] = new.obj }

  public func clone(_ i: BridgedInstruction) -> BridgedInstruction {
    let c = s.cloner
    let new = c.clone(i.obj)
    if s.isIdentity { c.values.removeAll() }
    i.moduleForClone(s).insert(new, in: s.block ?? i.node.parent!, before: s.block == nil ? i.obj : s.before)
    return BridgedInstruction(new)
  }
  public func setInsertionBlockIfNotSet(_ b: BridgedBasicBlock) { if s.block == nil { s.block = b.obj; s.before = nil } }
  public func setInsertionPoint(_ i: BridgedInstruction) { s.block = i.node.parent; s.before = i.obj }

  public func cloneFunctionBody(_ f: BridgedFunction, _ entry: BridgedBasicBlock, _ arguments: BridgedValueArray) {
    guard let first = f.node.firstBlock else { return }
    for (a, v) in zip(nsilBlock(first).nsilArguments, arguments.objects) { s.cloner.values[a] = v }
    s.cloner.function = nsilBlock(entry.obj).parent!.getAs(NsilFunctionNode.self)
    s.cloner.cloneBlocks(from: first, to: entry.obj)
  }
  public func cloneFunctionBody(_ f: BridgedFunction) { s.cloner.cloneFunction(f.node, into: s.function!.getAs(NsilFunctionNode.self)) }

  public func registerLocalArchetypeRemapping(_ from: BridgedGenericEnvironment, _ to: BridgedGenericEnvironment) {
    s.cloner.types.rename(from, to)
  }
  public func registerConcreteLocalArchetypeMapping(_ from: BridgedGenericEnvironment, _ to: BridgedSubstitutionMap) {
    s.cloner.types.replace(from, to)
  }
  public func getOpType(_ t: BridgedType) -> BridgedType { s.cloner.types.map(t) }
}

extension BridgedInstruction {
  fileprivate func moduleForClone(_ s: NsilClonerState) -> NsilModule {
    s.function?.getAs(NsilFunctionNode.self).module ?? node.module!
  }
}

public struct BridgedTypeSubstCloner {
  private let state: Unmanaged<NsilClonerState>
  private let from: BridgedFunction
  private var s: NsilClonerState { state.takeUnretainedValue() }
  public init(_ from: BridgedFunction, _ to: BridgedFunction, _ subs: BridgedSubstitutionMap, _ context: BridgedContext) {
    let s = NsilClonerState(NsilInstCloner(context.native.module), to.obj)
    s.cloner.function = to.node
    s.cloner.scopes = [:]
    s.cloner.types.substitutions = subs
    state = .passRetained(s)
    self.from = from
    context.native.liveCloners += 1
  }
  public func destroy(_ context: BridgedContext) {
    state.release()
    context.native.liveCloners -= 1
  }
  public func cloneFunctionBody() { s.cloner.cloneFunction(from.node, into: s.function!.getAs(NsilFunctionNode.self)) }
  public func getClonedBasicBlock(_ b: BridgedBasicBlock) -> BridgedBasicBlock { BridgedBasicBlock(s.cloner.blocks[b.obj] ?? b.obj) }
  public func getClonedValue(_ v: BridgedValue) -> BridgedValue { BridgedValue(obj: s.cloner.mapped(v.obj)) }
}
