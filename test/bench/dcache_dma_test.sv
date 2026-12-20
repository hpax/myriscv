// Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
`timescale 1ns/1ps

module dcache_dma_test;
   logic clk = 0, rst_n = 0, clken = 1;
   always #5 clk = ~clk;
   bus_if #(.writeable(1), .cache_ops(1), .posted(1)) dbus();
   bus_if #(.address_bits(12), .writeable(1), .posted(1)) dmem();
   logic mem_busy;
   assign dmem.busy = mem_busy;
   logic wrq;
   logic [3:0] wbe;
   logic [31:0] wdata;
   logic [1:0] cbo;
   assign dbus.wrq = wrq;
   assign dbus.wbe = wbe;
   assign dbus.wdata = wdata;
   assign dbus.cbo = cbo;

   logic prepare, valid, swrq;
   logic [31:0] lookup_a;
   logic lookup_valid, lookup_hold, lookup_wrq;
   logic [1:0] lookup_cbo;
   logic [11:0] sa;
   logic [31:0] swdata;
   logic [3:0] swbe;
   wire ready, hit;
   wire [31:0] srdata;
   bus_if #(.address_bits(12), .writeable(1), .preparable(1), .probe(1)) dma();
   assign dma.prepare = prepare;
   assign dma.valid = valid;
   assign dma.wrq = swrq;
   assign dma.a = sa;
   assign dma.wdata = swdata;
   assign dma.wbe = swbe;
   assign ready = dma.ready;
   assign hit = dma.hit;
   assign srdata = dma.rdata;
   dcache_real #(.ram_size_bits(12), .size_bits(4), .WITH_DMA_SNOOP(1)) dut (
      .rst_n(rst_n), .clk(clk), .clken(clken), .dbus(dbus),
      .lookup_a_i(lookup_a), .lookup_valid_i(lookup_valid), .lookup_hold_i(lookup_hold),
      .lookup_cbo_i(lookup_cbo), .lookup_wrq_i(lookup_wrq),
      .dma(dma), .dmem(dmem)
   );

   bus_if #(.writeable(1), .cache_ops(1), .posted(1)) stub_dbus();
   bus_if #(.address_bits(12), .writeable(1)) stub_dmem();
   logic stub_prepare, stub_valid;
   bus_if #(.address_bits(12), .preparable(1), .probe(1)) stub_dma();
   assign stub_dma.prepare = stub_prepare;
   assign stub_dma.valid = stub_valid;
   assign stub_dma.a = '0;
   dcache #(.ram_size_bits(12), .dcache_size_bits(0), .WITH_DMA_SNOOP(1))
   stub (
      .rst_n(rst_n), .clk(clk), .clken(1'b1), .dbus(stub_dbus),
      .lookup_a_i('0), .lookup_valid_i(1'b0), .lookup_hold_i(1'b0),
      .lookup_cbo_i('0), .lookup_wrq_i(1'b0),
      .dma(stub_dma), .dmem(stub_dmem)
   );
   assign stub_dbus.a = 0;
   assign stub_dbus.valid = 0;
   assign stub_dmem.ready = 0;
   assign stub_dmem.rdata = 0;

   bus_if #(.writeable(1), .cache_ops(1), .posted(1)) disabled_dbus();
   bus_if #(.address_bits(12), .writeable(1)) disabled_dmem();
   bus_if #(.address_bits(12), .preparable(1), .probe(1)) disabled_dma();
   assign disabled_dma.prepare = stub_prepare;
   assign disabled_dma.valid = stub_valid;
   assign disabled_dma.a = '0;
   dcache #(.ram_size_bits(12), .dcache_size_bits(0), .WITH_DMA_SNOOP(0))
   disabled (
      .rst_n(rst_n), .clk(clk), .clken(1'b1), .dbus(disabled_dbus),
      .lookup_a_i('0), .lookup_valid_i(1'b0), .lookup_hold_i(1'b0),
      .lookup_cbo_i('0), .lookup_wrq_i(1'b0),
      .dma(disabled_dma), .dmem(disabled_dmem)
   );
   assign disabled_dbus.a = 0;
   assign disabled_dbus.valid = 0;
   assign disabled_dmem.ready = 0;
   assign disabled_dmem.rdata = 0;

   logic [31:0] memory [0:1023];
   logic mem_hold, mem_pending;
   logic [11:0] mem_a;
   logic mem_wrq;
   logic [3:0] mem_wbe;
   logic [31:0] mem_wdata;
   logic [3:0] last_write_wbe;
   integer write_count;
   integer delay_count;
   always @(posedge clk) begin
      if (!rst_n) begin
         mem_pending <= 0;
         dmem.ready <= 0;
         dmem.rdata <= 0;
         delay_count <= 0;
         last_write_wbe <= 0;
         write_count <= 0;
      end else begin
         dmem.ready <= 0;
         if (!mem_pending && dmem.valid && !dmem.ready) begin
            mem_pending <= 1;
            mem_a <= dmem.a;
            mem_wrq <= dmem.wrq;
            mem_wbe <= dmem.wbe;
            mem_wdata <= dmem.wdata;
            delay_count <= 2;
         end else if (mem_pending && !mem_hold) begin
            if (delay_count != 0)
              delay_count <= delay_count - 1;
            else begin
               if (mem_wrq) begin
                  for (int i = 0; i < 4; i++)
                    if (mem_wbe[i])
                      memory[mem_a[11:2]][i*8 +: 8] <= mem_wdata[i*8 +: 8];
                  last_write_wbe <= mem_wbe;
                  write_count <= write_count + 1;
               end
               dmem.rdata <= memory[mem_a[11:2]];
               dmem.ready <= 1;
               mem_pending <= 0;
            end
         end
      end
   end

   task automatic check(input bit ok, input string what);
      if (!ok) begin
         $error("%s", what);
         $stop;
      end
   endtask
   always @(negedge clk)
     if (rst_n && dut.dma_state != dut.DMA_IDLE)
       check(!dmem.valid, "CPU memory request during cache snoop");

   task automatic cpu(input bit write_op, input [31:0] addr,
                      input [31:0] data, input [3:0] be,
                      input [1:0] op, output [31:0] result);
      int count;
      @(negedge clk);
      dbus.a = addr;
      dbus.valid = 1;
      wrq = write_op;
      wdata = data;
      wbe = be;
      cbo = op;
      count = 0;
      do begin
         @(negedge clk);
         count++;
         check(count < 100, "CPU request timed out");
      end while (dbus.ready !== 1'b1);
      result = dbus.rdata;
      dbus.valid = 0;
      @(negedge clk);
   endtask

   task automatic acquire;
      @(negedge clk);
      prepare = 1;
      repeat (4) @(negedge clk);
   endtask

   task automatic snoop(input bit write_op, input [11:0] addr,
                        input [31:0] data, input [3:0] be,
                        input bit expected_hit, input [31:0] expected_data,
                        input int max_cycles = 4);
      int count;
      @(negedge clk);
      valid = 1;
      swrq = write_op;
      sa = addr;
      swdata = data;
      swbe = be;
      count = 0;
      do begin
         @(negedge clk);
         count++;
         check(count <= max_cycles, "DMA response exceeded bound");
      end while (!ready);
      check(hit === expected_hit, "DMA hit mismatch");
      if (!write_op && expected_hit)
        check(srdata === expected_data, "DMA data mismatch");
      @(posedge clk);
      @(negedge clk);
      valid = 0;
      @(negedge clk);
   endtask

   task automatic release_dma;
      @(negedge clk);
      prepare = 0;
      repeat (2) @(negedge clk);
   endtask

   logic [31:0] result;
   logic cpu_done;
   initial begin
      #50000;
      $error("DMA cache test timed out");
      $stop;
   end
   initial begin
      prepare = 0; valid = 0; swrq = 0; sa = 0; swdata = 0; swbe = 0;
      dbus.valid = 0; dbus.a = 0; wrq = 0; wdata = 0; wbe = 0; cbo = 0;
      lookup_a = 0; lookup_valid = 0; lookup_hold = 0; lookup_wrq = 0; lookup_cbo = 0;
      mem_hold = 0;
      mem_busy = 0;
      stub_prepare = 0; stub_valid = 0;
      for (int i = 0; i < 1024; i++) memory[i] = 32'h12345678;
      repeat (3) @(negedge clk);
      rst_n = 1;
      @(negedge clk);
      stub_prepare = 1;
      stub_valid = 1;
      #1;
      check(!stub_dma.ready, "stub response was combinational");
      @(negedge clk);
      check(stub_dma.ready && !stub_dma.hit, "stub did not return a registered miss");
      check(!disabled_dma.ready && !disabled_dma.hit &&
            disabled_dma.rdata === 0, "disabled DMA port responded");
      @(posedge clk);
      @(negedge clk);
      stub_valid = 0;
      stub_prepare = 0;

      acquire();
      cpu_done = 0;
      fork
         begin
            cpu(0, 32'h40000000, 0, 0, 0, result);
            cpu_done = 1;
         end
         begin
            repeat (5) @(negedge clk);
            check(!cpu_done && !ready && !dmem.valid,
                  "prepare unexpectedly completed a request");
            release_dma();
         end
      join
      check(result === 32'h12345678, "withdrawn prepare did not release CPU");
      snoop(0, 12'h000, 0, 0, 1, 32'h12345678);

      @(negedge clk);
      valid = 1; swrq = 0; sa = 0;
      do @(negedge clk); while (!ready);
      check(hit && srdata === 32'h12345678, "first continuous snoop failed");
      @(posedge clk);
      @(negedge clk); sa = 12'h010;
      do @(negedge clk); while (!ready);
      check(!hit, "second continuous snoop was not a miss");
      @(posedge clk);
      @(negedge clk); valid = 0;
      @(negedge clk);

      cpu(1, 32'h40000000, 32'h11223344, 4'hf, 0, result);
      acquire();

      // The DMA read row must survive a pause in the compare phase.
      @(negedge clk);
      valid = 1; swrq = 0; sa = 12'h004;
      do @(negedge clk); while (dut.dma_state != dut.DMA_COMPARE);
      clken = 0;
      repeat (3) @(negedge clk);
      clken = 1;
      do @(negedge clk); while (!ready);
      check(!hit, "paused DMA compare used the CPU lookup row");
      @(posedge clk);
      @(negedge clk); valid = 0;
      @(negedge clk);

      snoop(0, 12'h000, 0, 0, 1, 32'h11223344);
      snoop(0, 12'h010, 0, 0, 0, 0);
      snoop(1, 12'h000, 32'haabbccdd, 4'b0101, 1, 0);
      memory[0] = 32'h12bb56dd;
      snoop(0, 12'h000, 0, 0, 1, 32'h11bb33dd);
      snoop(1, 12'h000, 32'h88000000, 4'b1000, 1, 0);
      memory[0] = 32'h88bb56dd;
      snoop(0, 12'h000, 0, 0, 1, 32'h88bb33dd);
      snoop(1, 12'h000, 32'h11000000, 4'b1000, 1, 0);
      memory[0] = 32'h11bb56dd;
      snoop(1, 12'h010, 32'hffffffff, 4'hf, 0, 0);
      @(negedge clk);
      clken = 0;
      valid = 1;
      sa = 0;
      swrq = 0;
      repeat (4) @(negedge clk);
      check(!ready, "snoop advanced while clock enable was low");
      clken = 1;
      do @(negedge clk); while (!ready);
      check(hit && srdata === 32'h11bb33dd, "snoop failed after clock pause");
      @(posedge clk);
      @(negedge clk);
      valid = 0;
      @(negedge clk);
      release_dma();
      cpu(0, 32'h40000000, 0, 0, 0, result);
      check(result === 32'h11bb33dd, "CPU did not see DMA update");
      cpu(0, 32'h40000000, 0, 0, 2'b10, result);
      repeat (12) @(negedge clk);
      check(memory[0] === 32'h11bb33dd, "clean lost dirty bytes");

      @(negedge clk);
      mem_busy = 1;
      acquire();
      snoop(0, 12'h000, 0, 0, 1, 32'h11bb33dd);
      mem_busy = 0;
      snoop(1, 12'h000, 32'h00006600, 4'b0010, 1, 0);
      memory[0] = 32'h11bb66dd;
      snoop(0, 12'h000, 0, 0, 1, 32'h11bb66dd);
      cpu_done = 0;
      fork
         begin
            cpu(1, 32'h40000000, 32'h01020304, 4'hf, 0, result);
            cpu_done = 1;
         end
         begin
            repeat (8) @(negedge clk);
            check(!cpu_done, "CPU store passed DMA preparation");
            snoop(0, 12'h000, 0, 0, 1, 32'h11bb66dd);
            check(!dmem.valid, "snoop generated a memory request");
            release_dma();
         end
      join
      cpu(0, 32'h40000000, 0, 0, 0, result);
      check(result === 32'h01020304, "CPU store lost after DMA preparation");

      cpu(1, 32'h40000000, 32'hcafebabe, 4'hf, 0, result);
      mem_hold = 1;
      fork
         begin cpu(0, 32'h40000010, 0, 0, 0, result); end
         begin
            int cycles;
            wait (mem_pending);
            @(negedge clk);
            prepare = 1; valid = 1; swrq = 1; sa = 0;
            swdata = 32'h00000011; swbe = 4'b0001;
            repeat (2) @(negedge clk);
            prepare = 0;
            repeat (2) @(negedge clk);
            check(!ready, "DMA passed an unfinished writeback");
            prepare = 1;
            repeat (8) @(negedge clk);
            check(!ready, "DMA passed an unfinished writeback");
            mem_hold = 0;
            do @(negedge clk); while (!dmem.ready);
            check(dmem.wrq && !ready, "DMA preempted the writeback");
            mem_busy = 1;
            @(posedge clk);
            #1;
            cycles = 0;
            while (!ready) begin
               @(posedge clk);
               #1;
               cycles++;
               check(cycles <= 4, "writeback-to-snoop bound exceeded");
            end
            check(hit && !dmem.valid && memory[0] === 32'hcafebabe,
                  "DMA failed to snoop the paused victim while memory busy");
            @(posedge clk);
            @(negedge clk); valid = 0;
            memory[0] = 32'hcafeba11;
            mem_busy = 0;
            @(negedge clk);
            snoop(0, 12'h000, 0, 0, 1, 32'hcafeba11);
            snoop(1, 12'h010, 32'h0000ab00, 4'b0010, 0, 0);
            memory[4] = 32'h1234ab78;
            release_dma();
         end
      join
      check(memory[0] === 32'hcafeba11, "DMA victim update was lost");
      check(result === 32'h1234ab78, "fill missed the DMA memory update");

      cpu(1, 32'h40000010, 32'hdeadbeef, 4'hf, 0, result);
      fork
         begin cpu(1, 32'h40000020, 32'haa000000, 4'b1000, 0, result); end
         begin
            int cycles;
            wait (dut.replay_valid);
            @(negedge clk);
            valid = 1; swrq = 0; sa = 12'h010;
            cycles = 0;
            do begin
               @(negedge clk);
               cycles++;
               // This memory model completes each request within 7 cycles.
               check(cycles <= 7 + 7, "unprepared snoop exceeded its bound");
            end while (!ready);
            check(dut.state == dut.S_PRE_FILL && hit &&
                  srdata === 32'hdeadbeef,
                  "unprepared snoop missed the replayed victim");
            prepare = 1;
            @(posedge clk);
            @(negedge clk); valid = 0;
            @(negedge clk);
            snoop(1, 12'h020, 32'h00000011, 4'b0001, 0, 0);
            memory[8] = 32'h12345611;
            release_dma();
         end
      join
      check(memory[4] === 32'hdeadbeef, "replayed eviction was lost");
      cpu(0, 32'h40000020, 0, 0, 0, result);
      check(result === 32'haa345611, "replayed store lost the DMA update");

      mem_hold = 1;
      fork
         begin cpu(0, 32'h40000024, 0, 0, 0, result); end
         begin
            wait (mem_pending);
            @(negedge clk);
            prepare = 1; valid = 1; swrq = 0; sa = 12'h024;
            repeat (8) @(negedge clk);
            check(!ready, "DMA preempted an issued fill");
            mem_hold = 0;
            do @(negedge clk); while (!dmem.ready);
            check(!dmem.wrq && !ready, "DMA passed an unfinished fill");
            do @(negedge clk); while (!ready);
            check(hit && srdata === 32'h12345678, "DMA missed the completed fill");
            @(posedge clk);
            @(negedge clk); valid = 0;
            release_dma();
         end
      join
      check(result === 32'h12345678, "issued fill was lost");

      fork
         begin cpu(0, 32'h40000030, 0, 0, 0, result); end
         begin
            do @(negedge clk); while (!dmem.ready);
            check(dmem.wrq, "expected dirty writeback");
            prepare = 1;
            wait (dut.state == dut.S_PRE_FILL);
            check(!dmem.valid, "fill started with simultaneous preparation");
            snoop(0, 12'h020, 0, 0, 1, 32'haa345611);
            release_dma();
         end
      join
      check(memory[8] === 32'haa345611, "boundary writeback was lost");
      check(result === 32'h12345678, "boundary fill was lost");

      fork
         begin cpu(0, 32'h40000034, 0, 0, 0, result); end
         begin
            wait (dut.replay_valid);
            @(negedge clk); prepare = 1;
            wait (dut.state == dut.S_PRE_FILL);
            check(!dmem.valid, "clean fill started with pending preparation");
            snoop(0, 12'h024, 0, 0, 1, 32'h12345678);
            release_dma();
         end
      join
      check(result === 32'h12345678, "paused clean fill was lost");

      cpu(1, 32'h40000040, 32'h000000aa, 4'b0001, 0, result);
      cpu(1, 32'h40000040, 32'h00bb0000, 4'b0100, 0, result);
      memory[16] = 32'hcc34dd78;
      cpu(0, 32'h40000050, 0, 0, 0, result);
      check(last_write_wbe === 4'b0101, "eviction wrote clean bytes");
      check(memory[16] === 32'hccbbddaa, "eviction lost disjoint DMA bytes");

      cpu(1, 32'h40000060, 32'h0000aa00, 4'b0010, 0, result);
      cpu(1, 32'h40000060, 32'hcc000000, 4'b1000, 0, result);
      cpu(0, 32'h40000060, 0, 0, 2'b10, result);
      repeat (12) @(negedge clk);
      check(last_write_wbe === 4'b1010, "clean wrote the wrong bytes");
      check(memory[24] === 32'hcc34aa78, "clean lost partial stores");
      begin
         int writes_before;
         writes_before = write_count;
         cpu(0, 32'h40000060, 0, 0, 2'b10, result);
         repeat (4) @(negedge clk);
         check(write_count == writes_before, "clean left dirty bytes behind");
      end
      cpu(1, 32'h40000060, 32'h00bb0000, 4'b0100, 0, result);
      cpu(0, 32'h40000060, 0, 0, 2'b11, result);
      repeat (12) @(negedge clk);
      check(last_write_wbe === 4'b0100, "flush wrote clean bytes");
      check(memory[24] === 32'hccbbaa78, "flush lost a partial store");
      cpu(0, 32'h40000060, 0, 0, 0, result);
      check(result === 32'hccbbaa78, "flush did not refill the line");

      cpu(1, 32'h40000064, 32'h000000ab, 4'b0001, 0, result);
      acquire();
      snoop(1, 12'h064, 32'h0000cd00, 4'b0010, 1, 0);
      memory[25] = 32'h1234cd78;
      release_dma();
      cpu(1, 32'h40001004, 32'hef000000, 4'b1000, 0, result);
      check(last_write_wbe === 4'b0001, "CAR eviction wrote DMA bytes");
      check(memory[25] === 32'h1234cdab, "CAR eviction lost DMA bytes");
      cpu(0, 32'h40001004, 0, 0, 0, result);
      check(result === 32'hef34cdab, "CAR write did not retain invalid data");
      cpu(0, 32'h40000064, 0, 0, 0, result);
      check(result === 32'h1234cdab, "CAR write left the line valid");

      cpu(0, 32'h40000080, 0, 0, 0, result);
      cpu(0, 32'h40000084, 0, 0, 0, result);
      @(negedge clk);
      lookup_a = 32'h40000080; lookup_valid = 1; lookup_wrq = 1;
      @(negedge clk);
      dbus.a = 32'h40000080; dbus.valid = 1; wrq = 1;
      wdata = 32'h000000aa; wbe = 4'b0001;
      lookup_a = 32'h40000084;
      #1; check(dbus.ready, "first pipelined store stalled");
      @(negedge clk);
      dbus.a = 32'h40000084; wdata = 32'h0000bb00; wbe = 4'b0010;
      lookup_a = 32'h40000080;
      #1; check(dbus.ready, "second pipelined store stalled");
      @(negedge clk);
      dbus.a = 32'h40000080; wdata = 32'h00cc0000; wbe = 4'b0100;
      lookup_valid = 0;
      #1; check(dbus.ready, "third pipelined store stalled");
      @(negedge clk);
      dbus.valid = 0;
      @(negedge clk);
      cpu(0, 32'h40000080, 0, 0, 0, result);
      check(result === 32'h12cc56aa, "pipelined store forwarding lost data");
      cpu(0, 32'h40000084, 0, 0, 0, result);
      check(result === 32'h1234bb78, "pipelined store changed another row");

      // A paused clock must not replace the current lookup with the next one.
      @(negedge clk);
      lookup_a = 32'h40000080; lookup_valid = 1; lookup_wrq = 0;
      @(negedge clk);
      dbus.a = 32'h40000080; dbus.valid = 1; wrq = 0;
      lookup_a = 32'h40000084;
      clken = 0;
      repeat (2) @(negedge clk);
      clken = 1;
      #1; check(dbus.ready && dbus.rdata === 32'h12cc56aa,
                "paused lookup changed the pending load");
      @(negedge clk);
      dbus.valid = 0;
      lookup_valid = 0;
      @(negedge clk);

      // Displacing a held row must cause a replay rather than a false hit.
      @(negedge clk);
      lookup_a = 32'h40000080; lookup_valid = 1; lookup_wrq = 0;
      @(negedge clk);
      lookup_valid = 0; lookup_hold = 1; lookup_a = 32'h40000084;
      repeat (2) @(negedge clk);
      dbus.a = 32'h40000080; dbus.valid = 1; wrq = 0;
      #1;
      while (dbus.ready !== 1'b1) @(negedge clk);
      check(dbus.rdata === 32'h12cc56aa, "replayed held lookup returned wrong row");
      dbus.valid = 0; lookup_hold = 0;
      @(negedge clk);

      cpu(0, 32'h40000080, 0, 0, 2'b10, result);
      repeat (12) @(negedge clk);
      check(last_write_wbe === 4'b0101, "pipelined dirty mask was lost");
      cpu(0, 32'h40000084, 0, 0, 2'b10, result);
      repeat (12) @(negedge clk);
      check(last_write_wbe === 4'b0010, "other row's dirty mask was lost");

      @(negedge clk);
      lookup_a = 32'h40000080; lookup_valid = 1; lookup_wrq = 0;
      @(negedge clk);
      dbus.a = 32'h40000080; dbus.valid = 1; wrq = 0;
      lookup_a = 32'h40000084; lookup_wrq = 1;
      #1; check(dbus.ready && dbus.rdata === 32'h12cc56aa,
                "pipelined load failed");
      @(negedge clk);
      dbus.a = 32'h40000084; wrq = 1; wdata = 32'hec000000; wbe = 4'b1000;
      lookup_a = 32'h40000084; lookup_wrq = 0;
      #1; check(dbus.ready, "pipelined store after load stalled");
      @(negedge clk);
      dbus.a = 32'h40000084; wrq = 0;
      lookup_a = 32'h40000080;
      #1; check(dbus.ready && dbus.rdata === 32'hec34bb78,
                "pipelined load after store lost forwarding");
      @(negedge clk);
      dbus.a = 32'h40000080;
      lookup_valid = 0;
      #1; check(dbus.ready && dbus.rdata === 32'h12cc56aa,
                "consecutive pipelined load failed");
      @(negedge clk);
      dbus.valid = 0;
      @(negedge clk);

      cpu(1, 32'h40000090, 32'hffffffff, 4'b0000, 0, result);
      begin
         int writes_before;
         writes_before = write_count;
         cpu(0, 32'h40000090, 0, 0, 2'b10, result);
         repeat (4) @(negedge clk);
         check(write_count == writes_before, "zero-byte store dirtied a line");
      end
      cpu(1, 32'h40000090, 32'h000000aa, 4'b0001, 0, result);
      begin
         int writes_before;
         writes_before = write_count;
         cpu(0, 32'h40000090, 0, 0, 2'b01, result);
         repeat (4) @(negedge clk);
         check(write_count == writes_before, "invalidate wrote dirty data");
      end
      cpu(0, 32'h40001000, 0, 0, 0, result);
      check(result === 32'h123456aa, "invalidate did not retain CAR data");
      cpu(0, 32'h40000090, 0, 0, 0, result);
      check(result === 32'h12345678, "invalidate left a dirty line valid");

      cpu(0, 32'h400000a0, 0, 0, 0, result);
      cpu(0, 32'h400000a4, 0, 0, 0, result);
      @(negedge clk);
      lookup_a = 32'h400000a0; lookup_valid = 1; lookup_wrq = 1;
      @(negedge clk);
      dbus.a = 32'h400000a0; dbus.valid = 1; wrq = 1;
      wdata = 32'h000000aa; wbe = 4'b0001;
      lookup_a = 32'h400000a4;
      #1; check(dbus.ready, "first held-lookup store stalled");
      @(negedge clk);
      dbus.a = 32'h400000a4; wdata = 32'h0000bb00; wbe = 4'b0010;
      lookup_a = 32'h400000a0;
      #1; check(dbus.ready, "second held-lookup store stalled");
      @(negedge clk);
      dbus.valid = 0; lookup_valid = 0; lookup_hold = 1;
      @(negedge clk);
      dbus.a = 32'h400000a0; dbus.valid = 1;
      wdata = 32'h00cc0000; wbe = 4'b0100;
      #1; check(dbus.ready, "held lookup stalled");
      @(negedge clk);
      dbus.valid = 0; lookup_hold = 0;
      @(negedge clk);
      cpu(0, 32'h400000a0, 0, 0, 0, result);
      check(result === 32'h12cc56aa, "held lookup lost forwarded data");
      cpu(0, 32'h400000a0, 0, 0, 2'b10, result);
      repeat (12) @(negedge clk);
      check(last_write_wbe === 4'b0101, "held lookup lost the dirty mask");

      cpu(0, 32'h400000b0, 0, 0, 0, result);
      @(negedge clk);
      lookup_a = 32'h400000b0; lookup_valid = 1; lookup_wrq = 1;
      @(negedge clk);
      dbus.a = 32'h400000b0; dbus.valid = 1; wrq = 1;
      wdata = 32'h000000ab; wbe = 4'b0001;
      #1; check(dbus.ready, "first same-row store stalled");
      @(negedge clk);
      wdata = 32'h00cd0000; wbe = 4'b0100;
      #1; check(dbus.ready, "second same-row store stalled");
      @(negedge clk);
      wdata = 32'h000000ef; wbe = 4'b0001; lookup_wrq = 0;
      #1; check(dbus.ready, "third same-row store stalled");
      @(negedge clk);
      wrq = 0; lookup_valid = 0;
      #1; check(dbus.ready && dbus.rdata === 32'h12cd56ef,
                "same-row stores lost data on the following load");
      @(negedge clk);
      dbus.valid = 0;
      @(negedge clk);
      cpu(0, 32'h400000b0, 0, 0, 2'b10, result);
      repeat (12) @(negedge clk);
      check(last_write_wbe === 4'b0101, "same-row stores lost dirty bytes");
      check(memory[44] === 32'h12cd56ef, "same-row stores lost clean bytes");

      // An advancing lookup takes precedence over hold, including its tag.
      memory[52] = 32'h87654321;
      @(negedge clk);
      lookup_a = 32'h400000b0; lookup_valid = 1; lookup_wrq = 0;
      @(negedge clk);
      lookup_a = 32'h400000d0; lookup_hold = 1;
      @(negedge clk);
      dbus.a = 32'h400000d0; dbus.valid = 1; wrq = 0; cbo = 0;
      lookup_valid = 0;
      #1;
      while (dbus.ready !== 1'b1) @(negedge clk);
      check(dbus.rdata === 32'h87654321, "lookup hold retained the old tag");
      dbus.valid = 0; lookup_hold = 0;
      @(negedge clk);

      memory[56] = 32'h11223344;
      memory[57] = 32'h55667788;
      cpu(0, 32'h400000e0, 0, 0, 0, result);
      cpu(0, 32'h400000e4, 0, 0, 0, result);
      @(negedge clk);
      lookup_a = 32'h400000e0; lookup_valid = 1; lookup_wrq = 1;
      @(negedge clk);
      lookup_valid = 0; lookup_hold = 1; lookup_a = 'x;
      repeat (2) @(negedge clk);
      dbus.a = 32'h400000e0; dbus.valid = 1; wrq = 1;
      wdata = 32'h0000aa00; wbe = 4'b0010;
      #1;
      while (dbus.ready !== 1'b1) @(negedge clk);
      dbus.valid = 0; lookup_hold = 0;
      @(negedge clk);
      cpu(0, 32'h400000e0, 0, 0, 0, result);
      check(result === 32'h1122aa44, "replayed partial store changed the wrong row");
      cpu(0, 32'h400000e4, 0, 0, 0, result);
      check(result === 32'h55667788, "replayed partial store corrupted another row");

      @(negedge clk);
      lookup_a = 32'h400000e0; lookup_valid = 1;
      lookup_wrq = 0; lookup_cbo = 2'b10;
      @(negedge clk);
      lookup_valid = 0; lookup_hold = 1; lookup_a = 32'h400000e4;
      repeat (2) @(negedge clk);
      dbus.a = 32'h400000e0; dbus.valid = 1; wrq = 0; cbo = 2'b10;
      #1;
      while (dbus.ready !== 1'b1) @(negedge clk);
      dbus.valid = 0; lookup_hold = 0; lookup_cbo = 0; cbo = 0;
      repeat (12) @(negedge clk);
      check(memory[56] === 32'h1122aa44 && last_write_wbe === 4'b0010,
            "replayed clean lost the dirty store");
      $display("PASS: DMA cache snoop");
      $finish;
   end
endmodule
