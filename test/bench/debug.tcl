# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>

onerror {quit -code 1}
set check_reservation [examine -radix binary /test/cpu/WITH_debug]
set saw_reservation 0
set check_clear 0
onbreak {
    if {[examine -radix hex /test/io/wdata] eq "53534150" &&
        (!$check_reservation || $saw_reservation)} {
        quit -code 0
    } else {
        quit -code 1
    }
}
for {set i 0} {$i < 100000} {incr i} {
    run 1ns
    if {$check_clear} {
        if {[examine -radix binary /test/cpu/backend/lrsc_resv] != 0} {
            puts "ERROR: debug entry did not clear the LR/SC reservation"
            quit -code 1
        }
        set saw_reservation 1
        set check_clear 0
    }
    if {[examine -radix binary /test/cpu/backend/m_dentry] == 1 &&
        [examine -radix binary /test/cpu/backend/lrsc_resv] == 1} {
        set check_clear 1
    }
}
puts "ERROR: debug test timed out"
quit -code 1
