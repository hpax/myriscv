/* Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com> */
#ifndef GDBSTUB_STACK_SIZE
#define GDBSTUB_STACK_SIZE 4096
#endif

	.section .bss.hot.gdbstub,"aw",@nobits
	.balign 16
gdbstub_stack:
	.space GDBSTUB_STACK_SIZE
gdbstub_stack_top:

	.section .text.hot.gdbstub_vector,"ax",@progbits
	.balign 4
	.globl gdbstub_vector
	.type gdbstub_vector,@function
gdbstub_vector:
	.option push
	.option norelax
	la sp, gdbstub_stack_top
	la gp, __global_pointer$
	la tp, __tdata_start
1:
	call gdbstub_run
	bnez a0, 1b
	dret
	.option pop
	.size gdbstub_vector, .-gdbstub_vector
