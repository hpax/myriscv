# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
CC ?= cc
CFLAGS ?= -O2 -Wall -Wextra -Werror
PYTHON ?= python3

.PHONY: check check-clients
check: build/mock
	$(PYTHON) tests/protocol.py ./build/mock

LLDB ?= /opt/riscv/my/bin/lldb
ELF ?= ../tests/gdbstub/gdbstub.elf
check-clients: build/mock
	$(PYTHON) tests/clients.py ./build/mock $(ELF) $(LLDB)

build/mock: gdbstub.c gdbstub.h gdbstub_arch.h csrs.inc tests/mock.c
	mkdir -p build
	$(CC) $(CFLAGS) -std=c11 -o $@ gdbstub.c tests/mock.c
