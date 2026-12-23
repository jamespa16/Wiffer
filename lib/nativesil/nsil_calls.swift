// What becomes of calls: every erased instruction goes through NsilModule.eraseInst.

/// The calls that were erased one by one, not with their block, and the new ones.
public final class NsilCallLog {
  public struct Erased {
    /// Nil: not a call of a known function.
    public var callee: SwiftObject?
    public var caller: SwiftObject
    var location: NsilLocation
  }
  public var erased: [Erased] = []
  /// Where calls were made: a call takes the place of another at the same position.
  var made: [NsilLocation] = []
  /// Where the case of an enum was read.
  var tagsRead: [NsilLocation] = []
  /// Where enums were made.
  var enumsMade: [NsilLocation] = []
  var blocksInErasure = 0
  /// The call that the inliner is putting the body in place of.
  public var inlined: SwiftObject? = nil

  func erase(_ p: SwiftObject, _ n: NsilInstNode) {
    if blocksInErasure > 0 || p == inlined { return }
    let callee = n.nsilOperands?.pointee.value
    let r = callee.flatMap { $0.getAs(NsilValueNode.self).nodeKind == .singleValueInstruction ? $0.getAs(Instruction.self) as? FunctionRefInst : nil }
    erased.append(Erased(callee: r.map { SwiftObject($0.referencedFunction) }, caller: nsilBlock(n.parent!).parent!, location: n.nsilLocation))
  }
}

extension NsilLocation {
  func isSamePlace(as o: NsilLocation) -> Bool { source == o.source && scope == o.scope }
}

extension NsilInstKind {
  var isFullApply: Bool { self == .applyInst || self == .tryApplyInst || self == .beginApplyInst }
}
