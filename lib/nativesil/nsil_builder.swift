// BridgedBuilder (include/swift/SIL/SILBridging.h; behaviour of SILBuilder.h and the
// `create` functions in lib/SIL/IR/SILInstructions.cpp). `Builder` (Sources/SIL) is the
// interface for passes. A reader of SIL text needs every kind and every attribute: for
// that there is NsilInstSpec at the end of this file.

public struct BridgedBuilder {
  public enum InsertAt { case beforeInst, endOfBlock, startOfFunction, intoGlobal }
  public typealias Inst = BridgedInstruction
  public let insertAt: InsertAt
  public let insertionObj: SwiftObject
  public let loc: BridgedLocation
  public init(insertAt: InsertAt, insertionObj: SwiftObject, loc: BridgedLocation) {
    self.insertAt = insertAt; self.insertionObj = insertionObj; self.loc = loc
  }

  // MARK: Inserting

  var module: NsilModule {
    switch insertAt {
    case .beforeInst: return nsilInst(insertionObj).module!
    case .endOfBlock:
      let b = nsilBlock(insertionObj)
      return b.isInGlobal ? b.parent!.getAs(NsilGlobalNode.self).module : b.parent!.getAs(NsilFunctionNode.self).module
    case .startOfFunction: return insertionObj.getAs(NsilFunctionNode.self).module
    case .intoGlobal: return insertionObj.getAs(NsilGlobalNode.self).module
    }
  }
  private var ast: NsilASTContext { module.ast }
  /// Nil in a global's initialiser.
  private var function: BridgedFunction? {
    switch insertAt {
    case .beforeInst: return nsilInst(insertionObj).function.map { BridgedFunction(obj: $0) }
    case .endOfBlock:
      let b = nsilBlock(insertionObj)
      return b.isInGlobal ? nil : BridgedFunction(obj: b.parent!)
    case .startOfFunction: return BridgedFunction(obj: insertionObj)
    case .intoGlobal: return nil
    }
  }
  private func insert(_ p: SwiftObject) {
    let m = module
    switch insertAt {
    case .beforeInst: m.insert(p, in: nsilInst(insertionObj).parent!, before: insertionObj)
    case .endOfBlock: m.insert(p, in: insertionObj, before: nil)
    case .startOfFunction:
      let b = insertionObj.getAs(NsilFunctionNode.self).firstBlock!
      m.insert(p, in: b, before: nsilBlock(b).first)
    case .intoGlobal: m.insert(p, in: m.initializerBlock(insertionObj), before: nil)
    }
  }

  private var insertionFunction: NsilFunctionNode? {
    switch insertAt {
    case .beforeInst: let b = nsilBlock(nsilInst(insertionObj).parent!); return b.isInGlobal ? nil : b.parent?.getAs(NsilFunctionNode.self)
    case .endOfBlock: let b = nsilBlock(insertionObj); return b.isInGlobal ? nil : b.parent?.getAs(NsilFunctionNode.self)
    case .startOfFunction: return insertionObj.getAs(NsilFunctionNode.self)
    case .intoGlobal: return nil
    }
  }

  private var regularLocation: NsilLocation {
    var l = loc.location
    if l.kind == .return || l.kind == .implicitReturn || l.kind == .artificialUnreachable { l.kind = .regular }
    return l
  }
  private var returnLocation: NsilLocation {
    var l = loc.location
    if l.kind == .artificialUnreachable { l.kind = .regular }
    return l
  }
  private var artificialLocation: NsilLocation { BridgedLocation.getArtificialUnreachableLocation().location }

  /// Makes and inserts an instruction. `mentions`: types whose local archetypes the
  /// instruction depends on.
  private func make(_ kind: NsilInstKind, _ operands: [SwiftObject], _ type: BridgedType = BridgedType(),
                    mentions: [BridgedASTType] = [], extra: NsilInstExtra? = nil, location: NsilLocation? = nil,
                    _ configure: (NsilInstNode) -> ()) -> Inst {
    let m = module
    if let l = m.callLog, kind.isFullApply { l.made.append(location ?? regularLocation) }
    let p = m.makeInst(kind, location ?? regularLocation, operands: operands,
                       typeDependent: mentions.isEmpty ? [] : m.typeDependentOperands(mentions, in: insertionFunction), type: type, extra: extra)
    let n = nsilInst(p)
    if BridgedInstruction(p).shouldBeForwarding() { n.storedOwnership = nsilForwardedOwnership(operands) }
    configure(n)
    n.retainReferencedFunctions()
    if kind == .structInst || kind == .enumInst { nsilForwardToInit(n, function) }
    insert(p)
    return BridgedInstruction(p)
  }
  private func make(_ kind: NsilInstKind, _ operands: [SwiftObject], _ type: BridgedType = BridgedType(),
                    mentions: [BridgedASTType] = [], extra: NsilInstExtra? = nil, location: NsilLocation? = nil) -> Inst {
    make(kind, operands, type, mentions: mentions, extra: extra, location: location) { _ in }
  }
  private func make(_ kind: NsilInstKind, _ operands: [SwiftObject], _ configure: (NsilInstNode) -> ()) -> Inst {
    make(kind, operands, BridgedType(), configure)
  }
  private func flag(_ bit: Int, _ on: Bool = true) -> (NsilInstNode) -> () { { $0.flags[bit] = on } }
  private func index(_ i: Int) -> (NsilInstNode) -> () { { $0.small = Int32(i) } }
  private func detail(_ types: [BridgedCanType] = [], conformances: BridgedConformanceArray? = nil) -> NsilDetailExtra {
    let d = NsilDetailExtra()
    d.types = types.map { $0.getRawType() }
    if let conformances { d.conformances = conformances.conformances }
    return d
  }
  private var emptyTuple: BridgedType { BridgedType(ast.tupleType([])) }
  private func builtin(_ k: NsilTypeKind) -> BridgedType { BridgedType(ast.builtinType(k)) }
  /// The type for functions about types; a global's initialiser has the most general rules.
  private func field(_ v: BridgedValue, _ i: Int) -> BridgedType {
    let t = v.getType()
    if let f = function { return t.getFieldType(i, f, false) }
    return module.typeInGlobal { t.getFieldType(i, $0, false) }
  }
  private func payload(_ v: BridgedValue, _ i: Int) -> BridgedType {
    let t = v.getType()
    if let f = function { return t.getEnumCasePayload(i, f) }
    return module.typeInGlobal { t.getEnumCasePayload(i, $0) }
  }

  // MARK: Literals and references

  public func createBuiltin(_ name: BridgedStringRef, _ type: BridgedType, _ subs: BridgedSubstitutionMap,
                            _ arguments: BridgedValueArray) -> Inst {
    var d: NsilDetailExtra? = nil
    if !subs.isEmpty() { d = NsilDetailExtra(); d!.substitutions = subs }
    let id = ast.intern(name)
    if let l = module.callLog, BridgedInstruction.BuiltinValueKind.nsilFind(name) == .GetEnumTag { l.tagsRead.append(regularLocation) }
    return make(.builtinInst, arguments.objects, type, mentions: [type.ast] + subs.replacements, extra: d) {
      $0.setPayload(id.str())
      $0.flags[NsilBit.builtinID] = Int(BridgedInstruction.BuiltinValueKind.nsilFind(name).rawValue)
    }
  }
  /// `name_Type(arguments)`, as in "cmp_eq_Int64".
  public func createBuiltinBinaryFunction(_ name: BridgedStringRef, _ operandType: BridgedType, _ resultType: BridgedType,
                                          _ arguments: BridgedValueArray) -> Inst {
    let n = operandType.ast.node
    var suffix = "Unknown"
    switch n.kind {
    case .builtinInteger: suffix = "Int" + String(n.a)
    case .builtinWord: suffix = "Word"
    case .builtinRawPointer: suffix = "RawPointer"
    case .builtinFloat: suffix = "FPIEEE" + String(n.a)
    case .builtinIntegerLiteral: suffix = "IntLiteral"
    case .builtinVector: suffix = "Vec" + String(n.a) + "x" + (n.children[0].node.kind == .builtinFloat ? "FPIEEE" : "Int")
      + String(n.children[0].node.a)
    default: break
    }
    return createBuiltin(ast.string(String(name) + "_" + suffix), resultType, BridgedSubstitutionMap(), arguments)
  }
  public func createCondFail(_ condition: BridgedValue, _ message: BridgedStringRef) -> Inst {
    let s = ast.intern(message).str()
    return make(.condFailInst, [condition.obj]) { $0.setPayload(s) }
  }
  public func createIntegerLiteral(_ type: BridgedType, _ value: Int, _ treatAsSigned: Bool) -> Inst {
    // Held sign-extended from the type's width, as APInt::getSExtValue gives it back.
    var v = value
    let n = type.ast.node
    if n.kind == .builtinInteger && n.a < 64 { v = (v << (64 - n.a)) >> (64 - n.a) }
    var d: NsilDetailExtra? = nil
    if n.kind == .builtinInteger && n.a > 64 && !treatAsSigned && value < 0 {
      d = NsilDetailExtra()
      d!.words = [UInt(bitPattern: value), 0]
    }
    return make(.integerLiteralInst, [], type, extra: d) { $0.nsilPayload = v }
  }
  /// `words`: the bits, least significant word first; as many as the type has.
  public func createIntegerLiteral(_ type: BridgedType, words: [UInt]) -> Inst {
    let n = type.ast.node
    if words.count == 1 || n.kind != .builtinInteger { return createIntegerLiteral(type, Int(bitPattern: words[0]), false) }
    var w = words
    let unused = UInt(w.count * 64 - n.a)
    w[w.count - 1] = UInt(bitPattern: Int(bitPattern: w[w.count - 1] << unused) >> Int(unused))
    let sign: UInt = Int(bitPattern: w[0]) < 0 ? .max : 0
    if w.dropFirst().allSatisfy({ $0 == sign }) { return make(.integerLiteralInst, [], type) { $0.nsilPayload = Int(bitPattern: w[0]) } }
    let d = NsilDetailExtra()
    d.words = w
    return make(.integerLiteralInst, [], type, extra: d) { $0.nsilPayload = Int(bitPattern: w[0]) }
  }
  /// The bit pattern, of up to 80 bits.
  public func createFloatLiteral(_ type: BridgedType, bits: UInt128) -> Inst {
    let low = UInt(truncatingIfNeeded: bits), high = UInt(truncatingIfNeeded: bits >> 64)
    var d: NsilDetailExtra? = nil
    if high != 0 { d = NsilDetailExtra(); d!.words = [low, high] }
    return make(.floatLiteralInst, [], type, extra: d) { $0.nsilPayload = Int(bitPattern: low) }
  }
  public func createDeallocBox(_ v: BridgedValue) -> Inst { make(.deallocBoxInst, [v.obj]) }
  public func createFunctionRef(_ f: BridgedFunction) -> Inst {
    make(.functionRefInst, [], BridgedType(f.node.nsilType)) { $0.setPayload(f.obj) }
  }
  public func createGlobalAddr(_ g: BridgedGlobalVar, _ token: OptionalBridgedValue) -> Inst {
    make(.globalAddrInst, token.obj.map { [$0] } ?? [], g.getType().getAddressType()) { $0.setPayload(g.obj) }
  }
  public func createGlobalValue(_ g: BridgedGlobalVar, _ isBare: Bool) -> Inst {
    make(.globalValueInst, [], g.getType()) { $0.setPayload(g.obj); $0.flags[NsilBit.bare] = isBare }
  }
  public func createMetatype(_ instance: BridgedCanType, _ r: BridgedASTType.MetatypeRepresentation) -> Inst {
    let t = ast.metatype(of: instance.getRawType(), r)
    return make(.metatypeInst, [], BridgedType(t), mentions: [t])
  }
  public func createWitnessMethod(_ lookupType: BridgedCanType, _ c: BridgedConformance, _ member: BridgedDeclRef,
                                  _ methodType: BridgedType) -> Inst {
    let d = detail([lookupType])
    d.conformances = [c]
    d.member = member
    return make(.witnessMethodInst, [], methodType, mentions: [lookupType.getRawType()], extra: d)
  }

  // MARK: Allocations

  public func createAllocRef(_ type: BridgedType, _ objc: Bool, _ canAllocOnStack: Bool, _ isBare: Bool, _ isNested: Bool,
                             _ elementTypes: BridgedSILTypeArray, _ counts: BridgedValueArray) -> Inst {
    var d: NsilDetailExtra? = nil
    if !elementTypes.types.isEmpty { d = NsilDetailExtra(); d!.loweredTypes = elementTypes.types }
    return make(.allocRefInst, counts.objects, type, mentions: [type.ast] + elementTypes.types.map { $0.ast }, extra: d) {
      $0.flags[NsilBit.objc] = objc
      $0.flags[NsilBit.onStack] = canAllocOnStack
      $0.flags[NsilBit.bare] = isBare
      $0.flags[NsilBit.notNested] = !isNested
    }
  }
  private func allocStack(_ type: BridgedType, _ e: NsilDebugExtra?, _ dynamicLifetime: Bool, _ lexical: Bool,
                          _ fromVarDecl: Bool, _ wasMoved: Bool) -> Inst {
    make(.allocStackInst, [], type.getAddressType(), mentions: [type.ast], extra: e) {
      $0.flags[NsilBit.dynamicLifetime] = dynamicLifetime
      $0.flags[NsilBit.lexical] = lexical
      $0.flags[NsilBit.fromVarDecl] = fromVarDecl
      $0.flags[NsilBit.moveable] = wasMoved
    }
  }
  public func createAllocStack(_ type: BridgedType, _ v: BridgedSILDebugVariable, _ dynamicLifetime: Bool, _ lexical: Bool,
                               _ fromVarDecl: Bool, _ wasMoved: Bool) -> Inst {
    let e = NsilDebugExtra()
    e.variable = nsilShortened(v, regularLocation, type)
    e.variable!.type = v.type       // upstream stores, and prints, what it is given
    return allocStack(type, e, dynamicLifetime, lexical, fromVarDecl, wasMoved)
  }
  public func createAllocStack(_ type: BridgedType, _ dynamicLifetime: Bool, _ lexical: Bool, _ fromVarDecl: Bool,
                               _ wasMoved: Bool) -> Inst {
    allocStack(type, nil, dynamicLifetime, lexical, fromVarDecl, wasMoved)
  }
  public func createAllocPack(_ type: BridgedType) -> Inst {
    make(.allocPackInst, [], type.getAddressType(), mentions: [type.ast])
  }
  public func createAllocPackMetadata(_ isNested: Bool) -> Inst {
    createAllocPackMetadata(builtin(.builtinRawPointer), isNested)
  }
  public func createAllocPackMetadata(_ type: BridgedType, _ isNested: Bool) -> Inst {
    make(.allocPackMetadataInst, [], type.getAddressType(), flag(NsilBit.notNested, !isNested))
  }
  public func createDeallocStack(_ v: BridgedValue) -> Inst { make(.deallocStackInst, [v.obj]) }
  public func createDeallocStackRef(_ v: BridgedValue) -> Inst { make(.deallocStackRefInst, [v.obj]) }
  public func createDeallocPack(_ v: BridgedValue) -> Inst { make(.deallocPackInst, [v.obj]) }

  // MARK: Pointers and casts

  public func createAddressToPointer(_ v: BridgedValue, _ t: BridgedType, _ needsStackProtection: Bool) -> Inst {
    make(.addressToPointerInst, [v.obj], t, flag(NsilBit.stackProtection, needsStackProtection))
  }
  public func createPointerToAddress(_ v: BridgedValue, _ t: BridgedType, _ isStrict: Bool, _ isInvariant: Bool,
                                     _ alignment: UInt64) -> Inst {
    make(.pointerToAddressInst, [v.obj], t) {
      $0.flags[NsilBit.strict] = isStrict
      $0.flags[NsilBit.invariant] = isInvariant
      $0.nsilPayload = Int(truncatingIfNeeded: alignment)
    }
  }
  public func createIndexAddr(_ base: BridgedValue, _ i: BridgedValue, _ needsStackProtection: Bool, _ isProjection: Bool) -> Inst {
    make(.indexAddrInst, [base.obj, i.obj], base.getType()) {
      $0.flags[NsilBit.stackProtection] = needsStackProtection
      $0.flags[NsilBit.projection] = isProjection
    }
  }
  public func createIndexRawPointer(_ base: BridgedValue, _ i: BridgedValue) -> Inst {
    make(.indexRawPointerInst, [base.obj, i.obj], base.getType())
  }
  private func cast(_ k: NsilInstKind, _ v: BridgedValue, _ t: BridgedType) -> Inst { make(k, [v.obj], t, mentions: [t.ast]) }
  public func createUncheckedRefCast(_ v: BridgedValue, _ t: BridgedType) -> Inst { cast(.uncheckedRefCastInst, v, t) }
  public func createUncheckedAddrCast(_ v: BridgedValue, _ t: BridgedType) -> Inst { cast(.uncheckedAddrCastInst, v, t) }
  public func createUncheckedValueCast(_ v: BridgedValue, _ t: BridgedType) -> Inst { cast(.uncheckedValueCastInst, v, t) }
  public func createUncheckedTrivialBitCast(_ v: BridgedValue, _ t: BridgedType) -> Inst { cast(.uncheckedTrivialBitCastInst, v, t) }
  public func createRefToRawPointer(_ v: BridgedValue, _ t: BridgedType) -> Inst { cast(.refToRawPointerInst, v, t) }
  public func createUncheckedBitwiseCast(_ v: BridgedValue, _ t: BridgedType) -> Inst { cast(.uncheckedBitwiseCastInst, v, t) }
  public func createUpcast(_ v: BridgedValue, _ t: BridgedType) -> Inst { cast(.upcastInst, v, t) }
  public func createCheckedCastAddrBranch(_ source: BridgedValue, _ sourceType: BridgedCanType, _ dest: OptionalBridgedValue,
                                          _ targetType: BridgedCanType, _ options: Inst.CheckedCastInstOptions,
                                          _ consumption: Inst.CastConsumptionKind, _ success: BridgedBasicBlock,
                                          _ failure: BridgedBasicBlock) -> Inst {
    let d = detail([sourceType, targetType])
    d.loweredTypes = [dest.obj.map { BridgedValue(obj: $0).getType() } ?? BridgedType(ast.lower(targetType.getRawType(), opaquePattern: true))]
    let i = make(.checkedCastAddrBranchInst, [source.obj] + (dest.obj.map { [$0] } ?? []),
                 mentions: [sourceType.getRawType(), targetType.getRawType()], extra: d) {
      $0.flags[NsilBit.castOptions] = Int(options.storage)
      $0.flags[NsilBit.consumption] = Int(consumption.rawValue)
    }
    module.setSuccessors(i.obj, [success.obj, failure.obj])
    return i
  }
  public func createUnconditionalCheckedCastAddr(_ options: Inst.CheckedCastInstOptions, _ source: BridgedValue,
                                                 _ sourceType: BridgedCanType, _ dest: BridgedValue,
                                                 _ targetType: BridgedCanType, _ isCopy: Bool) -> Inst {
    make(.unconditionalCheckedCastAddrInst, [source.obj, dest.obj],
         mentions: [sourceType.getRawType(), targetType.getRawType()], extra: detail([sourceType, targetType])) {
      $0.flags[NsilBit.castOptions] = Int(options.storage)
      $0.flags[NsilBit.castIsCopy] = isCopy
    }
  }
  public func createThinToThickFunction(_ v: BridgedValue, _ t: BridgedType) -> Inst { cast(.thinToThickFunctionInst, v, t) }
  public func createConvertFunction(_ v: BridgedValue, _ t: BridgedType, _ kind: Int) -> Inst {
    make(.convertFunctionInst, [v.obj], t, mentions: [t.ast]) { $0.flags[NsilBit.kind] = kind }
  }
  public func createConvertEscapeToNoEscape(_ v: BridgedValue, _ t: BridgedType, _ isLifetimeGuaranteed: Bool) -> Inst {
    make(.convertEscapeToNoEscapeInst, [v.obj], t, mentions: [t.ast], flag(NsilBit.lifetimeGuaranteed, isLifetimeGuaranteed))
  }

  // MARK: Ownership

  public func createUncheckedOwnershipConversion(_ v: BridgedValue, _ o: BridgedValue.Ownership) -> Inst {
    make(.uncheckedOwnershipConversionInst, [v.obj], v.getType()) { $0.storedOwnership = o }
  }
  public func createBeginDeallocRef(_ reference: BridgedValue, _ allocation: BridgedValue) -> Inst {
    make(.beginDeallocRefInst, [reference.obj, allocation.obj], reference.getType())
  }
  public func createEndInitLetRef(_ v: BridgedValue) -> Inst { make(.endInitLetRefInst, [v.obj], v.getType()) }
  // Reference counting is atomic by default.
  public func createRetainValue(_ v: BridgedValue) -> Inst { make(.retainValueInst, [v.obj]) }
  public func createAutoreleaseValue(_ v: BridgedValue) -> Inst { make(.autoreleaseValueInst, [v.obj]) }
  public func createReleaseValue(_ v: BridgedValue) -> Inst { make(.releaseValueInst, [v.obj]) }
  public func createStrongRetain(_ v: BridgedValue) -> Inst { make(.strongRetainInst, [v.obj]) }
  public func createStrongRelease(_ v: BridgedValue) -> Inst { make(.strongReleaseInst, [v.obj]) }
  public func createUnownedRetain(_ v: BridgedValue) -> Inst { make(.unownedRetainInst, [v.obj]) }
  public func createUnownedRelease(_ v: BridgedValue) -> Inst { make(.unownedReleaseInst, [v.obj]) }
  public func createCopyValue(_ v: BridgedValue) -> Inst { make(.copyValueInst, [v.obj], v.getType()) }
  public func createExplicitCopyValue(_ v: BridgedValue) -> Inst { make(.explicitCopyValueInst, [v.obj], v.getType()) }
  public func createBeginBorrow(_ v: BridgedValue, _ isLexical: Bool, _ hasPointerEscape: Bool, _ isFromVarDecl: Bool) -> Inst {
    make(.beginBorrowInst, [v.obj], v.getType()) {
      $0.flags[NsilBit.isLexical] = isLexical
      $0.flags[NsilBit.pointerEscape] = hasPointerEscape
      $0.flags[NsilBit.fromVarDecl] = isFromVarDecl
    }
  }
  public func createMoveValue(_ v: BridgedValue, _ isLexical: Bool, _ hasPointerEscape: Bool, _ isFromVarDecl: Bool) -> Inst {
    make(.moveValueInst, [v.obj], v.getType()) {
      $0.flags[NsilBit.isLexical] = isLexical
      $0.flags[NsilBit.pointerEscape] = hasPointerEscape
      $0.flags[NsilBit.fromVarDecl] = isFromVarDecl
    }
  }
  public func createBorrowedFrom(_ v: BridgedValue, _ enclosing: BridgedValueArray) -> Inst {
    make(.borrowedFromInst, [v.obj] + enclosing.objects, v.getType())
  }
  public func createEndBorrow(_ v: BridgedValue) -> Inst { make(.endBorrowInst, [v.obj]) }
  /// The thick metatype of a class instance.
  public func createValueMetatype(_ v: BridgedValue) -> Inst {
    make(.valueMetatypeInst, [v.obj], BridgedType(ast.metatype(of: v.getType().ast, .Thick)))
  }
  public func createDeallocPartialRef(_ v: BridgedValue, _ metatype: BridgedValue) -> Inst {
    make(.deallocPartialRefInst, [v.obj, metatype.obj])
  }
  public func createDestroyValue(_ v: BridgedValue, _ isDeadEnd: Bool) -> Inst {
    make(.destroyValueInst, [v.obj], flag(NsilBit.deadEnd, isDeadEnd))
  }
  public func createEndLifetime(_ v: BridgedValue) -> Inst { make(.endLifetimeInst, [v.obj]) }
  public func createExtendLifetime(_ v: BridgedValue) -> Inst { make(.extendLifetimeInst, [v.obj]) }
  public func createFixLifetime(_ v: BridgedValue) -> Inst { make(.fixLifetimeInst, [v.obj]) }
  public func createDropDeinit(_ v: BridgedValue) -> Inst { make(.dropDeinitInst, [v.obj], v.getType()) }
  public func createEndCOWMutation(_ v: BridgedValue, _ keepUnique: Bool) -> Inst {
    make(.endCOWMutationInst, [v.obj], v.getType(), flag(NsilBit.keepUnique, keepUnique))
  }
  public func createEndCOWMutationAddr(_ v: BridgedValue) -> Inst { make(.endCOWMutationAddrInst, [v.obj]) }
  public func createEndFormalScope(_ v: BridgedValue) -> Inst { make(.endFormalScopeInst, [v.obj]) }
  public func createMarkDependence(_ v: BridgedValue, _ base: BridgedValue, _ k: Inst.MarkDependenceKind) -> Inst {
    createMarkDependence(v, base, v.getOwnership(), k)
  }
  public func createMarkDependence(_ v: BridgedValue, _ base: BridgedValue, _ o: BridgedValue.Ownership,
                                   _ k: Inst.MarkDependenceKind) -> Inst {
    make(.markDependenceInst, [v.obj, base.obj], v.getType()) {
      $0.storedOwnership = o
      $0.flags[NsilBit.dependence] = Int(k.rawValue)
    }
  }
  public func createMarkDependenceAddr(_ v: BridgedValue, _ base: BridgedValue, _ k: Inst.MarkDependenceKind) -> Inst {
    make(.markDependenceAddrInst, [v.obj, base.obj]) { $0.flags[NsilBit.dependence] = Int(k.rawValue) }
  }
  public func createMarkUninitialized(_ v: BridgedValue, _ kind: Int) -> Inst {
    make(.markUninitializedInst, [v.obj], v.getType()) { $0.flags[NsilBit.kind] = kind }
  }
  public func createMarkUnresolvedNonCopyableValue(_ v: BridgedValue, _ kind: Int, _ isStrict: Bool) -> Inst {
    make(.markUnresolvedNonCopyableValueInst, [v.obj], v.getType()) {
      $0.flags[NsilBit.kind] = kind
      $0.flags[NsilBit.checkStrict] = isStrict
    }
  }
  public func createDiagnose(_ v: BridgedValue, _ kind: Int) -> Inst { make(.diagnoseInst, [v.obj]) { $0.flags[NsilBit.kind] = kind } }
  public func createMakeBorrow(_ v: BridgedValue) -> Inst {
    make(.makeBorrowInst, [v.obj], BridgedType(ast.builtinBorrow(v.getType().ast)))
  }
  public func createMakeAddrBorrow(_ v: BridgedValue) -> Inst {
    make(.makeAddrBorrowInst, [v.obj], BridgedType(ast.builtinBorrow(v.getType().ast)))
  }

  // MARK: Memory

  public func createLoad(_ v: BridgedValue, _ ownership: Int) -> Inst {
    make(.loadInst, [v.obj], v.getType().getObjectType()) { $0.flags[NsilBit.ownership] = ownership }
  }
  public func createLoadBorrow(_ v: BridgedValue) -> Inst { make(.loadBorrowInst, [v.obj], v.getType().getObjectType()) }
  public func createStore(_ v: BridgedValue, _ dest: BridgedValue, _ ownership: Int) -> Inst {
    make(.storeInst, [v.obj, dest.obj]) { $0.flags[NsilBit.ownership] = ownership }
  }
  public func createAssign(_ v: BridgedValue, _ dest: BridgedValue, _ ownership: Int) -> Inst {
    make(.assignInst, [v.obj, dest.obj]) { $0.flags[NsilBit.ownership] = ownership }
  }
  public func createStoreBorrow(_ v: BridgedValue, _ dest: BridgedValue) -> Inst {
    make(.storeBorrowInst, [v.obj, dest.obj], dest.getType())
  }
  public func createCopyAddr(_ from: BridgedValue, _ to: BridgedValue, _ take: Bool, _ initialize: Bool) -> Inst {
    module.callLog?.copiesMade.append((regularLocation, from.obj, to.obj))
    return make(.copyAddrInst, [from.obj, to.obj]) { $0.flags[NsilBit.take] = take; $0.flags[NsilBit.initialize] = initialize }
  }
  public func createExplicitCopyAddr(_ from: BridgedValue, _ to: BridgedValue, _ take: Bool, _ initialize: Bool) -> Inst {
    make(.explicitCopyAddrInst, [from.obj, to.obj]) { $0.flags[NsilBit.take] = take; $0.flags[NsilBit.initialize] = initialize }
  }
  public func createDestroyAddr(_ v: BridgedValue) -> Inst { make(.destroyAddrInst, [v.obj]) }
  public func createEndAccess(_ v: BridgedValue) -> Inst { make(.endAccessInst, [v.obj]) }
  public func createDebugValue(_ v: BridgedValue, _ variable: BridgedSILDebugVariable) -> Inst {
    let e = NsilDebugExtra()
    e.variable = nsilShortened(variable, regularLocation, v.getType())
    return make(.debugValueInst, [v.obj], extra: e) { $0.flags[NsilBit.deref] = variable.isDeref }
  }
  public func createDebugStep() -> Inst {
    let i = make(.debugStepInst, [])
    // As if the pass that asked for it had erased it again.
    if module.leavesOutDebugSteps { module.eraseInst(i.obj) }
    return i
  }

  // MARK: Aggregates

  public func createStruct(_ t: BridgedType, _ e: BridgedValueArray) -> Inst { make(.structInst, e.objects, t) }
  public func createTuple(_ t: BridgedType, _ e: BridgedValueArray) -> Inst { make(.tupleInst, e.objects, t) }
  public func createStructExtract(_ v: BridgedValue, _ i: Int) -> Inst { make(.structExtractInst, [v.obj], field(v, i), index(i)) }
  public func createStructElementAddr(_ v: BridgedValue, _ i: Int) -> Inst {
    make(.structElementAddrInst, [v.obj], field(v, i).getAddressType(), index(i))
  }
  /// Field `i`, counted with those of the superclasses, which come first.
  public func createRefElementAddr(_ v: BridgedValue, _ i: Int) -> Inst {
    make(.refElementAddrInst, [v.obj], field(v, i).getAddressType(), index(i))
  }
  /// `accessKind`, `enforcement`: the raw values of BeginAccessInst's enums.
  public func createBeginAccess(_ v: BridgedValue, _ accessKind: Int, _ enforcement: Int) -> Inst {
    make(.beginAccessInst, [v.obj], v.getType()) { $0.flags[NsilBit.accessKind] = accessKind; $0.flags[NsilBit.enforcement] = enforcement }
  }
  public func createTupleExtract(_ v: BridgedValue, _ i: Int) -> Inst {
    make(.tupleExtractInst, [v.obj], v.getType().getTupleElementType(i), index(i))
  }
  public func createTupleElementAddr(_ v: BridgedValue, _ i: Int) -> Inst {
    make(.tupleElementAddrInst, [v.obj], v.getType().getTupleElementType(i).getAddressType(), index(i))
  }
  private func destructure(_ k: NsilInstKind, _ v: BridgedValue, _ types: [BridgedType]) -> Inst {
    let i = make(k, [v.obj])
    module.setResults(i.obj, types)
    let f = function
    for r in i.node.extra!.results {
      let n = r.getAs(NsilValueNode.self)
      n.storedOwnership = f == nil || n.nsilValueType.isTrivial(f!) ? .None : i.node.storedOwnership
    }
    return i
  }
  public func createDestructureStruct(_ v: BridgedValue) -> Inst {
    destructure(.destructureStructInst, v, (0 ..< v.getType().getNumNominalFields()).map { field(v, $0) })
  }
  public func createDestructureTuple(_ v: BridgedValue) -> Inst {
    let t = v.getType()
    return destructure(.destructureTupleInst, v, (0 ..< t.getNumTupleElements()).map { t.getTupleElementType($0) })
  }
  public func createProjectBox(_ v: BridgedValue, _ i: Int) -> Inst {
    let box = v.getType().getCanType()
    let t = function.map { BridgedType.getBoxFieldType(box, i, $0) } ?? module.typeInGlobal { BridgedType.getBoxFieldType(box, i, $0) }
    return make(.projectBoxInst, [v.obj], t.getAddressType(), index(i))
  }
  public func createObject(_ t: BridgedType, _ e: BridgedValueArray, _ numBaseElements: Int) -> Inst {
    make(.objectInst, e.objects, t, location: artificialLocation, index(numBaseElements))
  }
  public func createVector(_ e: BridgedValueArray) -> Inst {
    let o = e.objects
    return make(.vectorInst, o, o.first.map { BridgedValue(obj: $0).getType() } ?? BridgedType(ast.errorType), location: artificialLocation)
  }
  public func createVectorBaseAddr(_ v: BridgedValue) -> Inst {
    let n = v.getType().ast.node
    let element = n.kind == .builtinFixedArray ? ast.lower(n.children[1], opaquePattern: true) : v.getType().ast
    return make(.vectorBaseAddrInst, [v.obj], BridgedType(element, isAddress: true))
  }
  public func createEnum(_ i: Int, _ payload: OptionalBridgedValue, _ t: BridgedType) -> Inst {
    module.callLog?.enumsMade.append((regularLocation, t.opaqueValue))
    return make(.enumInst, payload.obj.map { [$0] } ?? [], t, index(i))
  }
  public func createUncheckedEnumData(_ v: BridgedValue, _ i: Int, _ t: BridgedType) -> Inst {
    make(.uncheckedEnumDataInst, [v.obj], t, index(i))
  }
  public func createUncheckedTakeEnumDataAddr(_ v: BridgedValue, _ i: Int) -> Inst {
    make(.uncheckedTakeEnumDataAddrInst, [v.obj], payload(v, i).getAddressType(), index(i))
  }
  public func createUncheckedInPlaceEnumDataAddr(_ v: BridgedValue, _ i: Int) -> Inst {
    make(.uncheckedInPlaceEnumDataAddrInst, [v.obj], payload(v, i).getAddressType(), index(i))
  }
  public func createUncheckedBorrowEnumDataAddr(_ v: BridgedValue, _ scratch: BridgedValue, _ i: Int) -> Inst {
    make(.uncheckedBorrowEnumDataAddrInst, [v.obj, scratch.obj], payload(v, i).getAddressType(), index(i))
  }
  public func createInitEnumDataAddr(_ v: BridgedValue, _ i: Int, _ t: BridgedType) -> Inst {
    make(.initEnumDataAddrInst, [v.obj], t.getAddressType(), index(i))
  }
  public func createInitExistentialRef(_ v: BridgedValue, _ t: BridgedType, _ concrete: BridgedCanType,
                                       _ c: BridgedConformanceArray) -> Inst {
    make(.initExistentialRefInst, [v.obj], t, mentions: [concrete.getRawType()], extra: detail([concrete], conformances: c))
  }
  public func createInitExistentialMetatype(_ v: BridgedValue, _ t: BridgedType, _ c: BridgedConformanceArray) -> Inst {
    make(.initExistentialMetatypeInst, [v.obj], t, mentions: [t.ast], extra: detail(conformances: c))
  }
  public func createScalarPackIndex(_ i: Int, _ pack: BridgedCanType) -> Inst {
    make(.scalarPackIndexInst, [], builtin(.builtinPackIndex), mentions: [pack.getRawType()], extra: detail([pack]), index(i))
  }
  public func createPackElementGet(_ i: BridgedValue, _ pack: BridgedValue, _ t: BridgedType) -> Inst {
    make(.packElementGetInst, [i.obj, pack.obj], t, mentions: [t.ast])
  }
  public func createPackElementSet(_ v: BridgedValue, _ i: BridgedValue, _ pack: BridgedValue) -> Inst {
    make(.packElementSetInst, [v.obj, i.obj, pack.obj])
  }

  // MARK: Applies

  private func applyExtra(_ callee: BridgedValue, _ subs: BridgedSubstitutionMap, _ s: BridgedGenericSpecializationInformation,
                          _ from: OptionalBridgedInstruction, _ count: Int) -> (extra: NsilApplyExtra?, type: BridgedASTType) {
    let type = callee.getType().ast, substituted = type.nsilSubstGenericArgs(subs)
    var locations = from.obj.flatMap { nsilInst($0).applyExtra?.argumentLocations } ?? []
    if locations.count != count { locations = [] }
    if substituted.type == type.type && s.data == nil && locations.isEmpty { return (nil, type) }
    let e = NsilApplyExtra()
    if substituted.type != type.type { e.substitutedType = substituted }
    e.specialization = s.data
    e.argumentLocations = locations
    return (e, substituted)
  }
  private func configureApply(_ subs: BridgedSubstitutionMap, _ nonThrowing: Bool, _ nonAsync: Bool) -> (NsilInstNode) -> () {
    {
      $0.nsilPayload = Int(bitPattern: subs.map)
      $0.flags[NsilBit.nonThrowing] = nonThrowing
      $0.flags[NsilBit.nonAsync] = nonAsync
    }
  }
  public func createApply(_ callee: BridgedValue, _ subs: BridgedSubstitutionMap, _ arguments: BridgedValueArray,
                          _ isNonThrowing: Bool, _ isNonAsync: Bool, _ s: BridgedGenericSpecializationInformation,
                          _ from: OptionalBridgedInstruction) -> Inst {
    let (e, t) = applyExtra(callee, subs, s, from, arguments.count)
    return make(.applyInst, [callee.obj] + arguments.objects, nsilResultType(t, module.hasLoweredAddresses),
                mentions: [t] + subs.replacements, extra: e, configureApply(subs, isNonThrowing, isNonAsync))
  }
  public func createTryApply(_ callee: BridgedValue, _ subs: BridgedSubstitutionMap, _ arguments: BridgedValueArray,
                             _ normal: BridgedBasicBlock, _ error: BridgedBasicBlock, _ isNonAsync: Bool,
                             _ s: BridgedGenericSpecializationInformation, _ from: OptionalBridgedInstruction) -> Inst {
    let (e, t) = applyExtra(callee, subs, s, from, arguments.count)
    let i = make(.tryApplyInst, [callee.obj] + arguments.objects, mentions: [t] + subs.replacements, extra: e,
                 configureApply(subs, false, isNonAsync))
    module.setSuccessors(i.obj, [normal.obj, error.obj])
    return i
  }
  public func createBeginApply(_ callee: BridgedValue, _ subs: BridgedSubstitutionMap, _ arguments: BridgedValueArray,
                               _ isNonThrowing: Bool, _ isNonAsync: Bool, _ s: BridgedGenericSpecializationInformation,
                               _ from: OptionalBridgedInstruction) -> Inst {
    let (e, t) = applyExtra(callee, subs, s, from, arguments.count)
    let i = make(.beginApplyInst, [callee.obj] + arguments.objects, mentions: [t] + subs.replacements, extra: e,
                 configureApply(subs, isNonThrowing, isNonAsync))
    module.setBeginApplyResults(i.obj, t, function)
    return i
  }
  public func createEndApply(_ token: BridgedValue) -> Inst {
    // The result of the call, which upstream's bridge gives as an empty tuple.
    make(.endApplyInst, [token.obj], emptyTuple)
  }
  public func createAbortApply(_ token: BridgedValue) -> Inst { make(.abortApplyInst, [token.obj]) }
  public func createPartialApply(_ callee: BridgedValue, _ captured: BridgedValueArray, _ convention: BridgedArgumentConvention,
                                 _ subs: BridgedSubstitutionMap, _ hasUnknownIsolation: Bool, _ isOnStack: Bool, _ isNested: Bool,
                                 _ hasExecutionSemantics: Bool, _ semantics: swift.ExecutionSemantics,
                                 _ from: OptionalBridgedInstruction) -> Inst {
    let (e, t) = applyExtra(callee, subs, BridgedGenericSpecializationInformation(), from, captured.count)
    let result = nsilPartialApplyType(t, captured.count, convention, isOnStack: isOnStack, erasedIsolation: !hasUnknownIsolation,
                                      hasExecutionSemantics ? semantics : nil)
    return make(.partialApplyInst, [callee.obj] + captured.objects, BridgedType(result), mentions: [t] + subs.replacements, extra: e) {
      $0.nsilPayload = Int(bitPattern: subs.map)
      $0.flags[NsilBit.onStack] = isOnStack
      $0.flags[NsilBit.notNested] = !isNested
      $0.flags[NsilBit.unknownIsolation] = hasUnknownIsolation
    }
  }

  // MARK: Terminators

  public func createReturn(_ v: BridgedValue) -> Inst { make(.returnInst, [v.obj], location: returnLocation) }
  /// With the borrows that the caller ends.
  public func createReturnBorrow(_ v: BridgedValue, _ enclosing: [BridgedValue]) -> Inst {
    make(.returnBorrowInst, [v.obj] + enclosing.map { $0.obj }, location: returnLocation)
  }
  public func createThrow(_ v: BridgedValue) -> Inst { make(.throwInst, [v.obj]) }
  public func createUnreachable() -> Inst {
    if let function, function.hasOwnership() { function.obj.getAs(NsilFunctionNode.self).needCompleteLifetimes = true }
    return make(.unreachableInst, [], location: loc.location)
  }
  public func createBranch(_ b: BridgedBasicBlock, _ arguments: BridgedValueArray) -> Inst {
    let i = make(.branchInst, arguments.objects)
    module.setSuccessors(i.obj, [b.obj])
    return i
  }
  public func createCondBranch(_ c: BridgedValue, _ t: BridgedBasicBlock, _ f: BridgedBasicBlock) -> Inst {
    let i = make(.condBranchInst, [c.obj])
    module.setSuccessors(i.obj, [t.obj, f.obj])
    return i
  }
  private func switchEnum(_ k: NsilInstKind, _ v: BridgedValue, _ def: OptionalBridgedBasicBlock,
                          _ cases: UnsafeRawPointer?, _ count: Int) -> Inst {
    let d = NsilDetailExtra()
    var targets: [SwiftObject] = []
    for i in 0 ..< count {      // an array of (Int, BasicBlock)
      let c = cases!.assumingMemoryBound(to: (Int, BridgedBasicBlock).self)[i]
      d.indices.append(c.0)
      targets.append(c.1.obj)
    }
    if let b = def.obj { targets.append(b) }
    let i = make(k, [v.obj], extra: d, flag(NsilBit.hasDefault, def.obj != nil))
    module.setSuccessors(i.obj, targets)
    return i
  }
  public func createSwitchEnumInst(_ v: BridgedValue, _ def: OptionalBridgedBasicBlock, _ cases: UnsafeRawPointer?, _ n: Int) -> Inst {
    let i = switchEnum(.switchEnumInst, v, def, cases, n)
    // deriveForwardingOwnership in SILBuilder.cpp
    if v.getOwnership() == .None, let f = function, !v.getType().isTrivial(f) { i.node.storedOwnership = .Owned }
    return i
  }
  public func createSwitchEnumAddrInst(_ v: BridgedValue, _ def: OptionalBridgedBasicBlock, _ cases: UnsafeRawPointer?, _ n: Int) -> Inst {
    switchEnum(.switchEnumAddrInst, v, def, cases, n)
  }

  /// A value for each case, the one for all other cases last. The enum may be in memory.
  public func createSelectEnum(_ v: BridgedValue, _ t: BridgedType, _ cases: [(index: Int, value: BridgedValue)], _ def: OptionalBridgedValue) -> Inst {
    let d = NsilDetailExtra()
    d.indices = cases.map { $0.index }
    var operands = [v.obj] + cases.map { $0.value.obj }
    if let x = def.obj { operands.append(x) }
    return make(v.getType().isAddress() ? .selectEnumAddrInst : .selectEnumInst, operands, t, extra: d, flag(NsilBit.hasDefault, def.obj != nil))
  }

  /// Destroys what a partial_apply captured with an owned or guaranteed convention
  /// (`emitDestroyValueOperation` for each; addresses with destroy_addr).
  public func destroyCapturedArgs(_ p: Inst) {
    let f = p.ApplySite_getSubstitutedCalleeType().node.function!
    let first = p.PartialApply_getCalleeArgIndexOfFirstAppliedArg()
    guard let g = function else { return }
    for i in 0 ..< p.PartialApplyInst_numArguments() {
      let v = p.operand(i + 1), c = nsilArgumentConvention(f, first + i, module.hasLoweredAddresses)
      if v.getType().isTrivial(g) { continue }
      switch c {
      case .Indirect_In, .Indirect_In_Guaranteed: if v.getType().isAddress() { _ = createDestroyAddr(v) }
      case .Direct_Owned, .Direct_Guaranteed, .Direct_Unowned:
        _ = g.hasOwnership() ? createDestroyValue(v, false) : createReleaseValue(v)
      default: break
      }
    }
  }
}

// MARK: - Result types

/// SILBuilder::getPartialApplyResultType: the callee without its last `count`
/// parameters, thick, and without pattern substitutions.
func nsilPartialApplyType(_ t: BridgedASTType, _ count: Int, _ convention: BridgedArgumentConvention, isOnStack: Bool,
                          erasedIsolation: Bool, _ semantics: swift.ExecutionSemantics?) -> BridgedASTType {
  // `@substituted <A> (A, A) -> () for <Int>` stays that.
  let c = t.node.function!.copy()
  c.parameters = Array(c.parameters.dropLast(count))
  // The thunk retains or lifetime-extends what the callee returns unowned.
  for i in c.results.indices {
    if c.results[i].convention == .Autoreleased { c.results[i].convention = .Owned }
    if c.results[i].convention == .UnownedInnerPointer { c.results[i].convention = .Unowned }
  }
  c.representation = .Thick
  c.witnessConformance = BridgedConformance()
  c.isPseudogeneric = false
  c.hasSelf = false
  c.calleeConvention = convention
  c.isNoEscape = isOnStack
  c.executionSemantics = semantics
  if !erasedIsolation { c.hasErasedIsolation = false }
  return t.node.context.silFunctionType(c)
}

extension NsilModule {
  /// Some type questions need a function; a global's initialiser has none.
  func typeInGlobal<T>(_ body: (BridgedFunction) -> T) -> T {
    if globalTypeFunction == nil {
      let f = Function()
      f.nsilModule = Unmanaged.passUnretained(self)
      f.nameIdentifier = ast.identifier("<global initializer>")
      f.nsilType = ast.silFunctionType(NsilFunctionInfo())
      globalTypeFunction = SwiftObject(f)
    }
    return body(BridgedFunction(obj: globalTypeFunction!))
  }

  /// The yielded values, the token, and the allocation of a coroutine that allocates its
  /// own frame.
  func setBeginApplyResults(_ p: SwiftObject, _ callee: BridgedASTType, _ f: BridgedFunction?) {
    let info = callee.node.function!
    var types: [BridgedType] = [], ownership: [BridgedValue.Ownership] = []
    for y in info.yields {
      let t = BridgedType(y.type.getRawType().substLowered(info.patternSubstitutions), isAddress: nsilIsIndirect(y.convention, hasLoweredAddresses))
      types.append(t)
      ownership.append(f.map { BridgedValueOwnership_init($0, t, y.convention) } ?? .None)
    }
    // The token stands for the borrow scope of the arguments: end_apply ends its lifetime.
    types.append(BridgedType(ast.builtinType(.builtinSILToken)))
    ownership.append(.Guaranteed)
    if info.coroutineKind == 3 {
      types.append(BridgedType(ast.builtinType(.builtinSILToken), isAddress: true))
      ownership.append(.None)
    }
    setResults(p, types)
    for (r, o) in zip(nsilInst(p).extra!.results, ownership) { r.getAs(NsilValueNode.self).storedOwnership = o }
  }
}

/// The builtins by the hash of their name. No two have the same (nativesil_tests3.swift).
private let nsilBuiltinNames: (kinds: [UInt64: UInt16], longest: Int) = {
  var kinds: [UInt64: UInt16] = [:], longest = 0
  for i in 1 ..< BridgedInstruction.BuiltinValueKind.nsilCount {
    let b = BridgedStringRef(BridgedInstruction.BuiltinValueKind(rawValue: UInt16(i))!.baseName)
    var h = NsilHash()
    for j in 0 ..< b.count { h.add(Int(b.data![j])) }
    kinds[h.value] = UInt16(i)
    longest = max(longest, b.count)
  }
  return (kinds, longest)
}()

extension BridgedInstruction.BuiltinValueKind {
  /// `cmp_eq_Int64` is `cmp_eq` with a type suffix. LLVM intrinsics (`int_...`) and unknown
  /// names are `.None`. Upstream: getBuiltinValueKind in lib/AST/Builtins.cpp.
  static func nsilFind(_ name: BridgedStringRef) -> BridgedInstruction.BuiltinValueKind {
    // The longest known name of which `name` is a continuation with "_". A name that is
    // longer than all known ones can't be a known one, so there are few prefixes to try.
    var h = NsilHash(), best = BridgedInstruction.BuiltinValueKind.None
    for i in 0 ..< min(name.count, nsilBuiltinNames.longest) {
      h.add(Int(name.data![i]))
      if i + 1 < name.count && name.data![i + 1] != 95 { continue }
      guard let k = nsilBuiltinNames.kinds[h.value].flatMap({ BridgedInstruction.BuiltinValueKind(rawValue: $0) }) else { continue }
      if BridgedStringRef(data: name.data, count: i + 1).isSame(BridgedStringRef(k.baseName)) { best = k }
    }
    return best
  }
}

// MARK: - Any instruction

/// Everything an instruction can say, for clients that make arbitrary ones, such as the
/// reader of SIL text. Only what the kind uses is looked at. Flags are given as raw bits
/// (`NsilBit`), indices as `small`.
public struct NsilInstSpec {
  public var kind: NsilInstKind
  public var location = BridgedLocation()
  public var operands: [Value] = []
  /// The result types: one for a single-value instruction. Ownership of the results of
  /// a multi-value instruction, if it is not what follows from the operands.
  public var types: [BridgedType] = []
  public var resultOwnership: [Ownership]? = nil
  public var successors: [BasicBlock] = []
  public var flags: UInt32 = 0
  public var small = 0
  /// The integer value or the alignment; text and references have their own fields.
  public var payload = 0
  public var text: BridgedStringRef? = nil
  public var function: Function? = nil
  public var global: GlobalVariable? = nil
  public var decl: Decl? = nil
  public var formalTypes: [BridgedASTType] = []
  public var loweredTypes: [BridgedType] = []
  public var indices: [Int] = []
  public var words: [UInt] = []
  public var conformances: [BridgedConformance] = []
  public var member: BridgedDeclRef? = nil
  public var substitutions = BridgedSubstitutionMap()
  public var environment: BridgedGenericEnvironment? = nil
  public var variable: BridgedSILDebugVariable? = nil
  public var keyPathFunctions: [[Function]]? = nil
  /// The whole pattern; `keyPathFunctions` follow from it.
  public var keyPath: NsilKeyPathPattern? = nil
  /// The values that define the opened types that the instruction mentions, if the client
  /// knows them. Otherwise they are looked up among the registered archetypes.
  public var typeDependentOperands: [Value]? = nil
  /// Instead of the ownership that follows from the operands.
  public var forwardingOwnership: Ownership? = nil
  /// What the text says and nothing here represents, to be printed again.
  public var attributes: [BridgedStringRef] = []
  public init(_ k: NsilInstKind) { kind = k }
}

extension NsilInstKind {
  /// Whether upstream gives it operands for the opened types that it mentions
  /// (`collectTypeDependentOperands`). Others take their types from their operands.
  var hasTypeDependentOperands: Bool {
    switch self {
    case .allocStackInst, .allocPackInst, .allocRefInst, .allocRefDynamicInst, .allocBoxInst, .allocExistentialBoxInst, .bindMemoryInst,
         .tailAddrInst, .applyInst, .beginApplyInst, .tryApplyInst, .partialApplyInst, .builtinInst, .metatypeInst, .witnessMethodInst,
         .objCMethodInst, .initExistentialAddrInst, .initExistentialValueInst, .initExistentialRefInst, .initExistentialMetatypeInst,
         .uncheckedRefCastInst, .uncheckedValueCastInst, .uncheckedAddrCastInst, .uncheckedTrivialBitCastInst, .uncheckedBitwiseCastInst,
         .upcastInst, .convertFunctionInst, .convertEscapeToNoEscapeInst, .thinToThickFunctionInst, .unconditionalCheckedCastInst,
         .unconditionalCheckedCastAddrInst, .uncheckedRefCastAddrInst, .checkedCastBranchInst, .checkedCastAddrBranchInst, .keyPathInst,
         .packLengthInst, .dynamicPackIndexInst, .packPackIndexInst, .scalarPackIndexInst, .openPackElementInst, .packElementGetInst,
         .tuplePackElementAddrInst, .tuplePackExtractInst, .typeValueInst, .thunkInst: return true
    default: return false
    }
  }
}

extension NsilModule {
  /// Makes the instruction and adds it to the end of the block. The caller has checked
  /// the numbers of operands, types and successors against the kind; nil if one of them
  /// can't be right.
  public func append(_ s: NsilInstSpec, to block: BasicBlock) -> Instruction? {
    let category = s.kind.category
    if category == .single && s.types.count != 1 { return nil }
    if category != .term && !s.successors.isEmpty { return nil }
    var isApply = false
    switch s.kind {
    case .applyInst, .tryApplyInst, .beginApplyInst, .partialApplyInst:
      isApply = true
      guard let c = s.operands.first, c.bridged.getType().ast.isLoweredFunction() else { return nil }
    case .functionRefInst, .dynamicFunctionRefInst, .previousDynamicFunctionRefInst: if s.function == nil { return nil }
    case .globalAddrInst, .globalValueInst, .allocGlobalInst: if s.global == nil { return nil }
    case .classMethodInst, .superMethodInst, .objCMethodInst, .objCSuperMethodInst, .comMethodInst, .dynamicMethodBranchInst:
      if s.member == nil { return nil }
    case .witnessMethodInst: if s.member == nil || s.conformances.count != 1 || s.formalTypes.isEmpty { return nil }
    case .unconditionalCheckedCastInst, .unconditionalCheckedCastAddrInst, .checkedCastBranchInst: if s.formalTypes.count != 2 { return nil }
    case .checkedCastAddrBranchInst: if s.formalTypes.count != 2 || s.loweredTypes.isEmpty { return nil }
    case .switchEnumInst, .switchEnumAddrInst:
      if s.successors.count != s.indices.count + (s.flags >> UInt32(NsilBit.hasDefault) & 1 != 0 ? 1 : 0) { return nil }
    default: break
    }

    var extra: NsilInstExtra? = nil
    let operands = s.operands.map { $0.bridged.obj }
    if isApply {
      let t = s.operands[0].bridged.getType().ast, u = t.nsilSubstGenericArgs(s.substitutions)
      if t.type != u.type { let e = NsilApplyExtra(); e.substitutedType = u; extra = e }
    } else if let v = s.variable {
      let e = NsilDebugExtra(); e.variable = v; extra = e
    } else if !s.formalTypes.isEmpty || !s.loweredTypes.isEmpty || !s.indices.isEmpty || !s.words.isEmpty || !s.conformances.isEmpty
                || s.member != nil || !s.substitutions.isEmpty() || s.environment != nil || s.keyPathFunctions != nil || s.keyPath != nil
                || s.kind == .switchEnumInst || s.kind == .switchEnumAddrInst {
      let e = NsilDetailExtra()
      e.types = s.formalTypes; e.loweredTypes = s.loweredTypes; e.indices = s.indices; e.words = s.words
      e.conformances = s.conformances; e.member = s.member; e.substitutions = s.substitutions; e.environment = s.environment
      e.keyPath = s.keyPath
      if let k = s.keyPath?.components.map({ $0.functions }) ?? s.keyPathFunctions { e.hasPattern = true; e.components = k.map { $0.map { SwiftObject($0) } } }
      extra = e
    }
    if !s.attributes.isEmpty {
      if extra == nil { extra = NsilInstExtra() }
      extra!.attributes = s.attributes
    }

    var dependent = s.typeDependentOperands?.map { $0.bridged.obj } ?? []
    if s.typeDependentOperands == nil && s.kind.hasTypeDependentOperands {
      let mentioned = (isApply ? [s.operands[0].bridged.getType().ast.nsilSubstGenericArgs(s.substitutions)] : [])
        + s.formalTypes + s.loweredTypes.map { $0.ast } + s.substitutions.replacements + (s.kind.category == .single ? [s.types[0].ast] : [])
      dependent = typeDependentOperands(mentioned, in: block.bridged.node.isInGlobal || block.bridged.node.parent == nil ? nil : block.bridged.getFunction().node)
    }
    let p = makeInst(s.kind, s.location.location, operands: operands, typeDependent: dependent,
                     type: category == .single ? s.types[0] : BridgedType(), extra: extra)
    let n = nsilInst(p)
    n.flags.bits = s.flags & ~5
    n.small = Int32(clamping: s.small)
    n.nsilPayload = s.payload
    if let t = s.text { n.setPayload(ast.intern(t).str()) }
    if s.kind == .builtinInst { n.flags[NsilBit.builtinID] = Int(BridgedInstruction.BuiltinValueKind.nsilFind(n.payloadText).rawValue) }
    if let f = s.function { n.setPayload(SwiftObject(f)) }
    if let g = s.global { n.setPayload(SwiftObject(g)) }
    if let d = s.decl { n.setPayload(SwiftObject(d)) }
    if isApply { n.nsilPayload = Int(bitPattern: s.substitutions.map) }
    let i = BridgedInstruction(p)
    if let o = s.forwardingOwnership { n.storedOwnership = o._bridged } else if s.kind == .markDependenceInst {
      n.storedOwnership = s.operands[0].bridged.getOwnership()
    } else if i.shouldBeForwarding() { n.storedOwnership = nsilForwardedOwnership(operands) }
    n.retainReferencedFunctions()

    let b = block.bridged
    let f: BridgedFunction? = b.node.isInGlobal ? nil : b.getFunction()
    if s.forwardingOwnership == nil && !b.node.isDebugReconstruction { nsilForwardToInit(n, f) }
    if category == .multiple {
      if s.kind == .beginApplyInst { setBeginApplyResults(p, i.ApplySite_getSubstitutedCalleeType().getRawType(), f) } else {
        setResults(p, s.types)
        for (k, r) in n.extra!.results.enumerated() {
          let v = r.getAs(NsilValueNode.self)
          if let o = s.resultOwnership, k < o.count { v.storedOwnership = o[k]._bridged } else if let f {
            // begin_cow_mutation returns an owned buffer.
            v.storedOwnership = v.nsilValueType.isTrivial(f) ? .None : s.kind == .beginCOWMutationInst ? .Owned : n.storedOwnership
          }
        }
      }
    }
    if category == .term { setSuccessors(p, s.successors.map { $0.bridged.obj }) }
    if let e = s.environment { registerArchetype(e, p) }
    insert(p, in: b.obj, before: nil)
    return p.getAs(Instruction.self)
  }
}

// MARK: - The order of uses and predecessors

extension NsilModule {
  /// New uses and predecessors go to the front of their list, as upstream's do. A pass that
  /// walks a list sees its order, so a client that reads SIL can restore the original one.
  /// False if `uses` is not exactly what uses the value now; nothing is changed then.
  public func setUseOrder(of value: Value, _ uses: [Operand]) -> Bool {
    let v = value.bridged.obj
    if !nsilIsPermutation(uses.map { $0.bridged.op }, first: v.getAs(NsilValueNode.self).firstUse, next: { $0.pointee.nextUse }) { return false }
    for u in uses { u.bridged.op.unlink() }
    for u in uses.reversed() { u.bridged.op.link(to: v) }
    return true
  }
  /// The predecessors with an edge each: a block with two edges to `block` is there twice.
  public func setPredecessorOrder(of block: BasicBlock, _ predecessors: [BasicBlock]) -> Bool {
    let b = block.bridged.obj
    var edges: [UnsafeMutablePointer<NsilSuccessor>] = []
    var s = nsilBlock(b).firstPred
    while let e = s { edges.append(e); s = e.pointee.next }
    if edges.count != predecessors.count { return false }
    var order: [UnsafeMutablePointer<NsilSuccessor>] = []
    var byBlock: [SwiftObject: [UnsafeMutablePointer<NsilSuccessor>]] = [:]
    for e in edges.reversed() { byBlock[e.pointee.terminator.getAs(NsilInstNode.self).parent!, default: []].append(e) }
    for p in predecessors {
      guard let e = byBlock[p.bridged.obj]?.popLast() else { return false }
      order.append(e)
    }
    for e in edges { e.unlink() }
    for e in order.reversed() { e.link(to: b) }
    return true
  }
}

private func nsilIsPermutation<T>(_ list: [UnsafeMutablePointer<T>], first: UnsafeMutablePointer<T>?,
                                  next: (UnsafeMutablePointer<T>) -> UnsafeMutablePointer<T>?) -> Bool {
  var left = Set(list)
  if left.count != list.count { return false }
  var p = first
  while let q = p { if left.remove(q) == nil { return false }; p = next(q) }
  return left.isEmpty
}
