// Dead function, global variable and table entry elimination
// (lib/SILOptimizer/IPO/DeadFunctionElimination.cpp): marks what the functions that others
// can call lead to, and removes the rest. And serialize-sil, of which only what it changes
// in the module is left (lib/SILOptimizer/UtilityPasses/SerializeSILPass.cpp).

let soptDeadFunctionElimination = ModulePass(name: "sil-deadfuncelim") { soptEliminateDeadFunctions($0, late: false) }
let soptLateDeadFunctionElimination = ModulePass(name: "late-deadfuncelim") { soptEliminateDeadFunctions($0, late: true) }

/// Nothing of this module is written for others to inline. From here on everything that only
/// other modules could copy is the module's own.
let soptSerializeSIL = ModulePass(name: "serialize-sil") { (c: ModulePassContext) in
  let m = BridgedPassContext(c._bridged).module
  if m.isSerialized { return }
  m.isSerialized = true
  for f in c.functions {
    let was = f.nsilSerialized
    f.nsilSerialized = .IsNotSerialized
    if m.isWholeModule && (f.nsilLinkage == .PublicNonABI || f.nsilLinkage == .PackageNonABI) { f.nsilLinkage = .Shared }
    if was != .IsNotSerialized && f.isDefinition { c.transform(function: f) { $0.notifyInstructionsChanged() } }
  }
}

/// "sil-diagnostic-dead-function-elim" (lib/SILOptimizer/Mandatory/DiagnosticDeadFunctionElimination.cpp):
/// a function that an earlier pass marked, and that nothing refers to, loses its body, so that
/// later passes don't complain about it as well as about what took its place.
let soptDiagnosticDeadFunctionElimination = FunctionPass(name: "sil-diagnostic-dead-function-elim") { (f: Function, c: FunctionPassContext) in
  if !f.hasSemanticsAttribute("sil.optimizer.delete_if_unused") || f.isReferencedInModule || f.isPossiblyUsedExternally { return }
  for b in f.blocks { b.dropAllReferences(c) }
  for b in Array(f.blocks) where b != f.entryBlock { c.erase(block: b) }
  for i in Array(f.entryBlock.instructions) { c.erase(instruction: i, salvageDebugInfo: false) }
  _ = Builder(atEndOf: f.entryBlock, location: f.location, c).createUnreachable()
  // This form must not win against another module's.
  if f.nsilLinkage == .Shared {
    f.nsilLinkage = .Private
    f.nsilSerialized = .IsNotSerialized
  }
  c.notifyBranchesChanged()
  c.notifyCallsChanged()
  c.setNeedBreakInfiniteLoops(to: false)
  c.setNeedCompleteLifetimes(to: false)
}

private func soptEliminateDeadFunctions(_ c: ModulePassContext, late: Bool) {
  let p = BridgedPassContext(c._bridged)
  var e = SoptLiveness(p.module, late: late)
  e.run()
  p.manager.eraseDead(e)
}

/// `[name "value"]` among the attributes that are only kept as text; nil if there is none.
func soptAttribute(_ name: StaticString, of list: [BridgedStringRef]) -> String? {
  for a in list where a.hasPrefix(name) {
    var start = name.utf8CodeUnitCount
    while start < a.count && a.data![start] != UInt8(ascii: "\"") { start += 1 }
    var end = start + 1
    while end < a.count && a.data![end] != UInt8(ascii: "\"") { end += 1 }
    if start >= a.count { return "" }
    return String(decoding: UnsafeBufferPointer(start: a.data! + start + 1, count: end - start - 1), as: UTF8.self)
  }
  return nil
}

struct SoptLiveness {
  private let module: NsilModule
  private let isLate: Bool
  private(set) var functions = Set<SwiftObject>()
  private(set) var globals = Set<SwiftObject>()
  private var work: [SwiftObject] = []
  /// The implementations of a class method or requirement; `type`: the class in whose vtable.
  private struct Method { var implementations: [(function: SwiftObject, type: SwiftObject?)] = []; var isCalled = false }
  private var methods: [Method] = []
  private var methodNumbers: [SoptMethodKey: Int] = [:]
  /// function_ref and global_addr in debug_values, which keep nothing alive.
  private(set) var debugReferences: [SwiftObject] = []

  /// For a module whose bodies are loaded when something needs them: gives a function its
  /// body and says whether it has one.
  private let load: ((Function) -> Bool)?

  init(_ m: NsilModule, late: Bool, load: ((Function) -> Bool)? = nil) { module = m; isLate = late; self.load = load }

  func isAlive(_ f: Function) -> Bool { functions.contains(SwiftObject(f)) }
  /// Dead external tables go late: other passes may look at them.
  func isAlive(_ t: NsilWitnessTable) -> Bool {
    if !isLate { return true }
    switch t.linkage {
    case .PublicExternal, .PackageExternal, .HiddenExternal: return false
    default: return true
    }
  }

  mutating func run() {
    collectMethods()
    markTables()
    for f in module.functions where isAnchor(f) { mark(SwiftObject(f)) }
    for g in module.globals where g.isPossiblyUsedExternally { mark(global: SwiftObject(g)) }
    while let f = work.popLast() { scan(f.getAs(Function.self)) }
  }

  private mutating func mark(_ f: SwiftObject) {
    if functions.insert(f).inserted { work.append(f) }
  }
  private mutating func mark(global: SwiftObject) {
    var list = [global]
    while let g = list.popLast() {
      guard globals.insert(g).inserted else { continue }
      var i = g.getAs(NsilGlobalNode.self).initializer.flatMap { nsilBlock($0).first }
      while let p = i {
        let inst = BridgedInstruction(p)
        switch inst.kind {
        case .functionRefInst: mark(inst.FunctionRefBaseInst_getReferencedFunction().obj)
        case .globalAddrInst, .globalValueInst: list.append(inst.GlobalAccessInst_getGlobal().obj)
        default: break
        }
        i = nsilInst(p).nsilNext
      }
    }
  }

  /// Somebody who isn't in this module may call it.
  private func isAnchor(_ f: Function) -> Bool {
    // After serialization nobody else can use a generic function in Embedded Swift.
    if f.isGeneric && module.isSerialized && module.ast.features.contains(.Embedded) { return false }
    if f.isPossiblyUsedExternally || f.nsilFlags.contains(.isDistributed) || f.nsilFlags.contains(.isDynamicReplaceable) { return true }
    if soptAttribute("[dynamic_replacement_for", of: f.nsilOtherAttributes) != nil { return true }
    for a in f.nsilOtherAttributes where a.hasPrefix("[_specialize exported: true") { return true }
    if f.bridged.node.nsilType.node.function?.representation == .ObjCMethod { return true }
    // The object outliner replaces calls by calls of it.
    if !isLate && f.hasSemanticsAttribute("findStringSwitchCaseWithCache") { return true }
    return !f.shouldOptimize && !module.ast.features.contains(.Embedded)
  }

  // MARK: Methods

  private mutating func number(_ k: SoptMethodKey) -> Int {
    if let n = methodNumbers[k] { return n }
    methodNumbers[k] = methods.count
    methods.append(Method())
    return methods.count - 1
  }

  private static func isDeinit(_ m: BridgedDeclRef) -> Bool {
    m.kind == .deallocator || m.kind == .isolatedDeallocator || m.kind == .ivarDestroyer
  }

  private mutating func collectMethods() {
    for t in module.vTables {
      for e in t.entries where !SoptLiveness.isDeinit(e.method) {
        methods[number(SoptMethodKey(e.method))].implementations.append((e.implementation.obj, SwiftObject(t.classDecl)))
      }
    }
    for t in module.witnessTables + module.defaultWitnessTables {
      for e in t.entries {
        if case .method(let m, let f) = e.storage, let f = f.obj { methods[number(SoptMethodKey(m))].implementations.append((f, nil)) }
      }
    }
  }

  /// Other modules see the declaration, or it is another one's.
  private func isVisible(_ d: Decl) -> Bool {
    d.nsilAccess == .Public || d.nsilAccess == .Open || d.nsilAccess == .Package || !module.declares(d)
      || (!module.isWholeModule && d.nsilAccess == .Internal)
  }

  private mutating func markTables() {
    let isEmbedded = module.ast.features.contains(.Embedded)
    for t in module.vTables {
      for e in t.entries {
        // Releasing an object calls its deinit.
        if SoptLiveness.isDeinit(e.method) { mark(e.implementation.obj); continue }
        let isDefinition = load != nil || e.implementation.function.isDefinition
        if isEmbedded && !isDefinition { continue }
        if isVisible(e.method.decl) || !isDefinition { markCalled(e.method, on: nil) }
      }
    }
    for t in module.witnessTables {
      let isVisibleTable = isVisible(t.conformance.getRequirement().getAs(Decl.self))
      for e in t.entries {
        guard case .method(let m, let f) = e.storage, let f = f.obj else { continue }
        if isVisibleTable || isVisible(m.decl) { markCalled(m, on: nil) }
        if load == nil && !f.getAs(Function.self).isDefinition { mark(f) }
      }
    }
    for t in module.defaultWitnessTables where t.defaultProtocol.map({ isVisible($0) }) ?? true {
      for e in t.entries { if case .method(let m, _) = e.storage { markCalled(m, on: nil) } }
    }
    for p in module.properties { if let k = p.component { mark(component: k) } }
    for d in module.deinits { mark(d.function) }
    for d in module.specializedDeinits { mark(d.function) }
  }

  /// `on`: the class of the object whose method is looked up; nil if it could be any.
  private mutating func markCalled(_ m: BridgedDeclRef, on type: SwiftObject?) {
    let n = number(SoptMethodKey(m))
    if methods[n].isCalled { return }
    if methods[n].implementations.isEmpty {
      // Canonical SIL names the declaration that introduced the method. Otherwise it is one
      // that this one overrides: the declarations don't say which.
      methods[n].isCalled = true
      for t in module.vTables {
        for e in t.entries where e.method.kind == m.kind && e.method.decl.nsilName.isSame(m.decl.nsilName) { mark(e.implementation.obj) }
      }
      return
    }
    var inherited = Set<SwiftObject>(), all = true
    if let type { for i in methods[n].implementations where i.type == type { inherited.insert(i.function) } }
    let list = methods[n].implementations
    for i in list {
      // An inherited implementation has the tables of the base classes, too.
      if let type, let c = i.type, !inherited.isEmpty, !inherited.contains(i.function), !SoptLiveness.isClass(c, below: type) {
        all = false
        continue
      }
      mark(i.function)
    }
    if all { methods[n].isCalled = true }
  }

  private static func isClass(_ c: SwiftObject, below base: SwiftObject) -> Bool {
    var x: SwiftObject? = c, steps = 0
    while let d = x, steps < 1000 {
      if d == base { return true }
      x = BridgedDeclObj(d).Class_getSuperclassDecl().obj
      steps += 1
    }
    return steps >= 1000
  }

  private mutating func mark(component k: NsilKeyPathComponent) {
    for f in k.functions { mark(SwiftObject(f)) }
    if case .method(let m) = k.id, !m.isForeign { markCalled(m, on: nil) }
  }

  // MARK: Functions

  private mutating func scan(_ f: Function) {
    if !f.isDefinition, let load { _ = load(f) }
    if let n = soptAttribute("[dynamic_replacement_for", of: f.nsilOtherAttributes), let g = module.function(named: n) { mark(SwiftObject(g)) }
    var block = f.firstBlock
    while let b = block {
      var next = nsilBlock(b).first
      while let p = next {
        let i = BridgedInstruction(p)
        switch i.kind {
        case .functionRefInst, .dynamicFunctionRefInst, .previousDynamicFunctionRefInst:
          mark(i.FunctionRefBaseInst_getReferencedFunction().obj)
        case .witnessMethodInst: markCalled(i.WitnessMethodInst_getMember(), on: nil)
        case .classMethodInst: markCalled(i.ClassMethodInst_getMember(), on: i.operand(0).getType().ast.getClassOrBoundClass().map { SwiftObject($0) })
        case .superMethodInst: if let m = i.node.detail?.member { markCalled(m, on: nil) }
        case .globalAddrInst, .globalValueInst, .allocGlobalInst:
          mark(global: i.GlobalAccessInst_getGlobal().obj)
        case .keyPathInst: if let k = i.nsilKeyPath { for c in k.components { mark(component: c) } }
        case .debugValueInst:
          var d = i.node.debugExtra?.block.flatMap { nsilBlock($0).first }
          while let q = d {
            let k = BridgedInstruction(q).kind
            if k == .functionRefInst || k == .globalAddrInst { debugReferences.append(q) }
            d = nsilInst(q).nsilNext
          }
        default: break
        }
        next = nsilInst(p).nsilNext
      }
      block = nsilBlock(b).nsilNext
    }
  }
}

extension SoptPassManager {
  /// Before the first pass, in a module whose functions are only declared: `load` gives a
  /// function its body. Only the functions that something can call get theirs, and the others
  /// go. A large program's don't all fit into memory.
  public func loadReachable(_ load: @escaping (Function) -> Bool) {
    let m = module, drops = options.dropsDebugInfo
    if drops { for f in m.functions where f.isDefinition { m.eraseDebugInfo(f) } }
    var live = SoptLiveness(m, late: false, load: { f in
      if !load(f) { return false }
      if drops { m.eraseDebugInfo(f) }
      return true
    })
    live.run()
    eraseDead(live)
    if drops { m.flushDeleted() }
  }

  func eraseDead(_ live: SoptLiveness) {
    var tablesChanged = false
    for t in module.vTables where t.entries.contains(where: { !live.functions.contains($0.implementation.obj) }) {
      t.replaceEntries(t.entries.filter { live.functions.contains($0.implementation.obj) })
      tablesChanged = true
    }
    for t in module.witnessTables + module.defaultWitnessTables { if t.clearMethods(where: { !live.isAlive($0) }) { tablesChanged = true } }
    for p in live.debugReferences {
      let i = BridgedInstruction(p)
      let isAlive = i.kind == .functionRefInst ? live.functions.contains(i.FunctionRefBaseInst_getReferencedFunction().obj)
        : live.globals.contains(i.GlobalAccessInst_getGlobal().obj)
      if !isAlive, let f = i.node.function {
        nsilReplaceUses(p, with: nsilUndef(f.getAs(NsilFunctionNode.self), BridgedValue(obj: p).getType()))
        module.eraseInst(p)
        invalidate(f.getAs(Function.self), BridgedContext.NotificationKind.Instructions.rawValue)
      }
    }
    if module.eraseWitnessTables(where: { !live.isAlive($0) }) { tablesChanged = true }
    // Globals first: their initialisers refer to functions, which counts; what functions
    // refer to doesn't.
    module.eraseGlobals { !live.globals.contains($0.bridged.obj) }
    let count = module.functionList.count
    for f in module.functions where !live.isAlive(f) { forget(f) }
    for f in module.eraseFunctions(where: { !live.isAlive($0) }) { report("a dead function is still used", f) }
    if tablesChanged || count != module.functionList.count { invalidate(nil, tablesChanged ? BridgedContext.NotificationKind.FunctionTables.rawValue : 0) }
  }
}
