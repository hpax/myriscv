// Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
`timescale 1ns/1ps
`include "myriscv.vh"

module backend_irq_test;
   bit clk, rst_n;
   bit clken = 1'b1;
   bit [31:0] pending, waitable;
   decoded_insn_t wait_op;
   bus_if #(.writeable(1'b1)) dbus();
   always #5 clk = ~clk;

   assign dbus.ready = 1'b0;
   assign dbus.rdata = 32'b0;
   assign dbus.busy = 1'b0;

   backend #(.NUM_IRQS(31), .WITH_Zkr(1'b0), .WITH_Zmmul(1'b0)) dut (
      .rst_n (rst_n), .clk (clk), .clken (clken),
      .d_op ('0), .f_valid_o (1'b0), .f_rs1 ('0), .f_rs2 ('0),
      .d_irqs (pending), .d_haltreq (1'b0), .irq_intable (32'hfffffffe),
      .irq_waitable (waitable), .d_irqs_clear (),
      .e_valid_i (1'b1), .e_stall (1'b0), .e_op (wait_op),
      .e_valid_o (), .m_kill (), .m_restartpc (),
      .m_restart_mcontext (), .m_restart_retstack (), .e_busy (),
      .d_rs1_e (1'b0), .d_rs1_m (1'b0), .d_rs1_w (1'b0),
      .d_rs2_e (1'b0), .d_rs2_m (1'b0), .d_rs2_w (1'b0),
      .d_valid_o (1'b0), .d_advance (1'b0),
      .dcache_lookup_a (), .dcache_lookup_valid (), .dcache_lookup_hold (),
      .dcache_lookup_cbo (), .dcache_lookup_wrq (),
      .m_valid_i (1'b0), .m_stall (1'b0), .m_op ('0),
      .m_valid_o (), .m_busy (), .m_retired (),
      .ctr_time (64'b0), .ctr_cycle (64'b0), .ctr_instret (64'b0),
      .rng ('0), .rng_full (), .e_dout (), .m_din (),
      .dcache_split_next (), .dbus (dbus)
   );

   task automatic tick;
      @(posedge clk);
      #1;
      @(negedge clk);
   endtask

   initial begin
      wait_op = '{ undead:1'b1, itype:INSN_WAIT, default:'0 };
      force dut.e_src1 = 32'b0;
      force dut.mie = 32'hfffffffe;
      tick();
      assert (dut.irq_wakeup === 32'b0 && dut.e_waiting === 1'b1)
	else $fatal(1, "Reset did not clear the WFI wakeup mask");
      rst_n = 1'b1;
      pending = 32'h80000000;
      waitable = 32'h80000000;
      tick();
      assert (dut.irq_wakeup === 32'h80000000 && !dut.e_waiting)
	else $fatal(1, "Highest IRQ did not wake WFI");
      assert (dut.e_irq && dut.e_irq_vector == 31)
	else $fatal(1, "Highest IRQ was not recognized");

      force dut.e_src1 = 32'h80000000;
      #1;
      assert (dut.e_waiting)
	else $fatal(1, "WFI ignored its source-register IRQ mask");
      force dut.e_src1 = 32'b0;
      waitable = 32'b0;
      tick();
      assert (dut.e_waiting)
	else $fatal(1, "Non-waitable IRQ woke WFI");

      pending = 32'h80000002;
      waitable = 32'hfffffffe;
      clken = 1'b0;
      tick();
      assert (dut.irq_wakeup === 32'b0 && dut.e_waiting)
	else $fatal(1, "Disabled clock enable changed the wakeup mask");
      clken = 1'b1;
      tick();
      assert (!dut.e_waiting && dut.e_irq_vector == 1)
	else $fatal(1, "IRQ priority or WFI wakeup changed");
      rst_n = 1'b0;
      #1;
      assert (dut.irq_wakeup === 32'b0 && !dut.e_irq)
	else $fatal(1, "Reset did not immediately clear active IRQ state");
      rst_n = 1'b1;
      tick();
      assert (!dut.e_waiting && dut.e_irq_vector == 1)
	else $fatal(1, "IRQ state did not recover after reset");
      pending = 32'b0;
      tick();
      assert (dut.e_waiting && !dut.e_irq && dut.e_irq_vector == 0)
	else $fatal(1, "IRQ state was not cleared");
      $display("PASS: backend IRQ and WFI");
      $finish;
   end
endmodule
