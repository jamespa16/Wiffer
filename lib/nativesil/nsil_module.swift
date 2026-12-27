// Modules, functions, global variables and tables: SILModule, SILFunction,
// SILGlobalVariable, SILVTable, SILWitnessTable.

/// A SIL module. It owns its functions, globals and tables; the AST context, which
/// can be shared, lives at least as long.
public final class NsilModule {
  public let swiftModule: ModuleDecl
  public var stage = BridgedContext.SILStage.Raw
  /// False in modules with opaque values: `alloc_stack`-free SIL before AddressLowering.
  public var hasLoweredAddresses = true
  public var isSerialized = false
  /// True where the runtime has Objective-C: any class may then be an NSError.
  public var usesObjCInterop = false
  /// Embedded and the like are features: `ast.features`.
  public var isWholeModule = true
  /// False for -Onone: no function's `shouldOptimize` is true then.
  public var optimizes = true

  var operandPool = NsilArrayPool<NsilOperand>()
  var successorPool = NsilArrayPool<NsilSuccessor>()
  /// `eraseDebugInfo` was here.
  public private(set) var lacksDebugInfo = false
  /// Set: what becomes of calls is written down.
  public var callLog: NsilCallLog? = nil
  var deleted: [SwiftObject] = []           // instructions
  var deletedValues: [SwiftObject] = []     // arguments and blocks
  /// Replaced arrays of operands.
  var deletedOperands: [(UnsafeMutablePointer<NsilOperand>, Int)] = []
  /// The functions that lost instructions or blocks since `flushDeleted`. What was found out
  /// about them can't be kept: something else will be at the same addresses.
  public private(set) var functionsWithDeleted: [SwiftObject] = []
  public internal(set) var liveInstructions = 0

  internal(set) var functionList: [SwiftObject] = []
  private var functionsByName: [swift.Identifier: SwiftObject] = [:]
  /// Without their bodies. Debug scopes of what was inlined still refer to them.
  /// They stay until the module goes, so that no later one gets the address: clients have
  /// tables by it that outlive a pass (SldLoader.defined).
  var erasedFunctions: [SwiftObject] = []
  private var erasedGlobals: [SwiftObject] = []
  var hasErasedFunctions = false
  /// nsil_aside.swift
  var asideFunctions: [SwiftObject] = [], placesInModule: [SwiftObject] = [], copiedFunctions: [SwiftObject] = []
  private(set) var globalList: [SwiftObject] = []
  private var globalsByName: [swift.Identifier: SwiftObject] = [:]
  /// How many erased instructions, arguments and blocks wait for `flushDeleted`.
  public var deletedCount: Int { deleted.count + deletedValues.count }
  /// Something waits for `flushDeleted`.
  public var hasDeleted: Bool { !deleted.isEmpty || !deletedValues.isEmpty || hasErasedFunctions }
  public private(set) var vTables: [NsilVTable] = []
  private var vTableByClass: [SwiftObject: Int] = [:]
  private var witnessTableByConformance: [UnsafeMutableRawPointer: Int] = [:]
  func vTable(of cl: SwiftObject) -> NsilVTable? {
    if let i = vTableByClass[cl] { return vTables[i] }
    vTableLoader?(cl.getAs(ClassDecl.self))
    return vTableByClass[cl].map { vTables[$0] }
  }
  /// The table for exactly this conformance.
  func witnessTable(of c: BridgedConformance) -> NsilWitnessTable? {
    guard let key = c.opaqueValue else { return nil }
    if let i = witnessTableByConformance[key], !witnessTables[i].isDeclaration { return witnessTables[i] }
    witnessTableLoader?(c)
    return witnessTableByConformance[key].map { witnessTables[$0] }
  }
  /// Asked for a table that the module doesn't have or only declares, each time: may make it.
  public var witnessTableLoader: ((BridgedConformance) -> ())? = nil
  /// Says which of several witnesses is meant whose requirements text doesn't tell apart (it
  /// leaves out argument labels). Without an answer, the call stays one through the table.
  public var overloadChooser: (([BridgedFunction]) -> BridgedFunction?)? = nil
  /// The same for the vtable of a class.
  public var vTableLoader: ((ClassDecl) -> ())? = nil
  public private(set) var witnessTables: [NsilWitnessTable] = []
  public private(set) var defaultWitnessTables: [NsilWitnessTable] = []
  public var properties: [NsilProperty] = []
  /// Deinits of move-only types (sil_moveonlydeinit), by declaration and by type.
  var deinits: [(decl: NominalTypeDecl, function: SwiftObject, isSerialized: Bool)] = []
  var specializedDeinits: [(type: BridgedType, function: SwiftObject)] = []
  /// Those that a client made, which may still use them, and the copies for cloned and inlined code.
  private var scopes: [NsilDebugScope] = [], copiedScopes: [NsilDebugScope] = []
  /// How many copies were in use when that was last found out.
  private var scopesInUse = 0
  /// `debug_step`s are erased as soon as they are made.
  public var leavesOutDebugSteps = false
  private var specializations: [NsilSpecialization] = []
  var globalTypeFunction: SwiftObject? = nil    // nsil_builder.swift
  /// The instructions that define local archetypes, by environment.
  var archetypes: [Int: SwiftObject] = [:]
  /// What the verifier found.
  public var verifierErrors: [NsilVerifierError] = []
  private var fileLocations: [NsilFileLocation] = []
  /// The last one, because stored properties are released in order and everything above
  /// may refer to the context's declarations.
  public let ast: NsilASTContext

  public init(_ ast: NsilASTContext, swiftModule: ModuleDecl) {
    self.ast = ast
    self.swiftModule = swiftModule
  }

  deinit {
    forgetDeleted()
    for f in functionList + asideFunctions + copiedFunctions { dropAll(f) }
    // Initialisers refer to functions.
    for g in globalList { freeGlobal(g) }
    for f in functionList + asideFunctions + copiedFunctions { nsilFree(f) }
    for f in erasedFunctions { nsilFree(f) }
    for g in erasedGlobals { nsilFree(g) }
    if let f = globalTypeFunction { dropAll(f); nsilFree(f) }
    for s in scopes + copiedScopes { s.parent = nil; s.inlinedCallSite = nil }
    for s in specializations { s.caller = nil }     // a long chain would be released recursively
    flushDeleted()
    operandPool.freeAll()
    successorPool.freeAll()
  }

  // MARK: Functions

  public var functions: [Function] { functionList.map { $0.getAs(Function.self) } }
  public var globals: [GlobalVariable] { globalList.map { $0.getAs(GlobalVariable.self) } }

  /// `type`: a lowered function type. Nil if the name is taken. The function goes to the end
  /// of the module, or to where `before` is.
  public func makeFunction(_ name: String, _ type: BridgedASTType, linkage: BridgedLinkage = .Hidden,
                           signature: BridgedGenericSignature = BridgedGenericSignature(),
                           hasOwnership: Bool = true, before: Function? = nil) -> Function? {
    let id = ast.identifier(name)
    if functionsByName[id] != nil || !type.isLoweredFunction() { return nil }
    let f = Function()
    f.nsilModule = Unmanaged.passUnretained(self)
    f.nameIdentifier = id
    f.nsilType = type
    f.signature = signature.isNull ? type.node.function!.invocationSignature : signature
    f.nsilLinkage = linkage
    f.flags.set(.hasOwnership, hasOwnership)
    let p = SwiftObject(f)
    insertFunction(p, at: before.flatMap { b in functionList.lastIndex(of: SwiftObject(b)) } ?? functionList.count)
    functionsByName[id] = p
    return f
  }

  func insertFunction(_ p: SwiftObject, at i: Int) {
    p.getAs(NsilFunctionNode.self).nextInModule = i < functionList.count ? functionList[i] : nil
    if i > 0 { functionList[i - 1].getAs(NsilFunctionNode.self).nextInModule = p }
    functionList.insert(p, at: i)
  }

  public func function(named name: String) -> Function? {
    functionsByName[ast.identifier(name)]?.getAs(Function.self)
  }
  func function(named name: BridgedStringRef) -> SwiftObject? { functionsByName[ast.intern(name)] }

  /// Removes a function to which nothing refers any more. False: something does.
  public func eraseFunction(_ f: Function) -> Bool {
    if f.refCount > 0 { return false }
    let p = SwiftObject(f)
    dropAll(p)
    functionsByName[f.nameIdentifier] = nil
    if let i = functionList.firstIndex(of: p) {
      // The erased function keeps its link, for iterators.
      if i > 0 { functionList[i - 1].getAs(NsilFunctionNode.self).nextInModule = f.nextInModule }
      functionList.remove(at: i)
    }
    erasedFunctions.append(p)
    hasErasedFunctions = true
    return true
  }

  /// Removes many functions at once, which may only refer to each other. Returns those to
  /// which something else still refers: they have lost their bodies, but stay.
  public func eraseFunctions(where isDead: (Function) -> Bool) -> [Function] {
    var dead: [SwiftObject] = [], kept: [SwiftObject] = [], left: [Function] = []
    for p in functionList where isDead(p.getAs(Function.self)) { dead.append(p) }
    if dead.isEmpty { return [] }
    for p in dead { dropAll(p) }
    var gone = Set<SwiftObject>()
    for p in dead {
      let f = p.getAs(NsilFunctionNode.self)
      if f.refCount > 0 { left.append(p.getAs(Function.self)); continue }
      gone.insert(p)
      functionsByName[f.nameIdentifier] = nil
      erasedFunctions.append(p)
      hasErasedFunctions = true
    }
    // As in `eraseFunction`, an erased function keeps its link.
    for p in functionList where !gone.contains(p) {
      kept.last?.getAs(NsilFunctionNode.self).nextInModule = p
      kept.append(p)
    }
    kept.last?.getAs(NsilFunctionNode.self).nextInModule = nil
    functionList = kept
    return left
  }

  /// Removes global variables to which nothing outside of them refers any more.
  public func eraseGlobals(where isDead: (GlobalVariable) -> Bool) {
    let dead = globalList.filter { isDead($0.getAs(GlobalVariable.self)) }
    if dead.isEmpty { return }
    // Their initialisers may refer to each other.
    for p in dead {
      let g = p.getAs(NsilGlobalNode.self)
      freeBlocks(g.initializer)
      g.initializer = nil
    }
    let gone = Set(dead)
    for p in dead {
      globalsByName[p.getAs(NsilGlobalNode.self).nameIdentifier] = nil
    }
    erasedGlobals += dead
    globalList.removeAll { gone.contains($0) }
    var next: SwiftObject? = nil
    for p in globalList.reversed() { p.getAs(NsilGlobalNode.self).nextInModule = next; next = p }
  }

  func noteDeleted(in block: SwiftObject?, isBlock: Bool) {
    guard let block, !nsilBlock(block).isInGlobal, let p = nsilBlock(block).parent else { return }
    let f = p.getAs(NsilFunctionNode.self)
    if !f.lostInstructions { f.lostInstructions = true; functionsWithDeleted.append(p) }
    if isBlock { f.lostBlocks = true }
  }
  func forgetDeleted() {
    for p in functionsWithDeleted {
      let f = p.getAs(NsilFunctionNode.self)
      f.lostInstructions = false
      f.lostBlocks = false
    }
    functionsWithDeleted.removeAll(keepingCapacity: true)
  }

  func dropAll(_ p: SwiftObject) {
    let f = p.getAs(NsilFunctionNode.self)
    f.clientData = nil      // may refer to the body
    freeBlocks(f.firstBlock)
    f.firstBlock = nil; f.lastBlock = nil
    for (_, u) in f.undefs { nsilFree(u) }
    f.undefs = [:]
  }

  /// Erases what is only there for a debugger: debug_value and debug_step, and the names of
  /// variables. Outside of a pass, `flushDeleted` frees the memory.
  public func eraseDebugInfo(_ f: Function) {
    lacksDebugInfo = true
    var b = f.bridged.node.firstBlock
    while let p = b {
      var i = nsilBlock(p).first
      while let q = i {
        let n = nsilInst(q)
        i = n.nsilNext
        if n.nsilKind == .debugValueInst || n.nsilKind == .debugStepInst { eraseInst(q) } else if let d = n.debugExtra { d.variable = nil }
      }
      b = nsilBlock(p).nsilNext
    }
  }
  /// Removes the function's blocks.
  public func eraseBody(_ f: Function) { dropAll(SwiftObject(f)) }

  // MARK: Globals

  public func makeGlobal(_ name: String, _ type: BridgedType, linkage: BridgedLinkage = .Hidden, isLet: Bool = false) -> GlobalVariable? {
    let id = ast.identifier(name)
    if globalsByName[id] != nil { return nil }
    let g = GlobalVariable()
    g.nsilModule = Unmanaged.passUnretained(self)
    g.nameIdentifier = id
    g.nsilType = type.getObjectType()
    g.nsilLinkage = linkage
    g.nsilIsLet = isLet
    let p = SwiftObject(g)
    globalList.last?.getAs(NsilGlobalNode.self).nextInModule = p
    globalList.append(p)
    globalsByName[id] = p
    return g
  }
  /// For a reader that has met `g` in another global's initial value before its definition.
  public func moveToEnd(_ g: GlobalVariable) {
    let p = SwiftObject(g)
    if globalList.last == p { return }
    guard let i = globalList.lastIndex(of: p) else { return }
    globalList.remove(at: i)
    globalList.append(p)
  }
  public func global(named name: String) -> GlobalVariable? {
    globalsByName[ast.identifier(name)]?.getAs(GlobalVariable.self)
  }
  func hasGlobal(named name: BridgedStringRef) -> Bool { globalsByName[ast.intern(name)] != nil }

  private func freeGlobal(_ p: SwiftObject) {
    freeBlocks(p.getAs(NsilGlobalNode.self).initializer)
    nsilFree(p)
  }

  /// The block holding a global's static initialiser; made if there is none.
  func initializerBlock(_ g: SwiftObject) -> SwiftObject {
    let n = g.getAs(NsilGlobalNode.self)
    if let b = n.initializer { return b }
    let b = makeBlock()
    nsilBlock(b).parent = g
    nsilBlock(b).isInGlobal = true
    n.initializer = b
    return b
  }

  // MARK: Tables

  public func makeVTable(_ cl: ClassDecl, specialized: BridgedType? = nil, entries: [BridgedVTableEntry]) -> NsilVTable {
    let t = NsilVTable(cl, specialized, entries, self)
    if specialized == nil { vTableByClass[SwiftObject(cl)] = vTables.count }
    vTables.append(t)
    return t
  }
  public func makeWitnessTable(_ c: BridgedConformance, linkage: BridgedLinkage = .Hidden, isDeclaration: Bool = false,
                               isSpecialized: Bool = false, entries: [BridgedWitnessTableEntry]) -> NsilWitnessTable {
    let t = NsilWitnessTable(c, nil, entries, isDeclaration, isSpecialized, linkage)
    if let p = c.opaqueValue { witnessTableByConformance[p] = witnessTables.count }
    witnessTables.last?.next = t
    witnessTables.append(t)
    return t
  }
  /// True if there were any.
  public func eraseWitnessTables(where isDead: (NsilWitnessTable) -> Bool) -> Bool {
    let dead = witnessTables.filter(isDead)
    if dead.isEmpty { return false }
    for t in dead {
      _ = t.clearMethods { _ in true }
      if let p = t.conformance.opaqueValue { witnessTableByConformance[p] = nil }
    }
    witnessTables.removeAll(where: isDead)
    for (i, t) in witnessTables.enumerated() {
      t.next = i + 1 < witnessTables.count ? witnessTables[i + 1] : nil
      if let p = t.conformance.opaqueValue { witnessTableByConformance[p] = i }
    }
    return true
  }
  public func makeDefaultWitnessTable(_ p: ProtocolDecl, linkage: BridgedLinkage = .Hidden,
                                      entries: [BridgedWitnessTableEntry]) -> NsilWitnessTable {
    let t = NsilWitnessTable(BridgedConformance(), p, entries, false, false, linkage)
    defaultWitnessTables.last?.next = t
    defaultWitnessTables.append(t)
    return t
  }
  public func setDeinit(_ d: NominalTypeDecl, _ f: Function, isSerialized: Bool = false) {
    f.refCount += 1
    deinits.append((d, SwiftObject(f), isSerialized))
    d.nsilSetDestructor()
  }

  /// `sil_moveonlydeinit $S<Int>`
  public func addSpecializedDeinit(_ t: BridgedType, _ f: Function) {
    f.refCount += 1
    specializedDeinits.append((t.getObjectType(), SwiftObject(f)))
  }

  // MARK: Debug information

  /// `sil_scope`: inside a function or another scope, possibly inlined at `inlinedAt`.
  /// False for what another module declares.
  public func declares(_ d: Decl) -> Bool {
    var top = d, steps = 0
    while let p = top.nsilParent?.getAs(Decl.self), steps < 1000 { top = p; steps += 1 }
    return !(top is ModuleDecl) || top === swiftModule
  }
  public func makeScope(loc: BridgedLocation, parent: NsilDebugScope?, function: Function?,
                        inlinedAt: NsilDebugScope? = nil) -> NsilDebugScope {
    let s = NsilDebugScope(loc.location, parent, function.map { SwiftObject($0) }, inlinedAt)
    scopes.append(s)
    return s
  }
  /// The same for cloned or inlined code: it goes when no location refers to it any more.
  public func makeScopeCopy(loc: BridgedLocation, parent: NsilDebugScope?, function: Function?, inlinedAt: NsilDebugScope?) -> NsilDebugScope {
    let s = NsilDebugScope(loc.location, parent, function.map { SwiftObject($0) }, inlinedAt)
    s.isCopy = true
    copiedScopes.append(s)
    return s
  }
  /// Frees the copies of scopes that no location refers to any more, once there are twice as many
  /// as there were in use: every inlined call has scopes of its own, and many of them go with a
  /// caller that is inlined itself. Nothing outside of the module may hold a location then.
  /// `always`: whatever their number.
  public func freeUnusedScopes(always: Bool = false) {
    if !always && copiedScopes.count < max(2 * scopesInUse, 100_000) { return }
    var work: [NsilDebugScope] = []
    func use(_ s: NsilDebugScope?) { if let s, s.isCopy, !s.isInUse { s.isInUse = true; work.append(s) } }
    func use(_ l: NsilLocation) { if let p = l.scope { use(BridgedDebugScope(scope: p).native) } }
    func use(blocks first: SwiftObject?) {
      // With the blocks that belong to a debug_value.
      var starts = first.map { [$0] } ?? []
      while var p = starts.popLast() {
        while true {
          var i = nsilBlock(p).first
          while let q = i {
            let n = nsilInst(q)
            use(n.nsilLocation)
            if let d = n.debugExtra {
              if let v = d.variable {
                if let l = v.location { use(l.location) }
                if let s = v.debugScope.scope { use(BridgedDebugScope(scope: s).native) }
              }
              if let b = d.block { starts.append(b) }
            } else if let a = n.applyExtra { for l in a.argumentLocations { use(l) } }
            i = n.nsilNext
          }
          guard let next = nsilBlock(p).nsilNext else { break }
          p = next
        }
      }
    }
    // Those that are erased but not freed, too: only then does nothing at all refer to the others.
    for list in [functionList, asideFunctions, copiedFunctions, erasedFunctions, globalTypeFunction.map { [$0] } ?? []] {
      for p in list {
        let f = p.getAs(NsilFunctionNode.self)
        use(f.nsilLocation)
        use(f.nsilScope)
        use(blocks: f.firstBlock)
      }
    }
    for list in [globalList, erasedGlobals] { for p in list { use(blocks: p.getAs(NsilGlobalNode.self).initializer) } }
    for p in deleted { use(nsilInst(p).nsilLocation) }
    while let s = work.popLast() { use(s.location); use(s.parent); use(s.inlinedCallSite) }
    // First the links: a long chain would be released recursively.
    for s in copiedScopes where !s.isInUse { s.parent = nil; s.inlinedCallSite = nil }
    copiedScopes.removeAll { !$0.isInUse }
    for s in copiedScopes { s.isInUse = false }
    scopesInUse = copiedScopes.count
  }
  public var copiedScopeCount: Int { copiedScopes.count }

  func makeSpecialization(of parent: NsilFunctionNode, _ subs: BridgedSubstitutionMap, caller: NsilSpecialization?) -> NsilSpecialization {
    let s = NsilSpecialization(parent.nameIdentifier, subs, caller)
    specializations.append(s)
    return s
  }
  /// A location given as a file, line and column (`loc "f.swift":3:7`).
  public func fileLocation(_ path: String, line: Int, column: Int, scope: NsilDebugScope? = nil) -> BridgedLocation {
    var entry: NsilFileLocation? = nil
    let p = ast.string(path)
    // Consecutive instructions mostly share a location.
    if let l = fileLocations.last, l.path.data == p.data, l.line == line, l.column == column { entry = l }
    if entry == nil {
      entry = NsilFileLocation(p, line, column)
      fileLocations.append(entry!)
    }
    var l = NsilLocation()
    l.source = UInt64(UInt(bitPattern: nsilHeader(entry!)))
    l.isFileName = true
    l.scope = scope.map { nsilHeader($0) }
    return BridgedLocation(location: l)
  }

  /// Bytes in the pools, and an estimate for the objects.
  public var allocatedBytes: Int {
    operandPool.allocated + successorPool.allocated + (liveInstructions + deleted.count) * 128
  }
}

final class NsilFileLocation {
  let path: BridgedStringRef
  let line: Int, column: Int
  init(_ p: BridgedStringRef, _ l: Int, _ c: Int) { path = p; line = l; column = c }
}

public final class NsilDebugScope {
  let location: NsilLocation
  fileprivate(set) var parent: NsilDebugScope?
  let function: SwiftObject?
  fileprivate(set) var inlinedCallSite: NsilDebugScope?
  /// `makeScopeCopy`; and only within `freeUnusedScopes`.
  fileprivate var isCopy = false, isInUse = false
  init(_ l: NsilLocation, _ p: NsilDebugScope?, _ f: SwiftObject?, _ i: NsilDebugScope?) {
    location = l; parent = p; function = f; inlinedCallSite = i
  }
  public var bridged: BridgedDebugScope { BridgedDebugScope(scope: nsilHeader(self)) }
}

/// How a function came to be specialised, or a call in it that was inlined
/// (GenericSpecializationInformation). Functions by name: they can be erased.
final class NsilSpecialization {
  let parent: swift.Identifier
  let substitutions: BridgedSubstitutionMap
  /// How the function with the call was specialised; nil if it wasn't.
  fileprivate(set) var caller: NsilSpecialization?
  init(_ p: swift.Identifier, _ s: BridgedSubstitutionMap, _ c: NsilSpecialization?) { parent = p; substitutions = s; caller = c }
}

/// What the text form writes in square brackets before a function's name, and what
/// upstream asks about the declaration behind it.
public struct NsilFunctionFlags: OptionSet {
  public let rawValue: UInt64
  public init(rawValue: UInt64) { self.rawValue = rawValue }
  private init(bit: Int) { rawValue = 1 << UInt64(bit) }
  public static let hasOwnership = NsilFunctionFlags(bit: 0)               // [ossa]
  public static let isTransparent = NsilFunctionFlags(bit: 1)
  public static let isGlobalInit = NsilFunctionFlags(bit: 2)               // [global_init]
  public static let isGlobalInitOnce = NsilFunctionFlags(bit: 3)           // [global_init_once_fn]
  public static let isExactSelfClass = NsilFunctionFlags(bit: 4)
  public static let isWithoutActuallyEscapingThunk = NsilFunctionFlags(bit: 5)
  public static let needsStackProtection = NsilFunctionFlags(bit: 6)
  public static let hasUnsafeNonEscapableResult = NsilFunctionFlags(bit: 7)
  public static let isSpecialization = NsilFunctionFlags(bit: 8)
  public static let ownershipForTrivialValues = NsilFunctionFlags(bit: 9)
  public static let wasDeserializedCanonical = NsilFunctionFlags(bit: 10)
  public static let markedAsUsed = NsilFunctionFlags(bit: 11)
  public static let isPerformanceConstraint = NsilFunctionFlags(bit: 12)
  public static let isDistributed = NsilFunctionFlags(bit: 13)
  public static let isRuntimeAccessible = NsilFunctionFlags(bit: 14)
  public static let isDynamicReplaceable = NsilFunctionFlags(bit: 15)
  public static let hasOptimizeNone = NsilFunctionFlags(bit: 16)
  public static let isExportedSpecialization = NsilFunctionFlags(bit: 17)
  public static let isImplicit = NsilFunctionFlags(bit: 18)
  public static let isAutodiffVJP = NsilFunctionFlags(bit: 20)
  public static let isAutodiffSubsetParametersThunk = NsilFunctionFlags(bit: 21)
  public static let isDebugReconstructionOnly = NsilFunctionFlags(bit: 22)

  mutating func set(_ f: NsilFunctionFlags, _ on: Bool) { if on { insert(f) } else { remove(f) } }
}

@_semantics("arc.immortal")
public class NsilFunctionNode: NsilObject {
  final var nsilModule: Unmanaged<NsilModule>! = nil
  final var nameIdentifier = swift.Identifier()
  final var firstBlock: SwiftObject? = nil
  final var lastBlock: SwiftObject? = nil
  final var nsilType = BridgedASTType(type: nil)
  final var signature = BridgedGenericSignature()
  final var nsilLinkage = BridgedLinkage.Hidden
  final var undefs: [BridgedType: SwiftObject] = [:]
  /// function_ref instructions, tables and the like that refer to it.
  final var refCount = 0
  // nsil_sets.swift
  final var newestBitfield: NsilBitfield? = nil
  final var currentBitfieldID: UInt32 = 1
  /// The number that the next block gets.
  final var blockNumbers: Int32 = 0
  /// For the client: what a pass manager keeps for each function.
  final var clientData: AnyObject? = nil
  /// Since `flushDeleted`, or since the client dropped what it knew about them.
  public final var lostInstructions = false, lostBlocks = false
  /// SILFunction's flags of the same names: set in OSSA when a pass erases a block, and when
  /// it makes an unreachable. The pass has to repair the function and reset them.
  public final var needBreakInfiniteLoops = false
  public final var needCompleteLifetimes = false
  final var nextInModule: SwiftObject? = nil
  /// nsil_aside.swift
  public internal(set) final var isSetAside = false, isCopy = false
  final var placeInModule = 0

  public final var nsilFlags: NsilFunctionFlags { get { flags } set { flags = newValue } }
  final var flags = NsilFunctionFlags()
  final var nsilLocation = NsilLocation()
  public final var nsilStage = 0
  public final var nsilEffectAttribute = BridgedFunction.EffectsKind.Unspecified
  public final var nsilPerformanceConstraints = BridgedFunction.PerformanceConstraints.None
  public final var nsilInlineStrategy = BridgedFunction.InlineStrategy.InlineDefault
  public final var nsilSerialized = BridgedFunction.SerializedKind.IsNotSerialized
  public final var nsilThunkKind = BridgedFunction.ThunkKind.IsNotThunk
  public final var nsilSemanticsAttrs: [BridgedStringRef] = []
  public final var nsilDeclRef: BridgedDeclRef? = nil
  public final var nsilAccessorName = BridgedStringRef()
  public final var nsilSpecializationLevel = 0
  final var specialization: NsilSpecialization? = nil
  /// Specialising it again and again was stopped once (hasInfiniteSpecializationLoop).
  final var hasInfiniteSpecializations = false
  public final var nsilScope: NsilDebugScope? = nil
  /// Attributes that no pass asks about, as the text writes them: `[asmname "f"]`.
  public final var nsilOtherAttributes: [BridgedStringRef] = []
  /// Only for printing. The source's names of the parameters of `signature`; empty: `τ_0_0`.
  public final var nsilParameterNames: [swift.Identifier] = []
  /// What upstream's comments say about the declaration: its actor isolation and C name.
  public final var nsilIsolation = BridgedStringRef()
  public final var nsilClangName = BridgedStringRef()
  /// The demangled symbol, if the text says it. Only for naming what a call returns.
  public final var nsilDemangledName = BridgedStringRef()
  /// `!function_entry_count(n)`
  public final var nsilEntryCount: UInt64? = nil
  /// Only something like a debug scope refers to it; the module doesn't say what it is.
  public final var nsilIsOnlyMentioned = false

  final var module: NsilModule { nsilModule.takeUnretainedValue() }
}

public class NsilGlobalNode: NsilObject {
  final var nsilModule: Unmanaged<NsilModule>! = nil
  final var nameIdentifier = swift.Identifier()
  final var nsilType = BridgedType()
  final var nsilLinkage = BridgedLinkage.Hidden
  final var nsilIsLet = false
  final var initializer: SwiftObject? = nil     // a block
  final var nextInModule: SwiftObject? = nil
  final var nsilDecl: OptionalSwiftObject = nil
  public final var nsilMarkedAsUsed = false
  public final var nsilIsConst = false
  public final var nsilMustBeStatic = false
  public final var nsilOtherAttributes: [BridgedStringRef] = []
  public final var nsilClangName = BridgedStringRef()
  public final var nsilDemangledName = BridgedStringRef()
  final var module: NsilModule { nsilModule.takeUnretainedValue() }
}

public final class NsilVTable {
  public let classDecl: ClassDecl
  public let specializedType: BridgedType?
  public fileprivate(set) var entries: [BridgedVTableEntry]
  public var conformances: [(proto: ProtocolDecl, conformance: BridgedConformance?)] = []
  public var attributes: [BridgedStringRef] = []
  init(_ c: ClassDecl, _ s: BridgedType?, _ e: [BridgedVTableEntry], _ m: NsilModule) {
    classDecl = c; specializedType = s; entries = e
    for x in e { x.getImplementation().node.refCount += 1 }
  }
  func replaceEntries(_ e: [BridgedVTableEntry]) {
    for x in e { x.getImplementation().node.refCount += 1 }
    for x in entries { x.getImplementation().node.refCount -= 1 }
    entries = e
  }
}

/// sil_property: that other modules can make key paths to a property.
public final class NsilProperty {
  public let property: Decl
  public let signature: BridgedGenericSignature
  public var attributes: [BridgedStringRef] = []
  /// How clients in other modules get at it, if they can't do as they do in this one.
  public let component: NsilKeyPathComponent?
  public init(_ d: Decl, _ s: BridgedGenericSignature, _ c: NsilKeyPathComponent? = nil) {
    property = d; signature = s; component = c
    for f in c?.functions ?? [] { f.refCount += 1 }
  }
}

public final class NsilWitnessTable {
  /// Null for a default witness table, which has `defaultProtocol`.
  public let conformance: BridgedConformance
  public let defaultProtocol: ProtocolDecl?
  public private(set) var entries: [BridgedWitnessTableEntry]
  public let isDeclaration: Bool
  public let isSpecialized: Bool
  public internal(set) var linkage: BridgedLinkage
  /// The next one in the module's list.
  unowned(unsafe) public fileprivate(set) var next: NsilWitnessTable? = nil
  /// `conditional_conformance (T: P): dependent T`: a requirement about the conforming
  /// type's parameters, and what satisfies it.
  public var conditionalConformances: [(type: BridgedASTType, conformance: BridgedConformance)] = []
  public var attributes: [BridgedStringRef] = []
  init(_ c: BridgedConformance, _ p: ProtocolDecl?, _ e: [BridgedWitnessTableEntry], _ d: Bool, _ s: Bool, _ l: BridgedLinkage) {
    conformance = c; defaultProtocol = p; entries = e; isDeclaration = d; isSpecialized = s; linkage = l
    for x in e { x.getMethodWitness().obj?.getAs(NsilFunctionNode.self).refCount += 1 }
  }
  /// Entries stay in place without their function: `method #P.f: nil`.
  public func clearMethods(where isDead: (Function) -> Bool) -> Bool {
    var changed = false
    for i in entries.indices {
      guard case .method(let m, let w) = entries[i].storage, let f = w.obj, isDead(f.getAs(Function.self)) else { continue }
      f.getAs(NsilFunctionNode.self).refCount -= 1
      entries[i] = BridgedWitnessTableEntry(storage: .method(m, OptionalBridgedFunction(obj: nil)))
      changed = true
    }
    return changed
  }
}

extension Function {
  /// The debug_values that every function comes with have been erased: limits that were set with
  /// them in mind have to be others.
  public var lacksDebugInfo: Bool { bridged.node.module.lacksDebugInfo }
}
