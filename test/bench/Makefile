# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
#
# Build and run the generic SystemVerilog test bench.

# QUESTA_BIN ?= /opt/altera/bin
# QUESTA_ENV = env -i HOME="$(HOME)" PATH="$(QUESTA_BIN):/usr/bin:/bin"
VLIB       = $(QUESTA_ENV) vlib
VMAP       = $(QUESTA_ENV) vmap
VLOG       = $(QUESTA_ENV) vlog
VSIM       = $(QUESTA_ENV) vsim

RTL_DIR  := ../../rtl
QUARTUS_DIR := ../../quartus
IP_SRCS := $(addprefix $(QUARTUS_DIR)/, \
	altmult18.v altmult14.v altmult18x15x2.v)
RTL_SRCS := $(addprefix $(RTL_DIR)/, \
	riscv.sv types.sv functions.sv busif.sv counter.sv tcm.sv shifter.sv rv32c.sv \
	regfile.sv pipeline.sv myriscv.sv mult.sv ldst.sv fetch.sv \
	backend.sv decode.sv alu.sv rng.sv icache.sv dcache.sv)
BENCH_SRCS := test.sv extmem.sv busif_test.sv dcache_dma_test.sv \
	sh_rot_test.sv counter_test.sv rng_test.sv regfile_test.sv \
	backend_irq_test.sv
WORK      := work
STAMP     := $(WORK)/.build-stamp

.PHONY: all run check-busif check-dcache-dma check-debug check-loadforward check-sh-rot \
	check-counter check-rng check-regfile check-control check-early-alu \
	check-fetch check-backend-irq clean FORCE

all: $(STAMP)

$(RTL_DIR)/params.vh: $(RTL_DIR)/params.sv $(RTL_DIR)/params.pl
	$(MAKE) -C $(RTL_DIR) params.vh

GUI ?= 0

ifeq ($(GUI),1)
VLOGOPT ?= +acc=prn -allowwriteaccess
VSIMOPT ?= -nocollapse -do ../bench/test.tcl
else
VLOGOPT =
VSIMOPT = -c -do "run 200 us; quit -f"
endif

$(STAMP): $(IP_SRCS) $(RTL_SRCS) $(BENCH_SRCS) $(RTL_DIR)/params.vh FORCE
	-$(QUESTA_ENV) vdel -lib $(WORK) -all
	$(VLIB) $(WORK)
	$(VMAP) work $(WORK)
	$(VLOG) -sv $(VLOGOPT) \
		-work work +incdir+$(RTL_DIR) $(IP_SRCS) $(RTL_SRCS) \
		$(BENCH_SRCS)
	touch $@

run: $(STAMP)
	$(VSIM) -t 1ps -L altera_ver -L lpm_ver -L sgate_ver \
		-L altera_mf_ver -L altera_lnsim_ver -L cycloneive_ver \
		-L work test \
		$(if $(TCM_INIT_FILE),+tcm_init=$(TCM_INIT_FILE)) \
		$(if $(MEM_INIT_FILE),+mem_init=$(MEM_INIT_FILE)) \
		$(VSIMOPT)

check-busif: $(STAMP)
	$(VSIM) -c -onfinish exit -L work busif_test \
		-do busif_test.tcl

check-dcache-dma: $(STAMP)
	$(VSIM) -c -onfinish exit -L work dcache_dma_test \
		-do busif_test.tcl

check-sh-rot: $(STAMP)
	$(VSIM) -c -onfinish exit -L work sh_rot_test \
		-do busif_test.tcl

check-counter: $(STAMP)
	$(VSIM) -c -onfinish exit -L work counter_test \
		-do busif_test.tcl

check-rng: $(STAMP)
	$(VSIM) -c -onfinish exit -L work rng_test \
		-do busif_test.tcl
	! grep -Eq '\*\* (Error|Fatal)|Errors: [1-9]' transcript

check-regfile: $(STAMP)
	$(VSIM) -c -onfinish exit -L work regfile_test \
		-do busif_test.tcl

check-backend-irq: $(STAMP)
	$(VSIM) -c -onfinish exit -L altera_mf_ver -L work backend_irq_test \
		-do busif_test.tcl
	! grep -Eq '\*\* (Error|Fatal)|Errors: [1-9]' transcript

check-control: $(STAMP)
	@for test in contexts interrupt memory; do \
	  no_mem=1; lookup=0; forward=0; ack=0; \
	  if test "$$test" = memory; then no_mem=0; lookup=1; fi; \
	  if test "$$test" = contexts; then forward=1; fi; \
	  if test "$$test" = interrupt; then ack=1; fi; \
	  $(VSIM) -t 1ps -c -onfinish stop -voptargs=+acc \
	    -L altera_ver -L lpm_ver -L sgate_ver -L altera_mf_ver \
	    -L altera_lnsim_ver -L cycloneive_ver -L work test \
	    -G/test/cpu/WITH_misa=1 \
	    +tcm_init=$(TEST_DIR)/$$test/$$test.tcm.hex \
	    +mem_init=$(TEST_DIR)/$$test/$$test.mem.hex \
	    -do "set check_no_mem $$no_mem; set check_misa 1; set check_lookup $$lookup; set check_forward $$forward; set check_ack $$ack; do control.tcl" \
	    || exit $$?; \
	done
	@for option in dcache_size_bits TRAP_BADALU EARLY_BYPASS_MUX ALU_EARLY_DECODE; do \
	  $(VSIM) -t 1ps -c -onfinish stop -voptargs=+acc \
	    -L altera_ver -L lpm_ver -L sgate_ver -L altera_mf_ver \
	    -L altera_lnsim_ver -L cycloneive_ver -L work test \
	    -G/test/cpu/$$option=0 -G/test/cpu/WITH_misa=1 \
	    +tcm_init=$(TEST_DIR)/contexts/contexts.tcm.hex \
	    +mem_init=$(TEST_DIR)/contexts/contexts.mem.hex \
	    -do "set check_no_mem 1; set check_misa 1; set check_lookup 0; set check_forward 1; do control.tcl" \
	    || exit $$?; \
	done
	@for bypass in 1 0; do \
	  $(VSIM) -t 1ps -c -onfinish stop -voptargs=+acc \
	    -L altera_ver -L lpm_ver -L sgate_ver -L altera_mf_ver \
	    -L altera_lnsim_ver -L cycloneive_ver -L work test \
	    -G/test/cpu/dcache_size_bits=0 -G/test/cpu/EARLY_BYPASS_MUX=$$bypass \
	    -G/test/cpu/WITH_misa=1 \
	    +tcm_init=$(TEST_DIR)/memory/memory.tcm.hex \
	    +mem_init=$(TEST_DIR)/memory/memory.mem.hex \
	    -do "set check_no_mem 0; set check_misa 1; set check_lookup 0; set max_cycles 3000; do control.tcl" \
	    || exit $$?; \
	done

check-early-alu: $(STAMP)
	@for bypass in 0 1; do \
	  $(VSIM) -t 1ps -c -onfinish stop -voptargs=+acc \
	    -L altera_ver -L lpm_ver -L sgate_ver -L altera_mf_ver \
	    -L altera_lnsim_ver -L cycloneive_ver -L work test \
	    -G/test/cpu/ALU_EARLY_DECODE=1 -G/test/cpu/EARLY_BYPASS_MUX=$$bypass \
	    +tcm_init=$(TEST_DIR)/memory/memory.tcm.hex \
	    +mem_init=$(TEST_DIR)/memory/memory.mem.hex \
	    -do early_alu.tcl || exit $$?; \
	done

check-fetch: $(STAMP)
	$(VSIM) -t 1ps -c -onfinish stop -voptargs=+acc \
	  -L altera_ver -L lpm_ver -L sgate_ver -L altera_mf_ver \
	  -L altera_lnsim_ver -L cycloneive_ver -L work test \
	  +tcm_init=$(TEST_DIR)/memory/memory.tcm.hex \
	  +mem_init=$(TEST_DIR)/memory/memory.mem.hex \
	  -do fetch_stall.tcl

check-debug: $(STAMP)
	@for debug in 0 1; do \
	  for strict in 0 1; do \
	    echo "WITH_debug=$$debug STRICT_UNDEFINED=$$strict"; \
	    $(VSIM) -t 1ps -c -onfinish stop -voptargs=+acc \
	      -L altera_ver -L lpm_ver -L sgate_ver -L altera_mf_ver \
	      -L altera_lnsim_ver -L cycloneive_ver -L work test \
	      -G/test/cpu/WITH_debug=$$debug \
	      -G/test/cpu/STRICT_UNDEFINED=$$strict \
	      -G/test/cpu/DEBUG_PC=128 -G/test/cpu/MTVEC_RESET=512 \
	      +tcm_init=$(TCM_INIT_FILE) +mem_init=$(MEM_INIT_FILE) \
	      -do debug.tcl || exit $$?; \
	  done; \
	done

check-loadforward: $(STAMP)
	@for cache in 0 12; do \
	  for bypass in 0 1; do \
	    for decode in 0 1; do \
	      echo "dcache_size_bits=$$cache EARLY_BYPASS_MUX=$$bypass ALU_EARLY_DECODE=$$decode"; \
	      $(VSIM) -t 1ps -c -onfinish stop -voptargs=+acc \
	        -L altera_ver -L lpm_ver -L sgate_ver -L altera_mf_ver \
	        -L altera_lnsim_ver -L cycloneive_ver -L work test \
	        -G/test/cpu/dcache_size_bits=$$cache \
	        -G/test/cpu/EARLY_BYPASS_MUX=$$bypass \
	        -G/test/cpu/ALU_EARLY_DECODE=$$decode \
	        +tcm_init=$(TCM_INIT_FILE) +mem_init=$(MEM_INIT_FILE) \
	        -do "set check_split_pause $$cache; do status.tcl" || exit $$?; \
	    done; \
	  done; \
	done

clean:
	-$(QUESTA_ENV) vdel -lib $(WORK) -all
	rm -f transcript vsim.wlf

FORCE:
