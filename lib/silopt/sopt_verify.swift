// The checks of lib/SIL/Verifier/SILVerifier.cpp that a pass can break and that don't need
// a type checker: blocks and terminators, branch arguments, use lists, that definitions
// dominate uses, stack nesting, and the lifetimes of owned and borrowed values.
// Near-linear in the size of the function.

/// Descriptions of what is wrong, at most `limit`.
func soptVerify(_ f: Function, _ manager: SoptPassManager, limit: Int = 20) -> [String] {
  var v = SoptVerifier(f)
  v.limit = limit
  v.run()
  return v.errors
}

private struct SoptVerifier {
  let function: NsilFunctionNode
  let blocks: SoptBlocks
  let graph: SoptGraph
  let dominators: SoptDomTree
  let deadEnds: SoptDeadEnds
  let hasOwnership: Bool
  var errors: [String] = []
  var limit = 20
  /// The position of each instruction, block after block.
  private var positions: [SwiftObject: Int32] = [:]

  init(_ f: Function) {
    function = f.bridged.node
    blocks = SoptBlocks(function)
    graph = blocks.graph()
    dominators = SoptDomTree(dominatorsOf: function)
    deadEnds = SoptDeadEnds(function)
    hasOwnership = f.hasOwnership
  }

  private mutating func fail(_ m: String, _ i: SwiftObject? = nil) {
    if errors.count < limit { errors.append(i.map { m + ": " + nsilDescribe(BridgedInstruction($0)) } ?? m) }
  }

  mutating func run() {
    if blocks.blocks.isEmpty { return }
    if nsilBlock(blocks.blocks[0]).firstPred != nil { fail("the entry block has predecessors") }
    checkStructure()
    // What follows walks along terminators and uses.
    if !errors.isEmpty { return }
    checkDominance()
    checkStack()
    if hasOwnership && errors.isEmpty { checkLifetimes() }
  }

  /// A field is one of a struct (a class has other instructions), and of its type.
  private mutating func checkField(_ i: SwiftObject, _ inst: NsilInstNode) {
    if inst.nsilKind != .structExtractInst && inst.nsilKind != .structElementAddrInst || inst.numOperands == 0 || inst.nsilOperands!.pointee.value == nil { return }
    let v = BridgedInstruction(i).instruction as! SingleValueInstruction, of = v.operands[0].value.type.bridged.nsilWithoutWrapper.type
    let index = (v as? StructExtractInst)?.fieldIndex ?? (v as! StructElementAddrInst).fieldIndex
    if !of.isStruct { return fail("a field of what is no struct", i) }
    guard let fields = of.getNominalFields(in: SwiftObject(function).getAs(Function.self)) else { return }
    if index < 0 || index >= fields.count { return fail("no such field", i) }
    if fields[index].objectType != v.type.objectType.bridged.nsilWithoutWrapper.type { fail("the field has another type", i) }
  }

  private mutating func checkStructure() {
    var n: Int32 = 0
    for b in blocks.blocks {
      let block = nsilBlock(b)
      if block.parent != SwiftObject(function) { fail("a block has another parent") }
      guard let last = block.last, nsilInst(last).nsilKind.category == .term else { fail("a block has no terminator"); continue }
      var next = block.first, previous: SwiftObject? = nil
      while let i = next {
        let inst = nsilInst(i)
        positions[i] = n
        n += 1
        if inst.parent != b { fail("an instruction has another parent", i) }
        if inst.nsilPrevious != previous { fail("the list of instructions is broken", i) }
        if inst.nsilKind.category == .term && i != last { fail("a terminator is not at the end", i) }
        for k in 0 ..< Int(inst.numOperands) {
          let o = inst.nsilOperands! + k
          if o.pointee.value == nil { fail("an operand has no value", i) }
          else if o.pointee.user != i { fail("an operand has another user", i) }
        }
        checkField(i, inst)
        previous = i
        next = inst.nsilNext
      }
      checkSuccessors(last)
    }
  }

  private mutating func checkSuccessors(_ t: SwiftObject) {
    let term = nsilInst(t)
    guard let e = term.extra, let s = e.successors else { return }
    for k in 0 ..< e.numSuccessors {
      guard let target = s[k].target else { fail("a successor is missing", t); continue }
      if nsilBlock(target).parent != SwiftObject(function) { fail("a successor is in another function", t); continue }
      if term.nsilKind == .branchInst {
        let phis = nsilBlock(target).nsilArguments
        if phis.count != Int(term.numOperands) { fail("a branch has the wrong number of arguments", t); continue }
        for (i, a) in phis.enumerated() where a.getAs(NsilValueNode.self).nsilValueType != term.nsilOperands![i].value!.getAs(NsilValueNode.self).nsilValueType {
          fail("a branch argument has another type than the phi", t)
        }
      }
    }
  }

  private mutating func checkDominance() {
    for b in blocks.blocks where dominators.isReachable(BridgedBasicBlock(b)) {
      var next = nsilBlock(b).first
      while let i = next {
        let inst = nsilInst(i)
        for k in 0 ..< Int(inst.numOperands) {
          let v = inst.nsilOperands![k].value!
          switch v.getAs(NsilValueNode.self).nodeKind {
          case .singleValueInstruction, .instruction, .multiValueResult:
            let d = v.getAs(NsilValueNode.self).nodeKind == .multiValueResult ? v.getAs(NsilOwnedValueNode.self).owner! : v
            guard let from = nsilInst(d).parent, let p = positions[d], let q = positions[i] else { fail("an operand is not in the function", i); continue }
            if from == b ? p >= q : !dominators.dominates(BridgedBasicBlock(from), BridgedBasicBlock(b)) {
              fail("an operand does not dominate its use", i)
            }
          case .argument, .functionArgument:
            guard let from = v.getAs(NsilOwnedValueNode.self).owner, nsilBlock(from).parent == SwiftObject(function) else {
              fail("an operand is not in the function", i); continue
            }
            if !dominators.dominates(BridgedBasicBlock(from), BridgedBasicBlock(b)) { fail("an argument does not dominate its use", i) }
          case .undef, .placeholder: break
          }
        }
        next = inst.nsilNext
      }
    }
  }

  /// Allocations nest, and a block sees the same stack from all sides (not at dead ends).
  private mutating func checkStack() {
    var states = [[SwiftObject]?](repeating: nil, count: graph.count)
    states[0] = []
    for n in graph.preorder(from: 0).nodes {
      guard var stack = states[Int(n)] else { continue }
      let b = blocks.blocks[Int(n)]
      var next = nsilBlock(b).first
      while let i = next {
        next = nsilInst(i).nsilNext
        let inst = BridgedInstruction(i)
        if inst.nsilStackAllocation != nil, inst.nsilIsNested { stack.append(i) }
        else if let a = inst.nsilStackDeallocation, a.nsilIsNested {
          if stack.last == a.obj { stack.removeLast() }
          else { fail("a stack deallocation is not that of the last allocation", i); return }
        } else if inst.nsilExitsFunction && !stack.isEmpty { fail("stack memory is not deallocated", i); return }
      }
      for k in graph.successorRange(Int(n)) {
        let s = Int(graph.successors[k])
        if let old = states[s] {
          if old != stack && !deadEnds.isDeadEnd(BridgedBasicBlock(blocks.blocks[s])) {
            fail("the stack differs between the predecessors of a block"); return
          }
        } else { states[s] = stack }
      }
    }
  }

  /// Each owned value is consumed once on every way that doesn't end in a dead end, and
  /// not used after that; the same for the scopes of borrows (LinearLifetimeChecker.cpp).
  private mutating func checkLifetimes() {
    // By block: 1 used in, 2 ended in, 4 live at the start; the list says what to reset.
    var marks = [UInt8](repeating: 0, count: graph.count), touched: [Int] = []
    var values: [SwiftObject] = []
    for b in blocks.blocks where dominators.isReachable(BridgedBasicBlock(b)) {
      if b != blocks.blocks[0] { values += nsilBlock(b).nsilArguments } else {
        values += nsilBlock(b).nsilArguments.filter { BridgedValue(obj: $0).getOwnership() == .Owned }
      }
      var next = nsilBlock(b).first
      while let i = next {
        let inst = nsilInst(i)
        if inst.nsilKind.category == .single { values.append(i) } else if let e = inst.extra { values += e.results }
        next = inst.nsilNext
      }
    }
    for p in values {
      let v = BridgedValue(obj: p).value, ownership = v.ownership
      if ownership != .owned { 
        guard ownership == .guaranteed, v is BeginBorrowInst || v is LoadBorrowInst else { continue }
      }
      defer { for t in touched { marks[t] = 0 }; touched = [] }
      checkOne(v, &marks, &touched)
      if errors.count >= limit { return }
    }
  }

  private mutating func checkOne(_ v: Value, _ marks: inout [UInt8], _ touched: inout [Int]) {
    let home = blocks.node(v.parentBlock.bridged)!
    let start: Int32 = v.definingInstruction.flatMap { positions[$0.bridged.obj] } ?? -1
    let what = v.ownership == .owned ? "an owned value" : "a borrowed value"
    func describe() -> String { nsilDescribe(v.bridged) }
    // The first end in each block, and the last use.
    var ends: [Int: (position: Int32, inst: SwiftObject)] = [:], uses: [(Int, Int32, SwiftObject)] = []
    for u in v.uses where !u.isTypeDependent {
      let i = u.instruction.bridged.obj
      guard let b = blocks.node(BridgedBasicBlock(nsilInst(i).parent!)), let at = positions[i] else { continue }
      if !dominators.isReachable(BridgedBasicBlock(blocks.blocks[b])) { continue }
      if u.endsLifetime {
        if ends[b] != nil { fail(what + " is consumed twice in a block, " + describe(), i); return }
        ends[b] = (at, i)
      } else {
        switch u.instruction {
        // The memory on the stack outlives the object.
        case is DebugValueInst, is DeallocStackRefInst: break
        case is BeginDeallocRefInst where u.index == 1: break
        // Not a use upstream (raw SIL has them after the end).
        case is EndFormalScopeInst: break
        default: uses.append((b, at, i))
        }
      }
    }
    if ends.isEmpty {
      // As upstream's checkValueWithoutLifetimeEndingUses: a conversion from unowned (blocks)
      // needs no end, and extend_lifetime stands for one that is left out.
      if let c = v as? UncheckedOwnershipConversionInst, c.operand.value.ownership == .unowned { return }
      if v.uses.contains(where: { $0.instruction is ExtendLifetimeInst }) { return }
      if !deadEnds.isDeadEnd(BridgedBasicBlock(blocks.blocks[home])) { fail(what + " is never consumed: " + describe()) }
      return
    }
    // Backwards from the ends to the definition: where the value is live.
    var work: [Int] = []
    func mark(_ b: Int, _ m: UInt8) { if marks[b] == 0 { touched.append(b) }; marks[b] |= m }
    for (b, e) in ends {
      mark(b, 2)
      if b != home || e.position < start { if marks[b] & 4 == 0 { mark(b, 4); work.append(b) } }
    }
    while let b = work.popLast() {
      for k in graph.predecessorRange(b) {
        let p = Int(graph.predecessors[k])
        if !dominators.isReachable(BridgedBasicBlock(blocks.blocks[p])) { continue }
        if marks[p] & 2 != 0, !(p == home && ends[p]!.position < start) {
          fail(what + " is consumed again after " + describe(), ends[p]!.inst)
          return
        }
        if p != home && marks[p] & 4 == 0 { mark(p, 4); work.append(p) }
        if marks[p] & 8 == 0 { mark(p, 8) }     // live at the end
      }
    }
    // From a block where it is live at the end, every way has to lead to an end.
    for b in touched where marks[b] & 8 != 0 {
      for k in graph.successorRange(b) {
        let s = Int(graph.successors[k])
        if marks[s] & 4 == 0 && !deadEnds.isDeadEnd(BridgedBasicBlock(blocks.blocks[s])) {
          fail(what + " leaks on one way: " + describe())
          return
        }
      }
    }
    for (b, at, i) in uses {
      if let e = ends[b], !(b == home && e.position < start) {
        if at > e.position && !(b == home && at < start) { fail(what + " is used after its end, " + describe(), i); return }
      } else if marks[b] & 8 == 0 && b != home && !deadEnds.isDeadEnd(BridgedBasicBlock(blocks.blocks[b])) {
        fail(what + " is used outside of its lifetime, " + describe(), i)
        return
      }
    }
  }
}
