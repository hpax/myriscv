// Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
//
// Load/store unit (data bus driver). Input is taken at the beginning
// of the E stage; load output is taken at the end of the M stage.
//
// This generates the data bus address, byte enables, permuted store
// data, and sets up the multiplexers for the load data.
//
// This unit supports misaligned accesses by breaking them into two if they
// cross a word boundary.
//

`include "myriscv.vh"

module ldst #(`CONFIG) (
		input		  rst_n,
		input		  clk,
		input		  clken,
		input		  valid,	   // It is a memop

		input		  cbo_t memop_cbo, // Cache block op
		input		  memop_st,	   // It is a store
		input		  memop_ldu,	   // Load is unsigned
		input [1:0]	  size,		   // Data size == 2^x bytes

		input [31:0]	  addr,		   // address
		input [31:0]	  src2,		   // store data

		output reg [31:0] dout,		   // Load data output
		output reg [3:0]  dout_wbe,
		output reg	  dout_valid,
		output		  dout_last,

		// Set if the pipeline should be held due to misaligned
		// input or waiting for data.
		output		  busy,

		bus_if.initiator dbus
		);

   logic [3:0]		      store_wbe;
   logic [31:0]		      store_data;
   assign dbus.wbe = store_wbe;
   assign dbus.wdata = store_data;

   // Select the next request beat in the current response cycle.
   reg			      upper_word;

   // Set if the address in latched_next_a is in the write-combinable range
   reg			      combinable;

   // Hold output address while busy. latched_next_a is used for
   // the upper word of a split access.
   reg [31:0]		      latched_a;
   reg [31:0]		      latched_next_a;
   reg			      dbus_valid_q;
   reg			      upper_word_q;

   // A registered request owns the bus through its response cycle.
   wire			      use_latched = dbus_valid_q;

   // Each of the load byte MUXes can take data from any byte,
   // or set it to 0 or the MSB of another byte.
   reg [3:0]		      ld_ext;
   reg			      ld_uns;
   reg [3:0][1:0]	      ld_src;
   logic		      misaligned_comb;

   reg			      memop_st_q;
   cbo_t		      memop_cbo_q;

   assign dbus.a	= use_latched ?
			  (upper_word ? latched_next_a : latched_a) : addr;
   assign dbus.valid	= rst_n &
			  (dbus_valid_q ? (~dbus.ready | upper_word) : valid);
   assign dbus.wrq      = use_latched ? memop_st_q : memop_st;
   assign dbus.cbo      = use_latched ? memop_cbo_q : memop_cbo;

   // Combine the upper fragment of a misaligned store with the lower
   // fragment of the following store. The pipeline holds the following
   // store in E while the first one completes, so its lower fragment is
   // available here before the upper fragment is accepted.
   wire write_combine =
	use_latched && upper_word && memop_st_q &&
	valid && memop_st && !cbo_valid(memop_cbo) && combinable &&
	latched_next_a[31:2] == addr[31:2];
   always_ff @(negedge rst_n or posedge clk)
     if (~rst_n) begin
	dbus_valid_q	  <= 1'b0;
	memop_st_q	  <= 1'b0;
	memop_cbo_q       <= CBO_NONE;
     end else if (clken) begin
	if (dbus_valid_q)
	  dbus_valid_q   <= ~dbus.ready | upper_word;
	else
	  dbus_valid_q   <= dbus.valid &
			    (~dbus.ready | !cbo_valid(memop_cbo));
	if (~busy) begin
	   memop_st_q     <= memop_st;
	   memop_cbo_q    <= memop_cbo;
	end
     end

   reg			      misaligned_q;
   always_comb
     if (cbo_valid(memop_cbo))
       misaligned_comb = 1'b0;	// Never split a CBO
     else
       unique case (size)
	 2'b00: misaligned_comb = 1'b0;				// Byte
	 2'b01: misaligned_comb = (dbus.a[1:0] == 2'b11);	// Halfword
	 2'b10: misaligned_comb = (dbus.a[1:0] != 2'b00);	// Word
	 default: misaligned_comb = 1'bx;			// Invalid
       endcase

   always_ff @(negedge rst_n or posedge clk)
     if (~rst_n)
       misaligned_q <= 1'bx;
     else if (clken & ~busy)
       misaligned_q <= misaligned_comb;

   // Note: busy contains dbus_valid_q, because it is asserted by the M
   // stage, but valid is asserted in the E stage.
   assign dout_valid = dbus_valid_q & dbus.ready;
   assign dout_last = dout_valid & (~misaligned_q | upper_word_q);
   assign busy	     = (dbus_valid_q & (~dbus.ready |
			(misaligned_q & ~upper_word_q))) |
		       (dbus_valid_q & dbus.ready & valid);

   assign upper_word = dout_valid ? misaligned_q & ~upper_word_q : upper_word_q;

   always_ff @(negedge rst_n or posedge clk)
     if (~rst_n)
       upper_word_q <= 1'b0;
     else if (clken)
       upper_word_q	 <= dbus_valid_q & upper_word;

   // Address of an upper word, if any
   wire [31:0] next_addr  = addr + 3'd4;
   always_ff @(negedge rst_n or posedge clk)
     if (~rst_n) begin
	latched_a      <= 'bx;
	latched_next_a <= 'bx;
	combinable     <= 1'b0;
     end else if (clken) begin
	if (~busy) begin
	   latched_a	  <= addr;
	   latched_next_a <= next_addr;
	   combinable     <= next_addr < uc_base;
	end
     end

   // Bytemask for the bus, upper and lower word
   // The upper word enables can be x when aligned
   logic [1:0][3:0] bytemask;
   always_comb
     unique case ({size, addr[1:0]})
       4'b00_00: bytemask = 8'bxxxx_0001;
       4'b00_01: bytemask = 8'bxxxx_0010;
       4'b00_10: bytemask = 8'bxxxx_0100;
       4'b00_11: bytemask = 8'bxxxx_1000;

       4'b01_00: bytemask = 8'bxxxx_0011;
       4'b01_01: bytemask = 8'bxxxx_0110;
       4'b01_10: bytemask = 8'bxxxx_1100;
       4'b01_11: bytemask = 8'b0001_1000;

       4'b10_00: bytemask = 8'bxxxx_1111;
       4'b10_01: bytemask = 8'b0001_1110;
       4'b10_10: bytemask = 8'b0011_1100;
       4'b10_11: bytemask = 8'b0111_1000;

       default:  bytemask = 8'bxxxx_xxxx; // Invalid
     endcase

   // Bytemask for the register file. The bytemask here must include
   // any bytes that are derived by zero/sign extension. It is safe to
   // write all the bytes on the low-word operation, but the high word
   // operation must limit its byte enables.
   always_ff @(negedge rst_n or posedge clk)
     if (~rst_n)
       dout_wbe <= 4'bxxxx;
     else if (clken) begin
	if (~upper_word)
	  dout_wbe <= 4'b1111;
	else
	  unique case (latched_a[1:0]) // Can always use the latched here
	    2'b01:   dout_wbe <= 4'b1000;
	    2'b10:   dout_wbe <= 4'b1100;
	    2'b11:   dout_wbe <= 4'b1110;
	    default: dout_wbe <= 4'bxxxx;
	  endcase
     end

   // dbus output MUXes
   logic [31:0] wdata_comb;
   always_comb
     unique case (addr[1:0])
       2'b00:   wdata_comb = src2;
       2'b01:   wdata_comb = { src2[23:0], src2[31:24] };
       2'b10:   wdata_comb = { src2[15:0], src2[31:16] };
       2'b11:   wdata_comb = { src2[7:0],  src2[31:8]  };
       default: wdata_comb = 32'bx;
     endcase // unique casez (addr[1:0])

   reg [31:0]	  latched_wdata;
   reg [1:0][3:0] latched_wbe;
   always_ff @(posedge clk or negedge rst_n)
     if (~rst_n) begin
	latched_wbe   <= 8'bx;
	latched_wdata <= 32'bx;
     end else if (clken) begin
	if (~busy) begin
	   latched_wbe	 <= bytemask;
	   latched_wdata <= wdata_comb;
	end
     end

   always_comb
     if (use_latched) begin
	store_wbe   = latched_wbe[upper_word];
	store_data = latched_wdata;
	if (write_combine) begin
	   store_wbe |= bytemask[0];
	   for (int i = 0; i < 4; i++)
	     if (bytemask[0][i])
	       store_data[i*8 +: 8] = wdata_comb[i*8 +: 8];
	end
     end else begin
	store_wbe   = bytemask[0];
	store_data = wdata_comb;
     end

   // Load input MUX setup
   always_ff @(negedge rst_n or posedge clk)
     if (~rst_n)
       begin
	  ld_ext       <= 4'bx;
	  ld_uns       <= 1'bx;
	  ld_src       <= 8'bx;
       end
     else if (clken & ~busy)
       begin
	  // Set up load MUXes
	  ld_uns <= memop_ldu;

	  unique case (size)
	    2'b00:   ld_ext <= 4'b1110;
	    2'b01:   ld_ext <= 4'b1100;
	    2'b10:   ld_ext <= 4'b0000;
	    default: ld_ext <= 4'bx; // Invalid
	  endcase // unique casez (size)

	  unique casez ({size, addr[1:0]})
	    4'b00_??: ld_src <= {4{addr[1:0]}};
	    4'b01_00: ld_src <= 8'b01_01_01_00;
	    4'b01_01: ld_src <= 8'b10_10_10_01;
	    4'b01_10: ld_src <= 8'b11_11_11_10;
	    4'b01_11: ld_src <= 8'b00_00_00_11;
	    4'b10_00: ld_src <= 8'b11_10_01_00;
	    4'b10_01: ld_src <= 8'b00_11_10_01;
	    4'b10_10: ld_src <= 8'b01_00_11_10;
	    4'b10_11: ld_src <= 8'b10_01_00_11;
	    default:  ld_src <= 8'bx; // Invalid
	  endcase // unique casez ({size, addr[1:0]})
       end // else: !if(~rst_n)

   // Load data output MUXes
   always_comb
     begin
	logic [7:0] din[0:3];	// Input bytes
	logic [7:0] dperm[0:3];	// Permuted bytes

	din[0] = dbus.rdata[7:0];
	din[1] = dbus.rdata[15:8];
	din[2] = dbus.rdata[23:16];
	din[3] = dbus.rdata[31:24];

	dperm[0] = din[ld_src[0]];
	dperm[1] = din[ld_src[1]];
	dperm[2] = din[ld_src[2]];
	dperm[3] = din[ld_src[3]];

	dout[7:0]   = ld_ext[0] ? {8{dperm[0][7] & ~ld_uns}} : dperm[0];
	dout[15:8]  = ld_ext[1] ? {8{dperm[1][7] & ~ld_uns}} : dperm[1];
	dout[23:16] = ld_ext[2] ? {8{dperm[2][7] & ~ld_uns}} : dperm[2];
	dout[31:24] = ld_ext[3] ? {8{dperm[3][7] & ~ld_uns}} : dperm[3];
     end
endmodule // addrgen
