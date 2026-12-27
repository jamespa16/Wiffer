// The Swift side of include/swift/SIL/SILBridging.h: values, operands, locations,
// arguments, blocks, functions, globals, declaration references and tables.
// Instructions are in nsil_inst_bridge.swift, contexts in nsil_context.swift.

// MARK: - Values

public struct BridgedValue {
  public enum Kind { case SingleValueInstruction, Argument, MultipleValueInstructionResult, Undef }
  public enum Ownership: UInt8 { case Unowned, Owned, Guaranteed, None }

  public var obj: SwiftObject
  public init(obj: SwiftObject) { self.obj = obj }
  var node: NsilValueNode { obj.getAs(NsilValueNode.self) }

  public func getKind() -> Kind {
    switch node.nodeKind {
    case .singleValueInstruction, .instruction: return .SingleValueInstruction
    case .argument, .functionArgument: return .Argument
    case .multiValueResult: return .MultipleValueInstructionResult
    case .undef, .placeholder: return .Undef
    }
  }
  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(self)) }
  public func getFirstUse() -> OptionalBridgedOperand { OptionalBridgedOperand(op: node.firstUse) }
  public func getType() -> BridgedType { node.nsilValueType }
  public func getOwnership() -> Ownership { nsilOwnership(of: self) }
  public func SILUndef_getParentFunction() -> BridgedFunction {
    BridgedFunction(obj: obj.getAs(NsilOwnedValueNode.self).owner!)
  }
  public func PlaceholderValue_getParentFunction() -> BridgedFunction { SILUndef_getParentFunction() }

  /// The function around the value; nil in a global's initialiser and outside blocks.
  var function: SwiftObject? {
    let n = node
    switch n.nodeKind {
    case .singleValueInstruction, .instruction: return nsilInst(obj).function
    case .argument, .functionArgument:
      let b = nsilBlock(obj.getAs(NsilOwnedValueNode.self).owner!)
      return b.isInGlobal ? nil : b.parent
    case .multiValueResult: return nsilInst(obj.getAs(NsilOwnedValueNode.self).owner!).function
    case .undef, .placeholder: return obj.getAs(NsilOwnedValueNode.self).owner
    }
  }
}

extension NsilInstNode {
  final var function: SwiftObject? {
    guard let parent else { return nil }
    let b = nsilBlock(parent)
    return b.isInGlobal ? nil : b.parent
  }
  /// The module, for an instruction in a function or in a global's initialiser.
  final var module: NsilModule? {
    guard let parent else { return nil }
    let b = nsilBlock(parent)
    guard let p = b.parent else { return nil }
    return b.isInGlobal ? p.getAs(NsilGlobalNode.self).module : p.getAs(NsilFunctionNode.self).module
  }
}

public struct OptionalBridgedValue {
  public var obj: OptionalSwiftObject
  public init(obj: OptionalSwiftObject) { self.obj = obj }
}

/// The memory layout of an `any Value`: object and witness table.
public struct BridgeValueExistential {
  var value: BridgedValue
  var conformance: UnsafeRawPointer
}
public struct BridgedValueArray {
  let base: UnsafePointer<BridgeValueExistential>?
  let count: Int
  public init(base: UnsafePointer<BridgeValueExistential>?, count: Int) { self.base = base; self.count = count }
  var objects: [SwiftObject] {
    var r: [SwiftObject] = []
    r.reserveCapacity(count)
    for i in 0 ..< count { r.append(base![i].value.obj) }
    return r
  }
}

extension Value {
  /// The value as an instruction, for casts to instruction protocols.
  var nsilInstruction: Instruction? {
    let p = bridged.obj
    return p.getAs(NsilValueNode.self).nodeKind == .singleValueInstruction ? p.getAs(Instruction.self) : nil
  }
}

/// `case is P` on instructions and values, for instruction protocols P.
public func ~= (p: NsilProtocolPattern, i: Instruction) -> Bool { i.nsilConforms(to: p) }
public func ~= (p: NsilProtocolPattern, i: Instruction?) -> Bool { i.map { $0.nsilConforms(to: p) } ?? false }
public func ~= (p: NsilProtocolPattern, v: Value) -> Bool { v.nsilInstruction.map { $0.nsilConforms(to: p) } ?? false }
public func ~= (p: NsilProtocolPattern, v: Value?) -> Bool { v.map { p ~= $0 } ?? false }

extension Value {
  var nsilIdentity: ObjectIdentifier { ObjectIdentifier(bridged.node) }
}

/// Element descriptions in a list: blocks, functions and globals by name only. The type of the list
/// decides, when it conforms: Embedded Swift can't ask a value of a generic type what it is.
extension FormattedLikeArray {
  public static func nsilShortDescription(_ x: Element) -> String { "_" }
}
extension FormattedLikeArray where Element: CustomStringConvertible {
  public static func nsilShortDescription(_ x: Element) -> String { x.description }
}
extension FormattedLikeArray where Element: CustomStringConvertible & HasShortDescription {
  public static func nsilShortDescription(_ x: Element) -> String { x.shortDescription }
}
extension FormattedLikeArray where Element == any Value {
  public static func nsilShortDescription(_ x: Element) -> String { nsilDescribe(x.bridged) }
}

// MARK: - Operands

public struct BridgedOperand {
  public enum OperandOwnership: UInt8 {
    case NonUse, TrivialUse, InstantaneousUse, UnownedInstantaneousUse, DebugUse, ForwardingUnowned, PointerEscape
    case BitwiseEscape, Borrow, DestroyingConsume, ForwardingConsume, InteriorPointer, AnyInteriorPointer
    case GuaranteedForwarding, EndBorrow, Reborrow
  }
  let op: UnsafeMutablePointer<NsilOperand>
  init(op: UnsafeMutablePointer<NsilOperand>) { self.op = op }

  var user: NsilInstNode { nsilInst(op.pointee.user) }
  var index: Int { op - user.nsilOperands! }

  public func isTypeDependent() -> Bool {
    let u = user
    return index >= Int(u.numOperands - u.numTypeDependent)
  }
  public func isLifetimeEnding() -> Bool {
    // lib/SIL/IR/SILValue.cpp, Operand::isLifetimeEnding: a value without ownership has
    // no lifetime to end.
    nsilConstraint(getOperandOwnership()).endsLifetime && getValue().getOwnership() != .None
  }
  public func canAcceptOwnership(_ o: BridgedValue.Ownership) -> Bool { nsilCanAccept(getOperandOwnership(), o) }
  public func isDeleted() -> Bool { op.pointee.value == nil }
  public func getNextUse() -> OptionalBridgedOperand { OptionalBridgedOperand(op: op.pointee.nextUse) }
  public func getValue() -> BridgedValue { BridgedValue(obj: op.pointee.value!) }
  public func getUser() -> BridgedInstruction { BridgedInstruction(op.pointee.user) }
  public func getOperandOwnership() -> OperandOwnership { nsilOperandOwnership(self) }

  /// lib/SIL/Utils/OwnershipUtils.cpp, ForwardingOperation::replaceOwnership
  /// (visitForwardedValues): only the forwarding instructions store an ownership.
  public func changeOwnership(_ from: BridgedValue.Ownership, _ to: BridgedValue.Ownership) {
    let i = getUser()
    if user.nsilKind == .branchInst {
      let a = nsilBlock(i.successorTargets[0]).nsilArguments[index].getAs(NsilOwnedValueNode.self)
      if a.storedOwnership == from { a.storedOwnership = to }
      return
    }
    guard i.shouldBeForwarding(), i.ForwardingInst_forwardingOwnership() == from else { return }
    i.ForwardingInst_setForwardingOwnership(to)
    for s in i.successorTargets {
      for a in nsilBlock(s).nsilArguments {
        let n = a.getAs(NsilOwnedValueNode.self)
        if n.storedOwnership == from { n.storedOwnership = to }
      }
    }
  }
}

public struct OptionalBridgedOperand {
  let op: UnsafeMutablePointer<NsilOperand>?
  init(op: UnsafeMutablePointer<NsilOperand>?) { self.op = op }
  /// An instruction without operands has no base, but vendored code takes the empty slice
  /// `operands[0..<0]` of it, so the answer is then a pointer that nobody reads.
  public func advancedBy(_ i: Int) -> BridgedOperand {
    BridgedOperand(op: (op ?? UnsafeMutablePointer(bitPattern: MemoryLayout<NsilOperand>.alignment)!) + i)
  }
  public func distanceTo(_ o: BridgedOperand) -> Int { o.op - op! }
}
public struct BridgedOperandArray {
  let base: OptionalBridgedOperand
  let count: Int
}

// MARK: - Locations

public struct BridgedLocation {
  var location: NsilLocation
  init(location: NsilLocation) { self.location = location }
  /// `loc`: the client's encoding, of which 56 bits are kept.
  public init(_ loc: swift.SourceLoc, scope: NsilDebugScope? = nil) {
    location = NsilLocation()
    location.source = loc.position
    location.scope = scope.map { nsilHeader($0) }
  }
  public init() { location = NsilLocation() }

  public struct FilenameAndLocation {
    public let path: BridgedStringRef
    public let line: Int
    public let column: Int
  }

  private func with(_ change: (inout NsilLocation) -> ()) -> BridgedLocation {
    var l = location
    change(&l)
    return BridgedLocation(location: l)
  }
  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(self)) }
  public func getAutogeneratedLocation() -> BridgedLocation { with { $0.isAutoGenerated = true } }
  public func getCleanupLocation() -> BridgedLocation { with { $0.kind = .cleanup } }
  public func getPrologueLocation() -> BridgedLocation { with { $0.isInPrologue = true } }
  public func withScopeOf(_ o: BridgedLocation) -> BridgedLocation { with { $0.scope = o.location.scope } }
  public func hasValidLineNumber() -> Bool {
    location.source != 0 && (!location.isFileName || getFilenameAndLocation().line != 0)
  }
  public func isAutoGenerated() -> Bool { location.isAutoGenerated }
  public func isReturn() -> Bool { location.kind == .return }
  public func isClosureExpr() -> Bool { location.isClosure }
  public func isReturnOrThrowStatement() -> Bool { location.kind == .return }
  public func isInlined() -> Bool { getScope().scope.map { BridgedDebugScope(scope: $0).native.inlinedCallSite != nil } ?? false }
  public func isEqualTo(_ o: BridgedLocation) -> Bool { location == o.location }
  public func getSourceLocation() -> swift.SourceLoc { swift.SourceLoc(position: location.isFileName ? 0 : location.source) }
  public func getStartSourceLocation() -> swift.SourceLoc { getSourceLocation() }
  public func isFilenameAndLocation() -> Bool { location.isFileName }
  public func getFilenameAndLocation() -> FilenameAndLocation {
    guard location.isFileName, let p = UnsafeMutablePointer<BridgedSwiftObject>(bitPattern: UInt(location.source)) else {
      return FilenameAndLocation(path: BridgedStringRef(), line: 0, column: 0)
    }
    let f = p.getAs(NsilFileLocation.self)
    return FilenameAndLocation(path: f.path, line: f.line, column: f.column)
  }
  public func hasSameSourceLocation(_ o: BridgedLocation) -> Bool {
    if location.isFileName != o.location.isFileName { return false }
    if location.source == o.location.source { return true }
    if !location.isFileName { return false }
    let a = getFilenameAndLocation(), b = o.getFilenameAndLocation()
    return a.line == b.line && a.column == b.column && a.path.isSame(b.path)
  }
  public func getScope() -> OptionalBridgedDebugScope { OptionalBridgedDebugScope(scope: location.scope) }
  /// Upstream's locations can be AST nodes; ours are only positions.
  public func getDecl() -> OptionalBridgedDeclObj { OptionalBridgedDeclObj(nil) }
  public static func fromNominalTypeDecl(_ d: BridgedDeclObj) -> BridgedLocation { BridgedLocation(d.getLoc()) }
  public static func getArtificialUnreachableLocation() -> BridgedLocation {
    BridgedLocation().with { $0.kind = .artificialUnreachable; $0.isAutoGenerated = true }
  }
}

public struct OptionalBridgedDebugScope { public let scope: UnsafeMutablePointer<BridgedSwiftObject>? }
public struct BridgedDebugScope {
  public let scope: UnsafeMutablePointer<BridgedSwiftObject>
  var native: NsilDebugScope { scope.getAs(NsilDebugScope.self) }
  public func getParentScope() -> OptionalBridgedDebugScope {
    OptionalBridgedDebugScope(scope: native.parent.map { nsilHeader($0) })
  }
  public func getInlinedCallSite() -> OptionalBridgedDebugScope {
    OptionalBridgedDebugScope(scope: native.inlinedCallSite.map { nsilHeader($0) })
  }
}

// MARK: - Arguments

public struct BridgedArgument {
  public var obj: SwiftObject
  public init(obj: SwiftObject) { self.obj = obj }
  private var node: NsilOwnedValueNode { obj.getAs(NsilOwnedValueNode.self) }
  static var reborrowBit: Int { 8 }
  static var lexicalBit: Int { 9 }          // the value of `isLexical`, once overridden
  static var lexicalKnownBit: Int { 10 }
  static var closureCaptureBit: Int { 11 }
  static var noImplicitCopyBit: Int { 12 }
  static var pointerEscapeBit: Int { 13 }
  static var inferredImmutableBit: Int { 14 }

  public func getParent() -> BridgedBasicBlock { BridgedBasicBlock(node.owner!) }
  public func isReborrow() -> Bool { node.flags[BridgedArgument.reborrowBit] }
  public func setReborrow(_ b: Bool) { node.flags[BridgedArgument.reborrowBit] = b }
  public func setOwnership(_ o: BridgedValue.Ownership) { node.storedOwnership = o }
  public func FunctionArgument_isLexical() -> Bool {
    let n = node
    // A trivial value has no lifetime, whatever the argument is marked with.
    guard let f = BridgedValue(obj: obj).function, let ofType = n.nsilValueType.nsilIsLexical(BridgedFunction(obj: f)) else { return false }
    return n.flags[BridgedArgument.lexicalKnownBit] ? n.flags[BridgedArgument.lexicalBit] : ofType
  }
  /// `@noImplicitCopy`, `[_eagerMove]`, `[_lexical]`: overrides the default.
  public func nsilSetLexical(_ b: Bool) {
    node.flags[BridgedArgument.lexicalKnownBit] = true
    node.flags[BridgedArgument.lexicalBit] = b
  }
  public func FunctionArgument_isClosureCapture() -> Bool { node.flags[BridgedArgument.closureCaptureBit] }
  /// Upstream keeps these on arguments too, but its Swift passes don't ask for them.
  public var nsilNoImplicitCopy: Bool {
    get { node.flags[BridgedArgument.noImplicitCopyBit] }
    nonmutating set { node.flags[BridgedArgument.noImplicitCopyBit] = newValue }
  }
  public var nsilHasPointerEscape: Bool {
    get { node.flags[BridgedArgument.pointerEscapeBit] }
    nonmutating set { node.flags[BridgedArgument.pointerEscapeBit] = newValue }
  }
  public var nsilInferredImmutable: Bool {
    get { node.flags[BridgedArgument.inferredImmutableBit] }
    nonmutating set { node.flags[BridgedArgument.inferredImmutableBit] = newValue }
  }
  public func nsilSetClosureCapture(_ b: Bool) { node.flags[BridgedArgument.closureCaptureBit] = b }
  public func getDecl() -> OptionalBridgedDeclObj { OptionalBridgedDeclObj(node.nsilDecl) }
  public func nsilSetDecl(_ d: Decl?) { node.nsilDecl = d.map { SwiftObject($0) } }
  public func copyFlags(_ from: BridgedArgument) {
    node.flags.bits = node.flags.bits & 0xff | from.node.flags.bits & ~0xff
  }
}
public struct OptionalBridgedArgument {
  public var obj: OptionalSwiftObject
}

// MARK: - Blocks

public struct BridgedBasicBlock {
  public var obj: SwiftObject
  public init(_ obj: SwiftObject) { self.obj = obj }
  var node: NsilBlockNode { nsilBlock(obj) }
  private var module: NsilModule { getFunction().node.module }

  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(self)) }
  public func getNext() -> OptionalBridgedBasicBlock { OptionalBridgedBasicBlock(obj: node.nsilNext) }
  public func getPrevious() -> OptionalBridgedBasicBlock { OptionalBridgedBasicBlock(obj: node.nsilPrevious) }
  public func getFunction() -> BridgedFunction { BridgedFunction(obj: node.parent!) }
  public func getFirstInst() -> OptionalBridgedInstruction { OptionalBridgedInstruction(node.first) }
  public func getLastInst() -> OptionalBridgedInstruction { OptionalBridgedInstruction(node.last) }
  public func getNumArguments() -> Int { node.nsilArguments.count }
  public func getArgument(_ i: Int) -> BridgedArgument { BridgedArgument(obj: node.nsilArguments[i]) }

  public func addBlockArgument(_ type: BridgedType, _ o: BridgedValue.Ownership) -> BridgedArgument {
    insertPhiArgument(node.nsilArguments.count, type, o, OptionalBridgedDeclObj(nil))
  }
  public func insertPhiArgument(_ i: Int, _ type: BridgedType, _ o: BridgedValue.Ownership,
                                _ decl: OptionalBridgedDeclObj) -> BridgedArgument {
    BridgedArgument(obj: module.addArgument(obj, at: i, type, o, isFunctionArgument: false, decl: decl.obj))
  }
  /// The ownership follows from the convention that the function type has for the
  /// argument.
  public func addFunctionArgument(_ type: BridgedType) -> BridgedArgument {
    let f = getFunction(), i = node.nsilArguments.count
    let o = f.nsilArgumentConvention(i).map { BridgedValueOwnership_init(f, type, $0) } ?? .None
    return insertFunctionArgument(i, type, f.hasOwnership() ? o : .None, OptionalBridgedDeclObj(nil))
  }
  public func insertFunctionArgument(_ i: Int, _ type: BridgedType, _ o: BridgedValue.Ownership,
                                     _ decl: OptionalBridgedDeclObj) -> BridgedArgument {
    BridgedArgument(obj: module.addArgument(obj, at: i, type, o, isFunctionArgument: true, decl: decl.obj))
  }
  public func eraseArgument(_ i: Int) {
    let a = node.nsilArguments.remove(at: i)
    precondition(a.getAs(NsilValueNode.self).firstUse == nil, "erased argument is still used")
    module.noteDeleted(in: obj, isBlock: false)
    module.deletedValues.append(a)
  }
  /// Takes time for the moved instructions, not for those that are in `dest` already.
  public func moveAllInstructionsToBegin(_ dest: BridgedBasicBlock) {
    guard let first = node.first else { return }
    guard let old = dest.node.first else { module.moveTail(from: first, to: dest.obj); return }
    let m = module
    var i: SwiftObject? = first
    while let p = i {
      i = nsilInst(p).nsilNext
      m.removeFromBlock(p)
      m.insert(p, in: dest.obj, before: old)
    }
  }
  public func moveAllInstructionsToEnd(_ dest: BridgedBasicBlock) {
    if let first = node.first { module.moveTail(from: first, to: dest.obj) }
  }
  public func moveArgumentsTo(_ dest: BridgedBasicBlock) {
    let a = node.nsilArguments
    node.nsilArguments = []
    for x in a { x.getAs(NsilOwnedValueNode.self).owner = dest.obj }
    dest.node.nsilArguments += a
  }
  public func isDebugReconstructionBlock() -> Bool { node.isDebugReconstruction }
  public func getFirstPred() -> OptionalBridgedSuccessor { OptionalBridgedSuccessor(succ: node.firstPred) }
  public func recomputeInstructionIndices() { module.recomputeOrder(obj) }
}
public struct OptionalBridgedBasicBlock {
  public var obj: OptionalSwiftObject
  public init(obj: OptionalSwiftObject) { self.obj = obj }
}

public struct BridgedSuccessor {
  let succ: UnsafeMutablePointer<NsilSuccessor>
  init(succ: UnsafeMutablePointer<NsilSuccessor>) { self.succ = succ }
  public func getNext() -> OptionalBridgedSuccessor { OptionalBridgedSuccessor(succ: succ.pointee.next) }
  public func getTargetBlock() -> BridgedBasicBlock { BridgedBasicBlock(succ.pointee.target!) }
  public func getContainingInst() -> BridgedInstruction { BridgedInstruction(succ.pointee.terminator) }
}
public struct OptionalBridgedSuccessor {
  let succ: UnsafeMutablePointer<NsilSuccessor>?
  public func advancedBy(_ i: Int) -> BridgedSuccessor { BridgedSuccessor(succ: succ! + i) }
}
public struct BridgedSuccessorArray {
  let base: OptionalBridgedSuccessor
  let count: Int
}

// MARK: - Functions

public struct BridgedFunction {
  public enum EffectsKind: UInt8 { case ReadNone, ReadOnly, ReleaseNone, ReadWrite, Unspecified, Custom }
  public enum PerformanceConstraints: UInt8 {
    case None, NoAllocation, NoLocks, NoRuntime, NoExistentials, NoObjCBridging, ManualOwnership
  }
  public enum InlineStrategy: UInt8 { case InlineDefault, NoInline, HeuristicAlwaysInline, AlwaysInline }
  public enum ABILanguage: UInt8 { case Swift, C }
  public enum ThunkKind: UInt8 {
    case IsNotThunk, IsThunk, IsReabstractionThunk, IsSignatureOptimizedThunk, IsBackDeployedThunk
    case IsDistributedThunk, IsDistributedProxyAdapterThunk
  }
  public enum SerializedKind: UInt8 { case IsNotSerialized, IsSerialized, IsSerializedForPackage }
  public enum OptionalSourceFileKind: UInt8 { case Library, Main, SIL, Interface, MacroExpansion, DefaultArgument, None }
  public enum ParseEffectsMode: UInt8 {
    case argumentEffectsFromSource, argumentEffectsFromSIL, globalEffectsFromSIL, multipleEffectsFromSIL
  }

  public var obj: SwiftObject
  public init(obj: SwiftObject) { self.obj = obj }
  public var node: NsilFunctionNode { obj.getAs(NsilFunctionNode.self) }
  var info: NsilFunctionInfo { node.nsilType.node.function! }
  private func flag(_ f: NsilFunctionFlags) -> Bool { node.flags.contains(f) }
  private var decl: Decl? { node.nsilDeclRef?.decl }

  public func getName() -> BridgedStringRef { node.nameIdentifier.str() }
  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(self)) }
  public func getLocation() -> BridgedLocation { BridgedLocation(location: node.nsilLocation) }
  public func nsilSetLocation(_ l: BridgedLocation) { node.nsilLocation = l.location }
  /// The range of a function in its source is not known.
  public func isInSourceRange(_ l: swift.SourceLoc) -> Bool { false }
  public func isInBodySourceRange(_ l: swift.SourceLoc) -> Bool { false }
  public func getBodyEndLoc() -> swift.SourceLoc { swift.SourceLoc() }
  public func getParentModule() -> OptionalBridgedDeclObj { OptionalBridgedDeclObj(node.module.swiftModule.bridged.obj) }
  public func getSourceFileKind() -> OptionalSourceFileKind { .None }

  public func isAccessor() -> Bool { decl is AccessorDecl }
  public func getAccessorName() -> BridgedStringRef { node.nsilAccessorName }
  public func isInitializer() -> Bool {
    let k = node.nsilDeclRef?.kind
    return k == .allocator || k == .initializer
  }
  public func isDeinitializer() -> Bool {
    let k = node.nsilDeclRef?.kind
    return k == .destroyer || k == .deallocator || k == .isolatedDeallocator
  }
  /// SIL text has no declarations, but the name says it: `$s…fd`, `$s…fD`.
  public func isDestructor() -> Bool {
    if decl is DestructorDecl { return true }
    let s = getName()
    guard let n = s.data, s.count > 4 else { return false }
    return n[0] == 0x24 && n[s.count - 2] == 0x66 && n[s.count - 1] | 0x20 == 0x64
  }
  public func isImplicit() -> Bool { flag(.isImplicit) || (decl?.nsilFlags.contains(.isImplicit) ?? false) }
  public func getDeclRef() -> BridgedDeclRef {
    node.nsilDeclRef ?? BridgedDeclRef(node.module.ast.missingDecl, .function)
  }

  public func hasOwnership() -> Bool { flag(.hasOwnership) }
  public func nsilSetHasOwnership(_ b: Bool) { node.flags.set(.hasOwnership, b) }
  public func hasLoweredAddresses() -> Bool { node.module.hasLoweredAddresses }
  public func getFunctionStage() -> Int { node.nsilStage }
  public func hasOwnershipForTrivialValues() -> Bool { flag(.ownershipForTrivialValues) }
  public func setOwnershipForTrivialValues(_ b: Bool) { node.flags.set(.ownershipForTrivialValues, b) }

  // Types
  public func getLoweredFunctionType() -> BridgedCanType { node.nsilType.canonical }
  /// The "context" is that of type expansion, about opaque result types. The type is still
  /// an interface type.
  public func getLoweredFunctionTypeInContext() -> BridgedCanType { node.nsilType.canonical }
  /// The type as the function's body sees it: with archetypes, without generic parameters.
  public func nsilTypeInEnvironment() -> BridgedCanType {
    let f = node
    return f.nsilType.nsilSubstGenericArgs(f.module.ast.forwardingSubstitutions(f.signature)).canonical
  }
  public func getGenericSignature() -> BridgedGenericSignature { node.signature }
  public func getForwardingSubstitutionMap() -> BridgedSubstitutionMap {
    node.module.ast.forwardingSubstitutions(node.signature)
  }
  public func isGeneric() -> Bool { !node.signature.isNull }
  public func mapTypeIntoEnvironment(_ t: BridgedASTType) -> BridgedASTType { node.signature.mapTypeIntoEnvironment(t) }
  public func mapTypeIntoEnvironment(_ t: BridgedType) -> BridgedType {
    BridgedType(mapTypeIntoEnvironment(t.ast), isAddress: t.isAddress())
  }
  public func getNumIndirectFormalResults() -> Int {
    info.results.reduce(0) { $0 + ($1.convention == .Indirect || $1.convention == .Pack ? 1 : 0) }
  }
  public func hasIndirectErrorResult() -> Bool { info.errorResult?.convention == .Indirect }
  public func getNumSILArguments() -> Int { nsilNumIndirectResults(info, node.module.hasLoweredAddresses) + info.parameters.count }
  public func getSILArgumentType(_ i: Int) -> BridgedType {
    nsilArgumentTypes(getLoweredFunctionTypeInContext().getRawType(), node.module.hasLoweredAddresses)[i]
  }
  func nsilArgumentConvention(_ i: Int) -> BridgedArgumentConvention? {
    let n = nsilNumIndirectResults(info, node.module.hasLoweredAddresses)
    if i < n { return .Indirect_Out }
    return i - n < info.parameters.count ? info.parameters[i - n].convention : nil
  }
  public func getSILResultType() -> BridgedType {
    nsilResultType(getLoweredFunctionTypeInContext().getRawType(), node.module.hasLoweredAddresses)
  }
  public func getLoweredType(_ t: BridgedASTType, _ maximallyAbstracted: Bool) -> BridgedType {
    BridgedType(node.module.ast.lower(t, opaquePattern: maximallyAbstracted))
  }
  public func getLoweredTypeWithAbstractionPattern(_ t: BridgedCanType) -> BridgedType { getLoweredType(t.getRawType(), false) }
  public func getLoweredType(_ t: BridgedType) -> BridgedType {
    BridgedType(node.module.ast.lower(t.ast, opaquePattern: false), isAddress: t.isAddress())
  }
  public func getMethodSubstitutions(_ context: BridgedSubstitutionMap, _ selfType: BridgedCanType) -> BridgedSubstitutionMap {
    // Of the function's parameters, `context` gives the outer ones.
    let sig = node.signature, ast = node.module.ast
    if sig.isNull { return BridgedSubstitutionMap() }
    let params = sig.node.params, outer = context.replacements
    return ast.substitutionMap(sig, params.enumerated().map { i, p in
      if let t = context.lookUp(p) { return t }
      return i < outer.count ? outer[i] : p
    })
  }

  // Blocks
  public func getFirstBlock() -> OptionalBridgedBasicBlock { OptionalBridgedBasicBlock(obj: node.firstBlock) }
  public func getLastBlock() -> OptionalBridgedBasicBlock { OptionalBridgedBasicBlock(obj: node.lastBlock) }
  public func appendBlock() -> BridgedBasicBlock {
    let m = node.module, b = m.makeBlock()
    m.insertBlock(b, in: obj, after: node.lastBlock)
    return BridgedBasicBlock(b)
  }

  // Attributes
  /// Not in code that other modules may inline, which may run anywhere.
  public func isSwift51RuntimeAvailable() -> Bool { !function.isAnySerialized }
  public func isTransparent() -> Bool { flag(.isTransparent) }
  public func isAsync() -> Bool { info.isAsync }
  public func isGlobalInitFunction() -> Bool { flag(.isGlobalInit) }
  public func isGlobalInitOnceFunction() -> Bool { flag(.isGlobalInitOnce) }
  public func isDistributedAdHocSerializationRequirementWitness() -> Bool {
    decl?.nsilFlags.contains(.isDistributedAdHocWitness) ?? false
  }
  public func hasSemanticsAttr(_ name: BridgedStringRef) -> Bool { node.nsilSemanticsAttrs.contains { $0.isSame(name) } }
  public func hasUnsafeNonEscapableResult() -> Bool { flag(.hasUnsafeNonEscapableResult) }
  /// The last parameter says what `Self` is: it is the type, or an object of a class or a class's
  /// type, as `self` of a method.
  public func hasDynamicSelfMetadata() -> Bool {
    guard let p = node.nsilType.node.function?.parameters.last, !nsilIsIndirect(p.convention, true) else { return false }
    let t = p.type.getRawType()
    return (t.isMetatypeType() ? t.getInstanceTypeOfMetatype() : t).getClassOrBoundClass() != nil
  }
  public func getEffectAttribute() -> EffectsKind { node.nsilEffectAttribute }
  public func getPerformanceConstraints() -> PerformanceConstraints { node.nsilPerformanceConstraints }
  public func setIsPerformanceConstraint(_ b: Bool) { node.flags.set(.isPerformanceConstraint, b) }
  public func getInlineStrategy() -> InlineStrategy { node.nsilInlineStrategy }
  public func getSILFunctionLanguage() -> ABILanguage {
    switch info.representation {
    case .ObjCMethod, .CFunctionPointer, .Block, .COMMethod, .CXXMethod: return .C
    default: return .Swift
    }
  }
  public func getSerializedKind() -> SerializedKind { node.nsilSerialized }
  public func setIsSerialized(_ b: Bool) { node.nsilSerialized = b ? .IsSerialized : .IsNotSerialized }
  /// lib/SIL/IR/SILFunction.cpp, canBeInlinedIntoCaller.
  public func canBeInlinedIntoCaller(_ caller: SerializedKind) -> Bool {
    switch getSerializedKind() {
    case .IsNotSerialized: return caller == .IsNotSerialized
    case .IsSerializedForPackage: return caller != .IsSerialized
    case .IsSerialized: return true
    }
  }
  public func hasValidLinkageForFragileRef(_ caller: SerializedKind) -> Bool {
    if canBeInlinedIntoCaller(caller) || node.module.isSerialized { return true }
    switch getLinkage() {
    case .Public, .PublicNonABI, .Package, .PackageNonABI, .PublicExternal, .PackageExternal: return true
    default: return false
    }
  }
  public func isThunk() -> ThunkKind { node.nsilThunkKind }
  public func setThunk(_ k: ThunkKind) { node.nsilThunkKind = k }
  public func isWithoutActuallyEscapingThunk() -> Bool { flag(.isWithoutActuallyEscapingThunk) }
  public func needsStackProtection() -> Bool { flag(.needsStackProtection) }
  public func setNeedStackProtection(_ b: Bool) { node.flags.set(.needsStackProtection, b) }
  public func shouldOptimize() -> Bool { !flag(.hasOptimizeNone) && node.module.optimizes }
  public func isReferencedInModule() -> Bool { node.refCount != 0 }
  public func wasDeserializedCanonical() -> Bool { flag(.wasDeserializedCanonical) }
  public func isResilientNominalDecl(_ d: BridgedDeclObj) -> Bool {
    // A type of unknown layout must look the same: nobody may look into it.
    let n = d.getAs(NominalTypeDecl.self)
    let i = n.nsilResolve()
    return i.traits.contains(.resilient) || (!i.layoutKnown && !(n is ProtocolDecl))
  }
  public func isEffectivelyExhaustiveEnumDecl(_ d: BridgedDeclObj) -> Bool {
    let i = d.getAs(NominalTypeDecl.self).nsilResolve()
    return i.layoutKnown && !i.traits.contains(.nonExhaustive) && !i.traits.contains(.resilient)
  }
  public func getLinkage() -> BridgedLinkage { node.nsilLinkage }
  public func setLinkage(_ l: BridgedLinkage) { node.nsilLinkage = l }
  /// Also for functions that have a C name or a section, or that the runtime calls.
  public func isPossiblyUsedExternally() -> Bool {
    if flag(.markedAsUsed) || flag(.isRuntimeAccessible) || nsilHasExternalAttribute(node.nsilOtherAttributes) { return true }
    if nsilIsPossiblyUsedExternally(node.nsilLinkage, node.module.isWholeModule) { return true }
    return node.module.ast.features.contains(.Embedded) && (getName().hasPrefix("swift_") || getName().hasPrefix("_swift_"))
  }
  public func conformanceMatchesActorIsolation(_ c: BridgedConformance) -> Bool { true }
  public func isSpecialization() -> Bool { flag(.isSpecialization) }
  public func isExportedSpecialization() -> Bool { flag(.isExportedSpecialization) }
  public func specializationLevel() -> Int { node.nsilSpecializationLevel }
  public func isTrapNoReturn() -> Bool { hasSemanticsAttr(BridgedStringRef("trap_noreturn")) }
  public func isConvertPointerToPointerArgument() -> Bool {
    // $e: Embedded Swift.
    getName().isSame(BridgedStringRef("$ss30_convertPointerToPointerArgumentyq_xs01_B0RzsABR_r0_lF"))
      || getName().isSame(BridgedStringRef("$es30_convertPointerToPointerArgumentyq_xs01_B0RzsABR_r0_lF"))
  }
  public func isAddressor() -> Bool {
    let n = node.nsilAccessorName
    return n.isSame(BridgedStringRef("unsafeAddress")) || n.isSame(BridgedStringRef("unsafeMutableAddress"))
  }
  public func isLazyPropertyGetter() -> Bool {
    hasSemanticsAttr(BridgedStringRef("lazy_getter"))
  }
  public func isAutodiffVJP() -> Bool { flag(.isAutodiffVJP) }
  public func isAutodiffSubsetParametersThunk() -> Bool { flag(.isAutodiffSubsetParametersThunk) }
}
public struct OptionalBridgedFunction {
  public var obj: OptionalSwiftObject
  public init(obj: OptionalSwiftObject) { self.obj = obj }
}

extension BridgedStringRef {
  func hasPrefix(_ p: StaticString) -> Bool {
    if count < p.utf8CodeUnitCount { return false }
    for i in 0 ..< p.utf8CodeUnitCount where data![i] != p.utf8Start[i] { return false }
    return true
  }
}
/// Attributes as text, `[asmname "f"]`: other objects may use what has such a one.
private func nsilHasExternalAttribute(_ list: [BridgedStringRef]) -> Bool {
  list.contains { $0.hasPrefix("[asmname ") || $0.hasPrefix("[section ") || $0.hasPrefix("[wasmexport ") }
}

/// include/swift/SIL/SILLinkage.h, isPossiblyUsedExternally.
func nsilIsPossiblyUsedExternally(_ l: BridgedLinkage, _ wholeModule: Bool) -> Bool {
  switch l {
  case .Public, .PublicNonABI, .Package, .PackageNonABI: return true
  case .Hidden: return !wholeModule
  case .Shared, .Private, .PublicExternal, .PackageExternal, .HiddenExternal: return false
  }
}

public enum BridgedLinkage: UInt8 {
  case Public, PublicNonABI, Package, PackageNonABI, Hidden, Shared, Private
  case PublicExternal, PackageExternal, HiddenExternal
}

// MARK: Function types as the conventions see them (SILFunctionConventions)

func nsilNumIndirectResults(_ f: NsilFunctionInfo, _ loweredAddresses: Bool) -> Int {
  var n = f.results.reduce(0) { $0 + ($1.convention == .Pack || (loweredAddresses && $1.convention == .Indirect) ? 1 : 0) }
  if f.errorResult?.convention == .Indirect && loweredAddresses { n += 1 }
  return n
}

/// The types of the arguments: indirect results, the indirect error, parameters.
func nsilArgumentTypes(_ t: BridgedASTType, _ loweredAddresses: Bool) -> [BridgedType] {
  let f = t.node.function!
  func subst(_ x: BridgedCanType) -> BridgedASTType { x.getRawType().substLowered(f.patternSubstitutions) }
  var r: [BridgedType] = []
  for x in f.results where x.convention == .Pack || (loweredAddresses && x.convention == .Indirect) {
    r.append(BridgedType(subst(x.type), isAddress: true))
  }
  if loweredAddresses, let e = f.errorResult, e.convention == .Indirect {
    r.append(BridgedType(subst(e.type), isAddress: true))
  }
  for p in f.parameters {
    r.append(BridgedType(subst(p.type), isAddress: nsilIsIndirect(p.convention, loweredAddresses)))
  }
  return r
}

func nsilIsIndirect(_ c: BridgedArgumentConvention, _ loweredAddresses: Bool) -> Bool {
  switch c {
  case .Direct_Owned, .Direct_Unowned, .Direct_Guaranteed: return false
  case .Indirect_In, .Indirect_In_Guaranteed: return loweredAddresses
  default: return true
  }
}

/// The type of the value a call returns: a tuple if there are several direct results.
func nsilResultType(_ t: BridgedASTType, _ loweredAddresses: Bool) -> BridgedType {
  let f = t.node.function!
  var direct: [BridgedASTType] = []
  var isAddress = false
  for r in f.results where r.convention != .Pack && !(loweredAddresses && r.convention == .Indirect) {
    direct.append(r.type.getRawType().substLowered(f.patternSubstitutions))
    if r.convention == .Inout || (r.convention == .GuaranteedAddress && loweredAddresses) { isAddress = true }
  }
  if direct.count == 1 { return BridgedType(direct[0], isAddress: isAddress) }
  return BridgedType(t.node.context.tupleType(direct))
}

extension BridgedASTType {
  /// A generic function type applied to substitutions: no longer generic
  /// (SILFunctionType::substGenericArgs).
  func nsilSubstGenericArgs(_ subs: BridgedSubstitutionMap) -> BridgedASTType {
    guard let f = type == nil ? nil : node.function else { return self }
    if subs.isEmpty() || f.invocationSignature.isNull { return self }
    let c: NsilFunctionInfo
    if f.patternSignature.isNull {
      c = f.mapTypes { $0.substLowered(subs) }
    } else {
      c = f.copy()
      c.patternSubstitutions = f.patternSubstitutions.subst(subs)
    }
    c.invocationSignature = BridgedGenericSignature()
    c.invocationSubstitutions = BridgedSubstitutionMap()
    return node.context.silFunctionType(c)
  }
}

extension NsilASTContext {
  /// Every parameter replaced by its archetype.
  func forwardingSubstitutions(_ sig: BridgedGenericSignature) -> BridgedSubstitutionMap {
    if sig.isNull { return BridgedSubstitutionMap() }
    return substitutionMap(sig, sig.node.params.map { sig.mapTypeIntoEnvironment($0) })
  }
}

// MARK: - Global variables

public struct BridgedGlobalVar {
  public var obj: SwiftObject
  public init(_ obj: SwiftObject) { self.obj = obj }
  var node: NsilGlobalNode { obj.getAs(NsilGlobalNode.self) }
  public func getDecl() -> OptionalBridgedDeclObj { OptionalBridgedDeclObj(node.nsilDecl) }
  public func nsilSetDecl(_ d: VarDecl?) { node.nsilDecl = d.map { SwiftObject($0) } }
  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(self)) }
  public func getName() -> BridgedStringRef { node.nameIdentifier.str() }
  public func isLet() -> Bool { node.nsilIsLet }
  public func setLet(_ b: Bool) { node.nsilIsLet = b }
  public func markedAsUsed() -> Bool { node.nsilMarkedAsUsed }
  public func setMarkedAsUsed(_ b: Bool) { node.nsilMarkedAsUsed = b }
  public func getType() -> BridgedType { node.nsilType }
  public func getLinkage() -> BridgedLinkage { node.nsilLinkage }
  public func getSourceLocation() -> swift.SourceLoc { node.nsilDecl?.getAs(Decl.self).nsilLoc ?? swift.SourceLoc() }
  public func isPossiblyUsedExternally() -> Bool {
    node.nsilMarkedAsUsed || nsilHasExternalAttribute(node.nsilOtherAttributes) || nsilIsPossiblyUsedExternally(node.nsilLinkage, node.module.isWholeModule)
  }
  public func getFirstStaticInitInst() -> OptionalBridgedInstruction {
    OptionalBridgedInstruction(node.initializer.flatMap { nsilBlock($0).first })
  }
  /// lib/SIL/IR/SILGlobalVariable.cpp, isInitializedObject/canBeInitializedStatically:
  /// a fixed-size loadable or known type.
  public func canBeInitializedStatically() -> Bool {
    !node.module.ast.properties(of: node.nsilType.ast).contains(.unknownLayout)
  }
  public func mustBeInitializedStatically() -> Bool { node.nsilMustBeStatic || node.nsilIsConst }
  public func isConstValue() -> Bool { node.nsilIsConst }
}
public struct OptionalBridgedGlobalVar {
  public var obj: OptionalSwiftObject
  public init(obj: OptionalSwiftObject) { self.obj = obj }
}

// MARK: - Declaration references

/// `#Foo.bar!getter`: a declaration and which of its functions is meant.
public struct BridgedDeclRef {
  public enum Kind: UInt8 {   // include/swift/SIL/SILDeclRef.h
    case function, allocator, initializer, enumElement, destroyer, deallocator, isolatedDeallocator, globalAccessor
    case defaultArgGenerator, storedPropertyInitializer, ivarInitializer, ivarDestroyer
    case propertyWrapperBackingInitializer, propertyWrapperInitFromProjectedValue, entryPoint, asyncEntryPoint
    case propertyWrappedFieldInitAccessor
  }
  let object: SwiftObject
  public let kind: Kind
  public var isForeign = false
  /// `!default_arg.N`
  public var defaultArgIndex = 0
  /// What follows a `!jvp.SSU:<...>` or similar; empty mostly.
  public var suffix = BridgedStringRef()

  public init(_ d: Decl, _ kind: Kind) { object = SwiftObject(d); self.kind = kind }
  var decl: Decl { object.getAs(Decl.self) }

  /// Two references to different declarations also count as equal if only one of them has a
  /// full name and nothing else tells them apart: the other one comes from SIL text. Several
  /// overloads may be equal to that one.
  public func isEqualTo(_ o: BridgedDeclRef) -> Bool {
    kind == o.kind && (object == o.object || isSameButForLabels(o)) && isForeign == o.isForeign
      && defaultArgIndex == o.defaultArgIndex && suffix.isSame(o.suffix)
  }
  /// The same declaration, known by its full name.
  public func isExactly(_ o: BridgedDeclRef) -> Bool { object == o.object && !decl.nsilFullName.isEmpty && isEqualTo(o) }

  private func isSameButForLabels(_ o: BridgedDeclRef) -> Bool {
    let a = decl, b = o.decl
    return a.nsilFullName.isEmpty != b.nsilFullName.isEmpty && a.nsilNameIdentifier == b.nsilNameIdentifier
      && a.nsilParent == b.nsilParent && a.nsilInterfaceType.type == b.nsilInterfaceType.type
      && a.nsilAccessorKind.isSame(b.nsilAccessorKind)
  }
  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(self)) }
  public func getLocation() -> BridgedLocation { BridgedLocation(decl.nsilLoc) }
  public func getDecl() -> BridgedDeclObj { BridgedDeclObj(object) }
  public func asDiagnosticArgument() -> BridgedDiagnosticArgument { BridgedDiagnosticArgument(decl.nsilName) }
  public func getSourceFile() -> BridgedNullableSourceFile { BridgedNullableSourceFile(raw: nil) }
}

// Parsed source is not a part of this library.
public struct BridgedSourceFile {
  public let raw: UnsafeMutableRawPointer
  public init(raw: UnsafeMutableRawPointer) { self.raw = raw }
}
public struct BridgedNullableSourceFile { public let raw: UnsafeMutableRawPointer? }
public typealias SourceFile = BridgedSourceFile
extension BridgedSourceFile {
  public init?(bridged: BridgedNullableSourceFile) {
    guard let raw = bridged.raw else { return nil }
    self.init(raw: raw)
  }
}

// MARK: - Tables

public struct BridgedVTableEntry {
  public enum Kind: UInt8 { case Normal, Inherited, Override }
  let kind: Kind
  let nonOverridden: Bool
  let method: BridgedDeclRef
  let implementation: BridgedFunction
  public static func create(_ kind: Kind, _ nonOverridden: Bool, _ method: BridgedDeclRef,
                            _ implementation: BridgedFunction) -> BridgedVTableEntry {
    BridgedVTableEntry(kind: kind, nonOverridden: nonOverridden, method: method, implementation: implementation)
  }
  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(self)) }
  public func getKind() -> Kind { kind }
  public func isNonOverridden() -> Bool { nonOverridden }
  public func getMethodDecl() -> BridgedDeclRef { method }
  public func getImplementation() -> BridgedFunction { implementation }
}
public struct OptionalBridgedVTableEntry {
  let value: BridgedVTableEntry?
  public var hasEntry: Bool { value != nil }
  public var entry: BridgedVTableEntry { value! }
}

public struct BridgedVTable {
  public let vTable: UnsafeMutablePointer<BridgedSwiftObject>
  init(vTable: UnsafeMutablePointer<BridgedSwiftObject>) { self.vTable = vTable }
  public init(_ t: NsilVTable) { vTable = nsilHeader(t) }
  public var native: NsilVTable { vTable.getAs(NsilVTable.self) }
  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(self)) }
  public func getNumEntries() -> Int { native.entries.count }
  public func getEntry(_ i: Int) -> BridgedVTableEntry { native.entries[i] }
  public func getNumConformanceEntries() -> Int { native.conformances.count }
  public func hasConformance(_ i: Int) -> Bool { native.conformances[i].conformance != nil }
  public func getProtocol(_ i: Int) -> BridgedDeclObj { native.conformances[i].proto.bridged }
  public func getConformance(_ i: Int) -> BridgedConformance { native.conformances[i].conformance! }
  public func getClass() -> BridgedDeclObj { native.classDecl.bridged }
  public func getSpecializedClassType() -> BridgedType { native.specializedType ?? BridgedType() }
  public func lookupMethod(_ m: BridgedDeclRef) -> OptionalBridgedVTableEntry {
    OptionalBridgedVTableEntry(value: native.entries.first { $0.method.isEqualTo(m) })
  }
  public func replaceEntries(_ e: BridgedArrayRef) {
    e.withElements(ofType: BridgedVTableEntry.self) { native.replaceEntries(Array($0)) }
  }
  public func appendConformance(_ p: BridgedDeclObj) { native.conformances.append((p.getAs(ProtocolDecl.self), nil)) }
  public func appendConformance(_ c: BridgedConformance) { native.conformances.append((c.node.proto, c)) }
}
public struct OptionalBridgedVTable { public let table: UnsafeMutablePointer<BridgedSwiftObject>? }

public struct BridgedWitnessTableEntry {
  public enum Kind { case invalid, method, associatedType, associatedConformance, baseProtocol }
  enum Storage {
    case invalid
    case method(BridgedDeclRef, OptionalBridgedFunction)
    case associatedType(BridgedDeclObj, BridgedCanType)
    case associatedConformance(BridgedCanType, BridgedConformance)
    case baseProtocol(BridgedDeclObj, BridgedConformance)
  }
  let storage: Storage

  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(self)) }
  public func getKind() -> Kind {
    switch storage {
    case .invalid: return .invalid
    case .method: return .method
    case .associatedType: return .associatedType
    case .associatedConformance: return .associatedConformance
    case .baseProtocol: return .baseProtocol
    }
  }
  // As upstream, these may only be called for their own kind.
  public func getMethodRequirement() -> BridgedDeclRef {
    if case .method(let r, _) = storage { return r }
    fatalError("not a method entry")
  }
  public func getMethodWitness() -> OptionalBridgedFunction {
    if case .method(_, let f) = storage { return f }
    return OptionalBridgedFunction(obj: nil)
  }
  public func getAssociatedTypeRequirement() -> BridgedDeclObj {
    if case .associatedType(let d, _) = storage { return d }
    fatalError("not an associated type entry")
  }
  public func getAssociatedTypeWitness() -> BridgedCanType {
    if case .associatedType(_, let t) = storage { return t }
    fatalError("not an associated type entry")
  }
  public func getAssociatedConformanceRequirement() -> BridgedCanType {
    if case .associatedConformance(let t, _) = storage { return t }
    fatalError("not an associated conformance entry")
  }
  public func getAssociatedConformanceWitness() -> BridgedConformance {
    if case .associatedConformance(_, let c) = storage { return c }
    fatalError("not an associated conformance entry")
  }
  public func getBaseProtocolRequirement() -> BridgedDeclObj {
    if case .baseProtocol(let d, _) = storage { return d }
    fatalError("not a base protocol entry")
  }
  public func getBaseProtocolWitness() -> BridgedConformance {
    if case .baseProtocol(_, let c) = storage { return c }
    fatalError("not a base protocol entry")
  }
  public static func createInvalid() -> BridgedWitnessTableEntry { BridgedWitnessTableEntry(storage: .invalid) }
  public static func createMethod(_ r: BridgedDeclRef, _ w: OptionalBridgedFunction) -> BridgedWitnessTableEntry {
    BridgedWitnessTableEntry(storage: .method(r, w))
  }
  public static func createAssociatedType(_ r: BridgedDeclObj, _ w: BridgedCanType) -> BridgedWitnessTableEntry {
    BridgedWitnessTableEntry(storage: .associatedType(r, w))
  }
  public static func createAssociatedConformance(_ r: BridgedCanType, _ w: BridgedConformance) -> BridgedWitnessTableEntry {
    BridgedWitnessTableEntry(storage: .associatedConformance(r, w))
  }
  public static func createBaseProtocol(_ r: BridgedDeclObj, _ w: BridgedConformance) -> BridgedWitnessTableEntry {
    BridgedWitnessTableEntry(storage: .baseProtocol(r, w))
  }
}

public struct BridgedWitnessTable {
  public let table: UnsafeMutablePointer<BridgedSwiftObject>
  init(table: UnsafeMutablePointer<BridgedSwiftObject>) { self.table = table }
  public init(_ t: NsilWitnessTable) { table = nsilHeader(t) }
  public var native: NsilWitnessTable { table.getAs(NsilWitnessTable.self) }
  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(native)) }
  public func getNumEntries() -> Int { native.entries.count }
  public func getEntry(_ i: Int) -> BridgedWitnessTableEntry { native.entries[i] }
  public func isDeclaration() -> Bool { native.isDeclaration }
  public func isSpecialized() -> Bool { native.isSpecialized }
}
public struct OptionalBridgedWitnessTable { public let table: UnsafeMutablePointer<BridgedSwiftObject>? }
public struct BridgedDefaultWitnessTable {
  public let table: UnsafeMutablePointer<BridgedSwiftObject>
  init(table: UnsafeMutablePointer<BridgedSwiftObject>) { self.table = table }
  public init(_ t: NsilWitnessTable) { table = nsilHeader(t) }
  public var native: NsilWitnessTable { table.getAs(NsilWitnessTable.self) }
  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(native)) }
  public func getNumEntries() -> Int { native.entries.count }
  public func getEntry(_ i: Int) -> BridgedWitnessTableEntry { native.entries[i] }
}
public struct OptionalBridgedDefaultWitnessTable { public let table: UnsafeMutablePointer<BridgedSwiftObject>? }

// MARK: - Existentials in generic code
//
// Embedded Swift can't pass an `any P` to a generic parameter. These overloads take the
// existentials that the vendored code passes.

extension DefaultStringInterpolation {
  public mutating func appendInterpolation(_ v: any Value) { appendLiteral(v.description) }
  public mutating func appendInterpolation(_ a: any ApplySite) { appendLiteral(a.description) }
  public mutating func appendInterpolation(_ a: any FullApplySite) { appendLiteral(a.description) }
  // These two are values and apply sites.
  public mutating func appendInterpolation(_ a: ApplyInst) { appendLiteral(a.description) }
  public mutating func appendInterpolation(_ a: PartialApplyInst) { appendLiteral(a.description) }
}

extension MutatingContext {
  /// The protocol requires this form too: a requirement can't have a default argument.
  public func erase(instruction: Instruction) { erase(instruction: instruction, salvageDebugInfo: true) }
}

extension ObjectIdentifier {
  /// Values are class instances, but `any Value` isn't a class type to the compiler.
  @_disfavoredOverload public init(_ v: any Value) { self = v.nsilIdentity }
}
