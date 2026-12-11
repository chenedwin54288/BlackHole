/*
 * Stage 6C: set and read the delayed channel's tap count through AXI GPIO.
 * Bare-metal (Vitis standalone BSP). Xil_Out32 / Xil_In32 are 32-bit volatile
 * accesses to the physical address; the BSP maps 0xA000_0000 as device memory
 * (not cached), so every call becomes one AXI write or read.
 */
#include "simple_pg_taps.h"
#include "xil_io.h"

/* An update needs at most 4 LOAD steps (31 taps / 8) and waits at most one PWM
 * period (1 us) per step. Each poll is one AXI read (about 0.2 us). 100000
 * polls is a very generous limit. */
#define SPG_POLL_LIMIT 100000u

uint32_t spg_get_taps(void)
{
    return Xil_In32(SPG_GPIO2_DATA) & SPG_TAPS_MASK;
}

int spg_set_taps(uint32_t taps)
{
    uint32_t polls;

    if (taps > SPG_MAX_TAPS)
        return -1;

    /* 1. Value with load_request = 0, so the next write is a 0 -> 1 change. */
    Xil_Out32(SPG_GPIO_DATA, taps);
    /* 2. load_request 0 -> 1: the PL starts exactly one update. */
    Xil_Out32(SPG_GPIO_DATA, taps | SPG_LOAD_REQUEST);
    /* 3. Poll applied_taps. */
    for (polls = 0; polls < SPG_POLL_LIMIT; polls++) {
        if (spg_get_taps() == taps)
            break;
    }
    /* 4. load_request back to 0, ready for the next request. */
    Xil_Out32(SPG_GPIO_DATA, taps);

    return (polls < SPG_POLL_LIMIT) ? 0 : -2;
}

void spg_reset_ctrl(void)
{
    uint32_t taps = Xil_In32(SPG_GPIO_DATA) & SPG_TAPS_MASK;
    Xil_Out32(SPG_GPIO_DATA, taps | SPG_RESET);
    Xil_Out32(SPG_GPIO_DATA, taps);
}
