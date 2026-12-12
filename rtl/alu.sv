//
// ALU operations
//
// Standard extensions: Zba Zbb Zbs Zicond
// WITH_extensions enables some additional features:
//	pa.sh[123]sub	- same opcodes as sh[123]add but with funct7[5] = 1
//	pa.cpopz, pa.cto, pa.clo
//                      - count the inverse; opcodes imm[4] = 1
//			  -> only available if BITCNT_SEPARATE = 0
//
// Note: M/Zmmul is done separately due to timing.
//

`include "myriscv.vh"

module alu_decode #(`CONFIG)
(
    input  decoded_insn_t op,
    output aluctl_t ctl
    );

   always_comb
     begin
	logic [6:0] funct7;
	logic [6:0] funca7;
	logic [2:0] funct3;
	insn_type_t itype;

	itype	  = op.itype;
	funct3	  = op.funct3;

	funct7	  = op.funct7;
	if (!op.rs2_valid && funct3[1:0] != 2'b01) begin
	   // Immediate forms of ALU and XALU instructions
	   funct7 = 7'b0;	// Immediate form
	end

	ctl	  = 'bx;
	ctl.unit  = ALUSRC_ERR;
	ctl.shadd = 2'b00; // No preshift
	ctl.cond  = cond_t'(op.funct3);
	ctl.bcop  = {op.rs2.r[4], op.rs2.r[1:0]};
	ctl.cinv  = 1'b0;
	ctl.zsrc1 = 1'b0;

	unique case (itype)
	  INSN_BR, INSN_TRAP: begin
	     // A branch or conditional trap is an SET as far as the ALU is
	     // concerned...
	     ctl.unit   = ALUSRC_SET;
	  end

	  INSN_ALU: begin
	     unique casez ({funct7, funct3})
	       { 7'b000_0001, 3'b??? }: begin
		  // MUL/DIV instructions (to guard against collisions)
	       end
	       { 7'b0?0_0000, ALU_ADD }: begin
		  ctl.unit = ALUSRC_ADD;
		  ctl.invert = funct7[5];
	       end
	       { 7'b0?1_0000, 3'b??0 }: begin // shXadd, pa.shXsub
		  if (WITH_Zba && (WITH_Xpabshsub || !funct7[5])) begin
		     ctl.unit	= ALUSRC_ADD;
		     ctl.shadd	= funct3[2:1];
		     ctl.invert = funct7[5];
		  end
	       end
	       { 7'b?00_0000, ALU_SLL }: begin
		  if (WITH_Xpabshone || !funct7[6]) begin
		     ctl.unit	      = ALUSRC_SHIFT;
		     ctl.shiftop      = SHIFTOP_SLL;
		     ctl.shiftop.sxor = funct7[6];
		     end
	       end
	       { 7'b001_0100, ALU_SLL },
		 { 7'b01?_0100, ALU_SLL }: begin // BSET, BCLR, BINV
		    ctl.unit	     = ALUSRC_SHIFT;
		    ctl.shiftop      = SHIFTOP_BINV;
		    ctl.shiftop.sand = op.funct7[5:4] == 2'b11; // BINV
		    ctl.shiftop.sxor = op.funct7[4];	     // Not BCLR
		 end
	       { 7'b011_0000, ALU_SLL }: begin
		  unique casez ({!op.rs2_valid, op.rs2.r})
		    6'b1_?00??: begin // CTZ, CLZ, CPOP (+inverses)
		       if (WITH_bitcnt &&
			   (!STRICT_UNDEFINED || op.rs2.r[1:0] != 2'b11))
			 if (WITH_Xpabcinv || !op.rs2.r[4])
			   ctl.unit = ALUSRC_BITCNT;
		    end
		    6'b1_0010?: begin	// SEXT.B/H
		       ctl.unit    = ALUSRC_SHIFT;
		       ctl.shiftop = op.rs2.r[0] ? SHIFTOP_SEXTH : SHIFTOP_SEXTB;
		    end
		    6'b0_?????: begin
		       ctl.unit = ALUSRC_SHIFT;
		       ctl.shiftop = SHIFTOP_ROL;
		    end
		    default: begin
		       // Invalid
		    end
		  endcase // unique casez ({!op.rs2_valid, op.rs2.r})
	       end // case: { 7'b011_0000, ALU_SLL }

	       { 7'b??0_0000, ALU_SRL }: begin
		  if (WITH_Xpabshone || !funct7[6]) begin
		     ctl.unit	      = ALUSRC_SHIFT;
		     ctl.shiftop      = SHIFTOP_SRA;
		     ctl.shiftop.sand = funct7[5];
		     ctl.shiftop.sxor = funct7[6] & WITH_Xpabshone;
		  end
	       end
	       { 7'b001_0100, ALU_SRL }: begin
		  unique casez ({~op.rs2_valid, op.rs2.r})
		    6'b1_00111: begin // ORC.B
		       // In the future, rs2 might be a control mask for a more
		       // advanced combination instruction
		       ctl.unit = ALUSRC_ORC;
		    end
		    default: begin
		       // Invalid
		    end
		  endcase
	       end
	       { 7'b010_0100, ALU_SRL }: begin
		  ctl.unit    = ALUSRC_SHIFT;
		  ctl.shiftop = SHIFTOP_BEXT;
	       end
	       { 7'b011_0000, ALU_SRL }: begin
		  ctl.unit    = ALUSRC_SHIFT;
		  ctl.shiftop = SHIFTOP_ROR;
	       end
	       { 7'b011_0100, ALU_SRL }: begin
		  // rev8 and brev8 are really just special cases
		  // of general swapping mechanism using the rs2
		  // field as a control immediate to indicate which
		  // bit levels should be swapped.
		  // rev8  is equivalent to "rev rd, rs1, 0x18"
		  // brev8 is equivalent to "rev rd, rs1, 0x07"
		  if (~op.rs2_valid) begin
		     if (!STRICT_UNDEFINED || WITH_Xpairev ||
			 op.rs2.r == 5'b11000)
		       ctl.unit   = ALUSRC_REV;
		  end
	       end
	       { 7'b??0_0000, ALU_SLT },
	       { 7'b??0_0000, ALU_SLTU }: begin
		  logic slt_ok;
		  if (WITH_Xpaisetx || !funct7[6:5]) begin
		     // bits 6:5 in funct7 can be used to obtain the
		     // other possible condition codes
		     ctl.cond = riscv::cond_t'({~funct7[5],
						 funct3[0], funct7[6]});
		     ctl.unit	 = ALUSRC_SET;
		  end
	       end
	       { 7'b0?0_0000, ALU_XOR },
		 { 7'b0?0_0000, ALU_OR },
		 { 7'b0?0_0000, ALU_AND }: begin
		    ctl.unit   = ALUSRC_LOGIC;
		    ctl.invert = funct7[5];
		    ctl.bitop  = funct3[1:0];
		 end
	       { 7'b000_0100, ALU_XOR },
	       { 7'b000_0100, ALU_OR },
	       { 7'b000_0100, ALU_AND }: begin
		  if (WITH_Xpabpack) begin
		     ctl.unit  = ALUSRC_PACK;
		     ctl.bitop = funct3[1:0];
		  end else if (!STRICT_UNDEFINED ||
			       (funct3 == ALU_XOR && !op.rs2.r)) begin
		     // pa.zext.h
		     ctl.unit    = ALUSRC_SHIFT;
		     ctl.shiftop = SHIFTOP_ZEXTH;
		  end
	       end
	       { 7'b000_0101, 3'b1?? }: if (WITH_minmax) begin
		  ctl.unit = ALUSRC_MINMAX;
		  ctl.cond = cond_t'({1'b1, funct3[0], funct3[1]});
	       end
	       { 7'b000_0111, 3'b1?1 }: if (WITH_Zicond) begin
		  ctl.unit = ALUSRC_ZICOND;
	       end
	       default: begin
		  // Invalid
	       end
	     endcase // unique casez ({funct7, funct3})
	  end

	  INSN_XALU: begin
	     unique casez (funct3)
	       3'b000, 3'b01?: begin
		  if (!STRICT_UNDEFINED || funct7[6] || !funct7[4:0]) begin
		     ctl.unit	= ALUSRC_ADD;
		     ctl.invert = funct7[5];
		  end
	       end
	       // For this encoding, op.imm == pc, so if !op.rs2_valid then
	       // src2 == pc.
	       3'b001: begin
		  unique casez (op.funct7)
		    7'b0?1_0000: begin
		       if (WITH_Xpabshaddpc && !op.rs2_valid) begin
			  ctl.unit   = ALUSRC_ADD;
			  ctl.shadd  = op.rs2.r[1:0];
			  ctl.invert = op.funct7[5] & WITH_Xpabshsub;
		       end
		    end
		    default: begin
		       // Invalid
		    end
		  endcase
	       end
	       3'b101: begin		// PA.EXTR*
		  if (WITH_Xpabextr) begin
		     ctl.unit	      = ALUSRC_SHIFT;
		     ctl.shiftop      = SHIFTOP_EXTRS;
		     ctl.shiftop.wimm = op.funct7[4:0];
		     ctl.shiftop.sand = op.funct7[5];
		     ctl.shiftop.sxor = op.funct7[6] & WITH_Xpabshone;
		  end
	       end
	       3'b110: begin		// PA.CNEG
		  unique casez (funct7)
		    7'b0?0_0000: begin
		       if (WITH_Xpaicneg) begin
			  ctl.unit   = ALUSRC_ADD;
			  ctl.invert = funct7[5];
			  ctl.cinv   = 1'b1;
			  ctl.zsrc1  = 1'b1;
		       end
		    end
		    7'b000_1???: begin
		       if (WITH_Xpabdds) begin
			  ctl.unit         = ALUSRC_DDS;
			  ctl.shiftop.wimm = op.funct7[4:0];
		       end
		    end
		    default: begin
		       // Invalid
		    end
		  endcase
	       end
	       3'b111: begin		// PA.SEXT, PA.ZEXT
		  if (WITH_Xpabextn && op.rs2_valid &&
		      (!STRICT_UNDEFINED || !funct7[4:0])) begin
		     ctl.unit	      = ALUSRC_SHIFT;
		     ctl.shiftop      = SHIFTOP_SEXTN;
		     ctl.shiftop.sand = funct7[5];
		     ctl.shiftop.sxor = funct7[6] & WITH_Xpabshone;
		  end
	       end
	       default: begin
		  // Invalid
	       end
	     endcase
	  end

	  default: begin
	     // Not an ALU instruction
	  end
	endcase
     end
endmodule // alu_decode

//
// Add/subtract with pre-shift support
// src2 must be already 1's-complemented for subtract
//
module adder (
	      input [31:0] src1,
	      input [31:0] src2,
	      input [1:0]  src1shift,
	      input        sub,
	      output reg [31:0] q,
	      output reg   ucout, // Unsigned (true) carry
	      output reg   scout  // Signed carry (for signed comparison)
	      );
   always_comb
     begin
	logic [31:0]      s1;
	logic [31:0]	  s2;

	s1 = src1 << src1shift;
	s2 = src2;

	{ ucout, q } = s1 + s2 + sub;

	// XXX: make the generation of scout saner; this is
	// just intended to be a temporary hack. The 1'bx might
	// help the synthesizer merge this with the adder.
	scout = sub ? $signed(s1) >= $signed(~s2) : 1'bx;
     end
endmodule // adder

//
// Bitwise logic
//
module bitwise (
		input [31:0]  src1,
		input [31:0]  src2,
		input [1:0]   op,
		output reg [31:0] q
		);
   always_comb
     begin
	unique case (op)
	  ALU_XOR[1:0]: q   = src1 ^ src2;		// 2'b00
	  // 2'b01 is SRL/SRA and doesn't go through this module
	  ALU_OR[1:0]:  q   = src1 | src2;		// 2'b10
	  ALU_AND[1:0]: q   = src1 & src2;		// 2'b11
	  default: q = 'bx;
	endcase // unique case (op)
     end
endmodule // bitwise

//
// 2:1 multiplexer as a separate module (for resource tracking)
//
module mux2
  #(
    parameter width = 1
    )
   (
    input [width-1:0]  d0,
    input [width-1:0]  d1,
    output [width-1:0] q,
    input	       sel
    );
   assign q = sel ? d1 : d0;
endmodule

//
// Mask the output to zero unless enabled
//
module mask
  #(
  parameter width = 32
  )
   (
  input [width-1:0] d,
  input enable,
  output [width-1:0] q
	    );
   assign q = d & {width{enable}};
endmodule

//
// Zbb operations
//

//  Generic count module (slow, even with constant config?)
//  cpop: ones = 1, cl = 1, ct = 1
//  ctz:  ones = 0, cl = 0, ct = 1
//  clz:  ones = 0, cl = 1, ct = 0
module bitcnt #(
  parameter width = 32
	    ) (
  input [width-1:0]	   d,
  output [$clog2(width):0] q,

  input			   ones,	// Count ones (not zeroes)
  input			   cl,		// Count leading
  input			   ct		// Count trailing
	    );

   localparam		     hw = width >> 1; // Half width
   localparam		     hb = $clog2(hw); // Half number of bits

   generate
      if (width < 2)
	begin
	   assign q = ~ones ^ d;
	end
      else
	begin
	   wire [hw-1:0]  dl = d[hw-1:0];
	   wire [hw-1:0]  dh = d[width-1:hw];
	   wire [hb:0]  ql;
	   wire [hb:0]  qh;

	   bitcnt #(hw) l (.d(dl), .q(ql), .ones(ones), .cl(cl), .ct(ct));
	   bitcnt #(hw) h (.d(dh), .q(qh), .ones(ones), .cl(cl), .ct(ct));

	   wire [hb:0]	xl = {hb+1{ct | qh[$clog2(hw)]}} & ql;
	   wire [hb:0]	xh = {hb+1{cl | ql[$clog2(hw)]}} & qh;

	   assign q = xl + xh;
	end
   endgenerate
endmodule // bitcnt

// Separate bit count ops
// XXX: could this simply be implemented by invoking the above with
// fixed values?
module clz #(
  parameter width = 32
	    ) (
  input [width-1:0]	   d,
  output [$clog2(width):0] q
	       );

   localparam		     hw = width >> 1;

   generate
      if (width < 2)
	begin
	   assign q = ~d;
	end
      else
	begin
	   wire [hw-1:0]  dl = d[hw-1:0];
	   wire [hw-1:0]  dh = d[width-1:hw];
	   wire [$clog2(hw):0]  ql;
	   wire [$clog2(hw):0]  qh;

	   clz #(hw) l (.d(dl), .q(ql));
	   clz #(hw) h (.d(dh), .q(qh));

	   assign q = qh[$clog2(hw)] ? ql + hw : qh;
	end
   endgenerate
endmodule // clz

module ctz #(
  parameter width = 32
	    ) (
  input [width-1:0]	   d,
  output [$clog2(width):0] q
	       );

   localparam		     hw = width >> 1;

   generate
      if (width < 2)
	begin
	   assign q = ~d;
	end
      else
	begin
	   wire [hw-1:0]  dl = d[hw-1:0];
	   wire [hw-1:0]  dh = d[width-1:hw];
	   wire [$clog2(hw):0]  ql;
	   wire [$clog2(hw):0]  qh;

	   ctz #(hw) l (.d(dl), .q(ql));
	   ctz #(hw) h (.d(dh), .q(qh));

	   assign q = ql[$clog2(hw)] ? qh + hw : ql;
	end
   endgenerate
endmodule // ctz

module cpop #(
  parameter width = 32
	    ) (
  input [width-1:0]	   d,
  output [$clog2(width):0] q
	       );

   localparam		     hw = width >> 1;

   generate
      if (width < 2)
	begin
	   assign q = d;
	end
      else
	begin
	   wire [hw-1:0]  dl = d[hw-1:0];
	   wire [hw-1:0]  dh = d[width-1:hw];
	   wire [$clog2(hw):0]  ql;
	   wire [$clog2(hw):0]  qh;

	   cpop #(hw) l (.d(dl), .q(ql));
	   cpop #(hw) h (.d(dh), .q(qh));

	   assign q = ql + qh;
	end
   endgenerate
endmodule // cpop

module orc
#(
  parameter width = 32,
  parameter grain = 8
  )
  (
   input  [width-1:0] d,
   output [width-1:0] q
   );

   genvar	      i;
   generate
      for (i = 0; i < width; i += grain)
	begin : og
	   assign q[i+grain-1:i] = {grain{|d[i+grain-1:i]}};
	end
   endgenerate
endmodule

module rev
#(
   parameter width = 32,
   parameter wbits = $clog2(width)
  )
  (
   input  logic [width-1:0] d,
   input  logic [wbits-1:0] ctl,
   output logic [width-1:0] q
   );

   // Each bit in ctl indicates if bits at that level should be
   // reversed or not.
   //
   // It might be better to explicitly encode this as a MUX tree instead...
   always_comb begin
      for (int i = 0; i < width; i++) begin
	 q[i] = d[i ^ ctl];
      end
   end
endmodule

// Comparator, parallelizing the logic by breaking it down into
// multiple carry chains for the less than, using the
// partial equality comparisons. The "chains" parameter is tweakable,
// but the value 4 appears to give best result
// on a 4-LUT FPGA.
module comparator
  #(parameter width = 32, chains = 6)
   (
  input [width-1:0] a,
  input [width-1:0] b,
  output reg	    lt,
  output reg	    eq
	      );

   localparam	    bpc = (width + chains - 1)/chains;

   wire [chains-1:0][bpc-1:0] ac = a;
   wire [chains-1:0][bpc-1:0] bc = b;

   logic [chains-1:0]	      ltc;
   logic [chains-1:0]	      eqc;

   always_comb begin
      for (int i = 0; i < chains; i++) begin
	 ltc[i] = ac[i] < bc[i];
	 eqc[i] = ac[i] == bc[i];
      end
   end

   always_comb begin
      lt	= 1'b0;
      eq	= 1'b1;

      for (int i = 0; i < chains; i++) begin
	 lt = eqc[i] ? lt : ltc[i];
	 eq = eq & eqc[i];
      end
   end
endmodule

// Zicond module
// pol == 1'b0 for eqz, pol == 1'b1 for nez
// Note: the condition name is for when to zero the output, not pass it!
module zicond
  (
   output [31:0] dst,
   input [31:0] src1,
   input [31:0] src2,
   input pol
   );

   assign dst = src1 & {32{pol ^ |src2}};
endmodule // zicond

// pack, packh, pa.packb (the latter a custom extension)
module pack
  (
   input  logic [31:0] src1,
   input  logic [31:0] src2,
   input  logic  [1:0] ctl,
   output logic [31:0] q
);

   always_comb
     unique case (ctl)
	2'b00:			// pack
	  q = { src2[15:0], src1[15:0] };
	2'b01:			// invalid
	  q = 'bx;
	2'b10:			// pa.packb
	  q = { src2[7:0], src1[7:0], src2[7:0], src1[7:0] };
	2'b11:			// packh
	  q = { 16'b0, src2[7:0], src1[7:0] };
       default:
	  q = 'bx;
     endcase
endmodule

//
// dds ("double dabble shift") - stepwise conversion of binary to ASCII
//
// ctl[0] is the .d flag.
// ctl[1] is reserved.
//
module dds
  (
   input  logic [31:0] src1,
   input  logic [31:0] src2,
   input  logic  [2:0] ctl,
   output logic [31:0] q
);

   always_comb begin
      logic [3:0][7:0] dd;
      logic [3:0][3:0] dq;
      logic [3:0][7:0] qq;

      dd = src1;

      for (int i = 0; i < 4; i++)
	dq[i] = dd[3-i][3:0] + (dd[3-i][3:0] >= 4'd5 ? 4'd3 : 4'd0);

      dq  <<= 1'b1;
      dq[0][0] = ctl[2] ? (src2[3:0] >= 4'd5) : src2[31-ctl[1:0]];

      for (int i = 0; i < 4; i++) begin
	 logic nz;
	 qq[i][3:0] =  dq[3-i];
	 nz	    = |dq[3-i] | dd[i][4];
	 qq[i][7:4] = { 2'b0, dd[i][5]|nz, nz };
      end

      q = qq;
   end
endmodule

//
// This merges multiple computational blocks.
// This does not include the bypass logic.
// This doesn't include the multiplier, as the multiplier
// is implemented as a completely independent unit to allow
// for independent timing.
//
// *** Separated the multiplier from the ALU. Even with hardware blocks,
// the multiplier is much slower than any of the other units, so
// it makes sense for it to be given two pipeline stages (output data
// from the M stage.)
//
module alu #(`CONFIG)
(
  output reg [31:0] dst,
  output reg	    cmp_out, // Comparator output bypassing output MUX

  input [31:0]	    src1,
  input [31:0]	    src2,

  input		    aluctl_t ctl);

   wire        invert  = ctl.invert ^ (ctl.cinv & src1[31]);
   wire [31:0] isrc2   = src2 ^ {32{invert}};
   wire [31:0] msrc1   = src1 & {32{~ctl.zsrc1}};
   wire [31:0] add_out;
   wire	       add_ucarry;
   wire	       add_scarry;

   adder add (.src1(msrc1), .src2(isrc2), .sub(invert),
     .src1shift(WITH_Zba ? ctl.shadd : 2'b00),
     .q (add_out), .ucout(add_ucarry), .scout(add_scarry));

   //
   // Comparator (expected to have the adder set up for subtract)
   // Note: cmp_eq does not apply the invert and shift transformations,
   // but doing so (in the adder unit) *might* optimize the generation
   // of add_scarry. Experiment.
   //
   // XXX: it seems combining this with the adder is really slow.
   // Is this better?
   //
   wire   cmp_eq;
   wire	  cmp_ltx;
   wire	  cmp_and = ~|(src1 & src2); // a.k.a. "test eq z"
   wire	  cmp_lgt = ctl.cond[0] ^ cmp_ltx;

   // For signed comparison, bit-flip both MSBs
   wire [31:0] sx1 = { src1[31] ^ ~ctl.cond[1], src1[30:0] };
   wire [31:0] sx2 = { src2[31] ^ ~ctl.cond[1], src2[30:0] };

   comparator comp (.a(sx1), .b(sx2), .lt(cmp_ltx), .eq(cmp_eq));

   always_comb begin
      logic cmpcond;

      cmpcond = 1'bx;

      if (ctl.cond[2])
	cmpcond = cmp_ltx;
      else if (ctl.cond[1] & (WITH_Xpaisetx | WITH_Xpaicmpand))
	cmpcond = cmp_and;
      else
	cmpcond = cmp_eq;

      cmp_out = cmpcond ^ ctl.cond[0];
   end

   //
   // Minmax (select) unit
   //
   wire [31:0]		  minmax_out;
   mux2 #(32) minmax (.d0(src2), .d1(src1), .q(minmax_out), .sel(cmp_lgt));

   //
   // czero (Zicond) unit
   //
   wire [31:0]		  zicond_out;
   zicond zicond (.dst(zicond_out), .src1(src1), .src2(src2), .pol(ctl.cond[1]));

   //
   // Bitwise logic (AND, OR, XOR...)
   //
   wire [31:0]		  bit_out;
   bitwise bitwise (.src1(src1), .src2(isrc2), .op(ctl.bitop), .q(bit_out));

   //
   // Fancy shift unit
   //
   wire [31:0]		  shift_out;
   shifter shifter (.shamt(src2[4:0]),
		    .op   (ctl.shiftop),
		    .d    (src1),
		    .q    (shift_out));

   //
   // Zbb operations. This contains two implementations; which is used
   // depends on BITCNT_SEPARATE. This can be tweaked to fit
   // the use case.
   //
   // If BITCNT_SEPARATE is false and WITH_extensions is true, the
   // unified implementation also provides pa.cpopz, pa.cto, pa.clo;
   // equivalent to a NOT preceding the instruction.
   //
   logic [5:0]		  bitcnt_out;

   // Separate units implementation
   wire [31:0]		  bcsrc =
			  src1 ^ {32{WITH_Xpabcinv & ctl.bcop[2]}};
   wire [5:0]		  clz_out;
   wire [5:0]		  ctz_out;
   wire [5:0]		  cpop_out;

   clz  #(32) clz  (.d (bcsrc), .q (clz_out));
   ctz  #(32) ctz  (.d (bcsrc), .q (ctz_out));
   cpop #(32) cpop (.d (bcsrc), .q (cpop_out));

   // Unified unit implementation
   wire [5:0]		  bitcnt_out_unified;
   wire			  bc_cl   = ~ctl.bcop[0];
   wire			  bc_ct   = ctl.bcop[1] ^ ctl.bcop[0];
   wire			  bc_ones = ctl.bcop[2] ^ ctl.bcop[1];

   bitcnt #(32) bitcnt (
     .d		(src1),			// Inversion handled in-unit
     .q		(bitcnt_out_unified),
     .ones	(bc_ones),		// CPOP, C[TL]O
     .ct	(bc_ct),		// CPOP[Z], CT[ZO]
     .cl	(bc_cl)			// CPOP[Z], CL[ZO]
     );

   // bitcnt output
   always_comb
     if (!BITCNT_SEPARATE) begin
	bitcnt_out = bitcnt_out_unified;
     end else begin
	unique case (ctl.bcop[1:0])
	  2'b00:  bitcnt_out = clz_out;
	  2'b01:  bitcnt_out = ctz_out;
	  2'b10:  bitcnt_out = cpop_out;
	  default: bitcnt_out = 32'bx;
	endcase
     end

   //
   // Weird ops: orc, reverse, pack, dds
   //
   wire [31:0]		  orc_out;
   orc orc (
      .d   (src1),
      .q   (orc_out)
   );

   wire [31:0]		  rev_out;
   rev rev (
      .d   (src1),
      .ctl (WITH_Xpairev ? src2[4:0] : 5'b11000),
      .q   (rev_out)
   );

   wire [31:0] pack_out;
   pack pack (
      .src1 (src1),
      .src2 (src2),
      .ctl  (ctl.bitop),
      .q    (pack_out)
   );

   wire [31:0] dds_out;
   dds dds (
      .src1 (src1),
      .src2 (src2),
      .ctl  (ctl.shiftop.wimm[2:0]),
      .q    (dds_out)
   );

   //
   // Output MUX
   //
   always_comb
     begin
	dst = 'bx;
	unique case (ctl.unit)
	  ALUSRC_ADD:                       dst = add_out;
	  ALUSRC_LOGIC:                     dst = bit_out;
	  ALUSRC_SET:                       dst = cmp_out;
	  ALUSRC_MINMAX: if (WITH_minmax)   dst = minmax_out;
	  ALUSRC_SHIFT:                     dst = shift_out;
	  ALUSRC_BITCNT: if (WITH_bitcnt)   dst = bitcnt_out;
	  ALUSRC_ORC:                       dst = orc_out;
	  ALUSRC_REV:                       dst = rev_out;
	  ALUSRC_ZICOND: if (WITH_Zicond)   dst = zicond_out;
	  ALUSRC_PACK:   if (WITH_Xpabpack) dst = pack_out;
	  ALUSRC_DDS:    if (WITH_Xpabdds)  dst = dds_out;
	  default:                          dst = 'bx;
	endcase // unique case (alusrc)
     end
endmodule // alu
