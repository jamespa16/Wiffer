// "retain-sinking", "release-hoisting" and "late-release-hoisting"
// (lib/SILOptimizer/Transforms/ARCCodeMotion.cpp): retains go down and releases go up as far
// as they can, also over branches and merges, so that they meet and fewer paths run them.
//
// Both are one data flow, run in opposite directions. An operation moves past an instruction
// that doesn't block it, and from one block to the next if it comes from all blocks before.

let soptRetainSinking = FunctionPass(name: "retain-sinking") { (f: Function, c: FunctionPassContext) in
  if f.hasOwnership { return }
  var m = SoptCountMotion(f, c, isRetain: true, keepsLastReleases: false)
  m?.run()
}

/// Leaves the releases of owned arguments at the end, where their callers' passes look for them.
let soptReleaseHoisting = FunctionPass(name: "release-hoisting") { (f: Function, c: FunctionPassContext) in
  if f.hasOwnership { return }
  var m = SoptCountMotion(f, c, isRetain: false, keepsLastReleases: true)
  m?.run()
}

let soptLateReleaseHoisting = FunctionPass(name: "late-release-hoisting") { (f: Function, c: FunctionPassContext) in
  if f.hasOwnership { return }
  var m = SoptCountMotion(f, c, isRetain: false, keepsLastReleases: false)
  m?.run()
}

/// A set of small numbers.
private struct SoptBits: Equatable {
  var words: [UInt64]
  init(_ count: Int, _ all: Bool) {
    words = [UInt64](repeating: all ? ~0 : 0, count: (count + 63) / 64)
    if all && count % 64 != 0 { words[words.count - 1] = (1 << UInt64(count % 64)) - 1 }
  }
  subscript(_ i: Int) -> Bool {
    get { words[i / 64] >> UInt64(i % 64) & 1 != 0 }
    set { if newValue { words[i / 64] |= 1 << UInt64(i % 64) } else { words[i / 64] &= ~(1 << UInt64(i % 64)) } }
  }
  mutating func formIntersection(_ o: SoptBits) { for k in 0 ..< words.count { words[k] &= o.words[k] } }
  func forEach(_ body: (Int) -> Void) {
    for k in 0 ..< words.count {
      var w = words[k]
      while w != 0 { body(k * 64 + w.trailingZeroBitCount); w &= w - 1 }
    }
  }
}

private struct SoptCountMotion {
  private struct Entry {
    let instruction: Instruction
    /// The number of the value if this is one of the operations that move, or -1.
    let value: Int
  }
  private struct Point: Equatable { let value: Int; let place: Instruction
    static func == (a: Point, b: Point) -> Bool { a.value == b.value && a.place == b.place }
  }

  private let context: FunctionPassContext
  private let isRetain: Bool
  private let blocks: SoptBlocks
  private let graph: SoptGraph
  private var identity: SoptRCIdentity
  private var effects: SoptCountEffects
  /// Blocks in the direction of the movement.
  private var order: [Int32]
  private var isReachable: [Bool]
  private var values: [Value] = []
  private var entries: [Entry] = []
  private var ofBlock: [Range<Int>] = []
  /// Values that are arguments of a block.
  private var arguments: [Int: [Int]] = [:]
  private var points: [Point] = []

  /// Nil if there is nothing to move.
  init?(_ f: Function, _ c: FunctionPassContext, isRetain: Bool, keepsLastReleases: Bool) {
    func moves(_ i: Instruction) -> Bool {
      switch i.bridged.kind {
      case .strongRetainInst, .retainValueInst, .unownedRetainInst: return isRetain
      case .strongReleaseInst, .releaseValueInst, .unownedReleaseInst: return !isRetain
      default: return false
      }
    }
    if !f.instructions.contains(where: { moves($0) }) { return nil }
    context = c
    self.isRetain = isRetain
    blocks = SoptBlocks(f.bridged.node)
    graph = blocks.graph()
    identity = SoptRCIdentity(f, c)
    effects = SoptCountEffects(c)
    order = graph.postorder(from: 0)
    isReachable = [Bool](repeating: false, count: graph.count)
    if isRetain { order.reverse() }
    for n in order { isReachable[Int(n)] = true }
    // On a critical edge there is no place for an operation.
    for n in order where graph.successorRange(Int(n)).count > 1 {
      for i in graph.successorRange(Int(n)) where graph.predecessorRange(Int(graph.successors[i])).count > 1 { return nil }
    }
    for n in 0 ..< graph.count where !isReachable[n] && !graph.successorRange(n).isEmpty { return nil }

    var numbers: [ObjectIdentifier: Int] = [:]
    var definitions: Set<ObjectIdentifier> = []
    var last: Set<ObjectIdentifier> = []
    if keepsLastReleases { for r in SoptCountMotion.lastReleases(f, &identity) { last.insert(ObjectIdentifier(r)) } }
    for n in order {
      for i in BridgedBasicBlock(blocks.blocks[Int(n)]).block.instructions where moves(i) && !last.contains(ObjectIdentifier(i)) {
        let v = identity.root(of: i.operands[0].value)
        if v.type.isMoveOnly || numbers[ObjectIdentifier(v)] != nil { continue }
        numbers[ObjectIdentifier(v)] = values.count
        if let a = v as? Argument, let b = blocks.node(a.parentBlock.bridged) { arguments[b, default: []].append(values.count) }
        if let d = v.definingInstruction { definitions.insert(ObjectIdentifier(d)) }
        values.append(v)
      }
    }
    if values.isEmpty || values.count > 500 { return nil }
    ofBlock = [Range<Int>](repeating: 0 ..< 0, count: graph.count)
    for n in order {
      let start = entries.count
      for i in BridgedBasicBlock(blocks.blocks[Int(n)]).block.instructions {
        var v = -1
        if moves(i) && !last.contains(ObjectIdentifier(i)) { v = numbers[ObjectIdentifier(identity.root(of: i.operands[0].value))] ?? -1 }
        if v >= 0 || SoptCountEffects.isRelevant(i) || i is TermInst || !isRetain && definitions.contains(ObjectIdentifier(i)) {
          entries.append(Entry(instruction: i, value: v))
        }
      }
      ofBlock[Int(n)] = start ..< entries.count
    }
    effects.budget = 40_000 + 8 * entries.count
  }

  /// In each block that leaves the function, the releases of owned arguments that come last.
  private static func lastReleases(_ f: Function, _ identity: inout SoptRCIdentity) -> [Instruction] {
    var r: [Instruction] = []
    for b in f.blocks where b.terminator.isFunctionExiting {
      var i = b.terminator.previous
      while let x = i {
        i = x.previous
        if x is StrongReleaseInst || x is ReleaseValueInst {
          guard let a = identity.root(of: x.operands[0].value) as? FunctionArgument, a.convention == .directOwned else { break }
          r.append(x)
        } else if x.mayRelease { break }
      }
    }
    return r
  }

  mutating func run() {
    findPoints()
    move()
    if isRetain { removeBeforeTraps() }
  }

  private mutating func blocks(_ k: Int, _ v: Int) -> Bool {
    let e = entries[k], i = e.instruction
    if e.value == v { return true }
    if !isRetain {
      if let d = values[v].definingInstruction, d == i { return true }
      return effects.mayUse(i, values[v], k, Int32(v))
    }
    switch i.bridged.kind {
    case .returnInst, .throwInst, .throwAddrInst, .unwindInst, .unreachableInst: return true
    case .isUniqueInst, .beginCOWMutationInst, .destroyNotEscapedClosureInst: return true
    default: return effects.mayDecrement(i, values[v], k, Int32(v))
    }
  }

  private func before(_ n: Int) -> ArraySlice<Int32> {
    isRetain ? graph.predecessors[graph.predecessorRange(n)] : graph.successors[graph.successorRange(n)]
  }
  private func after(_ n: Int) -> ArraySlice<Int32> {
    isRetain ? graph.successors[graph.successorRange(n)] : graph.predecessors[graph.predecessorRange(n)]
  }

  private mutating func findPoints() {
    let count = values.count, none = SoptBits(count, false), all = SoptBits(count, true)
    // Where nothing leaves the function, releases don't come from the end.
    var starts = [SoptBits](repeating: none, count: graph.count)
    if isRetain { for n in order where n != 0 { starts[Int(n)] = all } } else {
      var work: [Int32] = [], seen = [Bool](repeating: false, count: graph.count)
      for n in order where BridgedBasicBlock(blocks.blocks[Int(n)]).block.terminator.isFunctionExiting { work.append(n) }
      while let n = work.popLast() {
        for i in graph.predecessorRange(Int(n)) {
          let p = Int(graph.predecessors[i])
          if !seen[p] { seen[p] = true; starts[p] = all; work.append(Int32(p)) }
        }
      }
    }
    func merged(_ n: Int, _ sets: [SoptBits]) -> SoptBits {
      var r: SoptBits? = nil
      for p in before(n) { if r == nil { r = sets[Int(p)] } else { r!.formIntersection(sets[Int(p)]) } }
      return r ?? none
    }

    // What could get here at most, to ask less.
    var most = starts
    for n in order {
      var s = merged(Int(n), most)
      for k in ofBlock[Int(n)] where entries[k].value >= 0 { s[entries[k].value] = true }
      most[Int(n)] = s
    }
    var made = [SoptBits](repeating: none, count: graph.count), stopped = made
    for n in order {
      let b = Int(n)
      func look(_ k: Int) {
        most[b].forEach { v in if blocks(k, v) { stopped[b][v] = true; made[b][v] = false } }
        if entries[k].value >= 0 { made[b][entries[k].value] = true; stopped[b][entries[k].value] = false }
      }
      if isRetain { for k in ofBlock[b] { look(k) } } else {
        for k in ofBlock[b].reversed() { look(k) }
        for v in arguments[b] ?? [] { stopped[b][v] = true; made[b][v] = false }
      }
    }
    func leaving(_ n: Int, _ s: SoptBits) -> SoptBits {
      var r = s
      for w in 0 ..< r.words.count { r.words[w] = r.words[w] & ~stopped[n].words[w] | made[n].words[w] }
      return r
    }
    var out = starts, isWaiting = isReachable
    var work = Array(order.reversed())
    while let n = work.popLast() {
      let b = Int(n)
      isWaiting[b] = false
      let s = leaving(b, merged(b, out))
      if s == out[b] { continue }
      out[b] = s
      for x in after(b) where isReachable[Int(x)] && !isWaiting[Int(x)] { isWaiting[Int(x)] = true; work.append(x) }
    }

    for n in order {
      let b = Int(n), block = BridgedBasicBlock(blocks.blocks[b]).block
      var s = merged(b, out)
      // What stops at the edge.
      for p in before(b) {
        let q = BridgedBasicBlock(blocks.blocks[Int(p)]).block
        out[Int(p)].forEach { v in if !s[v] { points.append(Point(value: v, place: isRetain ? q.terminator : q.instructions.first!)) } }
      }
      func step(_ k: Int) {
        let i = entries[k].instruction
        s.forEach { v in
          if !blocks(k, v) { return }
          s[v] = false
          if isRetain { points.append(Point(value: v, place: i)); return }
          if let next = i.next { points.append(Point(value: v, place: next)); return }
          for x in before(b) { points.append(Point(value: v, place: BridgedBasicBlock(blocks.blocks[Int(x)]).block.instructions.first!)) }
        }
        if entries[k].value >= 0 { s[entries[k].value] = true }
      }
      if isRetain { for k in ofBlock[b] { step(k) } } else {
        for k in ofBlock[b].reversed() { step(k) }
        for v in arguments[b] ?? [] where s[v] { points.append(Point(value: v, place: block.instructions.first!)); s[v] = false }
      }
    }
  }

  /// Also what was only computed for it.
  private func erase(_ i: Instruction) {
    var x: Instruction? = i.operands[0].value.definingInstruction
    context.erase(instruction: i)
    while let d = x, d.isTriviallyDead || d is LoadInst && !d.results.contains(where: { !$0.uses.isEmpty }) {
      x = nil
      for o in d.operands { if let y = o.value.definingInstruction { x = y; break } }
      context.erase(instruction: d)
    }
  }

  /// An operation on that value (not on something it was computed from or for) that is there
  /// already, maybe with others that move.
  private func existing(_ p: Point, _ isOld: [ObjectIdentifier: Int], _ kept: Set<ObjectIdentifier>) -> Instruction? {
    var i: Instruction? = isRetain ? p.place.previous : p.place
    while let x = i, let v = isOld[ObjectIdentifier(x)] {
      if v == p.value && x.operands[0].value == values[v] && !kept.contains(ObjectIdentifier(x)) { return x }
      i = isRetain ? x.previous : x.next
    }
    return nil
  }

  private mutating func move() {
    var isOld: [ObjectIdentifier: Int] = [:]
    for e in entries where e.value >= 0 { isOld[ObjectIdentifier(e.instruction)] = e.value }
    var kept: Set<ObjectIdentifier> = [], new: [Instruction] = []
    for p in points {
      if isRetain && soptIsInertTrap(p.place.parentBlock) { continue }
      // An operation that is there already stays.
      if let x = existing(p, isOld, kept) { kept.insert(ObjectIdentifier(x)); new.append(x); continue }
      let b = Builder(before: p.place, location: p.place.location.asAutoGenerated, context)
      let last = p.place.previous
      if isRetain { soptEmitRetain(values[p.value], b) } else { soptEmitRelease(values[p.value], b) }
      if let x = p.place.previous, x != last { new.append(x) }
    }
    for e in entries where e.value >= 0 && !kept.contains(ObjectIdentifier(e.instruction)) { erase(e.instruction) }
    if isRetain { return }
    for r in new where !r.isDeleted {
      guard let x = r.previous, x is StrongRetainInst || x is RetainValueInst || x is UnownedRetainInst else { continue }
      if identity.root(of: x.operands[0].value) != identity.root(of: r.operands[0].value) { continue }
      erase(x)
      erase(r)
    }
  }

  /// Where the program ends, nobody needs a reference.
  private func removeBeforeTraps() {
    for n in order {
      let b = BridgedBasicBlock(blocks.blocks[Int(n)]).block
      if !(b.terminator is UnreachableInst) { continue }
      var i = b.terminator.previous
      if let a = i?.nsilAsFullApplySite {
        guard let f = a.referencedFunction, f.isProgramTerminationPoint else { continue }
        i = i!.previous
      }
      while let x = i {
        i = x.previous
        if !x.mayHaveSideEffects { continue }
        if !(x is StrongRetainInst || x is RetainValueInst) { break }
        context.erase(instruction: x)
      }
    }
  }
}
