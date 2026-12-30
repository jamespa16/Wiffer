// swiftc's pipelines for Embedded Swift (lib/SILOptimizer/PassManager/PassPipeline.cpp),
// with all passes that upstream names. Most of the big ones are C++ there and not in
// this library; `SoptPassManager.run(pipelines:)` skips them and says which.
// Left out: what only non-Embedded code or a debugging option adds.

public struct SoptPipeline {
  public let name: String
  public let passes: [String]

  init(_ name: String, _ passes: [StaticString]...) {
    self.name = name
    var r: [String] = []
    for p in passes { for n in p { r.append(String(BridgedStringRef(n))) } }
    self.passes = r
  }
}

public enum SoptPipelines {
  /// The module is canonical SIL after it.
  static let mandatory = "Mandatory Diagnostic Passes + Enabling Optimization Passes"
  /// After SILGen: raw SIL to canonical SIL (getDiagnosticPassPipeline).
  public static func diagnostic(optimizing: Bool) -> [SoptPipeline] {
    var p = [
      SoptPipeline("SILGen Passes", ["silgen-cleanup", "lifetime-dependence-insertion", "lifetime-dependence-scope-fixup"]),
      SoptPipeline(mandatory, [
        "mark-never-written-mutable-closure-boxes-as-immutable", "diagnose-invalid-escaping-captures",
        "sil-reference-binding-transform", "nested-semantic-function-check", "capture-promotion",
        "access-enforcement-selection", "mandatory-allocbox-to-stack", "diagnose-static-exclusivity", "noreturn-folding",
        "boolean-literal-folding", "definite-init", "let-property-lowering", "raw-sil-inst-lowering", "address-lowering",
        "sil-diagnostic-dead-function-elim", "flow-isolation", "send-non-sendable",
        "region-analysis-invalidation-transform", "lower-tuple-addr-constructor", "differentiation",
        "closure-lifetime-fixup", "sil-move-only-checker", "implicit-destroy-checker",
        "sil-consume-operator-copyable-addresses-checker", "sil-consume-operator-copyable-values-checker",
        "lifetime-dependence-diagnostics", "sil-move-only-type-eliminator",
      ], optimizing ? ["destroy-addr-hoisting"] : [], [
        "mandatory-inlining", "mandatory-linker", "mandatory-redundant-load-elimination", "os-log-optimization",
        "diagnostic-constant-propagation", "mandatory-dead-object-elimination", "optimize-hop-to-executor",
        "diagnose-unreachable", "diagnose-infinite-recursion", "yield-once-check", "dataflow-diagnostics",
      ], optimizing ? ["diagnose-lifetime-issues"] : [], [
        "onone-simplification", "embedded-exported-prespecializer", "mandatory-performance-optimizations",
        "onone-simplification", "initialize-static-globals", "embedded-witness-call-specialization",
        "mandatory-destroy-hoisting", "sil-deadfuncelim", "diagnose-unknown-const-values", "embedded-swift-diagnostics",
        "performance-diagnostics", "inline-always-inlining",
      ]),
    ]
    if !optimizing { p.append(contentsOf: onone) }
    return p
  }

  private static var onone: [SoptPipeline] {
    [
      SoptPipeline("Non-Diagnostic Mandatory Optimizations", ["for-each-loop-unroll", "mandatory-arc-opts", "onone-prespecializer", "cmo"]),
      SoptPipeline("Serialization", ["serialize-sil", "sil-moved-async-var-dbginfo-propagator", "mandatory-temp-rvalue-elimination",
        "mandatory-temp-lvalue-elimination", "kill-invalid-debug-values", "ownership-model-eliminator"]),
      SoptPipeline("Rest of Onone", ["function-stack-protection", "late-onone-simplification", "late-deadfuncelim",
        "cleanup-debug-steps", "sil-debuginfo-gen"]),
    ]
  }

  private enum Level { case high, mid, low }
  private static var simplifyAndCombine: [StaticString] {
    ["simplify-cfg", "condition-forwarding", "sil-combine", "cond-fail-optimization", "simplify-cfg"]
  }
  private static var arc: [StaticString] { ["copy-propagation", "semantic-arc-opts", "copy-to-borrow-optimization"] }
  private static func functionPasses(_ l: Level) -> [StaticString] {
    var r: [StaticString] = ["allocbox-to-stack", "destroy-addr-hoisting", "dce", "temp-lvalue-elimination", "lower-aggregate-instrs",
                             l == .high ? "early-sroa" : "sroa", "dead-object-elimination", "performance-constant-propagation"]
    r += simplifyAndCombine
    if l == .mid {
      r += ["loop-invariant-code-motion", "array-count-propagation", "bcopts", "dce", "cowarray-opt", "dce", "array-property-opt",
            "string-optimization"]
    }
    r += ["devirtualizer", "arc-sequence-opts", "deinit-devirtualizer", "destroy-hoisting"]
    r += arc
    r.append(l == .high ? "early-inline" : "inline")
    r += arc
    r += ["pack-type-elimination", "dead-object-elimination", "performance-constant-propagation", "jumpthread-simplify-cfg",
          "phi-expansion", "sil-combine", "simplify-cfg", "merge-borrow-scopes", "common-subexpression-elimination",
          l == .high ? "early-redundant-load-elimination" : "redundant-load-elimination", "semantic-arc-opts",
          "copy-to-borrow-optimization", "copy-sinking", "cow-opts", "performance-constant-propagation", "redundant-phi-elimination",
          "common-subexpression-elimination", "dce", "dead-debug-variable-elimination", "dead-access-scope-elimination",
          "early-codemotion", "release-hoisting", "arc-sequence-opts", "temp-rvalue-elimination", "simplify-cfg",
          l == .low ? "late-codemotion" : "early-codemotion", "retain-sinking", "retain-sinking", "release-hoisting",
          "arc-sequence-opts", "destroy-hoisting"]
    r += arc
    return r
  }
  private static var effects: [StaticString] { ["compute-escape-effects", "compute-side-effects"] }

  /// Canonical SIL to what IRGen gets (getPerformancePassPipeline). The passes up to
  /// "ownership-model-eliminator" run on ownership SSA, the ones after it on lowered SIL.
  public static func performance() -> [SoptPipeline] {
    [
      SoptPipeline("PrepareOptimizationPasses", ["for-each-loop-unroll", "simplification", "access-marker-elim"]),
      SoptPipeline("EarlyModulePasses", ["sil-deadfuncelim", "temp-rvalue-elimination", "compute-side-effects"], arc,
        ["differentiability-witness-devirtualizer", "performance-linker", "temp-rvalue-elimination", "outliner"]),
      SoptPipeline("HighLevel,Function+EarlyLoopOpt", ["objc-bridging-opt"], functionPasses(.high),
        ["lower-aggregate-instrs", "sil-combine", "early-sroa", "dead-object-elimination", "dce", "sil-combine"], simplifyAndCombine,
        ["loop-rotate", "dce", "high-level-common-subexpression-elimination", "sil-combine", "simplify-cfg",
         "access-enforcement-release", "access-enforcement-opts", "loop-invariant-code-motion", "simplify-cfg",
         "access-enforcement-release", "access-enforcement-opts", "array-count-propagation", "sil-combine", "loop-unroll",
         "simplify-cfg", "performance-constant-propagation", "simplify-cfg", "bcopts", "dce", "cowarray-opt", "dce",
         "array-property-opt", "string-optimization"], effects),
      SoptPipeline("HighLevel,Module+StackPromote", ["sil-deadfuncelim", "performance-linker", "dead-object-elimination",
        "global-property-opt"], effects, ["stack-promotion", "let-properties-opt"], arc,
        ["cmo", "conformance-check-optimization", "serialize-sil"]),
      SoptPipeline("MidLevel,Function", functionPasses(.mid),
        ["dead-arg-signature-opt", "loop-invariant-code-motion", "loop-invariant-code-motion", "loop-unroll"]),
      SoptPipeline("ClosureSpecialize", ["sil-deadfuncelim", "read-only-global-variables", "dead-store-elimination",
        "dead-object-elimination", "simplify-cfg", "sil-combine", "performance-constant-propagation", "simplify-cfg", "simplification",
        "initialize-static-globals"], effects, ["let-properties-opt", "constant-capture-propagation", "sil-combine",
        "closure-specialization", "dead-debug-variable-elimination", "stack-promotion"], simplifyAndCombine, effects,
        ["kill-invalid-debug-values", "ownership-model-eliminator"]),
      SoptPipeline("LowLevelPrepare", ["redundant-load-elimination", "dead-store-elimination"]),
      SoptPipeline("LowLevel,Function", ["class-destroy-devirtualizer", "release-devirtualizer"], functionPasses(.low),
        ["named-return-value-optimization", "deadobject-elim", "object-outliner", "dead-store-elimination", "dce", "simplification",
         "initialize-static-globals", "deadobject-elim", "function-signature-opts"], effects),
      SoptPipeline("LateLoopOpt", ["late-deadfuncelim", "code-sinking", "access-enforcement-release", "access-enforcement-opts",
        "loop-invariant-code-motion", "cow-opts", "simplify-cfg", "access-enforcement-release", "access-enforcement-opts"], effects,
        ["stack-promotion", "remove-redundant-overflow-checks", "merge-cond_fails", "dce", "sil-combine", "simplify-cfg",
         "dead-debug-variable-elimination", "strip-object-headers", "late-release-hoisting", "optimize-hop-to-executor",
         "access-enforcement-release", "access-enforcement-opts", "access-enforcement-wmo", "access-enforcement-dom",
         "loop-invariant-code-motion", "embedded-witness-call-specialization", "stack-protection"]),
      SoptPipeline("SIL Debug Info Generator", ["sil-debuginfo-gen"]),
    ]
  }

  /// For a function of the standard library: what its own build has done by "serialize-sil", as far
  /// as these are passes on one function (sopt_library.swift).
  static var library: [String] {
    var r: [String] = []
    for p in performance().prefix(4) { r += p.passes }
    return r.filter { !["access-marker-elim", "sil-deadfuncelim", "serialize-sil"].contains($0) }
  }

  /// Just before IRGen (getLoweringPassPipeline and getIRGenPreparePassPipeline).
  public static func lowering() -> [SoptPipeline] {
    [SoptPipeline("Lowering", ["sil-thunk-lowering", "lower-hop-to-actor", "kill-invalid-debug-values", "ownership-model-eliminator",
       "preserve-always-emit-conformance-metadata", "irgen-prepare"]),
     SoptPipeline("IRGen Preparation", ["alloc-stack-hoisting", "loadable-address"])]
  }
}

/// Passes that do nothing in a function without ownership SSA, by a check at their start
/// or because what they look for only exists there.
let soptOwnershipPasses: [StaticString] = [
  "allocbox-to-stack", "mandatory-allocbox-to-stack", "autodiff-closure-specialization", "class-destroy-devirtualizer",
  "closure-specialization", "constant-capture-propagation", "copy-sinking", "copy-to-borrow-optimization",
  "dead-object-elimination", "mandatory-dead-object-elimination", "deinit-devirtualizer", "destroy-hoisting",
  "mandatory-destroy-hoisting", "implicit-destroy-checker", "kill-invalid-debug-values", "lifetime-resolution",
  "lifetime-resolution-diagnose", "merge-borrow-scopes", "objc-bridging-opt", "pack-specialization", "remove-silgen-lifetimes",
  "trivial-ownership-elimination",
]
/// Passes that only find something once ownership is lowered to retains and releases.
let soptLoweredPasses: [StaticString] = ["release-devirtualizer"]

extension SoptPassManager {
  /// Runs what is here of the pipelines; returns the names of the passes that are not.
  public func run(pipelines: [SoptPipeline]) -> [String] {
    let all = soptAllPasses()
    var missing: [String] = []
    for p in pipelines {
      var passes: [SoptPass] = []
      for n in p.passes {
        if let x = all.first(where: { $0.name == n }) { passes.append(x) } else if !missing.contains(n) { missing.append(n) }
      }
      isMandatoryPipeline = module.stage == .Raw || !module.optimizes
      run(passes)
      isMandatoryPipeline = false
      // What runSILDiagnosticPasses does at its end.
      if p.name == SoptPipelines.mandatory && module.stage == .Raw {
        module.stage = .Canonical
        for f in module.functions where f.bridged.node.nsilStage == 0 { f.bridged.node.nsilStage = 1 }
      }
    }
    return missing
  }
}
