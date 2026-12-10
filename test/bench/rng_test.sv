// Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
`timescale 1ns/1ps
`include "myriscv.vh"

module rng_test;
   logic clk = 0, rst_n = 0, rstb = 0;
   rng_bus_t rng = '0;
   wire full, full1;
   wire [31:0] data, data1;
   always #5 clk = ~clk;

   rng_zkr dut (.rst_n(rst_n), .clk(clk), .clken(1'b1),
                .rng(rng), .rng_full(full), .rdata(data), .rstb(rstb));
   rng_zkr #(.Zkr_bits(1)) one_bit (
      .rst_n(rst_n), .clk(clk), .clken(1'b1),
      .rng(rng), .rng_full(full1), .rdata(data1), .rstb(rstb)
   );

   initial begin
      repeat (2) @(negedge clk);
      rst_n = 1;
      repeat (2) @(negedge clk);
      if (full || data[31:30] !== 2'b01 || data[15:0] !== 0)
        $fatal(1, "reset must require fresh entropy");

      rng.incr = 1;
      rng.stb = 1;
      rng.data = 1;
      repeat (16) @(negedge clk);
      rng.incr = 0;
      rng.stb = 0;
      @(negedge clk);
      if (!full || data[31:30] !== 2'b10)
        $fatal(1, "full entropy pool was not reported");
      if (!full1 || data1[31:30] !== 2'b10 || $isunknown(data1[0]))
        $fatal(1, "one-bit entropy pool failed: full=%b data=%h", full1, data1);

      rstb = 1;
      @(negedge clk);
      if (full || data[31:30] !== 2'b01 || data[15:0] !== 0)
        $fatal(1, "seed remains available after consumption");
      rstb = 0;
      rng.incr = 1;
      repeat (15) @(negedge clk);
      if (full)
        $fatal(1, "pool filled before receiving enough entropy");
      @(negedge clk);
      rng.incr = 0;
      @(negedge clk);
      if (!full || data[31:30] !== 2'b10)
        $fatal(1, "pool did not refill");
      $display("PASS: entropy pool");
      $finish;
   end
endmodule
