// bcopts (lib/SILOptimizer/LoopTransforms/BoundsCheckOpts.cpp): checks of array indices that an
// earlier one covers go. In an innermost loop that counts from `start` to `end`, a check of the
// counter becomes one check of the first and one of the last value in front of the loop, or none
// at all if the loop counts from 0 to the array's count.
//
// A check that goes wrongly is an access out of bounds. Where upstream's reasoning has gaps, this
// asks for more:
// - `start` < `end` has to be known before a check of the counter goes or moves. Upstream is
//   content with `start` <= `end`, or with a checked increment.
// - The test that ends the loop has to be made in every round.
// - An index `counter + offset` needs a checked addition: the values between the first and the
//   last one are only in bounds if they don't wrap around.
// - An array in a field is as unsafe as everything else in its variable.
// - A check doesn't move within a block: LLVM can then combine checks, our back end can't.

let soptBoundsChecks = FunctionPass(name: "bcopts") { (f: Function, c: FunctionPassContext) in
  var hasChecks = false
  for i in f.instructions where SoptArrayCall(i)?.isCheck ?? false || SoptStorageCheck(i) != nil { hasChecks = true; break }
  // The comparisons of a counter are worth a look without any too.
  var next = Array(c.loopTree.loops)
  if !hasChecks && next.isEmpty { return }
  var pass = SoptBoundsChecks(f, c)
  if hasChecks { for b in f.blocks { pass.removeRedundant(in: b) } }
  while let l = next.popLast() {
    if l.innerLoops.isEmpty { pass.optimize(l, hasChecks) } else { next += Array(l.innerLoops) }
  }
}

extension SoptArrayCall {
  var isCheck: Bool { kind == .checkSubscript || kind == .checkIndex }
  var index: Value { apply.arguments[0] }
  var selfValue: Value { selfOperand.value }
}

/// A check of a Span or an InlineArray. Its storage can't change.
private struct SoptStorageCheck {
  enum Kind: Int { case index, range, rangeOffset }
  let apply: ApplyInst
  let kind: Kind

  init?(_ i: Instruction) {
    guard let a = i as? ApplyInst, let f = a.referencedFunction, f.bridged.node.nsilType.node.function!.hasSelf else { return nil }
    if f.hasSemanticsAttribute("fixed_storage.check_index") { kind = .index }
    else if f.hasSemanticsAttribute("fixed_storage.check_range") { kind = .range }
    else if f.hasSemanticsAttribute("fixed_storage.check_range_offset") { kind = .rangeOffset }
    else { return nil }
    apply = a
    if a.arguments.count != (kind == .index ? 2 : 3) || !a.uses.isEmpty { return nil }
    let s = selfValue
    if s.type.isAddress {
      guard let argument = soptWithoutProjections(s) as? FunctionArgument, argument.convention == .indirectInGuaranteed else { return nil }
    }
  }
  var selfValue: Value { apply.arguments[apply.arguments.count - 1] }
  /// How many of the first arguments follow the counter.
  var boundCount: Int { kind == .range ? 2 : 1 }
}

private func soptWithoutProjections(_ v: Value) -> Value {
  var x = v
  while true {
    switch x {
    case let s as StructElementAddrInst: x = s.struct
    case let t as TupleElementAddrInst: x = t.tuple
    case let s as StructExtractInst: x = s.struct
    case let t as TupleExtractInst: x = t.tuple
    default: return x
    }
  }
}

/// The same value, or the same number.
private func soptIsSame(_ a: Value, _ b: Value) -> Bool {
  if a == b { return true }
  guard let x = a as? IntegerLiteralInst, let y = b as? IntegerLiteralInst, x.type == y.type, let n = x.value else { return false }
  return n == y.value
}

/// The builtin with two results of which `v` is number `field`.
private func soptTupleSource(_ v: Value, _ field: Int) -> BuiltinInst? {
  if let t = v as? TupleExtractInst { return t.fieldIndex == field ? t.tuple as? BuiltinInst : nil }
  if let r = v as? MultipleValueInstructionResult, r.index == field, let d = r.parentInstruction as? DestructureTupleInst { return d.tuple as? BuiltinInst }
  return nil
}
private func soptResults(_ b: BuiltinInst, _ field: Int) -> [Value] {
  var r: [Value] = []
  for u in b.uses {
    if let t = u.instruction as? TupleExtractInst, t.fieldIndex == field { r.append(t) }
    if let d = u.instruction as? DestructureTupleInst { r.append(d.results[field]) }
  }
  return r
}
/// The other operand of a checked signed addition of 1.
private func soptPlusOne(_ b: BuiltinInst) -> Value? {
  if b.id != .SAddOver { return nil }
  if (b.arguments[1] as? IntegerLiteralInst)?.value == 1 { return b.arguments[0] }
  return (b.arguments[0] as? IntegerLiteralInst)?.value == 1 ? b.arguments[1] : nil
}

/// How two signed numbers may compare: a set of <, = and >.
private struct SoptOrder: Equatable {
  var bits: UInt8
  static var less: SoptOrder { SoptOrder(bits: 1) }
  static var equal: SoptOrder { SoptOrder(bits: 2) }
  static var greater: SoptOrder { SoptOrder(bits: 4) }
  static var any: SoptOrder { SoptOrder(bits: 7) }
  static func | (a: SoptOrder, b: SoptOrder) -> SoptOrder { SoptOrder(bits: a.bits | b.bits) }
  static func & (a: SoptOrder, b: SoptOrder) -> SoptOrder { SoptOrder(bits: a.bits & b.bits) }
  var inverted: SoptOrder { SoptOrder(bits: 7 & ~bits) }
  /// For the operands the other way around.
  var swapped: SoptOrder { SoptOrder(bits: bits & 2 | (bits & 1) << 2 | bits >> 2) }
  func isPart(of o: SoptOrder) -> Bool { bits & ~o.bits == 0 }

  /// For which orders a comparison is true. Nil: not a signed comparison.
  init?(_ b: BuiltinInst) {
    if b.arguments.count != 2 { return nil }
    switch b.id {
    case .ICMP_EQ: bits = 2
    case .ICMP_NE: bits = 5
    case .ICMP_SLT: bits = 1
    case .ICMP_SLE: bits = 3
    case .ICMP_SGT: bits = 4
    case .ICMP_SGE: bits = 6
    default: return nil
    }
  }
  init(bits: UInt8) { self.bits = bits }
}

private struct SoptBoundsChecks {
  private let function: Function
  private let context: FunctionPassContext
  private let dominators: DominatorTree
  private var identity: SoptRCIdentity
  /// Arrays whose elements do nothing when they are destroyed: the values, and the addresses
  /// they are loaded from.
  private var harmless: Set<ObjectIdentifier> = []

  init(_ f: Function, _ c: FunctionPassContext) {
    function = f
    context = c
    dominators = c.dominatorTree
    identity = SoptRCIdentity(f, c)
    for i in f.instructions {
      guard let a = SoptArrayCall(i), a.apply.referencedFunction!.bridged.node.nsilType.node.function!.hasSelf else { continue }
      let r = root(a.selfValue)
      if !isHarmless(r.type) { continue }
      harmless.insert(ObjectIdentifier(r))
      harmless.insert(ObjectIdentifier(place(r)))
    }
  }

  // MARK: Arrays

  private mutating func root(_ v: Value) -> Value {
    var x = v
    while true {
      x = identity.root(of: x)
      switch x {
      case let c as CopyValueInst: x = c.fromValue
      case let b as BeginBorrowInst: x = b.borrowedValue
      default: return x
      }
    }
  }
  /// Where an array is loaded from; the array itself if it isn't loaded.
  private func place(_ v: Value) -> Value {
    var x = v
    while let c = x as? CopyValueInst { x = c.fromValue }
    if let l = x as? LoadInst { return l.address }
    if let l = x as? LoadBorrowInst { return l.address }
    return v
  }

  /// DestructorAnalysis: destroying a value of this type runs no unknown code.
  private func isHarmless(_ t: Type) -> Bool {
    var work = [t.objectType], seen: Set<Type> = []
    while let t = work.popLast() {
      if !seen.insert(t).inserted || t.isTrivial(in: function) { continue }
      if seen.count > 100 { return false }
      if t.isTuple { work += Array(t.tupleElements).map { $0.objectType }; continue }
      guard t.isStruct, let d = t.nominal else { return false }
      let ast = context._bridged.native.module.ast
      if [ast.stdlibStruct("Array"), ast.stdlibStruct("ContiguousArray"), ast.stdlibStruct("ArraySlice")].contains(where: { $0 == d }) {
        for x in t.rawType.genericArgumentsOfNominalType { work.append(x.canonical.loweredType(in: function, maximallyAbstracted: true)) }
        continue
      }
      guard let fields = t.getNominalFields(in: function), d.valueTypeDestructor == nil else { return false }
      work += Array(fields).map { $0.objectType }
    }
    return true
  }

  /// The arrays in memory whose size may have changed.
  private struct Changed {
    var all = false
    var variables: Set<ObjectIdentifier> = []
    func contains(_ v: Value) -> Bool { all || variables.contains(ObjectIdentifier(soptWithoutProjections(v))) }
  }

  /// ABCAnalysis and mayChangeArraySize.
  private mutating func note(_ i: Instruction, _ changed: inout Changed) {
    if changed.all { return }
    func isVariable(_ v: Value) -> Bool {
      switch soptWithoutProjections(v) {
      case is FunctionArgument, is AllocStackInst, is AllocRefInstBase, is AllocBoxInst: return true
      default: return false
      }
    }
    switch i {
    case is StrongRetainInst, is RetainValueInst, is CopyValueInst, is CondFailInst, is DeallocStackInst, is AllocStackInst,
         is AllocRefInstBase, is AllocBoxInst, is LoadInst, is LoadBorrowInst, is BeginBorrowInst, is EndBorrowInst, is DebugValueInst: return
    case is StrongReleaseInst, is ReleaseValueInst, is DestroyValueInst:
      let r = root(i.operands[0].value)
      if !harmless.contains(ObjectIdentifier(r)) && !harmless.contains(ObjectIdentifier(place(r))) { changed.all = true }
      return
    case let s as StoreInst:
      if s.storeOwnership == .assign || !isElement(s.destination) { changed.all = true }
      return
    default: break
    }
    if let a = SoptArrayCall(i) {
      if a.kind.rawValue >= ArrayCallKind.arrayInit.rawValue { changed.all = true; return }
      let isRead = a.kind.rawValue < ArrayCallKind.mutateUnknown.rawValue
      let v = isRead && a.kind.rawValue < ArrayCallKind.makeMutable.rawValue ? place(a.selfValue) : a.selfValue
      if !isVariable(v) { changed.all = true } else if !isRead { changed.variables.insert(ObjectIdentifier(soptWithoutProjections(v))) }
      return
    }
    if SoptStorageCheck(i) != nil { return }
    if i.mayHaveSideEffects || i.mayRelease { changed.all = true }
  }

  /// isAddressOfArrayElement: a store there leaves the array as big as it was.
  private func isElement(_ address: Value) -> Bool {
    func base(_ v: Value) -> Value {
      var x = v
      while true {
        switch x {
        case let s as StructElementAddrInst: x = s.struct
        case let t as TupleElementAddrInst: x = t.tuple
        case let i as IndexAddrInst: x = i.base
        default: return x
        }
      }
    }
    var x = base(address)
    if let m = x as? MarkDependenceInst { x = base(m.value) }
    if let p = x as? PointerToAddressInst, let s = p.pointer as? StructExtractInst, let i = s.struct.definingInstruction,
       SoptArrayCall(i)?.kind == .getElementAddress { return true }
    return x is RefTailAddrInst
  }

  // MARK: What an earlier check covers

  private struct Key: Hashable {
    let array: ObjectIdentifier
    let kind: Int
    let first: ObjectIdentifier
    let second: ObjectIdentifier?
    init(_ a: Value, _ c: SoptArrayCall) {
      array = ObjectIdentifier(a); kind = c.kind.rawValue; first = ObjectIdentifier(c.index); second = nil
    }
    init(_ c: SoptStorageCheck) {
      array = ObjectIdentifier(c.selfValue)
      kind = -1 - c.kind.rawValue
      first = ObjectIdentifier(c.apply.arguments[0])
      second = c.kind == .index ? nil : ObjectIdentifier(c.apply.arguments[1])
    }
  }

  mutating func removeRedundant(in block: BasicBlock) {
    var seen: Set<Key> = [], seenStorage: Set<Key> = [], changed = Changed()
    for i in block.instructions {
      if let s = SoptStorageCheck(i) {
        if !seenStorage.insert(Key(s)).inserted { context.erase(instruction: i) }
        continue
      }
      note(i, &changed)
      if changed.all {
        seen = []
        changed = Changed()
        continue
      }
      guard let a = SoptArrayCall(i), a.isCheck else { continue }
      let array = place(a.selfValue)
      if changed.contains(array) { continue }
      if !seen.insert(Key(array, a)).inserted { a.remove(context) }
    }
  }

  /// The loop's blocks as a walk through the dominator tree, with an end for each.
  private func walk(_ loop: Loop) -> [(block: BasicBlock, isEnd: Bool)] {
    var r: [(block: BasicBlock, isEnd: Bool)] = [], work = [(block: loop.header, isEnd: false)]
    while let (b, isEnd) = work.popLast() {
      r.append((b, isEnd))
      if isEnd { continue }
      work.append((b, true))
      for x in dominators.getChildren(of: b) where loop.contains(block: x) { work.append((x, false)) }
    }
    return r
  }

  private func removeRedundant(in blocks: [(block: BasicBlock, isEnd: Bool)], _ changed: Changed) {
    var seen: Set<Key> = [], here: [[Key]] = []
    for (b, isEnd) in blocks {
      if isEnd { for k in here.removeLast() { seen.remove(k) }; continue }
      var new: [Key] = []
      for i in b.instructions {
        if let s = SoptStorageCheck(i) {
          let k = Key(s)
          if seen.insert(k).inserted { new.append(k) } else { context.erase(instruction: i) }
        } else if let a = SoptArrayCall(i), a.isCheck {
          let array = place(a.selfValue)
          if changed.contains(array) { continue }
          let k = Key(array, a)
          if seen.insert(k).inserted { new.append(k) } else { a.remove(context) }
        }
      }
      here.append(new)
    }
  }

  // MARK: Loops

  mutating func optimize(_ loop: Loop, _ hasChecks: Bool) {
    guard let preheader = loop.preheader, preheader.terminator is BranchInst else { return }
    let counters = self.counters(loop, preheader)
    if !hasChecks { return }
    var changed = Changed()
    for b in loop.loopBlocks { for i in b.instructions { note(i, &changed) } }
    let blocks = walk(loop)
    removeRedundant(in: blocks, changed)
    let exiting = loop.exitingBlocks.singleElement
    for (b, isEnd) in blocks where !isEnd {
      // Only then is what the block does done in every round, up to the last.
      let isAlwaysDone = exiting.map { b.dominates($0, dominators) } ?? false
      for i in b.instructions {
        if let s = SoptStorageCheck(i) { hoist(s, isAlwaysDone, counters, preheader) }
        else if let a = SoptArrayCall(i), a.isCheck { hoist(a, isAlwaysDone, counters, preheader, changed) }
      }
    }
  }

  private func isAvailable(_ v: Value, _ b: BasicBlock) -> Bool { !(v is Undef) && v.parentBlock.dominates(b, dominators) }

  /// An index is a struct around a number.
  private func makeAvailable(_ v: Value, _ b: BasicBlock) -> Bool {
    if isAvailable(v, b) { return true }
    guard let s = v as? StructInst, s.operands.allSatisfy({ isAvailable($0.value, b) }), s.type.isTrivial(in: function) else { return false }
    s.move(before: b.terminator, context)
    return true
  }

  /// A counter in a loop's header: start, start + 1, ... end - 1. `start` < `end` is known.
  private final class Counter {
    let value: Argument
    let next: BuiltinInst
    let start: Value
    let end: Value
    init(_ v: Argument, _ n: BuiltinInst, _ s: Value, _ e: Value) { value = v; next = n; start = s; end = e }
  }

  /// InductionAnalysis, and what findAndOptimizeInductionVariables does with it.
  private func counters(_ loop: Loop, _ preheader: BasicBlock) -> [Counter] {
    let header = loop.header
    guard let latch = header.predecessors.filter({ loop.contains(block: $0) }).singleElement, let back = latch.terminator as? BranchInst,
          let test = latch.singlePredecessor, loop.contains(block: test), let exit = test.terminator as? CondBranchInst,
          !loop.contains(block: exit.trueBlock), exit.falseBlock == latch,
          let compare = exit.condition as? BuiltinInst, compare.id == .ICMP_EQ else { return [] }
    let isOnlyExit = loop.exitingBlocks.singleElement != nil
    var r: [Counter] = []
    for a in header.arguments {
      guard let next = soptTupleSource(back.operands[a.index].value, 0), let v = soptPlusOne(next), v == a else { continue }
      let end: Value
      if soptTupleSource(compare.arguments[0], 0) == next { end = compare.arguments[1] }
      else if soptTupleSource(compare.arguments[1], 0) == next { end = compare.arguments[0] }
      else { continue }
      if !isAvailable(end, preheader) { continue }
      let start = (preheader.terminator as! BranchInst).operands[a.index].value
      let checks = overflowChecks(next)
      if !isBelow(start, end, preheader) {
        // Without this the counter would run into the check of the addition, if nothing else
        // stops the loop.
        if !isOnlyExit || !checks.contains(where: { $0.parentBlock.dominates(test, dominators) }) { continue }
        let b = Builder(before: preheader.terminator, location: next.location, context)
        let wraps = b.createBuiltinBinaryFunction(name: "cmp_sge", operandType: start.type, resultType: checks[0].condition.type, arguments: [start, end])
        _ = b.createCondFail(condition: wraps, message: "loop induction variable overflowed")
      }
      for c in checks { context.erase(instruction: c) }
      r.append(Counter(a, next, start, end))
    }
    if !r.isEmpty { decideComparisons(loop, r, preheader) }
    return r
  }

  private func overflowChecks(_ b: BuiltinInst) -> [CondFailInst] {
    var r: [CondFailInst] = []
    for v in soptResults(b, 1) { for u in v.uses { if let c = u.instruction as? CondFailInst { r.append(c) } } }
    return r
  }

  /// Comparisons of the counter with its limits, and ORs with what a check has ruled out.
  private func decideComparisons(_ loop: Loop, _ counters: [Counter], _ preheader: BasicBlock) {
    func order(_ x: Value, _ y: Value) -> SoptOrder {
      for c in counters {
        if x == c.value {
          if soptIsSame(y, c.end) { return .less }
          if soptIsSame(y, c.start) { return .equal | .greater }
          if let m = (c.start as? IntegerLiteralInst)?.value, let n = (y as? IntegerLiteralInst)?.value, n < m { return .greater }
        } else if isNext(x, c) {
          if soptIsSame(y, c.start) { return .greater }
          if soptIsSame(y, c.end) { return .less | .equal }
        }
      }
      return .any
    }
    func isNext(_ x: Value, _ c: Counter) -> Bool {
      guard let b = soptTupleSource(x, 0), let v = soptPlusOne(b) else { return false }
      return v == c.value
    }
    var literals: [Value?] = [nil, nil]
    func literal(_ v: Bool, _ x: Instruction) -> Value {
      let k = v ? 1 : 0
      if let l = literals[k] { return l }
      let l = Builder(before: preheader.terminator, location: x.location, context).createBoolLiteral(v)
      literals[k] = l
      return l
    }
    for b in loop.loopBlocks {
      for i in b.instructions {
        guard let x = i as? BuiltinInst else { continue }
        if let truth = SoptOrder(x) {
          let o = order(x.arguments[0], x.arguments[1]) & order(x.arguments[1], x.arguments[0]).swapped
          let isTrue = o.isPart(of: truth), isFalse = o.isPart(of: truth.inverted)
          if isTrue == isFalse { continue }
          x.uses.replaceAll(with: literal(isTrue, x), context)
          context.erase(instruction: x)
        } else if x.id == .Or, x.type == context.getBuiltinIntegerType(bitWidth: 1) {
          for o in x.operands where isRuledOut(o.value, x) { o.set(to: literal(false, x), context) }
        }
      }
    }
  }
  /// A cond_fail in front of `i` stops the program if `v` is true.
  private func isRuledOut(_ v: Value, _ i: Instruction) -> Bool {
    if v is IntegerLiteralInst { return false }
    return v.uses.contains { ($0.instruction as? CondFailInst).map { $0 != i && $0.dominates(i, dominators) } ?? false }
  }

  // MARK: What is known in front of the loop

  /// The value of a condition at the end of `b`, from checks and branches above it.
  private func known(_ v: Value, _ b: BasicBlock, looksThroughNot: Bool = true) -> Bool? {
    for u in v.uses {
      switch u.instruction {
      case let c as CondFailInst:
        if c.parentBlock.dominates(b, dominators) { return false }
      case let c as CondBranchInst where c.trueBlock != c.falseBlock:
        for (x, value) in [(c.trueBlock, true), (c.falseBlock, false)] where x.singlePredecessor != nil && x.dominates(b, dominators) { return value }
      case let x as BuiltinInst where x.id == .Xor && looksThroughNot:
        guard let l = x.arguments[1] as? IntegerLiteralInst, let n = l.value, n != 0 else { continue }
        if let r = known(x, b, looksThroughNot: false) { return !r }
      default: break
      }
    }
    return nil
  }

  private func order(_ x: Value, _ y: Value, _ b: BasicBlock) -> SoptOrder {
    if let m = (x as? IntegerLiteralInst)?.value, let n = (y as? IntegerLiteralInst)?.value { return m < n ? .less : m == n ? .equal : .greater }
    var r = SoptOrder.any
    if (x as? IntegerLiteralInst)?.value == 0 && countedValue(y) != nil { r = .less | .equal }
    for u in (x is IntegerLiteralInst ? y : x).uses {
      guard let c = u.instruction as? BuiltinInst, var truth = SoptOrder(c) else { continue }
      if soptIsSame(c.arguments[0], y) && soptIsSame(c.arguments[1], x) { truth = truth.swapped }
      else if !(soptIsSame(c.arguments[0], x) && soptIsSame(c.arguments[1], y)) { continue }
      if let k = known(c, b) { r = r & (k ? truth : truth.inverted) }
    }
    return r
  }

  /// isRangeChecked, but strict: `start` < `end` at the end of `b`.
  private func isBelow(_ start: Value, _ end: Value, _ b: BasicBlock) -> Bool {
    if order(start, end, b) == .less { return true }
    // start...last
    guard let add = soptTupleSource(end, 0), let last = soptPlusOne(add) else { return false }
    if !order(start, last, b).isPart(of: .less | .equal) { return false }
    return order(last, end, b) == .less || soptResults(add, 1).contains { known($0, b) == false }
  }

  /// The array or storage whose count `v` is.
  private func countedValue(_ v: Value) -> Value? {
    guard let s = v as? StructExtractInst, let a = s.struct as? ApplyInst, let f = a.referencedFunction,
          f.hasSemanticsAttribute("array.get_count") || f.hasSemanticsAttribute("fixed_storage.get_count"),
          f.bridged.node.nsilType.node.function!.hasSelf else { return nil }
    return a.arguments[a.arguments.count - 1]
  }

  // MARK: Moving checks in front of the loop

  /// An index that is a counter, or a counter plus something from outside the loop.
  private struct Access {
    let counter: Counter
    let offset: Value?
  }
  private func access(_ index: Value, of call: ApplyInst, _ counters: [Counter], _ preheader: BasicBlock) -> Access? {
    guard let s = index as? StructInst, s.operands.count == 1 else { return nil }
    let v = s.operands[0].value
    if let c = counters.first(where: { $0.value == v }) { return Access(counter: c, offset: nil) }
    guard let b = soptTupleSource(v, 0), b.id == .SAddOver else { return nil }
    // `counter + 1` is at most `end`.
    if let x = soptPlusOne(b), let c = counters.first(where: { $0.value == x }) {
      return Access(counter: c, offset: x == b.arguments[0] ? b.arguments[1] : b.arguments[0])
    }
    guard overflowChecks(b).contains(where: { $0.dominates(call, dominators) }) else { return nil }
    for k in 0 ... 1 {
      if let c = counters.first(where: { $0.value == b.arguments[k] }), isAvailable(b.arguments[1 - k], preheader) {
        return Access(counter: c, offset: b.arguments[1 - k])
      }
    }
    return nil
  }
  private func isZeroToCount(_ a: Access, _ v: Value) -> Bool {
    a.offset == nil && (a.counter.start as? IntegerLiteralInst)?.value == 0 && (countedValue(a.counter.end).map { $0 == v } ?? false)
  }

  /// The first or the last index, in front of `at`. The additions can't matter if they overflow:
  /// the one in the loop is checked.
  private func limit(_ a: Access, isLast: Bool, like index: Value, _ at: Instruction) -> Value {
    let b = Builder(before: at, context), t = a.counter.value.type
    func compute(_ name: String, _ x: Value, _ y: Value) -> Value {
      let flag = context.getBuiltinIntegerType(bitWidth: 1)
      let r = b.createBuiltinBinaryFunction(name: name, operandType: t, resultType: context.getTupleType(elements: [t, flag]).loweredType(in: function),
                                            arguments: [x, y, b.createBoolLiteral(true)])
      return b.createTupleExtract(tuple: r, elementIndex: 0)
    }
    var v = isLast ? a.counter.end : a.counter.start
    if isLast && (a.offset as? IntegerLiteralInst)?.value == 1 { return b.createStruct(type: index.type, elements: [v]) }
    if let o = a.offset { v = compute("sadd_with_overflow", v, o) }
    if isLast { v = compute("ssub_with_overflow", v, b.createIntegerLiteral(1, type: t)) }
    return b.createStruct(type: index.type, elements: [v])
  }

  private func hoist(_ check: SoptArrayCall, _ isAlwaysDone: Bool, _ counters: [Counter], _ preheader: BasicBlock, _ changed: Changed) {
    let v = check.selfValue, array = place(v), end = preheader.terminator, bridged = BridgedPassContext(context._bridged)
    // A value that is there in front of the loop stays the same array, whatever the loop does to the
    // place that it came from. What an address points to doesn't.
    if v.type.isAddress { return }
    if !isAvailable(array, preheader) || !isAvailable(v, preheader) && changed.contains(array) { return }
    if isAlwaysDone && makeAvailable(check.index, preheader) {
      if bridged.canHoistArraySemanticsCall(check.apply.bridged, end.bridged) { bridged.hoistArraySemanticsCall(check.apply.bridged, end.bridged) }
      return
    }
    guard let a = access(check.index, of: check.apply, counters, preheader) else { return }
    // Not for an ArraySlice, whose first index isn't 0.
    if isZeroToCount(a, v), context._bridged.native.module.ast.stdlibStruct("Array") == v.type.nominal { check.remove(context); return }
    if !isAlwaysDone { return }
    if !bridged.canHoistArraySemanticsCall(check.apply.bridged, end.bridged) { return }
    for isLast in [false, true] {
      let index = limit(a, isLast: isLast, like: check.index, end)
      // The new call consumes a reference of its own.
      var own = v
      if check.selfConvention == .Direct_Owned {
        let b = Builder(before: check.apply, context)
        if function.hasOwnership { own = b.createCopyValue(operand: (v as? CopyValueInst)?.fromValue ?? v) } else { b.createRetainValue(operand: v) }
      }
      check.apply.copy(before: check.apply, context)
      let new = check.apply.previous as! ApplyInst
      new.argumentOperands[new.argumentOperands.count - 1].set(to: own, context)
      bridged.hoistArraySemanticsCall(new.bridged, end.bridged)
      new.argumentOperands[0].set(to: index, context)
    }
    check.remove(context)
  }

  private func hoist(_ check: SoptStorageCheck, _ isAlwaysDone: Bool, _ counters: [Counter], _ preheader: BasicBlock) {
    let call = check.apply, end = preheader.terminator
    if !isAvailable(check.selfValue, preheader) { return }
    func moveCallee() {
      if let f = call.callee as? FunctionRefInst, !isAvailable(f, preheader) { f.move(before: end, context) }
    }
    if isAlwaysDone && call.arguments.allSatisfy({ makeAvailable($0, preheader) }) {
      moveCallee()
      if isAvailable(call.callee, preheader) { call.move(before: end, context) }
      return
    }
    if check.kind == .rangeOffset && !isAvailable(call.arguments[1], preheader) { return }
    var bounds: [Access] = []
    for k in 0 ..< check.boundCount {
      guard let a = access(call.arguments[k], of: call, counters, preheader) else { return }
      bounds.append(a)
    }
    if check.kind != .rangeOffset && bounds.allSatisfy({ isZeroToCount($0, check.selfValue) }) { context.erase(instruction: call); return }
    if !isAlwaysDone { return }
    moveCallee()
    if !isAvailable(call.callee, preheader) { return }
    for isLast in [false, true] {
      call.copy(before: end, context)
      let new = end.previous as! ApplyInst
      for (k, a) in bounds.enumerated() { new.argumentOperands[k].set(to: limit(a, isLast: isLast, like: call.arguments[k], new), context) }
    }
    context.erase(instruction: call)
  }
}
