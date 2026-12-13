/* Testbench of the interrupt controller (rtl/interrupt_controller.sv)
 * Organization: Alpha Science Lab
 *
 * Checks the reset state, masking, the PENDING / RAW registers, byte selects
 * and the bus error for an address outside the block.
 */

module interrupt_controller_top;
    import clk_params::*;

    localparam bit [31:0] ADDRESS = 32'h0008_5700;

    localparam logic [31:0] PENDING = ADDRESS + 0;
    localparam logic [31:0] ENABLE  = ADDRESS + 1;
    localparam logic [31:0] RAW     = ADDRESS + 2;

    logic clk;
    logic rst;

    initial begin
        clk = 1;
        forever begin
            #(int'(SIM_CYCLES_PER_SYS_CLK / 2));
            clk = ~clk;
        end
    end

    int error_count = 0;

    logic [5:0] sources;
    logic       interrupt;

    wishbone_interface wb();

    interrupt_controller #(
        .ADDRESS(ADDRESS),
        .SIZE(3),
        .NUM_SOURCES(6)
    ) dut (
        .clk(clk),
        .rst(rst),
        .sources(sources),
        .interrupt(interrupt),
        .wishbone(wb.slave)
    );

    // The bus is driven and sampled on the falling edge, so there is no race with the DUT
    task automatic wb_write(input logic [31:0] addr, input logic [31:0] data, input logic [3:0] sel = 4'hF);
        @(negedge clk);
        wb.adr = addr; wb.dat_mosi = data; wb.sel = sel;
        wb.we = 1'b1; wb.cyc = 1'b1; wb.stb = 1'b1;
        do @(negedge clk); while (!wb.ack && !wb.err);
        wb.cyc = 1'b0; wb.stb = 1'b0; wb.we = 1'b0;
    endtask

    task automatic wb_read(input logic [31:0] addr, output logic [31:0] data, output logic err);
        @(negedge clk);
        wb.adr = addr; wb.sel = 4'hF;
        wb.we = 1'b0; wb.cyc = 1'b1; wb.stb = 1'b1;
        do @(negedge clk); while (!wb.ack && !wb.err);
        data = wb.dat_miso;
        err  = wb.err;
        wb.cyc = 1'b0; wb.stb = 1'b0;
    endtask

    task automatic check(input string what, input logic [31:0] got, input logic [31:0] expected);
        if (got !== expected) begin
            $display("  FAILED %s: got 0x%08h, expected 0x%08h", what, got, expected);
            error_count++;
        end
    endtask

    task automatic check_reg(input string what, input logic [31:0] addr, input logic [31:0] expected);
        logic [31:0] d;
        logic        e;
        wb_read(addr, d, e);
        check(what, d, expected);
        check({what, " (bus error)"}, 32'(e), 32'd0);
    endtask

    initial begin
        logic [31:0] d;
        logic        e;

        rst = 1;
        sources = '0;
        wb.cyc = 0; wb.stb = 0; wb.we = 0; wb.sel = 0; wb.adr = 0; wb.dat_mosi = 0;
        repeat (4) @(negedge clk);
        rst = 0;

        // Reset state: everything enabled, nothing pending
        check_reg("ENABLE after reset", ENABLE, 32'h3F);
        check_reg("PENDING after reset", PENDING, 32'h00);
        check_reg("RAW after reset", RAW, 32'h00);
        check("interrupt after reset", 32'(interrupt), 0);

        // Every source reaches the CPU on its own while enabled
        for (int i = 0; i < 6; i++) begin
            sources = 6'(1 << i);
            @(negedge clk);
            check($sformatf("interrupt for source %0d", i), 32'(interrupt), 1);
            check_reg($sformatf("PENDING for source %0d", i), PENDING, 32'(1 << i));
            check_reg($sformatf("RAW for source %0d", i), RAW, 32'(1 << i));
        end

        // The interrupt follows the level: it goes away with the source, nothing to clear here
        sources = '0;
        @(negedge clk);
        check("interrupt after the source is gone", 32'(interrupt), 0);
        check_reg("PENDING after the source is gone", PENDING, 32'h00);

        // A masked source shows in RAW but neither in PENDING nor at the CPU
        wb_write(ENABLE, 32'h3F & ~32'h10);
        check_reg("ENABLE readback", ENABLE, 32'h2F);
        sources = 6'h10;
        @(negedge clk);
        check("interrupt for a masked source", 32'(interrupt), 0);
        check_reg("PENDING for a masked source", PENDING, 32'h00);
        check_reg("RAW for a masked source", RAW, 32'h10);

        // A second, enabled source still gets through
        sources = 6'h14;
        @(negedge clk);
        check("interrupt with one masked and one enabled source", 32'(interrupt), 1);
        check_reg("PENDING with one masked and one enabled source", PENDING, 32'h04);

        // Unmasking lets the waiting source through
        wb_write(ENABLE, 32'h3F);
        check_reg("PENDING after unmasking", PENDING, 32'h14);
        sources = '0;

        // PENDING and RAW are read only
        wb_write(PENDING, 32'hFFFF_FFFF);
        wb_write(RAW, 32'hFFFF_FFFF);
        check_reg("PENDING after a write", PENDING, 32'h00);
        check_reg("RAW after a write", RAW, 32'h00);
        check_reg("ENABLE after writes to the other registers", ENABLE, 32'h3F);

        // Byte selects: only byte 0 carries enable bits
        wb_write(ENABLE, 32'h0000_0000, 4'b1110);
        check_reg("ENABLE after a write without byte 0", ENABLE, 32'h3F);
        wb_write(ENABLE, 32'hFFFF_FF05, 4'b0001);
        check_reg("ENABLE after a byte write", ENABLE, 32'h05);

        // Outside the block: bus error, no state change
        wb_read(ADDRESS + 3, d, e);
        check("bus error outside the block", 32'(e), 1);
        check_reg("ENABLE after the bus error", ENABLE, 32'h05);

        // Reset enables everything again
        rst = 1;
        repeat (2) @(negedge clk);
        rst = 0;
        check_reg("ENABLE after a second reset", ENABLE, 32'h3F);

        if (error_count == 0) begin
            $display("All tests passed! (interrupt controller)");
        end
        else begin
            $display("Some test(s) failed! (# Errors: %1d)", error_count);
        end
        $finish();
    end

    initial begin
        repeat (100000) @(negedge clk);
        $display("Simulation timeout!");
        $finish();
    end

endmodule
