/* Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com> */
#include "test.h"

	.section ".text.hot","ax"
	.globl __start
__start:
	la s0,.Lcache_rows
	lw a1,0(s0)
	nop
	nop
	lw a2,4(s0)
	nop
	nop
	lw a3,8(s0)
	nop
	nop
	lw a1,0(s0)
	lw a2,4(s0)
	lw a3,8(s0)
	assert_eq a1,0x11223344
	assert_eq a2,0x55667788
	assert_eq a3,0x12345678

	la a0,.Lreported_data
	lh a1,3(a0)
	lw a0,8(a0)
	assert_eq a1,0x3530
	assert_eq a0,4

	la a0,.Lhalfword_ptr
	la t0,.Lhalfword_target
	sh t0,1(a0)
	sh t0,3(a0)
	lhu t0,1(a0)
	lbu t1,0(t0)
	assert_eq t1,0x5a
	lhu t0,3(a0)
	lbu t1,0(t0)
	assert_eq t1,0x5a
	lh t0,3(a0)
	lw t1,0(t0)
	assert_eq t1,0x1234565a

	la a0,.Lhalfwords
	li s0,2
.Lhalfword_loads:
	lh a6,1(a0)
	lw t1,4(a0)
	assert_eq a6,0xffff8234
	assert_eq t1,0x66778899
	lhu a6,1(a0)
	lbu t1,4(a0)
	assert_eq a6,0x8234
	assert_eq t1,0x99
	lh a6,3(a0)
	lw t1,4(a0)
	assert_eq a6,0xffff9956
	assert_eq t1,0x66778899
	lhu a6,3(a0)
	lh t1,4(a0)
	assert_eq a6,0x9956
	assert_eq t1,0xffff8899
	lh a6,3(a0)
	lw a6,4(a0)
	assert_eq a6,0x66778899
	lhu a6,3(a0)
	addi t1,a6,1
	assert_eq a6,0x9956
	assert_eq t1,0x9957
	addi s0,s0,-1
	beqz s0,1f
	li a0,0x40000100
	li t0,0x56823412
	sw t0,0(a0)
	li t0,0x66778899
	sw t0,4(a0)
	cbo.flush (a0)
	addi a0,a0,4
	cbo.flush (a0)
	addi a0,a0,-4
	j .Lhalfword_loads
1:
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

	.section ".rodata.hot","a"
	.balign 4
.Lhalfword_target:
	.word 0x1234565a
.Lhalfwords:
	.byte 0x12,0x34,0x82,0x56,0x99,0x88,0x77,0x66

	.section ".rodata","a"
	.balign 4
.Lcache_rows:
	.word 0x11223344,0x55667788,0x12345678
.Lreported_data:
	.byte 0,0,0,'0','5',0,0,0
	.word 4
	.balign 4
	.byte 0, 0
.Lhex:
	.asciz "0123456789abcdef"

	.section ".bss.hot","aw",@nobits
	.balign 4
.Lhalfword_ptr:
	.space 8
.Lresult:
	.space 4
