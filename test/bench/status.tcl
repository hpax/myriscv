# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
onerror {quit -code 1}
if {![info exists check_split_pause]} {
    set check_split_pause 0
}
set paused_split 0
onbreak {
    set status [examine -radix hex /test/io/wdata]
    puts "test status: $status"
    if {$status eq "53534150" && (!$check_split_pause || $paused_split)} {
        quit -code 0
    }
    quit -code 1
}
if {$check_split_pause} {
    for {set i 0} {$i < 5000} {incr i} {
        run 1ns
        if {!$paused_split &&
            [examine -radix binary /test/cpu/dbus_mem_early] == 1 &&
            [examine -radix binary /test/cpu/backend/ldst/upper_word] == 1} {
            set addr [examine /test/cpu/dbus/a]
            force -freeze /test/clken 0
            run 3ns
            if {[examine /test/cpu/dbus/a] ne $addr ||
                [examine -radix binary /test/cpu/dbus_mem_early] != 1} {
                puts "ERROR: split request changed while clock-disabled"
                quit -code 1
            }
            noforce /test/clken
            set paused_split 1
        }
    }
} else {
    run 5ms
}
puts "ERROR: regression timed out"
quit -code 1
