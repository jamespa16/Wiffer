// The parts of CPU setup that Swift can't express: interrupt entry stubs
// (Swift has no interrupt calling convention or iretq) and the segment
// register reload after lgdt (CS can only change through a far jump/return).
// Everything else (the tables, the dispatcher, the PIC and PIT) is in Swift.

    .text

// void gdt_load(const struct descriptor_ptr *gdtr, uint16_t code_sel,
//               uint16_t data_sel, uint16_t tss_sel)
//   rdi = gdtr, si = code selector, dx = data selector, cx = TSS selector
    .globl gdt_load
    .type gdt_load, @function
gdt_load:
    lgdt (%rdi)
    movw %dx, %ds
    movw %dx, %es
    movw %dx, %fs
    movw %dx, %gs
    movw %dx, %ss
    movzwq %si, %rsi
    pushq %rsi                  // new CS
    leaq 1f(%rip), %rax
    pushq %rax                  // return address
    lretq                       // pops RIP, then CS
1:  ltr %cx
    ret
    .size gdt_load, . - gdt_load

// One stub per vector. The CPU pushes an error code only for these vectors;
// for every other vector the stub pushes a dummy 0, so the frame layout
// (struct interrupt_frame in bridge.h) is the same for all of them.
// All 256 vectors; .altmacro lets %isr_i turn the counter into a symbol suffix.
.altmacro
.macro ISR_STUB n
    .p2align 4
isr_stub_\n:
.if !(\n == 8 || (\n >= 10 && \n <= 14) || \n == 17 || \n == 21 || \n == 29 || \n == 30)
    pushq $0
.endif
    pushq $\n
    jmp isr_common
.endm

.set isr_i, 0
.rept 256
    ISR_STUB %isr_i
    .set isr_i, isr_i + 1
.endr
.noaltmacro

// Save the general-purpose registers and the SSE/x87 state, call the Swift
// dispatcher with a pointer to the frame, restore, drop vector + error code,
// and iretq.
// SSE state: Swift code in the handler may use xmm registers (and MXCSR), so
// fxsave it into a 512-byte area on the stack below the frame. fxsave needs
// 16-byte alignment, and the SysV ABI needs rsp 16-aligned at the call (with
// SSE on, a misaligned movaps faults). The CPU aligns rsp to 16 before pushing
// its 5 words, and error code + vector + 15 registers make 22 words, so rsp is
// already aligned here; the andq keeps it so if the frame layout ever changes.
// rbx (already saved in the frame, callee-saved across the call) remembers
// the frame address.
// Phase 6B: an interrupt or exception from ring 3 (saved CS RPL 3) swaps GS
// in and out. Nonzero from interrupt_dispatch means the user process is
// leaving: it is user_run's saved stack point (user_leave, below).
isr_common:
    testb $3, 24(%rsp)          // saved CS (above vector and error code)
    jz 1f
    swapgs
1:  pushq %rax
    pushq %rbx
    pushq %rcx
    pushq %rdx
    pushq %rsi
    pushq %rdi
    pushq %rbp
    pushq %r8
    pushq %r9
    pushq %r10
    pushq %r11
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    cld
    movq %rsp, %rbx             // rbx = frame
    andq $-16, %rsp
    subq $512, %rsp
    fxsave (%rsp)
    movq %rbx, %rdi
    call interrupt_dispatch
    testq %rax, %rax
    jnz user_leave
    fxrstor (%rsp)
    movq %rbx, %rsp
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %r11
    popq %r10
    popq %r9
    popq %r8
    popq %rbp
    popq %rdi
    popq %rsi
    popq %rdx
    popq %rcx
    popq %rbx
    popq %rax
    testb $3, 24(%rsp)
    jz 2f
    cli                         // (already off: an interrupt gate) no IRQ on user GS
    swapgs
2:  addq $16, %rsp              // vector + error code
    iretq


// ---- Phase 6B: ring 3 ----------------------------------------------------
// Per-CPU words the stubs use (PerCPU in percpu.swift; checked at boot):
    .set PERCPU_USER_RSP, 16        // user rsp, scratch during syscall entry
    .set PERCPU_KERNEL_RSP, 24      // kernel stack for syscalls (user_run's point)
    .set PERCPU_TSS_RSP0_PTR, 32    // address of this CPU's TSS rsp0 field

// SYSCALL from ring 3 (IA32_LSTAR). The CPU put the user rip in rcx and
// rflags in r11, and FMASK cleared IF, DF, TF and AC. Build an
// interrupt_frame (bridge.h: vector 0x100 marks a syscall) on the task's
// kernel stack, call syscall_dispatch with interrupts on, and return with
// sysretq, or iretq if the return rip isn't a lower-half canonical address
// (sysret would #GP in ring 0 on the user stack). Nonzero from the
// dispatcher means the process is leaving (user_leave).
    .p2align 4
    .type syscall_entry, @function
syscall_entry:
    swapgs
    movq %rsp, %gs:PERCPU_USER_RSP
    movq %gs:PERCPU_KERNEL_RSP, %rsp
    pushq $0x1B                 // ss: user data | 3
    pushq %gs:PERCPU_USER_RSP   // rsp
    pushq %r11                  // rflags
    pushq $0x23                 // cs: user code | 3
    pushq %rcx                  // rip
    pushq $0                    // error code
    pushq $0x100                // "vector": a syscall
    pushq %rax
    pushq %rbx
    pushq %rcx
    pushq %rdx
    pushq %rsi
    pushq %rdi
    pushq %rbp
    pushq %r8
    pushq %r9
    pushq %r10
    pushq %r11
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    movq %rsp, %rbx             // rbx = frame (22 words below an aligned top)
    andq $-16, %rsp
    sti
    movq %rbx, %rdi
    call syscall_dispatch
    cli
    testq %rax, %rax
    jnz user_leave
    movq %rbx, %rsp
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %r11
    popq %r10
    popq %r9
    popq %r8
    popq %rbp
    popq %rdi
    popq %rsi
    popq %rdx
    popq %rcx
    popq %rbx
    popq %rax
    addq $16, %rsp              // vector + error code: rsp at the iret frame
    movq (%rsp), %rcx           // rip (rcx and r11 are clobbered by syscall)
    movq %rcx, %r11
    shrq $47, %r11
    jnz 3f
    movq 16(%rsp), %r11         // rflags
    movq 24(%rsp), %rsp         // user rsp (interrupts are off)
    swapgs
    sysretq
3:  swapgs
    iretq
    .size syscall_entry, . - syscall_entry

// void user_run(uint64_t rip, uint64_t rsp, uint64_t *slot)
// Same saved layout as context_switch: [MXCSR | FCW] r15 r14 r13 r12 rbx rbp ret.
    .globl user_run
    .type user_run, @function
user_run:
    pushq %rbp
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    subq $8, %rsp               // now 16-byte aligned
    stmxcsr (%rsp)
    fnstcw 4(%rsp)
    cli
    movq %rsp, (%rdx)
    movq %rsp, %gs:PERCPU_KERNEL_RSP
    movq %gs:PERCPU_TSS_RSP0_PTR, %rax
    movq %rsp, (%rax)
    pushq $0x1B                 // ss
    pushq %rsi                  // rsp
    pushq $0x202                // rflags: IF
    pushq $0x23                 // cs
    pushq %rdi                  // rip
    // A clean FPU/SSE state and no kernel values in registers.
    fninit
    movl $0x1F80, -8(%rsp)      // interrupts are off: below rsp is safe
    ldmxcsr -8(%rsp)
    movq $0, -8(%rsp)
    pxor %xmm0, %xmm0
    pxor %xmm1, %xmm1
    pxor %xmm2, %xmm2
    pxor %xmm3, %xmm3
    pxor %xmm4, %xmm4
    pxor %xmm5, %xmm5
    pxor %xmm6, %xmm6
    pxor %xmm7, %xmm7
    pxor %xmm8, %xmm8
    pxor %xmm9, %xmm9
    pxor %xmm10, %xmm10
    pxor %xmm11, %xmm11
    pxor %xmm12, %xmm12
    pxor %xmm13, %xmm13
    pxor %xmm14, %xmm14
    pxor %xmm15, %xmm15
    xorl %eax, %eax
    xorl %ebx, %ebx
    xorl %ecx, %ecx
    xorl %edx, %edx
    xorl %esi, %esi
    xorl %edi, %edi
    xorl %ebp, %ebp
    xorl %r8d, %r8d
    xorl %r9d, %r9d
    xorl %r10d, %r10d
    xorl %r11d, %r11d
    xorl %r12d, %r12d
    xorl %r13d, %r13d
    xorl %r14d, %r14d
    xorl %r15d, %r15d
    swapgs
    iretq
    .size user_run, . - user_run

// The process is leaving ring 3 for good: rax is user_run's saved stack
// point. Everything below it (the syscall or interrupt frame, the Swift
// dispatcher's frames, already returned) is dropped, and user_run returns
// to its caller. GS is already the kernel's (the entry stub swapped it).
    .type user_leave, @function
user_leave:
    movq %rax, %rsp
    ldmxcsr (%rsp)
    fldcw 4(%rsp)
    addq $8, %rsp
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    popq %rbp
    sti
    ret
    .size user_leave, . - user_leave


// ---- Phase H: cooperative task switch ------------------------------------
// void context_switch(uint64_t *save_rsp, uint64_t load_rsp, uint64_t *on_cpu)
// The SysV callee-saved state: rbx, rbp, r12-r15, plus MXCSR's control bits
// and the x87 control word. Everything else is caller-saved, so the Swift
// caller has already spilled what it needs. Interrupts may arrive at any
// point: rsp always points into a valid stack.
    .globl context_switch
    .type context_switch, @function
context_switch:
    pushq %rbp
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    subq $8, %rsp
    stmxcsr (%rsp)
    fnstcw 4(%rsp)
    movq %rsp, (%rdi)
    movq %rsi, %rsp
    // Phase S: only now, off the old stack, release the outgoing task to the
    // other CPUs (a plain store is a release on x86: the pushes and the rsp
    // save above are visible first). Clearing it before the rsp load would
    // let an interrupt push onto a stack another CPU had already resumed.
    movq $0, (%rdx)
    ldmxcsr (%rsp)
    fldcw 4(%rsp)
    addq $8, %rsp
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    popq %rbp
    ret
    .size context_switch, . - context_switch

// A new task's first context_switch returns here, with rsp at the 16-byte
// aligned top of its stack (Task.buildInitialFrame). task_main never returns.
    .type task_trampoline, @function
task_trampoline:
    xorl %ebp, %ebp
    call task_main
    ud2
    .size task_trampoline, . - task_trampoline

// uint32_t check_callee_saved(void (*fn)(void), uint64_t seed,
//                             uint32_t mxcsr, uint32_t fcw)
// Selftest only. Frame: 0 caller MXCSR, 4 caller FCW, 8 seed,
// 16 test MXCSR, 20 test FCW, 24/28 scratch.
    .globl check_callee_saved
    .type check_callee_saved, @function
check_callee_saved:
    pushq %rbp
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    subq $40, %rsp              // 8 + 48 + 40: rsp 16-aligned for the call
    stmxcsr 0(%rsp)
    fnstcw 4(%rsp)
    movq %rsi, 8(%rsp)
    movl %edx, 16(%rsp)
    movl %ecx, 20(%rsp)
    ldmxcsr 16(%rsp)
    fldcw 20(%rsp)
    leaq 1(%rsi), %rbx
    leaq 2(%rsi), %rbp
    leaq 3(%rsi), %r12
    leaq 4(%rsi), %r13
    leaq 5(%rsi), %r14
    leaq 6(%rsi), %r15
    call *%rdi
    xorl %eax, %eax
    movq 8(%rsp), %rsi
.macro CHECK_REG reg, k, bit
    leaq \k(%rsi), %rdx
    cmpq %rdx, \reg
    je 1f
    orl $\bit, %eax
1:
.endm
    CHECK_REG %rbx, 1, 1
    CHECK_REG %rbp, 2, 2
    CHECK_REG %r12, 3, 4
    CHECK_REG %r13, 4, 8
    CHECK_REG %r14, 5, 16
    CHECK_REG %r15, 6, 32
    stmxcsr 24(%rsp)
    movl 24(%rsp), %edx
    xorl 16(%rsp), %edx
    andl $0xFFC0, %edx          // control bits only; 0-5 are sticky flags
    jz 2f
    orl $64, %eax
2:  fnstcw 28(%rsp)
    movzwl 28(%rsp), %edx
    xorw 20(%rsp), %dx
    jz 3f
    orl $128, %eax
3:  ldmxcsr 0(%rsp)
    fldcw 4(%rsp)
    addq $40, %rsp
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    popq %rbp
    ret
    .size check_callee_saved, . - check_callee_saved

    .section .rodata
    .p2align 3
    .globl isr_stub_table
isr_stub_table:
.altmacro
.macro ISR_ENTRY n
    .quad isr_stub_\n
.endm
.set isr_i, 0
.rept 256
    ISR_ENTRY %isr_i
    .set isr_i, isr_i + 1
.endr
.noaltmacro

    .text
// Address accessors for Swift (it cannot name an assembly data symbol).
//   uint64_t *isr_stubs(void)           the isr_stub_table above
//   uint64_t task_trampoline_address(void)   the first-run trampoline
//   uint64_t syscall_entry_address(void)     the SYSCALL entry stub
    .globl isr_stubs
    .type isr_stubs, @function
isr_stubs:
    leaq isr_stub_table(%rip), %rax
    ret
    .size isr_stubs, . - isr_stubs

    .globl task_trampoline_address
    .type task_trampoline_address, @function
task_trampoline_address:
    leaq task_trampoline(%rip), %rax
    ret
    .size task_trampoline_address, . - task_trampoline_address

    .globl syscall_entry_address
    .type syscall_entry_address, @function
syscall_entry_address:
    leaq syscall_entry(%rip), %rax
    ret
    .size syscall_entry_address, . - syscall_entry_address

// ---- Deliberate faults and selftest helpers (from the old bridge.h) ----------

// void fault_invalid_opcode(void)
    .globl fault_invalid_opcode
    .type fault_invalid_opcode, @function
fault_invalid_opcode:
    ud2
    .size fault_invalid_opcode, . - fault_invalid_opcode

// void fault_divide_by_zero(void)
    .globl fault_divide_by_zero
    .type fault_divide_by_zero, @function
fault_divide_by_zero:
    xorl %ecx, %ecx
    xorl %edx, %edx
    movl $1, %eax
    divl %ecx
    ret
    .size fault_divide_by_zero, . - fault_divide_by_zero

// void fault_double(void): rsp to unmapped memory, then push; the #PF can't
// be delivered on that stack, so the CPU raises #DF (IST1).
    .globl fault_double
    .type fault_double, @function
fault_double:
    movabsq $0x0000700000000000, %rsp
    pushq $0
    .size fault_double, . - fault_double

// void sse_hold_across_ticks(uint64_t a, uint64_t b, const uint64_t *ticks,
//                            uint64_t n, uint64_t out[2])
//   rdi = a, rsi = b, rdx = ticks, rcx = n, r8 = out
// Hold a in xmm0 and b in xmm15 while *ticks advances by n timer interrupts,
// then store what the registers hold.
    .globl sse_hold_across_ticks
    .type sse_hold_across_ticks, @function
sse_hold_across_ticks:
    movq (%rdx), %rax
    addq %rcx, %rax             // target
    movq %rdi, %xmm0
    movq %rsi, %xmm15
1:  pause
    cmpq (%rdx), %rax
    ja 1b
    movq %xmm0, (%r8)
    movq %xmm15, 8(%r8)
    ret
    .size sse_hold_across_ticks, . - sse_hold_across_ticks

// void sse_clobber_all(void): overwrite every xmm register and change MXCSR
// (rounding mode: toward zero), as an SSE-using interrupt handler might.
    .globl sse_clobber_all
    .type sse_clobber_all, @function
sse_clobber_all:
    pcmpeqd %xmm0, %xmm0
    movdqa %xmm0, %xmm1
    movdqa %xmm0, %xmm2
    movdqa %xmm0, %xmm3
    movdqa %xmm0, %xmm4
    movdqa %xmm0, %xmm5
    movdqa %xmm0, %xmm6
    movdqa %xmm0, %xmm7
    movdqa %xmm0, %xmm8
    movdqa %xmm0, %xmm9
    movdqa %xmm0, %xmm10
    movdqa %xmm0, %xmm11
    movdqa %xmm0, %xmm12
    movdqa %xmm0, %xmm13
    movdqa %xmm0, %xmm14
    movdqa %xmm0, %xmm15
    subq $8, %rsp
    movl $0x7F80, (%rsp)
    ldmxcsr (%rsp)
    addq $8, %rsp
    ret
    .size sse_clobber_all, . - sse_clobber_all

    .section .note.GNU-stack, "", @progbits
