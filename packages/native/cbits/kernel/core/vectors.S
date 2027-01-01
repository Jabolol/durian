#include "memory/machine.h"

#define CLASS_SYSTEM        0x18
#define TRAP_LOW            0xf801
#define TRAP_FREQUENCY      0x6230
#define TRAP_PHYSICAL_COUNT 0x6232
#define TRAP_VIRTUAL_COUNT  0x6234
#define FREQUENCY           19200000

.text

.macro unexpected
    hvc #EXIT_UNEXPECTED
    b .
    .balign 128
.endm

.altmacro

.macro pair operation, bank, first, second, offset
    \operation \bank\first, \bank\second, [sp, #\offset]
.endm

.macro each_pair operation
    .set index, 4
    .rept 13
    pair \operation, x, %index, %(index + 1), %(8 * index)
    .set index, index + 2
    .endr
    .set index, 0
    .rept 16
    pair \operation, q, %index, %(index + 1), %(CONTEXT_V + 16 * index)
    .set index, index + 2
    .endr
.endm

.macro save_context
    str x30, [sp, #240]
    each_pair stp
    mrs x1, sp_el0
    mrs x2, elr_el1
    mrs x3, spsr_el1
    mrs x4, tpidr_el0
    mrs x5, fpcr
    mrs x6, fpsr
    mrs x7, far_el1
    str x1, [sp, #CONTEXT_SP]
    stp x2, x3, [sp, #CONTEXT_PC]
    str x4, [sp, #CONTEXT_TLS]
    stp x5, x6, [sp, #CONTEXT_FPCR]
    stp x0, x7, [sp, #CONTEXT_ESR]
.endm

.balign 2048
.globl _durian_vectors
_durian_vectors:
.rept 8
    unexpected
.endr
    b synchronous
    .balign 128
    b interrupt
    .balign 128
.rept 6
    unexpected
.endr

synchronous:
    stp x0, x1, [sp]
    stp x2, x3, [sp, #16]
    mrs x0, esr_el1
    lsr x1, x0, #26
    cmp x1, #CLASS_SYSTEM
    b.eq system_register
save_synchronous:
    save_context
    hvc #EXIT_SYNC
    b _durian_resume

interrupt:
    stp x0, x1, [sp]
    stp x2, x3, [sp, #16]
    mov x0, #0
    save_context
    hvc #EXIT_INTERRUPT

.globl _durian_resume
_durian_resume:
    mrs x0, tpidr_el1
    ldp x1, x2, [x0]
    cbz x2, restore
    str xzr, [x0, #CORE_FLUSH]
    dsb ishst
    tlbi vmalle1is
    dsb ish
    isb
restore:
    mov sp, x1
    ldr x1, [sp, #CONTEXT_SP]
    ldp x2, x3, [sp, #CONTEXT_PC]
    ldp x4, x5, [sp, #CONTEXT_TLS]
    ldp x6, x7, [sp, #CONTEXT_FPCR]
    msr sp_el0, x1
    msr elr_el1, x2
    msr spsr_el1, x3
    msr tpidr_el0, x4
    msr tpidrro_el0, x5
    msr fpcr, x6
    msr fpsr, x7
    each_pair ldp
    ldr x30, [sp, #240]
    ldp x2, x3, [sp, #16]
    ldp x0, x1, [sp]
    eret

system_register:
    ubfx x1, x0, #5, #5
    bic w2, w0, #0x3e0
    movz w3, #TRAP_LOW
    movk w3, #TRAP_PHYSICAL_COUNT, lsl #16
    cmp w2, w3
    b.eq read_counter
    movk w3, #TRAP_VIRTUAL_COUNT, lsl #16
    cmp w2, w3
    b.eq read_counter
    movk w3, #TRAP_FREQUENCY, lsl #16
    cmp w2, w3
    b.ne save_synchronous
    movz x0, #(FREQUENCY & 0xffff)
    movk x0, #(FREQUENCY >> 16), lsl #16
    b write_register
read_counter:
    mrs x0, cntvct_el0
    lsl x0, x0, #2
    mov x2, #5
    udiv x0, x0, x2
write_register:
    adr x2, register_table
    add x2, x2, x1, lsl #3
    br x2
register_table:
.irp register, 0, 1, 2, 3
    str x0, [sp, #8 * \register]
    b skip_instruction
.endr
.irp register, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30
    mov x\register, x0
    b skip_instruction
.endr
    nop
skip_instruction:
    mrs x0, elr_el1
    add x0, x0, #4
    msr elr_el1, x0
    ldp x2, x3, [sp, #16]
    ldp x0, x1, [sp]
    eret

.globl _durian_vectors_end
_durian_vectors_end:
