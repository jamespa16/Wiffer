// What becomes of calls: every erased instruction goes through NsilModule.eraseInst.

/// The calls that were erased one by one, not with their block, and the new ones.
public final class NsilCallLog {
  public struct Erased {
    /// Nil: not a call of a known function.
    public var callee: SwiftObject?
    public var caller: SwiftObject
    /// Of the call's result.
    var type: UnsafeMutableRawPointer?
    var location: NsilLocation
  }
  public var erased: [Erased] = []
  /// Where calls were made: a call takes the place of another at the same position.
  var made: [NsilLocation] = []
  /// Where the case of an enum was read.
  var tagsRead: [NsilLocation] = []
  /// Where enums were made, and their types.
  var enumsMade: [(place: NsilLocation, type: UnsafeMutableRawPointer?)] = []
  var blocksInErasure = 0
  /// The call that the inliner is putting the body in place of.
  public var inlined: SwiftObject? = nil

  func erase(_ p: SwiftObject, _ n: NsilInstNode) {
    if blocksInErasure > 0 || p == inlined { return }
    let callee = n.nsilOperands?.pointee.value
    let r = callee.flatMap { $0.getAs(NsilValueNode.self).nodeKind == .singleValueInstruction ? $0.getAs(Instruction.self) as? FunctionRefInst : nil }
    erased.append(Erased(callee: r.map { SwiftObject($0.referencedFunction) }, caller: nsilBlock(n.parent!).parent!, type: n.nsilValueType.opaqueValue, location: n.nsilLocation))
  }

  /// Both cases that a comparison reads instead of the call. They count for one call only.
  public func takesTags(of e: Erased) -> Bool {
    guard let a = tagsRead.firstIndex(where: { $0.isSamePlace(as: e.location) }),
          let b = tagsRead[(a + 1)...].firstIndex(where: { $0.isSamePlace(as: e.location) }) else { return false }
    tagsRead.remove(at: b)
    tagsRead.remove(at: a)
    return true
  }
  /// An enum in place of the call and of its type. It counts for one call only.
  public func takesEnum(of e: Erased) -> Bool {
    guard let k = enumsMade.firstIndex(where: { $0.type == e.type && $0.place.isSamePlace(as: e.location) }) else { return false }
    enumsMade.remove(at: k)
    return true
  }
}

extension NsilLocation {
  func isSamePlace(as o: NsilLocation) -> Bool { source == o.source && scope == o.scope }
}

extension NsilInstKind {
  var isFullApply: Bool { self == .applyInst || self == .tryApplyInst || self == .beginApplyInst }
}
