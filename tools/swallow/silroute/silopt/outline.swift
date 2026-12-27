// What `silroute check` compares an optimized program with: the module after lib/silopt's
// passes, before the lowering has seen it. swiftc's SIL is out of date by then. Written as
// SIL text with only what check.swift reads: each function's name and attributes, the
// functions that its instructions refer to, whether it returns or throws, writes to memory or
// has more than one block, and the tables.
// It says what is in the instructions, not what the lowering believes to be used.

/// Not a name in a debug_value, and not that of a closure on the stack that nobody calls or
/// passes on, which is left at -Onone where a call of the closure became one of the function.
/// It may be captured by another such closure, which changed how it is called.
private func slrIsUse(_ u: Operand) -> Bool {
    if u.instruction is DebugValueInst { return false }
    guard let p = u.instruction as? PartialApplyInst, p.isOnStack, u.index == 0 else { return true }
    var closures: [Value] = [p], steps = 0
    while let c = closures.popLast() {
        steps += 1
        if steps > 1000 { return true }
        for u in c.uses {
            switch u.instruction {
            case is DeallocStackInst, is DebugValueInst: break
            case let i as ConvertFunctionInst: closures.append(i)
            case let i as MarkDependenceInst: if u.index == 0 { closures.append(i) }
            case let i as PartialApplyInst where i.isOnStack && u.index > 0: closures.append(i)
            default: return true
            }
        }
    }
    return false
}

/// KeyPath.swift makes a `nil` of any type, where only an Optional can come: for another type
/// the lowering makes a trap of it.
private func slrIsTagOfNoEnum(_ i: Instruction) -> Bool {
    guard let b = i as? BuiltinInst, b.name == "injectEnumTag", let to = b.operands.first else { return false }
    return !to.value.type.canonicalType.rawType.isEnum
}

/// It writes to memory that isn't the function's own stack. Calls are listed by themselves, and
/// a trap is none, though it has effects.
private func slrWrites(_ i: Instruction) -> Bool {
    let to: Value
    switch i {
    case let s as StoreInst: to = s.destinationOperand.value
    case let c as CopyAddrInst: to = c.destinationOperand.value
    case let b as BuiltinInst: return b.mayWriteToMemory && !slrIsTagOfNoEnum(b) && !(b.name == "int_trap" || b.name == "condfail_message" || b.name == "condUnreachable")
    default: return false
    }
    if case .stack = to.accessBase { return false }
    return true
}

func slrWriteOutline(_ module: NsilModule, to path: String) -> Bool {
    var out: [UInt8] = []
    func put(_ s: StaticString) { out.append(contentsOf: UnsafeBufferPointer(start: s.utf8Start, count: s.utf8CodeUnitCount)) }
    func put(_ s: BridgedStringRef) { out.append(contentsOf: UnsafeBufferPointer(start: s.data, count: s.count)) }
    func name(_ f: Function) {
        let s = f.nameIdentifier.str()
        let isPlain = UnsafeBufferPointer(start: s.data, count: s.count).allSatisfy {
            $0 == 0x24 || $0 == 0x2e || $0 == 0x5f || ($0 >= 0x30 && $0 <= 0x39) || ($0 | 0x20 >= 0x61 && $0 | 0x20 <= 0x7a)
        }
        put(isPlain ? "@" : "@\""); put(s)
        if !isPlain { put("\"") }
    }
    for f in module.functions where !f.nsilIsOnlyMentioned {
        put("sil ")
        for a in f.nsilOtherAttributes { put(a); put(" ") }
        name(f)
        guard f.isDefinition else { put(" : \n"); continue }
        put(" : {\n")
        if f.entryBlock.next != nil { put("bb1:\n") }
        if f.instructions.contains(where: slrWrites) { put("  store \n") }
        var trapped: BasicBlock? = nil
        for i in f.instructions where trapped == nil || i.parentBlock != trapped! {
            if slrIsTagOfNoEnum(i) { trapped = i.parentBlock; continue }
            switch i {
            case let r as FunctionRefInst:
                guard r.uses.contains(where: slrIsUse) else { continue }
                put("  %1 = function_ref "); name(r.referencedFunction); put(" // user\n")
            case is ReturnInst: put("  return \n")
            case is ThrowInst, is ThrowAddrInst: put("  throw\n")
            default: break
            }
        }
        put("}\n")
    }
    func table(_ kind: StaticString, _ functions: [Function]) {
        put(kind)
        for f in functions { put("  : "); name(f); put("\n") }
        put("}\n")
    }
    for t in module.vTables { table("sil_vtable {\n", t.entries.map { $0.implementation.function }) }
    for t in module.witnessTables where !t.isDeclaration {
        var all: [Function] = []
        for e in t.entries { if case .method(_, let f) = e.storage, let f = f.function { all.append(f) } }
        table("sil_witness_table {\n", all)
    }
    return hostWriteFile(path, out)
}
