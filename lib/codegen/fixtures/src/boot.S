// The start of the image tests/qemu_tests.swift runs under QEMU: Multiboot 1
// (by addresses, so a flat file will do), 32 to 64 bits with the first 1 GiB
// mapped as it is, SSE on, faults caught; then driver.c.
    .section .boot, "ax"
    .code32
    .p2align 2
header:
    .long 0x1BADB002, 0x00010003, -(0x1BADB002 + 0x00010003)
    .long header, 0x200000, 0, 0, start32
    .globl start32
start32:
    cli
    movl $stack_top, %esp
    movl $pdpt + 3, pml4
    movl $pd + 3, pdpt
    movl $pd, %edi
    movl $0x83, %eax
1:  movl %eax, (%edi)
    addl $0x200000, %eax
    addl $8, %edi
    cmpl $pd + 4096, %edi
    jne 1b
    movl %cr4, %eax
    orl $0x620, %eax            // PAE, OSFXSR, OSXMMEXCPT
    movl %eax, %cr4
    movl $pml4, %eax
    movl %eax, %cr3
    movl $0xC0000080, %ecx
    rdmsr
    orl $0x101, %eax            // LME, SCE
    wrmsr
    movl %cr0, %eax
    andl $~4, %eax
    orl $0x80000002, %eax
    movl %eax, %cr0
    lgdtl gdtr
    ljmpl $8, $start64
    .code64
start64:
    movw $16, %ax
    movw %ax, %ds
    movw %ax, %es
    movw %ax, %ss
    movq $stack_top, %rsp
    call driver
1:  cli
    hlt
    jmp 1b

// u64 run_one(fn, arena, a, b, xmm0 bits, u64 *result)
// 0 returned, 1 trapped, 2 a callee-saved register (or rsp) was not given back
    .text
    .globl run_one
run_one:
    pushq %rbx
    pushq %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    pushq %r9
    movq %rsp, saved_rsp
    movq %rdi, %rax
    movq %rsi, %rdi
    movq %rdx, %rsi
    movq %rcx, %rdx
    movabsq $0x7ff4dead7f94dead, %rbx
    .irp n, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15
    movq %rbx, %xmm\n
    punpcklqdq %xmm\n, %xmm\n
    .endr
    movq %r8, %xmm0
    movq $0x5b5b5b, %rbx
    movq $0x5c5c5c, %rbp
    movq $0x121212, %r12
    movq $0x131313, %r13
    movq $0x141414, %r14
    movq $0x151515, %r15
    movq %rbx, %rcx
    movq %rbx, %r8
    movq %rbx, %r9
    movq %rbx, %r10
    movq %rbx, %r11
    call *%rax
    movl $2, %ecx
    cmpq %rsp, saved_rsp
    jne 2f
    cmpq $0x5b5b5b, %rbx
    jne 2f
    cmpq $0x5c5c5c, %rbp
    jne 2f
    cmpq $0x121212, %r12
    jne 2f
    cmpq $0x131313, %r13
    jne 2f
    cmpq $0x141414, %r14
    jne 2f
    cmpq $0x151515, %r15
    jne 2f
    xorl %ecx, %ecx
2:  movq saved_rsp, %rsp
    popq %r9
    movq %rax, (%r9)
    movl %ecx, %eax
3:  popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbp
    popq %rbx
    ret

    .globl on_ud, on_fault
on_ud:                          // back out of run_one
    movq saved_rsp, %rsp
    addq $8, %rsp
    movl $1, %eax
    jmp 3b
on_fault:
    movq (%rsp), %rdi
    movq 8(%rsp), %rsi
    movq %cr2, %rdx
    andq $-16, %rsp
    call fault

    .section .rodata
    .p2align 3
gdt: .quad 0, 0x00af9a000000ffff, 0x00cf92000000ffff
gdtr: .word 23
    .long gdt
    .long 0
    .bss
    .p2align 12
pml4: .skip 4096
pdpt: .skip 4096
pd: .skip 4096
    .skip 262144
stack_top:
saved_rsp: .skip 8
