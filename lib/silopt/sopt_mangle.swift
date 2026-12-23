// Names and declarations of specialised functions (SpecializationMangler.cpp and
// OptimizerBridging.cpp). The form is upstream's: the original's name, the operands, then
// `Tf`, the pass and a letter for each argument. Two parts differ: identifiers are always
// spelled out (no word substitutions), and a type is its printed form as an identifier,
// because there is no type mangler here. Names stay unique and stable.

private enum SoptSpecializer: Int {
  case allocBoxToStack = 0, closure = 1, capturePromotion = 2, capturePropagation = 3, functionSignature = 4, asyncDemotion = 7
  case pack = 8, embeddedWitness = 9
}

/// A type as an identifier, made of its printed form.
func soptMangled(_ t: BridgedASTType) -> String {
  var s = "T"
  for c in nsilDescribe(t).utf8 {
    let isPlain = c >= 48 && c <= 57 || c >= 65 && c <= 90 || c >= 97 && c <= 122
    if isPlain { s.append(Character(UnicodeScalar(c))) } else { s += "_" + String(c, radix: 16) }
  }
  return String(s.utf8.count) + s
}

private struct SoptMangler {
  let function: Function
  let pass: SoptSpecializer
  var arguments: [String]
  var operands = ""
  var removesAsync = false
  var isSerialized: Bool

  init(_ f: Function, _ p: SoptSpecializer) {
    function = f
    pass = p
    isSerialized = f.isAnySerialized
    arguments = [String](repeating: "n", count: f.numArguments)
  }

  mutating func add(identifier s: String) {
    let starts = s.utf8.first.map { $0 >= 48 && $0 <= 57 || $0 == 95 } ?? false
    let t = starts ? "_" + s : s
    operands += String(t.utf8.count) + t
  }
  mutating func add(type: Type) { operands += soptMangled(type.bridged.ast) }
  /// The letters for a constant, whose names and types go to the operands.
  mutating func constant(_ first: Value) -> String {
    var r = "p", work = [first]
    while let v = work.popLast() {
      switch v {
      case let s as StructInst:
        r += "S"
        add(type: s.type)
        for o in s.operands.reversed() { work.append(o.value) }
      case let f as FunctionRefBaseInst: r += "f"; add(identifier: f.referencedFunction.name.string)
      case let g as GlobalAddrInst: r += "g"; add(identifier: g.global.name.string)
      case let i as IntegerLiteralInst:
        let text = nsilDescribe(i.bridged)
        if let x = i.value { r += "i" + String(UInt64(bitPattern: Int64(x))) } else { r += "i"; add(identifier: text) }
      case let f as FloatLiteralInst: r += "d" + String(UInt64(bitPattern: Int64(f.bits ?? 0)))
      case let s as StringLiteralInst:
        let t = s.value.string
        add(identifier: t.utf8.count > 32 ? soptHash(t) : t)
        switch s.encoding {
        case .Bytes: r += "sB"
        case .UTF8: r += "sb"
        case .UTF8_OSLOG: r += "so"
        case .ObjCSelector: r += "sc"
        }
      case let k as KeyPathInst: add(identifier: soptHash(nsilDescribe(k.bridged))); r += "k"
      case let i as SingleValueInstruction where !i.operands.isEmpty: work.append(i.operands[0].value)
      default: r += "u"
      }
    }
    return r
  }

  func mangled(_ ending: String? = nil) -> BridgedOwnedString {
    let name = function.name.string
    let isMangled = name.utf8.starts(with: "$s".utf8) || name.utf8.starts(with: "$e".utf8)
    var r = isMangled ? name : (function.bridged.node.module.ast.features.contains(.Embedded) ? "$e" : "$s") + String(name.utf8.count) + name
    r += operands + "Tf" + (ending ?? "")
    if isSerialized && pass != .embeddedWitness { r += "q" }
    if removesAsync { r += "a" }
    r += String(pass.rawValue)
    if ending == nil { for a in arguments { r += a }; r += "_n" }
    return BridgedOwnedString(r)
  }
}

/// `$s4test1XCfD`, the symbol of a class's deallocating deinit; Embedded Swift's start with `$e`. Repeated words, which the
/// mangling abbreviates, are not: such a name finds no function.
func soptDeallocatorSymbol(_ c: ClassDecl, prefix: String) -> String? {
  var r = "", d: Decl = c, steps = 0
  while let n = d as? NominalTypeDecl, let parent = n.nsilParent, steps < 100 {
    let name = String(n.nsilName)
    r = String(name.utf8.count) + name + (n is ClassDecl ? "C" : n is StructDecl ? "V" : "O") + r
    d = parent.getAs(Decl.self)
    steps += 1
  }
  guard d is ModuleDecl else { return nil }
  let module = String(d.nsilName)
  return prefix + (module == "Swift" ? "s" : String(module.utf8.count) + module) + r + "fD"
}

/// 128 bits of FNV-1a as hexadecimal digits.
private func soptHash(_ s: String) -> String {
  var a: UInt64 = 0xcbf29ce484222325, b: UInt64 = 0x84222325cbf29ce4
  for c in s.utf8 { a = (a ^ UInt64(c)) &* 0x100000001b3; b = (b ^ UInt64(c ^ 0x5a)) &* 0x100000001b3 }
  return "h" + String(a, radix: 16) + String(b, radix: 16)
}

extension BridgedPassContext {
  public func mangleOutlinedVariable(_ f: BridgedFunction) -> BridgedOwnedString {
    var i = 0
    while true {
      let name = f.function.name.string + "Tv" + (i == 0 ? "_" : String(i - 1) + "_")
      if module.global(named: name) == nil { return BridgedOwnedString(name) }
      i += 1
    }
  }
  public func mangleAsyncRemoved(_ f: BridgedFunction) -> BridgedOwnedString {
    var m = SoptMangler(f.function, .asyncDemotion)
    m.removesAsync = true
    return m.mangled()
  }
  private func mangle(_ indices: BridgedArrayRef, _ f: BridgedFunction, _ p: SoptSpecializer, _ letter: String) -> BridgedOwnedString {
    var m = SoptMangler(f.function, p)
    for i in indices.withElements(ofType: Int.self, { Array($0) }) { m.arguments[i] = letter }
    return m.mangled()
  }
  public func mangleWithDeadArgs(_ deadArgIndices: BridgedArrayRef, _ f: BridgedFunction) -> BridgedOwnedString {
    mangle(deadArgIndices, f, .functionSignature, "d")
  }
  public func mangleWithBoxToStackPromotedArgs(_ indices: BridgedArrayRef, _ original: BridgedFunction) -> BridgedOwnedString {
    mangle(indices, original, .allocBoxToStack, "s")
  }
  /// `user`: the function that the closure is made in, whose serialisation the new one gets.
  public func mangleWithBoxToValuePromotedArgs(_ indices: BridgedArrayRef, _ original: BridgedFunction, _ user: BridgedFunction) -> BridgedOwnedString {
    var m = SoptMangler(original.function, .capturePromotion)
    m.isSerialized = user.function.isAnySerialized
    for i in indices.withElements(ofType: Int.self, { Array($0) }) { m.arguments[i] = "i" }
    return m.mangled()
  }
  public func mangleWithExplodedPackArgs(_ packArgs: BridgedArrayRef, _ callee: BridgedFunction) -> BridgedOwnedString {
    mangle(packArgs, callee, .pack, "x")
  }
  public func mangleWithChangedRepresentation(_ callee: BridgedFunction) -> BridgedOwnedString {
    SoptMangler(callee.function, .embeddedWitness).mangled("r")
  }
  public func mangleWithClosureArgs(_ closureArgManglings: BridgedArrayRef, _ callee: BridgedFunction) -> BridgedOwnedString {
    var m = SoptMangler(callee.function, .closure)
    for a in closureArgManglings.withElements(ofType: ClosureArgMangling.self, { Array($0) }) {
      guard let i = a.inst.instruction else { m.arguments[a.argIdx] = "C" + String(a.otherArgIdx); continue }
      let closure = i.operands[0].value as! FunctionRefBaseInst
      m.add(identifier: closure.referencedFunction.name.string)
      m.arguments[a.argIdx] = "c"
      if let p = i as? PartialApplyInst {
        if !p.isOnStack { m.arguments[a.argIdx] = "E" }
        for v in p.arguments { m.add(type: v.type) }
      }
    }
    return m.mangled()
  }
  public func mangleWithConstCaptureArgs(_ constArgs: BridgedArrayRef, _ callee: BridgedFunction) -> BridgedOwnedString {
    var m = SoptMangler(callee.function, .capturePropagation)
    for (i, v) in constArgs.withElements(ofType: (Int, BridgedValue).self, { Array($0) }) { m.arguments[i] = m.constant(v.value) }
    return m.mangled()
  }

  public func createSpecializedFunctionDeclaration(
    _ specializedName: BridgedStringRef, _ parameters: UnsafePointer<BridgedParameterInfo>?, _ parameterCount: Int,
    _ results: UnsafePointer<BridgedResultInfo>?, _ resultCount: Int, _ original: BridgedFunction,
    _ representation: BridgedASTType.FunctionTypeRepresentation, _ makeBare: Bool,
    _ preserveGenericSignature: Bool) -> BridgedFunction {
    let from = original.function, old = original.node.nsilType.node.function!, t = old.copy()
    t.parameters = (0 ..< parameterCount).map { parameters![$0] }
    if results != nil { t.results = (0 ..< resultCount).map { results![$0] } }
    t.representation = representation
    if representation != old.representation || parameterCount != old.parameters.count { t.hasSelf = false }
    t.witnessConformance = BridgedConformance()
    t.lifetimes = parameterCount == old.parameters.count ? old.lifetimes : []
    if !preserveGenericSignature {
      t.invocationSignature = BridgedGenericSignature()
      t.patternSignature = BridgedGenericSignature()
      t.patternSubstitutions = BridgedSubstitutionMap()
      t.invocationSubstitutions = BridgedSubstitutionMap()
    }
    let isPrivate = from.linkage == .private && !from.isAnySerialized
    guard let f = module.makeFunction(String(specializedName), module.ast.silFunctionType(t), linkage: isPrivate ? .Private : .Shared,
                                      signature: preserveGenericSignature ? original.node.signature : BridgedGenericSignature(),
                                      hasOwnership: from.hasOwnership, before: from) else {
      fatalError("silopt: there is a function of this name already")
    }
    if preserveGenericSignature { f.nsilParameterNames = original.node.nsilParameterNames }
    soptCopyAttributes(original.node, to: f)
    return f.bridged
  }
}

/// What a specialised function takes over from the original.
func soptCopyAttributes(_ n: NsilFunctionNode, to f: NsilFunctionNode) {
  for flag in [NsilFunctionFlags.isTransparent, .ownershipForTrivialValues, .needsStackProtection] where n.flags.contains(flag) {
    f.flags.insert(flag)
  }
  f.nsilLocation = n.nsilLocation
  f.nsilScope = n.nsilScope
  f.nsilStage = n.nsilStage
  f.nsilInlineStrategy = n.nsilInlineStrategy
  f.nsilEffectAttribute = n.nsilEffectAttribute
  f.nsilSerialized = n.nsilSerialized
  f.nsilThunkKind = n.nsilThunkKind
  f.nsilSemanticsAttrs = n.nsilSemanticsAttrs
  f.nsilSpecializationLevel = n.nsilSpecializationLevel
}
