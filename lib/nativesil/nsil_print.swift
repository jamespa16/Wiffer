// Short descriptions for debugging and error messages. They look like SIL text, but
// leave attributes out and write names without mangling or quoting: printing SIL that
// reads back equal is the text form's work.

private func text(_ s: BridgedStringRef) -> String { String(s) }

private func joined<T>(_ list: [T], _ separator: String = ", ", _ f: (T) -> String) -> String {
  var r = ""
  for (i, x) in list.enumerated() {
    if i > 0 { r += separator }
    r += f(x)
  }
  return r
}

private func generic(_ arguments: [BridgedASTType]) -> String {
  arguments.isEmpty ? "" : "<" + joined(arguments) { nsilDescribe($0) } + ">"
}

private func convention(_ c: BridgedArgumentConvention) -> String {
  switch c {
  case .Indirect_In: return "@in "
  case .Indirect_In_Guaranteed: return "@in_guaranteed "
  case .Indirect_Inout: return "@inout "
  case .Indirect_InoutAliasable: return "@inout_aliasable "
  case .Indirect_In_CXX: return "@in_cxx "
  case .Indirect_Out: return "@out "
  case .Direct_Owned: return "@owned "
  case .Direct_Unowned: return ""
  case .Direct_Guaranteed: return "@guaranteed "
  case .Pack_Owned: return "@pack_owned "
  case .Pack_Inout: return "@pack_inout "
  case .Pack_Guaranteed: return "@pack_guaranteed "
  case .Pack_Out: return "@pack_out "
  }
}
private func convention(_ c: BridgedResultConvention) -> String {
  switch c {
  case .Indirect: return "@out "
  case .Owned: return "@owned "
  case .Unowned: return ""
  case .UnownedInnerPointer: return "@unowned_inner_pointer "
  case .Autoreleased: return "@autoreleased "
  case .Pack: return "@pack_out "
  case .GuaranteedAddress: return "@guaranteed_address "
  case .Guaranteed: return "@guaranteed "
  case .Inout: return "@inout "
  }
}

private func describe(_ f: NsilFunctionInfo, lowered: Bool) -> String {
  var r = ""
  if f.isNoEscape { r += "@noescape " }
  switch f.coroutineKind {
  case 1: r += "@yield_once "
  case 2: r += "@yield_many "
  case 3: r += "@yield_once_2 "
  default: break
  }
  switch f.representation {
  case .Thick: break
  case .Block: r += "@convention(block) "
  case .Thin: r += "@convention(thin) "
  case .CFunctionPointer: r += "@convention(c) "
  case .Method: r += "@convention(method) "
  case .ObjCMethod: r += "@convention(objc_method) "
  case .WitnessMethod: r += "@convention(witness_method) "
  case .Closure: r += "@convention(closure) "
  default: r += "@convention(other) "
  }
  if lowered && f.representation == .Thick {
    if f.calleeConvention == .Direct_Owned { r += "@callee_owned " }
    if f.calleeConvention == .Direct_Guaranteed { r += "@callee_guaranteed " }
  }
  if f.isSendable { r += "@Sendable " }
  if f.isAsync { r += "@async " }
  if !f.invocationSignature.isNull { r += nsilDescribe(f.invocationSignature) + " " }
  r += "(" + joined(f.parameters) { convention($0.convention) + nsilDescribe($0.type.getRawType()) } + ")"
  if f.isThrowing { r += " throws" }
  r += " -> "
  var out = f.yields.map { "@yields " + convention($0.convention) + nsilDescribe($0.type.getRawType()) }
    + f.results.map { convention($0.convention) + nsilDescribe($0.type.getRawType()) }
  if let e = f.errorResult { out.append("@error " + convention(e.convention) + nsilDescribe(e.type.getRawType())) }
  r += out.count == 1 ? out[0] : "(" + joined(out) { $0 } + ")"
  if !f.patternSubstitutions.isEmpty() { r += " for " + generic(f.patternSubstitutions.replacements) }
  return r
}

/// Recursion is bounded by NsilASTContext.maxTypeDepth.
func nsilDescribe(_ t: BridgedASTType) -> String {
  if t.type == nil { return "<null type>" }
  let n = t.node
  func child(_ i: Int) -> String { nsilDescribe(n.children[i]) }
  func representation() -> String {
    switch n.a {
    case 1: return "@thin "
    case 2: return "@thick "
    case 3: return "@objc_metatype "
    default: return ""
    }
  }
  switch n.kind {
  case .error: return "<<error type>>"
  case .builtinInteger: return "Builtin.Int" + String(n.a)
  case .builtinIntegerLiteral: return "Builtin.IntLiteral"
  case .builtinWord: return "Builtin.Word"
  case .builtinFloat: return "Builtin.FPIEEE" + String(n.a)
  case .builtinRawPointer: return "Builtin.RawPointer"
  case .builtinNativeObject: return "Builtin.NativeObject"
  case .builtinBridgeObject: return "Builtin.BridgeObject"
  case .builtinUnsafeValueBuffer: return "Builtin.UnsafeValueBuffer"
  case .builtinRawUnsafeContinuation: return "Builtin.RawUnsafeContinuation"
  case .builtinJob: return "Builtin.Job"
  case .builtinExecutor: return "Builtin.Executor"
  case .builtinDefaultActorStorage: return "Builtin.DefaultActorStorage"
  case .builtinNonDefaultDistributedActorStorage: return "Builtin.NonDefaultDistributedActorStorage"
  case .builtinPackIndex: return "Builtin.PackIndex"
  case .builtinSILToken: return "Builtin.SILToken"
  case .builtinImplicitActor: return "Builtin.ImplicitActor"
  case .builtinVector: return "Builtin.Vec" + String(n.a) + "x" + String(child(0).dropFirst(8))
  case .builtinFixedArray: return "Builtin.FixedArray<" + child(0) + ", " + child(1) + ">"
  case .builtinBorrow: return "Builtin.Borrow<" + child(0) + ">"
  case .nominal: return text(n.decl.decl!.nsilName) + generic(n.children)
  case .tuple:
    var r = "("
    for i in 0 ..< n.children.count {
      if i > 0 { r += ", " }
      if i < n.labels.count && !n.labels[i].isEmpty { r += text(n.labels[i].str()) + ": " }
      r += child(i)
    }
    return r + ")"
  case .function, .silFunction: return describe(n.function!, lowered: n.kind == .silFunction)
  case .metatype: return representation() + child(0) + ".Type"
  case .existentialMetatype: return representation() + "any " + child(0) + ".Type"
  case .existential:
    var parts = n.children.map { nsilDescribe($0) }
    if n.a & NsilExistentialFlags.anyObject != 0 { parts.append("AnyObject") }
    if n.a & NsilExistentialFlags.noCopy != 0 { parts.append("~Copyable") }
    if n.a & NsilExistentialFlags.noEscape != 0 { parts.append("~Escapable") }
    return parts.isEmpty ? "Any" : "any " + joined(parts, " & ") { $0 }
  case .dynamicSelf: return "@dynamic_self " + child(0)
  case .archetype:
    let name = n.name.isEmpty ? child(0) : text(n.name.str())
    switch NsilArchetypeKind(rawValue: n.a) {
    case .opened: return "@opened(" + String(n.b) + ") " + name
    case .element: return "@pack_element(" + String(n.b) + ") " + name
    case .opaque: return "some " + name
    default: return name
    }
  case .genericParam: return n.name.isEmpty ? "τ_" + String(n.a) + "_" + String(n.b) : text(n.name.str())
  case .dependentMember: return child(0) + "." + text(n.name.str())
  case .box:
    var r = "{ "
    for i in 0 ..< n.b { r += (i > 0 ? ", " : "") + (i < 62 && n.a >> i & 1 != 0 ? "var " : "let ") + child(i) }
    return r + " }" + generic(Array(n.children[n.b...]))
  case .weakStorage: return "@sil_weak " + child(0)
  case .unownedStorage: return "@sil_unowned " + child(0)
  case .unmanagedStorage: return "@sil_unmanaged " + child(0)
  case .pack: return "Pack{" + joined(n.children) { nsilDescribe($0) } + "}"
  case .silPack: return (n.a == 1 ? "@indirect " : "@direct ") + "Pack{" + joined(n.children) { nsilDescribe($0) } + "}"
  case .packExpansion: return "repeat " + child(0)
  case .integer: return String(n.a)
  case .moveOnlyWrapped: return "@moveOnly " + child(0)
  case .blockStorage: return "@block_storage " + child(0)
  }
}

func nsilDescribe(_ t: BridgedType) -> String {
  t.isNull() ? "<null type>" : (t.isAddress() ? "$*" : "$") + nsilDescribe(t.ast)
}

func nsilDescribe(_ s: BridgedGenericSignature) -> String {
  if s.isNull { return "" }
  var r = "<" + joined(s.node.params) { nsilDescribe($0) }
  for (i, q) in s.requirements.enumerated() {
    r += i == 0 ? " where " : ", "
    switch q {
    case .conformance(let t, let p): r += nsilDescribe(t) + " : " + text(p.nsilName)
    case .superclass(let t, let c): r += nsilDescribe(t) + " : " + nsilDescribe(c)
    case .sameType(let t, let u): r += nsilDescribe(t) + " == " + nsilDescribe(u)
    case .layout(let t, let name, _): r += nsilDescribe(t) + " : " + (name.isEmpty ? "AnyObject" : text(name.str()))
    }
  }
  return r + ">"
}

func nsilDescribe(_ c: BridgedConformance) -> String {
  c.isValid() ? nsilDescribe(c.node.type) + ": " + text(c.node.proto.nsilName) : "<invalid conformance>"
}
func nsilDescribe(_ s: BridgedSubstitutionMap) -> String { generic(s.replacements) }

func nsilDescribe(_ d: Decl) -> String {
  // Parents form a chain, which a client could make long; two levels say enough.
  let name = text(d.nsilName)
  guard let p = d.nsilParent?.getAs(Decl.self), !(p is ModuleDecl) else { return name }
  return text(p.nsilName) + "." + name
}

func nsilDescribe(_ d: BridgedDeclRef) -> String {
  var r = "#" + nsilDescribe(d.decl)
  switch d.kind {
  case .function: break
  case .allocator: r += "!allocator"
  case .initializer: r += "!initializer"
  case .enumElement: r += "!enumelt"
  case .destroyer: r += "!destroyer"
  case .deallocator: r += "!deallocator"
  case .isolatedDeallocator: r += "!isolated_deallocator"
  case .globalAccessor: r += "!globalaccessor"
  case .defaultArgGenerator: r += "!default_arg." + String(d.defaultArgIndex)
  case .storedPropertyInitializer: r += "!propertyinit"
  case .ivarInitializer: r += "!ivarinitializer"
  case .ivarDestroyer: r += "!ivardestroyer"
  case .propertyWrapperBackingInitializer: r += "!backinginit"
  case .propertyWrapperInitFromProjectedValue: r += "!projectedvalueinit"
  case .entryPoint, .asyncEntryPoint: r += "!entrypoint"
  case .propertyWrappedFieldInitAccessor: r += "!wrappedfieldinitaccessor"
  }
  if d.isForeign { r += "!foreign" }
  return r + text(d.suffix)
}

func nsilDescribe(_ l: BridgedLocation) -> String {
  if l.isFilenameAndLocation() {
    let f = l.getFilenameAndLocation()
    return text(f.path) + ":" + String(f.line) + ":" + String(f.column)
  }
  return l.location.source == 0 ? "<no location>" : "@" + String(l.location.source)
}

// MARK: - Code

/// Numbers of values and blocks within a function. Naming one value takes a walk over
/// the function, so whole functions are printed with one table.
private final class Names {
  var values: [SwiftObject: Int] = [:]
  var blocks: [SwiftObject: Int] = [:]

  init(first: SwiftObject?) {
    var b = first
    while let p = b {
      let n = nsilBlock(p)
      blocks[p] = blocks.count
      for a in n.nsilArguments { values[a] = values.count }
      var i = n.first
      while let q = i {
        let m = nsilInst(q)
        if m.nsilKind.category == .single { values[q] = values.count }
        if m.nsilKind.category == .multiple { for r in m.extra?.results ?? [] { values[r] = values.count } }
        i = m.nsilNext
      }
      b = n.nsilNext
    }
  }
  /// The function or initialiser around a block; for a reconstruction block, that alone.
  convenience init(around block: SwiftObject?) {
    guard let block else { self.init(first: nil); return }
    let n = nsilBlock(block)
    if n.isInGlobal || n.isDebugReconstruction || n.parent == nil { self.init(first: block) } else {
      self.init(first: n.parent!.getAs(NsilFunctionNode.self).firstBlock)
    }
  }

  func value(_ p: SwiftObject?) -> String {
    guard let p else { return "<<deleted>>" }
    if p.getAs(NsilValueNode.self).nodeKind == .undef { return "undef" }
    return values[p].map { "%" + String($0) } ?? "%?"
  }
  func block(_ p: SwiftObject) -> String { blocks[p].map { "bb" + String($0) } ?? "bb?" }

  func instruction(_ p: SwiftObject) -> String {
    let i = BridgedInstruction(p), n = i.node
    var r = ""
    if n.nsilKind.category == .single { r = value(p) + " = " }
    if n.nsilKind.category == .multiple { r = "(" + joined(n.extra?.results ?? []) { self.value($0) } + ") = " }
    r += String(BridgedStringRef(n.nsilKind.name))
    switch n.nsilKind {
    case .integerLiteralInst: r += " " + String(n.nsilPayload)
    case .stringLiteralInst, .condFailInst: r += " \"" + text(n.payloadText) + "\""
    case .builtinInst: r += " \"" + text(n.payloadText) + "\"" + generic(n.detail?.substitutions.replacements ?? [])
    case .functionRefInst, .dynamicFunctionRefInst, .previousDynamicFunctionRefInst:
      r += " @" + text(n.payloadObject!.getAs(NsilFunctionNode.self).nameIdentifier.str())
    case .globalAddrInst, .globalValueInst, .allocGlobalInst:
      r += " @" + text(n.payloadObject!.getAs(NsilGlobalNode.self).nameIdentifier.str())
    case .applyInst, .tryApplyInst, .beginApplyInst, .partialApplyInst: r += generic(n.payloadSubstitutions.replacements)
    case .loadInst, .storeInst:
      let names = n.nsilKind == .loadInst ? ["", " [take]", " [copy]", " [trivial]"] : ["", " [init]", " [assign]", " [trivial]"]
      r += names[n.flags[NsilBit.ownership]]
    case .structExtractInst, .structElementAddrInst, .tupleExtractInst, .tupleElementAddrInst, .refElementAddrInst, .enumInst,
         .uncheckedEnumDataInst, .initEnumDataAddrInst, .projectBoxInst:
      r += " #" + String(n.small)
    case .debugValueInst, .allocStackInst:
      if let v = n.debugExtra?.variable, !v.name.isEmpty { r += " \"" + text(v.name) + "\"" }
    default: break
    }
    if let m = n.detail?.member { r += " " + nsilDescribe(m) }
    var operands: [SwiftObject?] = []
    for k in 0 ..< Int(n.numOperands - n.numTypeDependent) { operands.append(n.nsilOperands![k].value) }
    if !operands.isEmpty {
      r += " " + joined(operands) { v in
        self.value(v) + (v.map { " : " + nsilDescribe($0.getAs(NsilValueNode.self).nsilValueType) } ?? "")
      }
    }
    if n.nsilKind.category == .single { r += " : " + nsilDescribe(n.nsilValueType) }
    if n.nsilKind.category == .term {
      let t = i.successorTargets, cases = n.detail?.indices ?? []
      var parts: [String] = []
      for (k, b) in t.enumerated() {
        parts.append((k < cases.count ? "case #" + String(cases[k]) + ": " : "") + block(b))
      }
      if !parts.isEmpty { r += (operands.isEmpty ? " " : ", ") + joined(parts) { $0 } }
    }
    return r
  }

  func body(_ p: SwiftObject) -> String {
    let n = nsilBlock(p)
    var r = block(p)
    if !n.nsilArguments.isEmpty {
      r += "(" + joined(n.nsilArguments) { a in
        let v = a.getAs(NsilOwnedValueNode.self)
        var o = ""
        switch v.storedOwnership {
        case .Owned: o = "@owned "
        case .Guaranteed: o = BridgedArgument(obj: a).isReborrow() ? "@reborrow " : "@guaranteed "
        case .Unowned: o = "@unowned "
        case .None: break
        }
        return self.value(a) + " : " + o + nsilDescribe(v.nsilValueType)
      } + ")"
    }
    r += ":\n"
    var i = n.first
    while let q = i { r += "  " + instruction(q) + "\n"; i = nsilInst(q).nsilNext }
    return r
  }
}

func nsilDescribe(_ v: BridgedValue) -> String {
  let n = v.node, type = nsilDescribe(n.nsilValueType)
  switch n.nodeKind {
  case .instruction, .singleValueInstruction: return nsilDescribe(BridgedInstruction(v.obj))
  case .undef: return "undef : " + type
  case .placeholder: return "placeholder : " + type
  case .argument, .functionArgument:
    let b = v.obj.getAs(NsilOwnedValueNode.self).owner, names = Names(around: b)
    return names.value(v.obj) + " = argument of " + (b.map { names.block($0) } ?? "nothing") + " : " + type
  case .multiValueResult:
    let i = v.obj.getAs(NsilOwnedValueNode.self).owner!, names = Names(around: nsilInst(i).parent)
    return names.value(v.obj) + " in " + names.instruction(i)
  }
}

func nsilDescribe(_ i: BridgedInstruction) -> String { Names(around: i.node.parent).instruction(i.obj) }
func nsilDescribe(_ b: BridgedBasicBlock) -> String { Names(around: b.obj).body(b.obj) }

func nsilDescribe(_ f: BridgedFunction) -> String {
  let n = f.node
  var r = "sil @" + text(n.nameIdentifier.str()) + " : $" + nsilDescribe(n.nsilType)
  if n.firstBlock == nil { return r + "\n" }
  r += " {\n"
  let names = Names(first: n.firstBlock)
  var b = n.firstBlock
  while let p = b {
    r += names.body(p)
    b = nsilBlock(p).nsilNext
    if b != nil { r += "\n" }
  }
  return r + "}\n"
}

func nsilDescribe(_ g: BridgedGlobalVar) -> String {
  let n = g.obj.getAs(NsilGlobalNode.self)
  let r = (n.nsilIsLet ? "sil_global [let] @" : "sil_global @") + text(n.nameIdentifier.str()) + " : " + nsilDescribe(n.nsilType)
  guard let b = n.initializer else { return r + "\n" }
  let body = Names(first: b).body(b)
  return r + " = {\n" + String(body.dropFirst(5)) + "}\n"    // without "bb0:\n"
}

func nsilDescribe(_ e: BridgedVTableEntry) -> String {
  nsilDescribe(e.method) + ": @" + text(e.implementation.getName())
    + (e.kind == .Inherited ? " [inherited]" : e.kind == .Override ? " [override]" : "")
    + (e.nonOverridden ? " [nonoverridden]" : "")
}
func nsilDescribe(_ t: BridgedVTable) -> String {
  let n = t.native
  return "sil_vtable " + (n.specializedType.map { nsilDescribe($0) } ?? text(n.classDecl.nsilName)) + " {\n"
    + joined(n.entries, "") { "  " + nsilDescribe($0) + "\n" } + "}\n"
}

func nsilDescribe(_ e: BridgedWitnessTableEntry) -> String {
  switch e.storage {
  case .invalid: return "no_default"
  case .method(let m, let f):
    return "method " + nsilDescribe(m) + ": " + (f.obj.map { "@" + text(BridgedFunction(obj: $0).getName()) } ?? "nil")
  case .associatedType(let d, let t): return "associated_type " + text(d.decl.nsilName) + ": " + nsilDescribe(t.getRawType())
  case .associatedConformance(let t, let c):
    return "associated_conformance (" + nsilDescribe(t.getRawType()) + "): " + nsilDescribe(c)
  case .baseProtocol(let d, let c): return "base_protocol " + text(d.decl.nsilName) + ": " + nsilDescribe(c)
  }
}
func nsilDescribe(_ t: NsilWitnessTable) -> String {
  let head = t.defaultProtocol.map { "sil_default_witness_table " + text($0.nsilName) }
    ?? "sil_witness_table " + nsilDescribe(t.conformance)
  return head + " {\n" + joined(t.entries, "") { "  " + nsilDescribe($0) + "\n" } + "}\n"
}

/// The whole module. Long: for debugging small ones.
func nsilDescribe(_ m: NsilModule) -> String {
  joined(m.globals, "") { nsilDescribe($0.bridged) } + "\n"
    + joined(m.functions, "\n") { nsilDescribe($0.bridged) } + "\n"
    + joined(m.vTables, "\n") { nsilDescribe(BridgedVTable($0)) } + joined(m.witnessTables, "\n") { nsilDescribe($0) }
}

extension NsilModule {
  /// The module in the short form of nsil_print.swift.
  public var shortDescription: String { nsilDescribe(self) }
}

/// For the verifier's messages. Upstream relies on reflection here.
extension Phi: CustomStringConvertible {
  public var description: String { value.description }
}
