`timescale 1ns/1ps

// One output datapath: ODDRE1 -> ODELAYE3 -> OBUF.
// Stage 5 instantiates this module twice so that both outputs use exactly the
// same primitives and settings. Only TAPS differs between the two instances.
module simple_pg_channel #(
    parameter [8:0] TAPS = 9'd0     // fixed ODELAYE3 tap setting (0..511)
) (
    input  wire       clk,          // same clock as the PWM
    input  wire       rst,          // active-high reset for ODDRE1
    input  wire       pulse,        // PWM output (fabric register)
    input  wire       load,         // ODELAYE3 LOAD (Stage 6A: from simple_pg_load_ctrl)
    input  wire [8:0] cntvaluein,   // ODELAYE3 CNTVALUEIN
    output wire       pin,          // to the FPGA pad
    output wire [8:0] applied_taps  // ODELAYE3 CNTVALUEOUT
);

    wire pulse_ddr;

    // DDR output register
    // ODDRE1 can be used n 2 ways
    // - DDR Data: transmit 2 bits of data per clock cycle
    // - Forward clock: make the relative timing between the forwared clk and the transmitted data more predictable
    ODDRE1 #(
        .IS_C_INVERTED  (1'b0),
        .IS_D1_INVERTED (1'b0),
        .IS_D2_INVERTED (1'b0),
        .SIM_DEVICE     ("ULTRASCALE_PLUS"),
        .SRVAL          (1'b0)
    ) output_register (
        .C  (clk),
        .D1 (pulse),
        .D2 (pulse),
        .SR (rst), // active high reset
        .Q  (pulse_ddr)
    );

    // Programmable output delay (Stage 4).
    // Parameter values and tie-offs follow the UltraScale+ ODELAYE3 branch of
    // ADI ad_data_out.v (commit 7e84c25), with these differences:
    //   - DELAY_VALUE = TAPS instead of 0, so the tap value after configuration
    //     is TAPS without a LOAD pulse. LOAD/CNTVALUEIN change it at runtime.
    //   - REFCLK_FREQUENCY = 300.0: ADI's comment requires the 300 MHz default
    //     in COUNT mode (ADI's parameter default of 200 is rejected by the
    //     Vivado 2020.2 ULTRASCALE_PLUS simulation model).
    //   - CLK = clk (ADI: up_clk); EN_VTC tied low (ADI: register that is
    //     always 0 in COUNT mode).
    // No IDELAYCTRL: ADI's notes state it must not be used in COUNT mode.
    wire pulse_delayed;

    ODELAYE3 #(
        .CASCADE          ("NONE"),
        .DELAY_FORMAT     ("COUNT"),
        .DELAY_TYPE       ("VAR_LOAD"),
        .DELAY_VALUE      (TAPS),
        .IS_CLK_INVERTED  (1'b0),
        .IS_RST_INVERTED  (1'b0),
        .REFCLK_FREQUENCY (300.0),
        .SIM_DEVICE       ("ULTRASCALE_PLUS"),
        .UPDATE_MODE      ("ASYNC")
    ) output_delay (
        .CASC_RETURN (1'b0),
        .CASC_IN     (1'b0),
        .CASC_OUT    (),
        .CE          (1'b0),
        .CLK         (clk),
        .INC         (1'b0),
        .LOAD        (load),
        .CNTVALUEIN  (cntvaluein),
        .CNTVALUEOUT (applied_taps),
        .ODATAIN     (pulse_ddr),
        .DATAOUT     (pulse_delayed),
        .RST         (1'b0),
        .EN_VTC      (1'b0)
    );

    // drive an electrical signal from the internal FPGA logic onto a physical FPGA pin
    OBUF output_buffer (
        .I (pulse_delayed),
        .O (pin)
    );

endmodule
