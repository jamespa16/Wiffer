// libwiffer's assembly: the process entry point, the syscall stub, the mem*
// functions the compiler may call, and the few instructions Swift can't
// express (rdtsc, pause, and the deliberate faults `crash` uses).
// Everything else is Swift (user/libwiffer/*.swift).

    .text

// The kernel enters here (ring 3) with rsp at argc (SysV initial stack:
// argc, argv..., NULL, envp..., NULL, auxv), every other register zero.
    .globl _start
    .type _start, @function
_start:
    xorl %ebp, %ebp
    movq %rsp, %r12             // callee-saved: survives the calls
    andq $-16, %rsp
    movq %r12, %rdi
    call wiffer_init            // runtime.swift: remember argc/argv
    movl (%r12), %edi           // argc
    leaq 8(%r12), %rsi          // argv
    call main                   // the program's main.swift
    movl %eax, %edi
    call wiffer_exit            // never returns
    ud2
    .size _start, . - _start

// int64_t wiffer_syscall(n, a1, a2, a3, a4, a5, a6): the ABI in
// abi/syscalls.swift (number in rax; rdi, rsi, rdx, r10, r8, r9).
    .globl wiffer_syscall
    .type wiffer_syscall, @function
wiffer_syscall:
    movq %rdi, %rax
    movq %rsi, %rdi
    movq %rdx, %rsi
    movq %rcx, %rdx
    movq %r8, %r10
    movq %r9, %r8
    movq 8(%rsp), %r9
    syscall
    ret
    .size wiffer_syscall, . - wiffer_syscall

// Copies by words. Up to 32 bytes the first and the last words are read before anything is
// written, which is right for every overlap; a longer copy keeps its last (or first) 32
// bytes in registers while the loop runs. No xmm register, no `rep`.
    .p2align 4
    .globl memcpy, memmove
    .type memcpy, @function
    .type memmove, @function
memcpy:
memmove:
    movq %rdi, %rax
    cmpq $16, %rdx
    ja 3f
    cmpl $8, %edx
    jae 2f
    cmpl $4, %edx
    jae 1f
    testl %edx, %edx
    je 0f
    movzbl (%rsi), %ecx         // 1 to 3: first, middle, last
    movl %edx, %r8d
    shrl $1, %r8d
    movzbl (%rsi,%r8), %r9d
    movzbl -1(%rsi,%rdx), %r10d
    movb %cl, (%rdi)
    movb %r9b, (%rdi,%r8)
    movb %r10b, -1(%rdi,%rdx)
0:  ret
1:  movl (%rsi), %ecx
    movl -4(%rsi,%rdx), %r8d
    movl %ecx, (%rdi)
    movl %r8d, -4(%rdi,%rdx)
    ret
2:  movq (%rsi), %rcx
    movq -8(%rsi,%rdx), %r8
    movq %rcx, (%rdi)
    movq %r8, -8(%rdi,%rdx)
    ret
3:  cmpq $32, %rdx
    ja 4f
    movq (%rsi), %rcx
    movq 8(%rsi), %r8
    movq -16(%rsi,%rdx), %r9
    movq -8(%rsi,%rdx), %r10
    movq %rcx, (%rdi)
    movq %r8, 8(%rdi)
    movq %r9, -16(%rdi,%rdx)
    movq %r10, -8(%rdi,%rdx)
    ret
4:  pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    movq %rdi, %rcx
    subq %rsi, %rcx
    cmpq %rdx, %rcx             // unsigned: dst below src is a large number
    jb 6f
    movq -32(%rsi,%rdx), %rbx   // the last 32 bytes
    movq -24(%rsi,%rdx), %r12
    movq -16(%rsi,%rdx), %r13
    movq -8(%rsi,%rdx), %r14
    leaq -32(%rdi,%rdx), %rdx   // where they go: the loop's end
5:  movq (%rsi), %rcx
    movq 8(%rsi), %r8
    movq 16(%rsi), %r9
    movq 24(%rsi), %r10
    movq %rcx, (%rdi)
    movq %r8, 8(%rdi)
    movq %r9, 16(%rdi)
    movq %r10, 24(%rdi)
    addq $32, %rsi
    addq $32, %rdi
    cmpq %rdx, %rdi
    jb 5b
    movq %rbx, (%rdx)
    movq %r12, 8(%rdx)
    movq %r13, 16(%rdx)
    movq %r14, 24(%rdx)
    jmp 8f
6:  movq (%rsi), %rbx           // dst inside of the source: from the end, the first 32 kept
    movq 8(%rsi), %r12
    movq 16(%rsi), %r13
    movq 24(%rsi), %r14
7:  movq -8(%rsi,%rdx), %rcx
    movq -16(%rsi,%rdx), %r8
    movq -24(%rsi,%rdx), %r9
    movq -32(%rsi,%rdx), %r10
    movq %rcx, -8(%rdi,%rdx)
    movq %r8, -16(%rdi,%rdx)
    movq %r9, -24(%rdi,%rdx)
    movq %r10, -32(%rdi,%rdx)
    subq $32, %rdx
    cmpq $32, %rdx
    ja 7b
    movq %rbx, (%rdi)
    movq %r12, 8(%rdi)
    movq %r13, 16(%rdi)
    movq %r14, 24(%rdi)
8:  popq %r14
    popq %r13
    popq %r12
    popq %rbx
    ret
    .size memmove, . - memmove
    .size memcpy, . - memcpy

    .p2align 4
    .globl memset
    .type memset, @function
memset:
    movq %rdi, %rax
    movzbl %sil, %esi
    movabsq $0x0101010101010101, %rcx
    imulq %rcx, %rsi
    cmpq $8, %rdx
    jae 3f
    cmpl $4, %edx
    jae 1f
    testl %edx, %edx
    je 0f
    movl %edx, %ecx
    shrl $1, %ecx
    movb %sil, (%rdi)
    movb %sil, (%rdi,%rcx)
    movb %sil, -1(%rdi,%rdx)
0:  ret
1:  movl %esi, (%rdi)
    movl %esi, -4(%rdi,%rdx)
    ret
3:  leaq -8(%rdi,%rdx), %r8     // the last word
    cmpq $32, %rdx
    jb 5f
    leaq -32(%rdi,%rdx), %rdx
4:  movq %rsi, (%rdi)
    movq %rsi, 8(%rdi)
    movq %rsi, 16(%rdi)
    movq %rsi, 24(%rdi)
    addq $32, %rdi
    cmpq %rdx, %rdi
    jbe 4b
5:  cmpq %r8, %rdi
    jae 6f
    movq %rsi, (%rdi)
    addq $8, %rdi
    jmp 5b
6:  movq %rsi, (%r8)
    ret
    .size memset, . - memset

    .p2align 4
    .globl memcmp
    .type memcmp, @function
memcmp:
    xorl %ecx, %ecx
    subq $8, %rdx
    jb 2f
1:  movq (%rdi,%rcx), %r8
    movq (%rsi,%rcx), %r9
    cmpq %r9, %r8
    jne 4f
    addq $8, %rcx
    cmpq %rdx, %rcx
    jbe 1b
2:  addq $8, %rdx
3:  cmpq %rdx, %rcx
    jae 5f
    movzbl (%rdi,%rcx), %eax
    movzbl (%rsi,%rcx), %r8d
    subl %r8d, %eax
    jne 6f
    incq %rcx
    jmp 3b
4:  bswapq %r8                  // the first byte that differs decides
    bswapq %r9
    xorl %eax, %eax
    cmpq %r9, %r8
    seta %al
    sbbl $0, %eax
    ret
5:  xorl %eax, %eax
6:  ret
    .size memcmp, . - memcmp

    .globl wiffer_rdtsc
    .type wiffer_rdtsc, @function
wiffer_rdtsc:
    rdtsc
    shlq $32, %rdx
    orq %rdx, %rax
    ret
    .size wiffer_rdtsc, . - wiffer_rdtsc

    .globl wiffer_pause
    .type wiffer_pause, @function
wiffer_pause:
    pause
    ret
    .size wiffer_pause, . - wiffer_pause

// Deliberate faults (the `crash` program). Each should kill the process.
    .globl wiffer_fault_ud2, wiffer_fault_div0, wiffer_fault_int3
    .globl wiffer_fault_hlt, wiffer_fault_cli, wiffer_fault_in
wiffer_fault_ud2:
    ud2
wiffer_fault_div0:
    xorl %ecx, %ecx
    movl $1, %eax
    xorl %edx, %edx
    divl %ecx
    ret
wiffer_fault_int3:
    int3
    ret
wiffer_fault_hlt:
    hlt
    ret
wiffer_fault_cli:
    cli
    ret
wiffer_fault_in:
    inb $0x60, %al
    ret

    .section .note.GNU-stack, "", @progbits

// 128-bit shifts (compiler-rt builtins LLVM calls for UInt128 shifts by a
// variable amount; lib/crypto's Poly1305 and X25519 use them). SysV: the
// value in rdi (low) and rsi (high), the count in edx; result in rax:rdx.
    .text
    .globl __lshrti3
    .type __lshrti3, @function
__lshrti3:
    movl %edx, %ecx
    movq %rdi, %rax
    movq %rsi, %rdx
    testb $64, %cl
    jnz 1f
    shrdq %cl, %rdx, %rax
    shrq %cl, %rdx
    ret
1:  movq %rdx, %rax
    shrq %cl, %rax
    xorl %edx, %edx
    ret
    .size __lshrti3, . - __lshrti3

    .globl __ashlti3
    .type __ashlti3, @function
__ashlti3:
    movl %edx, %ecx
    movq %rdi, %rax
    movq %rsi, %rdx
    testb $64, %cl
    jnz 1f
    shldq %cl, %rax, %rdx
    shlq %cl, %rax
    ret
1:  movq %rax, %rdx
    shlq %cl, %rdx
    xorl %eax, %eax
    ret
    .size __ashlti3, . - __ashlti3
