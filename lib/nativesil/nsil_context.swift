// Contexts: what a pass works through. NsilContext is upstream's C++ `SILContext`;
// `BridgedContext` is the struct around it that the vendored `Context` protocols use.

/// The state behind a context. A pass manager derives from this and overrides what the
/// base cannot do; wave 2 adds its analyses the same way.
public class NsilContext {
  public final let module: NsilModule
  /// The function being transformed; nil in a module pass.
  public final var function: Function?
  public final private(set) var changes: UInt8 = 0
  // nsil_sets.swift
  final var freeSlabs: [UnsafeMutableRawPointer] = []
  final var liveSlabs = 0
  final var liveCloners = 0

  public init(_ module: NsilModule, function: Function? = nil) {
    self.module = module
    self.function = function
  }
  deinit { for p in freeSlabs { p.deallocate() } }

  public final var bridged: BridgedContext { BridgedContext(native: self) }

  /// The bits of block and node sets are numbered per function, so they need one.
  final var setFunction: NsilFunctionNode {
    guard let function else { fatalError("nativesil: a set was made in a context without a function") }
    return function
  }

  /// Called for every change a pass reports.
  public func notify(_ kind: BridgedContext.NotificationKind) { changes |= kind.rawValue }
  public final func clearChanges() { changes = 0 }

  /// All stacks and cloners were given back.
  public final var isCleared: Bool { liveSlabs == 0 && liveCloners == 0 }

  public func erase(_ i: BridgedInstruction, salvageDebugInfo: Bool) {
    if salvageDebugInfo { nsilSalvageDebugInfo(i) }
    if !i.isDeleted() { module.eraseChecked(i.obj) }
  }

  /// A function of the standard library, by its Swift name. Upstream deserialises it.
  public func lookupStdlibFunction(_ name: String) -> Function? { module.function(named: name) }
  /// Makes the body of an external function available.
  public func loadFunction(_ name: String, loadCalleesRecursively: Bool) -> Function? { module.function(named: name) }

  /// Every implementation of the method is known: it can't be overridden or
  /// implemented outside the module.
  public func calleesAreStaticallyKnowable(_ method: BridgedDeclRef) -> Bool {
    // Only what this module declares (CalleeCache.cpp).
    if !module.declares(method.decl) { return false }
    switch method.decl.nsilAccess {
    case .Open: return false
    case .Private, .FilePrivate: return true
    case .Package, .Public:
      // A class elsewhere can override the initializer of an open class, open or not.
      if method.decl is ConstructorDecl, method.decl.nsilParent?.getAs(Decl.self).nsilAccess == .Open { return false }
      return module.isWholeModule
    case .Internal: return module.isWholeModule
    }
  }

  func moveFunctionBody(_ from: NsilFunctionNode, _ to: NsilFunctionNode) { module.moveBody(from, to) }

  /// A function like `from` with other parameters (SILPassManager.cpp: used for
  /// specialised closures and capture promotion).
  public func createEmptyFunction(_ name: String, _ parameters: [BridgedParameterInfo], hasSelfParam: Bool,
                                  from: Function) -> Function? {
    let c = from.nsilType.node.function!.copy()
    c.parameters = parameters.map {
      BridgedParameterInfo($0.type.getRawType().mapOutOfEnvironment().canonical, $0.convention, $0.options)
    }
    c.hasSelf = hasSelfParam
    if c.representation == .Method && !hasSelfParam { c.representation = .Thin }
    guard let f = module.makeFunction(name, module.ast.silFunctionType(c), linkage: from.nsilLinkage,
                                      signature: from.signature) else { return nil }
    f.flags = from.flags
    f.flags.remove(.isTransparent)
    f.nsilLocation = from.nsilLocation
    f.nsilScope = from.nsilScope
    f.nsilStage = from.nsilStage
    f.nsilInlineStrategy = from.nsilInlineStrategy
    f.nsilEffectAttribute = from.nsilEffectAttribute
    f.nsilPerformanceConstraints = from.nsilPerformanceConstraints
    f.nsilSerialized = from.nsilSerialized
    return f
  }
}

public struct BridgedContext {
  public enum SILStage: UInt8 { case Raw = 0, Canonical = 1, Lowered = 2 }
  public enum NotificationKind: UInt8 {
    case Instructions = 1, Calls = 2, Branches = 4, Effects = 8, FunctionTables = 16
  }

  /// A strong reference: a Builder holds a context, and may live longer than the variable
  /// that the context came from.
  public let native: NsilContext
  private var module: NsilModule { native.module }
  private var ast: NsilASTContext { native.module.ast }

  public func isTransforming(_ f: BridgedFunction) -> Bool { native.function.map { SwiftObject($0) == f.obj } ?? false }
  public func notifyChanges(_ k: NotificationKind) { native.notify(k) }
  public func hasChangeNotification(_ k: NotificationKind) -> Bool { native.changes & k.rawValue != 0 }
  public func getModuleDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(module)) }
  public func getStageFloor() -> SILStage { module.stage }
  public func moduleIsSerialized() -> Bool { module.isSerialized }
  public func usesOpaqueValues() -> Bool { !module.hasLoweredAddresses }
  public func getCurrentModuleContext() -> BridgedDeclObj { module.swiftModule.bridged }

  // Lookup
  private func optional(_ f: Function?) -> OptionalBridgedFunction { OptionalBridgedFunction(obj: f.map { SwiftObject($0) }) }
  public func lookupFunction(_ name: BridgedStringRef) -> OptionalBridgedFunction {
    OptionalBridgedFunction(obj: module.function(named: name))
  }
  public func loadFunction(_ f: BridgedFunction, _ recursively: Bool) {
    _ = native.loadFunction(String(f.getName()), loadCalleesRecursively: recursively)
  }
  public func loadFunction(_ name: BridgedStringRef, _ recursively: Bool) -> OptionalBridgedFunction {
    optional(native.loadFunction(String(name), loadCalleesRecursively: recursively))
  }
  public func lookupStdlibFunction(_ name: BridgedStringRef) -> OptionalBridgedFunction {
    optional(native.lookupStdlibFunction(String(name)))
  }
  public func lookupVTable(_ d: BridgedDeclObj) -> OptionalBridgedVTable {
    OptionalBridgedVTable(table: module.vTable(of: d.obj).map { nsilHeader($0) })
  }
  public func lookupSpecializedVTable(_ t: BridgedType) -> OptionalBridgedVTable {
    let o = t.getObjectType()
    return OptionalBridgedVTable(table: module.vTables.first { $0.specializedType == o }.map { nsilHeader($0) })
  }
  public func lookupWitnessTable(_ c: BridgedConformance) -> OptionalBridgedWitnessTable {
    guard c.isConcrete() else { return OptionalBridgedWitnessTable(table: nil) }
    return OptionalBridgedWitnessTable(table: module.witnessTable(of: c).map { nsilHeader($0) })
  }
  public func lookUpNominalDeinitFunction(_ d: BridgedDeclObj) -> OptionalBridgedFunction {
    OptionalBridgedFunction(obj: module.deinits.first { $0.decl.bridged.obj == d.obj }?.function)
  }
  public func lookUpSpecializedDeinitFunction(_ t: BridgedType) -> OptionalBridgedFunction {
    let o = t.getObjectType()
    return OptionalBridgedFunction(obj: module.specializedDeinits.first { $0.type == o }?.function)
  }
  public func addSpecializedDeinit(_ t: BridgedType, _ f: BridgedFunction) {
    f.node.refCount += 1
    module.specializedDeinits.append((t.getObjectType(), f.obj))
  }
  public func substOpaqueTypesWithUnderlyingTypes(_ c: BridgedConformance) -> BridgedConformance { c }
  public func calleesAreStaticallyKnowable(_ m: BridgedDeclRef) -> Bool { native.calleesAreStaticallyKnowable(m) }

  // Types
  public func getContextSubstitutionMap(_ t: BridgedType) -> BridgedSubstitutionMap { t.ast.getContextSubstitutionMap() }
  public func getBuiltinIntegerType(_ width: Int) -> BridgedType { BridgedType(ast.builtinInteger(width: width)) }
  public func getBuiltinWordType() -> BridgedType { BridgedType(ast.builtinType(.builtinWord)) }
  public func getTupleType(_ e: BridgedArrayRef) -> BridgedASTType {
    e.withElements(ofType: BridgedASTType.self) { ast.tupleType(Array($0)) }
  }
  public func getTupleTypeWithLabels(_ e: BridgedArrayRef, _ labels: BridgedArrayRef) -> BridgedASTType {
    let types = e.withElements(ofType: BridgedASTType.self) { Array($0) }
    let names = labels.withElements(ofType: swift.Identifier.self) { Array($0) }
    return ast.tupleType(types, labels: names)
  }
  public func getSwiftArrayDecl() -> BridgedDeclObj { ast.stdlibStruct("Array").bridged }
  public func getSwiftIntDecl() -> BridgedDeclObj { ast.stdlibStruct("Int").bridged }
  public func getSwiftInt64Decl() -> BridgedDeclObj { ast.stdlibStruct("Int64").bridged }
  public func getSwiftInt32Decl() -> BridgedDeclObj { ast.stdlibStruct("Int32").bridged }
  public func getSwiftInt16Decl() -> BridgedDeclObj { ast.stdlibStruct("Int16").bridged }
  public func getSwiftInt8Decl() -> BridgedDeclObj { ast.stdlibStruct("Int8").bridged }
  public func getSwiftUIntDecl() -> BridgedDeclObj { ast.stdlibStruct("UInt").bridged }
  public func getSwiftUInt64Decl() -> BridgedDeclObj { ast.stdlibStruct("UInt64").bridged }
  public func getSwiftUInt32Decl() -> BridgedDeclObj { ast.stdlibStruct("UInt32").bridged }
  public func getSwiftUInt16Decl() -> BridgedDeclObj { ast.stdlibStruct("UInt16").bridged }
  public func getSwiftUInt8Decl() -> BridgedDeclObj { ast.stdlibStruct("UInt8").bridged }
  public func getSwiftStringDecl() -> BridgedDeclObj { ast.stdlibStruct("String").bridged }
  public func getSwiftMutableSpanDecl() -> BridgedDeclObj { ast.stdlibStruct("MutableSpan").bridged }

  public func getSILUndef(_ t: BridgedType) -> BridgedValue { BridgedValue(obj: nsilUndef(native.setFunction, t)) }

  // Making and changing things
  public func createGlobalVariable(_ name: BridgedStringRef, _ type: BridgedType, _ linkage: BridgedLinkage,
                                   _ isLet: Bool, _ markedAsUsed: Bool) -> BridgedGlobalVar {
    var unique = String(name), n = 0
    var g = module.makeGlobal(unique, type, linkage: linkage, isLet: isLet)
    while g == nil {
      n += 1
      unique = String(name) + "_" + String(n)
      g = module.makeGlobal(unique, type, linkage: linkage, isLet: isLet)
    }
    g!.nsilMarkedAsUsed = markedAsUsed
    return BridgedGlobalVar(SwiftObject(g!))
  }
  public func createSpecializedWitnessTable(_ linkage: BridgedLinkage, _ serialized: Bool, _ c: BridgedConformance,
                                            _ entries: BridgedArrayRef) -> BridgedWitnessTable {
    entries.withElements(ofType: BridgedWitnessTableEntry.self) {
      BridgedWitnessTable(module.makeWitnessTable(c, linkage: linkage, isSpecialized: true, entries: Array($0)))
    }
  }
  public func createSpecializedVTable(_ t: BridgedType, _ serialized: Bool, _ entries: BridgedArrayRef) -> BridgedVTable {
    entries.withElements(ofType: BridgedVTableEntry.self) {
      BridgedVTable(module.makeVTable(t.ast.getNominalDecl().obj!.getAs(ClassDecl.self), specialized: t.getObjectType(),
                                      entries: Array($0)))
    }
  }
  public func createEmptyFunction(_ name: BridgedStringRef, _ params: UnsafePointer<BridgedParameterInfo>?, _ count: Int,
                                  _ hasSelfParam: Bool, _ from: BridgedFunction) -> BridgedFunction {
    let p = (0 ..< count).map { params![$0] }
    guard let f = native.createEmptyFunction(String(name), p, hasSelfParam: hasSelfParam, from: from.function) else {
      fatalError("nativesil: there is a function of this name already")
    }
    return BridgedFunction(obj: SwiftObject(f))
  }
  public func moveFunctionBody(_ from: BridgedFunction, _ to: BridgedFunction) {
    native.moveFunctionBody(from.node, to.node)
  }
  public func splitBlockBefore(_ i: BridgedInstruction) -> BridgedBasicBlock {
    let new = createBlockAfter(i.getParent())
    module.moveTail(from: i.obj, to: new.obj)
    return new
  }
  public func splitBlockAfter(_ i: BridgedInstruction) -> BridgedBasicBlock {
    let new = createBlockAfter(i.getParent())
    if let n = i.node.nsilNext { module.moveTail(from: n, to: new.obj) }
    return new
  }
  public func createBlockAfter(_ b: BridgedBasicBlock) -> BridgedBasicBlock {
    let new = module.makeBlock()
    module.insertBlock(new, in: b.getFunction().obj, after: b.obj)
    return BridgedBasicBlock(new)
  }
  public func appendBlock(_ f: BridgedFunction) -> BridgedBasicBlock { f.appendBlock() }
  public func eraseInstruction(_ i: BridgedInstruction, _ salvageDebugInfo: Bool) {
    native.erase(i, salvageDebugInfo: salvageDebugInfo)
  }
  /// Around the erasure of a block's instructions one by one: nothing reaches the block.
  public func erasesUnreachable(_ on: Bool) { module.callLog?.blocksInErasure += on ? 1 : -1 }
  public func eraseBlock(_ b: BridgedBasicBlock) {
    let f = b.getFunction()
    if f.hasOwnership() { f.obj.getAs(NsilFunctionNode.self).needBreakInfiniteLoops = true }
    module.eraseBlock(b.obj)
  }
  public static func moveInstructionBefore(_ i: BridgedInstruction, _ before: BridgedInstruction) {
    before.node.module!.move(i.obj, before: before.obj)
  }
  public static func copyInstructionBefore(_ i: BridgedInstruction, _ before: BridgedInstruction) {
    let m = before.node.module!, c = m.copyInst(i.obj)
    m.insert(c, in: before.node.parent!, before: before.obj)
  }
  public static func salvageDebugInfo(_ i: BridgedInstruction) { nsilSalvageDebugInfo(i) }
}

/// The function's undef of a type.
func nsilUndef(_ f: NsilFunctionNode, _ t: BridgedType) -> SwiftObject {
  if let u = f.undefs[t] { return u }
  let u = Undef()
  u.nodeKind = .undef
  u.owner = SwiftObject(f)
  u.nsilValueType = t
  let p = SwiftObject(u)
  f.undefs[t] = p
  return p
}

extension NsilModule {
  /// Erases an instruction whose results nothing uses.
  func eraseChecked(_ p: SwiftObject) {
    let n = nsilInst(p)
    precondition(n.firstUse == nil, "nativesil: an erased instruction is still used")
    for r in n.extra?.results ?? [] {
      precondition(r.getAs(NsilValueNode.self).firstUse == nil, "nativesil: an erased instruction is still used")
    }
    eraseInst(p)
  }

  func moveBody(_ from: NsilFunctionNode, _ to: NsilFunctionNode) {
    precondition(to.firstBlock == nil, "nativesil: the function has a body already")
    to.firstBlock = from.firstBlock
    to.lastBlock = from.lastBlock
    from.firstBlock = nil
    from.lastBlock = nil
    // What sets of `from` left in the nodes must not count for new sets of `to`.
    to.currentBitfieldID = max(to.currentBitfieldID, from.currentBitfieldID)
    let owner = SwiftObject(to)
    var b = to.firstBlock
    while let p = b {
      nsilBlock(p).parent = owner
      nsilBlock(p).nsilNumber = to.blockNumbers
      to.blockNumbers += 1
      b = nsilBlock(p).nsilNext
    }
    // Undefs belong to the function that has the uses.
    let undefs = from.undefs
    from.undefs = [:]
    for (t, u) in undefs {
      if let mine = to.undefs[t] {
        while let use = u.getAs(NsilValueNode.self).firstUse { use.unlink(); use.link(to: mine) }
        deletedValues.append(u)
      } else {
        u.getAs(NsilOwnedValueNode.self).owner = owner
        to.undefs[t] = u
      }
    }
  }

  /// A copy with the same operands and successors, in no block.
  func copyInst(_ p: SwiftObject) -> SwiftObject {
    let c = NsilInstCloner(self)
    return c.clone(p)
  }

  /// The value that defines a local archetype: the open_* instruction.
  func registerArchetype(_ env: BridgedGenericEnvironment, _ p: SwiftObject) { archetypes[env.id] = p }

  /// The type-dependent operands for the types an instruction mentions
  /// (lib/SIL/IR/SILInstructions.cpp, TypeDependentOperandCollector).
  /// `f`: the function, whose last argument is the metadata that `@dynamic_self` types need.
  func typeDependentOperands(_ types: [BridgedASTType], in f: NsilFunctionNode? = nil) -> [SwiftObject] {
    var r: [SwiftObject] = []
    if let f, types.contains(where: { $0.type != nil && $0.hasDynamicSelf() }), let b = f.firstBlock, let last = nsilBlock(b).nsilArguments.last {
      return typeDependentOperands(types) + [last]
    }
    if archetypes.isEmpty { return r }
    for t in types where t.type != nil && t.hasLocalArchetype() {
      ast.forEachLeaf(t) { x in
        let n = x.node
        guard x.hasLocalArchetype(), n.kind == .archetype, let p = self.archetypes[n.b], !r.contains(p) else { return }
        r.append(p)
      }
    }
    return r
  }
}

// MARK: - Small things from the bridging header

/// Which kind of IR check failed, and where.
public struct NsilVerifierError {
  public let message: String
  public let location: String
}

public struct BridgedVerifier {
  /// Upstream prints and aborts; here the errors are collected in the module.
  private static func report(_ m: BridgedStringRef, _ module: NsilModule?, _ at: String) {
    module?.verifierErrors.append(NsilVerifierError(message: String(m), location: at))
  }
  public static func verifierError(_ m: BridgedStringRef, _ at: BridgedInstruction) {
    report(m, at.node.module, nsilDescribe(at))
  }
  public static func verifierError(_ m: BridgedStringRef, _ at: BridgedArgument) {
    report(m, at.getParent().getFunction().node.module, nsilDescribe(BridgedValue(obj: at.obj)))
  }
  public static func verifierError(_ m: BridgedStringRef, _ at: BridgedValue) {
    report(m, at.function?.getAs(NsilFunctionNode.self).module, nsilDescribe(at))
  }
}

/// `Function.nsilEffectFunctions` (Function.swift): how native code asks for the
/// effects that Swift code keeps in a function. Upstream registers these with C++.
struct NsilEffectFunctions {
  typealias Transfer = (BridgedFunction, UnsafeMutableRawPointer, Int) -> ()
  let initialize: Transfer, destroy: Transfer
  let write: (BridgedFunction, BridgedOStream, Int) -> ()
  let parse: (BridgedFunction, BridgedStringRef, BridgedFunction.ParseEffectsMode, Int, BridgedArrayRef) -> BridgedFunction.ParsingError
  let copy: (BridgedFunction, BridgedFunction) -> Int
  let info: (BridgedFunction, Int) -> BridgedFunction.EffectInfo
  let memBehavior: (BridgedFunction, Bool) -> BridgedMemoryBehavior
  let hasComputedSideEffects: (BridgedFunction) -> Bool
  let argumentMayRead: (BridgedFunction, BridgedOperand, BridgedValue) -> Bool
  let argumentMayWrite: (BridgedFunction, BridgedOperand, BridgedValue) -> Bool
  let isDeinitBarrier: (BridgedFunction) -> Bool

  init(_ initialize: @escaping Transfer, _ destroy: @escaping Transfer,
       _ write: @escaping (BridgedFunction, BridgedOStream, Int) -> (),
       _ parse: @escaping (BridgedFunction, BridgedStringRef, BridgedFunction.ParseEffectsMode, Int, BridgedArrayRef) -> BridgedFunction.ParsingError,
       _ copy: @escaping (BridgedFunction, BridgedFunction) -> Int,
       _ info: @escaping (BridgedFunction, Int) -> BridgedFunction.EffectInfo,
       _ memBehavior: @escaping (BridgedFunction, Bool) -> BridgedMemoryBehavior,
       _ hasComputedSideEffects: @escaping (BridgedFunction) -> Bool,
       _ argumentMayRead: @escaping (BridgedFunction, BridgedOperand, BridgedValue) -> Bool,
       _ argumentMayWrite: @escaping (BridgedFunction, BridgedOperand, BridgedValue) -> Bool,
       _ isDeinitBarrier: @escaping (BridgedFunction) -> Bool) {
    self.initialize = initialize; self.destroy = destroy; self.write = write; self.parse = parse
    self.copy = copy; self.info = info; self.memBehavior = memBehavior
    self.hasComputedSideEffects = hasComputedSideEffects; self.argumentMayRead = argumentMayRead
    self.argumentMayWrite = argumentMayWrite; self.isDeinitBarrier = isDeinitBarrier
  }
}

extension BridgedFunction {
  public struct ParsingError {
    public let message: UnsafePointer<UInt8>?
    public let position: Int
    public init(message: UnsafePointer<UInt8>?, position: Int) { self.message = message; self.position = position }
  }
  public struct EffectInfo {
    public let argumentIndex: Int
    public let isDerived: Bool
    public let isEmpty: Bool
    public let isValid: Bool
    public init(argumentIndex: Int, isDerived: Bool, isEmpty: Bool, isValid: Bool) {
      self.argumentIndex = argumentIndex; self.isDerived = isDerived; self.isEmpty = isEmpty; self.isValid = isValid
    }
  }
}

public enum BridgedMemoryBehavior: UInt8 { case None, MayRead, MayWrite, MayReadWrite, MayHaveSideEffects }

/// Upstream evaluates with ConstExpr.cpp. This finds the values that are visibly
/// constant: literals, aggregates of constants and pure builtins of constants.
public struct BridgedConstExprFunctionState {
  public static func create() -> BridgedConstExprFunctionState { BridgedConstExprFunctionState() }
  public func isConstantValue(_ v: BridgedValue) -> Bool {
    var work = [v.obj], seen: Set<SwiftObject> = []
    while let p = work.popLast() {
      if !seen.insert(p).inserted { continue }
      if seen.count > 1024 || p.getAs(NsilValueNode.self).nodeKind != .singleValueInstruction { return false }
      let i = BridgedInstruction(p)
      switch i.kind {
      case .integerLiteralInst, .floatLiteralInst, .stringLiteralInst, .functionRefInst, .metatypeInst: continue
      case .structInst, .tupleInst, .enumInst, .structExtractInst, .tupleExtractInst: break
      case .builtinInst: if nsilMemoryBehavior(i) != .None { return false }
      default: return false
      }
      for k in 0 ..< Int(i.node.numOperands) { work.append(i.operand(k).obj) }
    }
    return true
  }
  public func deinitialize() {}
}

/// Arguments of an in-IR test (`specify_test`), made by the client.
public final class NsilTestArguments {
  public enum Argument {
    case string(BridgedStringRef), bool(Bool), int(Int), operand(Operand), value(Value), instruction(Instruction)
    case block(BasicBlock), function(Function)
  }
  private var arguments: [Argument]
  private var next = 0
  public init(_ a: [Argument]) { arguments = a }
  var hasUntaken: Bool { next < arguments.count }
  func take() -> Argument {
    precondition(next < arguments.count, "nativesil: the test takes more arguments than it got")
    next += 1
    return arguments[next - 1]
  }
}

public struct BridgedTestArguments {
  let queue: Unmanaged<NsilTestArguments>
  public init(_ a: NsilTestArguments) { queue = .passUnretained(a) }
  private func take() -> NsilTestArguments.Argument { queue.takeUnretainedValue().take() }
  private func wrong() -> Never { fatalError("nativesil: the test argument has another type") }
  public func hasUntaken() -> Bool { queue.takeUnretainedValue().hasUntaken }
  public func takeString() -> BridgedStringRef { if case .string(let s) = take() { return s }; wrong() }
  public func takeBool() -> Bool { if case .bool(let b) = take() { return b }; wrong() }
  public func takeInt() -> Int { if case .int(let i) = take() { return i }; wrong() }
  public func takeOperand() -> BridgedOperand { if case .operand(let o) = take() { return o.bridged }; wrong() }
  public func takeValue() -> BridgedValue { if case .value(let v) = take() { return v.bridged }; wrong() }
  public func takeInstruction() -> BridgedInstruction { if case .instruction(let i) = take() { return i.bridged }; wrong() }
  public func takeArgument() -> BridgedArgument {
    if case .value(let v) = take(), v.bridged.getKind() == .Argument { return BridgedArgument(obj: v.bridged.obj) }
    wrong()
  }
  public func takeBlock() -> BridgedBasicBlock { if case .block(let b) = take() { return b.bridged }; wrong() }
  public func takeFunction() -> BridgedFunction { if case .function(let f) = take() { return f.bridged }; wrong() }
}

/// A context for code that works on one function without a pass manager.
public struct NsilPassContext: MutatingContext {
  public let _bridged: BridgedContext
  public let notifyInstructionChanged: (Instruction) -> ()
  public init(_ c: NsilContext, notifyInstructionChanged: @escaping (Instruction) -> () = { _ in }) {
    _bridged = c.bridged
    self.notifyInstructionChanged = notifyInstructionChanged
  }
}
