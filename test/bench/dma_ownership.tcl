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
run 70ns
if {[examine -radix binary /test/cpu/dma_grant] != 1} {
    puts "ERROR: DMA was not granted during first CPU run"
    quit -code 1
}
run 210ns
if {[examine -radix binary /test/cpu/dma_grant] != 1} {
    puts "ERROR: DMA was not granted during second CPU run"
    quit -code 1
}
run 200us
quit -code 1
