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

    /// The body of a function that has been started. False: there is no such function.
    func lowerMachine(_ name: String, _ s: SlwSignature) throws(SlwError) -> Bool {
        guard name.hasPrefix("wm_") else { return false }
        let f = code, sig = module.signatures[Int(s.sig)], what = String(name.dropFirst(3))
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
            func a(_ k: Int) -> Int32 { k < shape.params.count ? f.arg(k) : -1 }
            let r = f.machine(m, a(0), a(1), a(2), offset: what == "gs_word1" ? 8 : 0)
            f.ret(shape.results.isEmpty ? [] : [r])
        } else if let t = access("mmio_read") {
            try expect([.i64], [t])
            f.ret([f.load(t, f.arg(0), volatile: true)])
        } else if let t = access("mmio_write") {
            try expect([.i64, t], [])
            f.store(f.arg(1), f.arg(0), volatile: true); f.ret()
        } else if let t = access("dma_load") {
            try expect([.i64], [t])
            f.ret([f.atomicLoad(t, f.arg(0), .acquire)])
        } else if let t = access("dma_store") {
            try expect([.i64, t], [])
            f.atomicStore(f.arg(1), f.arg(0), .release); f.ret()
        } else {
            switch what {
            case "compiler_barrier": try expect([], []); f.barrier(); f.ret()
            case "dma_fence": try expect([], []); f.fence(.seqcst); f.ret()
            case "switch_stack":
                try expect([.i64, .i64, .i64], [])
                f.machine(.switchstack, f.arg(0), f.arg(2), f.arg(1)); f.trap()
            case "cpuid":
                try expect([.i32, .i32, .i64], [])
                let r = f.machine(.cpuid, f.arg(0), f.arg(1))
                for k in 0 ..< 4 { f.store(r + Int32(k), f.arg(2), Int64(4 * k)) }
                f.ret()
            case "rdrand": try random(.rdrand)
            case "rdseed": try random(.rdseed)
            case "atomic_load64": try expect([.i64], [.i64]); f.ret([f.atomicLoad(.i64, f.arg(0), .seqcst)])
            case "atomic_store64": try expect([.i64, .i64], []); f.atomicStore(f.arg(1), f.arg(0), .seqcst); f.ret()
            case "atomic_cas64":
                try expect([.i64, .i64, .i64], [.i32])
                f.ret([f.conv(.zext, f.cmpxchg(f.arg(0), expected: f.arg(1), new: f.arg(2)).ok, to: .i32)])
            case "atomic_fetch_add64": try expect([.i64, .i64], [.i64]); f.ret([f.atomicRMW(.add, f.arg(0), f.arg(1))])
            case "atomic_fetch_or64": try expect([.i64, .i64], [.i64]); f.ret([f.atomicRMW(.or, f.arg(0), f.arg(1))])
            case "atomic_fetch_and64": try expect([.i64, .i64], [.i64]); f.ret([f.atomicRMW(.and, f.arg(0), f.arg(1))])
            default: return false
            }
        }
        return true
    }
}
