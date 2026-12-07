# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>

onerror {quit -code 1}
set prefill_exercised 0
onbreak {
    if {[examine -radix hex /test/io/wdata] eq "53534150" &&
        $prefill_exercised} {
        quit -code 0
    } else {
        quit -code 1
    }
}
force /test/dma_prepare 0 0ns, 1 50ns
force /test/mem_posted_busy 0 0ns, 1 40ns
set owner [find signals -recursive /test/cpu/*mem_is_dbus*]
if {[llength $owner] != 1} {quit -code 1}
force $owner 0
run 70ns
if {[examine -radix binary /test/cpu/dbus/busy] != 1} {
    puts "ERROR: posted memory work is hidden from the CPU"
    quit -code 1
}
noforce $owner
force /test/dma_valid 1
for {set i 0} {$i < 100} {incr i} {
    run 1ns
    if {[examine -radix binary /test/dma/ready] == 1} {break}
}
if {[examine -radix binary /test/dma/ready] != 1} {
    puts "ERROR: DMA probe waited for unrelated posted memory work"
    quit -code 1
}
run 1ns
force /test/dma_valid 0
force /test/dma_prepare 0
force /test/mem_posted_busy 0
run 5ns

set state [find signals -recursive /test/cpu/*/state]
set pending [find signals -recursive /test/cpu/*/pending]
set victim [find signals -recursive /test/cpu/*/pending_evict_data]
if {[llength $state] != 1 || [llength $pending] != 1 ||
    [llength $victim] != 1} {quit -code 1}
set found 0
for {set i 0} {$i < 2000} {incr i} {
    run 1ns
    if {[examine $state] eq "S_WRITEBACK" &&
        [examine $pending] eq "P_MISS" &&
        [examine -radix hex $victim] eq "12345678"} {
        set found 1
        break
    }
}
if {!$found} {
    puts "ERROR: no dirty cache miss"
    quit -code 1
}
force /test/dma_prepare 1
force /test/dma_a 0
force /test/dma_wrq 0
force /test/dma_valid 1
for {set i 0} {$i < 100} {incr i} {
    run 1ns
    if {[examine -radix binary /test/dma/ready] == 1} {break}
}
if {[examine -radix binary /test/dma/ready] != 1 ||
    [examine $state] ne "S_PRE_FILL" ||
    [examine -radix binary /test/dma/hit] != 1 ||
    [examine -radix hex /test/dma/rdata] ne "12345678"} {
    puts "ERROR: DMA did not read the paused victim"
    quit -code 1
}
run 1ns
force /test/dma_valid 0
force /test/dma_prepare 0
set prefill_exercised 1
run 200us
quit -code 1
