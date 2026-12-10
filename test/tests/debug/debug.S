/* Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com> */
#include "test.h"

#define DCSR		0x7b0
#define DPC		0x7b1
#define DCSR_EBREAKM	0x8000
#define DCSR_EBREAKU	0x1000
#define DCSR_DEBUGGING	0x04000000
#define DCSR_STEP	4
#define HALTREQ		-12

	.section ".init.irq","ax"
	.globl _mtvec
_mtvec:
	csrr t0, DCSR
	beqz t0, .Lmachine_trap
	j .Ldebug
	.org 0x180
.Lmachine_trap:
	csrr t0, mcause
	li t1, MCAUSE_BADINSN
	bne t0, t1, .Lfail
	la t0, .Ldisabled_done
	csrw mepc, t0
	mret

	.section ".text.hot","ax"
	.globl __start
__start:
	csrr t0, DCSR
	beqz t0, .Ldisabled
	li t1, 0xf0000003
	bne t0, t1, .Lfail
	li t0, -1
	csrw DCSR, t0
	csrr t0, DCSR
	li t1, 0xf7e09fc7
	bne t0, t1, .Lfail
	csrw DCSR, zero
	csrr t0, DCSR
	li t1, DCSR_DEBUGGING
	and t0, t0, t1
	bnez t0, .Lfail
	/* Interrupts enabled without a pending IRQ must not trap. */
	csrw pa.cie, 1
	nop
	csrw pa.cie, zero
	li t0, DCSR_EBREAKM | DCSR_EBREAKU
	csrw DCSR, t0
	li t0, 1
	la t1, phase
	sw t0, 0(t1)
	.option push
	.option norvc
.Lmachine_break:
	ebreak
	.option pop
	j .Lfail
.Lmachine_after:
	csrr t0, DCSR
	li t1, DCSR_DEBUGGING
	and t0, t0, t1
	bnez t0, .Lfail
	la t0, .Luser
	csrw mepc, t0
	li t0, 8
	la t1, phase
	sw t0, 0(t1)
	ebreak
	j .Lfail
.Lmachine_mret:
	mret

.Luser:
	li s0, 0
	li t0, 2
	la t1, phase
	sw t0, 0(t1)
	.option push
	.option norvc
.Luser_break:
	ebreak
	.option pop
	j .Lfail
.Luser_after:
	li s1, 0x5a
	li t0, 7
	la t1, phase
	sw t0, 0(t1)
	li t0, 0x80000000
	.option push
	.option norvc
.Lbadpc:
	jalr s1, t0, 0
	.option pop
	j .Lfail
.Lbadpc_after:
	li t0, 0x5a
	bne s1, t0, .Lfail
	li t0, 10
	la t1, phase
	sw t0, 0(t1)
	la s2, reservation
	lr.w s3, (s2)
	ebreak
	j .Lfail
.Llr_after:
	sc.w s3, s0, (s2)
	beqz s3, .Lfail
	li t0, 11
	la t1, phase
	sw t0, 0(t1)
	ebreak
	j .Lfail
.Lstep_fault:
	ebreak
	j .Lfail
.Lfault_after:
	li t0, 3
	la t1, phase
	sw t0, 0(t1)
.Lstep_break:
	ebreak
	j .Lfail
.Lstep_insn:
	.option push
	.option norvc
	addi s0, s0, 1
.Lstep_after:
	.option pop
	li t0, 1
	bne s0, t0, .Lfail
	li t0, 5
	la t1, phase
	sw t0, 0(t1)
	li t0, (32 << 16) | 1
	sw t0, HALTREQ(zero)
.Lhalt_wait:
	wfi
	j .Lfail
.Lhalt_after:
	li t0, 14
	la t1, phase
	sw t0, 0(t1)
	li s5, 0
	li t0, (16 << 16) | 1
	sw t0, HALTREQ(zero)
	li t1, 0x80000064
	lw s4, 0(t1)
	addi s5, s5, 1
	li t0, 1
	bne s5, t0, .Lfail
	li t0, 0x80000064
	bne s4, t0, .Lfail
	li t0, 6
	la t1, phase
	sw t0, 0(t1)
	.rept 20
	nop
	.endr
	finish TEST_PASS

.Ldisabled:
	li t0, -1
	csrw DCSR, t0
	csrw DPC, t0
	csrr t0, DCSR
	bnez t0, .Lfail
	csrr t0, DPC
	bnez t0, .Lfail
	.word 0x7b200073		/* dret must be illegal */
	j .Lfail
.Ldisabled_done:
	finish TEST_PASS

.Ldebug:
	csrr t0, pa.sys_context
	li t1, 1
	bne t0, t1, .Lfail
	la t0, phase
	lw t0, 0(t0)
	csrr t1, DCSR
	li t4, DCSR_DEBUGGING
	and t4, t4, t1
	beqz t4, .Lfail
	srli t2, t1, 21
	andi t2, t2, 31
	srli t3, t1, 6
	andi t3, t3, 63
	li t4, 1
	beq t0, t4, .Ldebug_machine
	li t4, 8
	beq t0, t4, .Ldebug_step_mret
	li t4, 2
	bne t2, t4, .Lfail
	beq t0, t4, .Ldebug_user
	li t4, 3
	beq t0, t4, .Ldebug_arm_step
	li t4, 4
	beq t0, t4, .Ldebug_step
	li t4, 5
	beq t0, t4, .Ldebug_halt
	li t4, 7
	beq t0, t4, .Ldebug_badpc
	li t4, 9
	beq t0, t4, .Ldebug_mret_done
	li t4, 10
	beq t0, t4, .Ldebug_lr
	li t4, 11
	beq t0, t4, .Ldebug_arm_fault
	li t4, 12
	beq t0, t4, .Ldebug_fault
	li t4, 14
	beq t0, t4, .Ldebug_busy_halt
	j .Lfail
.Ldebug_machine:
	bnez t2, .Lfail
	li t4, MCAUSE_BREAK
	bne t3, t4, .Lfail
	csrr t4, DPC
	la t5, .Lmachine_break
	ori t5, t5, 1
	bne t4, t5, .Lfail
	la t4, .Lmachine_after
	csrw DPC, t4
	dret
.Ldebug_step_mret:
	bnez t2, .Lfail
	li t4, MCAUSE_BREAK
	bne t3, t4, .Lfail
	li t4, 9
	la t5, phase
	sw t4, 0(t5)
	la t4, .Lmachine_mret
	csrw DPC, t4
	li t4, DCSR_STEP
	csrs DCSR, t4
	dret
.Ldebug_mret_done:
	li t4, 28
	bne t3, t4, .Lfail
	csrr t4, DPC
	la t5, .Luser
	bne t4, t5, .Lfail
	li t4, DCSR_STEP
	csrc DCSR, t4
	dret
.Ldebug_user:
	li t4, MCAUSE_BREAK
	bne t3, t4, .Lfail
	csrr t4, DPC
	la t5, .Luser_break
	ori t5, t5, 1
	bne t4, t5, .Lfail
	la t4, .Luser_after
	csrw DPC, t4
	dret
.Ldebug_arm_step:
	li t4, MCAUSE_BREAK
	bne t3, t4, .Lfail
	csrr t4, DPC
	la t5, .Lstep_break
	bne t4, t5, .Lfail
	li t4, 4
	la t5, phase
	sw t4, 0(t5)
	la t4, .Lstep_insn
	csrw DPC, t4
	li t4, DCSR_STEP
	csrs DCSR, t4
	dret
.Ldebug_step:
	li t4, 28
	bne t3, t4, .Lfail
	csrr t4, DPC
	la t5, .Lstep_after
	bne t4, t5, .Lfail
	li t4, DCSR_STEP
	csrc DCSR, t4
	dret
.Ldebug_badpc:
	bnez t3, .Lfail
	csrr t4, DPC
	la t5, .Lbadpc
	ori t5, t5, 1
	bne t4, t5, .Lfail
	la t4, .Lbadpc_after
	csrw DPC, t4
	dret
.Ldebug_lr:
	li t4, MCAUSE_BREAK
	bne t3, t4, .Lfail
	la t4, .Llr_after
	csrw DPC, t4
	dret
.Ldebug_arm_fault:
	li t4, MCAUSE_BREAK
	bne t3, t4, .Lfail
	li t4, 12
	la t5, phase
	sw t4, 0(t5)
	la t4, .Lstep_fault
	csrw DPC, t4
	li t4, DCSR_STEP
	csrs DCSR, t4
	dret
.Ldebug_fault:
	li t4, MCAUSE_BREAK
	bne t3, t4, .Lfail
	csrr t4, DPC
	la t5, .Lstep_fault
	bne t4, t5, .Lfail
	la t4, .Lfault_after
	csrw DPC, t4
	li t4, DCSR_STEP
	csrc DCSR, t4
	dret
.Ldebug_halt:
	li t4, 27
	bne t3, t4, .Lfail
	csrr t4, DPC
	la t5, .Lhalt_wait
	bne t4, t5, .Lfail
	/* Keep haltreq high long enough to detect an unmasked re-entry. */
	.rept 30
	nop
	.endr
	sw zero, HALTREQ(zero)
	la t4, .Lhalt_after
	csrw DPC, t4
	dret
.Ldebug_busy_halt:
	li t4, 27
	bne t3, t4, .Lfail
	sw zero, HALTREQ(zero)
	dret
.Lfail:
	finish TEST_FAIL

	.section ".sdata","aw"
	.balign 4
phase:
	.word 0
reservation:
	.word 0
