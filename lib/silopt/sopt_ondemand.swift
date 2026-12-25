// The library's functions on demand. Swallow has no .swiftmodule: SILGen makes all of the
// standard library that a program could reach, and what it does reach is only known once
// "mandatory-performance-optimizations" has specialised it. Between the two are the passes that
// cost most: "mandatory-inlining" makes fifteen times as many instructions of it. So with
// `SoptOptions.isLibrary` a function of the library goes through them when somebody asks for
// its body, and what nobody asks for is only declared afterwards, as in upstream's module, which
// links what it needs.
//
// The result doesn't depend on who asks first. What goes into a function is taken from bodies
// as they are after their own mandatory inlining, and this only depends on what SILGen made. Of
// functions whose body others read then there is a copy of that state, if later passes got them.

final class SoptOnDemand {
  /// The function passes between "mandatory-inlining" and "mandatory-performance-optimizations".
  let passes: [SoptPass]
  /// After their own mandatory inlining.
  var inlined: Set<SwiftObject> = []
  /// That state of functions that came back into the module and that others may still read.
  var copies: [SwiftObject: SwiftObject] = [:]
  /// The passes above are running, or "mandatory-inlining".
  var isPreparing = false
  /// Functions that came back, and those that "mandatory-performance-optimizations" has been
  /// through: it asks for others only to inline them.
  var returned: Set<SwiftObject> = [], visited: Set<SwiftObject> = []
  init(_ p: [SoptPass]) { passes = p }
  func isUnvisited(_ f: Function) -> Bool { returned.contains(SwiftObject(f)) && !visited.contains(SwiftObject(f)) }

  /// Others read the body of `f` in the passes above: it is inlined, "mandatory-dead-object-elimination"
  /// looks at what a deinit does, and simplification at what `builtin "once"` calls.
  static func isRead(_ f: Function) -> Bool {
    if f.isTransparent || f.isGlobalInitOnceFunction { return true }
    switch f.bridged.node.nsilDeclRef?.kind {
    case .deallocator?, .isolatedDeallocator?, .destroyer?, .ivarDestroyer?: return true
    default: return false
    }
  }
}

extension SoptPassManager {
  /// In place of the passes from "mandatory-inlining" up to "mandatory-performance-optimizations",
  /// if they are at the start of `passes`. Returns how many of them these are, or 0.
  func runOnDemand(_ passes: ArraySlice<SoptPass>) -> Int {
    guard let isLibrary = options.isLibrary, options.isOnDemand, options.isEmbedded, onDemand == nil, passes.first?.name == "mandatory-inlining",
          let end = passes.firstIndex(where: { $0.name == "mandatory-performance-optimizations" }) else { return 0 }
    let between = passes[(passes.startIndex + 1) ..< end], functionPasses = between.filter { $0.isFunctionPass }
    for p in between where !p.isFunctionPass && p.name != "mandatory-linker" { return 0 }
    let state = SoptOnDemand(Array(functionPasses)), linked = Set(options.linkedFunctions)
    onDemand = state
    module.setAside { f in
      // Code generation emits a generic thunk that doesn't depend on its type, without being asked.
      f.isDefinition && isLibrary(f) && !linked.contains(f.name.string) && !f.isEmittedGenericThunk
    }
    // The linker goes through the bodies that are set aside, too: it decides about globals and tables.
    for case .module(let p) in between.map({ $0.kind }) { runModulePass(p) }

    // The program's own functions, one after the other through all passes, so that not all of them
    // are large at the same time. What is transparent comes last: it goes into others as it is now.
    let order = bottomUpOrder()
    state.isPreparing = true
    for f in order.filter({ !$0.isTransparent }) + order.filter({ $0.isTransparent }) { finishPreparing(f) }
    state.isPreparing = false
    return passes.distance(from: passes.startIndex, to: end)
  }

  /// The function's own mandatory inlining, if that wasn't done.
  func ensureInlined(_ f: Function) {
    guard let d = onDemand, f.isDefinition, !d.inlined.contains(SwiftObject(f)) else { return }
    runModulePass(soptMandatoryInlining(of: f))
    if options.verifyEach { verify(f) }
    d.inlined.insert(SwiftObject(f))
  }

  private func finishPreparing(_ f: Function) {
    ensureInlined(f)
    runModulePass(ModulePass(name: "mandatory-inlining") { c in c.transform(function: f) { soptMergeStraightBlocks(in: f, $0) } })
    runFunctionPasses(onDemand!.passes, on: [f])
  }

  /// Somebody needs the function: it gets the passes that it missed and is listed again.
  func prepare(_ f: Function) {
    guard let d = onDemand, f.isSetAside else { return }
    d.returned.insert(SwiftObject(f))
    nested {
      ensureInlined(f)
      if SoptOnDemand.isRead(f) {
        let copy = module.makeCopy(of: f)
        soptCopyAttributes(f.bridged.node, to: copy.bridged.node)
        _ = soptEffectFunctions.copy(copy.bridged, f.bridged)
        d.copies[SwiftObject(f)] = SwiftObject(copy)
      }
      module.putBack(f)
      finishPreparing(f)
    }
  }

  /// The function with the body that passes on other functions may read. Nil: none may be read now.
  func readableBody(of f: Function) -> Function? {
    if isFinishingTransparent { return nil }
    guard let d = onDemand else { return f }
    if !d.isPreparing {
      // "mandatory-performance-optimizations" has an order of its own.
      prepare(f)
      return f
    }
    if let c = d.copies[SwiftObject(f)] { return c.getAs(Function.self) }
    if !d.inlined.contains(SwiftObject(f)) { nested { ensureInlined(f) } }
    return f
  }

  /// What the module can't do without and nobody has asked for. The roots are the functions that
  /// aren't generic; the rules are the linker's, for which a table counts if there is an object
  /// of the class, or a value of the type in an existential.
  func neededFunctions() -> [Function] {
    guard let d = onDemand else { return [] }
    var linker = SoptLinker(self, findsNeeded: true)
    for f in module.functions where f.isDefinition && !d.isUnvisited(f) { linker.link(f) }
    for f in linker.needed { prepare(f) }
    var r = linker.needed
    while let f = library?.worklist.pop() { r.append(f) }
    return r
  }

  /// From here on, what is still set aside is only declared, and so is what came back only to be
  /// inlined.
  func endOnDemand() {
    library?.before = [:]
    library?.keepsCopies = false
    guard let d = onDemand else { return module.dropSetAside() }
    for f in Array(module.functions) where d.isUnvisited(f) { module.setAsideAgain(f) }
    module.dropSetAside()
    onDemand = nil
    invalidateAll()
  }
}

extension Function {
  /// addAllNonGenericFunctionsAndEmbeddedThunks
  var isEmittedGenericThunk: Bool { isGeneric && thunkKind == .thunk && genericSignature.canBeEmittedInEmbeddedSwift }
}

// What the vendored passes call.
extension Context {
  /// Before `f` is inlined into a global's initialiser.
  func finishLibraryFunction(_ f: Function) {
    BridgedPassContext(_bridged).manager.optimizeLibrary(f)
  }
  func readableBody(of f: Function) -> Function? { BridgedPassContext(_bridged).manager.readableBody(of: f) }
}
extension ModulePassContext {
  /// The pass is through with `f`, and nothing holds an instruction, block or value.
  func endOfFunction(_ f: Function) {
    let manager = bridgedPassContext.manager
    manager.beingOptimized = nil
    manager.onDemand?.visited.insert(SwiftObject(f))
    manager.flushInModulePass()
  }
  /// Before the pass looks at `f`: a function of the library has the library's own passes behind it.
  func finishLibraryFunction(_ f: Function) {
    let manager = bridgedPassContext.manager
    manager.optimizeLibrary(f)
    manager.beingOptimized = SwiftObject(f)
  }
  func neededFunctions() -> [Function] { bridgedPassContext.manager.neededFunctions() }
}
