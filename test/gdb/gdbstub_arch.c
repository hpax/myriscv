/* Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com> */
#include "gdbstub.h"
#include "gdbstub_arch.h"

uint32_t gdbstub_read_csr(unsigned int csr)
{
    uint32_t value = 0;
    switch (csr) {
#define CSR(name, number, writable) \
    case number: __asm__ volatile ("csrr %0, " #number : "=r"(value)); break;
#include "csrs.inc"
#undef CSR
    default: break;
    }
    return value;
}

void gdbstub_write_csr(unsigned int csr, uint32_t value)
{
    switch (csr) {
#define CSR_WRITE_0(number)
#define CSR_WRITE_1(number) \
    case number: __asm__ volatile ("csrw " #number ", %0" :: "r"(value) : "memory"); break;
#define CSR(name, number, writable) CSR_WRITE_##writable(number)
#include "csrs.inc"
#undef CSR
#undef CSR_WRITE_1
#undef CSR_WRITE_0
    default: break;
    }
}

__attribute__((weak))
int gdbstub_read_memory(uint32_t address, void *data, size_t size)
{
    volatile const uint8_t *src = (volatile const uint8_t *)(uintptr_t)address;
    uint8_t *dst = data;
    while (size--)
	*dst++ = *src++;
    return 0;
}

__attribute__((weak))
int gdbstub_write_memory(uint32_t address, const void *data, size_t size)
{
    volatile uint8_t *dst = (volatile uint8_t *)(uintptr_t)address;
    const uint8_t *src = data;
    while (size--)
	*dst++ = *src++;
    return 0;
}

__attribute__((weak))
void gdbstub_sync_memory(uint32_t address, size_t size)
{
    extern void sync_code(const volatile void *, size_t);
    sync_code((const volatile void *)(uintptr_t)address, size);
}
