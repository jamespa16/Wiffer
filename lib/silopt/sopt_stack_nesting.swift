// Makes stack allocations nest again after a pass has inserted or moved some
// (lib/SILOptimizer/Utils/StackNesting.cpp, which has the proof): walks the blocks in an
// order that respects dominance with the stack of live allocations, and delays each
// deallocation until its allocation is on top.

enum SoptNestingChange { case none, instructions, blocks }

extension BridgedInstruction {
  /// The value that a deallocation has to name; nil if this allocates no stack
  /// (SILInstruction::getStackAllocation).
  var nsilStackAllocation: SwiftObject? {
    switch kind {
    case .allocStackInst, .allocPackInst, .allocPackMetadataInst: return obj
    case .allocRefInst, .allocRefDynamicInst: return AllocRefInstBase_canAllocOnStack() ? obj : nil
    case .partialApplyInst: return PartialApplyInst_isOnStack() && !getParent().getFunction().hasOwnership() ? obj : nil
    case .beginApplyInst:
      guard BeginApplyInst_isCalleeAllocated() else { return nil }
      return node.extra!.results[node.extra!.results.count - 1]
    case .builtinInst:
      switch BuiltinInst_getID() {
      case .StackAlloc, .UnprotectedStackAlloc, .StartAsyncLetWithLocalBuffer, .AddTaskLocalValue, .TaskAddPriorityEscalationHandler,
           .TaskAddCancellationHandler, .TaskAddCancellationHandlerWithReason, .TaskPushDeadline, .TaskCancellationScopePush:
        return obj
      default: return nil
      }
    default: return nil
    }
  }

  /// The allocation that this ends.
  var nsilStackDeallocation: BridgedInstruction? {
    switch kind {
    case .deallocStackInst, .deallocStackRefInst, .deallocPackInst, .deallocPackMetadataInst: break
    case .builtinInst:
      switch BuiltinInst_getID() {
      case .StackDealloc, .FinishAsyncLet, .RemoveTaskLocalValue, .TaskRemovePriorityEscalationHandler,
           .TaskRemoveCancellationHandler, .TaskPopDeadline, .TaskCancellationScopePop: break
      default: return nil
      }
    default: return nil
    }
    // StackDeallocation::getAllocationOperand: a variable for the address is a move of it.
    var v = operand(0).obj
    while v.getAs(NsilValueNode.self).nodeKind == .singleValueInstruction && nsilInst(v).nsilKind == .moveValueInst {
      v = nsilInst(v).nsilOperands![0].value!
    }
    guard let d = BridgedValue(obj: v).nsilDefiningInstruction, d.nsilStackAllocation != nil else { return nil }
    return d
  }

  var nsilIsNested: Bool {
    switch kind {
    case .allocStackInst: return !node.flags[NsilBit.stackNotNested]
    case .partialApplyInst, .allocRefInst, .allocRefDynamicInst, .allocPackMetadataInst: return !node.flags[NsilBit.notNested]
    default: return true
    }
  }
  fileprivate func setNotNested() {
    switch kind {
    case .allocStackInst: node.flags[NsilBit.stackNotNested] = true
    case .partialApplyInst, .allocRefInst, .allocRefDynamicInst, .allocPackMetadataInst: node.flags[NsilBit.notNested] = true
    default: break
    }
  }
  /// Its end has a meaning of its own and can't move past others.
  fileprivate var hasFixedDeallocation: Bool {
    guard kind == .builtinInst else { return false }
    let id = BuiltinInst_getID()
    return id != .StackAlloc && id != .UnprotectedStackAlloc
  }
}

extension BridgedValue {
  /// The instruction of which this is the, or a, result.
  var nsilDefiningInstruction: BridgedInstruction? {
    switch getKind() {
    case .SingleValueInstruction: return BridgedInstruction(obj)
    case .MultipleValueInstructionResult: return BridgedInstruction(obj.getAs(NsilOwnedValueNode.self).owner!)
    default: return nil
    }
  }
}

/// Regions of blocks from which the function can't be left: the strongly connected
/// components among the dead-end blocks (DeadEndEdges in BasicBlockUtils.cpp).
private struct SoptDeadEndRegions {
  private(set) var region: [Int32]      // by node; -1 none, -2 not reachable
  private(set) var remaining: [Int32] = []

  init(_ g: SoptGraph, _ isDeadEnd: (Int) -> Bool) {
    region = [Int32](repeating: -2, count: g.count)
    for n in g.preorder(from: 0).nodes { region[Int(n)] = -1 }
    // Reverse edges among components: number them by the order in which Tarjan ends them.
    let component = g.components()
    var numbers: [Int32: Int32] = [:]
    for i in 0 ..< g.count where region[i] == -1 && isDeadEnd(i) {
      if let r = numbers[component[i]] { region[i] = r } else {
        region[i] = Int32(remaining.count)
        numbers[component[i]] = region[i]
        remaining.append(0)
      }
    }
    for i in 0 ..< g.count where region[i] != -2 {
      for k in g.successorRange(i) {
        let r = region[Int(g.successors[k])]
        if r >= 0 && r != region[i] { remaining[Int(r)] += 1 }
      }
    }
  }
  func enters(_ from: Int, _ to: Int) -> Int? { region[to] >= 0 && region[to] != region[from] ? Int(region[to]) : nil }
  /// True: this was the last edge into the region.
  mutating func visit(_ r: Int) -> Bool { remaining[r] -= 1; return remaining[r] == 0 }
}

private struct SoptStackState {
  enum Status { case allocated, notNested, pending, deallocated, lost }
  var stack: [(allocation: BridgedInstruction, status: Status)] = []

  /// Two ways into a region that can't be left: what differs stays allocated for good.
  mutating func merge(_ o: SoptStackState) {
    var same = stack.count == o.stack.count
    if same { for i in stack.indices where stack[i].allocation.obj != o.stack[i].allocation.obj || stack[i].status != o.stack[i].status { same = false; break } }
    if same { return }
    var n = min(stack.count, o.stack.count)
    while n > 0 && stack[n - 1].allocation.obj != o.stack[n - 1].allocation.obj { n -= 1 }
    stack.removeLast(stack.count - n)
    for i in 0 ..< n { stack[i].status = .lost }
  }
}

func soptFixStackNesting(_ f: BridgedFunction) -> SoptNestingChange {
  let node = f.node, module = node.module
  let blocks = SoptBlocks(node), graph = blocks.graph()
  if graph.count == 0 { return .none }
  let dead = SoptDeadEnds(node)
  var regions = SoptDeadEndRegions(graph) { dead.isDeadEnd(BridgedBasicBlock(blocks.blocks[$0])) }
  var regionStates = [SoptStackState?](repeating: nil, count: regions.remaining.count)
  var visited = [Bool](repeating: false, count: graph.count)
  var work: [(Int, SoptStackState)] = [(0, SoptStackState())]
  var unnested: [BridgedInstruction] = [], changed = false
  visited[0] = true

  func deallocate(_ a: BridgedInstruction, before: SwiftObject?, in block: SwiftObject, _ loc: NsilLocation) {
    let v = a.nsilStackAllocation!
    let i: SwiftObject
    switch a.kind {
    case .allocRefInst, .allocRefDynamicInst: i = module.makeInst(.deallocStackRefInst, loc, operands: [v])
    case .allocPackInst: i = module.makeInst(.deallocPackInst, loc, operands: [v])
    case .allocPackMetadataInst: i = module.makeInst(.deallocPackMetadataInst, loc, operands: [v])
    case .builtinInst:
      i = module.makeInst(.builtinInst, loc, operands: [v], type: BridgedType(module.ast.tupleType([])))
      nsilInst(i).setPayload(module.ast.string("stackDealloc"))
      nsilInst(i).flags[NsilBit.builtinID] = Int(BridgedInstruction.BuiltinValueKind.StackDealloc.rawValue)
    default: i = module.makeInst(.deallocStackInst, loc, operands: [v])
    }
    module.insert(i, in: block, before: before)
    changed = true
  }

  while var (b, state) = work.popLast() {
    while true {
      var next = nsilBlock(blocks.blocks[b]).first
      while let p = next {
        next = nsilInst(p).nsilNext
        let i = BridgedInstruction(p)
        if i.nsilStackAllocation != nil {
          if i.nsilIsNested { state.stack.append((i, .allocated)) }
          continue
        }
        guard let a = i.nsilStackDeallocation, a.nsilIsNested, !state.stack.isEmpty else { continue }
        let top = state.stack.count - 1, loc = i.node.nsilLocation, block = i.node.parent!
        if state.stack[top].allocation.obj == a.obj {
          if state.stack[top].status == .lost { module.eraseInst(p); changed = true; continue }
          state.stack.removeLast()
          // Now what waited below it.
          while let e = state.stack.last, e.status == .pending || e.status == .deallocated {
            state.stack.removeLast()
            if e.status == .pending { deallocate(e.allocation, before: next, in: block, loc) }
          }
          continue
        }
        // Verified SIL has the allocation on the stack; what isn't there stays as it is.
        guard let at = state.stack.lastIndex(where: { $0.allocation.obj == a.obj }) else { continue }
        switch state.stack[at].status {
        case .allocated where a.hasFixedDeallocation:
          state.stack[at].status = .deallocated
          var k = top
          while k > at {
            switch state.stack[k].status {
            case .pending:
              deallocate(state.stack[k].allocation, before: p, in: block, loc)
              state.stack[k].status = .deallocated
            case .allocated:
              unnested.append(state.stack[k].allocation)
              state.stack[k].status = .notNested
            default: break
            }
            k -= 1
          }
          continue
        case .allocated: state.stack[at].status = .pending
        case .notNested: state.stack[at].status = .deallocated; continue
        default: break
        }
        module.eraseInst(p)
        changed = true
      }

      var following = -1
      for k in graph.successorRange(b) {
        let s = Int(graph.successors[k])
        if let r = regions.enters(b, s) {
          let isLast = regions.visit(r)
          var merged = state
          if let old = regionStates[r] { merged = old; merged.merge(state) }
          if !isLast { regionStates[r] = merged; continue }
          visited[s] = true
          if regionStates[r] != nil { regionStates[r] = nil; work.append((s, merged)); continue }
        } else {
          if visited[s] { continue }
          visited[s] = true
        }
        if following < 0 { following = s } else { work.append((s, state)) }
      }
      if following < 0 { break }
      b = following
    }
  }
  for a in unnested { a.setNotNested(); changed = true }
  return changed ? .instructions : .none
}
