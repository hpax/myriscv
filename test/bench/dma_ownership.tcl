# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>

onerror {quit -code 1}
onbreak {
    if {[examine -radix hex /test/io/wdata] eq "53534150"} {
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
run 200us
quit -code 1
