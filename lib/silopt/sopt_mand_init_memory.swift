// What definite initialisation tracks: the elements of a variable or of `self` in an
// initialiser, and what uses them (lib/SILOptimizer/Mandatory/DIMemoryUseCollector.cpp).

/// The memory under a mark_uninitialized, split into elements: the leaves of a tuple; in an
/// initialiser that doesn't delegate, those of each stored property. A derived class's `self`
/// has one more, whether `super.init` was called.
final class SoptInitMemory {
  let mark: MarkUninitializedInst
  /// What the uses hang on: a project_box or the marked address (or class reference) itself.
  let value: SingleValueInstruction
  let type: Type
  let isLet: Bool
  private(set) var numElements = 1
  /// In a cross-module initialiser of a struct without properties there is still something.
  private(set) var hasDummyElement = false
  /// Of `self`, unless the initialiser delegates: the type's own stored properties, and where
  /// each one's elements start.
  private(set) var fields: [(decl: VarDecl, type: Type, start: Int)] = []
  /// Then the properties with an `init` accessor that initialises no stored property.
  private(set) var accessors: [VarDecl] = []

  init(_ m: MarkUninitializedInst) {
    mark = m
    value = m.soptUninitializedValue
    type = (value is MarkUnresolvedNonCopyableValueInst ? value.operands[0].value : value).type.objectType
    isLet = (m.kind == .variable || m.kind == .indirectResult) && (m.soptMarkedVariable?.isLet ?? false)
    if isDelegating || m.kind == .derivedSelfOnly { return }
    if isNonDelegating, let nominal = type.nominal {
      let f = m.parentFunction.bridged, own = nominal.nsilFields, all = type.bridged.getNumNominalFields()
      var n = 0
      for (i, d) in own.enumerated() {
        let t = type.bridged.getFieldType(all - own.count + i, f, false).type
        fields.append((d, t, n))
        n += t.soptElementCount
      }
      accessors = nominal.nsilInitAccessorProperties.filter { $0.nsilInitAccessor!.initializes.isEmpty }
      numElements = n + accessors.count
    } else { numElements = type.soptElementCount }
    if m.kind == .derivedSelf { numElements += 1 }
    if numElements == 0 && m.kind == .crossModuleRootSelf { numElements = 1; hasDummyElement = true }
  }

  var function: Function { mark.parentFunction }

  // MARK: which kind of memory

  var isSelf: Bool { mark.kind != .variable && mark.kind != .indirectResult }
  var isDelegating: Bool { mark.kind == .delegatingSelf || mark.kind == .delegatingSelfAllocated }
  var isNonDelegating: Bool {
    switch mark.kind {
    case .rootSelf, .crossModuleRootSelf, .derivedSelf, .derivedSelfOnly: return true
    default: return false
    }
  }
  var isStructSelf: Bool { (mark.kind == .rootSelf || mark.kind == .crossModuleRootSelf) && type.nominal is StructDecl }
  /// As upstream's: not in `[delegatingself]`, where the instance is made by the other initialiser.
  var isClassSelf: Bool { mark.kind != .delegatingSelf && isSelf && type.nominal is ClassDecl }
  var isRootClassSelf: Bool { isClassSelf && mark.kind == .rootSelf }
  var isNonRootClassSelf: Bool { isClassSelf && mark.kind != .rootSelf }
  var isDerivedSelf: Bool { mark.kind == .derivedSelf }
  var isAnyDerivedSelf: Bool { mark.kind == .derivedSelf || mark.kind == .derivedSelfOnly }

  /// Whether a superclass has the property. Upstream takes the number of its field in the
  /// superclass for one in this class, and stops at an assertion if that goes wrong.
  func isInherited(_ property: VarDecl) -> Bool {
    guard let own = type.nominal as? ClassDecl else { return false }
    return !own.nsilInitAccessorProperties.contains { $0 === property }
  }

  /// Without the one for `super.init`.
  var numMemoryElements: Int { numElements - (isDerivedSelf ? 1 : 0) }

  // MARK: elements

  private func field(of element: Int) -> (index: Int, rest: Int)? {
    guard let i = fields.lastIndex(where: { $0.start <= element && $0.type.soptElementCount > 0 }) else { return nil }
    let rest = element - fields[i].start
    return rest < fields[i].type.soptElementCount ? (i, rest) : nil
  }

  /// Nil for a property with an `init` accessor.
  func type(of element: Int) -> Type? {
    if !isNonDelegating || type.nominal == nil { return type.soptElementPath(element).leaf }
    if let (i, rest) = field(of: element) { return fields[i].type.soptElementPath(rest).leaf }
    return fields.isEmpty && accessors.isEmpty ? type : nil
  }

  func isLet(_ element: Int) -> Bool {
    if !isNonDelegating { return isLet }
    if let (i, _) = field(of: element) { return fields[i].decl.isLet }
    let i = element - (numMemoryElements - accessors.count)
    return accessors.indices.contains(i) && !accessors[i].nsilInitAccessor!.hasSetter
  }

  /// `self.z.1`, and the declaration that the element belongs to.
  func name(of element: Int) -> (text: String, decl: VarDecl?) {
    var text = "self"
    if !isSelf {
      let v = mark.soptMarkedVariable
      text = v.map { $0.name.isEmpty ? "_" : $0.name } ?? "<unknown>"
      return (text + type.soptElementPath(element).name, v?.decl)
    }
    if !isNonDelegating || mark.kind == .derivedSelfOnly { return (text + type.soptElementPath(element).name, nil) }
    if let (i, rest) = field(of: element) {
      let f = fields[i]
      text += "." + (f.decl.nsilWrappedName.isEmpty ? f.decl.nsilNameIdentifier : f.decl.nsilWrappedName).description
      return (text + f.type.soptElementPath(rest).name, f.decl)
    }
    let i = element - (numMemoryElements - accessors.count)
    return (text, accessors.indices.contains(i) ? accessors[i] : nil)
  }

  enum Scope { case borrow, access }

  /// The address of an element that is to be destroyed at `b`, and the scopes to end after that.
  func address(of element: Int, _ b: Builder, _ scopes: inout [(value: Value, scope: Scope)]) -> Value {
    var p: Value = value, t = type, rest = element
    if isNonDelegating && type.nominal != nil {
      if fields.isEmpty { return p }
      let isClass = type.nominal is ClassDecl
      if isClass && p.type.isAddress {
        p = b.createLoadBorrow(fromAddress: p)
        scopes.append((p, .borrow))
      }
      let (i, r) = field(of: element)!
      rest = r
      t = fields[i].type
      if isClass {
        if p.ownership != .guaranteed {
          p = b.createBeginBorrow(of: p)
          scopes.append((p, .borrow))
        }
        let own = type.bridged.getNumNominalFields() - fields.count
        p = b.bridged.createRefElementAddr(p.bridged, own + i).instruction as! SingleValueInstruction
        p = b.bridged.createBeginAccess(p.bridged, BeginAccessInst.AccessKind.deinit.rawValue, BeginAccessInst.Enforcement.static.rawValue)
          .instruction as! SingleValueInstruction
        scopes.append((p, .access))
      } else { p = b.createStructElementAddr(structAddress: p, fieldIndex: i) }
    }
    for i in t.soptElementPath(rest).path { p = b.createTupleElementAddr(tupleAddress: p, elementIndex: i) }
    return p
  }
}

extension MarkUninitializedInst {
  /// Through a borrow and project_box, and the marker of a noncopyable value.
  var soptUninitializedValue: SingleValueInstruction {
    var v: SingleValueInstruction = self
    let box: SingleValueInstruction = uses.singleUser(ofType: BeginBorrowInst.self) ?? self
    if let p = box.uses.singleUser(ofType: ProjectBoxInst.self) { v = p }
    return v.uses.singleUser(ofType: MarkUnresolvedNonCopyableValueInst.self) ?? v
  }

  /// The variable that the marked memory belongs to, as far as SIL knows it.
  var soptMarkedVariable: (name: String, isLet: Bool, decl: VarDecl?)? {
    var v: DebugVariableInstruction.DebugVariable? = nil, d: VarDecl? = nil
    switch operand.value {
    case let s as AllocStackInst: v = s.debugVariable; d = s.varDecl
    case let b as AllocBoxInst: v = b.debugVariable; d = b.varDecl
    case let a as FunctionArgument: d = a.decl as? VarDecl      // what an `init` accessor initialises
    case let g as GlobalAddrInst:
      if let d = g.global.varDecl { return (d.nsilNameIdentifier.description, d.isLet, d) }
    default: break
    }
    if let d { return (d.nsilNameIdentifier.description, d.isLet, d) }
    guard let v, v.name.count > 0 else { return nil }
    return (String(v.name), v.isLet(), nil)
  }
}

extension Type {
  /// The number of leaves of a tuple, whose elements are initialised one by one.
  var soptElementCount: Int {
    if !isTuple { return 1 }
    var n = 0, work = [self]
    while let t = work.popLast() {
      if t.isTuple { for e in t.tupleElements { work.append(e) } } else { n += 1 }
    }
    return n
  }
  /// How to get to a leaf, and its name: `.0.x`.
  func soptElementPath(_ element: Int) -> (path: [Int], name: String, leaf: Type) {
    var t = self, rest = element, path: [Int] = [], name = ""
    outer: while t.isTuple {
      for (i, e) in t.tupleElements.enumerated() {
        let n = e.soptElementCount
        if rest >= n { rest -= n; continue }
        path.append(i)
        let label = t.tupleElements.label(at: i)
        name += "." + (label.isEmpty ? String(i) : label.description)
        t = e
        continue outer
      }
      break       // an empty tuple
    }
    return (path, name, t)
  }
}

// MARK: - Uses

struct SoptInitUse {
  enum Kind {
    case load
    /// A store that may be the first one or a later one, and what turned out.
    case initOrAssign, initialization, assign, set
    /// A store to a part of an element.
    case partialStore
    case inOutArgument, inOutSelfArgument, indirectIn
    /// The address goes somewhere unknown. All has to be initialised.
    case escape
    /// A call of `self.init` or `super.init`.
    case selfInit
    /// `type(of: self)`, which works before `self` is initialised.
    case loadForTypeOfSelf, typeOfSelf
    case flowSensitiveSelfIsolation
  }
  /// Nil: gone.
  var inst: Instruction?
  var kind: Kind
  var first: Int, count: Int
  /// assign_or_init: the stored property.
  var field: VarDecl? = nil
  var elements: Range<Int> { first ..< first + count }
}

struct SoptInitUses {
  var uses: [SoptInitUse] = []
  var destroys: [Instruction?] = []
  var storesToSelf: [Instruction] = []
}

extension Instruction {
  /// A call of `self.init` or `super.init` on an instance that exists already. A call of an
  /// initialiser that makes the instance counts by where its result goes.
  /// The callee's name is all there is in SIL text; `superinit` and `selfinit...` are upstream's
  /// own names for tests.
  var soptIsSelfInit: Bool {
    var i = self
    for _ in 0 ..< 1000 {
      guard i is UncheckedRefCastInst || i is UpcastInst || i is UncheckedTrivialBitCastInst || i is UnconditionalCheckedCastInst,
            let d = i.operands[0].value.definingInstruction else { break }
      i = d
    }
    if let s = i as? SwitchEnumInst, let d = s.enumOp.definingInstruction { i = d }
    guard let a = i.nsilAsFullApplySite else { return false }
    let callee = a.callee
    if let m = callee.definingInstruction?.soptMethod { return m.kind == .initializer }
    guard let f = a.referencedFunction else { return false }
    if let r = f.bridged.node.nsilDeclRef { return r.kind == .initializer }
    let n = f.name.string
    return n == "superinit" || n.hasPrefix("selfinit") || n.hasPrefix("$") && (n.hasSuffix("fc") || n.hasSuffix("fcTo"))
  }

  /// Of the instructions that look up a method.
  var soptMethod: BridgedDeclRef? {
    switch bridged.kind {
    case .classMethodInst, .superMethodInst, .objCMethodInst, .objCSuperMethodInst, .witnessMethodInst: return bridged.node.detail?.member
    default: return nil
    }
  }

  fileprivate var isMethodLookupOnSelf: Bool {
    self is SuperMethodInst || self is ObjCSuperMethodInst || self is ClassMethodInst || self is ObjCMethodInst
  }

  fileprivate var isFlowSensitiveIsolation: Bool {
    guard let b = self as? BuiltinInst else { return false }
    return b.id == .FlowSensitiveSelfIsolation || b.id == .FlowSensitiveDistributedSelfIsolation
  }

  /// type(of:), also of what a superclass's convenience initialiser takes.
  fileprivate var isMetatypeOfUninitialized: Bool {
    self is ValueMetatypeInst || (self as? UpcastInst)?.uses.allSatisfy { $0.instruction is ValueMetatypeInst } ?? false
  }
}

extension PartialApplyInst {
  var soptIsOnlyForAssignOrInit: Bool {
    var isUsed = false
    for u in uses {
      if u.instruction is AssignOrInitInst { isUsed = true } else if !(u.instruction is DestroyValueInst) { return false }
    }
    return isUsed
  }
}

extension Argument {
  /// The result of a `self.init` that can throw or fail.
  fileprivate var isResultOfSelfInit: Bool {
    guard let t = parentBlock.singlePredecessor?.terminator, t is TryApplyInst || t is SwitchEnumInst else { return false }
    return t.soptIsSelfInit
  }
}

func soptCollectInitUses(_ m: SoptInitMemory) -> SoptInitUses {
  var c = SoptInitCollector(m)
  if m.mark.kind == .delegatingSelfAllocated || m.mark.kind == .derivedSelfOnly && m.type.nominal is ClassDecl { c.collectClassBox() }
  else if m.isDelegating { c.collectDelegating() }
  else {
    var visited: Set<SwiftObject> = []
    c.collect(m.value, &visited)
  }
  c.collectDestroysOfBox()
  return c.result
}

/// ElementUseCollector and its relatives.
private struct SoptInitCollector {
  let memory: SoptInitMemory
  var result = SoptInitUses()
  init(_ m: SoptInitMemory) { memory = m }

  private mutating func use(_ i: Instruction, _ k: SoptInitUse.Kind, _ first: Int, _ count: Int, _ field: VarDecl? = nil) {
    result.uses.append(SoptInitUse(inst: i, kind: k, first: first, count: count, field: field))
  }
  /// Of the first `count` elements.
  private mutating func use(_ i: Instruction, _ k: SoptInitUse.Kind, _ count: Int) { use(i, k, 0, count) }

  /// Destroying the box destroys what is in it.
  mutating func collectDestroysOfBox() {
    var v: Value = memory.value
    if let m = v as? MarkUnresolvedNonCopyableValueInst { v = m.operand.value }
    guard let p = v as? ProjectBoxInst else { return }
    let box = (p.box as? BeginBorrowInst)?.borrowedValue ?? p.box
    for u in box.uses { if let d = u.instruction as? DestroyValueInst { result.destroys.append(d) } }
  }

  /// Everything about an address (or about the class reference that `self` is).
  mutating func collect(_ v: Value, _ visited: inout Set<SwiftObject>) {
    if memory.isNonDelegating && memory.type.nominal is ClassDecl { collectClassSelf(v, &visited) }
    else { collectAddress(v, 0, isSelf: memory.isNonDelegating, &visited) }
  }

  /// Uses of an address: a list of projections still to be followed, the innermost last.
  private mutating func collectAddress(_ address: Value, _ base: Int, isSelf: Bool, _ visited: inout Set<SwiftObject>) {
    struct Level {
      var uses: [Operand], next = 0
      let address: Value, base: Int
      /// The address is that of a part of an element: of a struct, or of an enum's payload.
      let isInStruct: Bool, isInEnum: Bool
      /// Of all of `self`.
      let isSelf: Bool
      init(_ a: Value, _ b: Int, _ s: Bool, _ e: Bool, _ self_: Bool) {
        uses = Array(a.uses); address = a; base = b; isInStruct = s; isInEnum = e; isSelf = self_
      }
    }
    let f = memory.function
    var levels = [Level(address, base, false, false, isSelf)]
    while let at = levels.last {
      if at.next == at.uses.count { levels.removeLast(); continue }
      levels[levels.count - 1].next += 1
      let o = at.uses[at.next], i = o.instruction, type = at.address.type.objectType
      func count() -> Int {
        if memory.numElements == 1 || at.isInStruct || at.isInEnum { return 1 }
        return at.isSelf ? memory.numMemoryElements : type.soptElementCount
      }
      func stored(_ isInitialization: Bool) -> SoptInitUse.Kind {
        at.isInStruct ? .partialStore : isInitialization ? .initialization : .initOrAssign
      }
      switch i {
      case let s as StructElementAddrInst:
        if at.isSelf { levels.append(Level(s, at.base + memory.fields[s.fieldIndex].start, false, at.isInEnum, false)) }
        else { levels.append(Level(s, at.base, true, at.isInEnum, false)) }
      case let t as TupleElementAddrInst:
        var b = at.base
        if !at.isInStruct && !at.isInEnum { for e in t.tuple.type.tupleElements.prefix(t.fieldIndex) { b += e.soptElementCount } }
        levels.append(Level(t, b, at.isInStruct, at.isInEnum, false))
      case let v as SingleValueInstruction where v is BeginAccessInst || v is MarkUnresolvedNonCopyableValueInst:
        levels.append(Level(v, at.base, at.isInStruct, at.isInEnum, at.isSelf))
      case let v as SingleValueInstruction where v is InitEnumDataAddrInst || v is UncheckedTakeEnumDataAddrInst
        || v is UncheckedInPlaceEnumDataAddrInst || v is UncheckedBorrowEnumDataAddrInst:
        levels.append(Level(v, at.base, at.isInStruct, true, at.isSelf))
      case is EndAccessInst, is DeallocStackInst, is DebugValueInst, is DebugStepInst: break
      case is LoadInst, is LoadBorrowInst: use(i, .load, at.base, count())
      case is LoadWeakInst, is LoadUnownedInst: use(i, .load, at.base, 1)
      case is StoreInst where o.index == 1: use(i, stored(!type.isTrivial(in: f)), at.base, count())
      case is AssignInst where o.index == 1: use(i, stored(false), at.base, count())
      case is StoreWeakInst where o.index == 1, is StoreUnownedInst where o.index == 1:
        use(i, stored(i.bridged.CopyAddrInst_isInitializationOfDest()), at.base, 1)
      case let c as CopyAddrInst: use(i, o.index == 0 ? .load : stored(c.isInitializationOfDestination), at.base, count())
      case let t as TupleAddrConstructorInst: use(i, o.index == 0 ? stored(t.isInitializationOfDestination) : .load, at.base, count())
      case is MarkUnresolvedMoveAddrInst: use(i, o.index == 0 ? .load : stored(true), at.base, count())
      case is AddressToPointerInst: use(i, .inOutArgument, at.base, count())
      case is InitExistentialAddrInst, is InjectEnumAddrInst: use(i, .initialization, at.base, 1)
      case let e as OpenExistentialAddrInst: use(i, e.isImmutable ? .load : .inOutArgument, at.base, 1)
      case is SelectEnumAddrInst, is SwitchEnumAddrInst: use(i, .load, at.base, 1)
      case is DestroyAddrInst: result.destroys.append(i)
      case let a as AssignOrInitInst: collectAssignOrInit(a, at.base)
      case let p as PartialApplyInst:
        if p.soptIsOnlyForAssignOrInit || at.base == 0 && collectClosure(p, o, &visited) { break }
        use(i, .escape, at.base, count())
      default:
        guard let a = i.nsilAsFullApplySite, let convention = a.convention(of: o) else { use(i, .escape, at.base, count()); break }
        switch convention {
        case .indirectOut: use(i, .initialization, at.base, count())
        case .indirectIn, .indirectInGuaranteed, .indirectInCXX: use(i, .indirectIn, at.base, count())
        // How closures take a `let`, too. They can't change it.
        case .indirectInoutAliasable where (0 ..< memory.numElements).allSatisfy { memory.isLet($0) }: use(i, .indirectIn, at.base, count())
        case .indirectInout, .indirectInoutAliasable:
          // A mutating method of the struct that is being initialised may do anything with it.
          let source = (at.address as? BeginAccessInst)?.address ?? at.address
          use(i, memory.isStructSelf && source == memory.value ? .escape
              : a.selfArgument != nil && o.index == a.arguments.count ? .inOutSelfArgument : .inOutArgument, at.base, count())
        default: use(i, .escape, at.base, count())
        }
      }
    }
  }

  /// An implicit closure, as for the right side of `||`, captures all of `self` but only what it
  /// uses has to be initialised. It is always inlined.
  private mutating func collectClosure(_ p: PartialApplyInst, _ o: Operand, _ visited: inout Set<SwiftObject>) -> Bool {
    guard let callee = p.referencedFunction, callee.isTransparent, callee.isDefinition, visited.count < 100,
          visited.insert(SwiftObject(callee)).inserted, let a = p.calleeArgument(of: o, in: callee),
          a.type.objectType == memory.type else { return false }
    var c = SoptInitCollector(memory)
    c.collect(a, &visited)
    if !c.result.destroys.isEmpty || !c.result.storesToSelf.isEmpty { return false }
    for u in c.result.uses {
      switch u.kind {
      case .load, .escape, .inOutArgument, .inOutSelfArgument: break
      default: return false
      }
    }
    for u in c.result.uses { use(p, u.kind, u.first, u.count) }
    return true
  }

  /// It stores to what the `init` accessor initialises and reads what it accesses.
  private mutating func collectAssignOrInit(_ a: AssignOrInitInst, _ base: Int) {
    guard let property = a.soptProperty else {
      use(a, .initOrAssign, base, a.selfOrLocal.type.soptElementCount)
      return
    }
    let accessor = property.nsilInitAccessor!
    func of(_ d: VarDecl) -> Range<Int>? {
      guard let f = memory.fields.first(where: { $0.decl === d }) else { return nil }
      return f.start ..< f.start + (memory.numElements == 1 ? 1 : f.type.soptElementCount)
    }
    if accessor.initializes.isEmpty {
      if let i = memory.accessors.firstIndex(where: { $0 === property }) {
        use(a, .initOrAssign, memory.numMemoryElements - memory.accessors.count + i, 1)
      }
    } else {
      for d in accessor.initializes { if let r = of(d) { use(a, .initOrAssign, r.lowerBound, r.count, d) } }
    }
    for d in accessor.accesses { if let r = of(d) { use(a, .load, r.lowerBound, r.count, d) } }
  }

  // MARK: `self` of a class

  /// A load from the box that `self` is in, stored back: what SILGen does when `self.init`
  /// isn't reached because one of its arguments throws.
  private func isLoadOfSelf(_ v: Value) -> Bool {
    var v = v
    for _ in 0 ..< 1000 {
      guard v is UncheckedRefCastInst || v is UpcastInst, let d = v.definingInstruction else { break }
      v = d.operands[0].value
    }
    return (v as? LoadInst).map { $0.address == memory.value } ?? false
  }

  private mutating func collectClassSelf(_ v: Value, _ visited: inout Set<SwiftObject>) {
    if memory.mark.kind == .rootSelf || v is FunctionArgument { collectClassReference(v, &visited); return }
    // `self` is in a box, which has it from the start.
    var work = Array(memory.value.uses)
    while let o = work.popLast() {
      let i = o.instruction
      switch i {
      case let s as StoreInst where o.index == 1:
        if (s.source as? Argument)?.parentBlock == memory.mark.parentBlock || isLoadOfSelf(s.source) { break }
        result.storesToSelf.append(i)
      case is EndBorrowInst, is EndAccessInst, is DeallocStackInst: break
      case let b as BeginAccessInst: work += b.uses
      case let l as SingleValueInstruction where l is LoadInst || l is LoadBorrowInst: collectClassReference(l, &visited)
      case is DestroyAddrInst, is StrongReleaseInst, is DestroyValueInst: result.destroys.append(i)
      // Everything else comes after super.init.
      default: use(i, .load, memory.numElements)
      }
    }
  }

  private mutating func collectClassReference(_ v: Value, _ visited: inout Set<SwiftObject>) {
    let inherited = memory.type.bridged.getNumNominalFields() - memory.fields.count
    var work = Array(v.uses)
    while let o = work.popLast() {
      let i = o.instruction
      if i.isMethodLookupOnSelf || i.isMetatypeOfUninitialized { continue }
      var kind = SoptInitUse.Kind.load
      switch i {
      case is EndBorrowInst, is EndAccessInst, is StrongRetainInst, is DebugValueInst, is DebugStepInst: continue
      case let r as RefElementAddrInst:
        // Not a field of a superclass, or one that is reached through an upcast.
        let own = r.instance.type.nominal == memory.type.nominal ? r.fieldIndex - inherited : -1
        if own >= 0 {
          collectAddress(r, memory.fields[own].start, isSelf: false, &visited)
          continue
        }
      case is StrongReleaseInst, is DestroyValueInst:
        result.destroys.append(i)
        continue
      case let s as SingleValueInstruction where s is BeginBorrowInst || s is BeginAccessInst || s is UpcastInst || s is UncheckedRefCastInst
        || s is CopyValueInst || s is MarkUnresolvedNonCopyableValueInst:
        work += s.uses
        continue
      case let a as AssignOrInitInst where a.soptProperty.map({ p in !memory.isInherited(p) }) ?? true:
        collectAssignOrInit(a, 0)
        continue
      case is AssignOrInitInst: break      // it can only be set, by all of `self`
      case let p as PartialApplyInst:
        if p.soptIsOnlyForAssignOrInit || collectClosure(p, o, &visited) { continue }
        kind = .escape
      default:
        if i.isFlowSensitiveIsolation { kind = .flowSensitiveSelfIsolation }
        else if i.isSelfInitCall(on: o) { kind = .selfInit }
      }
      use(i, kind, memory.numElements)
    }
  }

  // MARK: delegating initialisers, with one element

  /// An initialiser that gets the instance and has `self` in a box.
  mutating func collectClassBox() {
    var work = Array(memory.value.uses)
    while let o = work.popLast() {
      let i = o.instruction
      switch i {
      case is EndBorrowInst, is EndAccessInst: continue
      case let b as BeginAccessInst:
        work += b.uses
        continue
      case let s as StoreInst where o.index == 1:
        if (s.source as? Argument)?.parentBlock == memory.value.parentBlock || isLoadOfSelf(s.source) { continue }
        result.storesToSelf.append(i)
        continue
      case let a as AssignInst where o.index == 1:
        // A C function has no metatype argument: the assignment is what initialises.
        let isCFunction = (a.source as? ApplyInst)?.callee.type.canonicalType.rawType.functionTypeRepresentation == .cFunctionPointer
        if isCFunction || a.source.definingInstruction?.soptIsSelfInit ?? false
          || (a.source as? Argument).map({ $0.parentBlock == a.parentBlock && $0.isResultOfSelfInit }) ?? false {
          result.storesToSelf.append(i)
          use(i, .selfInit, 1)
          continue
        }
      case let l as SingleValueInstruction where l is LoadInst || l is LoadBorrowInst:
        collectClassBoxLoad(l)
        continue
      case is DestroyAddrInst:
        result.destroys.append(i)
        continue
      default:
        if i.isFlowSensitiveIsolation { use(i, .flowSensitiveSelfIsolation, 1); continue }
      }
      use(i, .escape, 1)
    }
  }

  private mutating func collectClassBoxLoad(_ l: SingleValueInstruction) {
    var work = Array(l.uses)
    while let o = work.popLast() {
      let i = o.instruction
      if i.isMethodLookupOnSelf { continue }
      switch i {
      case is StrongRetainInst, is EndBorrowInst: continue
      case is StrongReleaseInst, is DestroyValueInst:
        result.destroys.append(i)
        continue
      case let s as SingleValueInstruction where s is BeginBorrowInst || s is UpcastInst || s is UncheckedRefCastInst:
        work += s.uses
        continue
      case let s as StoreInst where s.destination == memory.value && isLoadOfSelf(s.source): continue
      default: break
      }
      if i.isSelfInitCall(on: o) { use(i, .selfInit, 1) } else if !i.isMetatypeOfUninitialized { use(i, .escape, 1) }
    }
  }

  /// An initialiser that gets a metatype: the assignment of the new value is what counts.
  mutating func collectDelegating() {
    var levels: [(value: Value, uses: [Operand], next: Int)] = [(memory.value, Array(memory.value.uses), 0)]
    while let at = levels.last {
      if at.next == at.uses.count { levels.removeLast(); continue }
      levels[levels.count - 1].next += 1
      let i = at.uses[at.next].instruction
      var kind = SoptInitUse.Kind.escape
      func isOnlyForType(_ v: SingleValueInstruction) -> Bool {
        var found = false
        for u in v.uses where !(u.instruction is EndBorrowInst) {
          if !(u.instruction is ValueMetatypeInst) { return false }
          found = true
        }
        return found
      }
      switch i {
      case is DestroyAddrInst: result.destroys.append(i); continue
      case is EndAccessInst: continue
      case let v as SingleValueInstruction where v is BeginAccessInst || v is MarkUnresolvedNonCopyableValueInst:
        levels.append((v, Array(v.uses), 0))
        continue
      case let a as AssignInst where a.destination == at.value: result.storesToSelf.append(i); kind = .initOrAssign
      case let c as CopyAddrInst where c.destination == at.value: result.storesToSelf.append(i); kind = .initOrAssign
      case let c as MarkUnresolvedMoveAddrInst where c.destination == at.value: result.storesToSelf.append(i); kind = .initialization
      // Not after a `load`: upstream wants that too, but its test for it is never true.
      case let l as LoadBorrowInst: if isOnlyForType(l) { kind = .loadForTypeOfSelf }
      case is ValueMetatypeInst: kind = .typeOfSelf
      default: if i.isFlowSensitiveIsolation { kind = .flowSensitiveSelfIsolation }
      }
      use(i, kind, 1)
    }
  }
}

extension Instruction {
  fileprivate func isSelfInitCall(on o: Operand) -> Bool {
    guard let a = nsilAsFullApplySite, soptIsSelfInit else { return false }
    return a.arguments.count > 0 && o.index == a.arguments.count
  }
}

extension AssignOrInitInst {
  /// The property that is assigned to; nil if it is a local variable.
  var soptProperty: VarDecl? { bridged.AssignOrInitInst_getProperty() }
  var soptPropertyName: String { bridged.node.detail?.member.map { $0.decl.nsilNameIdentifier.description } ?? "" }
  var selfOrLocal: Value { operands[0].value }
  var newValue: Value { operands[1].value }
  var initAccessor: Value { operands[2].value }
  var setter: Value { operands[3].value }
}
