/* Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com> */
#include "test.h"

	.section ".init.irq","ax"
	.globl _mtvec
_mtvec:
	j gdbstub_vector

	.section ".text.hot","ax"
	.globl __start
__start:
	la t0, __dram_bss_start
	la t1, __dram_bss_end
1:
	bgeu t0, t1, 2f
	sw zero, 0(t0)
	addi t0, t0, 4
	j 1b
2:
	li t0, 7
	csrw pa.user_context, t0
	li t0, 0x31415926
	pa.add.ux x31, t0, zero
	li t0, 2
	csrw pa.user_context, t0
	li t0, 0x9000
	csrw 0x7b0, t0
	pa.add.su zero, zero, zero
	li t0, 0
	csrw pa.user_context, t0
	li t0, 0x76543210
	pa.add.ux x5, t0, zero
	li t0, 2
	csrw pa.user_context, t0

	li a0, 0x11223344
	li s0, 1
	.option push
	.option norvc
	ebreak
	.globl gdbstub_after_break
gdbstub_after_break:
	addi s0, s0, 1
	.option pop
	li t0, 2
	bne s0, t0, .Lfail
	li t0, 0xcafebabe
	bne a0, t0, .Lfail
	csrr t0, pa.cie
	li t1, 4
	bne t0, t1, .Lfail
	li t0, 0
	csrw pa.user_context, t0
	pa.add.xu t1, x5, zero
	li t2, 0xabcdef01
	bne t1, t2, .Lfail
	li t0, 7
	csrw pa.user_context, t0
	pa.add.xu t1, x31, zero
	li t2, 0x87654321
	bne t1, t2, .Lfail
	call gdbstub_test_result
	bnez a0, .Lfail
	finish TEST_PASS
.Lfail:
	finish TEST_FAIL
