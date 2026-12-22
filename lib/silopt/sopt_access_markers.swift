// access-marker-elim (lib/SILOptimizer/Mandatory/AccessMarkerElimination.cpp): the exclusivity of
// accesses has been checked, and the markers would only be in the way: an end_access counts as
// something that writes to memory.

/// A module pass, as upstream: bodies that are loaded later lose their markers, too.
let soptAccessMarkerElimination = ModulePass(name: "access-marker-elim") { (c: ModulePassContext) in
  let manager = BridgedPassContext(c._bridged).manager
  for f in c.functions { if f.isDefinition { c.transform(function: f) { soptEraseAccessMarkers(f, $0, keepsDynamic: manager.options.enforcesDynamicExclusivity) } } }
  manager.accessMarkersAreErased = true
}

func soptEraseAccessMarkers(_ f: Function, _ context: FunctionPassContext, keepsDynamic: Bool) {
  for b in f.blocks {
    // The instructions after the current one may go.
    var next = b.instructions.first
    while let i = next {
      let n = nsilInst(SwiftObject(i))
      switch n.nsilKind {
      case .beginAccessInst, .beginUnpairedAccessInst, .endUnpairedAccessInst:
        // The standard library's builtins mark an access whatever the options are.
        if n.flags[NsilBit.fromBuiltin] || isKept(i, keepsDynamic) { next = i.next; continue }
      default:
        next = i.next
        continue
      }
      if let a = i as? BeginAccessInst {
        for e in Array(a.endAccessInstructions) { context.erase(instruction: e) }
        a.uses.replaceAll(with: a.address, context)
      }
      next = i.next
      context.erase(instruction: i)
    }
  }
}

private func isKept(_ i: Instruction, _ keepsDynamic: Bool) -> Bool {
  switch BeginAccessInst.Enforcement(rawValue: i.bridged.BeginAccessInst_getEnforcement()) {
  case .static, .unsafe: return false
  case .signed, nil: return true
  case .unknown, .dynamic: return keepsDynamic
  }
}
