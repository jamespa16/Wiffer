// Where the parts of a noncopyable variable are alive: what the move checker works with
// (lib/SIL/Utils/FieldSensitivePrunedLiveness.cpp). The parts are numbered: the leaves of a
// struct or tuple; for an enum those of each payload and one for its tag; and one more behind
// the others for a type's own deinit.

/// A set of parts.
struct SoptParts: Equatable {
  private var words: [UInt64]
  let count: Int

  init(count n: Int) { count = n; words = Array(repeating: 0, count: (n + 63) / 64) }
  init(count n: Int, _ range: Range<Int>) { self.init(count: n); insert(range) }

  func contains(_ i: Int) -> Bool { i < count && words[i >> 6] >> UInt64(i & 63) & 1 != 0 }
  mutating func insert(_ i: Int) { words[i >> 6] |= 1 << UInt64(i & 63) }
  mutating func insert(_ r: Range<Int>) { for i in r where i < count { insert(i) } }
  mutating func formUnion(_ o: SoptParts) { for i in words.indices { words[i] |= o.words[i] } }
  mutating func subtract(_ o: SoptParts) { for i in words.indices { words[i] &= ~o.words[i] } }
  func intersects(_ o: SoptParts) -> Bool { words.indices.contains { words[$0] & o.words[$0] != 0 } }
  var isEmpty: Bool { words.allSatisfy { $0 == 0 } }
  var isAll: Bool { numbers.count == count }
  var numbers: [Int] {
    var r: [Int] = []
    for (i, w) in words.enumerated() {
      var w = w
      while w != 0 { r.append(i << 6 + w.trailingZeroBitCount); w &= w - 1 }
    }
    return r
  }
}

/// How many parts types have.
struct SoptPartCounts {
  let function: Function
  private var known: [Type: Int] = [:]
  /// More than any real type has. Such a one counts as a single part.
  private static let limit = 1 << 16

  init(_ f: Function) { function = f }

  /// The stored properties or elements, if the parts of the type can be told apart.
  func fields(_ t: Type) -> [Type]? {
    if t.isTuple { return Array(t.tupleElements) }
    guard let s = t.nominal as? StructDecl, !s.hasUnreferenceableStorage, let f = t.getNominalFields(in: function) else { return nil }
    return Array(f)
  }
  /// In order; nil for a case without a payload.
  func payloads(_ t: Type) -> [Type?]? {
    guard t.nominal is EnumDecl, let cases = t.getEnumCases(in: function) else { return nil }
    var r: [Type?] = []
    for c in cases { r.append(c.payload) }
    return r
  }
  static func hasDeinit(_ t: Type) -> Bool { t.isMoveOnly && t.nominal?.valueTypeDestructor != nil && !(t.nominal is ClassDecl) }

  mutating func count(_ type: Type) -> Int {
    let type = type.objectType
    if let n = known[type] { return n }
    var work = [type]
    while let t = work.last {
      if known[t] != nil { work.removeLast(); continue }
      let isEnum = t.nominal is EnumDecl
      let inner = (isEnum ? payloads(t)?.compactMap { $0 } : fields(t))?.map(\.objectType)
      guard let inner else { known[t] = 1; work.removeLast(); continue }
      let missing = inner.filter { known[$0] == nil }
      if !missing.isEmpty && work.count < 1000 { work += missing; continue }
      var n = 0
      for i in inner { n += known[i] ?? 1 }
      if isEnum { n += 1 } else if n == 0 && !t.isTuple { n = 1 }
      if Self.hasDeinit(t) { n += 1 }
      known[t] = n > Self.limit ? 1 : n
      work.removeLast()
    }
    return known[type]!
  }

  mutating func count(before index: Int, in types: [Type]) -> Int {
    var n = 0
    for t in types.prefix(index) { n += count(t) }
    return n
  }
}

/// The lives of all parts of one variable. Definitions first, then uses.
struct SoptPartLiveness {
  enum BlockState: UInt8 { case dead, within, liveOut }
  enum Use { case none, notEnding, ending }
  /// Without `live`, `ending` means that nothing uses the part there, but it lives until then.
  private struct User { let instruction: Instruction; var live, ending: SoptParts }

  let count: Int
  private var states: [SwiftObject: [BlockState]] = [:]
  private(set) var blocks: [BasicBlock] = []
  private var users: [User] = [], userIndex: [SwiftObject: Int] = [:]
  private var definitions: [SwiftObject: SoptParts] = [:], definingBlocks: [SwiftObject: SoptParts] = [:]
  private var argumentBlocks: Set<SwiftObject> = []

  init(count n: Int) { count = n }

  func state(_ b: BasicBlock, _ part: Int) -> BlockState { states[SwiftObject(b)]?[part] ?? .dead }
  private mutating func set(_ b: BasicBlock, _ part: Int, _ s: BlockState) {
    if states[SwiftObject(b)] == nil {
      states[SwiftObject(b)] = Array(repeating: .dead, count: count)
      blocks.append(b)
    }
    states[SwiftObject(b)]![part] = s
  }

  /// A try_apply defines what it returns in the block where it returns normally.
  mutating func define(_ i: Instruction, _ parts: SoptParts) {
    let b = (i as? TryApplyInst)?.normalBlock ?? i.parentBlock
    definitions[SwiftObject(i), default: SoptParts(count: count)].formUnion(parts)
    definingBlocks[SwiftObject(b), default: SoptParts(count: count)].formUnion(parts)
    for p in parts.numbers { set(b, p, .within) }
  }
  /// An argument of the block, which nothing else in the block defines.
  mutating func define(argumentOf b: BasicBlock, _ parts: SoptParts) {
    argumentBlocks.insert(SwiftObject(b))
    definingBlocks[SwiftObject(b), default: SoptParts(count: count)].formUnion(parts)
    for p in parts.numbers { set(b, p, .within) }
  }
  func defines(_ i: Instruction, _ part: Int) -> Bool { definitions[SwiftObject(i)]?.contains(part) ?? false }
  func isDefiningBlock(_ b: BasicBlock, _ part: Int) -> Bool { definingBlocks[SwiftObject(b)]?.contains(part) ?? false }
  /// By a try_apply that ends another block.
  private func isDefinedAtBegin(_ b: BasicBlock, _ part: Int) -> TryApplyInst? {
    guard isDefiningBlock(b, part), let t = b.singlePredecessor?.terminator as? TryApplyInst, t.normalBlock == b, defines(t, part) else { return nil }
    return t
  }

  func use(_ i: Instruction, _ part: Int) -> Use {
    guard let k = userIndex[SwiftObject(i)] else { return .none }
    if !users[k].ending.contains(part) { return users[k].live.contains(part) ? .notEnding : .none }
    return users[k].live.contains(part) ? .ending : .notEnding
  }
  func isRealUse(_ i: Instruction, _ parts: SoptParts, _ kind: Use) -> Bool { parts.numbers.contains { use(i, $0) == kind } }

  private mutating func reach(_ i: Instruction, _ part: Int) {
    let b = i.parentBlock
    if state(b, part) != .dead {
      // Before the definition in its block, the life goes on from the blocks before.
      if !isDefiningBlock(b, part) || argumentBlocks.contains(SwiftObject(b)) || isDefinedAtBegin(b, part) != nil { return }
      var x = i.previous
      while let y = x { if defines(y, part) { return }; x = y.previous }
    } else { set(b, part, .within) }
    var work = [b], entered: Set<SwiftObject> = [SwiftObject(b)]
    while let b = work.popLast() {
      for p in b.predecessors {
        let old = state(p, part)
        if old == .liveOut { continue }
        set(p, part, .liveOut)
        if old == .dead && entered.insert(SwiftObject(p)).inserted { work.append(p) }
      }
    }
  }
  private mutating func user(_ i: Instruction) -> Int {
    if let k = userIndex[SwiftObject(i)] { return k }
    userIndex[SwiftObject(i)] = users.count
    users.append(User(instruction: i, live: SoptParts(count: count), ending: SoptParts(count: count)))
    return users.count - 1
  }
  mutating func use(_ i: Instruction, _ parts: SoptParts, ending: Bool) {
    for p in parts.numbers { reach(i, p) }
    let k = user(i)
    var new = parts
    if ending { new.subtract(users[k].live); users[k].ending.formUnion(new) } else { users[k].ending.subtract(parts) }
    users[k].live.formUnion(parts)
  }
  mutating func extend(to i: Instruction, _ part: Int) {
    reach(i, part)
    let k = user(i)
    if !users[k].live.contains(part) { users[k].ending.insert(part) }
  }

  /// Whether one of the parts still lives after `i`.
  func isAlive(after i: Instruction, _ parts: SoptParts) -> Bool {
    let b = i.parentBlock
    for part in parts.numbers {
      var live: Bool
      switch state(b, part) {
      case .dead: continue
      case .liveOut:
        if !isDefiningBlock(b, part) { return true }
        live = true
      case .within: live = false
      }
      for x in b.instructions.reversed() {
        if defines(x, part) { live = false }
        if x == i { break }
        if !live { live = use(x, part) != .none }
      }
      if live { return true }
    }
    return false
  }

  // MARK: Where they end

  struct Boundary {
    var lastUsers: [(instruction: Instruction, parts: SoptParts)] = []
    /// The parts are alive at the end of a block before this one, and nothing here needs them.
    var edges: [(block: BasicBlock, parts: SoptParts)] = []
    var deadDefinitions: [(instruction: Instruction, parts: SoptParts)] = []
    var deadArguments: [BasicBlock] = []
    fileprivate var index: [[SwiftObject: Int]] = [[:], [:], [:]]

    fileprivate mutating func user(_ i: Instruction, _ part: Int, _ n: Int) {
      if index[0][SwiftObject(i)] == nil { index[0][SwiftObject(i)] = lastUsers.count; lastUsers.append((i, SoptParts(count: n))) }
      lastUsers[index[0][SwiftObject(i)]!].parts.insert(part)
    }
    fileprivate mutating func edge(_ b: BasicBlock, _ part: Int, _ n: Int) {
      if index[1][SwiftObject(b)] == nil { index[1][SwiftObject(b)] = edges.count; edges.append((b, SoptParts(count: n))) }
      edges[index[1][SwiftObject(b)]!].parts.insert(part)
    }
    fileprivate mutating func dead(_ i: Instruction, _ part: Int, _ n: Int) {
      if index[2][SwiftObject(i)] == nil { index[2][SwiftObject(i)] = deadDefinitions.count; deadDefinitions.append((i, SoptParts(count: n))) }
      deadDefinitions[index[2][SwiftObject(i)]!].parts.insert(part)
    }
  }

  var boundary: Boundary { boundary(withDeadEnds: false) }
  func boundary(withDeadEnds: Bool) -> Boundary {
    var r = Boundary()
    for b in blocks {
      for part in 0..<count {
        let s = state(b, part)
        if s == .dead { continue }
        if s == .liveOut {
          for n in b.successors where state(n, part) == .dead && (withDeadEnds || !(n.terminator is UnreachableInst)) { r.edge(n, part, count) }
          if !isDefiningBlock(b, part) { continue }
        }
        var live = s == .liveOut
        for i in b.instructions.reversed() {
          if defines(i, part) && !(i is TryApplyInst) {
            if !live { r.dead(i, part, count) }
            live = false
          }
          if !live && use(i, part) != .none { r.user(i, part, count); live = true }
        }
        if live || !isDefiningBlock(b, part) { continue }
        if argumentBlocks.contains(SwiftObject(b)) { r.deadArguments.append(b); continue }
        if let t = isDefinedAtBegin(b, part) { r.dead(t, part, count); continue }
        // The value of before ends here, and a new one begins.
        let before = Array(b.predecessors)
        if !before.isEmpty && before.allSatisfy({ state($0, part) == .liveOut }) { r.edge(b, part, count) }
      }
    }
    return r
  }

  // MARK: Longer lives

  enum End { case destroy, take, reinit }

  /// Keeps each part alive until it was destroyed before, as far as no copy is needed for that:
  /// where a way leads to a consuming use and another one doesn't, up to where they part.
  /// `ends` are the instructions that end the life of the parts that they come with.
  mutating func extendToEnds(_ ends: [(instruction: Instruction, parts: SoptParts, kind: End)]) {
    let old = boundary
    for part in 0..<count { extend(part, ends, old) }
  }

  private func isDefined(from i: Instruction, _ part: Int) -> Bool {
    var x: Instruction? = i
    while let y = x { if defines(y, part) { return true }; x = y.next }
    return false
  }
  private mutating func extend(before i: Instruction, _ part: Int) {
    if let p = i.previous {
      if !defines(p, part) { extend(to: p, part) }
      return
    }
    for b in i.parentBlock.predecessors where !defines(b.terminator, part) { extend(to: b.terminator, part) }
  }

  private mutating func extend(_ part: Int, _ all: [(instruction: Instruction, parts: SoptParts, kind: End)], _ old: Boundary) {
    var ends: [SwiftObject: End] = [:], order: [Instruction] = [], endBlocks: [BasicBlock] = [], known: Set<SwiftObject> = []
    for e in all where e.parts.contains(part) {
      if ends.updateValue(e.kind, forKey: SwiftObject(e.instruction)) == nil { order.append(e.instruction) }
      if known.insert(SwiftObject(e.instruction.parentBlock)).inserted { endBlocks.append(e.instruction.parentBlock) }
    }
    // The blocks that the part was alive in before.
    var alive: Set<SwiftObject> = [], work: [BasicBlock] = []
    for b in blocks { alive.insert(SwiftObject(b)) }
    for b in endBlocks {
      let isNew = alive.insert(SwiftObject(b)).inserted
      if !isNew {
        var isLiveAtBegin = true
        for i in b.instructions {
          if ends[SwiftObject(i)] != nil { break }
          if defines(i, part) { isLiveAtBegin = false; break }
        }
        if !isLiveAtBegin { continue }
      }
      work += Array(b.predecessors)
    }
    while let b = work.popLast() { if alive.insert(SwiftObject(b)).inserted { work += Array(b.predecessors) } }
    // Those after a consuming use.
    var consumed: Set<SwiftObject> = [], consumedBefore: [BasicBlock] = [], known2: Set<SwiftObject> = []
    for u in old.lastUsers where u.parts.contains(part) {
      if let e = ends[SwiftObject(u.instruction)], e != .take { continue }
      if use(u.instruction, part) != .ending || isDefined(from: u.instruction, part) { continue }
      if consumed.insert(SwiftObject(u.instruction.parentBlock)).inserted { work.append(u.instruction.parentBlock) }
    }
    while let b = work.popLast() {
      for n in b.successors where alive.contains(SwiftObject(n)) {
        if known2.insert(SwiftObject(n)).inserted { consumedBefore.append(n) }
        if consumed.insert(SwiftObject(n)).inserted { work.append(n) }
      }
    }
    for b in consumedBefore {
      for p in b.predecessors where !consumed.contains(SwiftObject(p)) { extend(before: p.terminator, part) }
    }
    for i in order where mayLive(until: i, part, consumed, known2) { extend(before: i, part) }
  }

  private func mayLive(until i: Instruction, _ part: Int, _ consumed: Set<SwiftObject>, _ consumedBefore: Set<SwiftObject>) -> Bool {
    if !isDefined(from: i, part) { return !consumed.contains(SwiftObject(i.parentBlock)) }
    var x = i.previous
    while let y = x {
      if defines(y, part) { return true }
      switch use(y, part) {
      case .none: break
      case .notEnding: return true
      case .ending: return false
      }
      x = y.previous
    }
    return !consumedBefore.contains(SwiftObject(i.parentBlock))
  }
}
