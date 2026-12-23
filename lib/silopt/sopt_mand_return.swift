// "dataflow-diagnostics", of which only the missing `return` is here
// (lib/SILOptimizer/Mandatory/DataflowDiagnostics.cpp). SILGen ends a body with `unreachable` if
// the function should have returned a value. Once constant conditions are folded and what can't be
// reached is gone, such an instruction means that there is a way to the end.

let soptMissingReturn = FunctionPass(name: "dataflow-diagnostics") { (f: Function, c: FunctionPassContext) in
  if f.wasDeserializedCanonical { return }
  for b in f.blocks {
    // What came with an inlined function has been reported there.
    guard let u = b.terminator as? UnreachableInst, u.location.bridged.location.kind != .inlined,
          let node = f.soptSourceNode(u.location), node.kind == .functionEnd else { continue }
    let isNever = f.convention.formalResults.contains { $0.type.rawType.bridged.isStructurallyUninhabited() }
    if node.text.isEmpty { f.soptDiagnose(isNever ? .missing_never_call_closure : .missing_return_closure, ["'\(node.type)'"], at: u.location) }
    else { f.soptDiagnose(isNever ? .missing_never_call_decl : .missing_return_decl, ["'\(node.type)'", node.text], at: u.location) }
  }
}
