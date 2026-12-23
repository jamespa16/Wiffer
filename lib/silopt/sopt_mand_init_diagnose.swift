// What "definite-init" says about uses that come too early, stores that come too late and
// ways out of an initialiser that leave something out. Upstream's messages, at its places
// (the handle...Failure and diagnose... functions of DefiniteInitialization.cpp).

extension Location {
  /// Not of code that the compiler has added without a place of its own.
  var soptHasSource: Bool { sourceLoc != nil || fileNameAndPosition.map { $0.line > 0 } ?? false }
}

/// The function as a method would name it: `x` of a property's accessor.
private struct SoptInitMethod {
  let decl: Decl
  init?(_ d: Decl?) {
    guard let d, d is FuncDecl else { return nil }
    decl = d
  }
  init?(_ f: Function?) { self.init(f?.bridged.node.nsilDeclRef?.decl) }

  var name: String { "'\(decl.nsilNameIdentifier.description)'" }
  var isAccessor: Bool { !decl.nsilAccessorKind.isEmpty }
  var isSubscript: Bool { isAccessor && decl.nsilNameIdentifier.description == "subscript" }
  /// The accessor changes the value or replaces it.
  var isMutator: Bool {
    switch String(decl.nsilAccessorKind) {
    case "getter", "read", "read2", "addressor", "borrow": return false
    default: return true
    }
  }
  var isOperator: Bool {
    switch decl.nsilNameIdentifier.description.utf8.first {
    case nil: return false
    case let c?: return !isAccessor && "/=-+!*%<>&|^~?".utf8.contains(c)
    }
  }
}

extension SoptInitChecker {
  // MARK: Reporting

  func diagnose(_ id: NsilDiagID, _ arguments: [String], at l: Location, fixIts: [(start: swift.SourceLoc, length: Int, text: String)] = []) {
    var d = NsilDiagnostic(id: id, arguments: arguments, location: l.bridged.getSourceLocation(), fixIts: fixIts)
    if l.bridged.isFilenameAndLocation() { d.filePosition = l.bridged.getFilenameAndLocation() }
    f.bridged.node.module.ast.diagnose(d)
  }

  /// False if nobody gets there, if there was an error at this place already, or if it is a load
  /// for a setter of assign_or_init, which is only called when all has a value.
  func shouldDiagnose(_ i: Instruction) -> Bool {
    if reachable.isEmpty {
      var work = [f.entryBlock]
      reachable.insert(SwiftObject(f.entryBlock))
      while let b = work.popLast() {
        for s in b.successors where reachable.insert(SwiftObject(s)).inserted { work.append(s) }
      }
    }
    if !reachable.contains(SwiftObject(i.parentBlock)) || errors.contains(where: { $0.hasSameSourceLocation(as: i.location) }) { return false }
    if let v = i as? SingleValueInstruction {
      let users = v.uses.filter {
        !($0.instruction is DestroyValueInst || $0.instruction is CopyValueInst || $0.instruction is BeginBorrowInst || $0.instruction is EndBorrowInst)
      }
      var n = 0, closure: PartialApplyInst? = nil
      for u in users { n += 1; closure = u.instruction as? PartialApplyInst }
      if n == 1, let closure, closure.uses.contains(where: { $0.instruction is AssignOrInitInst }) { return false }
    }
    errors.append(i.location)
    return true
  }

  private func diagnose(_ id: NsilDiagID, _ arguments: [String] = [], onceAt i: Instruction) {
    if shouldDiagnose(i) { diagnose(id, arguments, at: i.location) }
  }

  private var isDelegatingNumber: String { memory.isDelegating ? "1" : "0" }

  /// `self` is used after the call of the other initialiser that has thrown.
  func diagnoseConsumed(_ i: Instruction) { diagnose(.self_inside_catch_superselfinit, [isDelegatingNumber], onceAt: i) }

  /// A note for each stored property that has no value.
  private func noteUninitialized(_ u: SoptInitUse) {
    let s = states(at: u.inst!, u.elements)
    for e in u.elements where s[e] != .yes {
      if e == memory.numElements - 1 && memory.isDerivedSelf { continue }
      let (name, d) = memory.name(of: e)
      if let d, !d.nsilFlags.contains(.isImplicit), d.nsilLoc.isValid() {
        f.bridged.node.module.ast.diagnose(NsilDiagnostic(id: .stored_property_not_initialized, arguments: [name], location: d.nsilLoc, fixIts: []))
      } else { diagnose(.stored_property_not_initialized, [name], at: u.inst!.location) }
    }
  }

  /// An error that names the first element without a value.
  func diagnoseInit(_ u: SoptInitUse, _ id: NsilDiagID) {
    let i = u.inst!
    if !shouldDiagnose(i) { return }
    let name = memory.name(of: firstUninitialized(at: i, u.elements) ?? u.first).text
    // The first elements, not those of the use: upstream does that, too.
    let isLet = (0 ..< u.count).allSatisfy { memory.isLet($0) } ? "true" : "false"
    diagnose(id, [name, isLet], at: i.location.soptHasSource ? i.location : f.location)
    if !memory.isSelf { diagnose(.variable_defined_here, [isLet], at: memory.mark.location) }
  }

  // MARK: Stores

  /// A `let` that has a value, at least on some ways. True if that was reported.
  func diagnoseLetStore(_ u: SoptInitUse, _ s: SoptInitStates) -> Bool {
    let i = u.inst!
    for e in u.elements where s[e] != .no && memory.isLet(e) && shouldDiagnose(i) {
      let (name, d) = memory.name(of: e)
      diagnose(.immutable_property_already_initialized, [name], at: i.location)
      if let d {
        if d.nsilFlags.contains(.hasInitialValue) {
          f.bridged.node.module.ast.diagnose(NsilDiagnostic(id: .initial_value_provided_in_let_decl, arguments: [], location: d.nsilLoc, fixIts: []))
        }
        d.bridged.Var_emitLetToVarNoteIfSimple()
      }
      return true
    }
    return false
  }

  private func crossModuleArguments(isPartial: Bool) -> [String] {
    let d = memory.type.nominal!
    var module: Decl = d
    while let p = module.nsilParent { module = p.getAs(Decl.self) }
    return ["'\(memory.type.canonicalType.rawType)'", isPartial ? "true" : "false", "'\(module.nsilNameIdentifier.description)'",
            d.bridged.hasClangNode() ? "true" : "false"]
  }

  /// In an extension of another module's struct only `self` as a whole can be stored to.
  func diagnoseCrossModule(_ i: Instruction, isUninitialized: Bool) {
    diagnose(.designated_init_in_cross_module_extension, crossModuleArguments(isPartial: !isUninitialized), at: i.location)
    if isUninitialized { suggestInit(i) }
    wantsCrossModuleDiagnostic = false
  }

  /// Structs of C have an initialiser that sets everything to zero.
  private func suggestInit(_ i: Instruction) {
    if hasSuggestedInit { return }
    hasSuggestedInit = true
    guard let d = memory.type.nominal as? StructDecl, d.bridged.hasClangNode() else { return }
    diagnose(.designated_init_c_struct_fix, [], at: i.location, fixIts: [(i.location.bridged.getSourceLocation(), 0, "self.init()\n")])
  }

  // MARK: `inout`

  private func apply(of i: Instruction, _ isSelf: inout Bool) -> FullApplySite? {
    if let a = i.nsilAsFullApplySite { return a }
    guard let o = i as? OpenExistentialAddrInst else { return nil }
    for u in o.uses {
      guard let a = u.instruction.nsilAsFullApplySite else { continue }
      isSelf = a.selfArgument.map { $0 == o } ?? false
      return a
    }
    return nil
  }

  func checkInOut(_ u: SoptInitUse) {
    let i = u.inst!, a = check(u)
    if !a.isInitialized {
      if a.isSelfConsumed { diagnoseConsumed(i); return }
      diagnoseInit(u, i is AddressToPointerInst ? .variable_addrtaken_before_initialized
                   : u.kind == .inOutSelfArgument ? .variable_used_before_initialized : .variable_inout_before_initialized)
      return
    }
    // A `let` can't be changed even if it has a value.
    guard let e = u.elements.first(where: { memory.isLet($0) }) else { return }
    let (name, d) = memory.name(of: e)
    var isSelf = u.kind == .inOutSelfArgument, method: SoptInitMethod? = nil, isAssignment = false
    if let a = apply(of: i, &isSelf) {
      method = SoptInitMethod(a.callee.definingInstruction?.soptMethod?.decl) ?? SoptInitMethod(a.referencedFunction)
      isAssignment = method == nil && a.bridged.node.nsilLocation.node == .assignment
    }
    if let m = method, m.isAccessor && isSelf {
      diagnose(m.isMutator ? .mutation_of_property_of_immutable_value : .using_mutating_accessor_on_immutable_value,
               [m.name, m.isSubscript ? "true" : "false", name], at: i.location)
    } else if let m = method, m.isOperator || isSelf {
      diagnose(.mutating_method_called_on_immutable_value, [m.name, m.isOperator ? "1" : "0", name], at: i.location)
    } else { diagnose(isAssignment ? .assignment_to_immutable_value : .immutable_value_passed_inout, [name], at: i.location) }
    d?.bridged.Var_emitLetToVarNoteIfSimple()
  }

  // MARK: Escapes

  /// The value goes to `return`, maybe as an optional: a failable initialiser's epilogue.
  private func isOptionalForReturn(_ e: EnumInst) -> Bool {
    guard e.type.isOptional, let b = e.uses.singleUse?.instruction as? BranchInst, b.operands.count == 1 else { return false }
    return b.targetBlock.arguments[0].uses.singleUse?.instruction is ReturnInst
  }

  private func isLoadForReturn(_ l: SingleValueInstruction) -> Bool {
    var isReturned = false
    for u in l.uses {
      switch u.instruction {
      case is RetainValueInst: continue
      case is ReturnInst: isReturned = true
      case let e as EnumInst where isOptionalForReturn(e): isReturned = true
      default: return false
      }
    }
    return isReturned
  }

  private func isCopyToResult(_ i: Instruction) -> Bool {
    guard let c = i as? CopyAddrInst, c.isInitializationOfDestination, let a = f.arguments.first else { return false }
    return a == c.destination
  }

  private var beforeInit: NsilDiagID {
    !memory.isDelegating ? .self_before_superinit : memory.isClassSelf ? .self_before_selfinit : .self_before_selfinit_value_type
  }

  func diagnoseEscape(_ u: SoptInitUse, _ a: Answer) {
    let i = u.inst!
    if a.isSelfConsumed { diagnoseConsumed(i); return }
    if memory.isDelegating || memory.mark.kind == .derivedSelfOnly {
      if diagnoseMethodCall(u, isSuperInitDone: false) || !shouldDiagnose(i) { return }
      if (i as? LoadInst).map({ isLoadForReturn($0) }) ?? false || i is ReturnInst || !memory.isClassSelf && isCopyToResult(i) {
        diagnose(.superselfinit_not_called_before_return, [isDelegatingNumber], at: i.location)
        return
      }
      diagnose(beforeInit, [], at: i.location)
      if memory.isDelegating && !memory.isClassSelf && a.isUninitialized { suggestInit(i) }
      return
    }
    if i is ApplyInst && memory.isSelf && !memory.isClassSelf || i is PartialApplyInst && memory.isClassSelf {
      if !shouldDiagnose(i) { return }
      diagnose(i is ApplyInst ? .use_of_self_before_fully_init : .self_closure_use_uninit, [], at: i.location)
      noteUninitialized(u)
      return
    }
    // mark_function_escape is there for what uses a global variable, and says what that is.
    var id = NsilDiagID.variable_closure_use_uninit
    if i is MarkFunctionEscapeInst {
      let l = i.bridged.node.nsilLocation
      if !i.location.isClosureExpr { id = l.node == .defer ? .variable_defer_use_uninit : .variable_function_use_uninit }
    } else if i is UncheckedTakeEnumDataAddrInst || i is UncheckedInPlaceEnumDataAddrInst || i is UncheckedBorrowEnumDataAddrInst {
      id = .variable_used_before_initialized       // optional chaining
    }
    diagnoseInit(u, id)
  }

  // MARK: Methods and properties of `self`

  private func useBefore(isSuperInitDone: Bool = false) -> String { isSuperInitDone ? "0" : memory.isAnyDerivedSelf ? "1" : "2" }

  private func diagnoseField(_ r: RefElementAddrInst) {
    guard shouldDiagnose(r) else { return }
    let name = r.varDecl.map { $0.nsilNameIdentifier.description } ?? ""
    diagnose(.self_use_before_fully_init, ["'\(name)'", "true", useBefore()], at: r.location)
  }

  /// `self` is put in memory for a call of a method that takes it there: a witness.
  private func methodOfTemporary(source: Value, destination: Value, address: Value) -> SoptInitMethod? {
    let v = (source as? BeginBorrowInst)?.borrowedValue ?? source
    guard v == memory.value, destination is AllocStackInst, memory.isClassSelf else { return nil }
    var call: ApplyInst? = nil
    for u in address.uses {
      if let a = u.instruction as? ApplyInst {
        if call != nil || u.index != 1 { return nil }
        call = a
      }
    }
    return SoptInitMethod(call?.referencedFunction)
  }

  private func diagnoseMethodCall(_ u: SoptInitUse, isSuperInitDone: Bool) -> Bool {
    let i = u.inst!
    var method: SoptInitMethod? = nil
    switch i {
    case let r as RefElementAddrInst: diagnoseField(r); return true
    case let b as BeginBorrowInst:
      var work = Array(b.uses)
      while let o = work.popLast() {
        switch o.instruction {
        case is EndBorrowInst: continue
        case let x as UpcastInst: work += x.uses
        case let x as UncheckedRefCastInst: work += x.uses
        case let r as RefElementAddrInst: diagnoseField(r); return true
        default: return false
        }
      }
    case let c as UpcastInst:
      if !isSuperInitDone, let r = c.uses.singleUse?.instruction as? RefElementAddrInst { diagnoseField(r); return true }
      // A method of the superclass.
      var lookup: Instruction? = nil, call: ApplyInst? = nil, release: Instruction? = nil
      loop: for o in c.uses {
        switch o.instruction {
        case let a as ApplyInst where call == nil: call = a
        case let m where (m is ClassMethodInst || m is ObjCMethodInst) && lookup == nil: lookup = m
        case let r where (r is ReleaseValueInst || r is StrongReleaseInst) && release == nil: release = r
        default: lookup = nil; break loop
        }
      }
      if call != nil && release == nil { method = SoptInitMethod(lookup?.soptMethod?.decl) }
    case let a as ApplyInst where memory.isClassSelf:
      if let d = a.callee.definingInstruction, d is ClassMethodInst || d is ObjCMethodInst { method = SoptInitMethod(d.soptMethod?.decl) }
      if let g = a.referencedFunction, g.bridged.node.nsilDeclRef != nil { method = SoptInitMethod(g) }
    case let s as StoreInst: method = methodOfTemporary(source: s.source, destination: s.destination, address: s.destination)
    case let s as StoreBorrowInst: method = methodOfTemporary(source: s.source, destination: s.destination, address: s)
    default: break
    }
    guard let method else { return false }
    if shouldDiagnose(i) {
      diagnose(.self_use_before_fully_init, [method.name, method.isAccessor ? "true" : "false", useBefore(isSuperInitDone: isSuperInitDone)], at: i.location)
      if isSuperInitDone { noteUninitialized(u) }
    }
    return true
  }

  // MARK: Loads

  /// The end of the initialiser of a struct or enum.
  private func diagnoseReturn(_ u: SoptInitUse, at l: Location) -> Bool {
    if !memory.isSelf || memory.isClassSelf || memory.isDelegating { return false }
    if !shouldDiagnose(u.inst!) { return true }
    if memory.mark.kind == .crossModuleRootSelf && memory.hasDummyElement {
      diagnose(.designated_init_in_cross_module_extension, crossModuleArguments(isPartial: !check(u).isUninitialized), at: l)
    } else {
      diagnose(.return_from_init_without_initing_stored_properties, [], at: l)
      noteUninitialized(u)
    }
    return true
  }

  /// `return` in a failable initialiser where nothing has a value yet: probably `return nil`.
  private func diagnoseMissingNil(_ u: SoptInitUse) -> Bool {
    guard let d = f.bridged.node.nsilDeclRef?.decl as? ConstructorDecl, d.isFailable else { return false }
    let b = u.inst!.parentBlock
    guard let t = ([b.terminator] + b.predecessors.map { $0.terminator })
      .first(where: { $0.location.isReturn && firstUninitialized(at: $0, u.elements) != nil }), shouldDiagnose(u.inst!) else { return false }
    let end = t.location.bridged.getSourceLocation()
    diagnose(.return_from_failable_init_without_nil, [], at: t.location,
             fixIts: end.isValid() ? [(end, "return".utf8.count, "return nil")] : [])
    noteUninitialized(u)
    return true
  }

  func diagnoseLoad(_ u: SoptInitUse, _ a: Answer) {
    let i = u.inst!
    if let s = i as? StoreInst, s.destination == memory.value, memory.isClassSelf { return }
    if a.isSelfConsumed { diagnoseConsumed(i); return }
    if diagnoseMissingNil(u) { return }
    let isLoad = i is LoadInst || i is LoadBorrowInst
    if isLoad && isLoadForReturn(i as! SingleValueInstruction) {
      // The epilogue is at the end of the function. The `return` that leads there says more.
      var l = i.location, t = i.parentBlock.terminator
      if t.location.isReturn { l = t.location } else {
        for p in i.parentBlock.predecessors {
          t = p.terminator
          if t.location.isReturn && firstUninitialized(at: t, u.elements) != nil { l = t.location }
        }
      }
      if diagnoseReturn(u, at: l) { return }
    }
    if isCopyToResult(i) && diagnoseReturn(u, at: i.location) { return }
    if (i as? EnumInst).map({ isOptionalForReturn($0) }) ?? false && memory.isNonRootClassSelf || i is ReturnInst && memory.isSelf {
      if !shouldDiagnose(i) { return }
      if a.isSuperInitDone {
        diagnose(.return_from_init_without_initing_stored_properties, [], at: i.location)
        noteUninitialized(u)
      } else { diagnose(.superselfinit_not_called_before_return, [isDelegatingNumber], at: i.location) }
      return
    }
    if diagnoseMethodCall(u, isSuperInitDone: a.isSuperInitDone) { return }
    if !a.isSuperInitDone { diagnose(beforeInit, onceAt: i); return }
    if i is ApplyInst && memory.isClassSelf || isLoad && memory.isSelf && !memory.isClassSelf {
      if !shouldDiagnose(i) { return }
      diagnose(.use_of_self_before_fully_init, [], at: i.location)
      noteUninitialized(u)
      return
    }
    // A load for a closure that captures the value.
    diagnoseInit(u, isLoad && i.location.isClosureExpr ? .variable_closure_use_uninit : .variable_used_before_initialized)
  }
}
