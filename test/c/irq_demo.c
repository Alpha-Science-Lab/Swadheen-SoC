/* File: irq_demo.c
 *
 * Interrupt demonstration: peripheral interrupt enables, the interrupt
 * controller (mask, PENDING and RAW registers) and the overrun flags.
 * No wiring is needed.
 *
 *   1. Interrupt controller reset state: everything enabled, nothing pending.
 *   2. I2C enabled with IEN set but idle: no interrupt (it used to be stuck high).
 *   3. SPI with CTRL.IE: one interrupt per received byte, the handler finds the
 *      source in INTC_PENDING and acknowledges it by reading the RX FIFO.
 *   4. The same with the SPI source masked in INTC_ENABLE: nothing reaches the
 *      CPU until the source is unmasked.
 *   5. SPI with CTRL.IE cleared: the peripheral itself keeps quiet.
 *   6. I2S: writing into a full FIFO sets the sticky overrun flag.
 *
 * The result is printed on UART0 (USB serial, 115200 baud) and shown on the
 * LEDs (active-low): LED0 on = pass, LED5 on = fail.
 */

#include <stdint.h>
#include "peripherals.h"
#include "helperfunctions.h"

#define MCAUSE_EXTERNAL_IRQ 0x8000000Bu

#define SPI_CTRL_EN     (1u << SPI_CTRL_IDX_EN)
#define SPI_CTRL_IE     (1u << SPI_CTRL_IDX_IE)
#define SPI_ST_BUSY     (1u << SPI_STATUS_IDX_BUSY)
#define SPI_ST_RX_EMPTY (1u << SPI_STATUS_IDX_RX_EMPTY)

#define SRC_I2C         (1u << INTC_SRC_IDX_I2C)
#define SRC_SPI         (1u << INTC_SRC_IDX_SPI)
#define SRC_ALL         0x3Fu

#define I2S_FIFO_DEPTH  16

#define WAIT_LOOPS      20000

static int failures;

static volatile uint32_t irq_count;
static volatile uint32_t irq_pending;
static volatile uint32_t irq_unexpected;
static volatile uint32_t exceptions;


/* --------------------------------------------------------------------------
 * Helpers
 * -------------------------------------------------------------------------- */

static void uart_putc(char c)
{
    while (!(*UART_TX_STATUS_ADDRESS & (1u << UART_TX_STATUS_IDX_EMPTY)))
        ;
    *UART_BUFFER_ADDRESS = (uint8_t)c;
}

static void uart_puts(const char *s)
{
    while (*s)
        uart_putc(*s++);
}

static void report(const char *name, int ok)
{
    uart_puts(name);
    uart_puts(ok ? ": PASS\r\n" : ": FAIL\r\n");

    if (!ok)
        failures++;
}

static void wait_loops(uint32_t n)
{
    for (volatile uint32_t i = 0; i < n; i++)
        ;
}

/* Send one byte with no chip select: MISO reads 0, the byte still lands in the RX FIFO */
static int spi_send(uint8_t byte)
{
    *SPI_DATA_ADDRESS = byte;

    for (uint32_t i = 0; i < WAIT_LOOPS; i++) {
        if (!(*SPI_STATUS_ADDRESS & SPI_ST_BUSY))
            return 1;
    }

    return 0;
}

static int wait_irq_count(uint32_t expected)
{
    for (uint32_t i = 0; i < WAIT_LOOPS; i++) {
        if (irq_count == expected)
            return 1;
    }

    return 0;
}


/* --------------------------------------------------------------------------
 * Trap handler
 * -------------------------------------------------------------------------- */

__attribute__((interrupt))
void trap_handler(void)
{
    uint32_t mcause;

    asm volatile("csrr %0, mcause" : "=r"(mcause));

    if (mcause == MCAUSE_EXTERNAL_IRQ) {
        uint32_t pending = *INTC_PENDING_ADDRESS;

        irq_pending = pending;
        irq_count++;

        if (pending & SRC_SPI) {
            (void)*SPI_DATA_ADDRESS;            /* the read acknowledges the interrupt */
        }

        if (pending & ~SRC_SPI) {
            /* Nothing else is expected here: mask it, or it would interrupt forever */
            irq_unexpected |= pending & ~SRC_SPI;
            *INTC_ENABLE_ADDRESS &= ~(pending & ~SRC_SPI);
        }
    } else {
        uint32_t mepc;

        exceptions++;

        if (!(mcause & 0x80000000u)) {
            /* An exception returns to the faulting instruction: step over it */
            asm volatile("csrr %0, mepc" : "=r"(mepc));
            mepc += 4;
            asm volatile("csrw mepc, %0" : : "r"(mepc));
        }
    }
}


/* --------------------------------------------------------------------------
 * Main
 * -------------------------------------------------------------------------- */

int main(void)
{
    uint32_t status;
    int ok;

    failures = 0;

    uart_puts("\r\nIRQ DEMO\r\n");

    /* 1. reset state of the interrupt controller */
    report("INTC enables every source after reset", *INTC_ENABLE_ADDRESS == SRC_ALL);
    report("INTC has nothing pending after reset",
           *INTC_PENDING_ADDRESS == 0 && *INTC_RAW_ADDRESS == 0);

    asm volatile("csrw mtvec, %0" : : "r"(trap_handler));
    enableDisable_externalInterrupts(1);
    enableDisable_machineInterrupts(1);

    /* 2. I2C enabled with IEN but idle */
    *I2C_CTR_ADDRESS = (1u << I2C_CTR_IDX_EN) | (1u << I2C_CTR_IDX_IEN);
    wait_loops(200);
    report("I2C idle with IEN set raises no interrupt",
           irq_count == 0 && !(*INTC_RAW_ADDRESS & SRC_I2C));
    *I2C_CTR_ADDRESS = 0;

    /* 3. SPI interrupt through the controller */
    *SPI_PRESCALER_ADDRESS = 4;
    *SPI_CS_ADDRESS        = 0xF;
    *SPI_CTRL_ADDRESS      = SPI_CTRL_EN | SPI_CTRL_IE;

    ok = spi_send(0xA5) && wait_irq_count(1);
    report("SPI byte raises one external interrupt", ok);
    report("handler finds SPI in INTC_PENDING", irq_pending == SRC_SPI);

    wait_loops(200);
    report("interrupt is gone after the RX FIFO was read",
           irq_count == 1 && !(*INTC_RAW_ADDRESS & SRC_SPI)
           && (*SPI_STATUS_ADDRESS & SPI_ST_RX_EMPTY));

    /* 4. SPI source masked in the controller */
    *INTC_ENABLE_ADDRESS = SRC_ALL & ~SRC_SPI;

    ok = spi_send(0x5A);
    wait_loops(200);
    report("masked SPI source does not interrupt",
           ok && irq_count == 1
           && (*INTC_RAW_ADDRESS & SRC_SPI) && *INTC_PENDING_ADDRESS == 0);

    *INTC_ENABLE_ADDRESS = SRC_ALL;
    report("unmasking delivers the waiting interrupt", wait_irq_count(2));

    /* 5. SPI interrupt enable cleared at the peripheral */
    *SPI_CTRL_ADDRESS = SPI_CTRL_EN;

    ok = spi_send(0x3C);
    wait_loops(200);
    report("SPI with IE cleared raises no interrupt",
           ok && irq_count == 2 && !(*INTC_RAW_ADDRESS & SRC_SPI)
           && !(*SPI_STATUS_ADDRESS & SPI_ST_RX_EMPTY));

    (void)*SPI_DATA_ADDRESS;
    *SPI_CTRL_ADDRESS = 0;

    enableDisable_machineInterrupts(0);
    enableDisable_externalInterrupts(0);

    report("no unexpected interrupt source or exception",
           irq_unexpected == 0 && exceptions == 0);

    /* 6. I2S overrun flag: fill the FIFO with the transmitter off, then one pair more */
    *I2S_CTRL_ADDRESS = 0;

    for (int i = 0; i < I2S_FIFO_DEPTH; i++) {
        *I2S_LEFT_CHN_ADDRESS  = (uint32_t)i;
        *I2S_RIGHT_CHN_ADDRESS = (uint32_t)i;
    }

    status = *I2S_STATUS_ADDRESS;
    report("I2S FIFO full without overrun",
           (status & (1u << I2S_STATUS_IDX_TX_FULL))
           && !(status & (1u << I2S_STATUS_IDX_TX_OVERRUN)));

    *I2S_LEFT_CHN_ADDRESS  = 0xDEAD;
    *I2S_RIGHT_CHN_ADDRESS = 0xBEEF;
    report("I2S write into a full FIFO sets the overrun flag",
           *I2S_STATUS_ADDRESS & (1u << I2S_STATUS_IDX_TX_OVERRUN));

    *I2S_STATUS_ADDRESS = 1u << I2S_STATUS_IDX_TX_OVERRUN;
    report("I2S overrun flag is cleared by writing 1",
           !(*I2S_STATUS_ADDRESS & (1u << I2S_STATUS_IDX_TX_OVERRUN)));

    /* Drain the FIFO again so the transmitter is left idle */
    *I2S_CTRL_ADDRESS = 1u << I2S_CTRL_IDX_EN;
    for (uint32_t i = 0; i < 4 * WAIT_LOOPS; i++) {
        if (*I2S_STATUS_ADDRESS & (1u << I2S_STATUS_IDX_TX_EMPTY))
            break;
    }
    *I2S_CTRL_ADDRESS = 0;

    if (failures) {
        uart_puts("RESULT: FAIL\r\n");
        *LEDS_ADDRESS = (uint16_t)~0x20u;
    } else {
        uart_puts("RESULT: PASS\r\n");
        *LEDS_ADDRESS = (uint16_t)~0x01u;
    }

    uart_puts("DEMO DONE\r\n");

    while (1)
        ;
}
