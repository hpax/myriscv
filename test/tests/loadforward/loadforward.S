/* Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com> */
#include "test.h"

	.section ".text.hot","ax"
	.globl __start
__start:
	la a2, .Lhex
	la a4, .Lresult
	li a5, 0x10ee
	li a3, 8
	srl a7, a5, a3
	pa.extrui a7, a7, 4, 4
	lxsb a7, (a2), a7
	pa.extru t0, a5, a3, 4
	lxsb t0, (a2), t0
	sb a7, 0(a4)
	sb t0, 1(a4)
	lbu t1, 0(a4)
	li t2, '1'
	bne t1, t2, .Lfail
	lbu t1, 1(a4)
	li t2, '0'
	bne t1, t2, .Lfail

	li a0, 0x40000100
	li a1, 0x11223344
	li a2, 0x55667788
	sw a1, 0(a0)
	sw a2, 4(a0)
	lw t0, 1(a0)
	sw t0, 0(a4)
	lw t1, 0(a4)
	li t2, 0x88112233
	bne t1, t2, .Lfail
	lw t0, 3(a0)
	lw t1, 0(a4)
	sw t0, 4(a0)
	lw t2, 4(a0)
	li t3, 0x66778811
	bne t2, t3, .Lfail
	li t2, 0x88112233
	bne t1, t2, .Lfail
	finish TEST_PASS
.Lfail:
	finish TEST_FAIL

	.section ".rodata","a"
	.balign 4
	.byte 0, 0
.Lhex:
	.asciz "0123456789abcdef"

	.section ".bss.hot","aw",@nobits
	.balign 4
.Lresult:
	.space 4
