// The functions of the kernel's bridge.h: what Swift has no instruction for. SIL only
// declares them; here they are lib/codegen's machine operations.

extension SlwModule {
    /// Of the operation that `name` is alone, without `wm_`.
    private static let machine: [String: CgMachine] = [
        "outb": .outb, "outw": .outw, "outl": .outl, "inb": .inb, "inw": .inw, "inl": .inl,
        "sti": .sti, "cli": .cli, "hlt": .hlt, "sti_hlt": .stihlt, "pause": .pause, "wbinvd": .wbinvd, "fninit": .fninit,
        "stac": .stac, "clac": .clac, "invlpg": .invlpg,
        "lidt": .lidt, "lgdt": .lgdt, "sidt": .sidt, "sgdt": .sgdt,
        "read_tr": .readtr, "read_cs": .readcs, "read_ss": .readss, "load_ss": .loadss,
        "read_cr0": .readcr0, "read_cr2": .readcr2, "read_cr3": .readcr3, "read_cr4": .readcr4,
        "write_cr0": .writecr0, "write_cr3": .writecr3, "write_cr4": .writecr4,
        "read_rflags": .readflags, "read_mxcsr": .readmxcsr, "rdtsc": .rdtsc, "rdmsr": .rdmsr, "wrmsr": .wrmsr,
        "gs_word0": .readgs, "gs_word1": .readgs,
    ]

    /// The operation in the place of a call (as the C compiler inlines them: a byte copy
    /// in memmove would else be two calls a byte): what it returns. nil: `name` is no
    /// such function, or one with branches.
    func machineOperation(_ name: String, _ sig: CgSignature, _ x: [Int32]) throws(SlwError) -> [Int32]? {
        guard name.hasPrefix("wm_") else { return nil }
        let f = code, what = String(name.dropFirst(3))
        func expect(_ params: [CgType], _ results: [CgType]) throws(SlwError) {
            guard sig.params.map({ $0.type }) == params, sig.results == results, x.count == params.count else { throw SlwError("another declaration than bridge.h has") }
        }
        func access(_ prefix: String) -> CgType? {
            guard what.hasPrefix(prefix) else { return nil }
            switch String(what.dropFirst(prefix.utf8.count)) {
            case "8": return .i8
            case "16": return .i16
            case "32": return .i32
            case "64": return .i64
            default: return nil
            }
        }

        if let m = SlwModule.machine[what] {
            let shape = m.shape
            try expect(shape.params, shape.results)
            func a(_ k: Int) -> Int32 { k < x.count ? x[k] : -1 }
            let r = f.machine(m, a(0), a(1), a(2), offset: what == "gs_word1" ? 8 : 0)
            return shape.results.isEmpty ? [] : [r]
        }
        if let t = access("mmio_read") { try expect([.i64], [t]); return [f.load(t, x[0], volatile: true)] }
        if let t = access("mmio_write") { try expect([.i64, t], []); f.store(x[1], x[0], volatile: true); return [] }
        if let t = access("dma_load") { try expect([.i64], [t]); return [f.atomicLoad(t, x[0], .acquire)] }
        if let t = access("dma_store") { try expect([.i64, t], []); f.atomicStore(x[1], x[0], .release); return [] }
        switch what {
        case "compiler_barrier": try expect([], []); f.barrier(); return []
        case "dma_fence": try expect([], []); f.fence(.seqcst); return []
        case "atomic_load64": try expect([.i64], [.i64]); return [f.atomicLoad(.i64, x[0], .seqcst)]
        case "atomic_store64": try expect([.i64, .i64], []); f.atomicStore(x[1], x[0], .seqcst); return []
        case "atomic_cas64":
            try expect([.i64, .i64, .i64], [.i32])
            return [f.conv(.zext, f.cmpxchg(x[0], expected: x[1], new: x[2]).ok, to: .i32)]
        case "atomic_fetch_add64": try expect([.i64, .i64], [.i64]); return [f.atomicRMW(.add, x[0], x[1])]
        case "atomic_fetch_or64": try expect([.i64, .i64], [.i64]); return [f.atomicRMW(.or, x[0], x[1])]
        case "atomic_fetch_and64": try expect([.i64, .i64], [.i64]); return [f.atomicRMW(.and, x[0], x[1])]
        default: return nil
        }
    }

    /// The body of a function that has been started. False: there is no such function.
    func lowerMachine(_ name: String, _ s: SlwSignature) throws(SlwError) -> Bool {
        let f = code, sig = module.signatures[Int(s.sig)]
        func expect(_ params: [CgType], _ results: [CgType]) throws(SlwError) {
            guard sig.params.map({ $0.type }) == params, sig.results == results else { throw SlwError("another declaration than bridge.h has") }
        }
        /// `out` gets the number if there is one.
        func random(_ m: CgMachine) throws(SlwError) {
            try expect([.i64], [.i32])
            let v = f.machine(m), has = f.block(), end = f.block()
            f.br(v + 1, has, [], end)
            f.start(has); f.store(v, f.arg(0)); f.jump(end)
            f.start(end); f.ret([f.conv(.zext, v + 1, to: .i32)])
        }
        if let r = try machineOperation(name, sig, sig.params.indices.map { f.arg($0) }) { f.ret(r); return true }
        switch name {
        case "wm_switch_stack":
            try expect([.i64, .i64, .i64], [])
            f.machine(.switchstack, f.arg(0), f.arg(2), f.arg(1)); f.trap()
        case "wm_cpuid":
            try expect([.i32, .i32, .i64], [])
            let r = f.machine(.cpuid, f.arg(0), f.arg(1))
            for k in 0 ..< 4 { f.store(r + Int32(k), f.arg(2), Int64(4 * k)) }
            f.ret()
        case "wm_rdrand": try random(.rdrand)
        case "wm_rdseed": try random(.rdseed)
        default: return false
        }
        return true
    }
}
