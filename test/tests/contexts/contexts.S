/* Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com> */
#include "test.h"

	.section ".text.hot","ax"
	.globl __start
__start:
	la t0, scratch
	li t1, 0x12345678
	sw t1, 0(t0)
	lw t2, 0(t0)
	bne t1, t2, .Lfail

	li t1, 0x76543210
	sw t1, 0(t0)
	lw t2, 0(t0)
	bne t2, t1, .Lfail

	li t0, 0x80000000
	lw t1, 0(t0)
	bne t1, t0, .Lfail

	li t0, 7
	li t1, 9
	/* pa.add.su a0,t0,t1: write and switch to the user context. */
	.insn r 0x2b, 3, 0, a0, t0, t1
	li t0, 16
	bne a0, t0, .Lfail
	csrr t0, pa.sys_context
	li t1, 1
	bne t0, t1, .Lfail

	/* pa.add.sc x0,x0,x0,0: switch back to machine context. */
	.insn r 0x2b, 3, 0x40, zero, zero, zero
	csrr t0, pa.sys_context
	bnez t0, .Lfail
	finish TEST_PASS
.Lfail:
	finish TEST_FAIL

	.section ".sdata","aw"
	.balign 4
scratch:
	.word 0
