# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
onerror {quit -code 1}
onbreak {
    puts "gdbstub test status: [examine -radix hex /test/io/wdata]"
    if {[examine -radix hex /test/io/wdata] eq "53534150"} {
        quit -code 0
    }
    quit -code 1
}
run 5ms
puts "ERROR: gdbstub regression timed out"
quit -code 1
