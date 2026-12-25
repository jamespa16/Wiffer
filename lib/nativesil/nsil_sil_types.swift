// SIL types: a canonical AST type and whether it is an address. The Swift side of
// BridgedType and the function type parts of include/swift/SIL/SILBridging.h.

// MARK: - Properties of types

extension NsilASTContext {
  /// Triviality and the rest, as lib/SIL/IR/TypeLowering.cpp (TypeClassifierBase)
  /// has them. Cached per type until a declaration changes. A type that is too deep, or
  /// contains itself, counts as one of unknown layout.
  func properties(of t: BridgedASTType) -> NsilTypeProperties {
    let n = t.node
    if n.propertiesGeneration == generation && n.properties.contains(.valid) { return n.properties }
    if propertyDepth == 0 { propertyBudget = 200_000 }
    propertyBudget -= 1
    let isComputing = n.propertiesGeneration == generation && n.properties.contains(.computing)
    if isComputing || propertyDepth > 400 || propertyBudget < 0 { return [.unknownLayout, .addressOnly] }
    n.properties = .computing
    n.propertiesGeneration = generation
    propertyDepth += 1
    var p = computeProperties(t)
    propertyDepth -= 1
    p.remove(.computing)
    if p.contains(.nonEscapable) && p.contains(.trivial) && ![.builtinBorrow, .tuple, .builtinFixedArray, .packExpansion].contains(n.kind) {
      // A non-escapable value is not trivial, or lifetimes could not be tracked. But a
      // Builtin.Borrow is, and so is what consists only of those.
      p.remove(.trivial); p.insert(.trivialButNonEscapable)
    }
    switch n.kind {
    case .tuple, .builtinFixedArray, .packExpansion, .moveOnlyWrapped, .nominal: break      // as their parts
    default: if !p.contains(.trivial) { p.insert(.lexical) }
    }
    p.insert(.valid)
    n.properties = p
    return p
  }

  private func aggregate(_ parts: [BridgedASTType]) -> NsilTypeProperties {
    var r: NsilTypeProperties = [.trivial, .empty]
    var onlyNonEscapable = false
    for x in parts {
      let p = properties(of: x)
      if !p.contains(.trivial) {
        if p.contains(.trivialButNonEscapable) { onlyNonEscapable = true } else { r.remove(.trivial) }
      }
      if !p.contains(.empty) { r.remove(.empty) }
      r.formUnion(p.intersection([.containsRawPointer, .addressOnly, .moveOnly, .nonEscapable, .customDeinit,
                                  .addressableForDeps, .unknownLayout, .lexical]))
    }
    if onlyNonEscapable {
      r.insert(.nonEscapable)
      if r.contains(.trivial) { r.remove(.trivial); r.insert(.trivialButNonEscapable) }
    }
    return r
  }

  private func computeProperties(_ t: BridgedASTType) -> NsilTypeProperties {
    let n = t.node
    switch n.kind {
    case .error, .builtinInteger, .builtinIntegerLiteral, .builtinWord, .builtinFloat, .builtinRawUnsafeContinuation,
         .builtinJob, .builtinExecutor, .builtinPackIndex, .builtinSILToken, .builtinVector, .metatype,
         .existentialMetatype, .integer, .unmanagedStorage:
      return .trivial
    case .builtinRawPointer: return [.trivial, .containsRawPointer]
    case .builtinNativeObject, .builtinBridgeObject, .builtinImplicitActor, .unownedStorage, .box: return [.customDeinit]
    case .builtinUnsafeValueBuffer, .builtinDefaultActorStorage, .builtinNonDefaultDistributedActorStorage:
      return [.addressOnly, .customDeinit]
    case .weakStorage: return [.addressOnly, .customDeinit]
    case .blockStorage: return [.addressOnly, .customDeinit]
    case .builtinBorrow:
      // A copy of the value or its address, so of unknown layout if the value's is unknown.
      let r = properties(of: n.children[0]), isOpaque = !n.contents.isDisjoint(with: [.archetype, .typeParameter]) || r.contains(.unknownLayout)
      return isOpaque && r.contains(.addressOnly) && !r.contains(.addressableForDeps) ? [.trivial, .nonEscapable, .addressOnly] : [.trivial, .nonEscapable]
    case .builtinFixedArray:
      var p = aggregate([n.children[1]])
      p.insert(.addressableForDeps)
      let size = n.children[0].node
      // BuiltinFixedArrayType::MaximumLoadableSize
      if size.kind != .integer || size.a > 4096 { p.insert(.addressOnly) }
      if !(size.kind == .integer && size.a == 0) { p.remove(.empty) }
      return p
    case .pack, .silPack: return [.addressOnly, .customDeinit]
    case .packExpansion:
      var p = properties(of: n.children[0])
      p.insert(.addressOnly); p.remove(.empty)
      return p
    case .tuple: return aggregate(n.children)
    case .moveOnlyWrapped:
      // Never trivial, or the wrapper would have no effect.
      var p = properties(of: n.children[0])
      p.remove(.trivial); p.insert(.moveOnly)
      return p
    case .function, .silFunction:
      let f = n.function!
      var p: NsilTypeProperties = f.representation == .Thick || f.representation == .Block ? [.customDeinit] : .trivial
      if f.executionSemantics != nil { p.insert(.moveOnly) }
      return p
    case .dynamicSelf: return [.customDeinit]
    case .existential:
      var p: NsilTypeProperties = [.customDeinit]
      if !t.isClassExistential() && !isErrorExistential(t) { p.insert(.addressOnly) }
      if n.a & NsilExistentialFlags.noCopy != 0 { p.insert(.moveOnly) }
      if n.a & NsilExistentialFlags.noEscape != 0 { p.insert(.nonEscapable) }
      return p
    case .archetype: return typeParameterProperties(n.children[0], n.signature)
    case .genericParam, .dependentMember: return [.addressOnly, .customDeinit, .unknownLayout]
    case .nominal: return nominalProperties(t, n)
    }
  }

  private func isErrorExistential(_ t: BridgedASTType) -> Bool {
    let p = t.node.protocols
    return p.count == 1 && isStdlibDecl(p[0], "Error")
  }

  private func typeParameterProperties(_ t: BridgedASTType, _ sig: BridgedGenericSignature) -> NsilTypeProperties {
    if sig.requiresClass(t) { return [.customDeinit] }
    if sig.impl == nil { return [.addressOnly, .customDeinit] }
    // Also what a protocol says about its associated types.
    var inverses = NsilTypeProperties(), known: NsilTypeProperties?, isCopyable = false, isEscapable = false
    sig.forEachRequirement(of: t) { r in
      switch r {
      case .layout(_, let name, _):
        if name.str().isSame(BridgedStringRef("~Copyable")) { inverses.insert(.moveOnly) }
        else if name.str().isSame(BridgedStringRef("~Escapable")) { inverses.insert(.nonEscapable) }
        else if !name.isEmpty && !name.str().isSame(BridgedStringRef("_UnknownLayout")) && known == nil { known = [.trivial] }   // _Trivial(N) and the like
      case .conformance(_, let p):
        if isStdlibDecl(p, "BitwiseCopyable") { if known == nil { known = [.trivial, .addressOnly, .lexical] } }
        else if isStdlibDecl(p, "Copyable") { isCopyable = true } else if isStdlibDecl(p, "Escapable") { isEscapable = true }
      default: break
      }
    }
    if let known { return known }
    if isCopyable { inverses.remove(.moveOnly) }
    if isEscapable { inverses.remove(.nonEscapable) }
    return inverses.union([.addressOnly, .customDeinit])
  }

  private func nominalProperties(_ t: BridgedASTType, _ n: NsilTypeNode) -> NsilTypeProperties {
    guard let d = n.decl.decl as? NominalTypeDecl else { return [.unknownLayout] }
    let i = d.nsilResolve()
    if d is ClassDecl {
      let p: NsilTypeProperties = i.traits.contains(.eagerMove) ? [.customDeinit] : [.customDeinit, .lexical]
      return i.traits.contains(.moveOnly) ? p.union(.moveOnly) : p
    }
    if d is ProtocolDecl {
      return t.isClassExistential() || isErrorExistential(t) ? [.customDeinit, .lexical] : [.addressOnly, .customDeinit, .lexical]
    }
    var p: NsilTypeProperties
    if i.layoutKnown {
      let subs = t.getContextSubstitutionMap()
      if d is EnumDecl {
        p = aggregate(i.cases.compactMap { c in
          c.nsilInterfaceType.type == nil ? nil : c.nsilInterfaceType.subst(subs)
        })
        p.remove(.empty)
      } else {
        p = aggregate(i.fields.map { $0.nsilInterfaceType.subst(subs) })
      }
    } else if i.traitsKnown {
      p = i.traits.contains(.trivial) ? .trivial : [.customDeinit, .lexical]
      if i.traits.contains(.addressOnly) { p.insert(.addressOnly) }
      if i.traits.contains(.containsRawPointer) { p.insert(.containsRawPointer) }
    } else {
      // Nothing is known: loadable, because SIL text that uses the type as a value
      // is otherwise wrong, and not trivial, so that no reference is lost.
      p = [.unknownLayout, .customDeinit, .containsRawPointer, .lexical]
    }
    if i.traits.contains(.eagerMove) { p.remove(.lexical) }
    if !p.contains(.trivial) && i.traits.contains(.lexical) { p.insert(.lexical) }
    let ofArguments = i.traits.intersection([.copyableIfArguments, .escapableIfArguments]) == [] ? []
      : n.children.reduce(into: NsilTypeProperties()) { $0.formUnion(properties(of: $1)) }
    if i.traits.contains(.moveOnly) || (i.traits.contains(.copyableIfArguments) && ofArguments.contains(.moveOnly)) {
      // Move-only values with a deinit are never trivial.
      p.insert([.moveOnly, .lexical]); p.remove([.trivial, .trivialButNonEscapable])
    }
    if i.destructor != nil { p.insert(.customDeinit); p.remove([.trivial, .trivialButNonEscapable]) }
    if i.traits.contains(.nonEscapable) || (i.traits.contains(.escapableIfArguments) && ofArguments.contains(.nonEscapable)) { p.insert(.nonEscapable) }
    if i.traits.contains(.addressableForDeps) { p.insert(.addressableForDeps) }
    if i.traits.contains(.unreferenceableStorage) {
      p.remove(.empty)
      if i.rawLayoutLike.type != nil || !i.layoutKnown { p.insert(.addressOnly) }
    }
    if i.traits.contains(.resilient) { p.insert(.addressOnly); p.remove([.trivial, .trivialButNonEscapable, .empty]) }
    return p
  }
}

// MARK: - BridgedType

public struct BridgedType: Equatable, Hashable {
  /// A type node; bit 0 is set for an address.
  public var opaqueValue: UnsafeMutableRawPointer?

  public init() { opaqueValue = nil }
  init(opaqueValue: UnsafeMutableRawPointer?) { self.opaqueValue = opaqueValue }
  public init(_ t: BridgedASTType, isAddress: Bool = false) {
    opaqueValue = isAddress ? t.type.map { $0 + 1 } : t.type
  }
  public static func createSILType(_ t: BridgedCanType) -> BridgedType { BridgedType(t.getRawType()) }

  public var ast: BridgedASTType {
    BridgedASTType(type: UnsafeMutableRawPointer(bitPattern: UInt(bitPattern: opaqueValue) & ~1))
  }
  private var node: NsilTypeNode { ast.node }
  private var props: NsilTypeProperties { node.context.properties(of: ast) }
  private var nominal: NominalTypeDecl? {
    let n = isWrapped ? node.children[0].node : node
    return n.kind == .nominal ? n.decl.decl as? NominalTypeDecl : nil
  }
  /// `@moveOnly T`. Its fields and payloads are those of T, wrapped too.
  private var isWrapped: Bool { node.kind == .moveOnlyWrapped }
  private func wrapped(_ t: BridgedType) -> BridgedType {
    if t.opaqueValue == nil || !isWrapped || t.node.kind == .moveOnlyWrapped { return t }
    return BridgedType(node.context.moveOnlyWrapped(t.ast), isAddress: t.isAddress())
  }
  private func same(_ t: BridgedASTType) -> BridgedType { BridgedType(t, isAddress: isAddress()) }
  /// SILType::removingAnyMoveOnlyWrapping: also in a box.
  public var nsilWithoutWrapper: BridgedType {
    if opaqueValue == nil { return self }
    if isWrapped { return same(node.children[0]) }
    if node.kind != .box { return self }
    return same(node.context.rebuild(ast) { $0.node.kind == .moveOnlyWrapped ? $0.node.children[0] : $0 })
  }

  /// Without `@moveOnly`, as SILType::getASTType.
  public func getCanType() -> BridgedCanType { (opaqueValue != nil && isWrapped ? node.children[0] : ast).canonical }
  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(self)) }
  public func isNull() -> Bool { opaqueValue == nil }
  public func isAddress() -> Bool { UInt(bitPattern: opaqueValue) & 1 != 0 }
  public func getAddressType() -> BridgedType { BridgedType(ast, isAddress: true) }
  public func getObjectType() -> BridgedType { BridgedType(ast) }

  private func props(in f: BridgedFunction) -> NsilTypeProperties {
    ast.hasTypeParameter() ? f.mapTypeIntoEnvironment(self).props : props
  }
  public func isTrivial(_ f: BridgedFunction) -> Bool {
    !f.hasOwnershipForTrivialValues() && props(in: f).contains(.trivial)
  }
  /// SILType::getLifetime; nil: a trivial type, which has none.
  public func nsilIsLexical(_ f: BridgedFunction) -> Bool? {
    let p = props(in: f)
    return !f.hasOwnershipForTrivialValues() && p.contains(.trivial) ? nil : p.contains(.lexical)
  }
  public func isImplicitlyDestroyable(_ f: BridgedFunction) -> Bool { true }
  public func isNonTrivialOnlyBecauseNonEscapable(_ f: BridgedFunction) -> Bool {
    props(in: f).contains(.trivialButNonEscapable)
  }
  public func isNonTrivialOrContainsRawPointer(_ f: BridgedFunction) -> Bool {
    let p = props(in: f)
    return !p.contains(.trivial) || p.contains(.containsRawPointer)
  }
  public func isLoadable(_ f: BridgedFunction) -> Bool { !props(in: f).contains(.addressOnly) }
  /// Destroying or copying needs only what this module can call. The client's
  /// declarations are taken to be that.
  public func isABIAccessible(_ f: BridgedFunction) -> Bool { true }
  /// One reference and nothing else.
  public func isReferenceCounted(_ f: BridgedFunction) -> Bool {
    let n = node
    switch n.kind {
    case .builtinNativeObject, .builtinBridgeObject, .box, .unownedStorage, .dynamicSelf: return true
    case .function, .silFunction: return !props.contains(.trivial)
    case .existential: return !props.contains(.addressOnly)
    case .archetype: return ast.archetypeRequiresClass()
    case .nominal:
      return n.decl.decl is ClassDecl || (n.decl.decl is ProtocolDecl && !props.contains(.addressOnly))
    default: return false
    }
  }
  public func containsNoEscapeFunction() -> Bool { ast.containsNoEscapeFunction() }
  public func isEmpty(_ f: BridgedFunction) -> Bool { props(in: f).contains(.empty) }
  public func isMoveOnly() -> Bool {
    let n = node
    switch n.kind {
    case .moveOnlyWrapped: return true
    case .weakStorage, .unownedStorage, .unmanagedStorage:
      return n.context.properties(of: n.children[0]).contains(.moveOnly)
    case .blockStorage, .box, .silPack, .builtinSILToken: return false
    default: return props.contains(.moveOnly)
    }
  }
  /// Of a box: whether what it holds is. The same for weak and unowned references.
  public func isEscapable(_ f: BridgedFunction) -> Bool {
    var t = self
    switch node.kind {
    case .weakStorage, .unownedStorage, .unmanagedStorage: t = BridgedType(node.children[0])
    case .silFunction: return true          // isNoEscape is another question
    case .box: t = BridgedType.getBoxFieldType(getCanType(), 0, f).getObjectType()
    default: break
    }
    if t.node.kind == .moveOnlyWrapped { t = BridgedType(t.node.children[0]) }
    switch t.node.kind {
    case .blockStorage, .box, .pack, .silPack, .builtinSILToken: return true
    default: return !t.props(in: f).contains(.nonEscapable)
    }
  }
  public func isExactSuperclassOf(_ t: BridgedType) -> Bool {
    var s = t.ast.getSuperClassType()
    for _ in 0 ..< 1000 {   // bad input may have cycles
      if s.type == nil { return false }
      if s.type == ast.type { return true }
      s = s.getSuperClassType()
    }
    return false
  }
  public func isMarkedAsImmortal() -> Bool {
    guard var d = nominal else { return false }
    for _ in 0 ..< 1000 {
      if d.nsilTraits.contains(.immortal) { return true }
      for c in d.nsilConformances where c.node.proto.nsilTraits.contains(.immortal) { return true }
      guard let s = d.nsilSuperclass?.node.decl.decl as? NominalTypeDecl else { return false }
      d = s
    }
    return false
  }
  public func isHeapObjectReferenceType() -> Bool {
    let n = node
    switch n.kind {
    case .builtinNativeObject, .builtinBridgeObject, .box, .dynamicSelf: return true
    case .nominal: return n.decl.decl is ClassDecl || ast.isClassExistential()
    case .archetype: return ast.archetypeRequiresClass()
    case .existential: return ast.isClassExistential()
    default: return false
    }
  }
  public func isAddressableForDeps(_ f: BridgedFunction) -> Bool { props(in: f).contains(.addressableForDeps) }
  public func isAutodiffBranchTracingEnumInVJP(_ f: BridgedFunction) -> Bool { false }
  public func mayHaveCustomDeinit(_ f: BridgedFunction) -> Bool { props(in: f).contains(.customDeinit) }
  public func getRawLayoutSubstitutedLikeType() -> BridgedASTType {
    guard let l = nominal?.nsilResolve().rawLayoutLike, l.type != nil else { return BridgedASTType(type: nil) }
    return l.subst(ast.getContextSubstitutionMap())
  }
  public func getRawLayoutSubstitutedCountType() -> BridgedASTType {
    guard let c = nominal?.nsilResolve().rawLayoutCount, c.type != nil else { return BridgedASTType(type: nil) }
    return c.subst(ast.getContextSubstitutionMap())
  }

  // MARK: Fields

  /// include/swift/SIL/InstructionUtils.h, MaxNumFieldsToExpand.
  public static func getMaxNumFieldsToExpand() -> Int { 6 }

  /// The stored properties; for a class, those of its superclasses first.
  private func allFields() -> [VarDecl] {
    guard var d = nominal else { return [] }
    if !(d is ClassDecl) { return d.nsilFields }
    var chain = [d.nsilFields]
    while let s = d.nsilSuperclass?.node.decl.decl as? NominalTypeDecl, chain.count < 1000 {
      chain.append(s.nsilFields)
      d = s
    }
    return Array(chain.reversed().joined())
  }
  private func field(_ i: Int) -> VarDecl? {
    let f = allFields()
    return i >= 0 && i < f.count ? f[i] : nil
  }
  public func getNumNominalFields() -> Int {
    guard let d = nominal else { return 0 }
    return d is ClassDecl ? allFields().count : d.nsilFields.count
  }
  public func getFieldType(_ i: Int, _ f: BridgedFunction, _ withMinimalTypeExpansion: Bool) -> BridgedType {
    guard let v = field(i) else { return same(node.context.errorType) }
    if isWrapped {      // but not what a class refers to
      let t = BridgedType(node.children[0], isAddress: isAddress()).getFieldType(i, f, withMinimalTypeExpansion)
      return nominal is ClassDecl ? t : wrapped(t)
    }
    let declared = v.nsilInterfaceType
    var t = declared
    if t.hasTypeParameter() {
      // A field of a superclass is declared in terms of the superclass's parameters.
      var at = ast
      let owner = v.nsilParent
      for _ in 0 ..< 1000 where at.node.decl.obj != owner {
        let s = at.getSuperClassType()
        if s.type == nil { break }
        at = s
      }
      t = t.subst(at.getContextSubstitutionMap())
    }
    let l = BridgedType(node.context.lower(t, pattern: declared, in: v.nsilParent?.getAs(Decl.self).nsilSignature ?? BridgedGenericSignature()))
    // A class's fields are in memory.
    return isAddress() || node.decl.decl is ClassDecl ? l.getAddressType() : l
  }
  public func getFieldIdxOfNominalType(_ name: BridgedStringRef) -> Int {
    allFields().firstIndex { $0.nsilName.isSame(name) } ?? -1
  }
  public func getFieldName(_ i: Int) -> BridgedStringRef { field(i)?.nsilName ?? BridgedStringRef() }
  public func getUserFacingFieldDecl(_ i: Int) -> OptionalBridgedDeclObj { OptionalBridgedDeclObj(field(i)?.bridged.obj) }

  // MARK: Enum cases

  public struct EnumElementIterator {
    let index: Int
    public func getNext() -> EnumElementIterator { EnumElementIterator(index: index + 1) }
  }
  private var cases: [EnumElementDecl] { nominal?.nsilCases ?? [] }
  public func getFirstEnumCaseIterator() -> EnumElementIterator { EnumElementIterator(index: 0) }
  public func isEndCaseIterator(_ i: EnumElementIterator) -> Bool { i.index >= cases.count }
  public func getEnumElementDecl(_ i: EnumElementIterator) -> BridgedDeclObj { cases[i.index].bridged }
  public func getCaseIdxOfEnumType(_ name: BridgedStringRef) -> Int {
    cases.firstIndex { $0.nsilName.isSame(name) } ?? -1
  }
  private func payload(_ e: EnumElementDecl, _ f: BridgedFunction) -> BridgedType {
    if e.nsilInterfaceType.type == nil { return BridgedType() }
    if isWrapped { return wrapped(BridgedType(node.children[0], isAddress: isAddress()).payload(e, f)) }
    let l = BridgedType(node.context.lower(e.nsilInterfaceType.subst(ast.getContextSubstitutionMap()), pattern: e.nsilInterfaceType, in: nominal!.nsilSignature))
    return isAddress() ? l.getAddressType() : l
  }
  public func getEnumCasePayload(_ i: EnumElementIterator, _ f: BridgedFunction) -> BridgedType { payload(cases[i.index], f) }
  public func getEnumCasePayload(_ i: Int, _ f: BridgedFunction) -> BridgedType {
    let c = cases
    return i >= 0 && i < c.count ? payload(c[i], f) : BridgedType()
  }
  public func getEnumCasePayload(_ d: BridgedDeclObj, _ f: BridgedFunction) -> BridgedType {
    payload(d.getAs(EnumElementDecl.self), f)
  }

  // MARK: Structural types

  public func getNumTupleElements() -> Int { tuple?.children.count ?? 0 }
  /// Of a `@moveOnly (T, U)` the elements are T and U, unlike fields and payloads.
  public func getTupleElementType(_ i: Int) -> BridgedType { same(tuple!.children[i]) }
  private var tuple: NsilTypeNode? {
    let n = isWrapped ? node.children[0].node : node
    return n.kind == .tuple ? n : nil
  }
  public func getTupleElementLabel(_ i: Int) -> swift.Identifier {
    let l = (tuple ?? node).labels
    return i < l.count ? l[i] : swift.Identifier()
  }
  public func getTupleElementLabelName(_ i: Int) -> BridgedStringRef { getTupleElementLabel(i).str() }

  public static func getNumBoxFields(_ box: BridgedCanType) -> Int { box.node.b }
  public static func getBoxFieldType(_ box: BridgedCanType, _ i: Int, _ f: BridgedFunction) -> BridgedType {
    let n = box.node
    let args = Array(n.children.dropFirst(n.b))
    let declared = n.children[i]
    var t = declared
    if !args.isEmpty {
      let ast = n.context
      let sig = n.signature.isNull ? ast.genericSignature((0 ..< args.count).map { ast.genericParam(depth: 0, index: $0) }) : n.signature
      t = t.subst(ast.substitutionMap(sig, args))
    }
    // An address, as upstream (SILType::getSILBoxFieldType).
    return BridgedType(n.context.lower(t, pattern: declared), isAddress: true)
  }
  public static func getBoxFieldIsMutable(_ box: BridgedCanType, _ i: Int) -> Bool {
    i >= 62 || box.node.a & (1 << i) != 0
  }

  public func getNumPackElements() -> Int { node.kind == .silPack ? node.children.count : 0 }
  public func getPackElementType(_ i: Int) -> BridgedType { BridgedType(node.children[i], isAddress: node.a != 0) }
  public func getApproximateFormalPackType() -> BridgedCanType { node.context.packType(node.children).canonical }

  // MARK: Function types

  private func changed(_ change: (NsilFunctionInfo) -> ()) -> BridgedType {
    let n = node
    guard n.kind == .silFunction, let f = n.function else { return self }
    let c = f.copy()
    change(c)
    return same(n.context.silFunctionType(c))
  }
  public func getFunctionTypeWithNoEscape(_ noEscape: Bool) -> BridgedType { changed { $0.isNoEscape = noEscape } }
  public func getFunctionTypeWithRepresentation(_ r: BridgedASTType.FunctionTypeRepresentation) -> BridgedType {
    changed { $0.representation = r }
  }
  public func getFunctionTypeWithCalleeConvention(_ c: BridgedArgumentConvention) -> BridgedType {
    changed { $0.calleeConvention = c }
  }
  public func getCalleeConvention() -> BridgedArgumentConvention { node.function?.calleeConvention ?? .Direct_Unowned }
}

public struct BridgedSILTypeArray {
  let types: [BridgedType]
  init(_ t: [BridgedType]) { types = t }
  public func getCount() -> Int { types.count }
  public func getAt(_ i: Int) -> BridgedType { types[i] }
}

// MARK: - Function type parts

public enum BridgedResultConvention: UInt8 {
  case Indirect, Owned, Unowned, UnownedInnerPointer, Autoreleased, Pack, GuaranteedAddress, Guaranteed, Inout
}

public enum BridgedArgumentConvention: UInt8 {
  case Indirect_In, Indirect_In_Guaranteed, Indirect_Inout, Indirect_InoutAliasable, Indirect_In_CXX, Indirect_Out
  case Direct_Owned, Direct_Unowned, Direct_Guaranteed, Pack_Owned, Pack_Inout, Pack_Guaranteed, Pack_Out
}

public struct BridgedResultInfo {
  public var type: BridgedCanType
  public var convention: BridgedResultConvention
  public var options: UInt8
  public init(_ type: BridgedCanType, _ convention: BridgedResultConvention, _ options: UInt8 = 0) {
    self.type = type; self.convention = convention; self.options = options
  }
  public func getReturnValueType(_ functionType: BridgedCanType, _ f: BridgedFunction) -> BridgedCanType {
    // SILResultInfo::getReturnValueType applies the pattern substitutions.
    guard let s = functionType.node.function?.patternSubstitutions else { return type }
    return type.getRawType().substLowered(s).canonical
  }
}
public struct OptionalBridgedResultInfo {
  public var type: BridgedCanType
  public var convention: BridgedResultConvention
  public var options: UInt8
}
public struct BridgedResultInfoArray {
  let results: [BridgedResultInfo]
  public func count() -> Int { results.count }
  public func at(_ i: Int) -> BridgedResultInfo { results[i] }
}
public struct BridgedParameterInfo {
  public var type: BridgedCanType
  public var convention: BridgedArgumentConvention
  public var options: UInt8
  public init(_ type: BridgedCanType, _ convention: BridgedArgumentConvention, _ options: UInt8 = 0) {
    self.type = type; self.convention = convention; self.options = options
  }
  public func getArgumentType(_ f: BridgedFunction) -> BridgedCanType { type }
}
public struct BridgedParameterInfoArray {
  let parameters: [BridgedParameterInfo]
  public func count() -> Int { parameters.count }
  public func at(_ i: Int) -> BridgedParameterInfo { parameters[i] }
}
public struct BridgedYieldInfoArray {
  let yields: [BridgedParameterInfo]
  public func count() -> Int { yields.count }
  public func at(_ i: Int) -> BridgedParameterInfo { yields[i] }
}

/// The parameters that the result (or a parameter) depends on, as sets of indices;
/// `targetIndex` is the number of parameters for the result.
public struct BridgedLifetimeDependenceInfo {
  public var inherit: [Int] = []
  public var scope: [Int] = []
  public var addressable: [Int] = []
  public var conditionallyAddressable: [Int] = []
  public var targetIndex = 0
  public var hasImmortalSpecifier = false
  public var fromAnnotation = false
  public var hasCaptures = false
  public init() {}

  public func empty() -> Bool { !hasImmortalSpecifier && !hasCaptures && inherit.isEmpty && scope.isEmpty }
  public func checkInherit(_ i: Int) -> Bool { inherit.contains(i) }
  public func checkScope(_ i: Int) -> Bool { scope.contains(i) }
  public func checkAddressable(_ i: Int) -> Bool { addressable.contains(i) }
  public func checkConditionallyAddressable(_ i: Int) -> Bool { conditionallyAddressable.contains(i) }
  public func getDebugDescription() -> BridgedOwnedString {
    func list(_ a: [Int]) -> String {
      var s = ""
      for i in a { s += (s.isEmpty ? "" : ", ") + String(i) }
      return s
    }
    var s = ""
    if hasImmortalSpecifier { s += "immortal " }
    if !inherit.isEmpty { s += "inherit " + list(inherit) + " " }
    if !scope.isEmpty { s += "scope " + list(scope) + " " }
    return BridgedOwnedString(s)
  }
  private var lists: [[Int]] { [inherit, scope, addressable, conditionallyAddressable] }
  private var flags: Int {
    targetIndex << 3 | (hasImmortalSpecifier ? 1 : 0) | (fromAnnotation ? 2 : 0) | (hasCaptures ? 4 : 0)
  }
  func hash(into h: inout NsilHash) {
    h.add(flags)
    for l in lists { h.add(l.count); for i in l { h.add(i) } }
  }
  func isSame(_ o: BridgedLifetimeDependenceInfo) -> Bool { flags == o.flags && lists == o.lists }
}
public struct BridgedLifetimeDependenceInfoArray {
  let infos: [BridgedLifetimeDependenceInfo]
  public func count() -> Int { infos.count }
  public func at(_ i: Int) -> BridgedLifetimeDependenceInfo { infos[i] }
}

public func SILFunctionType_getResults(_ t: BridgedCanType) -> BridgedResultInfoArray {
  BridgedResultInfoArray(results: t.node.function!.results)
}
public func SILFunctionType_getResultsWithError(_ t: BridgedCanType) -> BridgedResultInfoArray {
  let f = t.node.function!
  return BridgedResultInfoArray(results: f.errorResult.map { f.results + [$0] } ?? f.results)
}
public func SILFunctionType_getNumPackResults(_ t: BridgedCanType) -> Int {
  t.node.function!.results.reduce(0) { $0 + ($1.convention == .Pack ? 1 : 0) }
}
public func SILFunctionType_getNumIndirectFormalResultsWithError(_ t: BridgedCanType) -> Int {
  let f = t.node.function!
  let n = f.results.reduce(0) { $0 + ($1.convention == .Indirect || $1.convention == .Pack ? 1 : 0) }
  return n + (f.errorResult?.convention == .Indirect ? 1 : 0)
}
public func SILFunctionType_getErrorResult(_ t: BridgedCanType) -> OptionalBridgedResultInfo {
  guard let e = t.node.function!.errorResult else {
    return OptionalBridgedResultInfo(type: BridgedCanType(), convention: .Indirect, options: 0)
  }
  return OptionalBridgedResultInfo(type: e.type, convention: e.convention, options: e.options)
}
public func SILFunctionType_getParameters(_ t: BridgedCanType) -> BridgedParameterInfoArray {
  BridgedParameterInfoArray(parameters: t.node.function!.parameters)
}
public func SILFunctionType_hasSelfParam(_ t: BridgedCanType) -> Bool { t.node.function!.hasSelf }
public func SILFunctionType_getYields(_ t: BridgedCanType) -> BridgedYieldInfoArray {
  BridgedYieldInfoArray(yields: t.node.function!.yields)
}
public func SILFunctionType_getLifetimeDependencies(_ t: BridgedCanType) -> BridgedLifetimeDependenceInfoArray {
  BridgedLifetimeDependenceInfoArray(infos: t.node.function!.lifetimes)
}

/// `x` is a part of `t`, not all of it (TypeComparator::isStrictlyContainedIn).
private func nsilIsPart(_ x: BridgedASTType, of t: BridgedASTType) -> Bool {
  if x.type == t.type || x.node.depth > t.node.depth { return false }
  var seen: Set<UnsafeMutableRawPointer?> = [t.type], work = [t]
  while let y = work.popLast() {
    if y.type == x.type { return true }
    if y.node.kind == .archetype { continue }
    for c in y.nsilParts where c.node.depth >= x.node.depth && seen.insert(c.type).inserted { work.append(c) }
  }
  return false
}

extension BridgedASTType {
  /// The types that this one is made of.
  var nsilParts: [BridgedASTType] {
    guard let f = node.function else { return node.children }
    var r = node.children
    f.forEachType { r.append($0.getRawType()) }
    return r + f.patternSubstitutions.replacements + f.invocationSubstitutions.replacements
  }
}

/// `x` is a part of `t`, or it is at the first place where the two differ.
private func nsilIsPartially(_ x: BridgedASTType, in t: BridgedASTType) -> Bool {
  if nsilIsPart(x, of: t) { return true }
  // Down to the first difference; TypeMatcher stops there.
  var a = x, b = t
  while a.type != b.type {
    let m = a.node, n = b.node, p = a.nsilParts, q = b.nsilParts
    let isSameKind = m.kind == n.kind && m.a == n.a && m.b == n.b && m.decl.obj == n.decl.obj && m.kind != .archetype
    guard isSameKind, p.count == q.count, let i = p.indices.first(where: { p[$0].type != q[$0].type }) else { return nsilIsPart(a, of: b) }
    a = p[i]
    b = q[i]
  }
  return false
}

/// One of the types is bigger than the one it takes the place of: specialising a function
/// with these substitutions, from the one with those, may never end
/// (growingSubstitutions in lib/SIL/IR/SILInstructions.cpp).
public func SubstitutionMap_isGrowing(_ subs: BridgedSubstitutionMap, _ comparedTo: BridgedSubstitutionMap) -> Bool {
  let new = subs.replacements, old = comparedTo.replacements
  if new.count != old.count { return false }
  for (n, o) in zip(new, old) where n.type != o.type {
    if nsilIsPartially(n, in: o) { continue }
    if nsilIsPartially(o, in: n) { return true }
  }
  return false
}

extension NsilFunctionInfo {
  /// SILFunctionType::isAddressable: what the callee returns can depend on the parameter's
  /// address. `f`: the function that calls.
  func nsilIsAddressable(_ parameter: Int, _ f: BridgedFunction) -> Bool {
    if hasSelf && parameter == parameters.count - 1 && results.contains(where: { $0.convention == .GuaranteedAddress }) {
      return nsilIsIndirect(parameters[parameter].convention, true)
    }
    for d in lifetimes {
      if d.checkAddressable(parameter) { return true }
      if d.checkConditionallyAddressable(parameter) {
        let t = parameters[parameter].type.getRawType().substLowered(patternSubstitutions)
        if f.mapTypeIntoEnvironment(BridgedType(t)).isAddressableForDeps(f) { return true }
      }
    }
    return false
  }
}

// MARK: - Lowering

extension NsilASTContext {
  /// The lowered form of a formal type. SIL text mostly has lowered types already,
  /// for which this is the identity. README.md, "Lowering".
  func lower(_ t: BridgedASTType, opaquePattern: Bool) -> BridgedASTType {
    lower(t, pattern: opaquePattern ? genericParam(depth: 0, index: 0) : t)
  }

  /// `pattern` is the type as it is declared, in terms of the type parameters: a function
  /// stored as `(T) -> U` takes and returns addresses, whatever `T` and `U` are.
  /// `sig` is what the pattern's type parameters are of.
  func lower(_ t: BridgedASTType, pattern p: BridgedASTType, in sig: BridgedGenericSignature = BridgedGenericSignature()) -> BridgedASTType {
    let n = t.node, o = p.node
    let isOpaque = isTypeVariable(o)
    // Where the two differ in shape, the type itself says more.
    func part(_ i: Int) -> BridgedASTType {
      isOpaque ? p : o.kind == n.kind && o.children.count == n.children.count ? o.children[i] : n.children[i]
    }
    switch n.kind {
    case .function:
      if !isOpaque && o.kind != .function { return lowerFunction(t, pattern: t, sig) }
      return lowerFunction(t, pattern: p, sig)
    case .metatype where n.a == 0:
      // A metatype whose only value is known is thin, unless it is stored abstractly.
      func isKnown(_ i: NsilTypeNode) -> Bool { !isTypeVariable(i) && i.kind != .dynamicSelf && !(i.decl.decl is ClassDecl) }
      return metatype(of: n.children[0], !isOpaque && isKnown(n.children[0].node) && isKnown(part(0).node) ? .Thin : .Thick)
    case .existentialMetatype where n.a == 0:
      return metatype(of: n.children[0], .Thick, existential: true)
    case .dynamicSelf: return lower(n.children[0], pattern: part(0), in: sig)
    case .tuple:
      if n.children.isEmpty { return t }
      var k = NsilTypeKey(.tuple)
      k.children = n.children.enumerated().map { i, c in lower(c, pattern: part(i), in: sig) }
      k.labels = n.labels
      return type(k)
    case .nominal where t.isOptional() && n.children.count == 1:
      // An optional holds the lowered value; every other argument is a formal type.
      let l = lower(n.children[0], pattern: part(0), in: sig)
      if l.type == n.children[0].type { return t }
      var k = NsilTypeKey(.nominal)
      k.a = n.a; k.b = n.b; k.c = n.c; k.decl = n.decl; k.name = n.name; k.labels = n.labels; k.signature = n.signature
      k.children = [l]
      return type(k)
    case .silFunction:
      // A parameter of a function that is a parameter.
      guard o.kind == .silFunction, let f = n.function, let g = o.function, f.patternSignature.isNull, g.patternSignature.isNull,
            f.parameters.count == g.parameters.count, f.yields.count == g.yields.count, f.results.count == g.results.count,
            (f.errorResult == nil) == (g.errorResult == nil) else { return t }
      var patterns: [BridgedASTType] = [], i = 0, hasChanged = false
      g.forEachType { patterns.append($0.getRawType()) }
      let c = f.mapTypes { x in
        defer { i += 1 }
        if !x.contains(.formal) || x.type == patterns[i].type { return x }
        let l = lower(x, pattern: patterns[i], in: sig)
        if l.type != x.type { hasChanged = true }
        return l
      }
      return hasChanged ? silFunctionType(c) : t
    default: return t
    }
  }

  private func isTypeVariable(_ n: NsilTypeNode) -> Bool { n.kind == .genericParam || n.kind == .dependentMember || n.kind == .archetype }

  /// AbstractionPattern::getSubstFunctionTypePattern: every type variable in the pattern
  /// becomes a parameter of its own, for what the type has there.
  private struct Generalized {
    let signature: BridgedGenericSignature
    var params: [BridgedASTType] = [], replacements: [BridgedASTType] = [], requirements: [NsilRequirement] = []
  }

  private func generalize(_ t: BridgedASTType, pattern p: BridgedASTType, _ g: inout Generalized) -> BridgedASTType {
    let n = t.node, o = p.node
    if isTypeVariable(o) {
      let new = genericParam(depth: 0, index: g.params.count)
      g.params.append(new); g.replacements.append(t)
      let isClass = o.kind == .archetype ? o.signature.requiresClass(o.children[0]) : g.signature.requiresClass(p)
      if isClass { g.requirements.append(classLayout(new, isNative: o.kind == .archetype ? o.signature.requiresNativeClass(o.children[0]) : g.signature.requiresNativeClass(p))) }
      return new
    }
    if !isGeneric(o) || n.kind != o.kind || n.children.count != o.children.count || n.decl.obj != o.decl.obj { return t }
    if n.kind == .function { return generalizeFunction(t, pattern: p, &g) }
    if n.function != nil || n.kind == .box { return t }
    var i = 0, all = g, args: [BridgedASTType] = []
    let r = rebuild(t) { c in
      let x = generalize(c, pattern: o.children[i], &all)
      i += 1
      args.append(x)
      return x
    }
    // `Set<T>` needs its element to be Hashable still.
    if n.kind == .nominal, let d = n.decl.decl as? NominalTypeDecl, !d.nsilSignature.isNull, args.count == d.nsilAllParams.count {
      let subs = substitutionMap(d.nsilSignature, args)
      for q in d.nsilSignature.requirements {
        // A new parameter is Copyable unless what it stands for isn't.
        if case .layout(let u, let name, _) = q, !name.isEmpty, let i = all.params.firstIndex(where: { $0.type == u.subst(subs).type }),
           !properties(of: all.replacements[i]).contains(name.str().isSame(BridgedStringRef("~Copyable")) ? .moveOnly : .nonEscapable) { continue }
        guard let q = q.subst(subs, self), !all.requirements.contains(where: { $0.isSame(q) }) else { continue }
        all.requirements.append(q)
      }
    }
    g = all
    return r
  }

  /// `AnyObject`, or `_NativeClass` for what has a superclass: every class here is Swift's own.
  func classLayout(_ t: BridgedASTType, isNative: Bool) -> NsilRequirement { .layout(t, name: isNative ? identifier("_NativeClass") : swift.Identifier(), isClass: true) }

  private func isGeneric(_ n: NsilTypeNode) -> Bool { isTypeVariable(n) || n.contents.contains(.typeParameter) || n.contents.contains(.archetype) }

  private func generalizeFunction(_ t: BridgedASTType, pattern p: BridgedASTType, _ g: inout Generalized) -> BridgedASTType {
    let n = t.node, isOpaque = isTypeVariable(p.node), f = n.function!.copy(), last = n.children.count - 1
    func part(_ i: Int) -> BridgedASTType { isOpaque ? p : p.node.children[i] }
    var parts: [BridgedASTType] = []
    for i in 0 ..< last { parts.append(generalize(n.children[i], pattern: part(i), &g)) }
    if f.parameters.count == last { for i in 0 ..< last { f.parameters[i].type = parts[i].canonical } }
    if let e = f.errorResult, let o = isOpaque ? p : p.node.function!.errorResult?.type.getRawType() {
      f.errorResult!.type = generalize(e.type.getRawType(), pattern: o, &g).canonical
    }
    let r = generalize(n.children[last], pattern: part(last), &g)
    return functionType(parameters: parts, result: r, f)
  }

  private func lowerFunction(_ t: BridgedASTType, pattern p: BridgedASTType, _ patternSignature: BridgedGenericSignature) -> BridgedASTType {
    let n = t.node, f = n.function!
    // Only function values: thick or thin. A thin function in place of a `T` is lowered as it
    // is by itself: nothing could hold what a thunk would need.
    let p = f.representation == .Thin && isTypeVariable(p.node) ? t : p, o = p.node
    if isGeneric(o), isTypeVariable(o) || o.children.count == n.children.count, !n.contents.contains(.packExpansion),
       f.representation == .Thick || f.representation == .Thin {
      var g = Generalized(signature: patternSignature)
      let new = generalizeFunction(t, pattern: p, &g)
      if !g.params.isEmpty {
        let sig = genericSignature(g.params, g.requirements)
        return lowerFunction(new.node, sig, substitutionMap(sig, g.replacements))
      }
    }
    return lowerFunction(n, BridgedGenericSignature(), BridgedSubstitutionMap())
  }

  private func lowerFunction(_ n: NsilTypeNode, _ signature: BridgedGenericSignature, _ subs: BridgedSubstitutionMap) -> BridgedASTType {
    let f = n.function!.copy()
    f.patternSignature = signature
    f.patternSubstitutions = subs
    // What is known about the parameters is in the signature.
    func known(_ t: BridgedASTType) -> NsilTypeProperties { properties(of: signature.isNull ? t : signature.mapTypeIntoEnvironment(t)) }
    func isIndirect(_ t: BridgedASTType) -> Bool { known(t).contains(.addressOnly) }
    // `(inout T, consuming U) -> ()` has its conventions there, if it has any.
    let written = f.parameters.count == n.children.count - 1 ? f.parameters : []
    // The elements of a tuple are passed and returned one by one.
    func parts(_ t: BridgedASTType) -> [BridgedASTType] {
      var out: [BridgedASTType] = [], work = [t]
      while let t = work.popLast() {
        if t.node.kind == .tuple && !t.node.contents.contains(.packExpansion) { work += t.node.children.reversed() } else { out.append(t) }
      }
      return out
    }
    f.parameters = []
    for (i, p) in n.children.dropLast().enumerated() {
      let l = lower(p, pattern: p, in: signature), own = i < written.count ? written[i].convention : .Direct_Unowned
      if own == .Indirect_Inout { f.parameters.append(BridgedParameterInfo(l.canonical, own)); continue }
      for l in parts(l) {
        let trivial = known(l).contains(.trivial), c: BridgedArgumentConvention
        if own == .Direct_Owned { c = isIndirect(l) ? .Indirect_In : trivial ? .Direct_Unowned : own }
        else { c = isIndirect(l) ? .Indirect_In_Guaranteed : trivial ? .Direct_Unowned : .Direct_Guaranteed }
        f.parameters.append(BridgedParameterInfo(l.canonical, c))
      }
    }
    let result = n.children[n.children.count - 1], r = lower(result, pattern: result, in: signature)
    f.results = parts(r).map { t in
      BridgedResultInfo(t.canonical, isIndirect(t) ? .Indirect : (known(t).contains(.trivial) ? .Unowned : .Owned))
    }
    if let e = f.errorResult { f.errorResult!.convention = isIndirect(e.type.getRawType()) ? .Indirect : .Owned }
    if f.isThrowing, f.errorResult == nil, let e = stdlibDecl("Error") {
      f.errorResult = BridgedResultInfo(existentialType([nominalType(e)]).canonical, .Owned)
    }
    f.isThrowing = false
    f.calleeConvention = f.representation == .Thick || f.representation == .Block ? .Direct_Guaranteed : .Direct_Unowned
    return silFunctionType(f)
  }
}
