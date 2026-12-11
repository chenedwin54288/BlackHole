/*
 * Stage 6C: minimal console program to set and read the tap count.
 *
 * UART1 (the Ultra96-V2 debug UART on the JTAG/UART adapter), 115200 8N1.
 * Commands, one per line:
 *   g          read applied_taps
 *   s <n>      set taps to n (0..31) and report the result
 *   r          pulse the load-controller reset bit
 */
#include <stdio.h>
#include "xil_printf.h"
#include "simple_pg_taps.h"

static int read_line(char *buf, int len)
{
    int n = 0;
    for (;;) {
        char c = inbyte();
        if (c == '\r' || c == '\n') {
            xil_printf("\r\n");
            buf[n] = '\0';
            return n;
        }
        if ((c == '\b' || c == 0x7f) && n > 0) {
            n--;
            xil_printf("\b \b");
            continue;
        }
        if (n < len - 1) {
            buf[n++] = c;
            outbyte(c);
        }
    }
}

int main(void)
{
    char line[32];
    unsigned int taps;

    xil_printf("\r\nsimplePG stage 6C: delayed-channel tap control\r\n");
    xil_printf("applied_taps = %d\r\n", (int)spg_get_taps());
    xil_printf("commands: g | s <0..31> | r\r\n");

    for (;;) {
        xil_printf("> ");
        read_line(line, sizeof line);
        if (line[0] == 'g') {
            xil_printf("applied_taps = %d\r\n", (int)spg_get_taps());
        } else if (line[0] == 's' && sscanf(line + 1, "%u", &taps) == 1) {
            int rc = spg_set_taps(taps);
            if (rc == 0)
                xil_printf("ok, applied_taps = %d\r\n", (int)spg_get_taps());
            else if (rc == -1)
                xil_printf("error: taps must be 0..31\r\n");
            else
                xil_printf("error: timeout, applied_taps = %d\r\n", (int)spg_get_taps());
        } else if (line[0] == 'r') {
            spg_reset_ctrl();
            xil_printf("load controller reset, applied_taps = %d\r\n", (int)spg_get_taps());
        } else if (line[0] != '\0') {
            xil_printf("unknown command\r\n");
        }
    }
    return 0;
}
