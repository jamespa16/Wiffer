// "arc-sequence-opts" (lib/SILOptimizer/ARC): retains and releases that keep an object alive
// that lives anyway go in pairs, across blocks and around loops.
//
// A value is followed upwards from its releases and downwards from its retains, each time
// to the nearest operation of the other kind. A set of retains and a set of releases that
// lead only to each other can go if, on the way, nothing gives a reference away before a
// use that needs it, or if another reference is known to be there all the time. Loops are
// done from the inside out; around a loop, what is in it happens in any order.

let soptARCSequence = FunctionPass(name: "arc-sequence-opts") { (f: Function, c: FunctionPassContext) in
  if f.hasOwnership || f.isGlobalInitOnceFunction { return }
  guard var p = SoptPairing(f, c) else { return }
  p.run()
}

/// What is known about one value at one place.
private struct SoptCountState {
  /// Upwards: a release; a use above it; something above that use that may give a reference
  /// away. Downwards: a retain; something that may give one away; a use below that.
  enum Place: UInt8 { case none, start, first, second }
  var place = Place.start
  /// Another reference exists, whatever happens between the operations.
  var isKnownSafe = false
  /// Upwards: something below needs the value.
  var hasUserBelow = false
  /// The value starts here with one reference; there is no operation to remove.
  var isEntrance = false
  /// Upwards, with `none`: an operation below that stays.
  var staysBelow = false
  /// The operations, in increasing order.
  var changes: [Int32] = []

  mutating func merge(_ o: SoptCountState) -> Bool {
    if place == .none || o.place == .none || isEntrance != o.isEntrance { return false }
    if o.place.rawValue > place.rawValue { place = o.place }
    isKnownSafe = isKnownSafe && o.isKnownSafe
    hasUserBelow = hasUserBelow && o.hasUserBelow
    if changes == o.changes { return true }
    var all: [Int32] = [], i = 0, k = 0
    all.reserveCapacity(changes.count + o.changes.count)
    while i < changes.count || k < o.changes.count {
      if k == o.changes.count || i < changes.count && changes[i] < o.changes[k] { all.append(changes[i]); i += 1; continue }
      if i < changes.count && changes[i] == o.changes[k] { i += 1 }
      all.append(o.changes[k])
      k += 1
    }
    changes = all
    return true
  }

  func contains(_ i: Int32) -> Bool {
    var low = 0, high = changes.count
    while low < high {
      let m = (low + high) / 2
      if changes[m] < i { low = m + 1 } else { high = m }
    }
    return low < changes.count && changes[low] == i
  }
}

/// The values that are followed at one place, by number.
private struct SoptCountStates {
  var values: [Int32] = []
  var states: [SoptCountState] = []

  func index(_ v: Int32) -> (at: Int, isThere: Bool) {
    var low = 0, high = values.count
    while low < high {
      let m = (low + high) / 2
      if values[m] < v { low = m + 1 } else { high = m }
    }
    return (low, low < values.count && values[low] == v)
  }
  mutating func set(_ v: Int32, _ s: SoptCountState) {
    let (k, isThere) = index(v)
    if isThere { states[k] = s; return }
    values.insert(v, at: k)
    states.insert(s, at: k)
  }
  mutating func remove(at k: Int) { values.remove(at: k); states.remove(at: k) }

  mutating func merge(_ o: SoptCountStates) {
    var n = 0, k = 0
    for i in 0 ..< values.count {
      while k < o.values.count && o.values[k] < values[i] { k += 1 }
      if k == o.values.count || o.values[k] != values[i] || !states[i].merge(o.states[k]) { continue }
      if n != i { values[n] = values[i]; states[n] = states[i] }
      n += 1
    }
    values.removeSubrange(n...)
    states.removeSubrange(n...)
  }
}

private struct SoptPairing {
  private enum Kind: UInt8 { case retain, release, entrance, autoreleasePool, other }
  private struct Entry {
    let instruction: Instruction
    let kind: Kind
    /// The number of the value that is counted, or -1.
    let value: Int32
  }
  /// A block, or a loop as a whole.
  private enum Region { case block(Int), loop(Int32) }

  private let context: FunctionPassContext
  private let blocks: SoptBlocks
  private let graph: SoptGraph
  private let loops: SoptLoops
  private var effects: SoptCountEffects

  private var values: [Value] = []
  /// A guaranteed argument, or loaded from one: the caller has a reference.
  private var isKeptByCaller: [Bool] = []
  private var entries: [Entry] = []
  /// The entries of each block; those of loops when they are done.
  private var ofBlock: [Range<Int>] = []
  private var isGone: [Bool] = []
  /// Retains and releases inside loops that nothing was found for.
  private var isUnmatched: [Bool] = []
  private var ownedArguments: [Int32] = []

  private var isTrap: [Bool] = []
  private var isReachable: [Bool]
  private var order: [Int32]

  // For each retain what was found below, for each release what was found above.
  private var found: [SoptCountState?] = []
  private var matched: [Int32] = []
  /// How many more values are looked at, all in all. After that nothing is known anywhere.
  private var budget = 0

  /// Nil if there is nothing to pair, or if the function is out of the ordinary.
  init?(_ f: Function, _ c: FunctionPassContext) {
    context = c
    effects = SoptCountEffects(c)
    let tree = BridgedPassContext(c._bridged).manager.loops(f)
    blocks = tree.blocks
    loops = tree.loops
    graph = blocks.graph()
    isReachable = [Bool](repeating: false, count: blocks.blocks.count)
    order = []
    var hasRetain = false, hasRelease = false
    for i in f.instructions {
      if i is StrongRetainInst || i is RetainValueInst { hasRetain = true }
      if i is StrongReleaseInst || i is ReleaseValueInst { hasRelease = true }
    }
    if !hasRetain || !hasRelease { return nil }

    order = graph.postorder(from: 0).reversed()
    var place = [Int32](repeating: -1, count: graph.count)
    for (k, n) in order.enumerated() { place[Int(n)] = Int32(k); isReachable[Int(n)] = true }
    for n in order {
      for i in graph.successorRange(Int(n)) {
        let s = Int(graph.successors[i])
        if place[s] > place[Int(n)] { continue }
        // Every way back has to go to the header of a loop.
        let l = loops.loopOf[s]
        if l < 0 || Int(loops.loops[Int(l)].header) != s || !loops.contains(l, node: Int(n)) { return nil }
      }
    }
    if !collect(f) { return nil }
  }

  /// Numbers the values that have both retains and releases, and what matters to them.
  private mutating func collect(_ f: Function) -> Bool {
    var identity = SoptRCIdentity(f, context)
    var numbers: [ObjectIdentifier: Int32] = [:]
    var hasRetain: [Bool] = [], hasRelease: [Bool] = []
    func number(_ v: Value, _ values: inout [Value]) -> Int {
      if let n = numbers[ObjectIdentifier(v)] { return Int(n) }
      numbers[ObjectIdentifier(v)] = Int32(values.count)
      values.append(v)
      hasRetain.append(false)
      hasRelease.append(false)
      return values.count - 1
    }
    var all: [Value] = []
    for n in order {
      for i in BridgedBasicBlock(blocks.blocks[Int(n)]).block.instructions {
        if i is StrongRetainInst || i is RetainValueInst { hasRetain[number(identity.root(of: i.operands[0].value), &all)] = true }
        if i is StrongReleaseInst || i is ReleaseValueInst { hasRelease[number(identity.root(of: i.operands[0].value), &all)] = true }
      }
    }
    var new = [Int32](repeating: -1, count: all.count)
    for k in 0 ..< all.count where hasRetain[k] && hasRelease[k] {
      new[k] = Int32(values.count)
      values.append(all[k])
      var isKept = false
      if let a = all[k] as? FunctionArgument, a.convention == .directGuaranteed { isKept = true }
      if let l = all[k] as? LoadInst, let a = identity.root(of: l.address) as? FunctionArgument, a.convention == .indirectInGuaranteed { isKept = true }
      isKeptByCaller.append(isKept)
    }
    if values.isEmpty { return false }
    func followed(_ v: Value) -> Int32 { numbers[ObjectIdentifier(v)].map { new[Int($0)] } ?? -1 }

    ofBlock = [Range<Int>](repeating: 0 ..< 0, count: graph.count)
    isTrap = [Bool](repeating: false, count: graph.count)
    for n in order {
      let b = BridgedBasicBlock(blocks.blocks[Int(n)]).block
      if soptIsInertTrap(b) { isTrap[Int(n)] = true; continue }
      let start = entries.count
      for i in b.instructions {
        var kind = Kind.other, v: Int32 = -1
        switch i.bridged.kind {
        case .strongRetainInst, .retainValueInst:
          kind = .retain
          v = followed(identity.root(of: i.operands[0].value))
        case .strongReleaseInst, .releaseValueInst:
          kind = .release
          v = followed(identity.root(of: i.operands[0].value))
        case .allocRefInst, .allocRefDynamicInst, .allocBoxInst, .partialApplyInst:
          v = followed(i as! SingleValueInstruction)
          if v >= 0 { kind = .entrance }
        case .applyInst:
          let a = unsafeDowncast(i, to: ApplyInst.self)
          if let n = a.referencedFunction?.name, n == "objc_autoreleasePoolPush" || n == "objc_autoreleasePoolPop" {
            kind = .autoreleasePool
            break
          }
          v = followed(a)
          if v >= 0 {
            if a.functionConvention.resultsWithError.contains(where: { $0.convention == .owned }) { kind = .entrance } else { v = -1 }
          }
        default: break
        }
        if kind == .other && !SoptCountEffects.isRelevant(i) { continue }
        entries.append(Entry(instruction: i, kind: kind, value: v))
      }
      ofBlock[Int(n)] = start ..< entries.count
    }
    for a in f.entryBlock.arguments {
      if let x = a as? FunctionArgument, x.convention == .directOwned, followed(a) >= 0 { ownedArguments.append(followed(a)) }
    }
    isGone = [Bool](repeating: false, count: entries.count)
    isUnmatched = isGone
    // So that the time doesn't grow with the square of the function.
    budget = 200_000 + 40 * entries.count
    effects.budget = 20_000 + 4 * entries.count
    found = [SoptCountState?](repeating: nil, count: entries.count)
    return true
  }

  mutating func run() {
    // Inner loops first.
    var work: [(loop: Int32, isDone: Bool)] = loops.outermost.map { ($0, false) }
    while let (l, isDone) = work.popLast() {
      if !isDone {
        work.append((l, true))
        for i in loops.loops[Int(l)].inner { work.append((i, false)) }
        continue
      }
      process(l)
    }
    process(-1)
  }

  // MARK: One loop, or what is in no loop (-1)

  private mutating func process(_ l: Int32) {
    var regions: [Region] = []
    for n in l < 0 ? order : loops.loops[Int(l)].nodes {
      let m = loops.loopOf[Int(n)]
      if m == l { if !isTrap[Int(n)] { regions.append(.block(Int(n))) } } else if loops.loops[Int(m)].parent == l && loops.loops[Int(m)].header == n {
        regions.append(.loop(m))
      }
    }
    // In what is left after one round there can be new pairs: nested ones.
    while true {
      var isNested = false
      up(l, regions, &isNested)
      down(l, regions, &isNested)
      let hasPairs = pair()
      if l >= 0 {
        for r in regions {
          guard case .block(let n) = r else { continue }
          for i in ofBlock[n] where !isGone[i] && (entries[i].kind == .retain || entries[i].kind == .release) {
            isUnmatched[i] = found[i] == nil
          }
        }
      }
      for i in matched { found[Int(i)] = nil }
      matched.removeAll(keepingCapacity: true)
      if !isNested || !hasPairs { break }
    }
  }

  /// The place of a block among the regions of `l`: the loop around it there, or itself.
  private func region(of n: Int, in l: Int32) -> Int {
    var m = loops.loopOf[n]
    if m == l { return n }
    while loops.loops[Int(m)].parent != l { m = loops.loops[Int(m)].parent }
    return Int(loops.loops[Int(m)].header)
  }

  private mutating func up(_ l: Int32, _ regions: [Region], _ isNested: inout Bool) {
    var above = [Int: SoptCountStates](minimumCapacity: regions.count)
    let header = l < 0 ? -1 : Int(loops.loops[Int(l)].header)
    for r in regions.reversed() {
      var s: SoptCountStates? = nil
      var isLost = false
      func merge(_ t: Int) {
        if isLost || isTrap[t] { return }
        if t == header || l >= 0 && !loops.contains(l, node: t) { isLost = true; return }
        guard let x = above[region(of: t, in: l)] else { isLost = true; return }
        budget -= x.values.count
        if s == nil { s = x } else { s!.merge(x) }
      }
      switch r {
      case .block(let n):
        for i in graph.successorRange(n) { merge(Int(graph.successors[i])) }
        var x = isLost ? SoptCountStates() : s ?? SoptCountStates()
        upBlock(n, &x, &isNested)
        above[n] = x
      case .loop(let m):
        for n in loops.loops[Int(m)].nodes {
          for i in graph.successorRange(Int(n)) where !loops.contains(m, node: Int(graph.successors[i])) { merge(Int(graph.successors[i])) }
        }
        var x = isLost ? SoptCountStates() : s ?? SoptCountStates()
        passLoop(m, &x, isUp: true)
        above[Int(loops.loops[Int(m)].header)] = x
      }
    }
  }

  private mutating func down(_ l: Int32, _ regions: [Region], _ isNested: inout Bool) {
    var below = [Int: SoptCountStates](minimumCapacity: regions.count)
    for r in regions {
      var n = 0, inside: Int32 = -1
      switch r {
      case .block(let b): n = b
      case .loop(let m): inside = m; n = Int(loops.loops[Int(m)].header)
      }
      var x = SoptCountStates()
      if l < 0 && n == 0 {
        for v in ownedArguments { x.set(v, SoptCountState(isEntrance: true)) }
      }
      let isHeader = l >= 0 && Int(loops.loops[Int(l)].header) == n
      if !isHeader {
        var s: SoptCountStates? = nil
        for i in graph.predecessorRange(n) {
          let p = Int(graph.predecessors[i])
          if inside >= 0 && loops.contains(inside, node: p) { continue }
          guard isReachable[p], let y = below[region(of: p, in: l)] else { s = SoptCountStates(); break }
          budget -= y.values.count
          if s == nil { s = y } else { s!.merge(y) }
        }
        if let s { x = s }
      }
      if inside >= 0 { passLoop(inside, &x, isUp: false) } else { downBlock(n, &x, &isNested) }
      below[n] = x
    }
  }

  private mutating func upBlock(_ n: Int, _ s: inout SoptCountStates, _ isNested: inout Bool) {
    for i in ofBlock[n].reversed() where !isGone[i] {
      let e = entries[i]
      if e.kind == .autoreleasePool { s = SoptCountStates(); continue }
      if e.value >= 0 {
        let (k, isThere) = s.index(e.value)
        if e.kind == .release {
          var x = SoptCountState(changes: [Int32(i)])
          if isThere {
            let old = s.states[k]
            // The release below needs a reference after this one.
            let isFollowed = old.place != .none || old.staysBelow
            if isFollowed { isNested = true }
            x.isKnownSafe = isFollowed || old.hasUserBelow
            x.hasUserBelow = old.hasUserBelow
          }
          if isKeptByCaller[Int(e.value)] { x.isKnownSafe = true }
          s.set(e.value, x)
        } else if e.kind == .retain && isThere && s.states[k].place != .none {
          let old = s.states[k]
          found[i] = old
          matched.append(Int32(i))
          s.states[k] = SoptCountState(place: .none, hasUserBelow: old.hasUserBelow, staysBelow: old.place == .second && !old.isKnownSafe)
        }
      }
      pass(i, &s, isUp: true)
    }
  }

  private mutating func downBlock(_ n: Int, _ s: inout SoptCountStates, _ isNested: inout Bool) {
    for i in ofBlock[n] where !isGone[i] {
      let e = entries[i]
      if e.kind == .autoreleasePool { s = SoptCountStates(); continue }
      if e.value >= 0 {
        let (k, isThere) = s.index(e.value)
        switch e.kind {
        case .entrance: s.set(e.value, SoptCountState(isEntrance: true))
        case .retain:
          if isThere { isNested = true }
          s.set(e.value, SoptCountState(isKnownSafe: isThere && s.states[k].place == .start, changes: [Int32(i)]))
        case .release:
          if !isThere { break }
          if !s.states[k].isEntrance { found[i] = s.states[k]; matched.append(Int32(i)) }
          s.remove(at: k)
        case .autoreleasePool, .other: break
        }
      }
      pass(i, &s, isUp: false)
    }
  }

  // MARK: What an instruction means for the values

  private mutating func pass(_ i: Int, _ s: inout SoptCountStates, isUp: Bool) {
    let e = entries[i]
    budget -= s.values.count
    if budget < 0 { s = SoptCountStates(); return }
    for k in 0 ..< s.values.count where s.values[k] != e.value {
      let v = s.values[k]
      let place = s.states[k].place
      if place == .none { continue }
      if place != .second {
        let x = values[Int(v)], instruction = e.instruction
        let canDecrement = effects.mayDecrement(instruction, x, i, v)
        if canDecrement && effects.mayNeedThroughout(instruction, x, i, v) {
          noteUser(e, v, &s.states[k], isUp)
          s.states[k].place = .second
        } else if isUp ? place == .first : place == .start {
          if canDecrement { s.states[k].place = isUp ? .second : .first }
        } else if effects.mayUse(instruction, x, i, v) {
          noteUser(e, v, &s.states[k], isUp)
          s.states[k].place = isUp ? .first : .second
        }
      }
      checkSafety(i, v, &s.states[k], isUp, isMatched: found[i] != nil)
    }
  }

  private mutating func passLoop(_ l: Int32, _ s: inout SoptCountStates, isUp: Bool) {
    if s.values.isEmpty { return }
    for n in loops.loops[Int(l)].nodes {
      for i in ofBlock[Int(n)] where !isGone[i] {
        let e = entries[i]
        if e.kind == .autoreleasePool { s = SoptCountStates(); return }
        budget -= s.values.count
        if budget < 0 { s = SoptCountStates(); return }
        for k in 0 ..< s.values.count {
          let v = s.values[k], x = values[Int(v)]
          let place = s.states[k].place
          if place == .none { continue }
          if place != .second {
            if effects.mayDecrement(e.instruction, x, i, v) || effects.mayNeedThroughout(e.instruction, x, i, v) {
              s.states[k].place = .second
            } else if place == (isUp ? .start : .first) && effects.mayUse(e.instruction, x, i, v) {
              noteUser(e, v, &s.states[k], isUp)
              s.states[k].place = isUp ? .first : .second
            }
          }
          checkSafety(i, v, &s.states[k], isUp, isMatched: !isUnmatched[i])
        }
      }
    }
  }

  private func noteUser(_ e: Entry, _ v: Int32, _ s: inout SoptCountState, _ isUp: Bool) {
    if !isUp || e.kind != .other { return }
    guard let a = e.instruction as? ApplyInst else { return }
    for o in a.argumentOperands where o.value == values[Int(v)] { s.hasUserBelow = true }
  }

  /// Another reference is no argument if it may belong to an operation without a partner
  /// on what may be the same object.
  private func checkSafety(_ i: Int, _ v: Int32, _ s: inout SoptCountState, _ isUp: Bool, isMatched: Bool) {
    if !s.isKnownSafe || isMatched || entries[i].kind != (isUp ? .retain : .release) { return }
    let o = entries[i].instruction.operands[0].value
    if entries[i].value == v || effects.mayAlias(o, values[Int(v)]) { s.isKnownSafe = false }
  }

  // MARK: Pairs

  /// Removes the sets that belong together. Whether there were any.
  private mutating func pair() -> Bool {
    var hasPairs = false
    for start in matched where entries[Int(start)].kind == .retain && found[Int(start)] != nil {
      var sets: (retains: [Int32], releases: [Int32]) = ([start], [])
      var seen: Set<Int32> = [start]
      var new = [start]
      var isKnownSafe = true, canMove = true, isClosed = true
      search: while let i = new.popLast() {
        guard let s = found[Int(i)] else { isClosed = false; break }
        isKnownSafe = isKnownSafe && s.isKnownSafe
        canMove = canMove && s.place != .second
        for k in s.changes {
          guard let o = found[Int(k)], o.contains(i) else { isClosed = false; break search }
          if !seen.insert(k).inserted { continue }
          if entries[Int(k)].kind == .retain { sets.retains.append(k) } else { sets.releases.append(k) }
          new.append(k)
        }
      }
      if !isClosed || !isKnownSafe && !canMove || sets.releases.isEmpty { continue }
      hasPairs = true
      for k in sets.retains + sets.releases {
        isGone[Int(k)] = true
        found[Int(k)] = nil
        context.erase(instruction: entries[Int(k)].instruction)
      }
    }
    return hasPairs
  }
}
