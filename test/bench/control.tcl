# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>

onerror {quit -code 1}
set paused 0
set saw_lookup 0
set paused_cache 0
set paused_forward 0
set forward_rs1 0
set forward_rs2 0
set ack_index 0
set expected_acks {00000002 00000008 00000010 00000008 80000018}
if {![info exists check_ack]} {
    set check_ack 0
}
if {![info exists check_forward]} {
    set check_forward 0
}
if {![info exists max_cycles]} {
    set max_cycles 100000
}
if {$check_misa} {
    run 1ps
    if {[examine -radix hex /test/cpu/backend/csrval_misa] ne "40000106"} {
        puts "ERROR: incorrect misa value"
        quit -code 1
    }
}
onbreak {
    if {$check_ack && $ack_index != [llength $expected_acks]} {
        puts "ERROR: saw $ack_index of [llength $expected_acks] IRQ acknowledgements"
        quit -code 1
    }
    if {[examine -radix hex /test/io/wdata] eq "53534150" && $paused &&
        (!$check_lookup || ($saw_lookup && $paused_cache)) &&
        (!$check_forward || ($paused_forward && $forward_rs1 && $forward_rs2))} {
        quit -code 0
    } else {
        quit -code 1
    }
}
for {set i 0} {$i < $max_cycles} {incr i} {
    run 1ns
    if {$check_ack} {
        set ack [examine -radix hex /test/intack]
        if {$ack ne "00000000"} {
            if {$ack_index >= [llength $expected_acks] ||
                $ack ne [lindex $expected_acks $ack_index]} {
                puts "ERROR: unexpected IRQ acknowledgement $ack at index $ack_index"
                quit -code 1
            }
            incr ack_index
        }
    }
    if {$check_no_mem && [examine -radix binary /test/mem/valid] == 1} {
        puts "ERROR: non-RAM program issued an external-memory request"
        quit -code 1
    }
    if {$check_lookup &&
        [examine -radix binary /test/cpu/dcache_lookup_valid] == 1} {
        set addr [examine -radix hex /test/cpu/dcache_lookup_a]
        if {[scan $addr %x address] == 1 &&
            $address >= 0x40000000 && $address < 0x80000000} {
            set saw_lookup 1
        }
    }
    if {!$paused &&
        [examine -radix binary /test/cpu/backend/e_valid_i] == 1 &&
        [examine -radix binary /test/cpu/backend/e_pc_ok] == 1 &&
        [examine -radix binary /test/cpu/backend/e_stall] == 0} {
        set pc [examine /test/cpu/backend/e_pc]
        set src1 [examine /test/cpu/backend/e_src1]
        set src2 [examine /test/cpu/backend/e_src2]
        force -freeze /test/clken 0
        run 3ns
        if {[examine /test/cpu/backend/e_pc] ne $pc ||
            [examine /test/cpu/backend/e_src1] ne $src1 ||
            [examine /test/cpu/backend/e_src2] ne $src2} {
            puts "ERROR: execute state changed while clken was low"
            quit -code 1
        }
        noforce /test/clken
        set paused 1
    }
    if {$check_forward &&
        [examine -radix binary /test/cpu/d_stall] == 1} {
        if {[examine -radix binary /test/cpu/d_rs1_w] == 1} {
            set forward_rs1 1
        }
        if {[examine -radix binary /test/cpu/d_rs2_w] == 1} {
            set forward_rs2 1
        }
        if {!$paused_forward && ($forward_rs1 || $forward_rs2)} {
            force -freeze /test/clken 0
            run 3ns
            noforce /test/clken
            set paused_forward 1
        }
    }
    if {$check_lookup && !$paused_cache && $paused &&
        [examine -radix binary /test/cpu/dbus_mem/valid] == 1 &&
        [examine -radix binary /test/cpu/dcache_lookup_valid] == 1} {
        force -freeze /test/clken 0
        run 3ns
        noforce /test/clken
        set paused_cache 1
    }
}
puts "ERROR: control regression timed out"
quit -code 1
