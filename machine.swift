// The machine layer (SH1): CPU instructions and device-memory access as a
// Swift namespace. Most are one-instruction `wm_*` functions from bridge.h
// (the residual inline-asm header upstream swiftc needs), wrapped here so
// the rest of the kernel never sees C; the larger routines (context switch,
// ring-3 entry, fault helpers) are assembly in cpu.S, declared below.
// Replaces the old bridge.h's free functions and structs.

// ---- Types shared with cpu.S -------------------------------------------------

/// Register frame built by the cpu.S stubs, lowest address first. The stub
/// pushes the vector, then rax..r15. Before that, the CPU (or the stub, with
/// a dummy 0) pushed the error code, and the CPU pushed rip, cs, rflags,
/// rsp, ss.
struct interrupt_frame {
    var r15: UInt64, r14: UInt64, r13: UInt64, r12: UInt64, r11: UInt64, r10: UInt64, r9: UInt64, r8: UInt64
    var rbp: UInt64, rdi: UInt64, rsi: UInt64, rdx: UInt64, rcx: UInt64, rbx: UInt64, rax: UInt64
    var vector: UInt64, error_code: UInt64
    var rip: UInt64, cs: UInt64, rflags: UInt64, rsp: UInt64, ss: UInt64
}

/// Operand of lgdt/lidt/sgdt/sidt: a 16-bit limit then a 64-bit base, packed
/// (10 bytes). Stored as five 16-bit words, since Swift has no packed structs.
struct descriptor_ptr {
    var limit: UInt16
    private var b0: UInt16, b1: UInt16, b2: UInt16, b3: UInt16
    init(limit: UInt16, base: UInt64) {
        self.limit = limit
        b0 = UInt16(truncatingIfNeeded: base); b1 = UInt16(truncatingIfNeeded: base >> 16)
        b2 = UInt16(truncatingIfNeeded: base >> 32); b3 = UInt16(truncatingIfNeeded: base >> 48)
    }
    var base: UInt64 {
        UInt64(b0) | UInt64(b1) << 16 | UInt64(b2) << 32 | UInt64(b3) << 48
    }
}

struct cpuid_result { var eax: UInt32, ebx: UInt32, ecx: UInt32, edx: UInt32 }

// ---- cpu.S / font.S -----------------------------------------------------------

/// cpu.S: lgdt, reload CS with lretq, reload DS/ES/FS/GS/SS, then ltr.
@_extern(c, "gdt_load")
func gdt_load(_ gdtr: UnsafeRawPointer, _ code_sel: UInt16, _ data_sel: UInt16, _ tss_sel: UInt16)

/// Push rbp, rbx, r12-r15, MXCSR and the x87 control word, store rsp in
/// *save_rsp, load load_rsp, then store 0 to *on_cpu (the outgoing task's
/// "still on a CPU" word: from here another CPU may resume it), pop the same
/// from the new stack and ret. Phase S.
@_extern(c, "context_switch")
func context_switch(_ save_rsp: UnsafeMutablePointer<UInt64>, _ load_rsp: UInt64, _ on_cpu: UnsafeMutablePointer<UInt64>)

/// Selftest: load rbx, rbp, r12-r15 with seed+1...seed+6, MXCSR and the x87
/// control word with the given values, call fn, and return a bitmask of what
/// changed (bits 0-5 registers in that order, 6 MXCSR control bits, 7 FCW).
@_extern(c, "check_callee_saved")
func check_callee_saved(_ fn: @convention(c) () -> Void, _ seed: UInt64, _ mxcsr: UInt32, _ fcw: UInt32) -> UInt32

/// Run user code: push the callee-saved registers, MXCSR and FCW, store that
/// kernel stack point in *slot, in the per-CPU syscall stack word and in TSS
/// rsp0, then iretq to ring 3 at rip with rsp (rflags IF only, every other
/// register zero). Returns when a syscall or interrupt stub, entered from that
/// user code, gets *slot back from its Swift dispatcher. See syscall.swift.
@_extern(c, "user_run")
func user_run(_ rip: UInt64, _ rsp: UInt64, _ slot: UnsafeMutablePointer<UInt64>)

/// The address of cpu.S's table of entry stubs for vectors 0-255.
@_extern(c, "isr_stubs") func isr_stubs() -> UnsafePointer<UInt64>?
/// The address of the first-run trampoline a new task's stack "returns" into.
@_extern(c, "task_trampoline_address") func task_trampoline_address() -> UInt64
/// The SYSCALL entry stub (IA32_LSTAR).
@_extern(c, "syscall_entry_address") func syscall_entry_address() -> UInt64
/// font.S: the embedded PSF console font and its size in bytes.
@_extern(c, "font_data") func font_data() -> UnsafePointer<UInt8>
@_extern(c, "font_size") func font_size() -> UInt64

// Deliberate faults for the `fault` command. Swift's `/` checks for a zero
// divisor and traps with ud2 before any `div` runs, so #DE needs real asm.
@_extern(c, "fault_invalid_opcode") func fault_invalid_opcode()
@_extern(c, "fault_divide_by_zero") func fault_divide_by_zero()
/// Point rsp at unmapped memory and push: the #PF can't be delivered on that
/// stack either, so the CPU raises #DF, which runs on the IST1 stack.
@_extern(c, "fault_double") func fault_double()

/// Selftest: hold `a` in xmm0 and `b` in xmm15 inside one asm routine (so the
/// compiler can't touch them) while `*ticks` advances by `n` timer
/// interrupts, then store what the registers hold in out[0], out[1]. Needs
/// interrupts enabled.
@_extern(c, "sse_hold_across_ticks")
func sse_hold_across_ticks(_ a: UInt64, _ b: UInt64, _ ticks: UnsafePointer<UInt64>, _ n: UInt64,
                           _ out: UnsafeMutablePointer<UInt64>)
/// Selftest: what an SSE-using interrupt handler might do. Overwrite every
/// xmm register and change MXCSR (rounding mode: toward zero).
@_extern(c, "sse_clobber_all") func sse_clobber_all()

/// Halt and catch fire: disable interrupts and stop forever.
func hcf() -> Never {
    while true { wm_cli(); wm_hlt() }
}

// ---- Machine ---------------------------------------------------------------------

enum Machine {
    // Port I/O
    @inline(__always) static func outb(_ port: UInt16, _ value: UInt8) { wm_outb(port, value) }
    @inline(__always) static func inb(_ port: UInt16) -> UInt8 { wm_inb(port) }
    @inline(__always) static func outw(_ port: UInt16, _ value: UInt16) { wm_outw(port, value) }
    @inline(__always) static func inw(_ port: UInt16) -> UInt16 { wm_inw(port) }
    @inline(__always) static func outl(_ port: UInt16, _ value: UInt32) { wm_outl(port, value) }
    @inline(__always) static func inl(_ port: UInt16) -> UInt32 { wm_inl(port) }
    /// A short delay for the 8259 PIC: a write to the unused POST port 0x80.
    @inline(__always) static func ioWait() { wm_outb(0x80, 0) }

    // Interrupt flag, halting
    @inline(__always) static func sti() { wm_sti() }
    @inline(__always) static func cli() { wm_cli() }
    @inline(__always) static func hlt() { wm_hlt() }
    @inline(__always) static func stiHlt() { wm_sti_hlt() }
    /// Compiler-only fence (no instruction): orders ring-buffer accesses
    /// against an interrupt handler on the same CPU.
    @inline(__always) static func compilerBarrier() { wm_compiler_barrier() }
    @inline(__always) static func pause() { wm_pause() }
    @inline(__always) static func wbinvd() { wm_wbinvd() }
    @inline(__always) static func fninit() { wm_fninit() }
    @inline(__always) static func invlpg(_ address: UInt64) { wm_invlpg(address) }
    @inline(__always) static func stac() { wm_stac() }
    @inline(__always) static func clac() { wm_clac() }

    /// Interrupt guard for the allocator. irqSave: read RFLAGS, then cli.
    /// irqRestore: sti only if IF (bit 9) was set, so nested guards and
    /// callers that already had interrupts off stay correct.
    @inline(__always) static func irqSave() -> UInt64 {
        let flags = wm_read_rflags()
        wm_cli()
        return flags
    }
    @inline(__always) static func irqRestore(_ flags: UInt64) {
        if flags & (1 << 9) != 0 { wm_sti() }
    }

    // Descriptor tables, segment and control registers
    @inline(__always) static func lidt(_ p: UnsafePointer<descriptor_ptr>) { wm_lidt(p) }
    @inline(__always) static func readGDTR() -> descriptor_ptr {
        var d = descriptor_ptr(limit: 0, base: 0)
        wm_sgdt(&d)
        return d
    }
    @inline(__always) static func readIDTR() -> descriptor_ptr {
        var d = descriptor_ptr(limit: 0, base: 0)
        wm_sidt(&d)
        return d
    }
    @inline(__always) static func readTR() -> UInt16 { wm_read_tr() }
    @inline(__always) static func readCS() -> UInt16 { wm_read_cs() }
    @inline(__always) static func readSS() -> UInt16 { wm_read_ss() }
    /// Phase 6D: an interrupt from ring 3 loads SS with the null selector; the
    /// handler reloads the kernel's.
    @inline(__always) static func loadSS(_ sel: UInt16) { wm_load_ss(sel) }
    @inline(__always) static func readCR0() -> UInt64 { wm_read_cr0() }
    @inline(__always) static func readCR2() -> UInt64 { wm_read_cr2() }
    @inline(__always) static func readCR3() -> UInt64 { wm_read_cr3() }
    @inline(__always) static func readCR4() -> UInt64 { wm_read_cr4() }
    @inline(__always) static func writeCR0(_ v: UInt64) { wm_write_cr0(v) }
    @inline(__always) static func writeCR3(_ v: UInt64) { wm_write_cr3(v) }
    @inline(__always) static func writeCR4(_ v: UInt64) { wm_write_cr4(v) }
    @inline(__always) static func readRFLAGS() -> UInt64 { wm_read_rflags() }
    @inline(__always) static func readMXCSR() -> UInt32 { wm_read_mxcsr() }

    /// Move rsp to `top` (16-byte aligned) and call fn there; never returns.
    @inline(__always) static func switchStack(_ top: UInt64, _ fn: @convention(c) () -> Void) -> Never {
        wm_switch_stack(top, 0, unsafeBitCast(fn, to: (@convention(c) (UInt64) -> Void).self))
    }
    /// switchStack with one argument: call fn(arg) on the new stack.
    @inline(__always) static func switchStack(_ top: UInt64, arg: UInt64, _ fn: @convention(c) (UInt64) -> Void) -> Never {
        wm_switch_stack(top, arg, fn)
    }

    // Counters, MSRs, per-CPU data, CPUID
    @inline(__always) static func rdtsc() -> UInt64 { wm_rdtsc() }
    @inline(__always) static func rdmsr(_ msr: UInt32) -> UInt64 { wm_rdmsr(msr) }
    @inline(__always) static func wrmsr(_ msr: UInt32, _ value: UInt64) { wm_wrmsr(msr, value) }
    /// IA32_GS_BASE points at this CPU's PerCPU entry (percpu.swift), whose
    /// word 0 is its own address and word 1 its CPU index.
    @inline(__always) static func thisCPUAddress() -> UInt64 { wm_gs_word0() }
    @inline(__always) static func thisCPUIndex() -> UInt64 { wm_gs_word1() }
    static func cpuid(_ leaf: UInt32, _ subleaf: UInt32) -> cpuid_result {
        var r = cpuid_result(eax: 0, ebx: 0, ecx: 0, edx: 0)
        withUnsafeMutablePointer(to: &r) {
            $0.withMemoryRebound(to: UInt32.self, capacity: 4) { wm_cpuid(leaf, subleaf, $0) }
        }
        return r
    }
    /// One 64-bit RDRAND value: nil if the DRNG had nothing after 10 tries.
    /// The caller checks CPUID.1:ECX[30] first.
    static func rdrand64() -> UInt64? {
        var v: UInt64 = 0
        for _ in 0..<10 where wm_rdrand(&v) != 0 { return v }
        return nil
    }
    /// RDSEED (CPUID.7.EBX bit 18), the conditioned entropy source behind
    /// RDRAND; it fails more often, so retry.
    static func rdseed64() -> UInt64? {
        var v: UInt64 = 0
        for _ in 0..<64 {
            if wm_rdseed(&v) != 0 { return v }
            wm_pause()
        }
        return nil
    }

    // Atomics: sequentially consistent, on 64-bit words. Swift passes the
    // address of the word (a field of a global struct: see spinlock.swift).
    @inline(__always) static func atomicLoad64(_ p: UnsafeMutablePointer<UInt64>) -> UInt64 { wm_atomic_load64(p) }
    @inline(__always) static func atomicStore64(_ p: UnsafeMutablePointer<UInt64>, _ v: UInt64) { wm_atomic_store64(p, v) }
    /// True (and stores `desired`) if *p was `expected`.
    @inline(__always) static func atomicCAS64(_ p: UnsafeMutablePointer<UInt64>, _ expected: UInt64, _ desired: UInt64) -> Bool {
        wm_atomic_cas64(p, expected, desired) != 0
    }
    /// Return the old value.
    @inline(__always) static func atomicFetchAdd64(_ p: UnsafeMutablePointer<UInt64>, _ v: UInt64) -> UInt64 { wm_atomic_fetch_add64(p, v) }
    @inline(__always) static func atomicFetchOr64(_ p: UnsafeMutablePointer<UInt64>, _ v: UInt64) -> UInt64 { wm_atomic_fetch_or64(p, v) }
    @inline(__always) static func atomicFetchAnd64(_ p: UnsafeMutablePointer<UInt64>, _ v: UInt64) -> UInt64 { wm_atomic_fetch_and64(p, v) }

    // Virtqueue memory shared with the device (DMA). Ring indices go through
    // these so the compiler can't cache or reorder them: dmaStore16 is a
    // release, dmaLoad16/dmaLoad8 acquires, dmaFence a full fence.
    @inline(__always) static func dmaLoad16(_ p: UnsafeRawPointer) -> UInt16 { wm_dma_load16(p) }
    @inline(__always) static func dmaStore16(_ p: UnsafeMutableRawPointer, _ v: UInt16) { wm_dma_store16(p, v) }
    @inline(__always) static func dmaLoad8(_ p: UnsafeRawPointer) -> UInt8 { wm_dma_load8(p) }
    @inline(__always) static func dmaFence() { wm_dma_fence() }

    // Device registers in memory BARs (mapped uncached by mapMMIO): each is
    // exactly one volatile load or store of that width, never merged, split
    // or reordered with other volatile accesses.
    @inline(__always) static func mmioRead8(_ p: UnsafeRawPointer) -> UInt8 { wm_mmio_read8(p) }
    @inline(__always) static func mmioRead16(_ p: UnsafeRawPointer) -> UInt16 { wm_mmio_read16(p) }
    @inline(__always) static func mmioRead32(_ p: UnsafeRawPointer) -> UInt32 { wm_mmio_read32(p) }
    @inline(__always) static func mmioRead64(_ p: UnsafeRawPointer) -> UInt64 { wm_mmio_read64(p) }
    @inline(__always) static func mmioWrite8(_ p: UnsafeMutableRawPointer, _ v: UInt8) { wm_mmio_write8(p, v) }
    @inline(__always) static func mmioWrite16(_ p: UnsafeMutableRawPointer, _ v: UInt16) { wm_mmio_write16(p, v) }
    @inline(__always) static func mmioWrite32(_ p: UnsafeMutableRawPointer, _ v: UInt32) { wm_mmio_write32(p, v) }
    @inline(__always) static func mmioWrite64(_ p: UnsafeMutableRawPointer, _ v: UInt64) { wm_mmio_write64(p, v) }
}
