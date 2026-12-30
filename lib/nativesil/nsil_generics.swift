// Generic signatures, conformances and substitution maps: interned like types.
// The Swift side of BridgedGenericSignature, BridgedConformance and
// BridgedSubstitutionMap (include/swift/AST/ASTBridging.h).

// MARK: - Generic signatures

public enum NsilRequirement {
  case conformance(BridgedASTType, ProtocolDecl)
  case superclass(BridgedASTType, BridgedASTType)
  case sameType(BridgedASTType, BridgedASTType)
  /// AnyObject and other layout constraints. `name` is empty for AnyObject. Also
  /// `~Copyable` and `~Escapable`, under these names.
  case layout(BridgedASTType, name: swift.Identifier, isClass: Bool)

  func hash(into h: inout NsilHash) {
    switch self {
    case .conformance(let t, let p): h.add(1); h.add(t.type); h.add(Int(bitPattern: nsilHeader(p)))
    case .superclass(let t, let u): h.add(2); h.add(t.type); h.add(u.type)
    case .sameType(let t, let u): h.add(3); h.add(t.type); h.add(u.type)
    case .layout(let t, let n, let c): h.add(4); h.add(t.type); h.add(Int(bitPattern: n.raw)); h.add(c ? 1 : 0)
    }
  }
  /// Nil if it no longer says anything about a type parameter.
  func subst(_ subs: BridgedSubstitutionMap, _ context: NsilASTContext) -> NsilRequirement? {
    func own(_ t: BridgedASTType) -> BridgedASTType? {
      let u = t.subst(subs)
      return u.isKind(.genericParam) || u.isKind(.dependentMember) ? u : nil
    }
    switch self {
    case .conformance(let t, let p): return own(t).map { .conformance($0, p) }
    case .superclass(let t, let u): return own(t).map { .superclass($0, u.subst(subs)) }
    case .sameType(let t, let u):
      if let a = own(t) { return .sameType(a, u.subst(subs)) }
      return own(u).map { .sameType($0, t.subst(subs)) }
    case .layout(let t, let n, let c): return own(t).map { .layout($0, name: n, isClass: c) }
    }
  }
  func isSame(_ o: NsilRequirement) -> Bool {
    switch (self, o) {
    case (.conformance(let t, let p), .conformance(let u, let q)): return t.type == u.type && p === q
    case (.superclass(let t, let a), .superclass(let u, let b)): return t.type == u.type && a.type == b.type
    case (.sameType(let t, let a), .sameType(let u, let b)): return t.type == u.type && a.type == b.type
    case (.layout(let t, let a, let c), .layout(let u, let b, let d)): return t.type == u.type && a == b && c == d
    default: return false
    }
  }
}

@_semantics("arc.immortal")
public final class NsilSignatureNode: NsilObject {
  public let params: [BridgedASTType]
  public let requirements: [NsilRequirement]
  unowned(unsafe) let context: NsilASTContext
  init(_ p: [BridgedASTType], _ r: [NsilRequirement], _ c: NsilASTContext) {
    params = p; requirements = r; context = c
    super.init()
  }
}

extension NsilASTContext {
  /// Null if there are no parameters. `params` are generic parameter types.
  public func genericSignature(_ params: [BridgedASTType], _ requirements: [NsilRequirement] = []) -> BridgedGenericSignature {
    if params.isEmpty { return BridgedGenericSignature() }
    var h = NsilHash()
    for p in params { h.add(p.type) }
    for r in requirements { r.hash(into: &h) }
    let found = signatureTable.find(h.value) { q in
      let n = unsafeBitCast(q, to: NsilSignatureNode.self)
      if n.params.count != params.count || n.requirements.count != requirements.count { return false }
      for i in 0 ..< params.count where n.params[i].type != params[i].type { return false }
      for i in 0 ..< requirements.count where !n.requirements[i].isSame(requirements[i]) { return false }
      return true
    }
    if let found { return BridgedGenericSignature(impl: found) }
    let p = UnsafeMutableRawPointer(nsilHeader(NsilSignatureNode(params, requirements, self)))
    signatureTable.insert(h.value, p)
    return BridgedGenericSignature(impl: p)
  }
}

public struct BridgedGenericSignature {
  public let impl: UnsafeMutableRawPointer?
  public init() { impl = nil }
  init(impl: UnsafeMutableRawPointer?) { self.impl = impl }

  public var isNull: Bool { impl == nil }
  public var node: NsilSignatureNode { unsafeBitCast(impl!, to: NsilSignatureNode.self) }
  public var requirements: [NsilRequirement] { impl == nil ? [] : node.requirements }

  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(self)) }
  public func getGenericParams() -> BridgedASTTypeArray { BridgedASTTypeArray(impl == nil ? [] : node.params) }
  public func getCanonicalSignature() -> BridgedCanGenericSignature { BridgedCanGenericSignature(impl: impl) }

  public func mapTypeIntoEnvironment(_ type: BridgedASTType) -> BridgedASTType {
    impl == nil || !type.hasTypeParameter() ? type : node.context.mapIntoEnvironment(type, self)
  }

  /// The type a parameter is made equal to: concrete, or a parameter or member that comes
  /// before it.
  func reduce(_ type: BridgedASTType) -> BridgedASTType {
    if impl == nil || !type.hasTypeParameter() { return type }
    var t = type
    // Each step gives a smaller type; the bound is for bad input.
    for _ in 0 ..< 16 {
      let next = node.context.map(t) { x in
        let k = x.node.kind
        return k == .genericParam || k == .dependentMember ? smaller(x) : nil
      }
      if next.type == t.type { break }
      t = next
    }
    return t
  }

  /// What a requirement of the signature, or of a protocol that some base of `x` conforms
  /// to, makes equal to `x`, if that is smaller.
  /// `isBase`: only look at the rules themselves, not through the bases of what they say.
  private func smaller(_ x: BridgedASTType, isBase: Bool = false) -> BridgedASTType? {
    var best = x
    func consider(_ t: BridgedASTType) {
      if Self.precedes(t, best) { best = t; return }
      // Collection has `Index == Indices.Element`, and `Indices` may be concrete here.
      if isBase || t.node.kind != .dependentMember || !best.hasTypeParameter() { return }
      let base = t.node.children[0]
      if let c = smaller(base, isBase: true), !c.hasTypeParameter() {
        let m = node.context.memberType(c, t.node.name, t.node.decl.decl as? ProtocolDecl, BridgedSubstitutionMap())
        if !m.hasTypeParameter() { best = m }
      }
    }
    func same(_ a: BridgedASTType, _ b: BridgedASTType) {
      if a.type == x.type { consider(b) }
      if b.type == x.type { consider(a) }
    }
    for r in node.requirements { if case .sameType(let a, let b) = r { same(a, b) } }
    var base = x, length = 0
    while base.node.kind == .dependentMember && length < 8 {
      base = base.node.children[0]
      length += 1
      for p in allProtocols(of: base) {
        for r in p.nsilRequirements {
          guard case .sameType(let a, let b) = r else { continue }
          // Only rules about a member at this distance can be about `x`.
          if Self.length(a) == length || Self.length(b) == length { same(Self.replaceSelf(a, base), Self.replaceSelf(b, base)) }
        }
      }
    }
    return best.type == x.type ? nil : best
  }

  private static func length(_ t: BridgedASTType) -> Int {
    var n = 0, t = t
    while t.node.kind == .dependentMember { t = t.node.children[0]; n += 1 }
    return n
  }
  /// Concrete types, then shorter chains of members, then by parameter and name.
  private static func precedes(_ a: BridgedASTType, _ b: BridgedASTType) -> Bool {
    func rank(_ t: BridgedASTType) -> Int {
      let k = t.node.kind
      return k == .genericParam || k == .dependentMember ? length(t) : -1
    }
    let m = rank(a), n = rank(b)
    if m != n { return m < n }
    if m < 0 || a.type == b.type { return false }
    var x = a.node, y = b.node, result = false
    while x.kind == .dependentMember {      // the innermost difference decides
      if x.name != y.name { result = String(x.name.str()) < String(y.name.str()) }
      x = x.children[0].node
      y = y.children[0].node
    }
    return x === y ? result : (x.a, x.b) < (y.a, y.b)
  }
  /// `Self.A` -> `base.A`
  private static func replaceSelf(_ t: BridgedASTType, _ base: BridgedASTType) -> BridgedASTType {
    t.node.context.map(t) { $0.node.kind == .genericParam ? base : nil }
  }

  func concreteType(of param: BridgedASTType) -> BridgedASTType? {
    let r = reduce(param)
    return r.hasTypeParameter() ? nil : r
  }

  /// The requirements whose subject is this type: the signature's, and for `T.A` those that
  /// the protocols of T have for A.
  func forEachRequirement(of subject: BridgedASTType, _ body: (NsilRequirement) -> ()) {
    func subjectOf(_ r: NsilRequirement) -> BridgedASTType? {
      switch r {
      case .conformance(let t, _), .superclass(let t, _), .layout(let t, _, _): return t
      case .sameType: return nil
      }
    }
    for r in requirements where subjectOf(r)?.type == subject.type { body(r) }
    var base = subject, length = 0
    while base.node.kind == .dependentMember && length < 4 {
      base = base.node.children[0]
      length += 1
      for p in allProtocols(of: base) {
        for r in p.nsilRequirements {
          guard let s = subjectOf(r), Self.length(s) == length, Self.replaceSelf(s, base).type == subject.type else { continue }
          if case .superclass(let t, let c) = r { body(.superclass(t, Self.replaceSelf(c, base))) } else { body(r) }
        }
      }
    }
  }
  /// The protocols a parameter or member conforms to, with those they inherit from.
  func allProtocols(of subject: BridgedASTType) -> [ProtocolDecl] {
    var r: [ProtocolDecl] = []
    func add(_ p: ProtocolDecl) { if !r.contains(where: { $0 === p }) { r.append(p) } }
    for p in protocols(of: subject) {
      add(p)
      for q in p.nsilInheritedProtocols { add(q) }
    }
    return r
  }

  func protocols(of subject: BridgedASTType) -> [ProtocolDecl] {
    var r: [ProtocolDecl] = []
    if impl == nil { return r }
    forEachRequirement(of: subject) { q in
      if case .conformance(_, let p) = q { r.append(p) }
    }
    // `T.A == U.B`: what U says about B holds for T.A.
    for q in requirements {
      guard case .sameType(let a, let b) = q else { continue }
      let other = a.type == subject.type ? b : b.type == subject.type ? a : nil
      if let other, other.node.kind == .dependentMember, other.node.children[0].type != subject.type {
        forEachRequirement(of: other) { q in
          if case .conformance(_, let p) = q { r.append(p) }
        }
      }
    }
    return r
  }
  func superclass(of subject: BridgedASTType) -> BridgedASTType {
    var found = BridgedASTType(type: nil)
    if impl == nil { return found }
    forEachRequirement(of: subject) { q in
      if found.type != nil { return }
      switch q {
      case .superclass(_, let s): found = s
      case .conformance(_, let p): if let s = p.nsilSuperclass { found = s }
      default: break
      }
    }
    return found
  }
  func requiresClass(_ subject: BridgedASTType) -> Bool {
    var result = false
    if impl == nil { return false }
    forEachRequirement(of: subject) { q in
      switch q {
      case .layout(_, _, let isClass): if isClass { result = true }
      case .superclass: result = true
      case .conformance(_, let p): if p.requiresClass { result = true }
      case .sameType: break
      }
    }
    return result
  }
  /// Whether its layout is `_NativeClass`: it has a superclass, and nothing says `AnyObject`.
  func requiresNativeClass(_ subject: BridgedASTType) -> Bool {
    var result = false, isAnyObject = false
    if impl == nil { return false }
    forEachRequirement(of: subject) { q in
      switch q {
      case .layout(_, let name, let isClass): if isClass { if name.isEmpty { isAnyObject = true } else { result = true } }
      case .superclass: result = true
      case .conformance(_, let p): if p.nsilSuperclass != nil { result = true } else if p.requiresClass { isAnyObject = true }
      case .sameType: break
      }
    }
    return result && !isAnyObject
  }
  func conforms(_ subject: BridgedASTType, to proto: ProtocolDecl) -> Bool {
    for p in protocols(of: subject) {
      if p === proto { return true }
      for q in p.nsilInheritedProtocols where q === proto { return true }
    }
    return false
  }

  public func areAllParamsConcrete() -> Bool {
    if impl == nil { return true }
    for p in node.params where concreteType(of: p) == nil { return false }
    return true
  }
  /// Every parameter is concrete or bound to a class (or a value, or a tuple pack).
  public func canBeEmittedInEmbeddedSwift() -> Bool {
    if impl == nil { return true }
    for p in node.params where concreteType(of: p) == nil && !requiresClass(p) { return false }
    return true
  }
}

public struct BridgedCanGenericSignature {
  public let impl: UnsafeMutableRawPointer?
  init(impl: UnsafeMutableRawPointer?) { self.impl = impl }
  public func getGenericSignature() -> BridgedGenericSignature { BridgedGenericSignature(impl: impl) }
  public func mapTypeIntoEnvironment(_ type: BridgedASTType) -> BridgedASTType {
    getGenericSignature().mapTypeIntoEnvironment(type)
  }
}

/// The environment of opened archetypes: their signature and the number that tells
/// this opening from others.
public struct BridgedGenericEnvironment {
  let signature: BridgedGenericSignature
  let id: Int
  public init(signature: BridgedGenericSignature, id: Int) { self.signature = signature; self.id = id }
  public func getGenericSignature() -> BridgedGenericSignature { signature }
}

// MARK: - Walking and mapping types

extension NsilASTContext {
  /// Replaces every subtype for which `f` has an answer, outermost first.
  func map(_ t: BridgedASTType, _ f: (BridgedASTType) -> BridgedASTType?) -> BridgedASTType {
    if let r = f(t) { return r }
    // An archetype's interface type is not a part of it.
    if t.node.kind == .archetype { return t }
    return rebuild(t) { map($0, f) }
  }

  func forEachLeaf(_ t: BridgedASTType, _ f: (BridgedASTType) -> ()) {
    let n = t.node
    if n.kind == .archetype || (n.children.isEmpty && n.function == nil) { f(t); return }
    for c in n.children { forEachLeaf(c, f) }
    if let info = n.function {
      if info.invocationSignature.isNull && info.patternSignature.isNull {
        info.forEachType { forEachLeaf($0.getRawType(), f) }
      }
      for r in info.patternSubstitutions.replacements { forEachLeaf(r, f) }
      for r in info.invocationSubstitutions.replacements { forEachLeaf(r, f) }
    }
  }

  /// `kind` and `id`: the archetypes of another environment than a function's, that of an opened type.
  func mapIntoEnvironment(_ t: BridgedASTType, _ sig: BridgedGenericSignature,
                          _ kind: NsilArchetypeKind = .primary, id: Int = 0) -> BridgedASTType {
    map(t) { x in
      let n = x.node
      guard n.kind == .genericParam || n.kind == .dependentMember else { return nil }
      let r = sig.reduce(x)
      if !r.hasTypeParameter() { return r }
      // `S.Element == (Key, Value)`
      if r.node.kind != .genericParam && r.node.kind != .dependentMember { return mapIntoEnvironment(r, sig, kind, id: id) }
      if kind != .primary { return archetype(kind, r, sig, id: id) }
      let isPack = r.node.kind == .genericParam && r.node.c == Int(swift.GenericTypeParamKind.pack.rawValue)
      return archetype(isPack ? .pack : .primary, r, sig, name: r.node.name)
    }
  }

  func mapOutOfEnvironment(_ t: BridgedASTType) -> BridgedASTType {
    map(t) { x in
      let n = x.node
      guard n.kind == .archetype,
            n.a == NsilArchetypeKind.primary.rawValue || n.a == NsilArchetypeKind.pack.rawValue else { return nil }
      return n.children[0]
    }
  }

  /// Archetypes are first mapped out of their environment, as SubstitutionMap::subst does.
  func substitute(_ t: BridgedASTType, _ subs: BridgedSubstitutionMap) -> BridgedASTType {
    map(t) { x in
      let n = x.node
      switch n.kind {
      case .genericParam: return subs.lookUp(x)
      case .archetype:
        if n.a == NsilArchetypeKind.primary.rawValue || n.a == NsilArchetypeKind.pack.rawValue {
          let r = substitute(n.children[0], subs)
          return r.hasTypeParameter() ? x : r
        }
        return nil
      case .dependentMember:
        let base = substitute(n.children[0], subs)
        if base.type == n.children[0].type { return x }
        return memberType(base, n.name, n.decl.decl as? ProtocolDecl, subs)
      case .tuple, .pack, .silPack:
        return n.children.contains { $0.node.kind == .packExpansion } ? expanded(n, subs) : nil
      default: return nil
      }
    }
  }

  /// `(Int, repeat each T)` for a pack `T`: with an element for each of the pack's.
  private func expanded(_ n: NsilTypeNode, _ subs: BridgedSubstitutionMap) -> BridgedASTType {
    var k = NsilTypeKey(n.kind)
    k.a = n.a
    func add(_ t: BridgedASTType, _ label: swift.Identifier) {
      k.children.append(t)
      k.labels.append(label)
    }
    for (i, c) in n.children.enumerated() {
      let label = i < n.labels.count ? n.labels[i] : swift.Identifier()
      guard c.node.kind == .packExpansion, case let count = substitute(c.node.children[1], subs), count.node.kind == .pack || count.node.kind == .silPack else {
        add(substitute(c, subs), label)
        continue
      }
      for j in 0 ..< count.node.children.count {
        // The pattern with the packs' elements at this place.
        let replacements = subs.replacements.map { r -> BridgedASTType in
          guard r.type != nil, r.node.kind == .pack || r.node.kind == .silPack, j < r.node.children.count else { return r }
          let e = r.node.children[j]
          return e.node.kind == .packExpansion ? e.node.children[0] : e
        }
        let p = substitute(c.node.children[0], substitutionMap(subs.signature, replacements)), e = count.node.children[j]
        add(e.node.kind == .packExpansion ? packExpansion(pattern: p, count: e.node.children[1]) : p, j == 0 ? label : swift.Identifier())
      }
    }
    if !k.labels.contains(where: { !$0.isEmpty }) { k.labels = [] }
    if n.kind == .tuple && k.children.count == 1 && k.labels.isEmpty && k.children[0].node.kind != .packExpansion { return k.children[0] }
    return type(k)
  }

  /// The associated type `name` of `base`. If its witness is not known, a dependent
  /// member of the concrete type is returned; it compares equal to itself and has no
  /// known layout.
  func memberType(_ base: BridgedASTType, _ name: swift.Identifier, _ proto: ProtocolDecl?,
                  _ subs: BridgedSubstitutionMap) -> BridgedASTType {
    if base.node.kind == .archetype {
      let n = base.node
      let member = dependentMember(n.children[0], name, in: proto)
      // Opened, `any P<Int>` has `Self.Item == Int`.
      return n.a == NsilArchetypeKind.primary.rawValue
        ? n.signature.mapTypeIntoEnvironment(member)
        : mapIntoEnvironment(member, n.signature, NsilArchetypeKind(rawValue: n.a)!, id: n.b)
    }
    if let proto {
      for c in subs.conformances where c.isValid() && c.getType().type == base.type && c.isConcrete()
        && c.getRequirement().getAs(ProtocolDecl.self) === proto {
        if let w = c.typeWitness(name) { return w }
      }
      if let w = lookupConformance(base, proto).typeWitness(name) { return w }
    }
    return dependentMember(base, name, in: proto)
  }
}

// MARK: - Conformances

public enum NsilConformanceKind: UInt8 { case abstract, normal, specialized, inherited, builtin, pack }

@_semantics("arc.immortal")
public final class NsilConformanceNode: NsilObject {
  public let kind: NsilConformanceKind
  public let type: BridgedASTType
  public let proto: ProtocolDecl
  /// The generic conformance of a specialized one, or the inherited conformance.
  public let base: BridgedConformance
  public let substitutions: BridgedSubstitutionMap
  let packElements: [BridgedConformance]
  /// Of normal conformances, given by the client: `T.Element == X` and so on, in
  /// terms of the conforming type's generic parameters.
  public var typeWitnesses: [(name: swift.Identifier, type: BridgedASTType)] = []
  public var associatedConformances: [(type: BridgedASTType, proto: ProtocolDecl, conformance: BridgedConformance)] = []
  /// Conformance requirements of a conditional conformance, about the generic parameters.
  public var conditionalRequirements: [NsilRequirement] = []
  /// Only for printing: the signature of the extension that declares the conformance, if it
  /// is not the type's own, and the module that this is in.
  public var signature = BridgedGenericSignature()
  public var moduleName = swift.Identifier()
  unowned(unsafe) let context: NsilASTContext

  init(_ k: NsilConformanceKind, _ t: BridgedASTType, _ p: ProtocolDecl, _ b: BridgedConformance,
       _ s: BridgedSubstitutionMap, _ e: [BridgedConformance], _ c: NsilASTContext) {
    kind = k; type = t; proto = p; base = b; substitutions = s; packElements = e; context = c
    super.init()
  }
}

extension NsilASTContext {
  func conformance(_ kind: NsilConformanceKind, _ type: BridgedASTType, _ proto: ProtocolDecl,
                   base: BridgedConformance = BridgedConformance(),
                   substitutions: BridgedSubstitutionMap = BridgedSubstitutionMap(),
                   packElements: [BridgedConformance] = []) -> BridgedConformance {
    var h = NsilHash()
    h.add(Int(kind.rawValue)); h.add(type.type); h.add(Int(bitPattern: nsilHeader(proto)))
    h.add(base.opaqueValue); h.add(substitutions.map)
    for e in packElements { h.add(e.opaqueValue) }
    let found = conformanceTable.find(h.value) { q in
      let n = unsafeBitCast(q, to: NsilConformanceNode.self)
      if n.kind != kind || n.type.type != type.type || n.proto !== proto || n.base.opaqueValue != base.opaqueValue
        || n.substitutions.map != substitutions.map || n.packElements.count != packElements.count { return false }
      for i in 0 ..< packElements.count where n.packElements[i].opaqueValue != packElements[i].opaqueValue { return false }
      return true
    }
    if let found { return BridgedConformance(opaqueValue: found) }
    let p = UnsafeMutableRawPointer(nsilHeader(
      NsilConformanceNode(kind, type, proto, base, substitutions, packElements, self)))
    conformanceTable.insert(h.value, p)
    return BridgedConformance(opaqueValue: p)
  }

  /// The conformance of a type parameter or archetype, known only by its requirement.
  public func abstractConformance(_ type: BridgedASTType, _ proto: ProtocolDecl) -> BridgedConformance {
    conformance(.abstract, type, proto)
  }
  /// Declares that a nominal type conforms to `proto`. `lookupConformance` finds it from then on.
  @discardableResult
  public func declareConformance(_ decl: NominalTypeDecl, _ proto: ProtocolDecl) -> BridgedConformance {
    let c = conformance(.normal, decl.nsilDeclaredType, proto)
    if !decl.nsilConformances.contains(where: { $0.opaqueValue == c.opaqueValue }) { decl.nsilConformances.append(c) }
    return c
  }
  /// A generic conformance with substitutions applied.
  public func specializedConformance(_ generic: BridgedConformance, _ subs: BridgedSubstitutionMap) -> BridgedConformance {
    if subs.map == nil { return generic }
    return conformance(.specialized, generic.getType().subst(subs), generic.node.proto, base: generic, substitutions: subs)
  }
  public func inheritedConformance(_ type: BridgedASTType, _ base: BridgedConformance) -> BridgedConformance {
    conformance(.inherited, type, base.node.proto, base: base)
  }
  public func packConformance(_ type: BridgedASTType, _ proto: ProtocolDecl, _ e: [BridgedConformance]) -> BridgedConformance {
    conformance(.pack, type, proto, packElements: e)
  }

  /// Null (invalid) if no conformance has been declared.
  func lookupConformance(_ type: BridgedASTType, _ proto: ProtocolDecl) -> BridgedConformance {
    let n = type.node
    switch n.kind {
    case .archetype:
      let interface = n.children[0]
      if n.signature.conforms(interface, to: proto) { return abstractConformance(type, proto) }
      let s = n.signature.superclass(of: interface)
      if s.type != nil { return lookupConformance(s, proto) }
      if n.kind == .archetype, isInvertible(proto) { return abstractConformance(type, proto) }
    case .genericParam, .dependentMember:
      return abstractConformance(type, proto)
    case .dynamicSelf:
      return lookupConformance(n.children[0], proto)
    case .nominal:
      guard var decl = n.decl.decl as? NominalTypeDecl else { break }
      if let p = decl as? ProtocolDecl {
        // `any P` conforms to its marker protocols, and to itself for Error and @objc.
        if p === proto || p.nsilInheritedProtocols.contains(where: { $0 === proto }) {
          return abstractConformance(type, proto)
        }
        break
      }
      var t = type
      // The bound is for superclass cycles in bad input.
      for _ in 0 ..< 1000 {
        for c in decl.nsilConformances where c.node.proto === proto {
          let subs = t.getContextSubstitutionMap()
          for r in c.node.conditionalRequirements {
            if case .conformance(let subject, let q) = r,
               !lookupConformance(subject.subst(subs), q).isValid() { return BridgedConformance() }
          }
          let own = specializedConformance(c, subs)
          return t.type == type.type ? own : inheritedConformance(type, own)
        }
        guard decl is ClassDecl else { break }
        let s = t.getSuperClassType()
        guard s.type != nil, let sd = s.node.decl.decl as? NominalTypeDecl else { break }
        t = s; decl = sd
      }
      if isInvertible(proto) && conformsToInvertible(type, proto) { return conformance(.builtin, type, proto) }
    case .existential where isStdlibDecl(proto, "Error") && n.protocols.contains(where: { $0 === proto }) && n.children.count == 1:
      return selfConformance(proto)
    default:
      if isInvertible(proto) && conformsToInvertible(type, proto) { return conformance(.builtin, type, proto) }
    }
    return BridgedConformance()
  }
  /// `any Error` conforms to Error.
  public func selfConformance(_ proto: ProtocolDecl) -> BridgedConformance {
    conformance(.normal, existentialType([nominalType(proto)]), proto)
  }

  private func isInvertible(_ p: ProtocolDecl) -> Bool {
    isStdlibDecl(p, "Copyable") || isStdlibDecl(p, "Escapable") || isStdlibDecl(p, "BitwiseCopyable")
  }
  private func conformsToInvertible(_ t: BridgedASTType, _ p: ProtocolDecl) -> Bool {
    let q = properties(of: t)
    if isStdlibDecl(p, "Copyable") { return !q.contains(.moveOnly) }
    if isStdlibDecl(p, "Escapable") { return !q.contains(.nonEscapable) }
    return q.contains(.trivial)
  }
}

public struct BridgedConformance {
  public let opaqueValue: UnsafeMutableRawPointer?
  public init() { opaqueValue = nil }
  init(opaqueValue: UnsafeMutableRawPointer?) { self.opaqueValue = opaqueValue }
  public var node: NsilConformanceNode { unsafeBitCast(opaqueValue!, to: NsilConformanceNode.self) }

  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(self)) }
  public func isValid() -> Bool { opaqueValue != nil }
  public func isConcrete() -> Bool {
    guard opaqueValue != nil else { return false }
    return node.kind != .abstract && node.kind != .pack
  }
  public func isSpecializedConformance() -> Bool { isValid() && node.kind == .specialized }
  public func isInheritedConformance() -> Bool { isValid() && node.kind == .inherited }
  public func getType() -> BridgedASTType { node.type }
  public func getRequirement() -> BridgedDeclObj { node.proto.bridged }
  public func getGenericConformance() -> BridgedConformance { node.base }
  public func getInheritedConformance() -> BridgedConformance { node.base }
  public func getCanonicalConformance() -> BridgedConformance { self }  // all types are canonical
  public func getSpecializedSubstitutions() -> BridgedSubstitutionMap { node.substitutions }

  public func getAssociatedConformance(_ assocType: BridgedASTType, _ proto: BridgedDeclObj) -> BridgedConformance {
    let p = proto.getAs(ProtocolDecl.self), n = node
    switch n.kind {
    case .inherited: return n.base.getAssociatedConformance(assocType, proto)
    case .specialized:
      let g = n.base.getAssociatedConformance(assocType, proto)
      return g.isValid() ? g.subst(n.substitutions) : g
    default:
      for a in n.associatedConformances where a.type.type == assocType.type && a.proto === p { return a.conformance }
      if assocType.node.kind == .dependentMember, let w = typeWitness(assocType.node.name) {
        return n.context.lookupConformance(w, p)
      }
      return BridgedConformance()
    }
  }

  func typeWitness(_ name: swift.Identifier) -> BridgedASTType? {
    guard opaqueValue != nil else { return nil }
    let n = node
    switch n.kind {
    case .inherited: return n.base.typeWitness(name)
    case .specialized: return n.base.typeWitness(name)?.subst(n.substitutions)
    default:
      for w in n.typeWitnesses where w.name == name { return w.type }
      guard n.kind == .normal, let t = n.context.typeWitnessProvider?(self, name) else { return nil }
      n.typeWitnesses.append((name, t))
      return t
    }
  }

  func subst(_ subs: BridgedSubstitutionMap) -> BridgedConformance {
    guard opaqueValue != nil, subs.map != nil else { return self }
    let n = node, ast = n.context
    switch n.kind {
    case .abstract:
      let t = n.type.subst(subs)
      if t.type == n.type.type { return self }
      for c in subs.conformances where c.isValid() && c.getType().type == t.type && c.node.proto === n.proto { return c }
      return ast.lookupConformance(t, n.proto)
    case .specialized: return ast.specializedConformance(n.base, n.substitutions.subst(subs))
    case .inherited: return ast.inheritedConformance(n.type.subst(subs), n.base.subst(subs))
    case .normal, .builtin: return self
    case .pack: return ast.packConformance(n.type.subst(subs), n.proto, n.packElements.map { $0.subst(subs) })
    }
  }
}

public struct BridgedConformanceArray {
  let conformances: [BridgedConformance]
  public init(_ c: [BridgedConformance]) { conformances = c }
  public func getCount() -> Int { conformances.count }
  public func getAt(_ i: Int) -> BridgedConformance { conformances[i] }
}

// MARK: - Substitution maps

@_semantics("arc.immortal")
final class NsilSubstitutionNode: NsilObject {
  let signature: BridgedGenericSignature
  let replacements: [BridgedASTType]
  let conformances: [BridgedConformance]
  unowned(unsafe) let context: NsilASTContext
  init(_ s: BridgedGenericSignature, _ r: [BridgedASTType], _ c: [BridgedConformance], _ ctx: NsilASTContext) {
    signature = s; replacements = r; conformances = c; context = ctx
    super.init()
  }
}

extension NsilASTContext {
  /// One replacement type per generic parameter, one conformance per conformance
  /// requirement in order; missing ones are looked up.
  public func substitutionMap(_ sig: BridgedGenericSignature, _ replacements: [BridgedASTType],
                              _ conformances: [BridgedConformance] = []) -> BridgedSubstitutionMap {
    if sig.isNull || replacements.count != sig.node.params.count { return BridgedSubstitutionMap() }
    var all = conformances
    var needed: [(BridgedASTType, ProtocolDecl)] = []
    for r in sig.node.requirements { if case .conformance(let t, let p) = r { needed.append((t, p)) } }
    if all.count < needed.count {
      let bare = makeSubstitutionMap(sig, replacements, [])
      for i in all.count ..< needed.count { all.append(lookupConformance(needed[i].0.subst(bare), needed[i].1)) }
    }
    return makeSubstitutionMap(sig, replacements, all)
  }

  private func makeSubstitutionMap(_ sig: BridgedGenericSignature, _ replacements: [BridgedASTType],
                                   _ conformances: [BridgedConformance]) -> BridgedSubstitutionMap {
    var h = NsilHash()
    h.add(sig.impl)
    for r in replacements { h.add(r.type) }
    for c in conformances { h.add(c.opaqueValue) }
    let found = substitutionTable.find(h.value) { q in
      let n = unsafeBitCast(q, to: NsilSubstitutionNode.self)
      if n.signature.impl != sig.impl || n.conformances.count != conformances.count { return false }
      for i in 0 ..< replacements.count where n.replacements[i].type != replacements[i].type { return false }
      for i in 0 ..< conformances.count where n.conformances[i].opaqueValue != conformances[i].opaqueValue { return false }
      return true
    }
    if let found { return BridgedSubstitutionMap(map: found) }
    let p = UnsafeMutableRawPointer(nsilHeader(NsilSubstitutionNode(sig, replacements, conformances, self)))
    substitutionTable.insert(h.value, p)
    return BridgedSubstitutionMap(map: p)
  }
}

public struct BridgedSubstitutionMap {
  let map: UnsafeMutableRawPointer?
  public init() { map = nil }
  init(map: UnsafeMutableRawPointer?) { self.map = map }
  private var node: NsilSubstitutionNode { unsafeBitCast(map!, to: NsilSubstitutionNode.self) }

  public static func get(_ sig: BridgedGenericSignature, _ replacementTypes: BridgedArrayRef) -> BridgedSubstitutionMap {
    if sig.isNull { return BridgedSubstitutionMap() }
    return replacementTypes.withElements(ofType: BridgedASTType.self) {
      sig.node.context.substitutionMap(sig, Array($0))
    }
  }

  var replacements: [BridgedASTType] { map == nil ? [] : node.replacements }
  var conformances: [BridgedConformance] { map == nil ? [] : node.conformances }
  public var signature: BridgedGenericSignature { map == nil ? BridgedGenericSignature() : node.signature }

  public func getDebugDescription() -> BridgedOwnedString { BridgedOwnedString(nsilDescribe(self)) }
  public func isEmpty() -> Bool { map == nil }
  public func isEqualTo(_ rhs: BridgedSubstitutionMap) -> Bool { map == rhs.map }
  /// Some parameter is not fixed to a concrete type by the signature itself.
  public func hasAnySubstitutableParams() -> Bool { map != nil && !node.signature.areAllParamsConcrete() }
  public func getNumConformances() -> Int { conformances.count }
  public func getConformance(_ i: Int) -> BridgedConformance { conformances[i] }
  public func getReplacementTypes() -> BridgedASTTypeArray { BridgedASTTypeArray(replacements) }

  func lookUp(_ param: BridgedASTType) -> BridgedASTType? {
    if map == nil { return nil }
    let n = node, ps = n.signature.node.params
    for i in 0 ..< ps.count {
      if ps[i].type == param.type { return n.replacements[i] }
    }
    // The same parameter under another name (`T` and `τ_0_0`).
    let p = param.node
    for i in 0 ..< ps.count where ps[i].node.a == p.a && ps[i].node.b == p.b { return n.replacements[i] }
    return nil
  }

  func mapReplacements(_ f: (BridgedASTType) -> BridgedASTType) -> BridgedSubstitutionMap {
    if map == nil { return self }
    let n = node
    let new = n.replacements.map(f)
    var same = true
    for i in 0 ..< new.count where new[i].type != n.replacements[i].type { same = false }
    return same ? self : n.context.substitutionMap(n.signature, new)
  }

  public func subst(_ subs: BridgedSubstitutionMap) -> BridgedSubstitutionMap {
    if map == nil || subs.map == nil { return self }
    let n = node
    return n.context.substitutionMap(n.signature, n.replacements.map { $0.subst(subs) }, n.conformances.map { $0.subst(subs) })
  }
}
