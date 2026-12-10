/* Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com> */
#include "../gdbstub.h"
#include "../gdbstub_arch.h"
#include <string.h>
#include <unistd.h>

static uint32_t banks[GDBSTUB_CONTEXTS][32];
static uint32_t csr[4096];
static unsigned char memory[4096];

int gdbstub_read(void *data, size_t size) { return (int)read(0, data, size); }
int gdbstub_write(const void *data, size_t size)
{
    return (int)write(1, data, size > 7 ? 7 : size);
}
void gdbstub_on_entry(void) {}
void gdbstub_on_exit(void) {}

void debug_rdregs(uint32_t r[32], unsigned int c) { memcpy(r, banks[c], 128); }
void debug_wrregs(const uint32_t r[32], unsigned int c) { memcpy(banks[c], r, 128); }
uint32_t gdbstub_read_csr(unsigned int n) { return csr[n]; }
void gdbstub_write_csr(unsigned int n, uint32_t v) { csr[n] = v; }

int gdbstub_read_memory(uint32_t addr, void *data, size_t size)
{
    if (addr < 0x1000 || addr - 0x1000 > sizeof(memory) ||
	size > sizeof(memory) - (addr - 0x1000)) return -1;
    memcpy(data, memory + addr - 0x1000, size);
    return 0;
}

int gdbstub_write_memory(uint32_t addr, const void *data, size_t size)
{
    if (addr < 0x1000 || addr - 0x1000 > sizeof(memory) ||
	size > sizeof(memory) - (addr - 0x1000)) return -1;
    memcpy(memory + addr - 0x1000, data, size);
    return 0;
}
void gdbstub_sync_memory(uint32_t addr, size_t size) { (void)addr; (void)size; }

int main(void)
{
    for (unsigned int c = 0; c < GDBSTUB_CONTEXTS; c++)
	for (unsigned int r = 1; r < 32; r++)
	    banks[c][r] = 0x10000000u + (c << 16) + r;
    for (unsigned int i = 0; i < sizeof(memory); i++) memory[i] = (uint8_t)i;
    csr[0x7b0] = 0xf0000003u | (2u << 21) | (3u << 6);
    csr[0x7b1] = 0x1001;
    for (unsigned int entry = 0; entry < 2; entry++) {
	if (entry) {
	    csr[0x7b0] = (csr[0x7b0] & ~(63u << 6)) | (28u << 6);
	    csr[0x7b1] = 0x1004;
	}
	if (gdbstub_run()) return 1;
    }
    return 0;
}
