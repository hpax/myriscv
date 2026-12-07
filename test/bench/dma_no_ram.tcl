# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>

onerror {quit -code 1}
run 12ns
force /test/dma_valid 1
run 1ns
if {[examine -radix binary /test/dma/ready] != 1 ||
    [examine -radix binary /test/dma/hit] != 0} {
    puts "ERROR: no-RAM DMA did not return a registered miss"
    quit -code 1
}
run 1ns
force /test/dma_valid 0
run 2ns
if {[examine -radix binary /test/dma/ready] != 0} {
    puts "ERROR: no-RAM DMA response did not retire"
    quit -code 1
}
puts "PASS: no-RAM DMA probe"
quit -code 0
