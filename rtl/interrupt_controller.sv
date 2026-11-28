/*
 * Interrupt controller
 * Organization: Alpha Science Lab
 *
 * Collects the level-sensitive interrupt lines of the peripherals into the one
 * external interrupt of the CPU, with a mask and a register that tells the
 * handler which peripheral is asking.
 *
 * A source stays pending for as long as its peripheral holds the line, so an
 * interrupt is acknowledged at the peripheral (reading the UART buffer, I2C
 * IACK, reading the SPI RX FIFO, ...). There is nothing to clear here.
 *
 * Register map (word addressed):
 *   0: PENDING  read only   RAW & ENABLE, the sources that are interrupting now
 *   1: ENABLE   read/write  one bit per source. All ones after reset, so firmware
 *                           that does not know this controller behaves as before
 *   2: RAW      read only   the interrupt lines as the peripherals drive them
 */

module interrupt_controller #(
    parameter bit [31:0] ADDRESS,
    parameter bit [31:0] SIZE        = 3,
    parameter int        NUM_SOURCES = 6
) (
    input  logic clk,
    input  logic rst,

    // Level-sensitive interrupt lines, all synchronous to clk
    input  logic [NUM_SOURCES-1:0] sources,

    // To the external interrupt input of the CPU
    output logic interrupt,

    wishbone_interface.slave wishbone
);

    localparam logic [31:0] REG_PENDING = 32'd0;
    localparam logic [31:0] REG_ENABLE  = 32'd1;
    localparam logic [31:0] REG_RAW     = 32'd2;

    logic [NUM_SOURCES-1:0] enable_reg;
    logic [NUM_SOURCES-1:0] pending;

    assign pending   = sources & enable_reg;
    assign interrupt = |pending;

    // --------------------------------------------------------------------------------------------
    // |                                         Wishbone                                         |
    // --------------------------------------------------------------------------------------------

    logic [31:0] offset;
    assign offset = wishbone.adr - ADDRESS;

    logic wb_access;
    assign wb_access = wishbone.cyc && wishbone.stb && !wishbone.ack && !wishbone.err;

    logic wb_valid;
    assign wb_valid = wishbone.adr >= ADDRESS && wishbone.adr < ADDRESS + SIZE;

    always_ff @(posedge clk) begin
        if (rst) begin
            enable_reg        <= '1;
            wishbone.ack      <= 1'b0;
            wishbone.err      <= 1'b0;
            wishbone.dat_miso <= 32'd0;
        end
        else begin
            wishbone.ack      <= 1'b0;
            wishbone.err      <= 1'b0;
            wishbone.dat_miso <= 32'd0;

            if (wb_access) begin
                if (wb_valid) begin
                    wishbone.ack <= 1'b1;

                    case (offset)
                        REG_PENDING: wishbone.dat_miso <= 32'(pending);
                        REG_ENABLE: begin
                            wishbone.dat_miso <= 32'(enable_reg);

                            if (wishbone.we) begin
                                for (int i = 0; i < NUM_SOURCES; i++) begin
                                    if (wishbone.sel[i / 8])
                                        enable_reg[i] <= wishbone.dat_mosi[i];
                                end
                            end
                        end
                        REG_RAW: wishbone.dat_miso <= 32'(sources);
                        default: ;
                    endcase
                end
                else begin
                    wishbone.err <= 1'b1;
                end
            end
        end
    end

endmodule
