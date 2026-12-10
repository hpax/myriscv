/* Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com> */
#ifndef MYRISCV_GDBSTUB_H
#define MYRISCV_GDBSTUB_H

#include <stddef.h>
#include <stdint.h>

/* Must match the instantiated core, not necessarily rtl/params.sv. */
#ifndef GDBSTUB_CONTEXTS
#define GDBSTUB_CONTEXTS 8
#endif

#define GDBSTUB_DEBUG_CONTEXT 1

/*
 * Return the number of bytes transferred, or <= 0 on transport failure.
 * Short transfers are allowed. Reads should block until data is available.
 */
int gdbstub_read(void *data, size_t size);
int gdbstub_write(const void *data, size_t size);
void gdbstub_on_entry(void);
void gdbstub_on_exit(void);

/*
 * Return zero on success, nonzero if inaccessible. A failed write must not
 * modify the requested chunk.
 */
int gdbstub_read_memory(uint32_t address, void *data, size_t size);
int gdbstub_write_memory(uint32_t address, const void *data, size_t size);
void gdbstub_sync_memory(uint32_t address, size_t size);

/*
 * Called in the dedicated debug context. Returns zero when the client
 * resumes or detaches, -1 if the transport fails. The caller executes DRET
 * only after a successful return.
 */
int gdbstub_run(void);

/* Optional vector implementation; see README.md. */
void gdbstub_vector(void);

#endif
