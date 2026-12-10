# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
onerror {quit -code 1}
onbreak {
    set status [examine -radix hex /test/io/wdata]
    puts "test status: $status"
    if {$status eq "53534150"} {
        quit -code 0
    }
    quit -code 1
}
run 5ms
puts "ERROR: regression timed out"
quit -code 1
