# Tuple name
riscv_tuple	:= riscv32-myriscv-elf

# Extra flags during tools build
# -menable-experimental-extensions needed for the Zilx extension
riscv_target_flags :=	-target $(riscv_tuple) -mcpu=myriscv \
			-menable-experimental-extensions \
			-mno-strict-align \
			-O2 -glldb \
			-ftls-model=local-exec \
			-fno-math-errno -fno-trapping-math \
			-ffine-grained-bitfield-accesses \
			-fno-pic -fno-pie \
			-fshort-enums -fshort-wchar \
			-ffunction-sections -fdata-sections \
			-fno-exceptions \
			-falign-functions=4 -fpreferred-function-alignment=4 \
			-falign-loops=4 \
			-fno-unroll-loops \
			-fdirect-access-external-data

# Additional flags during application build
riscv_flags := $(riscv_target_flags) \
		-fwrapv -fno-strict-aliasing
