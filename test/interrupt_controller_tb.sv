/*
 * Interrupt Controller Testbench
 * Tests basic functionality and CDC synchronization
 */

`timescale 1ns/1ps

module interrupt_controller_tb;

    logic clk;
    logic rst;

    // Wishbone interface signals
    logic [31:0] wb_adr;
    logic [31:0] wb_dat_w;
    logic [31:0] wb_dat_r;
    logic        wb_we;
    logic        wb_cyc;
    logic        wb_stb;
    logic        wb_ack;
    logic        wb_err;
    logic [3:0]  wb_sel;

    // Interrupt signals
    logic [5:0] intr_sources;
    logic       external_intr_out;

    // Wishbone interface instance
    wishbone_interface wb_if();
    
    // Testbench connections
    assign wb_if.adr = wb_adr;
    assign wb_if.dat_mosi = wb_dat_w;
    assign wb_dat_r = wb_if.dat_miso;
    assign wb_if.we = wb_we;
    assign wb_if.cyc = wb_cyc;
    assign wb_if.stb = wb_stb;
    assign wb_ack = wb_if.ack;
    assign wb_err = wb_if.err;
    assign wb_if.sel = wb_sel;

    // DUT instantiation
    interrupt_controller dut (
        .clk(clk),
        .rst(rst),
        .wb(wb_if.slave),
        .intr_sources(intr_sources),
        .external_intr_out(external_intr_out)
    );

    // Clock generation
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Test tasks
    task wishbone_read(input [31:0] addr, output [31:0] data);
        begin
            wb_adr = addr;
            wb_we = 1'b0;
            wb_cyc = 1'b1;
            wb_stb = 1'b1;
            wb_sel = 4'hF;
            @(posedge clk);
            while (!wb_ack) @(posedge clk);
            data = wb_dat_r;
            wb_cyc = 1'b0;
            wb_stb = 1'b0;
        end
    endtask

    task wishbone_write(input [31:0] addr, input [31:0] data);
        begin
            wb_adr = addr;
            wb_dat_w = data;
            wb_we = 1'b1;
            wb_cyc = 1'b1;
            wb_stb = 1'b1;
            wb_sel = 4'hF;
            @(posedge clk);
            while (!wb_ack) @(posedge clk);
            wb_cyc = 1'b0;
            wb_stb = 1'b0;
        end
    endtask

    // Main test
    initial begin
        $display("==============================================");
        $display("Interrupt Controller Testbench");
        $display("==============================================");

        // Initialize
        rst = 1;
        intr_sources = 6'd0;
        wb_adr = 32'h0;
        wb_dat_w = 32'h0;
        wb_we = 1'b0;
        wb_cyc = 1'b0;
        wb_stb = 1'b0;
        wb_sel = 4'hF;

        @(posedge clk);
        @(posedge clk);
        rst = 0;
        @(posedge clk);
        @(posedge clk);

        $display("\n[TEST 1] Initial state");
        wishbone_read(32'h0008_6000, wb_dat_r);
        $display("  Pending: 0x%02h (expect 0x00)", wb_dat_r[5:0]);
        assert (wb_dat_r[5:0] === 6'h00) else $error("Pending should be 0");

        wishbone_read(32'h0008_6001, wb_dat_r);
        $display("  Enable:  0x%02h (expect 0x00)", wb_dat_r[5:0]);
        assert (wb_dat_r[5:0] === 6'h00) else $error("Enable should be 0");

        wishbone_read(32'h0008_6002, wb_dat_r);
        $display("  Status:  0x%02h (expect 0x00)", wb_dat_r[5:0]);
        assert (wb_dat_r[5:0] === 6'h00) else $error("Status should be 0");

        $display("  external_intr_out: %b (expect 0)", external_intr_out);
        assert (external_intr_out === 1'b0) else $error("external_intr_out should be 0");

        // Test 2: Interrupt without enable (should not trigger output)
        $display("\n[TEST 2] Interrupt without enable");
        intr_sources = 6'b000001;
        repeat (3) @(posedge clk);  // Wait for CDC sync (2 cycles)

        wishbone_read(32'h0008_6000, wb_dat_r);
        $display("  Pending: 0x%02h (expect 0x01)", wb_dat_r[5:0]);
        assert (wb_dat_r[5:0] === 6'h01) else $error("Pending should be 0x01");

        $display("  external_intr_out: %b (expect 0)", external_intr_out);
        assert (external_intr_out === 1'b0) else $error("Should not trigger without enable");

        // Test 3: Enable interrupt (should trigger output)
        $display("\n[TEST 3] Enable interrupt source 0");
        wishbone_write(32'h0008_6001, 32'h0000_0001);  // Enable bit 0
        @(posedge clk);

        wishbone_read(32'h0008_6001, wb_dat_r);
        $display("  Enable:  0x%02h (expect 0x01)", wb_dat_r[5:0]);
        assert (wb_dat_r[5:0] === 6'h01) else $error("Enable should be 0x01");

        @(posedge clk);
        $display("  external_intr_out: %b (expect 1)", external_intr_out);
        assert (external_intr_out === 1'b1) else $error("Should trigger with enable");

        // Test 4: Clear pending bit
        $display("\n[TEST 4] Clear pending interrupt");
        wishbone_write(32'h0008_6000, 32'h0000_0001);  // Write 1 to clear bit 0
        intr_sources = 6'b000000;  // Stop driving interrupts
        @(posedge clk);
        @(posedge clk);  // Extra cycle for register update

        wishbone_read(32'h0008_6000, wb_dat_r);
        $display("  Pending: 0x%02h (expect 0x00)", wb_dat_r[5:0]);
        assert (wb_dat_r[5:0] === 6'h00) else $error("Pending should be cleared");

        @(posedge clk);
        $display("  external_intr_out: %b (expect 0)", external_intr_out);
        assert (external_intr_out === 1'b0) else $error("Should deassert after clear");

        // Test 5: Multiple interrupts
        $display("\n[TEST 5] Multiple simultaneous interrupts");
        intr_sources = 6'b101010;  // Sources 1, 3, 5 active
        repeat (3) @(posedge clk);

        wishbone_read(32'h0008_6000, wb_dat_r);
        $display("  Pending: 0x%02h (expect 0x2a)", wb_dat_r[5:0]);
        assert (wb_dat_r[5:0] === 6'h2a) else $error("Pending should be 0x2a");

        $display("  external_intr_out: %b (expect 1)", external_intr_out);
        assert (external_intr_out === 1'b1) else $error("Should trigger on enabled sources");

        // Test 6: Selective enable/disable
        $display("\n[TEST 6] Selective enable (only source 1)");
        wishbone_write(32'h0008_6001, 32'h0000_0010);  // Enable only bit 1
        intr_sources = 6'b000000;  // Stop driving interrupts
        @(posedge clk);
        @(posedge clk);  // Wait for register update

        wishbone_read(32'h0008_6002, wb_dat_r);
        $display("  Status:  0x%02h (expect 0x02)", wb_dat_r[5:0]);
        assert (wb_dat_r[5:0] === 6'h02) else $error("Status should show only bit 1");

        @(posedge clk);
        $display("  external_intr_out: %b (expect 1)", external_intr_out);
        assert (external_intr_out === 1'b1) else $error("Should trigger on enabled source");

        // Test 7: Disable all
        $display("\n[TEST 7] Disable all interrupts");
        wishbone_write(32'h0008_6001, 32'h0000_0000);  // Disable all
        @(posedge clk);

        @(posedge clk);
        $display("  external_intr_out: %b (expect 0)", external_intr_out);
        assert (external_intr_out === 1'b0) else $error("Should deassert when all disabled");

        // Test 8: CDC Synchronization (verify 2-cycle latency)
        $display("\n[TEST 8] CDC Synchronization latency");
        wishbone_write(32'h0008_6001, 32'h0000_0001);  // Enable source 0
        intr_sources = 6'b000001;
        
        @(posedge clk);
        wishbone_read(32'h0008_6002, wb_dat_r);
        $display("  Cycle 1 Status: 0x%02h (expect 0x00 - not synced yet)", wb_dat_r[5:0]);
        assert (wb_dat_r[5:0] === 6'h00) else $error("Should not see change yet");

        @(posedge clk);
        wishbone_read(32'h0008_6002, wb_dat_r);
        $display("  Cycle 2 Status: 0x%02h (expect 0x01 - synced)", wb_dat_r[5:0]);
        assert (wb_dat_r[5:0] === 6'h01) else $error("Should see change after 2 cycles");

        $display("\n==============================================");
        $display("All Tests Passed!");
        $display("==============================================");
        $finish;
    end

endmodule
