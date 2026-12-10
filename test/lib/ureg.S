//
// ureg.S
//
//
// Read or write the register image for selected context from a debugger
//
// void debug_rdregs(size_t regs[32], unsigned int context)
// void debug_wrregs(const size_t regs[32], unsigned int context)
//
#include "test.h"

begin_func debug_rdregs, hot, global
	csrrw a1, pa.user_context, a1
	sw zero, (a0)
	pa.add.xu a2, x1, zero
	sw a2, 4(a0)
	pa.add.xu a2, x2, zero
	sw a2, 8(a0)
	pa.add.xu a2, x3, zero
	sw a2, 12(a0)
	pa.add.xu a2, x4, zero
	sw a2, 16(a0)
	pa.add.xu a2, x5, zero
	sw a2, 20(a0)
	pa.add.xu a2, x6, zero
	sw a2, 24(a0)
	pa.add.xu a2, x7, zero
	sw a2, 28(a0)
	pa.add.xu a2, x8, zero
	sw a2, 32(a0)
	pa.add.xu a2, x9, zero
	sw a2, 36(a0)
	pa.add.xu a2, x10, zero
	sw a2, 40(a0)
	pa.add.xu a2, x11, zero
	sw a2, 44(a0)
	pa.add.xu a2, x12, zero
	sw a2, 48(a0)
	pa.add.xu a2, x13, zero
	sw a2, 52(a0)
	pa.add.xu a2, x14, zero
	sw a2, 56(a0)
	pa.add.xu a2, x15, zero
	sw a2, 60(a0)
	pa.add.xu a2, x16, zero
	sw a2, 64(a0)
	pa.add.xu a2, x17, zero
	sw a2, 68(a0)
	pa.add.xu a2, x18, zero
	sw a2, 72(a0)
	pa.add.xu a2, x19, zero
	sw a2, 76(a0)
	pa.add.xu a2, x20, zero
	sw a2, 80(a0)
	pa.add.xu a2, x21, zero
	sw a2, 84(a0)
	pa.add.xu a2, x22, zero
	sw a2, 88(a0)
	pa.add.xu a2, x23, zero
	sw a2, 92(a0)
	pa.add.xu a2, x24, zero
	sw a2, 96(a0)
	pa.add.xu a2, x25, zero
	sw a2, 100(a0)
	pa.add.xu a2, x26, zero
	sw a2, 104(a0)
	pa.add.xu a2, x27, zero
	sw a2, 108(a0)
	pa.add.xu a2, x28, zero
	sw a2, 112(a0)
	pa.add.xu a2, x29, zero
	sw a2, 116(a0)
	pa.add.xu a2, x30, zero
	sw a2, 120(a0)
	pa.add.xu a2, x31, zero
	sw a2, 124(a0)
	csrw pa.user_context, a1
	ret
end debug_rdregs

begin_func debug_wrregs, hot, global
	csrrw a1, pa.user_context, a1
	lw a2, 4(a0)
	lw a3, 8(a0)
	pa.add.ux x1, a2, zero
	lw a2, 12(a0)
	pa.add.ux x2, a3, zero
	lw a3, 16(a0)
	pa.add.ux x3, a2, zero
	lw a2, 20(a0)
	pa.add.ux x4, a3, zero
	lw a3, 24(a0)
	pa.add.ux x5, a2, zero
	lw a2, 28(a0)
	pa.add.ux x6, a3, zero
	lw a3, 32(a0)
	pa.add.ux x7, a2, zero
	lw a2, 36(a0)
	pa.add.ux x8, a3, zero
	lw a3, 40(a0)
	pa.add.ux x9, a2, zero
	lw a2, 44(a0)
	pa.add.ux x10, a3, zero
	lw a3, 48(a0)
	pa.add.ux x11, a2, zero
	lw a2, 52(a0)
	pa.add.ux x12, a3, zero
	lw a3, 56(a0)
	pa.add.ux x13, a2, zero
	lw a2, 60(a0)
	pa.add.ux x14, a3, zero
	lw a3, 64(a0)
	pa.add.ux x15, a2, zero
	lw a2, 68(a0)
	pa.add.ux x16, a3, zero
	lw a3, 72(a0)
	pa.add.ux x17, a2, zero
	lw a2, 76(a0)
	pa.add.ux x18, a3, zero
	lw a3, 80(a0)
	pa.add.ux x19, a2, zero
	lw a2, 84(a0)
	pa.add.ux x20, a3, zero
	lw a3, 88(a0)
	pa.add.ux x21, a2, zero
	lw a2, 92(a0)
	pa.add.ux x22, a3, zero
	lw a3, 96(a0)
	pa.add.ux x23, a2, zero
	lw a2, 100(a0)
	pa.add.ux x24, a3, zero
	lw a3, 104(a0)
	pa.add.ux x25, a2, zero
	lw a2, 108(a0)
	pa.add.ux x26, a3, zero
	lw a3, 112(a0)
	pa.add.ux x27, a2, zero
	lw a2, 116(a0)
	pa.add.ux x28, a3, zero
	lw a3, 120(a0)
	pa.add.ux x29, a2, zero
	lw a2, 124(a0)
	pa.add.ux x30, a3, zero
	pa.add.ux x31, a2, zero
	csrw pa.user_context, a1
	ret
end debug_wrregs
