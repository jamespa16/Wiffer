// "silgen-cleanup" (lib/SILOptimizer/Mandatory/SILGenCleanup.cpp and what it uses of
// Utils/CanonicalizeInstruction.cpp): makes SILGen's output regular for the passes after it.

/// Small rewrites of one instruction after another. `next` is always alive.
private final class SoptCanonicalizer {
  let c: FunctionPassContext
  let f: Function
  private let deleter: SoptDeleter
  private var next: Instruction? = nil
  /// What killed instructions used.
  private var operands: [Instruction] = []

  init(_ f: Function, _ c: FunctionPassContext) {
    self.f = f; self.c = c
    deleter = SoptDeleter(c)
    deleter.willErase = { [unowned(unsafe) self] i in if self.next == i { self.next = i.next } }
  }

  func run() {
    for b in f.blocks {
      next = b.instructions.first
      while let i = next {
        next = i.next
        canonicalize(i)
        while let o = operands.popLast() {
          if o.isDeleted { continue }
          deleter.trackIfDead(o)
          deleter.cleanUp()
        }
      }
    }
    deleter.willErase = { _ in }
  }

  private func kill(_ i: Instruction) {
    if next == i { next = i.next }
    for o in i.operands { if let d = o.value.definingInstruction { operands.append(d) } }
    c.erase(instruction: i, salvageDebugInfo: false)
  }

  private func canonicalize(_ i: Instruction) {
    if let v = i as? SingleValueInstruction, let new = soptSimplified(v), new != v, canReplace(v, new) {
      v.uses.ignoreDebugUses.replaceAll(with: new, c)
      v.uses.replaceAll(with: new, c)
      kill(v)
      return
    }
    switch i {
    case is LoadInst, is LoadBorrowInst: split(i as! SingleValueInstruction)
    case let s as StoreInst: broaden(s)
    case let b as BeginBorrowInst: eliminate(b)
    default: break
    }
  }

  /// OwnershipRAUWHelper::hasValidRAUWOwnership: in raw SIL there are no copies to make
  /// one value stand for another.
  private func canReplace(_ old: Value, _ new: Value) -> Bool {
    if !f.hasOwnership { return true }
    return !(old.isLexical && !new.isLexical) && new.ownership == .none
  }

  // MARK: Loads of a value of which only fields are used

  private func split(_ load: SingleValueInstruction) {
    let ownership = (load as? LoadInst)?.loadOwnership, address = load.operands[0].value
    if ownership == .take { return }
    let needsBorrow = ownership == .copy
    var extracts: [(field: Int, value: SingleValueInstruction)] = [], borrows: [BeginBorrowInst] = [], ends: [Instruction] = []
    for u in load.uses.ignoreDebugUses {
      var user = u.instruction
      if needsBorrow {
        if user is DestroyValueInst { ends.append(user); continue }
        guard let b = user as? BeginBorrowInst, let x = b.uses.ignoreDebugUses.lazy.filter({ !($0.instruction is EndBorrowInst) }).singleElement,
              !x.endsLifetime else { return }
        borrows.append(b)
        user = x.instruction
      } else if ownership == nil, user is EndBorrowInst { ends.append(user); continue }
      switch user {
      case let s as StructExtractInst: extracts.append((s.fieldIndex, s))
      case let t as TupleExtractInst: extracts.append((t.fieldIndex, t))
      default: return
      }
    }
    // Definite initialisation reports reads of what isn't initialised, also if nothing uses them.
    if extracts.isEmpty { return }
    // The load goes: look at what comes after the instruction in front of it, the new ones, too.
    let previous = load.previous, block = load.parentBlock
    let builder = Builder(before: load, c)
    var loads: [Int: SingleValueInstruction] = [:]
    for field in Set(extracts.map { $0.field }).sorted() {
      let type = address.type
      let p: SingleValueInstruction = type.isStruct ? builder.createStructElementAddr(structAddress: address, fieldIndex: field)
                                                    : builder.createTupleElementAddr(tupleAddress: address, elementIndex: field)
      let isTrivial = p.type.isTrivial(in: f)
      let new: SingleValueInstruction
      if let ownership { new = builder.createLoad(fromAddress: p, ownership: ownership != .unqualified && isTrivial ? .trivial : ownership) }
      else if isTrivial { new = builder.createLoad(fromAddress: p, ownership: .trivial) }
      else { new = builder.createLoadBorrow(fromAddress: p) }
      loads[field] = new
      if let l = new as? LoadInst {
        if l.loadOwnership == .copy { for e in ends { Builder(before: e, c).createDestroyValue(operand: l) } }
      } else { for e in ends { Builder(before: e, c).createEndBorrow(of: new) } }
    }
    for (field, x) in extracts {
      var value: Value = loads[field]!
      if let l = value as? LoadInst, l.loadOwnership == .copy {
        let old = x.operands[0].value as! BeginBorrowInst
        value = Builder(before: old, location: load.location, c).createBeginBorrow(of: l)
        for u in old.uses { if u.instruction is EndBorrowInst { Builder(before: u.instruction, c).createEndBorrow(of: value) } }
      }
      x.uses.replaceAll(with: value, c)
      kill(x)
    }
    // The variables that had the load's value have what is at the address.
    for u in Array(load.uses.lazy.filter { $0.instruction is DebugValueInst }) {
      let d = u.instruction as! DebugValueInst
      if d.operands.count != 1 { nsilKillOperand(d.bridged, u.index, BridgedType()); continue }
      if next == d { next = d.next }
      d.move(before: load, c)
      u.set(to: address, c)
      d.prependDeref(index: 0)
    }
    for b in borrows {
      while let u = b.uses.first { kill(u.instruction) }
      kill(b)
    }
    for e in ends { kill(e) }
    while let u = load.uses.first { kill(u.instruction) }
    kill(load)
    next = previous.map { $0.next } ?? block.instructions.first
  }

  // MARK: Stores to the only field of a struct

  private func broaden(_ s: StoreInst) {
    var fields: [StructElementAddrInst] = [], address = s.destination
    while let e = address as? StructElementAddrInst {
      let base = e.struct.type
      guard base.isLoadable(in: f), !base.isMoveOnly, let d = base.nominal as? StructDecl, !d.hasUnreferenceableStorage,
            let n = base.getNominalFields(in: f), n.count == 1 else { break }
      fields.append(e)
      address = e.struct
    }
    if fields.isEmpty { return }
    let b = Builder(before: s, c)
    var value = s.source
    for e in fields { value = b.createStruct(type: e.struct.type.objectType, elements: [value]) }
    b.createStore(source: value, destination: address, ownership: s.storeOwnership)
    kill(s)
  }

  // MARK: Borrows that aren't needed

  private func eliminate(_ b: BeginBorrowInst) {
    // They matter to diagnostics.
    if b.isLexical || b.isFromVarDecl || b.bridged.node.flags[NsilBit.isFixed] { return }
    let base = b.borrowedValue
    var ends: [Instruction] = []
    for u in b.uses.ignoreDebugUses {
      if u.instruction is EndBorrowInst { ends.append(u.instruction); continue }
      if u.endsLifetime || !u.canAccept(ownership: base.ownership) { return }
    }
    for e in ends { kill(e) }
    b.uses.replaceAll(with: base, c)
    kill(b)
  }
}

/// A guaranteed result that is returned from inside its borrow scope:
/// `return_borrow %result from_scopes (%borrow)` in place of the end_borrow.
private func soptReturnBorrows(_ f: Function, _ c: FunctionPassContext) {
  guard f.convention.hasGuaranteedResult, let r = f.returnInstruction as? ReturnInst, r.returnedValue.ownership == .guaranteed else { return }
  var scopes: [Value] = []
  for i in Array(r.returnedValue.getBorrowIntroducers(c)) {
    if case .functionArgument = i { continue }
    let v = i.value
    for u in Array(v.uses) where u.instruction is EndBorrowInst {
      scopes.append(v)
      c.erase(instruction: u.instruction)
    }
    for u in Array(v.uses) {
      if let o = u.instruction as? UncheckedOwnershipInst {
        o.uses.replaceAll(with: v, c)
        c.erase(instruction: o)
      }
    }
  }
  if scopes.isEmpty { return }
  _ = Builder(before: r, c).bridged.createReturnBorrow(r.returnedValue.bridged, scopes.map { $0.bridged })
  c.erase(instruction: r)
}

let soptSILGenCleanup = FunctionPass(name: "silgen-cleanup") { (f: Function, c: FunctionPassContext) in
  for i in f.instructions {
    switch i {
    case is BeginApplyInst: i.bridged.node.flags[NsilBit.unresolved] = false
    case is BeginAccessInst: i.bridged.node.flags[NsilBit.unresolved] = false
    case is EndFormalScopeInst: c.erase(instruction: i)
    default: break
    }
  }
  _ = c.removeDeadBlocks(in: f)
  soptReturnBorrows(f, c)
  // The scope of an access to an enum's payload would keep a borrow of it from being returned.
  for i in f.instructions {
    guard let a = i as? BeginAccessInst, let p = a.address as? UncheckedInPlaceEnumDataAddrInst else { continue }
    for e in Array(a.endAccessInstructions) { c.erase(instruction: e) }
    a.uses.replaceAll(with: p, c)
    c.erase(instruction: a)
  }
  if c.needBreakInfiniteLoops { breakInfiniteLoops(in: f, c) }
  completeLifetimes(in: f, includeTrivialVars: true, c)
  SoptCanonicalizer(f, c).run()
}
