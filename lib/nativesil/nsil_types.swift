// Types: interned, always canonical, immortal until their context is freed. Two
// types are equal exactly if their pointers are. The Swift side of BridgedASTType
// and BridgedCanType (include/swift/AST/ASTBridging.h).

public enum NsilTypeKind: UInt8 {
  case error
  case builtinInteger          // a: width
  case builtinIntegerLiteral, builtinWord
  case builtinFloat            // a: width
  case builtinRawPointer, builtinNativeObject, builtinBridgeObject, builtinUnsafeValueBuffer
  case builtinRawUnsafeContinuation, builtinJob, builtinExecutor, builtinDefaultActorStorage
  case builtinNonDefaultDistributedActorStorage, builtinPackIndex, builtinSILToken, builtinImplicitActor
  case builtinVector           // a: count; children: element
  case builtinFixedArray       // children: size, element
  case builtinBorrow           // children: referent
  case nominal                 // decl; children: all generic arguments, outermost first
  case tuple                   // labels; children: elements
  case function                // a formal type. children: parameters, result; function
  case silFunction             // function
  case metatype                // a: representation + 1, 0 if not lowered; children: instance
  case existentialMetatype     // the same
  case existential             // children: the nominal protocols/superclass; a: NsilExistentialFlags
  case dynamicSelf             // children: static self type
  case archetype               // a: NsilArchetypeKind; b: opened id; children: interface type; signature
  case genericParam            // a: depth, b: index, c: kind; name
  case dependentMember         // children: base; name; decl: the protocol, if known
  case box                     // children: fields, then arguments; b: field count; a: mutability bits
  case weakStorage, unownedStorage, unmanagedStorage   // children: referent
  case pack                    // children: elements
  case silPack                 // children: elements; a: 1 if elements are addresses
  case packExpansion           // children: pattern, count
  case integer                 // a: value
  case moveOnlyWrapped         // children: inner (@moveOnly T)
  case blockStorage            // children: capture
}

public enum NsilArchetypeKind: Int { case primary, opened, opaque, pack, element }

/// Properties of what a type mentions anywhere inside it; computed when it is made.
struct NsilTypeContents: OptionSet {
  let rawValue: UInt16
  static let error = NsilTypeContents(rawValue: 1)
  static let archetype = NsilTypeContents(rawValue: 2)
  static let typeParameter = NsilTypeContents(rawValue: 4)
  static let openedArchetype = NsilTypeContents(rawValue: 8)
  static let elementArchetype = NsilTypeContents(rawValue: 16)
  static let opaqueArchetype = NsilTypeContents(rawValue: 32)
  static let dynamicSelf = NsilTypeContents(rawValue: 64)
  static let packExpansion = NsilTypeContents(rawValue: 128)
  static let noEscapeFunction = NsilTypeContents(rawValue: 256)
  /// A function or metatype that is not lowered.
  static let formal = NsilTypeContents(rawValue: 512)
}

/// What only function types have.
public final class NsilFunctionInfo {
  public typealias Representation = BridgedASTType.FunctionTypeRepresentation
  public var representation = Representation.Thick
  public var isNoEscape = false
  public var isAsync = false
  public var isThrowing = false        // formal types only
  public var isSendable = false
  public var isPseudogeneric = false
  public var isUnimplementable = false
  public var hasErasedIsolation = false
  /// `@caller_isolated`: nonisolated(nonsending).
  public var isCallerIsolated = false
  public var hasSelf = false           // the last parameter is `self`
  public var differentiability: UInt8 = 0
  /// 0: no coroutine, 1: yield_once, 2: yield_many, 3: yield_once_2.
  public var coroutineKind: UInt8 = 0
  public var executionSemantics: swift.ExecutionSemantics? = nil
  public var calleeConvention = BridgedArgumentConvention.Direct_Unowned
  public var parameters: [BridgedParameterInfo] = []
  public var yields: [BridgedParameterInfo] = []
  public var results: [BridgedResultInfo] = []
  public var errorResult: BridgedResultInfo? = nil
  public var invocationSignature = BridgedGenericSignature()
  public var patternSignature = BridgedGenericSignature()
  public var patternSubstitutions = BridgedSubstitutionMap()
  public var invocationSubstitutions = BridgedSubstitutionMap()
  public var witnessConformance = BridgedConformance()
  public var lifetimes: [BridgedLifetimeDependenceInfo] = []

  public init() {}

  public func copy() -> NsilFunctionInfo {
    let c = NsilFunctionInfo()
    c.representation = representation; c.isNoEscape = isNoEscape; c.isAsync = isAsync
    c.isThrowing = isThrowing; c.isSendable = isSendable; c.isPseudogeneric = isPseudogeneric
    c.isUnimplementable = isUnimplementable; c.hasErasedIsolation = hasErasedIsolation
    c.isCallerIsolated = isCallerIsolated
    c.hasSelf = hasSelf; c.differentiability = differentiability; c.coroutineKind = coroutineKind
    c.executionSemantics = executionSemantics
    c.calleeConvention = calleeConvention; c.parameters = parameters; c.yields = yields
    c.results = results; c.errorResult = errorResult; c.invocationSignature = invocationSignature
    c.patternSignature = patternSignature; c.patternSubstitutions = patternSubstitutions
    c.invocationSubstitutions = invocationSubstitutions; c.witnessConformance = witnessConformance
    c.lifetimes = lifetimes
    return c
  }

  private var flagBits: Int {
    var b = Int(representation.rawValue)
    for f in [isNoEscape, isAsync, isThrowing, isSendable, isPseudogeneric, isUnimplementable,
              hasErasedIsolation, isCallerIsolated, hasSelf] { b = b << 1 | (f ? 1 : 0) }
    b = b << 8 | Int(differentiability)
    b = b << 2 | Int(coroutineKind)
    b = b << 3 | (executionSemantics.map { Int($0.rawValue) + 1 } ?? 0)
    return b << 4 | Int(calleeConvention.rawValue)
  }

  func hash(into h: inout NsilHash) {
    h.add(flagBits)
    for list in [parameters, yields] {
      h.add(list.count)
      for p in list { h.add(p.type.type); h.add(Int(p.convention.rawValue) << 8 | Int(p.options)) }
    }
    h.add(results.count)
    for r in results { h.add(r.type.type); h.add(Int(r.convention.rawValue) << 8 | Int(r.options)) }
    if let e = errorResult { h.add(e.type.type); h.add(Int(e.convention.rawValue)) }
    h.add(invocationSignature.impl); h.add(patternSignature.impl)
    h.add(patternSubstitutions.map); h.add(invocationSubstitutions.map)
    h.add(witnessConformance.opaqueValue)
    for l in lifetimes { l.hash(into: &h) }
  }

  func isSame(_ o: NsilFunctionInfo) -> Bool {
    func same(_ a: [BridgedParameterInfo], _ b: [BridgedParameterInfo]) -> Bool {
      if a.count != b.count { return false }
      for i in 0 ..< a.count where a[i].type.type != b[i].type.type || a[i].convention != b[i].convention
        || a[i].options != b[i].options { return false }
      return true
    }
    func same(_ a: BridgedResultInfo, _ b: BridgedResultInfo) -> Bool {
      a.type.type == b.type.type && a.convention == b.convention && a.options == b.options
    }
    if flagBits != o.flagBits || !same(parameters, o.parameters) || !same(yields, o.yields)
      || results.count != o.results.count { return false }
    for i in 0 ..< results.count where !same(results[i], o.results[i]) { return false }
    switch (errorResult, o.errorResult) {
    case (nil, nil): break
    case (let a?, let b?): if !same(a, b) { return false }
    default: return false
    }
    if lifetimes.count != o.lifetimes.count { return false }
    for i in 0 ..< lifetimes.count where !lifetimes[i].isSame(o.lifetimes[i]) { return false }
    return invocationSignature.impl == o.invocationSignature.impl && patternSignature.impl == o.patternSignature.impl
      && patternSubstitutions.map == o.patternSubstitutions.map
      && invocationSubstitutions.map == o.invocationSubstitutions.map
      && witnessConformance.opaqueValue == o.witnessConformance.opaqueValue
  }

  /// Applies `f` to every type. What has become escapable depends on nothing any more
  /// (filterEscapableLifetimeDependencies in lib/AST/LifetimeDependence.cpp).
  func mapTypes(_ f: (BridgedASTType) -> BridgedASTType) -> NsilFunctionInfo {
    let c = copy()
    for i in 0 ..< c.parameters.count { c.parameters[i].type.type = f(c.parameters[i].type.getRawType()).type }
    for i in 0 ..< c.yields.count { c.yields[i].type.type = f(c.yields[i].type.getRawType()).type }
    for i in 0 ..< c.results.count { c.results[i].type.type = f(c.results[i].type.getRawType()).type }
    if var e = c.errorResult { e.type.type = f(e.type.getRawType()).type; c.errorResult = e }
    if !c.lifetimes.isEmpty {
      let targets = c.parameters.map { $0.type } + c.yields.map { $0.type } + c.results.map { $0.type }
      c.lifetimes.removeAll { d in
        guard d.targetIndex < targets.count else { return false }
        let t = targets[d.targetIndex].getRawType()
        return !t.hasTypeParameter() && t.isEscapable()
      }
    }
    return c
  }

  func forEachType(_ f: (BridgedCanType) -> ()) {
    for p in parameters { f(p.type) }
    for p in yields { f(p.type) }
    for r in results { f(r.type) }
    if let e = errorResult { f(e.type) }
  }
}

/// Answers which depend on the fields of declarations, cached per type.
struct NsilTypeProperties: OptionSet {
  let rawValue: UInt16
  static let valid = NsilTypeProperties(rawValue: 1)
  static let computing = NsilTypeProperties(rawValue: 2)
  static let trivial = NsilTypeProperties(rawValue: 4)
  static let containsRawPointer = NsilTypeProperties(rawValue: 8)
  static let addressOnly = NsilTypeProperties(rawValue: 16)
  static let moveOnly = NsilTypeProperties(rawValue: 32)
  static let nonEscapable = NsilTypeProperties(rawValue: 64)
  static let empty = NsilTypeProperties(rawValue: 128)
  static let customDeinit = NsilTypeProperties(rawValue: 256)
  static let addressableForDeps = NsilTypeProperties(rawValue: 512)
  /// Some part of the answer rests on a declaration whose layout is not known.
  static let unknownLayout = NsilTypeProperties(rawValue: 1024)
  /// Would be trivial, were it not for a non-escapable part.
  static let trivialButNonEscapable = NsilTypeProperties(rawValue: 2048)
  /// Variables of the type live to the end of their scope: not trivial, and not
  /// `@_eagerMove` all through.
  static let lexical = NsilTypeProperties(rawValue: 4096)
}

@_semantics("arc.immortal")
public final class NsilTypeNode: NsilObject {
  public let kind: NsilTypeKind
  let contents: NsilTypeContents
  let depth: UInt16
  var properties = NsilTypeProperties()
  var propertiesGeneration: UInt32 = 0
  public let a: Int
  public let b: Int
  public let c: Int
  public let children: [BridgedASTType]
  public let labels: [swift.Identifier]
  public let name: swift.Identifier
  public let decl: OptionalBridgedDeclObj
  public let function: NsilFunctionInfo?
  public let signature: BridgedGenericSignature
  unowned(unsafe) let context: NsilASTContext

  init(_ k: NsilTypeKey, _ contents: NsilTypeContents, _ depth: Int, _ context: NsilASTContext) {
    kind = k.kind; self.contents = contents; self.depth = UInt16(depth)
    a = k.a; b = k.b; c = k.c; children = k.children; labels = k.labels; name = k.name; decl = k.decl
    function = k.function; signature = k.signature; self.context = context
    super.init()
  }

  var bridged: BridgedASTType { BridgedASTType(type: UnsafeMutableRawPointer(nsilHeader(self))) }

  /// The nominal protocols and class of an existential, or of a protocol type.
  var protocols: [ProtocolDecl] {
    if kind == .nominal { return (decl.decl as? ProtocolDecl).map { [$0] } ?? [] }
    var r: [ProtocolDecl] = []
    if kind == .existential {
      for c in children { if let p = c.node.decl.decl as? ProtocolDecl { r.append(p) } }
    }
    return r
  }
}

struct NsilTypeKey {
  var kind: NsilTypeKind
  var a = 0, b = 0, c = 0
  var children: [BridgedASTType] = []
  var labels: [swift.Identifier] = []
  var name = swift.Identifier()
  var decl = OptionalBridgedDeclObj(nil)
  var function: NsilFunctionInfo? = nil
  var signature = BridgedGenericSignature()

  init(_ kind: NsilTypeKind) { self.kind = kind }

  var hash: UInt64 {
    var h = NsilHash()
    h.add(Int(kind.rawValue)); h.add(a); h.add(b); h.add(c)
    for t in children { h.add(t.type) }
    for l in labels { h.add(Int(bitPattern: l.raw)) }
    h.add(Int(bitPattern: name.raw)); h.add(Int(bitPattern: decl.obj)); h.add(signature.impl)
    function?.hash(into: &h)
    return h.value
  }

  func matches(_ n: NsilTypeNode) -> Bool {
    if kind != n.kind || a != n.a || b != n.b || c != n.c || name != n.name || decl.obj != n.decl.obj
      || signature.impl != n.signature.impl || children.count != n.children.count || labels != n.labels {
      return false
    }
    for i in 0 ..< children.count where children[i].type != n.children[i].type { return false }
    switch (function, n.function) {
    case (nil, nil): return true
    case (let x?, let y?): return x.isSame(y)
    default: return false
    }
  }
}

public enum NsilExistentialFlags {
  public static let anyObject = 1      // a layout constraint
  public static let noCopy = 2         // ~Copyable
  public static let noEscape = 4       // ~Escapable
}

extension NsilASTContext {
  /// Types nested deeper than this become the error type, so that the recursive
  /// walks over types are bounded.
  public static var maxTypeDepth: Int { 256 }

  func type(_ key: NsilTypeKey) -> BridgedASTType {
    let hash = key.hash
    if let p = typeTable.find(hash, { key.matches(BridgedASTType(type: $0).node) }) { return BridgedASTType(type: p) }
    var contents = NsilTypeContents()
    var depth = 0
    func add(_ t: BridgedASTType) {
      guard t.type != nil else { return }
      contents.formUnion(t.node.contents)
      depth = max(depth, Int(t.node.depth))
    }
    // The type parameters in a generic box's fields are its own.
    let fields = key.kind == .box && key.b < key.children.count ? key.b : 0
    for t in key.children[..<fields] { add(t) }
    if fields > 0 { contents.remove(.typeParameter) }
    for t in key.children[fields...] { add(t) }
    key.function?.forEachType { add($0.getRawType()) }
    if let f = key.function {
      // The type parameters of a generic function type are its own.
      if !f.invocationSignature.isNull || !f.patternSignature.isNull { contents.remove(.typeParameter) }
      // The pattern's substitutions are in terms of the invocation signature, if there is one.
      for t in (f.invocationSignature.isNull ? f.patternSubstitutions : f.invocationSubstitutions).replacements { add(t) }
    }
    switch key.kind {
    case .error: contents.insert(.error)
    case .archetype:
      // The interface type inside is not a mention of a type parameter.
      contents = .archetype
      switch NsilArchetypeKind(rawValue: key.a) {
      case .opened: contents.insert(.openedArchetype)
      case .element: contents.insert(.elementArchetype)
      case .opaque: contents.insert(.opaqueArchetype)
      default: break
      }
    case .genericParam, .dependentMember: contents.insert(.typeParameter)
    case .dynamicSelf: contents.insert(.dynamicSelf)
    case .packExpansion: contents.insert(.packExpansion)
    case .metatype where key.a == 0, .existentialMetatype where key.a == 0: contents.insert(.formal)
    case .function: contents.insert(.formal); fallthrough
    case .silFunction: if key.function?.isNoEscape == true { contents.insert(.noEscapeFunction) }
    default: break
    }
    if depth >= NsilASTContext.maxTypeDepth { return errorType }
    let node = NsilTypeNode(key, contents, depth + 1, self)
    let p = UnsafeMutableRawPointer(nsilHeader(node))
    typeTable.insert(hash, p)
    return BridgedASTType(type: p)
  }

  public var errorType: BridgedASTType { type(NsilTypeKey(.error)) }

  /// A builtin type without parameters.
  public func builtinType(_ kind: NsilTypeKind) -> BridgedASTType { type(NsilTypeKey(kind)) }

  public func builtinInteger(width: Int) -> BridgedASTType {
    var k = NsilTypeKey(.builtinInteger); k.a = width; return type(k)
  }
  public func builtinFloat(width: Int) -> BridgedASTType {
    var k = NsilTypeKey(.builtinFloat); k.a = width; return type(k)
  }
  public func builtinVector(count: Int, element: BridgedASTType) -> BridgedASTType {
    var k = NsilTypeKey(.builtinVector); k.a = count; k.children = [element]; return type(k)
  }
  public func builtinFixedArray(size: BridgedASTType, element: BridgedASTType) -> BridgedASTType {
    var k = NsilTypeKey(.builtinFixedArray); k.children = [size, element]; return type(k)
  }
  public func builtinBorrow(_ referent: BridgedASTType) -> BridgedASTType {
    var k = NsilTypeKey(.builtinBorrow); k.children = [referent]; return type(k)
  }
  public func integerType(_ value: Int) -> BridgedASTType {
    var k = NsilTypeKey(.integer); k.a = value; return type(k)
  }

  /// A struct, enum, class or protocol with all its generic arguments, those of
  /// outer types first.
  public func nominalType(_ decl: NominalTypeDecl, _ arguments: [BridgedASTType] = []) -> BridgedASTType {
    var k = NsilTypeKey(.nominal)
    k.decl = OptionalBridgedDeclObj(decl.bridged.obj); k.children = arguments
    return type(k)
  }
  /// Without labels, `labels` may be empty.
  /// One element without a label is that element, unless `keepsOne`: `tuple (%0)` makes a `(_: T)`.
  public func tupleType(_ elements: [BridgedASTType], labels: [swift.Identifier] = [], keepsOne: Bool = false) -> BridgedASTType {
    var k = NsilTypeKey(.tuple)
    k.children = elements
    if labels.contains(where: { !$0.isEmpty }) { k.labels = labels }
    if elements.count == 1 && !keepsOne && k.labels.isEmpty && elements[0].node.kind != .packExpansion { return elements[0] }
    return type(k)
  }
  /// A formal function type.
  public func functionType(parameters: [BridgedASTType], result: BridgedASTType, _ info: NsilFunctionInfo) -> BridgedASTType {
    var k = NsilTypeKey(.function)
    k.children = parameters + [result]; k.function = info
    return type(k)
  }
  /// A lowered function type. Don't change `info` afterwards.
  public func silFunctionType(_ info: NsilFunctionInfo) -> BridgedASTType {
    var k = NsilTypeKey(.silFunction); k.function = info; return type(k)
  }
  /// `representation` nil: a formal metatype.
  public func metatype(of instance: BridgedASTType, _ representation: BridgedASTType.MetatypeRepresentation?,
                       existential: Bool = false) -> BridgedASTType {
    var k = NsilTypeKey(existential ? .existentialMetatype : .metatype)
    k.a = representation.map { Int($0.rawValue) + 1 } ?? 0; k.children = [instance]
    return type(k)
  }
  /// `any P & Q`; `flags`: NsilExistentialFlags. The order of members is the caller's.
  public func existentialType(_ members: [BridgedASTType], flags: Int = 0) -> BridgedASTType {
    var k = NsilTypeKey(.existential); k.children = members; k.a = flags; return type(k)
  }
  public func dynamicSelfType(_ staticSelf: BridgedASTType) -> BridgedASTType {
    var k = NsilTypeKey(.dynamicSelf); k.children = [staticSelf]; return type(k)
  }
  public func genericParam(depth: Int, index: Int, kind: swift.GenericTypeParamKind = .type,
                           name: swift.Identifier = swift.Identifier()) -> BridgedASTType {
    var k = NsilTypeKey(.genericParam)
    k.a = depth; k.b = index; k.c = Int(kind.rawValue); k.name = name
    return type(k)
  }
  public func dependentMember(_ base: BridgedASTType, _ name: swift.Identifier, in proto: ProtocolDecl?) -> BridgedASTType {
    var k = NsilTypeKey(.dependentMember)
    k.children = [base]; k.name = name; k.decl = OptionalBridgedDeclObj(proto?.bridged.obj)
    return type(k)
  }
  /// `interface` is a type of `signature`; `id` tells opened archetypes apart (the
  /// UUID number the client gave).
  public func archetype(_ kind: NsilArchetypeKind, _ interface: BridgedASTType, _ signature: BridgedGenericSignature,
                        id: Int = 0, name: swift.Identifier = swift.Identifier()) -> BridgedASTType {
    var k = NsilTypeKey(.archetype)
    k.a = kind.rawValue; k.b = id; k.children = [interface]; k.signature = signature; k.name = name
    return type(k)
  }
  /// With `arguments`, the fields are in terms of `signature` (without one: of plain
  /// parameters at depth 0).
  public func boxType(fields: [(type: BridgedASTType, isMutable: Bool)], arguments: [BridgedASTType] = [],
                      signature: BridgedGenericSignature = BridgedGenericSignature()) -> BridgedASTType {
    var k = NsilTypeKey(.box)
    k.signature = signature
    k.children = fields.map { $0.type } + arguments; k.b = fields.count
    for (i, f) in fields.enumerated() where f.isMutable && i < 62 { k.a |= 1 << i }
    return type(k)
  }
  public func referenceStorage(_ kind: NsilTypeKind, _ referent: BridgedASTType) -> BridgedASTType {
    var k = NsilTypeKey(kind); k.children = [referent]; return type(k)
  }
  public func packType(_ elements: [BridgedASTType]) -> BridgedASTType {
    var k = NsilTypeKey(.pack); k.children = elements; return type(k)
  }
  public func silPackType(_ elements: [BridgedASTType], elementsAreAddresses: Bool) -> BridgedASTType {
    var k = NsilTypeKey(.silPack); k.children = elements; k.a = elementsAreAddresses ? 1 : 0; return type(k)
  }
  public func packExpansion(pattern: BridgedASTType, count: BridgedASTType) -> BridgedASTType {
    var k = NsilTypeKey(.packExpansion); k.children = [pattern, count]; return type(k)
  }
  public func moveOnlyWrapped(_ inner: BridgedASTType) -> BridgedASTType {
    var k = NsilTypeKey(.moveOnlyWrapped); k.children = [inner]; return type(k)
  }
  public func blockStorage(_ capture: BridgedASTType) -> BridgedASTType {
    var k = NsilTypeKey(.blockStorage); k.children = [capture]; return type(k)
  }

  /// A copy of `t` with every child type replaced by `f` of it.
  func rebuild(_ t: BridgedASTType, _ f: (BridgedASTType) -> BridgedASTType) -> BridgedASTType {
    let n = t.node
    if n.children.isEmpty && n.function == nil { return t }
    var k = NsilTypeKey(n.kind)
    k.a = n.a; k.b = n.b; k.c = n.c; k.labels = n.labels; k.name = n.name; k.decl = n.decl; k.signature = n.signature
    let own = n.kind == .box && n.b < n.children.count ? n.b : 0     // a generic box's fields
    k.children = n.children[..<own] + n.children[own...].map(f)
    if let info = n.function {
      if n.kind == .silFunction && !info.invocationSignature.isNull { return t }  // its types are its own
      let mapped = info.patternSignature.isNull ? info.mapTypes(f) : info.copy()
      mapped.patternSubstitutions = mapped.patternSubstitutions.mapReplacements(f)
      mapped.invocationSubstitutions = mapped.invocationSubstitutions.mapReplacements(f)
      k.function = mapped
    }
    return type(k)
  }
}

// MARK: - BridgedASTType

public struct BridgedASTType {
  public enum TraitResult { case IsNot, CanBe, Is }
  public enum MetatypeRepresentation: UInt8 { case Thin, Thick, ObjC }
  public enum FunctionTypeRepresentation: UInt8 {
    case Thick = 0, Block, Thin, CFunctionPointer
    case Method = 8, ObjCMethod, WitnessMethod, Closure, CXXMethod
    case KeyPathAccessorGetter, KeyPathAccessorSetter, KeyPathAccessorEquals, KeyPathAccessorHash, COMMethod
  }

  public var type: UnsafeMutableRawPointer?
  public init(type: UnsafeMutableRawPointer?) { self.type = type }

  /// The storage. The type must not be null.
  public var node: NsilTypeNode { unsafeBitCast(type!, to: NsilTypeNode.self) }
  public var canonical: BridgedCanType { BridgedCanType(type: type) }

  func isKind(_ k: NsilTypeKind) -> Bool { node.kind == k }
  func contains(_ c: NsilTypeContents) -> Bool { !node.contents.isDisjoint(with: c) }
  private func child(_ i: Int) -> BridgedASTType { node.children[i] }

  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(self)) }
  public func getCanonicalType() -> BridgedCanType { BridgedCanType(type: type) }
  public func asDiagnosticArgument() -> BridgedDiagnosticArgument { BridgedDiagnosticArgument(text: nsilDescribe(self)) }

  // What the type mentions.
  public func hasArchetype() -> Bool { contains(.archetype) }
  public func hasTypeParameter() -> Bool { contains(.typeParameter) }
  public func hasLocalArchetype() -> Bool { contains([.openedArchetype, .elementArchetype]) }
  public func hasOpaqueArchetype() -> Bool { contains(.opaqueArchetype) }
  public func hasExistentialArchetype() -> Bool { contains(.openedArchetype) }
  public func hasDynamicSelf() -> Bool { contains(.dynamicSelf) }
  func containsNoEscapeFunction() -> Bool { contains(.noEscapeFunction) }

  /// False for lowered types: a SIL function type, or a metatype with a representation.
  public func isLegalFormalType() -> Bool {
    let n = node
    switch n.kind {
    case .silFunction, .box, .silPack, .builtinSILToken, .weakStorage, .unownedStorage, .unmanagedStorage,
         .moveOnlyWrapped, .blockStorage:
      return false
    case .metatype, .existentialMetatype:
      return n.a == 0
    default:
      for c in n.children where !c.isLegalFormalType() { return false }
      return true
    }
  }
  public func isGenericAtAnyLevel() -> Bool {
    let n = node
    if n.kind == .nominal { return !n.children.isEmpty }
    return false
  }

  // Kinds.
  public func isArchetype() -> Bool { isKind(.archetype) }
  private func isArchetype(_ k: NsilArchetypeKind) -> Bool { isKind(.archetype) && node.a == k.rawValue }
  public func isExistentialArchetype() -> Bool { isArchetype(.opened) }
  public func isExistentialArchetypeWithError() -> Bool {
    if !isExistentialArchetype() { return false }
    for p in node.signature.protocols(of: child(0)) where p.nsilName.isSame(BridgedStringRef("Error")) { return true }
    return false
  }
  public func archetypeRequiresClass() -> Bool { isArchetype() && node.signature.requiresClass(child(0)) }
  public func isExistential() -> Bool {
    let n = node
    return n.kind == .existential || (n.kind == .nominal && n.decl.decl is ProtocolDecl)
  }
  public func isClassExistential() -> Bool {
    if !isExistential() { return false }
    let n = node
    if n.kind == .existential {
      if n.a & NsilExistentialFlags.anyObject != 0 { return true }
      for c in n.children {
        if c.node.decl.decl is ClassDecl { return true }
      }
    }
    for p in n.protocols where p.requiresClass { return true }
    return false
  }
  /// `any P<Int>`, here or in a part of the type.
  var hasParameterizedExistential: Bool {
    var work = [self]
    while let t = work.popLast() {
      let n = t.node
      if n.kind == .existential && n.children.contains(where: { $0.node.decl.decl is ProtocolDecl && !$0.node.children.isEmpty }) { return true }
      work += n.children
    }
    return false
  }
  public func isDynamicSelf() -> Bool { isKind(.dynamicSelf) }
  public func isGenericTypeParam() -> Bool { isKind(.genericParam) }
  public func isInteger() -> Bool { isKind(.integer) }
  public func isUnownedStorageType() -> Bool { isKind(.unownedStorage) }
  public func isReferenceStorageType() -> Bool {
    isKind(.unownedStorage) || isKind(.weakStorage) || isKind(.unmanagedStorage)
  }
  public func isMetatypeType() -> Bool { isKind(.metatype) }
  public func isExistentialMetatypeType() -> Bool { isKind(.existentialMetatype) }
  public func isTuple() -> Bool { isKind(.tuple) }
  public func isFunction() -> Bool { isKind(.function) || isKind(.silFunction) }
  public func isLoweredFunction() -> Bool { isKind(.silFunction) }
  public func isNoEscapeFunction() -> Bool { isKind(.silFunction) && node.function!.isNoEscape }
  public func isNoEscape() -> Bool { isFunction() && node.function!.isNoEscape }
  public func isThickFunction() -> Bool { isFunction() && node.function!.representation == .Thick }
  public func isAsyncFunction() -> Bool { isFunction() && node.function!.isAsync }
  public func isCalleeConsumedFunction() -> Bool {
    isKind(.silFunction) && node.function!.calleeConvention == .Direct_Owned && !node.function!.isNoEscape
  }
  public func isBuiltinInteger() -> Bool {
    isKind(.builtinInteger) || isKind(.builtinWord) || isKind(.builtinIntegerLiteral)
  }
  public func isBuiltinFixedWidthInteger(_ width: Int) -> Bool { isKind(.builtinInteger) && node.a == width }
  public func isBuiltinFloat() -> Bool { isKind(.builtinFloat) }
  public func isBuiltinVector() -> Bool { isKind(.builtinVector) }
  public func isBuiltinFixedArray() -> Bool { isKind(.builtinFixedArray) }
  public func isBuiltinBridgeObject() -> Bool { isKind(.builtinBridgeObject) }
  public func isBuiltinType() -> Bool {
    let r = node.kind.rawValue
    return r >= NsilTypeKind.builtinInteger.rawValue && r <= NsilTypeKind.builtinBorrow.rawValue
  }
  public func isBox() -> Bool { isKind(.box) }
  public func isPack() -> Bool { isKind(.pack) }
  public func isPackExpansion() -> Bool { isKind(.packExpansion) }
  public func isSILPack() -> Bool { isKind(.silPack) }
  public func isSILPackElementAddress() -> Bool { isKind(.silPack) && node.a != 0 }
  public func containsSILPackExpansionType() -> Bool { directlyContainsExpansion(.silPack) }
  public func Tuple_containsPackExpansionType() -> Bool { directlyContainsExpansion(.tuple) }
  private func directlyContainsExpansion(_ k: NsilTypeKind) -> Bool {
    isKind(k) && node.children.contains { $0.isPackExpansion() }
  }

  // Parts.
  public func getBuiltinVectorElementType() -> BridgedASTType { child(0) }
  public func getBuiltinFixedArraySizeType() -> BridgedCanType { child(0).canonical }
  public func getBuiltinFixedArrayElementType() -> BridgedCanType { child(1).canonical }
  /// Of `any P.Type`: P, not `any P` (ExistentialMetatypeType::getInstanceType).
  public func getInstanceTypeOfMetatype() -> BridgedASTType {
    let t = child(0)
    return isKind(.existentialMetatype) && t.isKind(.existential) && t.node.children.count == 1 ? t.child(0) : t
  }
  public func getStaticTypeOfDynamicSelf() -> BridgedASTType { child(0) }
  public func getInterfaceTypeOfArchetype() -> BridgedASTType { child(0) }
  public func getRepresentationOfMetatype() -> MetatypeRepresentation {
    MetatypeRepresentation(rawValue: UInt8(max(0, node.a - 1))) ?? .Thick
  }
  public func getValueOfIntegerType() -> BridgedOptionalInt {
    isInteger() ? BridgedOptionalInt(node.a) : BridgedOptionalInt(nilLiteral: ())
  }
  public func getFunctionTypeRepresentation() -> FunctionTypeRepresentation { node.function!.representation }
  public func getInvocationGenericSignatureOfFunctionType() -> BridgedGenericSignature {
    node.function?.invocationSignature ?? BridgedGenericSignature()
  }
  public func GenericTypeParam_getName() -> swift.Identifier { node.name }
  public func GenericTypeParam_getDepth() -> Int { node.a }
  public func GenericTypeParam_getIndex() -> Int { node.b }
  public func GenericTypeParam_getParamKind() -> swift.GenericTypeParamKind {
    swift.GenericTypeParamKind(rawValue: UInt8(node.c)) ?? .type
  }
  public func PackType_getElementTypes() -> BridgedASTTypeArray { BridgedASTTypeArray(node.children) }

  // Nominal types.
  public func getNominalDecl() -> OptionalBridgedDeclObj {
    let n = node
    return n.kind == .nominal ? n.decl : OptionalBridgedDeclObj(nil)
  }
  public func NominalType_getGenericArgs() -> BridgedASTTypeArray {
    let n = node
    guard n.kind == .nominal, let d = n.decl.decl as? NominalTypeDecl else { return BridgedASTTypeArray([]) }
    // Only the innermost parameters, as BoundGenericType does.
    let own = d.nsilOwnGenericParamCount
    return BridgedASTTypeArray(Array(n.children.suffix(own < 0 ? n.children.count : own)))
  }
  public func getContextSubstitutionMap() -> BridgedSubstitutionMap {
    let n = node
    guard n.kind == .nominal, let d = n.decl.decl as? NominalTypeDecl, !n.children.isEmpty else {
      return BridgedSubstitutionMap()
    }
    return n.context.substitutionMap(d.nsilGenericSignature(argumentCount: n.children.count), n.children)
  }
  private func isStdlib(_ name: StaticString) -> Bool {
    let n = node
    return n.kind == .nominal && n.decl.obj != nil && n.context.isStdlibDecl(n.decl.decl!, name)
  }
  public func isOptional() -> Bool { isStdlib("Optional") }
  public func getOptionalType() -> BridgedASTType {
    let ast = node.context
    guard let d = ast.stdlibDecl("Optional") else { return ast.errorType }
    return ast.nominalType(d, [self])
  }
  public func isUnsafeBufferPointerType() -> Bool { isStdlib("UnsafeBufferPointer") }
  public func isUnsafeMutableBufferPointerType() -> Bool { isStdlib("UnsafeMutableBufferPointer") }
  public func isUnsafeRawBufferPointerType() -> Bool { isStdlib("UnsafeRawBufferPointer") }
  public func isUnsafeMutableRawBufferPointerType() -> Bool { isStdlib("UnsafeMutableRawBufferPointer") }
  public func getAnyPointerElementType() -> BridgedASTType {
    if isStdlib("UnsafePointer") || isStdlib("UnsafeMutablePointer")
      || isStdlib("AutoreleasingUnsafeMutablePointer") { return child(0) }
    if isStdlib("UnsafeRawPointer") || isStdlib("UnsafeMutableRawPointer") { return node.context.tupleType([]) }
    return BridgedASTType(type: nil)
  }

  public func getSuperClassType() -> BridgedASTType {
    let n = node
    if n.kind == .archetype {
      let s = n.signature.superclass(of: child(0))
      // `T: C<U>`: the U of the same environment.
      return n.a == NsilArchetypeKind.primary.rawValue && s.type != nil && s.hasTypeParameter() ? n.signature.mapTypeIntoEnvironment(s) : s
    }
    guard n.kind == .nominal, let c = n.decl.decl as? ClassDecl, let s = c.nsilSuperclass else {
      return BridgedASTType(type: nil)
    }
    return n.children.isEmpty ? s : s.subst(getContextSubstitutionMap())
  }
  /// The class of a class type, of `Self`, or of an archetype bound to one.
  func getClassOrBoundClass() -> ClassDecl? {
    let n = node
    switch n.kind {
    case .nominal: return n.decl.decl as? ClassDecl
    case .dynamicSelf: return child(0).getClassOrBoundClass()
    case .archetype:
      let s = n.signature.superclass(of: child(0))
      return s.type == nil ? nil : s.getClassOrBoundClass()
    default: return nil
    }
  }

  /// lib/AST/Type.cpp, TypeBase::canBeClass.
  public func canBeClass() -> TraitResult {
    let n = node
    switch n.kind {
    case .nominal: return n.decl.decl is ClassDecl ? .Is : (isExistential() ? .CanBe : .IsNot)
    case .existential: return .CanBe
    case .dynamicSelf: return .Is
    case .archetype: return archetypeRequiresClass() ? .Is : .CanBe
    case .genericParam, .dependentMember: return .CanBe
    default: return .IsNot
    }
  }

  /// No value of this type can exist: `Never`, an enum without cases, or a tuple or
  /// struct with such a part.
  public func isStructurallyUninhabited() -> Bool {
    let n = node
    switch n.kind {
    case .tuple:
      for c in n.children where c.isStructurallyUninhabited() { return true }
      return false
    case .nominal:
      if let e = n.decl.decl as? EnumDecl { return e.nsilLayoutIsKnown && e.nsilCases.isEmpty }
      return false
    default: return false
    }
  }

  public func isEscapable() -> Bool { !node.context.properties(of: self).contains(.nonEscapable) }

  // Substitution.
  public func subst(_ map: BridgedSubstitutionMap) -> BridgedASTType {
    if map.map == nil || node.contents.isDisjoint(with: [.archetype, .typeParameter]) { return self }
    return node.context.substitute(self, map)
  }
  /// SILType::subst: `self` is the type of a value. A function that takes the place of a type
  /// parameter is stored with all of its parameters and results abstract, a metatype is thick.
  func substLowered(_ map: BridgedSubstitutionMap) -> BridgedASTType {
    let r = subst(map)
    return r.contains(.formal) && r.type != type ? node.context.lower(r, pattern: self, in: map.signature) : r
  }
  public func mapOutOfEnvironment() -> BridgedASTType {
    if !contains(.archetype) { return self }
    return node.context.mapOutOfEnvironment(self)
  }
  public func getReducedType(_ sig: BridgedGenericSignature) -> BridgedCanType { sig.reduce(self).canonical }
  public func checkConformance(_ proto: BridgedDeclObj) -> BridgedConformance {
    node.context.lookupConformance(self, proto.getAs(ProtocolDecl.self))
  }
}

public struct BridgedCanType {
  public var type: UnsafeMutableRawPointer?
  public init() { type = nil }
  init(type: UnsafeMutableRawPointer?) { self.type = type }
  public init(_ t: BridgedASTType) { type = t.type }
  public func getRawType() -> BridgedASTType { BridgedASTType(type: type) }
  public var node: NsilTypeNode { getRawType().node }

  public func hasLocalArchetypeFromEnvironment(_ env: BridgedGenericEnvironment) -> Bool {
    guard getRawType().hasLocalArchetype() else { return false }
    var found = false
    node.context.forEachLeaf(getRawType()) { t in
      let n = t.node
      if n.kind == .archetype && n.signature.impl == env.signature.impl && n.b == env.id
        && (n.a == NsilArchetypeKind.opened.rawValue || n.a == NsilArchetypeKind.element.rawValue) { found = true }
    }
    return found
  }
  public func SILFunctionType_getSubstGenericSignature() -> BridgedCanGenericSignature {
    let f = node.function
    let s = f.map { $0.patternSignature.isNull ? $0.invocationSignature : $0.patternSignature }
    return BridgedCanGenericSignature(impl: s?.impl)
  }
  public func collectExistentialConformances(_ existential: BridgedCanType) -> BridgedConformanceArray {
    let ast = node.context
    return BridgedConformanceArray(existential.node.protocols.map { ast.lookupConformance(getRawType(), $0) })
  }
}

public struct BridgedASTTypeArray {
  let types: [BridgedASTType]
  init(_ t: [BridgedASTType]) { types = t }
  public func getCount() -> Int { types.count }
  public func getAt(_ i: Int) -> BridgedASTType { types[i] }
}
