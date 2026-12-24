// What `silroute check` compares an optimized program with: the module after lib/silopt's
// passes, before the lowering has seen it. swiftc's SIL is out of date by then. Written as
// SIL text with only what check.swift reads: each function's name and attributes, the
// functions that its instructions refer to, whether it returns or throws or has more than one
// block, and the tables.
// It says what is in the instructions, not what the lowering believes to be used.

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
        for i in f.instructions {
            switch i {
            case let r as FunctionRefInst:
                // A name in a debug_value alone is no use.
                guard r.uses.contains(where: { !($0.instruction is DebugValueInst) }) else { continue }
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
