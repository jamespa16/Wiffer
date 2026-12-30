// The patterns of keypath instructions and of sil_property. Passes only ask for the
// functions of each component (`KeyPathInst_getReferencedFunctions`).

public struct NsilKeyPathComponent {
  public enum Kind: UInt8 { case storedProperty, tupleElement, gettableProperty, settableProperty, optionalChain, optionalForce, optionalWrap }
  /// What tells two computed properties apart.
  public enum ID { case none, function(Function), method(BridgedDeclRef), property(Decl) }
  public struct Index {
    public var operand: Int
    public var formalType: BridgedASTType
    public var loweredType: BridgedType
    public init(operand: Int, formalType: BridgedASTType, loweredType: BridgedType) {
      self.operand = operand; self.formalType = formalType; self.loweredType = loweredType
    }
  }
  public var kind: Kind
  /// Of the value, in terms of the pattern's signature.
  public var type: BridgedASTType
  public var property: Decl? = nil
  public var element = 0
  public var id = ID.none
  public var getter: Function? = nil, setter: Function? = nil, equals: Function? = nil, hash: Function? = nil
  public var indices: [Index] = []
  public var external: Decl? = nil
  public var externalArguments: [BridgedASTType] = []
  public init(_ k: Kind, _ t: BridgedASTType) { kind = k; type = t }

  /// In the order of upstream's `visitReferencedFunctionsAndMethods`.
  public var functions: [Function] {
    var out: [Function] = []
    if let getter { out.append(getter) }
    if case .function(let f) = id { out.append(f) }
    if let setter { out.append(setter) }
    if let equals { out.append(equals) }
    if let hash { out.append(hash) }
    return out
  }
}

/// The operands of the instruction are what the indices refer to.
public struct NsilKeyPathPattern {
  public var signature = BridgedGenericSignature()
  public var objCString = BridgedStringRef()
  public var root: BridgedASTType
  public var components: [NsilKeyPathComponent] = []
  public init(root: BridgedASTType) { self.root = root }
}

extension NsilKeyPathComponent {
  /// KeyPathPatternComponent::isComputedSettablePropertyMutating: the setter gets the base `inout`.
  public var hasMutatingSetter: Bool {
    guard let p = setter?.nsilType.node.function?.parameters, p.count > 1 else { return false }
    return p[1].convention == .Indirect_Inout
  }

  /// Whether a computed component can be written down as a constant: nothing about it is
  /// generic, and what identifies it is known now. A requirement of a protocol would be an
  /// offset in a witness table.
  fileprivate var isConstantComputed: Bool {
    if external != nil || getter == nil || getter!.isGeneric { return false }
    if kind == .settableProperty && (setter == nil || setter!.isGeneric) { return false }
    switch id {
    case .function: return true
    case .method(let m): return !m.isForeign && m.decl.nsilParent?.getAs(Decl.self) is ClassDecl
    case .none, .property: return false
    }
  }
}

extension NsilInstNode {
  /// The class `KeyPath<…>` or a subclass; `any KeyPath<…> & Sendable` names it, too.
  private var keyPathType: BridgedASTType? {
    let t = nsilValueType.ast, n = t.node
    if n.kind != .existential { return n.kind == .nominal ? t : nil }
    return n.children.first { $0.node.kind == .nominal && $0.node.decl.decl is ClassDecl }
  }

  /// KeyPathInst::getStaticInstanceClassType: the class of the constant object that this
  /// instruction stands for in Embedded Swift; nil if there can be none. Then
  /// embedded-swift-diagnostics refuses the key path.
  final var staticKeyPathClass: BridgedType? {
    guard nsilKind == .keyPathInst, let d = detail, let pattern = d.keyPath, let type = keyPathType, type.node.children.count == 2,
          !type.hasArchetype(), !d.substitutions.replacements.contains(where: { $0.hasArchetype() }) else { return nil }
    let ast = type.node.context, root = type.node.children[0], value = type.node.children[1]
    var name: StaticString = "WritableKeyPath", base = root
    for (i, c) in pattern.components.enumerated() {
      switch c.kind {
      case .storedProperty:
        guard let v = c.property as? VarDecl else { return nil }
        // A variable of a class can be written to whatever came before.
        if v.isLet { name = "KeyPath" } else if base.getClassOrBoundClass() != nil { name = "ReferenceWritableKeyPath" }
      case .tupleElement, .optionalForce: break
      case .gettableProperty, .settableProperty:
        if !c.isConstantComputed { return nil }
        // Alone, the functions that compare and hash the captured values count, too.
        if i == 0 && pattern.components.count == 1 && !c.indices.isEmpty && (c.equals?.isGeneric ?? true || c.hash?.isGeneric ?? true) { return nil }
        if c.kind == .gettableProperty { name = "KeyPath" } else if !c.hasMutatingSetter { name = "ReferenceWritableKeyPath" }
      case .optionalChain, .optionalWrap: name = "KeyPath"
      }
      base = c.type.subst(d.substitutions)
    }
    guard let decl = ast.stdlibDecl(name) else { return nil }
    return BridgedType(ast.nominalType(decl, [root, value]))
  }
}
