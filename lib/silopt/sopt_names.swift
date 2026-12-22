// What `String(describing:)` and `\(x)` give for upstream's enums where a test's output
// shows them. Embedded Swift doesn't keep case names.

extension InstructionRange.PathOverlap {
  var soptName: String {
    switch self {
    case .containsPath: return "containsPath"
    case .containsBegin: return "containsBegin"
    case .containsEnd: return "containsEnd"
    case .overlappedByPath: return "overlappedByPath"
    case .disjoint: return "disjoint"
    }
  }
}

extension IsFullyAssigned {
  var soptName: String {
    switch self {
    case .no: return "no"
    case .lifetime: return "lifetime"
    case .value: return "value"
    }
  }
}
