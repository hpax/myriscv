// Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
`timescale 1ns/1ps

module counter_test;
   logic clk = 0, rst_n = 1, clken = 0, clear = 0;
   logic [7:0] clearval = 0;
   wire [7:0] ctr, zero_ctr, signed_ctr;

   always #5 clk = ~clk;

   counter #(.o_bits(8), .c_bits(3), .resetval(8'h05)) dut (
      .rst_n(rst_n), .clk(clk), .clken(clken), .count(1'b1),
      .clear(clear), .clearval(clearval), .ctr(ctr)
   );
   counter #(.o_bits(8), .c_bits(0), .resetval(8'hff)) zero_width (
      .rst_n(rst_n), .clk(clk), .clken(clken), .count(1'b1),
      .clear(clear), .clearval(clearval), .ctr(zero_ctr)
   );
   counter #(.o_bits(8), .c_bits(3), .sext(1), .resetval(8'h05)) signed_width (
      .rst_n(rst_n), .clk(clk), .clken(clken), .count(1'b1),
      .clear(clear), .clearval(clearval), .ctr(signed_ctr)
   );

   initial begin
      #1;
      if (ctr !== 8'h05 || zero_ctr !== 8'h00 || signed_ctr !== 8'hfd)
        $fatal(1, "incorrect counter initial values");
      clken = 1;
      @(posedge clk);
      #1;
      if (ctr !== 8'h06 || zero_ctr !== 8'h00 || signed_ctr !== 8'hfe)
        $fatal(1, "incorrect counter increment");
      @(negedge clk);
      rst_n = 0;
      #1;
      if (ctr !== 8'h05 || zero_ctr !== 8'h00 || signed_ctr !== 8'hfd)
        $fatal(1, "incorrect asynchronous reset");
      @(negedge clk);
      rst_n = 1;
      clear = 1;
      clearval = 8'hf9;
      @(posedge clk);
      #1;
      if (ctr !== 8'h01 || zero_ctr !== 8'h00 || signed_ctr !== 8'h01)
        $fatal(1, "incorrect masked counter clear");
      $display("PASS: counter initialization");
      $finish;
   end
endmodule
