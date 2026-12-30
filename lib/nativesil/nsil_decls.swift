// The AST context and declarations. SIL text names types without saying what they
// contain, so what a pass may ask about a declaration is what the client told us:
// README.md, "Unknown declarations". The Swift side of BridgedASTContext and
// BridgedDeclObj (include/swift/AST/ASTBridging.h).

/// Owns the interned names, types, signatures, conformances and all declarations.
/// Everything reached from it dies with it.
public final class NsilASTContext {
  private var arena = NsilArena()
  private var names = NsilInternTable()
  var typeTable = NsilInternTable()
  var signatureTable = NsilInternTable()
  var conformanceTable = NsilInternTable()
  var substitutionTable = NsilInternTable()
  private var decls: [SwiftObject] = []
  private var modules: [ModuleDecl] = []
  private var missing: MissingDecl? = nil
  private var stdlibDecls: [(name: swift.Identifier, decl: NominalTypeDecl)] = []

  /// Asked once per nominal type whose layout is not known when a pass wants it. It
  /// may call `nsilSetFields`, `nsilSetCases` or `nsilSetTraits`, or do nothing.
  public var declProvider: ((NominalTypeDecl) -> ())? = nil
  /// Asked once for what a protocol requires of its associated types, in terms of Self,
  /// the parameter with depth and index 0: `Self.Index : Comparable`.
  public var protocolRequirementsProvider: ((ProtocolDecl) -> [NsilRequirement])? = nil
  /// Declares a type of the module `Swift` that nothing has named yet, or returns nil.
  public var stdlibDeclProvider: ((swift.Identifier) -> NominalTypeDecl?)? = nil
  /// Asked for the associated type `name` of a normal conformance that has no witness for
  /// it yet. The answer, in terms of the conforming type's parameters, is kept.
  public var typeWitnessProvider: ((BridgedConformance, swift.Identifier) -> BridgedASTType?)? = nil
  /// Receives what passes diagnose.
  public var diagnosticHandler: ((NsilDiagnostic) -> ())? = nil
  /// There was an error. The SIL may not be right any more: memory has no value, for instance.
  public private(set) var hadError = false
  public func diagnose(_ d: NsilDiagnostic) {
    if d.id.severity == .error { hadError = true }
    diagnosticHandler?(d)
  }
  /// What the client's AST has at the location of an instruction that a diagnostic is about.
  /// Without it messages name builtin types and values, and a few aren't given at all.
  public var sourceNode: ((BridgedLocation) -> NsilSourceNode?)? = nil
  /// Language features passes ask about.
  public var features: [BridgedFeature] = []

  /// Goes up when a declaration changes; types cache answers per generation.
  var generation: UInt32 = 1
  private var lastEnvironmentID = 1 << 32     // above the ones that clients choose
  /// A number for a generic environment of an opened existential or pack element.
  /// The environments that others were cloned from, for the printer's names.
  public private(set) var environmentOrigins: [Int: Int] = [:]
  public func makeEnvironmentID(from origin: Int? = nil) -> Int {
    lastEnvironmentID += 1
    if let origin { environmentOrigins[lastEnvironmentID] = environmentOrigins[origin] ?? origin }
    return lastEnvironmentID
  }
  var propertyDepth = 0
  var propertyBudget = 0

  public init() {}

  deinit {
    for t in [typeTable, signatureTable, conformanceTable, substitutionTable] {
      t.forEach { nsilFree($0.assumingMemoryBound(to: BridgedSwiftObject.self)) }
    }
    stdlibDecls = []; modules = []; missing = nil
    // Declarations refer to each other: all references go before the first is freed.
    for d in decls { let n = d.getAs(NsilDeclNode.self); n.nsilNominal = nil; n.nsilParameters = []; n.nsilInitAccessor = nil }
    for d in decls { nsilFree(d) }
    arena.freeAll()
  }

  public var bridged: BridgedASTContext { BridgedASTContext(raw: Unmanaged.passUnretained(self).toOpaque()) }
  public var typeCount: Int { typeTable.count }

  // MARK: Names

  func intern(_ s: BridgedStringRef) -> swift.Identifier {
    if s.isEmpty { return swift.Identifier() }
    var h = NsilHash()
    h.add(s)
    func bytes(_ p: UnsafeMutableRawPointer) -> BridgedStringRef {
      BridgedStringRef(data: UnsafePointer((p + 8).assumingMemoryBound(to: UInt8.self)), count: p.load(as: Int.self))
    }
    if let p = names.find(h.value, { bytes($0).isSame(s) }) { return swift.Identifier(interned: bytes(p)) }
    let p = arena.allocate(8 + s.count + 1)
    p.storeBytes(of: s.count, as: Int.self)
    (p + 8).copyMemory(from: s.data!, byteCount: s.count)
    (p + 8 + s.count).storeBytes(of: 0, as: UInt8.self)
    names.insert(h.value, p)
    return swift.Identifier(interned: bytes(p))
  }
  public func identifier(_ s: String) -> swift.Identifier { s._withBridgedStringRef { intern($0) } }
  /// A copy of the bytes that lives as long as the context.
  public func string(_ s: String) -> BridgedStringRef { identifier(s).str() }

  // MARK: Making declarations

  /// Takes a new declaration into the context.
  func adopt<D: Decl>(_ d: D, _ name: swift.Identifier, _ parent: Decl?) -> D {
    d.nsilContext = Unmanaged.passUnretained(self)
    d.nsilNameIdentifier = name
    d.nsilParent = parent.map { SwiftObject($0) }
    decls.append(SwiftObject(d))
    return d
  }

  /// The module of this name; made the first time.
  public func makeModule(_ name: String) -> ModuleDecl {
    let id = identifier(name)
    for m in modules where m.nsilNameIdentifier == id { return m }
    let m = adopt(ModuleDecl(), id, nil)
    modules.append(m)
    return m
  }

  private func finish<D: NominalTypeDecl>(_ d: D, _ sig: BridgedGenericSignature) -> D {
    d.nsilNominal = NsilNominalInfo()
    d.nsilSignature = sig
    if let m = d.nsilParent?.getAs(Decl.self) as? ModuleDecl, m.nsilName.isSame(BridgedStringRef("Swift")) {
      stdlibDecls.append((d.nsilNameIdentifier, d))
    }
    return d
  }
  /// `signature`: all generic parameters, those of outer types included.
  public func makeStruct(_ name: String, in parent: Decl, _ signature: BridgedGenericSignature = .init()) -> StructDecl {
    finish(adopt(StructDecl(), identifier(name), parent), signature)
  }
  public func makeEnum(_ name: String, in parent: Decl, _ signature: BridgedGenericSignature = .init()) -> EnumDecl {
    finish(adopt(EnumDecl(), identifier(name), parent), signature)
  }
  public func makeClass(_ name: String, in parent: Decl, superclass: BridgedASTType? = nil,
                        _ signature: BridgedGenericSignature = .init()) -> ClassDecl {
    let c = finish(adopt(ClassDecl(), identifier(name), parent), signature)
    c.nsilNominal!.superclass = superclass ?? BridgedASTType(type: nil)
    let d = adopt(DestructorDecl(), identifier("deinit"), c)
    c.nsilNominal!.destructor = SwiftObject(d)
    return c
  }
  public func makeProtocol(_ name: String, in parent: Decl, inherits: [ProtocolDecl] = [],
                           requiresClass: Bool = false, isMarker: Bool = false) -> ProtocolDecl {
    let p = finish(adopt(ProtocolDecl(), identifier(name), parent), .init())
    let i = p.nsilNominal!
    i.requiresClass = requiresClass || inherits.contains { $0.requiresClass }
    i.isMarker = isMarker
    for q in inherits {
      for r in [q] + q.nsilInheritedProtocols where !i.inherited.contains(where: { $0 === r }) { i.inherited.append(r) }
    }
    i.layoutKnown = true
    return p
  }
  public func makeVar(_ name: String, in parent: Decl, type: BridgedASTType, isLet: Bool = false) -> VarDecl {
    let v = adopt(VarDecl(), identifier(name), parent)
    v.nsilInterfaceType = type; v.nsilFlags.set(.isLet, isLet)
    return v
  }
  public func makeParam(_ name: String, in parent: Decl?, type: BridgedASTType) -> ParamDecl {
    let v = adopt(ParamDecl(), identifier(name), parent)
    v.nsilInterfaceType = type; v.nsilFlags.insert(.isLet)
    return v
  }
  public func makeFunc(_ name: String, in parent: Decl) -> FuncDecl { adopt(FuncDecl(), identifier(name), parent) }
  public func makeAccessor(_ name: String, in parent: Decl) -> AccessorDecl {
    adopt(AccessorDecl(), identifier(name), parent)
  }
  public func makeConstructor(in parent: Decl, isFailable: Bool = false) -> ConstructorDecl {
    let c = adopt(ConstructorDecl(), identifier("init"), parent)
    c.nsilFlags.set(.isFailable, isFailable)
    return c
  }
  public func makeAssociatedType(_ name: String, in proto: ProtocolDecl) -> AssociatedTypeDecl {
    adopt(AssociatedTypeDecl(), identifier(name), proto)
  }

  // MARK: The standard library

  /// A nominal type of the module named `Swift`.
  public func stdlibDecl(_ name: String) -> NominalTypeDecl? {
    stdlibDecl(identifier(name))
  }
  private func stdlibDecl(_ id: swift.Identifier) -> NominalTypeDecl? {
    for d in stdlibDecls where d.name == id { return d.decl }
    return stdlibDeclProvider?(id)
  }
  /// The same, but if the client has not declared it, a struct about which nothing is
  /// known. For API that has no way to say "none".
  func stdlibStruct(_ name: StaticString) -> NominalTypeDecl {
    stdlibDecl(name) ?? makeStruct(String(BridgedStringRef(name)), in: makeModule("Swift"))
  }
  /// What declaration references without a declaration refer to.
  var missingDecl: Decl {
    if let missing { return missing }
    let d = adopt(MissingDecl(), identifier("<<missing>>"), nil)
    missing = d
    return d
  }
  func stdlibDecl(_ name: StaticString) -> NominalTypeDecl? {
    stdlibDecl(intern(BridgedStringRef(name)))
  }
  func isStdlibDecl(_ d: Decl, _ name: StaticString) -> Bool {
    if !d.nsilName.isSame(BridgedStringRef(name)) { return false }
    guard let m = d.nsilParent?.getAs(Decl.self) as? ModuleDecl else { return false }
    return m.nsilName.isSame(BridgedStringRef("Swift"))
  }

  func declarationsChanged() { generation &+= 1 }
}

public struct NsilDeclFlags: OptionSet {
  public let rawValue: UInt32
  public init(rawValue: UInt32) { self.rawValue = rawValue }
  public static let isImplicit = NsilDeclFlags(rawValue: 1)
  public static let isObjC = NsilDeclFlags(rawValue: 2)
  public static let hasClangNode = NsilDeclFlags(rawValue: 4)
  public static let isConst = NsilDeclFlags(rawValue: 8)
  public static let isLet = NsilDeclFlags(rawValue: 16)
  public static let hasInitialValue = NsilDeclFlags(rawValue: 32)
  public static let isGlobalActor = NsilDeclFlags(rawValue: 64)
  public static let hasNonUniqueDefinition = NsilDeclFlags(rawValue: 128)
  public static let hasUnavailableCases = NsilDeclFlags(rawValue: 256)
  public static let isForeign = NsilDeclFlags(rawValue: 512)
  public static let isOverridden = NsilDeclFlags(rawValue: 1024)
  public static let isDistributedAdHocWitness = NsilDeclFlags(rawValue: 2048)
  /// A type that is declared in a function: `#<abstract function>S.x`.
  public static let isLocal = NsilDeclFlags(rawValue: 131072)
  public static let isInheritable = NsilDeclFlags(rawValue: 4096)
  public static let isFailable = NsilDeclFlags(rawValue: 8192)
  public static let isIsolated = NsilDeclFlags(rawValue: 16384)
  public static let isActor = NsilDeclFlags(rawValue: 32768)
  public static let isFinal = NsilDeclFlags(rawValue: 65536)

  mutating func set(_ f: NsilDeclFlags, _ on: Bool) { if on { insert(f) } else { remove(f) } }
}

/// What the client says about a type whose fields or cases it does not know (or does
/// not want passes to look into).
public struct NsilDeclTraits: OptionSet {
  public let rawValue: UInt32
  public init(rawValue: UInt32) { self.rawValue = rawValue }
  /// No reference counting: copying is a bit copy.
  public static let trivial = NsilDeclTraits(rawValue: 1)
  /// Values only exist in memory.
  public static let addressOnly = NsilDeclTraits(rawValue: 2)
  public static let containsRawPointer = NsilDeclTraits(rawValue: 4)
  // These also hold for types with known fields.
  /// `~Copyable`.
  public static let moveOnly = NsilDeclTraits(rawValue: 8)
  /// `~Escapable`.
  public static let nonEscapable = NsilDeclTraits(rawValue: 16)
  /// The layout may change in a later version of its module.
  public static let resilient = NsilDeclTraits(rawValue: 32)
  /// @_rawLayout, and imported C types with bitfields or unions.
  public static let unreferenceableStorage = NsilDeclTraits(rawValue: 64)
  /// @_addressableForDependencies
  public static let addressableForDeps = NsilDeclTraits(rawValue: 128)
  /// An enum that may get cases in a later version.
  public static let nonExhaustive = NsilDeclTraits(rawValue: 256)
  /// `@_semantics("arc.immortal")`
  public static let immortal = NsilDeclTraits(rawValue: 512)
  /// `extension S: Copyable where T: Copyable`
  public static let copyableIfArguments = NsilDeclTraits(rawValue: 4096)
  public static let escapableIfArguments = NsilDeclTraits(rawValue: 8192)
  /// `@_eagerMove` and `@_lexical`.
  public static let eagerMove = NsilDeclTraits(rawValue: 1024)
  public static let lexical = NsilDeclTraits(rawValue: 2048)
}

/// `@_rawLayout`: storage that no field describes, for the layout in memory.
public struct NsilRawLayout {
  /// `size: 4, alignment: 4`; both 0 if it is like a type.
  public var size = 0, alignment = 0
  /// `like: T` or `likeArrayOf: T`, in the declaration's parameters, not lowered; `type` is nil
  /// if there is none.
  public var like = BridgedASTType(type: nil)
  /// `count: N`, an integer or a parameter; `type` is nil without one.
  public var count = BridgedASTType(type: nil)
  public var movesAsLike = false
  public init() {}
}

/// `@storageRestrictions(initializes: _x, accesses: _y) init(value)` of a computed property.
public struct NsilInitAccessor {
  /// Stored properties of the same type, in the order of the accessor's parameters.
  public var initializes: [VarDecl], accesses: [VarDecl]
  public var hasSetter: Bool
}

/// What nominal types have beyond other declarations.
final class NsilNominalInfo {
  var layoutKnown = false        // fields or cases are complete
  var traitsKnown = false
  var providerAsked = false
  var traits = NsilDeclTraits()
  var alignment = 0
  var fields: [VarDecl] = []
  var cases: [EnumElementDecl] = []
  var initAccessorProperties: [VarDecl] = []
  var superclass = BridgedASTType(type: nil)
  var rawType = BridgedASTType(type: nil)
  var rawLayout: NsilRawLayout? = nil
  var rawLayoutLike: BridgedASTType { rawLayout?.like ?? BridgedASTType(type: nil) }
  var rawLayoutCount: BridgedASTType { rawLayout?.count ?? BridgedASTType(type: nil) }
  var destructor: SwiftObject? = nil
  var inherited: [ProtocolDecl] = []
  var conformances: [BridgedConformance] = []
  var requirements: [NsilRequirement]? = nil
  var members: [Decl] = []
  var requiresClass = false
  var isMarker = false
  var declaredType = BridgedASTType(type: nil)
}

@_semantics("arc.immortal")
public class NsilDeclNode: NsilObject {
  fileprivate(set) final var nsilContext: Unmanaged<NsilASTContext>! = nil
  final var nsilNameIdentifier = swift.Identifier()
  final var nsilParent: SwiftObject? = nil
  final var nsilInterfaceType = BridgedASTType(type: nil)
  final var nsilSignature = BridgedGenericSignature()
  final var nsilNominal: NsilNominalInfo? = nil
  final var nsilParameters: [ParamDecl] = []
  public final var nsilLoc = swift.SourceLoc()
  /// Of a variable: the `let` that declares it and nothing else. Not set for parameters and
  /// the variables of patterns, `for` and capture lists, where changing the word isn't enough.
  public final var nsilLetLoc = swift.SourceLoc()
  public final var nsilFlags = NsilDeclFlags()
  public final var nsilAccess = swift.AccessLevel.Internal
  /// Only for printing: the names of the generic parameters in `nsilInterfaceType`, and
  /// which accessor this is, as in `#C.x!getter`.
  public final var nsilParameterNames: [swift.Identifier] = []
  public final var nsilAccessorKind = BridgedStringRef()
  /// Of the stored property behind a property with a wrapper: that one's name.
  public final var nsilWrappedName = swift.Identifier()
  public final var nsilInitAccessor: NsilInitAccessor? = nil
  /// Of a function or subscript: with argument labels, as in `init(truncatingIfNeeded:)` or
  /// `prefix -(_:)`. Empty if unknown: SIL text doesn't have them.
  public final var nsilFullName = swift.Identifier()

  final var nsilAST: NsilASTContext { nsilContext.takeUnretainedValue() }
  public final var nsilName: BridgedStringRef { nsilNameIdentifier.str() }
}

extension NominalTypeDecl {
  private func changed() { nsilAST.declarationsChanged() }

  /// All generic parameters, those of outer types included.
  var nsilAllParams: [BridgedASTType] { nsilSignature.isNull ? [] : nsilSignature.node.params }

  /// The number of the type's own generic parameters; negative if it was declared
  /// without a signature.
  var nsilOwnGenericParamCount: Int {
    if nsilSignature.isNull { return -1 }
    let outer = (nsilParent?.getAs(Decl.self) as? NominalTypeDecl)?.nsilAllParams.count ?? 0
    return nsilAllParams.count - outer
  }
  /// The declared signature or, for a type used with arguments but declared without
  /// one, a plain signature of the right length.
  func nsilGenericSignature(argumentCount n: Int) -> BridgedGenericSignature {
    if !nsilSignature.isNull { return nsilSignature }
    let ast = nsilAST
    return ast.genericSignature((0 ..< n).map { ast.genericParam(depth: 0, index: $0) })
  }

  public var nsilDeclaredType: BridgedASTType {
    let i = nsilNominal!
    if i.declaredType.type == nil { i.declaredType = nsilAST.nominalType(self, nsilAllParams) }
    return i.declaredType
  }
  var nsilConformances: [BridgedConformance] {
    get { nsilNominal!.conformances }
    set { nsilNominal!.conformances = newValue; changed() }
  }
  var nsilSuperclass: BridgedASTType? {
    let s = nsilNominal!.superclass
    return s.type == nil ? nil : s
  }
  public func nsilSetSuperclass(_ t: BridgedASTType) { nsilNominal!.superclass = t; changed() }
  var nsilInheritedProtocols: [ProtocolDecl] { nsilNominal!.inherited }
  /// Of a protocol, its own (not those of the protocols it inherits from).
  var nsilRequirements: [NsilRequirement] {
    let i = nsilNominal!
    if let r = i.requirements { return r }
    i.requirements = []        // for a client that asks while it answers
    if let p = self as? ProtocolDecl, let f = nsilAST.protocolRequirementsProvider { i.requirements = f(p) }
    return i.requirements!
  }

  /// The fields or cases, or traits, are known; asks the provider the first time.
  func nsilResolve() -> NsilNominalInfo {
    let i = nsilNominal!
    if !i.layoutKnown && !i.traitsKnown && !i.providerAsked {
      i.providerAsked = true
      nsilAST.declProvider?(self)
    }
    return i
  }
  public var nsilLayoutIsKnown: Bool { nsilResolve().layoutKnown }
  public var nsilFields: [VarDecl] { nsilResolve().fields }
  public var nsilCases: [EnumElementDecl] { nsilResolve().cases }
  public var nsilTraits: NsilDeclTraits { nsilResolve().traits }
  /// `@_alignment(n)`; 0: none. No SIL depends on it, only the layout in memory.
  public var nsilAlignment: Int { nsilResolve().alignment }
  public func nsilSetAlignment(_ n: Int) { nsilNominal!.alignment = n; changed() }

  /// Declares the stored properties of a struct or class, in order. For a class,
  /// only its own.
  @discardableResult
  public func nsilSetFields(_ fields: [(name: String, type: BridgedASTType, isLet: Bool)]) -> [VarDecl] {
    let i = nsilNominal!
    i.fields = fields.map { nsilAST.makeVar($0.name, in: self, type: $0.type, isLet: $0.isLet) }
    i.layoutKnown = true
    changed()
    return i.fields
  }
  /// The computed properties with an `init` accessor, in order.
  public var nsilInitAccessorProperties: [VarDecl] { nsilResolve().initAccessorProperties }
  /// Declares them, after the fields; names of other fields than the type's own are ignored.
  public func nsilSetInitAccessors(_ all: [(name: String, type: BridgedASTType, initializes: [String], accesses: [String], hasSetter: Bool)]) {
    let i = nsilNominal!
    func fields(_ names: [String]) -> [VarDecl] {
      names.compactMap { n in let id = nsilAST.identifier(n); return i.fields.first { $0.nsilNameIdentifier == id } }
    }
    i.initAccessorProperties = all.map {
      let v = nsilAST.makeVar($0.name, in: self, type: $0.type)
      v.nsilInitAccessor = NsilInitAccessor(initializes: fields($0.initializes), accesses: fields($0.accesses), hasSetter: $0.hasSetter)
      return v
    }
    changed()
  }
  /// The traits that also hold for types with known fields are added to those already
  /// set. If no fields or cases were declared, `traits` is all that is known.
  public func nsilSetTraits(_ traits: NsilDeclTraits) {
    let i = nsilNominal!
    i.traits = traits
    i.traitsKnown = true
    changed()
  }
  /// Declares that the type has a user-defined deinit (or a class one).
  @discardableResult
  public func nsilSetDestructor() -> DestructorDecl {
    if let d = nsilNominal!.destructor { return d.getAs(DestructorDecl.self) }
    let d = nsilAST.adopt(DestructorDecl(), nsilAST.identifier("deinit"), self)
    nsilNominal!.destructor = SwiftObject(d)
    changed()
    return d
  }
  /// What `@_rawLayout` says; nil if the type has none.
  public var nsilRawLayout: NsilRawLayout? { nsilResolve().rawLayout }
  public func nsilSetRawLayout(_ l: NsilRawLayout) {
    nsilNominal!.rawLayout = l
    nsilNominal!.traits.insert(.unreferenceableStorage)
    changed()
  }
}

extension EnumDecl {
  /// Declares the cases in order; `payload` nil: no associated values.
  @discardableResult
  public func nsilSetCases(_ cases: [(name: String, payload: BridgedASTType?)], rawType: BridgedASTType? = nil) -> [EnumElementDecl] {
    let i = nsilNominal!, ast = nsilAST
    i.cases = cases.map { c in
      let e = ast.adopt(EnumElementDecl(), ast.identifier(c.name), self)
      if let p = c.payload {
        e.nsilInterfaceType = p
        e.nsilParameters = [ast.makeParam("", in: e, type: p)]
      }
      return e
    }
    if let rawType { i.rawType = rawType }
    i.layoutKnown = true
    ast.declarationsChanged()
    return i.cases
  }
}

extension Decl {
  final func nsilAsContext() -> DeclContext? {
    if let d = self as? GenericTypeDecl { return d }
    if let d = self as? ModuleDecl { return d }
    if let d = self as? AbstractFunctionDecl { return d }
    if let d = self as? SubscriptDecl { return d }
    if let d = self as? ExtensionDecl { return d }
    if let d = self as? TopLevelCodeDecl { return d }
    return nil
  }
}

// MARK: - Bridged structs

public struct BridgedASTContext {
  public let raw: UnsafeMutableRawPointer
  public init(raw: UnsafeMutableRawPointer) { self.raw = raw }
  public var native: NsilASTContext { Unmanaged<NsilASTContext>.fromOpaque(raw).takeUnretainedValue() }
  public func getIdentifier(_ s: BridgedStringRef) -> swift.Identifier { native.intern(s) }
  public var langOpts: BridgedLangOptions { BridgedLangOptions(context: native) }
}

public struct BridgedLangOptions {
  unowned(unsafe) let context: NsilASTContext
  public func hasFeature(_ f: BridgedFeature) -> Bool { context.features.contains(f) }
}

/// Only the features that the vendored sources ask about.
public enum BridgedFeature: UInt8 {
  case Embedded, NoncopyableGenerics, LifetimeDependence, Lifetimes, AddressableTypes, AddressableParameters
  case OpaqueArchetypes, StaticExclusiveOnly, CoroutineAccessors, RawLayout, DifferentiableProgramming
  case ConsumeSelfInDeinit, MutateAndConsumeInDeinit, MoveOnlyPartialReinitialization
}

public struct BridgedDeclContext {
  public let raw: UnsafeMutableRawPointer
  public init(raw: UnsafeMutableRawPointer) { self.raw = raw }
  init(_ d: Decl) { raw = UnsafeMutableRawPointer(SwiftObject(d)) }
  var decl: Decl { raw.assumingMemoryBound(to: BridgedSwiftObject.self).getAs(Decl.self) }
  public var astContext: BridgedASTContext { decl.nsilAST.bridged }
  public var isClosureExpr: Bool { false }
}
public struct BridgedNullableDeclContext {
  public let raw: UnsafeMutableRawPointer?
  init(raw: UnsafeMutableRawPointer?) { self.raw = raw }
}

public struct OptionalBridgedDeclObj {
  public var obj: OptionalSwiftObject
  public init(_ obj: OptionalSwiftObject) { self.obj = obj }
}

public struct BridgedParameterList {
  let owner: SwiftObject   // the function or enum element
  private var params: [ParamDecl] { owner.getAs(Decl.self).nsilParameters }
  public var size: Int { params.count }
  func getDecl(_ i: Int) -> ParamDecl { params[i] }
}

public struct BridgedDeclObj {
  public var obj: SwiftObject
  public init(_ obj: SwiftObject) { self.obj = obj }
  private var nominal: NominalTypeDecl { obj.getAs(NominalTypeDecl.self) }
  private var info: NsilNominalInfo { nominal.nsilResolve() }
  private func flag(_ f: NsilDeclFlags) -> Bool { decl.nsilFlags.contains(f) }

  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(decl)) }
  public func getLoc() -> swift.SourceLoc { decl.nsilLoc }
  public func getModuleContext() -> BridgedDeclObj {
    var d = obj
    while let p = d.getAs(Decl.self).nsilParent { d = p }
    return BridgedDeclObj(d)
  }
  public func getParent() -> OptionalBridgedDeclObj { OptionalBridgedDeclObj(decl.nsilParent) }
  public func getDeclContext() -> BridgedNullableDeclContext {
    BridgedNullableDeclContext(raw: decl.nsilParent.map { UnsafeMutableRawPointer($0) })
  }
  public func asGenericContext() -> BridgedDeclContext { BridgedDeclContext(decl) }
  public func asTopLevelCodeDecl() -> BridgedDeclContext { BridgedDeclContext(decl) }
  public func asModuleDecl() -> BridgedDeclContext { BridgedDeclContext(decl) }
  public func setImplicit() { decl.nsilFlags.insert(.isImplicit) }
  public func hasClangNode() -> Bool { flag(.hasClangNode) }

  public func Type_getName() -> BridgedStringRef { decl.nsilName }
  public func Value_getUserFacingName() -> BridgedStringRef { decl.nsilName }
  public func Value_getNameLoc() -> swift.SourceLoc { decl.nsilLoc }
  public func Value_asDiagnosticArgument() -> BridgedDiagnosticArgument { BridgedDiagnosticArgument(decl.nsilName) }
  public func Value_getBaseIdentifier() -> swift.Identifier { decl.nsilNameIdentifier }
  public func Value_isObjC() -> Bool { flag(.isObjC) }
  public func ValueDecl_setAccess(_ a: swift.AccessLevel) { decl.nsilAccess = a }
  public func ValueDecl_hasOpenAccess(_ dc: BridgedDeclContext) -> Bool { decl.nsilAccess == .Open }
  public func ValueDecl_hasOpenAccess() -> Bool { decl.nsilAccess == .Open }

  public func AbstractStorage_isConst() -> Bool { flag(.isConst) }
  public func Var_isLet() -> Bool { flag(.isLet) }
  public func Var_hasInitialValue() -> Bool { flag(.hasInitialValue) }
  /// Suggests changing `let` to `var`, if the client has said where the `let` is.
  public func Var_emitLetToVarNoteIfSimple() {
    let d = decl
    if !Var_isLet() || !d.nsilLetLoc.isValid() { return }
    d.nsilAST.diagnose(NsilDiagnostic(id: .convert_let_to_var, arguments: [], location: d.nsilLetLoc,
                                                fixIts: [(d.nsilLetLoc, 3, "var")]))
  }
  public func Param_getConsumingSpecifierLoc() -> swift.SourceLoc { swift.SourceLoc() }

  public func GenericType_isGenericAtAnyLevel() -> Bool { !decl.nsilSignature.isNull }
  public func GenericContext_setGenericSignature(_ s: BridgedGenericSignature) {
    decl.nsilSignature = s
    decl.nsilAST.declarationsChanged()
  }

  public func NominalType_isGlobalActor() -> Bool { flag(.isGlobalActor) }
  public func NominalType_hasNonUniqueDefinition() -> Bool { flag(.hasNonUniqueDefinition) }
  public func NominalType_getDeclaredInterfaceType() -> BridgedASTType { nominal.nsilDeclaredType }
  public func NominalType_getSelfInterfaceType() -> BridgedASTType {
    if decl is ProtocolDecl { return decl.nsilAST.genericParam(depth: 0, index: 0) }
    return nominal.nsilDeclaredType
  }
  public func NominalType_getAllProtocols(_ result: UnsafeMutableRawPointer,
                                          _ append: (UnsafeMutableRawPointer, BridgedDeclObj) -> ()) {
    for c in nominal.nsilConformances { append(result, c.node.proto.bridged) }
  }
  public func NominalType_getValueTypeDestructor() -> OptionalBridgedDeclObj {
    OptionalBridgedDeclObj(decl is ClassDecl ? nil : info.destructor)
  }
  public func NominalTypeDecl_addMember(_ m: BridgedDeclObj) {
    let d = m.decl, i = nominal.nsilNominal!
    d.nsilParent = obj
    i.members.append(d)
    if let e = d as? EnumElementDecl { i.cases.append(e); i.layoutKnown = true }
    decl.nsilAST.declarationsChanged()
  }

  public func Enum_getRawType() -> BridgedASTType { info.rawType }
  public func Enum_hasCasesUnavailableDuringLowering() -> Bool { flag(.hasUnavailableCases) }
  public func Struct_hasUnreferenceableStorage() -> Bool { info.traits.contains(.unreferenceableStorage) }
  public func Class_getSuperclass() -> BridgedASTType { nominal.nsilNominal!.superclass }
  public func Class_getSuperclassDecl() -> OptionalBridgedDeclObj {
    let s = nominal.nsilNominal!.superclass
    return s.type == nil ? OptionalBridgedDeclObj(nil) : s.getNominalDecl()
  }
  public func Class_getDestructor() -> BridgedDeclObj { BridgedDeclObj(info.destructor!) }
  public func Class_isForeign() -> Bool { flag(.isForeign) }

  public func ProtocolDecl_requiresClass() -> Bool { nominal.nsilNominal!.requiresClass }
  public func ProtocolDecl_isMarkerProtocol() -> Bool { nominal.nsilNominal!.isMarker }
  public func ProtocolDecl_isEligibleForFastCasting() -> Bool { false }
  public func ProtocolDecl_getSuperClassDecl() -> OptionalBridgedDeclObj { Class_getSuperclassDecl() }
  public func ProtocolDecl_getNumInheritedProtocols() -> Int { nominal.nsilInheritedProtocols.count }
  public func ProtocolDecl_getInheritedProtocols(_ i: Int) -> BridgedDeclObj { nominal.nsilInheritedProtocols[i].bridged }

  public func AbstractFunction_isOverridden() -> Bool { flag(.isOverridden) }
  public func AbstractFunction_isDistributedWitnessWithAdHocSerializationRequirement() -> Bool { flag(.isDistributedAdHocWitness) }
  public func AbstractFunction_getParameterList() -> BridgedParameterList { BridgedParameterList(owner: obj) }
  public func Constructor_isInheritable() -> Bool { flag(.isInheritable) }
  public func Constructor_isFailable() -> Bool { flag(.isFailable) }
  public func Destructor_isIsolated() -> Bool { flag(.isIsolated) }
  public func EnumElementDecl_hasAssociatedValues() -> Bool { decl.nsilInterfaceType.type != nil }
  public func EnumElementDecl_getParameterList() -> BridgedParameterList { BridgedParameterList(owner: obj) }
  public func EnumElementDecl_getNameStr() -> BridgedStringRef { decl.nsilName }
}

// MARK: - Diagnostics

public struct BridgedDiagnosticArgument {
  let text: String
  init(text: String) { self.text = text }
  public init(_ i: Int) { text = String(i) }
  public init(_ s: BridgedStringRef) { text = String(s) }
}
public struct BridgedDiagnosticFixIt {
  let start: swift.SourceLoc
  let length: UInt32
  let text: String
  public init(_ start: swift.SourceLoc, _ length: UInt32, _ text: BridgedStringRef) {
    self.start = start; self.length = length; self.text = String(text)
  }
}

/// An expression or statement, for diagnostics.
public struct NsilSourceNode {
  public enum Kind {
    case other, call, literal
    /// `as!`, `as?`
    case explicitCast
    /// What isn't an expression in the condition of `if`, `guard` or `while`: `#available`.
    case statementCondition
    case `switch`
    /// Where a function's body ends, with the type that it should have returned; `text` is what
    /// kind of declaration it is ("global function"), empty for a closure. The `unreachable`
    /// that SILGen puts there is an error if it can be reached.
    case functionEnd
  }
  public var kind: Kind
  /// Of an expression, as the user writes it; and those of a call's arguments.
  public var type = "", argumentTypes: [String] = []
  /// A literal's digits, with its sign.
  public var text = ""
  public var isImplicit = false
  /// The user hasn't asked for this conversion: a literal that isn't in `Float(0.1)`, or an
  /// implicit call of an initialiser of anything but Double (Float80 to Float goes through that).
  public var isImplicitConversion = false
  /// What a `switch` looks at.
  public var subject = swift.SourceLoc()
  public init(_ k: Kind, type: String = "") { kind = k; self.type = type }
}

/// A diagnostic as a pass gave it: upstream's identifier and the arguments as text.
public struct NsilDiagnostic {
  public let id: NsilDiagID
  public let arguments: [String]
  public let location: swift.SourceLoc
  public let fixIts: [(start: swift.SourceLoc, length: Int, text: String)]
  /// Where it is if the location is a file's name, as in modules from SIL text, and not one
  /// of the client's.
  public var filePosition: BridgedLocation.FilenameAndLocation? = nil

  /// The message, with the arguments in it.
  public var message: String {
    var out: [UInt8] = []
    let format = id.format.withUTF8Buffer { Array($0) }
    expand(format[...], &out)
    return String(decoding: out, as: UTF8.self)
  }
  /// `%0`, `%select{a|b}0` (the choices may have arguments themselves), `%s0` ("s" unless it
  /// is one) and `%%`. Other modifiers (`%kind0`) stand for the argument.
  private func expand(_ f: ArraySlice<UInt8>, _ out: inout [UInt8]) {
    var i = f.startIndex
    while i < f.endIndex {
      let c = f[i]
      i += 1
      if c != 0x25 || i == f.endIndex { out.append(c); continue }
      if f[i] == 0x25 { out.append(0x25); i += 1; continue }
      let word = f[i...].prefix { $0 >= 0x61 && $0 <= 0x7a || $0 >= 0x41 && $0 <= 0x5a }
      i = word.endIndex
      var choices: [ArraySlice<UInt8>] = []
      if i < f.endIndex, f[i] == 0x7b {
        var depth = 1, from = i + 1
        i += 1
        while i < f.endIndex, depth > 0 {
          if f[i] == 0x7b { depth += 1 } else if f[i] == 0x7d { depth -= 1 }
          if depth == 0 || depth == 1 && f[i] == 0x7c { choices.append(f[from..<i]); from = i + 1 }
          i += 1
        }
      }
      var n = 0
      while i < f.endIndex, f[i] >= 0x30, f[i] <= 0x39, n < 100 { n = n * 10 + Int(f[i] - 0x30); i += 1 }
      let argument = n < arguments.count ? arguments[n] : ""
      if word.elementsEqual("select".utf8) {
        let k = argument == "true" ? 1 : argument == "false" ? 0 : Int(argument) ?? 0
        if choices.indices.contains(k) { expand(choices[k], &out) }
      } else if word.elementsEqual("s".utf8) {
        if argument != "1" { out.append(0x73) }
      } else { out += argument.utf8 }
    }
  }
}

public struct BridgedDiagnosticEngine {
  let raw: UnsafeMutableRawPointer   // the AST context
  public init(raw: UnsafeMutableRawPointer) { self.raw = raw }
  public func diagnose(at loc: swift.SourceLoc, _ id: swift.DiagID, _ arguments: BridgedArrayRef,
                       highlightAt: swift.SourceLoc, highlightLength: UInt32, fixIts: BridgedArrayRef) {
    let d = NsilDiagnostic(
      id: id,
      arguments: arguments.withElements(ofType: BridgedDiagnosticArgument.self) { $0.map { $0.text } },
      location: loc,
      fixIts: fixIts.withElements(ofType: BridgedDiagnosticFixIt.self) { $0.map { ($0.start, Int($0.length), $0.text) } })
    BridgedASTContext(raw: raw).native.diagnose(d)
  }
  /// Files are the client's; there is nothing to look a line number up in.
  public func getLocationFromExternalSource(path: BridgedStringRef, line: Int, column: Int) -> swift.SourceLoc {
    swift.SourceLoc()
  }
}
public struct BridgedNullableDiagnosticEngine {
  public let raw: UnsafeMutableRawPointer?
}
