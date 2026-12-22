// What needs swiftc's generic specialiser (Generics.cpp, 3,700 lines) or its key path
// projector. Neither is here yet: the passes that ask are told that nothing can be done,
// which they have to cope with anyway, for example for a function without a body.

extension BridgedPassContext {
  public func tryOptimizeKeypath(_ apply: BridgedInstruction) -> Bool { false }

  public func specializeFunction(_ function: BridgedFunction, _ substitutions: BridgedSubstitutionMap,
                                 _ convertIndirectToDirect: Bool, _ isMandatory: Bool) -> OptionalBridgedFunction {
    OptionalBridgedFunction(obj: nil)
  }
  public func specializeClassMethodInst(_ cm: BridgedInstruction) -> Bool { false }
  public func specializeWitnessMethodInst(_ wm: BridgedInstruction) -> Bool { false }
  public func specializeKeyPathInst(_ kpi: BridgedInstruction) -> Bool { false }
  public func specializeAppliesInFunction(_ function: BridgedFunction, _ isMandatory: Bool) -> Bool { false }
}

/// Passes that upstream has in C++ and that are here in Swift.
func soptNativePasses() -> [SoptPass] { [SoptPass(soptOwnershipModelEliminator)] }
