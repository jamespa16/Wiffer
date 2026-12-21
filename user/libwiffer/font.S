// The console font, embedded verbatim: Spleen 8x16 (PSF1 with a Unicode
// table, BSD-2-Clause, see fonts/LICENSE.spleen). Parsed in console.swift.

    .section .rodata
    .p2align 4
    .globl wiffer_font_psf
wiffer_font_psf:
    .incbin "fonts/spleen-8x16.psfu"
wiffer_font_psf_end:

    .p2align 3
    .globl wiffer_font_psf_size
wiffer_font_psf_size:
    .quad wiffer_font_psf_end - wiffer_font_psf

    .text
    .globl wiffer_font_data
    .type wiffer_font_data, @function
wiffer_font_data:
    leaq wiffer_font_psf(%rip), %rax
    ret
    .size wiffer_font_data, . - wiffer_font_data

    .globl wiffer_font_size
    .type wiffer_font_size, @function
wiffer_font_size:
    movq wiffer_font_psf_size(%rip), %rax
    ret
    .size wiffer_font_size, . - wiffer_font_size

    .section .note.GNU-stack, "", @progbits
