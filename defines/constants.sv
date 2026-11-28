/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: constants.sv
 */



/*verilator lint_off UNUSED*/

package constants;
    // --------------------------------------------------------------------------------------------
    // |                                   Wishbone Constants                                     |
    // --------------------------------------------------------------------------------------------
    localparam bit [31:0] MEMORY_START = 32'h0001_0000;
    localparam bit [31:0] MEMORY_SIZE  = 32'h0000_2000;

    localparam bit [31:0] LEDS_START = 32'h0008_0000;
    localparam bit [31:0] LEDS_SIZE  = 32'h0000_0001;

    localparam bit [31:0] BUTTONS_START = 32'h0008_1000;
    localparam bit [31:0] BUTTONS_SIZE  = 32'h0000_0001;

    localparam bit [31:0] SWITCHES_START = 32'h0008_2000;
    localparam bit [31:0] SWITCHES_SIZE  = 32'h0000_0001;

    localparam bit [31:0] SEGMENTS_START = 32'h0008_3000;
    localparam bit [31:0] SEGMENTS_SIZE  = 32'h0000_0001;

    localparam bit [31:0] UART_START = 32'h0008_4000;
    localparam bit [31:0] UART1_START = 32'h0008_4100;
    localparam bit [31:0] UART_SIZE  = 32'h0000_0001;

    localparam bit [31:0] TIMER_START = 32'h0008_5000;
    localparam bit [31:0] TIMER_SIZE  = 32'h0000_0005;

    localparam bit [31:0] PWM_START = 32'h0008_5100;
    localparam bit [31:0] PWM_SIZE  = 32'h0000_0015;

    localparam bit [31:0] I2C_START = 32'h0008_5200;
    localparam bit [31:0] I2C_SIZE  = 32'h0000_0006;

    localparam bit [31:0] I2S_START = 32'h0008_5300;
    localparam bit [31:0] I2S_SIZE  = 32'h0000_0004;

    localparam bit [31:0] SPI_START = 32'h0008_5400;
    localparam bit [31:0] SPI_SIZE  = 32'h0000_0006;

    localparam bit [31:0] GPIO_START = 32'h0008_5600;
    localparam bit [31:0] GPIO_SIZE  = 32'h0000_0017;

    localparam bit [31:0] INTC_START = 32'h0008_5700;
    localparam bit [31:0] INTC_SIZE  = 32'h0000_0003;

    localparam bit [31:0] VGA_START = 32'h0009_0000;
    localparam bit [31:0] VGA_SIZE  = 32'h0000_9600; /* 640 * 480 pixel with 4 bit color depth*/

    localparam bit [31:0] TEST_START = 32'h0012_0000;
    localparam bit [31:0] TEST_SIZE  = 32'h0000_0006;

    // --------------------------------------------------------------------------------------------
    // |                                    Address Constants                                     |
    // --------------------------------------------------------------------------------------------
    localparam bit [31:0] RESET_ADDRESS = MEMORY_START << 2;

    // --------------------------------------------------------------------------------------------
    // |                                  Instruction Constants                                   |
    // --------------------------------------------------------------------------------------------
    localparam bit [31:0] NOP = 32'h00000013;

endpackage

/*verilator lint_on UNUSED*/
