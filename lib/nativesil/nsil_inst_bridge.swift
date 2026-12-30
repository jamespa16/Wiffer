// The Swift side of BridgedInstruction (include/swift/SIL/SILBridging.h): what each
// kind of instruction stores, and the accessors of the vendored classes.
//
// Where a kind keeps its data:
//   flags     bits 8 and up: booleans and small enums (NsilBit)
//   payload   one word: a function, global or declaration, an integer, interned text,
//             a substitution map
//   small     a field or case index, or the length of the text
//   extra     everything else: NsilApplyExtra, NsilDebugExtra, NsilDetailExtra

/// Bit positions in `flags`, by instruction. A pair is (position, width).
enum NsilBit {
  static var dynamicLifetime: Int { 8 }         // alloc_stack, alloc_box
  static var lexical: Int { 9 }                 // alloc_stack
  static var fromVarDecl: Int { 10 }            // alloc_stack, begin_borrow, move_value
  static var moveable: Int { 11 }               // alloc_stack, alloc_box, debug_value
  static var stackNotNested: Int { 12 }         // alloc_stack
  static var reflection: Int { 12 }             // alloc_box
  static var inferredImmutable: Int { 13 }      // alloc_box
  static var deref: Int { 8 }                   // debug_value: op_deref
  static var trace: Int { 9 }                   // debug_value
  static var objc: Int { 8 }                    // alloc_ref, alloc_ref_dynamic
  static var onStack: Int { 9 }                 // alloc_ref, alloc_ref_dynamic, partial_apply
  static var bare: Int { 10 }                   // alloc_ref, global_value
  static var notNested: Int { 11 }              // alloc_ref, partial_apply, alloc_pack_metadata
  static var exactType: Int { 12 }              // alloc_ref_dynamic
  static var unknownIsolation: Int { 10 }       // partial_apply
  static var nonThrowing: Int { 8 }             // apply, begin_apply
  static var nonAsync: Int { 9 }                // apply, begin_apply, try_apply
  static var isLexical: Int { 8 }               // begin_borrow, move_value
  static var pointerEscape: Int { 9 }           // begin_borrow, move_value
  static var allowDiagnostics: Int { 11 }       // move_value
  static var isFixed: Int { 12 }                // begin_borrow
  static var ownership: (at: Int, width: Int) { (8, 2) }  // load, store, assign
  static var unchecked: Int { 8 }               // load_borrow
  static var strict: Int { 8 }                  // pointer_to_address
  static var invariant: Int { 9 }               // pointer_to_address
  static var stackProtection: Int { 8 }         // address_to_pointer, index_addr
  static var projection: Int { 9 }              // index_addr
  static var immortal: Int { 8 }                // raw_pointer_to_ref
  static var immutable: Int { 8 }               // open_existential_addr, ref_element_addr, ref_tail_addr
  static var keepUnique: Int { 8 }              // end_cow_mutation; begin_cow_mutation: native
  static var deadEnd: Int { 8 }                 // destroy_value, dealloc_box
  static var take: Int { 8 }                    // copy_addr, explicit_copy_addr
  static var initialize: Int { 9 }              // copy_addr, explicit_copy_addr, tuple_addr_constructor
  static var dependence: (at: Int, width: Int) { (8, 2) }
  static var accessKind: (at: Int, width: Int) { (8, 2) }
  static var enforcement: (at: Int, width: Int) { (10, 3) }
  static var noNestedConflict: Int { 13 }
  static var fromBuiltin: Int { 14 }
  static var unresolved: Int { 15 }             // begin_access, begin_apply: raw SIL only
  static var aborting: Int { 8 }                // end_access, end_unpaired_access
  static var kind: (at: Int, width: Int) { (8, 4) }  // mark_uninitialized, convert_function, diagnose, ...
  static var checkStrict: Int { 12 }            // mark_unresolved_non_copyable_value
  static var castOptions: (at: Int, width: Int) { (8, 8) }
  static var consumption: (at: Int, width: Int) { (16, 3) }
  static var castIsCopy: Int { 19 }
  static var lifetimeGuaranteed: Int { 8 }      // convert_escape_to_noescape
  static var hasDefault: Int { 8 }              // switch_enum, select_enum and the _addr forms
  static var encoding: (at: Int, width: Int) { (8, 3) }   // string_literal
  static var builtinID: (at: Int, width: Int) { (8, 10) } // builtin
}

extension NsilNodeFlags {
  subscript(_ f: (at: Int, width: Int)) -> Int {
    get { self[at: f.at, width: f.width] }
    set { self[at: f.at, width: f.width] = newValue }
  }
}

// MARK: - Extras

/// Full and partial applies, if the substituted callee type differs from the callee's
/// type or there is something else to remember.
final class NsilApplyExtra: NsilInstExtra {
  var substitutedType = BridgedASTType(type: nil)
  var specialization: UnsafeRawPointer? = nil
  var argumentLocations: [NsilLocation] = []
}

/// Instructions that describe a source variable.
final class NsilDebugExtra: NsilInstExtra {
  var variable: BridgedSILDebugVariable? = nil
  /// debug_value: the block that computes the variable from the operands.
  var block: SwiftObject? = nil
}

final class NsilDetailExtra: NsilInstExtra {
  /// Formal source and target types of casts; the type of existentials' content;
  /// the lookup type of witness_method; the pack type of pack instructions.
  var types: [BridgedASTType] = []
  /// Tail-allocated types of alloc_ref; bound types; the target of address casts.
  var loweredTypes: [BridgedType] = []
  /// Case indices of switch_enum and select_enum, without the default.
  var indices: [Int] = []
  var conformances: [BridgedConformance] = []
  var member: BridgedDeclRef? = nil
  var substitutions = BridgedSubstitutionMap()
  var environment: BridgedGenericEnvironment? = nil
  /// Integer and float literals wider than 64 bits, least significant word first.
  var words: [UInt] = []
  /// keypath: the functions each component refers to. Empty and `hasPattern` false:
  /// there is no pattern.
  var components: [[SwiftObject]] = []
  var hasPattern = false
  /// The whole pattern, if the client gave it.
  var keyPath: NsilKeyPathPattern? = nil
}

extension NsilInstNode {
  final var applyExtra: NsilApplyExtra? { extra as? NsilApplyExtra }
  final var debugExtra: NsilDebugExtra? { extra as? NsilDebugExtra }
  final var detail: NsilDetailExtra? { extra as? NsilDetailExtra }

  final var payloadObject: SwiftObject? { UnsafeMutablePointer<BridgedSwiftObject>(bitPattern: nsilPayload) }
  final func setPayload(_ p: SwiftObject?) { nsilPayload = Int(bitPattern: p) }
  final var payloadText: BridgedStringRef {
    BridgedStringRef(data: UnsafePointer<UInt8>(bitPattern: nsilPayload), count: Int(small))
  }
  final func setPayload(_ s: BridgedStringRef) { nsilPayload = Int(bitPattern: s.data); small = Int32(clamping: s.count) }
  final var payloadSubstitutions: BridgedSubstitutionMap {
    BridgedSubstitutionMap(map: UnsafeMutableRawPointer(bitPattern: nsilPayload))
  }

  /// The history of a call; the module keeps it.
  final var specialization: NsilSpecialization? {
    get { applyExtra?.specialization.map { Unmanaged<NsilSpecialization>.fromOpaque($0).takeUnretainedValue() } }
    set {
      if applyExtra == nil {
        if newValue == nil { return }
        let e = NsilApplyExtra()
        if let old = extra {        // of a terminator or an instruction with several results
          e.successors = old.successors; e.numSuccessors = old.numSuccessors; e.results = old.results; e.attributes = old.attributes
        }
        extra = e
      }
      applyExtra!.specialization = newValue.map { UnsafeRawPointer(Unmanaged.passUnretained($0).toOpaque()) }
    }
  }

  final var isFunctionRef: Bool {
    nsilKind == .functionRefInst || nsilKind == .dynamicFunctionRefInst || nsilKind == .previousDynamicFunctionRefInst
  }

  /// Counts the functions that the instruction refers to.
  final func retainReferencedFunctions() {
    if isFunctionRef { payloadObject!.getAs(NsilFunctionNode.self).refCount += 1 }
    if nsilKind == .keyPathInst, let d = detail {
      for c in d.components { for f in c { f.getAs(NsilFunctionNode.self).refCount += 1 } }
    }
  }
  /// The opposite. Does nothing the second time.
  final func dropReferencedFunctions() {
    if flags[2] { return }
    if isFunctionRef {
      flags[2] = true
      payloadObject!.getAs(NsilFunctionNode.self).refCount -= 1
    } else if nsilKind == .keyPathInst, let d = detail {
      flags[2] = true
      for c in d.components { for f in c { f.getAs(NsilFunctionNode.self).refCount -= 1 } }
    }
  }

  /// A copy of the extra without successors and results, which belong to the instruction.
  /// `map` is applied to all types.
  final func copyExtra(_ map: NsilTypeMapper?) -> NsilInstExtra? {
    guard let extra else { return nil }
    let result: NsilInstExtra
    if let a = extra as? NsilApplyExtra {
      let c = NsilApplyExtra()
      c.substitutedType = a.substitutedType.type == nil ? a.substitutedType : map?.map(a.substitutedType) ?? a.substitutedType
      c.specialization = a.specialization
      c.argumentLocations = a.argumentLocations
      result = c
    } else if let d = extra as? NsilDebugExtra {
      let c = NsilDebugExtra()
      c.variable = d.variable
      if let map, let t = c.variable?.type { c.variable!.type = map.map(t) }
      result = c      // the block is cloned by the caller
    } else if let d = extra as? NsilDetailExtra {
      let c = NsilDetailExtra()
      c.types = d.types; c.loweredTypes = d.loweredTypes; c.indices = d.indices
      c.conformances = d.conformances; c.member = d.member; c.substitutions = d.substitutions
      c.environment = d.environment; c.words = d.words; c.components = d.components; c.hasPattern = d.hasPattern; c.keyPath = d.keyPath
      if let map {
        c.types = c.types.map { map.map($0) }
        c.loweredTypes = c.loweredTypes.map { map.map($0) }
        c.conformances = c.conformances.map { map.map($0) }
        c.substitutions = map.map(c.substitutions)
      }
      result = c
    } else if nsilKind.category == .single && extra.attributes.isEmpty {
      return nil
    } else {
      result = NsilInstExtra()
    }
    result.attributes = extra.attributes
    return result
  }
}

/// What a cloner does to types.
class NsilTypeMapper {
  func map(_ t: BridgedASTType) -> BridgedASTType { t }
  func map(_ c: BridgedConformance) -> BridgedConformance { c }
  func map(_ s: BridgedSubstitutionMap) -> BridgedSubstitutionMap { s }
  final func map(_ t: BridgedType) -> BridgedType {
    if t.isNull() { return t }
    let r = map(t.ast)
    // As BridgedASTType.substLowered: a value's type is lowered.
    let isFormal = r.type != t.ast.type && r.node.contents.contains(.formal)
    return BridgedType(isFormal ? r.node.context.lower(r, pattern: t.ast) : r, isAddress: t.isAddress())
  }
}

// MARK: - Small types of the API

public struct BridgedGenericSpecializationInformation {
  let data: UnsafeRawPointer?
  public init() { data = nil }
  init(data: UnsafeRawPointer?) { self.data = data }
}

/// Name, type and scope of a source variable (include/swift/SIL/SILDebugVariable.h).
/// There are as many as debug_value and alloc_stack instructions. In this order a
/// NsilDebugExtra has 128 bytes, and one more would take twice that from heap.swift.
public struct BridgedSILDebugVariable {
  public var name = BridgedStringRef()
  /// `op_tuple_fragment` and `op_fragment`, as the text form writes them.
  public var fragments: [BridgedStringRef] = []
  public var debugScope: OptionalBridgedDebugScope = OptionalBridgedDebugScope(scope: nil)
  public var type: BridgedType? = nil
  public var location: BridgedLocation? = nil
  public var constant = false
  /// `op_deref` in front: the operand is the variable's address.
  public var isDeref = false
  private var shortArgumentNumber: Int32 = 0
  public var argumentNumber: Int {
    get { Int(shortArgumentNumber) }
    set { shortArgumentNumber = Int32(clamping: newValue) }
  }
  public init() {}
  public func getScope() -> OptionalBridgedDebugScope { debugScope }
  public func isLet() -> Bool { !name.isEmpty && constant }
}

public struct BridgedMultiValueResult {
  public var obj: SwiftObject
  private var node: NsilOwnedValueNode { obj.getAs(NsilOwnedValueNode.self) }
  public func getParent() -> BridgedInstruction { BridgedInstruction(node.owner!) }
  public func getIndex() -> Int { node.nsilIndex }
}

public struct OptionalBridgedInstruction {
  public var obj: OptionalSwiftObject
  public init() { self.init(nil) }
  public init(_ obj: OptionalSwiftObject) { self.obj = obj }
}

// MARK: - BridgedInstruction

public struct BridgedInstruction {
  public enum IntrinsicID { case memcpy, memmove, unknown }
  public enum MarkDependenceKind: Int32 { case Unresolved, Escaping, NonEscaping }
  public enum CastConsumptionKind: UInt8 { case TakeAlways = 0, TakeOnSuccess = 1, CopyOnSuccess = 2, TestOnly = 4 }
  public struct CheckedCastInstOptions {
    public var storage: UInt8
    public init(storage: UInt8 = 0) { self.storage = storage }
  }
  public struct KeyPathFunctionResults {
    public static var maxFunctions: Int { 5 }
    public var functions: (BridgedFunction?, BridgedFunction?, BridgedFunction?, BridgedFunction?, BridgedFunction?)
      = (nil, nil, nil, nil, nil)
    public var numFunctions = 0
    public init() {}
  }

  public var obj: SwiftObject
  public init(_ obj: SwiftObject) { self.obj = obj }
  public init(obj: SwiftObject) { self.obj = obj }

  var node: NsilInstNode { nsilInst(obj) }
  var kind: NsilInstKind { node.nsilKind }
  private var flags: NsilNodeFlags { node.flags }
  private var field: Int { Int(node.small) }
  func operand(_ i: Int) -> BridgedValue { BridgedOperand(op: node.nsilOperands! + i).getValue() }
  /// The targets of a terminator, without the successors a caller could change.
  var successorTargets: [SwiftObject] {
    guard let e = node.extra, let s = e.successors else { return [] }
    var r: [SwiftObject] = []
    for i in 0 ..< e.numSuccessors { if let t = s[i].target { r.append(t) } }
    return r
  }
  private func successor(_ i: Int) -> BridgedBasicBlock { BridgedBasicBlock(node.extra!.successors![i].target!) }

  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(self)) }

  // Position
  public func getNext() -> OptionalBridgedInstruction { OptionalBridgedInstruction(node.nsilNext) }
  public func getPrevious() -> OptionalBridgedInstruction { OptionalBridgedInstruction(node.nsilPrevious) }
  public func getParent() -> BridgedBasicBlock { BridgedBasicBlock(node.parent!) }
  public func getLastInstOfParent() -> BridgedInstruction { BridgedInstruction(nsilBlock(node.parent!).last!) }
  public func isDeleted() -> Bool { flags.isDeleted }
  public func isInStaticInitializer() -> Bool { node.parent.map { nsilBlock($0).isInGlobal } ?? false }
  /// Increases along the block; the values themselves mean nothing.
  public func getRawIndexInBlock() -> Int {
    let n = node, b = n.parent!
    if !nsilBlock(b).hasOrder { n.module!.recomputeOrder(b) }
    return Int(n.order)
  }

  // Operands
  public func getOperands() -> BridgedOperandArray {
    BridgedOperandArray(base: OptionalBridgedOperand(op: node.nsilOperands), count: Int(node.numOperands))
  }
  public func getTypeDependentOperands() -> BridgedOperandArray {
    let n = node, first = Int(n.numOperands - n.numTypeDependent)
    return BridgedOperandArray(base: OptionalBridgedOperand(op: n.nsilOperands.map { $0 + first }), count: Int(n.numTypeDependent))
  }
  public func setOperand(_ i: Int, _ v: BridgedValue) {
    let op = node.nsilOperands! + i
    op.unlink()
    op.link(to: v.obj)
  }

  public func getLocation() -> BridgedLocation { BridgedLocation(location: node.nsilLocation) }
  public func setLocation(_ l: BridgedLocation) { node.nsilLocation = l.location }

  // Results
  public func MultipleValueInstruction_getNumResults() -> Int { node.extra?.results.count ?? 0 }
  public func MultipleValueInstruction_getResult(_ i: Int) -> BridgedMultiValueResult {
    BridgedMultiValueResult(obj: node.extra!.results[i])
  }
  var resultTypes: [BridgedType] {
    switch kind.category {
    case .single: return [node.nsilValueType]
    case .multiple: return node.extra!.results.map { $0.getAs(NsilValueNode.self).nsilValueType }
    default: return []
    }
  }
  public func TermInst_getSuccessors() -> BridgedSuccessorArray {
    BridgedSuccessorArray(base: OptionalBridgedSuccessor(succ: node.extra?.successors), count: node.extra?.numSuccessors ?? 0)
  }
  public func TermInst_replaceBranchTarget(_ from: BridgedBasicBlock, _ to: BridgedBasicBlock) {
    guard let e = node.extra, let s = e.successors else { return }
    for i in 0 ..< e.numSuccessors where s[i].target == from.obj {
      (s + i).unlink()
      (s + i).link(to: to.obj)
    }
  }

  // Forwarding
  /// lib/SIL/IR/SILInstructions.cpp, ForwardingInstruction::isa, and the ownership that
  /// a clone would have: used to assert that a kind stores one.
  /// ForwardingInstruction::isa in include/swift/SIL/SILInstruction.h.
  public func shouldBeForwarding() -> Bool {
    switch kind {
    case .enumInst, .uncheckedEnumDataInst, .openExistentialRefInst, .openCOMExistentialInst,
         .initExistentialRefInst, .markDependenceInst, .moveOnlyWrapperToCopyableValueInst,
         .moveOnlyWrapperToCopyableBoxInst, .copyableToMoveOnlyWrapperValueInst, .markUninitializedInst,
         .tupleExtractInst, .tuplePackExtractInst, .structExtractInst,
         .differentiableFunctionExtractInst, .linearFunctionExtractInst, .openExistentialValueInst,
         .openExistentialBoxValueInst, .structInst, .tupleInst, .linearFunctionInst,
         .differentiableFunctionInst, .markUnresolvedNonCopyableValueInst,
         .markUnresolvedReferenceBindingInst, .convertFunctionInst, .upcastInst, .uncheckedRefCastInst,
         .uncheckedValueCastInst, .refToBridgeObjectInst, .bridgeObjectToRefInst,
         .thinToThickFunctionInst, .unconditionalCheckedCastInst, .functionExtractIsolationInst,
         .dropDeinitInst, .borrowedFromInst, .implicitActorToOpaqueIsolationCastInst,
         .uncheckedOwnershipInst, .switchEnumInst, .checkedCastBranchInst, .destructureTupleInst,
         .destructureStructInst:
      return true
    default: return false
    }
  }
  public func ForwardingInst_forwardingOwnership() -> BridgedValue.Ownership { node.storedOwnership }
  public func ForwardingInst_setForwardingOwnership(_ o: BridgedValue.Ownership) {
    let n = node
    n.storedOwnership = o
    if kind.category != .multiple { return }
    for r in n.extra!.results {
      let v = r.getAs(NsilValueNode.self)
      if v.storedOwnership != .None { v.storedOwnership = o }
    }
  }
  /// False only for casts that may produce another object (`preservesOwnership`).
  public func ForwardingInst_preservesOwnership() -> Bool {
    switch kind {
    case .unconditionalCheckedCastInst, .checkedCastBranchInst: return nsilCastPreservesOwnership(self)
    default: return true
    }
  }

  // Effects
  public func getMemBehavior() -> BridgedMemoryBehavior { nsilMemoryBehavior(self) }
  public func mayRelease() -> Bool { nsilMayRelease(self) }
  public func mayHaveSideEffects() -> Bool { nsilMayHaveSideEffects(self) }
  public func maySuspend() -> Bool { nsilMaySuspend(self) }
  public func isIdenticalTo(_ o: BridgedInstruction) -> Bool { nsilIsIdentical(self, o) }

  // MARK: Literals and references
  public func CondFailInst_getMessage() -> BridgedStringRef { node.payloadText }
  public func IntegerLiteralInst_getValue() -> BridgedOptionalInt {
    node.detail.map { !$0.words.isEmpty } ?? false ? nil : BridgedOptionalInt(node.nsilPayload)
  }
  public func FloatLiteralInst_getBits() -> BridgedOptionalInt { IntegerLiteralInst_getValue() }
  public func StringLiteralInst_getValue() -> BridgedStringRef { node.payloadText }
  public func StringLiteralInst_getEncoding() -> Int { flags[NsilBit.encoding] }
  public func FunctionRefBaseInst_getReferencedFunction() -> BridgedFunction { BridgedFunction(obj: node.payloadObject!) }
  public func GlobalAccessInst_getGlobal() -> BridgedGlobalVar { BridgedGlobalVar(node.payloadObject!) }
  public func AllocGlobalInst_getGlobal() -> BridgedGlobalVar { BridgedGlobalVar(node.payloadObject!) }
  public func GlobalAddr_getDecl() -> OptionalBridgedDeclObj { GlobalAccessInst_getGlobal().getDecl() }
  public func GlobalAddrInst_clearToken() {
    if node.numOperands > 0 { node.module!.setOperands(obj, [], typeDependent: []) }
  }
  public func GlobalValueInst_isBare() -> Bool { flags[NsilBit.bare] }
  public func GlobalValueInst_setIsBare() { node.flags[NsilBit.bare] = true }
  public func ObjectInst_getNumBaseElements() -> Int { field }

  // MARK: Builtins
  public func BuiltinInst_getID() -> BuiltinValueKind {
    BuiltinValueKind(rawValue: UInt16(flags[NsilBit.builtinID])) ?? .None
  }
  public func BuiltinInst_getName() -> BridgedStringRef { node.payloadText }
  public func BuiltinInst_getIntrinsicID() -> IntrinsicID {
    func starts(_ p: StaticString) -> Bool {
      let n = node.payloadText, q = BridgedStringRef(p)
      return n.count >= q.count && BridgedStringRef(data: n.data, count: q.count).isSame(q)
    }
    if starts("int_memcpy") { return .memcpy }
    return starts("int_memmove") ? .memmove : .unknown
  }
  public func BuiltinInst_getSubstitutionMap() -> BridgedSubstitutionMap { node.detail?.substitutions ?? BridgedSubstitutionMap() }

  // MARK: Addresses and memory
  public func LoadInst_getLoadOwnership() -> Int { flags[NsilBit.ownership] }
  public func LoadInst_setOwnership(_ o: Int) { node.flags[NsilBit.ownership] = o }
  public func LoadBorrowInst_isUnchecked() -> Bool { flags[NsilBit.unchecked] }
  public func StoreInst_getStoreOwnership() -> Int { flags[NsilBit.ownership] }
  public func StoreInst_setStoreOwnership(_ o: Int) { node.flags[NsilBit.ownership] = o }
  public func AssignInst_getAssignOwnership() -> Int { flags[NsilBit.ownership] }
  public func AssignInst_setAssignOwnership(_ o: Int) { node.flags[NsilBit.ownership] = o }
  public func PointerToAddressInst_isStrict() -> Bool { flags[NsilBit.strict] }
  public func PointerToAddressInst_isInvariant() -> Bool { flags[NsilBit.invariant] }
  public func PointerToAddressInst_getAlignment() -> UInt64 { UInt64(bitPattern: Int64(node.nsilPayload)) }
  public func PointerToAddressInst_setAlignment(_ a: UInt64) { node.nsilPayload = Int(truncatingIfNeeded: a) }
  public func AddressToPointerInst_needsStackProtection() -> Bool { flags[NsilBit.stackProtection] }
  public func IndexAddrInst_needsStackProtection() -> Bool { flags[NsilBit.stackProtection] }
  public func IndexAddrInst_isProjection() -> Bool { flags[NsilBit.projection] }
  public func RawPointerToRefInst_isImmortal() -> Bool { flags[NsilBit.immortal] }
  public func RawPointerToRefInst_setIsImmortal(_ b: Bool) { node.flags[NsilBit.immortal] = b }
  public func BeginAccessInst_getAccessKind() -> Int { flags[NsilBit.accessKind] }
  public func BeginAccess_setAccessKind(_ k: Int) { node.flags[NsilBit.accessKind] = k }
  public func BeginAccessInst_getEnforcement() -> Int { flags[NsilBit.enforcement] }
  public func BeginAccess_setEnforcement(_ e: Int) { node.flags[NsilBit.enforcement] = e }
  // SILAccessEnforcement: Unknown, Static, Dynamic, Unsafe, Signed.
  public func BeginAccessInst_isStatic() -> Bool { flags[NsilBit.enforcement] == 1 }
  public func BeginAccessInst_isUnsafe() -> Bool { flags[NsilBit.enforcement] == 3 }
  public func CopyAddrInst_isTakeOfSrc() -> Bool { flags[NsilBit.take] }
  public func CopyAddrInst_isInitializationOfDest() -> Bool { flags[NsilBit.initialize] }
  public func CopyAddrInst_setIsTakeOfSrc(_ b: Bool) { node.flags[NsilBit.take] = b }
  public func CopyAddrInst_setIsInitializationOfDest(_ b: Bool) { node.flags[NsilBit.initialize] = b }
  public func ExplicitCopyAddrInst_isTakeOfSrc() -> Bool { flags[NsilBit.take] }
  public func ExplicitCopyAddrInst_isInitializationOfDest() -> Bool { flags[NsilBit.initialize] }
  public func TupleAddrConstructorInst_isInitializationOfDest() -> Bool { flags[NsilBit.initialize] }
  public func TupleAddrConstructorInst_setIsInitializationOfDest(_ b: Bool) { node.flags[NsilBit.initialize] = b }
  /// 0: not known yet, 1: call the init accessor, 2: call the setter.
  public func AssignOrInitInst_getMode() -> Int { flags[NsilBit.kind] }
  public func AssignOrInitInst_setMode(_ m: Int) { node.flags[NsilBit.kind] = m }
  /// Which of the properties that the accessor initialises have a value already: the
  /// `[assign=0]` of the text, kept as it is. The last attribute is `self` or `local`.
  public func AssignOrInitInst_isInitialized(_ i: Int) -> Bool {
    let s = getParent().getFunction().node.module.ast.string("assign=\(i)")
    return node.extra?.attributes.contains { $0.isSame(s) } ?? false
  }
  public func AssignOrInitInst_addInitialized(_ i: Int) {
    if AssignOrInitInst_isInitialized(i) { return }
    guard let e = node.extra, !e.attributes.isEmpty else { return }
    e.attributes.insert(getParent().getFunction().node.module.ast.string("assign=\(i)"), at: e.attributes.count - 1)
  }
  public func AssignOrInitInst_isLocal() -> Bool { node.extra?.attributes.last?.isSame(BridgedStringRef("local")) ?? false }
  /// The computed property; nil if the variable is a local one.
  public func AssignOrInitInst_getProperty() -> VarDecl? {
    guard let m = node.detail?.member?.decl else { return nil }
    if let v = m as? VarDecl, v.nsilInitAccessor != nil { return v }
    return (m.nsilParent?.getAs(Decl.self) as? NominalTypeDecl)?.nsilInitAccessorProperties.first { $0.nsilNameIdentifier == m.nsilNameIdentifier }
  }
  public func MarkUninitializedInst_getKind() -> Int { flags[NsilBit.kind] }
  public func MarkUnresolvedNonCopyableValue_getCheckKind() -> Int { flags[NsilBit.kind] }
  public func MarkUnresolvedNonCopyableValue_isStrict() -> Bool { flags[NsilBit.checkStrict] }
  public func Diagnose_getKind() -> Int { flags[NsilBit.kind] }

  // MARK: Ownership
  public func BeginBorrow_isLexical() -> Bool { flags[NsilBit.isLexical] }
  public func BeginBorrow_hasPointerEscape() -> Bool { flags[NsilBit.pointerEscape] }
  public func BeginBorrow_isFromVarDecl() -> Bool { flags[NsilBit.fromVarDecl] }
  public func MoveValue_isLexical() -> Bool { flags[NsilBit.isLexical] }
  public func MoveValue_hasPointerEscape() -> Bool { flags[NsilBit.pointerEscape] }
  public func MoveValue_isFromVarDecl() -> Bool { flags[NsilBit.fromVarDecl] }
  public func MoveValue_getAllowDiagnostics() -> Bool { flags[NsilBit.allowDiagnostics] }
  public func DestroyValueInst_isDeadEnd() -> Bool { flags[NsilBit.deadEnd] }
  public func DeallocBoxInst_isDeadEnd() -> Bool { flags[NsilBit.deadEnd] }
  public func EndCOWMutationInst_doKeepUnique() -> Bool { flags[NsilBit.keepUnique] }
  public func EndCOWMutationInst_setKeepUnique(_ b: Bool) { node.flags[NsilBit.keepUnique] = b }
  public func RefCountingInst_getIsAtomic() -> Bool { !flags.isNonAtomic }
  public func RefCountingInst_setIsAtomic(_ b: Bool) { node.flags.isNonAtomic = !b }

  private var dependence: MarkDependenceKind { MarkDependenceKind(rawValue: Int32(flags[NsilBit.dependence])) ?? .Unresolved }
  public func MarkDependenceInst_dependenceKind() -> MarkDependenceKind { dependence }
  public func MarkDependenceAddrInst_dependenceKind() -> MarkDependenceKind { dependence }
  public func MarkDependenceInstruction_resolveToNonEscaping() {
    node.flags[NsilBit.dependence] = Int(MarkDependenceKind.NonEscaping.rawValue)
  }
  public func MarkDependenceInstruction_settleToEscaping() {
    node.flags[NsilBit.dependence] = Int(MarkDependenceKind.Escaping.rawValue)
  }

  // MARK: Aggregates
  public func TupleExtractInst_fieldIndex() -> Int { field }
  public func TupleElementAddrInst_fieldIndex() -> Int { field }
  public func StructExtractInst_fieldIndex() -> Int { field }
  public func StructElementAddrInst_fieldIndex() -> Int { field }
  public func ProjectBoxInst_fieldIndex() -> Int { field }
  public func EnumInst_caseIndex() -> Int { field }
  public func UncheckedEnumDataInst_caseIndex() -> Int { field }
  public func InitEnumDataAddrInst_caseIndex() -> Int { field }
  public func UncheckedEnumDataAddrInstBase_caseIndex() -> Int { field }
  public func InjectEnumAddrInst_caseIndex() -> Int { field }
  public func InjectEnumAddrInst_element() -> BridgedDeclObj {
    let e = operand(0).getType().ast.node.decl.decl as? NominalTypeDecl
    let c = e?.nsilCases ?? []
    return field < c.count ? c[field].bridged : e!.nsilAST.missingDecl.bridged
  }
  public func RefElementAddrInst_fieldIndex() -> Int { field }
  public func RefElementAddrInst_fieldIsLet() -> Bool {
    let d = RefElementAddr_getDecl().obj
    return d.map { BridgedDeclObj($0).Var_isLet() } ?? false
  }
  public func RefElementAddr_getDecl() -> OptionalBridgedDeclObj { operand(0).getType().getUserFacingFieldDecl(field) }
  public func RefElementAddrInst_isImmutable() -> Bool { flags[NsilBit.immutable] }
  public func RefElementAddrInst_setImmutable(_ b: Bool) { node.flags[NsilBit.immutable] = b }
  public func RefTailAddrInst_setImmutable(_ b: Bool) { node.flags[NsilBit.immutable] = b }
  public func RefTailAddrInst_isImmutable() -> Bool { flags[NsilBit.immutable] }

  // MARK: Existentials
  private var conformances: BridgedConformanceArray { BridgedConformanceArray(node.detail?.conformances ?? []) }
  private func detailType(_ i: Int) -> BridgedCanType {
    let t = node.detail?.types ?? []
    return i < t.count ? t[i].canonical : BridgedCanType()
  }
  public func AllocExistentialBoxInst_getConformances() -> BridgedConformanceArray { conformances }
  public func AllocExistentialBoxInst_getFormalConcreteType() -> BridgedCanType { detailType(0) }
  public func InitExistentialRefInst_getConformances() -> BridgedConformanceArray { conformances }
  public func InitExistentialRefInst_getFormalConcreteType() -> BridgedCanType { detailType(0) }
  public func InitExistentialAddrInst_getConformances() -> BridgedConformanceArray { conformances }
  public func InitExistentialAddrInst_getFormalConcreteType() -> BridgedCanType { detailType(0) }
  public func InitExistentialValueInst_getConformances() -> BridgedConformanceArray { conformances }
  public func InitExistentialValueInst_getFormalConcreteType() -> BridgedCanType { detailType(0) }
  public func InitExistentialMetatypeInst_getConformances() -> BridgedConformanceArray { conformances }
  public func InitExistentialMetatypeInst_getFormalConcreteType() -> BridgedCanType { operand(0).getType().getCanType() }
  public func OpenExistentialAddr_isImmutable() -> Bool { flags[NsilBit.immutable] }
  private var environment: BridgedGenericEnvironment {
    node.detail?.environment ?? BridgedGenericEnvironment(signature: BridgedGenericSignature(), id: 0)
  }
  public func OpenExistentialRefInst_getDefinedGenericEnvironment() -> BridgedGenericEnvironment { environment }
  public func OpenCOMExistentialInst_getDefinedGenericEnvironment() -> BridgedGenericEnvironment { environment }

  // MARK: Methods
  public func ClassMethodInst_getMember() -> BridgedDeclRef { node.detail!.member! }
  public func WitnessMethodInst_getMember() -> BridgedDeclRef { node.detail!.member! }
  public func WitnessMethodInst_getLookupType() -> BridgedCanType { detailType(0) }
  public func WitnessMethodInst_getConformance() -> BridgedConformance { node.detail!.conformances[0] }
  public func WitnessMethodInst_getLookupProtocol() -> BridgedDeclObj { WitnessMethodInst_getConformance().getRequirement() }
  public func ObjCProtocolInst_getProtocol() -> BridgedDeclObj { BridgedDeclObj(node.payloadObject!) }

  // MARK: Applies
  // Operand 0 is the callee; the arguments follow.
  private var numArguments: Int { Int(node.numOperands - node.numTypeDependent) - 1 }
  public func PartialApplyInst_numArguments() -> Int { numArguments }
  public func ApplyInst_numArguments() -> Int { numArguments }
  public func BeginApplyInst_numArguments() -> Int { numArguments }
  public func TryApplyInst_numArguments() -> Int { numArguments }
  public func ApplySite_getNumArguments() -> Int { numArguments }
  public func ApplyInst_getNonThrowing() -> Bool { flags[NsilBit.nonThrowing] }
  public func ApplyInst_getNonAsync() -> Bool { flags[NsilBit.nonAsync] }
  public func TryApplyInst_getNonAsync() -> Bool { flags[NsilBit.nonAsync] }
  public func BeginApplyInst_getNonThrowing() -> Bool { flags[NsilBit.nonThrowing] }
  public func BeginApplyInst_getNonAsync() -> Bool { flags[NsilBit.nonAsync] }
  private var specialization: BridgedGenericSpecializationInformation {
    BridgedGenericSpecializationInformation(data: node.applyExtra?.specialization)
  }
  public func ApplyInst_getSpecializationInfo() -> BridgedGenericSpecializationInformation { specialization }
  public func TryApplyInst_getSpecializationInfo() -> BridgedGenericSpecializationInformation { specialization }
  public func ApplySite_getSubstitutionMap() -> BridgedSubstitutionMap { node.payloadSubstitutions }
  public func ApplySite_getSubstitutedCalleeType() -> BridgedCanType {
    if let a = node.applyExtra, a.substitutedType.type != nil { return a.substitutedType.canonical }
    return operand(0).getType().getCanType()
  }
  /// The callee returns a type without values (SILFunctionType::isNoReturnFunction).
  public func ApplySite_isCalleeNoReturn() -> Bool {
    let f = ApplySite_getSubstitutedCalleeType().node.function!
    return f.results.contains { $0.type.getRawType().isStructurallyUninhabited() }
  }
  public func ApplySite_hasArgumentLocations() -> Bool { !(node.applyExtra?.argumentLocations.isEmpty ?? true) }
  public func ApplySite_getArgumentLocation(_ o: BridgedOperand) -> BridgedLocation {
    let l = node.applyExtra?.argumentLocations ?? [], i = o.index - 1
    guard i >= 0 && i < l.count else { return getLocation() }
    var r = l[i]
    r.scope = node.nsilLocation.scope
    return BridgedLocation(location: r)
  }
  public func FullApplySite_numIndirectResultArguments() -> Int {
    nsilNumIndirectResults(ApplySite_getSubstitutedCalleeType().node.function!, node.module?.hasLoweredAddresses ?? true)
  }
  public func PartialApply_getCalleeArgIndexOfFirstAppliedArg() -> Int {
    let f = ApplySite_getSubstitutedCalleeType().node.function!
    return nsilNumIndirectResults(f, node.module?.hasLoweredAddresses ?? true) + f.parameters.count - numArguments
  }
  /// yield_once_2: the callee allocates its frame, for which there is an extra result.
  public func BeginApplyInst_isCalleeAllocated() -> Bool {
    ApplySite_getSubstitutedCalleeType().node.function!.coroutineKind == 3
  }
  public func PartialApplyInst_getExecutionSemantics() -> BridgedOptionalExecutionSemantics {
    BridgedOptionalExecutionSemantics(node.nsilValueType.ast.node.function?.executionSemantics)
  }
  public func PartialApplyInst_isOnStack() -> Bool { flags[NsilBit.onStack] }
  public func PartialApplyInst_hasUnknownResultIsolation() -> Bool { flags[NsilBit.unknownIsolation] }
  public func PartialApplyInst_isStackAllocationNested() -> Bool { !flags[NsilBit.notNested] }
  public func PartialApplyInst_setStackAllocationIsNested(_ b: Bool) { node.flags[NsilBit.notNested] = !b }
  /// lib/SIL/Utils/InstructionUtils.cpp, getNonEscapingClosureConversion: the only use, apart
  /// from destroys and debug info, is a conversion to a non-escaping function.
  public func PartialApplyInst_getNonEscapingClosureConversion() -> OptionalBridgedInstruction {
    var found: SwiftObject? = nil
    var u = node.firstUse
    while let p = u {
      u = p.pointee.nextUse
      switch nsilInst(p.pointee.user).nsilKind {
      case .convertEscapeToNoEscapeInst:
        if found != nil { return OptionalBridgedInstruction(nil) }
        found = p.pointee.user
      case .destroyValueInst, .strongReleaseInst, .releaseValueInst, .debugValueInst: break
      default: return OptionalBridgedInstruction(nil)
      }
    }
    return OptionalBridgedInstruction(found)
  }
  public func YieldInst_getConvention(_ o: BridgedOperand) -> BridgedArgumentConvention {
    let y = getParent().getFunction().getLoweredFunctionTypeInContext().node.function!.yields
    let i = o.index
    return i < y.count ? y[i].convention : .Direct_Unowned
  }
  public func ConvertFunctionInst_getConversionKind() -> Int { flags[NsilBit.kind] }

  // MARK: Allocations
  public func AllocStackInst_hasDynamicLifetime() -> Bool { flags[NsilBit.dynamicLifetime] }
  public func AllocStackInst_setDynamicLifetime() { node.flags[NsilBit.dynamicLifetime] = true }
  public func AllocStackInst_isFromVarDecl() -> Bool { flags[NsilBit.fromVarDecl] }
  public func AllocStackInst_usesMoveableValueDebugInfo() -> Bool { flags[NsilBit.moveable] }
  public func AllocStackInst_isLexical() -> Bool { flags[NsilBit.lexical] }
  public func AllocBoxInst_hasDynamicLifetime() -> Bool { flags[NsilBit.dynamicLifetime] }
  public func AllocBoxInst_setDynamicLifetime() { node.flags[NsilBit.dynamicLifetime] = true }
  public func AllocRefInstBase_isObjc() -> Bool { flags[NsilBit.objc] }
  public func AllocRefInstBase_canAllocOnStack() -> Bool { flags[NsilBit.onStack] }
  public func AllocRefInstBase_setIsStackAllocatable() { node.flags[NsilBit.onStack] = true }
  public func AllocRefInstBase_isStackAllocationNested() -> Bool { !flags[NsilBit.notNested] }
  public func AllocRefInstBase_setStackAllocationIsNested(_ b: Bool) { node.flags[NsilBit.notNested] = !b }
  public func AllocRefInstBase_getNumTailTypes() -> Int { node.detail?.loweredTypes.count ?? 0 }
  public func AllocRefInstBase_getTailAllocatedTypes() -> BridgedSILTypeArray { BridgedSILTypeArray(node.detail?.loweredTypes ?? []) }
  public func AllocRefDynamicInst_isDynamicTypeDeinitAndSizeKnownEquivalentToBaseType() -> Bool { flags[NsilBit.exactType] }
  public func AllocRefInst_isBare() -> Bool { flags[NsilBit.bare] }
  public func AllocRefInst_setIsBare() { node.flags[NsilBit.bare] = true }

  // MARK: Terminators
  public func YieldInst_getResumeBB() -> BridgedBasicBlock { successor(0) }
  public func YieldInst_getUnwindBB() -> BridgedBasicBlock { successor(1) }
  public func BranchInst_getTargetBlock() -> BridgedBasicBlock { successor(0) }
  private var caseIndices: [Int] { node.detail?.indices ?? [] }
  /// The one case that has no successor of its own, or -1.
  private var uniqueCaseForDefault: Int {
    let n = (operand(0).getType().ast.node.decl.decl as? NominalTypeDecl)?.nsilResolve()
    guard flags[NsilBit.hasDefault], let n, n.layoutKnown, !n.traits.contains(.nonExhaustive),
          n.cases.count == caseIndices.count + 1 else { return -1 }
    var unseen = -1
    for i in 0 ..< n.cases.count where !caseIndices.contains(i) { unseen = i }
    return unseen
  }
  /// The default block comes after those of the cases.
  private var defaultSuccessor: OptionalBridgedBasicBlock {
    OptionalBridgedBasicBlock(obj: flags[NsilBit.hasDefault] ? successor(caseIndices.count).obj : nil)
  }
  public func SwitchEnumInst_getNumCases() -> Int { caseIndices.count }
  /// The operands are the enum, a value for each of these cases, and perhaps the default.
  public func SelectEnumInst_cases() -> [Int] { caseIndices }
  public func SelectEnumInst_hasDefault() -> Bool { flags[NsilBit.hasDefault] }
  public func SelectEnumInst_getUniqueCaseForDefault() -> Int { uniqueCaseForDefault }
  public func SwitchEnumInst_getCaseIndex(_ i: Int) -> Int { caseIndices[i] }
  public func SwitchEnumInst_getUniqueCaseForDefault() -> Int { uniqueCaseForDefault }
  public func SwitchEnumInst_getSuccessorForDefault() -> OptionalBridgedBasicBlock { defaultSuccessor }
  public func SwitchEnumAddrInst_getNumCases() -> Int { caseIndices.count }
  public func SwitchEnumAddrInst_getCaseIndex(_ i: Int) -> Int { caseIndices[i] }
  public func SwitchEnumAddrInst_getUniqueCaseForDefault() -> Int { uniqueCaseForDefault }
  public func SwitchEnumAddrInst_getSuccessorForDefault() -> OptionalBridgedBasicBlock { defaultSuccessor }

  // MARK: Casts
  private var castOptions: CheckedCastInstOptions { CheckedCastInstOptions(storage: UInt8(flags[NsilBit.castOptions])) }
  public func UnconditionalCheckedCast_getSourceFormalType() -> BridgedCanType { detailType(0) }
  public func UnconditionalCheckedCast_getTargetFormalType() -> BridgedCanType { detailType(1) }
  public func UnconditionalCheckedCast_getCheckedCastOptions() -> CheckedCastInstOptions { castOptions }
  public func UnconditionalCheckedCastAddr_isCopy() -> Bool { flags[NsilBit.castIsCopy] }
  public func UnconditionalCheckedCastAddr_getSourceFormalType() -> BridgedCanType { detailType(0) }
  public func UnconditionalCheckedCastAddr_getTargetFormalType() -> BridgedCanType { detailType(1) }
  public func UnconditionalCheckedCastAddr_getCheckedCastOptions() -> CheckedCastInstOptions { castOptions }
  public func CheckedCastBranch_getSuccessBlock() -> BridgedBasicBlock { successor(0) }
  public func CheckedCastBranch_getFailureBlock() -> BridgedBasicBlock { successor(1) }
  public func CheckedCastBranch_getTargetFormalType() -> BridgedCanType { detailType(1) }
  public func CheckedCastBranch_getCheckedCastOptions() -> CheckedCastInstOptions { castOptions }
  public func CheckedCastBranch_updateSourceFormalTypeFromOperandLoweredType() {
    node.detail!.types[0] = operand(0).getType().ast
  }
  public func CheckedCastAddrBranch_getSourceFormalType() -> BridgedCanType { detailType(0) }
  public func CheckedCastAddrBranch_getTargetFormalType() -> BridgedCanType { detailType(1) }
  public func CheckedCastAddrBranch_getTargetLoweredType() -> BridgedType { node.detail!.loweredTypes[0] }
  public func CheckedCastAddrBranch_getSuccessBlock() -> BridgedBasicBlock { successor(0) }
  public func CheckedCastAddrBranch_getFailureBlock() -> BridgedBasicBlock { successor(1) }
  public func CheckedCastAddrBranch_getCheckedCastOptions() -> CheckedCastInstOptions { castOptions }
  public func CheckedCastAddrBranch_getConsumptionKind() -> CastConsumptionKind {
    CastConsumptionKind(rawValue: UInt8(flags[NsilBit.consumption])) ?? .TakeAlways
  }

  // MARK: Key paths, packs, differentiation
  public var nsilKeyPath: NsilKeyPathPattern? { node.detail?.keyPath }
  public func KeyPathInst_getSubstitutionMap() -> BridgedSubstitutionMap { node.detail?.substitutions ?? BridgedSubstitutionMap() }
  public func KeyPathInst_hasPattern() -> Bool { node.detail?.hasPattern ?? false }
  public func KeyPathInst_getNumComponents() -> Int { node.detail?.components.count ?? 0 }
  public func KeyPathInst_getReferencedFunctions(_ i: Int, _ results: UnsafeMutablePointer<KeyPathFunctionResults>) {
    var r = KeyPathFunctionResults()
    for f in node.detail!.components[i].prefix(KeyPathFunctionResults.maxFunctions) {
      let b = BridgedFunction(obj: f)
      switch r.numFunctions {
      case 0: r.functions.0 = b
      case 1: r.functions.1 = b
      case 2: r.functions.2 = b
      case 3: r.functions.3 = b
      default: r.functions.4 = b
      }
      r.numFunctions += 1
    }
    results.pointee = r
  }
  public func KeyPathInst_getStaticInstanceClassType() -> BridgedType { node.staticKeyPathClass ?? BridgedType() }
  public func TypeValueInst_getParamType() -> BridgedCanType { detailType(0) }
  public func AllocPackInst_getPackType() -> BridgedCanType { node.nsilValueType.getCanType() }
  public func PackLengthInst_getPackType() -> BridgedCanType { detailType(0) }
  public func AnyPackIndexInst_getIndexedPackType() -> BridgedCanType { detailType(0) }
  public func ScalarPackIndexInst_getComponentIndex() -> Int { field }
  public func PackPackIndexInst_getComponentStartIndex() -> Int { field }
  /// The start plus the number of components of the inner pack.
  public func PackPackIndexInst_getComponentEndIndex() -> Int { node.nsilPayload }
  public func OpenPackElementInst_getOpenedGenericEnvironment() -> BridgedGenericEnvironment { environment }
  public func OpenPackElementInst_tryGetElementArchetypeSubstitutionMap() -> BridgedSubstitutionMap {
    node.detail?.substitutions ?? BridgedSubstitutionMap()
  }
  /// Operands: the original function, then the JVP and the VJP or neither.
  public func DifferentiableFunctionInst_hasExtractee(_ e: Int) -> Bool { e == 0 || node.numOperands >= 3 }
  public func DifferentiableFunctionInst_getExtractee(_ e: Int) -> BridgedValue { operand(e) }
  public func DifferentiableFunctionExtractInst_getExtractee() -> Int { field }

  // MARK: Debug variables
  // The payload of debug_value, alloc_stack and alloc_box is the declaration.
  private var variableDecl: OptionalBridgedDeclObj { OptionalBridgedDeclObj(node.payloadObject) }
  private var variable: BridgedSILDebugVariable? { node.debugExtra?.variable }
  public func DebugValue_getDecl() -> OptionalBridgedDeclObj { variableDecl }
  public func AllocStack_getDecl() -> OptionalBridgedDeclObj { variableDecl }
  public func AllocBox_getDecl() -> OptionalBridgedDeclObj { variableDecl }
  public func DebugValue_hasVarInfo() -> Bool { variable != nil }
  public func AllocStack_hasVarInfo() -> Bool { variable != nil }
  public func AllocBox_hasVarInfo() -> Bool { variable != nil }
  /// With the scope and the location of the instruction, where the variable has none of its
  /// own, and for an allocation the memory's type.
  private func completeVariable(_ type: BridgedType?) -> BridgedSILDebugVariable {
    var v = variable!
    if v.location == nil { v.location = getLocation() }
    if v.debugScope.scope == nil { v.debugScope = OptionalBridgedDebugScope(scope: node.nsilLocation.scope) }
    if v.type == nil { v.type = type }
    return v
  }
  public func DebugValue_getVarInfo() -> BridgedSILDebugVariable {
    var v = completeVariable(nil)
    v.isDeref = node.flags[NsilBit.deref]
    return v
  }
  public func AllocStack_getVarInfo() -> BridgedSILDebugVariable {
    var v = completeVariable(BridgedValue(obj: obj).getType().getObjectType())
    v.isDeref = true
    return v
  }
  public func AllocBox_getVarInfo() -> BridgedSILDebugVariable {
    completeVariable(BridgedType.getBoxFieldType(BridgedValue(obj: obj).getType().getCanType(), 0, BridgedFunction(obj: node.function!)).getObjectType())
  }
  public func DebugValue_getDebugReconstructionBlock() -> OptionalBridgedBasicBlock {
    OptionalBridgedBasicBlock(obj: node.debugExtra?.block)
  }
  public func DebugValue_getOrCreateDebugReconstructionBlock() -> BridgedBasicBlock { nsilReconstructionBlock(self) }
  public func DebugValue_stripDeref(_ i: Int) { nsilStripDeref(self, i) }
  public func DebugValue_prependDeref(_ i: Int) { nsilPrependDeref(self, i) }
  public func DebugValue_killOperand(_ i: Int, _ type: BridgedType) { nsilKillOperand(self, i, type) }
}
