# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>

onerror {quit -code 1}
set cpu /test/cpu/backend
set saw_empty_stall 0
set saw_busy 0
set saw_pause 0
onbreak {
    if {[examine -radix hex /test/io/wdata] eq "53534150" &&
        $saw_empty_stall && $saw_busy && $saw_pause} {
        quit -code 0
    }
    puts "ERROR: early ALU regression failed or missed a scenario"
    quit -code 1
}

run 1ps
for {set i 0} {$i < 100000} {incr i} {
    set valid [examine -radix binary $cpu/e_valid_i]
    set stall [examine -radix binary $cpu/e_stall]
    set hold [examine -radix binary $cpu/d_src_hold]
    set dctl [examine -radix hex $cpu/alu_decode_early/d_aluctl]
    set ectl [examine -radix hex $cpu/e_aluctl]
    set reset [examine -radix binary /test/rst_n]
    set injected ""

    if {$reset == 1 && $valid == 1 && $stall == 0 &&
        $dctl ne $ectl} {
        if {!$saw_busy} {
            force -freeze $cpu/e_busy 1
            set injected busy
            set hold 1
        } elseif {!$saw_pause} {
            force -freeze /test/clken 0
            set injected pause
        }
    }

    if {$reset == 1 && $valid == 0 && $stall == 1 &&
        [examine -radix binary /test/cpu/d_valid_o] == 1 &&
        $dctl ne $ectl} {
        set saw_empty_stall 1
    }

    run 1ns
    if {$reset == 1} {
        if {$hold == 1 || $injected eq "pause"} {
            set expected $ectl
        } else {
            set expected $dctl
        }
        if {[examine -radix hex $cpu/e_aluctl] ne $expected} {
            puts "ERROR: early ALU control did not follow execute state"
            quit -code 1
        }
    }
    if {$injected eq "busy"} {
        noforce $cpu/e_busy
        set saw_busy 1
    } elseif {$injected eq "pause"} {
        noforce /test/clken
        set saw_pause 1
    }
}
puts "ERROR: early ALU regression timed out"
quit -code 1
