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
  /// The signature of an opened type. `any P<T>` has `Self.A == T`, where T is an archetype of
  /// the function around it; parameters are its own.
  func map(opened g: BridgedGenericSignature) -> BridgedGenericSignature {
    if g.isNull || isIdentity { return g }
    func outer(_ t: BridgedASTType) -> BridgedASTType { ast.map(t) { $0.node.kind == .archetype ? self.map($0) : nil } }
    var changed = false
    let all = g.requirements.map { r -> NsilRequirement in
      let new: NsilRequirement
      switch r {
      case .sameType(let a, let b): new = .sameType(outer(a), outer(b))
      case .superclass(let a, let c): new = .superclass(a, outer(c))
      default: return r
      }
      if !new.isSame(r) { changed = true }
      return new
    }
    return changed ? ast.genericSignature(g.node.params, all) : g
  }
  override func map(_ s: BridgedSubstitutionMap) -> BridgedSubstitutionMap {
    if s.isEmpty() || isIdentity { return s }
    return ast.substitutionMap(s.signature, s.replacements.map { map($0) }, s.conformances.map { map($0) })
  }
}

/// Clones instructions; what is not mapped stays as it is.
final class NsilInstCloner {
  fileprivate unowned(unsafe) let module: NsilModule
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
  /// The memory of variables loses their names (mandatory inlining).
  var dropsVariables = false
  /// Inlining after the diagnostics: a copy_addr [take] of a type that has become trivial only
  /// copies. The call only read that memory, so a loop may have been allowed to initialise it
  /// once for all its rounds. (Upstream leaves the take, and its lifetime check objects to that.)
  var trivialTakesAreCopies = false
  /// The clone will be in debug reconstruction blocks or globals: no archetype definitions.
  var definesArchetypes = true
  /// Specialising: the function that is cloned. A call of itself with the same substitutions
  /// becomes a call of the clone.
  var recursive: NsilFunctionNode? = nil
  /// Calls that turned out not to return, now that the types are known. The caller has to end
  /// their blocks.
  var noReturnApplies: [SwiftObject] = []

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
      scopes![nsilHeader(y)] = module.makeScopeCopy(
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
      scopes![nsilHeader(y)] = module.makeScopeCopy(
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
      environment = BridgedGenericEnvironment(signature: types.map(opened: e.signature), id: module.ast.makeEnvironmentID(from: e.id))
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
    if let environment, let d = extra as? NsilDetailExtra {
      d.environment = environment
      // The shape is a parameter of the archetypes' own signature.
      if kind == .openPackElementInst { d.types = n.detail!.types }
    }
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
      if let function, let from = n.function?.getAs(NsilFunctionNode.self), from !== function {
        // GenericSpecializationInformation::create
        if n.specialization == nil, let s = from.specialization { m.specialization = s }
        if !function.nsilType.node.function!.isAsync, kind != .partialApplyInst,
           BridgedInstruction(c).ApplySite_getSubstitutedCalleeType().node.function!.isAsync { m.flags[NsilBit.nonAsync] = true }
      }
    default: break
    }
    if mapper != nil && kind.hasTypeDependentOperands {
      // A type parameter may be an opened archetype of the caller now.
      var mentioned = [type.ast] + (m.detail.map { $0.types + $0.loweredTypes.map { $0.ast } + $0.substitutions.replacements } ?? [])
      switch kind {
      case .applyInst, .tryApplyInst, .beginApplyInst, .partialApplyInst: mentioned += m.payloadSubstitutions.replacements
      default: break
      }
      let more = module.typeDependentOperands(mentioned).filter { !dependent.contains($0) }
      if !more.isEmpty { module.setOperands(c, operands, typeDependent: dependent + more) }
    }
    m.retainReferencedFunctions()
    if kind.category == .multiple {
      let old = n.extra!.results
      module.setResults(c, old.map { r in
        let t = r.getAs(NsilValueNode.self).nsilValueType
        return mapper?.map(t) ?? t
      })
      for (a, b) in zip(old, m.extra!.results) {
        b.getAs(NsilValueNode.self).storedOwnership = ownership(a.getAs(NsilValueNode.self).storedOwnership, b.getAs(NsilValueNode.self).nsilValueType)
        values[a] = b
      }
    }
    if kind.category == .term { module.setSuccessors(c, BridgedInstruction(p).successorTargets.map { blocks[$0] ?? $0 }) }
    if let environment { module.registerArchetype(environment, c) }
    if dropsVariables, n.nsilKind == .allocStackInst || n.nsilKind == .allocBoxInst { m.debugExtra?.variable = nil }
    if let block = n.debugExtra?.block { m.debugExtra!.block = cloneReconstruction(block) }
    if kind.category == .single { values[p] = c }
    return c
  }

  /// What a value of the type that a generic one became has.
  private func ownership(_ o: BridgedValue.Ownership, _ t: BridgedType) -> BridgedValue.Ownership {
    guard !types.isIdentity, o != .None, let function else { return o }
    return !t.isAddress() && t.isTrivial(BridgedFunction(obj: SwiftObject(function))) ? .None : o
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
    while let q = i {
      if let new = c.cloneChanged(q, into: b) { module.insert(new, in: b, before: nil) }
      i = nsilInst(q).nsilNext
    }
    return b
  }

  // MARK: Instructions that change with the types

  /// The clone; nil if none is needed: then the instruction's value is mapped, if it has one
  /// (TypeSubstCloner.h and the visitors in SILCloner.h). `block`: where the clone goes.
  private func cloneChanged(_ p: SwiftObject, into block: SwiftObject) -> SwiftObject? {
    guard !types.isIdentity, let function else { return clone(p) }
    let n = nsilInst(p), kind = n.nsilKind, f = BridgedFunction(obj: SwiftObject(function))
    var operand: SwiftObject { mapped(n.nsilOperands![0].value!) }
    func type(_ v: SwiftObject) -> BridgedType { v.getAs(NsilValueNode.self).nsilValueType }
    func isTrivial(_ v: SwiftObject) -> Bool { type(v).isTrivial(f) }
    func fold(_ v: SwiftObject) -> SwiftObject? { values[p] = v; return nil }
    /// Another instruction with the same operands, or the first of them.
    func replace(_ k: NsilInstKind, _ operands: [SwiftObject], _ t: BridgedType, _ configure: (NsilInstNode) -> () = { _ in }) -> SwiftObject {
      let c = module.makeInst(k, location(n.nsilLocation), operands: operands, type: t)
      configure(nsilInst(c))
      if k.category == .single { values[p] = c }
      return c
    }
    let trivialAccess: (NsilInstNode) -> () = { $0.flags[NsilBit.ownership] = 3 }
    switch kind {
    case .upcastInst:
      if types.map(n.nsilValueType) == type(operand) { return fold(operand) }
    case .copyValueInst, .explicitCopyValueInst, .beginBorrowInst, .borrowedFromInst:
      if isTrivial(operand) { return fold(operand) }
    case .destroyValueInst, .endLifetimeInst, .extendLifetimeInst:
      if isTrivial(operand) { return nil }
    case .uncheckedOwnershipConversionInst:
      let c = clone(p)
      if BridgedValue(obj: operand).getOwnership() == .None { nsilInst(c).storedOwnership = .None }
      return c
    case .endBorrowInst:
      // A store_borrow that has become a store is mapped to its address.
      if isTrivial(operand), type(operand).ast.node.kind != .builtinSILToken { return nil }
    case .loadInst:
      if n.flags[NsilBit.ownership] != 0, BridgedType(type(operand).ast).isTrivial(f) {
        let c = clone(p)
        nsilInst(c).flags[NsilBit.ownership] = 3
        return c
      }
    case .loadBorrowInst:
      let t = BridgedType(type(operand).ast)
      if t.isTrivial(f) { return replace(.loadInst, [operand], t, trivialAccess) }
    case .storeInst:
      if n.flags[NsilBit.ownership] != 0, isTrivial(operand) {
        let c = clone(p)
        nsilInst(c).flags[NsilBit.ownership] = 3
        return c
      }
    case .copyAddrInst:
      if trivialTakesAreCopies, n.flags[NsilBit.take], BridgedType(type(operand).ast).isTrivial(f) {
        let c = clone(p)
        nsilInst(c).flags[NsilBit.take] = false
        return c
      }
    case .storeBorrowInst:
      if isTrivial(operand) {
        let to = mapped(n.nsilOperands![1].value!)
        module.insert(replace(.storeInst, [operand, to], BridgedType(), trivialAccess), in: block, before: nil)
        return fold(to)
      }
    case .allocStackInst:
      // The loop over a pack runs once for a single type, but it is still there: what it
      // initialises is no longer known statically.
      if n.nsilValueType.ast.contains(.packExpansion), !types.map(n.nsilValueType).ast.contains(.packExpansion) {
        let c = clone(p)
        nsilInst(c).flags[NsilBit.dynamicLifetime] = true
        return c
      }
    case .tuplePackElementAddrInst, .tuplePackExtractInst:
      // `(repeat each T)` has become its only element.
      let tuple = mapped(n.nsilOperands![1].value!)
      if !type(tuple).ast.isTuple() {
        return replace(kind == .tuplePackExtractInst ? .uncheckedValueCastInst : .uncheckedAddrCastInst, [tuple], types.map(n.nsilValueType)) {
          if kind == .tuplePackExtractInst { $0.storedOwnership = BridgedValue(obj: tuple).getOwnership() }
        }
      }
    case .tupleAddrConstructorInst:
      // An empty tuple has no elements to initialise.
      func isEmpty(_ t: BridgedASTType) -> Bool { t.isTuple() && t.node.children.allSatisfy { isEmpty($0) } }
      let all = (0 ..< Int(n.numOperands - n.numTypeDependent)).map { mapped(n.nsilOperands![$0].value!) }
      let kept = all.enumerated().filter { $0.offset == 0 || !isEmpty(type($0.element).ast) }.map { $0.element }
      if kept.count == all.count { break }
      if kept.count == 1 { return nil }
      return replace(kind, kept, BridgedType()) { $0.flags[NsilBit.initialize] = n.flags[NsilBit.initialize] }
    case .witnessMethodInst:
      // The conformance of a class is its superclass's.
      let c = clone(p), d = nsilInst(c).detail!
      if let x = d.conformances.first, x.isValid(), x.isConcrete(), let t = d.types.first, t.getClassOrBoundClass() != nil {
        d.types[0] = x.getType()
      }
      return c
    case .applyInst, .tryApplyInst, .beginApplyInst, .partialApplyInst:
      let c = clone(p), m = nsilInst(c)
      let callee = n.nsilOperands![0].value!
      if let recursive, callee.getAs(NsilValueNode.self).nodeKind == .singleValueInstruction, nsilInst(callee).nsilKind == .functionRefInst,
         nsilInst(callee).payloadObject == SwiftObject(recursive), m.payloadSubstitutions.map == types.substitutions.map,
         BridgedInstruction(c).ApplySite_getSubstitutedCalleeType().type == function.nsilType.type {
        let r = module.makeInst(.functionRefInst, location(n.nsilLocation), operands: [], type: BridgedType(function.nsilType))
        nsilInst(r).setPayload(SwiftObject(function))
        nsilInst(r).retainReferencedFunctions()
        module.insert(r, in: block, before: nil)
        (m.nsilOperands! + 0).unlink()
        (m.nsilOperands! + 0).link(to: r)
        m.nsilPayload = 0
        m.applyExtra?.substitutedType = BridgedASTType(type: nil)
      }
      if kind == .applyInst, BridgedInstruction(c).ApplySite_isCalleeNoReturn(), let next = n.nsilNext, nsilInst(next).nsilKind != .unreachableInst {
        noReturnApplies.append(c)
      }
      return c
    default: break
    }
    return clone(p)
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
    // A block comes after those that dominate it, so what an instruction uses is mapped.
    for b in order {
      var i = nsilBlock(b).first
      while let p = i {
        i = nsilInst(p).nsilNext
        if leavesOut.contains(BridgedInstruction(p).kind) { continue }
        if let c = cloneChanged(p, into: blocks[b]!) { module.insert(c, in: blocks[b]!, before: nil) }
      }
    }
    return order
  }

  private func clonePhis(_ b: SwiftObject) {
    for a in nsilBlock(b).nsilArguments {
      let o = a.getAs(NsilOwnedValueNode.self)
      let new = module.addArgument(blocks[b]!, at: .max, types.map(o.nsilValueType), ownership(o.storedOwnership, types.map(o.nsilValueType)),
                                   isFunctionArgument: false, decl: o.nsilDecl)
      new.getAs(NsilValueNode.self).flags = o.flags
      values[a] = new
    }
  }

  /// SILCloner::cloneFunction: makes the entry block and its arguments if there are none. A
  /// function that refers to itself refers to its clone there, unless that is only a copy.
  func cloneFunction(_ from: NsilFunctionNode, into to: NsilFunctionNode, isCopy: Bool = false) {
    function = to
    if from !== to && !isCopy { recursive = from }
    guard let entry = from.firstBlock else { return }
    let f = SwiftObject(to)
    if to.firstBlock == nil {
      let b = module.makeBlock()
      module.insertBlock(b, in: f, after: nil)
      for a in nsilBlock(entry).nsilArguments {
        let o = a.getAs(NsilOwnedValueNode.self)
        let new = module.addArgument(b, at: .max, types.map(o.nsilValueType), ownership(o.storedOwnership, types.map(o.nsilValueType)),
                                    isFunctionArgument: true, decl: o.nsilDecl)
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
    if s.isIdentity {
      c.values.removeAll()
      // The clone takes the instruction's place.
      let n = nsilInst(new)
      if n.nsilKind.isFullApply { c.module.callLog?.made.append(n.nsilLocation) }
    }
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
