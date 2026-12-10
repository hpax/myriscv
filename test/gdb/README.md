# MyRISCV remote debug stub

Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>

The stub implements a single-threaded, little-endian RV32 GDB remote serial
protocol target. GDB and LLDB can discover the register layout through
`target.xml`; LLDB can also use `qRegisterInfo`.

The host protocol, LLDB and GDB client, and full-core simulation tests pass.
The stub has not been validated on hardware.

## Integration

Compile `gdbstub.c` and `gdbstub_arch.c`, and link `test/lib/ureg.S` and
`test/lib/sync_code.S`, or supply an equivalent `gdbstub_sync_memory()`.
Use freestanding C compilation. Define `GDBSTUB_CONTEXTS` to the actual number
of contexts instantiated in the CPU, not merely the defaults in the generated
headers. The current stub requires `WITH_debug` and `WITH_debug_context`, with
dedicated debug context 1. It neither exports nor saves that context.
Configurations that share the debug and interrupted contexts need a different,
system-specific entry and register-preservation mechanism.

Implement these hooks:

* `gdbstub_read()` and `gdbstub_write()` transfer bytes, return a positive
  byte count on success, or zero/negative on failure. Short transfers are
  supported; reads should block waiting for input.
* `gdbstub_on_entry()` and `gdbstub_on_exit()` run on every stub invocation.
  The former may acknowledge external `haltreq` logic. The latter is called
  both on resume/detach and on a transport error.
* Override `gdbstub_read_memory()` and `gdbstub_write_memory()` to validate
  target ranges and return nonzero for inaccessible memory. A failed write
  must not modify the requested chunk. Multi-chunk writes can still partially
  complete before a later chunk fails.
* Override `gdbstub_sync_memory()` when necessary to make changed code visible
  to instruction fetch. The default calls `sync_code`, whose CBO and `fence.i`
  instructions, address assumptions, and memory map must match the system.

The weak default memory hooks directly dereference the address: they do not
catch bus faults, prevent MMIO side effects, or protect the stub's own memory.
An integrator must impose the appropriate access policy. Writes that overlap
an active software breakpoint are rejected. Breakpoints require writable
executable memory and the appropriate `dcsr.ebreakm`/`ebreaku` setting.

Provide a debug entry at `DEBUG_PC` that sets up a safe stack and runtime
registers, calls `gdbstub_run()`, and executes `dret` only after a zero return.
On a transport error, remain in debug mode and decide how to recover.
`gdbstub_entry.S` is an optional wrapper implementing this policy by retrying;
it uses `__global_pointer$`, `__tdata_start`, and a 4096-byte stack in
`.bss.hot.gdbstub` (`GDBSTUB_STACK_SIZE` overrides the size). The linker must
place and reserve that section appropriately. Initialize the stub's static
data and BSS before the first debug entry. The full-core test has also passed
with the debug stack placed in external RAM.

The stub is active only in debug mode. To interrupt a running target, the
transport or platform must assert `haltreq`; clear or acknowledge it on entry.
The host cannot interrupt a running target through this function alone.

## Registers and protocol

The core registers `x0`-`x31` and `pc` refer to the context identified by
`dcsr.context`. Additional registers `ctxN_x0`-`ctxN_x31` expose every
configured context except the dedicated debug context. The CSR list is in
`csrs.inc`; unsupported optional CSRs have the behavior of the instantiated
core. The entropy-consuming `seed` CSR is intentionally omitted. CSR writes
are subject to hardware write masks and side effects.

`pc` is `dpc` with bit 0 cleared. Reading `dpc` itself retains the bit that
records a synchronous trap's instruction length; writing `pc` clears it.
Changing `dcsr.context` changes which bank is represented by the core
registers. The register file is snapshotted on entry and modified banks are
written back before leaving the stub.

Supported operations include register and memory access, continue,
single-step, detach, software breakpoints, XML discovery, and ACK/no-ACK
mode. There are no hardware breakpoints, watchpoints, multiprocess support,
or asynchronous transport polling while the target runs.

For example, after the platform connects the transport to a TCP bridge:

```
lldb path/to/firmware.elf
(lldb) gdb-remote 127.0.0.1:1234
(lldb) register read pc x10 ctx0_x5 dcsr
```

`make -C test/gdb check` runs the host-side protocol regression.
`make -C test/gdb check-clients` additionally exercises LLDB and GDB against
the host mock; set `LLDB` and `ELF` if their default paths are unsuitable.
`make -C test check-gdbstub` runs the full-core integration regression.
