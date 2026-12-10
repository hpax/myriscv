# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
OBJS_tests/gdbstub/gdbstub.elf += gdb/gdbstub.o gdb/gdbstub_arch.o \
	gdb/gdbstub_entry.o
tests/gdbstub/gdbstub.elf: gdb/gdbstub.o gdb/gdbstub_arch.o gdb/gdbstub_entry.o
