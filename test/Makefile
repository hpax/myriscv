# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
#!/usr/bin/make -R -r

WHERE  := $(abspath ../tools/llvm)
CROSS  := $(WHERE)/bin/

AS	= $(CROSS)as
LD	= $(CROSS)ld.lld
CC	= $(CROSS)clang
AR	= $(CROSS)llvm-ar
OBJCOPY	= $(CROSS)llvm-objcopy
PERL    = perl
HEXDUMP	= hexdump

include ../tools/riscv-opts.mk

CFLAGS  = $(riscv_flags) -B '$(WHERE)' \
	-static -nostdlib -I./include -I../include
SFLAGS  = $(CFLAGS)
LDFLAGS	= $(CFLAGS) -fuse-ld='$(LD)' -Wl,-T,test.ld -Wl,-Map=$*.map \
	-Wl,--gc-sections -Wl,--relax -Wl,--relax-gp

TESTDIRS = $(wildcard tests/*)
TESTS    = $(foreach d,$(TESTDIRS),$(d)/$(notdir $(d)).elf)
TESTNAMES = $(notdir $(TESTDIRS))
gendeps = -MD -MF $(@D)/.$(@F).d -MT $@

TESTHEX  = $(TESTS:.elf=.tcm.hex) $(TESTS:.elf=.mem.hex)
BENCH    = bench

tcm_start  := 0
tcm_size   := 16384
mem_start  := 0x40000000

.SECONDARY:

.PHONY: all tests bench run check-debug check-control check-early-alu check-loadforward \
	check-fetch check-gdbstub \
	run-dma-ownership run-dma-no-ram \
	$(TESTNAMES) $(addprefix run-,$(TESTNAMES))

LIB = lib/libtest.a
LIBCSRC = $(wildcard lib/*.c)
LIBSSRC = $(wildcard lib/*.S)
LIBOBJS = $(LIBCSRC:.c=.o) $(LIBSSRC:.S=.o)

all: tests

tests: $(TESTHEX)

bench:
	$(MAKE) -C $(BENCH)

run: $(addprefix run-,$(TESTNAMES))

check-debug: debug
	$(MAKE) -C $(BENCH) check-debug \
		TCM_INIT_FILE=$(abspath tests/debug/debug.tcm.hex) \
		MEM_INIT_FILE=$(abspath tests/debug/debug.mem.hex)

check-control: contexts interrupt memory
	$(MAKE) -C $(BENCH) check-control TEST_DIR=$(abspath tests)

check-early-alu: memory
	$(MAKE) -C $(BENCH) check-early-alu TEST_DIR=$(abspath tests)

check-fetch: memory
	$(MAKE) -C $(BENCH) check-fetch TEST_DIR=$(abspath tests)

check-loadforward: loadforward
	$(MAKE) -C $(BENCH) check-loadforward \
		TCM_INIT_FILE=$(abspath tests/loadforward/loadforward.tcm.hex) \
		MEM_INIT_FILE=$(abspath tests/loadforward/loadforward.mem.hex)

check-gdbstub: gdbstub
	$(MAKE) -C gdb check
	$(MAKE) -C $(BENCH) run \
		TCM_INIT_FILE=$(abspath tests/gdbstub/gdbstub.tcm.hex) \
		MEM_INIT_FILE=$(abspath tests/gdbstub/gdbstub.mem.hex) \
		VSIMOPT='-c -onfinish stop -voptargs=+acc \
			-G/test/cpu/WITH_debug=1 -G/test/cpu/DEBUG_PC=128 \
			-do gdbstub.tcl'

run-dma-ownership: memory
	$(MAKE) -C $(BENCH) run TEST=memory \
		TCM_INIT_FILE=$(abspath tests/memory/memory.tcm.hex) \
		MEM_INIT_FILE=$(abspath tests/memory/memory.mem.hex) \
		VSIMOPT='-c -onfinish stop -voptargs=+acc \
			-G/test/cpu/WITH_DMA_SNOOP=1 -do dma_ownership.tcl'

run-dma-no-ram:
	$(MAKE) -C $(BENCH) run \
		VSIMOPT='-c -onfinish stop -voptargs=+acc \
			-G/test/cpu/ram_size_bits=0 \
			-G/test/cpu/WITH_DMA_SNOOP=1 -do dma_no_ram.tcl'

define test-rule
$(1): tests/$(1)/$(1).tcm.hex tests/$(1)/$(1).mem.hex

run-$(1): $(1)
	$(MAKE) -C $(BENCH) run TEST=$(1) \
		TCM_INIT_FILE=$(abspath tests/$(1)/$(1).tcm.hex) \
		MEM_INIT_FILE=$(abspath tests/$(1)/$(1).mem.hex) \
	| tee tests/$(1)/$(1).log
endef

$(foreach test,$(TESTNAMES),$(eval $(call test-rule,$(test))))

%.hex: %.bin
	$(HEXDUMP) -v -e '"" 8/4 "%08x " "\n"' $< > $@

%.tcm.bin: %.elf
	$(OBJCOPY) -O binary -R '.dram.*' $< $@

%.mem.bin: %.elf
	$(OBJCOPY) -O binary -j '.dram.*' $< $@

$(LIB): $(LIBOBJS)
	rm -f $@
	$(AR) rs $@ $^

%.elf: test.ld $(LIB)
	$(CC) $(LDFLAGS) $(LDFLAGS_$@) -o $@ $(OBJS_$@) $(LIB)

.PHONY: geninclude
geninclude:
	$(MAKE) -C ../include

%.o: %.S | geninclude
	$(CC) $(SFLAGS) $(SFLAGS_$<) $(gendeps) -c -o $@ $<

%.s: %.S | geninclude
	$(CC) $(SFLAGS) $(SFLAGS_$<) $(gendeps) -E -o $@ $<

%.o: %.c | geninclude
	$(CC) $(CFLAGS) $(CFLAGS_$<) $(gendeps) -c -o $@ $<

%.s: %.c | geninclude
	$(CC) $(CFLAGS) $(CFLAGS_$<) $(gendeps) -S -o $@ $<

%.i: %.c | geninclude
	$(CC) $(SFLAGS) $(SFLAGS_$<) $(gendeps) -E -o $@ $<

clean:
	find . $(patsubst %,-name '*%' -o,.hex .bin .elf .o .s .d .a .d) -false \
		| xargs -rt rm -f
	$(MAKE) -C $(BENCH) clean

CFLAGS_lib/utoa.c += -fno-unroll-loops
CFLAGS_tests/ctest/print.c += -fno-unroll-loops
CFLAGS_gdb/gdbstub.c += -ffreestanding

tests.d: $(TESTDIRS)
	( for d in $(TESTDIRS); do \
		e="$$d/$$(basename $$d).elf" ; \
		echo -n "OBJS_$$e =" ; \
		for s in "$$d"/*.[Sc]; do \
			echo -n " $${s/%.?/.o}" ; \
		done ; \
		echo '' ; \
		echo "$$e: \$$(OBJS_$$e)" ; \
	  done ) > $@

-include tests.d
-include */.*.d
-include tests/*/*.mk
-include tests/*/.*.d
