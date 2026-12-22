// Linux x86_64: the kernel starts a program with argc, argv... on the stack.
    .text
    .globl _start
_start:
    xorl %ebp, %ebp
    movq (%rsp), %rdi
    leaq 8(%rsp), %rsi
    leaq 16(%rsp,%rdi,8), %rdx
    andq $-16, %rsp
    call main
    movl %eax, %edi
    call exit
    ud2

// long rt_syscall(long n, long a, b, c, d, e, f)
    .globl rt_syscall
rt_syscall:
    movq %rdi, %rax
    movq %rsi, %rdi
    movq %rdx, %rsi
    movq %rcx, %rdx
    movq %r8, %r10
    movq %r9, %r8
    movq 8(%rsp), %r9
    syscall
    ret
