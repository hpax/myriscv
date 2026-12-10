// Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
`timescale 1ns/1ps
`include "myriscv.vh"

module sh_rot_check #(parameter int width = 32) (output bit done = 0);
   logic [$clog2(width)-1:0] cnt;
   logic [width-1:0] d, q, rotated, expected;

   sh_rot #(.width(width)) dut (.cnt(cnt), .d(d), .q(q));
   sh_rotate #(.width(width)) wrapped (.shamt(cnt), .op(SHIFTOP_ROR),
                                     .d(d), .q(rotated));

   initial begin
      for (int pattern = 0; pattern < 64; pattern++) begin
         d = {$urandom, $urandom};
         for (int n = 0; n < width; n++) begin
            cnt = n;
            expected = (d >> n) | (d << ((width - n) % width));
            #1;
            if (q !== expected || rotated !== expected)
              $fatal(1, "width=%0d d=%h cnt=%0d got=%h wrapped=%h expected=%h",
                     width, d, n, q, rotated, expected);
         end
      end
      done = 1;
   end
endmodule

module sh_rot_test;
   wire [3:0] done;
   sh_rot_check #(.width(8))  c8  (.done(done[0]));
   sh_rot_check #(.width(16)) c16 (.done(done[1]));
   sh_rot_check #(.width(32)) c32 (.done(done[2]));
   sh_rot_check #(.width(64)) c64 (.done(done[3]));

   initial begin
      wait (&done);
      $display("PASS: rotator");
      $finish;
   end
endmodule
