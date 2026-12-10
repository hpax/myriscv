// Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
`timescale 1ns/1ps
`include "myriscv.vh"

module regfile_test;
   logic clk = 0, wr = 0;
   regnum_t rs1, rs2, rd;
   logic [31:0] data;
   wire [31:0] out1, out2;
   always #5 clk = ~clk;

   regfile #(.CONTEXTS(8), .REGFILE_CONTEXT_LSB(1)) dut (
      .rst_n(1'b1), .clk(clk), .clken(1'b1), .rs_valid(1'b1),
      .rs1(rs1), .rs2(rs2), .rd(rd), .rd_wren(wr), .rd_wbe(4'hf),
      .rd_data(data), .rs1_data(out1), .rs2_data(out2)
   );

   initial begin
      rs1 = '{c: 2, r: 1};
      rs2 = '{c: 2, r: 9};
      rd = rs1;
      data = 32'h12345678;
      wr = 1;
      @(negedge clk);
      rd = rs2;
      data = 32'h87654321;
      @(negedge clk);
      wr = 0;
      @(negedge clk);
      if (out1 !== 32'h12345678 || out2 !== 32'h87654321)
        $fatal(1, "context-LSB register indices alias");
      rs2 = '{c: 3, r: 1};
      rd = rs2;
      data = 32'ha5a5a5a5;
      wr = 1;
      @(negedge clk);
      wr = 0;
      @(negedge clk);
      if (out1 !== 32'h12345678 || out2 !== 32'ha5a5a5a5)
        $fatal(1, "context-LSB register contexts alias");
      $display("PASS: context-LSB register file");
      $finish;
   end
endmodule
