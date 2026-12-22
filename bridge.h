// The residual C of the kernel (SH1): the instructions and builtins upstream
// swiftc cannot express (it has no inline asm, volatile or atomics for
// Embedded). Each is a one-instruction inline function, imported by Swift as
// `wm_*` and wrapped by the `Machine` namespace (machine.swift); nothing
// else is here. Everything larger is Swift, or assembly in cpu.S. Swallow
// (SH10) has intrinsics for these and this header goes away.
#pragma once
#include <stdint.h>

// ---- Port I/O ---------------------------------------------------------------
static inline void wm_outb(uint16_t port, uint8_t value) {
    __asm__ volatile ("outb %0, %1" : : "a"(value), "Nd"(port));
}
static inline uint8_t wm_inb(uint16_t port) {
    uint8_t value;
    __asm__ volatile ("inb %1, %0" : "=a"(value) : "Nd"(port));
    return value;
}
static inline void wm_outw(uint16_t port, uint16_t value) {
    __asm__ volatile ("outw %0, %1" : : "a"(value), "Nd"(port) : "memory");
}
static inline uint16_t wm_inw(uint16_t port) {
    uint16_t value;
    __asm__ volatile ("inw %1, %0" : "=a"(value) : "Nd"(port) : "memory");
    return value;
}
static inline void wm_outl(uint16_t port, uint32_t value) {
    __asm__ volatile ("outl %0, %1" : : "a"(value), "Nd"(port) : "memory");
}
static inline uint32_t wm_inl(uint16_t port) {
    uint32_t value;
    __asm__ volatile ("inl %1, %0" : "=a"(value) : "Nd"(port) : "memory");
    return value;
}

// ---- Interrupt flag, halting. The "memory" clobbers stop the compiler caching
// globals (such as the tick counter) across these.
static inline void wm_sti(void) { __asm__ volatile ("sti" : : : "memory"); }
static inline void wm_cli(void) { __asm__ volatile ("cli" : : : "memory"); }
static inline void wm_hlt(void) { __asm__ volatile ("hlt" : : : "memory"); }
// `sti; hlt` as one asm: an interrupt can't slip in between and be lost.
static inline void wm_sti_hlt(void) { __asm__ volatile ("sti\n\thlt" : : : "memory"); }
// Compiler-only fence (no instruction).
static inline void wm_compiler_barrier(void) { __asm__ volatile ("" : : : "memory"); }
static inline void wm_pause(void) { __asm__ volatile ("pause" : : : "memory"); }
static inline void wm_wbinvd(void) { __asm__ volatile ("wbinvd" : : : "memory"); }
static inline void wm_fninit(void) { __asm__ volatile ("fninit" : : : "memory"); }
static inline void wm_invlpg(uint64_t address) {
    __asm__ volatile ("invlpg (%0)" : : "r"(address) : "memory");
}
// SMAP: only valid when CPUID reports it (#UD otherwise).
static inline void wm_stac(void) { __asm__ volatile ("stac" : : : "memory", "cc"); }
static inline void wm_clac(void) { __asm__ volatile ("clac" : : : "memory", "cc"); }

// ---- Descriptor tables, segment and control registers -----------------------
// `p` points at the 10-byte lidt/sgdt/sidt operand (limit, then base).
static inline void wm_lidt(const void *p) { __asm__ volatile ("lidt %0" : : "m"(*(const char (*)[10])p) : "memory"); }
static inline void wm_sgdt(void *p) { __asm__ volatile ("sgdt %0" : "=m"(*(char (*)[10])p)); }
static inline void wm_sidt(void *p) { __asm__ volatile ("sidt %0" : "=m"(*(char (*)[10])p)); }
static inline uint16_t wm_read_tr(void) { uint16_t v; __asm__ volatile ("str %0" : "=r"(v)); return v; }
static inline uint16_t wm_read_cs(void) { uint16_t v; __asm__ volatile ("mov %%cs, %0" : "=r"(v)); return v; }
static inline uint16_t wm_read_ss(void) { uint16_t v; __asm__ volatile ("mov %%ss, %0" : "=r"(v)); return v; }
static inline void wm_load_ss(uint16_t sel) { __asm__ volatile ("mov %0, %%ss" : : "r"(sel) : "memory"); }
static inline uint64_t wm_read_cr0(void) { uint64_t v; __asm__ volatile ("mov %%cr0, %0" : "=r"(v)); return v; }
static inline uint64_t wm_read_cr2(void) { uint64_t v; __asm__ volatile ("mov %%cr2, %0" : "=r"(v)); return v; }
static inline uint64_t wm_read_cr3(void) { uint64_t v; __asm__ volatile ("mov %%cr3, %0" : "=r"(v)); return v; }
static inline uint64_t wm_read_cr4(void) { uint64_t v; __asm__ volatile ("mov %%cr4, %0" : "=r"(v)); return v; }
static inline void wm_write_cr0(uint64_t v) { __asm__ volatile ("mov %0, %%cr0" : : "r"(v) : "memory"); }
static inline void wm_write_cr3(uint64_t v) { __asm__ volatile ("mov %0, %%cr3" : : "r"(v) : "memory"); }
static inline void wm_write_cr4(uint64_t v) { __asm__ volatile ("mov %0, %%cr4" : : "r"(v) : "memory"); }
static inline uint64_t wm_read_rflags(void) {
    uint64_t v;
    __asm__ volatile ("pushfq; popq %0" : "=r"(v));
    return v;
}
static inline uint32_t wm_read_mxcsr(void) { uint32_t v; __asm__ volatile ("stmxcsr %0" : "=m"(v)); return v; }

// ---- Stacks -----------------------------------------------------------------
// Move rsp to `top` (16-byte aligned) and call fn there (with `arg` in rdi); never returns.
static inline __attribute__((noreturn)) void wm_switch_stack(uint64_t top, uint64_t arg, void (*fn)(uint64_t)) {
    __asm__ volatile ("movq %0, %%rsp\n\txorl %%ebp, %%ebp\n\tcall *%1\n\tud2"
                      : : "r"(top), "r"(fn), "D"(arg) : "memory");
    __builtin_unreachable();
}

// ---- Counters, MSRs, per-CPU, CPUID, RNG --------------------------------------
static inline uint64_t wm_rdtsc(void) {
    uint32_t lo, hi;
    __asm__ volatile ("rdtsc" : "=a"(lo), "=d"(hi));
    return (uint64_t)hi << 32 | lo;
}
static inline uint64_t wm_rdmsr(uint32_t msr) {
    uint32_t lo, hi;
    __asm__ volatile ("rdmsr" : "=a"(lo), "=d"(hi) : "c"(msr));
    return (uint64_t)hi << 32 | lo;
}
static inline void wm_wrmsr(uint32_t msr, uint64_t value) {
    __asm__ volatile ("wrmsr" : : "c"(msr), "a"((uint32_t)value), "d"((uint32_t)(value >> 32)) : "memory");
}
// The per-CPU block (percpu.swift): IA32_GS_BASE points at this CPU's entry,
// whose word 0 is its own address and word 1 its CPU index.
static inline uint64_t wm_gs_word0(void) { uint64_t v; __asm__ volatile ("movq %%gs:0, %0" : "=r"(v)); return v; }
static inline uint64_t wm_gs_word1(void) { uint64_t v; __asm__ volatile ("movq %%gs:8, %0" : "=r"(v)); return v; }
static inline void wm_cpuid(uint32_t leaf, uint32_t subleaf, uint32_t out[4]) {
    __asm__ volatile ("cpuid" : "=a"(out[0]), "=b"(out[1]), "=c"(out[2]), "=d"(out[3])
                      : "a"(leaf), "c"(subleaf));
}
// One RDRAND / RDSEED try: 1 and *out on success, else 0.
static inline int wm_rdrand(uint64_t *out) {
    uint64_t v; unsigned char ok;
    __asm__ volatile ("rdrand %0; setc %1" : "=r"(v), "=qm"(ok) : : "cc");
    if (ok) *out = v;
    return ok;
}
static inline int wm_rdseed(uint64_t *out) {
    uint64_t v; unsigned char ok;
    __asm__ volatile ("rdseed %0; setc %1" : "=r"(v), "=qm"(ok) : : "cc");
    if (ok) *out = v;
    return ok;
}

// ---- Atomics (sequentially consistent) and device memory ----------------------
static inline uint64_t wm_atomic_load64(const volatile uint64_t *p) { return __atomic_load_n(p, __ATOMIC_SEQ_CST); }
static inline void wm_atomic_store64(volatile uint64_t *p, uint64_t v) { __atomic_store_n(p, v, __ATOMIC_SEQ_CST); }
static inline int wm_atomic_cas64(volatile uint64_t *p, uint64_t expected, uint64_t desired) {
    return __atomic_compare_exchange_n(p, &expected, desired, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
}
static inline uint64_t wm_atomic_fetch_add64(volatile uint64_t *p, uint64_t v) { return __atomic_fetch_add(p, v, __ATOMIC_SEQ_CST); }
static inline uint64_t wm_atomic_fetch_or64(volatile uint64_t *p, uint64_t v) { return __atomic_fetch_or(p, v, __ATOMIC_SEQ_CST); }
static inline uint64_t wm_atomic_fetch_and64(volatile uint64_t *p, uint64_t v) { return __atomic_fetch_and(p, v, __ATOMIC_SEQ_CST); }

// Virtqueue memory shared with the device: dma_store16 is a release, the loads acquires.
static inline uint16_t wm_dma_load16(const void *p) { return __atomic_load_n((const volatile uint16_t *)p, __ATOMIC_ACQUIRE); }
static inline void wm_dma_store16(void *p, uint16_t v) { __atomic_store_n((volatile uint16_t *)p, v, __ATOMIC_RELEASE); }
static inline uint8_t wm_dma_load8(const void *p) { return __atomic_load_n((const volatile uint8_t *)p, __ATOMIC_ACQUIRE); }
static inline void wm_dma_fence(void) { __atomic_thread_fence(__ATOMIC_SEQ_CST); }

// Each access is exactly one volatile load or store of that width (Swift has no volatile).
static inline uint8_t wm_mmio_read8(const void *p) { return *(const volatile uint8_t *)p; }
static inline uint16_t wm_mmio_read16(const void *p) { return *(const volatile uint16_t *)p; }
static inline uint32_t wm_mmio_read32(const void *p) { return *(const volatile uint32_t *)p; }
static inline uint64_t wm_mmio_read64(const void *p) { return *(const volatile uint64_t *)p; }
static inline void wm_mmio_write8(void *p, uint8_t v) { *(volatile uint8_t *)p = v; }
static inline void wm_mmio_write16(void *p, uint16_t v) { *(volatile uint16_t *)p = v; }
static inline void wm_mmio_write32(void *p, uint32_t v) { *(volatile uint32_t *)p = v; }
static inline void wm_mmio_write64(void *p, uint64_t v) { *(volatile uint64_t *)p = v; }
