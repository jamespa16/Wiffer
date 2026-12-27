// Machine instructions as text, for debugging failures.

func cgDumpMIR(_ m: CgMIR, _ from: Int = 0, _ to: Int = Int.max) -> String {
    let names: [CgMOp: String] = [.head: "head", .entry: "entry", .copy: "copy", .movzx: "movzx", .movsx: "movsx", .store: "store",
        .storeImm: "storeImm", .lea: "lea", .aluRR: "aluRR", .aluRI: "aluRI", .aluRM: "aluRM", .aluSelf: "aluSelf", .aluMR: "aluMR",
        .aluMI: "aluMI", .cmpRR: "cmpRR", .cmpRI: "cmpRI", .cmpRM: "cmpRM", .cmpMR: "cmpMR", .cmpMI: "cmpMI", .testRR: "testRR",
        .testRI: "testRI", .setcc: "setcc", .cmov: "cmov", .fcmov: "fcmov", .jcc: "jcc", .jmp: "jmp", .trapcc: "trapcc", .trap: "trap",
        .call: "call", .callR: "callR", .callM: "callM", .ret: "ret", .fload: "fload", .fstore: "fstore", .farith: "farith", .farithM: "farithM",
        .shiftRI: "shiftRI", .shiftRC: "shiftRC", .mulWide: "mulWide", .div: "div", .unary: "unary", .bitRI: "bitRI", .imulRR: "imulRR", .imulRI: "imulRI",
        .adjustSP: "adjustSP", .alloca: "alloca", .yield: "yield", .coend: "coend", .switchTable: "switchTable", .switchTree: "switchTree",
        .cmpxchg: "cmpxchg", .xadd: "xadd", .xchg: "xchg", .rmwLoop: "rmwLoop", .fill: "fill", .tail: "tail", .tailR: "tailR", .ucomis: "ucomis",
        .saveSP: "saveSP", .restoreSP: "restoreSP", .cvtIF: "cvtIF", .cvtFI: "cvtFI", .flogic: "flogic", .flogicM: "flogicM"]
    func loc(_ l: Int32) -> String { l < 0 ? "?" : l < 32 ? CgReg.name(Int(l)) : "s\(l - cgSlotBase)" }
    var s = ""
    for b in 0..<m.blocks.count {
        let x = m.blocks[b]
        if Int(x.first + x.count) <= from || Int(x.first) > to { continue }
        s += "B\(b) (ir \(x.ir)) preds"
        for k in x.predStart..<(x.predStart + x.predCount) { s += " \(m.preds[k])" }
        s += " succs"
        for k in x.succStart..<(x.succStart + x.succCount) { s += " \(m.succs[k])" }
        if b + 1 < m.paramStart.count { for p in m.paramStart[b]..<m.paramStart[b + 1] { s += " param v\(m.params[p])" } }
        for a in 0..<x.argCount where a & 1 == 0 { s += " v\(m.edgeArgs[x.argStart + a])<-v\(m.edgeArgs[x.argStart + a + 1])" }
        s += "\n"
        for i in max(from, Int(x.first))..<min(to, Int(x.first + x.count)) {
            let y = m.insts[i]
            s += "  \(i): \(names[y.op] ?? "op\(y.op.rawValue)").\(y.size) sub \(y.sub) cc \(y.cc) imm \(y.imm)"
            if y.memKind != .none { s += " mem\(y.memKind.rawValue)[b\(y.memBase) i\(y.memIndex)*\(y.scale) + \(y.disp) ref \(y.ref)]" }
            for k in y.opStart..<(y.opStart + Int32(y.opCount)) {
                let o = m.operands[k]
                s += " \(o.cons.rawValue):v\(o.vreg)\(m.vregs[o.vreg].remat >= 0 ? "c" : "")@\(loc(o.loc))"
            }
            if y.clobbers != 0 { s += " clobbers" }
            s += "\n"
        }
    }
    return s
}
