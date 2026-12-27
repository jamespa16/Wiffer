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
    /// The arguments of a call that goes through a key path, or that checks an array's index.
    public var arguments: [SwiftObject] = []
    var asksForOffset = false
    /// Of a call of a class's method: which one, and with what.
    public var method: BridgedDeclRef? = nil
    public var methodArguments: [SwiftObject] = []
  }
  public var erased: [Erased] = []
  /// Where calls were made: a call takes the place of another at the same position.
  var made: [NsilLocation] = []
  /// Where the case of an enum was read.
  var tagsRead: [NsilLocation] = []
  /// Where enums were made, and their types.
  var enumsMade: [(place: NsilLocation, type: UnsafeMutableRawPointer?)] = []
  /// Where memory was copied, from and to what.
  var copiesMade: [(place: NsilLocation, from: SwiftObject, to: SwiftObject)] = []
  var blocksInErasure = 0
  /// The call that the inliner is putting the body in place of.
  public var inlined: SwiftObject? = nil

  func erase(_ p: SwiftObject, _ n: NsilInstNode) {
    if blocksInErasure > 0 || p == inlined { return }
    let callee = n.nsilOperands?.pointee.value
    let i = callee.flatMap { $0.getAs(NsilValueNode.self).nodeKind == .singleValueInstruction ? $0.getAs(Instruction.self) : nil }
    let r = i as? FunctionRefInst
    var e = Erased(callee: r.map { SwiftObject($0.referencedFunction) }, caller: nsilBlock(n.parent!).parent!, type: n.nsilValueType.opaqueValue, location: n.nsilLocation)
    if let r, NsilCallLog.setsThroughKeyPath(r.referencedFunction) != nil || NsilCallLog.isIndexCheck(r.referencedFunction) { e.arguments = (1 ..< Int(n.numOperands)).compactMap { (n.nsilOperands! + $0).pointee.value } }
    if let m = i as? ClassMethodInst {
      e.asksForOffset = NsilCallLog.isInlineOffset(m)
      e.method = m.member.bridged
      e.methodArguments = (1 ..< Int(n.numOperands)).compactMap { (n.nsilOperands! + $0).pointee.value }
    }
    erased.append(e)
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
  /// The copy of the value that a call would have got or set through a key path: from or to the
  /// same memory. It counts for one call only.
  public func takesCopy(of e: Erased) -> Bool {
    guard let f = e.callee?.getAs(Function.self), let sets = NsilCallLog.setsThroughKeyPath(f), e.arguments.count == 3,
          let k = copiesMade.firstIndex(where: { (sets ? $0.from == e.arguments[2] : $0.to == e.arguments[0]) && $0.place.isSamePlace(as: e.location) })
    else { return false }
    copiesMade.remove(at: k)
    return true
  }

  /// A check of an array's index, which comes first.
  public static func isIndexCheck(_ f: Function) -> Bool {
    f.hasSemanticsAttribute("array.check_index") || f.hasSemanticsAttribute("array.check_subscript")
  }

  /// The functions of the runtime that take a key path. Nil: it's another function.
  static func setsThroughKeyPath(_ f: Function) -> Bool? {
    switch f.name {
    case "swift_getAtKeyPath": return false
    case "swift_setAtWritableKeyPath", "swift_setAtReferenceWritableKeyPath": return true
    default: return nil
    }
  }
  /// `AnyKeyPath._storedInlineOffset`, whose result is known for a key path that is written down.
  static func isInlineOffset(_ m: ClassMethodInst) -> Bool {
    let d = m.member.bridged.decl
    return d is AccessorDecl && StringRef(bridged: d.nsilName) == "_storedInlineOffset" && StringRef(bridged: d.nsilAccessorKind) == "getter"
  }
}

extension NsilLocation {
  func isSamePlace(as o: NsilLocation) -> Bool { source == o.source && scope == o.scope }
}

extension NsilInstKind {
  var isFullApply: Bool { self == .applyInst || self == .tryApplyInst || self == .beginApplyInst }
}
