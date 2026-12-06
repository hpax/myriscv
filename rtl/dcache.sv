//
// dcache.sv
//
// Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
//
// Direct-mapped, write-back data cache. Cache lines are one memory word.
//
`include "myriscv.vh"

// Single-clock, one-read/one-write RAM. The caller supplies forwarding for
// a simultaneous same-address read and write, so the M9K mixed-port mode is
// deliberately don't-care.
module dcache_ram
  #(
    parameter int width,
    parameter int address_bits,
    parameter int byte_width = width,
    parameter int bytes = width / byte_width
    )
   (
    input                         clk,
    input [address_bits-1:0]      raddr,
    output wire [width-1:0]       rdata,
    input [address_bits-1:0]      waddr,
    input [width-1:0]             wdata,
    input                         wren,
    input [bytes-1:0]             wbe
    );

`ifdef SYNTHESIS
   altsyncram ram (
      .address_a     (waddr),
      .address_b     (raddr),
      .byteena_a     (wbe),
      .clock0        (clk),
      .clock1        (1'b1),
      .data_a        (wdata),
      .data_b        ({width{1'bx}}),
      .wren_a        (wren),
      .wren_b        (1'b0),
      .q_a           (),
      .q_b           (rdata),
      .aclr0         (1'b0),
      .aclr1         (1'b0),
      .addressstall_a(1'b0),
      .addressstall_b(1'b0),
      .byteena_b     (1'b1),
      .clocken0      (1'b1),
      .clocken1      (1'b1),
      .clocken2      (1'b1),
      .clocken3      (1'b1),
      .eccstatus     (),
      .rden_a        (1'b1),
      .rden_b        (1'b1)
      );
   defparam
     ram.address_reg_b                     = "CLOCK0",
     ram.clock_enable_input_a              = "BYPASS",
     ram.clock_enable_input_b              = "BYPASS",
     ram.clock_enable_output_a             = "BYPASS",
     ram.clock_enable_output_b             = "BYPASS",
     ram.indata_reg_b                      = "CLOCK0",
     ram.intended_device_family            = "Cyclone IV E",
     ram.lpm_type                          = "altsyncram",
     ram.numwords_a                        = 1 << address_bits,
     ram.numwords_b                        = 1 << address_bits,
     ram.operation_mode                    = "DUAL_PORT",
     ram.outdata_aclr_b                    = "NONE",
     ram.outdata_reg_b                     = "UNREGISTERED",
     ram.power_up_uninitialized            = "FALSE",
     ram.ram_block_type                    = "M9K",
     ram.read_during_write_mode_mixed_ports = "DONT_CARE",
     ram.width_a                           = width,
     ram.width_b                           = width,
     ram.widthad_a                         = address_bits,
     ram.widthad_b                         = address_bits,
     ram.width_byteena_a                   = bytes,
     ram.width_byteena_b                   = 1,
     ram.wrcontrol_wraddress_reg_b         = "CLOCK0";
`else
   logic [width-1:0] mem[0:(1 << address_bits)-1];
   logic [width-1:0] rdata_q;

   initial
     for (int i = 0; i < (1 << address_bits); i++)
       mem[i] = '0;

   always @(posedge clk) begin
      rdata_q <= mem[raddr];
      if (wren)
        for (int i = 0; i < bytes; i++)
          if (wbe[i])
            mem[waddr][i*byte_width +: byte_width] <=
              wdata[i*byte_width +: byte_width];
   end

   assign rdata = rdata_q;
`endif
endmodule

module dcache_real
  #(`CONFIG,
    parameter int size_bits = 12)
   (
    input                         rst_n,
    input                         clk,
    input                         clken,

    bus_if.target                 dbus,

    // D-to-M cache lookup bypass. This is issued by the D stage for an
    // operation advancing to E; its result is consumed when that operation
    // reaches the dbus in E.
    input [31:0]                  lookup_a_i,
    input                         lookup_valid_i,
    input                         lookup_hold_i,
    input cbo_t                   lookup_cbo_i,
    input                         lookup_wrq_i,

    input                         dma_claim,
    output                        dma_grant,
    input                         dma_valid,
    input                         dma_wrq,
    input [ram_size_bits-1:0]     dma_a,
    input [31:0]                  dma_wdata,
    input [3:0]                   dma_wbe,
    output                        dma_ready,
    output                        dma_hit,
    output [31:0]                 dma_rdata,

    bus_if.initiator              dmem
    );

   logic                         dbus_busy;
   logic [31:0]                  dmem_wdata;
   logic                         dmem_wrq;
   logic [3:0]                   dmem_wbe;
   assign dbus.busy = dbus_busy;
   assign dmem.wdata = dmem_wdata;
   assign dmem.wrq = dmem_wrq;
   assign dmem.wbe = dmem_wbe;

   localparam int row_bits = size_bits - 2;
   localparam int tag_bits = ram_size_bits - size_bits;
   localparam int meta_bits = tag_bits + 1;
   localparam int rows = 1 << row_bits;

   typedef enum logic [2:0] {
      S_IDLE,
      S_WRITEBACK,
      S_PRE_FILL,
      S_FILL,
      S_DONE
   } state_t;

   typedef enum logic [1:0] {
      P_MISS,
      P_CBO_CLEAN,
      P_CBO_FLUSH,
      P_CAR_WRITE
   } pending_t;

   // The tag RAM stores {valid, address tag}; each data byte has a dirty bit.
   logic [31:0]         lookup_a;
   logic                lookup_valid;
   cbo_t                lookup_cbo;
   logic                lookup_wrq;
   logic [row_bits-1:0] ram_read_row;
   wire [meta_bits-1:0] tag_read;
   wire [35:0]          data_read;
   logic                read_bypass;
   logic                read_bypass_tag_write;
   logic [meta_bits-1:0] read_bypass_tag;
   logic [35:0]         read_bypass_data;

   // Writes are scheduled after accepting a dbus transaction and applied by
   // the cache arrays' write port on the following rising edge.
   logic                cache_write;
   logic                cache_write_tag_enable;
   logic [row_bits-1:0] cache_write_row;
   logic [meta_bits-1:0] cache_write_tag;
   logic [35:0]         cache_write_data;
   logic [3:0]          cache_write_wbe;

   state_t              state;
   logic                replay_valid;
   logic                dma_claim_q;
   logic                dma_owned;
   logic [row_bits-1:0] dma_row_q;
   logic [tag_bits-1:0] dma_tag_q;
   logic [31:0]         dma_wdata_q;
   logic [3:0]          dma_wbe_q;
   logic                dma_wrq_q;
   logic                dma_hit_q;
   logic [31:0]         dma_rdata_q;
   logic [3:0]          dma_dirty_q;
   typedef enum logic [2:0] { DMA_IDLE, DMA_READ, DMA_COMPARE,
                              DMA_WRITE, DMA_RESP } dma_state_t;
   dma_state_t          dma_state;
   // A replay has already been acknowledged and must be captured before
   // ownership can stop new CPU requests.
   wire                 dma_pause = (dma_claim_q || dma_owned) && !replay_valid &&
                                    state == S_IDLE;
   wire                 dma_write = dma_owned && dma_state == DMA_WRITE;
   wire [row_bits-1:0]  ram_write_row = dma_write ? dma_row_q : cache_write_row;
   wire [35:0]          ram_write_data = dma_write ?
                         pack_data(dma_wdata_q, dma_dirty_q) :
                         cache_write_data;
   wire [3:0]           ram_write_wbe = dma_write ? dma_wbe_q : cache_write_wbe;

   pending_t            pending;
   logic [row_bits-1:0] pending_row;
   logic [tag_bits-1:0] pending_tag;
   logic [31:0]         pending_wdata;
   logic [3:0]          pending_wbe;
   logic                pending_wrq;
   logic [tag_bits-1:0] pending_evict_tag;
   logic [3:0]          pending_evict_wbe;
   logic [31:0]         pending_evict_data;
   logic [31:0]         done_rdata;

   wire [row_bits-1:0]  dbus_row = dbus.a[size_bits-1:2];
   wire [tag_bits-1:0]  dbus_tag =
                         dbus.a[ram_size_bits-1:size_bits];
   wire                 dbus_cacheable = dbus.a >= ram_base &&
                         dbus.a < io_base;
   wire [row_bits-1:0]  lookup_row =
                         lookup_a[size_bits-1:2];
   wire                 lookup_car = lookup_a[car_bit];
   wire [tag_bits-1:0]  lookup_addr_tag =
                         lookup_a[ram_size_bits-1:size_bits];
   // A data write need not collide with a tag RAM read.
   wire [meta_bits-1:0] lookup_meta =
                         (cache_write && cache_write_tag_enable &&
                          cache_write_row == lookup_row) ?
                         cache_write_tag :
                         (read_bypass && read_bypass_tag_write) ?
                         read_bypass_tag : tag_read;
   wire [tag_bits-1:0]  lookup_tag = lookup_meta[tag_bits-1:0];
   wire                 lookup_line_valid = lookup_meta[tag_bits];
   wire [35:0]          lookup_word =
                         (cache_write && cache_write_row == lookup_row) ?
                         cache_write_data :
                         read_bypass ? read_bypass_data : data_read;
   wire [3:0]           lookup_dirty = dirty_bytes(lookup_word);
   wire [31:0]          lookup_data = data_bytes(lookup_word);
   wire                 lookup_cbo_valid = cbo_valid(lookup_cbo);
   wire                 lookup_write = lookup_wrq && !lookup_cbo_valid;
   wire                 lookup_match = lookup_car ||
                         (lookup_line_valid &&
                          lookup_tag == lookup_addr_tag);
   wire                 cbo_match = lookup_car ? lookup_line_valid :
                         lookup_match;
   // A live request without a D-stage lookup holds dbus stable while the
   // synchronous RAM read below prepares a replacement lookup record.
   wire                 replay_lookup = state == S_IDLE && !dma_pause && dbus.valid &&
                                        dbus_cacheable && !lookup_valid;
   logic [31:0]         replay_wdata;
   logic [3:0]          replay_wbe;
   wire                 request_valid = dbus.valid || replay_valid;
   wire [31:0]          request_wdata = replay_valid ?
                                         replay_wdata : dbus.wdata;
   wire [3:0]           request_wbe = replay_valid ?
                                       replay_wbe : dbus.wbe;

   // A replay owns the request even if ready withdraws the live valid.
   always @(negedge rst_n or posedge clk)
     if (!rst_n) begin
        replay_valid <= 1'b0;
        replay_wdata <= 'x;
        replay_wbe <= 'x;
     end else if (clken) begin
        replay_valid <= replay_lookup;
        if (replay_lookup) begin
           replay_wdata <= dbus.wdata;
           replay_wbe <= dbus.wbe;
        end
     end

   logic                start_writeback;
   logic                start_fill;

   function automatic logic [35:0] pack_data
     (input logic [31:0] data, input logic [3:0] dirty);
      for (int i = 0; i < 4; i++)
        pack_data[i*9 +: 9] = {dirty[i], data[i*8 +: 8]};
   endfunction

   function automatic logic [31:0] data_bytes(input logic [35:0] data);
      for (int i = 0; i < 4; i++)
        data_bytes[i*8 +: 8] = data[i*9 +: 8];
   endfunction

   function automatic logic [3:0] dirty_bytes(input logic [35:0] data);
      for (int i = 0; i < 4; i++)
        dirty_bytes[i] = data[i*9+8];
   endfunction

   function automatic logic [31:0] merge_bytes
     (input logic [31:0] old_data, input logic [31:0] new_data,
      input logic [3:0] wbe);
      logic [31:0] result;
      begin
         result = old_data;
         for (int i = 0; i < 4; i++)
           if (wbe[i])
             result[i*8 +: 8] = new_data[i*8 +: 8];
         return result;
      end
   endfunction

   always @(*) begin
      start_writeback = 1'b0;
      start_fill = 1'b0;

      if (lookup_valid && state == S_IDLE) begin
         if (lookup_cbo_valid) begin
            start_writeback = cbo_match && (|lookup_dirty) &&
                              (lookup_cbo == CBO_CLEAN ||
                               lookup_cbo == CBO_FLUSH);
         end else if (lookup_car && lookup_write) begin
            start_writeback = |lookup_dirty;
         end else if (!lookup_match) begin
            start_writeback = lookup_line_valid && (|lookup_dirty);
            start_fill = !start_writeback;
         end
      end
   end

   always @(*) begin
      dbus.rdata = state == S_DONE ? done_rdata :
                   state == S_FILL ? dmem.rdata : lookup_data[31:0];

      if (state == S_DONE)
        dbus.ready = 1'b1;
      else if (state == S_FILL)
        dbus.ready = pending_wrq && dmem.ready;
      else if (state == S_IDLE)
        dbus.ready = lookup_valid &&
                     (lookup_cbo_valid ||
                      (!start_writeback && !start_fill && lookup_match));
      else
        dbus.ready = 1'b0;

      if (dma_pause)
        dbus.ready = 1'b0;

      dmem.valid = state == S_WRITEBACK || state == S_FILL;
      dmem_wrq = state == S_WRITEBACK;
      dmem_wbe = state == S_WRITEBACK ? pending_evict_wbe : 4'b0000;
      dmem_wdata = pending_evict_data;
      dmem.a = state == S_WRITEBACK ?
               { pending_evict_tag, pending_row, 2'b00 } :
               { pending_tag, pending_row, 2'b00 };

      dbus_busy = state == S_WRITEBACK || state == S_PRE_FILL ||
                  state == S_FILL || dmem.busy;
   end

   initial begin
      if (size_bits < 2 || size_bits >= ram_size_bits)
        $error("dcache size_bits must be between 2 and ram_size_bits - 1");
   end

   always @(*) begin
      ram_read_row = lookup_row;
      if (replay_lookup) begin
         ram_read_row = dbus_row;
      end else if (!lookup_hold_i) begin
         if (lookup_valid_i)
           ram_read_row = lookup_a_i[size_bits-1:2];
         else if (dbus.valid && dbus_cacheable && state == S_IDLE)
           ram_read_row = dbus_row;
      end
      if (dma_owned && dma_state == DMA_READ)
        ram_read_row = dma_row_q;
   end

   // The cache arrays are true synchronous memories. The D-stage lookup
   // avoids a half-cycle path from the RAM outputs to dbus.ready.
   dcache_ram #(.width(meta_bits), .address_bits(row_bits)) tag_mem (
      .clk   (clk),
      .raddr (ram_read_row),
      .rdata (tag_read),
      .waddr (ram_write_row),
      .wdata (cache_write_tag),
      .wren  (cache_write && cache_write_tag_enable),
      .wbe   (1'b1)
      );

   dcache_ram #(.width(36), .address_bits(row_bits), .byte_width(9)) data_mem (
      .clk   (clk),
      .raddr (ram_read_row),
      .rdata (data_read),
      .waddr (ram_write_row),
      .wdata (ram_write_data),
      .wren  (cache_write || dma_write),
      .wbe   (ram_write_wbe)
      );

   generate if (WITH_DMA_SNOOP) begin : dma_snoop
      assign dma_grant = dma_owned;
      assign dma_ready = dma_owned && dma_state == DMA_RESP;
      assign dma_hit = dma_hit_q;
      assign dma_rdata = dma_rdata_q;

      always @(posedge clk or negedge rst_n)
        if (!rst_n) begin
           dma_claim_q <= 1'b0;
           dma_owned <= 1'b0;
           dma_state <= DMA_IDLE;
           dma_row_q <= '0;
           dma_tag_q <= '0;
           dma_wdata_q <= '0;
           dma_wbe_q <= '0;
           dma_wrq_q <= 1'b0;
           dma_hit_q <= 1'b0;
           dma_rdata_q <= '0;
           dma_dirty_q <= '0;
        end else if (clken) begin
           dma_claim_q <= dma_claim;
           if (!dma_owned) begin
              if (dma_claim_q && (state == S_IDLE || state == S_PRE_FILL) &&
                  !cache_write &&
                  !replay_valid && !dmem.busy)
                dma_owned <= 1'b1;
           end else if (!dma_claim && dma_state == DMA_IDLE) begin
              dma_owned <= 1'b0;
           end
           case (dma_state)
             DMA_IDLE: if (dma_owned && dma_valid) begin
                dma_row_q <= dma_a[size_bits-1:2];
                dma_tag_q <= dma_a[ram_size_bits-1:size_bits];
                dma_wdata_q <= dma_wdata;
                dma_wbe_q <= dma_wbe;
                dma_wrq_q <= dma_wrq;
                dma_state <= DMA_READ;
             end
             DMA_READ: dma_state <= DMA_COMPARE;
             DMA_COMPARE: begin
                dma_hit_q <= tag_read[tag_bits] &&
                             tag_read[tag_bits-1:0] == dma_tag_q;
                dma_rdata_q <= data_bytes(data_read);
                dma_dirty_q <= dirty_bytes(data_read);
                // Preserve both valid and dirty on partial DMA writes.
                dma_state <= dma_wrq_q && tag_read[tag_bits] &&
                             tag_read[tag_bits-1:0] == dma_tag_q ?
                             DMA_WRITE : DMA_RESP;
             end
             DMA_WRITE: dma_state <= DMA_RESP;
             DMA_RESP: dma_state <= DMA_IDLE;
             default: dma_state <= DMA_IDLE;
           endcase
        end
   end else begin : no_dma_snoop
      assign dma_claim_q = 1'b0;
      assign dma_owned = 1'b0;
      assign dma_state = DMA_IDLE;
      assign dma_row_q = '0;
      assign dma_tag_q = '0;
      assign dma_wdata_q = '0;
      assign dma_wbe_q = '0;
      assign dma_wrq_q = 1'b0;
      assign dma_hit_q = 1'b0;
      assign dma_rdata_q = '0;
      assign dma_dirty_q = '0;
      assign dma_grant = 1'b0;
      assign dma_ready = 1'b0;
      assign dma_hit = 1'b0;
      assign dma_rdata = '0;
   end endgenerate

   always @(posedge clk) begin
      if (dma_pause) begin
         lookup_valid <= 1'b0;
         lookup_cbo <= CBO_NONE;
         lookup_wrq <= 1'b0;
         read_bypass <= 1'b0;
      end else if (replay_lookup) begin
         lookup_a <= dbus.a;
         lookup_valid <= rst_n;
         lookup_cbo <= dbus.cbo;
         lookup_wrq <= dbus.wrq;
         read_bypass <= cache_write && cache_write_row == dbus_row;
      end else if (lookup_valid_i) begin
         lookup_a <= lookup_a_i;
         lookup_valid <= rst_n;
         lookup_cbo <= lookup_cbo_i;
         lookup_wrq <= lookup_wrq_i;
         read_bypass <= cache_write &&
                        cache_write_row == lookup_a_i[size_bits-1:2];
      end else if (request_valid && state == S_IDLE &&
                   lookup_valid) begin
         lookup_valid <= 1'b0;
         lookup_cbo <= CBO_NONE;
         lookup_wrq <= 1'b0;
         read_bypass <= 1'b0;
      end else if (lookup_hold_i) begin
         lookup_valid <= lookup_valid;
         lookup_cbo <= lookup_cbo;
         lookup_wrq <= lookup_wrq;
         read_bypass <= cache_write && cache_write_row == lookup_row;
      end else begin
         lookup_valid <= 1'b0;
         lookup_cbo <= CBO_NONE;
         lookup_wrq <= 1'b0;
         read_bypass <= 1'b0;
      end
      read_bypass_tag <= cache_write_tag;
      read_bypass_data <= cache_write_data;
      read_bypass_tag_write <= cache_write_tag_enable;
   end

   always @(negedge rst_n or posedge clk)
     if (!rst_n) begin
        state <= S_IDLE;
        pending <= P_MISS;
        pending_row <= 'x;
        pending_tag <= 'x;
        pending_wdata <= 'x;
        pending_wbe <= 'x;
        pending_wrq <= 1'b0;
        pending_evict_tag <= 'x;
        pending_evict_wbe <= 'x;
        pending_evict_data <= 'x;
        done_rdata <= 'x;
        cache_write <= 1'b0;
        cache_write_tag_enable <= 1'b0;
        cache_write_row <= 'x;
        cache_write_tag <= 'x;
        cache_write_data <= 'x;
        cache_write_wbe <= '0;
     end else if (clken) begin
        cache_write <= 1'b0;
        cache_write_tag_enable <= 1'b0;

        case (state)
          S_IDLE:
            if (!dma_pause && request_valid && lookup_valid) begin
               if (lookup_cbo_valid) begin
                  if (start_writeback) begin
                     pending <= lookup_cbo == CBO_CLEAN ?
                                P_CBO_CLEAN : P_CBO_FLUSH;
                     pending_row <= lookup_row;
                     pending_evict_tag <= lookup_tag;
                     pending_evict_wbe <= lookup_dirty;
                     pending_evict_data <= lookup_data[31:0];
                     state <= S_WRITEBACK;
                  end else if (cbo_match &&
                               (lookup_cbo == CBO_INVAL ||
                                lookup_cbo == CBO_FLUSH)) begin
                     cache_write <= 1'b1;
                     cache_write_tag_enable <= 1'b1;
                     cache_write_row <= lookup_row;
                     cache_write_tag <= { 1'b0, lookup_tag };
                     cache_write_data <= pack_data(lookup_data, 4'b0);
                     cache_write_wbe <= 4'hf;
                  end
               end else if (lookup_car && lookup_write) begin
                  if (start_writeback) begin
                     pending <= P_CAR_WRITE;
                     pending_row <= lookup_row;
                     pending_wdata <= request_wdata;
                     pending_wbe <= request_wbe;
                     pending_evict_tag <= lookup_tag;
                     pending_evict_wbe <= lookup_dirty;
                     pending_evict_data <= lookup_data[31:0];
                     state <= S_WRITEBACK;
                  end else begin
                     cache_write <= 1'b1;
                     cache_write_tag_enable <= 1'b1;
                     cache_write_row <= lookup_row;
                     cache_write_tag <= { 1'b0, lookup_tag };
                     cache_write_data <= pack_data(
                       merge_bytes(lookup_data, request_wdata, request_wbe),
                       4'b0);
                     cache_write_wbe <= 4'hf;
                  end
               end else if (!lookup_match) begin
                  pending <= P_MISS;
                  pending_row <= lookup_row;
                  pending_tag <= lookup_addr_tag;
                  pending_wdata <= request_wdata;
                  pending_wbe <= request_wbe;
                  pending_wrq <= lookup_write;
                  pending_evict_tag <= lookup_tag;
                  pending_evict_wbe <= lookup_dirty;
                  pending_evict_data <= lookup_data[31:0];
                  state <= start_writeback ? S_WRITEBACK :
                           WITH_DMA_SNOOP && (dma_claim || dma_claim_q) ?
                           S_PRE_FILL : S_FILL;
               end else if (lookup_write) begin
                  cache_write <= |request_wbe;
                  cache_write_row <= lookup_row;
                  cache_write_data <= pack_data(
                    merge_bytes(lookup_data, request_wdata, request_wbe),
                    lookup_dirty | request_wbe);
                  cache_write_wbe <= request_wbe;
               end
            end

          S_WRITEBACK:
            if (dmem.ready) begin
               case (pending)
                 P_MISS:
                   state <= WITH_DMA_SNOOP && (dma_claim || dma_claim_q) ?
                            S_PRE_FILL : S_FILL;
                 P_CBO_CLEAN: begin
                    cache_write <= 1'b1;
                    cache_write_row <= pending_row;
                    cache_write_data <= pack_data(pending_evict_data, 4'b0);
                    cache_write_wbe <= 4'hf;
                    state <= S_IDLE;
                 end
                 P_CBO_FLUSH: begin
                    cache_write <= 1'b1;
                    cache_write_tag_enable <= 1'b1;
                    cache_write_row <= pending_row;
                    cache_write_tag <= { 1'b0, pending_evict_tag };
                    cache_write_data <= pack_data(pending_evict_data, 4'b0);
                    cache_write_wbe <= 4'hf;
                    state <= S_IDLE;
                 end
                 P_CAR_WRITE: begin
                    cache_write <= 1'b1;
                    cache_write_tag_enable <= 1'b1;
                    cache_write_row <= pending_row;
                    cache_write_tag <= { 1'b0, pending_evict_tag };
                    cache_write_data <= pack_data(
                      merge_bytes(pending_evict_data, pending_wdata, pending_wbe),
                      4'b0);
                    cache_write_wbe <= 4'hf;
                    state <= S_DONE;
                 end
               endcase
            end

          // Keep the victim available to DMA until the saved fill resumes.
          S_PRE_FILL:
            if (!dma_claim && !dma_claim_q && !dma_owned)
              state <= S_FILL;

          S_FILL:
            if (dmem.ready) begin
               cache_write <= 1'b1;
               cache_write_tag_enable <= 1'b1;
               cache_write_row <= pending_row;
               cache_write_tag <= { 1'b1, pending_tag };
               cache_write_data <= pack_data(
                 pending_wrq ? merge_bytes(dmem.rdata, pending_wdata,
                                           pending_wbe) : dmem.rdata,
                 pending_wrq ? pending_wbe : 4'b0);
               cache_write_wbe <= 4'hf;
               done_rdata <= dmem.rdata;
               state <= pending_wrq ? S_IDLE : S_DONE;
            end

          S_DONE:
            state <= S_IDLE;
        endcase
     end
endmodule

module dcache #(`CONFIG)
   (
   input		      rst_n,
   input		      clk,
   input		      clken,

   bus_if.target	      dbus,

   input [31:0]		      lookup_a_i,
   input		      lookup_valid_i,
   input		      lookup_hold_i,
   input cbo_t		      lookup_cbo_i,
   input		      lookup_wrq_i,

   input                      dma_claim,
   output                     dma_grant,
   input                      dma_valid,
   input                      dma_wrq,
   input [ram_size_bits-1:0]  dma_a,
   input [31:0]               dma_wdata,
   input [3:0]                dma_wbe,
   output                     dma_ready,
   output                     dma_hit,
   output [31:0]              dma_rdata,

   bus_if.initiator	      dmem
);

   generate
      if (dcache_size_bits) begin : dc_real
	 dcache_real #(`CFG) dc(.*);
      end else begin : dc_stub
	 // Null dcache stub (simply passes the dbus through to the dmem bus)
	 // CBO operations are dropped simply ignored

	 assign dmem.a     = dbus.a[ram_size_bits-1:0];
	 assign dmem.wdata = dbus.wdata;
	 assign dmem.valid = dbus.valid & ~cbo_valid(dbus.cbo);
	 assign dmem.wrq   = dbus.wrq;
	 assign dmem.wbe   = dbus.wbe;
	 assign dbus.rdata = dmem.rdata;
	 assign dbus.ready = dmem.ready | cbo_valid(dbus.cbo);
	 assign dbus.busy  = dmem.busy;
	 assign dma_grant = WITH_DMA_SNOOP && dma_claim;
	 reg dma_ready_q;
	 always @(posedge clk or negedge rst_n)
	   if (!rst_n)
	     dma_ready_q <= 1'b0;
	   else if (clken)
	     dma_ready_q <= dma_claim && dma_valid;
	 assign dma_ready = WITH_DMA_SNOOP && dma_ready_q;
	 assign dma_hit = 1'b0;
	 assign dma_rdata = '0;
      end
   endgenerate
endmodule
