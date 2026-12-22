// Copy propagation for one value (OSSACanonicalizeOwned.cpp and OSSACanonicalizeGuaranteed.cpp):
// an owned value and its copies get one lifetime, that ends after the last use, and only the
// uses that consume while it goes on get a copy of their own.

/// Gives owned values their canonical lifetimes. For one function, while its control flow stays.
struct SoptOwnedLifetimes {
  private enum Kind { case root, copy, borrowedFrom, reborrow }
  private enum Liveness { case dead, within, out }

  let context: FunctionPassContext
  /// debug_values after the last use are cut off, else they prolong the lifetime.
  let pruneDebug: Bool
  /// Blocks with an end_access whose access began in another block; nil: no accesses at all.
  private var accessBlocks: [ObjectIdentifier: Bool]?

  init(_ f: Function, _ c: FunctionPassContext, pruneDebug: Bool) {
    context = c
    self.pruneDebug = pruneDebug
    for i in f.instructions {
      if let e = i as? EndAccessInst {
        if e.beginAccess.parentBlock != e.parentBlock { accessBlocks = accessBlocks ?? [:]; accessBlocks![ObjectIdentifier(e.parentBlock)] = true }
      } else if i is BeginAccessInst || i is EndUnpairedAccessInst { accessBlocks = accessBlocks ?? [:] }
    }
  }

  /// The value that a chain of copies of owned values starts at.
  static func root(of v: Value) -> Value {
    var v = v
    while let x = v as? CopyValueInst {
      if x.operand.value.ownership != .owned { return x }
      v = x.operand.value
    }
    return v
  }

  /// Returns true if it changed something.
  func canonicalize(_ def: Value) -> Bool {
    if def.ownership != .owned || def.type.isMoveOnly { return false }
    var s = State(def, context)
    defer { s.deinitialize() }
    guard findUses(&s) else { return false }
    extendToDeinitBarriers(&s)
    if accessBlocks != nil { extendOverAccesses(&s) }
    return rewrite(&s)
  }

  private struct State {
    let def: Value
    var defs: [(kind: Kind, value: Value)] = []
    var debugUses: [Operand] = []
    var destroys: [DestroyValueInst] = []
    var consumingBlocks: Stack<BasicBlock>
    var range: BasicBlockRange
    var users: InstructionSet
    var nonEnding: InstructionSet
    /// Not uses, but the lifetime must reach them.
    var bounds: InstructionSet
    var isDestroy: InstructionSet
    var seenConsuming: BasicBlockSet
    var visited: ValueSet
    var final: [ObjectIdentifier: Instruction] = [:]
    var changed = false

    init(_ d: Value, _ c: FunctionPassContext) {
      def = d
      consumingBlocks = Stack(c)
      range = BasicBlockRange(begin: d.parentBlock, c)
      users = InstructionSet(c)
      nonEnding = InstructionSet(c)
      bounds = InstructionSet(c)
      isDestroy = InstructionSet(c)
      seenConsuming = BasicBlockSet(c)
      visited = ValueSet(c)
      range.insert(d.parentBlock)
    }
    mutating func deinitialize() {
      visited.deinitialize()
      seenConsuming.deinitialize()
      isDestroy.deinitialize()
      bounds.deinitialize()
      nonEnding.deinitialize()
      users.deinitialize()
      range.deinitialize()
      consumingBlocks.deinitialize()
    }
    mutating func use(_ i: Instruction, ending: Bool) {
      users.insert(i)
      if !ending { nonEnding.insert(i) }
      range.insert(i.parentBlock)
    }
    mutating func extend(to i: Instruction) { bounds.insert(i); range.insert(i.parentBlock) }
    mutating func consume(_ i: Instruction) { if seenConsuming.insert(i.parentBlock) { consumingBlocks.append(i.parentBlock) } }
    func isEnding(_ i: Instruction) -> Bool { users.contains(i) && !nonEnding.contains(i) }
    func isInteresting(_ i: Instruction) -> Bool { users.contains(i) || bounds.contains(i) }
    func liveness(_ b: BasicBlock) -> Liveness { range.contains(b) ? .out : range.inclusiveRangeContains(b) ? .within : .dead }
    mutating func add(_ kind: Kind, _ v: Value) { if visited.insert(v) { defs.append((kind, v)) } }
  }

  // MARK: What is live

  private func findUses(_ s: inout State) -> Bool {
    s.add(.root, s.def)
    if let phi = Phi(s.def) {
      for a in phi.value.parentBlock.arguments where a.ownership == .guaranteed {
        guard let p = Phi(a), p.isReborrow, let from = p.borrowedFrom else { continue }
        if from.enclosingValues.contains(where: { $0 == s.def }) { s.add(.reborrow, a) }
      }
    }
    var next = 0, deferred: [Operand] = []
    while next < s.defs.count {
      let (kind, value) = s.defs[next]
      next += 1
      for u in value.uses {
        let user = u.instruction
        if let x = user as? CopyValueInst {
          if kind == .root || kind == .copy { s.add(.copy, x) }
          continue
        }
        if let x = user as? BorrowedFromInst { s.add(.borrowedFrom, x); continue }
        switch u.ownership {
        case .nonUse: break
        case .debugUse: deferred.append(u)
        case .trivialUse, .forwardingUnowned, .pointerEscape, .bitwiseEscape: return false
        case .instantaneousUse, .unownedInstantaneousUse, .guaranteedForwarding, .endBorrow: s.use(user, ending: false)
        case .forwardingConsume:
          s.consume(user)
          s.use(user, ending: true)
        case .destroyingConsume:
          if let d = user as? DestroyValueInst {
            if kind == .root || kind == .copy {
              if s.isDestroy.insert(d) { s.destroys.append(d) }
            } else { s.use(user, ending: false) }
          } else { s.use(user, ending: true) }
          s.consume(user)
        case .borrow: if !addScope(u, &s) { return false }
        case .interiorPointer, .anyInteriorPointer: if !addAddressUses(u, &s) { return false }
        case .reborrow:
          guard let br = user as? BranchInst else { return false }
          if br.operands.contains(where: { $0.value == s.def }) { s.use(br, ending: true); break }
          s.use(br, ending: false)
          s.add(.reborrow, br.getArgument(for: u))
        }
      }
    }
    for u in deferred {
      let live = s.liveness(u.instruction.parentBlock)
      if pruneDebug {
        if live != .out { s.debugUses.append(u) }
      } else if live != .dead { s.use(u.instruction, ending: false) }
    }
    return true
  }

  /// False if a phi takes the borrow over, or the ends are unknown.
  private func addScope(_ u: Operand, _ s: inout State) -> Bool {
    guard let b = BorrowingInstruction(u.instruction), b.scopedValue != nil else { return false }
    if let v = b.scopedValue, v.uses.contains(where: { $0.ownership == .reborrow }) { return false }
    var ends: [Instruction] = []
    if b.visitScopeEndingOperands(context, visitor: {
      if $0.instruction is BranchInst { return .abortWalk }
      ends.append($0.instruction)
      return .continueWalk
    }) == .abortWalk { return false }
    s.use(u.instruction, ending: false)
    for e in ends { s.use(e, ending: false) }
    return true
  }

  private func addAddressUses(_ u: Operand, _ s: inout State) -> Bool {
    var w = SoptAddressUses(context: context)
    s.use(u.instruction, ending: false)
    if u.value.type.isAddress { return false }
    for r in u.instruction.results where r.type.isAddress { if !w.visit(r) { return false } }
    for i in w.users { s.use(i, ending: false) }
    return true
  }

  // MARK: What else the lifetime must reach

  /// A destroy may run a deinit, which must not move above what could see its effects.
  private func extendToDeinitBarriers(_ s: inout State) {
    if s.destroys.isEmpty { return }
    enum Event { case none, end, barrier }
    let definition = s.def.definingInstruction, callees = context.calleeAnalysis
    func isBarrier(_ i: Instruction) -> Bool {
      if i == definition { return true }
      if !i.isDeinitBarrier(callees) { return false }
      return !(i.isFullApplySite && s.isEnding(i))
    }
    /// The first thing in the block that decides whether its begin is reached.
    var top: [ObjectIdentifier: Event] = [:]
    func event(_ b: BasicBlock) -> Event {
      if let e = top[ObjectIdentifier(b)] { return e }
      var r = Event.none
      for i in b.instructions {
        if s.isDestroy.contains(i) { r = .end; break }
        if isBarrier(i) { r = .barrier; break }
      }
      top[ObjectIdentifier(b)] = r
      return r
    }
    // Every way from the end of a block must lead to a destroy, before a barrier.
    var begins = BasicBlockSet(context), examined = BasicBlockSet(context), blocked = BasicBlockSet(context)
    defer { blocked.deinitialize(); examined.deinitialize(); begins.deinitialize() }
    let first = s.def.parentBlock
    var work: [BasicBlock] = [], above: [BasicBlock] = [], reached: [BasicBlock] = []
    for d in s.destroys where event(d.parentBlock) == .end { if begins.insert(d.parentBlock) { work.append(d.parentBlock); reached.append(d.parentBlock) } }
    while let b = work.popLast() {
      if b == first { continue }
      for p in b.predecessors where examined.insert(p) {
        above.append(p)
        if event(p) == .none, begins.insert(p) { work.append(p); reached.append(p) }
      }
    }
    for p in above where p.successors.contains(where: { !begins.contains($0) }) { if blocked.insert(p) { work.append(p) } }
    while let b = work.popLast() {
      if event(b) != .none || !begins.contains(b) { continue }
      begins.erase(b)
      if b == first { continue }
      for p in b.predecessors where examined.contains(p) && blocked.insert(p) { work.append(p) }
    }
    func scan(from i: Instruction?) {
      var i = i
      while let x = i {
        if s.isDestroy.contains(x) { return }     // scanned from there
        if isBarrier(x) { s.extend(to: x); return }
        i = x.previous
      }
    }
    for p in above where !blocked.contains(p) { scan(from: p.terminator) }
    for d in s.destroys { scan(from: d.previous) }
    for b in reached where begins.contains(b) && b != first {
      for p in b.predecessors where blocked.contains(p) { s.extend(to: p.terminator) }
    }
  }

  /// A destroy must not move into an access that it was after.
  private func extendOverAccesses(_ s: inout State) {
    func overlaps(_ i: Instruction) -> Bool {
      if i is EndUnpairedAccessInst { return true }
      guard let e = i as? EndAccessInst else { return false }
      let begin = e.beginAccess
      switch s.liveness(begin.parentBlock) {
      case .out: return true
      case .within:
        var x = begin.next
        while let y = x { if s.isInteresting(y) { return true }; x = y.next }
        return false
      case .dead: return begin.parentBlock != s.def.parentBlock && begin.parentBlock.dominates(s.def.parentBlock, context.dominatorTree)
      }
    }
    var changed = true
    while changed {
      changed = false
      var blocks: [BasicBlock] = [], seen = BasicBlockSet(context)
      defer { seen.deinitialize() }
      for b in s.consumingBlocks where seen.insert(b) { blocks.append(b) }
      var next = 0
      while next < blocks.count {
        let b = blocks[next]
        next += 1
        if s.liveness(b) == .dead { for p in b.predecessors where seen.insert(p) { blocks.append(p) } }
      }
      search: for b in blocks {
        let live = s.liveness(b)
        if live == .out || live == .dead && accessBlocks![ObjectIdentifier(b)] == nil { continue }
        var toLastDestroy = s.seenConsuming.contains(b) && !b.successors.contains { seen.contains($0) && s.liveness($0) == .dead }
        for i in b.instructions.reversed() {
          if toLastDestroy { toLastDestroy = !s.isDestroy.contains(i); continue }
          if live == .within && s.isInteresting(i) { break }
          if overlaps(i) { s.extend(to: i); changed = true; break search }
        }
      }
    }
  }

  // MARK: The new ends

  private struct Boundary {
    var lastUsers: [Instruction] = []
    /// Blocks that the value is dead in, but live at the end of the predecessor.
    var edges: [BasicBlock] = []
    var isDead = false
  }

  private func boundary(_ s: inout State) -> Boundary {
    var r = Boundary(), work = BasicBlockWorklist(context)
    defer { work.deinitialize() }
    let definition = s.def.definingInstruction
    for b in s.consumingBlocks { work.pushIfNotVisited(b) }
    while let b = work.pop() {
      switch s.liveness(b) {
      case .out: break
      case .dead:
        if b.predecessors.contains(where: { s.range.contains($0) }) { r.edges.append(b) }
        else { for p in b.predecessors { work.pushIfNotVisited(p) } }
      case .within:
        var i = b.instructions.reversed().first
        while let x = i, x != definition, !s.isInteresting(x) { i = x.previous }
        if let x = i, x != definition { r.lastUsers.append(x) } else if b == s.def.parentBlock { r.isDead = true }
      }
    }
    return r
  }

  private static func isIgnored(_ i: Instruction) -> Bool {
    switch i.bridged.kind {
    case .debugValueInst, .destroyValueInst, .copyValueInst, .beginBorrowInst, .endBorrowInst, .functionRefInst, .enumInst, .structInst: return true
    default: return false
    }
  }
  /// The last of the old destroys that nothing but harmless instructions separate from `i`.
  private func destroy(from i: Instruction?, _ s: State) -> Instruction? {
    var i = i, r: Instruction? = nil
    while let x = i, Self.isIgnored(x) {
      if s.isDestroy.contains(x) { r = x }
      i = x.next
    }
    return r
  }
  private func firstDestroy(in b: BasicBlock, _ s: State) -> Instruction? {
    let i = b.instructions.first!
    return s.isDestroy.contains(i) ? i : destroy(from: i.next, s)
  }

  /// Keeps old destroys where they are as good as new ones.
  private func extended(_ o: Boundary, _ s: State) -> Boundary {
    var r = Boundary(), merges = BasicBlockSet(context)
    defer { merges.deinitialize() }
    if o.isDead {
      let i = s.def.definingInstruction
      if let d = i == nil ? firstDestroy(in: s.def.parentBlock, s) : destroy(from: i!.next, s) { r.lastUsers.append(d) } else { r.isDead = true }
    }
    for b in o.edges { if let d = firstDestroy(in: b, s) { r.lastUsers.append(d) } else { r.edges.append(b) } }
    for u in o.lastUsers {
      if s.isEnding(u) { r.lastUsers.append(u); continue }
      guard let t = u as? TermInst else { r.lastUsers.append(destroy(from: u.next, s) ?? u); continue }
      var without: [BasicBlock] = [], found = false
      for b in t.successors {
        if !merges.insert(b) { found = firstDestroy(in: b, s) != nil; continue }
        if let d = firstDestroy(in: b, s) { r.lastUsers.append(d); found = true } else { without.append(b) }
      }
      if found { r.edges += without } else { r.lastUsers.append(u) }
    }
    return r
  }

  private func rewrite(_ s: inout State) -> Bool {
    let ends = extended(boundary(&s), s)
    insertDestroys(ends, &s)
    rewriteCopies(&s)
    return s.changed
  }

  private func insertDestroys(_ e: Boundary, _ s: inout State) {
    let dead = context.deadEndBlocks
    var semantic = BasicBlockSet(context), merges = BasicBlockSet(context)
    defer { merges.deinitialize(); semantic.deinitialize() }
    for d in s.destroys where !d.isDeadEnd { semantic.insert(d.parentBlock) }

    func isDeadEnd(_ i: Instruction) -> Bool {
      let b = i.parentBlock
      if !dead.isDeadEnd(b) { return false }
      if semantic.contains(b) {
        var x: Instruction? = i
        while let y = x { if s.isDestroy.contains(y), let d = y as? DestroyValueInst, !d.isDeadEnd { return false }; x = y.next }
      }
      var work = BasicBlockWorklist(context)
      defer { work.deinitialize() }
      for n in b.successors { work.pushIfNotVisited(n) }
      while let x = work.pop() {
        if semantic.contains(x) { return false }
        for n in x.successors { work.pushIfNotVisited(n) }
      }
      return true
    }
    /// After what describes the block's arguments.
    func start(of b: BasicBlock) -> Instruction {
      var i = b.instructions.first!
      while i is BorrowedFromInst { i = i.next! }
      return i
    }
    func insert(before i: Instruction) {
      let d = Builder(before: i, location: i.location.asAutoGenerated, context).createDestroyValue(operand: s.def, isDeadEnd: isDeadEnd(i))
      s.final[ObjectIdentifier(i.parentBlock)] = d
      if pruneDebug { s.use(d, ending: true) }
      s.changed = true
    }
    for u in e.lastUsers {
      if s.isDestroy.contains(u) || s.isEnding(u) { s.final[ObjectIdentifier(u.parentBlock)] = u; continue }
      if let t = u as? TermInst {
        for b in t.successors where merges.insert(b) { insert(before: start(of: b)) }
      } else { insert(before: u.next!) }
    }
    for b in e.edges { insert(before: start(of: b)) }
    if e.isDead { insert(before: s.def.definingInstruction?.next ?? start(of: s.def.parentBlock)) }
  }

  private func rewriteCopies(_ s: inout State) {
    var dead: [Instruction] = [], isDead = InstructionSet(context)
    defer { isDead.deinitialize() }
    func claim(_ i: Instruction) -> Bool {
      if s.final[ObjectIdentifier(i.parentBlock)] != i { return false }
      s.final[ObjectIdentifier(i.parentBlock)] = nil
      return true
    }
    /// False if the use needs a copy.
    func visit(_ u: Operand) -> Bool {
      let i = u.instruction
      if s.isDestroy.contains(i) {
        if !claim(i) { if isDead.insert(i) { dead.append(i) } } else if pruneDebug { s.use(i, ending: true) }
        return true
      }
      return !u.endsLifetime || claim(i)
    }
    func copy(_ u: Operand) {
      let i = u.instruction
      u.set(to: Builder(before: i, location: i.location.asAutoGenerated, context).createCopyValue(operand: u.value), context)
      s.changed = true
    }
    for (kind, value) in s.defs {
      if kind != .root && kind != .copy { continue }
      let uses = Array(value.uses)
      // The destroys that were just inserted are not among the old uses' work.
      if kind == .root {
        for u in uses where !visit(u) { copy(u) }
        continue
      }
      let c = value as! CopyValueInst
      var reused: Operand? = nil
      for u in uses where !visit(u) { if reused == nil && c.parentBlock == u.instruction.parentBlock { reused = u } else { copy(u) } }
      if reused != nil && c.uses.isSingleUse { continue }
      c.uses.replaceAll(with: c.operand.value, context)
      if let u = reused { u.set(to: c, context) } else if isDead.insert(c) { dead.append(c) }
      s.changed = true
    }
    if pruneDebug {
      for u in s.debugUses where !isWithinBoundary(u.instruction, s) {
        u.set(to: Undef.get(type: u.value.type, context), context)
        s.changed = true
      }
    }
    if !dead.isEmpty { s.changed = true }
    for i in dead { context.erase(instruction: i, salvageDebugInfo: false) }
  }

  private func isWithinBoundary(_ i: Instruction, _ s: State) -> Bool {
    switch s.liveness(i.parentBlock) {
    case .out: return true
    case .dead: return false
    case .within:
      var x = i.next
      while let y = x { if s.isInteresting(y) { return true }; x = y.next }
      return false
    }
  }
}

/// All uses of an address inside a value, if they are known.
struct SoptAddressUses: AddressUseVisitor {
  let context: Context
  private(set) var users: [Instruction] = []
  private var work: [Value] = []

  init(context c: Context) { context = c }

  mutating func visit(_ address: Value) -> Bool {
    work.append(address)
    while let a = work.popLast() {
      for u in a.uses {
        users.append(u.instruction)
        if users.count > 10_000 || !u.isTypeDependent && classifyAddress(operand: u) == .abortWalk { return false }
      }
    }
    return true
  }
  mutating func projectedAddressUse(of o: Operand, into v: Value) -> WalkResult { work.append(v); return .continueWalk }
  mutating func scopedAddressUse(of o: Operand) -> WalkResult {
    switch o.instruction {
    case let i as BeginAccessInst: work.append(i)
    case let i as StoreBorrowInst: work.append(i)
    case let i as LoadBorrowInst:
      for u in i.uses {
        if u.ownership == .reborrow { return .abortWalk }
        if u.instruction is EndBorrowInst { users.append(u.instruction) }
      }
    default:
      guard let b = BorrowingInstruction(o.instruction) else { return .abortWalk }
      var ends: [Instruction] = []
      if b.visitScopeEndingOperands(context, visitor: { ends.append($0.instruction); return .continueWalk }) == .abortWalk { return .abortWalk }
      users += ends
    }
    return .continueWalk
  }
  mutating func scopeEndingAddressUse(of o: Operand) -> WalkResult { .continueWalk }
  mutating func leafAddressUse(of o: Operand) -> WalkResult { .continueWalk }
  mutating func appliedAddressUse(of o: Operand, by a: FullApplySite) -> WalkResult { a is BeginApplyInst ? scopedAddressUse(of: o) : .continueWalk }
  mutating func loadedAddressUse(of o: Operand, intoValue v: Value) -> WalkResult { .continueWalk }
  mutating func loadedAddressUse(of o: Operand, intoAddress a: Operand) -> WalkResult { .continueWalk }
  mutating func yieldedAddressUse(of o: Operand) -> WalkResult { .continueWalk }
  mutating func dependentAddressUse(of o: Operand, dependentValue v: Value) -> WalkResult { .abortWalk }
  mutating func dependentAddressUse(of o: Operand, dependentAddress a: Value) -> WalkResult { .abortWalk }
  mutating func escapingAddressUse(of o: Operand) -> WalkResult { .abortWalk }
  mutating func unknownAddressUse(of o: Operand) -> WalkResult { .abortWalk }
}

/// A forwarding instruction of one operand that can move out of, or into a borrow scope.
func soptIsRewritableForward(_ i: Instruction) -> Bool {
  guard i.operands.count == 1, i is SingleValueInstruction || i is MultipleValueInstruction, i.bridged.kind != .openExistentialRefInst,
    let f = i.nsilAsForwardingInstruction, f.canForwardOwnedValues else { return false }
  let o = i.operands[0]
  if o.ownership != .guaranteedForwarding && o.ownership != .forwardingConsume { return false }
  return !o.value.type.isMoveOnly && !i.results.contains { $0.type.isMoveOnly }
}

/// The borrowed function argument that a guaranteed value comes from.
func soptBorrowedArgument(of v: Value) -> FunctionArgument? {
  var v = v
  while v.ownership == .guaranteed {
    if let a = v as? FunctionArgument { return a }
    guard let i = v.definingInstruction, !(i is BeginBorrowInst), soptIsRewritableForward(i) else { return nil }
    v = i.operands[0].value
  }
  return nil
}

/// Removes the copies of a guaranteed argument, but for those that something consumes.
func soptCanonicalizeArgument(_ a: FunctionArgument, _ c: FunctionPassContext) -> Bool {
  if a.type.isMoveOnly { return false }
  func source(_ v: Value) -> Value? {
    if let x = v as? CopyValueInst { return x.operand.value }
    if let x = v as? MoveValueInst { return x.operand.value }
    return nil
  }
  func original(_ v: Value) -> Value {
    var v = v
    while let x = source(v) { v = x }
    return v
  }
  var changed = false
  func erase(_ i: Instruction) { c.erase(instruction: i, salvageDebugInfo: false); changed = true }
  func eraseChain(_ v: Value) {
    var v = v
    while let x = source(v), v.uses.ignoreDebugUses.isEmpty {
      for u in Array(v.uses) { u.set(to: x, c) }
      erase(v.definingInstruction!)
      v = x
    }
  }
  func rewrite(_ u: Operand) -> Bool {
    let i = u.instruction, value = u.value
    if i is DestroyValueInst {
      erase(i)
      eraseChain(value)
      return true
    }
    let def = original(value)
    if u.endsLifetime && value.ownership == .owned {
      if value.type.isMoveOnly { return false }
      if let x = value as? CopyValueInst, x.uses.isSingleUse, x.parentBlock == i.parentBlock {
        let old = x.operand.value
        if old == def { return true }
        x.operand.set(to: def, c)
        eraseChain(old)
      } else {
        u.set(to: Builder(before: i, location: i.location.asAutoGenerated, c).createCopyValue(operand: def), c)
        eraseChain(value)
      }
    } else {
      if value == def { return true }
      u.set(to: def, c)
      eraseChain(value)
    }
    changed = true
    return true
  }
  var work: [(value: Value, isLexical: Bool)] = [(a, a.isLexical)], forwards: [(Instruction)] = [], next = 0, ok = true
  walk: while next < work.count {
    let (value, isLexical) = work[next]
    next += 1
    for u in Array(value.uses) {
      if u.instruction.isDeleted { break }
      if let x = u.instruction as? CopyValueInst { work.append((x, isLexical)); continue }
      if let x = u.instruction as? MoveValueInst, !x.isLexical || isLexical { work.append((x, isLexical)); continue }
      switch u.ownership {
      case .nonUse, .trivialUse, .endBorrow, .reborrow: break
      case .interiorPointer, .anyInteriorPointer: if source(value) != nil && !rewrite(u) { ok = false; break walk }
      case .guaranteedForwarding, .forwardingConsume:
        if soptIsRewritableForward(u.instruction), u.instruction.nsilAsForwardingInstruction!.canForwardGuaranteedValues {
          forwards.append(u.instruction)
          for r in u.instruction.results where r.ownership != .none { work.append((r, r.isLexical)) }
        } else if !rewrite(u) { ok = false; break walk }
      default: if !rewrite(u) { ok = false; break walk }
      }
    }
  }
  // What a forwarding instruction's results were used for is rewritten by now.
  if ok {
    for i in forwards.reversed() {
      let o = i.operands[0], value = o.value, def = original(value)
      let f = i.nsilAsForwardingInstruction!
      if value == def && f.forwardingOwnership == .guaranteed { continue }
      o.set(to: def, c)
      f.setForwardingOwnership(to: .guaranteed, c)
      eraseChain(value)
      changed = true
    }
  }
  return changed
}

/// OwnershipUtils.cpp, isRedundantMoveValue: both lifetimes have the same constraints, or they
/// differ, but the first could not end earlier anyway.
private func soptIsRedundantMove(_ m: MoveValueInst) -> Bool {
  let v = m.operand.value
  if v.ownership != .owned || m.isLexical != v.isLexical { return false }
  if v.uses.singleElement != nil && Phi(v) == nil { return true }
  let escapes = findPointerEscapingUse(of: v)
  if !escapes && v.uses.endingLifetime.singleElement != nil { return true }
  return escapes == findPointerEscapingUse(of: m)
}

/// "copy-propagation" (lib/SILOptimizer/Transforms/CopyPropagation.cpp): canonical lifetimes
/// for all owned values and for the copies of borrowed arguments. Moves that separate nothing go.
/// Borrow scopes stay.
let soptCopyPropagation = FunctionPass(name: "copy-propagation") { (f: Function, c: FunctionPassContext) in
  if !f.hasOwnership { return }
  let lifetimes = SoptOwnedLifetimes(f, c, pruneDebug: true)
  var owned: [Value] = [], arguments: [FunctionArgument] = [], count = 0
  var seen = ValueSet(c)
  defer { seen.deinitialize() }
  func add(_ v: Value) {
    if v.ownership != .owned { return }
    let r = SoptOwnedLifetimes.root(of: v)
    if !seen.insert(r) { return }
    if let x = r as? CopyValueInst, let a = soptBorrowedArgument(of: x.operand.value) {
      if seen.insert(a) { arguments.append(a) }
      return
    }
    owned.append(r)
    // A lexical value keeps its lifetime; that of its copies can still shrink.
    if r.isLexical { for u in r.uses { if let x = u.instruction as? CopyValueInst { owned.append(x) } } }
  }
  var moves: [MoveValueInst] = []
  for i in f.instructions {
    count += 1
    if let x = i as? MoveValueInst { moves.append(x) }
  }
  if count > 100_000 { return }
  for x in moves where soptIsRedundantMove(x) {
    x.uses.replaceAll(with: x.operand.value, c)
    c.erase(instruction: x)
  }
  for i in f.instructions {
    if let x = i as? CopyValueInst { add(x) }
    if let x = i as? DestroyValueInst { add(x.destroyedValue) }
  }
  for a in f.arguments where a.ownership == .owned { _ = lifetimes.canonicalize(a) }
  for a in arguments { _ = soptCanonicalizeArgument(a, c) }
  defer { updateGuaranteedPhis(in: f, c) }
  while let v = owned.popLast() {
    if let d = v.definingInstruction, d.isDeleted { continue }
    if !lifetimes.canonicalize(v) { continue }
    if let d = v.definingInstruction as? CopyValueInst, !d.isDeleted, d.uses.ignoreDebugUses.isEmpty {
      for u in Array(d.uses) { c.erase(instruction: u.instruction) }
      c.erase(instruction: d)
    }
  }
}
