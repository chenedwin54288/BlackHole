/*
 * Stage 6C: register access to the delayed channel's tap setting.
 *
 * AXI GPIO (axi_gpio_0) at 0xA000_0000, see README "Stage 6B":
 *   GPIO_DATA  +0x00  write  [4:0] requested_taps, [5] load_request, [6] reset
 *   GPIO2_DATA +0x08  read   [4:0] applied_taps
 *
 * The functions only drive the GPIO bits. The safe loading procedure (steps of
 * at most 8 taps, LOAD timing, quiet window after the PWM falling edge, one
 * update per 0 -> 1 of load_request) is done by simple_pg_load_ctrl in the PL.
 */
#ifndef SIMPLE_PG_TAPS_H
#define SIMPLE_PG_TAPS_H

#include <stdint.h>
#include "xparameters.h"

/* Base address from the hardware export (Address Editor): 0xA000_0000. */
#define SPG_GPIO_BASE        ((uint32_t)XPAR_AXI_GPIO_0_BASEADDR)
#define SPG_GPIO_DATA        (SPG_GPIO_BASE + 0x00u)
#define SPG_GPIO2_DATA       (SPG_GPIO_BASE + 0x08u)

#define SPG_TAPS_MASK        0x1Fu
#define SPG_LOAD_REQUEST     (1u << 5)
#define SPG_RESET            (1u << 6)
#define SPG_MAX_TAPS         31u

/* Read the tap value the delayed ODELAYE3 is using (CNTVALUEOUT[4:0]). */
uint32_t spg_get_taps(void);

/*
 * Request `taps` (0..31) and wait until the hardware reports it.
 * Returns 0 on success, -1 if taps is out of range, -2 on timeout.
 */
int spg_set_taps(uint32_t taps);

/* Pulse the load-controller reset bit (stops an update in progress). */
void spg_reset_ctrl(void);

#endif
