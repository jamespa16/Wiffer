// The console font, embedded verbatim: Spleen 8x16 (PSF1 with a Unicode
// table, BSD-2-Clause, see fonts/LICENSE.spleen). Parsed in console.swift.

    .section .rodata
    .p2align 4
    .globl font_psf
font_psf:
    .incbin "fonts/spleen-8x16.psfu"
font_psf_end:

    .p2align 3
    .globl font_psf_size
font_psf_size:
    .quad font_psf_end - font_psf

    .text
// const uint8_t *font_data(void); uint64_t font_size(void): for Swift.
    .globl font_data
    .type font_data, @function
font_data:
    leaq font_psf(%rip), %rax
    ret
    .size font_data, . - font_data

    .globl font_size
    .type font_size, @function
font_size:
    movq font_psf_size(%rip), %rax
    ret
    .size font_size, . - font_size

    .section .note.GNU-stack, "", @progbits
