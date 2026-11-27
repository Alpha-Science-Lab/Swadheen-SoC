/*
 * Interrupt Controller
 * Organization: Alpha Science Lab
 *
 * Provides maskable interrupt aggregation with per-source enable/disable.
 * Synchronizes async interrupt inputs and provides clean external interrupt signal.
 *
 * Features:
 * - 6 interrupt sources with individual enable bits
 * - Pending latch per source (write 1 to clear)
 * - Synchronization of async inputs (2-stage CDC)
 * - Clean external interrupt output (combinational OR of enabled sources)
 *
 * Register Map (word-addressed):
 *   Offset 0: Pending Register (read-only, write 1 to clear)
 *   Offset 1: Enable Register (read-write)
 *   Offset 2: Status Register (read-only)
 */

module interrupt_controller #(
    parameter bit [31:0] START_ADDRESS = 32'h0008_6000,
    parameter bit [31:0] SIZE          = 32'h0000_0003
)(
    input  logic clk,
    input  logic rst,

    // Wishbone Slave Interface
    wishbone_interface.slave wb,

    // Async Interrupt Inputs (from peripherals)
    input  logic [5:0] intr_sources,

    // Synchronized Clean External Interrupt Output
    output logic external_intr_out
);

    //---------------------------------------------
    // CDC Synchronizers for async inputs
    //---------------------------------------------
    logic [5:0] intr_sync;
    
    cdc_sync #(.WIDTH(6)) intr_sync_stage (
        .clk(clk),
        .rst(rst),
        .async_in(intr_sources),
        .sync_out(intr_sync)
    );

    //---------------------------------------------
    // Internal Registers
    //---------------------------------------------
    logic [5:0] pending_reg;    // Pending interrupts (latched)
    logic [5:0] enable_reg;     // Enable mask
    logic [5:0] status_reg;     // Current status (synchronized inputs)

    // Synchronize enable_reg to output domain if needed
    // For now, assume all in same clock domain
    assign status_reg = intr_sync & enable_reg;

    //---------------------------------------------
    // Wishbone Address Decoding
    //---------------------------------------------
    logic [7:0] addr_t;
    logic [31:0] addr_rel;
    logic err;

    assign addr_rel = wb.adr - START_ADDRESS;
    assign err = (wb.adr < START_ADDRESS) || (wb.adr >= (START_ADDRESS + SIZE));
    assign addr_t = addr_rel[7:0];

    //---------------------------------------------
    // Wishbone Slave Logic
    //---------------------------------------------
    always_comb begin
        wb.ack = 1'b0;
        wb.err = 1'b0;

        // ACK on valid address range
        if (!err && wb.cyc && wb.stb) begin
            wb.ack = 1'b1;
        end else if (err && wb.cyc && wb.stb) begin
            wb.err = 1'b1;
        end
    end

    //---------------------------------------------
    // Read Path
    //---------------------------------------------
    always_comb begin
        wb.dat_miso = 32'h0000_0000;

        case (addr_t)
            8'h00: wb.dat_miso = {26'd0, pending_reg};
            8'h01: wb.dat_miso = {26'd0, enable_reg};
            8'h02: wb.dat_miso = {26'd0, status_reg};
            default: wb.dat_miso = 32'h0000_0000;
        endcase
    end

    //---------------------------------------------
    // Write Path & Interrupt Latch Logic
    //---------------------------------------------
    logic [5:0] clear_mask;
    
    assign clear_mask = (wb.cyc && wb.stb && wb.we && addr_t == 8'h00) ? wb.dat_mosi[5:0] : 6'd0;

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            pending_reg <= 6'd0;
            enable_reg  <= 6'd0;
        end else begin
            // Priority: clear takes precedence over set
            // This handles simultaneous interrupt and clear in same cycle
            pending_reg <= (pending_reg | intr_sync) & ~clear_mask;

            // Handle enable register writes
            if (wb.cyc && wb.stb && wb.we && addr_t == 8'h01) begin
                enable_reg <= wb.dat_mosi[5:0];
            end
        end
    end

    //---------------------------------------------
    // External Interrupt Output
    // Active high when any enabled interrupt is pending
    //---------------------------------------------
    assign external_intr_out = |(pending_reg & enable_reg);

endmodule
