// sil-combine (lib/SILOptimizer/SILCombiner): simplifies instructions from a worklist until
// nothing changes. Each step removes an instruction that nothing uses, brings a load, store or
// borrow into its usual form, moves an owned value's forwarding to its uses, or asks a visitor
// (sopt_combine_visitors.swift and the vendored InstructionSimplification). Then the values
// that were copied get their shortest lifetimes (sopt_copyprop.swift).

let soptCombine = FunctionPass(name: "sil-combine") { (f: Function, c: FunctionPassContext) in
  let combiner = SoptCombiner(f, c)
  combiner.run()
}

/// Loads are removed as well if they don't take, and an enum's payload if it consumed nothing.
/// What makes something trivial of an owned value stays: it ends that value.
func soptIsDead(_ i: Instruction) -> Bool {
  if nsilInst(SwiftObject(i)).isUsedOrTerminator { return false }
  if let l = i as? LoadInst { return l.loadOwnership != .take && l.uses.ignoreDebugUses.isEmpty }
  if let e = i as? UncheckedEnumDataInst { return e.enum.ownership != .owned && e.uses.ignoreDebugUses.isEmpty }
  return i.isTriviallyDeadIgnoringDebugUses && !i.operands.contains { $0.endsLifetime }
}

extension NsilInstNode {
  /// Something other than a debug_value uses a result, or it ends a block: a quick test for
  /// most of what isn't dead.
  var isUsedOrTerminator: Bool {
    func isUsed(_ v: NsilValueNode) -> Bool {
      var u = v.firstUse
      while let o = u {
        if nsilInst(o.pointee.user).nsilKind != .debugValueInst { return true }
        u = o.pointee.nextUse
      }
      return false
    }
    switch nsilKind.category {
    case .single: return isUsed(self)
    case .term: return true
    case .multiple:
      for r in extra?.results ?? [] where isUsed(r.getAs(NsilValueNode.self)) { return true }
      return false
    default: return false
    }
  }
}

extension NsilInstKind {
  /// Nothing here has a rule for it: neither `canonicalize`, `visit` nor a vendored
  /// `simplify`. With ownership, what forwards a value has one.
  var hasNoCombination: Bool {
    switch self {
    case .functionRefInst, .integerLiteralInst, .floatLiteralInst, .stringLiteralInst, .globalAddrInst, .debugValueInst,
         .structElementAddrInst, .tupleElementAddrInst, .refElementAddrInst, .refTailAddrInst, .allocRefInst, .allocBoxInst, .projectBoxInst,
         .classMethodInst, .branchInst, .returnInst, .unreachableInst, .throwInst, .deallocStackInst, .deallocStackRefInst,
         .deallocRefInst, .copyAddrInst, .destroyAddrInst, .beginAccessInst, .endAccessInst, .isUniqueInst, .allocGlobalInst,
         .endInitLetRefInst, .beginDeallocRefInst, .initEnumDataAddrInst: return true
    default: return false
    }
  }
}

final class SoptCombiner {
  let function: Function
  let context: FunctionPassContext
  let hasOwnership: Bool
  let values: SoptValues
  /// Edits through this one put what changed into the worklist.
  private(set) var edit: SimplifyContext
  private var worklist: InstructionWorklist
  private var lifetimes: SoptOwnedLifetimes?
  private var copies: [CopyValueInst] = []
  private var madeChange = false
  var invalidatedStackNesting = false

  init(_ f: Function, _ c: FunctionPassContext) {
    function = f
    context = c
    hasOwnership = f.hasOwnership
    values = SoptValues(function: f)
    worklist = InstructionWorklist(c)
    edit = c.createSimplifyContext(preserveDebugInfo: false, notifyInstructionChanged: { _ in })
    if hasOwnership { lifetimes = SoptOwnedLifetimes(f, c, pruneDebug: false) }
  }

  func add(_ i: Instruction) {
    worklist.pushIfNotVisited(i)
    if let x = i as? CopyValueInst { copies.append(x) }
  }
  func changed() { madeChange = true }

  func run() {
    edit = context.createSimplifyContext(preserveDebugInfo: false, notifyInstructionChanged: { [unowned(unsafe) self] in
      madeChange = true
      add($0)
    })
    defer { worklist.deinitialize() }
    var rounds = 0
    let isLimited = context.bridgedPassContext.manager.limitsSubpasses
    repeat {
      madeChange = false
      var count = 0
      for i in function.reversedInstructions {
        if soptIsDead(i) { context.erase(instruction: i); continue }
        count += 1
        if !i.bridged.kind.hasNoCombination { worklist.pushIfNotVisited(i) }
      }
      if count > 100_000 { lifetimes = nil }
      while let i = worklist.popAndForget() {
        if i.isDeleted { continue }
        if isLimited && (!context.options.enableSimplification(for: i) || !context.continueWithNextSubpassRun(for: i)) { continue }
        copies.removeAll(keepingCapacity: true)
        process(i)
        if i.isDeleted { madeChange = true }
      }
      rounds += 1
    } while madeChange && rounds < 100
    if context.hasChanged(.Branches) { _ = context.removeDeadBlocks(in: function) }
    if invalidatedStackNesting || context.needFixStackNesting { context.fixStackNesting(in: function) }
    if hasOwnership { updateGuaranteedPhis(in: function, context) }
    if context.needBreakInfiniteLoops { breakInfiniteLoops(in: function, context) }
    if context.needCompleteLifetimes { completeLifetimes(in: function, context) }
  }

  private func process(_ i: Instruction) {
    if soptIsDead(i) { edit.erase(instruction: i); return }
    if canonicalize(i) { madeChange = true; return }
    if sink(i) { return }
    visit(i)
    if !i.isDeleted {
      if let x = soptAsSILCombineSimplifiable(i) { x.simplify(edit) }
    }
    shortenLifetimes(i)
  }

  // MARK: Replacing values

  /// Replaces a value by an equal one that it was made of, if that needs no copy.
  func replace(_ old: SingleValueInstruction, with new: Value) -> Bool { soptReplace(old, with: new, edit) }

  /// The same for results without ownership.
  func replaceTrivial(_ old: SingleValueInstruction, _ new: Value) { old.replace(with: new, edit) }

  // MARK: Canonical forms (CanonicalizeInstruction.cpp)

  private func canonicalize(_ i: Instruction) -> Bool {
    if let v = i as? SingleValueInstruction, let new = values.simplified(v), new != v, replace(v, with: new) { return true }
    switch i {
    case let l as LoadInst: return split(l, l.loadOwnership)
    case let l as LoadBorrowInst: return split(l, nil)
    case let s as StoreInst: return broaden(s)
    case let b as BeginBorrowInst: return eliminate(b)
    default: return hasOwnership && eliminateForwarding(i)
    }
  }

  /// A load that only parts are used of becomes loads of the parts. `ownership`: nil for load_borrow.
  private func split(_ load: SingleValueInstruction, _ ownership: LoadInst.LoadOwnership?) -> Bool {
    if ownership == .take { return false }
    var parts: [(index: Int, extract: SingleValueInstruction)] = [], borrows: [BeginBorrowInst] = [], ends: [Instruction] = []
    for u in load.uses.ignoreDebugUses {
      var user = u.instruction
      if ownership == .copy {
        if user is DestroyValueInst { ends.append(user); continue }
        guard let b = user as? BeginBorrowInst, let single = b.uses.ignoreDebugUses.ignore(usersOfType: EndBorrowInst.self).singleUse,
          single.ownership != .reborrow else { return false }
        borrows.append(b)
        user = single.instruction
      } else if ownership == nil && user is EndBorrowInst { ends.append(user); continue }
      if let e = user as? StructExtractInst { parts.append((e.fieldIndex, e)) }
      else if let e = user as? TupleExtractInst { parts.append((e.fieldIndex, e)) }
      else { return false }
    }
    if parts.isEmpty { return false }
    let address = load.operands[0].value, isTuple = parts[0].extract is TupleExtractInst
    parts.sort { $0.index < $1.index }
    let b = Builder(before: load, edit)
    var last: (index: Int, load: SingleValueInstruction, ownership: LoadInst.LoadOwnership?)? = nil
    for (index, extract) in parts {
      if last?.index != index {
        let a: SingleValueInstruction = isTuple ? b.createTupleElementAddr(tupleAddress: address, elementIndex: index)
          : b.createStructElementAddr(structAddress: address, fieldIndex: index)
        let own = ownership != .unqualified && a.type.isTrivial(in: function) ? .trivial : ownership
        let new: SingleValueInstruction = own == nil ? b.createLoadBorrow(fromAddress: a) : b.createLoad(fromAddress: a, ownership: own!)
        last = (index, new, own)
        if own == .copy { for e in ends { Builder(before: e, edit).createDestroyValue(operand: new) } }
        if own == nil { for e in ends { Builder(before: e, edit).createEndBorrow(of: new) } }
      }
      var value: Value = last!.load
      if last!.ownership == .copy {
        let old = extract.operands[0].value as! BeginBorrowInst
        let new = Builder(before: old, edit).createBeginBorrow(of: value)
        for e in Array(old.uses) where e.instruction is EndBorrowInst { Builder(before: e.instruction, edit).createEndBorrow(of: new) }
        value = new
      }
      extract.replace(with: value, edit)
    }
    for x in borrows { edit.erase(instructionIncludingAllUsers: x) }
    for e in ends { edit.erase(instruction: e) }
    edit.erase(instruction: load)
    return true
  }

  /// A store to the only field of a struct becomes one of the struct.
  private func broaden(_ s: StoreInst) -> Bool {
    var address = s.destination, value = s.source, steps = 0
    guard address is StructElementAddrInst else { return false }
    let b = Builder(before: s, edit)
    while let a = address as? StructElementAddrInst, steps < 100 {
      let t = a.struct.type
      if !t.isLoadable(in: function) || t.isMoveOnly || (t.nominal as? StructDecl)?.hasUnreferenceableStorage ?? false { break }
      guard let fields = t.getNominalFields(in: function), fields.count == 1 else { break }
      value = b.createStruct(type: t.objectType, elements: [value])
      address = a.struct
      steps += 1
    }
    if steps == 0 { return false }
    b.createStore(source: value, destination: address, ownership: s.storeOwnership)
    edit.erase(instruction: s)
    return true
  }

  /// A borrow is not needed if its users can do with the value itself.
  private func eliminate(_ b: BeginBorrowInst) -> Bool {
    if b.isLexical && !isNestedLexical(b) { return false }
    let base = b.borrowedValue, ownership = base.ownership
    var ends: [Instruction] = []
    for u in b.uses.ignoreDebugUses {
      if u.instruction is EndBorrowInst { ends.append(u.instruction); continue }
      if u.endsLifetime || !u.canAccept(ownership: ownership) { return false }
    }
    for e in ends { edit.erase(instruction: e) }
    b.uses.replaceAll(with: base, edit)
    if let d = base.definingInstruction { add(d) }
    edit.erase(instruction: b)
    return true
  }
  private func isNestedLexical(_ b: BeginBorrowInst) -> Bool {
    var v = b.borrowedValue, steps = 0
    while steps < 100 {
      if v.isLexical { return true }
      if let x = v as? BeginBorrowInst { v = x.borrowedValue }
      else if v.ownership == .guaranteed, let f = v.definingInstruction?.nsilAsForwardingInstruction, let o = f.singleForwardedOperand { v = o.value }
      else { return false }
      steps += 1
    }
    return false
  }

  /// Something that forwards a value only to have it destroyed.
  private func eliminateForwarding(_ i: Instruction) -> Bool {
    guard let v = i as? SingleValueInstruction, v.operands.count == 1, v.nsilAsForwardingInstruction != nil, !(v is DropDeinitInst),
      !v.type.isMoveOnly, !v.operands[0].value.type.isMoveOnly else { return false }
    for u in v.uses.ignoreDebugUses where !(u.instruction is DestroyValueInst) { return false }
    let o = v.operands[0].value
    if o.ownership != v.ownership || o.ownership == .none { return false }
    for u in Array(v.uses) where u.instruction is DebugValueInst { edit.erase(instruction: u.instruction) }
    v.replace(with: o, edit)
    return true
  }

  // MARK: Sinking

  /// Moves an owned forwarding instruction to what consumes its value, so that its operand is
  /// destroyed as it is where that is all that happens. True if the instruction is gone.
  private func sink(_ i: Instruction) -> Bool {
    guard hasOwnership, let v = i as? SingleValueInstruction, v.ownership == .owned, !(v is MarkDependenceInst),
      let f = v.nsilAsForwardingInstruction, v.operands.count == 1, let from = f.singleForwardedOperand,
      !v.operands.contains(where: { $0.value.type.isAddress }) else { return false }
    let uses = v.uses.ignoreDebugUses
    if uses.contains(where: { !$0.endsLifetime }) { return false }
    if let u = uses.singleUse {
      if u.instruction.parentBlock == v.parentBlock { return false }
      for d in Array(v.uses) where d.instruction is DebugValueInst { edit.erase(instruction: d.instruction) }
      v.move(before: u.instruction, edit)
      return false
    }
    if v.type.isMoveOnly { return false }
    for d in Array(v.uses) where d.instruction is DebugValueInst { edit.erase(instruction: d.instruction) }
    for u in Array(v.uses) {
      if let d = u.instruction as? DestroyValueInst { u.set(to: from.value, edit); add(d); continue }
      var cloner = Cloner(cloneBefore: u.instruction, edit)
      let new = cloner.clone(instruction: v) as! SingleValueInstruction
      cloner.deinitialize()
      add(new)
      u.set(to: new, edit)
    }
    edit.erase(instruction: v)
    return true
  }

  // MARK: Lifetimes

  private func shortenLifetimes(_ i: Instruction) {
    guard let lifetimes else { copies.removeAll(keepingCapacity: true); return }
    if !i.isDeleted, let x = i as? CopyValueInst { copies.append(x) }
    if copies.isEmpty { return }
    var defs: [Value] = []
    for x in copies where !x.isDeleted {
      var v = SoptOwnedLifetimes.root(of: x)
      if let y = v as? CopyValueInst, let a = soptBorrowedArgument(of: y.operand.value) { v = a }
      if !defs.contains(where: { $0 == v }) { defs.append(v) }
    }
    copies.removeAll(keepingCapacity: true)
    while let v = defs.popLast() {
      if let d = v.definingInstruction, d.isDeleted { continue }
      let did: Bool
      if v.ownership == .guaranteed { did = v is FunctionArgument && soptCanonicalizeArgument(v as! FunctionArgument, context) }
      else { did = lifetimes.canonicalize(v) }
      if !did { continue }
      if let d = v.definingInstruction { worklist.pushIfNotVisited(d) }
      for u in v.uses { worklist.pushIfNotVisited(u.instruction) }
    }
  }
}
