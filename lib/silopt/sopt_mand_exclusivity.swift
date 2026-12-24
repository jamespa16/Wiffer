// "diagnose-static-exclusivity": two accesses of one variable at the same time, one of which
// changes it (lib/SILOptimizer/Mandatory/DiagnoseStaticExclusivity.cpp and
// Analysis/AccessSummaryAnalysis.cpp). Only errors: the code stays.

let soptStaticExclusivity = ModulePass(name: "diagnose-static-exclusivity") { (c: ModulePassContext) in
  if !BridgedPassContext(c._bridged).enforcesStaticExclusivity() { return }
  let captures = SoptCaptureSummaries()
  for f in c.functions where f.isDefinition && !f.wasDeserializedCanonical {
    var x = SoptExclusivity(f, captures)
    x.run()
  }
}

private typealias SoptAccessKind = BeginAccessInst.AccessKind

// MARK: Parts

/// Fields and elements, from the variable to the part that is accessed.
private struct SoptAccessPath: Hashable {
  var indices: [Int] = []

  /// The fields that everything in the access goes through.
  init(_ a: BeginAccessInst) {
    var v: SingleValueInstruction = a
    while true {
      var next: SingleValueInstruction? = nil
      for u in v.uses {
        if v == a && u.instruction is EndAccessInst || u.instruction is EndCOWMutationAddrInst { continue }
        if let m = u.instruction as? MarkDependenceInst, m.baseOperand == u { continue }
        if let m = u.instruction as? MarkDependenceAddrInst, m.baseOperand == u { continue }
        if next != nil || !(u.instruction is StructElementAddrInst || u.instruction is TupleElementAddrInst) { return }
        next = (u.instruction as! SingleValueInstruction)
      }
      guard let n = next else { return }
      indices.append((n as? StructElementAddrInst)?.fieldIndex ?? (n as! TupleElementAddrInst).fieldIndex)
      v = n
    }
  }
  init() {}

  func overlaps(_ o: SoptAccessPath) -> Bool { zip(indices, o.indices).allSatisfy { $0 == $1 } }
  /// Shorter ones first.
  func isBefore(_ o: SoptAccessPath) -> Bool {
    indices.count != o.indices.count ? indices.count < o.indices.count : indices.reversed().lexicographicallyPrecedes(o.indices.reversed())
  }

  /// `.first.0`, and the type of the part.
  func describe(in type: Type, _ f: Function) -> (text: String, type: Type) {
    var t = type.addressType, s = ""
    for i in indices {
      if t.isTuple {
        guard i < t.tupleElements.count else { break }
        let l = t.tupleElements.label(at: i).description
        s += "." + (l.isEmpty ? String(i) : l)
        t = t.tupleElements[i].addressType
      } else {
        guard let d = t.nominal as? StructDecl, let fields = t.getNominalFields(in: f), i < fields.count, i < d.nsilFields.count else { break }
        s += "." + d.nsilFields[i].userFacingName.string
        t = fields[i].addressType
      }
    }
    return (s, t)
  }
}

// MARK: What closures do with their captures

private struct SoptCaptureAccess { let path: SoptAccessPath; var kind: SoptAccessKind; var location: Location }

/// For each argument that is a captured variable: the accesses of its parts while the function
/// runs. Everything that a function calls is done before it, and again as long as something
/// changes, for functions that call each other.
private final class SoptCaptureSummaries {
  private enum Event { case access(SoptCaptureAccess), call(Function, argument: Int) }
  private struct Summary { var events: [(argument: Int, event: Event)] = []; var accesses: [Int: [SoptCaptureAccess]] = [:] }
  private var all: [SwiftObject: Summary] = [:]

  func accesses(of f: Function, argument i: Int) -> [SoptCaptureAccess] {
    if all[SwiftObject(f)] == nil { compute(f) }
    return all[SwiftObject(f)]!.accesses[i] ?? []
  }

  private func compute(_ root: Function) {
    // The functions that are reached, callees first.
    var order: [Function] = [], work: [(function: Function, calls: [Function], next: Int)] = []
    func enter(_ f: Function) {
      let s = events(of: f)
      all[SwiftObject(f)] = s
      var calls: [Function] = []
      for e in s.events { if case .call(let g, _) = e.event { calls.append(g) } }
      work.append((f, calls, 0))
    }
    enter(root)
    while let w = work.last {
      if w.next == w.calls.count { order.append(w.function); work.removeLast(); continue }
      work[work.count - 1].next += 1
      if all[SwiftObject(w.calls[w.next])] == nil { enter(w.calls[w.next]) }
    }
    var hasChanged = true
    while hasChanged {
      hasChanged = false
      for f in order {
        var s = all[SwiftObject(f)]!, isNew = false
        for (i, e) in s.events {
          switch e {
          case .access(let a): if Self.merge(a, into: &s.accesses[i, default: []]) { isNew = true }
          case .call(let g, let k): for a in all[SwiftObject(g)]?.accesses[k] ?? [] where Self.merge(a, into: &s.accesses[i, default: []]) { isNew = true }
          }
        }
        if isNew { all[SwiftObject(f)] = s; hasChanged = true }
      }
    }
  }

  /// Reading and changing a part is changing it.
  private static func merge(_ a: SoptCaptureAccess, into all: inout [SoptCaptureAccess]) -> Bool {
    guard let i = all.firstIndex(where: { $0.path == a.path }) else { all.append(a); return true }
    if all[i].kind != .read || a.kind == .read { return false }
    all[i] = a
    return true
  }

  private func events(of f: Function) -> Summary {
    var s = Summary()
    for a in f.arguments where a.convention == .indirectInoutAliasable {
      var walk = SoptUseWalk()
      walk.add(usesOf: a)
      while let u = walk.next() {
        switch u.instruction {
        case let b as BeginAccessInst:
          // What is inside can't be more exclusive than that.
          if b.enforcement != .unsafe { s.events.append((a.index, .access(SoptCaptureAccess(path: SoptAccessPath(b), kind: b.accessKind, location: b.location)))) }
        case let i as SingleValueInstruction where i is SoptMark || i is StructElementAddrInst || i is TupleElementAddrInst: walk.add(usesOf: i)
        case let i:
          guard let site = i.nsilAsApplySite, let k = site.calleeArgumentIndex(of: u) else { continue }
          if let g = site.referencedFunction, g.isDefinition { s.events.append((a.index, .call(g, argument: k))) }
          else if i.nsilAsFullApplySite != nil { s.events.append((a.index, .access(SoptCaptureAccess(path: SoptAccessPath(), kind: .modify, location: i.location)))) }
        }
      }
    }
    return s
  }
}

// MARK: One function

/// What is accessed: two accesses with different ones have nothing to do with each other.
private struct SoptAccessStorage: Hashable {
  private enum Kind: Hashable { case box, stack, global, field(Int), tail, argument, nested, other }
  private let kind: Kind, object: SwiftObject

  init(_ address: Value) {
    var v = address
    while true {
      switch v {
      case is StructElementAddrInst, is TupleElementAddrInst, is SoptMark, is MarkUninitializedInst, is CopyableToMoveOnlyWrapperAddrInst,
           is MoveOnlyWrapperToCopyableAddrInst, is MarkDependenceInst, is UncheckedEnumDataAddrInstBase, is InitEnumDataAddrInst, is DropDeinitInst,
           is InitExistentialAddrInst, is OpenExistentialAddrInst, is IndexAddrInst, is UncheckedAddrCastInst, is StoreBorrowInst:
        v = (v as? StoreBorrowInst)?.destination ?? v.definingInstruction!.operands[0].value
        continue
      case let p as ProjectBoxInst: kind = .box; object = Self.root(p.box)
      case let r as RefElementAddrInst: kind = .field(r.fieldIndex); object = Self.root(r.instance)
      case let r as RefTailAddrInst: kind = .tail; object = Self.root(r.instance)
      case is AllocStackInst: kind = .stack; object = v.bridged.obj
      case let g as GlobalAddrInst: kind = .global; object = SwiftObject(g.global)
      case let p as PointerToAddressInst:
        // The addressor of a global variable.
        if let f = (p.pointer as? ApplyInst)?.referencedFunction, f.isGlobalInitFunction { kind = .global; object = SwiftObject(f) }
        else { kind = .other; object = p.pointer.bridged.obj }
      case is FunctionArgument: kind = .argument; object = v.bridged.obj
      case is BeginAccessInst: kind = .nested; object = v.bridged.obj
      default: kind = .other; object = v.bridged.obj
      }
      return
    }
  }
  private static func root(_ r: Value) -> SwiftObject {
    var v = r
    while let i = v as? SingleValueInstruction {
      switch i {
      case is BeginBorrowInst, is CopyValueInst, is MoveValueInst, is MarkUninitializedInst, is UpcastInst, is UncheckedRefCastInst, is MarkDependenceInst,
           is EndInitLetRefInst, is EndCOWMutationInst, is RefToBridgeObjectInst, is BridgeObjectToRefInst: v = i.operands[0].value
      default: return v.bridged.obj
      }
    }
    return v.bridged.obj
  }
}

private struct SoptExclusivity {
  /// An access that goes on, or that a call does.
  private struct Access { let begin: BeginAccessInst?; let kind: SoptAccessKind, path: SoptAccessPath, location: Location }
  /// The accesses that go on for one part of a variable.
  private struct Part {
    let path: SoptAccessPath
    var reads = 0, changes = 0
    var first: Access? = nil
    var hasConflict: Bool { changes > 0 && reads > 0 || changes > 1 }
  }
  private typealias State = [SoptAccessStorage: [Part]]

  private let f: Function, captures: SoptCaptureSummaries
  private var state: State = [:]
  private var conflicts: [(first: Access, second: Access)] = []
  /// Calls of `swap` say the same in another way.
  private var swaps: [ApplyInst] = []

  init(_ f: Function, _ captures: SoptCaptureSummaries) { self.f = f; self.captures = captures }

  mutating func run() {
    var after: [SwiftObject: State] = [:]
    for b in soptPostOrder(f).reversed() {
      // The same accesses go on at the end of every predecessor.
      state = [:]
      for p in b.predecessors { if let s = after[SwiftObject(p)] { state = s; break } }
      for i in b.instructions { visit(i) }
      if !state.isEmpty { after[SwiftObject(b)] = state } else { after[SwiftObject(b)] = [:] }
    }
    for (a, b) in conflicts { report(a, b) }
  }

  private mutating func visit(_ i: Instruction) {
    if let b = i as? BeginAccessInst {
      if b.enforcement == .unsafe { return }
      let s = SoptAccessStorage(b.address), a = Access(begin: b, kind: b.accessKind, path: SoptAccessPath(b), location: b.location)
      var parts = state[s] ?? []
      if let first = Self.conflict(parts, a.kind, a.path) { conflicts.append((first, a)) }
      let k = parts.firstIndex { $0.path == a.path } ?? parts.count
      if k == parts.count { parts.append(Part(path: a.path)) }
      if parts[k].first == nil { parts[k].first = a }
      if a.kind == .read { parts[k].reads += 1 } else { parts[k].changes += 1 }
      state[s] = parts
    } else if let e = i as? EndAccessInst {
      let b = e.beginAccess, s = SoptAccessStorage(b.address), path = SoptAccessPath(b)
      if b.enforcement == .unsafe { return }
      guard var parts = state[s], let k = parts.firstIndex(where: { $0.path == path }) else { return }
      if b.accessKind == .read { parts[k].reads -= 1 } else { parts[k].changes -= 1 }
      if parts[k].reads == 0 && parts[k].changes == 0 { parts[k].first = nil }
      state[s] = parts.allSatisfy { $0.reads == 0 && $0.changes == 0 } ? nil : parts
    } else if let call = i.nsilAsFullApplySite {
      // The symbol starts with $s, or with $e in Embedded Swift.
      if let a = i as? ApplyInst, let g = a.referencedFunction, g.name.string.utf8.dropFirst(2).starts(with: "s4swapyy".utf8) { swaps.append(a); return }
      if !state.isEmpty { check(call) }
    }
  }

  /// The access that goes on and doesn't go together with another one.
  private static func conflict(_ parts: [Part], _ k: SoptAccessKind, _ path: SoptAccessPath) -> Access? {
    if parts.contains(where: { $0.hasConflict }) { return nil }
    return parts.first { ($0.changes > 0 || k != .read && $0.reads > 0) && $0.path.overlaps(path) }?.first
  }

  /// A closure does its accesses when it is called, or when a function gets it that may call it.
  private mutating func check(_ call: FullApplySite) {
    var work: [ApplySite] = [call], seen: Set<SwiftObject> = []
    while let site = work.popLast() {
      let g = site.referencedFunction.flatMap { $0.isDefinition ? $0 : nil }
      for u in site.argumentOperands where u.value.type.isAddress {
        guard let parts = state[SoptAccessStorage(u.value)], let k = site.calleeArgumentIndex(of: u) else { continue }
        var best: (first: Access, second: Access)? = nil
        var accesses = g.map { captures.accesses(of: $0, argument: k) } ?? []
        if g == nil && site.convention(of: u) == .indirectInoutAliasable { accesses = [SoptCaptureAccess(path: SoptAccessPath(), kind: .modify, location: site.location)] }
        for a in accesses {
          guard let first = Self.conflict(parts, a.kind, a.path), best == nil || a.path.isBefore(best!.second.path) else { continue }
          best = (first, Access(begin: nil, kind: a.kind, path: a.path, location: a.location))
        }
        if let best { conflicts.append(best) }
      }
      var closures: [PartialApplyInst] = []
      for a in site.arguments {
        var t = a.type.canonicalType
        if t.isOptional, let p = a.type.getEnumCases(in: f)?.compactMap({ $0.payload }).first { t = p.canonicalType }
        if t.isFunction && a.type.containsNoEscapeFunction { Self.find(&closures, from: a) }
      }
      Self.find(&closures, from: site.callee)
      for p in closures.reversed() where seen.insert(SwiftObject(p)).inserted { work.append(p) }
    }
  }

  /// The closures that a function value may be (findClosuresForFunctionValue).
  private static func find(_ found: inout [PartialApplyInst], from v: Value) {
    var work = [v], seen: Set<SwiftObject> = []
    while let v = work.popLast() {
      if !seen.insert(v.bridged.obj).inserted { continue }
      if let p = v as? PartialApplyInst {
        if p.soptIsReabstraction { work.append(p.arguments[0]) } else { found.append(p) }
      } else if let i = v as? SingleValueInstruction {
        if soptIsCopyOrCast(i) || i is EnumInst || i is DifferentiableFunctionInst, !i.operands.isEmpty { work.append(i.operands[0].value) }
      } else if let a = v as? Argument, let p = Phi(a) {
        for x in p.incomingValues { work.append(x) }
      }
    }
  }

  // MARK: Errors

  /// The variable, if there is one that has a name.
  private func name(of address: Value) -> String? {
    var v = address
    while true {
      switch v {
      case is StructElementAddrInst, is TupleElementAddrInst, is SoptMark, is MarkUninitializedInst, is CopyableToMoveOnlyWrapperAddrInst,
           is MoveOnlyWrapperToCopyableAddrInst, is MarkDependenceInst, is UncheckedEnumDataAddrInstBase, is InitExistentialAddrInst, is OpenExistentialAddrInst:
        v = v.definingInstruction!.operands[0].value
      case let p as ProjectBoxInst:
        var b = p.box
        while let i = b as? SingleValueInstruction, i is BeginBorrowInst || i is CopyValueInst || i is MoveValueInst || i is MarkUninitializedInst { b = i.operands[0].value }
        return b is AllocBoxInst ? soptVariableName(of: b, throughCalls: false)?.name : nil
      case let r as RefElementAddrInst: return (r.instance.type.nominal as? ClassDecl)?.nsilFields[r.fieldIndex].userFacingName.string
      case let s as AllocStackInst: return s.debugVariable.map { String($0.name) }
      case let g as GlobalAddrInst: return g.global.soptUserFacingName
      case let p as PointerToAddressInst: return (p.pointer as? ApplyInst)?.referencedFunction?.isGlobalInitFunction ?? false ? soptVariableName(of: p, throughCalls: false)?.name : nil
      case let a as FunctionArgument: return a.soptUserFacingName
      default: return nil
      }
    }
  }

  private func report(_ first: Access, _ second: Access) {
    let main = first.kind != .read ? first : second, other = first.kind != .read ? second : first
    let b = first.begin!, part = main.path.describe(in: b.type, f), kind = String(main.kind.rawValue)
    if let n = name(of: b.address), !n.isEmpty {
      let text = "'" + n + part.text + "'"
      if part.type.isMoveOnly { f.soptDiagnose(.exclusivity_access_required_moveonly, [text, kind], at: main.location) }
      else { f.soptDiagnose(.exclusivity_access_required, [text, kind, canSwapAt(first, second) ? "1" : "0"], at: main.location) }
    } else {
      f.soptDiagnose(part.type.isMoveOnly ? .exclusivity_access_required_unknown_decl_moveonly : .exclusivity_access_required_unknown_decl, [kind], at: main.location)
    }
    f.soptDiagnose(.exclusivity_conflicting_access, at: other.location)
  }

  /// `swap(&a[i], &a[j])`. Upstream compares the source; here both elements come from
  /// subscripts of a variable that is a collection for the same `swap`. Not of a field:
  /// there upstream says so for `self.a` twice, but not for `self.a` and `a`, which are the
  /// same SIL.
  private func canSwapAt(_ first: Access, _ second: Access) -> Bool {
    guard let a = first.begin, let b = second.begin, a.accessKind == .modify, b.accessKind == .modify else { return false }
    func subscripted(_ v: Value) -> (access: BeginAccessInst, callee: Value)? {
      var v = v, callee: Value? = nil, steps = 0
      while steps < 100 {
        steps += 1
        let i = v.definingInstruction
        if let x = i as? BeginAccessInst { if let callee { return (x, callee) }; v = x.address }
        else if let x = i as? SingleValueInstruction, x is PointerToAddressInst || x is StructExtractInst || x is MarkDependenceInst || x is SoptMark { v = x.operands[0].value }
        else if let x = i?.nsilAsFullApplySite, x.functionConvention.hasSelfParameter, let s = x.arguments.last { callee = x.callee; v = s }
        else { return nil }
      }
      return nil
    }
    for s in swaps where s.arguments.count == 2 {
      guard let x = subscripted(s.arguments[0]), let y = subscripted(s.arguments[1]), x.access == a, y.access == b, x.access != y.access else { continue }
      if let m = x.callee as? WitnessMethodInst, let n = y.callee as? WitnessMethodInst {
        // Of a generic collection.
        if m.member == n.member, m.member.decl.soptUserFacingName == "subscript", m.lookupProtocol.userFacingName.string == "MutableCollection" { return true }
        continue
      }
      guard let g = (x.callee as? FunctionRefInst)?.referencedFunction, g == (y.callee as? FunctionRefInst)?.referencedFunction,
            g.soptUserFacingName == "subscript", let d = a.type.nominal else { continue }
      let collections: [StaticString] = ["Array", "ContiguousArray", "ArraySlice", "UnsafeMutableBufferPointer", "UnsafeMutableRawBufferPointer", "InlineArray", "CollectionOfOne"]
      if collections.contains(where: { d.userFacingName.string == $0.description }) { return true }
    }
    return false
  }
}
