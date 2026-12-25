// What the standard library's own build does before a program sees it. Upstream, a program gets
// the library's functions out of Swift.swiftmodule: SIL that has been through the library's
// pipeline, up to "serialize-sil", at -O and with `-Xllvm -sil-inline-generics`
// (stdlib/public/core/CMakeLists.txt). "mandatory-performance-optimizations" specialises and
// inlines those bodies, and then they go through the program's passes. Swallow makes the library
// from source with the program (`SoptOptions.isLibrary`), so its functions go through the same
// passes before the program's part of "mandatory-performance-optimizations" sees them: a generic
// one before the first copy of it is made, and one that isn't when the pass gets to it. A closure
// in it, say, is part of it then, and a global that is initialised with such functions can become
// static data (an array of a hundred strings needs `String`'s initialiser to be small by then).
//
// A function that isn't generic goes through "mandatory-performance-optimizations" first, as
// there. The copies that the library needs for itself are made from the generic functions as they
// were before their passes, and go through the passes themselves.
//
// Only calls of functions that have been through the passes are inlined, and what a function calls
// comes first. So the result doesn't depend on which function is wanted first, with one exception:
// a program and the library can need the same copy, and it is made from what is there then.

final class SoptLibrary {
  let passes: [SoptPass]
  /// Functions that have been through the passes.
  var done: Set<SwiftObject> = []
  /// Generic functions as they were before. The library's own copies are made from these: there
  /// "mandatory-performance-optimizations" comes before the other passes.
  var before: [SwiftObject: SwiftObject] = [:]
  /// Until the first "sil-deadfuncelim", which would take what they refer to for needed.
  var keepsCopies = true
  /// What that pass knows about functions of the library, and what it found for later.
  var worklist = FunctionWorklist(), handledDeinitTypes = Set<Type>(), history = SpecializationHistory()
  init(_ p: [SoptPass]) { passes = p }
}

extension SoptPassManager {
  /// After the mandatory inlining in `f`, before anybody inlines it: a transparent function of the
  /// library goes into others as its own mandatory passes leave it. Without that each copy brings
  /// the whole way to a constant with it, and the passes on the caller only get part of it folded.
  func finishTransparent(_ f: Function) {
    guard let isLibrary = options.isLibrary, options.optimizesLibrary, options.isEmbedded, f.isDefinition, f.isTransparent, isLibrary(f) else { return }
    if transparentPasses == nil {
      let all = soptAllPasses(), names = SoptPipelines.diagnostic(optimizing: !options.preservesDebugInfo)
        .first { $0.name == SoptPipelines.mandatory }!.passes.drop { $0 != "mandatory-inlining" }
      transparentPasses = names.prefix { $0 != "mandatory-performance-optimizations" }.compactMap { n in all.first { $0.name == n && $0.isFunctionPass } }
    }
    // The body of another function, say of a deinit, may be half done here, or call `f` itself. If
    // one was read, the result would depend on which function is wanted first.
    nested {
      isFinishingTransparent = true
      runFunctionPasses(transparentPasses!, on: [f])
      isFinishingTransparent = false
    }
  }

  /// A copy that something of the library uses is the library's own.
  private func isOfLibrary(_ f: Function, isUsedByLibrary: Bool = false) -> Bool {
    // "mandatory-performance-optimizations" is in the middle of the body.
    if !f.isDefinition || beingOptimized == SwiftObject(f) { return false }
    return options.isLibrary?(f) ?? false || isUsedByLibrary && !f.isGeneric && f.bridged.node.specialization != nil
  }

  /// "mandatory-performance-optimizations" on a function of the library that isn't generic.
  private func specializeInLibrary(_ f: Function, _ l: SoptLibrary) {
    nested {
      onDemand?.isPreparing = false
      isMakingLibrary = true
      runModulePass(ModulePass(name: "mandatory-performance-optimizations") { c in
        optMandatoryOptimize(libraryFunction: f, &l.worklist, &l.handledDeinitTypes, &l.history, c)
      }, only: f)
      isMakingLibrary = false
    }
  }

  /// What a copy of `f` is made from.
  func bodyToSpecialize(_ f: Function) -> Function {
    isMakingLibrary ? library?.before[SwiftObject(f)]?.getAs(Function.self) ?? f : f
  }

  /// Before a copy of `f` is made. What it calls comes first.
  func optimizeLibrary(_ f: Function) {
    if options.isLibrary == nil || !options.optimizesLibrary || !options.isEmbedded || options.preservesDebugInfo || isOptimizingLibrary || isMakingLibrary { return }
    if library == nil {
      let all = soptAllPasses()
      library = SoptLibrary(SoptPipelines.library.compactMap { n in all.first { $0.name == n } })
    }
    let l = library!
    if l.done.contains(SwiftObject(f)) || !isOfLibrary(f) { return }
    let order = libraryCalls(from: f, l)
    nested {
      isOptimizingLibrary = true
      isMandatoryPipeline = false
      for component in order {
        // In a circle nobody comes first: in the order of the names.
        for p in component.count == 1 ? component : component.sorted(by: { $0.getAs(Function.self).name.string < $1.getAs(Function.self).name.string }) {
          let g = p.getAs(Function.self)
          if g.isGeneric && l.keepsCopies {
            let copy = module.makeCopy(of: g)
            soptCopyAttributes(g.bridged.node, to: copy.bridged.node)
            l.before[p] = SwiftObject(copy)
          }
          g.bridged.node.nsilStage = 1
          let c = SoptContext(self, function: g)
          soptEraseAccessMarkers(g, FunctionPassContext(_bridged: c.bridged), keepsDynamic: options.enforcesDynamicExclusivity)
          c.finish()
          runFunctionPasses(l.passes, on: [g])
          l.done.insert(p)
        }
      }
      isOptimizingLibrary = false
    }
  }

  /// The strongly connected components of the calls that `f` reaches, callees first (Tarjan's
  /// algorithm with a stack of its own).
  private func libraryCalls(from f: Function, _ l: SoptLibrary) -> [[SwiftObject]] {
    func callees(_ p: SwiftObject) -> [SwiftObject] {
      var r: [SwiftObject] = []
      for i in p.getAs(Function.self).instructions {
        guard let x = i as? FunctionRefInst else { continue }
        let g = x.referencedFunction, q = SwiftObject(g)
        if q != p, !l.done.contains(q), isOfLibrary(g, isUsedByLibrary: true), !r.contains(q) { r.append(q) }
      }
      return r
    }
    var index: [SwiftObject: Int] = [:], low: [SwiftObject: Int] = [:], isOpen: Set<SwiftObject> = []
    var open: [SwiftObject] = [], result: [[SwiftObject]] = []
    var frames: [(f: SwiftObject, callees: [SwiftObject], next: Int)] = []
    func enter(_ p: SwiftObject) {
      // What it calls is only known after its mandatory passes.
      let f = p.getAs(Function.self)
      prepare(f)
      if !f.isGeneric { specializeInLibrary(f, l) }
      index[p] = index.count
      low[p] = index[p]
      open.append(p)
      isOpen.insert(p)
      frames.append((p, callees(p), 0))
    }
    enter(SwiftObject(f))
    while let top = frames.last {
      if top.next < top.callees.count {
        frames[frames.count - 1].next += 1
        let q = top.callees[top.next]
        if index[q] == nil { enter(q) } else if isOpen.contains(q) { low[top.f] = min(low[top.f]!, index[q]!) }
        continue
      }
      frames.removeLast()
      if let caller = frames.last?.f { low[caller] = min(low[caller]!, low[top.f]!) }
      if low[top.f] == index[top.f] {
        var c: [SwiftObject] = []
        while let p = open.popLast() { isOpen.remove(p); c.append(p); if p == top.f { break } }
        result.append(c)
      }
    }
    return result
  }
}
