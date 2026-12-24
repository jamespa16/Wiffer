// Calls that read or write through a key path that is written down in the same function
// become direct accesses: lib/SILOptimizer/Utils/KeyPathProjector.cpp, and
// tryOptimizeKeypath in SILCombinerApplyVisitors.cpp. Upstream nests a callback for each
// component. Here all of them are looked at first, so that nothing is made if one can't be
// done; then each is entered in order and left in reverse.

private enum SoptKeyPathAccess { case get, set, modify }

private struct SoptKeyPathStep {
  var component: NsilKeyPathComponent
  var access = SoptKeyPathAccess.get
  /// Of a stored property; for a class, those of its superclasses come first.
  var field = 0
  /// Of a stored property of a class: the superclasses to go through.
  var isInClass = false, upcasts: [Type] = []
  /// An address, as the functions of the runtime take it.
  var type: Type
}

/// What is left to do after the access, the last one first.
private enum SoptKeyPathExit {
  case classField(BeginAccessInst?, borrow: LoadBorrowInst?)
  case buffer(Value)
  case setter(Function, Value, base: Value)
  case readPayload(Value, of: Value)
  case writtenPayload(of: Value)
  case modifiedPayload(Value, of: Value)
  case chain(payload: Value, copy: Value, none: BasicBlock, end: BasicBlock, open: BeginAccessInst?)
}

private struct SoptKeyPathProjector {
  let context: FunctionPassContext, function: Function, location: Location
  let keyPath: KeyPathInst, substitutions: BridgedSubstitutionMap, checksExclusivity: Bool
  var steps: [SoptKeyPathStep] = []
  var hasChain = false
  /// New instructions go in front of `next`, if it is in `block`, or to the end of that.
  var block: BasicBlock
  let next: Instruction
  var open: BeginAccessInst? = nil

  /// Nil: a component can't be done.
  init?(_ keyPath: KeyPathInst, _ access: SoptKeyPathAccess, before next: Instruction, checksExclusivity: Bool, _ c: FunctionPassContext) {
    guard let d = keyPath.bridged.node.detail, let pattern = d.keyPath else { return nil }
    self.keyPath = keyPath; self.next = next; self.checksExclusivity = checksExclusivity; context = c
    function = next.parentFunction; location = next.location; block = next.parentBlock; substitutions = d.substitutions
    var base = pattern.root.subst(substitutions)
    for x in pattern.components {
      let type = x.type.subst(substitutions)
      var s = SoptKeyPathStep(component: x, type: function.bridged.getLoweredType(type, true).type.addressType)
      switch x.kind {
      case .storedProperty:
        guard let v = x.property as? VarDecl else { return nil }
        if let d = base.node.kind == .nominal ? base.node.decl.decl as? StructDecl : nil {
          guard let i = d.nsilFields.firstIndex(where: { $0 === v }) else { return nil }
          s.field = i
        } else {
          s.isInClass = true
          // The property may be a superclass's.
          var at = base, isFound = false
          for _ in 0 ..< 1000 {
            guard at.type != nil else { return nil }
            if at.node.kind == .nominal {
              guard let d = at.node.decl.decl as? ClassDecl else { return nil }
              if let i = d.nsilFields.firstIndex(where: { $0 === v }) { s.field += i; isFound = true; break }
            } else if at.node.kind != .archetype { return nil }
            at = at.getSuperClassType()
            if at.type != nil { s.upcasts.append(function.bridged.getLoweredType(at, false).type) }
          }
          if !isFound { return nil }
          for _ in 0 ..< 1000 {
            at = at.getSuperClassType()
            guard at.type != nil, let d = at.node.decl.decl as? ClassDecl else { break }
            s.field += d.nsilFields.count
          }
        }
      case .tupleElement:
        guard base.node.kind == .tuple, x.element < base.node.children.count else { return nil }
      case .gettableProperty, .settableProperty:
        // Captured values and generic arguments of its own: upstream doesn't do these, either.
        if !x.indices.isEmpty || !x.externalArguments.isEmpty || x.getter == nil { return nil }
      case .optionalChain, .optionalForce:
        if !base.type_.isOptional { return nil }
        if x.kind == .optionalChain { hasChain = true }
      case .optionalWrap:
        if !type.type_.isOptional { return nil }
      }
      steps.append(s)
      base = type
    }
    if hasChain && (access != .get || !base.type_.isOptional) { return nil }

    // What the last access needs from those before it.
    var a = access
    for i in steps.indices.reversed() {
      steps[i].access = a
      switch steps[i].component.kind {
      case .storedProperty: a = a == .get || steps[i].isInClass ? .get : .modify
      case .tupleElement: a = a == .get ? .get : .modify
      case .settableProperty where a != .get:
        if steps[i].component.setter == nil { return nil }
        a = steps[i].component.hasMutatingSetter ? .modify : .get
      case .gettableProperty, .settableProperty, .optionalWrap:
        if a != .get { return nil }
      case .optionalChain, .optionalForce: break
      }
    }
    rootAccess = a
  }
  private var rootAccess = SoptKeyPathAccess.get

  var builder: Builder {
    next.parentBlock == block ? Builder(before: next, location: location, context) : Builder(atEndOf: block, location: location, context)
  }

  private func inject(_ index: Int, _ optional: Value) {
    var s = NsilInstSpec(.injectEnumAddrInst)
    s.operands = [optional]
    s.small = index
    insert(s)
  }
  private func insert(_ s: NsilInstSpec) {
    var s = s
    s.location = location.bridged
    let module = function.bridged.node.module, new = module.append(s, to: block)!
    if next.parentBlock == block { module.move(new.bridged.obj, before: next.bridged.obj) }
    context.notifyInstructionsChanged()
  }

  private mutating func endOpenAccess() {
    if let o = open { _ = builder.createEndAccess(beginAccess: o) }
    open = nil
  }

  /// `use` gets the address: initialised memory for `get`, uninitialised for `set`.
  mutating func project(_ root: Value, _ use: (Value, Builder) -> ()) {
    let some = Builder.optionalSomeCaseIndex
    var exits: [SoptKeyPathExit] = [], at = root, chainResult: Value? = nil
    if hasChain { chainResult = builder.createAllocStack(steps.last!.type.objectType) }
    if rootAccess == .set { _ = builder.createDestroyAddr(address: root) }

    for s in steps {
      let base = at
      switch s.component.kind {
      case .storedProperty where !s.isInClass, .tupleElement:
        at = s.component.kind == .tupleElement ? builder.createTupleElementAddr(tupleAddress: base, elementIndex: s.component.element)
                                               : builder.createStructElementAddr(structAddress: base, fieldIndex: s.field)
        if s.access == .set { _ = builder.createDestroyAddr(address: at) }

      case .storedProperty:
        let borrow = function.hasOwnership ? builder.createLoadBorrow(fromAddress: base) : nil
        var object: Value = borrow ?? builder.createLoad(fromAddress: base, ownership: .unqualified)
        // Whatever this object was read from is done with.
        endOpenAccess()
        for t in s.upcasts { object = builder.createUpcast(from: object, to: t) }
        let b = builder
        at = b.bridged.createRefElementAddr(object.bridged, s.field).getAs(RefElementAddrInst.self)
        if checksExclusivity {
          let kind: BeginAccessInst.AccessKind = s.access == .get ? .read : .modify
          open = b.bridged.createBeginAccess(at.bridged, kind.rawValue, BeginAccessInst.Enforcement.dynamic.rawValue).getAs(BeginAccessInst.self)
          at = open!
        }
        context.notifyInstructionsChanged()
        if s.access == .set { _ = b.createDestroyAddr(address: at) }
        exits.append(.classField(open, borrow: borrow))

      case .gettableProperty, .settableProperty:
        let b = builder, buffer = b.createAllocStack(s.type.objectType)
        if s.access != .set { _ = b.createApply(function: b.createFunctionRef(s.component.getter!), SubstitutionMap(bridged: substitutions), arguments: [buffer, base]) }
        if s.access == .get { endOpenAccess() }
        exits.append(.buffer(buffer))
        if s.access != .get { exits.append(.setter(s.component.setter!, buffer, base: base)) }
        at = buffer

      case .optionalWrap:
        let b = builder, buffer = b.createAllocStack(s.type.objectType)
        let payload = b.createInitEnumDataAddr(enumAddress: buffer, caseIndex: some, type: base.type.addressType)
        _ = b.createCopyAddr(from: base, to: payload, takeSource: false, initializeDest: true)
        inject(some, buffer)
        exits.append(.buffer(buffer))
        at = buffer

      case .optionalForce:
        let b = builder
        if s.access != .set {
          let int1 = context.getBuiltinIntegerType(bitWidth: 1)
          let no = b.createIntegerLiteral(0, type: int1), yes = b.createIntegerLiteral(-1, type: int1)
          let isNil = b.bridged.createSelectEnum(base.bridged, int1.bridged, [(Builder.optionalNoneCaseIndex, yes.bridged), (some, no.bridged)],
                                                 OptionalBridgedValue(obj: nil)).getAs(SelectEnumAddrInst.self)
          _ = b.createCondFail(condition: isNil, message: "unexpectedly found nil while unwrapping an Optional key-path expression")
        }
        switch s.access {
        case .get:
          // Taking the payload out would destroy the optional.
          let copy = b.createAllocStack(base.type.objectType)
          _ = b.createCopyAddr(from: base, to: copy, takeSource: false, initializeDest: true)
          at = b.createUncheckedInPlaceEnumDataAddr(enumAddress: copy, caseIndex: some)
          exits.append(.readPayload(at, of: copy))
        case .set:
          at = b.createInitEnumDataAddr(enumAddress: base, caseIndex: some, type: s.type)
          exits.append(.writtenPayload(of: base))
        case .modify:
          let buffer = b.createAllocStack(s.type.objectType)
          _ = b.createCopyAddr(from: b.createUncheckedInPlaceEnumDataAddr(enumAddress: base, caseIndex: some), to: buffer, takeSource: true, initializeDest: true)
          at = buffer
          exits.append(.modifiedPayload(buffer, of: base))
        }

      case .optionalChain:
        let end = next.parentBlock == block ? context.splitBlock(before: next) : context.createBlock(after: block)
        let isSome = context.createBlock(after: block), isNone = context.createBlock(after: isSome)
        _ = builder.createSwitchEnumAddr(enumAddress: base, cases: [(Builder.optionalNoneCaseIndex, isNone), (some, isSome)])
        block = isSome
        let b = builder, copy = b.createAllocStack(base.type.objectType)
        _ = b.createCopyAddr(from: base, to: copy, takeSource: false, initializeDest: true)
        at = b.createUncheckedInPlaceEnumDataAddr(enumAddress: copy, caseIndex: some)
        exits.append(.chain(payload: at, copy: copy, none: isNone, end: end, open: open))
      }
    }
    if let r = chainResult {
      _ = builder.createCopyAddr(from: at, to: r, takeSource: false, initializeDest: true)
    } else {
      use(at, builder)
    }

    while let e = exits.popLast() {
      switch e {
      case .classField(let access, let borrow):
        // Otherwise it ended when the next object had been read.
        if let access, access == open { endOpenAccess() }
        if let borrow { _ = builder.createEndBorrow(of: borrow) }
      case .buffer(let a):
        let b = builder
        _ = b.createDestroyAddr(address: a)
        _ = b.createDeallocStack(a)
      case .setter(let f, let a, let base):
        let b = builder
        _ = b.createApply(function: b.createFunctionRef(f), SubstitutionMap(bridged: substitutions), arguments: [a, base])
      case .readPayload(let p, let copy):
        let b = builder
        _ = b.createDestroyAddr(address: p)
        _ = b.createDeallocStack(copy)
      case .writtenPayload(let o): inject(some, o)
      case .modifiedPayload(let a, let o):
        let b = builder, p = b.createInitEnumDataAddr(enumAddress: o, caseIndex: some, type: a.type)
        _ = b.createCopyAddr(from: a, to: p, takeSource: true, initializeDest: true)
        _ = b.createDeallocStack(a)
        inject(some, o)
      case .chain(let p, let copy, let isNone, let end, let before):
        let b = builder
        _ = b.createDestroyAddr(address: p)
        _ = b.createDeallocStack(copy)
        _ = b.createBranch(to: end)
        block = isNone
        // What ended on the way where there is a value has to end here, too.
        if let before, before != open { _ = builder.createEndAccess(beginAccess: before) }
        inject(Builder.optionalNoneCaseIndex, chainResult!)
        _ = builder.createBranch(to: end)
        block = end
      }
    }
    if let r = chainResult {
      let b = builder
      use(r, b)
      _ = b.createDestroyAddr(address: r)
      _ = b.createDeallocStack(r)
    }
  }
}

private extension BridgedASTType {
  var type_: ASTType { ASTType(bridged: self) }
}

extension BridgedPassContext {
  /// KeyPathProjector::getLiteralKeyPath
  private func literalKeyPath(_ v: Value) -> KeyPathInst? {
    var v = v
    while true {
      switch v {
      case let k as KeyPathInst: return k
      case is BeginBorrowInst, is CopyValueInst, is MoveValueInst, is UpcastInst, is OpenExistentialRefInst: v = (v as! SingleValueInstruction).operands[0].value
      default: return nil
      }
    }
  }

  /// Makes what replaces a call that has a key path of this function. The caller erases the
  /// call. Not here: `_kvcKeyPathString`, which only Objective-C has a use for.
  public func tryOptimizeKeypath(_ apply: BridgedInstruction) -> Bool {
    guard let a = apply.instruction as? ApplyInst, a.uses.isEmpty || a.callee is ClassMethodInst else { return false }
    let c = FunctionPassContext(_bridged: context.bridged)
    if let m = a.callee as? ClassMethodInst { return optimizeOffset(a, m, c) }
    guard let f = a.referencedFunction, a.arguments.count == 3, let sets = NsilCallLog.setsThroughKeyPath(f) else { return false }
    guard let k = literalKeyPath(a.arguments[sets ? 1 : 2]),
          var p = SoptKeyPathProjector(k, sets ? .set : .get, before: a, checksExclusivity: manager.options.enforcesDynamicExclusivity, c) else { return false }
    let root = a.arguments[sets ? 0 : 1], value = a.arguments[sets ? 2 : 0]
    let calls = module.callLog?.made.count ?? 0
    p.project(root) { at, b in
      if sets { _ = b.createCopyAddr(from: value, to: at, takeSource: true, initializeDest: true) }
      else { _ = b.createCopyAddr(from: at, to: value, takeSource: false, initializeDest: true) }
    }
    // The copy is what stands for the call; accessors may not stand for another one.
    if let l = module.callLog { l.made.removeSubrange(calls...) }
    return true
  }

  /// tryOptimizeKeypathOffsetOf: `_storedInlineOffset`, which `MemoryLayout.offset(of:)` asks for.
  private func optimizeOffset(_ a: ApplyInst, _ m: ClassMethodInst, _ c: FunctionPassContext) -> Bool {
    guard a.arguments.count == 1, NsilCallLog.isInlineOffset(m), let k = literalKeyPath(a.arguments[0]), let pattern = k.bridged.node.detail?.keyPath,
          a.type.isOptional else { return false }
    let subs = k.bridged.node.detail!.substitutions, f = a.parentFunction
    var base = pattern.root.subst(subs), hasOffset = true
    for x in pattern.components {
      switch x.kind {
      case .storedProperty: if !(base.node.kind == .nominal && base.node.decl.decl is StructDecl) { hasOffset = false }
      case .tupleElement: break
      case .gettableProperty, .settableProperty:
        // The property of another library may become a stored one.
        if x.external != nil { return false }
        hasOffset = false
      case .optionalChain, .optionalForce, .optionalWrap: hasOffset = false
      }
      base = x.type.subst(subs)
    }
    if !hasOffset {
      a.uses.replaceAll(with: Builder(before: a, c).createOptionalNone(type: a.type), c)
      return true
    }
    let int = f.bridged.getLoweredType(a.type.bridged.ast.node.children[0], false).type
    guard let fields = int.getNominalFields(in: f), fields.count == 1, fields[0].isBuiltinInteger,
          var p = SoptKeyPathProjector(k, .get, before: a, checksExclusivity: false, c) else { return false }
    var s = NsilInstSpec(.baseAddrForOffsetInst)
    s.types = [f.bridged.getLoweredType(pattern.root.subst(subs), true).type.addressType.bridged]
    s.location = a.location.bridged
    let start = module.append(s, to: a.parentBlock)!
    module.move(start.bridged.obj, before: a.bridged.obj)
    var pointer: Value? = nil
    p.project(start as! BaseAddrForOffsetInst) { at, b in
      pointer = b.createAddressToPointer(address: at, pointerType: BridgedType(module.ast.builtinType(.builtinRawPointer)).type, needStackProtection: false)
    }
    let b = Builder(before: a, c)
    let offset = b.createUncheckedTrivialBitCast(from: pointer!, to: fields[0])
    a.uses.replaceAll(with: b.createOptionalSome(operand: b.createStruct(type: int, elements: [offset]), type: a.type), c)
    return true
  }
}
