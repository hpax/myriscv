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
force /test/cpu/dma_claim 0 0ns, 1 50ns, 0 120ns, 1 250ns, 0 350ns
force /test/mem_posted_busy 0 0ns, 1 40ns, 0 100ns
set owner [find signals -recursive /test/cpu/*mem_is_dbus*]
if {[llength $owner] != 1} {quit -code 1}
force $owner 0
run 70ns
if {[examine -radix binary /test/cpu/dbus/busy] != 1} {
    puts "ERROR: posted memory work is hidden from the CPU"
    quit -code 1
}
if {[examine -radix binary /test/cpu/dma_grant] != 0} {
    puts "ERROR: DMA was granted while memory was busy"
    quit -code 1
}
noforce $owner
run 20ns
if {[examine -radix binary /test/cpu/dma_grant] != 0} {
    puts "ERROR: DMA was granted before posted work completed"
    quit -code 1
}
run 20ns
if {[examine -radix binary /test/cpu/dma_grant] != 1} {
    puts "ERROR: DMA was not granted during first CPU run"
    quit -code 1
}
run 170ns
if {[examine -radix binary /test/cpu/dma_grant] != 1} {
    puts "ERROR: DMA was not granted during second CPU run"
    quit -code 1
}
run 80ns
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
force /test/cpu/dma_claim 1
for {set i 0} {$i < 100} {incr i} {
    run 1ns
    if {[examine -radix binary /test/cpu/dma_grant] == 1} {break}
}
if {[examine -radix binary /test/cpu/dma_grant] != 1 ||
    [examine $state] ne "S_PRE_FILL"} {
    puts "ERROR: DMA was not granted before the fill"
    quit -code 1
}
force /test/cpu/dma_a 0
force /test/cpu/dma_wrq 0
force /test/cpu/dma_valid 1
for {set i 0} {$i < 10} {incr i} {
    run 1ns
    if {[examine -radix binary /test/cpu/dma_ready] == 1} {break}
}
if {[examine -radix binary /test/cpu/dma_ready] != 1 ||
    [examine -radix binary /test/cpu/dma_hit] != 1 ||
    [examine -radix hex /test/cpu/dma_rdata] ne "12345678"} {
    puts "ERROR: DMA did not read the paused victim"
    quit -code 1
}
run 1ns
force /test/cpu/dma_valid 0
force /test/cpu/dma_claim 0
run 3ns
if {[examine -radix binary /test/cpu/dma_grant] != 0} {
    puts "ERROR: DMA ownership was not released"
    quit -code 1
}
set prefill_exercised 1
run 200us
quit -code 1
