# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>

onerror {quit -code 1}
set f /test/cpu/fetch
set paused16 0
set paused32 0
set redirect 0
onbreak {
    if {[examine -radix hex /test/io/wdata] eq "53534150" &&
        $paused16 && $paused32 && $redirect} {
        quit -code 0
    }
    puts "ERROR: fetch regression failed or missed a scenario"
    quit -code 1
}

run 1ps
for {set i 0} {$i < 100000} {incr i} {
    if {[examine -radix binary $f/br_take] == 1 &&
        [examine -radix binary $f/f2_advance] == 1} {
        set redirect 1
    }
    set is16 [examine -radix binary $f/f2_is_16]
    set pc [examine -radix hex $f/f2_pc]
    if {[examine -radix binary /test/rst_n] == 1 &&
        [examine -radix binary $f/restart] == 0 &&
        [examine -radix binary $f/d_valid_i] == 1 &&
        [examine -radix binary $f/f_stalled] == 0 &&
        [examine -radix binary $f/pref_valid] == 1 &&
        [examine -radix binary $f/f2_have_data] == 1 &&
        [scan $pc %x pc_value] == 1 && ($pc_value & 2) &&
        (($is16 == 1 && !$paused16) || ($is16 == 0 && !$paused32))} {
        set state {}
        foreach signal {ibus_a_q f2_pc pref_valid pref_16 d_pc d_insn} {
            lappend state [examine -radix hex $f/$signal]
        }
        force -freeze $f/f_stall 1
        run 3ns
        set after {}
        foreach signal {ibus_a_q f2_pc pref_valid pref_16 d_pc d_insn} {
            lappend after [examine -radix hex $f/$signal]
        }
        if {$state ne $after} {
            puts "ERROR: fetch state changed during a stall"
            quit -code 1
        }
        noforce $f/f_stall
        if {$is16 == 1} {
            set paused16 1
        } else {
            set paused32 1
        }
    }
    run 1ns
}
puts "ERROR: fetch regression timed out"
quit -code 1
