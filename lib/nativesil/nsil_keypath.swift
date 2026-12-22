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
