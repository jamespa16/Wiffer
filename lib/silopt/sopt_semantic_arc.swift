// semantic-arc-opts (lib/SILOptimizer/SemanticARC): copies of what a guaranteed argument
// gives, which only meet in phis and aggregates and are destroyed there, are not needed: the
// argument lives as long as the function. The other parts of upstream's pass are in
// copy-propagation (joined lifetimes, redundant moves) and copy-to-borrow-optimization
// (copies that nothing consumes); what is new is what goes through phis. Upstream converts a
// phi if all that comes into it are copies; here whole webs of phis are converted, so also
// those of loops.

let soptSemanticARC = FunctionPass(name: "semantic-arc-opts") { (f: Function, c: FunctionPassContext) in
  if !f.hasOwnership { return }
  // What was a copy of a copy is one of an argument then.
  for _ in 0 ..< 10 {
    var webs = SoptOwnedWebs(f, c)
    if !webs.run() { return }
    updateGuaranteedPhis(in: f, c)
  }
}

private struct SoptOwnedWebs {
  private struct Node {
    let value: Value
    /// The values that come into a phi or an aggregate and are owned; empty: a copy.
    var incoming: [Operand] = []
    /// In the value's part of the web: what goes, and whose ownership changes.
    var destroys: [Instruction] = []
    var forwards: [Operand] = []
    /// How many of `incoming` come from a node.
    var known = 0
  }
  private let function: Function
  private let context: FunctionPassContext
  private var nodes: [Node] = []
  private var numbers: [ObjectIdentifier: Int] = [:]
  /// Union-find over nodes that a value flows between; and which of the sets can't be converted.
  private var parent: [Int] = []
  private var isBad: [Bool] = []

  init(_ f: Function, _ c: FunctionPassContext) { function = f; context = c }

  private mutating func add(_ v: Value, _ incoming: [Operand]) {
    numbers[ObjectIdentifier(v)] = nodes.count
    parent.append(nodes.count)
    isBad.append(v.type.isMoveOnly || v.type.isValueTypeWithDeinit)
    nodes.append(Node(value: v, incoming: incoming))
  }
  private mutating func root(_ n: Int) -> Int {
    var n = n
    while parent[n] != n { parent[n] = parent[parent[n]]; n = parent[n] }
    return n
  }
  private mutating func join(_ a: Int, _ b: Int) {
    let x = root(a), y = root(b)
    if x == y { return }
    parent[x] = y
    if isBad[x] { isBad[y] = true }
  }

  /// What a copy can be replaced by: borrowing it again changes nothing.
  private func source(_ x: CopyValueInst) -> Value {
    var v = x.fromValue
    while let b = v as? BeginBorrowInst { v = b.borrowedValue }
    return v
  }

  /// Everything that `v` borrows from lives until the function returns.
  private func livesForever(_ v: Value) -> Bool {
    if v.ownership != .guaranteed { return false }
    if soptBorrowedArgument(of: v) != nil { return true }
    var found = false
    for b in v.getBorrowIntroducers(context) {
      guard case .functionArgument = b else { return false }
      found = true
    }
    return found
  }

  private func canBecomeGuaranteed(_ i: Instruction, _ f: ForwardingInstruction) -> Bool {
    f.preservesReferenceCounts && f.canForwardGuaranteedValues && !f.forwardedResults.contains { $0.type.isValueTypeWithDeinit }
  }

  mutating func run() -> Bool {
    for b in function.blocks {
      for a in b.arguments where a.ownership == .owned {
        guard let phi = Phi(a) else { continue }
        let owned = phi.incomingOperands.filter { $0.value.ownership == .owned }
        // One that only gets literals has nothing to borrow from.
        if !owned.isEmpty { add(a, Array(owned)) }
      }
      for i in b.instructions {
        if let x = i as? CopyValueInst {
          if x.ownership == .owned && livesForever(source(x)) { add(x, []) }
        } else if i is StructInst || i is TupleInst {
          let owned = i.operands.filter { $0.value.ownership == .owned }
          if owned.count > 1, let f = i.nsilAsForwardingInstruction, canBecomeGuaranteed(i, f) { add(i as! SingleValueInstruction, Array(owned)) }
        }
      }
    }
    if !nodes.contains(where: { $0.value is CopyValueInst }) { return false }
    for n in nodes.indices where !follow(n) { isBad[root(n)] = true }
    for n in nodes.indices where nodes[n].known != nodes[n].incoming.count { isBad[root(n)] = true }
    var changed = false
    for n in nodes.indices where !isBad[root(n)] { convert(nodes[n]); changed = true }
    for n in nodes.indices where !isBad[root(n)] {
      guard let x = nodes[n].value as? CopyValueInst else { continue }
      x.uses.replaceAll(with: source(x), context)
      context.erase(instruction: x)
    }
    return changed
  }

  /// Finds what the node's value reaches. False: something needs an owned value.
  private mutating func follow(_ n: Int) -> Bool {
    var work = [nodes[n].value]
    while let v = work.popLast() {
      for u in v.uses {
        if u.isTypeDependent { continue }
        let i = u.instruction
        if !u.endsLifetime {
          if !(i is DebugValueInst) && !u.canAccept(ownership: .guaranteed) { return false }
          continue
        }
        if i is DestroyValueInst { nodes[n].destroys.append(i); continue }
        let target: Value? = i is BranchInst ? Phi(using: u)?.value : i as? SingleValueInstruction
        if let target, let m = numbers[ObjectIdentifier(target)], !nodes[m].incoming.isEmpty {
          nodes[m].known += 1
          join(n, m)
          continue
        }
        guard !(i is BranchInst), let f = i.nsilAsForwardingInstruction, canBecomeGuaranteed(i, f),
          i.operands.filter({ $0.value.ownership == .owned }).count == 1 else { return false }
        nodes[n].forwards.append(u)
        for r in f.forwardedResults where r.ownership == .owned { work.append(r) }
      }
    }
    return true
  }

  private func convert(_ n: Node) {
    for d in n.destroys { context.erase(instruction: d) }
    for u in n.forwards { u.changeOwnership(from: .owned, to: .guaranteed, context) }
    if n.incoming.isEmpty { return }
    if let a = n.value as? Argument { a.set(ownership: .guaranteed, context) }
    else if let f = n.value.definingInstruction?.nsilAsForwardingInstruction { f.setForwardingOwnership(to: .guaranteed, context) }
  }
}
