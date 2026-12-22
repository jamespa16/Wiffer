// Calls of specialised functions: what became direct is loaded before the call and stored
// after it (replaceWithSpecializedCallee in lib/SILOptimizer/Utils/Generics.cpp).

/// Makes a call, or a closure, like `site` with another callee. The uses of `site` move to
/// it; `site` itself is for the caller to erase.
@discardableResult
func soptReplace(_ site: ApplySite, callee: Value, _ info: SoptReabstraction, _ c: FunctionPassContext) -> ApplySite {
  let f = site.parentFunction, builder = Builder(before: site, c)
  var arguments: [Value] = [], borrowed: [Value] = [], result: Value? = nil, error: Value? = nil
  let first = site.unappliedArgumentCount, conventions = site.calleeArgumentConventions
  for (i, v) in site.arguments.enumerated() {
    let n = first + i
    switch info.argument(n) {
    case .none: arguments.append(v)
    case .dropped: break
    case .direct:
      if n < info.errorIndex { result = v; continue }
      if n < info.firstParameter { error = v; continue }
      let isGuaranteed = (site as? PartialApplyInst)?.isOnStack ?? conventions[n].isGuaranteed
      if isGuaranteed {
        let (x, needsEnd) = builder.soptLoadBorrow(v, f)
        if needsEnd { borrowed.append(x) }
        arguments.append(x)
      } else { arguments.append(builder.soptLoadTake(v, f)) }
    }
  }
  func endBorrows(_ b: Builder) { for v in borrowed { b.createEndBorrow(of: v) } }
  func endBorrows(before i: Instruction) { endBorrows(Builder(before: i, location: site.location, c)) }
  func dropVoid(_ v: Value, _ b: Builder) {
    if !v.uses.isEmpty { v.uses.replaceAll(with: b.createTuple(type: v.type, elements: []), c) }
  }
  let none = SubstitutionMap(bridged: BridgedSubstitutionMap())

  switch site {
  case let a as ApplyInst:
    endBorrows(before: a.next!)
    let new = builder.createApply(function: callee, none, arguments: arguments, isNonThrowing: a.isNonThrowing, isNonAsync: a.isNonAsync)
    guard let result else { a.uses.replaceAll(with: new, c); return new }
    dropVoid(a, builder)
    if new.isCalleeNoReturn {
      builder.createUnreachable()
      _ = c.splitBlock(before: a)
    } else { builder.soptStoreInit(new, to: result, f) }
    return new
  case let t as TryApplyInst:
    let normal = t.normalBlock, failed = t.errorBlock
    endBorrows(before: normal.instructions.first!)
    endBorrows(before: failed.instructions.first!)
    let new = builder.createTryApply(function: callee, none, arguments: arguments, normalBlock: normal, errorBlock: failed, isNonAsync: t.isNonAsync)
    func argument(_ b: BasicBlock, for a: Value) -> Value {
      let type = a.type.objectType
      return b.addArgument(type: type, ownership: !f.hasOwnership || type.isTrivial(in: f) ? .none : .owned, c)
    }
    if let result {
      dropVoid(normal.arguments[0], Builder(before: normal.instructions.first!, location: site.location, c))
      normal.eraseArgument(at: 0, c)
      let v = argument(normal, for: result)
      Builder(before: normal.instructions.first!, location: site.location, c).soptStoreInit(v, to: result, f)
    }
    if let error {
      let v = argument(failed, for: error)
      Builder(before: failed.instructions.first!, location: site.location, c).soptStoreInit(v, to: error, f)
    }
    return new
  case let b as BeginApplyInst:
    for u in b.token.uses {
      switch u.instruction {
      case is EndApplyInst, is AbortApplyInst, is EndBorrowInst: endBorrows(before: u.instruction.next!)
      default: break
      }
    }
    let new = builder.createBeginApply(function: callee, none, arguments: arguments, isNonThrowing: b.isNonThrowing, isNonAsync: b.isNonAsync)
    for (x, y) in zip(b.results, new.results) { x.uses.replaceAll(with: y, c) }
    return new
  case let p as PartialApplyInst:
    if p.isOnStack && f.hasOwnership && !borrowed.isEmpty {
      for e in soptLifetimeEnds(p, c) {
        if let t = e as? TermInst { for s in t.successors { endBorrows(before: s.instructions.first!) } }
        else { endBorrows(before: e.next!) }
      }
    }
    let new = builder.soptPartialApply(callee, arguments, like: p)
    p.uses.replaceAll(with: new, c)
    return new
  default: fatalError("silopt: not an apply")
  }
}

extension Builder {
  func soptPartialApply(_ callee: Value, _ arguments: [Value], like p: PartialApplyInst) -> PartialApplyInst {
    createPartialApply(function: callee, substitutionMap: SubstitutionMap(bridged: BridgedSubstitutionMap()), capturedArguments: arguments,
                       calleeConvention: p.calleeConvention, hasUnknownResultIsolation: p.hasUnknownResultIsolation,
                       isOnStack: p.isOnStack, isNested: p.isNested, executionSemantics: p.executionSemantics)
  }
}

/// The body of a function with the generic one's conventions that calls the specialised one
/// (ReabstractionThunkGenerator).
func soptBuildThunk(_ thunk: Function, calling f: Function, _ info: SoptReabstraction, _ context: BridgedPassContext) {
  let nested = soptContext(of: thunk, in: context)
  defer { nested.finish() }
  let c = FunctionPassContext(_bridged: nested.bridged)
  let entry = thunk.bridged.appendBlock().block, location = thunk.location.asAutoGenerated
  func end(_ b: BasicBlock) -> Builder { Builder(atEndOf: b, location: location, c) }
  let own = nsilArgumentTypes(thunk.bridged.node.nsilType, thunk.bridged.node.module.hasLoweredAddresses)
  var arguments: [Value] = [], borrowed: [Value] = [], result: Value? = nil, error: Value? = nil
  // What was dropped is in neither function.
  let changes = info.changes.filter { $0 != .dropped }
  var next = 0
  for (i, t) in own.enumerated() {
    let a = entry.addFunctionArgument(type: t.type, c)
    let isDirect = thunk.bridged.node.module.hasLoweredAddresses && changes[i] == .direct
    if isDirect && i < info.errorIndex { result = a; continue }
    if isDirect && i < info.firstParameter { error = a; continue }
    a.bridged.copyFlags(f.argument(at: next).bridged)
    next += 1
    if !isDirect { arguments.append(a) } else if a.convention.isGuaranteed {
      let (x, needsEnd) = end(entry).soptLoadBorrow(a, thunk)
      if needsEnd { borrowed.append(x) }
      arguments.append(x)
    } else { arguments.append(end(entry).soptLoadTake(a, thunk)) }
  }
  let reference = end(entry).createFunctionRef(f), none = SubstitutionMap(bridged: BridgedSubstitutionMap())
  let type = f.bridged.node.nsilType, t = type.node.function!
  func owned(_ x: Type) -> Ownership { !thunk.hasOwnership || x.isAddress || x.isTrivial(in: thunk) ? .none : .owned }
  var value: Value, last = entry
  if let e = t.errorResult {
    let normal = c.createBlock(after: entry), failed = c.createBlock(after: normal)
    end(entry).createTryApply(function: reference, none, arguments: arguments, normalBlock: normal, errorBlock: failed)
    for v in borrowed { end(failed).createEndBorrow(of: v) }
    if e.convention == .Indirect { end(failed).soptThrowAddr(c) } else {
      let x = BridgedType(e.type.getRawType()).type
      let v = failed.addArgument(type: x, ownership: owned(x), c)
      if let error {
        end(failed).soptStoreInit(v, to: error, thunk)
        end(failed).soptThrowAddr(c)
      } else { end(failed).createThrow(of: v) }
    }
    let r = nsilResultType(type, thunk.bridged.node.module.hasLoweredAddresses).type
    value = normal.addArgument(type: r, ownership: owned(r), c)
    last = normal
  } else { value = end(entry).createApply(function: reference, none, arguments: arguments) }
  for v in borrowed { end(last).createEndBorrow(of: v) }
  if let result {
    end(last).soptStoreInit(value, to: result, thunk)
    value = end(last).createTuple(type: nsilResultType(thunk.bridged.node.nsilType, true).type, elements: [])
  }
  end(last).createReturn(of: value)
}
